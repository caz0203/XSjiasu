#import "LHServices.h"
#import "LHLog.h"
#import "LHDownload.h"
#import "LHPanKit.h"

#pragma mark - 辅助

static NSString *LHExpandTemplate(NSString *tpl, NSTextCheckingResult *m, NSString *text) {
    if (tpl.length == 0) return nil;
    NSMutableString *out = [tpl mutableCopy];
    for (NSInteger i = (NSInteger)m.numberOfRanges - 1; i >= 1; i--) {
        NSRange r = [m rangeAtIndex:i];
        NSString *val = (r.location == NSNotFound) ? @"" : [text substringWithRange:r];
        [out replaceOccurrencesOfString:[NSString stringWithFormat:@"$%ld", (long)i] withString:val options:0 range:NSMakeRange(0, out.length)];
    }
    return out;
}

static NSString *LHRefererForURL(NSString *url) {
    NSString *host = [NSURLComponents componentsWithString:url].host.lowercaseString ?: @"";
    if ([host containsString:@"douyin"] || [host containsString:@"snssdk"]) return @"https://www.douyin.com/";
    if ([host containsString:@"kuaishou"] || [host containsString:@"chenzhongtech"]) return @"https://www.kuaishou.com/";
    if ([host containsString:@"xiaohongshu"] || [host containsString:@"xhscdn"]) return @"https://www.xiaohongshu.com/";
    if ([host containsString:@"weibo"]) return @"https://weibo.com/";
    if ([host containsString:@"bilibili"] || [host containsString:@"bilivideo"]) return @"https://www.bilibili.com/";
    if ([host containsString:@"ixigua"]) return @"https://www.ixigua.com/";
    NSURLComponents *c = [NSURLComponents componentsWithString:url];
    if (c.scheme && c.host) return [NSString stringWithFormat:@"%@://%@/", c.scheme, c.host];
    return @"";
}

static void LHAddVariant(NSMutableArray *list, NSMutableSet *seen, NSString *url, NSString *label, NSString *kind) {
    if (url.length < 10 || ![url hasPrefix:@"http"]) return;
    if ([seen containsObject:url]) return;
    [seen addObject:url];
    LHMediaVariant *v = [LHMediaVariant new];
    v.url = url;
    v.label = label.length ? label : @"默认";
    v.kind = kind.length ? kind : [LHTools mediaKindOfURL:url];
    [list addObject:v];
}

