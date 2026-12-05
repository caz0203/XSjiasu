//
//  LHPanLogin.m
//  文件下载助手 — 网盘账号网页登录
//
//  做法和正常的网盘 App 一样：内嵌官方登录页，用户在页面里扫码 / 短信 / 密码登录，
//  登录完成由 App 自己把 Cookie（以及阿里 / 123 的 localStorage token）收下来。
//  凭据优先写 Keychain，写不进去（伪签名环境常见 -34018）就回退 NSUserDefaults。
//

#import "LHPanLogin.h"
#import "LHLog.h"
#import "LHUI.h"
#import <WebKit/WebKit.h>
#import <Security/Security.h>

/// 夸克 / UC 的手机 UA 会被 302 到 App 下载推广页（h5.sm.cn），
/// 官方登录框只在桌面版网页里。这里统一用桌面 Chrome UA。
static NSString * const kLHLoginDesktopUA = @"Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36";

#pragma mark - 凭据模型

@implementation LHPanCredential

- (BOOL)isValid {
    return self.cookie.length > 8 || self.token.length > 8;
}

- (NSString *)description {
    return [NSString stringWithFormat:@"<LHPanCredential %@ nick=%@ cookie=%luB token=%luB>",
            self.providerId, self.nickname, (unsigned long)self.cookie.length, (unsigned long)self.token.length];
}

@end

#pragma mark - 页面授权抓取

/// 在文档开始时 hook fetch / XHR，把页面请求头里的 Authorization 抄到 window.__lhAuth。
/// 登录页和「静默补抓」共用同一段脚本：迅雷这类平台把 OAuth token 放在内存里，
/// 页面 API 请求头是唯一出口，Cookie 里不一定有。只留在本机内存，不上传。
static NSString *LHPanAuthHookJS(void) {
    return @"(function(){if(window.__lhHooked)return;window.__lhHooked=1;"
            "function pick(h){try{if(!h)return;"
              "if(typeof h.get==='function'){var a=h.get('authorization')||h.get('Authorization');if(a)window.__lhAuth=a;return;}"
              "if(Object.prototype.toString.call(h)==='[object Array]'){for(var i=0;i<h.length;i++){var p=h[i];if(p&&String(p[0]).toLowerCase()==='authorization'&&p[1])window.__lhAuth=p[1];}return;}"
              "if(typeof h==='object'){for(var k in h){if(String(k).toLowerCase()==='authorization'&&h[k])window.__lhAuth=h[k];}}"
            "}catch(e){}}"
            "var of=window.fetch;if(of){window.fetch=function(input,init){try{"
              "if(init&&init.headers)pick(init.headers);else if(input&&input.headers)pick(input.headers);"
            "}catch(e){}return of.apply(this,arguments);};}"
            "var oo=XMLHttpRequest.prototype.setRequestHeader;"
            "XMLHttpRequest.prototype.setRequestHeader=function(k,v){try{"
              "if(String(k).toLowerCase()==='authorization'&&v)window.__lhAuth=v;"
            "}catch(e){}return oo.apply(this,arguments);};"
            "})();";
}

/// 屏幕外 4pt 的 WKWebView：用共享 cookie 打开网盘首页，等页面自己发一次 API，
/// 把 Authorization 抄回来。用于「账号登着，但本地凭据里没有 Bearer」的场景。
@interface LHPanWebHealer : NSObject <WKNavigationDelegate>
@property (nonatomic, copy) NSString *providerId;
@property (nonatomic, copy) NSString *homeURL;
@property (nonatomic, strong) WKWebView *web;
@property (nonatomic, strong) UIWindow *host;
@property (nonatomic, strong) NSTimer *timer;
@property (nonatomic, assign) NSInteger ticks;
@property (nonatomic, copy) void (^completion)(LHPanCredential *);
@property (nonatomic, assign) BOOL finished;
+ (void)healProvider:(NSString *)providerId
             homeURL:(NSString *)homeURL
          completion:(void (^)(LHPanCredential *))completion;
@end

#pragma mark - Keychain 小仓库

static NSString *const kLHVaultService = @"com.shilian.pan.credential";
static NSString *const kLHVaultFallbackPrefix = @"panCred.";

