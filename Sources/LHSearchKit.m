//
//  LHSearchKit.m
//  文件下载助手 — 网盘资源聚合搜索 / GitHub 开源项目搜索
//

#import "LHSearchKit.h"
#import "LHCore.h"

#pragma mark - 结果模型

@implementation LHSearchLink

- (NSString *)shareURLWithPassword {
    if (self.url.length == 0) return @"";
    NSString *base = self.url;
    while ([base hasSuffix:@"?"] || [base hasSuffix:@"&"]) {
        base = [base substringToIndex:base.length - 1];
    }
    if (self.password.length == 0) return base;
    NSString *sep = [base containsString:@"?"] ? @"&" : @"?";
    // 链接本身已经带了 pwd 就不再重复拼
    if ([base rangeOfString:@"pwd=" options:NSCaseInsensitiveSearch].location != NSNotFound) return base;
    return [NSString stringWithFormat:@"%@%@pwd=%@", base, sep, self.password];
}

- (NSString *)dedupeKey {
    NSString *u = [self.url stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if (u.length == 0) return self.title ?: @"";
    // 去掉提取码等查询参数，只留 host + path，避免同一分享因参数不同被当成两条
    NSRange q = [u rangeOfString:@"?"];
    if (q.location != NSNotFound) u = [u substringToIndex:q.location];
    while ([u hasSuffix:@"&"] || [u hasSuffix:@"?"] || [u hasSuffix:@"/"]) {
        u = [u substringToIndex:u.length - 1];
    }
    return u.lowercaseString;
}

@end

@implementation LHGithubRepo

- (NSString *)archiveURL {
    if (self.fullName.length == 0) return @"";
    NSString *branch = self.defaultBranch.length ? self.defaultBranch : @"main";
    return [NSString stringWithFormat:@"https://github.com/%@/archive/refs/heads/%@.zip",
            self.fullName, [LHTools encodeURIComponent:branch]];
}

@end

@implementation LHGithubAsset
@end

@implementation LHGithubRelease
@end

#pragma mark - 网络与文本工具

/// 统一 GET / POST，回调切回主线程
static void LHRequest(NSString *method, NSString *url, NSDictionary<NSString *, NSString *> *headers,
                      NSData *_Nullable body, void (^done)(NSData *_Nullable data, NSInteger status, NSString *_Nullable error)) {
    NSURL *u = [NSURL URLWithString:url];
    if (!u) { done(nil, 0, @"链接格式不对"); return; }
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:u];
    req.HTTPMethod = method;
    req.timeoutInterval = 18;
    // GitHub 给接口响应加了 max-age=60，GET 命中本地缓存时，刚 Star / 取消 Star 的结果会被旧列表盖回去。
    if ([u.host.lowercaseString isEqualToString:@"api.github.com"]) {
        req.cachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    }
    [headers enumerateKeysAndObjectsUsingBlock:^(NSString *k, NSString *v, BOOL *stop) {
        [req setValue:v forHTTPHeaderField:k];
    }];
    if (body) req.HTTPBody = body;

    NSURLSessionDataTask *task = [NSURLSession.sharedSession dataTaskWithRequest:req
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            NSInteger code = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (error) {
                    done(nil, code, error.localizedDescription ?: @"网络请求失败");
                    return;
                }
                done(data, code, nil);
            });
        }];
    [task resume];
}

static id LHJSON(NSData *data) {
    if (data.length == 0) return nil;
    id obj = [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingAllowFragments error:NULL];
    return obj;
}

