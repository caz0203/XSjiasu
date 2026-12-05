#import "LHCore.h"
#import "LHSecrets.h"

#pragma mark - 设置存储

// 内置的 GitHub 账号（Personal Access Token）。用户可在「网盘与账号 → GitHub」
// 更换或退出；退出后不会再自动回填。
// 值来自 LHSecrets.h：源码树里默认为空，本机开发时由 LHSecrets.local.h 覆盖。
static NSString *const LHDefaultGithubToken = LH_GITHUB_TOKEN_DEFAULT;

NSString *const LHDownloadDirectoryDidChangeNotification = @"LHDownloadDirectoryDidChangeNotification";

static NSString *LHTrim(NSString *s) {
    return [(s ?: @"") stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

/// 只保留安全的相对路径：去掉空段、"."、".."，最多 4 层
static NSString *LHSanitizeSubdir(NSString *raw) {
    NSString *s = [LHTrim(raw) stringByReplacingOccurrencesOfString:@"\\" withString:@"/"];
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    for (NSString *p in [s componentsSeparatedByString:@"/"]) {
        if (p.length == 0 || [p isEqualToString:@"."] || [p isEqualToString:@".."]) continue;
        [parts addObject:p];
        if (parts.count >= 4) break;
    }
    return [parts componentsJoinedByString:@"/"];
}

@implementation LHStore

+ (LHStore *)shared {
    static LHStore *inst = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [LHStore new]; });
    return inst;
}

- (NSUserDefaults *)d { return NSUserDefaults.standardUserDefaults; }

- (NSInteger)segmentCount {
    NSInteger v = [[self d] integerForKey:@"segmentCount"];
    return v <= 0 ? 24 : MIN(MAX(v, 1), 48);
}
- (void)setSegmentCount:(NSInteger)segmentCount { [[self d] setInteger:segmentCount forKey:@"segmentCount"]; }

- (BOOL)smartBoost {
    if ([[self d] objectForKey:@"smartBoost"] == nil) return YES;
    return [[self d] boolForKey:@"smartBoost"];
}
- (void)setSmartBoost:(BOOL)v { [[self d] setBool:v forKey:@"smartBoost"]; }

- (BOOL)clipboardDetect {
    if ([[self d] objectForKey:@"clipboardDetect"] == nil) return YES;
    return [[self d] boolForKey:@"clipboardDetect"];
}
- (void)setClipboardDetect:(BOOL)v { [[self d] setBool:v forKey:@"clipboardDetect"]; }

- (NSString *)userAgentPreset {
    NSString *s = [[self d] stringForKey:@"uaPreset"];
    return s.length ? s : @"iphone";
}
- (void)setUserAgentPreset:(NSString *)v { [[self d] setObject:v forKey:@"uaPreset"]; }

- (NSString *)customUserAgent {
    return [[self d] stringForKey:@"uaCustom"] ?: @"";
}
- (void)setCustomUserAgent:(NSString *)v { [[self d] setObject:v ?: @"" forKey:@"uaCustom"]; }

- (NSString *)githubToken {
    if ([[self d] boolForKey:@"ghTokenCleared"]) return @"";
    NSString *v = LHTrim([[self d] stringForKey:@"ghToken"]);
    if (v.length) return v;
    // 旧版本单独存在 lh.github.token 里，迁移过来
    NSString *legacy = LHTrim([[self d] stringForKey:@"lh.github.token"]);
    if (legacy.length) return legacy;
    return LHDefaultGithubToken;
}
- (void)setGithubToken:(NSString *)v {
    NSString *t = LHTrim(v);
    if (t.length) {
        [[self d] setObject:t forKey:@"ghToken"];
        [[self d] setBool:NO forKey:@"ghTokenCleared"];
        [[self d] removeObjectForKey:@"lh.github.token"];
    } else {
        [[self d] removeObjectForKey:@"ghToken"];
        [[self d] setBool:YES forKey:@"ghTokenCleared"];
        [[self d] removeObjectForKey:@"ghLogin"];
    }
    [[self d] synchronize];
}