static NSData *LHVaultRead(NSString *account) {
    if (account.length == 0) return nil;
    NSDictionary *q = @{(__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
                        (__bridge id)kSecAttrService: kLHVaultService,
                        (__bridge id)kSecAttrAccount: account,
                        (__bridge id)kSecReturnData: @YES,
                        (__bridge id)kSecMatchLimit: (__bridge id)kSecMatchLimitOne};
    CFTypeRef out = NULL;
    OSStatus st = SecItemCopyMatching((__bridge CFDictionaryRef)q, &out);
    if (st == errSecSuccess && out) return (__bridge_transfer NSData *)out;
    return nil;
}

static BOOL LHVaultWrite(NSString *account, NSData *data) {
    if (account.length == 0 || data.length == 0) return NO;
    NSDictionary *base = @{(__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
                          (__bridge id)kSecAttrService: kLHVaultService,
                          (__bridge id)kSecAttrAccount: account};
    SecItemDelete((__bridge CFDictionaryRef)base);
    NSMutableDictionary *add = [base mutableCopy];
    add[(__bridge id)kSecValueData] = data;
    add[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlock;
    OSStatus st = SecItemAdd((__bridge CFDictionaryRef)add, NULL);
    return st == errSecSuccess;
}

static void LHVaultDelete(NSString *account) {
    if (account.length == 0) return;
    NSDictionary *q = @{(__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
                        (__bridge id)kSecAttrService: kLHVaultService,
                        (__bridge id)kSecAttrAccount: account};
    SecItemDelete((__bridge CFDictionaryRef)q);
}

#pragma mark - 昵称抽取

static NSString *LHFindStringInJSON(NSDictionary *d, NSArray<NSString *> *keys, NSInteger depth) {
    if (![d isKindOfClass:NSDictionary.class] || depth > 4) return nil;
    for (NSString *k in keys) {
        id v = d[k];
        if ([v isKindOfClass:NSString.class]) {
            NSString *s = v;
            if (s.length > 0 && s.length <= 40) return s;
        } else if ([v isKindOfClass:NSNumber.class]) {
            return [(NSNumber *)v stringValue];
        }
    }
    for (id v in d.allValues) {
        if ([v isKindOfClass:NSDictionary.class]) {
            NSString *r = LHFindStringInJSON(v, keys, depth + 1);
            if (r.length) return r;
        }
    }
    return nil;
}

/// 递归找长 token（access_token 通常远超 40 字符，不能复用昵称那个限长函数）
static NSString *LHFindTokenInJSON(id obj, NSInteger depth) {
    if (!obj || depth > 5) return nil;
    if ([obj isKindOfClass:NSDictionary.class]) {
        NSDictionary *d = obj;
        for (NSString *k in @[@"access_token", @"accessToken", @"token"]) {
            id v = d[k];
            if ([v isKindOfClass:NSString.class] && [(NSString *)v length] > 16) return v;
        }
        for (id v in d.allValues) {
            NSString *r = LHFindTokenInJSON(v, depth + 1);
            if (r.length) return r;
        }
    } else if ([obj isKindOfClass:NSArray.class]) {
        for (id v in obj) {
            NSString *r = LHFindTokenInJSON(v, depth + 1);
            if (r.length) return r;
        }
    }
    return nil;
}

#pragma mark - LHPanKit 登录能力

@interface LHPanKit (LoginPrivate)
+ (BOOL)cookie:(NSHTTPCookie *)c matchesHosts:(NSArray<NSString *> *)hosts;
+ (BOOL)isTrackingCookie:(NSString *)name;
+ (NSString *)vaultAccount:(NSString *)providerId;
@end

@implementation LHPanKit (Login)

+ (NSArray<NSDictionary *> *)loginProfiles {
    return @[
        @{@"id": @"aliyun", @"name": @"阿里云盘", @"icon": @"externaldrive.fill", @"tint": @0x6E7BF0,
          @"loginURL": @"https://www.alipan.com/signin",
          @"homeURL": @"https://www.alipan.com/",
          @"hosts": @[@"alipan.com", @"aliyundrive.com"],
          @"cookieNames": @[@"__puus", @"cookie2", @"login_aliyunid_ticket"],
          @"storageKeys": @[@"token", @"user_id"],
          @"note": @"可选登录：匿名分享已能浏览下载，登录后私密分享与限流表现更好"},

        @{@"id": @"baidu", @"name": @"百度网盘", @"icon": @"cloud.fill", @"tint": @0x4E8BF0,
          @"loginURL": @"https://pan.baidu.com/",
          @"homeURL": @"https://pan.baidu.com/",
          @"hosts": @[@"baidu.com"],
          @"cookieNames": @[@"BDUSS", @"BDUSS_BFESS", @"STOKEN"],
          @"storageKeys": @[@"nd_web_username"],
          @"note": @"支持扫码、短信、账号密码；登录后 dlink 仍受会员策略限制"},

        @{@"id": @"quark", @"name": @"夸克网盘", @"icon": @"bolt.horizontal.circle.fill", @"tint": @0x3A9BF0,
          @"loginURL": @"https://pan.quark.cn/",
          @"homeURL": @"https://pan.quark.cn/",
          @"preferDesktop": @YES,   // 手机 UA 会跳 App 推广页，桌面版才有登录框
          @"hosts": @[@"quark.cn"],
          @"cookieNames": @[@"__puus", @"__pus"],
          @"storageKeys": @[@"user_info", @"userInfo"],
          @"note": @"支持扫码、手机号 + 验证码"},

        @{@"id": @"uc", @"name": @"UC 网盘", @"icon": @"safari.fill", @"tint": @0xF2833C,
          @"loginURL": @"https://drive.uc.cn/",
          @"homeURL": @"https://drive.uc.cn/",
          @"preferDesktop": @YES,   // 同夸克，手机 UA 会跳推广页
          @"hosts": @[@"uc.cn"],
          @"cookieNames": @[@"__puus", @"__pus"],
          @"storageKeys": @[@"user_info", @"userInfo"],
          @"note": @"和夸克同一套云盘后端，账号通用；扫码 / 手机号登录"},

        @{@"id": @"pan123", @"name": @"123 云盘", @"icon": @"shippingbox.fill", @"tint": @0xE0A32E,
          @"loginURL": @"https://yun.123pan.com/login",
          @"homeURL": @"https://yun.123pan.com/",
          @"hosts": @[@"123pan.com", @"123684.com", @"123865.com", @"123912.com", @"123592.com"],
          @"cookieNames": @[@"authorToken"],
          @"storageKeys": @[@"authorToken", @"userInfo"],
          @"note": @"扫码 / 手机号登录；匿名取直链已可用，登录后可提高限额"},

        @{@"id": @"tianyi", @"name": @"天翼云盘", @"icon": @"cloud.sun.fill", @"tint": @0x2E86DE,
          @"loginURL": @"https://cloud.189.cn/web/login.html",
          @"homeURL": @"https://cloud.189.cn/web/main/",
          @"preferDesktop": @YES,   // 手机 UA 会落到「打开客户端 / 进入网页版」的引导页
          @"hosts": @[@"189.cn"],
          @"cookieNames": @[@"COOKIE_LOGIN_USER", @"COOKIE_LOGIN_USE"],
          @"storageKeys": @[@"userInfo", @"loginName"],
          @"note": @"扫码 / 短信 / 账号密码；分享可匿名浏览，登录后大文件更稳"},

        @{@"id": @"caiyun", @"name": @"移动云盘", @"icon": @"antenna.radiowaves.left.and.right", @"tint": @0x18A058,
          @"loginURL": @"https://yun.139.com/m/#/login",
          @"homeURL": @"https://yun.139.com/",
          @"hosts": @[@"139.com", @"10086.cn"],
          @"cookieNames": @[@"Os_SSo_Sid", @"RMKEY", @"USER_NAME"],
          @"storageKeys": @[@"userInfo"],
          @"note": @"手机号 + 验证码；直链受官方 App 授权限制，可浏览目录"},

        @{@"id": @"xunlei", @"name": @"迅雷云盘", @"icon": @"bolt.circle.fill", @"tint": @0x2E7CF6,
          @"loginURL": @"https://pan.xunlei.com/",
          @"homeURL": @"https://pan.xunlei.com/",
          @"hosts": @[@"xunlei.com"],
          @"bearer": @YES,   // 转存要 OAuth Bearer，光有 Cookie 不够，缺了就去页面里补抓
          @"cookieNames": @[@"authorization", @"pan_auth", @"sessionid"],
          @"storageKeys": @[@"__lh_auth", @"access_token", @"authorization"],
          @"note": @"扫码 / 手机号；登录后分享目录可浏览，普通文件自动转存取直链"},

        // ── 更多平台：登录态 + 内置浏览器直下 ──
        @{@"id": @"github", @"name": @"GitHub", @"icon": @"chevron.left.forwardslash.chevron.right", @"tint": @0x57606A,
          @"group": @"more", @"cap": @"token",
          @"loginURL": @"https://github.com/login",
          @"homeURL": @"https://github.com/",
          @"hosts": @[],
          @"cookieNames": @[],
          @"storageKeys": @[],
          @"note": @"用 Personal Access Token 登录；登录后可搜开源项目、下载 Release 与源码"},

        @{@"id": @"pan115", @"name": @"115 网盘", @"icon": @"tray.full.fill", @"tint": @0x2F8DE4,
          @"group": @"more", @"cap": @"web",
          @"loginURL": @"https://115.com/",
          @"homeURL": @"https://115.com/",
          @"preferDesktop": @YES,   // 手机 UA 打开的是官网推广页，没有登录入口
          @"hosts": @[@"115.com", @"115cdn.com"],
          @"cookieNames": @[@"UID", @"CID", @"SEID", @"KID"],
          @"storageKeys": @[@"user_id"],
          @"note": @"扫码 / 账号密码；分享页可在内置浏览器直接下载"},

        @{@"id": @"weiyun", @"name": @"腾讯微云", @"icon": @"square.stack.3d.up.fill", @"tint": @0x2BA6F5,
          @"group": @"more", @"cap": @"web",
          @"loginURL": @"https://www.weiyun.com/",
          @"homeURL": @"https://www.weiyun.com/",
          @"hosts": @[@"weiyun.com", @"qq.com"],
          @"cookieNames": @[@"p_skey", @"skey"],
          @"storageKeys": @[@"weiyun_user"],
          @"note": @"QQ / 微信扫码；分享页内置浏览器打开"},

        @{@"id": @"huawei", @"name": @"华为云空间", @"icon": @"camera.macro", @"tint": @0xE8453C,
          @"group": @"more", @"cap": @"web",
          @"loginURL": @"https://cloud.huawei.com/",
          @"homeURL": @"https://cloud.huawei.com/",
          @"preferDesktop": @YES,   // 登录表单在桌面版 CAS iframe 里，手机版只给语言选择
          @"hosts": @[@"huawei.com"],
          @"cookieNames": @[@"sessionid", @"userid"],
          @"storageKeys": @[@"userInfo"],
          @"note": @"华为账号登录；云盘文件在浏览器里直下"},

        @{@"id": @"xiaomi", @"name": @"小米云盘", @"icon": @"circle.hexagongrid.fill", @"tint": @0xFF6900,
          @"group": @"more", @"cap": @"web",
          @"loginURL": @"https://i.mi.com/",
          @"homeURL": @"https://i.mi.com/",
          @"hosts": @[@"xiaomi.com", @"mi.com"],
          @"cookieNames": @[@"serviceToken", @"cUserId"],
          @"storageKeys": @[@"userId"],
          @"note": @"小米账号登录；云盘页可在浏览器直接下载"},

        @{@"id": @"pikpak", @"name": @"PikPak", @"icon": @"paperplane.fill", @"tint": @0x1F8EFA,
          @"group": @"more", @"cap": @"web",
          @"loginURL": @"https://mypikpak.com/drive/login",
          @"homeURL": @"https://mypikpak.com/drive",
          @"preferDesktop": @YES,
          @"hosts": @[@"mypikpak.com", @"pikpak.com"],
          @"cookieNames": @[@"pikpak_session"],
          @"storageKeys": @[@"access_token", @"refresh_token"],
          @"note": @"邮箱 / 手机号登录；离线盘分享页用浏览器打开"},

        @{@"id": @"lanzou", @"name": @"蓝奏云", @"icon": @"arrow.up.doc.fill", @"tint": @0x3B82F6,
          @"group": @"more", @"cap": @"web",
          @"loginURL": @"https://up.woozooo.com/",
          @"homeURL": @"https://up.woozooo.com/",
          @"hosts": @[@"woozooo.com"],
          @"cookieNames": @[@"phpdisk_info", @"ylogin"],
          @"storageKeys": @[@"user_id"],
          @"note": @"账号密码登录；小文件分享多数可匿名直下"},

        @{@"id": @"vdisk", @"name": @"新浪微盘", @"icon": @"doc.text.fill", @"tint": @0xE6162D,
          @"group": @"more", @"cap": @"web",
          @"loginURL": @"https://vdisk.weibo.com/",
          @"homeURL": @"https://vdisk.weibo.com/",
          @"hosts": @[@"weibo.com", @"weibo.cn", @"sina.com.cn"],
          @"cookieNames": @[@"SUB", @"SUBP"],
          @"storageKeys": @[@"uid"],
          @"note": @"微博账号登录；分享文件在浏览器里下载"},

        @{@"id": @"gdrive", @"name": @"Google Drive", @"icon": @"triangle.fill", @"tint": @0x4285F4,
          @"group": @"more", @"cap": @"web",
          @"loginURL": @"https://accounts.google.com/ServiceLogin?service=wise",
          @"homeURL": @"https://drive.google.com/",
          @"hosts": @[@"google.com", @"googleapis.com"],
          @"cookieNames": @[@"SID", @"SSID", @"HSID", @"SAPISID"],
          @"storageKeys": @[@"authuser"],
          @"note": @"Google 账号登录，需要可访问的网络环境"}
    ];
}

+ (NSDictionary *)loginProfileForProvider:(NSString *)providerId {
    if (providerId.length == 0) return nil;
    for (NSDictionary *d in [self loginProfiles]) {
        if ([d[@"id"] isEqualToString:providerId]) return d;
    }
    return nil;
}

+ (NSString *)vaultAccount:(NSString *)providerId {
    return [@"cred." stringByAppendingString:providerId ?: @""];
}

+ (LHPanCredential *)credentialForProvider:(NSString *)providerId {
    if (providerId.length == 0) return nil;
    NSData *data = LHVaultRead([self vaultAccount:providerId]);
    if (!data) {
        // 回退：偏好里的 JSON（伪签名环境 Keychain 可能不可用）
        NSString *json = [NSUserDefaults.standardUserDefaults stringForKey:
                          [kLHVaultFallbackPrefix stringByAppendingString:providerId]];
        if (json.length) data = [json dataUsingEncoding:NSUTF8StringEncoding];
    }
    if (!data) return nil;
    NSDictionary *d = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![d isKindOfClass:NSDictionary.class]) return nil;
    LHPanCredential *c = [LHPanCredential new];
    c.providerId = providerId;
    c.cookie = d[@"cookie"] ?: @"";
    c.token = d[@"token"] ?: @"";
    c.refreshToken = d[@"refreshToken"] ?: @"";
    c.nickname = d[@"nickname"] ?: @"";
    c.avatar = d[@"avatar"] ?: @"";
    c.uid = d[@"uid"] ?: @"";
    c.savedAt = [d[@"at"] doubleValue];
    return c.isValid ? c : nil;
}

+ (void)saveCredential:(LHPanCredential *)cred forProvider:(NSString *)providerId {
    if (!cred || providerId.length == 0) return;
    cred.providerId = providerId;
    if (cred.savedAt <= 0) cred.savedAt = [NSDate date].timeIntervalSince1970;
    NSDictionary *d = @{@"cookie": cred.cookie ?: @"",
                        @"token": cred.token ?: @"",
                        @"refreshToken": cred.refreshToken ?: @"",
                        @"nickname": cred.nickname ?: @"",
                        @"avatar": cred.avatar ?: @"",
                        @"uid": cred.uid ?: @"",
                        @"at": @(cred.savedAt)};
    NSData *data = [NSJSONSerialization dataWithJSONObject:d options:0 error:NULL];
    if (!data) return;

    BOOL ok = LHVaultWrite([self vaultAccount:providerId], data);
    NSString *key = [kLHVaultFallbackPrefix stringByAppendingString:providerId];
    if (ok) {
        // Keychain 成功就不再留明文副本
        [NSUserDefaults.standardUserDefaults removeObjectForKey:key];
    } else {
        [NSUserDefaults.standardUserDefaults setObject:[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]
                                                forKey:key];
    }
    [NSUserDefaults.standardUserDefaults synchronize];
}

+ (void)clearCredentialForProvider:(NSString *)providerId {
    if (providerId.length == 0) return;
    if ([providerId isEqualToString:@"github"]) {
        [LHStore shared].githubToken = @"";
        [LHStore shared].githubLogin = @"";
        [[LHStore shared] save];
        return;
    }
    LHVaultDelete([self vaultAccount:providerId]);

    // 同步清掉 WKWebView 里的登录态，否则下次打开登录页还是已登录
    NSDictionary *profile = [self loginProfileForProvider:providerId];
    NSArray<NSString *> *hosts = profile[@"hosts"];
    if (hosts.count) {
        WKHTTPCookieStore *cs = [WKWebsiteDataStore defaultDataStore].httpCookieStore;
        [cs getAllCookies:^(NSArray<NSHTTPCookie *> *cookies) {
            for (NSHTTPCookie *c in cookies) {
                for (NSString *h in hosts) {
                    NSString *d = c.domain.lowercaseString ?: @"";
                    if ([d isEqualToString:h] || [d hasSuffix:[@"." stringByAppendingString:h]]) {
                        [cs deleteCookie:c completionHandler:nil];
                        break;
                    }
                }
            }
        }];

        NSSet *types = [NSSet setWithObjects:WKWebsiteDataTypeCookies,
                        WKWebsiteDataTypeLocalStorage, WKWebsiteDataTypeSessionStorage,
                        WKWebsiteDataTypeIndexedDBDatabases, nil];
        [[WKWebsiteDataStore defaultDataStore] fetchDataRecordsOfTypes:types completionHandler:^(NSArray<WKWebsiteDataRecord *> *records) {
            NSMutableArray *hits = [NSMutableArray array];
            for (WKWebsiteDataRecord *r in records) {
                for (NSString *part in [r.displayName componentsSeparatedByString:@", "]) {
                    NSString *d = part.lowercaseString;
                    for (NSString *h in hosts) {
                        if ([d isEqualToString:h] || [d hasSuffix:[@"." stringByAppendingString:h]]) {
                            [hits addObject:r];
                            break;
                        }
                    }
                }
            }
            if (hits.count) [[WKWebsiteDataStore defaultDataStore] removeDataOfTypes:types forDataRecords:hits completionHandler:^{}];
        }];
    }
    [NSUserDefaults.standardUserDefaults removeObjectForKey:
     [kLHVaultFallbackPrefix stringByAppendingString:providerId]];
    // 旧版本手填的 Cookie 也一并清掉
    [NSUserDefaults.standardUserDefaults removeObjectForKey:
     [@"panCookie." stringByAppendingString:providerId]];
    [NSUserDefaults.standardUserDefaults synchronize];
}

/// 只清网页会话（Cookie / localStorage），保留本机凭据。重新登录换账号时用。
/// 串行执行：先删 Cookie，等删完再清 localStorage，最后才回调，避免打开登录页时旧账号还在。
+ (void)purgeWebSessionForProvider:(NSString *)providerId completion:(void (^)(void))completion {
    NSDictionary *profile = [self loginProfileForProvider:providerId];
    NSArray<NSString *> *hosts = profile[@"hosts"];
    if (hosts.count == 0) { if (completion) completion(); return; }

    WKWebsiteDataStore *store = [WKWebsiteDataStore defaultDataStore];
    NSSet *types = [NSSet setWithObjects:WKWebsiteDataTypeCookies,
                    WKWebsiteDataTypeLocalStorage, WKWebsiteDataTypeSessionStorage,
                    WKWebsiteDataTypeIndexedDBDatabases, nil];

    void (^purgeRecords)(void) = ^{
        [store fetchDataRecordsOfTypes:types completionHandler:^(NSArray<WKWebsiteDataRecord *> *records) {
            NSMutableArray *hits = [NSMutableArray array];
            for (WKWebsiteDataRecord *r in records) {
                for (NSString *part in [r.displayName componentsSeparatedByString:@", "]) {
                    NSString *d = part.lowercaseString;
                    for (NSString *h in hosts) {
                        if ([d isEqualToString:h] || [d hasSuffix:[@"." stringByAppendingString:h]]) {
                            if (![hits containsObject:r]) [hits addObject:r];
                            break;
                        }
                    }
                }
            }
            if (hits.count == 0) {
                if (completion) completion();
                return;
            }
            [store removeDataOfTypes:types forDataRecords:hits completionHandler:^{
                if (completion) completion();
            }];
        }];
    };

    WKHTTPCookieStore *cs = store.httpCookieStore;
    [cs getAllCookies:^(NSArray<NSHTTPCookie *> *cookies) {
        NSMutableArray<NSHTTPCookie *> *mine = [NSMutableArray array];
        for (NSHTTPCookie *c in cookies) {
            for (NSString *h in hosts) {
                NSString *d = c.domain.lowercaseString ?: @"";
                if ([d isEqualToString:h] || [d hasSuffix:[@"." stringByAppendingString:h]]) {
                    [mine addObject:c];
                    break;
                }
            }
        }
        if (mine.count == 0) { purgeRecords(); return; }
        __block NSInteger left = (NSInteger)mine.count;
        for (NSHTTPCookie *c in mine) {
            [cs deleteCookie:c completionHandler:^{
                left -= 1;
                if (left <= 0) purgeRecords();
            }];
        }
    }];
}

+ (BOOL)isLoggedIn:(NSString *)providerId {
    if ([providerId isEqualToString:@"github"]) return [LHStore shared].githubToken.length > 0;
    if (![self credentialForProvider:providerId].isValid) return NO;
    // 令牌过期却还显示「已登录」，用户会以为下载失败是别的原因
    if ([LHPanKit tokenExpiredForProvider:providerId]) return NO;
    return YES;
}

+ (NSString *)displayNameForProvider:(NSString *)providerId {
    if ([providerId isEqualToString:@"github"]) {
        NSString *login = [LHStore shared].githubLogin;
        return login.length ? login : ([LHStore shared].githubToken.length ? @"已登录" : @"");
    }
    LHPanCredential *c = [self credentialForProvider:providerId];
    if (!c) return @"";
    if (c.nickname.length) return c.nickname;
    return @"已登录";
}

+ (NSString *)statusTextForProvider:(NSString *)providerId {
    if ([providerId isEqualToString:@"github"]) {
        if ([LHStore shared].githubToken.length == 0) return @"未登录 · 点此登录";
        NSString *login = [LHStore shared].githubLogin;
        return login.length ? [NSString stringWithFormat:@"已登录 · @%@", login] : @"已登录 · 令牌已保存";
    }
    LHPanCredential *c = [self credentialForProvider:providerId];
    if (!c) return @"未登录 · 点此登录";
    if ([LHPanKit tokenExpiredForProvider:providerId]) return @"登录已过期 · 点此重新登录";
    if (c.nickname.length) return [NSString stringWithFormat:@"已登录 · %@", c.nickname];
    return @"已登录";
}

+ (BOOL)cookie:(NSHTTPCookie *)c matchesHosts:(NSArray<NSString *> *)hosts {
    NSString *domain = c.domain.lowercaseString ?: @"";
    for (NSString *h in hosts) {
        if ([domain isEqualToString:h] || [domain hasSuffix:[@"." stringByAppendingString:h]]) return YES;
    }
    return NO;
}

+ (BOOL)cookies:(NSArray<NSHTTPCookie *> *)cookies
        storage:(NSDictionary<NSString *, NSString *> *)storage
    matchProfile:(NSDictionary *)profile {
    if (!profile) return NO;
    NSArray *hosts = profile[@"hosts"] ?: @[];
    NSArray *names = profile[@"cookieNames"] ?: @[];

    for (NSHTTPCookie *c in cookies) {
        if (![self cookie:c matchesHosts:hosts]) continue;
        for (NSString *n in names) {
            if ([c.name caseInsensitiveCompare:n] == NSOrderedSame && c.value.length > 4) return YES;
        }
    }
    for (NSString *k in profile[@"storageKeys"] ?: @[]) {
        NSString *v = storage[k];
        if (![v isKindOfClass:NSString.class] || v.length < 5) continue;
        if ([v isEqualToString:@"{}"] || [v isEqualToString:@"null"]) continue;
        return YES;
    }
    return NO;
}

+ (BOOL)isTrackingCookie:(NSString *)name {
    NSString *low = name.lowercaseString;
    NSArray *deny = @[@"hm_", @"_ga", @"_gid", @"_gat", @"sensorsdata", @"hmaccount",
                      @"ab_sr", @"__snaker", @"webp", @"channel_id", @"log_page"];
    for (NSString *d in deny) if ([low hasPrefix:d]) return YES;
    return NO;
}

+ (NSString *)cookieHeaderFromCookies:(NSArray<NSHTTPCookie *> *)cookies hosts:(NSArray<NSString *> *)hosts {
    NSMutableDictionary<NSString *, NSHTTPCookie *> *picked = [NSMutableDictionary dictionary];
    for (NSHTTPCookie *c in cookies) {
        if (![self cookie:c matchesHosts:hosts ?: @[]]) continue;
        if (c.name.length == 0 || c.value.length == 0) continue;
        if ([self isTrackingCookie:c.name]) continue;
        // 同名的保留 path 更长的那条
        NSHTTPCookie *exist = picked[c.name.lowercaseString];
        if (exist && exist.path.length >= c.path.length) continue;
        picked[c.name.lowercaseString] = c;
    }
    // 登录用的 cookie 排在最前面：以前按字典无序拼、超过 6000 字符直接截尾，
    // 迅雷的 authorization、夸克的 __puus 这类长 JWT 有可能刚好被切掉，
    // 结果就是「账号登着，下载却提示未登录」。
    NSArray<NSString *> *priority = @[@"authorization", @"pan_auth", @"__puus", @"__pus",
                                      @"sub", @"subp", @"seid", @"uid", @"cid", @"kid",
                                      @"p_skey", @"skey", @"sessionid", @"userid",
                                      @"servicetoken", @"cuserid", @"phpdisk_info", @"access_token"];
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    NSMutableSet<NSString *> *used = [NSMutableSet set];
    for (NSString *key in priority) {
        NSHTTPCookie *c = picked[key];
        if (!c || [used containsObject:key]) continue;
        [parts addObject:[NSString stringWithFormat:@"%@=%@", c.name, c.value]];
        [used addObject:key];
    }
    for (NSString *key in picked) {
        if ([used containsObject:key]) continue;
        NSHTTPCookie *c = picked[key];
        [parts addObject:[NSString stringWithFormat:@"%@=%@", c.name, c.value]];
    }
    NSString *header = [parts componentsJoinedByString:@"; "];
    if (header.length > 6000) header = [header substringToIndex:6000];
    return header;
}

+ (nullable NSString *)cookieValueNamed:(NSString *)name inCookies:(NSArray<NSHTTPCookie *> *)cookies {
    for (NSHTTPCookie *c in cookies) {
        if ([c.name caseInsensitiveCompare:name] == NSOrderedSame && c.value.length) return c.value;
    }
    return nil;
}

+ (nullable NSString *)authTokenFromCookies:(NSArray<NSHTTPCookie *> *)cookies
                                    storage:(NSDictionary<NSString *, NSString *> *)storage {
    // 1) 登录页 hook 抄下来的 Authorization 最可信
    NSString *v = storage[@"__lh_auth"];
    if ([v isKindOfClass:NSString.class] && v.length > 8) return v;
    // 2) localStorage 里明确叫 token 的键
    for (NSString *k in @[@"access_token", @"accessToken", @"authorization", @"Authorization"]) {
        NSString *x = storage[k];
        if (![x isKindOfClass:NSString.class] || x.length < 20) continue;
        if ([x hasPrefix:@"{"] || [x hasPrefix:@"["]) continue;
        return x;
    }
    // 3) Cookie：迅雷把 OAuth token 写在 authorization，老版本叫 pan_auth
    NSString *authCookie = [self cookieValueNamed:@"authorization" inCookies:cookies];
    if (authCookie.length > 8) return authCookie;
    NSString *panAuth = [self cookieValueNamed:@"pan_auth" inCookies:cookies];
    if (panAuth.length > 40 && [panAuth hasPrefix:@"eyJ"]) return panAuth;
    // 4) 兜底：JWT 形状的 cookie 值
    for (NSHTTPCookie *c in cookies) {
        if (c.value.length > 40 && [c.value hasPrefix:@"eyJ"]) return c.value;
    }
    return nil;
}

/// 旧凭据打底、新抓的覆盖，合成一份完整凭据
+ (LHPanCredential *)mergeCredentialForProvider:(NSString *)providerId
                                        cookies:(NSArray<NSHTTPCookie *> *)cookies
                                        storage:(NSDictionary<NSString *, NSString *> *)storage {
    NSDictionary *profile = [self loginProfileForProvider:providerId];
    LHPanCredential *old = [self credentialForProvider:providerId];

    LHPanCredential *cred = [LHPanCredential new];
    cred.providerId = providerId;
    cred.savedAt = [NSDate date].timeIntervalSince1970;
    cred.nickname = old.nickname;
    cred.avatar = old.avatar;
    cred.uid = old.uid;

    NSMutableDictionary<NSString *, NSString *> *pairs = [NSMutableDictionary dictionary];
    void (^absorb)(NSString *) = ^(NSString *header) {
        for (NSString *pair in [header componentsSeparatedByString:@";"]) {
            NSString *item = [pair stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            NSRange eq = [item rangeOfString:@"="];
            if (eq.location == NSNotFound || eq.location == 0) continue;
            NSString *k = [item substringToIndex:eq.location];
            NSString *val = [item substringFromIndex:eq.location + 1];
            if (k.length && val.length) pairs[k] = val;
        }
    };
    absorb(old.cookie ?: @"");
    absorb([self cookieHeaderFromCookies:cookies hosts:profile[@"hosts"] ?: @[]]);
    if (storage[@"__lh_cookie"]) absorb(storage[@"__lh_cookie"]);

    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    for (NSString *k in pairs) [parts addObject:[NSString stringWithFormat:@"%@=%@", k, pairs[k]]];
    cred.cookie = [parts componentsJoinedByString:@"; "];

    NSString *token = [self authTokenFromCookies:cookies storage:storage];
    cred.token = token.length ? token : (old.token ?: @"");

    // 迅雷的长期凭据：优先 localStorage 的 refresh_token，
    // 也兼容把它塞在 localStorage.token 的 JSON 里、或写成 Cookie 的站点。
    NSString *refresh = storage[@"refresh_token"];
    if (![refresh isKindOfClass:NSString.class] || refresh.length < 8) refresh = storage[@"refreshToken"];
    if (![refresh isKindOfClass:NSString.class] || refresh.length < 8) {
        NSString *blob = storage[@"token"];
        if ([blob isKindOfClass:NSString.class] && [blob hasPrefix:@"{"]) {
            id obj = [NSJSONSerialization JSONObjectWithData:[blob dataUsingEncoding:NSUTF8StringEncoding]
                                                     options:0 error:NULL];
            if ([obj isKindOfClass:NSDictionary.class]) {
                NSString *v = obj[@"refresh_token"] ?: obj[@"refreshToken"];
                if ([v isKindOfClass:NSString.class] && v.length > 8) refresh = v;
            }
        }
    }
    if (![refresh isKindOfClass:NSString.class] || refresh.length < 8) {
        refresh = [self cookieValueNamed:@"refresh_token" inCookies:cookies];
        if (refresh.length > 8) refresh = [refresh stringByRemovingPercentEncoding] ?: refresh;
    }
    cred.refreshToken = (refresh.length > 8) ? refresh : (old.refreshToken ?: @"");

    [self enrichCredential:cred fromStorage:storage];
    return cred;
}

+ (BOOL)credentialHasAuth:(LHPanCredential *)cred {
    if (cred.token.length > 8) return YES;
    for (NSString *pair in [cred.cookie componentsSeparatedByString:@";"]) {
        NSRange eq = [pair rangeOfString:@"="];
        if (eq.location == NSNotFound) continue;
        NSString *k = [[pair substringToIndex:eq.location]
                       stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet].lowercaseString;
        NSString *v = [pair substringFromIndex:eq.location + 1];
        // authorization 一定是 OAuth 令牌；pan_auth 只在是 JWT 时才算
        // （有的版本它只是个普通会话串，拿去当 Bearer 会被 401）
        if ([k isEqualToString:@"authorization"] && v.length > 8) return YES;
        if ([k isEqualToString:@"pan_auth"] && v.length > 40 && [v hasPrefix:@"eyJ"]) return YES;
    }
    return NO;
}

+ (void)healCredentialFromWebForProvider:(NSString *)providerId
                              completion:(void (^)(LHPanCredential *))completion {
    [self healCredentialFromWebForProvider:providerId force:NO completion:completion];
}

+ (void)healCredentialFromWebForProvider:(NSString *)providerId
                                   force:(BOOL)force
                              completion:(void (^)(LHPanCredential *))completion {
    void (^done)(LHPanCredential *) = ^(LHPanCredential *c) {
        if (completion) completion(c);
    };
    if (providerId.length == 0) { done(nil); return; }
    NSDictionary *profile = [self loginProfileForProvider:providerId];
    if (!profile) { done(nil); return; }

    LHPanCredential *old = [self credentialForProvider:providerId];
    NSTimeInterval now = [NSDate date].timeIntervalSince1970;
    BOOL freshToken = old.token.length > 8 && (now - old.savedAt) < 600;

    dispatch_async(dispatch_get_main_queue(), ^{
        WKHTTPCookieStore *store = WKWebsiteDataStore.defaultDataStore.httpCookieStore;
        [store getAllCookies:^(NSArray<NSHTTPCookie *> *cookies) {
            dispatch_async(dispatch_get_main_queue(), ^{
                LHPanCredential *merged = [self mergeCredentialForProvider:providerId
                                                                   cookies:cookies
                                                                   storage:@{}];
                BOOL bearer = [profile[@"bearer"] boolValue];
                // Cookie 里直接有 authorization 最省事；否则只有在「刚抓过且没被要求强刷」时才复用
                BOOL cookieAuth = [self cookieValueNamed:@"authorization" inCookies:cookies].length > 8;
                BOOL ready = bearer ? (cookieAuth || (!force && freshToken)) : merged.isValid;
                if (ready) {
                    [self saveCredential:merged forProvider:providerId];
                    done(merged);
                    return;
                }
                // Cookie 里没有令牌：迅雷这类平台只在页面请求头里带 Bearer，
                // 静默回首页等它自己发一次 API，把 Authorization 抄回来。
                NSString *home = profile[@"homeURL"] ?: profile[@"loginURL"];
                [LHPanWebHealer healProvider:providerId homeURL:home completion:^(LHPanCredential *c) {
                    if (c) [self saveCredential:c forProvider:providerId];
                    done(c);
                }];
            });
        }];
    });
}

+ (void)enrichCredential:(LHPanCredential *)cred
            fromStorage:(NSDictionary<NSString *, NSString *> *)storage {
    if (!cred) return;
    NSArray *nickKeys = @[@"nickname", @"nickName", @"nick_name", @"display_name", @"displayName",
                          @"show_name", @"user_name", @"username", @"uname"];
    NSArray *avatarKeys = @[@"avatar", @"avatar_url", @"avatarUrl", @"headimgurl", @"head_img",
                            @"figureurl", @"portrait", @"large_avatar"];
    NSArray *uidKeys = @[@"user_id", @"userId", @"uid", @"userid", @"sub"];

    for (NSString *k in storage) {
        NSString *v = storage[k];
        if (v.length == 0) continue;
        NSDictionary *json = nil;
        if ([v hasPrefix:@"{"] || [v hasPrefix:@"["]) {
            id obj = [NSJSONSerialization JSONObjectWithData:[v dataUsingEncoding:NSUTF8StringEncoding]
                                                     options:0 error:NULL];
            if ([obj isKindOfClass:NSDictionary.class]) json = obj;
            else if ([obj isKindOfClass:NSArray.class] && [obj count]) json = [obj firstObject];
        }
        if (json) {
            if (cred.nickname.length == 0) cred.nickname = LHFindStringInJSON(json, nickKeys, 0) ?: @"";
            if (cred.avatar.length == 0) cred.avatar = LHFindStringInJSON(json, avatarKeys, 0) ?: @"";
            if (cred.uid.length == 0) cred.uid = LHFindStringInJSON(json, uidKeys, 0) ?: @"";
        } else if (v.length <= 32 && ![v hasPrefix:@"{"]) {
            if (cred.nickname.length == 0 && [k.lowercaseString containsString:@"name"]) cred.nickname = v;
        }
        if (cred.nickname.length && cred.uid.length) break;
    }

    NSDictionary *prof = [self loginProfileForProvider:cred.providerId];
    BOOL bearer = [prof[@"bearer"] boolValue];

    if (cred.token.length == 0) {
        // 登录页 hook 抓到的 Authorization 优先（迅雷等 Bearer 平台）
        NSString *auth = storage[@"__lh_auth"];
        if ([auth isKindOfClass:NSString.class] && auth.length > 8) cred.token = auth;
    }
    // Bearer 平台的令牌必须精确：页面 localStorage 里还有一堆同名的 csrf / 临时 token，
    // 猜错一个就会变成「已登录但取链 401」，所以只认上面那个明确来源。
    if (cred.token.length == 0 && !bearer) {
        for (NSString *k in @[@"token", @"authorToken", @"access_token"]) {
            NSString *v = storage[k];
            if (v.length <= 8) continue;
            if ([v hasPrefix:@"{"]) {
                id obj = [NSJSONSerialization JSONObjectWithData:[v dataUsingEncoding:NSUTF8StringEncoding]
                                                         options:0 error:NULL];
                if ([obj isKindOfClass:NSDictionary.class]) {
                    NSString *at = obj[@"access_token"] ?: obj[@"token"] ?: obj[@"accessToken"];
                    if ([at isKindOfClass:NSString.class] && at.length > 8) { cred.token = at; break; }
                }
            } else {
                cred.token = v;
                break;
            }
        }
    }
    if (cred.token.length == 0 && !bearer) {
        // 有些站点把会话塞在 credentials / user_info 这类 JSON 里，递归兜一层
        for (NSString *k in storage) {
            NSString *v = storage[k];
            if (v.length < 24) continue;
            if (![v hasPrefix:@"{"] && ![v hasPrefix:@"["]) continue;
            id obj = [NSJSONSerialization JSONObjectWithData:[v dataUsingEncoding:NSUTF8StringEncoding]
                                                     options:0 error:NULL];
            NSString *t = LHFindTokenInJSON(obj, 0);
            if (t.length) { cred.token = t; break; }
        }
    }
}

@end

#pragma mark - 登录页

@interface LHPanLoginController () <WKNavigationDelegate, WKUIDelegate>
@property (nonatomic, copy) NSString *providerId;
@property (nonatomic, strong) NSDictionary *profile;
@property (nonatomic, strong) WKWebView *web;
@property (nonatomic, strong) UIProgressView *progress;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIButton *desktopButton;
@property (nonatomic, strong) UIButton *closeButton;
@property (nonatomic, strong) NSTimer *poller;
@property (nonatomic, assign) BOOL harvesting;
@property (nonatomic, assign) BOOL finished;      // 已保存并回调
@property (nonatomic, assign) BOOL desktopUA;
@property (nonatomic, assign) BOOL autoSwitched;      // 已经从推广页自动切到桌面版
@property (nonatomic, assign) BOOL triedFallback;
@property (nonatomic, assign) NSInteger authRetryCount;  // 迅雷：等页面发 API 再抄 Authorization，最多试 3 次
@property (nonatomic, strong) CAGradientLayer *glowLayer;
@property (nonatomic, strong) UIView *statusDot;
@property (nonatomic, strong) UILabel *securityLabel;
@end

@implementation LHPanLoginController

+ (void)presentForProvider:(NSString *)providerId
                      from:(UIViewController *)vc
                completion:(void (^)(BOOL, NSString *))completion {
    if (providerId.length == 0 || !vc) return;
    LHPanLoginController *login = [[LHPanLoginController alloc] initWithProvider:providerId];
    login.modalPresentationStyle = UIModalPresentationFullScreen;
    login.modalPresentationCapturesStatusBarAppearance = YES;
    login.onFinished = ^(BOOL ok, NSString *nickname) {
        if (completion) completion(ok, nickname);
    };
    [vc presentViewController:login animated:YES completion:nil];
}

- (instancetype)initWithProvider:(NSString *)providerId {
    if ((self = [super init])) {
        _providerId = [providerId copy];
        _profile = [LHPanKit loginProfileForProvider:providerId];
        _desktopUA = [_profile[@"preferDesktop"] boolValue];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [LHTheme bg];
    if (!self.profile) {
        UILabel *lab = [LHTheme label:@"该网盘暂不支持登录" font:[LHTheme f:14 w:UIFontWeightMedium] color:[LHTheme textFaint]];
        lab.textAlignment = NSTextAlignmentCenter;
        lab.translatesAutoresizingMaskIntoConstraints = NO;
        [self.view addSubview:lab];
        [NSLayoutConstraint activateConstraints:@[
            [lab.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
            [lab.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor]
        ]];
        return;
    }

    self.title = [NSString stringWithFormat:@"登录 %@", self.profile[@"name"]];

    WKWebViewConfiguration *cfg = [WKWebViewConfiguration new];
    cfg.websiteDataStore = [WKWebsiteDataStore defaultDataStore];   // 登录态持久，下次还登着
    cfg.allowsInlineMediaPlayback = YES;
    cfg.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeNone;

    // 有的网盘把 access_token 放在内存里，页面 API 请求头才是唯一出口（迅雷就是这样）。
    // 在文档开始时 hook fetch / XHR，把 Authorization 抄一份存到 window.__lhAuth，
    // 登录完成时随 localStorage 一起回传。只在本机内存里，不落盘、不外传。
    NSString *hookJS = LHPanAuthHookJS();
    [cfg.userContentController addUserScript:[[WKUserScript alloc] initWithSource:hookJS
                                                                   injectionTime:WKUserScriptInjectionTimeAtDocumentStart
                                                                forMainFrameOnly:NO]];
    self.web = [[WKWebView alloc] initWithFrame:CGRectZero configuration:cfg];
    self.web.translatesAutoresizingMaskIntoConstraints = NO;
    self.web.navigationDelegate = self;
    self.web.UIDelegate = self;
    self.web.allowsBackForwardNavigationGestures = YES;
    self.web.backgroundColor = [LHTheme bg];
    [self.web.layer setCornerRadius:21];
    self.web.layer.cornerCurve = kCACornerCurveContinuous;
    self.web.clipsToBounds = YES;
    [self.web addObserver:self forKeyPath:@"estimatedProgress" options:NSKeyValueObservingOptionNew context:nil];

    UIColor *tint = [LHTheme hex:[self.profile[@"tint"] integerValue]];

    // 背景光斑：品牌色在右上角晕开，和首页 / 设置页同一套底
    CAGradientLayer *glow = [CAGradientLayer layer];
    glow.type = kCAGradientLayerRadial;
    glow.colors = @[(id)[tint colorWithAlphaComponent:[LHTheme isDark] ? 0.28 : 0.18].CGColor,
                    (id)[tint colorWithAlphaComponent:0.0].CGColor];
    glow.locations = @[@0.0, @1.0];
    glow.startPoint = CGPointMake(0.5, 0.5);
    glow.endPoint = CGPointMake(1.0, 1.0);
    [self.view.layer insertSublayer:glow atIndex:0];
    self.glowLayer = glow;

    // 顶部浮动玻璃条：关闭 / 平台 / 桌面版
    UIVisualEffectView *header = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial]];
    header.translatesAutoresizingMaskIntoConstraints = NO;
    header.layer.cornerRadius = 20;
    header.layer.cornerCurve = kCACornerCurveContinuous;
    header.clipsToBounds = YES;
    header.contentView.backgroundColor = [[LHTheme bgSoft] colorWithAlphaComponent:[LHTheme isDark] ? 0.52 : 0.60];
    header.layer.borderWidth = 0.5;
    header.layer.borderColor = [[UIColor colorWithWhite:1 alpha:[LHTheme isDark] ? 0.12 : 0.55] CGColor];
    [self.view addSubview:header];

    self.closeButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.closeButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.closeButton setImage:[LHTheme symbol:@"xmark" size:12 color:[LHTheme text]] forState:UIControlStateNormal];
    self.closeButton.backgroundColor = [[LHTheme fill] colorWithAlphaComponent:[LHTheme isDark] ? 0.85 : 0.75];
    self.closeButton.layer.cornerRadius = 16;
    self.closeButton.layer.cornerCurve = kCACornerCurveContinuous;
    [self.closeButton addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [header.contentView addSubview:self.closeButton];

    // 平台徽标：品牌色圆角方块 + 图标
    UIView *badge = [UIView new];
    badge.translatesAutoresizingMaskIntoConstraints = NO;
    badge.backgroundColor = [tint colorWithAlphaComponent:[LHTheme isDark] ? 0.24 : 0.14];
    badge.layer.cornerRadius = 9;
    badge.layer.cornerCurve = kCACornerCurveContinuous;

    UIImageView *mark = [[UIImageView alloc] initWithImage:[LHTheme symbol:self.profile[@"icon"] size:14 color:tint]];
    mark.translatesAutoresizingMaskIntoConstraints = NO;
    mark.contentMode = UIViewContentModeScaleAspectFit;
    [badge addSubview:mark];

    UILabel *title = [LHTheme label:self.profile[@"name"] ?: @"登录" font:[LHTheme f:14 w:UIFontWeightSemibold] color:[LHTheme text]];
    title.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *subtitle = [LHTheme label:@"官方登录页 · 凭据只存本机" font:[LHTheme f:9.5 w:UIFontWeightRegular] color:[LHTheme textFaint]];
    subtitle.translatesAutoresizingMaskIntoConstraints = NO;
    subtitle.lineBreakMode = NSLineBreakByTruncatingTail;

    UIStackView *texts = [[UIStackView alloc] initWithArrangedSubviews:@[title, subtitle]];
    texts.axis = UILayoutConstraintAxisVertical;
    texts.spacing = 0.5;
    texts.alignment = UIStackViewAlignmentLeading;
    texts.translatesAutoresizingMaskIntoConstraints = NO;

    UIStackView *titleBox = [[UIStackView alloc] initWithArrangedSubviews:@[badge, texts]];
    titleBox.axis = UILayoutConstraintAxisHorizontal;
    titleBox.spacing = 8;
    titleBox.alignment = UIStackViewAlignmentCenter;
    titleBox.translatesAutoresizingMaskIntoConstraints = NO;
    [header.contentView addSubview:titleBox];

    self.desktopButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.desktopButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.desktopButton setTitle:@"桌面版" forState:UIControlStateNormal];
    self.desktopButton.titleLabel.font = [LHTheme f:11 w:UIFontWeightSemibold];
    [self.desktopButton setTitleColor:tint forState:UIControlStateNormal];
    self.desktopButton.backgroundColor = [tint colorWithAlphaComponent:0.14];
    self.desktopButton.layer.cornerRadius = 14;
    self.desktopButton.layer.cornerCurve = kCACornerCurveContinuous;
    [self.desktopButton addTarget:self action:@selector(toggleDesktop) forControlEvents:UIControlEventTouchUpInside];
    if (self.desktopUA) [self.desktopButton setTitle:@"手机版" forState:UIControlStateNormal];
    [header.contentView addSubview:self.desktopButton];

    // 进度条：贴在玻璃条下沿，用品牌色
    self.progress = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleBar];
    self.progress.translatesAutoresizingMaskIntoConstraints = NO;
    self.progress.progressTintColor = tint;
    self.progress.trackTintColor = [UIColor clearColor];
    [self.view addSubview:self.progress];

    // 网页卡片：圆角 + 渐变描边 + 阴影
    UIView *webCard = [UIView new];
    webCard.translatesAutoresizingMaskIntoConstraints = NO;
    webCard.backgroundColor = [LHTheme card];
    webCard.layer.cornerRadius = 22;
    webCard.layer.cornerCurve = kCACornerCurveContinuous;
    webCard.layer.shadowColor = UIColor.blackColor.CGColor;
    webCard.layer.shadowOpacity = [LHTheme isDark] ? 0.42 : 0.10;
    webCard.layer.shadowRadius = 20;
    webCard.layer.shadowOffset = CGSizeMake(0, 10);
    webCard.layer.borderWidth = 0.5;
    webCard.layer.borderColor = [[UIColor colorWithWhite:1 alpha:[LHTheme isDark] ? 0.14 : 0.70] CGColor];
    [self.view addSubview:webCard];
    [webCard addSubview:self.web];

    // 底部玻璃状态条
    UIVisualEffectView *footer = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterial]];
    footer.translatesAutoresizingMaskIntoConstraints = NO;
    footer.layer.cornerRadius = 17;
    footer.layer.cornerCurve = kCACornerCurveContinuous;
    footer.clipsToBounds = YES;
    footer.contentView.backgroundColor = [[LHTheme bgSoft] colorWithAlphaComponent:[LHTheme isDark] ? 0.50 : 0.58];
    footer.layer.borderWidth = 0.5;
    footer.layer.borderColor = [[UIColor colorWithWhite:1 alpha:[LHTheme isDark] ? 0.12 : 0.55] CGColor];
    [self.view addSubview:footer];

    UIImageView *lock = [[UIImageView alloc] initWithImage:[LHTheme symbol:@"lock.shield.fill" size:12 color:[LHTheme textFaint]]];
    lock.translatesAutoresizingMaskIntoConstraints = NO;
    [footer.contentView addSubview:lock];

    self.statusLabel = [LHTheme label:@"正在打开登录页…" font:[LHTheme f:11 w:UIFontWeightRegular] color:[LHTheme textDim]];
    self.statusLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.statusLabel.numberOfLines = 1;
    self.statusLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [footer.contentView addSubview:self.statusLabel];

    self.securityLabel = [LHTheme label:@"仅本机保存" font:[LHTheme f:9.5 w:UIFontWeightMedium] color:[LHTheme textFaint]];
    self.securityLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [footer.contentView addSubview:self.securityLabel];

    self.statusDot = [UIView new];
    self.statusDot.translatesAutoresizingMaskIntoConstraints = NO;
    self.statusDot.backgroundColor = tint;
    self.statusDot.layer.cornerRadius = 3;
    [footer.contentView addSubview:self.statusDot];

    [NSLayoutConstraint activateConstraints:@[
        [header.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:6],
        [header.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:12],
        [header.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-12],
        [header.heightAnchor constraintEqualToConstant:58],

        [self.closeButton.leadingAnchor constraintEqualToAnchor:header.contentView.leadingAnchor constant:10],
        [self.closeButton.centerYAnchor constraintEqualToAnchor:header.contentView.centerYAnchor],
        [self.closeButton.widthAnchor constraintEqualToConstant:32],
        [self.closeButton.heightAnchor constraintEqualToConstant:32],

        [badge.widthAnchor constraintEqualToConstant:26],
        [badge.heightAnchor constraintEqualToConstant:26],
        [mark.centerXAnchor constraintEqualToAnchor:badge.centerXAnchor],
        [mark.centerYAnchor constraintEqualToAnchor:badge.centerYAnchor],
        [mark.widthAnchor constraintEqualToConstant:15],
        [mark.heightAnchor constraintEqualToConstant:15],

        [titleBox.leadingAnchor constraintEqualToAnchor:self.closeButton.trailingAnchor constant:8],
        [titleBox.centerYAnchor constraintEqualToAnchor:header.contentView.centerYAnchor],
        [titleBox.trailingAnchor constraintLessThanOrEqualToAnchor:self.desktopButton.leadingAnchor constant:-8],

        [self.desktopButton.trailingAnchor constraintEqualToAnchor:header.contentView.trailingAnchor constant:-10],
        [self.desktopButton.centerYAnchor constraintEqualToAnchor:header.contentView.centerYAnchor],
        [self.desktopButton.widthAnchor constraintEqualToConstant:60],
        [self.desktopButton.heightAnchor constraintEqualToConstant:28],

        [self.progress.topAnchor constraintEqualToAnchor:header.bottomAnchor],
        [self.progress.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:18],
        [self.progress.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-18],
        [self.progress.heightAnchor constraintEqualToConstant:2],

        [webCard.topAnchor constraintEqualToAnchor:header.bottomAnchor constant:10],
        [webCard.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:12],
        [webCard.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-12],
        [webCard.bottomAnchor constraintEqualToAnchor:footer.topAnchor constant:-10],

        [self.web.topAnchor constraintEqualToAnchor:webCard.topAnchor],
        [self.web.leadingAnchor constraintEqualToAnchor:webCard.leadingAnchor],
        [self.web.trailingAnchor constraintEqualToAnchor:webCard.trailingAnchor],
        [self.web.bottomAnchor constraintEqualToAnchor:webCard.bottomAnchor],

        [footer.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:12],
        [footer.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-12],
        [footer.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor constant:-8],
        [footer.heightAnchor constraintEqualToConstant:42],

        [lock.leadingAnchor constraintEqualToAnchor:footer.contentView.leadingAnchor constant:14],
        [lock.centerYAnchor constraintEqualToAnchor:footer.contentView.centerYAnchor],
        [lock.widthAnchor constraintEqualToConstant:13],
        [lock.heightAnchor constraintEqualToConstant:13],

        [self.statusLabel.leadingAnchor constraintEqualToAnchor:lock.trailingAnchor constant:7],
        [self.statusLabel.centerYAnchor constraintEqualToAnchor:footer.contentView.centerYAnchor],
        [self.statusLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.statusDot.leadingAnchor constant:-7],

        [self.securityLabel.trailingAnchor constraintEqualToAnchor:footer.contentView.trailingAnchor constant:-14],
        [self.securityLabel.centerYAnchor constraintEqualToAnchor:footer.contentView.centerYAnchor],

        [self.statusDot.trailingAnchor constraintEqualToAnchor:self.securityLabel.leadingAnchor constant:-6],
        [self.statusDot.centerYAnchor constraintEqualToAnchor:footer.contentView.centerYAnchor],
        [self.statusDot.widthAnchor constraintEqualToConstant:6],
        [self.statusDot.heightAnchor constraintEqualToConstant:6]
    ]];

    UIRefreshControl *refresh = [UIRefreshControl new];
    refresh.tintColor = [LHTheme textFaint];
    [refresh addTarget:self action:@selector(pullRefresh:) forControlEvents:UIControlEventValueChanged];
    self.web.scrollView.refreshControl = refresh;

    [self loadLoginPage];

    __weak typeof(self) weakSelf = self;
    self.poller = [NSTimer scheduledTimerWithTimeInterval:2.0 repeats:YES block:^(NSTimer *t) {
        [weakSelf harvest:NO];
    }];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (self.glowLayer) {
        self.glowLayer.frame = CGRectMake(self.view.bounds.size.width - 240, -100, 340, 340);
    }
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return [LHTheme isDark] ? UIStatusBarStyleLightContent : UIStatusBarStyleDarkContent;
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.profile) [self harvest:NO];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.poller invalidate];
    self.poller = nil;
}