static NSString *LHTitleFromHTML(NSString *html) {
    NSString *t = [LHTools firstMatch:@"<meta[^>]+property=[\"']og:title[\"'][^>]+content=[\"']([^\"']+)[\"']" in:html group:1];
    if (!t.length) t = [LHTools firstMatch:@"<title[^>]*>([^<]{1,200})</title>" in:html group:1 options:NSRegularExpressionCaseInsensitive];
    if (!t.length) return @"";
    return [[LHTools unescapeHTML:t] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

#pragma mark - GitHub

@implementation LHGithub

+ (void)api:(NSString *)path token:(NSString *)token completion:(void (^)(NSDictionary *, NSString *))completion {
    NSMutableDictionary *h = [@{} mutableCopy];
    h[@"Accept"] = @"application/vnd.github+json";
    if (token.length) h[@"Authorization"] = [@"Bearer " stringByAppendingString:token];
    [LHHTTP GET:[@"https://api.github.com" stringByAppendingString:path] headers:h completion:^(NSData *data, NSHTTPURLResponse *resp, NSError *error) {
        if (error && !data.length) { completion(nil, error.localizedDescription); return; }
        NSDictionary *json = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
        if (![json isKindOfClass:NSDictionary.class]) { completion(nil, @"GitHub 返回格式异常"); return; }
        if (resp.statusCode >= 400) {
            NSString *msg = json[@"message"] ?: [NSString stringWithFormat:@"HTTP %ld", (long)resp.statusCode];
            if (resp.statusCode == 403) msg = @"GitHub API 频率受限，请在设置中填入 Token";
            if (resp.statusCode == 404) msg = @"仓库不存在或为私有（需 Token）";
            completion(nil, msg);
            return;
        }
        completion(json, nil);
    }];
}

+ (void)resolveURL:(NSString *)url token:(NSString *)token completion:(LHResolveBlock)completion {
    NSString *clean = url;
    NSRange hash = [clean rangeOfString:@"#"];
    if (hash.location != NSNotFound) clean = [clean substringToIndex:hash.location];

    if ([clean containsString:@"raw.githubusercontent.com"] || [clean containsString:@"objects.githubusercontent.com"]) {
        LHResolvedItem *item = [LHResolvedItem itemWithKind:LHLinkKindGitHub URL:clean];
        item.platform = @"GitHub";
        item.title = [LHTools fileNameFromURL:clean];
        NSString *name = [LHTools fileNameFromURL:clean];
        if (name.length == 0) name = @"github-file.bin";
        NSMutableArray *vs = [NSMutableArray array];
        LHMediaVariant *v = [LHMediaVariant new];
        v.url = clean; v.label = name; v.kind = @"file";
        [vs addObject:v];
        item.variants = vs;
        item.headers = @{@"User-Agent": [LHStore shared].userAgent};
        completion(item, nil);
        return;
    }

    NSURLComponents *c = [NSURLComponents componentsWithString:clean];
    NSArray *parts = [c.path componentsSeparatedByString:@"/"];
    NSMutableArray *segs = [NSMutableArray array];
    for (NSString *p in parts) if (p.length) [segs addObject:p];
    if (segs.count < 2) { completion(nil, @"无法识别的 GitHub 链接"); return; }
    NSString *owner = segs[0];
    NSString *repoRaw = segs[1];
    NSString *repo = [repoRaw hasSuffix:@".git"] ? [repoRaw substringToIndex:repoRaw.length - 4] : repoRaw;

    // blob 链接 → raw
    if (segs.count >= 5 && [segs[2] isEqualToString:@"blob"]) {
        NSMutableArray *rest = [NSMutableArray array];
        for (NSUInteger i = 4; i < segs.count; i++) [rest addObject:segs[i]];
        NSString *path = [rest componentsJoinedByString:@"/"];
        NSString *raw = [NSString stringWithFormat:@"https://raw.githubusercontent.com/%@/%@/%@/%@", owner, repo, segs[3], path];
        LHResolvedItem *item = [LHResolvedItem itemWithKind:LHLinkKindGitHub URL:clean];
        item.platform = @"GitHub";
        item.title = path.lastPathComponent;
        LHMediaVariant *v = [LHMediaVariant new];
        v.url = raw; v.label = path.lastPathComponent; v.kind = @"file";
        item.variants = @[v];
        item.note = @"已转换为 raw 直链";
        completion(item, nil);
        return;
    }

    NSString *tag = nil;
    if (segs.count >= 6 && [segs[2] isEqualToString:@"releases"] && [segs[3] isEqualToString:@"tag"]) {
        tag = segs[4];
    }

    __block BOOL called = NO;
    void (^finish)(LHResolvedItem *, NSString *) = ^(LHResolvedItem *i, NSString *e) {
        if (called) return;
        called = YES;
        completion(i, e);
    };

    [self api:[NSString stringWithFormat:@"/repos/%@/%@", owner, repo] token:token completion:^(NSDictionary *repoJSON, NSString *err) {
        if (err) { finish(nil, err); return; }
        LHResolvedItem *item = [LHResolvedItem itemWithKind:LHLinkKindGitHub URL:clean];
        item.platform = @"GitHub";
        item.title = repoJSON[@"full_name"] ?: [NSString stringWithFormat:@"%@/%@", owner, repo];
        NSString *desc = repoJSON[@"description"] ?: @"";
        NSNumber *stars = repoJSON[@"stargazers_count"] ?: @0;
        item.note = [NSString stringWithFormat:@"%@ ⭐️ %@%@", stars, desc.length ? desc : @"", repoJSON[@"private"] ? @" · 私有仓库" : @""];
        NSMutableDictionary *headers = [@{} mutableCopy];
        headers[@"User-Agent"] = [LHStore shared].userAgent;
        if (token.length) headers[@"Authorization"] = [@"Bearer " stringByAppendingString:token];
        item.headers = headers;

        NSString *branch = repoJSON[@"default_branch"] ?: @"main";
        NSMutableArray *variants = [NSMutableArray array];
        NSString *zipURL = [NSString stringWithFormat:@"https://codeload.github.com/%@/%@/zip/refs/heads/%@", owner, repo, branch];
        LHMediaVariant *zv = [LHMediaVariant new];
        zv.url = zipURL; zv.label = [NSString stringWithFormat:@"源码 ZIP（%@）", branch]; zv.kind = @"file";
        [variants addObject:zv];

        item.variants = variants;
        if (tag.length) {
            NSMutableArray *extra = [NSMutableArray array];
            [self api:[NSString stringWithFormat:@"/repos/%@/%@/releases/tags/%@", owner, repo, tag] token:token completion:^(NSDictionary *rel, NSString *e2) {
                if (rel) {
                    for (NSDictionary *asset in rel[@"assets"]) {
                        [extra addObject:@{@"name": asset[@"name"] ?: @"asset",
                                           @"url": asset[@"browser_download_url"] ?: @"",
                                           @"detail": [NSString stringWithFormat:@"%@", [LHTools humanSize:[asset[@"size"] longLongValue]]]}];
                    }
                }
                item.extras = extra;
                finish(item, nil);
            }];
            return;
        }

        [self api:[NSString stringWithFormat:@"/repos/%@/%@/releases?per_page=2", owner, repo] token:token completion:^(id releases, NSString *e3) {
            NSMutableArray *extra = [NSMutableArray array];
            if ([releases isKindOfClass:NSArray.class]) {
                for (NSDictionary *rel in (NSArray *)releases) {
                    NSString *tagName = rel[@"tag_name"] ?: @"release";
                    NSArray *assets = rel[@"assets"];
                    NSInteger n = 0;
                    for (NSDictionary *asset in assets) {
                        if (n++ >= 6) break;
                        [extra addObject:@{@"name": asset[@"name"] ?: @"asset",
                                           @"url": asset[@"browser_download_url"] ?: @"",
                                           @"detail": [NSString stringWithFormat:@"%@ · %@", tagName, [LHTools humanSize:[asset[@"size"] longLongValue]]]}];
                    }
                }
            }
            item.extras = extra;
            finish(item, nil);
        }];
    }];
}

@end

#pragma mark - 阿里云盘

@implementation LHAliyun

+ (BOOL)matches:(NSString *)url {
    NSString *low = url.lowercaseString;
    return [low containsString:@"alipan.com"] || [low containsString:@"aliyundrive.com"];
}

+ (NSDictionary *)apiHeaders {
    return @{@"Content-Type": @"application/json",
             @"Referer": @"https://www.alipan.com/",
             @"Origin": @"https://www.alipan.com",
             @"User-Agent": @"Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36",
             @"Accept": @"application/json, text/plain, */*"};
}

+ (NSString *)shareIdFromURL:(NSString *)url {
    NSString *sid = [LHTools firstMatch:@"/s/([0-9a-zA-Z]+)" in:url group:1];
    return sid ?: @"";
}

+ (void)resolveShare:(NSString *)url completion:(LHResolveBlock)completion {
    NSString *sid = [self shareIdFromURL:url];
    if (sid.length == 0) { completion(nil, @"未识别到阿里云盘分享 ID"); return; }
    NSDictionary *headers = [self apiHeaders];
    [LHHTTP POST:@"https://api.alipan.com/adrive/v3/share_link/get_share_by_anonymous" headers:headers body:@{@"share_id": sid} completion:^(NSData *data, NSHTTPURLResponse *resp, NSError *error) {
        NSDictionary *json = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
        if (![json isKindOfClass:NSDictionary.class]) {
            completion(nil, error.localizedDescription ?: @"阿里云盘接口无响应");
            return;
        }
        if (json[@"code"]) {
            completion(nil, [NSString stringWithFormat:@"阿里云盘：%@", json[@"message"] ?: json[@"code"]]);
            return;
        }
        NSString *shareToken = json[@"share_token"] ?: @"";
        NSString *fileId = json[@"file_id"] ?: @"";
        BOOL isFile = [json[@"is_file"] boolValue];
        NSString *title = json[@"share_name"] ?: json[@"file_name"] ?: @"阿里云盘分享";

        LHResolvedItem *item = [LHResolvedItem itemWithKind:LHLinkKindCloud URL:url];
        item.platform = @"阿里云盘";
        item.title = title;
        NSMutableDictionary *h = [headers mutableCopy];
        h[@"x-share-token"] = shareToken;
        item.headers = h;

        if (isFile) {
            [self downloadURLForFile:fileId shareId:sid shareToken:shareToken completion:^(NSString *dl, NSString *err) {
                if (err || dl.length == 0) { completion(nil, err ?: @"取直链失败"); return; }
                LHMediaVariant *v = [LHMediaVariant new];
                v.url = dl;
                v.label = json[@"file_name"] ?: @"原文件";
                v.kind = [LHTools mediaKindOfURL:dl];
                v.size = [json[@"size"] longLongValue];
                item.variants = @[v];
                item.size = v.size;
                completion(item, nil);
            }];
            return;
        }

        [LHHTTP POST:@"https://api.alipan.com/adrive/v2/file/list" headers:h
                body:@{@"share_id": sid, @"parent_file_id": @"root", @"limit": @(200), @"order_by": @"name", @"order_direction": @"ASC"}
          completion:^(NSData *data2, NSHTTPURLResponse *resp2, NSError *error2) {
            NSDictionary *j2 = data2.length ? [NSJSONSerialization JSONObjectWithData:data2 options:0 error:NULL] : nil;
            if (![j2 isKindOfClass:NSDictionary.class] || j2[@"code"]) {
                completion(nil, [NSString stringWithFormat:@"列表获取失败：%@", j2[@"message"] ?: @"未知"]);
                return;
            }
            NSMutableArray *extras = [NSMutableArray array];
            for (NSDictionary *f in j2[@"items"]) {
                NSString *type = f[@"type"] ?: @"file";
                NSString *name = f[@"name"] ?: @"未命名";
                long long size = [f[@"size"] longLongValue];
                [extras addObject:@{@"name": name,
                                    @"url": @"",
                                    @"detail": [type isEqualToString:@"folder"] ? @"文件夹（可进入网页版下载）" : [LHTools humanSize:size],
                                    @"fileId": f[@"file_id"] ?: @"",
                                    @"shareId": sid,
                                    @"shareToken": shareToken,
                                    @"folder": @([type isEqualToString:@"folder"])}];
            }
            item.extras = extras;
            if (extras.count == 0) item.note = @"分享内没有可列出的文件";
            completion(item, nil);
        }];
    }];
}

+ (void)downloadURLForFile:(NSString *)fileId shareId:(NSString *)shareId shareToken:(NSString *)shareToken completion:(void (^)(NSString *, NSString *))completion {
    NSMutableDictionary *h = [[self apiHeaders] mutableCopy];
    h[@"x-share-token"] = shareToken ?: @"";
    [LHHTTP POST:@"https://api.alipan.com/adrive/v2/file/get_download_url" headers:h
            body:@{@"share_id": shareId, @"file_id": fileId, @"expire_sec": @14400}
      completion:^(NSData *data, NSHTTPURLResponse *resp, NSError *error) {
        NSDictionary *json = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
        if (![json isKindOfClass:NSDictionary.class]) { completion(nil, error.localizedDescription ?: @"取直链失败"); return; }
        if (json[@"code"]) { completion(nil, json[@"message"] ?: json[@"code"]); return; }
        NSString *url = json[@"url"] ?: @"";
        if (url.length == 0) { completion(nil, @"直链为空（可能需要登录）"); return; }
        completion(url, nil);
    }];
}

@end

#pragma mark - aria2

@implementation LHAria2

+ (LHAria2 *)shared {
    static LHAria2 *inst = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [LHAria2 new]; });
    return inst;
}

