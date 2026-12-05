#import "LHDownloadInternal.h"
#import "LHLog.h"

NSString *const LHDownloadDidUpdateNotification = @"LHDownloadDidUpdateNotification";

#pragma mark - 模型

@implementation LHSegment
- (BOOL)finished {
    if (self.end < 0) return NO;
    return self.received >= (self.end - self.start + 1);
}
- (NSDictionary *)dictionary {
    return @{@"start": @(self.start), @"end": @(self.end), @"received": @(self.received)};
}
+ (instancetype)fromDictionary:(NSDictionary *)d {
    LHSegment *s = [LHSegment new];
    s.start = [d[@"start"] longLongValue];
    s.end = [d[@"end"] longLongValue];
    s.received = [d[@"received"] longLongValue];
    return s;
}
@end

@implementation LHPieceConn
@end

@implementation LHJob

- (instancetype)init {
    if (self = [super init]) {
        _pieces = [NSMutableArray array];
        _conns = [NSMutableArray array];
        _retries = [NSMutableDictionary dictionary];
        _cursor = 0;
        _target = 1;
        _baseTarget = 1;
    }
    return self;
}

- (void)dealloc {
    [_writer close];
}

@end

@implementation LHTask

- (instancetype)init {
    if (self = [super init]) {
        _taskId = [[NSUUID UUID] UUIDString];
        _segments = [NSMutableArray array];
        _headers = @{};
        _state = LHTaskStateQueued;
        _createdAt = [NSDate date].timeIntervalSince1970;
        _fileName = @"";
        _title = @"";
        _urlString = @"";
        _mimeType = @"";
        _errorText = @"";
    }
    return self;
}

- (double)progress {
    if (self.state == LHTaskStateDone) return 1.0;
    if (self.isHLS) {
        if (self.hlsTotal <= 0) return 0;
        return MIN(1.0, (double)self.hlsDone / (double)self.hlsTotal);
    }
    if (self.totalSize <= 0) return 0;
    return MIN(0.999, (double)self.received / (double)self.totalSize);
}

- (NSString *)stateText {
    switch (self.state) {
        case LHTaskStateQueued: return @"排队中";
        case LHTaskStateRunning: return self.isHLS ? @"录制中" : @"下载中";
        case LHTaskStatePaused: return @"已暂停";
        case LHTaskStateDone: return @"已完成";
        case LHTaskStateFailed: return @"失败";
    }
    return @"";
}

- (NSString *)detailText {
    if (self.state == LHTaskStateFailed) return self.errorText.length ? self.errorText : @"下载失败";
    if (self.state == LHTaskStateDone) return [NSString stringWithFormat:@"%@ · %@", [LHTools humanSize:self.totalSize > 0 ? self.totalSize : self.received], @"已完成"];
    if (self.state == LHTaskStatePaused) {
        NSString *extra = self.activeConnections > 0 ? @"" : @"";
        return [NSString stringWithFormat:@"%@ / %@%@", [LHTools humanSize:self.received], self.totalSize > 0 ? [LHTools humanSize:self.totalSize] : @"未知", extra];
    }
    if (self.isHLS) {
        return [NSString stringWithFormat:@"%ld/%ld 分片 · %@ · %ld 线程",
                (long)self.hlsDone, (long)self.hlsTotal, [LHTools humanSpeed:self.speed],
                (long)MAX(self.activeConnections, 1)];
    }
    if (self.totalSize > 0) {
        return [NSString stringWithFormat:@"%@ / %@ · %@",
                [LHTools humanSize:self.received], [LHTools humanSize:self.totalSize],
                [LHTools humanSpeed:self.speed]];
    }
    return [NSString stringWithFormat:@"%@ · %@", [LHTools humanSize:self.received], [LHTools humanSpeed:self.speed]];
}