- (void)dealloc {
    [self.poller invalidate];
    @try { [self.web removeObserver:self forKeyPath:@"estimatedProgress"]; } @catch (__unused NSException *e) {}
}

#pragma mark 载入

- (void)loadLoginPage {
    NSString *url = self.profile[@"loginURL"];
    if (url.length == 0) return;
    self.triedFallback = NO;
    // 每次加载都重设，toggleDesktop 只负责改状态
    self.web.customUserAgent = self.desktopUA ? kLHLoginDesktopUA : nil;
    if (self.desktopUA) self.statusLabel.text = @"桌面版登录页 · 可直接扫码";
    NSURLRequest *req = [NSURLRequest requestWithURL:[NSURL URLWithString:url]
                                         cachePolicy:NSURLRequestUseProtocolCachePolicy
                                     timeoutInterval:25];
    [self.web loadRequest:req];
}

- (void)pullRefresh:(UIRefreshControl *)rc {
    [self.web reload];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [rc endRefreshing];
    });
}

- (void)toggleDesktop {
    self.desktopUA = !self.desktopUA;
    if (self.desktopUA) {
        self.web.customUserAgent = kLHLoginDesktopUA;
        [self.desktopButton setTitle:@"手机版" forState:UIControlStateNormal];
        self.statusLabel.text = @"已切到桌面版，可扫码登录";
    } else {
        self.web.customUserAgent = nil;
        [self.desktopButton setTitle:@"桌面版" forState:UIControlStateNormal];
        self.statusLabel.text = @"已切回手机版";
    }
    [LHTools haptic];
    [self loadLoginPage];
}

