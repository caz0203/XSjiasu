//
//  LHPanKit.m
//  文件下载助手 — 网盘目录浏览与单文件直链
//

#import "LHPanKit.h"
#import "LHLog.h"
#import "LHServices.h"
#import <CommonCrypto/CommonCryptor.h>
#import <zlib.h>

#pragma mark - 模型

@implementation LHPanEntry

- (NSString *)description {
    return [NSString stringWithFormat:@"<%@ %@ %@ %lld>", self.folder ? @"DIR" : @"FILE", self.entryId, self.name, self.size];
}

@end

@implementation LHPanSession

- (instancetype)init {
    if ((self = [super init])) {
        _extra = [NSMutableDictionary dictionary];
        _rootId = @"0";
        _headers = @{};
    }
    return self;
}

@end

#pragma mark - 工具

static NSString *LHPanStr(id v) {
    if ([v isKindOfClass:NSString.class]) return v;
    if ([v isKindOfClass:NSNumber.class]) return [v stringValue];
    return @"";
}

/// 夸克/UC 分享列表里的文件 token：新版叫 share_fid_token，旧版叫 fid_token
static NSString *LHPanFidToken(NSDictionary *raw) {
    if (![raw isKindOfClass:NSDictionary.class]) return @"";
    NSString *t = LHPanStr(raw[@"share_fid_token"]);
    if (!t.length) t = LHPanStr(raw[@"fid_token"]);
    if (!t.length) t = LHPanStr(raw[@"shareFidToken"]);
    return t ?: @"";
}

static long long LHPanLong(id v) {
    if ([v isKindOfClass:NSNumber.class]) return [v longLongValue];
    if ([v isKindOfClass:NSString.class]) return [v longLongValue];
    return 0;
}

static BOOL LHPanBool(id v) {
    if ([v isKindOfClass:NSNumber.class]) return [v boolValue];
    if ([v isKindOfClass:NSString.class]) return [v boolValue] || [v isEqualToString:@"1"];
    return NO;
}

/// 从 JWT 里读 exp。迅雷的 access_token 是标准 JWT，过期后服务端不会降级成
/// 匿名访问，而是整条请求 401；所以必须在发请求前就认出来，不能等撞墙。
static NSDictionary *LHPanJWTPayload(NSString *token) {
    if (![token isKindOfClass:NSString.class]) return nil;
    NSString *t = [token stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if ([t.lowercaseString hasPrefix:@"bearer "]) {
        t = [[t substringFromIndex:7] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    }
    NSArray<NSString *> *parts = [t componentsSeparatedByString:@"."];
    if (parts.count < 2) return nil;
    NSString *payload = parts[1];
    payload = [payload stringByReplacingOccurrencesOfString:@"-" withString:@"+"];
    payload = [payload stringByReplacingOccurrencesOfString:@"_" withString:@"/"];
    while (payload.length % 4 != 0) payload = [payload stringByAppendingString:@"="];
    NSData *data = [[NSData alloc] initWithBase64EncodedString:payload options:0];
    if (data.length == 0) return nil;
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    return [obj isKindOfClass:NSDictionary.class] ? obj : nil;
}

static NSTimeInterval LHPanJWTExpiry(NSString *token) {
    id exp = LHPanJWTPayload(token)[@"exp"];
    if (![exp isKindOfClass:NSNumber.class] && ![exp isKindOfClass:NSString.class]) return 0;
    return [exp doubleValue];
}

/// 签发时间用于推算 token 的真实寿命：迅雷 access_token 只有两小时，
/// 百度能到三十天，用一个固定阈值判断「快过期」必然误伤其中一边。
static NSTimeInterval LHPanJWTIssuedAt(NSString *token) {
    id iat = LHPanJWTPayload(token)[@"iat"];
    if (![iat isKindOfClass:NSNumber.class] && ![iat isKindOfClass:NSString.class]) return 0;
    return [iat doubleValue];
}

/// 单目录翻页上限：100 页 × 每页 100～200 条，足够覆盖正常分享；
/// 主要防某些平台在最后一页仍返回同一个 token 造成死循环。
static const NSInteger kLHPanMaxPages = 100;
static const NSInteger kLHPanMaxItems = 20000;

/// 网盘网页接口统一用桌面 Chrome UA。移动 UA 会被夸克 / UC 302 到 App 推广页。
static NSString * const kLHPanDesktopUA = @"Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36";

/// 夸克 / UC 的客户端 UA。两家的 /file/download 对网页 UA 有额外限制：
/// 夸克直接回 download file size limit，UC 会把直链判成无效签名。
/// 取值与 OpenList drivers/quark_uc/meta.go 一致。
static NSString * const kLHPanQuarkClientUA = @"Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) quark-cloud-drive/2.5.20 Chrome/100.0.4896.160 Electron/18.3.5.4-b478491100 Safari/537.36 Channel/pckk_other_ch";
static NSString * const kLHPanUCClientUA = @"Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) uc-cloud-drive/2.5.20 Chrome/100.0.4896.160 Electron/18.3.5.4-b478491100 Safari/537.36 Channel/pckk_other_ch";

/// 下载直链的请求头必须「继承」取链那一次用的头，而不是重新拼一份。
/// 夸克 / UC 会按当时的 UA + Cookie 签发 download_url；两次读取之间只要
/// __puus 刷新过，重新拼出来的 Cookie 就和签名对不上，CDN 直接 412。
static NSDictionary *LHPanDownloadHeaders(NSDictionary *source, NSString *providerId, NSString *referer, NSString *ua) {
    NSMutableDictionary *h = [NSMutableDictionary dictionary];
    for (NSString *k in @[@"User-Agent", @"Referer", @"Cookie", @"Origin"]) {
        NSString *v = source[k];
        if ([v isKindOfClass:NSString.class] && v.length) h[k] = v;
    }
    if (!h[@"User-Agent"]) h[@"User-Agent"] = ua.length ? ua : kLHPanDesktopUA;
    if (!h[@"Referer"]) h[@"Referer"] = referer;
    if (!h[@"Cookie"]) {
        NSString *c = [LHPanKit cookieForProvider:providerId];
        if (c.length) h[@"Cookie"] = c;
    }
    return h;
}

/// UC 的 ut 参数：AES-128-CBC(UTDID, key=iv="2106f55fd41e800c")，前面加 0x35E9，再 base64。
/// 协议常量来自 OpenList drivers/quark_uc/uc_token.go，仅用于本机生成设备令牌。
static NSString *LHPanUCToken(void) {
    static NSString *token = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
        NSString *utdid = [d stringForKey:@"lh.uc.utdid"];
        if (utdid.length != 24) {
            uint8_t raw[18];
            arc4random_buf(raw, sizeof(raw));
            utdid = [[NSData dataWithBytes:raw length:sizeof(raw)] base64EncodedStringWithOptions:0];
            [d setObject:utdid forKey:@"lh.uc.utdid"];
        }
        NSData *plain = [utdid dataUsingEncoding:NSUTF8StringEncoding];
        NSUInteger pad = 16 - (plain.length % 16);
        NSMutableData *in = [plain mutableCopy];
        uint8_t p = (uint8_t)pad;
        for (NSUInteger i = 0; i < pad; i++) [in appendBytes:&p length:1];

        unsigned char out[64] = {0};
        size_t moved = 0;
        NSData *key = [@"2106f55fd41e800c" dataUsingEncoding:NSUTF8StringEncoding];
        CCCryptorStatus st = CCCrypt(kCCEncrypt, kCCAlgorithmAES, 0,
                                     key.bytes, kCCKeySizeAES128,
                                     key.bytes, in.bytes, in.length,
                                     out, sizeof(out), &moved);
        if (st == kCCSuccess) {
            NSMutableData *all = [NSMutableData dataWithCapacity:moved + 2];
            uint8_t prefix[2] = {0x35, 0xE9};
            [all appendBytes:prefix length:2];
            [all appendBytes:out length:moved];
            token = [all base64EncodedStringWithOptions:0];
        }
    });
    return token ?: @"";
}

/// 把接口原文换成能看懂的说明；看不懂的保留原文，别把信息吞掉。
static NSString *LHPanExplainDownloadError(NSString *provider, NSString *raw) {
    NSString *msg = raw ?: @"";
    NSString *low = msg.lowercaseString;
    if ([low containsString:@"file size limit"] || [low containsString:@"size limit"]) {
        return [NSString stringWithFormat:@"%@：网页端限制大文件下载（接口原文 %@）。已按客户端方式重试仍被拒，可点「浏览器打开」在分享页下载。", provider, msg];
    }
    if ([low containsString:@"space"] && ([low containsString:@"limit"] || [low containsString:@"full"])) {
        return [NSString stringWithFormat:@"%@：你的网盘空间不足，转存失败。清理一些文件或换一个账号再试。", provider];
    }
    return msg.length ? [NSString stringWithFormat:@"%@：%@", provider, msg] : [NSString stringWithFormat:@"%@没有返回直链", provider];
}

/// 分页边界去重：部分平台会把上一页最后一条带到下一页
static void LHPanAppendUnique(NSMutableArray<LHPanEntry *> *acc, NSArray<LHPanEntry *> *items) {
    if (!items.count) return;
    NSMutableSet<NSString *> *seen = [NSMutableSet setWithCapacity:acc.count + items.count];
    for (LHPanEntry *e in acc) {
        if (e.entryId.length) [seen addObject:e.entryId];
    }
    for (LHPanEntry *e in items) {
        if (!e) continue;
        if (e.entryId.length && [seen containsObject:e.entryId]) continue;
        if (e.entryId.length) [seen addObject:e.entryId];
        [acc addObject:e];
    }
}

/// 时间戳 / ISO 串统一成「MM-dd HH:mm」
static NSString *LHPanDate(id v) {
    NSTimeInterval ts = 0;
    if ([v isKindOfClass:NSNumber.class]) {
        ts = [v doubleValue];
    } else if ([v isKindOfClass:NSString.class]) {
        NSString *s = v;
        if ([s containsString:@"T"] || [s containsString:@"-"]) {
            static NSISO8601DateFormatter *iso = nil;
            static dispatch_once_t once;
            dispatch_once(&once, ^{
                iso = [NSISO8601DateFormatter new];
                iso.formatOptions = NSISO8601DateFormatWithInternetDateTime | NSISO8601DateFormatWithFractionalSeconds;
            });
            NSDate *d = [iso dateFromString:s];
            if (!d) {
                iso.formatOptions = NSISO8601DateFormatWithInternetDateTime;
                d = [iso dateFromString:s];
            }
            if (d) return LHPanDate(@(d.timeIntervalSince1970));
            return @"";
        }
        ts = s.doubleValue;
    }
    if (ts <= 0) return @"";
    if (ts > 1e12) ts /= 1000.0;
    static NSDateFormatter *df = nil;
    static dispatch_once_t once2;
    dispatch_once(&once2, ^{
        df = [NSDateFormatter new];
        df.dateFormat = @"MM-dd HH:mm";
    });
    return [df stringFromDate:[NSDate dateWithTimeIntervalSince1970:ts]];
}

/// 统一请求：自动解析 JSON、主线程回调
static void LHPanCall(NSString *method, NSString *url, NSDictionary *headers, id body,
                      void (^done)(NSDictionary *json, NSString *error)) {
    NSMutableURLRequest *req = [LHHTTP requestWithURL:url headers:headers];
    req.HTTPMethod = method;
    req.timeoutInterval = 20;
    if (body) {
        req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:NULL];
        [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    }
    NSURLSessionDataTask *t = [[LHHTTP session] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *error) {
        NSDictionary *json = nil;
        if (data.length) {
            id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
            if ([obj isKindOfClass:NSDictionary.class]) json = obj;
        }
        NSInteger code = [(NSHTTPURLResponse *)resp statusCode];
        // 每个网盘接口都留一条：状态码 / 响应头 / 错误页摘要，定位「取不到直链」时全靠它
        [LHLog httpTag:@"网盘" request:req response:(NSHTTPURLResponse *)resp body:data];
        if (error) {
            LHLogE(@"网盘", @"%@ 请求失败：%@", [LHLog summaryForURL:url], error.localizedDescription);
        } else if (json && [json[@"code"] integerValue] != 0 && code < 400) {
            LHLogW(@"网盘", @"%@ 业务码 %@ · %@", [LHLog summaryForURL:url],
                   json[@"code"], LHPanStr(json[@"message"]) ?: @"");
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (error) { done(nil, error.localizedDescription ?: @"网络错误"); return; }
            // 4xx 带 JSON 时不能当成成功。迅雷的 401 长这样：
            // {"error":"unauthenticated","error_description":"帐号认证失败，请重新登录"}
            // 以前这里直接 done(json, nil)，上层找不到 files，最后只显示「分享状态 未知」。
            if (code >= 400 && json) {
                NSString *msg = LHPanStr(json[@"error_description"]);
                if (!msg.length) msg = LHPanStr(json[@"message"]);
                if (!msg.length) msg = LHPanStr(json[@"error"]);
                if (msg.length) { done(json, msg); return; }
            }
            if (!json) {
                if (code == 401 || code == 403) { done(nil, [NSString stringWithFormat:@"登录态已失效（HTTP %ld），可刷新登录态后重试", (long)code]); return; }
                done(nil, code >= 400 ? [NSString stringWithFormat:@"接口返回 HTTP %ld", (long)code] : @"接口返回异常");
                return;
            }
            done(json, nil);
        });
    }];
    [t resume];
}

/// 迅雷的 OAuth 续期：client_id + grant_type=refresh_token，不需要 client_secret。
/// 参考 gitee.com/tua123/pan-sdk 的 driver/xunlei/token.go 与
/// gopeed-extension-xunlei，网页版就是用这套换票的。
/// 成功时 refresh_token 可能被轮换，必须把新值一起存回去，否则下次续不上。
static void LHPanRefreshXunleiToken(NSString *refreshToken,
                                    void (^done)(NSString *accessToken, NSString *newRefreshToken, NSString *error)) {
    if (refreshToken.length < 8) { done(nil, nil, @"没有 refresh_token"); return; }
    NSDictionary *body = @{@"client_id": @"Xqp0kJBXWhwaTpB6",
                           @"grant_type": @"refresh_token",
                           @"refresh_token": refreshToken};
    NSDictionary *headers = @{@"Content-Type": @"application/json",
                              @"Accept": @"application/json",
                              @"User-Agent": kLHPanDesktopUA};
    LHPanCall(@"POST", @"https://xluser-ssl.xunlei.com/v1/auth/token", headers, body,
              ^(NSDictionary *json, NSString *error) {
        NSString *access = LHPanStr(json[@"access_token"]);
        if (access.length > 8) {
            done(access, LHPanStr(json[@"refresh_token"]), nil);
            return;
        }
        NSString *msg = error.length ? error : LHPanStr(json[@"error_description"]);
        if (msg.length == 0) msg = @"续期接口没有返回 access_token";
        done(nil, nil, msg);
    });
}

/// 从 URL 片段里取密码：?pwd=abcd / #pwd=abcd / 提取码: abcd
static NSString *LHPanPasscode(NSString *url) {
    NSString *pwd = [LHTools queryValue:@"pwd" inURL:url];
    if (pwd.length == 0) pwd = [LHTools queryValue:@"password" inURL:url];
    if (pwd.length == 0) pwd = [LHTools queryValue:@"passcode" inURL:url];
    if (pwd.length == 0) {
        NSRange r = [url rangeOfString:@"#"];
        if (r.location != NSNotFound) {
            NSString *frag = [url substringFromIndex:r.location + 1];
            NSString *v = [LHTools firstMatch:@"(?:pwd|password)=([A-Za-z0-9]+)" in:frag group:1];
            if (v.length) pwd = v;
        }
    }
    return pwd.length ? [pwd stringByRemovingPercentEncoding] : nil;
}

/// 不跟随 302，直接拿 Location（123 云盘下载）
@interface LHPanRedirectCatcher : NSObject <NSURLSessionTaskDelegate>
@property (nonatomic, copy) NSString *location;
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, copy) void (^completion)(NSString *url, NSString *error);
@end

@implementation LHPanRedirectCatcher

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task
willPerformHTTPRedirection:(NSHTTPURLResponse *)response
        newRequest:(NSURLRequest *)request
 completionHandler:(void (^)(NSURLRequest * _Nullable))completionHandler {
    self.location = request.URL.absoluteString;
    completionHandler(nil);   // 不跟随
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    NSString *loc = self.location;
    void (^done)(NSString *, NSString *) = self.completion;
    self.completion = nil;
    [session finishTasksAndInvalidate];
    if (loc.length) { if (done) done(loc, nil); return; }
    if (error) { if (done) done(nil, error.localizedDescription); return; }
    if (done) done(nil, @"无重定向地址");
}

@end

static void LHPanResolveRedirect(NSString *url, NSDictionary *headers, void (^done)(NSString *finalURL, NSString *error)) {
    LHPanRedirectCatcher *catcher = [LHPanRedirectCatcher new];
    catcher.completion = done;
    NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    cfg.timeoutIntervalForRequest = 20;
    NSURLSession *s = [NSURLSession sessionWithConfiguration:cfg delegate:catcher delegateQueue:nil];
    catcher.session = s;
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:url] ?: [NSURL URLWithString:@"about:blank"]];
    for (NSString *k in headers) [req setValue:headers[k] forHTTPHeaderField:k];
    NSURLSessionDataTask *t = [s dataTaskWithRequest:req];
    [t resume];
    // 15 秒兜底
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (catcher.completion) {
            void (^d)(NSString *, NSString *) = catcher.completion;
            catcher.completion = nil;
            if (d) d(url, nil);
            [s invalidateAndCancel];
        } else {
            [s finishTasksAndInvalidate];
        }
    });
}

#pragma mark - 平台基类

@implementation LHPanProvider

+ (NSString *)providerId { return @"base"; }
+ (NSString *)platformName { return @"网盘"; }
+ (BOOL)matches:(NSString *)url { return NO; }
+ (NSString *)passcodeFromURL:(NSString *)url { return LHPanPasscode(url); }

- (void)openShare:(NSString *)url completion:(void (^)(LHPanSession *, NSString *))completion {
    completion(nil, @"暂不支持该网盘");
}

- (void)listFolder:(NSString *)folderId session:(LHPanSession *)session
        completion:(void (^)(NSArray<LHPanEntry *> *, NSString *))completion {
    completion(nil, @"暂不支持该网盘");
}

- (void)resolveDownload:(LHPanEntry *)entry session:(LHPanSession *)session
             completion:(void (^)(NSString *, NSDictionary *, NSString *))completion {
    completion(nil, nil, @"暂不支持该网盘");
}

/// 「只登录一次」的关键：取链前先看登录态。
/// 已过期就等一次静默续期（约 3–7 秒，无弹窗）；只是快过期就后台续，不挡这次点击。
- (void)resolveDownloadFresh:(LHPanEntry *)entry
                     session:(LHPanSession *)session
                  completion:(void (^)(NSString *, NSDictionary *, NSString *))completion {
    [self resolveDownloadFresh:entry session:session renewed:NO completion:completion];
}

- (void)resolveDownloadFresh:(LHPanEntry *)entry
                     session:(LHPanSession *)session
                     renewed:(BOOL)renewed
                  completion:(void (^)(NSString *, NSDictionary *, NSString *))completion {
    NSString *pid = [[self class] providerId];

    // 已过期：先续期再取链，否则一定 401
    if (!renewed && [LHPanKit tokenExpiredForProvider:pid]) {
        [LHPanKit renewCredentialForProvider:pid completion:^(BOOL ok) {
            [self refreshSessionAuth:session];
            [self resolveDownloadFresh:entry session:session renewed:YES completion:completion];
        }];
        return;
    }
    // 只是快到期：后台续，不挡这次点击
    if (!renewed && [LHPanKit credentialExpiringSoonForProvider:pid]) {
        [LHPanKit renewCredentialForProvider:pid completion:nil];
    }

    [self resolveDownload:entry session:session completion:^(NSString *url, NSDictionary *headers, NSString *error) {
        // 其它网盘常见的「登录态失效但没到 exp」：续期一次再重试，用户无感
        if (!renewed && error.length && [LHPanKit isAuthFailureText:error]) {
            LHLogW(@"网盘", @"%@ 取链报登录失效，静默续期后重试：%@", pid, error);
            [LHPanKit renewCredentialForProvider:pid completion:^(BOOL ok) {
                [self refreshSessionAuth:session];
                [self resolveDownloadFresh:entry session:session renewed:YES completion:completion];
            }];
            return;
        }
        completion(url, headers, error);
    }];
}

- (NSString *)loginHintForError:(NSString *)error { return nil; }

/// 进入目录 / 点下载前重读一次 Cookie。
/// 会话是打开分享时建的；用户如果中途才去登录，旧 headers 里没有 Cookie，
/// 就会出现「明明登了，下载还让登录」。这里不重建整个会话，只换鉴权头。
- (void)refreshSessionAuth:(LHPanSession *)session {
    if (!session) return;
    NSString *cookie = [LHPanKit cookieForProvider:session.providerId];
    NSMutableDictionary<NSString *, NSString *> *h = [session.headers mutableCopy] ?: [NSMutableDictionary dictionary];
    if (cookie.length) h[@"Cookie"] = cookie;
    else [h removeObjectForKey:@"Cookie"];
    session.headers = h;
}

@end

#pragma mark - 阿里云盘

@interface LHPanAliyun : LHPanProvider
@end

@implementation LHPanAliyun

+ (NSString *)providerId { return @"aliyun"; }
+ (NSString *)platformName { return @"阿里云盘"; }

+ (BOOL)matches:(NSString *)url {
    NSString *low = url.lowercaseString;
    return [low containsString:@"alipan.com"] || [low containsString:@"aliyundrive.com"];
}

+ (NSDictionary *)apiHeaders {
    NSMutableDictionary *h = [@{@"Content-Type": @"application/json",
                                @"Referer": @"https://www.alipan.com/",
                                @"Origin": @"https://www.alipan.com",
                                @"x-canary": @"client=Android,app=adrive,version=v6.0.0",
                                @"User-Agent": @"Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36",
                                @"Accept": @"application/json, text/plain, */*"} mutableCopy];
    // 登录后带上 Cookie：私密分享与限额表现更好
    NSString *cookie = [LHPanKit cookieForProvider:@"aliyun"];
    if (cookie.length) h[@"Cookie"] = cookie;
    return h;
}

