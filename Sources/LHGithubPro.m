//
//  LHGithubPro.m
//

#import "LHGithubPro.h"
#import "LHCore.h"
#import <UIKit/UIKit.h>

#pragma mark - 模型

@implementation LHGithubUser
@end

@implementation LHGithubCodeHit
@end

@implementation LHGithubBranch
@end

@implementation LHGithubEntry

- (BOOL)isDir { return [self.type isEqualToString:@"dir"]; }

- (NSString *)symbolName {
    if (self.isDir) return @"folder.fill";
    NSString *ext = self.name.pathExtension.lowercaseString;
    if ([@[@"png", @"jpg", @"jpeg", @"gif", @"webp", @"svg", @"heic"] containsObject:ext]) return @"photo.fill";
    if ([@[@"zip", @"gz", @"tar", @"7z", @"rar", @"ipa", @"dmg", @"apk"] containsObject:ext]) return @"shippingbox.fill";
    if ([@[@"mp4", @"mov", @"mkv", @"webm"] containsObject:ext]) return @"play.rectangle.fill";
    if ([@[@"mp3", @"wav", @"flac", @"aac"] containsObject:ext]) return @"waveform";
    if ([ext isEqualToString:@"md"]) return @"text.book.closed.fill";
    if ([@[@"json", @"yml", @"yaml", @"plist", @"xml", @"toml", @"ini"] containsObject:ext]) return @"curlybraces";
    if ([@[@"sh", @"bash", @"zsh"] containsObject:ext]) return @"terminal.fill";
    return @"doc.text.fill";
}

- (BOOL)isText {
    NSString *ext = self.name.pathExtension.lowercaseString;
    static NSSet *set = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        set = [NSSet setWithArray:@[@"md", @"txt", @"json", @"yml", @"yaml", @"plist", @"xml",
                                    @"m", @"h", @"mm", @"c", @"cc", @"cpp", @"hpp", @"swift",
                                    @"js", @"ts", @"tsx", @"jsx", @"py", @"rb", @"go", @"rs",
                                    @"java", @"kt", @"sh", @"bash", @"zsh", @"html", @"css",
                                    @"scss", @"sql", @"toml", @"ini", @"conf", @"gitignore",
                                    @"log", @"csv", @"tsv", @"gradle", @"properties", @"pbxproj"]];
    });
    if (ext.length == 0) return [self.name isEqualToString:@"LICENSE"] || [self.name isEqualToString:@"Makefile"];
    return [set containsObject:ext];
}

- (BOOL)isImage {
    NSString *ext = self.name.pathExtension.lowercaseString;
    return [@[@"png", @"jpg", @"jpeg", @"gif", @"webp", @"heic", @"bmp"] containsObject:ext];
}

@end

#pragma mark - 请求

static void LHGRequest(NSString *method,
                       NSString *url,
                       NSDictionary<NSString *, NSString *> *headers,
                       id _Nullable jsonBody,
                       void (^done)(NSData *_Nullable data, NSHTTPURLResponse *_Nullable resp, NSString *_Nullable error)) {
    NSURL *u = [NSURL URLWithString:url];
    if (!u) { done(nil, nil, @"链接格式不对"); return; }

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:u];
    req.HTTPMethod = method;
    req.timeoutInterval = 20;
    // GitHub 的接口响应带 Cache-Control: max-age=60，默认策略会把「Star 列表」缓存一分钟。
    // 取消 Star 之后马上下拉刷新，读到的还是旧列表，看起来像没同步到账号，所以这里统一不走缓存。
    req.cachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    [headers enumerateKeysAndObjectsUsingBlock:^(NSString *k, NSString *v, BOOL *stop) {
        [req setValue:v forHTTPHeaderField:k];
    }];
    if (jsonBody) {
        req.HTTPBody = [NSJSONSerialization dataWithJSONObject:jsonBody options:0 error:NULL];
        [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    }

    NSURLSessionDataTask *task = [NSURLSession.sharedSession dataTaskWithRequest:req
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            NSHTTPURLResponse *http = [response isKindOfClass:NSHTTPURLResponse.class] ? (NSHTTPURLResponse *)response : nil;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (error) {
                    done(nil, http, error.localizedDescription ?: @"网络请求失败");
                    return;
                }
                done(data, http, nil);
            });
        }];
    [task resume];
}

