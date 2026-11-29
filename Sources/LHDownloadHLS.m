#import "LHDownloadInternal.h"
#import <CommonCrypto/CommonCrypto.h>
#import <fcntl.h>
#import <unistd.h>

static NSData *LHAES128Decrypt(NSData *data, NSData *key, NSData *iv);

@interface LHDownloadManager (HLSPrivate)
- (void)fetchPlaylist:(NSString *)url headers:(NSDictionary *)headers depth:(NSInteger)depth completion:(void (^)(NSString *mediaURL, NSString *text, NSError *err))completion;
- (void)downloadHLS:(LHTask *)task playlistURL:(NSString *)playlistURL text:(NSString *)text;
- (NSString *)resolveURL:(NSString *)rel base:(NSString *)base;
- (NSData *)dataFromHex:(NSString *)hex;
- (void)pumpHLS:(LHTask *)task ctx:(NSMutableDictionary *)ctx;
- (void)fetchHLSSegment:(LHTask *)task ctx:(NSMutableDictionary *)ctx seg:(NSDictionary *)seg index:(NSInteger)index attempt:(NSInteger)attempt;
- (void)mergeHLS:(LHTask *)task ctx:(NSMutableDictionary *)ctx;
@end

@implementation LHDownloadManager (HLS)

- (void)startHLS:(LHTask *)task {
    task.isHLS = YES;
    task.state = LHTaskStateRunning;
    task.activeConnections = 0;
    __weak typeof(self) weakSelf = self;
    [self fetchPlaylist:task.urlString headers:task.headers depth:0 completion:^(NSString *mediaURL, NSString *text, NSError *err) {
        typeof(self) s = weakSelf;
        if (!s) return;
        if (err || text.length == 0) {
            [s failTask:task message:err.localizedDescription ?: @"无法获取播放列表"];
            return;
        }
        if (task.state != LHTaskStateRunning) return;
        [s downloadHLS:task playlistURL:mediaURL text:text];
    }];
}