- (NSString *)metaText {
    if (self.state == LHTaskStateRunning) {
        if (self.isHLS) return [NSString stringWithFormat:@"%ld/%ld 分片 · %ld 线程", (long)self.hlsDone, (long)self.hlsTotal, (long)MAX(self.activeConnections, 1)];
        if (self.totalSize > 0) {
            NSTimeInterval eta = self.speed > 0 ? (self.totalSize - self.received) / self.speed : 0;
            return [NSString stringWithFormat:@"%ld 线程 · 剩 %@", (long)MAX(self.activeConnections, 1), [LHTools humanETA:eta]];
        }
        return [NSString stringWithFormat:@"%ld 线程", (long)MAX(self.activeConnections, 1)];
    }
    if (self.state == LHTaskStatePaused) return @"已暂停 · 点击右侧继续";
    if (self.state == LHTaskStateFailed) return @"点击右侧重试";
    return @"";
}

- (NSDictionary *)dictionary {
    NSMutableArray *segs = [NSMutableArray array];
    for (LHSegment *s in self.segments) [segs addObject:[s dictionary]];
    return @{@"taskId": self.taskId ?: @"",
             @"url": self.urlString ?: @"",
             @"title": self.title ?: @"",
             @"fileName": self.fileName ?: @"",
             @"filePath": self.filePath ?: @"",
             @"mime": self.mimeType ?: @"",
             @"state": @(self.state == LHTaskStateRunning ? LHTaskStatePaused : self.state),
             @"total": @(self.totalSize),
             @"received": @(self.received),
             @"hls": @(self.isHLS),
             @"range": @(self.supportsRange),
             @"hlsTotal": @(self.hlsTotal),
             @"hlsDone": @(self.hlsDone),
             @"created": @(self.createdAt),
             @"headers": self.headers ?: @{},
             @"segments": segs};
}

+ (instancetype)fromDictionary:(NSDictionary *)d {
    LHTask *t = [LHTask new];
    t.taskId = d[@"taskId"] ?: [[NSUUID UUID] UUIDString];
    t.urlString = d[@"url"] ?: @"";
    t.title = d[@"title"] ?: @"";
    t.fileName = d[@"fileName"] ?: @"";
    t.filePath = d[@"filePath"] ?: @"";
    t.mimeType = d[@"mime"] ?: @"";
    t.state = [d[@"state"] integerValue];
    if (t.state == LHTaskStateRunning) t.state = LHTaskStatePaused;
    t.totalSize = [d[@"total"] longLongValue];
    t.received = [d[@"received"] longLongValue];
    t.isHLS = [d[@"hls"] boolValue];
    t.supportsRange = [d[@"range"] boolValue];
    t.hlsTotal = [d[@"hlsTotal"] integerValue];
    t.hlsDone = [d[@"hlsDone"] integerValue];
    t.createdAt = [d[@"created"] doubleValue];
    t.headers = [d[@"headers"] isKindOfClass:NSDictionary.class] ? d[@"headers"] : @{};
    for (NSDictionary *sd in d[@"segments"]) {
        if ([sd isKindOfClass:NSDictionary.class]) [t.segments addObject:[LHSegment fromDictionary:sd]];
    }
    return t;
}

@end

#pragma mark - 下载器

@implementation LHDownloadManager

+ (LHDownloadManager *)shared {
    static LHDownloadManager *inst = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [LHDownloadManager new]; [inst setup]; });
    return inst;
}