- (void)openShare:(NSString *)url completion:(void (^)(LHPanSession *, NSString *))completion {
    NSString *sid = [LHTools shareTokenInURL:url after:@[@"/s/"]];
    if (sid.length == 0) { completion(nil, @"未识别到阿里云盘分享 ID"); return; }
    // 分享里可能带子目录：/s/xxx/folder/yyy
    NSString *subFolder = [LHTools shareTokenInURL:url after:@[@"/folder/"]];

    LHPanCall(@"POST", @"https://api.alipan.com/adrive/v3/share_link/get_share_by_anonymous",
              [self.class apiHeaders], @{@"share_id": sid}, ^(NSDictionary *json, NSString *error) {
        if (error) { completion(nil, [NSString stringWithFormat:@"阿里云盘：%@", error]); return; }
        if (json[@"code"]) {
            completion(nil, [NSString stringWithFormat:@"阿里云盘：%@", LHPanStr(json[@"message"]) ?: LHPanStr(json[@"code"])]);
            return;
        }
        NSString *token = LHPanStr(json[@"share_token"]);
        NSString *fileId = LHPanStr(json[@"file_id"]);
        BOOL isFile = LHPanBool(json[@"is_file"]);
        if (token.length == 0) { completion(nil, @"阿里云盘分享已失效或需要提取码"); return; }

        LHPanSession *s = [LHPanSession new];
        s.providerId = @"aliyun";
        s.platform = @"阿里云盘";
        s.sourceURL = url;
        s.title = LHPanStr(json[@"share_name"]) ?: LHPanStr(json[@"file_name"]) ?: @"阿里云盘分享";
        NSMutableDictionary *h = [[self.class apiHeaders] mutableCopy];
        h[@"x-share-token"] = token;
        s.headers = h;
        s.extra[@"shareId"] = sid;
        s.extra[@"shareToken"] = token;
        s.extra[@"singleFile"] = @(isFile);
        s.extra[@"singleFileId"] = fileId;
        // 分享根目录优先用接口返回的 file_id（比字面量 root 更稳）
        s.rootId = isFile ? fileId : (subFolder.length ? subFolder : (fileId.length ? fileId : @"root"));
        completion(s, nil);
    });
}

- (void)listFolder:(NSString *)folderId session:(LHPanSession *)s completion:(void (^)(NSArray<LHPanEntry *> *, NSString *))completion {
    NSString *sid = s.extra[@"shareId"] ?: @"";
    NSString *fid = folderId.length ? folderId : @"root";
    NSMutableArray *all = [NSMutableArray array];
    [self listPage:fid shareId:sid session:s marker:nil acc:all completion:completion];
}

- (void)listPage:(NSString *)fid shareId:(NSString *)sid session:(LHPanSession *)s marker:(NSString *)marker
             acc:(NSMutableArray *)acc completion:(void (^)(NSArray<LHPanEntry *> *, NSString *))completion {
    NSMutableDictionary *body = [@{@"share_id": sid,
                                   @"parent_file_id": fid,
                                   @"limit": @200,
                                   @"order_by": @"name",
                                   @"order_direction": @"ASC",
                                   @"image_thumbnail_process": @"image/resize,w_320/format,jpeg",
                                   @"video_thumbnail_process": @"video/snapshot,t_1000,f_jpg,ar_auto,w_320"} mutableCopy];
    if (marker.length) body[@"marker"] = marker;

    LHPanCall(@"POST", @"https://api.alipan.com/adrive/v2/file/list", s.headers, body, ^(NSDictionary *json, NSString *error) {
        if (error) { completion(acc.count ? acc : nil, error); return; }
        if (json[@"code"]) {
            NSString *msg = LHPanStr(json[@"message"]);
            if ([msg containsString:@"ShareLink"] || [msg containsString:@"expired"]) msg = @"分享已过期，请重新获取链接";
            completion(acc.count ? acc : nil, msg.length ? msg : @"列表获取失败");
            return;
        }
        NSArray *items = json[@"items"];
        if ([items isKindOfClass:NSArray.class]) {
            for (NSDictionary *f in items) {
                if (![f isKindOfClass:NSDictionary.class]) continue;
                LHPanEntry *e = [LHPanEntry new];
                e.entryId = LHPanStr(f[@"file_id"]);
                e.parentId = fid;
                e.name = LHPanStr(f[@"name"]);
                e.folder = [LHPanStr(f[@"type"]) isEqualToString:@"folder"];
                e.size = LHPanLong(f[@"size"]);
                NSString *date = LHPanDate(f[@"updated_at"]);
                e.detail = e.folder ? (date.length ? [NSString stringWithFormat:@"文件夹 · %@", date] : @"文件夹")
                                    : [NSString stringWithFormat:@"%@%@", [LHTools humanSize:e.size], date.length ? [NSString stringWithFormat:@" · %@", date] : @""];
                e.raw = f;
                [acc addObject:e];
            }
        }
        NSString *next = LHPanStr(json[@"next_marker"]);
        // 空页说明已经到底：某些分享最后一页仍会给 next_marker
        if (next.length && items.count > 0 && acc.count < kLHPanMaxItems) {
            [self listPage:fid shareId:sid session:s marker:next acc:acc completion:completion];
        } else {
            completion(acc, nil);
        }
    });
}

- (void)resolveDownload:(LHPanEntry *)entry session:(LHPanSession *)s completion:(void (^)(NSString *, NSDictionary *, NSString *))completion {
    NSDictionary *body = @{@"share_id": s.extra[@"shareId"] ?: @"",
                           @"file_id": entry.entryId ?: @"",
                           @"expire_sec": @14400};
    LHPanCall(@"POST", @"https://api.alipan.com/adrive/v2/file/get_download_url", s.headers, body, ^(NSDictionary *json, NSString *error) {
        if (error) { completion(nil, nil, error); return; }
        if (json[@"code"]) { completion(nil, nil, LHPanStr(json[@"message"]) ?: @"取直链失败"); return; }
        NSString *url = LHPanStr(json[@"url"]);
        if (url.length == 0) { completion(nil, nil, @"直链为空，可能是分享方限制了下载"); return; }
        completion(url, LHPanDownloadHeaders(s.headers, @"aliyun", @"https://www.alipan.com/", kLHPanDesktopUA), nil);
    });
}

@end

#pragma mark - 123 云盘

static uint32_t LHPanCRC32(const uint8_t *buf, size_t len) {
    static uint32_t table[256];
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        for (uint32_t i = 0; i < 256; i++) {
            uint32_t c = i;
            for (int k = 0; k < 8; k++) c = (c & 1) ? (0xEDB88320u ^ (c >> 1)) : (c >> 1);
            table[i] = c;
        }
    });
    uint32_t c = 0xFFFFFFFFu;
    for (size_t i = 0; i < len; i++) c = table[(c ^ buf[i]) & 0xFF] ^ (c >> 8);
    return c ^ 0xFFFFFFFFu;
}

@interface LHPan123 : LHPanProvider
@end

@implementation LHPan123

+ (NSString *)providerId { return @"pan123"; }
+ (NSString *)platformName { return @"123 云盘"; }

+ (BOOL)matches:(NSString *)url {
    NSString *low = url.lowercaseString;
    NSArray *hosts = @[@"123pan.com", @"123684.com", @"123865.com", @"123912.com", @"123592.com", @"123pan.cn"];
    for (NSString *h in hosts) if ([low containsString:h]) return YES;
    return NO;
}

/// 照 OpenList drivers/123_share 的 signPath 移植
+ (NSString *)signedURL:(NSString *)path {
    static const char *tbl = "adefghlmyijnopkqrstubcvwsz";
    NSDate *now = [NSDate date];
    NSDateFormatter *df = [NSDateFormatter new];
    df.dateFormat = @"yyyyMMddHHmm";
    df.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:8 * 3600];
    NSString *nowStr = [df stringFromDate:now];
    NSMutableData *mapped = [NSMutableData dataWithLength:nowStr.length];
    uint8_t *mp = mapped.mutableBytes;
    for (NSUInteger i = 0; i < nowStr.length; i++) {
        int d = [nowStr characterAtIndex:i] - '0';
        mp[i] = (uint8_t)tbl[MAX(0, MIN(25, d))];
    }
    uint32_t timeSign = LHPanCRC32(mp, mapped.length);
    NSString *ts = [NSString stringWithFormat:@"%lld", (long long)[now timeIntervalSince1970]];
    NSString *random = [NSString stringWithFormat:@"%d", (int)(1000000 + arc4random_uniform(9000000))];
    NSString *raw = [NSString stringWithFormat:@"%@|%@|%@|web|3|%u", ts, random, path, timeSign];
    uint32_t dataSign = LHPanCRC32((const uint8_t *)raw.UTF8String, strlen(raw.UTF8String));
    return [NSString stringWithFormat:@"%@=%@-%@-%u", @(timeSign), ts, random, dataSign];
}

+ (NSDictionary *)apiHeaders {
    NSMutableDictionary *h = [@{@"platform": @"web",
                                @"app-version": @"3",
                                @"origin": @"https://yun.123pan.com",
                                @"referer": @"https://yun.123pan.com/",
                                @"User-Agent": kLHPanDesktopUA,
                                @"Accept": @"application/json, text/plain, */*"} mutableCopy];
    // 登录后带上 authorToken：匿名也能取小文件直链，登录后限额更高
    NSString *cookie = [LHPanKit cookieForProvider:@"pan123"];
    if (cookie.length) h[@"Cookie"] = cookie;
    return h;
}

- (void)openShare:(NSString *)url completion:(void (^)(LHPanSession *, NSString *))completion {
    NSString *key = [LHTools shareTokenInURL:url after:@[@"/s/", @"/share/"]];
    if (key.length == 0) { completion(nil, @"未识别到 123 云盘分享 ID"); return; }
    NSString *pwd = LHPanPasscode(url) ?: @"";

    LHPanSession *s = [LHPanSession new];
    s.providerId = @"pan123";
    s.platform = @"123 云盘";
    s.sourceURL = url;
    s.title = @"123 云盘分享";
    s.rootId = @"0";
    s.headers = [self.class apiHeaders];
    s.extra[@"shareKey"] = key;
    s.extra[@"sharePwd"] = pwd;

    // 先探一层：既能校验密码，也能确认分享是否存活
    [self listFolder:@"0" session:s completion:^(NSArray<LHPanEntry *> *entries, NSString *error) {
        if (error) { completion(nil, error); return; }
        completion(s, nil);
    }];
}

- (void)listFolder:(NSString *)folderId session:(LHPanSession *)s completion:(void (^)(NSArray<LHPanEntry *> *, NSString *))completion {
    NSString *fid = folderId.length ? folderId : @"0";
    NSString *key = s.extra[@"shareKey"] ?: @"";
    NSString *pwd = s.extra[@"sharePwd"] ?: @"";
    NSMutableArray *all = [NSMutableArray array];
    [self listPage:1 folderId:fid shareKey:key pwd:pwd session:s acc:all completion:completion];
}

- (void)listPage:(NSInteger)page folderId:(NSString *)fid shareKey:(NSString *)key pwd:(NSString *)pwd
         session:(LHPanSession *)s acc:(NSMutableArray *)acc completion:(void (^)(NSArray<LHPanEntry *> *, NSString *))completion {
    NSString *sign = [LHPan123 signedURL:@"/b/api/share/get"];
    NSString *url = [NSString stringWithFormat:
                     @"https://yun.123pan.com/b/api/share/get?limit=100&next=0&orderBy=file_id&orderDirection=desc&parentFileId=%@&Page=%ld&shareKey=%@&SharePwd=%@&%@",
                     fid, (long)page, [LHTools encodeURIComponent:key], [LHTools encodeURIComponent:pwd], sign];
    LHPanCall(@"GET", url, s.headers, nil, ^(NSDictionary *json, NSString *error) {
        if (error) { completion(acc.count ? acc : nil, error); return; }
        NSInteger code = [json[@"code"] integerValue];
        if (code != 0 && code != 200) {
            NSString *msg = LHPanStr(json[@"message"]);
            if (msg.length == 0) msg = code == 401 ? @"分享密码错误或已失效" : [NSString stringWithFormat:@"123 云盘错误 %ld", (long)code];
            completion(acc.count ? acc : nil, msg);
            return;
        }
        NSDictionary *data = json[@"data"];
        NSArray *list = data[@"InfoList"];
        if ([list isKindOfClass:NSArray.class]) {
            for (NSDictionary *f in list) {
                if (![f isKindOfClass:NSDictionary.class]) continue;
                LHPanEntry *e = [LHPanEntry new];
                e.entryId = [NSString stringWithFormat:@"%lld", LHPanLong(f[@"FileId"])];
                e.parentId = fid;
                e.name = LHPanStr(f[@"FileName"]);
                e.folder = ([f[@"Type"] integerValue] == 1);
                e.size = LHPanLong(f[@"Size"]);
                NSString *date = LHPanDate(f[@"UpdateAt"]);
                e.detail = e.folder ? (date.length ? [NSString stringWithFormat:@"文件夹 · %@", date] : @"文件夹")
                                    : [NSString stringWithFormat:@"%@%@", [LHTools humanSize:e.size], date.length ? [NSString stringWithFormat:@" · %@", date] : @""];
                e.raw = f;
                [acc addObject:e];
            }
        }
        // Next 是下一页页码；-1 / 0 / 回退页码都表示没有更多，
        // 必须用「大于当前页」判断，避免最后一页把第 2 页重复拉一遍。
        NSInteger nextPage = [LHPanStr(data[@"Next"]) integerValue];
        if (nextPage > page && page < kLHPanMaxPages && acc.count < kLHPanMaxItems) {
            [self listPage:nextPage folderId:fid shareKey:key pwd:pwd session:s acc:acc completion:completion];
        } else {
            completion(acc, nil);
        }
    });
}

- (void)resolveDownload:(LHPanEntry *)entry session:(LHPanSession *)s completion:(void (^)(NSString *, NSDictionary *, NSString *))completion {
    NSDictionary *body = @{@"shareKey": s.extra[@"shareKey"] ?: @"",
                           @"SharePwd": s.extra[@"sharePwd"] ?: @"",
                           @"etag": LHPanStr(entry.raw[@"Etag"]),
                           @"fileId": @(LHPanLong(entry.entryId)),
                           @"s3keyFlag": LHPanStr(entry.raw[@"S3KeyFlag"]),
                           @"size": @(entry.size)};
    NSString *sign = [LHPan123 signedURL:@"/b/api/share/download/info"];
    NSString *url = [NSString stringWithFormat:@"https://yun.123pan.com/b/api/share/download/info?%@", sign];

    LHPanCall(@"POST", url, s.headers, body, ^(NSDictionary *json, NSString *error) {
        if (error) { completion(nil, nil, error); return; }
        NSInteger code = [json[@"code"] integerValue];
        if (code != 0 && code != 200) {
            completion(nil, nil, LHPanStr(json[@"message"]) ?: @"123 云盘取直链失败");
            return;
        }
        NSString *dl = LHPanStr(json[@"data"][@"DownloadURL"]);
        if (dl.length == 0) { completion(nil, nil, @"直链为空"); return; }

        // DownloadURL 可能把真实地址塞进 params（base64）
        NSString *final = dl;
        NSString *params = [LHTools queryValue:@"params" inURL:dl];
        if (params.length) {
            NSData *raw = [[NSData alloc] initWithBase64EncodedString:params options:0];
            NSString *decoded = raw.length ? [[NSString alloc] initWithData:raw encoding:NSUTF8StringEncoding] : nil;
            if (decoded.length > 8 && [decoded hasPrefix:@"http"]) final = decoded;
        }
        NSDictionary *h = LHPanDownloadHeaders(s.headers, @"pan123", @"https://yun.123pan.com/", kLHPanDesktopUA);
        // 有 302 就用跳转后的地址，没有就用原地址（多数情况直接可下）
        LHPanResolveRedirect(final, h, ^(NSString *real, NSString *err) {
            if (real.length) {
                completion(real, h, nil);
            } else {
                completion(final, h, nil);
            }
        });
    });
}

@end

#pragma mark - 夸克 / UC

@interface LHPanQuark : LHPanProvider
@end

@implementation LHPanQuark

+ (NSString *)providerId { return @"quark"; }
+ (NSString *)platformName { return @"夸克网盘"; }

+ (BOOL)matches:(NSString *)url {
    NSString *low = url.lowercaseString;
    return [low containsString:@"quark.cn"];
}

+ (NSDictionary *)apiHeaders {
    // 从取 stoken、列目录到 file/download 必须保持同一个 UA 和 Cookie：
    // 夸克下发的 download_url 是按这组请求头签名的。
    NSMutableDictionary *h = [@{@"Referer": @"https://pan.quark.cn",
                                @"Origin": @"https://pan.quark.cn",
                                @"Accept": @"application/json, text/plain, */*",
                                @"User-Agent": kLHPanQuarkClientUA} mutableCopy];
    NSString *cookie = [LHPanKit cookieForProvider:@"quark"];
    if (cookie.length) h[@"Cookie"] = cookie;
    return h;
}

- (void)openShare:(NSString *)url completion:(void (^)(LHPanSession *, NSString *))completion {
    NSString *pwdId = [LHTools shareTokenInURL:url after:@[@"/s/"]];
    if (pwdId.length == 0) { completion(nil, @"未识别到夸克分享 ID"); return; }
    NSString *passcode = LHPanPasscode(url) ?: @"";

    NSDictionary *body = @{@"pwd_id": pwdId, @"passcode": passcode};
    LHPanCall(@"POST", @"https://drive-pc.quark.cn/1/clouddrive/share/sharepage/token?pr=ucpro&fr=pc&uc_param_str=",
              [self.class apiHeaders], body, ^(NSDictionary *json, NSString *error) {
        if (error) { completion(nil, [NSString stringWithFormat:@"夸克：%@", error]); return; }
        if ([json[@"status"] integerValue] >= 400 || [json[@"code"] integerValue] != 0) {
            NSString *msg = LHPanStr(json[@"message"]);
            if ([msg containsString:@"passcode"] || [json[@"code"] integerValue] == 41008) msg = @"提取码错误";
            completion(nil, msg.length ? [NSString stringWithFormat:@"夸克：%@", msg] : @"夸克分享已失效");
            return;
        }
        NSString *stoken = LHPanStr(json[@"data"][@"stoken"]);
        if (stoken.length == 0) { completion(nil, @"夸克：未拿到 stoken"); return; }

        LHPanSession *s = [LHPanSession new];
        s.providerId = @"quark";
        s.platform = @"夸克网盘";
        s.sourceURL = url;
        s.title = LHPanStr(json[@"data"][@"title"]) ?: @"夸克网盘分享";
        s.rootId = @"0";
        s.headers = [self.class apiHeaders];
        s.extra[@"pwdId"] = pwdId;
        s.extra[@"stoken"] = stoken;
        s.extra[@"passcode"] = passcode;
        completion(s, nil);
    });
}

- (void)listFolder:(NSString *)folderId session:(LHPanSession *)s completion:(void (^)(NSArray<LHPanEntry *> *, NSString *))completion {
    NSString *fid = folderId.length ? folderId : @"0";
    NSString *pwdId = s.extra[@"pwdId"] ?: @"";
    NSString *stoken = s.extra[@"stoken"] ?: @"";
    NSMutableArray *all = [NSMutableArray array];
    [self listPage:1 folderId:fid pwdId:pwdId stoken:stoken session:s acc:all completion:completion];
}

- (void)listPage:(NSInteger)page folderId:(NSString *)fid pwdId:(NSString *)pwdId stoken:(NSString *)stoken
         session:(LHPanSession *)s acc:(NSMutableArray *)acc completion:(void (^)(NSArray<LHPanEntry *> *, NSString *))completion {
    NSString *url = [NSString stringWithFormat:
                     @"https://drive-pc.quark.cn/1/clouddrive/share/sharepage/detail?pr=ucpro&fr=pc&pwd_id=%@&stoken=%@&pdir_fid=%@&force=0&_page=%ld&_size=100&_fetch_banner=0&_fetch_share=0&_fetch_total=1&_sort=file_type:asc,file_name:asc",
                     pwdId, [LHTools encodeURIComponent:stoken], fid, (long)page];
    LHPanCall(@"GET", url, s.headers, nil, ^(NSDictionary *json, NSString *error) {
        if (error) { completion(acc.count ? acc : nil, error); return; }
        if ([json[@"code"] integerValue] != 0) {
            completion(acc.count ? acc : nil, LHPanStr(json[@"message"]) ?: @"夸克列表获取失败");
            return;
        }
        NSDictionary *data = json[@"data"];
        NSArray *list = data[@"list"];
        if ([list isKindOfClass:NSArray.class]) {
            for (NSDictionary *f in list) {
                if (![f isKindOfClass:NSDictionary.class]) continue;
                LHPanEntry *e = [LHPanEntry new];
                e.entryId = LHPanStr(f[@"fid"]);
                e.parentId = fid;
                e.name = LHPanStr(f[@"file_name"]);
                e.folder = LHPanBool(f[@"dir"]);
                e.size = LHPanLong(f[@"size"]);
                NSString *date = LHPanDate(f[@"updated_at"]);
                e.detail = e.folder ? (date.length ? [NSString stringWithFormat:@"文件夹 · %@", date] : @"文件夹")
                                    : [NSString stringWithFormat:@"%@%@", [LHTools humanSize:e.size], date.length ? [NSString stringWithFormat:@" · %@", date] : @""];
                e.raw = f;
                [acc addObject:e];
            }
        }
        NSDictionary *meta = [data[@"metadata"] isKindOfClass:NSDictionary.class] ? data[@"metadata"] : nil;
        NSInteger total = [meta[@"_total"] integerValue];
        // _total 缺失时按「整页」判断，不能只拉第一页
        BOOL more = total > 0 ? (acc.count < total) : (list.count >= 100);
        if (more && list.count > 0 && page < kLHPanMaxPages && acc.count < kLHPanMaxItems) {
            [self listPage:page + 1 folderId:fid pwdId:pwdId stoken:stoken session:s acc:acc completion:completion];
        } else {
            completion(acc, nil);
        }
    });
}