static NSString *LHStripTags(NSString *html) {
    if (html.length == 0) return @"";
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"<[^>]+>" options:0 error:NULL];
    NSString *s = [re stringByReplacingMatchesInString:html options:0 range:NSMakeRange(0, html.length) withTemplate:@""];
    s = [s stringByReplacingOccurrencesOfString:@"&nbsp;" withString:@" "];
    s = [s stringByReplacingOccurrencesOfString:@"&amp;" withString:@"&"];
    s = [s stringByReplacingOccurrencesOfString:@"&lt;" withString:@"<"];
    s = [s stringByReplacingOccurrencesOfString:@"&gt;" withString:@">"];
    s = [s stringByReplacingOccurrencesOfString:@"&quot;" withString:@"\""];
    s = [s stringByReplacingOccurrencesOfString:@"&#39;" withString:@"'"];
    return [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

static NSString *LHUnescapeAttr(NSString *s) {
    if (s.length == 0) return @"";
    NSString *r = [s stringByReplacingOccurrencesOfString:@"&amp;" withString:@"&"];
    r = [r stringByReplacingOccurrencesOfString:@"&quot;" withString:@"\""];
    r = [r stringByReplacingOccurrencesOfString:@"&#39;" withString:@"'"];
    r = [r stringByReplacingOccurrencesOfString:@"&lt;" withString:@"<"];
    r = [r stringByReplacingOccurrencesOfString:@"&gt;" withString:@">"];
    return [r stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

static NSString *LHFirstGroup(NSString *pattern, NSString *text, NSInteger group, NSRegularExpressionOptions opts) {
    if (text.length == 0) return @"";
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:pattern options:opts error:NULL];
    NSTextCheckingResult *m = [re firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
    if (!m || group >= (NSInteger)m.numberOfRanges) return @"";
    NSRange r = [m rangeAtIndex:group];
    if (r.location == NSNotFound) return @"";
    return [text substringWithRange:r];
}

#pragma mark - 平台映射

/// yunso 对没有 Cookie 的请求会弹人机验证；带上任意 PHPSESSID 就直接返回结果。
/// 每次启动随机生成一个，避免固定值被风控。
static NSString *LHYunsoCookie(void) {
    static NSString *cookie = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *chars = @"abcdefghijklmnopqrstuvwxyz0123456789";
        NSMutableString *s = [NSMutableString stringWithString:@"PHPSESSID="];
        for (NSInteger i = 0; i < 26; i++) {
            [s appendFormat:@"%C", [chars characterAtIndex:arc4random_uniform((uint32_t)chars.length)]];
        }
        cookie = s;
    });
    return cookie;
}

@implementation LHSearchKit

+ (NSString *)platformForURL:(NSString *)url {
    NSString *u = (url ?: @"").lowercaseString;
    if (u.length == 0) return @"other";
    if ([u containsString:@"pan.baidu.com"] || [u containsString:@"yun.baidu.com"]) return @"baidu";
    if ([u containsString:@"pan.quark.cn"]) return @"quark";
    if ([u containsString:@"drive.uc.cn"] || [u containsString:@"fast.uc.cn"]) return @"uc";
    if ([u containsString:@"alipan.com"] || [u containsString:@"aliyundrive.com"]) return @"aliyun";
    if ([u containsString:@"pan.xunlei.com"]) return @"xunlei";
    if ([u containsString:@"cloud.189.cn"]) return @"tianyi";
    if ([u containsString:@"yun.139.com"] || [u containsString:@"caiyun.139.com"]) return @"caiyun";
    if ([u containsString:@"123pan.com"] || [u containsString:@"123684.com"] ||
        [u containsString:@"123865.com"] || [u containsString:@"123912.com"] ||
        [u containsString:@"123592.com"] || [u containsString:@"123pan.cn"]) return @"pan123";
    if ([u containsString:@"115.com"] || [u containsString:@"115cdn.com"]) return @"pan115";
    if ([u containsString:@"weiyun.com"]) return @"weiyun";
    if ([u containsString:@"lanzou"] || [u containsString:@"woozooo.com"]) return @"lanzou";
    if ([u containsString:@"mypikpak.com"] || [u containsString:@"pikpak.com"]) return @"pikpak";
    if ([u containsString:@"huazhong"] || [u containsString:@"huawei.com"]) return @"huawei";
    if ([u containsString:@"mi.com"]) return @"xiaomi";
    if ([u containsString:@"vdisk.weibo.com"]) return @"vdisk";
    if ([u containsString:@"drive.google.com"]) return @"gdrive";
    if ([u containsString:@"mega.nz"]) return @"mega";
    return @"other";
}

+ (NSString *)platformNameForId:(NSString *)platformId {
    static NSDictionary *map = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        map = @{@"baidu": @"百度网盘", @"quark": @"夸克网盘", @"uc": @"UC 网盘",
                @"aliyun": @"阿里云盘", @"xunlei": @"迅雷云盘", @"tianyi": @"天翼云盘",
                @"caiyun": @"移动云盘", @"pan123": @"123 云盘", @"pan115": @"115 网盘",
                @"weiyun": @"腾讯微云", @"lanzou": @"蓝奏云", @"pikpak": @"PikPak",
                @"huawei": @"华为云空间", @"xiaomi": @"小米云盘", @"vdisk": @"新浪微盘",
                @"gdrive": @"Google Drive", @"mega": @"MEGA", @"other": @"其他网盘"};
    });
    NSString *n = map[platformId ?: @""];
    return n.length ? n : @"其他网盘";
}