#pragma mark 抓取

/// 读 localStorage。跨域 iframe 读不到，但 cookie 是整站共享的，够用。
- (void)readStorage:(void (^)(NSDictionary<NSString *, NSString *> *))completion {
    NSString *js =
    @"(function(){var o={};try{for(var i=0;i<localStorage.length;i++){"
     "var k=localStorage.key(i);if(!k)continue;var v=localStorage.getItem(k);"
     "if(v&&v.length<4000)o[k]=v}}catch(e){}"
     "try{if(window.__NUXT__&&window.__NUXT__.state)o['__nuxt_state']=JSON.stringify(window.__NUXT__.state)}catch(e){}"
     "try{if(window.__lhAuth&&window.__lhAuth.length>8)o['__lh_auth']=window.__lhAuth}catch(e){}"
     "return JSON.stringify(o)})()";
    __weak typeof(self) weakSelf = self;
    [self.web evaluateJavaScript:js completionHandler:^(id result, NSError *error) {
        if (![result isKindOfClass:NSString.class]) { completion(@{}); return; }
        NSData *d = [(NSString *)result dataUsingEncoding:NSUTF8StringEncoding];
        id obj = [NSJSONSerialization JSONObjectWithData:d options:0 error:NULL];
        if (![obj isKindOfClass:NSDictionary.class]) { completion(@{}); return; }
        NSMutableDictionary *out = [NSMutableDictionary dictionary];
        for (NSString *k in obj) {
            if ([obj[k] isKindOfClass:NSString.class]) out[k] = obj[k];
        }
        (void)weakSelf;
        completion(out);
    }];
}