- (void)resolveDownload:(LHPanEntry *)entry session:(LHPanSession *)s completion:(void (^)(NSString *, NSDictionary *, NSString *))completion {
    NSString *cookie = [LHPanKit cookieForProvider:@"quark"];
    if (cookie.length == 0) {
        // 无登录态：新版接口基本不给直链，先试一次，失败给明确引导
        NSString *url = @"https://drive-pc.quark.cn/1/clouddrive/share/sharepage/download?pr=ucpro&fr=pc&uc_param_str=";
        NSDictionary *body = @{@"fids": @[entry.entryId ?: @""],
                               @"fids_token": @[LHPanFidToken(entry.raw)],
                               @"pwd_id": s.extra[@"pwdId"] ?: @"",
                               @"stoken": s.extra[@"stoken"] ?: @""};
        LHPanCall(@"POST", url, s.headers, body, ^(NSDictionary *json, NSString *error) {
            NSArray *arr = json[@"data"];
            NSString *dl = ([arr isKindOfClass:NSArray.class] && arr.count) ? LHPanStr(arr[0][@"download_url"]) : @"";
            if (dl.length) {
                completion(dl, LHPanDownloadHeaders(s.headers, @"quark", @"https://pan.quark.cn", kLHPanQuarkClientUA), nil);
            } else {
                completion(nil, nil, @"夸克匿名直链已关闭。请到「设置 → 网盘账号」填入选登录后的 Cookie（含 __pus / __puus），App 会自动转存再取直链。");
            }
        });
        return;
    }

    // 有 Cookie：转存到自己的网盘 → 轮询任务 → 取直链
    NSString *saveURL = @"https://drive-pc.quark.cn/1/clouddrive/share/sharepage/save?pr=ucpro&fr=pc&uc_param_str=";
    NSDictionary *saveBody = @{@"fid_list": @[entry.entryId ?: @""],
                               @"fid_token_list": @[LHPanFidToken(entry.raw)],
                               @"to_pdir_fid": @"0",
                               @"pwd_id": s.extra[@"pwdId"] ?: @"",
                               @"stoken": s.extra[@"stoken"] ?: @"",
                               @"pdir_fid": @"0",
                               @"scene": @"link"};
    LHPanCall(@"POST", saveURL, s.headers, saveBody, ^(NSDictionary *json, NSString *error) {
        if (error) { completion(nil, nil, error); return; }
        if ([json[@"code"] integerValue] != 0) {
            NSString *msg = LHPanStr(json[@"message"]);
            if ([msg containsString:@"file size limit"]) {
                completion(nil, nil, LHPanExplainDownloadError(@"夸克", msg));
            } else {
                completion(nil, nil, msg.length ? [NSString stringWithFormat:@"夸克转存失败：%@", msg] : @"转存失败（登录态可能已过期）");
            }
            return;
        }
        NSString *taskId = LHPanStr(json[@"data"][@"task_id"]);
        if (taskId.length == 0) { completion(nil, nil, @"转存任务创建失败"); return; }
        [self pollTask:taskId attempt:0 session:s entry:entry completion:completion];
    });
}

- (void)pollTask:(NSString *)taskId attempt:(NSInteger)attempt session:(LHPanSession *)s
             entry:(LHPanEntry *)entry
      completion:(void (^)(NSString *, NSDictionary *, NSString *))completion {
    if (attempt > 12) { completion(nil, nil, @"转存超时，请稍后重试"); return; }
    NSString *url = [NSString stringWithFormat:@"https://drive-pc.quark.cn/1/clouddrive/task?pr=ucpro&fr=pc&task_id=%@&retry_index=%ld", taskId, (long)attempt];
    LHPanCall(@"GET", url, s.headers, nil, ^(NSDictionary *json, NSString *error) {
        if (error) { completion(nil, nil, [NSString stringWithFormat:@"夸克转存查询失败：%@", error]); return; }
        NSInteger code = [json[@"code"] integerValue];
        if (code == 401 || code == 403 || code == 31001) {
            completion(nil, nil, @"夸克登录态已失效，请刷新登录态后重试");
            return;
        }
        NSDictionary *data = json[@"data"];
        NSArray *fids = data[@"save_as"][@"save_as_top_fids"];
        if ([fids isKindOfClass:NSArray.class] && fids.count) {
            [self downloadSavedFid:LHPanStr(fids.firstObject) session:s entry:entry completion:completion];
            return;
        }
        NSInteger status = [data[@"status"] integerValue];
        // status=2 是任务结束。没有 save_as 通常是对应文件已存在，
        // 以前这里继续轮询十几次，最后只给一句「转存超时」。
        if (status == 2) {
            completion(nil, nil, @"夸克已受理转存，但没有返回新文件（可能已存在同名文件）。请到夸克网盘确认后再下载。");
            return;
        }
        if (code != 0) {
            completion(nil, nil, LHPanStr(json[@"message"]) ?: @"夸克转存任务异常");
            return;
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self pollTask:taskId attempt:attempt + 1 session:s entry:entry completion:completion];
        });
    });
}

- (void)downloadSavedFid:(NSString *)fid session:(LHPanSession *)s entry:(LHPanEntry *)entry
              completion:(void (^)(NSString *, NSDictionary *, NSString *))completion {
    NSString *url = @"https://drive-pc.quark.cn/1/clouddrive/file/download?pr=ucpro&fr=pc&uc_param_str=";
    // 这里的头必须和 apiHeaders 完全一致（客户端 UA + 同一串 Cookie），
    // 换回浏览器 UA 会被夸克回 download file size limit。
    NSDictionary *headers = [self.class apiHeaders];
    LHPanCall(@"POST", url, headers, @{@"fids": @[fid ?: @""]}, ^(NSDictionary *json, NSString *error) {
        if (error) { completion(nil, nil, [NSString stringWithFormat:@"夸克：%@", error]); return; }
        NSArray *arr = json[@"data"];
        NSString *dl = ([arr isKindOfClass:NSArray.class] && arr.count) ? LHPanStr(arr[0][@"download_url"]) : @"";
        if (dl.length == 0) {
            NSString *msg = LHPanStr(json[@"message"]);
            // 客户端 UA 也被拒时，再走一次分享直链接口：它按分享侧签名，
            // 不走「我的网盘文件」那条限额，能救回一部分大文件。
            if ([msg.lowercaseString containsString:@"size limit"] && entry.entryId.length) {
                [self shareDirectDownload:entry session:s completion:completion];
                return;
            }
            completion(nil, nil, LHPanExplainDownloadError(@"夸克", msg));
            return;
        }
        completion(dl, LHPanDownloadHeaders(headers, @"quark", @"https://pan.quark.cn", kLHPanQuarkClientUA), nil);
    });
}

/// 兜底：直接用分享页的 download 接口取直链（不依赖转存后的 fid）
- (void)shareDirectDownload:(LHPanEntry *)entry session:(LHPanSession *)s
                 completion:(void (^)(NSString *, NSDictionary *, NSString *))completion {
    NSString *url = @"https://drive-pc.quark.cn/1/clouddrive/share/sharepage/download?pr=ucpro&fr=pc&uc_param_str=";
    NSDictionary *body = @{@"fids": @[entry.entryId ?: @""],
                           @"fids_token": @[LHPanFidToken(entry.raw)],
                           @"pwd_id": s.extra[@"pwdId"] ?: @"",
                           @"stoken": s.extra[@"stoken"] ?: @""};
    NSDictionary *headers = [self.class apiHeaders];
    LHPanCall(@"POST", url, headers, body, ^(NSDictionary *json, NSString *error) {
        if (error) { completion(nil, nil, [NSString stringWithFormat:@"夸克：%@", error]); return; }
        NSArray *arr = json[@"data"];
        NSString *dl = ([arr isKindOfClass:NSArray.class] && arr.count) ? LHPanStr(arr[0][@"download_url"]) : @"";
        if (dl.length == 0) {
            completion(nil, nil, LHPanExplainDownloadError(@"夸克", LHPanStr(json[@"message"]) ?: @"直链为空"));
            return;
        }
        completion(dl, LHPanDownloadHeaders(headers, @"quark", @"https://pan.quark.cn", kLHPanQuarkClientUA), nil);
    });
}

- (NSString *)loginHintForError:(NSString *)error {
    if ([error containsString:@"Cookie"] || [error containsString:@"匿名直链"] || [error containsString:@"转存"]) {
        return @"夸克网盘：到「设置 → 网盘账号 → 夸克 / UC」点一下登录，登完再试即可。";
    }
    return nil;
}

@end

#pragma mark - 百度网盘

@interface LHPanBaidu : LHPanProvider
@end

@implementation LHPanBaidu

+ (NSString *)providerId { return @"baidu"; }
+ (NSString *)platformName { return @"百度网盘"; }

+ (BOOL)matches:(NSString *)url {
    NSString *low = url.lowercaseString;
    return [low containsString:@"pan.baidu.com"] || [low containsString:@"yun.baidu.com"];
}

+ (NSDictionary *)apiHeaders {
    NSMutableDictionary *h = [@{@"Referer": @"https://pan.baidu.com/",
                                @"User-Agent": @"Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36",
                                @"Accept": @"application/json, text/plain, */*"} mutableCopy];
    NSString *cookie = [LHPanKit cookieForProvider:@"baidu"];
    if (cookie.length) h[@"Cookie"] = cookie;
    return h;
}

- (void)openShare:(NSString *)url completion:(void (^)(LHPanSession *, NSString *))completion {
    NSString *shortURL = [LHTools shareTokenInURL:url after:@[@"/s/"]];
    if (shortURL.length == 0) { completion(nil, @"未识别到百度网盘分享 ID"); return; }
    // 先按匿名试一次：公开分享的目录接口有时不需要登录；
    // 只有接口明确回「未登录」时才引导登录，别一上来就把人挡在门外。
    // 取 uk / shareid：页面里 yunData.setData 有一段 JSON
    NSString *page = [NSString stringWithFormat:@"https://pan.baidu.com/s/%@", shortURL];
    LHPanCall(@"GET", page, [self.class apiHeaders], nil, ^(NSDictionary *json, NSString *error) {
        // 页面是 HTML，解析失败属正常；改用 share/init 接口
        [self initShare:shortURL session:nil completion:completion];
    });
}

- (void)initShare:(NSString *)shortURL session:(id)unused completion:(void (^)(LHPanSession *, NSString *))completion {
    NSString *url = [NSString stringWithFormat:@"https://pan.baidu.com/api/shorturlinit?shorturl=%@&web=1", shortURL];
    LHPanCall(@"GET", url, [self.class apiHeaders], nil, ^(NSDictionary *json, NSString *error) {
        NSInteger errCode = [json[@"errno"] integerValue];
        if (errCode != 0) {
            if (errCode == -9) {
                completion(nil, @"百度网盘：提取码错误或分享已失效");
                return;
            }
            BOOL logged = [LHPanKit cookieForProvider:@"baidu"].length > 0;
            completion(nil, logged
                       ? @"百度网盘：分享初始化失败，登录态可能已过期，到「设置 → 网盘账号」重新登录再试。"
                       : @"百度网盘：这个分享需要登录后才能读取目录。到「设置 → 网盘账号 → 百度网盘」登录一次再试。");
            return;
        }
        LHPanSession *s = [LHPanSession new];
        s.providerId = @"baidu";
        s.platform = @"百度网盘";
        s.sourceURL = [NSString stringWithFormat:@"https://pan.baidu.com/s/%@", shortURL];
        s.title = LHPanStr(json[@"title"]) ?: @"百度网盘分享";
        s.rootId = @"/";
        s.headers = [self.class apiHeaders];
        s.extra[@"shortURL"] = shortURL;
        s.extra[@"shareid"] = json[@"shareid"] ?: @0;
        s.extra[@"uk"] = json[@"uk"] ?: @0;
        s.extra[@"sekey"] = LHPanStr(json[@"sekey"]);
        completion(s, nil);
    });
}

- (void)listFolder:(NSString *)folderId session:(LHPanSession *)s completion:(void (^)(NSArray<LHPanEntry *> *, NSString *))completion {
    NSString *dir = folderId.length ? folderId : (s.rootId.length ? s.rootId : @"/");
    [self listPage:1 folderId:dir session:s acc:[NSMutableArray array] completion:completion];
}

/// 百度的 share/list 每页最多 100 条，之前写死 page=1，超过 100 个文件的
/// 文件夹只能看到第一页。这里按整页条数翻到最后一页。
- (void)listPage:(NSInteger)page folderId:(NSString *)dir session:(LHPanSession *)s
             acc:(NSMutableArray *)acc completion:(void (^)(NSArray<LHPanEntry *> *, NSString *))completion {
    NSString *url = [NSString stringWithFormat:
                     @"https://pan.baidu.com/share/list?uk=%@&shareid=%@&order=other&desc=1&showempty=0&web=1&page=%ld&num=100&dir=%@&t=%lld&channel=chunlei&web=1&app_id=250528",
                     LHPanStr(s.extra[@"uk"]), LHPanStr(s.extra[@"shareid"]), (long)page,
                     [LHTools encodeURIComponent:dir], (long long)[NSDate date].timeIntervalSince1970];
    LHPanCall(@"GET", url, s.headers, nil, ^(NSDictionary *json, NSString *error) {
        if (error) {
            completion(acc.count ? acc : nil, error);
            return;
        }
        NSInteger errCode = [json[@"errno"] integerValue];
        if (errCode != 0) {
            NSString *msg = errCode == -9 ? @"提取码错误" : @"百度网盘列表失败（登录态可能已过期，或需要会员）";
            completion(acc.count ? acc : nil, msg);
            return;
        }
        NSArray *list = json[@"list"];
        NSMutableArray *pageItems = [NSMutableArray array];
        if ([list isKindOfClass:NSArray.class]) {
            for (NSDictionary *f in list) {
                if (![f isKindOfClass:NSDictionary.class]) continue;
                LHPanEntry *e = [LHPanEntry new];
                e.entryId = LHPanStr(f[@"path"]);
                e.parentId = dir;
                e.name = LHPanStr(f[@"server_filename"]);
                e.folder = [f[@"isdir"] integerValue] == 1;
                e.size = LHPanLong(f[@"size"]);
                NSString *date = LHPanDate(f[@"server_mtime"]);
                e.detail = e.folder ? (date.length ? [NSString stringWithFormat:@"文件夹 · %@", date] : @"文件夹")
                                    : [NSString stringWithFormat:@"%@%@", [LHTools humanSize:e.size], date.length ? [NSString stringWithFormat:@" · %@", date] : @""];
                e.raw = f;
                [pageItems addObject:e];
            }
        }
        LHPanAppendUnique(acc, pageItems);
        if (pageItems.count >= 100 && page < kLHPanMaxPages && acc.count < kLHPanMaxItems) {
            [self listPage:page + 1 folderId:dir session:s acc:acc completion:completion];
        } else {
            completion(acc, nil);
        }
    });
}

- (void)resolveDownload:(LHPanEntry *)entry session:(LHPanSession *)s completion:(void (^)(NSString *, NSDictionary *, NSString *))completion {
    NSString *target = entry.entryId ?: @"";
    NSData *data = [NSJSONSerialization dataWithJSONObject:@[target] options:0 error:NULL];
    NSString *targetJSON = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    NSString *url = [NSString stringWithFormat:@"https://pan.baidu.com/api/filemetas?target=%@&dlink=1&web=5&app_id=250528",
                     [LHTools encodeURIComponent:targetJSON]];
    LHPanCall(@"GET", url, s.headers, nil, ^(NSDictionary *json, NSString *error) {
        if (error) { completion(nil, nil, error); return; }
        NSArray *info = json[@"info"];
        NSString *dlink = ([info isKindOfClass:NSArray.class] && info.count) ? LHPanStr(info[0][@"dlink"]) : @"";
        if (dlink.length == 0) {
            completion(nil, nil, @"百度网盘没有返回直链：该文件可能需要会员，或分享方限制了下载。可以稍后重试，或用浏览器打开分享页下载。");
            return;
        }
        completion(dlink, LHPanDownloadHeaders(s.headers, @"baidu", @"https://pan.baidu.com/", kLHPanDesktopUA), nil);
    });
}

- (NSString *)loginHintForError:(NSString *)error {
    if ([error containsString:@"登录态"] || [error containsString:@"401"] || [error containsString:@"Cookie 过期"]) {
        return @"百度网盘：到「设置 → 网盘账号 → 百度网盘」登录一次；dlink 仍受会员策略限制。";
    }
    return nil;
}

@end

#pragma mark - UC 网盘

/// UC 网盘和夸克同一套云盘后端，域名与 pr 参数不同：
///   token  / detail : https://pc-api.uc.cn/1/clouddrive/share/sharepage/*
///   save   / task   : https://pc-api.uc.cn/1/clouddrive/share/sharepage/save …
/// 注意：业务接口必须走 pc-api.uc.cn；drive.uc.cn 只是 SPA 前端，同路径会返回 HTML。
/// 参考 MarcoTV 的 NetdiskShareResolver 与 OpenList drivers/quark_uc。
@interface LHPanUC : LHPanProvider
@end

@implementation LHPanUC

+ (NSString *)providerId { return @"uc"; }
+ (NSString *)platformName { return @"UC 网盘"; }

+ (BOOL)matches:(NSString *)url {
    NSString *low = url.lowercaseString;
    if (![low containsString:@"uc.cn"]) return NO;
    return [low containsString:@"drive.uc.cn"] || [low containsString:@"pan.uc.cn"] || [low containsString:@"m.uc.cn"];
}

+ (NSDictionary *)apiHeaders {
    NSMutableDictionary *h = [@{@"Referer": @"https://drive.uc.cn",
                                @"Origin": @"https://drive.uc.cn",
                                @"Accept": @"application/json, text/plain, */*",
                                @"User-Agent": kLHPanUCClientUA} mutableCopy];
    NSString *cookie = [LHPanKit cookieForProvider:@"uc"];
    if (cookie.length) h[@"Cookie"] = cookie;
    return h;
}

- (void)openShare:(NSString *)url completion:(void (^)(LHPanSession *, NSString *))completion {
    NSString *pwdId = [LHTools shareTokenInURL:url after:@[@"/s/"]];
    if (pwdId.length == 0) { completion(nil, @"未识别到 UC 网盘分享 ID"); return; }
    NSString *passcode = LHPanPasscode(url) ?: @"";

    NSDictionary *body = @{@"pwd_id": pwdId, @"passcode": passcode};
    LHPanCall(@"POST", @"https://pc-api.uc.cn/1/clouddrive/share/sharepage/token?pr=UCBrowser&fr=pc&uc_param_str=",
              [self.class apiHeaders], body, ^(NSDictionary *json, NSString *error) {
        if (error) { completion(nil, [NSString stringWithFormat:@"UC 网盘：%@", error]); return; }
        if ([json[@"status"] integerValue] >= 400 || [json[@"code"] integerValue] != 0) {
            NSString *msg = LHPanStr(json[@"message"]);
            if ([msg containsString:@"passcode"] || [json[@"code"] integerValue] == 41008) msg = @"提取码错误";
            completion(nil, msg.length ? [NSString stringWithFormat:@"UC 网盘：%@", msg] : @"UC 网盘分享已失效");
            return;
        }
        NSString *stoken = LHPanStr(json[@"data"][@"stoken"]);
        if (stoken.length == 0) { completion(nil, @"UC 网盘：未拿到 stoken"); return; }

        LHPanSession *s = [LHPanSession new];
        s.providerId = @"uc";
        s.platform = @"UC 网盘";
        s.sourceURL = url;
        s.title = LHPanStr(json[@"data"][@"title"]) ?: @"UC 网盘分享";
        s.rootId = @"0";
        s.headers = [self.class apiHeaders];
        s.extra[@"pwdId"] = pwdId;
        s.extra[@"stoken"] = stoken;
        s.extra[@"passcode"] = passcode;
        completion(s, nil);
    });
}

- (void)listFolder:(NSString *)folderId session:(LHPanSession *)s completion:(void (^)(NSArray<LHPanEntry *> *, NSString *))completion {
    NSString *fid = folderId.length ? folderId : @"0";
    [self listPage:1 folderId:fid session:s acc:[NSMutableArray array] completion:completion];
}

- (void)listPage:(NSInteger)page folderId:(NSString *)fid session:(LHPanSession *)s
             acc:(NSMutableArray *)acc completion:(void (^)(NSArray<LHPanEntry *> *, NSString *))completion {
    NSString *url = [NSString stringWithFormat:
                     @"https://pc-api.uc.cn/1/clouddrive/share/sharepage/detail?pr=UCBrowser&fr=pc&pwd_id=%@&stoken=%@&pdir_fid=%@&force=0&_page=%ld&_size=100&_fetch_banner=0&_fetch_share=0&_fetch_total=1&_sort=file_type:asc,file_name:asc",
                     s.extra[@"pwdId"] ?: @"", [LHTools encodeURIComponent:s.extra[@"stoken"] ?: @""], fid, (long)page];
    LHPanCall(@"GET", url, s.headers, nil, ^(NSDictionary *json, NSString *error) {
        if (error) { completion(acc.count ? acc : nil, error); return; }
        if ([json[@"code"] integerValue] != 0) {
            completion(acc.count ? acc : nil, LHPanStr(json[@"message"]) ?: @"UC 网盘列表获取失败");
            return;
        }
        NSDictionary *data = json[@"data"];
        NSArray *list = data[@"list"];
        if ([list isKindOfClass:NSArray.class]) {
            for (NSDictionary *f in list) {
                if (![f isKindOfClass:NSDictionary.class]) continue;
                LHPanEntry *e = [LHPanEntry new];
                e.entryId = LHPanStr(f[@"fid"]);
                e.parentId = fid;
                e.name = LHPanStr(f[@"file_name"]);
                e.folder = LHPanBool(f[@"dir"]);
                e.size = LHPanLong(f[@"size"]);
                NSString *date = LHPanDate(f[@"updated_at"]);
                e.detail = e.folder ? (date.length ? [NSString stringWithFormat:@"文件夹 · %@", date] : @"文件夹")
                                    : [NSString stringWithFormat:@"%@%@", [LHTools humanSize:e.size], date.length ? [NSString stringWithFormat:@" · %@", date] : @""];
                e.raw = f;
                [acc addObject:e];
            }
        }
        NSDictionary *meta = [data[@"metadata"] isKindOfClass:NSDictionary.class] ? data[@"metadata"] : nil;
        NSInteger total = [meta[@"_total"] integerValue];
        BOOL more = total > 0 ? (acc.count < total) : (list.count >= 100);
        if (more && list.count > 0 && page < kLHPanMaxPages && acc.count < kLHPanMaxItems) {
            [self listPage:page + 1 folderId:fid session:s acc:acc completion:completion];
        } else {
            completion(acc, nil);
        }
    });
}