- (NSString *)githubLogin { return [[self d] stringForKey:@"ghLogin"] ?: @""; }
- (void)setGithubLogin:(NSString *)v {
    NSString *s = LHTrim(v);
    if (s.length) [[self d] setObject:s forKey:@"ghLogin"];
    else [[self d] removeObjectForKey:@"ghLogin"];
}

- (NSString *)downloadSubdir {
    if ([[self d] objectForKey:@"downloadSubdir"] == nil) return @"下载";
    return LHSanitizeSubdir([[self d] stringForKey:@"downloadSubdir"]);
}
- (void)setDownloadSubdir:(NSString *)downloadSubdir {
    NSString *s = LHSanitizeSubdir(downloadSubdir);
    [[self d] setObject:s forKey:@"downloadSubdir"];
    [[self d] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:LHDownloadDirectoryDidChangeNotification object:nil];
}

- (NSString *)aria2Endpoint { return [[self d] stringForKey:@"aria2Endpoint"] ?: @""; }
- (void)setAria2Endpoint:(NSString *)v { [[self d] setObject:v ?: @"" forKey:@"aria2Endpoint"]; }

- (NSString *)aria2Secret { return [[self d] stringForKey:@"aria2Secret"] ?: @""; }
- (void)setAria2Secret:(NSString *)v { [[self d] setObject:v ?: @"" forKey:@"aria2Secret"]; }

- (NSString *)rulesURL {
    return [[self d] stringForKey:@"rulesURL"] ?: @"";
}
- (void)setRulesURL:(NSString *)v { [[self d] setObject:v ?: @"" forKey:@"rulesURL"]; }

- (BOOL)sendReferer {
    if ([[self d] objectForKey:@"sendReferer"] == nil) return YES;
    return [[self d] boolForKey:@"sendReferer"];
}
- (void)setSendReferer:(BOOL)v { [[self d] setBool:v forKey:@"sendReferer"]; }

- (BOOL)wifiOnly {
    return [[self d] boolForKey:@"wifiOnly"];
}
- (void)setWifiOnly:(BOOL)v { [[self d] setBool:v forKey:@"wifiOnly"]; }

- (NSMutableArray<NSDictionary *> *)history {
    NSArray *a = [[self d] arrayForKey:@"history"];
    return [a mutableCopy] ?: [NSMutableArray array];
}
- (void)setHistory:(NSMutableArray<NSDictionary *> *)history {
    [[self d] setObject:history forKey:@"history"];
}

- (NSString *)userAgent {
    NSString *preset = self.userAgentPreset;
    if ([preset isEqualToString:@"desktop"]) {
        return @"Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36";
    } else if ([preset isEqualToString:@"android"]) {
        return @"Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36";
    } else if ([preset isEqualToString:@"custom"] && self.customUserAgent.length) {
        return self.customUserAgent;
    }
    return @"Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1";
}

- (void)addHistory:(LHResolvedItem *)item {
    if (item.sourceURL.length == 0) return;
    NSMutableArray *h = self.history;
    NSMutableArray *clean = [NSMutableArray array];
    for (NSDictionary *d in h) if (![d[@"url"] isEqual:item.sourceURL]) [clean addObject:d];
    [clean insertObject:@{@"url": item.sourceURL,
                          @"title": item.title.length ? item.title : item.sourceURL,
                          @"kind": @(item.kind),
                          @"platform": item.platform ?: @"",
                          @"date": [LHTools nowString]} atIndex:0];
    while (clean.count > 20) [clean removeLastObject];
    self.history = clean;
    [self save];
}

- (void)save { [[self d] synchronize]; }

+ (NSString *)documentsPath {
    static NSString *path = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
        path = docs ?: NSTemporaryDirectory();
    });
    return path;
}

#pragma mark 下载目录

static NSURL *LHScopedURL = nil;   // 正在访问的安全作用域目录

+ (void)stopScopedAccess {
    @synchronized (self) {
        if (LHScopedURL) {
            [LHScopedURL stopAccessingSecurityScopedResource];
            LHScopedURL = nil;
        }
    }
}