static NSMutableDictionary<NSString *, NSString *> *LHGHeaders(void) {
    NSMutableDictionary *h = [@{
        @"Accept": @"application/vnd.github+json",
        @"X-GitHub-Api-Version": @"2022-11-28",
        @"User-Agent": @"FileDownloadAssistant"
    } mutableCopy];
    NSString *token = [LHSearchKit githubToken];
    if (token.length) h[@"Authorization"] = [@"Bearer " stringByAppendingString:token];
    return h;
}

static id LHGJSON(NSData *data) {
    if (data.length == 0) return nil;
    return [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingAllowFragments error:NULL];
}

/// 从 Link 头里找 rel="next"，有就说明还有下一页
static BOOL LHGHasNext(NSHTTPURLResponse *resp) {
    NSString *link = [[resp allHeaderFields] objectForKey:@"Link"];
    if (![link isKindOfClass:NSString.class]) {
        // HTTP 头名大小写在不同系统上可能不同，兜底扫一遍
        for (id key in [resp allHeaderFields]) {
            if ([[key description].lowercaseString isEqualToString:@"link"]) {
                link = [resp allHeaderFields][key];
                break;
            }
        }
    }
    if (![link isKindOfClass:NSString.class] || link.length == 0) return NO;
    NSRange next = [link rangeOfString:@"rel=\"next\""];
    return next.location != NSNotFound;
}

static NSString *LHGError(NSData *data, NSHTTPURLResponse *resp, NSString *fallback) {
    NSInteger status = resp ? resp.statusCode : 0;
    id json = LHGJSON(data);
    NSString *msg = [json isKindOfClass:NSDictionary.class] ? json[@"message"] : nil;

    if (status == 401) return @"令牌无效或已过期，请到「网盘与账号 → GitHub」重新填写";
    if (status == 403) {
        if ([msg containsString:@"rate limit"] || [msg containsString:@"API rate"]) {
            return @"GitHub 接口限流，稍等一会儿再试；登录令牌后额度是匿名时的 3 倍以上";
        }
        if ([msg containsString:@"not accessible"] || [msg containsString:@"Resource not accessible"]) {
            return @"这个操作需要更高的令牌权限（检查是否勾了 public_repo / repo）";
        }
        return msg.length ? msg : @"GitHub 拒绝了这次请求";
    }
    if (status == 404) return @"不存在或没有访问权限（私有仓库需要登录）";
    if (status == 422) return msg.length ? msg : @"参数不被接受，检查一下输入";
    if (status == 409) return @"仓库已经存在";
    return msg.length ? msg : (fallback.length ? fallback : [NSString stringWithFormat:@"GitHub 返回 %ld", (long)status]);
}

#pragma mark - 实现

@implementation LHSearchKit (GithubPro)

+ (LHGithubRepo *)ghRepoFrom:(NSDictionary *)d {
    return [self repoFromDictionary:d];
}

+ (void)ghGet:(NSString *)url
   completion:(void (^)(id _Nullable json, NSHTTPURLResponse *_Nullable resp, NSString *_Nullable error))completion {
    LHGRequest(@"GET", url, LHGHeaders(), nil, ^(NSData *data, NSHTTPURLResponse *resp, NSString *error) {
        if (error) { completion(nil, resp, error); return; }
        NSInteger status = resp.statusCode;
        if (status >= 400) { completion(nil, resp, LHGError(data, resp, nil)); return; }
        completion(LHGJSON(data), resp, nil);
    });
}