- (void)resolveDownload:(LHPanEntry *)entry session:(LHPanSession *)s completion:(void (^)(NSString *, NSDictionary *, NSString *))completion {
    NSString *cookie = [LHPanKit cookieForProvider:@"uc"];
    if (cookie.length == 0) {
        NSDictionary *body = @{@"fids": @[entry.entryId ?: @""],
                               @"fids_token": @[LHPanFidToken(entry.raw)],
                               @"pwd_id": s.extra[@"pwdId"] ?: @"",
                               @"stoken": s.extra[@"stoken"] ?: @""};
        LHPanCall(@"POST", @"https://pc-api.uc.cn/1/clouddrive/share/sharepage/download?pr=UCBrowser&fr=pc&uc_param_str=",
                  s.headers, body, ^(NSDictionary *json, NSString *error) {
            NSArray *arr = json[@"data"];
            NSString *dl = ([arr isKindOfClass:NSArray.class] && arr.count) ? LHPanStr(arr[0][@"download_url"]) : @"";
            if (dl.length) {
                completion(dl, LHPanDownloadHeaders(s.headers, @"uc", @"https://drive.uc.cn", kLHPanUCClientUA), nil);
            } else {
                completion(nil, nil, @"UC 网盘匿名直链已关闭。到「设置 → 网盘账号 → UC 网盘」登录一次，App 会自动转存再取直链。");
            }
        });
        return;
    }

    NSDictionary *saveBody = @{@"fid_list": @[entry.entryId ?: @""],
                               @"fid_token_list": @[LHPanFidToken(entry.raw)],
                               @"to_pdir_fid": @"0",
                               @"pwd_id": s.extra[@"pwdId"] ?: @"",
                               @"stoken": s.extra[@"stoken"] ?: @"",
                               @"pdir_fid": @"0",
                               @"scene": @"link"};
    LHPanCall(@"POST", @"https://pc-api.uc.cn/1/clouddrive/share/sharepage/save?pr=UCBrowser&fr=pc&uc_param_str=",
              s.headers, saveBody, ^(NSDictionary *json, NSString *error) {
        if (error) { completion(nil, nil, error); return; }
        if ([json[@"code"] integerValue] != 0) {
            completion(nil, nil, LHPanStr(json[@"message"]) ?: @"转存失败（登录可能已过期）");
            return;
        }
        NSString *taskId = LHPanStr(json[@"data"][@"task_id"]);
        if (taskId.length == 0) { completion(nil, nil, @"转存任务创建失败"); return; }
        [self pollTask:taskId attempt:0 session:s entry:entry completion:completion];
    });
}

- (void)pollTask:(NSString *)taskId attempt:(NSInteger)attempt session:(LHPanSession *)s
             entry:(LHPanEntry *)entry
      completion:(void (^)(NSString *, NSDictionary *, NSString *))completion {
    if (attempt > 12) { completion(nil, nil, @"UC 网盘转存超时，请稍后重试"); return; }
    NSString *url = [NSString stringWithFormat:@"https://pc-api.uc.cn/1/clouddrive/task?pr=UCBrowser&fr=pc&task_id=%@&retry_index=%ld", taskId, (long)attempt];
    LHPanCall(@"GET", url, s.headers, nil, ^(NSDictionary *json, NSString *error) {
        if (error) { completion(nil, nil, [NSString stringWithFormat:@"UC 网盘转存查询失败：%@", error]); return; }
        NSInteger code = [json[@"code"] integerValue];
        if (code == 401 || code == 403 || code == 31001) {
            completion(nil, nil, @"UC 网盘登录态已失效，请刷新登录态后重试");
            return;
        }
        NSDictionary *data = json[@"data"];
        NSArray *fids = data[@"save_as"][@"save_as_top_fids"];
        if ([fids isKindOfClass:NSArray.class] && fids.count) {
            [self downloadSavedFid:LHPanStr(fids.firstObject) session:s entry:entry completion:completion];
            return;
        }
        NSInteger status = [data[@"status"] integerValue];
        if (status == 2) {
            completion(nil, nil, @"UC 网盘已受理转存，但没有返回新文件（可能已存在同名文件）。请到网盘确认后再下载。");
            return;
        }
        if (code != 0) {
            completion(nil, nil, LHPanStr(json[@"message"]) ?: @"UC 网盘转存任务异常");
            return;
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self pollTask:taskId attempt:attempt + 1 session:s entry:entry completion:completion];
        });
    });
}

- (void)downloadSavedFid:(NSString *)fid session:(LHPanSession *)s entry:(LHPanEntry *)entry
              completion:(void (^)(NSString *, NSDictionary *, NSString *))completion {
    // UC 的 /file/download 认 ut（设备令牌），缺了会返回空直链或 403
    NSString *ut = LHPanUCToken();
    NSString *url = @"https://pc-api.uc.cn/1/clouddrive/file/download?pr=UCBrowser&fr=pc&uc_param_str=";
    if (ut.length) url = [url stringByAppendingFormat:@"&ut=%@", [LHTools encodeURIComponent:ut]];
    NSDictionary *headers = [self.class apiHeaders];
    LHPanCall(@"POST", url, headers, @{@"fids": @[fid ?: @""]}, ^(NSDictionary *json, NSString *error) {
        if (error) { completion(nil, nil, [NSString stringWithFormat:@"UC 网盘：%@", error]); return; }
        NSArray *arr = json[@"data"];
        NSString *dl = ([arr isKindOfClass:NSArray.class] && arr.count) ? LHPanStr(arr[0][@"download_url"]) : @"";
        if (dl.length == 0) {
            NSString *msg = LHPanStr(json[@"message"]);
            if ([msg.lowercaseString containsString:@"size limit"] && entry.entryId.length) {
                [self shareDirectDownload:entry session:s completion:completion];
                return;
            }
            completion(nil, nil, LHPanExplainDownloadError(@"UC 网盘", msg));
            return;
        }
        completion(dl, LHPanDownloadHeaders(headers, @"uc", @"https://drive.uc.cn", kLHPanUCClientUA), nil);
    });
}

/// 兜底：分享侧直接下单，不依赖转存后的 fid
- (void)shareDirectDownload:(LHPanEntry *)entry session:(LHPanSession *)s
                 completion:(void (^)(NSString *, NSDictionary *, NSString *))completion {
    NSString *ut = LHPanUCToken();
    NSString *url = @"https://pc-api.uc.cn/1/clouddrive/share/sharepage/download?pr=UCBrowser&fr=pc&uc_param_str=";
    if (ut.length) url = [url stringByAppendingFormat:@"&ut=%@", [LHTools encodeURIComponent:ut]];
    NSDictionary *body = @{@"fids": @[entry.entryId ?: @""],
                           @"fids_token": @[LHPanFidToken(entry.raw)],
                           @"pwd_id": s.extra[@"pwdId"] ?: @"",
                           @"stoken": s.extra[@"stoken"] ?: @""};
    NSDictionary *headers = [self.class apiHeaders];
    LHPanCall(@"POST", url, headers, body, ^(NSDictionary *json, NSString *error) {
        if (error) { completion(nil, nil, [NSString stringWithFormat:@"UC 网盘：%@", error]); return; }
        NSArray *arr = json[@"data"];
        NSString *dl = ([arr isKindOfClass:NSArray.class] && arr.count) ? LHPanStr(arr[0][@"download_url"]) : @"";
        if (dl.length == 0) {
            completion(nil, nil, LHPanExplainDownloadError(@"UC 网盘", LHPanStr(json[@"message"]) ?: @"直链为空"));
            return;
        }
        completion(dl, LHPanDownloadHeaders(headers, @"uc", @"https://drive.uc.cn", kLHPanUCClientUA), nil);
    });
}

- (NSString *)loginHintForError:(NSString *)error {
    if ([error containsString:@"Cookie"] || [error containsString:@"匿名直链"] || [error containsString:@"转存"]) {
        return @"UC 网盘：到「设置 → 网盘账号 → UC 网盘」点一下登录，登完再试即可。";
    }
    return nil;
}

@end

#pragma mark - 天翼云盘（189）

/// 参考 OpenList drivers/189、bookhunter telecom/share.go 与 MoonTVPlus tianyi.client.ts：
///   getShareInfoByCodeV2 取 shareId / fileId / shareMode
///   listShareDir 列目录（fileListAO.folderList + fileList）
///   getFileDownloadUrl 取单文件直链
/// 分享本身可匿名浏览，登录后大文件与限流表现更好。
@interface LHPan189 : LHPanProvider
@end

@implementation LHPan189

+ (NSString *)providerId { return @"tianyi"; }
+ (NSString *)platformName { return @"天翼云盘"; }

+ (BOOL)matches:(NSString *)url {
    NSString *low = url.lowercaseString;
    return [low containsString:@"cloud.189.cn"];
}

+ (NSDictionary *)apiHeaders {
    NSMutableDictionary *h = [@{@"Accept": @"application/json;charset=UTF-8",
                                @"Referer": @"https://cloud.189.cn/",
                                @"Origin": @"https://cloud.189.cn",
                                @"User-Agent": @"Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"} mutableCopy];
    NSString *cookie = [LHPanKit cookieForProvider:@"tianyi"];
    if (cookie.length) h[@"Cookie"] = cookie;
    return h;
}

/// "2024-03-18 21:04:11" → "03-18 21:04"
static NSString *LHPan189Date(id v) {
    NSString *s = LHPanStr(v);
    if (s.length >= 16 && [s containsString:@"-"]) {
        NSString *tail = [s substringFromIndex:5];
        return tail.length >= 11 ? [tail substringToIndex:11] : tail;
    }
    return LHPanDate(v);
}

- (void)openShare:(NSString *)url completion:(void (^)(LHPanSession *, NSString *))completion {
    NSString *code = [LHTools shareTokenInURL:url after:@[@"/t/"]];
    if (code.length == 0) code = [LHTools queryValue:@"code" inURL:url];
    if (code.length == 0) { completion(nil, @"未识别到天翼云盘分享码"); return; }
    NSString *pwd = LHPanPasscode(url) ?: @"";

    void (^fetchInfo)(void) = ^{
        NSString *infoURL = [NSString stringWithFormat:
                             @"https://cloud.189.cn/api/open/share/getShareInfoByCodeV2.action?key=noCache&shareCode=%@&noCache=%u",
                             code, arc4random_uniform(100000)];
        LHPanCall(@"GET", infoURL, [self.class apiHeaders], nil, ^(NSDictionary *json, NSString *error) {
            if (error) { completion(nil, [NSString stringWithFormat:@"天翼云盘：%@", error]); return; }
            NSDictionary *d = [json[@"data"] isKindOfClass:NSDictionary.class] ? json[@"data"] : json;
            NSString *shareId = LHPanStr(d[@"shareId"]);
            NSString *fileId = LHPanStr(d[@"fileId"]);
            if (shareId.length == 0) {
                NSString *msg = LHPanStr(json[@"message"]) ?: LHPanStr(json[@"res_message"]);
                completion(nil, msg.length ? [NSString stringWithFormat:@"天翼云盘：%@", msg]
                                           : @"天翼云盘分享已失效或需要访问码");
                return;
            }
            LHPanSession *s = [LHPanSession new];
            s.providerId = @"tianyi";
            s.platform = @"天翼云盘";
            s.sourceURL = url;
            s.title = LHPanStr(d[@"fileName"]) ?: @"天翼云盘分享";
            s.rootId = fileId.length ? fileId : @"";
            s.headers = [self.class apiHeaders];
            s.extra[@"shareId"] = shareId;
            s.extra[@"shareMode"] = LHPanStr(d[@"shareMode"]) ?: @"1";
            s.extra[@"accessCode"] = pwd;
            s.extra[@"rootFileId"] = fileId;
            s.extra[@"isFolder"] = @(LHPanBool(d[@"isFolder"]));
            s.extra[@"shareCode"] = code;
            completion(s, nil);
        });
    };

    if (pwd.length == 0) { fetchInfo(); return; }
    NSString *check = [NSString stringWithFormat:
                       @"https://cloud.189.cn/api/open/share/checkAccessCode.action?shareCode=%@&accessCode=%@",
                       code, [LHTools encodeURIComponent:pwd]];
    LHPanCall(@"GET", check, [self.class apiHeaders], nil, ^(NSDictionary *json, NSString *error) {
        fetchInfo();   // 校验失败也继续：部分分享不校验也能列出
    });
}

- (void)listFolder:(NSString *)folderId session:(LHPanSession *)s completion:(void (^)(NSArray<LHPanEntry *> *, NSString *))completion {
    // 单文件分享：直接给一条，省一次列表请求
    if (![s.extra[@"isFolder"] boolValue] && (folderId.length == 0 || [folderId isEqualToString:s.rootId])) {
        LHPanEntry *e = [LHPanEntry new];
        e.entryId = s.rootId ?: @"";
        e.parentId = @"";
        e.name = s.title.length ? s.title : @"天翼云盘文件";
        e.folder = NO;
        e.size = 0;
        e.detail = @"文件";
        e.raw = @{};
        completion(@[e], nil);
        return;
    }
    NSString *fid = folderId.length ? folderId : (s.rootId ?: @"");
    [self listPage:1 folderId:fid session:s acc:[NSMutableArray array] completion:completion];
}

- (void)listPage:(NSInteger)page folderId:(NSString *)fid session:(LHPanSession *)s
             acc:(NSMutableArray *)acc completion:(void (^)(NSArray<LHPanEntry *> *, NSString *))completion {
    NSString *root = s.extra[@"rootFileId"] ?: fid;
    NSString *url = [NSString stringWithFormat:
                     @"https://cloud.189.cn/api/open/share/listShareDir.action?pageNum=%ld&pageSize=100&fileId=%@&shareDirFileId=%@&isFolder=true&shareId=%@&shareMode=%@&iconOption=5&orderBy=lastOpTime&descending=true&accessCode=%@",
                     (long)page, fid, root, s.extra[@"shareId"] ?: @"", s.extra[@"shareMode"] ?: @"1",
                     [LHTools encodeURIComponent:s.extra[@"accessCode"] ?: @""]];
    LHPanCall(@"GET", url, s.headers, nil, ^(NSDictionary *json, NSString *error) {
        if (error) { completion(acc.count ? acc : nil, error); return; }
        NSDictionary *ao = json[@"fileListAO"];
        if (![ao isKindOfClass:NSDictionary.class]) {
            NSString *msg = LHPanStr(json[@"message"]) ?: LHPanStr(json[@"res_message"]);
            completion(acc.count ? acc : nil, msg.length ? [NSString stringWithFormat:@"天翼云盘：%@", msg] : @"天翼云盘目录获取失败");
            return;
        }
        NSMutableArray *folders = [NSMutableArray array];
        NSMutableArray *files = [NSMutableArray array];
        NSArray *fl = ao[@"folderList"];
        if ([fl isKindOfClass:NSArray.class]) {
            for (NSDictionary *f in fl) {
                if (![f isKindOfClass:NSDictionary.class]) continue;
                LHPanEntry *e = [LHPanEntry new];
                e.entryId = LHPanStr(f[@"id"]);
                e.parentId = fid;
                e.name = LHPanStr(f[@"name"]);
                e.folder = YES;
                NSString *date = LHPan189Date(f[@"lastOpTime"]);
                e.detail = date.length ? [NSString stringWithFormat:@"文件夹 · %@", date] : @"文件夹";
                e.raw = f;
                [folders addObject:e];
            }
        }
        NSArray *fs = ao[@"fileList"];
        if ([fs isKindOfClass:NSArray.class]) {
            for (NSDictionary *f in fs) {
                if (![f isKindOfClass:NSDictionary.class]) continue;
                LHPanEntry *e = [LHPanEntry new];
                e.entryId = LHPanStr(f[@"id"]);
                e.parentId = fid;
                e.name = LHPanStr(f[@"name"]);
                e.folder = LHPanBool(f[@"isFolder"]);
                e.size = LHPanLong(f[@"size"]);
                NSString *date = LHPan189Date(f[@"lastOpTime"]);
                e.detail = e.folder ? (date.length ? [NSString stringWithFormat:@"文件夹 · %@", date] : @"文件夹")
                                    : [NSString stringWithFormat:@"%@%@", [LHTools humanSize:e.size], date.length ? [NSString stringWithFormat:@" · %@", date] : @""];
                e.raw = f;
                [files addObject:e];
            }
        }
        NSMutableArray *pageItems = [NSMutableArray arrayWithArray:folders];
        [pageItems addObjectsFromArray:files];
        LHPanAppendUnique(acc, pageItems);
        // ao.count 有的分享只统计文件、不含文件夹，只能当参考；
        // 真正的翻页依据是「这一页是否满 100 条」。
        NSInteger count = [ao[@"count"] integerValue];
        BOOL more = pageItems.count >= 100 || (count > 0 && acc.count < count);
        if (more && pageItems.count > 0 && page < kLHPanMaxPages && acc.count < kLHPanMaxItems) {
            [self listPage:page + 1 folderId:fid session:s acc:acc completion:completion];
        } else {
            completion(acc, nil);
        }
    });
}

- (void)resolveDownload:(LHPanEntry *)entry session:(LHPanSession *)s completion:(void (^)(NSString *, NSDictionary *, NSString *))completion {
    NSString *direct = LHPanStr(entry.raw[@"downloadUrl"]);
    if (direct.length) {
        completion(direct, LHPanDownloadHeaders(s.headers, @"tianyi", @"https://cloud.189.cn/", kLHPanDesktopUA), nil);
        return;
    }
    NSString *url = [NSString stringWithFormat:
                     @"https://cloud.189.cn/api/open/file/getFileDownloadUrl.action?fileId=%@&shareId=%@&dt=1&accessCode=%@",
                     entry.entryId ?: @"", s.extra[@"shareId"] ?: @"",
                     [LHTools encodeURIComponent:s.extra[@"accessCode"] ?: @""]];
    LHPanCall(@"GET", url, s.headers, nil, ^(NSDictionary *json, NSString *error) {
        if (error) { completion(nil, nil, [NSString stringWithFormat:@"天翼云盘：%@", error]); return; }
        NSDictionary *d = [json[@"data"] isKindOfClass:NSDictionary.class] ? json[@"data"] : json;
        NSString *dl = LHPanStr(d[@"fileDownloadUrl"]) ?: LHPanStr(d[@"downloadUrl"]);
        if (dl.length == 0) {
            NSString *msg = LHPanStr(json[@"message"]) ?: LHPanStr(json[@"res_message"]);
            completion(nil, nil, msg.length ? [NSString stringWithFormat:@"天翼云盘：%@", msg]
                                           : @"天翼云盘没有返回直链（分享方可能限制了下载）。可以稍后重试，或用浏览器打开分享页下载。");
            return;
        }
        completion(dl, LHPanDownloadHeaders(s.headers, @"tianyi", @"https://cloud.189.cn/", kLHPanDesktopUA), nil);
    });
}

- (NSString *)loginHintForError:(NSString *)error {
    if ([error containsString:@"登录"] || [error containsString:@"直链"]) {
        return @"天翼云盘：到「设置 → 网盘账号 → 天翼云盘」登录一次，再回来点重试。";
    }
    return nil;
}

@end

#pragma mark - 中国移动云盘（139）

/// 参考 OpenList drivers/139 与 YunX C139Api：
///   分享目录 getOutLinkInfoV6（匿名，body 为 AES-128-CBC 加密的 JSON，IV 前置后 base64）
///   分享直链 dlFromOutLinkV3（同样加密，另需 mcloud-sign）
/// 目录可匿名浏览；直链受官方 App 授权限制，失败时给明确引导。
static NSString * const kLHPan139AESKey = @"PVGDwmcvfs1uV3d1";

static NSData *LHPanAES128CBC(NSData *in, NSData *key, NSData *iv, BOOL encrypt) {
    if (in.length == 0 || key.length != 16 || iv.length != 16) return nil;
    size_t outLen = in.length + kCCBlockSizeAES128;
    void *buf = malloc(outLen);
    if (!buf) return nil;
    size_t moved = 0;
    CCCryptorStatus st = CCCrypt(encrypt ? kCCEncrypt : kCCDecrypt,
                                 kCCAlgorithmAES, kCCOptionPKCS7Padding,
                                 key.bytes, key.length, iv.bytes,
                                 in.bytes, in.length, buf, outLen, &moved);
    if (st != kCCSuccess) { free(buf); return nil; }
    return [NSData dataWithBytesNoCopy:buf length:moved freeWhenDone:YES];
}

static NSData *LHPanGunzip(NSData *data) {
    if (data.length < 2) return data;
    const uint8_t *p = data.bytes;
    if (!(p[0] == 0x1f && p[1] == 0x8b)) return data;
    z_stream zs;
    memset(&zs, 0, sizeof(zs));
    if (inflateInit2(&zs, 15 + 32) != Z_OK) return data;
    NSMutableData *out = [NSMutableData dataWithLength:MAX(data.length * 4, 4096)];
    zs.next_in = (Bytef *)p;
    zs.avail_in = (uInt)data.length;
    int status = Z_OK;
    while (status == Z_OK) {
        if (zs.total_out >= out.length) [out increaseLengthBy:16384];
        zs.next_out = (Bytef *)out.mutableBytes + zs.total_out;
        zs.avail_out = (uInt)(out.length - zs.total_out);
        status = inflate(&zs, Z_NO_FLUSH);
    }
    inflateEnd(&zs);
    if (status != Z_STREAM_END) return data;
    out.length = zs.total_out;
    return out;
}