- (void)setup {
    _mutableTasks = [NSMutableArray array];
    _jobs = [NSMutableDictionary dictionary];
    _hlsCtx = [NSMutableDictionary dictionary];
    _probeCache = [NSMutableDictionary dictionary];
    _schedQueue = dispatch_queue_create("com.xiaoshuai.download.schedule", DISPATCH_QUEUE_SERIAL);
    _ioQueue = dispatch_queue_create("com.xiaoshuai.download.io", DISPATCH_QUEUE_SERIAL);
    _delegateQueue = [NSOperationQueue new];
    _delegateQueue.maxConcurrentOperationCount = 1;
    _delegateQueue.name = @"com.xiaoshuai.download.net";
    _delegateQueue.qualityOfService = NSQualityOfServiceUserInitiated;
    _bgTask = UIBackgroundTaskInvalid;

    NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration defaultSessionConfiguration];
    // 单机 96 连接：48 线程 × 并行文件数，服务端按连接限速时才吃得满带宽
    cfg.HTTPMaximumConnectionsPerHost = 96;
    cfg.timeoutIntervalForRequest = 30;
    cfg.timeoutIntervalForResource = 86400;
    cfg.allowsCellularAccess = ![[LHStore shared] wifiOnly];
    // 关键：下载会话不碰系统 Cookie 仓库。
    // 夸克 / UC 的直链签名把 UA、Referer、Cookie 三者绑在一起，请求多带一个
    // pan.quark.cn 的登录 Cookie（或与手设的那串不一致），CDN 就直接 412。
    // 以前这里用 sharedHTTPCookieStorage + 自动附加，等于每片请求都在改签名。
    cfg.HTTPCookieStorage = nil;
    cfg.HTTPShouldSetCookies = NO;
    cfg.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    cfg.URLCache = nil;
    cfg.waitsForConnectivity = NO;
    _session = [NSURLSession sessionWithConfiguration:cfg delegate:self delegateQueue:_delegateQueue];
    [self loadTasks];
}

- (NSArray<LHTask *> *)tasks { return [_mutableTasks copy]; }

#pragma mark - 预探测缓存

/// 探测结果的有效期：站点直链通常几分钟内不变，过期就重探
static const NSTimeInterval kLHProbeTTL = 300;

- (NSString *)probeKeyForURL:(NSString *)url {
    NSString *key = [url stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return key.length ? key : @"";
}

- (nullable NSDictionary *)cachedProbeForURL:(NSString *)url {
    NSString *key = [self probeKeyForURL:url];
    if (key.length == 0) return nil;
    NSDictionary *hit = nil;
    @synchronized (self.probeCache) { hit = self.probeCache[key]; }
    if (!hit) return nil;
    if ([NSDate date].timeIntervalSince1970 - [hit[@"at"] doubleValue] > kLHProbeTTL) {
        @synchronized (self.probeCache) { [self.probeCache removeObjectForKey:key]; }
        return nil;
    }
    return hit;
}

- (void)storeProbe:(NSDictionary *)info forURL:(NSString *)url {
    NSString *key = [self probeKeyForURL:url];
    if (key.length == 0 || info.count == 0) return;
    NSMutableDictionary *d = [info mutableCopy];
    d[@"at"] = @([NSDate date].timeIntervalSince1970);
    @synchronized (self.probeCache) {
        if (self.probeCache.count > 64) [self.probeCache removeAllObjects];
        self.probeCache[key] = d;
    }
}

- (void)invalidateProbeForURL:(NSString *)url {
    NSString *key = [self probeKeyForURL:url];
    if (key.length == 0) return;
    @synchronized (self.probeCache) { [self.probeCache removeObjectForKey:key]; }
}

- (void)prewarmURL:(NSString *)url headers:(NSDictionary<NSString *,NSString *> *)headers {
    if (url.length == 0) return;
    if ([self cachedProbeForURL:url]) return;
    [self probe:url headers:headers completion:^(long long size, BOOL ranges, NSString *mime, NSString *name, NSURL *finalURL) {
        // 只为把 DNS / TCP / TLS 握好、结果入缓存，回调不需要做事
    }];
}

- (void)probeURL:(NSString *)url
         headers:(NSDictionary<NSString *,NSString *> *)headers
      completion:(void (^)(long long, BOOL, NSString *, NSString *, NSURL *))completion {
    [self probe:url headers:headers completion:completion];
}

- (double)totalSpeed {
    double s = 0;
    for (LHTask *t in self.mutableTasks) if (t.state == LHTaskStateRunning) s += t.speed;
    return s;
}

- (NSInteger)totalConnections {
    NSInteger n = 0;
    for (LHTask *t in self.mutableTasks) if (t.state == LHTaskStateRunning) n += t.activeConnections;
    return n;
}

- (NSString *)tasksFile { return [[LHStore documentsPath] stringByAppendingPathComponent:@"tasks.json"]; }

#pragma mark 持久化

- (void)loadTasks {
    NSData *data = [NSData dataWithContentsOfFile:[self tasksFile]];
    if (!data.length) return;
    NSArray *arr = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![arr isKindOfClass:NSArray.class]) return;
    [_mutableTasks removeAllObjects];
    for (NSDictionary *d in arr) {
        if (![d isKindOfClass:NSDictionary.class]) continue;
        LHTask *t = [LHTask fromDictionary:d];
        if (t.state == LHTaskStateDone && t.filePath.length && ![[NSFileManager defaultManager] fileExistsAtPath:t.filePath]) continue;
        [_mutableTasks addObject:t];
    }
}