- (void)harvest:(BOOL)notifyIfEmpty {
    if (self.finished || self.harvesting || !self.profile) return;
    self.harvesting = YES;

    WKHTTPCookieStore *store = self.web.configuration.websiteDataStore.httpCookieStore;
    __weak typeof(self) weakSelf = self;
    [store getAllCookies:^(NSArray<NSHTTPCookie *> *cookies) {
        dispatch_async(dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        [self readStorage:^(NSDictionary<NSString *, NSString *> *storage) {
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            self.harvesting = NO;

            BOOL ok = [LHPanKit cookies:cookies storage:storage matchProfile:self.profile];
            if (!ok) {
                LHLogD(@"登录", @"%@ 暂未匹配到登录态（cookie %lu 个）", self.providerId, (unsigned long)cookies.count);
                if (notifyIfEmpty) {
                    [LHTools toast:@"还没检测到登录\n请在页面里完成登录后再关闭"];
                }
                return;
            }

            NSString *header = [LHPanKit cookieHeaderFromCookies:cookies hosts:self.profile[@"hosts"]];
            LHPanCredential *cred = [LHPanCredential new];
            cred.providerId = self.providerId;
            cred.cookie = header;
            // Bearer 平台（迅雷）的令牌不一定写在 Cookie 里，先从 cookie / 页面里精确取一次
            NSString *auth = [LHPanKit authTokenFromCookies:cookies storage:storage];
            if (auth.length) cred.token = auth;
            [LHPanKit enrichCredential:cred fromStorage:storage];
            if (!cred.isValid) {
                if (notifyIfEmpty) [LHTools toast:@"登录信息读取失败，请重试一次"];
                return;
            }
            // 迅雷的 access_token 只在页面请求头里，登录跳转后要等首页拉一次列表；
            // 第一次抓不到就等 1.2 秒再抓一次，避免只存了 Cookie 而下载时没授权。
            BOOL bearer = [self.profile[@"bearer"] boolValue];
            if (bearer && cred.token.length == 0 && self.authRetryCount < 3) {
                self.authRetryCount++;
                // 页面登录跳转后要等首页拉一次列表，1.2s 不一定够；多给两次机会
                NSTimeInterval delay = 1.1 + 0.5 * self.authRetryCount;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    [self harvest:notifyIfEmpty];
                });
                return;
            }
            [self finishWithCredential:cred];
        }];
        });
    }];
}