static NSString *LHPan139Seal(NSString *plain) {
    NSData *key = [kLHPan139AESKey dataUsingEncoding:NSUTF8StringEncoding];
    uint8_t ivb[16];
    arc4random_buf(ivb, sizeof(ivb));
    NSData *iv = [NSData dataWithBytes:ivb length:sizeof(ivb)];
    NSData *ct = LHPanAES128CBC([plain dataUsingEncoding:NSUTF8StringEncoding], key, iv, YES);
    if (!ct) return nil;
    NSMutableData *payload = [NSMutableData dataWithData:iv];
    [payload appendData:ct];
    return [payload base64EncodedStringWithOptions:0];
}

static NSString *LHPan139Open(NSString *b64) {
    NSString *clean = [b64 stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([clean hasPrefix:@"\""] && [clean hasSuffix:@"\""] && clean.length > 2) {
        clean = [clean substringWithRange:NSMakeRange(1, clean.length - 2)];
    }
    NSData *raw = [[NSData alloc] initWithBase64EncodedString:clean options:NSDataBase64DecodingIgnoreUnknownCharacters];
    if (raw.length < 32) return nil;
    NSData *key = [kLHPan139AESKey dataUsingEncoding:NSUTF8StringEncoding];
    NSData *iv = [raw subdataWithRange:NSMakeRange(0, 16)];
    NSData *ct = [raw subdataWithRange:NSMakeRange(16, raw.length - 16)];
    NSData *pt = LHPanAES128CBC(ct, key, iv, NO);
    if (!pt) return nil;
    pt = LHPanGunzip(pt);
    return [[NSString alloc] initWithData:pt encoding:NSUTF8StringEncoding];
}

static NSString *LHPan139Encode(NSString *s) {
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:
                               @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.~!*'()"];
    return [s stringByAddingPercentEncodingWithAllowedCharacters:allowed] ?: s;
}

static NSString *LHPan139Sign(NSString *plain, NSString *ts, NSString *rand) {
    NSString *enc = LHPan139Encode(plain);
    NSMutableArray *chars = [NSMutableArray arrayWithCapacity:enc.length];
    for (NSUInteger i = 0; i < enc.length; i++) [chars addObject:[enc substringWithRange:NSMakeRange(i, 1)]];
    [chars sortUsingSelector:@selector(compare:)];
    NSString *joined = [chars componentsJoinedByString:@""];
    NSString *b64 = [[joined dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0];
    NSString *a = [LHTools md5:b64];
    NSString *b = [LHTools md5:[NSString stringWithFormat:@"%@:%@", ts, rand]];
    return [[LHTools md5:[a stringByAppendingString:b]] uppercaseString];
}

static NSString *LHPan139Stamp(void) {
    static NSDateFormatter *df = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        df = [NSDateFormatter new];
        df.dateFormat = @"yyyy-MM-dd HH:mm:ss";
        df.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    });
    return [df stringFromDate:[NSDate date]];
}

static NSString *LHPan139Rand(void) {
    NSString *pool = @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789";
    NSMutableString *s = [NSMutableString stringWithCapacity:16];
    for (NSInteger i = 0; i < 16; i++) {
        [s appendFormat:@"%C", [pool characterAtIndex:arc4random_uniform((uint32_t)pool.length)]];
    }
    return s;
}

static NSString *LHPan139Date(id v) {
    NSString *s = LHPanStr(v);
    if (s.length >= 14 && ![s containsString:@"-"]) {
        // 20240318210411 → 03-18 21:04
        return [NSString stringWithFormat:@"%@-%@ %@:%@",
                [s substringWithRange:NSMakeRange(4, 2)], [s substringWithRange:NSMakeRange(6, 2)],
                [s substringWithRange:NSMakeRange(8, 2)], [s substringWithRange:NSMakeRange(10, 2)]];
    }
    return LHPan189Date(v);
}

/// 139 的请求体是「AES 加密后的 base64 原文」，不能走 LHPanCall
static void LHPan139Post(NSString *url, NSDictionary *body, BOOL sign,
                         void (^done)(NSDictionary *json, NSString *error)) {
    NSData *jd = [NSJSONSerialization dataWithJSONObject:body options:0 error:NULL];
    NSString *plain = jd ? [[NSString alloc] initWithData:jd encoding:NSUTF8StringEncoding] : nil;
    if (plain.length == 0) { done(nil, @"参数错误"); return; }
    NSString *payload = LHPan139Seal(plain);
    if (payload.length == 0) { done(nil, @"加密失败"); return; }

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:url]];
    req.HTTPMethod = @"POST";
    req.timeoutInterval = 25;
    req.HTTPBody = [payload dataUsingEncoding:NSUTF8StringEncoding];
    [req setValue:@"application/json;charset=UTF-8" forHTTPHeaderField:@"Content-Type"];
    [req setValue:@"application/json, text/plain, */*" forHTTPHeaderField:@"Accept"];
    [req setValue:@"1" forHTTPHeaderField:@"hcy-cool-flag"];
    [req setValue:@"||3|12.27.0|||||chrome 150.0.0.0|360X444|zh-cn|||" forHTTPHeaderField:@"x-deviceinfo"];
    [req setValue:@"10245500" forHTTPHeaderField:@"x-huawei-channelsrc"];
    [req setValue:@"0002" forHTTPHeaderField:@"x-mm-source"];
    [req setValue:@"https://yun.139.com" forHTTPHeaderField:@"Origin"];
    [req setValue:@"https://yun.139.com/" forHTTPHeaderField:@"Referer"];
    [req setValue:@"Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/150.0.0.0 Mobile Safari/537.36"
forHTTPHeaderField:@"User-Agent"];
    if (sign) {
        NSString *ts = LHPan139Stamp();
        NSString *rand = LHPan139Rand();
        [req setValue:[NSString stringWithFormat:@"%@,%@,%@", ts, rand, LHPan139Sign(plain, ts, rand)]
    forHTTPHeaderField:@"mcloud-sign"];
    }

    NSURLSessionDataTask *t = [[LHHTTP session] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *error) {
        NSString *text = data.length ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
        NSDictionary *json = nil;
        if (text.length) {
            NSString *dec = LHPan139Open(text);
            if (dec.length) {
                id obj = [NSJSONSerialization JSONObjectWithData:[dec dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
                if ([obj isKindOfClass:NSDictionary.class]) json = obj;
            }
            if (!json) {
                id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
                if ([obj isKindOfClass:NSDictionary.class]) json = obj;
            }
        }
        NSInteger code = [(NSHTTPURLResponse *)resp statusCode];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (error) { done(nil, error.localizedDescription ?: @"网络错误"); return; }
            if (!json) {
                done(nil, code >= 400 ? [NSString stringWithFormat:@"接口返回 HTTP %ld", (long)code] : @"移动云盘接口返回异常");
                return;
            }
            done(json, nil);
        });
    }];
    [t resume];
}

@interface LHPan139 : LHPanProvider
@end

@implementation LHPan139

+ (NSString *)providerId { return @"caiyun"; }
+ (NSString *)platformName { return @"移动云盘"; }

+ (BOOL)matches:(NSString *)url {
    NSString *low = url.lowercaseString;
    if (![low containsString:@"139.com"]) return NO;
    return [low containsString:@"yun.139.com"] || [low containsString:@"caiyun.139.com"] || [low containsString:@"shareweb"];
}

- (void)openShare:(NSString *)url completion:(void (^)(LHPanSession *, NSString *))completion {
    NSString *linkID = [LHTools shareTokenInURL:url after:@[@"/w/i/", @"/m/i/", @"/m/i?"]];
    if (linkID.length == 0) linkID = [LHTools queryValue:@"linkID" inURL:url];
    if (linkID.length == 0) { completion(nil, @"未识别到移动云盘分享 ID"); return; }

    LHPanSession *s = [LHPanSession new];
    s.providerId = @"caiyun";
    s.platform = @"移动云盘";
    s.sourceURL = url;
    s.title = @"移动云盘分享";
    s.rootId = @"root";
    s.headers = @{};
    s.extra[@"linkID"] = linkID;
    s.extra[@"passwd"] = LHPanPasscode(url) ?: @"";
    completion(s, nil);
}

- (void)listFolder:(NSString *)folderId session:(LHPanSession *)s completion:(void (^)(NSArray<LHPanEntry *> *, NSString *))completion {
    [self listPage:folderId session:s start:0 page:0 acc:[NSMutableArray array] completion:completion];
}

- (void)listPage:(NSString *)pCaID session:(LHPanSession *)s start:(NSInteger)start page:(NSInteger)page
             acc:(NSMutableArray *)acc completion:(void (^)(NSArray<LHPanEntry *> *, NSString *))completion {
    NSString *node = pCaID.length ? pCaID : @"root";
    // bNum/eNum 是整个目录（文件夹 + 文件）的合并序号，单页最多 200 条。
    // 之前固定 bNum=1/eNum=200，超过 200 项的目录永远只能看到第一页。
    NSDictionary *body = @{@"getOutLinkInfoReq": @{
                                   @"account": @"",
                                   @"linkID": s.extra[@"linkID"] ?: @"",
                                   @"passwd": s.extra[@"passwd"] ?: @"",
                                   @"caSrt": @1, @"coSrt": @1, @"srtDr": @0,
                                   @"bNum": @(start + 1), @"eNum": @(start + 200),
                                   @"pCaID": node}};
    LHPan139Post(@"https://share-kd-njs.yun.139.com/yun-share/richlifeApp/devapp/IOutLink/getOutLinkInfoV6",
                 body, NO, ^(NSDictionary *json, NSString *error) {
        if (error) { completion(acc.count ? acc : nil, error); return; }
        NSDictionary *data = json[@"data"];
        if (![data isKindOfClass:NSDictionary.class]) {
            NSString *desc = LHPanStr(json[@"desc"]) ?: LHPanStr(json[@"message"]);
            if (desc.length == 0 && [json[@"resultCode"] integerValue] != 0) desc = @"分享已失效或提取码错误";
            completion(acc.count ? acc : nil, desc.length ? [NSString stringWithFormat:@"移动云盘：%@", desc] : @"移动云盘目录获取失败");
            return;
        }
        NSMutableArray *folders = [NSMutableArray array];
        NSMutableArray *files = [NSMutableArray array];
        NSArray *caLst = data[@"caLst"];
        if ([caLst isKindOfClass:NSArray.class]) {
            for (NSDictionary *f in caLst) {
                if (![f isKindOfClass:NSDictionary.class]) continue;
                LHPanEntry *e = [LHPanEntry new];
                e.entryId = LHPanStr(f[@"caID"]);
                e.parentId = node;
                e.name = LHPanStr(f[@"caName"]);
                e.folder = YES;
                NSString *date = LHPan139Date(f[@"udTime"] ?: f[@"ctTime"]);
                e.detail = date.length ? [NSString stringWithFormat:@"文件夹 · %@", date] : @"文件夹";
                e.raw = f;
                [folders addObject:e];
            }
        }
        NSArray *coLst = data[@"coLst"];
        if ([coLst isKindOfClass:NSArray.class]) {
            for (NSDictionary *f in coLst) {
                if (![f isKindOfClass:NSDictionary.class]) continue;
                BOOL isFolder = LHPanBool(f[@"isdir"]) || [f[@"coType"] integerValue] == 2;
                LHPanEntry *e = [LHPanEntry new];
                e.entryId = LHPanStr(f[@"coID"]);
                e.parentId = node;
                e.name = LHPanStr(f[@"coName"]);
                e.folder = isFolder;
                e.size = LHPanLong(f[@"coSize"]);
                NSString *date = LHPan139Date(f[@"udTime"] ?: f[@"ctTime"]);
                e.detail = isFolder ? (date.length ? [NSString stringWithFormat:@"文件夹 · %@", date] : @"文件夹")
                                    : [NSString stringWithFormat:@"%@%@", [LHTools humanSize:e.size], date.length ? [NSString stringWithFormat:@" · %@", date] : @""];
                e.raw = f;
                if (isFolder) [folders addObject:e]; else [files addObject:e];
            }
        }
        NSMutableArray *pageItems = [NSMutableArray arrayWithArray:folders];
        [pageItems addObjectsFromArray:files];
        LHPanAppendUnique(acc, pageItems);

        // 本页满 200 或服务端给了游标，就继续；两者都没有说明已经到底
        NSString *cursor = LHPanStr(data[@"nextPageCursor"]);
        BOOL more = pageItems.count >= 200 || cursor.length > 0;
        // 用页数而不是 acc.count 计数：跨页重复条目会让 acc.count 不增长，
        // 以前会反复请求同一段 bNum/eNum，最后栈溢出。
        if (more && pageItems.count > 0 && page + 1 < kLHPanMaxPages
            && acc.count < kLHPanMaxItems) {
            [self listPage:pCaID session:s start:start + (NSInteger)pageItems.count page:page + 1
                       acc:acc completion:completion];
        } else {
            completion(acc, nil);
        }
    });
}

- (void)resolveDownload:(LHPanEntry *)entry session:(LHPanSession *)s completion:(void (^)(NSString *, NSDictionary *, NSString *))completion {
    NSDictionary *body = @{@"dlFromOutLinkReqV3": @{
                                   @"account": @"",
                                   @"linkID": s.extra[@"linkID"] ?: @"",
                                   @"coIDLst": @{@"item": @[entry.entryId ?: @""]},
                                   @"commonAccountInfo": @{@"account": @"", @"accountType": @1}}};
    LHPan139Post(@"https://share-kd-njs.yun.139.com/yun-share/richlifeApp/devapp/IOutLink/dlFromOutLinkV3",
                 body, YES, ^(NSDictionary *json, NSString *error) {
        if (error) { completion(nil, nil, [NSString stringWithFormat:@"移动云盘：%@", error]); return; }
        NSDictionary *data = json[@"data"];
        NSString *url = [data isKindOfClass:NSDictionary.class] ? LHPanStr(data[@"redrUrl"]) : @"";
        if (url.length == 0) {
            NSString *desc = LHPanStr(json[@"desc"]) ?: LHPanStr(json[@"message"]);
            completion(nil, nil, desc.length ? [NSString stringWithFormat:@"移动云盘：%@", desc]
                                             : @"移动云盘直链需要官方 App 授权，网页登录拿不到；可点右上角「浏览器」在分享页里直接下载。");
            return;
        }
        completion(url, LHPanDownloadHeaders(s.headers, @"caiyun", @"https://yun.139.com/", kLHPanDesktopUA), nil);
    });
}

- (NSString *)loginHintForError:(NSString *)error {
    if ([error containsString:@"授权"] || [error containsString:@"直链"]) {
        return @"移动云盘：官方直链接口只认 App 授权，网页登录拿不到。可以点右上角「浏览器」打开分享页下载，或用其他网盘分享。";
    }
    return nil;
}

@end

#pragma mark - 迅雷云盘

/// 迅雷云盘（pan.xunlei.com）分享解析。
///
/// 迅雷的分享接口即使匿名访问也要一个 x-captcha-token：客户端用固定 client_id、
/// 设备号与 14 轮盐链 MD5 在本地算出签名，再向 xluser-ssl 换取短时令牌。
/// 分享里的普通文件不带直链，需要先转存到本人云盘，再读 files/{id}?usage=CONSUME
/// 的 web_content_link。协议参考 gopeed-extension-xunlei 与 OpenList drivers/thunder。
@interface LHPanXunlei : LHPanProvider
@end

@interface LHPanXunlei ()
- (void)callShareGET:(NSString *)url captcha:(NSString *)captcha
          completion:(void (^)(NSDictionary *json, NSString *error))completion;
- (void)callShareGET:(NSString *)url captcha:(NSString *)captcha allowRetry:(BOOL)allowRetry
          completion:(void (^)(NSDictionary *json, NSString *error))completion;
- (BOOL)isAuthFailure:(NSString *)error json:(NSDictionary *)json;
@end

@implementation LHPanXunlei

static NSString * const kLHPanXLClientId = @"Xqp0kJBXWhwaTpB6";
static NSString * const kLHPanXLClientVersion = @"1.92.89";
/// 转存用的固定目录：不跟用户自己的根目录文件混在一起，取链也确定
static NSString * const kLHPanXLRestoreFolder = @"文件下载助手";

+ (NSString *)providerId { return @"xunlei"; }
+ (NSString *)platformName { return @"迅雷云盘"; }

+ (BOOL)matches:(NSString *)url {
    return [url.lowercaseString containsString:@"pan.xunlei.com"];
}

/// 安装级设备号：和网页随机生成的那串 32 位十六进制等价，只存在本机
static NSString *LHPanXLDeviceId(void) {
    NSString *key = @"panXunleiDeviceId";
    NSString *v = [NSUserDefaults.standardUserDefaults stringForKey:key];
    if (v.length == 32) return v;
    uint8_t buf[16];
    arc4random_buf(buf, sizeof(buf));
    NSMutableString *s = [NSMutableString stringWithCapacity:32];
    for (int i = 0; i < 16; i++) [s appendFormat:@"%02x", buf[i]];
    [NSUserDefaults.standardUserDefaults setObject:s forKey:key];
    return s;
}

static NSString *LHPanXLCaptchaSign(NSString *stamp, NSString *deviceId) {
    NSString *cur = [NSString stringWithFormat:@"%@%@pan.xunlei.com%@%@",
                     kLHPanXLClientId, kLHPanXLClientVersion, deviceId, stamp];
    NSArray<NSString *> *salts = @[
        @"q1FLg", @"OECaw0higFYs7qCdOWvMEe", @"1UQvF/CWht+RATnmBnyakvJFHL1jaAb8MRYvdVHQLZ",
        @"OV+xWBsbnAehPNmDEUnjcVT", @"bbuvyCYHdJwBOtJ8Cdeg", @"9ROgxnyRfQInpATpkchBTZW",
        @"vXA2EpRk8", @"oEd", @"QCBQwX/", @"P5NlYzyVtGjJUI/dIzi+SOL+mf0Wl17",
        @"7GRbxu7OmpasI841c66J", @"PEVQN9w+A4wRbGoX", @"CJ3yz0fu1kqhPDOyL438W", @"tD75Q"
    ];
    for (NSString *salt in salts) cur = [LHTools md5:[cur stringByAppendingString:salt]];
    return [@"1." stringByAppendingString:cur];
}

static NSString *LHPanXLCleanCookie(NSString *cookie);

/// 取 captcha 令牌。action 必须和真正要调的那个接口一致（方法 + 路径）。
/// 迅雷的读接口对 action 比较宽松，转存这种写接口校验很严：拿
/// "get:/drive/v1/share" 的令牌去 POST /share/restore，网关会直接回
/// 「请求参数错误」，看起来像参数写错，其实是令牌和接口对不上。
- (void)fetchCaptchaForAction:(NSString *)action force:(BOOL)force
                   completion:(void (^)(NSString *token, NSString *error))completion {
    static NSMutableDictionary<NSString *, NSString *> *cache = nil;
    static NSMutableDictionary<NSString *, NSNumber *> *cacheAt = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        cache = [NSMutableDictionary dictionary];
        cacheAt = [NSMutableDictionary dictionary];
    });
    NSString *key = action.length ? action : @"GET:/drive/v1/share";
    NSTimeInterval now = [NSDate date].timeIntervalSince1970;
    NSString *cached = cache[key];
    NSTimeInterval at = [cacheAt[key] doubleValue];
    if (!force && cached.length && now - at < 200) { completion(cached, nil); return; }

    NSString *stamp = [NSString stringWithFormat:@"%.0f", now * 1000.0];
    NSString *deviceId = LHPanXLDeviceId();
    NSDictionary *meta = @{@"username": @"", @"phone_number": @"", @"email": @"",
                           @"package_name": @"pan.xunlei.com",
                           @"client_version": kLHPanXLClientVersion,
                           @"captcha_sign": LHPanXLCaptchaSign(stamp, deviceId),
                           @"timestamp": stamp,
                           @"user_id": @"0"};
    NSDictionary *body = @{@"client_id": kLHPanXLClientId,
                           @"action": key,
                           @"device_id": deviceId,
                           @"meta": meta};
    NSMutableDictionary *h = [@{@"Accept": @"application/json",
                                @"Content-Type": @"application/json",
                                @"User-Agent": @"Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36",
                                @"X-Client-Id": kLHPanXLClientId,
                                @"X-Client-Version": kLHPanXLClientVersion,
                                @"X-Device-Id": deviceId} mutableCopy];
    NSString *cookie = LHPanXLCleanCookie([LHPanKit cookieForProvider:@"xunlei"]);
    if (cookie.length) h[@"Cookie"] = cookie;

    __weak typeof(self) weakSelf = self;
    LHPanCall(@"POST", @"https://xluser-ssl.xunlei.com/v1/shield/captcha/init", h, body,
              ^(NSDictionary *json, NSString *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        NSString *token = LHPanStr(json[@"captcha_token"]);
        if (token.length) {
            cache[key] = token;
            cacheAt[key] = @(now);
            completion(token, nil);
            return;
        }
        NSString *msg = LHPanStr(json[@"error_description"]);
        if (msg.length == 0) msg = LHPanStr(json[@"message"]);
        if (msg.length == 0) msg = error;
        completion(nil, msg.length ? msg : @"验证令牌获取失败");
    });
}

/// 旧签名：浏览、取直链等读接口统一用分享列表的 action。
- (void)fetchCaptcha:(BOOL)force completion:(void (^)(NSString *token, NSString *error))completion {
    [self fetchCaptchaForAction:@"GET:/drive/v1/share" force:force completion:completion];
}