+ (NSString *)downloadRootPath {
    NSData *bookmark = [[NSUserDefaults standardUserDefaults] dataForKey:@"downloadBookmark"];
    if (bookmark.length) {
        BOOL stale = NO;
        NSError *error = nil;
        NSURL *url = [NSURL URLByResolvingBookmarkData:bookmark
                                              options:NSURLBookmarkResolutionWithoutUI
                                        relativeToURL:nil
                                  bookmarkDataIsStale:&stale
                                                error:&error];
        if (url.isFileURL && url.path.length) {
            @synchronized (self) {
                if (!LHScopedURL || ![LHScopedURL.path isEqualToString:url.path]) {
                    if (LHScopedURL) {
                        [LHScopedURL stopAccessingSecurityScopedResource];
                        LHScopedURL = nil;
                    }
                    // 系统文件夹需要安全作用域授权，授权一次即可在整个进程内读写
                    [url startAccessingSecurityScopedResource];
                    LHScopedURL = url;
                }
            }
            if (stale) {
                NSData *fresh = [url bookmarkDataWithOptions:0
                          includingResourceValuesForKeys:nil
                                           relativeToURL:nil
                                                   error:NULL];
                if (fresh.length) [[NSUserDefaults standardUserDefaults] setObject:fresh forKey:@"downloadBookmark"];
            }
            return url.path;
        }
        // 文件夹被删除 / 授权失效：清掉书签，回到应用内默认目录，避免下载全盘失败
        [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"downloadBookmark"];
        [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"downloadFolderName"];
        [[NSUserDefaults standardUserDefaults] setObject:@"下载" forKey:@"downloadSubdir"];
        [[NSUserDefaults standardUserDefaults] synchronize];
        [self stopScopedAccess];
    }
    return [self documentsPath];
}

+ (BOOL)usesExternalDownloadFolder {
    return [[NSUserDefaults standardUserDefaults] dataForKey:@"downloadBookmark"] != nil;
}

+ (NSString *)externalDownloadFolderName {
    NSString *name = [[NSUserDefaults standardUserDefaults] stringForKey:@"downloadFolderName"];
    if (name.length) return name;
    if ([self usesExternalDownloadFolder]) {
        NSString *p = [self downloadRootPath];
        return p.lastPathComponent.length ? p.lastPathComponent : @"系统文件夹";
    }
    return @"";
}

+ (BOOL)setExternalDownloadFolder:(NSURL *)url error:(NSError **)error {
    if (!url.isFileURL) {
        if (error) *error = [NSError errorWithDomain:@"LHDownloadFolder" code:1
                                           userInfo:@{NSLocalizedDescriptionKey: @"请选择一个文件夹"}];
        return NO;
    }
    BOOL scoped = [url startAccessingSecurityScopedResource];
    // 先确认真的能写，再保存书签；只读位置（例如某些云盘根目录）直接拒绝
    NSString *probe = [url.path stringByAppendingPathComponent:@".filedl_write_test"];
    BOOL writable = [[NSData data] writeToFile:probe atomically:YES];
    if (writable) [[NSFileManager defaultManager] removeItemAtPath:probe error:NULL];
    if (!writable) {
        if (scoped) [url stopAccessingSecurityScopedResource];
        if (error) *error = [NSError errorWithDomain:@"LHDownloadFolder" code:2
                                           userInfo:@{NSLocalizedDescriptionKey: @"这个文件夹不可写，换一个位置试试"}];
        return NO;
    }

    NSError *bookmarkError = nil;
    NSData *bookmark = [url bookmarkDataWithOptions:0
                     includingResourceValuesForKeys:@[NSURLNameKey]
                                      relativeToURL:nil
                                              error:&bookmarkError];
    if (scoped) [url stopAccessingSecurityScopedResource];
    if (!bookmark.length) {
        if (error) *error = bookmarkError ?: [NSError errorWithDomain:@"LHDownloadFolder" code:3
                                                             userInfo:@{NSLocalizedDescriptionKey: @"无法保存这个文件夹的访问权限"}];
        return NO;
    }

    [self stopScopedAccess];
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    [d setObject:bookmark forKey:@"downloadBookmark"];
    [d setObject:(url.lastPathComponent.length ? url.lastPathComponent : @"系统文件夹") forKey:@"downloadFolderName"];
    // 选中系统文件夹后默认直接放根目录，需要分层再手动填子目录
    [d setObject:@"" forKey:@"downloadSubdir"];
    [d synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:LHDownloadDirectoryDidChangeNotification object:nil];
    return YES;
}