- (void)finishWithCredential:(LHPanCredential *)cred {
    if (self.finished) return;
    self.finished = YES;
    [self.poller invalidate];
    self.poller = nil;
    [LHPanKit saveCredential:cred forProvider:self.providerId];
    LHLogI(@"登录", @"%@ 登录态已保存 · %@ · cookie %luB · token %@", self.providerId,
           cred.nickname.length ? cred.nickname : @"账号", (unsigned long)cred.cookie.length,
           cred.token.length ? @"有" : @"无");

    NSString *who = cred.nickname.length ? cred.nickname : @"账号";
    self.statusLabel.text = [NSString stringWithFormat:@"已登录 · %@，正在返回…", who];
    self.statusLabel.textColor = [LHTheme success];
    self.statusDot.backgroundColor = [LHTheme success];
    self.securityLabel.text = @"已保存";
    self.securityLabel.textColor = [LHTheme success];
    [LHTools haptic];

    void (^done)(BOOL, NSString *) = self.onFinished;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.9 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf dismissViewControllerAnimated:YES completion:^{
            if (done) done(YES, cred.nickname);
        }];
    });
}

#pragma mark 关闭

- (void)closeTapped {
    if (self.finished) {
        [self dismissViewControllerAnimated:YES completion:nil];
        return;
    }
    // 关之前再抓一次：有的登录页收不到 didFinish
    WKHTTPCookieStore *store = self.web.configuration.websiteDataStore.httpCookieStore;
    __weak typeof(self) weakSelf = self;
    [store getAllCookies:^(NSArray<NSHTTPCookie *> *cookies) {
        dispatch_async(dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        [self readStorage:^(NSDictionary<NSString *, NSString *> *storage) {
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            if ([LHPanKit cookies:cookies storage:storage matchProfile:self.profile]) {
                [self harvest:NO];
                return;
            }
            [LHUIStyle confirm:self
                         title:@"还没完成登录"
                       message:@"现在关闭不会保存任何账号信息，下次还得重新登。"
                  destructive:NO
                    completion:^{
                void (^done)(BOOL, NSString *) = self.onFinished;
                [self dismissViewControllerAnimated:YES completion:^{
                    if (done) done(NO, nil);
                }];
            }];
        }];
        });
    }];
}