- (BOOL)configured {
    return [LHStore shared].aria2Endpoint.length > 6;
}

- (void)call:(NSString *)method params:(NSArray *)params completion:(void (^)(id, NSString *))completion {
    NSString *endpoint = [LHStore shared].aria2Endpoint;
    if (endpoint.length == 0) { completion(nil, @"未配置 aria2 RPC 地址"); return; }
    NSMutableArray *p = [NSMutableArray array];
    if ([LHStore shared].aria2Secret.length) [p addObject:[@"token:" stringByAppendingString:[LHStore shared].aria2Secret]];
    if (params) [p addObjectsFromArray:params];
    NSDictionary *body = @{@"jsonrpc": @"2.0", @"id": @"shilian", @"method": method, @"params": p};
    [LHHTTP POST:endpoint headers:@{@"Content-Type": @"application/json"} body:body completion:^(NSData *data, NSHTTPURLResponse *resp, NSError *error) {
        if (error) { completion(nil, error.localizedDescription); return; }
        NSDictionary *json = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
        if (![json isKindOfClass:NSDictionary.class]) { completion(nil, @"aria2 返回异常"); return; }
        if (json[@"error"]) { completion(nil, json[@"error"][@"message"] ?: @"aria2 调用失败"); return; }
        completion(json[@"result"], nil);
    }];
}