- (void)fetchPlaylist:(NSString *)url headers:(NSDictionary *)headers depth:(NSInteger)depth completion:(void (^)(NSString *, NSString *, NSError *))completion {
    [LHHTTP GET:url headers:headers completion:^(NSData *data, NSHTTPURLResponse *resp, NSError *error) {
        NSString *text = data.length ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
        if (!text.length) { completion(url, nil, error ?: [NSError errorWithDomain:@"hls" code:1 userInfo:@{NSLocalizedDescriptionKey: @"播放列表为空"}]); return; }
        if ([text containsString:@"#EXT-X-STREAM-INF"] && depth < 2) {
            NSArray *lines = [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet];
            NSString *best = nil; long long bestBW = -1;
            for (NSInteger i = 0; i < (NSInteger)lines.count; i++) {
                NSString *line = [lines[i] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
                if (![line hasPrefix:@"#EXT-X-STREAM-INF"]) continue;
                long long bw = [[LHTools firstMatch:@"BANDWIDTH=(\\d+)" in:line group:1] longLongValue];
                NSString *next = nil;
                for (NSInteger j = i + 1; j < (NSInteger)lines.count; j++) {
                    NSString *cand = [lines[j] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
                    if (cand.length == 0 || [cand hasPrefix:@"#"]) continue;
                    next = cand; break;
                }
                if (next && bw >= bestBW) { bestBW = bw; best = next; }
            }
            if (best.length) {
                NSString *nextURL = [self resolveURL:best base:url];
                [self fetchPlaylist:nextURL headers:headers depth:depth + 1 completion:completion];
                return;
            }
        }
        completion(url, text, nil);
    }];
}

- (NSString *)resolveURL:(NSString *)rel base:(NSString *)base {
    if ([rel hasPrefix:@"http://"] || [rel hasPrefix:@"https://"]) return rel;
    NSURL *b = [NSURL URLWithString:base];
    NSURL *u = [NSURL URLWithString:rel relativeToURL:b];
    return u.absoluteString;
}

- (NSData *)dataFromHex:(NSString *)hex {
    NSMutableData *d = [NSMutableData data];
    NSString *h = hex.length % 2 ? [@"0" stringByAppendingString:hex] : hex;
    for (NSInteger i = 0; i + 1 < (NSInteger)h.length; i += 2) {
        unsigned int b = 0;
        sscanf([[h substringWithRange:NSMakeRange(i, 2)] UTF8String], "%x", &b);
        uint8_t byte = (uint8_t)b;
        [d appendBytes:&byte length:1];
    }
    if (d.length < 16) {
        NSMutableData *pad = [NSMutableData dataWithLength:16];
        [pad replaceBytesInRange:NSMakeRange(16 - d.length, d.length) withBytes:d.bytes];
        return pad;
    }
    return d;
}

- (void)downloadHLS:(LHTask *)task playlistURL:(NSString *)playlistURL text:(NSString *)text {
    NSArray *lines = [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet];
    NSMutableArray *segments = [NSMutableArray array];
    NSString *keyURI = nil;
    NSData *explicitIV = nil;
    NSInteger seq = 0;
    NSString *mapURI = nil;
    for (NSString *raw in lines) {
        NSString *line = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (line.length == 0) continue;
        if ([line hasPrefix:@"#EXT-X-MEDIA-SEQUENCE:"]) {
            seq = [[line substringFromIndex:22] integerValue];
            continue;
        }
        if ([line hasPrefix:@"#EXT-X-KEY:"]) {
            NSString *method = [LHTools firstMatch:@"METHOD=([A-Z0-9-]+)" in:line group:1];
            if ([method isEqualToString:@"NONE"]) { keyURI = nil; explicitIV = nil; }
            else if ([method isEqualToString:@"AES-128"]) {
                keyURI = [LHTools firstMatch:@"URI=\"([^\"]+)\"" in:line group:1];
                NSString *ivHex = [LHTools firstMatch:@"IV=0x([0-9a-fA-F]+)" in:line group:1];
                explicitIV = ivHex.length ? [self dataFromHex:ivHex] : nil;
            }
            continue;
        }
        if ([line hasPrefix:@"#EXT-X-MAP:"]) {
            mapURI = [LHTools firstMatch:@"URI=\"([^\"]+)\"" in:line group:1];
            continue;
        }
        if ([line hasPrefix:@"#"]) continue;
        NSMutableDictionary *d = [@{} mutableCopy];
        d[@"url"] = [self resolveURL:line base:playlistURL];
        d[@"seq"] = @(seq + (NSInteger)segments.count);
        if (keyURI.length) d[@"key"] = [self resolveURL:keyURI base:playlistURL];
        if (explicitIV) d[@"iv"] = explicitIV;
        [segments addObject:d];
    }
    if (segments.count == 0) {
        if ([playlistURL containsString:@".mp4"]) {
            task.isHLS = NO;
            task.urlString = playlistURL;
            [self startTask:task];
            return;
        }
        [self failTask:task message:@"播放列表里没有分片"];
        return;
    }
    task.hlsTotal = segments.count;
    task.hlsDone = 0;
    task.mimeType = @"video/mp2t";
    if (task.fileName.length == 0) task.fileName = [NSString stringWithFormat:@"video-%@.ts", [LHTools nowString]];
    if (![[task.fileName pathExtension].lowercaseString isEqualToString:@"ts"] && ![[task.fileName pathExtension].lowercaseString isEqualToString:@"mp4"]) {
        task.fileName = [task.fileName stringByAppendingPathExtension:@"ts"];
    }
    task.fileName = [LHTools sanitizeFileName:task.fileName];
    if (task.filePath.length == 0) task.filePath = [self uniquePathForName:task.fileName];

    NSString *tmpDir = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"hls-%@", task.taskId]];
    [[NSFileManager defaultManager] removeItemAtPath:tmpDir error:NULL];
    [[NSFileManager defaultManager] createDirectoryAtPath:tmpDir withIntermediateDirectories:YES attributes:nil error:NULL];

    NSMutableDictionary *ctx = [@{} mutableCopy];
    ctx[@"segments"] = segments;
    ctx[@"tmp"] = tmpDir;
    ctx[@"next"] = @0;
    ctx[@"active"] = @0;
    ctx[@"failed"] = @0;
    ctx[@"done"] = @0;
    ctx[@"mapURI"] = mapURI.length ? [self resolveURL:mapURI base:playlistURL] : @"";
    ctx[@"keys"] = [NSMutableDictionary dictionary];
    self.hlsCtx[task.taskId] = ctx;
    [self pumpHLS:task ctx:ctx];
}