/// 登录令牌过期后，Cookie 里的 pan_auth 往往也一起过期。这种 Cookie 发出去
/// 服务端会直接 401，而公开分享本来可以匿名读——把过期的那几个摘掉就能继续用。
static NSString *LHPanXLCleanCookie(NSString *cookie) {
    if (cookie.length == 0) return @"";
    NSMutableArray<NSString *> *keep = [NSMutableArray array];
    for (NSString *pair in [cookie componentsSeparatedByString:@";"]) {
        NSString *item = [pair stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (item.length == 0) continue;
        NSRange eq = [item rangeOfString:@"="];
        NSString *key = (eq.location == NSNotFound ? item : [item substringToIndex:eq.location]).lowercaseString;
        NSString *val = eq.location == NSNotFound ? @"" : [item substringFromIndex:eq.location + 1];
        if ([key isEqualToString:@"pan_auth"] || [key isEqualToString:@"authorization"] || [key isEqualToString:@"access_token"]) {
            NSString *decoded = [val stringByRemovingPercentEncoding] ?: val;
            NSTimeInterval exp = LHPanJWTExpiry(decoded);
            if (exp > 0 && exp + 30 < [NSDate date].timeIntervalSince1970) continue;
        }
        [keep addObject:item];
    }
    return [keep componentsJoinedByString:@"; "];
}

/// 登录态里的 Bearer：优先 localStorage 抓到的 access_token，其次 Cookie 里的 pan_auth
- (NSString *)authorizationHeader {
    LHPanCredential *c = [LHPanKit credentialForProvider:@"xunlei"];
    NSMutableArray<NSString *> *cands = [NSMutableArray array];
    if (c.token.length) [cands addObject:c.token];

    // 迅雷网页不同版本把 token 放在 authorization / pan_auth，字段名会变；
    // 再兜一层「JWT 形状」的值（eyJ 开头），避免换个名字就认不出登录态。
    NSMutableArray<NSString *> *jwtFallback = [NSMutableArray array];
    for (NSString *pair in [c.cookie componentsSeparatedByString:@";"]) {
        NSString *item = [pair stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        NSRange eq = [item rangeOfString:@"="];
        if (eq.location == NSNotFound) continue;
        NSString *key = [[item substringToIndex:eq.location] lowercaseString];
        NSString *val = [item substringFromIndex:eq.location + 1];
        if (val.length == 0) continue;
        NSString *decoded = [val stringByRemovingPercentEncoding] ?: val;
        if ([key isEqualToString:@"authorization"] || [key isEqualToString:@"pan_auth"]) {
            [cands addObject:decoded];
        } else if (decoded.length > 40 && [decoded hasPrefix:@"eyJ"]) {
            [jwtFallback addObject:decoded];
        }
    }
    [cands addObjectsFromArray:jwtFallback];

    NSCharacterSet *trim = [NSCharacterSet characterSetWithCharactersInString:@" \t\r\n\"'"];
    for (NSString *raw in cands) {
        NSString *v = [raw stringByTrimmingCharactersInSet:trim];
        if (v.length < 8) continue;
        // 兼容直接粘进来的整行 "Authorization: Bearer xxx"
        NSRange colon = [v rangeOfString:@":"];
        if (colon.location != NSNotFound && colon.location < 20) {
            NSString *head = [[v substringToIndex:colon.location] lowercaseString];
            if ([head containsString:@"authorization"]) {
                v = [[v substringFromIndex:colon.location + 1] stringByTrimmingCharactersInSet:trim];
            }
        }
        if (v.length < 8) continue;
        if ([v.lowercaseString hasPrefix:@"bearer "]) {
            NSString *body = [[v substringFromIndex:7] stringByTrimmingCharactersInSet:trim];
            if (body.length > 8) v = body;
            else continue;
        }
        // 过期 token 发出去只会换来 401，匿名本来就能读公开分享，直接不发
        NSTimeInterval exp = LHPanJWTExpiry(v);
        if (exp > 0 && exp + 30 < [NSDate date].timeIntervalSince1970) {
            static NSTimeInterval lastLog = 0;
            NSTimeInterval now = [NSDate date].timeIntervalSince1970;
            if (now - lastLog > 300) {
                lastLog = now;
                LHLogW(@"网盘", @"迅雷登录令牌已于 %@ 过期，本次按未登录访问",
                       [NSDateFormatter localizedStringFromDate:[NSDate dateWithTimeIntervalSince1970:exp]
                                                      dateStyle:NSDateFormatterShortStyle
                                                      timeStyle:NSDateFormatterShortStyle]);
            }
            continue;
        }
        return [@"Bearer " stringByAppendingString:v];
    }
    return @"";
}

- (NSDictionary *)shareHeaders:(NSString *)captcha {
    NSMutableDictionary *h = [@{@"Accept": @"application/json, text/plain, */*",
                                @"Referer": @"https://pan.xunlei.com/",
                                @"Origin": @"https://pan.xunlei.com",
                                @"User-Agent": @"Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36",
                                @"X-Client-Id": kLHPanXLClientId,
                                @"X-Client-Version": kLHPanXLClientVersion,
                                @"X-Device-Id": LHPanXLDeviceId()} mutableCopy];
    if (captcha.length) h[@"X-Captcha-Token"] = captcha;
    NSString *auth = [self authorizationHeader];
    if (auth.length) h[@"Authorization"] = auth;
    NSString *cookie = LHPanXLCleanCookie([LHPanKit cookieForProvider:@"xunlei"]);
    if (cookie.length) h[@"Cookie"] = cookie;
    return h;
}

- (NSDictionary *)playHeaders {
    // 和 shareHeaders 保持同一 UA：迅雷的直链按请求头签名，UA 换了会 403
    NSMutableDictionary *h = [@{@"Referer": @"https://pan.xunlei.com/",
                                @"User-Agent": kLHPanDesktopUA} mutableCopy];
    NSString *cookie = LHPanXLCleanCookie([LHPanKit cookieForProvider:@"xunlei"]);
    if (cookie.length) h[@"Cookie"] = cookie;
    NSString *auth = [self authorizationHeader];
    if (auth.length) h[@"Authorization"] = auth;
    return h;
}

/// 迅雷的读接口：登录 token 过期时服务端不会降级成匿名，而是整条请求 401。
/// 公开分享本来不需要登录，所以撞到认证失败就把旧 token 丢掉，匿名重试一次。
- (void)callShareGET:(NSString *)url captcha:(NSString *)captcha
          completion:(void (^)(NSDictionary *json, NSString *error))completion {
    [self callShareGET:url captcha:captcha allowRetry:YES completion:completion];
}

- (void)callShareGET:(NSString *)url captcha:(NSString *)captcha allowRetry:(BOOL)allowRetry
          completion:(void (^)(NSDictionary *json, NSString *error))completion {
    __weak typeof(self) weakSelf = self;
    LHPanCall(@"GET", url, [self shareHeaders:captcha], nil, ^(NSDictionary *json, NSString *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || !allowRetry || ![strongSelf isAuthFailure:error json:json]) {
            completion(json, error);
            return;
        }
        LHLogW(@"网盘", @"迅雷云盘：登录态已失效，丢掉旧令牌后按未登录重试");
        [LHPanKit dropTokenForProvider:@"xunlei"];
        [strongSelf fetchCaptcha:YES completion:^(NSString *cap, NSString *err) {
            [strongSelf callShareGET:url captcha:(cap.length ? cap : captcha) allowRetry:NO completion:completion];
        }];
    });
}

/// 认证类失败：401 / unauthenticated / 帐号认证失败 / token is expired
- (BOOL)isAuthFailure:(NSString *)error json:(NSDictionary *)json {
    NSString *text = [NSString stringWithFormat:@"%@ %@ %@",
                      error ?: @"",
                      LHPanStr(json[@"error"]) ?: @"",
                      LHPanStr(json[@"error_description"]) ?: @""].lowercaseString;
    return [text containsString:@"unauthenticated"]
        || [text containsString:@"认证失败"]
        || [text containsString:@"token is expired"]
        || [text containsString:@"登录态已失效"]
        || [text containsString:@"http 401"];
}

/// 接口有时直接返回，有时包一层 data。
/// 分享目录的列表字段既可能是 files，也可能是 file_infos / file_list；
/// 任务对象也可能在 data 里，所以这里统一往下拆一层。
- (NSDictionary *)payload:(NSDictionary *)json {
    if (![json isKindOfClass:NSDictionary.class]) return @{};
    NSDictionary *d = json[@"data"];
    if ([d isKindOfClass:NSDictionary.class] &&
        (d[@"files"] || d[@"file_infos"] || d[@"file_list"] || d[@"share_status"]
         || d[@"share_info"] || d[@"file_info"] || d[@"phase"] || d[@"params"]
         || d[@"task"] || d[@"task_id"] || d[@"restore_task_id"])) {
        return d;
    }
    return json;
}

static NSString *LHPanXLLink(NSDictionary *f) {
    if (![f isKindOfClass:NSDictionary.class]) return @"";
    id rawLink = f[@"web_content_link"];
    if ([rawLink isKindOfClass:NSArray.class] && [(NSArray *)rawLink count]) rawLink = [(NSArray *)rawLink firstObject];
    NSString *v = LHPanStr(rawLink);
    if (v.length > 8) return v;
    v = LHPanStr(f[@"download_url"]);
    if (v.length > 8) return v;
    id links = f[@"links"];
    if ([links isKindOfClass:NSDictionary.class]) {
        // 官方 files/{id} 的下载地址在 links["application/octet-stream"].url
        for (NSString *k in @[@"application/octet-stream", @"download", @"download_url", @"web_content_link", @"url"]) {
            id x = links[k];
            if ([x isKindOfClass:NSString.class] && [x length] > 8) return x;
            if ([x isKindOfClass:NSDictionary.class]) {
                NSString *y = LHPanStr(x[@"url"]);
                if (y.length > 8) return y;
            }
        }
    }
    // 视频/音频文件把地址挂在 medias[].link.url
    id medias = f[@"medias"];
    if ([medias isKindOfClass:NSArray.class]) {
        for (NSDictionary *m in medias) {
            if (![m isKindOfClass:NSDictionary.class]) continue;
            id link = m[@"link"];
            NSString *u = [link isKindOfClass:NSDictionary.class] ? LHPanStr(link[@"url"]) : LHPanStr(link);
            if (u.length > 8) return u;
        }
    }
    return @"";
}

static LHPanEntry *LHPanXLEntry(NSDictionary *f, NSString *parent, NSArray<NSString *> *ancestors) {
    if (![f isKindOfClass:NSDictionary.class]) return nil;
    NSString *eid = LHPanStr(f[@"id"]);
    if (eid.length == 0) eid = LHPanStr(f[@"file_id"]);
    if (eid.length == 0) eid = LHPanStr(f[@"fileId"]);
    NSString *name = LHPanStr(f[@"name"]);
    if (name.length == 0) name = LHPanStr(f[@"file_name"]);
    if (name.length == 0) name = LHPanStr(f[@"fileName"]);
    if (eid.length == 0 || name.length == 0) return nil;

    LHPanEntry *e = [LHPanEntry new];
    e.entryId = eid;
    e.parentId = parent ?: @"";
    e.ancestors = ancestors ?: @[];
    e.name = name;
    // 迅雷不同接口对文件夹的标记不统一：kind / type / file_category / is_dir 都出现过，
    // 只认 drive#folder 会把部分文件夹误判成文件（点进去取直链当然失败）。
    NSString *kind = LHPanStr(f[@"kind"]).lowercaseString;
    NSString *type = LHPanStr(f[@"type"]).lowercaseString;
    NSString *category = LHPanStr(f[@"file_category"]).uppercaseString;
    e.folder = [kind isEqualToString:@"drive#folder"] || [kind isEqualToString:@"folder"]
            || [type isEqualToString:@"folder"] || [category isEqualToString:@"FOLDER"]
            || LHPanBool(f[@"is_folder"]) || LHPanBool(f[@"is_dir"]) || LHPanBool(f[@"isDir"]);
    long long size = LHPanLong(f[@"size"]);
    if (size == 0) size = LHPanLong(f[@"file_size"]);
    if (size == 0) size = LHPanLong(f[@"fileSize"]);
    e.size = size;
    NSString *date = LHPanDate(f[@"modified_time"] ?: f[@"created_time"] ?: f[@"modifiedTime"]);
    e.detail = e.folder
        ? (date.length ? [NSString stringWithFormat:@"文件夹 · %@", date] : @"文件夹")
        : [NSString stringWithFormat:@"%@%@", [LHTools humanSize:e.size],
           date.length ? [NSString stringWithFormat:@" · %@", date] : @""];
    e.raw = f;
    return e;
}

#pragma mark 迅雷响应解析

/// 迅雷 /tasks/{id} 的正常响应是把任务对象放在顶层：
///   {"id":"...","phase":"PHASE_TYPE_COMPLETE","params":{...}}
/// 但部分版本会包一层 data / task / result，字段也可能叫 phase_type。
/// 只认 restore_status 一个名字会永远读不到状态，最后表现成「转存超时」。
static id LHPanXLFind(id obj, NSArray<NSString *> *keys, NSInteger depth) {
    if (depth < 0 || ![obj isKindOfClass:NSDictionary.class]) return nil;
    NSDictionary *d = (NSDictionary *)obj;
    for (NSString *k in keys) {
        id v = d[k];
        if (!v || v == (id)NSNull.null) continue;
        if ([v isKindOfClass:NSString.class] && [(NSString *)v length] == 0) continue;
        return v;
    }
    for (NSString *k in @[@"data", @"task", @"result", @"params", @"file_info", @"share_info"]) {
        id child = d[k];
        if ([child isKindOfClass:NSDictionary.class]) {
            id v = LHPanXLFind(child, keys, depth - 1);
            if (v) return v;
        }
    }
    return nil;
}

static NSString *LHPanXLString(id obj, NSArray<NSString *> *keys) {
    return LHPanStr(LHPanXLFind(obj, keys, 6));
}

static double LHPanXLTimestamp(id v) {
    if ([v isKindOfClass:NSNumber.class]) {
        double t = [v doubleValue];
        return t > 1e12 ? t / 1000.0 : t;
    }
    if (![v isKindOfClass:NSString.class]) return 0;
    NSString *s = (NSString *)v;
    if (s.length == 0) return 0;
    if ([s containsString:@"-"]) {
        static NSISO8601DateFormatter *iso = nil;
        static NSDateFormatter *plain = nil;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            iso = [NSISO8601DateFormatter new];
            iso.formatOptions = NSISO8601DateFormatWithInternetDateTime;
            plain = [NSDateFormatter new];
            plain.dateFormat = @"yyyy-MM-dd HH:mm:ss";
            plain.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        });
        NSDate *d = [iso dateFromString:s] ?: [plain dateFromString:s];
        return d ? d.timeIntervalSince1970 : 0;
    }
    double t = s.doubleValue;
    return t > 1e12 ? t / 1000.0 : t;
}

/// 在个人网盘列表里挑「同名（允许系统加 (1) 后缀）+ 同大小 + 最新」的文件。
/// 之前失败重试可能已经转存过一份，所以同名文件不是错误，直接复用即可。
static NSDictionary *LHPanXLBestMatch(NSArray *files, LHPanEntry *entry, NSDictionary *best) {
    if (![files isKindOfClass:NSArray.class] || entry == nil) return best;
    NSString *want = [(entry.name ?: @"") precomposedStringWithCanonicalMapping];
    if (want.length == 0) return best;
    for (NSDictionary *f in files) {
        if (![f isKindOfClass:NSDictionary.class]) continue;
        NSString *kind = LHPanStr(f[@"kind"]).lowercaseString;
        if ([kind isEqualToString:@"drive#folder"] || LHPanBool(f[@"is_folder"]) || LHPanBool(f[@"is_dir"])) continue;
        NSString *name = [LHPanStr(f[@"name"]) precomposedStringWithCanonicalMapping];
        if (name.length == 0) continue;
        BOOL exact = [name isEqualToString:want];
        BOOL near = NO;
        if (!exact && [name hasPrefix:want]) {
            NSString *tail = [name substringFromIndex:want.length];
            near = tail.length <= 8 && ([tail containsString:@"("] || [tail containsString:@"（"]
                                       || [tail containsString:@"副本"] || [tail.lowercaseString containsString:@"copy"]);
        }
        if (!exact && !near) continue;
        long long sz = LHPanLong(f[@"size"]);
        if (entry.size > 0 && sz > 0 && sz != entry.size) continue;
        if (!best) { best = f; continue; }
        BOOL bestExact = [LHPanStr(best[@"name"]) isEqualToString:want];
        if (exact != bestExact) {
            if (exact) best = f;
            continue;
        }
        double ts = LHPanXLTimestamp(f[@"modified_time"] ?: f[@"created_time"]);
        double bts = LHPanXLTimestamp(best[@"modified_time"] ?: best[@"created_time"]);
        if (ts > bts) best = f;
    }
    return best;
}

static NSString *LHPanXLStatus(id json) {
    // 转存 POST 的终态在 restore_status；任务轮询的终态在 phase。
    // 两处都可能出现同名字段，按「先 restore_status 后 phase」读，
    // 与迅雷网页 checkRestoreStatus / gopeed 扩展的取值顺序一致。
    NSString *s = LHPanXLString(json, @[@"restore_status", @"phase", @"phase_type", @"task_status", @"phase_state"]);
    if (s.length == 0) s = LHPanXLString(json, @[@"status"]);
    return s.uppercaseString;
}

static BOOL LHPanXLCompleteStatus(NSString *s) {
    return [s isEqualToString:@"PHASE_TYPE_COMPLETE"] || [s isEqualToString:@"RESTORE_COMPLETE"]
        || [s isEqualToString:@"COMPLETE"] || [s isEqualToString:@"SUCCESS"]
        || [s isEqualToString:@"PHASE_TYPE_SUCCESS"];
}

static BOOL LHPanXLErrorStatus(NSString *s) {
    return [s isEqualToString:@"PHASE_TYPE_ERROR"] || [s isEqualToString:@"RESTORE_ERROR"]
        || [s isEqualToString:@"ERROR"] || [s isEqualToString:@"FAILED"] || [s isEqualToString:@"FAILURE"];
}

static BOOL LHPanXLPartialFailed(id json) {
    id v = LHPanXLFind(json, @[@"partial_failed"], 6);
    if ([v isKindOfClass:NSNumber.class]) return [(NSNumber *)v boolValue];
    if ([v isKindOfClass:NSString.class]) {
        NSString *s = [(NSString *)v lowercaseString];
        return [s isEqualToString:@"true"] || [s isEqualToString:@"1"];
    }
    return NO;
}

static NSString *LHPanXLTaskId(id json) {
    NSString *t = LHPanXLString(json, @[@"restore_task_id", @"task_id"]);
    if (t.length) return t;
    if ([json isKindOfClass:NSDictionary.class]) {
        id task = ((NSDictionary *)json)[@"task"];
        if ([task isKindOfClass:NSDictionary.class]) {
            NSString *v = LHPanStr(((NSDictionary *)task)[@"id"]);
            if (v.length) return v;
        }
    }
    // 只有明确的任务字段才算任务号。文件对象也有 id/phase，
    // 不能拿它去轮询 /tasks/{fileId}。
    return @"";
}

/// trace_file_ids 可能是 JSON 字符串、字典或数组；值也可能是数组。
static NSString *LHPanXLIdFromValue(id v, NSString *sourceId) {
    if (!v || v == (id)NSNull.null) return @"";
    if ([v isKindOfClass:NSNumber.class]) return [(NSNumber *)v stringValue];
    if ([v isKindOfClass:NSString.class]) {
        NSString *s = [(NSString *)v stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (s.length == 0) return @"";
        if ([s hasPrefix:@"{"] || [s hasPrefix:@"["]) {
            id o = [NSJSONSerialization JSONObjectWithData:[s dataUsingEncoding:NSUTF8StringEncoding]
                                                   options:0 error:NULL];
            return LHPanXLIdFromValue(o, sourceId);
        }
        return s;
    }
    if ([v isKindOfClass:NSArray.class]) {
        for (id x in (NSArray *)v) {
            NSString *r = LHPanXLIdFromValue(x, sourceId);
            if (r.length) return r;
        }
        return @"";
    }
    if ([v isKindOfClass:NSDictionary.class]) {
        NSDictionary *d = (NSDictionary *)v;
        if (sourceId.length) {
            id exact = d[sourceId];
            if (exact) {
                NSString *r = LHPanXLIdFromValue(exact, @"");
                if (r.length) return r;
            }
        }
        for (NSString *k in d) {
            NSString *r = LHPanXLIdFromValue(d[k], @"");
            if (r.length) return r;
        }
    }
    return @"";
}

static NSString *LHPanXLRestoredId(id json, NSString *sourceId) {
    id map = LHPanXLFind(json, @[@"trace_file_ids", @"restore_file_ids"], 6);
    NSString *v = LHPanXLIdFromValue(map, sourceId);
    if (v.length) return v;
    // file_id 只在转存响应里可能是「转存后的文件 ID」；任务对象里没有这个字段。
    // 它也可能是转存记录 ID，所以调用方拿到后还要用 /files/{id} 验证，失败再按名字找。
    NSString *direct = LHPanXLString(json, @[@"restore_file_id", @"file_id"]);
    if (direct.length && ![direct isEqualToString:sourceId]) return direct;
    return @"";
}

/// 转存后的文件 id：官方把映射放在 params.trace_file_ids，而且是「JSON 字符串」；
/// 少数版本直接给对象。两种都拆开，再按源文件 id 取新 id。
static NSString *LHPanXLTraceId(id json, NSString *sourceId) {
    id map = LHPanXLFind(json, @[@"trace_file_ids", @"restore_file_ids"], 6);
    if ([map isKindOfClass:NSString.class]) {
        NSData *d = [(NSString *)map dataUsingEncoding:NSUTF8StringEncoding];
        id parsed = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:NULL] : nil;
        if (parsed) map = parsed;
    }
    NSString *v = LHPanXLIdFromValue(map, sourceId);
    if (v.length) return v;
    NSString *direct = LHPanXLString(json, @[@"restore_file_id"]);
    if (direct.length && ![direct isEqualToString:sourceId]) return direct;
    return @"";
}

/// 转存会保留原文件名；已存在同名文件时服务端会加 " (1)"、"（2）" 或「的副本」。
static BOOL LHPanXLNameMatches(NSString *candidate, NSString *target) {
    if (candidate.length == 0 || target.length == 0) return NO;
    if ([candidate isEqualToString:target]) return YES;
    NSString *ext = target.pathExtension;
    NSString *stem = ext.length ? [target substringToIndex:target.length - ext.length - 1] : target;
    if (stem.length == 0 || ![candidate hasPrefix:stem]) return NO;
    NSString *rest = [candidate substringFromIndex:stem.length];
    NSString *trimmed = [rest stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if (trimmed.length == 0) return NO;
    // " (1).zip" / "（2）.zip"
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"^[（(]\\d{1,3}[)）](\\.[A-Za-z0-9]{1,8})?$"
                                                                        options:0 error:NULL];
    if ([re firstMatchInString:trimmed options:0 range:NSMakeRange(0, trimmed.length)]) return YES;
    NSString *low = trimmed.lowercaseString;
    if ([low containsString:@"副本"] || [low containsString:@"copy"]) return YES;
    return NO;
}