+ (void)resetDownloadFolder {
    [self stopScopedAccess];
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    [d removeObjectForKey:@"downloadBookmark"];
    [d removeObjectForKey:@"downloadFolderName"];
    [d setObject:@"下载" forKey:@"downloadSubdir"];
    [d synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:LHDownloadDirectoryDidChangeNotification object:nil];
}

+ (NSString *)downloadsPath {
    NSString *root = [self downloadRootPath];
    NSString *sub = [LHStore shared].downloadSubdir;
    NSString *p = sub.length ? [root stringByAppendingPathComponent:sub] : root;
    if (![[NSFileManager defaultManager] fileExistsAtPath:p]) {
        [[NSFileManager defaultManager] createDirectoryAtPath:p withIntermediateDirectories:YES attributes:nil error:NULL];
    }
    return p;
}

+ (unsigned long long)freeSpaceAtDownloadsPath {
    NSDictionary *attr = [[NSFileManager defaultManager] attributesOfFileSystemForPath:[self downloadsPath] error:NULL];
    return [attr[NSFileSystemFreeSize] unsignedLongLongValue];
}

@end

#pragma mark - HTTP

static NSString *LHFileNameFromDisposition(NSString *value) {
    if (value.length == 0) return nil;
    NSString *star = [LHTools firstMatch:@"filename\\*\\s*=\\s*(?:UTF-8|utf-8)''([^;]+)" in:value group:1];
    if (star.length) {
        NSString *decoded = [star stringByRemovingPercentEncoding];
        return decoded.length ? decoded : star;
    }
    NSString *plain = [LHTools firstMatch:@"filename\\s*=\\s*\"?([^\";]+)\"?" in:value group:1];
    return plain;
}

@implementation LHHTTP

+ (NSURLSession *)session {
    static NSURLSession *s = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration defaultSessionConfiguration];
        cfg.HTTPMaximumConnectionsPerHost = 24;
        cfg.timeoutIntervalForRequest = 45;
        cfg.timeoutIntervalForResource = 86400;
        cfg.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
        cfg.HTTPCookieStorage = [NSHTTPCookieStorage sharedHTTPCookieStorage];
        cfg.HTTPCookieAcceptPolicy = NSHTTPCookieAcceptPolicyAlways;
        cfg.HTTPShouldSetCookies = YES;
        cfg.allowsCellularAccess = YES;
        s = [NSURLSession sessionWithConfiguration:cfg];
    });
    return s;
}

+ (NSDictionary *)browserHeaders {
    return @{@"User-Agent": [LHStore shared].userAgent,
             @"Accept": @"text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
             @"Accept-Language": @"zh-CN,zh;q=0.9,en;q=0.8",
             @"Accept-Encoding": @"identity"};
}

+ (NSDictionary *)mediaHeadersForURL:(NSString *)url {
    NSMutableDictionary *h = [@{} mutableCopy];
    h[@"User-Agent"] = [LHStore shared].userAgent;
    h[@"Accept"] = @"*/*";
    if ([LHStore shared].sendReferer) {
        NSURLComponents *c = [NSURLComponents componentsWithString:url];
        if (c.scheme && c.host) h[@"Referer"] = [NSString stringWithFormat:@"%@://%@/", c.scheme, c.host];
    }
    return h;
}

+ (NSMutableURLRequest *)requestWithURL:(NSString *)url headers:(nullable NSDictionary *)headers {
    NSURL *u = [NSURL URLWithString:url];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:u ?: [NSURL URLWithString:@"about:blank"]];
    NSDictionary *base = [self browserHeaders];
    for (NSString *k in base) [req setValue:base[k] forHTTPHeaderField:k];
    for (NSString *k in headers) [req setValue:headers[k] forHTTPHeaderField:k];
    return req;
}

+ (void)GET:(NSString *)url headers:(nullable NSDictionary *)headers completion:(LHDataBlock)completion {
    NSMutableURLRequest *req = [self requestWithURL:url headers:headers];
    NSURLSessionDataTask *t = [[self session] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{ completion(data, (NSHTTPURLResponse *)resp, error); });
    }];
    [t resume];
}

