#import "LHDownloadInternal.h"
#import "LHLog.h"
#import <CommonCrypto/CommonCrypto.h>
#import <limits.h>
#import <fcntl.h>
#import <unistd.h>
#import <errno.h>

static char kLHConnKey;
static char kLHProbeKey;
static char kLHProbeRangedKey;
static char kLHProbeHeadersKey;
static char kLHHandshakeKey;

@interface LHDownloadManager (EnginePrivate)
- (void)probeOnce:(NSString *)url headers:(NSDictionary *)headers ranged:(BOOL)ranged completion:(void (^)(long long size, BOOL ranges, NSString *mime, NSString *name, NSURL *finalURL))completion;
- (BOOL)launchPiece:(LHJob *)job index:(NSInteger)idx;
- (NSInteger)nextPieceIndex:(LHJob *)job;
- (BOOL)allPiecesFinished:(LHJob *)job;
- (void)retryPiece:(LHJob *)job index:(NSInteger)idx after:(double)delay;
- (void)finalizeJob:(LHJob *)job;
- (void)switchToSingleStream:(LHTask *)task;
- (void)refreshLinkForJob:(LHJob *)job piece:(NSInteger)idx status:(NSInteger)status;
- (void)handshake:(NSString *)url headers:(NSDictionary *)headers completion:(void (^)(NSInteger status, long long size, BOOL ranges))completion;
- (void)negotiateHeadersForJob:(LHJob *)job;
- (void)tryHeaderCandidate:(NSArray<NSDictionary *> *)cands index:(NSInteger)i job:(LHJob *)job;
- (void)buildPiecesForJob:(LHJob *)job;
- (void)splitRemaining:(LHJob *)job total:(long long)total;
- (long long)pieceSizeForTotal:(long long)total connections:(NSInteger)n;
@end

static NSInteger LHInitialConcurrency(NSString *url, NSDictionary *headers);

/// 夸克 / UC 这类直链把 UA、Referer、Cookie 绑成一张签名。
/// 平台改一次校验规则、或者本地 Cookie 与取链时不是同一串，整套就 412。
/// 与其猜，不如在下载前让服务器自己挑一组能过的。
static NSArray<NSDictionary *> *LHHeaderCandidates(NSDictionary *base) {
    NSMutableArray *out = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];

    void (^add)(NSDictionary *) = ^(NSDictionary *h) {
        if (h.count == 0) return;
        NSArray *keys = [h.allKeys sortedArrayUsingSelector:@selector(compare:)];
        NSMutableString *sig = [NSMutableString string];
        for (NSString *k in keys) [sig appendFormat:@"%@=%@;", k, h[k]];
        if ([seen containsObject:sig]) return;
        [seen addObject:sig];
        [out addObject:h];
    };

    NSMutableDictionary *m = nil;
    NSString *ref = nil;

    // 1) 网盘接口给的原样一套
    add(base ?: @{});

    // 2) 去掉 Cookie：CDN 只认签名，多带的 Cookie 会和 auth_key 打架
    m = [base mutableCopy] ?: [NSMutableDictionary dictionary];
    [m removeObjectForKey:@"Cookie"];
    add(m);

    // 3) Referer 去掉尾斜杠（官方就是不带斜杠的写法）
    m = [base mutableCopy] ?: [NSMutableDictionary dictionary];
    ref = m[@"Referer"];
    if (ref.length > 1 && [ref hasSuffix:@"/"]) m[@"Referer"] = [ref substringToIndex:ref.length - 1];
    add(m);

    // 4) 去 Cookie + Referer 去斜杠
    m = [base mutableCopy] ?: [NSMutableDictionary dictionary];
    [m removeObjectForKey:@"Cookie"];
    ref = m[@"Referer"];
    if (ref.length > 1 && [ref hasSuffix:@"/"]) m[@"Referer"] = [ref substringToIndex:ref.length - 1];
    add(m);

    // 5) 桌面 Chrome UA：部分 CDN 只放行浏览器
    m = [base mutableCopy] ?: [NSMutableDictionary dictionary];
    [m removeObjectForKey:@"Cookie"];
    m[@"User-Agent"] = @"Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36";
    add(m);

    // 6) 只留 UA，不带任何附加头
    m = [NSMutableDictionary dictionary];
    if ([base[@"User-Agent"] isKindOfClass:NSString.class]) m[@"User-Agent"] = base[@"User-Agent"];
    add(m);

    // 7) 彻底裸请求
    add(@{@"Accept": @"*/*"});

    return out;
}

/// 错误响应体摘要：把 HTML 标签压掉，只留能看懂的一句话
static NSString *LHErrorBodyText(NSData *data) {
    if (data.length == 0) return @"";
    NSUInteger len = MIN(data.length, (NSUInteger)900);
    NSData *cut = [data subdataWithRange:NSMakeRange(0, len)];
    NSString *text = [[NSString alloc] initWithData:cut encoding:NSUTF8StringEncoding];
    if (!text.length) text = [[NSString alloc] initWithData:cut encoding:NSISOLatin1StringEncoding];
    if (!text.length) return @"";
    if ([text containsString:@"<"]) {
        text = [text stringByReplacingOccurrencesOfString:@"<[^>]+>" withString:@" " options:NSRegularExpressionSearch range:NSMakeRange(0, text.length)];
    }
    text = [text stringByReplacingOccurrencesOfString:@"\\s+" withString:@" " options:NSRegularExpressionSearch range:NSMakeRange(0, text.length)];
    text = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (text.length > 180) text = [[text substringToIndex:180] stringByAppendingString:@"…"];
    return text;
}

/// 风控类失败的界面文案：短，能看懂，给出下一步
static NSString *LHAuthFailureText(NSInteger status) {
    switch (status) {
        case 412: return @"直链被风控拦截（HTTP 412），请重新解析";
        case 403: return @"直链已失效（HTTP 403），请重新解析";
        case 410: return @"直链已过期（HTTP 410），请重新解析";
        case 401: return @"需要登录（HTTP 401），请先登录网盘";
        default:  return [NSString stringWithFormat:@"连接失败（HTTP %ld）", (long)status];
    }
}

/// 夸克 / UC 的直链对并发极其敏感：短时间十几个 Range 请求会被判成爬虫，
/// 直接回 412。识别出来后先用 8 条错峰起跑，稳定了再慢慢加。
static BOOL LHIsConcurrencySensitive(NSString *url, NSDictionary *headers) {
    return LHInitialConcurrency(url, headers) > 0;
}