+ (void)ghSearchRepos:(NSString *)keyword
                 sort:(NSString *)sort
                 page:(NSInteger)page
           completion:(void (^)(NSArray<LHGithubRepo *> *, BOOL, NSString *))completion {
    NSString *kw = [keyword stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (kw.length == 0) { completion(@[], NO, nil); return; }

    NSMutableString *url = [NSMutableString stringWithFormat:
        @"https://api.github.com/search/repositories?q=%@&per_page=30&page=%ld",
        [LHTools encodeURIComponent:kw], (long)MAX(page, 1)];
    if ([sort isEqualToString:@"stars"]) [url appendString:@"&sort=stars&order=desc"];
    else if ([sort isEqualToString:@"updated"]) [url appendString:@"&sort=updated&order=desc"];

    [self ghGet:url completion:^(id json, NSHTTPURLResponse *resp, NSString *error) {
        if (error) { completion(@[], NO, error); return; }
        NSArray *items = [json isKindOfClass:NSDictionary.class] ? json[@"items"] : nil;
        if (![items isKindOfClass:NSArray.class]) { completion(@[], NO, @"GitHub 没有返回结果"); return; }
        NSMutableArray *out = [NSMutableArray array];
        for (NSDictionary *d in items) {
            LHGithubRepo *r = [self repoFromDictionary:d];
            if (r) [out addObject:r];
        }
        completion(out, LHGHasNext(resp), nil);
    }];
}

+ (void)ghSearchUsers:(NSString *)keyword
                 page:(NSInteger)page
           completion:(void (^)(NSArray<LHGithubUser *> *, BOOL, NSString *))completion {
    NSString *kw = [keyword stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (kw.length == 0) { completion(@[], NO, nil); return; }

    NSString *url = [NSString stringWithFormat:
        @"https://api.github.com/search/users?q=%@&per_page=30&page=%ld",
        [LHTools encodeURIComponent:kw], (long)MAX(page, 1)];
    [self ghGet:url completion:^(id json, NSHTTPURLResponse *resp, NSString *error) {
        if (error) { completion(@[], NO, error); return; }
        NSArray *items = [json isKindOfClass:NSDictionary.class] ? json[@"items"] : nil;
        if (![items isKindOfClass:NSArray.class]) { completion(@[], NO, @"没有找到用户"); return; }
        NSMutableArray *out = [NSMutableArray array];
        for (NSDictionary *d in items) {
            if (![d isKindOfClass:NSDictionary.class]) continue;
            LHGithubUser *u = [LHGithubUser new];
            u.login = d[@"login"] ?: @"";
            u.avatar = d[@"avatar_url"] ?: @"";
            u.htmlURL = d[@"html_url"] ?: @"";
            u.isOrg = [d[@"type"] isEqualToString:@"Organization"];
            if (u.login.length) [out addObject:u];
        }
        completion(out, LHGHasNext(resp), nil);
    }];
}

+ (void)ghSearchCode:(NSString *)keyword
                page:(NSInteger)page
          completion:(void (^)(NSArray<LHGithubCodeHit *> *, BOOL, NSString *))completion {
    NSString *kw = [keyword stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (kw.length == 0) { completion(@[], NO, nil); return; }
    if (![self githubToken].length) {
        completion(@[], NO, @"代码搜索必须登录 GitHub：到「网盘与账号 → GitHub」填一个访问令牌");
        return;
    }

    NSString *url = [NSString stringWithFormat:
        @"https://api.github.com/search/code?q=%@&per_page=30&page=%ld",
        [LHTools encodeURIComponent:kw], (long)MAX(page, 1)];
    [self ghGet:url completion:^(id json, NSHTTPURLResponse *resp, NSString *error) {
        if (error) { completion(@[], NO, error); return; }
        NSArray *items = [json isKindOfClass:NSDictionary.class] ? json[@"items"] : nil;
        if (![items isKindOfClass:NSArray.class]) { completion(@[], NO, @"没有找到代码"); return; }
        NSMutableArray *out = [NSMutableArray array];
        for (NSDictionary *d in items) {
            if (![d isKindOfClass:NSDictionary.class]) continue;
            LHGithubCodeHit *hit = [LHGithubCodeHit new];
            hit.name = d[@"name"] ?: @"";
            hit.path = d[@"path"] ?: @"";
            hit.htmlURL = d[@"html_url"] ?: @"";
            NSDictionary *repo = d[@"repository"];
            if ([repo isKindOfClass:NSDictionary.class]) hit.repoFullName = repo[@"full_name"] ?: @"";
            if (hit.path.length) [out addObject:hit];
        }
        completion(out, LHGHasNext(resp), nil);
    }];
}

+ (void)ghContents:(NSString *)fullName
              path:(NSString *)path
               ref:(NSString *)ref
        completion:(void (^)(NSArray<LHGithubEntry *> *, NSString *))completion {
    NSString *p = [path stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/"]];
    NSMutableString *url = [NSMutableString stringWithFormat:@"https://api.github.com/repos/%@/contents", fullName];
    if (p.length) [url appendFormat:@"/%@", [LHTools encodeURIComponent:p]];
    if (ref.length) [url appendFormat:@"?ref=%@", [LHTools encodeURIComponent:ref]];

    [self ghGet:url completion:^(id json, NSHTTPURLResponse *resp, NSString *error) {
        if (error) { completion(@[], error); return; }
        // 单文件时返回的是字典，这里按一层包起来，调用方逻辑统一
        NSArray *list = nil;
        if ([json isKindOfClass:NSArray.class]) list = json;
        else if ([json isKindOfClass:NSDictionary.class]) list = @[json];
        if (!list) { completion(@[], @"这个目录读不出来"); return; }

        NSMutableArray *dirs = [NSMutableArray array];
        NSMutableArray *files = [NSMutableArray array];
        for (NSDictionary *d in list) {
            if (![d isKindOfClass:NSDictionary.class]) continue;
            LHGithubEntry *e = [LHGithubEntry new];
            e.name = d[@"name"] ?: @"";
            e.path = d[@"path"] ?: @"";
            e.type = d[@"type"] ?: @"file";
            e.htmlURL = d[@"html_url"] ?: @"";
            e.size = [d[@"size"] longLongValue];
            if (e.name.length == 0) continue;
            if (e.isDir) [dirs addObject:e];
            else [files addObject:e];
        }
        // 目录在前、文件在后，各自按名字排，和网页一致
        NSSortDescriptor *byName = [NSSortDescriptor sortDescriptorWithKey:@"name"
                                                                 ascending:YES
                                                                  selector:@selector(localizedStandardCompare:)];
        [dirs sortUsingDescriptors:@[byName]];
        [files sortUsingDescriptors:@[byName]];
        [dirs addObjectsFromArray:files];
        completion(dirs, nil);
    }];
}

+ (void)ghBranches:(NSString *)fullName
        completion:(void (^)(NSArray<LHGithubBranch *> *, NSString *))completion {
    NSString *url = [NSString stringWithFormat:@"https://api.github.com/repos/%@/branches?per_page=100", fullName];
    [self ghGet:url completion:^(id json, NSHTTPURLResponse *resp, NSString *error) {
        if (error) { completion(@[], error); return; }
        NSMutableArray *out = [NSMutableArray array];
        if ([json isKindOfClass:NSArray.class]) {
            for (NSDictionary *d in json) {
                if (![d isKindOfClass:NSDictionary.class]) continue;
                LHGithubBranch *b = [LHGithubBranch new];
                b.name = d[@"name"] ?: @"";
                if (b.name.length) [out addObject:b];
            }
        }
        completion(out, nil);
    }];
}

+ (void)ghIsStarred:(NSString *)fullName
         completion:(void (^)(BOOL, NSString *))completion {
    if (![self githubToken].length) { completion(NO, @"未登录"); return; }
    NSString *url = [NSString stringWithFormat:@"https://api.github.com/user/starred/%@", fullName];
    LHGRequest(@"GET", url, LHGHeaders(), nil, ^(NSData *data, NSHTTPURLResponse *resp, NSString *error) {
        if (error) { completion(NO, error); return; }
        completion(resp.statusCode == 204, nil);
    });
}

+ (void)ghSetStarred:(BOOL)starred
            fullName:(NSString *)fullName
          completion:(void (^)(NSString *))completion {
    if (![self githubToken].length) { completion(@"需要先登录 GitHub 才能 Star"); return; }
    NSString *url = [NSString stringWithFormat:@"https://api.github.com/user/starred/%@", fullName];
    NSMutableDictionary *h = LHGHeaders();
    h[@"Content-Length"] = @"0";
    LHGRequest(starred ? @"PUT" : @"DELETE", url, h, nil, ^(NSData *data, NSHTTPURLResponse *resp, NSString *error) {
        if (error) { completion(error); return; }
        if (resp.statusCode >= 400) { completion(LHGError(data, resp, nil)); return; }
        completion(nil);
    });
}

+ (void)ghCreateRepo:(NSString *)name
         description:(NSString *)desc
             private:(BOOL)isPrivate
         autoReadme:(BOOL)autoReadme
          completion:(void (^)(LHGithubRepo *, NSString *))completion {
    if (![self githubToken].length) { completion(nil, @"需要先登录 GitHub 才能建仓"); return; }
    NSString *clean = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (clean.length == 0) { completion(nil, @"仓库名不能为空"); return; }

    NSMutableDictionary *body = [@{
        @"name": clean,
        @"private": @(isPrivate),
        @"auto_init": @(autoReadme),
        @"has_issues": @YES,
        @"has_wiki": @NO
    } mutableCopy];
    if (desc.length) body[@"description"] = desc;

    LHGRequest(@"POST", @"https://api.github.com/user/repos", LHGHeaders(), body,
               ^(NSData *data, NSHTTPURLResponse *resp, NSString *error) {
        if (error) { completion(nil, error); return; }
        if (resp.statusCode >= 400) { completion(nil, LHGError(data, resp, nil)); return; }
        id json = LHGJSON(data);
        LHGithubRepo *r = [json isKindOfClass:NSDictionary.class] ? [self repoFromDictionary:json] : nil;
        completion(r, r ? nil : @"仓库建好了，但返回内容读不出来");
    });
}

+ (void)ghMyRepos:(NSInteger)page
       completion:(void (^)(NSArray<LHGithubRepo *> *, BOOL, NSString *))completion {
    if (![self githubToken].length) { completion(@[], NO, @"未登录"); return; }
    NSString *url = [NSString stringWithFormat:
        @"https://api.github.com/user/repos?per_page=30&page=%ld&sort=updated&affiliation=owner,collaborator",
        (long)MAX(page, 1)];
    [self ghGet:url completion:^(id json, NSHTTPURLResponse *resp, NSString *error) {
        if (error) { completion(@[], NO, error); return; }
        NSMutableArray *out = [NSMutableArray array];
        if ([json isKindOfClass:NSArray.class]) {
            for (NSDictionary *d in json) {
                LHGithubRepo *r = [self repoFromDictionary:d];
                if (r) [out addObject:r];
            }
        }
        completion(out, LHGHasNext(resp), nil);
    }];
}

+ (void)ghStarredRepos:(NSInteger)page
            completion:(void (^)(NSArray<LHGithubRepo *> *, BOOL, NSString *))completion {
    if (![self githubToken].length) { completion(@[], NO, @"未登录"); return; }
    NSString *url = [NSString stringWithFormat:
        @"https://api.github.com/user/starred?per_page=30&page=%ld", (long)MAX(page, 1)];
    [self ghGet:url completion:^(id json, NSHTTPURLResponse *resp, NSString *error) {
        if (error) { completion(@[], NO, error); return; }
        NSMutableArray *out = [NSMutableArray array];
        if ([json isKindOfClass:NSArray.class]) {
            for (NSDictionary *d in json) {
                LHGithubRepo *r = [self repoFromDictionary:d];
                if (r) [out addObject:r];
            }
        }
        completion(out, LHGHasNext(resp), nil);
    }];
}

+ (void)ghUserProfile:(NSString *)login
           completion:(void (^)(LHGithubUser *, NSString *))completion {
    NSString *url = [NSString stringWithFormat:@"https://api.github.com/users/%@", login];
    [self ghGet:url completion:^(id json, NSHTTPURLResponse *resp, NSString *error) {
        if (error) { completion(nil, error); return; }
        if (![json isKindOfClass:NSDictionary.class]) { completion(nil, @"用户信息读不出来"); return; }
        LHGithubUser *u = [LHGithubUser new];
        u.login = json[@"login"] ?: login;
        u.name = json[@"name"] ?: @"";
        u.avatar = json[@"avatar_url"] ?: @"";
        u.bio = json[@"bio"] ?: @"";
        u.htmlURL = json[@"html_url"] ?: @"";
        u.company = json[@"company"] ?: @"";
        u.location = json[@"location"] ?: @"";
        u.followers = [json[@"followers"] integerValue];
        u.following = [json[@"following"] integerValue];
        u.publicRepos = [json[@"public_repos"] integerValue];
        u.isOrg = [json[@"type"] isEqualToString:@"Organization"];
        completion(u, nil);
    }];
}

+ (void)ghUserRepos:(NSString *)login
               page:(NSInteger)page
         completion:(void (^)(NSArray<LHGithubRepo *> *, BOOL, NSString *))completion {
    NSString *url = [NSString stringWithFormat:
        @"https://api.github.com/users/%@/repos?per_page=30&page=%ld&sort=updated",
        login, (long)MAX(page, 1)];
    [self ghGet:url completion:^(id json, NSHTTPURLResponse *resp, NSString *error) {
        if (error) { completion(@[], NO, error); return; }
        NSMutableArray *out = [NSMutableArray array];
        if ([json isKindOfClass:NSArray.class]) {
            for (NSDictionary *d in json) {
                LHGithubRepo *r = [self repoFromDictionary:d];
                if (r) [out addObject:r];
            }
        }
        completion(out, LHGHasNext(resp), nil);
    }];
}

+ (void)ghTrending:(void (^)(NSArray<LHGithubRepo *> *, NSString *))completion {
    // 网页 Trending 没有公开接口。这里用搜索近似：最近一周有推送、星标过千，按星标排序。
    NSDateFormatter *fmt = [NSDateFormatter new];
    fmt.dateFormat = @"yyyy-MM-dd";
    NSString *since = [fmt stringFromDate:[NSDate dateWithTimeIntervalSinceNow:-7 * 86400]];
    NSString *q = [NSString stringWithFormat:@"pushed:>%@ stars:>1000", since];

    NSString *url = [NSString stringWithFormat:
        @"https://api.github.com/search/repositories?q=%@&sort=stars&order=desc&per_page=20",
        [LHTools encodeURIComponent:q]];
    [self ghGet:url completion:^(id json, NSHTTPURLResponse *resp, NSString *error) {
        if (error) { completion(@[], error); return; }
        NSArray *items = [json isKindOfClass:NSDictionary.class] ? json[@"items"] : nil;
        NSMutableArray *out = [NSMutableArray array];
        if ([items isKindOfClass:NSArray.class]) {
            for (NSDictionary *d in items) {
                LHGithubRepo *r = [self repoFromDictionary:d];
                if (r) [out addObject:r];
            }
        }
        completion(out, nil);
    }];
}

+ (void)ghTextAtRawURL:(NSString *)rawURL
            completion:(void (^)(NSString *, NSString *))completion {
    NSMutableDictionary *h = [@{} mutableCopy];
    NSString *token = [self githubToken];
    if (token.length) h[@"Authorization"] = [@"Bearer " stringByAppendingString:token];
    [LHHTTP GET:rawURL headers:h completion:^(NSData *data, NSHTTPURLResponse *resp, NSError *error) {
        if (error) { completion(nil, error.localizedDescription); return; }
        if (resp.statusCode >= 400) { completion(nil, [NSString stringWithFormat:@"读取失败（HTTP %ld）", (long)resp.statusCode]); return; }
        NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        if (!text.length) { completion(nil, @"这个文件不是 UTF-8 文本，直接下载吧"); return; }
        completion(text, nil);
    }];
}

+ (void)ghRateLimit:(void (^)(NSInteger, NSInteger, NSString *))completion {
    [self ghGet:@"https://api.github.com/rate_limit" completion:^(id json, NSHTTPURLResponse *resp, NSString *error) {
        if (error) { completion(0, 0, error); return; }
        NSDictionary *core = [json isKindOfClass:NSDictionary.class] ? json[@"resources"][@"core"] : nil;
        if (![core isKindOfClass:NSDictionary.class]) { completion(0, 0, @"额度读取失败"); return; }
        completion([core[@"limit"] integerValue], [core[@"remaining"] integerValue], nil);
    }];
}

+ (NSString *)ghRawURLForRepo:(NSString *)fullName path:(NSString *)path ref:(NSString *)ref {
    NSString *r = ref.length ? ref : @"HEAD";
    NSMutableArray *parts = [NSMutableArray array];
    for (NSString *seg in [path componentsSeparatedByString:@"/"]) {
        if (seg.length) [parts addObject:[LHTools encodeURIComponent:seg]];
    }
    return [NSString stringWithFormat:@"https://raw.githubusercontent.com/%@/%@/%@",
            fullName, r, [parts componentsJoinedByString:@"/"]];
}

@end