- (void)saveNow {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self saveNow]; });
        return;
    }
    self.saveScheduled = NO;
    NSMutableArray *arr = [NSMutableArray array];
    for (LHTask *t in self.mutableTasks) [arr addObject:[t dictionary]];
    NSData *data = [NSJSONSerialization dataWithJSONObject:arr options:0 error:NULL];
    if (data) [data writeToFile:[self tasksFile] atomically:YES];
}

- (void)scheduleSave {
    if (self.saveScheduled) return;
    self.saveScheduled = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self saveNow];
    });
}

- (void)notifyThrottled:(BOOL)force {
    CFTimeInterval now = CACurrentMediaTime();
    if (!force && now - self.lastNotify < 0.22) return;
    self.lastNotify = now;
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:LHDownloadDidUpdateNotification object:nil];
    });
}

#pragma mark 对外操作

- (LHTask *)enqueueURL:(NSString *)url headers:(nullable NSDictionary *)headers title:(nullable NSString *)title fileName:(nullable NSString *)fileName {
    LHTask *t = [LHTask new];
    t.urlString = url;
    t.headers = headers ?: [LHHTTP mediaHeadersForURL:url];
    t.title = title.length ? title : [LHTools fileNameFromURL:url];
    t.fileName = fileName ?: @"";
    t.isHLS = [url.lowercaseString containsString:@".m3u8"];
    LHLogI(@"下载", @"入队 %@ · 头{%@} · %@", t.title,
           [LHLog maskedHeaders:t.headers], [LHLog summaryForURL:url]);
    [self.mutableTasks insertObject:t atIndex:0];
    [self saveNow];
    [self notifyThrottled:YES];
    [self startTask:t];
    return t;
}

- (void)startTask:(LHTask *)task {
    if (!task) return;
    if (task.state == LHTaskStateRunning) return;
    if (task.state == LHTaskStateDone) return;
    task.state = LHTaskStateRunning;
    task.errorText = @"";
    task.activeConnections = 0;
    [self startTicker];
    [self notifyThrottled:YES];

    if (task.isHLS) {
        [self startHLS:task];
        return;
    }
    if (task.segments.count > 0 && task.totalSize > 0) {
        dispatch_async(self.schedQueue, ^{ [self prepareJobForTask:task resume:YES]; });
        return;
    }
    __weak typeof(self) weakSelf = self;
    [self probe:task.urlString headers:task.headers completion:^(long long size, BOOL ranges, NSString *mime, NSString *name, NSURL *finalURL) {
        typeof(self) s = weakSelf;
        if (!s) return;
        if (task.state != LHTaskStateRunning) return;
        task.totalSize = size;
        task.supportsRange = ranges;
        if (mime.length) task.mimeType = mime;
        NSString *fn = task.fileName.length ? task.fileName : (name.length ? name : [LHTools fileNameFromURL:finalURL.absoluteString ?: task.urlString]);
        if (fn.length == 0) fn = [task.urlString containsString:@".m3u8"] ? @"video.ts" : @"download.bin";
        fn = [LHTools sanitizeFileName:fn];
        if ([fn pathExtension].length == 0) {
            NSString *ext = @"bin";
            if ([mime containsString:@"video/mp4"]) ext = @"mp4";
            else if ([mime containsString:@"mpegurl"] || [mime containsString:@"m3u8"]) ext = @"m3u8";
            else if ([mime containsString:@"image/jpeg"]) ext = @"jpg";
            else if ([mime containsString:@"image/png"]) ext = @"png";
            else if ([mime containsString:@"zip"]) ext = @"zip";
            fn = [fn stringByAppendingPathExtension:ext];
        }
        task.fileName = fn;
        task.filePath = [s uniquePathForName:fn];
        [s saveNow];
        dispatch_async(s.schedQueue, ^{
            [s prepareJobForTask:task resume:NO];
        });
    }];
}