- (NSInteger)hlsConcurrency {
    NSInteger base = MAX(6, MIN((NSInteger)[LHStore shared].segmentCount, 16));
    return base;
}

- (void)pumpHLS:(LHTask *)task ctx:(NSMutableDictionary *)ctx {
    if (task.state != LHTaskStateRunning) return;
    NSArray *segments = ctx[@"segments"];
    NSInteger next = [ctx[@"next"] integerValue];
    NSInteger active = [ctx[@"active"] integerValue];
    if (next >= (NSInteger)segments.count && active == 0) {
        [self mergeHLS:task ctx:ctx];
        return;
    }
    NSInteger concurrency = [self hlsConcurrency];
    while (active < concurrency && next < (NSInteger)segments.count) {
        NSDictionary *seg = segments[next];
        ctx[@"next"] = @(next + 1);
        ctx[@"active"] = @(++active);
        task.activeConnections = active;
        [self fetchHLSSegment:task ctx:ctx seg:seg index:next attempt:0];
        next++;
    }
}

- (void)fetchHLSSegment:(LHTask *)task ctx:(NSMutableDictionary *)ctx seg:(NSDictionary *)seg index:(NSInteger)index attempt:(NSInteger)attempt {
    if (task.state != LHTaskStateRunning) return;
    NSString *url = seg[@"url"];
    NSString *keyURL = seg[@"key"];
    NSDictionary *headers = task.headers ?: @{};
    void (^store)(NSData *) = ^(NSData *payload) {
        NSData *out = payload;
        if (keyURL.length) {
            NSData *key = ctx[@"keys"][keyURL];
            if (!key) key = [NSData data];
            NSData *iv = seg[@"iv"];
            if (!iv) {
                NSInteger seq = [seg[@"seq"] integerValue];
                unsigned char buf[16] = {0};
                for (int i = 0; i < 8; i++) buf[15 - i] = (unsigned char)((seq >> (8 * i)) & 0xFF);
                iv = [NSData dataWithBytes:buf length:16];
            }
            out = LHAES128Decrypt(payload, key, iv);
        }
        NSString *path = [ctx[@"tmp"] stringByAppendingPathComponent:[NSString stringWithFormat:@"%05ld.ts", (long)index]];
        [out writeToFile:path options:NSDataWritingAtomic error:NULL];
        NSInteger nowActive = MAX(0, [ctx[@"active"] integerValue] - 1);
        ctx[@"active"] = @(nowActive);
        ctx[@"done"] = @([ctx[@"done"] integerValue] + 1);
        task.hlsDone = MIN([ctx[@"done"] integerValue], task.hlsTotal);
        task.activeConnections = nowActive;
        [self notifyThrottled:NO];
        [self pumpHLS:task ctx:ctx];
    };

    void (^fail)(NSError *) = ^(NSError *err) {
        // 回调来自网络队列，ctx 统一回主线程改
        dispatch_async(dispatch_get_main_queue(), ^{
            if (task.state != LHTaskStateRunning) return;
            if (attempt < 4) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((0.6 + attempt * 0.6) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    if (task.state == LHTaskStateRunning) {
                        [self fetchHLSSegment:task ctx:ctx seg:seg index:index attempt:attempt + 1];
                    }
                });
            } else {
                NSInteger nowActive = MAX(0, [ctx[@"active"] integerValue] - 1);
                ctx[@"active"] = @(nowActive);
                ctx[@"failed"] = @([ctx[@"failed"] integerValue] + 1);
                task.activeConnections = nowActive;
                [self failTask:task message:err.localizedDescription ?: @"分片下载失败"];
            }
        });
    };

    void (^fetchMedia)(void) = ^{
        if (task.state != LHTaskStateRunning) return;
        NSMutableURLRequest *req = [LHHTTP requestWithURL:url headers:headers];
        req.timeoutInterval = 25;
        NSURLSessionDataTask *dt = [self.session dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *error) {
            NSHTTPURLResponse *r = (NSHTTPURLResponse *)resp;
            if (error || r.statusCode >= 400 || data.length == 0) {
                fail(error ?: [NSError errorWithDomain:@"hls" code:2 userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithFormat:@"分片 %ld 获取失败", (long)index]}]);
                return;
            }
            dispatch_async(dispatch_get_main_queue(), ^{ store(data); });
        }];
        dt.taskDescription = task.taskId;
        [dt resume];
    };

    if (keyURL.length && !ctx[@"keys"][keyURL]) {
        NSMutableURLRequest *req = [LHHTTP requestWithURL:keyURL headers:headers];
        NSURLSessionDataTask *dt = [self.session dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *error) {
            NSHTTPURLResponse *r = (NSHTTPURLResponse *)resp;
            if (error || r.statusCode >= 400 || data.length < 16) {
                fail(error ?: [NSError errorWithDomain:@"hls" code:3 userInfo:@{NSLocalizedDescriptionKey: @"密钥获取失败"}]);
                return;
            }
            ctx[@"keys"][keyURL] = data;
            dispatch_async(dispatch_get_main_queue(), ^{ fetchMedia(); });
        }];
        dt.taskDescription = task.taskId;
        [dt resume];
    } else {
        fetchMedia();
    }
}