- (void)addURI:(NSString *)uri name:(NSString *)name completion:(void (^)(NSString *, NSString *))completion {
    NSDictionary *opts = name.length ? @{@"out": name} : @{};
    [self call:@"aria2.addUri" params:@[@[uri], opts] completion:^(id result, NSString *error) {
        completion([result isKindOfClass:NSString.class] ? result : nil, error);
    }];
}

- (void)globalStat:(void (^)(NSDictionary *, NSString *))completion {
    [self call:@"aria2.getGlobalStat" params:nil completion:^(id result, NSString *error) {
        completion([result isKindOfClass:NSDictionary.class] ? result : nil, error);
    }];
}

@end

#pragma mark - 统一解析

@interface LHResolver ()
+ (void)resolvePanShareNow:(NSString *)url provider:(LHPanProvider *)provider retried:(BOOL)retried completion:(LHResolveBlock)completion;
+ (void)resolveURLUncached:(NSString *)raw completion:(LHResolveBlock)completion;
+ (nullable LHResolvedItem *)cachedResolveForURL:(NSString *)url;
+ (void)storeResolve:(LHResolvedItem *)item forURL:(NSString *)url;
@end

@implementation LHResolver

static NSMutableDictionary<NSString *, NSDictionary *> *LHResolveCache(void) {
    static NSMutableDictionary *cache = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSMutableDictionary dictionary]; });
    return cache;
}