/// 各家对并发的容忍度差得很远，超了就回 403 / 412：
/// 夸克 / UC 只吃 3 条（OpenList 也是 3），115 更少，百度、天翼居中。
/// 返回 0 表示没有特殊限制，用全局默认。
static NSInteger LHInitialConcurrency(NSString *url, NSDictionary *headers) {
    NSString *host = [NSURLComponents componentsWithString:url ?: @""].host.lowercaseString ?: @"";
    NSString *ua = headers[@"User-Agent"] ?: @"";
    if ([host containsString:@"quark"] || [host containsString:@"uc.cn"] || [host containsString:@"myquark"] ||
        [ua containsString:@"quark-cloud-drive"] || [ua containsString:@"uc-cloud-drive"]) return 3;
    if ([host containsString:@"115.com"] || [host containsString:@"115cdn"]) return 2;
    if ([host containsString:@"189.cn"]) return 4;
    if ([host containsString:@"baidu.com"] || [host containsString:@"bdurl"]) return 6;
    if ([host containsString:@"aliyundrive"] || [host containsString:@"alipan"]) return 12;
    return 0;
}

@implementation LHDownloadManager (Engine)

#pragma mark - 探测

- (void)probe:(NSString *)url headers:(nullable NSDictionary *)headers completion:(void (^)(long long size, BOOL ranges, NSString *mime, NSString *name, NSURL *finalURL))completion {
    // 命中预探测缓存：解析阶段已经探过，这里直接回调，省掉一次 DNS/TCP/TLS + 一次往返
    NSDictionary *hit = [self cachedProbeForURL:url];
    if (hit) {
        long long size = [hit[@"size"] longLongValue];
        BOOL ranges = [hit[@"ranges"] boolValue];
        NSString *mime = hit[@"mime"] ?: @"";
        NSString *name = hit[@"name"] ?: @"";
        NSURL *finalURL = [hit[@"url"] isKindOfClass:NSURL.class] ? hit[@"url"] : [NSURL URLWithString:url];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) completion(size, ranges, mime, name, finalURL);
        });
        return;
    }
    [self probeOnce:url headers:headers ?: @{} ranged:YES completion:completion];
}