- (void)mergeHLS:(LHTask *)task ctx:(NSMutableDictionary *)ctx {
    NSString *tmp = ctx[@"tmp"];
    NSInteger total = [ctx[@"done"] integerValue];
    if (total == 0) { [self failTask:task message:@"没有可合并的分片"]; return; }
    [self.hlsCtx removeObjectForKey:task.taskId];
    task.activeConnections = 0;

    NSMutableArray *missing = [NSMutableArray array];
    for (NSInteger i = 0; i < total; i++) {
        NSString *p = [tmp stringByAppendingPathComponent:[NSString stringWithFormat:@"%05ld.ts", (long)i]];
        if (![[NSFileManager defaultManager] fileExistsAtPath:p]) [missing addObject:@(i)];
    }
    if (missing.count > 0) { [self failTask:task message:@"分片不完整，请重试"]; return; }

    NSString *mapURI = ctx[@"mapURI"] ?: @"";
    NSString *outPath = task.filePath;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        int fd = open(outPath.fileSystemRepresentation, O_WRONLY | O_CREAT | O_TRUNC, 0644);
        if (fd < 0) {
            dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf failTask:task message:@"无法写入合并文件"]; });
            return;
        }
        BOOL ok = YES;
        if (mapURI.length) {
            NSData *init = [NSData dataWithContentsOfURL:[NSURL URLWithString:mapURI]];
            if (init.length) {
                const uint8_t *b = init.bytes;
                ssize_t w = write(fd, b, init.length);
                if (w != (ssize_t)init.length) ok = NO;
            }
        }
        for (NSInteger i = 0; ok && i < total; i++) {
            NSString *p = [tmp stringByAppendingPathComponent:[NSString stringWithFormat:@"%05ld.ts", (long)i]];
            NSData *d = [NSData dataWithContentsOfFile:p options:NSDataReadingMappedIfSafe error:NULL];
            if (!d.length) { ok = NO; break; }
            const uint8_t *b = d.bytes;
            long long left = (long long)d.length;
            long long at = 0;
            while (left > 0) {
                ssize_t w = write(fd, b + at, (size_t)left);
                if (w <= 0) { ok = NO; break; }
                left -= w; at += w;
            }
        }
        fsync(fd);
        close(fd);
        [[NSFileManager defaultManager] removeItemAtPath:tmp error:NULL];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (ok) [weakSelf finishTask:task];
            else [weakSelf failTask:task message:@"合并分片失败"];
        });
    });
}

@end

#pragma mark - AES

static NSData *LHAES128Decrypt(NSData *data, NSData *key, NSData *iv) {
    if (data.length == 0) return data;
    if (key.length != 16) return data;
    NSMutableData *ivData = [iv mutableCopy];
    if (ivData.length < 16) [ivData setLength:16];
    size_t outLen = data.length + kCCBlockSizeAES128;
    void *buf = malloc(outLen);
    if (!buf) return data;
    size_t written = 0;
    CCCryptorStatus st = CCCrypt(kCCDecrypt, kCCAlgorithmAES, kCCOptionPKCS7Padding,
                                 key.bytes, kCCKeySizeAES128, ivData.bytes,
                                 data.bytes, data.length, buf, outLen, &written);
    NSData *out = (st == kCCSuccess) ? [NSData dataWithBytes:buf length:written] : data;
    free(buf);
    return out;
}