- (void)pauseTask:(LHTask *)task {
    if (!task) return;
    task.state = LHTaskStatePaused;
    task.speed = 0;
    task.activeConnections = 0;
    [self cancelJobForTask:task];
    [self saveNow];
    [self notifyThrottled:YES];
}

- (void)resumeTask:(LHTask *)task {
    if (!task) return;
    if (task.state == LHTaskStateDone) return;
    task.state = LHTaskStateRunning;
    task.errorText = @"";
    [self startTicker];
    [self notifyThrottled:YES];
    if (task.isHLS) {
        if (task.hlsDone >= task.hlsTotal && task.hlsTotal > 0) task.state = LHTaskStateDone;
        else [self startHLS:task];
        return;
    }
    // 412 / 403 的错误页只有几百字节，旧版会把它当成文件大小存下来。
    // 这种任务续传时会被 ftruncate 成 262 字节，把已下的内容一起截掉：
    // 一个字节都还没下，就直接作废旧尺寸、清掉探测缓存，重新探一次。
    if (task.received == 0 && task.totalSize > 0 && task.totalSize < 4096) {
        LHLogW(@"下载", @"%@ 记录的大小只有 %lld B，像是错误页，重新探测",
               task.title, task.totalSize);
        task.totalSize = 0;
        task.supportsRange = NO;
        task.segments = [NSMutableArray array];
        [self invalidateProbeForURL:task.urlString];
    }
    if (task.segments.count && task.totalSize > 0) {
        dispatch_async(self.schedQueue, ^{ [self prepareJobForTask:task resume:YES]; });
    } else {
        task.segments = [NSMutableArray array];
        task.received = 0;
        if (task.filePath.length) [[NSFileManager defaultManager] removeItemAtPath:task.filePath error:NULL];
        [self startTask:task];
    }
}

- (void)removeTask:(LHTask *)task deleteFile:(BOOL)deleteFile {
    if (!task) return;
    [self cancelJobForTask:task];
    if (deleteFile && task.filePath.length) [[NSFileManager defaultManager] removeItemAtPath:task.filePath error:NULL];
    [self.mutableTasks removeObject:task];
    [self.hlsCtx removeObjectForKey:task.taskId];
    [self saveNow];
    [self notifyThrottled:YES];
}

- (void)pauseAll {
    for (LHTask *t in [self.mutableTasks copy]) if (t.state == LHTaskStateRunning) [self pauseTask:t];
}

- (void)resumeAll {
    for (LHTask *t in [self.mutableTasks copy]) if (t.state == LHTaskStatePaused || t.state == LHTaskStateFailed) [self resumeTask:t];
}

- (void)clearFinished {
    NSMutableArray *keep = [NSMutableArray array];
    for (LHTask *t in self.mutableTasks) if (t.state != LHTaskStateDone) [keep addObject:t];
    self.mutableTasks = keep;
    [self saveNow];
    [self notifyThrottled:YES];
}

#pragma mark 工具

- (nullable LHTask *)taskWithId:(NSString *)taskId {
    if (!taskId) return nil;
    if (![NSThread isMainThread]) {
        __block LHTask *found = nil;
        dispatch_sync(dispatch_get_main_queue(), ^{ found = [self taskWithId:taskId]; });
        return found;
    }
    for (LHTask *t in self.mutableTasks) if ([t.taskId isEqualToString:taskId]) return t;
    return nil;
}