+ (NSArray<NSArray<NSString *> *> *)platformFilters {
    return @[@[@"all", @"全部"], @[@"quark", @"夸克"], @[@"aliyun", @"阿里"],
             @[@"baidu", @"百度"], @[@"xunlei", @"迅雷"], @[@"uc", @"UC"],
             @[@"tianyi", @"天翼"], @[@"pan123", @"123"], @[@"caiyun", @"移动"],
             @[@"other", @"其他"]];
}

#pragma mark 网盘搜索

+ (void)searchPan:(NSString *)keyword
       completion:(void (^)(NSArray<LHSearchLink *> *_Nullable items, NSString *_Nullable error))completion {
    NSString *kw = [keyword stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (kw.length == 0) {
        completion(@[], nil);
        return;
    }

    dispatch_group_t group = dispatch_group_create();
    NSMutableArray<LHSearchLink *> *all = [NSMutableArray array];
    NSLock *lock = [NSLock new];
    __block NSInteger failures = 0;
    __block NSString *lastError = nil;

    void (^collect)(NSArray<LHSearchLink *> *, NSString *) = ^(NSArray<LHSearchLink *> *items, NSString *err) {
        [lock lock];
        if (items.count) [all addObjectsFromArray:items];
        if (err.length) { failures++; lastError = err; }
        [lock unlock];
    };

    dispatch_group_enter(group);
    [self searchYunso:kw completion:^(NSArray<LHSearchLink *> *items, NSString *error) {
        collect(items, error);
        dispatch_group_leave(group);
    }];

    dispatch_group_enter(group);
    [self searchQuarkRes:kw completion:^(NSArray<LHSearchLink *> *items, NSString *error) {
        collect(items, error);
        dispatch_group_leave(group);
    }];

    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        NSArray<LHSearchLink *> *merged = [self mergeItems:all];
        if (merged.count == 0) {
            NSString *msg = failures >= 2
                ? [NSString stringWithFormat:@"搜索源暂时不可用：%@", lastError ?: @"网络异常"]
                : @"没有找到相关资源，换个关键词试试";
            completion(@[], msg);
            return;
        }
        completion(merged, nil);
    });
}

/// 合并去重：同一分享保留信息最全的一条；再按平台聚合度排序
+ (NSArray<LHSearchLink *> *)mergeItems:(NSArray<LHSearchLink *> *)items {
    NSMutableDictionary<NSString *, LHSearchLink *> *map = [NSMutableDictionary dictionary];
    for (LHSearchLink *it in items) {
        if (it.url.length == 0) continue;
        if (it.platform.length == 0) it.platform = [self platformForURL:it.url];
        if (it.platformName.length == 0) it.platformName = [self platformNameForId:it.platform];
        NSString *key = [it dedupeKey];
        LHSearchLink *old = map[key];
        if (!old) { map[key] = it; continue; }
        // 优先保留有提取码、标题更长、有时间的
        NSInteger oldScore = (old.password.length ? 2 : 0) + (old.title.length > 6 ? 1 : 0);
        NSInteger newScore = (it.password.length ? 2 : 0) + (it.title.length > 6 ? 1 : 0);
        if (newScore > oldScore) map[key] = it;
    }

    NSArray *order = @[@"quark", @"aliyun", @"baidu", @"xunlei", @"uc", @"pan123", @"tianyi", @"caiyun", @"other"];
    NSMutableArray *result = [map.allValues mutableCopy];
    [result sortUsingComparator:^NSComparisonResult(LHSearchLink *a, LHSearchLink *b) {
        NSInteger ia = [order indexOfObject:a.platform];
        NSInteger ib = [order indexOfObject:b.platform];
        if (ia == NSNotFound) ia = order.count;
        if (ib == NSNotFound) ib = order.count;
        if (ia != ib) return ia < ib ? NSOrderedAscending : NSOrderedDescending;
        if (a.password.length != b.password.length) return a.password.length ? NSOrderedAscending : NSOrderedDescending;
        return [b.title compare:a.title];
    }];
    return result;
}