- (void)probeOnce:(NSString *)url headers:(NSDictionary *)headers ranged:(BOOL)ranged completion:(void (^)(long long, BOOL, NSString *, NSString *, NSURL *))completion {
    NSMutableURLRequest *req = [LHHTTP requestWithURL:url headers:headers];
    if (ranged) [req setValue:@"bytes=0-1" forHTTPHeaderField:@"Range"];
    [req setValue:@"identity" forHTTPHeaderField:@"Accept-Encoding"];
    req.timeoutInterval = 20;
    LHLogD(@"下载", @"探测 %@", [LHLog summaryForURL:url]);
    NSURLSessionDataTask *t = [self.session dataTaskWithRequest:req];
    t.taskDescription = @"__probe__";
    objc_setAssociatedObject(t, &kLHProbeKey, [completion copy], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(t, &kLHProbeRangedKey, @(ranged), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(t, &kLHProbeHeadersKey, headers, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [t resume];
}

#pragma mark - 直链握手

/// 只发 2 字节，用来问服务器「这套请求头认不认」
- (void)handshake:(NSString *)url headers:(NSDictionary *)headers completion:(void (^)(NSInteger, long long, BOOL))completion {
    NSMutableURLRequest *req = [LHHTTP requestWithURL:url headers:headers];
    [req setValue:@"bytes=0-1" forHTTPHeaderField:@"Range"];
    [req setValue:@"identity" forHTTPHeaderField:@"Accept-Encoding"];
    req.timeoutInterval = 10;
    NSURLSessionDataTask *t = [self.session dataTaskWithRequest:req];
    t.taskDescription = @"__handshake__";
    objc_setAssociatedObject(t, &kLHHandshakeKey, [completion copy], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [t resume];
}

/// 换一组请求头再试，直到有一组能过
- (void)negotiateHeadersForJob:(LHJob *)job {
    LHTask *task = job.task;
    if (!task) return;
    NSArray<NSDictionary *> *cands = LHHeaderCandidates(task.headers ?: @{});
    LHLogW(@"下载", @"%@ HTTP %ld：签名与请求头对不上，在 %ld 组组合里找能过的",
           task.title, (long)job.lastStatus, (long)cands.count);
    [self tryHeaderCandidate:cands index:1 job:job];
}

- (void)tryHeaderCandidate:(NSArray<NSDictionary *> *)cands index:(NSInteger)i job:(LHJob *)job {
    if (job.closed) return;
    LHTask *task = job.task;
    if (!task || task.state != LHTaskStateRunning) return;

    if (i >= (NSInteger)cands.count) {
        job.headerTried = YES;
        job.negotiating = NO;
        LHLogW(@"下载", @"%@ 所有请求头组合都被拒，改为重新签直链", task.title);
        if (task.linkRefresher && !job.refreshed) {
            [self refreshLinkForJob:job piece:0 status:job.lastStatus];
        } else {
            [self failTask:task message:LHAuthFailureText(job.lastStatus)];
            [self closeJobFile:job];
            [self.jobs removeObjectForKey:task.taskId];
        }
        return;
    }

    NSDictionary *h = cands[i];
    __weak typeof(self) weakSelf = self;
    [self handshake:task.urlString headers:h completion:^(NSInteger code, long long gotSize, BOOL gotRanges) {
        typeof(self) s = weakSelf;
        if (!s) return;
        dispatch_async(s.schedQueue, ^{
            if (job.closed || task.state != LHTaskStateRunning) return;
            if (code == 206 || (code >= 200 && code < 300)) {
                LHLogI(@"下载", @"%@ 第 %ld 组请求头可用（HTTP %ld），后续下载沿用", task.title, (long)(i + 1), (long)code);
                task.headers = h;
                if (gotSize > 0) { task.totalSize = gotSize; task.supportsRange = gotRanges; }
                job.headerTried = YES;
                job.negotiating = NO;
                job.authErrors = 0;
                NSInteger hint = LHInitialConcurrency(task.urlString, h);
                NSInteger cap = hint > 0 ? hint : 48;
                job.calm = (cap < 48);
                job.maxTarget = cap;
                job.baseTarget = MIN(MAX(1, (NSInteger)[LHStore shared].segmentCount), cap);
                job.target = MIN(job.baseTarget, cap);
                [job.retries removeAllObjects];
                [s invalidateProbeForURL:task.urlString];
                [s closeJobFile:job];
                [s.jobs removeObjectForKey:task.taskId];
                [s prepareJobForTask:task resume:NO];
            } else {
                LHLogD(@"下载", @"%@ 第 %ld 组请求头仍被拒（HTTP %ld）", task.title, (long)(i + 1), (long)code);
                [s tryHeaderCandidate:cands index:i + 1 job:job];
            }
        });
    }];
}

#pragma mark - 准备任务

- (long long)pieceSizeForTotal:(long long)total connections:(NSInteger)n {
    if (total <= 0) return 8 * 1024 * 1024;
    // 每条连接约 10 片：比原来 12 片多留一点余量，先跑完的连接能继续领活，
    // 不会被最后一条慢连接拖住尾巴。片太小则请求开销上来，所以下限 256KB。
    long long want = total / (MAX(1, n) * 10);
    long long piece = MAX(256 * 1024LL, MIN(16 * 1024 * 1024LL, want));
    // 最多 8192 片，兼顾 48 线程与超大文件
    if (piece > 0 && total / piece > 8192) piece = (total + 8191) / 8192;
    return MAX(256 * 1024LL, piece);
}

- (void)buildPiecesForJob:(LHJob *)job {
    long long total = job.task.totalSize;
    [job.pieces removeAllObjects];
    if (total <= 0) {
        LHSegment *s = [LHSegment new];
        s.start = 0; s.end = -1; s.received = 0;
        [job.pieces addObject:s];
        job.singleStream = YES;
        return;
    }
    long long piece = [self pieceSizeForTotal:total connections:MAX(1, [LHStore shared].segmentCount)];
    long long pos = 0;
    while (pos < total) {
        LHSegment *s = [LHSegment new];
        s.start = pos;
        s.end = MIN(total - 1, pos + piece - 1);
        s.received = 0;
        [job.pieces addObject:s];
        pos = s.end + 1;
    }
}

/// 旧的整段任务（或上次退出的任务）按当前分片大小重新切开，先完成的连接可以继续领活
- (void)splitRemaining:(LHJob *)job total:(long long)total {
    if (job.pieces.count == 0) { [self buildPiecesForJob:job]; return; }
    if (total <= 0) { job.singleStream = YES; return; }
    long long piece = [self pieceSizeForTotal:total connections:MAX(1, [LHStore shared].segmentCount)];
    NSMutableArray<LHSegment *> *out = [NSMutableArray array];
    for (LHSegment *p in job.pieces) {
        if (p.end < 0) { job.singleStream = YES; return; }
        if ([p finished]) { [out addObject:p]; continue; }
        long long from = p.start + p.received;
        long long to = p.end;
        if (from > to) { [out addObject:p]; continue; }
        // 已下载部分单独保留，保证总进度不丢
        if (p.received > 0) {
            LHSegment *done = [LHSegment new];
            done.start = p.start;
            done.end = from - 1;
            done.received = from - p.start;
            [out addObject:done];
        }
        long long pos = from;
        while (pos <= to) {
            LHSegment *s = [LHSegment new];
            s.start = pos;
            s.end = MIN(to, pos + piece - 1);
            s.received = 0;
            [out addObject:s];
            pos = s.end + 1;
        }
    }
    job.pieces = out;
    if (out.count == 0) [self buildPiecesForJob:job];
}

- (void)prepareJobForTask:(LHTask *)task resume:(BOOL)resume {
    // schedQueue
    if (!task || task.state != LHTaskStateRunning) return;
    LHJob *old = self.jobs[task.taskId];
    if (old) {
        if (!old.closed && old.active > 0) return;
        [self closeJobFile:old];
        [self.jobs removeObjectForKey:task.taskId];
    }
    [self ensureFileForTask:task];
    if (task.filePath.length == 0) { [self failTask:task message:@"无法创建下载文件"]; return; }

    LHJob *job = [LHJob new];
    job.task = task;
    job.path = task.filePath;
    // 复制一份：主线程可能正在序列化任务，结构性修改只在私有数组上做
    job.pieces = [task.segments mutableCopy] ?: [NSMutableArray array];
    // 远端文件变了（尺寸对不上旧的片边界）：旧进度全部作废，从 0 重来
    if (task.totalSize > 0 && job.pieces.count) {
        for (LHSegment *s in job.pieces) {
            if (s.end < 0 || s.end >= task.totalSize || s.start >= task.totalSize) {
                job.pieces = [NSMutableArray array];
                task.received = 0;
                break;
            }
        }
    }
    job.singleStream = !(task.supportsRange && task.totalSize > 0);
    if (!job.singleStream) [self splitRemaining:job total:task.totalSize];
    if (job.pieces.count == 0) [self buildPiecesForJob:job];
    task.segments = job.pieces;
    if (job.singleStream) {
        LHSegment *s = [LHSegment new];
        s.start = 0; s.end = -1; s.received = 0;
        job.pieces = [@[s] mutableCopy];
        task.segments = job.pieces;
        job.singleStream = YES;
    }

    NSInteger base = MAX(1, MIN((NSInteger)[LHStore shared].segmentCount, 48));
    job.baseTarget = base;
    job.maxTarget = 48;
    NSInteger remaining = 0;
    for (LHSegment *s in job.pieces) if (![s finished]) remaining++;
    job.target = MIN(base, MAX(1, remaining));
    NSInteger suggested = LHInitialConcurrency(task.urlString, task.headers);
    if (suggested > 0) {
        job.calm = YES;
        job.maxTarget = suggested;
        job.baseTarget = MIN(job.baseTarget, suggested);
        job.target = MIN(job.target, suggested);
        LHLogI(@"下载", @"%@ 该平台对并发敏感：先 %ld 线程错峰起跑", task.title, (long)job.target);
    }
    job.cursor = 0;
    job.lastBytes = task.received;
    job.lastAdapt = CACurrentMediaTime();
    job.lastActivity = CACurrentMediaTime();
    job.preempts = 0;
    job.sheds = 0;
    job.lastShed = 0;
    job.ttfb = 0;
    // 续传校验用：探测时记下的 ETag / Last-Modified
    NSDictionary *probeInfo = [self cachedProbeForURL:task.urlString];
    if ([probeInfo[@"validator"] isKindOfClass:NSString.class]) {
        NSString *v = probeInfo[@"validator"];
        job.validator = v.length ? v : nil;
    }

    LHFileWriter *writer = [[LHFileWriter alloc] initWithPath:job.path size:task.totalSize];
    if (!writer) {
        [self failTask:task message:[NSString stringWithFormat:@"无法写入文件（errno %d）", errno]];
        return;
    }
    job.writer = writer;

    long long sum = 0;
    for (LHSegment *s in job.pieces) sum += s.received;
    task.received = sum;
    task.plannedConnections = job.target;
    task.activeConnections = 0;
    self.jobs[task.taskId] = job;
    LHLogI(@"下载", @"开始 %@ · %@ · %ld 线程 · %@ · %@", task.title,
           task.totalSize > 0 ? [LHTools humanSize:task.totalSize] : @"大小未知",
           (long)job.target, task.supportsRange ? @"支持分段" : @"单流",
           [LHLog summaryForURL:task.urlString]);

    [self pumpJob:job];
    dispatch_async(dispatch_get_main_queue(), ^{ [self beginBackgroundGrace]; });
}

#pragma mark - 调度

- (NSInteger)nextPieceIndex:(LHJob *)job {
    NSInteger i = job.cursor;
    while (i < (NSInteger)job.pieces.count) {
        if (![job.pieces[i] finished]) return i;
        i++;
    }
    job.cursor = i;
    return -1;
}

- (BOOL)allPiecesFinished:(LHJob *)job {
    for (LHSegment *s in job.pieces) if (![s finished]) return NO;
    return YES;
}

- (void)pumpJob:(LHJob *)job {
    if (!job || job.closed) return;
    LHTask *task = job.task;
    if (!task || task.state != LHTaskStateRunning) return;
    if (job.target < 1) job.target = 1;
    if (job.maxTarget <= 0) job.maxTarget = 48;
    if (job.target > job.maxTarget) job.target = job.maxTarget;

    NSInteger guard = 0;
    while (job.active < job.target && guard++ < 1024) {
        NSInteger idx = [self nextPieceIndex:job];
        if (idx < 0) break;
        job.cursor = idx + 1;
        if ([job.pieces[idx] finished]) continue;
        // 收敛模式下错峰起连接：一次把 24 个请求砸到同一张签名上，最容易被判成爬虫
        if (![self launchPiece:job index:idx]) break;
    }
    task.activeConnections = job.active;
    task.plannedConnections = job.target;

    if (job.active == 0 && !job.closed) {
        if ([self allPiecesFinished:job]) {
            [self finalizeJob:job];
        }
    }
}

- (BOOL)launchPiece:(LHJob *)job index:(NSInteger)idx {
    LHTask *task = job.task;
    if (!task || job.closed || idx < 0 || idx >= (NSInteger)job.pieces.count) return YES;
    LHSegment *p = job.pieces[idx];
    long long from = job.singleStream ? 0 : (p.start + p.received);
    long long to = job.singleStream ? -1 : p.end;
    if (to >= 0 && from > to) return YES;

    // 收敛模式：相邻连接至少隔 160ms，像正常客户端一样逐个开局
    CFTimeInterval now = CACurrentMediaTime();
    if (job.calm && job.lastLaunch > 0 && now - job.lastLaunch < 0.16) {
        if (!job.staggerScheduled) {
            job.staggerScheduled = YES;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.18 * NSEC_PER_SEC)), self.schedQueue, ^{
                job.staggerScheduled = NO;
                [self pumpJob:job];
            });
        }
        return NO;
    }
    job.lastLaunch = now;

    NSMutableURLRequest *req = [LHHTTP requestWithURL:task.urlString headers:task.headers];
    if (to >= 0) {
        [req setValue:[NSString stringWithFormat:@"bytes=%lld-%lld", from, to] forHTTPHeaderField:@"Range"];
    }
    // 续传时校验远端文件没变：变了服务器会回 200，按单流/重下处理，避免拼出坏文件
    if (job.validator.length && from > 0) {
        [req setValue:job.validator forHTTPHeaderField:@"If-Range"];
    }
    // 不要压缩：二进制媒体被 gzip 只会增加 CPU 与出错概率
    [req setValue:@"identity" forHTTPHeaderField:@"Accept-Encoding"];
    req.timeoutInterval = 25;

    NSURLSessionDataTask *dt = [self.session dataTaskWithRequest:req];
    LHPieceConn *c = [LHPieceConn new];
    c.offset = from;
    c.flushed = from;
    c.pending = [NSMutableData dataWithCapacity:512 * 1024];
    c.remaining = job.singleStream ? LLONG_MAX : (to - from + 1);
    c.pieceIndex = idx;
    c.task = task;
    c.job = job;
    c.startedAt = CACurrentMediaTime();
    c.lastTick = from;
    objc_setAssociatedObject(dt, &kLHConnKey, c, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    dt.taskDescription = task.taskId;

    [job.conns addObject:dt];
    job.active++;
    job.lastActivity = CACurrentMediaTime();
    [dt resume];
    return YES;
}

- (void)retryPiece:(LHJob *)job index:(NSInteger)idx after:(double)delay {
    LHTask *task = job.task;
    if (!task || job.closed) return;
    job.pendingRetries++;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), self.schedQueue, ^{
        job.pendingRetries = MAX(0, job.pendingRetries - 1);
        if (job.closed || task.state != LHTaskStateRunning) return;
        if (job.singleStream) {
            LHSegment *p = job.pieces.firstObject;
            if (p) {
                p.received = 0;
                p.start = 0;
                p.end = -1;
            }
            [job.writer truncateTo:0];
            task.received = 0;
        }
        [self launchPiece:job index:idx];
        [self pumpJob:job];
    });
}