/// 同一链接 2 分钟内重复解析直接复用结果：省一次往返，也避免平台重复签名
static const NSTimeInterval kLHResolveTTL = 120;

+ (nullable LHResolvedItem *)cachedResolveForURL:(NSString *)url {
    NSDictionary *hit = nil;
    @synchronized (LHResolveCache()) { hit = LHResolveCache()[url]; }
    if (!hit) return nil;
    if ([NSDate date].timeIntervalSince1970 - [hit[@"at"] doubleValue] > kLHResolveTTL) {
        @synchronized (LHResolveCache()) { [LHResolveCache() removeObjectForKey:url]; }
        return nil;
    }
    return hit[@"item"];
}

+ (void)storeResolve:(LHResolvedItem *)item forURL:(NSString *)url {
    if (!item || url.length == 0) return;
    @synchronized (LHResolveCache()) {
        if (LHResolveCache().count > 32) [LHResolveCache() removeAllObjects];
        LHResolveCache()[url] = @{@"item": item, @"at": @([NSDate date].timeIntervalSince1970)};
    }
}

+ (void)resolveURL:(NSString *)raw completion:(LHResolveBlock)completion {
    NSString *trimmed = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (trimmed.length == 0) { completion(nil, @"链接为空"); return; }
    LHResolvedItem *hit = [self cachedResolveForURL:trimmed];
    if (hit) { completion(hit, nil); return; }
    [self resolveURLUncached:trimmed completion:^(LHResolvedItem *item, NSString *error) {
        if (item && !error.length) [self storeResolve:item forURL:trimmed];
        completion(item, error);
    }];
}

+ (void)resolveURLUncached:(NSString *)raw completion:(LHResolveBlock)completion {
    NSString *url = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (url.length == 0) { completion(nil, @"链接为空"); return; }
    LHLinkKind kind = [LHLinkDetector kindOfURL:url];

    if (kind == LHLinkKindMagnet) {
        LHResolvedItem *item = [LHResolvedItem itemWithKind:LHLinkKindMagnet URL:url];
        item.platform = @"磁力链接";
        NSString *dn = [LHTools queryValue:@"dn" inURL:url];
        item.title = dn.length ? [dn stringByRemovingPercentEncoding] : @"磁力任务";
        NSString *hash = [LHTools firstMatch:@"btih:([0-9a-zA-Z]{32,40})" in:url group:1 options:NSRegularExpressionCaseInsensitive];
        item.note = [NSString stringWithFormat:@"Infohash %@\nBT 需要节点交换，App 不做种。可推送 aria2，或交给 iTorrent / 迅雷。", hash.length ? hash : @"未知"];
        completion(item, nil);
        return;
    }
    if (kind == LHLinkKindTorrent) {
        LHResolvedItem *item = [LHResolvedItem itemWithKind:LHLinkKindTorrent URL:url];
        item.platform = @"BitTorrent";
        item.title = [LHTools fileNameFromURL:url].length ? [LHTools fileNameFromURL:url] : @"种子文件";
        LHMediaVariant *v = [LHMediaVariant new];
        v.url = url; v.label = @"下载 .torrent"; v.kind = @"file";
        item.variants = @[v];
        item.note = @"下载后用 iTorrent 打开即可；也可在 aria2 里添加此 URL。";
        completion(item, nil);
        return;
    }
    if (kind == LHLinkKindGitHub) {
        [LHGithub resolveURL:url token:[LHStore shared].githubToken completion:completion];
        return;
    }
    if (kind == LHLinkKindCloud && [LHAliyun matches:url]) {
        LHPanProvider *pan = [LHPanKit providerForURL:url];
        if (pan) { [self resolvePanShare:url provider:pan completion:completion]; return; }
        [LHAliyun resolveShare:url completion:completion];
        return;
    }
    if (kind == LHLinkKindCloud && [LHPanKit isPanURL:url]) {
        [self resolvePanShare:url provider:[LHPanKit providerForURL:url] completion:completion];
        return;
    }
    if (kind == LHLinkKindCloud) {
        [self resolvePage:url rule:nil completion:^(LHResolvedItem *item, NSString *error) {
            if (item) {
                item.kind = LHLinkKindCloud;
                item.platform = item.platform.length ? item.platform : @"网盘";
                item.note = @"该网盘需要登录态或专用直链。点「浏览器嗅探」，在页面里登录并播放/下载即可抓到真实地址；也可以直接粘贴文件直链。";
            }
            completion(item, error);
        }];
        return;
    }
    if (kind == LHLinkKindDirect) {
        [self resolveDirect:url completion:completion];
        return;
    }
    [self resolvePage:url rule:[[LHRuleEngine shared] ruleForURL:url] completion:completion];
}

#pragma mark - 网盘目录