- (NSString *)uniquePathForName:(NSString *)name {
    NSString *dir = [LHStore downloadsPath];
    NSString *path = [dir stringByAppendingPathComponent:name];
    if (![[NSFileManager defaultManager] fileExistsAtPath:path]) return path;
    NSString *base = [name stringByDeletingPathExtension];
    NSString *ext = [name pathExtension];
    for (int i = 2; i < 999; i++) {
        NSString *candidate = [NSString stringWithFormat:@"%@ (%d)%@", base, i, ext.length ? [@"." stringByAppendingString:ext] : @""];
        NSString *p = [dir stringByAppendingPathComponent:candidate];
        if (![[NSFileManager defaultManager] fileExistsAtPath:p]) return p;
    }
    return [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"%@-%@", [NSUUID UUID].UUIDString, name]];
}

- (void)ensureFileForTask:(LHTask *)task {
    if (task.filePath.length == 0) {
        task.fileName = task.fileName.length ? task.fileName : @"download.bin";
        task.filePath = [self uniquePathForName:task.fileName];
    }
    if (![[NSFileManager defaultManager] fileExistsAtPath:task.filePath]) {
        [[NSFileManager defaultManager] createFileAtPath:task.filePath contents:nil attributes:nil];
    }
}

- (void)failTask:(LHTask *)task message:(NSString *)message {
    task.state = LHTaskStateFailed;
    task.errorText = message.length ? message : @"下载失败";
    task.speed = 0;
    task.activeConnections = 0;
    LHLogE(@"下载", @"任务失败 %@：%@", task.title, task.errorText);
    [self saveNow];
    [self notifyThrottled:YES];
}

- (void)finishTask:(LHTask *)task {
    NSDictionary *attr = [[NSFileManager defaultManager] attributesOfItemAtPath:task.filePath error:NULL];
    long long real = [attr fileSize];
    if (real > 0) {
        task.totalSize = real;
        task.received = real;
    }
    task.state = LHTaskStateDone;
    task.speed = 0;
    task.activeConnections = 0;
    [self saveNow];
    [self notifyThrottled:YES];
    dispatch_async(dispatch_get_main_queue(), ^{
        UINotificationFeedbackGenerator *g = [UINotificationFeedbackGenerator new];
        [g notificationOccurred:UINotificationFeedbackTypeSuccess];
    });
}

#pragma mark 计时

- (void)startTicker {
    if (self.ticker) return;
    __weak typeof(self) weakSelf = self;
    self.ticker = [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *timer) {
        typeof(self) s = weakSelf;
        if (!s) { [timer invalidate]; return; }
        BOOL anyRunning = NO;
        for (LHTask *t in s.mutableTasks) {
            if (t.state == LHTaskStateRunning) {
                anyRunning = YES;
                double delta = (double)t.received - [s lastBytesForTask:t];
                t.speed = t.speed * 0.35 + MAX(delta, 0) * 0.65;
                [s setLastBytes:t.received forTask:t];
            } else {
                t.speed = 0;
                [s setLastBytes:t.received forTask:t];
            }
        }
        [s adaptiveTick];
        [s notifyThrottled:YES];
        if (!anyRunning) {
            [timer invalidate];
            s.ticker = nil;
        }
    }];
}

static NSMutableDictionary<NSString *, NSNumber *> *LHLastBytesMap(void) {
    static NSMutableDictionary *m = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ m = [NSMutableDictionary dictionary]; });
    return m;
}

- (double)lastBytesForTask:(LHTask *)task {
    return [LHLastBytesMap()[task.taskId] doubleValue];
}

- (void)setLastBytes:(long long)bytes forTask:(LHTask *)task {
    LHLastBytesMap()[task.taskId] = @(bytes);
}

- (void)beginBackgroundGrace {
    if (self.bgTask != UIBackgroundTaskInvalid) return;
    __weak typeof(self) weakSelf = self;
    self.bgTask = [UIApplication.sharedApplication beginBackgroundTaskWithName:@"FileDownloader" expirationHandler:^{
        typeof(self) s = weakSelf;
        if (!s) return;
        [s pauseAll];
        if (s.bgTask != UIBackgroundTaskInvalid) {
            [UIApplication.sharedApplication endBackgroundTask:s.bgTask];
            s.bgTask = UIBackgroundTaskInvalid;
        }
    }];
}

@end