- (void)finalizeJob:(LHJob *)job {
    if (!job || job.closed) return;
    LHTask *task = job.task;
    job.closed = YES;
    [job.conns removeAllObjects];
    [self.jobs removeObjectForKey:task.taskId];
    // 排空已排队的写入再 fsync，finishTask 读到的文件大小才是真实值
    [job.writer finish];
    if (task.totalSize > 0) task.segments = [NSMutableArray array];  // 已完成，指针替换避免与主线程枚举冲突
    LHLogI(@"下载", @"完成 %@ · %@", task.title, [LHTools humanSize:task.received > 0 ? task.received : task.totalSize]);
    [self finishTask:task];
}

- (void)closeJobFile:(LHJob *)job {
    if (!job) return;
    job.closed = YES;
    BOOL hadConns = job.conns.count > 0;
    for (NSURLSessionDataTask *dt in [job.conns copy]) [dt cancel];
    job.active = 0;
    job.target = 0;
    if (!hadConns) {
        [job.writer close];
    } else {
        // 每条连接在 didComplete 里还要把内存里攒的尾巴落盘，等它们回来再关；
        // 5 秒兜底，防止取消回调不来时 fd 一直开着。
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5.0 * NSEC_PER_SEC)), self.schedQueue, ^{
            [job.writer close];
        });
    }
}

- (void)cancelJobForTask:(LHTask *)task {
    if (!task) return;
    NSString *tid = [task.taskId copy];
    dispatch_async(self.schedQueue, ^{
        LHJob *job = self.jobs[tid];
        if (job) {
            [self closeJobFile:job];
            [self.jobs removeObjectForKey:tid];
        }
        task.activeConnections = 0;
    });
    NSString *prefix = [task.taskId stringByAppendingString:@"|"];
    [self.session getAllTasksWithCompletionHandler:^(NSArray<__kindof NSURLSessionTask *> *tasks) {
        for (NSURLSessionTask *t in tasks) {
            if ([t.taskDescription isEqualToString:task.taskId] || [t.taskDescription hasPrefix:prefix]) [t cancel];
        }
    }];
}