+ (void)POST:(NSString *)url headers:(nullable NSDictionary *)headers body:(nullable id)json completion:(LHDataBlock)completion {
    NSMutableURLRequest *req = [self requestWithURL:url headers:headers];
    req.HTTPMethod = @"POST";
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    if (json) req.HTTPBody = [NSJSONSerialization dataWithJSONObject:json options:0 error:NULL];
    NSURLSessionDataTask *t = [[self session] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{ completion(data, (NSHTTPURLResponse *)resp, error); });
    }];
    [t resume];
}

+ (void)HEAD:(NSString *)url headers:(nullable NSDictionary *)headers completion:(void (^)(long long, BOOL, NSString *, NSString *, NSURL *, NSInteger))completion {
    NSMutableURLRequest *req = [self requestWithURL:url headers:headers];
    req.HTTPMethod = @"HEAD";
    NSURLSessionDataTask *t = [[self session] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *error) {
        NSHTTPURLResponse *r = (NSHTTPURLResponse *)resp;
        if (!error && r.statusCode > 0 && r.statusCode < 400) {
            long long size = r.expectedContentLength > 0 ? r.expectedContentLength : [r valueForHTTPHeaderField:@"Content-Length"].longLongValue;
            NSString *ar = [r valueForHTTPHeaderField:@"Accept-Ranges"] ?: @"";
            BOOL ranges = [ar.lowercaseString containsString:@"bytes"] || size > 0;
            NSString *mime = r.MIMEType ?: [r valueForHTTPHeaderField:@"Content-Type"];
            NSString *name = LHFileNameFromDisposition([r valueForHTTPHeaderField:@"Content-Disposition"]);
            dispatch_async(dispatch_get_main_queue(), ^{ completion(size, ranges, mime, name, r.URL, r.statusCode); });
            return;
        }
        // 某些站点不支持 HEAD，用 Range GET 探测
        NSMutableURLRequest *probe = [self requestWithURL:url headers:headers];
        [probe setValue:@"bytes=0-1" forHTTPHeaderField:@"Range"];
        NSURLSessionDataTask *pt = [[self session] dataTaskWithRequest:probe completionHandler:^(NSData *d2, NSURLResponse *r2, NSError *e2) {
            NSHTTPURLResponse *rr = (NSHTTPURLResponse *)r2;
            long long size = 0;
            BOOL ranges = NO;
            NSString *cr = [rr valueForHTTPHeaderField:@"Content-Range"];
            if (cr.length) {
                NSString *total = [[cr componentsSeparatedByString:@"/"] lastObject];
                size = total.longLongValue;
                ranges = rr.statusCode == 206;
            } else {
                size = rr.expectedContentLength;
            }
            NSString *mime = rr.MIMEType ?: [rr valueForHTTPHeaderField:@"Content-Type"];
            NSString *name = LHFileNameFromDisposition([rr valueForHTTPHeaderField:@"Content-Disposition"]);
            dispatch_async(dispatch_get_main_queue(), ^{ completion(size, ranges, mime, name, rr.URL ?: (r.URL ?: [NSURL URLWithString:url]), rr.statusCode); });
        }];
        [pt resume];
    }];
    [t resume];
}

+ (void)resolveFinalURL:(NSString *)url headers:(nullable NSDictionary *)headers completion:(void (^)(NSString *, NSString *))completion {
    NSMutableURLRequest *req = [self requestWithURL:url headers:headers];
    NSURLSessionDataTask *t = [[self session] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *error) {
        NSString *final = resp.URL.absoluteString ?: url;
        NSString *body = nil;
        if (data.length) {
            body = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
            if (!body) {
                NSStringEncoding gbk = CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingGB_18030_2000);
                body = [[NSString alloc] initWithData:data encoding:gbk];
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{ completion(final, body); });
    }];
    [t resume];
}

@end

#pragma mark - 规则

@implementation LHRule