/// 网盘分享：建会话 → 列根目录 → 把目录项交给结果页，点进去可逐层浏览
+ (void)resolvePanShare:(NSString *)url provider:(LHPanProvider *)provider completion:(LHResolveBlock)completion {
    if (!provider) { completion(nil, @"暂不支持该网盘"); return; }

    NSString *pid = [[provider class] providerId];
    // 登录态过期时先静默续一次：否则迅雷这类平台会直接 401，看起来像「分享打不开」
    if ([LHPanKit tokenExpiredForProvider:pid]) {
        [LHPanKit renewCredentialForProvider:pid completion:^(BOOL ok) {
            [self resolvePanShareNow:url provider:provider retried:NO completion:completion];
        }];
        return;
    }
    if ([LHPanKit credentialExpiringSoonForProvider:pid]) {
        [LHPanKit renewCredentialForProvider:pid completion:nil];   // 后台续，不挡这次解析
    }
    [self resolvePanShareNow:url provider:provider retried:NO completion:completion];
}

+ (void)resolvePanShareNow:(NSString *)url provider:(LHPanProvider *)provider retried:(BOOL)retried completion:(LHResolveBlock)completion {
    [provider openShare:url completion:^(LHPanSession *session, NSString *error) {
        if (!session) {
            // 其它网盘的「登录失效」也走一次静默续期再重试，不用重新扫码
            NSString *pid = [[provider class] providerId];
            if (!retried && [LHPanKit isAuthFailureText:error]) {
                LHLogW(@"网盘", @"%@ 解析报登录失效，静默续期后重试：%@", pid, error ?: @"");
                [LHPanKit renewCredentialForProvider:pid completion:^(BOOL ok) {
                    [self resolvePanShareNow:url provider:provider retried:YES completion:completion];
                }];
                return;
            }
            completion(nil, error ?: @"网盘解析失败");
            return;
        }

        LHResolvedItem *item = [LHResolvedItem itemWithKind:LHLinkKindCloud URL:url];
        item.platform = session.platform;
        item.title = session.title.length ? session.title : session.platform;
        item.panSession = session;

        // 分享本身就是一个文件（阿里云盘常见）：直接给下载地址
        if ([session.extra[@"singleFile"] boolValue]) {
            LHPanEntry *e = [LHPanEntry new];
            e.entryId = session.extra[@"singleFileId"] ?: @"";
            e.name = session.title;
            [provider resolveDownloadFresh:e session:session completion:^(NSString *dl, NSDictionary *headers, NSString *err) {
                if (dl.length == 0) { completion(nil, err ?: @"获取直链失败"); return; }
                LHMediaVariant *v = [LHMediaVariant new];
                v.url = dl;
                v.label = session.title.length ? session.title : @"原文件";
                v.kind = [LHTools mediaKindOfURL:dl];
                item.variants = @[v];
                NSMutableDictionary *h = [headers mutableCopy] ?: [NSMutableDictionary dictionary];
                for (NSString *k in session.headers) if (!h[k]) h[k] = session.headers[k];
                item.headers = h;
                item.note = @"单文件分享，已解析出直链。";
                completion(item, nil);
            }];
            return;
        }

        [provider listFolder:session.rootId session:session completion:^(NSArray<LHPanEntry *> *entries, NSString *err) {
            if (!entries) { completion(nil, err ?: @"目录读取失败"); return; }

            if (entries.count == 1 && !entries.firstObject.folder) {
                // 根目录只有一个文件：也直接当直链处理，省一次点击
                LHPanEntry *only = entries.firstObject;
                [provider resolveDownloadFresh:only session:session completion:^(NSString *dl, NSDictionary *headers, NSString *e2) {
                    if (dl.length == 0) {
                        item.extras = @[@{@"name": only.name, @"detail": only.detail ?: @"", @"folder": @NO, @"entry": only}];
                        item.note = e2 ?: @"获取直链失败，可稍后重试";
                        completion(item, nil);
                        return;
                    }
                    LHMediaVariant *v = [LHMediaVariant new];
                    v.url = dl;
                    v.label = only.name;
                    v.kind = [LHTools mediaKindOfURL:dl];
                    v.size = only.size;
                    item.variants = @[v];
                    item.size = only.size;
                    NSMutableDictionary *h = [headers mutableCopy] ?: [NSMutableDictionary dictionary];
                    for (NSString *k in session.headers) if (!h[k]) h[k] = session.headers[k];
                    item.headers = h;
                    completion(item, nil);
                }];
                return;
            }

            NSMutableArray *extras = [NSMutableArray array];
            for (LHPanEntry *e in entries) {
                [extras addObject:@{@"name": e.name.length ? e.name : @"未命名",
                                    @"detail": e.detail ?: @"",
                                    @"folder": @(e.folder),
                                    @"entry": e}];
            }
            item.extras = extras;
            NSInteger folders = 0;
            for (LHPanEntry *e in entries) if (e.folder) folders++;
            item.note = entries.count
                ? [NSString stringWithFormat:@"共 %ld 项（%ld 个文件夹）。点「浏览文件夹」可逐层进入，挑单个文件下载。",
                   (long)entries.count, (long)folders]
                : @"这个分享里没有文件";
            completion(item, nil);
        }];
    }];
}