/// 在目录里挑「同名 + 同大小 + 最新修改」的那一个
static NSDictionary *LHPanXLMatchFile(NSArray *files, LHPanEntry *entry) {
    NSDictionary *best = nil;
    long long bestTime = -1;
    for (NSDictionary *f in files) {
        if (![f isKindOfClass:NSDictionary.class]) continue;
        if (LHPanBool(f[@"trashed"])) continue;
        NSString *name = LHPanStr(f[@"name"]);
        if (!LHPanXLNameMatches(name, entry.name)) continue;
        long long size = LHPanLong(f[@"size"]);
        if (entry.size > 0 && size > 0 && size != entry.size) continue;
        long long t = LHPanLong(f[@"modified_time"]);
        if (t >= bestTime) { bestTime = t; best = f; }
    }
    return best;
}

static BOOL LHPanXLAuthError(NSString *error) {
    if ([LHPanKit isAuthFailureText:error]) return YES;
    NSString *s = error.lowercaseString;
    return [s containsString:@"unauthorized"] || [s containsString:@"unauthenticated"]
        || [s containsString:@"token is expired"] || [s containsString:@"重新登录"]
        || [s containsString:@"没有可用的登录令牌"];
}

- (NSString *)errorFromShareStatus:(NSString *)status fallback:(NSString *)fallback {
    if ([status isEqualToString:@"NEED_PASS_CODE"]) return @"需要提取码：把链接写成 https://pan.xunlei.com/s/xxx?pwd=abcd";
    if ([status isEqualToString:@"PASS_CODE_ERROR"]) return @"提取码错误";
    if ([status isEqualToString:@"SHARE_NOT_FOUND"] || [status isEqualToString:@"DELETED"]) return @"分享已取消或不存在";
    if ([status isEqualToString:@"SHARE_BANNED"]) return @"分享已被封禁";
    if ([status isEqualToString:@"SHARE_AUDITING"]) return @"分享正在审核中";
    if (fallback.length) return fallback;
    if (status.length) return [NSString stringWithFormat:@"迅雷云盘：分享状态 %@", status];
    return @"迅雷云盘：没能读到分享内容，可能是分享已失效或接口临时异常，请稍后重试";
}

- (void)openShare:(NSString *)url completion:(void (^)(LHPanSession *, NSString *))completion {
    // 迅雷分享 ID 带中划线，例如 VP7turIC-WaOtGYO1RDkSk3gA1；
    // 早年只按 [A-Za-z0-9] 取，被截成 VP7turIC，服务端就回 share_id invalid。
    NSString *shareId = [LHTools shareTokenInURL:url after:@[@"/s/"]];
    if (shareId.length == 0) { completion(nil, @"未识别到迅雷分享 ID"); return; }
    NSString *pwd = LHPanPasscode(url) ?: @"";

    __weak typeof(self) weakSelf = self;
    [self fetchCaptcha:NO completion:^(NSString *captcha, NSString *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        if (captcha.length == 0) {
            completion(nil, [NSString stringWithFormat:@"迅雷云盘：%@", error ?: @"验证令牌获取失败"]);
            return;
        }
        [strongSelf requestRoot:shareId passCode:pwd captcha:captcha session:nil completion:completion];
    }];
}

- (void)requestRoot:(NSString *)shareId passCode:(NSString *)pwd captcha:(NSString *)captcha
            session:(LHPanSession *)existing
         completion:(void (^)(LHPanSession *, NSString *))completion {
    NSString *u = [NSString stringWithFormat:
                   @"https://api-pan.xunlei.com/drive/v1/share?share_id=%@&limit=100&space=&thumbnail_size=SIZE_MEDIUM&scene=NORMAL&pass_code=%@",
                   shareId, [LHTools encodeURIComponent:pwd ?: @""]];
    [self callShareGET:u captcha:captcha completion:^(NSDictionary *json, NSString *error) {
        if (error) { completion(nil, [NSString stringWithFormat:@"迅雷云盘：%@", error]); return; }
        NSDictionary *data = [self payload:json];
        NSString *status = LHPanStr(data[@"share_status"]);
        NSArray *files = data[@"files"];
        if (![files isKindOfClass:NSArray.class] || files.count == 0) files = data[@"file_infos"];
        if (![files isKindOfClass:NSArray.class] || files.count == 0) files = data[@"file_list"];
        if (![files isKindOfClass:NSArray.class] || files.count == 0) {
            completion(nil, [self errorFromShareStatus:status fallback:nil]);
            return;
        }
        LHPanSession *s = existing ?: [LHPanSession new];
        if (!existing) {
            s.providerId = @"xunlei";
            s.platform = @"迅雷云盘";
            s.sourceURL = [NSString stringWithFormat:@"https://pan.xunlei.com/s/%@", shareId];
            s.rootId = @"";
        }
        s.headers = [self shareHeaders:captcha];
        s.extra[@"shareId"] = shareId;
        s.extra[@"passCode"] = pwd ?: @"";
        // 提取码令牌可能挂在顶层，也可能在 share_info 里；
        // 拿不到它，子目录请求会退化成未授权状态，列表就只剩一部分。
        NSString *passToken = LHPanStr(data[@"pass_code_token"]);
        NSDictionary *info = [data[@"share_info"] isKindOfClass:NSDictionary.class] ? data[@"share_info"] : nil;
        if (passToken.length == 0) passToken = LHPanStr(info[@"pass_code_token"]);
        s.extra[@"passToken"] = passToken;
        s.extra[@"captcha"] = captcha;

        NSString *title = LHPanStr(info[@"name"]);
        if (title.length == 0) title = LHPanStr(data[@"title"]);
        if (title.length == 0 && files.count == 1) title = LHPanStr(((NSDictionary *)files.firstObject)[@"name"]);
        s.title = title.length ? title : @"迅雷云盘分享";
        completion(s, nil);
    }];
}

- (void)listFolder:(NSString *)folderId session:(LHPanSession *)s
        completion:(void (^)(NSArray<LHPanEntry *> *, NSString *))completion {
    [self listFolder:folderId session:s retry:NO completion:completion];
}

- (void)listFolder:(NSString *)folderId session:(LHPanSession *)s retry:(BOOL)retry
        completion:(void (^)(NSArray<LHPanEntry *> *, NSString *))completion {
    // 迅雷转存要带分享内祖先目录；浏览时把每一层的链存在会话里。
    NSArray<NSString *> *chain = @[];
    NSDictionary *chains = s.extra[@"folderChains"];
    id saved = [chains isKindOfClass:NSDictionary.class] ? chains[folderId ?: @""] : nil;
    if ([saved isKindOfClass:NSArray.class]) chain = saved;

    __weak typeof(self) weakSelf = self;
    [self fetchCaptcha:retry completion:^(NSString *captcha, NSString *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        if (captcha.length == 0) {
            completion(nil, [NSString stringWithFormat:@"迅雷云盘：%@", error ?: @"验证令牌获取失败"]);
            return;
        }
        s.extra[@"captcha"] = captcha;
        [strongSelf listPage:nil folderId:folderId ancestors:chain captcha:captcha session:s
                   acc:[NSMutableArray array] retry:retry page:0 completion:completion];
    }];
}

- (void)listPage:(NSString *)pageToken folderId:(NSString *)folderId ancestors:(NSArray<NSString *> *)ancestors
         captcha:(NSString *)captcha session:(LHPanSession *)s acc:(NSMutableArray *)acc retry:(BOOL)retry
            page:(NSInteger)page
      completion:(void (^)(NSArray<LHPanEntry *> *, NSString *))completion {
    BOOL root = folderId.length == 0;
    NSMutableString *u = [NSMutableString stringWithFormat:
        @"https://api-pan.xunlei.com/drive/v1/share%@?share_id=%@&limit=100&space=&thumbnail_size=SIZE_MEDIUM&scene=NORMAL",
        root ? @"" : @"/detail", s.extra[@"shareId"] ?: @""];
    if (root) {
        [u appendFormat:@"&pass_code=%@", [LHTools encodeURIComponent:s.extra[@"passCode"] ?: @""]];
        if (s.extra[@"passToken"]) [u appendFormat:@"&pass_code_token=%@", [LHTools encodeURIComponent:s.extra[@"passToken"]]];
    } else {
        [u appendFormat:@"&parent_id=%@", [LHTools encodeURIComponent:folderId]];
        // 子目录必须带 pass_code_token，即使为空也要带（官方前端就是这么发的）
        [u appendFormat:@"&pass_code_token=%@", [LHTools encodeURIComponent:s.extra[@"passToken"] ?: @""]];
    }
    if (pageToken.length) [u appendFormat:@"&page_token=%@", [LHTools encodeURIComponent:pageToken]];

    __weak typeof(self) weakSelf = self;
    [self callShareGET:u captcha:captcha completion:^(NSDictionary *json, NSString *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        if (error) {
            NSString *low = error.lowercaseString;
            BOOL captchaIssue = [low containsString:@"captcha"] || [low containsString:@"验证"] || [low containsString:@"令牌"] || [low containsString:@"http 412"];
            if (!retry && captchaIssue) {
                [strongSelf listFolder:folderId session:s retry:YES completion:completion];
                return;
            }
            completion(acc.count ? acc : nil, [NSString stringWithFormat:@"迅雷云盘：%@", error]);
            return;
        }
        NSDictionary *data = [strongSelf payload:json];
        // 分享根目录历史版本返回 files，新版 /share/detail 有的返回 file_infos；
        // 只认 files 会让子文件夹看起来是空的。
        NSArray *files = data[@"files"];
        if (![files isKindOfClass:NSArray.class] || files.count == 0) files = data[@"file_infos"];
        if (![files isKindOfClass:NSArray.class] || files.count == 0) files = data[@"file_list"];
        NSMutableArray *pageItems = [NSMutableArray array];
        if ([files isKindOfClass:NSArray.class]) {
            for (NSDictionary *f in files) {
                LHPanEntry *e = LHPanXLEntry(f, folderId, ancestors);
                if (e) [pageItems addObject:e];
            }
        }
        LHPanAppendUnique(acc, pageItems);
        // 迅雷的下一页 token 两个字段名都出现过：
        // 网页版早期是 next_page_token，新版本改成 page_token_next。
        // 只认前一个的话，第二页起全部丢失，看起来就是「文件夹里的文件不全」。
        NSString *token = LHPanStr(data[@"next_page_token"]);
        if (token.length == 0) token = LHPanStr(data[@"page_token_next"]);
        BOOL stuck = token.length && [token isEqualToString:pageToken ?: @""];
        if (token.length && !stuck && pageItems.count > 0 && page + 1 < kLHPanMaxPages
            && acc.count < kLHPanMaxItems) {
            [strongSelf listPage:token folderId:folderId ancestors:ancestors captcha:captcha session:s
                             acc:acc retry:retry page:page + 1 completion:completion];
            return;
        }
        completion(acc, nil);
    }];
}

#pragma mark 迅雷：直链优先，归档类落到临时目录转存

/// 迅雷分享页的「下载」并不总是转存：`share/file_info` 带 `usage=CONSUME`
/// 就会返回 `web_content_link`。文档类分享匿名就能拿到，归档/安装包要登录后才有。
/// 能拿到就直接下，完全不碰用户网盘。
- (void)shareFileInfoLink:(LHPanEntry *)entry session:(LHPanSession *)s captcha:(NSString *)captcha
               completion:(void (^)(NSString *url, NSString *error))completion {
    NSString *u = [NSString stringWithFormat:
        @"https://api-pan.xunlei.com/drive/v1/share/file_info?share_id=%@&file_id=%@&folder_id=%@&pass_code=%@&pass_code_token=%@&space=&scene=NORMAL&usage=CONSUME",
        [LHTools encodeURIComponent:s.extra[@"shareId"] ?: @""],
        [LHTools encodeURIComponent:entry.entryId ?: @""],
        [LHTools encodeURIComponent:entry.parentId ?: @""],
        [LHTools encodeURIComponent:s.extra[@"passCode"] ?: @""],
        [LHTools encodeURIComponent:s.extra[@"passToken"] ?: @""]];
    __weak typeof(self) weakSelf = self;
    [self callShareGET:u captcha:captcha completion:^(NSDictionary *json, NSString *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        if (error) { completion(nil, error); return; }
        NSDictionary *data = [strongSelf payload:json];
        NSDictionary *info = [data[@"file_info"] isKindOfClass:NSDictionary.class] ? data[@"file_info"]
                            : ([data[@"file"] isKindOfClass:NSDictionary.class] ? data[@"file"] : data);
        completion(LHPanXLLink(info), nil);
    }];
}

- (void)resolveDownload:(LHPanEntry *)entry session:(LHPanSession *)s
             completion:(void (^)(NSString *, NSDictionary *, NSString *))completion {
    NSString *inlineURL = LHPanXLLink(entry.raw);
    if (inlineURL.length) {
        completion(inlineURL, [self playHeaders], nil);
        return;
    }
    __weak typeof(self) weakSelf = self;
    [self fetchCaptcha:NO completion:^(NSString *captcha, NSString *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        if (captcha.length == 0) {
            completion(nil, nil, [NSString stringWithFormat:@"迅雷云盘：%@", error ?: @"验证令牌获取失败"]);
            return;
        }
        [strongSelf shareFileInfoLink:entry session:s captcha:captcha completion:^(NSString *url, NSString *err) {
            if (url.length) { completion(url, [strongSelf playHeaders], nil); return; }
            // 归档 / 安装包这类分享不直接给直链，只能转存后读自己网盘。
            [strongSelf restoreEntry:entry session:s captcha:captcha completion:completion];
        }];
    }];
}

- (void)restoreEntry:(LHPanEntry *)entry session:(LHPanSession *)s captcha:(NSString *)captcha
          completion:(void (^)(NSString *, NSDictionary *, NSString *))completion {
    if ([self authorizationHeader].length == 0) {
        // 账号可能早就登着了，只是本机凭据里少了 Bearer：
        // 先静默回网页补抓一次，不要一上来就把用户赶去重新登录。
        __weak typeof(self) weakSelf = self;
        [LHPanKit healCredentialFromWebForProvider:@"xunlei" completion:^(LHPanCredential *cred) {
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;
            if ([strongSelf authorizationHeader].length == 0) {
                completion(nil, nil, @"迅雷需要登录后才能取到下载地址。请到「设置 → 网盘与账号 → 迅雷云盘」登录一次，登录后停两秒再关闭页面。");
                return;
            }
            [strongSelf restoreEntry:entry session:s captcha:captcha completion:completion];
        }];
        return;
    }

    // 转存目标用「文件下载助手」这个固定目录：根目录同名文件一多，
    // 既分不清哪份是刚转的，也会和用户自己的文件撞名。
    __weak typeof(self) weakSelf = self;
    [self ensureRestoreFolderSession:s captcha:captcha completion:^(NSString *folderId, NSString *folderErr) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        if (folderId.length == 0) {
            // 建目录失败不阻断：退回官方网页用的根目录写法再试一次
            [strongSelf performRestore:entry session:s folder:@"" captcha:captcha attempt:0 completion:completion];
            return;
        }
        [strongSelf performRestore:entry session:s folder:folderId captcha:captcha attempt:0 completion:completion];
    }];
}

/// 找到或创建「文件下载助手」目录，返回目录 id。
- (void)ensureRestoreFolderSession:(LHPanSession *)s captcha:(NSString *)captcha
                        completion:(void (^)(NSString *, NSString *))completion {
    NSString *cached = s.extra[@"restoreFolderId"];
    if (cached.length) { completion(cached, nil); return; }

    NSString *filter = [LHTools encodeURIComponent:@"{\"trashed\":{\"eq\":false}}"];
    NSString *u = [NSString stringWithFormat:
        @"https://api-pan.xunlei.com/drive/v1/files?parent_id=&limit=100&space=&filters=%@", filter];
    __weak typeof(self) weakSelf = self;
    [self callShareGET:u captcha:captcha completion:^(NSDictionary *json, NSString *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        if (error) { completion(nil, error); return; }
        NSDictionary *data = [strongSelf payload:json];
        NSArray *files = data[@"files"];
        if (![files isKindOfClass:NSArray.class]) files = @[];
        for (NSDictionary *f in files) {
            if (![f isKindOfClass:NSDictionary.class]) continue;
            NSString *name = LHPanStr(f[@"name"]);
            NSString *kind = LHPanStr(f[@"kind"]);
            if ([name isEqualToString:kLHPanXLRestoreFolder] && [kind isEqualToString:@"drive#folder"]) {
                NSString *fid = LHPanStr(f[@"id"]);
                if (fid.length) {
                    s.extra[@"restoreFolderId"] = fid;
                    completion(fid, nil);
                    return;
                }
            }
        }
        // 没有就建一个，放在我的网盘根目录
        NSDictionary *body = @{@"kind": @"drive#folder",
                               @"name": kLHPanXLRestoreFolder,
                               @"parent_id": @"",
                               @"space": @""};
        LHPanCall(@"POST", @"https://api-pan.xunlei.com/drive/v1/files",
                  [strongSelf shareHeaders:captcha], body, ^(NSDictionary *json2, NSString *err2) {
            __strong typeof(weakSelf) strongSelf2 = weakSelf;
            if (!strongSelf2) return;
            if (err2) { completion(nil, err2); return; }
            NSDictionary *d2 = [strongSelf2 payload:json2];
            NSDictionary *info = [d2[@"file"] isKindOfClass:NSDictionary.class] ? d2[@"file"] : d2;
            NSString *fid = LHPanStr(info[@"id"]);
            if (fid.length == 0) fid = LHPanStr(d2[@"id"]);
            if (fid.length) s.extra[@"restoreFolderId"] = fid;
            completion(fid.length ? fid : nil, fid.length ? nil : @"创建转存目录失败");
        });
    }];
}

/// 官方分享页 postRestore 的请求体（抓包 + 源码一致）：
///   parent_id 是目标目录 id，ancestor_ids 恒为 []，file_ids 是分享里的文件 id，
///   specify_parent_id 为 true；没有提取码时 pass_code_token 直接不带（空串会被判参数错误）。
/// 之前的版本多塞了一个 params 对象、parent_id 又写了 "0"，服务端直接回「请求参数错误」。
- (void)performRestore:(LHPanEntry *)entry session:(LHPanSession *)s folder:(NSString *)folderId
               captcha:(NSString *)captcha attempt:(NSInteger)attempt
            completion:(void (^)(NSString *, NSDictionary *, NSString *))completion {
    __weak typeof(self) weakSelf = self;
    [self fetchCaptchaForAction:@"POST:/drive/v1/share/restore" force:(attempt > 0)
                     completion:^(NSString *cap, NSString *capErr) {
        __strong typeof(weakSelf) self1 = weakSelf;
        if (!self1) return;
        if (cap.length == 0) {
            completion(nil, nil, [NSString stringWithFormat:@"迅雷：%@", capErr ?: @"验证令牌获取失败"]);
            return;
        }
        if (attempt > 3) {
            completion(nil, nil, @"迅雷没有接受这次下载请求，可以点重试，或用浏览器打开分享页下载。");
            return;
        }
        // 官方网页 / YunGet 的写法是 parent_id=目标目录、不带 params。
        // 不同账号的网关版本略有差异，按 0-3 依次试，全部在后台完成：
        //   0 临时目录 + 无提取码时不带 pass_code_token（官方写法）
        //   1 临时目录 + 显式空 pass_code_token（旧网关更严格）
        //   2 根目录空串（官方网页默认值）
        //   3 根目录 + params 为 JSON 字符串（网页 getShare 的写法）
        NSString *parent = (attempt <= 1) ? (folderId ?: @"") : @"";
        NSMutableDictionary *body = [@{@"share_id": s.extra[@"shareId"] ?: @"",
                                       @"parent_id": parent,
                                       @"ancestor_ids": @[],
                                       @"file_ids": @[entry.entryId ?: @""],
                                       @"specify_parent_id": @YES} mutableCopy];
        NSString *token = s.extra[@"passToken"];
        if (token.length) body[@"pass_code_token"] = token;
        else if (attempt == 1) body[@"pass_code_token"] = @"";
        if (attempt == 3) body[@"params"] = @"{\"origin\":\"https://pan.xunlei.com\"}";

        LHPanCall(@"POST", @"https://api-pan.xunlei.com/drive/v1/share/restore",
                  [self1 shareHeaders:cap], body, ^(NSDictionary *json, NSString *error) {
            __strong typeof(weakSelf) self2 = weakSelf;
            if (!self2) return;

            if (error) {
                if (attempt < 3) {
                    [self2 performRestore:entry session:s folder:folderId captcha:cap attempt:attempt + 1 completion:completion];
                    return;
                }
                completion(nil, nil, [NSString stringWithFormat:@"迅雷：%@", error]);
                return;
            }

            NSInteger errCode = [LHPanXLFind(json, @[@"error_code"], 6) integerValue];
            NSString *errDesc = LHPanXLString(json, @[@"error_description", @"message", @"errmsg"]);
            NSString *low = errDesc.lowercaseString ?: @"";
            BOOL captchaIssue = errCode == 9 || [low containsString:@"captcha"] || [low containsString:@"验证码"];
            if (captchaIssue && attempt < 3) {
                [self2 performRestore:entry session:s folder:folderId captcha:cap attempt:attempt + 1 completion:completion];
                return;
            }

            NSString *status = LHPanXLStatus(json);
            NSString *taskId = LHPanXLTaskId(json);
            NSString *trace = LHPanXLTraceId(json, entry.entryId);
            // 少数网关把原因放在顶层 error 字符串里，error_code 仍是 0
            NSString *errName = LHPanStr(json[@"error"]);

            if (LHPanXLErrorStatus(status) || LHPanXLPartialFailed(json) || errName.length
                || (errCode != 0 && errCode != 404)) {
                // 转存失败也可能文件早就存在：先在临时目录里按名字确认一次
                [self2 confirmRestoredInFolder:entry session:s folder:folderId captcha:cap completion:^(NSString *url, NSDictionary *h, NSString *err) {
                    if (url.length) { completion(url, h, nil); return; }
                    NSString *msg = errDesc.length ? errDesc : (errName.length ? errName : [NSString stringWithFormat:@"错误 %ld", (long)errCode]);
                    if (attempt < 3) {
                        [self2 performRestore:entry session:s folder:folderId captcha:cap attempt:attempt + 1 completion:completion];
                        return;
                    }
                    completion(nil, nil, [NSString stringWithFormat:@"迅雷：%@", msg]);
                }];
                return;
            }

            if (trace.length) {
                [self2 finishRestoreForEntry:entry session:s captcha:cap candidate:trace folder:folderId completion:completion];
                return;
            }
            NSString *direct = LHPanStr(json[@"file_id"]);
            if (LHPanXLCompleteStatus(status) && direct.length) {
                [self2 finishRestoreForEntry:entry session:s captcha:cap candidate:direct folder:folderId completion:completion];
                return;
            }
            if (taskId.length) {
                [LHTools toast:@"正在把文件取到本机…"];
                [self2 pollRestore:taskId entry:entry folder:folderId candidate:direct
                           attempt:0 session:s captcha:cap authRetried:NO completion:completion];
                return;
            }
            if (LHPanXLCompleteStatus(status)) {
                [self2 confirmRestoredInFolder:entry session:s folder:folderId captcha:cap completion:completion];
                return;
            }
            [self2 pollRestore:taskId.length ? taskId : @"" entry:entry folder:folderId candidate:direct
                       attempt:0 session:s captcha:cap authRetried:NO completion:completion];
        });
    }];
}