/// yunso：聚合 Bing / Google 的网盘分享索引，返回 HTML 片段（参考 pansou plugin/yunso）
+ (void)searchYunso:(NSString *)keyword completion:(void (^)(NSArray<LHSearchLink *> *, NSString *))completion {
    NSString *wd = [LHTools encodeURIComponent:keyword];
    NSString *url = [NSString stringWithFormat:
        @"https://www.yunso.net/api/Core/search2?requestID=&mode=90002&scope_content=0&stype=&wd=%@&uk=&page=1&limit=30&screen_filetype=", wd];
    NSDictionary *h = @{@"Accept": @"application/json, text/plain, */*",
                        @"Accept-Language": @"zh-CN,zh;q=0.9",
                        @"Cookie": LHYunsoCookie(),
                        @"Origin": @"https://www.yunso.net",
                        @"Referer": [NSString stringWithFormat:@"https://www.yunso.net/index/user/s?wd=%@", wd],
                        @"User-Agent": @"Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1",
                        @"X-Requested-With": @"XMLHttpRequest"};
    LHRequest(@"POST", url, h, [NSData data], ^(NSData *data, NSInteger status, NSString *error) {
        if (error) { completion(@[], error); return; }
        id json = LHJSON(data);
        if (![json isKindOfClass:NSDictionary.class]) {
            completion(@[], status == 200 ? @"索引返回了无法识别的内容" : [NSString stringWithFormat:@"索引返回 %ld", (long)status]);
            return;
        }
        NSInteger code = [json[@"code"] integerValue];
        NSString *fragment = json[@"data"];
        if (code != 0 || ![fragment isKindOfClass:NSString.class] || fragment.length == 0) {
            NSString *msg = json[@"msg"];
            completion(@[], msg.length ? msg : @"索引暂时没有响应");
            return;
        }
        completion([self parseYunsoHTML:fragment], nil);
    });
}