- (BOOL)matchesURL:(NSString *)url {
    NSString *host = [NSURLComponents componentsWithString:url].host.lowercaseString;
    if (host.length == 0) return NO;
    for (NSString *pattern in self.hosts) {
        if ([pattern hasPrefix:@"re:"]) {
            NSString *p = [pattern substringFromIndex:3];
            if ([LHTools firstMatch:p in:host group:0 options:NSRegularExpressionCaseInsensitive]) return YES;
        } else {
            NSString *p = pattern.lowercaseString;
            if ([host isEqualToString:p] || [host hasSuffix:[@"." stringByAppendingString:p]]) return YES;
        }
    }
    return NO;
}

@end

@interface LHRuleEngine ()
@property (nonatomic, strong) NSArray<LHRule *> *rules;
@property (nonatomic, assign) NSInteger version;
@property (nonatomic, copy) NSString *updated;
@end

@implementation LHRuleEngine

+ (LHRuleEngine *)shared {
    static LHRuleEngine *inst = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [LHRuleEngine new]; [inst reload]; });
    return inst;
}

- (NSString *)userRulesPath {
    return [[LHStore documentsPath] stringByAppendingPathComponent:@"rules.json"];
}

- (void)reload {
    NSString *path = [self userRulesPath];
    if (![[NSFileManager defaultManager] fileExistsAtPath:path]) {
        NSString *bundled = [[NSBundle mainBundle] pathForResource:@"rules" ofType:@"json"];
        if (bundled) [[NSFileManager defaultManager] copyItemAtPath:bundled toPath:path error:NULL];
    }
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (!data.length) {
        NSString *bundled = [[NSBundle mainBundle] pathForResource:@"rules" ofType:@"json"];
        data = [NSData dataWithContentsOfFile:bundled ?: @""];
    }
    NSDictionary *json = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
    NSArray *arr = [json[@"rules"] isKindOfClass:NSArray.class] ? json[@"rules"] : @[];
    NSMutableArray *list = [NSMutableArray array];
    for (NSDictionary *d in arr) {
        if (![d isKindOfClass:NSDictionary.class]) continue;
        LHRule *r = [LHRule new];
        r.ruleId = d[@"id"] ?: @"";
        r.name = d[@"name"] ?: @"";
        r.kind = d[@"kind"] ?: @"shortvideo";
        r.note = d[@"note"] ?: @"";
        r.follow = d[@"follow"] ? [d[@"follow"] boolValue] : YES;
        r.hosts = [d[@"hosts"] isKindOfClass:NSArray.class] ? d[@"hosts"] : @[];
        r.headers = [d[@"headers"] isKindOfClass:NSDictionary.class] ? d[@"headers"] : @{};
        r.titlePatterns = [d[@"titlePatterns"] isKindOfClass:NSArray.class] ? d[@"titlePatterns"] : @[];
        r.mediaPatterns = [d[@"mediaPatterns"] isKindOfClass:NSArray.class] ? d[@"mediaPatterns"] : @[];
        [list addObject:r];
    }
    self.rules = list;
    self.version = [json[@"version"] integerValue];
    self.updated = json[@"updated"] ?: @"";
}

- (nullable LHRule *)ruleForURL:(NSString *)url {
    for (LHRule *r in self.rules) if ([r matchesURL:url]) return r;
    return nil;
}

- (void)updateFromRemote:(nullable NSString *)url completion:(void (^)(BOOL, NSString *))completion {
    NSString *target = url.length ? url : [LHStore shared].rulesURL;
    if (target.length == 0) { completion(NO, @"未配置规则订阅地址"); return; }
    [LHHTTP GET:target headers:nil completion:^(NSData *data, NSHTTPURLResponse *resp, NSError *error) {
        if (error || !data.length) { completion(NO, error.localizedDescription ?: @"下载规则失败"); return; }
        NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
        if (![json isKindOfClass:NSDictionary.class] || ![json[@"rules"] isKindOfClass:NSArray.class] || ![json[@"rules"] count]) {
            completion(NO, @"规则格式不正确");
            return;
        }
        [data writeToFile:[self userRulesPath] atomically:YES];
        [self reload];
        completion(YES, [NSString stringWithFormat:@"已更新 %lu 条规则（v%ld）", (unsigned long)[json[@"rules"] count], (long)[json[@"version"] integerValue]]);
    }];
}

@end