#pragma mark WKWebView

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if ([keyPath isEqualToString:@"estimatedProgress"]) {
        self.progress.progress = self.web.estimatedProgress;
        self.progress.hidden = self.web.estimatedProgress >= 1.0;
    }
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    if (self.finished) return;
    LHLogI(@"登录", @"%@ 页面加载完成 %@", self.providerId, [LHLog summaryForURL:webView.URL.absoluteString]);

    // 夸克 / UC 的手机 UA 会被 302 到「立即下载」推广页（h5.sm.cn / mobile-entry）。
    // 这不是登录页，检测到就自动切桌面版重新加载，用户不用自己找按钮。
    NSString *landed = webView.URL.absoluteString.lowercaseString ?: @"";
    BOOL promo = [landed containsString:@"h5.sm.cn"] || [landed containsString:@"mobile-entry"]
                 || [landed containsString:@"app.quark.cn"] || [landed containsString:@"download.html"]
                 || [landed containsString:@"broccoli.uc.cn"]
                 || [landed containsString:@"h5.cloud.189.cn"]
                 || [landed containsString:@"w.115.com"]
                 || [landed containsString:@"cloud.huawei.com/wap"];
    if (promo && !self.desktopUA && !self.autoSwitched) {
        LHLogW(@"登录", @"%@ 落到推广页 %@，自动切桌面版", self.providerId, landed);
        self.autoSwitched = YES;
        self.desktopUA = YES;
        [self.desktopButton setTitle:@"手机版" forState:UIControlStateNormal];
        self.statusLabel.text = @"已切到桌面版登录页…";
        [LHTools toast:@"这个平台手机上只给下载页，已切桌面版登录"];
        [self loadLoginPage];
        return;
    }

    self.statusLabel.text = @"登录完成后会自动保存，无需手动复制 Cookie";

    // 桌面版网页按 1024 宽布局，手机屏上缩到一屏，二维码才看得全
    if (self.desktopUA) {
        NSString *js = @"(function(){var m=document.querySelector('meta[name=viewport]');"
                        "if(!m){m=document.createElement('meta');m.name='viewport';"
                        "(document.head||document.documentElement).appendChild(m)}"
                        "m.setAttribute('content','width=1024, initial-scale=0.38, maximum-scale=3, user-scalable=yes');})()";
        [webView evaluateJavaScript:js completionHandler:nil];

    }
    [self harvest:NO];
}