- (void)switchToSingleStream:(LHTask *)task {
    // schedQueue
    LHJob *job = self.jobs[task.taskId];
    if (job) {
        [self closeJobFile:job];
        [self.jobs removeObjectForKey:task.taskId];
    }
    task.supportsRange = NO;
    task.segments = [NSMutableArray array];
    // 旧连接还在把尾巴写进同一个文件，等它们收尾再开新流
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), self.schedQueue, ^{
        [self prepareJobForTask:task resume:NO];
    });
}

- (void)adaptiveTick {
    dispatch_async(self.schedQueue, ^{
        LHStore *store = [LHStore shared];
        NSInteger base = MAX(1, MIN((NSInteger)store.segmentCount, 48));
        BOOL smart = store.smartBoost;
        CFTimeInterval now = CACurrentMediaTime();
        for (NSString *tid in [self.jobs allKeys]) {
            LHJob *job = self.jobs[tid];
            LHTask *task = job.task;
            if (!task || task.state != LHTaskStateRunning || job.closed) continue;
            double delta = MAX(0, (double)task.received - job.lastBytes);
            job.lastBytes = task.received;

            // 起步 24 条，网速还在涨就每 2 秒再加 6 条，最多加到 base+24（上限 48）。
            // 多连接限速的网盘上，这一段爬坡决定了能不能吃满带宽。
            // 被风控过的任务有 maxTarget 封顶，不再往上撞。
            if (smart && job.target < job.maxTarget && job.active >= job.target && job.target < 48 && job.target < base + 24) {
                BOOL improving = delta > job.lastSpeed * 1.03 && delta > 512 * 1024;
                job.boostStreak = improving ? job.boostStreak + 1 : 0;
                if (job.boostStreak >= 2) {
                    job.target = MIN(job.maxTarget, MIN(48, MIN(base + 24, job.target + 6)));
                    job.boostStreak = 0;
                    [self pumpJob:job];
                }
            }
            job.lastSpeed = delta;

            // 逐连接测速：给抢占（首字节不来）和剔除（慢连接）提供依据
            NSMutableArray<NSNumber *> *speeds = [NSMutableArray array];
            for (NSURLSessionDataTask *dt in [job.conns copy]) {
                LHPieceConn *c = objc_getAssociatedObject(dt, &kLHConnKey);
                if (!c) continue;
                double d = MAX(0, (double)(c.offset - c.lastTick));
                c.lastTick = c.offset;
                c.speed = c.speed > 0 ? c.speed * 0.45 + d * 0.55 : d;
                c.stalls = (d <= 0 && c.gotFirstByte) ? c.stalls + 1 : 0;
                if (c.gotFirstByte && c.speed > 0) [speeds addObject:@(c.speed)];
            }
            double median = 0;
            if (speeds.count) {
                [speeds sortUsingSelector:@selector(compare:)];
                median = [speeds[speeds.count / 2] doubleValue];
            }

            // ① 首字节迟迟不来：让新连接接管这片（MDM 的 preempt）
            if (!job.singleStream && job.preempts < 24) {
                double grace = job.ttfb > 0 ? MAX(1.2, MIN(4.0, job.ttfb * 6.0)) : 3.0;
                NSInteger kicked = 0;
                for (NSURLSessionDataTask *dt in [job.conns copy]) {
                    if (kicked >= 2) break;
                    LHPieceConn *c = objc_getAssociatedObject(dt, &kLHConnKey);
                    if (!c || c.gotFirstByte || c.preempted || c.shed) continue;
                    if (now - c.startedAt < grace) continue;
                    if ([job.retries[@(c.pieceIndex)] integerValue] >= 2) continue;
                    c.preempted = YES;
                    job.cursor = MIN(job.cursor, MAX(0, c.pieceIndex));
                    job.preempts++;
                    [dt cancel];
                    kicked++;
                }
            }

            // ② 慢连接剔除：低于同批中位数 1/4、剩余还多，就断开重连换个服务端 slot（MDM 的 shed_slow）
            if (!job.singleStream && job.sheds < 40 && median > 0 && now - job.lastShed > 2.0) {
                for (NSURLSessionDataTask *dt in [job.conns copy]) {
                    LHPieceConn *c = objc_getAssociatedObject(dt, &kLHConnKey);
                    if (!c || !c.gotFirstByte || c.shed || c.preempted) continue;
                    if (now - c.startedAt < 3.0) continue;
                    if (c.speed > median / 4.0) continue;
                    if (c.remaining < 1024 * 1024) continue;
                    c.shed = YES;
                    job.lastShed = now;
                    job.sheds++;
                    [dt cancel];
                    break;
                }
            }

            // ③ 中途卡死：8 秒一个字节都没来，踢掉重连（已收到的字节保留）
            if (!job.singleStream && job.sheds < 40 && now - job.lastShed > 2.0) {
                for (NSURLSessionDataTask *dt in [job.conns copy]) {
                    LHPieceConn *c = objc_getAssociatedObject(dt, &kLHConnKey);
                    if (!c || !c.gotFirstByte || c.shed || c.preempted) continue;
                    if (c.stalls < 8) continue;
                    c.shed = YES;
                    job.lastShed = now;
                    job.sheds++;
                    [dt cancel];
                    break;
                }
            }

            // 收敛模式下跑稳了再小幅放线程，别一步回到 24 又被打回 412
            if (job.calm && job.authErrors == 0 && job.maxTarget < 16 &&
                job.target >= job.maxTarget && task.received > 8 * 1024 * 1024) {
                job.maxTarget = MIN(16, job.maxTarget + 4);
                job.target = job.maxTarget;
                job.baseTarget = job.maxTarget;
                LHLogI(@"下载", @"%@ 风控稳定，线程加到 %ld", task.title, (long)job.target);
                [self pumpJob:job];
            }

            // 429/503 打击：降线程并冷却，避免被服务端拉黑
            if (job.errorBurst >= 2 && now - job.lastErrorAt < 6) {
                job.target = MAX(4, MIN(job.target, base));
                job.errorBurst = 0;
                job.lastSpeed = 0;
            }

            // 看门狗：连接全没了但还有未完成分片
            if (job.active == 0 && job.pendingRetries == 0 && !job.closed && now - job.lastActivity > 8) {
                if ([self allPiecesFinished:job]) {
                    [self finalizeJob:job];
                } else {
                    NSInteger idx = [self nextPieceIndex:job];
                    if (idx < 0) {
                        [self failTask:task message:@"连接中断，请点击重试"];
                        [self closeJobFile:job];
                        [self.jobs removeObjectForKey:tid];
                    }
                }
            }
        }
    });
}

#pragma mark - NSURLSession

- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)dataTask didReceiveResponse:(NSURLResponse *)response completionHandler:(void (^)(NSURLSessionResponseDisposition))completionHandler {
    NSHTTPURLResponse *r = (NSHTTPURLResponse *)response;

    // 握手请求：只看状态码，不下载内容
    if ([dataTask.taskDescription isEqualToString:@"__handshake__"]) {
        void (^hb)(NSInteger, long long, BOOL) = objc_getAssociatedObject(dataTask, &kLHHandshakeKey);
        objc_setAssociatedObject(dataTask, &kLHHandshakeKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        NSInteger code = r.statusCode;
        long long size = 0;
        BOOL ranges = NO;
        if (code == 206) {
            NSString *cr = [r valueForHTTPHeaderField:@"Content-Range"];
            NSString *total = [[cr componentsSeparatedByString:@"/"] lastObject];
            size = total.longLongValue;
            ranges = size > 0;
        } else if (code >= 200 && code < 300) {
            size = r.expectedContentLength > 0 ? r.expectedContentLength : [r valueForHTTPHeaderField:@"Content-Length"].longLongValue;
            NSString *ar = [r valueForHTTPHeaderField:@"Accept-Ranges"] ?: @"";
            ranges = [ar.lowercaseString containsString:@"bytes"] && size > 0;
        }
        completionHandler(NSURLSessionResponseCancel);
        dispatch_async(dispatch_get_main_queue(), ^{ if (hb) hb(code, size, ranges); });
        return;
    }

    if ([dataTask.taskDescription isEqualToString:@"__probe__"]) {
        void (^cb)(long long, BOOL, NSString *, NSString *, NSURL *) = objc_getAssociatedObject(dataTask, &kLHProbeKey);
        BOOL ranged = [objc_getAssociatedObject(dataTask, &kLHProbeRangedKey) boolValue];
        long long size = 0;
        BOOL ranges = NO;
        if (r.statusCode == 206) {
            NSString *cr = [r valueForHTTPHeaderField:@"Content-Range"];
            NSString *total = [[cr componentsSeparatedByString:@"/"] lastObject];
            size = total.longLongValue;
            ranges = size > 0;
        } else if (r.statusCode >= 200 && r.statusCode < 400) {
            size = r.expectedContentLength > 0 ? r.expectedContentLength : [r valueForHTTPHeaderField:@"Content-Length"].longLongValue;
            NSString *ar = [r valueForHTTPHeaderField:@"Accept-Ranges"] ?: @"";
            ranges = [ar.lowercaseString containsString:@"bytes"] && size > 0;
        }
        NSString *mime = r.MIMEType ?: [r valueForHTTPHeaderField:@"Content-Type"] ?: @"";
        NSString *name = nil;
        NSString *cd = [r valueForHTTPHeaderField:@"Content-Disposition"];
        if (cd.length) {
            name = [LHTools firstMatch:@"filename\\*\\s*=\\s*(?:UTF-8|utf-8)''([^;]+)" in:cd group:1];
            if (name.length) name = [name stringByRemovingPercentEncoding];
            if (!name.length) name = [LHTools firstMatch:@"filename\\s*=\\s*\"?([^\";]+)" in:cd group:1];
        }
        NSURL *finalURL = r.URL ?: dataTask.currentRequest.URL;
        NSDictionary *headers = objc_getAssociatedObject(dataTask, &kLHProbeHeadersKey);
        if (r.statusCode >= 400) {
            size = 0;   // 错误页的 Content-Length 不是文件大小
            ranges = NO;
            [self invalidateProbeForURL:(dataTask.originalRequest.URL.absoluteString ?: @"")];
            LHLogW(@"下载", @"探测被拒 HTTP %ld %@  %@", (long)r.statusCode,
                   [LHLog summaryForURL:(dataTask.originalRequest.URL.absoluteString ?: @"" )],
                   [LHLog maskedHeaders:headers ?: @{}]);
        } else {
            LHLogD(@"下载", @"探测结果 %ld · %lld 字节 · Range=%@ · %@", (long)r.statusCode, size,
                   ranges ? @"是" : @"否", [LHLog summaryForURL:finalURL.absoluteString]);
        }

        // 结果入缓存：解析阶段预热过的话，点下载时直接命中，不再等探测
        NSString *probeURL = dataTask.originalRequest.URL.absoluteString ?: dataTask.currentRequest.URL.absoluteString ?: @"";
        NSString *validator = [r valueForHTTPHeaderField:@"ETag"] ?: [r valueForHTTPHeaderField:@"Last-Modified"] ?: @"";
        if (probeURL.length && size > 0) {
            [self storeProbe:@{@"size": @(size),
                               @"ranges": @(ranges),
                               @"mime": mime ?: @"",
                               @"name": name ?: @"",
                               @"url": finalURL ?: [NSURL URLWithString:probeURL],
                               @"validator": validator}
                      forURL:probeURL];
        }
        objc_setAssociatedObject(dataTask, &kLHProbeKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(dataTask, &kLHProbeHeadersKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        // 206 的响应体只有 2 字节：让它正常读完，连接会回到 keep-alive 池，下载时直接复用
        completionHandler(r.statusCode == 206 ? NSURLSessionResponseAllow : NSURLSessionResponseCancel);

        // Range 探测被拒（405/400/无长度）时，用普通 GET 再探一次拿 Content-Length
        if (ranged && (r.statusCode >= 400 || size <= 0) &&
            !(r.statusCode == 401 || r.statusCode == 403 || r.statusCode == 410 || r.statusCode == 412)) {
            NSString *retryURL = r.URL.absoluteString ?: dataTask.currentRequest.URL.absoluteString;
            if (retryURL.length && cb) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    [self probeOnce:retryURL headers:headers ?: @{} ranged:NO completion:cb];
                });
            }
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (cb) cb(size, ranges, mime, name, finalURL);
        });
        return;
    }

    LHPieceConn *c = objc_getAssociatedObject(dataTask, &kLHConnKey);
    if (!c) { completionHandler(NSURLSessionResponseAllow); return; }
    LHTask *task = c.task;
    LHJob *job = c.job;
    NSString *rangeHeader = [dataTask.currentRequest valueForHTTPHeaderField:@"Range"];

    // 请求了 Range 却返回 200：要么服务器不支持分段，要么续传的 If-Range 校验失败（文件变了）
    if (r.statusCode == 200 && !job.singleStream && rangeHeader.length) {
        completionHandler(NSURLSessionResponseCancel);
        BOOL changed = (job.validator.length > 0 && task.received > 0);
        dispatch_async(self.schedQueue, ^{
            if (changed) {
                [self invalidateProbeForURL:task.urlString];
                task.segments = [NSMutableArray array];
                task.received = 0;
                LHJob *j = self.jobs[task.taskId];
                if (j) { [self closeJobFile:j]; [self.jobs removeObjectForKey:task.taskId]; }
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), self.schedQueue, ^{
                    [self prepareJobForTask:task resume:NO];
                });
            } else {
                [self switchToSingleStream:task];
            }
        });
        return;
    }

    // 206 的起点必须和我们要的一致，否则写盘会错位
    if (r.statusCode == 206 && rangeHeader.length && !job.singleStream) {
        NSString *cr = [r valueForHTTPHeaderField:@"Content-Range"];
        long long startAt = -1;
        if (cr.length) {
            NSString *span = [[cr componentsSeparatedByString:@" "] lastObject];
            startAt = [[[span componentsSeparatedByString:@"-"] firstObject] longLongValue];
        }
        if (startAt >= 0 && startAt != c.offset) {
            completionHandler(NSURLSessionResponseCancel);
            dispatch_async(self.schedQueue, ^{
                job.cursor = MIN(job.cursor, MAX(0, c.pieceIndex));
            });
            return;
        }
    }

    // 4xx / 5xx 的响应体是错误页，绝不能写进文件：一旦写进去，续传会按已收字节跳过这段，
    // 文件就永久坏了。这里只让响应体进来收一小段给日志，didReceiveData 里直接丢弃。
    if (r.statusCode >= 400) {
        c.httpError = YES;
        c.errorBody = [NSMutableData dataWithCapacity:1024];
        if (r.statusCode == 429 || r.statusCode == 503) {
            dispatch_async(self.schedQueue, ^{
                job.errorBurst++;
                job.lastErrorAt = CACurrentMediaTime();
            });
        }
        completionHandler(NSURLSessionResponseAllow);
        return;
    }
    completionHandler(NSURLSessionResponseAllow);
}

- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)dataTask didReceiveData:(NSData *)data {
    LHPieceConn *c = objc_getAssociatedObject(dataTask, &kLHConnKey);
    if (!c) return;
    LHTask *task = c.task;
    LHJob *job = c.job;
    if (!task || !job || job.closed || task.state != LHTaskStateRunning) return;

    if (c.httpError) {
        if (c.errorBody.length < 2048) [c.errorBody appendData:data];
        return;
    }

    long long n = (long long)data.length;
    if (n <= 0) return;
    if (c.remaining < n) n = c.remaining;
    if (n <= 0) return;

    c.offset += n;
    c.remaining -= n;
    if (!c.gotFirstByte) {
        c.gotFirstByte = YES;
        double first = CACurrentMediaTime() - c.startedAt;
        if (job.ttfb <= 0) job.ttfb = MAX(0.05, first);
    }

    // 攒够 512KB 再落盘：50MB/s 时 pwrite 次数从每秒几百次降到几十次，
    // 代理队列（单线程）不会被写盘小包堵住。
    if (n == (long long)data.length) {
        [c.pending appendData:data];
    } else {
        [c.pending appendData:[data subdataWithRange:NSMakeRange(0, (NSUInteger)n)]];
    }
    if (c.pending.length >= 512 * 1024) {
        [job.writer write:c.pending at:c.flushed];
        c.flushed += (long long)c.pending.length;
        [c.pending setLength:0];
    }

    if (c.pieceIndex >= 0 && c.pieceIndex < (NSInteger)job.pieces.count) {
        LHSegment *p = job.pieces[c.pieceIndex];
        p.received += n;
        long long cap = p.end >= 0 ? (p.end - p.start + 1) : LLONG_MAX;
        if (p.received > cap) p.received = cap;
    }
    task.received += n;
    task.activeConnections = job.active;
    [self notifyThrottled:NO];
    [self scheduleSave];
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)sessionTask didCompleteWithError:(NSError *)error {
    if ([sessionTask.taskDescription isEqualToString:@"__probe__"]) return;
    LHPieceConn *c = objc_getAssociatedObject(sessionTask, &kLHConnKey);
    if (!c) return;
    objc_setAssociatedObject(sessionTask, &kLHConnKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    LHTask *task = c.task;
    LHJob *job = c.job;
    NSInteger idx = c.pieceIndex;
    NSHTTPURLResponse *r = (NSHTTPURLResponse *)sessionTask.response;
    NSInteger status = r.statusCode;
    BOOL httpError = (status >= 400);

    dispatch_async(self.schedQueue, ^{
        [job.conns removeObject:(NSURLSessionDataTask *)sessionTask];
        job.active = MAX(0, job.active - 1);
        task.activeConnections = job.active;

        // 先把这条连接压在内存里的尾巴落盘，再谈分片记账
        if (c.pending.length > 0) {
            [job.writer write:c.pending at:c.flushed];
            c.flushed += (long long)c.pending.length;
            [c.pending setLength:0];
        }

        if (!task) return;
        if (job.closed) {
            // 最后一条连接报告完毕再关文件，保证每段尾巴都落了盘
            if (job.conns.count == 0) [job.writer close];
            return;
        }
        if (task.state != LHTaskStateRunning) return;

        // 被抢占 / 被剔除：不算失败，直接把这片的剩余部分放回队列
        if (c.preempted || c.shed) {
            LHSegment *sp = (idx >= 0 && idx < (NSInteger)job.pieces.count) ? job.pieces[idx] : nil;
            if (sp && c.shed && c.offset > sp.start && c.offset <= sp.end) {
                sp.start = c.offset;   // 已收到的字节保留，从断点续
                sp.received = 0;
                job.cursor = MIN(job.cursor, MAX(0, idx));
            } else if (c.preempted) {
                job.cursor = MIN(job.cursor, MAX(0, idx));
            } else if (sp && [sp finished] && !httpError) {
                [job.retries removeObjectForKey:@(idx)];
            }
            job.lastActivity = CACurrentMediaTime();
            [self pumpJob:job];
            return;
        }

        LHSegment *p = (idx >= 0 && idx < (NSInteger)job.pieces.count) ? job.pieces[idx] : nil;
        BOOL authClass = (status == 401 || status == 403 || status == 410 || status == 412);

        if (httpError) {
            if (authClass) job.authErrors++;
            NSInteger seen = authClass ? job.authErrors : [job.retries[@(idx)] integerValue];
            // 只记前几次和每 10 次，避免 24 条连接把日志刷爆
            if (authClass ? (seen <= 3 || seen % 10 == 0) : (seen <= 1)) {
                NSString *body = LHErrorBodyText(c.errorBody);
                LHLogW(@"下载", @"%@ 分片被拒 HTTP %ld%@%@  %@  body{%@}",
                       task.title, (long)status, authClass ? @"（风控/签名）" : @"",
                       error ? [NSString stringWithFormat:@" · %@", error.localizedDescription] : @"",
                       [LHLog summaryForURL:task.urlString], body.length ? body : @"空");
            }
        }

        if (job.singleStream && !error && !httpError && p) {
            if (p.received <= 0) {
                LHLogE(@"下载", @"%@ 服务器返回空内容（HTTP %ld）", task.title, (long)status);
                [self failTask:task message:@"服务器返回空内容"];
                [self closeJobFile:job];
                [self.jobs removeObjectForKey:task.taskId];
                return;
            }
            p.end = p.start + p.received - 1;   // 单流结束：没有 Range 可对齐，用实际字节数收尾
            task.totalSize = p.received;
        }
        BOOL complete = p && [p finished] && !httpError;

        job.lastActivity = CACurrentMediaTime();
        if (complete && !error) {
            [job.retries removeObjectForKey:@(idx)];
            [self pumpJob:job];
            return;
        }

        // 被拒：连单流 1 条连接都 412，说明不是并发，是签名与 UA/Referer/Cookie 对不上。
        // 顺序是「先换请求头 → 再降速 → 最后重签直链」，前三步都不用用户重新解析。
        if (authClass) {
            job.lastStatus = status;
            if (!job.headerTried && !job.negotiating) {
                job.negotiating = YES;
                [self negotiateHeadersForJob:job];
                return;
            }
            if (!job.calm || job.target > 4) {
                job.calm = YES;
                job.maxTarget = 4;
                job.baseTarget = MIN(job.baseTarget, 4);
                job.target = MAX(1, MIN(job.target, 4));
                job.boostStreak = 0;
                LHLogW(@"下载", @"%@ HTTP %ld：收敛到 4 线程错峰", task.title, (long)status);
            }
            if (job.authErrors >= 4 && !job.refreshed && task.linkRefresher) {
                [self refreshLinkForJob:job piece:idx status:status];
                return;
            }
        }

        NSInteger attempts = [job.retries[@(idx)] integerValue];
        NSInteger maxAttempts = authClass ? 10 : 6;
        if (attempts >= maxAttempts || status == 416) {
            if (status == 416) {
                // 服务器认为范围非法：目标文件可能已变化
                [self invalidateProbeForURL:task.urlString];
                [self failTask:task message:@"文件已变化，请重新解析下载"];
            } else if (authClass) {
                [self failTask:task message:LHAuthFailureText(status)];
            } else {
                [self failTask:task message:(error.localizedDescription.length ? error.localizedDescription : [NSString stringWithFormat:@"连接失败（HTTP %ld）", (long)status])];
            }
            LHLogE(@"下载", @"%@ 放弃：HTTP %ld · 已收 %lld/%lld · %@", task.title, (long)status,
                   task.received, task.totalSize, error.localizedDescription ?: @"-");
            [self closeJobFile:job];
            [self.jobs removeObjectForKey:job.task.taskId];
            return;
        }
        job.retries[@(idx)] = @(attempts + 1);

        // 第一次立刻重试（多半是偶发 RST）；之后 0.5s 起指数退避，封顶 8s
        double delay = (attempts == 0) ? 0.08 : MIN(8.0, 0.5 * pow(2.0, (double)(attempts - 1)));
        if (authClass) delay = MAX(delay, 1.2);
        NSString *retryAfter = [r valueForHTTPHeaderField:@"Retry-After"];
        if (retryAfter.length) {
            double secs = retryAfter.doubleValue;
            if (secs > 0) delay = MIN(30.0, MAX(delay, secs));
        }
        if (status == 429 || status == 503) delay = MAX(delay, 2.0);
        if (httpError && status != 429 && status != 503 && attempts >= 2) delay = MAX(delay, 1.5);
        [self retryPiece:job index:idx after:delay];
    });
}


#pragma mark - 直链重签

/// 401/403/410/412 撞够次数后，请网盘重新签一张直链再续传。
/// 夸克、123 这类平台的签名只活很短一段时间，任务在后台停一会儿就必然过期。
- (void)refreshLinkForJob:(LHJob *)job piece:(NSInteger)idx status:(NSInteger)status {
    LHTask *task = job.task;
    if (!task) return;
    void (^refresher)(void (^)(NSString *, NSDictionary *, NSString *)) = task.linkRefresher;
    if (!refresher) {
        [self retryPiece:job index:idx after:2.0];
        return;
    }
    job.refreshed = YES;
    LHLogI(@"下载", @"%@ 直链可能已过期（HTTP %ld），重新签名…", task.title, (long)status);
    dispatch_async(dispatch_get_main_queue(), ^{
        refresher(^(NSString *url, NSDictionary *headers, NSString *error) {
            dispatch_async(self.schedQueue, ^{
                if (job.closed || task.state != LHTaskStateRunning) return;
                if (url.length == 0) {
                    LHLogW(@"下载", @"%@ 重新签名失败：%@", task.title, error ?: @"空直链");
                    [self retryPiece:job index:idx after:2.5];
                    return;
                }
                NSString *old = task.urlString;
                if (old.length && ![old isEqualToString:url]) [self invalidateProbeForURL:old];
                task.urlString = url;
                if (headers.count) {
                    NSMutableDictionary *h = [task.headers mutableCopy] ?: [NSMutableDictionary dictionary];
                    [h addEntriesFromDictionary:headers];
                    task.headers = h;
                }
                job.validator = nil;
                job.authErrors = 0;
                [job.retries removeAllObjects];   // 换了新签名，重试计数重新算
                job.lastLaunch = 0;
                job.maxTarget = MAX(job.maxTarget, 3);   // 新签名先给 3 条，稳住再说
                job.target = MAX(1, MIN(3, job.baseTarget));
                job.headerTried = NO;                    // 新直链可能换了校验方式，给它重挑一次头
                LHLogI(@"下载", @"%@ 直链已更新，从断点继续（%ld 线程）", task.title, (long)job.target);

                // 探测阶段就被 412 挡掉时，拿到的「大小」可能是错误页的长度（262 B 这种），
                // 一个字节都还没下就更要重探：否则会拿错误页大小当文件大小继续跑
                if (task.totalSize <= 0 || task.received == 0) {
                    LHLogI(@"下载", @"%@ 重新探测文件大小…", task.title);
                    [self closeJobFile:job];
                    [self.jobs removeObjectForKey:task.taskId];
                    [self probe:task.urlString headers:task.headers completion:^(long long size, BOOL ranges, NSString *mime, NSString *name, NSURL *finalURL) {
                        dispatch_async(self.schedQueue, ^{
                            if (task.state != LHTaskStateRunning) return;
                            if (size > 0) {
                                task.totalSize = size;
                                task.supportsRange = ranges;
                            }
                            [self prepareJobForTask:task resume:NO];
                        });
                    }];
                    return;
                }
                [self retryPiece:job index:idx after:0.4];
            });
        });
    });
}

@end