+ (NSArray<LHSearchLink *> *)parseYunsoHTML:(NSString *)html {
    NSMutableArray *items = [NSMutableArray array];
    NSRegularExpression *cardRe = [NSRegularExpression regularExpressionWithPattern:
        @"<div class=\"layui-card sr-card\"[\\s\\S]*?(?=<div class=\"layui-card sr-card\"|<\\/body|$)"
        options:0 error:NULL];
    NSArray *matches = [cardRe matchesInString:html options:0 range:NSMakeRange(0, html.length)];
    for (NSTextCheckingResult *m in matches) {
        NSString *block = [html substringWithRange:m.range];

        NSString *href = LHFirstGroup(@"<a[^>]*\\burl=\"([^\"]+)\"", block, 1, 0);
        href = LHUnescapeAttr(href);
        if (href.length == 0) continue;

        NSString *title = LHFirstGroup(@"<a[^>]*\\burl=\"[^\"]*\"[^>]*>([\\s\\S]*?)</a>", block, 1, 0);
        title = LHStripTags(title);
        if (title.length == 0) title = [LHTools fileNameFromURL:href] ?: @"未命名资源";

        NSString *pwd = LHFirstGroup(@"\\bpa=\"([^\"]*)\"", block, 1, 0);
        pwd = LHUnescapeAttr(pwd);
        if (pwd.length == 0) {
            pwd = LHFirstGroup(@"[?&](?:pwd|password|code)=([A-Za-z0-9]{3,8})", href, 1, NSRegularExpressionCaseInsensitive);
        }

        NSString *panName = LHFirstGroup(@"<img class=\"sr-type\"[^>]*\\balt=\"([^\"]*)\"", block, 1, 0);
        panName = LHUnescapeAttr(panName);

        NSString *time = LHFirstGroup(@"<i class=\"[^\"]*layui-icon-time[^\"]*\"[^>]*></i>\\s*([0-9]{4}-[0-9]{2}-[0-9]{2}[ T][0-9:]{5,8})", block, 1, 0);
        NSString *count = LHFirstGroup(@"所有文件共计：([^<]*)", block, 1, 0);
        count = [count stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if ([count.uppercaseString containsString:@"N/A"]) count = @"";

        LHSearchLink *it = [LHSearchLink new];
        it.title = title;
        it.url = href;
        it.password = pwd;
        it.platform = [self platformForURL:href];
        it.platformName = panName.length ? panName : [self platformNameForId:it.platform];
        NSMutableArray *bits = [NSMutableArray array];
        if (time.length) [bits addObject:time];
        if (count.length) [bits addObject:count];
        it.detail = [bits componentsJoinedByString:@" · "];
        it.source = @"综合索引";
        [items addObject:it];
    }
    return items;
}

/// quarkres：夸克资源索引，纯 JSON（参考 pansou plugin/quarkres）
+ (void)searchQuarkRes:(NSString *)keyword completion:(void (^)(NSArray<LHSearchLink *> *, NSString *))completion {
    NSString *url = [NSString stringWithFormat:@"https://squark.cc.cd/api/search?kw=%@",
                     [LHTools encodeURIComponent:keyword]];
    NSDictionary *h = @{@"Accept": @"application/json",
                        @"User-Agent": @"Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"};
    LHRequest(@"GET", url, h, nil, ^(NSData *data, NSInteger status, NSString *error) {
        if (error) { completion(@[], error); return; }
        id json = LHJSON(data);
        if (![json isKindOfClass:NSDictionary.class]) { completion(@[], @"夸克索引没有返回数据"); return; }
        NSArray *list = json[@"data"];
        if (![list isKindOfClass:NSArray.class]) {
            completion(@[], json[@"message"] ?: @"夸克索引暂时没有响应");
            return;
        }
        NSMutableArray *out = [NSMutableArray array];
        for (NSDictionary *d in list) {
            if (![d isKindOfClass:NSDictionary.class]) continue;
            NSArray *links = d[@"links"];
            if (![links isKindOfClass:NSArray.class]) continue;
            for (NSDictionary *l in links) {
                if (![l isKindOfClass:NSDictionary.class]) continue;
                NSString *u = l[@"url"];
                if (![u isKindOfClass:NSString.class] || u.length == 0) continue;
                LHSearchLink *it = [LHSearchLink new];
                it.title = [d[@"title"] isKindOfClass:NSString.class] ? d[@"title"] : @"未命名资源";
                it.url = u;
                it.password = [l[@"password"] isKindOfClass:NSString.class] ? l[@"password"] : @"";
                it.platform = [self platformForURL:u];
                it.platformName = [self platformNameForId:it.platform];
                NSString *dt = d[@"datetime"];
                if ([dt isKindOfClass:NSString.class]) it.detail = [dt stringByReplacingOccurrencesOfString:@"T" withString:@" "];
                it.source = @"夸克资源";
                [out addObject:it];
            }
        }
        completion(out, nil);
    });
}

@end

#pragma mark - GitHub

@implementation LHSearchKit (Github)

+ (NSString *)githubToken {
    NSString *t = [LHStore shared].githubToken;
    t = [t stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return t.length ? t : nil;
}

+ (void)setGithubToken:(NSString *)token {
    [LHStore shared].githubToken = token;
    [[LHStore shared] save];
}

+ (BOOL)hasGithubToken {
    return [self githubToken].length > 0;
}

+ (void)fetchGithubUserWithToken:(NSString *)token
                      completion:(void (^)(NSString *_Nullable login,
                                           NSString *_Nullable name,
                                           NSString *_Nullable avatar,
                                           NSString *_Nullable error))completion {
    NSString *t = [token stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (t.length == 0) t = [self githubToken];
    if (t.length == 0) {
        completion(nil, nil, nil, @"还没有填写 GitHub 访问令牌");
        return;
    }
    NSMutableDictionary *h = [[self githubHeaders] mutableCopy];
    h[@"Authorization"] = [@"Bearer " stringByAppendingString:t];
    LHRequest(@"GET", @"https://api.github.com/user", h, nil,
              ^(NSData *data, NSInteger status, NSString *error) {
        id json = LHJSON(data);
        if (status == 200 && [json isKindOfClass:NSDictionary.class]) {
            NSString *login = json[@"login"] ?: @"";
            NSString *name = json[@"name"] ?: @"";
            NSString *avatar = json[@"avatar_url"] ?: @"";
            // 只有校验的是「当前保存的令牌」时才回写账号名
            if (token.length == 0 && login.length) [LHStore shared].githubLogin = login;
            completion(login, name, avatar, nil);
        } else {
            completion(nil, nil, nil, [self githubError:data status:status fallback:error]);
        }
    });
}

+ (NSDictionary<NSString *, NSString *> *)githubHeaders {
    NSMutableDictionary *h = [@{@"Accept": @"application/vnd.github+json",
                                @"X-GitHub-Api-Version": @"2022-11-28",
                                @"User-Agent": @"FileDownloadAssistant"} mutableCopy];
    NSString *token = [self githubToken];
    if (token.length) h[@"Authorization"] = [@"Bearer " stringByAppendingString:token];
    return h;
}

+ (NSString *)githubError:(NSData *)data status:(NSInteger)status fallback:(NSString *)fallback {
    id json = LHJSON(data);
    NSString *msg = [json isKindOfClass:NSDictionary.class] ? json[@"message"] : nil;
    if (status == 401) return @"令牌无效或已过期，请重新填写";
    if (status == 403) {
        if ([msg containsString:@"rate limit"] || [msg containsString:@"API rate"]) {
            return @"GitHub 接口限流了，等一分钟再试，或到「设置 → 网盘与账号 → GitHub」填一个访问令牌";
        }
        return msg.length ? msg : @"GitHub 拒绝了这次请求";
    }
    if (status == 404) return @"仓库不存在或已删除";
    if (status == 422) return @"搜索词不被 GitHub 接受，换一个试试";
    return msg.length ? msg : (fallback.length ? fallback : [NSString stringWithFormat:@"GitHub 返回 %ld", (long)status]);
}

+ (void)searchGithub:(NSString *)keyword
                sort:(NSString *)sort
          completion:(void (^)(NSArray<LHGithubRepo *> *_Nullable repos, NSString *_Nullable error))completion {
    NSString *kw = [keyword stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (kw.length == 0) { completion(@[], nil); return; }

    NSMutableString *url = [NSMutableString stringWithFormat:
        @"https://api.github.com/search/repositories?q=%@&per_page=20&order=desc",
        [LHTools encodeURIComponent:kw]];
    if ([sort isEqualToString:@"stars"]) [url appendString:@"&sort=stars"];
    else if ([sort isEqualToString:@"updated"]) [url appendString:@"&sort=updated"];
    else [url appendString:@"&sort=best-match"];

    LHRequest(@"GET", url, [self githubHeaders], nil, ^(NSData *data, NSInteger status, NSString *error) {
        if (error) { completion(@[], error); return; }
        if (status != 200) {
            completion(@[], [self githubError:data status:status fallback:nil]);
            return;
        }
        id json = LHJSON(data);
        NSArray *items = [json isKindOfClass:NSDictionary.class] ? json[@"items"] : nil;
        if (![items isKindOfClass:NSArray.class]) { completion(@[], @"GitHub 没有返回结果"); return; }
        NSMutableArray *repos = [NSMutableArray array];
        for (NSDictionary *d in items) {
            LHGithubRepo *r = [self repoFromDictionary:d];
            if (r) [repos addObject:r];
        }
        completion(repos, nil);
    });
}

+ (void)trendingGithubSinceDays:(NSInteger)days
                     completion:(void (^)(NSArray<LHGithubRepo *> *_Nullable, NSString *_Nullable))completion {
    NSInteger span = days >= 30 ? 30 : 7;
    NSDate *since = [NSDate dateWithTimeIntervalSinceNow:-span * 86400.0];
    NSDateFormatter *f = [NSDateFormatter new];
    f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    f.timeZone = [NSTimeZone timeZoneWithAbbreviation:@"UTC"];
    f.dateFormat = @"yyyy-MM-dd";
    // 7 天窗口放宽门槛，30 天窗口抬高，避免榜单被小项目铺满
    NSInteger floorStars = span >= 30 ? 300 : 50;
    NSString *q = [NSString stringWithFormat:@"created:>%@ stars:>%ld",
                   [f stringFromDate:since], (long)floorStars];
    NSString *url = [NSString stringWithFormat:
        @"https://api.github.com/search/repositories?q=%@&sort=stars&order=desc&per_page=12",
        [LHTools encodeURIComponent:q]];

    LHRequest(@"GET", url, [self githubHeaders], nil, ^(NSData *data, NSInteger status, NSString *error) {
        if (error) { completion(@[], error); return; }
        if (status != 200) {
            completion(@[], [self githubError:data status:status fallback:@"热门项目暂时取不到"]);
            return;
        }
        id json = LHJSON(data);
        NSArray *items = [json isKindOfClass:NSDictionary.class] ? json[@"items"] : nil;
        if (![items isKindOfClass:NSArray.class]) {
            completion(@[], @"GitHub 没有返回热门项目");
            return;
        }
        NSMutableArray *repos = [NSMutableArray array];
        for (NSDictionary *d in items) {
            LHGithubRepo *r = [self repoFromDictionary:d];
            if (r) [repos addObject:r];
        }
        completion(repos, repos.count ? nil : @"这段时间还没有攒够热度的新项目");
    });
}

+ (LHGithubRepo *)repoFromDictionary:(NSDictionary *)d {
    if (![d isKindOfClass:NSDictionary.class]) return nil;
    NSString *full = d[@"full_name"];
    if (![full isKindOfClass:NSString.class] || full.length == 0) return nil;
    LHGithubRepo *r = [LHGithubRepo new];
    r.fullName = full;
    r.name = [d[@"name"] isKindOfClass:NSString.class] ? d[@"name"] : full;
    NSDictionary *owner = d[@"owner"];
    if ([owner isKindOfClass:NSDictionary.class]) {
        r.owner = [owner[@"login"] isKindOfClass:NSString.class] ? owner[@"login"] : @"";
        r.avatar = [owner[@"avatar_url"] isKindOfClass:NSString.class] ? owner[@"avatar_url"] : @"";
    }
    if (r.owner.length == 0) r.owner = [full componentsSeparatedByString:@"/"].firstObject ?: @"";
    r.summary = [d[@"description"] isKindOfClass:NSString.class] ? d[@"description"] : @"";
    r.language = [d[@"language"] isKindOfClass:NSString.class] ? d[@"language"] : @"";
    r.htmlURL = [d[@"html_url"] isKindOfClass:NSString.class] ? d[@"html_url"] : full;
    r.defaultBranch = [d[@"default_branch"] isKindOfClass:NSString.class] ? d[@"default_branch"] : @"main";
    r.stars = [d[@"stargazers_count"] integerValue];
    r.forks = [d[@"forks_count"] integerValue];
    r.issues = [d[@"open_issues_count"] integerValue];
    r.archived = [d[@"archived"] boolValue];
    NSDictionary *lic = d[@"license"];
    if ([lic isKindOfClass:NSDictionary.class]) {
        NSString *sn = lic[@"spdx_id"];
        r.license = [sn isKindOfClass:NSString.class] && ![sn isEqualToString:@"NOASSERTION"] ? sn : @"";
    }
    NSArray *topics = d[@"topics"];
    if ([topics isKindOfClass:NSArray.class]) {
        NSMutableArray *t = [NSMutableArray array];
        for (id x in topics) if ([x isKindOfClass:NSString.class]) [t addObject:x];
        r.topics = t;
    }
    NSString *updated = d[@"pushed_at"] ?: d[@"updated_at"];
    if ([updated isKindOfClass:NSString.class] && updated.length >= 10) {
        r.updatedText = [[updated substringToIndex:10] stringByReplacingOccurrencesOfString:@"-" withString:@"/"];
    }
    return r;
}

+ (void)githubDetail:(NSString *)fullName
          completion:(void (^)(LHGithubRepo *_Nullable repo,
                               NSArray<LHGithubRelease *> *_Nullable releases,
                               NSString *_Nullable readme,
                               NSString *_Nullable error))completion {
    NSString *full = [fullName stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if (full.length == 0) { completion(nil, @[], nil, @"仓库名是空的"); return; }

    dispatch_group_t group = dispatch_group_create();
    __block LHGithubRepo *repo = nil;
    __block NSArray *releases = @[];
    __block NSString *readme = nil;
    __block NSString *firstError = nil;
    NSLock *lock = [NSLock new];

    dispatch_group_enter(group);
    LHRequest(@"GET", [NSString stringWithFormat:@"https://api.github.com/repos/%@", full],
              [self githubHeaders], nil, ^(NSData *data, NSInteger status, NSString *error) {
        id json = LHJSON(data);
        if (!error && status == 200 && [json isKindOfClass:NSDictionary.class]) {
            LHGithubRepo *r = [self repoFromDictionary:json];
            [lock lock]; repo = r; [lock unlock];
        } else {
            [lock lock];
            if (!firstError.length) firstError = [self githubError:data status:status fallback:error];
            [lock unlock];
        }
        dispatch_group_leave(group);
    });

    dispatch_group_enter(group);
    LHRequest(@"GET", [NSString stringWithFormat:@"https://api.github.com/repos/%@/releases?per_page=6", full],
              [self githubHeaders], nil, ^(NSData *data, NSInteger status, NSString *error) {
        id json = LHJSON(data);
        if (!error && status == 200 && [json isKindOfClass:NSArray.class]) {
            NSMutableArray *out = [NSMutableArray array];
            for (NSDictionary *d in json) {
                if (![d isKindOfClass:NSDictionary.class]) continue;
                LHGithubRelease *rel = [LHGithubRelease new];
                rel.tag = [d[@"tag_name"] isKindOfClass:NSString.class] ? d[@"tag_name"] : @"";
                rel.name = [d[@"name"] isKindOfClass:NSString.class] && [d[@"name"] length] ? d[@"name"] : rel.tag;
                rel.prerelease = [d[@"prerelease"] boolValue];
                NSString *pub = d[@"published_at"];
                if ([pub isKindOfClass:NSString.class] && pub.length >= 10) {
                    rel.publishedText = [pub substringToIndex:10];
                }
                NSMutableArray *assets = [NSMutableArray array];
                NSArray *rawAssets = d[@"assets"];
                if ([rawAssets isKindOfClass:NSArray.class]) {
                    for (NSDictionary *a in rawAssets) {
                        if (![a isKindOfClass:NSDictionary.class]) continue;
                        LHGithubAsset *as = [LHGithubAsset new];
                        as.name = [a[@"name"] isKindOfClass:NSString.class] ? a[@"name"] : @"";
                        as.url = [a[@"browser_download_url"] isKindOfClass:NSString.class] ? a[@"browser_download_url"] : @"";
                        as.size = [a[@"size"] longLongValue];
                        as.downloads = [a[@"download_count"] integerValue];
                        if (as.url.length) [assets addObject:as];
                    }
                }
                rel.assets = assets;
                [out addObject:rel];
            }
            [lock lock]; releases = out; [lock unlock];
        }
        dispatch_group_leave(group);
    });

    dispatch_group_enter(group);
    LHRequest(@"GET", [NSString stringWithFormat:@"https://api.github.com/repos/%@/readme", full],
              [self githubHeaders], nil, ^(NSData *data, NSInteger status, NSString *error) {
        id json = LHJSON(data);
        if (!error && status == 200 && [json isKindOfClass:NSDictionary.class]) {
            NSString *b64 = json[@"content"];
            if ([b64 isKindOfClass:NSString.class]) {
                NSString *clean = [b64 stringByReplacingOccurrencesOfString:@"\n" withString:@""];
                clean = [clean stringByReplacingOccurrencesOfString:@"\r" withString:@""];
                NSData *decoded = [[NSData alloc] initWithBase64EncodedString:clean
                                                                     options:NSDataBase64DecodingIgnoreUnknownCharacters];
                if (decoded.length) {
                    NSString *text = [[NSString alloc] initWithData:decoded encoding:NSUTF8StringEncoding];
                    if (text.length > 120000) {
                        NSRange cut = [text rangeOfString:@"\n" options:NSBackwardsSearch
                                                    range:NSMakeRange(0, 120000)];
                        NSUInteger end = cut.location != NSNotFound ? cut.location : 120000;
                        text = [[text substringToIndex:end]
                                stringByAppendingString:@"\n\n---\n\n*（README 较长，这里只显示前一部分，完整内容请在右上角用浏览器打开）*"];
                    }
                    [lock lock]; readme = text; [lock unlock];
                }
            }
        }
        dispatch_group_leave(group);
    });

    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        if (!repo) {
            completion(nil, @[], nil, firstError.length ? firstError : @"仓库信息读取失败");
            return;
        }
        completion(repo, releases, readme, nil);
    });
}

+ (void)fetchGithubText:(NSString *)fullName
                   path:(NSString *)path
                    ref:(NSString *)ref
             completion:(void (^)(NSString *, NSString *))completion {
    NSString *full = [fullName stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    NSString *p = [path stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    while ([p hasPrefix:@"/"]) p = [p substringFromIndex:1];
    if (full.length == 0 || p.length == 0) { completion(nil, @"文件路径是空的"); return; }

    NSString *encoded = [p stringByAddingPercentEncodingWithAllowedCharacters:
                         [NSCharacterSet URLPathAllowedCharacterSet]] ?: p;
    NSString *url = [NSString stringWithFormat:@"https://api.github.com/repos/%@/contents/%@", full, encoded];
    if (ref.length && ![ref isEqualToString:@"HEAD"]) {
        url = [url stringByAppendingFormat:@"?ref=%@", [LHTools encodeURIComponent:ref]];
    }

    NSMutableDictionary *h = [[self githubHeaders] mutableCopy];
    h[@"Accept"] = @"application/vnd.github.raw";
    LHRequest(@"GET", url, h, nil, ^(NSData *data, NSInteger status, NSString *error) {
        if (error) { completion(nil, error); return; }
        if (status == 404) {
            completion(nil, @"这个文件在仓库里找不到了，可能改名或换了分支");
            return;
        }
        if (status != 200) {
            completion(nil, [self githubError:data status:status fallback:nil]);
            return;
        }
        NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        if (text.length == 0) { completion(nil, @"这个文件不是文本，暂时打不开"); return; }
        if (text.length > 200000) {
            text = [[text substringToIndex:200000]
                    stringByAppendingString:@"\n\n---\n\n*（文件较长，这里只显示前一部分）*"];
        }
        completion(text, nil);
    });
}

@end