+ (void)resolveDirect:(NSString *)url completion:(LHResolveBlock)completion {
    // 与 HEAD 并行预热：探测结果直接进下载缓存，点「下载」时省一次往返
    [[LHDownloadManager shared] prewarmURL:url headers:[LHHTTP mediaHeadersForURL:url]];
    [LHHTTP HEAD:url headers:nil completion:^(long long size, BOOL supportsRange, NSString *mime, NSString *fileName, NSURL *finalURL, NSInteger status) {
        if (status == 404) { completion(nil, @"文件不存在（404）"); return; }
        LHResolvedItem *item = [LHResolvedItem itemWithKind:LHLinkKindDirect URL:url];
        item.platform = @"直链";
        item.size = size;
        item.mimeType = mime ?: @"";
        NSString *name = fileName.length ? fileName : [LHTools fileNameFromURL:finalURL.absoluteString ?: url];
        item.title = name.length ? name : @"直链文件";
        LHMediaVariant *v = [LHMediaVariant new];
        v.url = finalURL.absoluteString ?: url;
        v.label = name.length ? name : @"原始文件";
        v.kind = [LHTools mediaKindOfURL:url];
        v.size = size;
        item.variants = @[v];
        item.headers = [LHHTTP mediaHeadersForURL:url];
        completion(item, nil);
    }];
}

+ (void)resolvePage:(NSString *)url rule:(nullable LHRule *)rule completion:(LHResolveBlock)completion {
    NSDictionary *headers = rule.headers.count ? rule.headers : nil;
    void (^handle)(NSString *, NSString *) = ^(NSString *finalURL, NSString *body) {
        if (body.length == 0) {
            LHResolvedItem *item = [LHResolvedItem itemWithKind:rule ? LHLinkKindShortVideo : LHLinkKindWeb URL:finalURL ?: url];
            item.title = finalURL ?: url;
            item.platform = rule.name ?: @"网页";
            item.note = @"页面内容为空或需要登录，试试「浏览器嗅探」。";
            completion(item, nil);
            return;
        }
        NSString *norm = [LHTools normalizedJSONText:body];
        NSString *plain = [LHTools unescapeHTML:norm];

        LHResolvedItem *item = [LHResolvedItem itemWithKind:rule ? LHLinkKindShortVideo : LHLinkKindWeb URL:url];
        item.platform = rule.name ?: @"网页";
        item.sourceURL = url;

        NSString *title = @"";
        if (rule) {
            for (NSString *p in rule.titlePatterns) {
                title = [LHTools firstMatch:p in:plain group:1 options:NSRegularExpressionCaseInsensitive];
                if (title.length) break;
            }
        }
        if (title.length == 0) title = LHTitleFromHTML(plain);
        if (title.length == 0) title = [LHTools fileNameFromURL:url];
        if (title.length == 0) title = url;
        item.title = [[LHTools unescapeHTML:title] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];

        NSMutableArray *variants = [NSMutableArray array];
        NSMutableSet *seen = [NSMutableSet set];
        if (rule) {
            for (NSDictionary *mp in rule.mediaPatterns) {
                NSString *pattern = mp[@"pattern"];
                if (![pattern isKindOfClass:NSString.class] || pattern.length == 0) continue;
                NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:pattern options:NSRegularExpressionCaseInsensitive error:NULL];
                if (!re) continue;
                NSArray<NSTextCheckingResult *> *ms = [re matchesInString:plain options:0 range:NSMakeRange(0, plain.length)];
                NSInteger limit = 0;
                for (NSTextCheckingResult *m in ms) {
                    if (limit++ >= 4) break;
                    NSString *candidate = nil;
                    NSString *tpl = mp[@"template"];
                    if ([tpl isKindOfClass:NSString.class] && tpl.length) {
                        candidate = LHExpandTemplate(tpl, m, plain);
                    } else if (m.numberOfRanges > 1) {
                        NSRange r = [m rangeAtIndex:1];
                        if (r.location != NSNotFound) candidate = [plain substringWithRange:r];
                    }
                    if (candidate.length == 0) continue;
                    candidate = [LHTools unescapeHTML:candidate];
                    if (![candidate hasPrefix:@"http"]) continue;
                    LHAddVariant(variants, seen, candidate, mp[@"label"], mp[@"kind"]);
                }
            }
        }
        if (variants.count == 0) {
            for (LHMediaVariant *v in [self mediaFromHTML:plain baseURL:finalURL ?: url]) {
                LHAddVariant(variants, seen, v.url, v.label, v.kind);
            }
        }

        item.variants = variants;
        NSMutableDictionary *h = [@{} mutableCopy];
        h[@"User-Agent"] = [LHStore shared].userAgent;
        NSString *referer = LHRefererForURL(rule ? (finalURL ?: url) : url);
        if (referer.length) h[@"Referer"] = referer;
        if (rule.headers.count) for (NSString *k in rule.headers) h[k] = rule.headers[k];
        item.headers = h;

        if (variants.count == 0) {
            item.kind = rule ? LHLinkKindShortVideo : LHLinkKindWeb;
            item.note = rule.note.length ? rule.note : @"页面里没有直接的视频地址。点「浏览器嗅探」打开页面，播放后会自动抓到真实地址。";
        } else if (rule.note.length) {
            item.note = rule.note;
        }
        completion(item, nil);
    };

    if (rule && rule.follow) {
        [LHHTTP resolveFinalURL:url headers:headers completion:handle];
    } else {
        [LHHTTP GET:url headers:headers completion:^(NSData *data, NSHTTPURLResponse *resp, NSError *error) {
            NSString *body = nil;
            if (data.length) {
                body = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
                if (!body) {
                    NSStringEncoding gbk = CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingGB_18030_2000);
                    body = [[NSString alloc] initWithData:data encoding:gbk];
                }
            }
            handle(resp.URL.absoluteString ?: url, body);
        }];
    }
}