- (void)webViewWebContentProcessDidTerminate:(WKWebView *)webView {
    self.statusLabel.text = @"页面进程已重启，正在重新加载…";
    [webView reload];
}

- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    if (error.code == NSURLErrorCancelled) return;
    // 有些平台的 /login 路径不存在，退回首页（未登录时首页会自己弹登录）
    NSString *home = self.profile[@"homeURL"];
    if (!self.triedFallback && home.length && ![webView.URL.absoluteString isEqualToString:home]) {
        self.triedFallback = YES;
        [webView loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:home]]];
        return;
    }
    LHLogE(@"登录", @"%@ 页面加载失败 %@：%@", self.providerId,
           [LHLog summaryForURL:webView.URL.absoluteString], error.localizedDescription ?: @"网络问题");
    self.statusLabel.text = [NSString stringWithFormat:@"页面加载失败：%@，可点右上桌面版重试", error.localizedDescription ?: @"网络问题"];
}

/// target=_blank：留在当前 WebView 里打开，否则「忘记密码」「注册」点了没反应
- (WKWebView *)webView:(WKWebView *)webView
createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration
           forNavigationAction:(WKNavigationAction *)navigationAction
                windowFeatures:(WKWindowFeatures *)windowFeatures {
    if (navigationAction.targetFrame == nil) {
        [webView loadRequest:navigationAction.request];
    }
    return nil;
}

/// 拉起支付宝 / 微信等外部 App；其余 scheme 放行
- (void)webView:(WKWebView *)webView
decidePolicyForNavigationAction:(WKNavigationAction *)navigationAction
decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler {
    NSURL *url = navigationAction.request.URL;
    NSString *scheme = url.scheme.lowercaseString ?: @"";
    if (scheme.length &&
        ![scheme isEqualToString:@"http"] && ![scheme isEqualToString:@"https"] &&
        ![scheme isEqualToString:@"about"] && ![scheme isEqualToString:@"file"] &&
        ![scheme isEqualToString:@"data"] && ![scheme isEqualToString:@"blob"]) {
        if ([[UIApplication sharedApplication] canOpenURL:url]) {
            [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
        }
        decisionHandler(WKNavigationActionPolicyCancel);
        return;
    }
    decisionHandler(WKNavigationActionPolicyAllow);
}

@end

#pragma mark - 静默补抓实现

@interface LHPanKit (LHPanHealerPrivate)
+ (LHPanCredential *)mergeCredentialForProvider:(NSString *)providerId
                                        cookies:(NSArray<NSHTTPCookie *> *)cookies
                                        storage:(NSDictionary<NSString *, NSString *> *)storage;
+ (BOOL)credentialHasAuth:(LHPanCredential *)cred;
@end

static LHPanWebHealer *LHPanActiveHealer = nil;

@implementation LHPanWebHealer

+ (void)healProvider:(NSString *)providerId
             homeURL:(NSString *)homeURL
          completion:(void (^)(LHPanCredential *))completion {
    if (providerId.length == 0 || homeURL.length == 0) {
        if (completion) completion(nil);
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        // 已经有一个在跑：把回调挂上去，共用同一次抓取，不重复开 WebView
        if (LHPanActiveHealer) {
            void (^prev)(LHPanCredential *) = LHPanActiveHealer.completion;
            LHPanActiveHealer.completion = ^(LHPanCredential *c) {
                if (prev) prev(c);
                if (completion) completion(c);
            };
            return;
        }
        LHPanWebHealer *h = [LHPanWebHealer new];
        h.providerId = providerId;
        h.homeURL = homeURL;
        h.completion = completion;
        LHPanActiveHealer = h;
        [h start];
    });
}

- (void)start {
    UIWindowScene *scene = nil;
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
        if ([s isKindOfClass:UIWindowScene.class] &&
            s.activationState == UISceneActivationStateForegroundActive) {
            scene = (UIWindowScene *)s;
            break;
        }
    }
    if (!scene) { [self finish:nil]; return; }

    // 4pt 的窗口放在屏幕左上角，alpha 很低：既能正常渲染执行 JS，又不会被看到
    self.host = [[UIWindow alloc] initWithWindowScene:scene];
    self.host.frame = CGRectMake(0, 0, 4, 4);
    self.host.windowLevel = UIWindowLevelNormal;
    self.host.alpha = 0.02;
    self.host.hidden = NO;

    UIViewController *vc = [UIViewController new];
    vc.view.backgroundColor = UIColor.clearColor;
    self.host.rootViewController = vc;

    WKWebViewConfiguration *cfg = [WKWebViewConfiguration new];
    cfg.websiteDataStore = WKWebsiteDataStore.defaultDataStore;
    [cfg.userContentController addUserScript:[[WKUserScript alloc] initWithSource:LHPanAuthHookJS()
                                                                   injectionTime:WKUserScriptInjectionTimeAtDocumentStart
                                                                forMainFrameOnly:NO]];
    self.web = [[WKWebView alloc] initWithFrame:CGRectMake(0, 0, 4, 4) configuration:cfg];
    self.web.navigationDelegate = self;
    self.web.alpha = 0.02;
    [vc.view addSubview:self.web];

    NSURLRequest *req = [NSURLRequest requestWithURL:[NSURL URLWithString:self.homeURL]
                                         cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                     timeoutInterval:20];
    [self.web loadRequest:req];

    self.ticks = 0;
    self.timer = [NSTimer scheduledTimerWithTimeInterval:0.5 target:self
                                               selector:@selector(tick) userInfo:nil repeats:YES];
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(7.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (self && !self.finished) [self finish:nil];
    });
}

- (void)tick {
    if (self.finished) return;
    self.ticks++;
    if (self.ticks > 13) { [self finish:nil]; return; }

    NSString *js =
    @"(function(){var o={auth:'',cookie:'',ls:{}};"
     "try{o.auth=window.__lhAuth||''}catch(e){}"
     "try{o.cookie=document.cookie||''}catch(e){}"
     "try{for(var i=0;i<localStorage.length;i++){var k=localStorage.key(i);var v=localStorage.getItem(k);"
     "if(k&&v&&v.length<4000)o.ls[k]=v}}catch(e){}"
     "return JSON.stringify(o)})()";

    __weak typeof(self) weakSelf = self;
    [self.web evaluateJavaScript:js completionHandler:^(id result, NSError *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || self.finished) return;
        if (![result isKindOfClass:NSString.class]) return;
        NSData *d = [(NSString *)result dataUsingEncoding:NSUTF8StringEncoding];
        id obj = [NSJSONSerialization JSONObjectWithData:d options:0 error:NULL];
        if (![obj isKindOfClass:NSDictionary.class]) return;

        NSMutableDictionary *storage = [NSMutableDictionary dictionary];
        NSDictionary *ls = obj[@"ls"];
        if ([ls isKindOfClass:NSDictionary.class]) {
            for (NSString *k in ls) {
                if ([ls[k] isKindOfClass:NSString.class]) storage[k] = ls[k];
            }
        }
        NSString *auth = obj[@"auth"];
        if ([auth isKindOfClass:NSString.class] && auth.length > 8) storage[@"__lh_auth"] = auth;
        NSString *docCookie = obj[@"cookie"];
        if ([docCookie isKindOfClass:NSString.class] && docCookie.length) storage[@"__lh_cookie"] = docCookie;

        if ([LHPanKit authTokenFromCookies:@[] storage:storage].length == 0) return;   // 还没发 API，继续等

        WKHTTPCookieStore *store = WKWebsiteDataStore.defaultDataStore.httpCookieStore;
        [store getAllCookies:^(NSArray<NSHTTPCookie *> *cookies) {
            dispatch_async(dispatch_get_main_queue(), ^{
                LHPanCredential *cred = [LHPanKit mergeCredentialForProvider:self.providerId
                                                                     cookies:cookies
                                                                     storage:storage];
                [self finish:cred];
            });
        }];
    }];
}

- (void)finish:(LHPanCredential *)cred {
    if (self.finished) return;
    self.finished = YES;
    [self.timer invalidate];
    self.timer = nil;
    [self.web stopLoading];
    self.web.navigationDelegate = nil;
    [self.web removeFromSuperview];
    self.web = nil;
    self.host.hidden = YES;
    self.host = nil;

    void (^done)(LHPanCredential *) = self.completion;
    self.completion = nil;
    if (LHPanActiveHealer == self) LHPanActiveHealer = nil;
    if (done) done(cred);
}

@end