- (void)pollRestore:(NSString *)taskId entry:(LHPanEntry *)entry folder:(NSString *)folderId
          candidate:(NSString *)candidate attempt:(NSInteger)attempt session:(LHPanSession *)s
            captcha:(NSString *)captcha authRetried:(BOOL)authRetried
         completion:(void (^)(NSString *, NSDictionary *, NSString *))completion {
    if (taskId.length == 0) {
        [self confirmRestoredInFolder:entry session:s folder:folderId captcha:captcha completion:completion];
        return;
    }
    if (attempt > 90) {
        [self confirmRestoredInFolder:entry session:s folder:folderId captcha:captcha completion:^(NSString *url, NSDictionary *h, NSString *err) {
            if (url.length) { completion(url, h, nil); return; }
            completion(nil, nil, @"文件还在处理中（大文件会更久），稍等一下再点下载。");
        }];
        return;
    }
    // 官方转存任务查询带 type=share；少这个参数时部分账号读不到 phase。
    NSString *u = [NSString stringWithFormat:
        @"https://api-pan.xunlei.com/drive/v1/tasks/%@?type=share",
        [LHTools encodeURIComponent:taskId]];
    __weak typeof(self) weakSelf = self;
    [self callShareGET:u captcha:captcha completion:^(NSDictionary *json, NSString *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        if (error) {
            if (!authRetried && LHPanXLAuthError(error)) {
                [LHPanKit healCredentialFromWebForProvider:@"xunlei" force:YES completion:^(LHPanCredential *cred) {
                    __strong typeof(weakSelf) strongSelf2 = weakSelf;
                    if (!strongSelf2) return;
                    if ([strongSelf2 authorizationHeader].length == 0) {
                        completion(nil, nil, [NSString stringWithFormat:@"迅雷：%@", error]);
                        return;
                    }
                    [strongSelf2 pollRestore:taskId entry:entry folder:folderId candidate:candidate
                                     attempt:attempt session:s captcha:captcha authRetried:YES completion:completion];
                }];
                return;
            }
            if (attempt < 3) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.9 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    [strongSelf pollRestore:taskId entry:entry folder:folderId candidate:candidate
                                    attempt:attempt + 1 session:s captcha:captcha authRetried:authRetried completion:completion];
                });
                return;
            }
            [strongSelf confirmRestoredInFolder:entry session:s folder:folderId captcha:captcha completion:completion];
            return;
        }

        NSString *status = LHPanXLStatus(json);
        NSString *fresh = LHPanXLTraceId(json, entry.entryId);
        NSString *active = fresh.length ? fresh : candidate;
        NSInteger code = [LHPanXLFind(json, @[@"error_code"], 6) integerValue];

        if (LHPanXLErrorStatus(status) || LHPanXLPartialFailed(json) || (code != 0 && code != 404 && code != 400)) {
            NSString *desc = LHPanXLString(json, @[@"error_description", @"message", @"error_detail"]);
            [strongSelf confirmRestoredInFolder:entry session:s folder:folderId captcha:captcha completion:^(NSString *url, NSDictionary *h, NSString *err) {
                if (url.length) { completion(url, h, nil); return; }
                completion(nil, nil, [NSString stringWithFormat:@"迅雷：%@", desc.length ? desc : @"任务失败，可能是空间不足或文件被限制"]);
            }];
            return;
        }
        if (LHPanXLCompleteStatus(status)) {
            [strongSelf finishRestoreForEntry:entry session:s captcha:captcha candidate:active folder:folderId completion:completion];
            return;
        }
        NSTimeInterval delay = attempt < 15 ? 0.8 : 1.4;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [strongSelf pollRestore:taskId entry:entry folder:folderId candidate:active
                            attempt:attempt + 1 session:s captcha:captcha authRetried:authRetried completion:completion];
        });
    }];
}

- (void)finishRestoreForEntry:(LHPanEntry *)entry session:(LHPanSession *)s captcha:(NSString *)captcha
                    candidate:(NSString *)candidate folder:(NSString *)folderId
                   completion:(void (^)(NSString *, NSDictionary *, NSString *))completion {
    if (candidate.length) {
        __weak typeof(self) weakSelf = self;
        [self resolveRestored:candidate session:s captcha:captcha attempt:0 completion:^(NSString *url, NSDictionary *h, NSString *err) {
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;
            if (url.length) { completion(url, h, nil); return; }
            [strongSelf confirmRestoredInFolder:entry session:s folder:folderId captcha:captcha completion:completion];
        }];
        return;
    }
    [self confirmRestoredInFolder:entry session:s folder:folderId captcha:captcha completion:completion];
}

/// 转存完成后，在临时目录里按「同名（含 (1) 副本）+ 同大小 + 最新」找出新文件。
- (void)confirmRestoredInFolder:(LHPanEntry *)entry session:(LHPanSession *)s folder:(NSString *)folderId
                      captcha:(NSString *)captcha
                     completion:(void (^)(NSString *, NSDictionary *, NSString *))completion {
    [LHTools toast:@"正在确认转存结果…"];
    [self listFolderFiles:folderId session:s captcha:captcha completion:^(NSArray<NSDictionary *> *files, NSString *error) {
        if (error) { completion(nil, nil, [NSString stringWithFormat:@"迅雷：%@", error]); return; }
        NSDictionary *best = LHPanXLMatchFile(files, entry);
        NSString *fid = LHPanStr(best[@"id"]);
        if (fid.length == 0) {
            completion(nil, nil, @"文件没有同步到下载列表。可以点重试，或用浏览器打开分享页下载。");
            return;
        }
        [self resolveRestored:fid session:s captcha:captcha attempt:0 completion:completion];
    }];
}

- (void)listFolderFiles:(NSString *)folderId session:(LHPanSession *)s captcha:(NSString *)captcha
             completion:(void (^)(NSArray<NSDictionary *> *, NSString *))completion {
    NSString *filter = [LHTools encodeURIComponent:@"{\"trashed\":{\"eq\":false}}"];
    NSString *u = [NSString stringWithFormat:
        @"https://api-pan.xunlei.com/drive/v1/files?parent_id=%@&limit=100&space=&filters=%@",
        [LHTools encodeURIComponent:folderId ?: @""], filter];
    __weak typeof(self) weakSelf = self;
    [self callShareGET:u captcha:captcha completion:^(NSDictionary *json, NSString *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        if (error) { completion(nil, error); return; }
        NSDictionary *data = [strongSelf payload:json];
        NSArray *files = data[@"files"];
        completion([files isKindOfClass:NSArray.class] ? files : @[], nil);
    }];
}

- (void)resolveRestored:(NSString *)fileId session:(LHPanSession *)s captcha:(NSString *)captcha
                attempt:(NSInteger)attempt
             completion:(void (^)(NSString *, NSDictionary *, NSString *))completion {
    if (fileId.length == 0) { completion(nil, nil, @"转存结果没有文件 ID"); return; }
    if (attempt > 6) {
        completion(nil, nil, @"下载链接还没生成，稍等一下再点一次下载。");
        return;
    }
    // 官方取详情用 usage=PLAY，返回 links["application/octet-stream"].url；
    // 老接口用 usage=CONSUME 给 web_content_link。两个都试，谁给链接用谁。
    BOOL play = (attempt % 2 == 0);
    NSString *u = play
        ? [NSString stringWithFormat:
           @"https://api-pan.xunlei.com/drive/v1/files/%@?_magic=2021&usage=PLAY&thumbnail_size=SIZE_LARGE&with=hdr10&with=subtitle_files&with=task&with=public_share_tag",
           [LHTools encodeURIComponent:fileId]]
        : [NSString stringWithFormat:
           @"https://api-pan.xunlei.com/drive/v1/files/%@?space=&usage=CONSUME",
           [LHTools encodeURIComponent:fileId]];
    __weak typeof(self) weakSelf = self;
    [self callShareGET:u captcha:captcha completion:^(NSDictionary *json, NSString *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        if (error) {
            if ([error containsString:@"404"] || [error containsString:@"403"] || [error containsString:@"401"]
                || [error containsString:@"认证"] || [error containsString:@"登录"]) {
                completion(nil, nil, error);
                return;
            }
            if (attempt < 2) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.7 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    [strongSelf resolveRestored:fileId session:s captcha:captcha attempt:attempt + 1 completion:completion];
                });
            } else {
                completion(nil, nil, error);
            }
            return;
        }
        NSDictionary *data = [strongSelf payload:json];
        NSDictionary *info = [data[@"file_info"] isKindOfClass:NSDictionary.class] ? data[@"file_info"]
                            : ([data[@"file"] isKindOfClass:NSDictionary.class] ? data[@"file"] : data);
        NSString *dl = LHPanXLLink(info);
        if (dl.length) {
            completion(dl, [strongSelf playHeaders], nil);
            return;
        }
        NSInteger code = [LHPanXLFind(json, @[@"error_code"], 6) integerValue];
        if (code == 404 || [LHPanStr(json[@"error_description"]).lowercaseString containsString:@"not found"]) {
            completion(nil, nil, @"转存文件 ID 无效");
            return;
        }
        NSTimeInterval delay = attempt < 3 ? 0.7 : 1.2;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [strongSelf resolveRestored:fileId session:s captcha:captcha attempt:attempt + 1 completion:completion];
        });
    }];
}

- (NSString *)loginHintForError:(NSString *)error {
    // 只有「登录令牌 / 登录态」才算登录问题。转存任务超时、空间不足
    // 都不该把用户赶去重新登录。
    if ([error containsString:@"登录令牌"] || [error containsString:@"登录态"] || [error containsString:@"401"]) {
        return @"迅雷云盘：到「设置 → 网盘与账号 → 迅雷云盘」登录一次，登录后停两秒再关页面。";
    }
    return nil;
}

@end

#pragma mark - 注册表

@implementation LHPanKit

+ (NSArray<LHPanProvider *> *)allProviders {
    static NSArray *list = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        list = @[[LHPanAliyun new], [LHPan123 new], [LHPanQuark new], [LHPanUC new],
                 [LHPanXunlei new], [LHPan189 new], [LHPan139 new], [LHPanBaidu new]];
    });
    return list;
}

+ (LHPanProvider *)providerForURL:(NSString *)url {
    if (url.length == 0) return nil;
    for (LHPanProvider *p in [self allProviders]) {
        if ([[p class] matches:url]) return p;
    }
    return nil;
}

+ (BOOL)isPanURL:(NSString *)url {
    return [self providerForURL:url] != nil;
}

+ (NSArray<NSString *> *)supportedPlatforms {
    NSMutableArray *a = [NSMutableArray array];
    for (LHPanProvider *p in [self allProviders]) [a addObject:[[p class] platformName]];
    return a;
}

+ (NSDictionary<NSString *, NSDictionary *> *)cookieFields {
    return @{@"quark": @{@"name": @"夸克网盘 Cookie",
                         @"hint": @"网页版登录后复制整条 Cookie，含 __pus、__puus"},
             @"uc": @{@"name": @"UC 网盘 Cookie",
                      @"hint": @"网页版登录后复制整条 Cookie，含 __pus、__puus"},
             @"baidu": @{@"name": @"百度网盘 Cookie",
                         @"hint": @"网页版登录后复制，至少包含 BDUSS"},
             @"pan123": @{@"name": @"123 云盘 Cookie",
                          @"hint": @"分享直链一般无需 Cookie，遇到限流再填"},
             @"tianyi": @{@"name": @"天翼云盘 Cookie",
                          @"hint": @"网页版登录后复制，含 COOKIE_LOGIN_USER"},
             @"caiyun": @{@"name": @"移动云盘 Cookie",
                          @"hint": @"网页版登录后复制，含 Os_SSo_Sid、RMKEY"},
             @"xunlei": @{@"name": @"迅雷云盘凭据",
                          @"hint": @"网页版登录后复制 Cookie（pan_auth），或直接粘贴请求头里的 Authorization"}};
}

+ (NSString *)cookieForProvider:(NSString *)providerId {
    if (providerId.length == 0) return @"";
    // 优先用网页登录抓下来的凭据（Keychain / 偏好）
    LHPanCredential *cred = [self credentialForProvider:providerId];
    if (cred.cookie.length) return cred.cookie;
    // 兼容 2.2 之前手填的 Cookie
    NSString *key = [@"panCookie." stringByAppendingString:providerId];
    return [NSUserDefaults.standardUserDefaults stringForKey:key] ?: @"";
}

+ (void)dropTokenForProvider:(NSString *)providerId {
    if (providerId.length == 0) return;
    LHPanCredential *c = [self credentialForProvider:providerId];
    if (!c || c.token.length == 0) return;
    c.token = @"";
    [self saveCredential:c forProvider:providerId];
    LHLogW(@"网盘", @"%@ 的登录令牌已清空（Cookie 保留）", providerId);
}

+ (BOOL)tokenExpiredForProvider:(NSString *)providerId {
    LHPanCredential *c = [self credentialForProvider:providerId];
    if (!c || c.token.length == 0) return NO;
    NSTimeInterval exp = LHPanJWTExpiry(c.token);
    if (exp <= 0) return NO;                       // 不是 JWT，判断不了
    NSTimeInterval now = [NSDate date].timeIntervalSince1970;
    if (exp + 30 >= now) return NO;

    // 迅雷的 Cookie 里可能还有一张没过期的 pan_auth，那登录态其实还能用
    for (NSString *pair in [c.cookie componentsSeparatedByString:@";"]) {
        NSString *item = [pair stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        NSRange eq = [item rangeOfString:@"="];
        if (eq.location == NSNotFound) continue;
        NSString *key = [[item substringToIndex:eq.location] lowercaseString];
        if (![key isEqualToString:@"pan_auth"] && ![key isEqualToString:@"authorization"]) continue;
        NSString *val = [item substringFromIndex:eq.location + 1];
        NSTimeInterval e2 = LHPanJWTExpiry([val stringByRemovingPercentEncoding] ?: val);
        if (e2 == 0 || e2 + 30 >= now) return NO;
    }
    return YES;
}

/// 各平台的「登录失效」文案不一样：迅雷是 unauthenticated，百度是「请先登录」，
/// 夸克是「登录态失效」，123 是 code 401。这里只看关键词，命中才触发续期重试。
+ (BOOL)isAuthFailureText:(NSString *)text {
    if (text.length == 0) return NO;
    NSString *s = text.lowercaseString;
    // 参数类错误不是登录问题：share_id 不合法、提取码错误、分享不存在，
    // 续期多少次都没用，反而刷屏日志、还把用户困在续期的等待里。
    NSArray<NSString *> *notAuth = @[@"参数错误", @"invalid_argument", @"share_id can not",
                                     @"分享已取消", @"分享不存在", @"分享已失效", @"提取码",
                                     @"pass_code", @"share not found", @"文件不存在"];
    for (NSString *k in notAuth) if ([s containsString:k]) return NO;
    NSArray<NSString *> *keys = @[@"401", @"403", @"unauthorized", @"unauthenticated",
                                  @"登录态", @"登录已过期", @"登录过期", @"未登录",
                                  @"请先登录", @"请重新登录", @"认证失败", @"鉴权",
                                  @"token is expired", @"invalid_grant", @"invalid token",
                                  @"access token", @"authorization"];
    for (NSString *k in keys) if ([s containsString:k]) return YES;
    return NO;
}

+ (BOOL)credentialExpiringSoonForProvider:(NSString *)providerId {
    LHPanCredential *c = [self credentialForProvider:providerId];
    if (!c || !c.isValid) return NO;
    NSTimeInterval now = [NSDate date].timeIntervalSince1970;
    NSTimeInterval exp = LHPanJWTExpiry(c.token);
    if (exp > 0) {
        NSTimeInterval left = exp - now;
        if (left <= 0) return YES;
        // 按 token 自己的寿命决定什么时候续，而不是固定 12 小时。
        // 迅雷的 access_token 只有两小时，固定阈值会让每一次解析都去开网页续期：
        // 日志成对刷「静默续期成功」，用户还要白等一次取票。
        NSTimeInterval iat = LHPanJWTIssuedAt(c.token);
        NSTimeInterval life = (iat > 0 && exp > iat) ? (exp - iat) : 0;
        NSTimeInterval window = life > 0 ? MIN(6 * 3600, MAX(600, life * 0.2)) : 6 * 3600;
        return left < window;
    }
    // Cookie 类平台没有 exp：按上次抓取时间定期回页面续一次，别放到自然失效
    return c.savedAt > 0 && (now - c.savedAt) > 7 * 86400;
}

+ (void)renewCredentialForProvider:(NSString *)providerId
                        completion:(void (^)(BOOL))completion {
    if (providerId.length == 0) { if (completion) completion(NO); return; }
    LHPanCredential *old = [self credentialForProvider:providerId];
    if (!old || !old.isValid) { if (completion) completion(NO); return; }

    // 续期失败的冷却：刚试过而且没换到新票，就别让每次点解析都再等一遍。
    // 令牌真过期时仍会按现有凭据去请求（迅雷会自动降级匿名），不会卡死。
    static NSMutableDictionary<NSString *, NSNumber *> *cooldown = nil;
    static NSMutableDictionary<NSString *, NSMutableArray *> *waiters = nil;
    static NSString *running = nil;
    NSTimeInterval now = [NSDate date].timeIntervalSince1970;

    @synchronized (self) {
        if (!cooldown) { cooldown = [NSMutableDictionary dictionary]; waiters = [NSMutableDictionary dictionary]; }
        NSNumber *until = cooldown[providerId];
        if (until && now < until.doubleValue) {
            if (completion) completion(NO);
            return;
        }
        // 同一平台已经在续：挂到等待队列，复用这一次的结果。
        // 以前只挡「不同平台」，同一平台并发会同时开两个 healer，
        // 日志里就会成对出现「静默续期成功」。
        if ([running isEqualToString:providerId]) {
            NSMutableArray *q = waiters[providerId] ?: [NSMutableArray array];
            if (completion) [q addObject:[completion copy]];
            waiters[providerId] = q;
            return;
        }
        // healer 的回调挂在同一个 WebView 上，不同平台绝不能同时跑
        if (running.length) { if (completion) completion(NO); return; }
        running = providerId;
    }

    // 续期是在解析链路上同步等的，必须有兜底：接口或 healer 万一没回调，
    // 也不能把「开始解析」卡死在这里。
    __block BOOL finished = NO;
    void (^finish)(BOOL) = ^(BOOL ok) {
        NSArray *pending = nil;
        @synchronized (self) {
            if (finished) return;
            finished = YES;
            running = nil;
            if (ok) {
                [cooldown removeObjectForKey:providerId];
            } else {
                // 10 分钟内不再为这个平台阻塞式续期
                cooldown[providerId] = @([[NSDate date] timeIntervalSince1970] + 600);
            }
            pending = [waiters[providerId] copy] ?: @[];
            [waiters removeObjectForKey:providerId];
        }
        for (void (^cb)(BOOL) in pending) cb(ok);
        if (completion) completion(ok);
    };
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(9.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (!finished) {
            LHLogW(@"登录", @"%@ 静默续期超时，先按现有凭据继续", providerId);
            finish(NO);
        }
    });

    void (^healFromWeb)(void) = ^{
        LHLogI(@"登录", @"%@ 回网页取新票", providerId);
        [self healCredentialFromWebForProvider:providerId force:YES completion:^(LHPanCredential *cred) {
            BOOL ok = cred.isValid && ![self tokenExpiredForProvider:providerId];
            LHLogI(@"登录", @"%@ 静默续期%@", providerId, ok ? @"成功" : @"未拿到新票，需要重新登录");
            finish(ok);
        }];
    };

    // 迅雷有标准 OAuth 续期接口：一次往返就换到新票，比开 WebView 快得多
    if ([providerId isEqualToString:@"xunlei"] && old.refreshToken.length > 8) {
        LHLogI(@"登录", @"%@ 用 refresh_token 续期", providerId);
        void (^onRefresh)(NSString *, NSString *, NSString *) = ^(NSString *access, NSString *newRefresh, NSString *error) {
            if (access.length > 8) {
                LHPanCredential *fresh = [self credentialForProvider:providerId] ?: old;
                fresh.token = access;
                if (newRefresh.length > 8) fresh.refreshToken = newRefresh;
                fresh.savedAt = [NSDate date].timeIntervalSince1970;
                [self saveCredential:fresh forProvider:providerId];
                LHLogI(@"登录", @"%@ refresh_token 续期成功%@", providerId,
                       (newRefresh.length > 8 && ![newRefresh isEqualToString:old.refreshToken]) ? @"（已轮换）" : @"");
                finish(YES);
                return;
            }
            LHLogW(@"登录", @"%@ refresh_token 续期失败：%@，改用网页静默续期", providerId, error ?: @"-");
            healFromWeb();
        };
        LHPanRefreshXunleiToken(old.refreshToken, onRefresh);
        return;
    }
    healFromWeb();
}

@end