+ (NSArray<LHMediaVariant *> *)mediaFromHTML:(NSString *)html baseURL:(NSString *)baseURL {
    NSMutableArray *out = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    if (html.length == 0) return out;
    NSString *text = [LHTools normalizedJSONText:[LHTools unescapeHTML:html]];

    NSArray *patterns = @[
        @[@"<meta[^>]+property=[\"']og:video(?::url|:secure_url)?[\"'][^>]+content=[\"']([^\"']+)[\"']", @"OG 视频"],
        @[@"<meta[^>]+content=[\"']([^\"']+)[\"'][^>]+property=[\"']og:video", @"OG 视频"],
        @[@"<meta[^>]+name=[\"']twitter:player:stream[\"'][^>]+content=[\"']([^\"']+)[\"']", @"Twitter 流"],
        @[@"\"contentUrl\"\\s*:\\s*\"([^\"]+)\"", @"页面视频"],
        @[@"<video[^>]+src=[\"']([^\"']+)[\"']", @"video 标签"],
        @[@"<source[^>]+src=[\"']([^\"']+)[\"']", @"source 标签"],
        @[@"(https?://[^\"'\\s<>\\\\)]+\\.m3u8[^\"'\\s<>\\\\)]*)", @"HLS 流"],
        @[@"(https?://[^\"'\\s<>\\\\)]+\\.mp4[^\"'\\s<>\\\\)]*)", @"MP4"],
        @[@"(https?://[^\"'\\s<>\\\\)]+\\.(?:mp3|m4a))", @"音频"]
    ];
    for (NSArray *pair in patterns) {
        NSString *pattern = pair[0];
        NSString *label = pair[1];
        NSArray *found = [LHTools allMatches:pattern in:text group:1];
        for (NSString *raw in found) {
            NSString *candidate = [LHTools unescapeHTML:raw];
            if ([candidate hasPrefix:@"//"]) candidate = [@"https:" stringByAppendingString:candidate];
            if (![candidate hasPrefix:@"http"]) {
                candidate = [[NSURL URLWithString:candidate relativeToURL:[NSURL URLWithString:baseURL]] absoluteString];
            }
            if (![LHTools looksLikeMediaURL:candidate]) continue;
            if ([candidate containsString:@"<!--"] || candidate.length > 2000) continue;
            if ([seen containsObject:candidate]) continue;
            [seen addObject:candidate];
            LHMediaVariant *v = [LHMediaVariant new];
            v.url = candidate;
            v.label = label;
            v.kind = [LHTools mediaKindOfURL:candidate];
            [out addObject:v];
            if (out.count >= 16) break;
        }
        if (out.count >= 16) break;
    }
    // m3u8 排前面
    [out sortUsingComparator:^NSComparisonResult(LHMediaVariant *a, LHMediaVariant *b) {
        int sa = [a.kind isEqualToString:@"hls"] ? 0 : 1;
        int sb = [b.kind isEqualToString:@"hls"] ? 0 : 1;
        if (sa != sb) return sa < sb ? NSOrderedAscending : NSOrderedDescending;
        return NSOrderedSame;
    }];
    return out;
}

@end
