//
//  LHPanKit.h
//  文件下载助手 — 网盘分享目录浏览 / 单文件直链
//
//  参考 OpenList（原 Alist）的驱动实现：
//    drivers/aliyundrive_share、drivers/123_share、drivers/quark_uc、drivers/baidu_netdisk、
//    drivers/189（天翼）、drivers/139（移动）、以及 UC 的 drive.uc.cn 同源协议
//  统一抽象成「建会话 → 列目录 → 取单文件直链」三步，便于逐层浏览与挑文件下载。
//

#import <Foundation/Foundation.h>
#import "LHCore.h"

NS_ASSUME_NONNULL_BEGIN

#pragma mark - 目录项

@interface LHPanEntry : NSObject
/// 文件/文件夹 ID。阿里云盘为 file_id，123 为 FileId，夸克为 fid，百度为绝对路径
@property (nonatomic, copy) NSString *entryId;
@property (nonatomic, copy) NSString *parentId;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, assign) BOOL folder;
@property (nonatomic, assign) long long size;
@property (nonatomic, copy) NSString *detail;      // 修改时间等展示文案
@property (nonatomic, strong) NSDictionary *raw;   // 原始字段（etag / s3keyFlag / share_fid_token ...）
/// 分享内祖先目录（不含自身）。迅雷转存要带 ancestor_ids，否则子目录里的文件定位不到
@property (nonatomic, copy) NSArray<NSString *> *ancestors;
@end

#pragma mark - 会话

@interface LHPanSession : NSObject
@property (nonatomic, copy) NSString *providerId;  // aliyun / baidu / quark / uc / pan123 / tianyi / caiyun
@property (nonatomic, copy) NSString *platform;    // 阿里云盘 / 百度网盘 / 夸克网盘 / UC 网盘 / 123 云盘 / 天翼云盘 / 移动云盘
@property (nonatomic, copy) NSString *sourceURL;
@property (nonatomic, copy) NSString *title;
/// 根目录 ID：阿里 root / 123 的 0 / 夸克的 0 / 百度的 "/"
@property (nonatomic, copy) NSString *rootId;
@property (nonatomic, strong) NSDictionary<NSString *, NSString *> *headers;  // 公共请求头（含 Cookie）
/// 平台私有字段：shareToken / stoken / shareKey / sharePwd / pwdId ...
@property (nonatomic, strong) NSMutableDictionary *extra;
@end

#pragma mark - 平台适配

@interface LHPanProvider : NSObject

+ (NSString *)providerId;
+ (NSString *)platformName;
/// URL 是否属于该平台
+ (BOOL)matches:(NSString *)url;
/// 分享链接是否带密码（夸克 / 百度 / 123）
+ (nullable NSString *)passcodeFromURL:(NSString *)url;

/// 建立会话：校验分享有效性、拿 token、确定根目录
- (void)openShare:(NSString *)url completion:(void (^)(LHPanSession *_Nullable session, NSString *_Nullable error))completion;

/// 列某一层目录
- (void)listFolder:(NSString *)folderId
           session:(LHPanSession *)session
        completion:(void (^)(NSArray<LHPanEntry *> *_Nullable entries, NSString *_Nullable error))completion;

/// 取单文件下载地址
- (void)resolveDownload:(LHPanEntry *)entry
                session:(LHPanSession *)session
             completion:(void (^)(NSString *_Nullable url, NSDictionary *_Nullable headers, NSString *_Nullable error))completion;

/// 同上，但登录态临近失效时先静默续期一次。
/// 「只登录一次就一直可用」靠的就是这里：不用用户重新扫码，也不打断下载。
- (void)resolveDownloadFresh:(LHPanEntry *)entry
                     session:(LHPanSession *)session
                  completion:(void (^)(NSString *_Nullable url, NSDictionary *_Nullable headers, NSString *_Nullable error))completion;

/// 没有登录态时给出的引导文案（nil 表示可直接匿名下载）
- (nullable NSString *)loginHintForError:(NSString *)error;

/// 重读本机凭据，刷新会话的鉴权头。用户中途登录后再点下载时调用。
- (void)refreshSessionAuth:(LHPanSession *)session;

@end

#pragma mark - 注册表

@interface LHPanKit : NSObject

+ (nullable LHPanProvider *)providerForURL:(NSString *)url;
+ (BOOL)isPanURL:(NSString *)url;
/// 已支持的平台名，用于首页提示与关于页
+ (NSArray<NSString *> *)supportedPlatforms;
/// 各平台需要的 Cookie 键（旧版手填入口用），key=providerId，value=@{name, hint}
+ (NSDictionary<NSString *, NSDictionary *> *)cookieFields;
/// 当前生效的 Cookie header：网页登录抓下来的优先，其次旧版手填
+ (nullable NSString *)cookieForProvider:(NSString *)providerId;

#pragma mark 登录态长期有效

/// 只丢掉失效的 Bearer，保留 Cookie（迅雷 token 过期但分享仍可匿名读）
+ (void)dropTokenForProvider:(NSString *)providerId;

/// 登录态是否已过期（JWT 的 exp 已过，且 Cookie 里也没有可用的备用令牌）
+ (BOOL)tokenExpiredForProvider:(NSString *)providerId;

/// 错误文案是否属于「登录失效」。用于续期后自动重试一次。
+ (BOOL)isAuthFailureText:(NSString *)text;

/// 登录态是否在 12 小时内到期。用来提前续期，避免用户正好在过期那一刻失败。
+ (BOOL)credentialExpiringSoonForProvider:(NSString *)providerId;

/// 静默续期：回网盘首页让网页自己的刷新逻辑换一张新票，再把新票存回本地。
/// 不弹登录页、不需要用户操作；拿不到新票时回调 NO，调用方按原流程继续即可。
+ (void)renewCredentialForProvider:(NSString *)providerId
                        completion:(nullable void (^)(BOOL ok))completion;

@end

#pragma mark - 登录凭据

/// 凭据：网页登录后从 WKWebView 抓下来，存在本机 Keychain（失败回退 NSUserDefaults）
@interface LHPanCredential : NSObject
@property (nonatomic, copy) NSString *providerId;
@property (nonatomic, copy) NSString *cookie;      // name=value; name2=value2
@property (nonatomic, copy) NSString *token;       // 阿里 / 123 的 localStorage token
@property (nonatomic, copy) NSString *refreshToken;  // 迅雷 OAuth 长期凭据，用来自动续期
@property (nonatomic, copy) NSString *nickname;
@property (nonatomic, copy) NSString *avatar;
@property (nonatomic, copy) NSString *uid;
@property (nonatomic, assign) NSTimeInterval savedAt;
- (BOOL)isValid;
@end

@interface LHPanKit (Login)

/// 可登录的平台：id / name / icon / tint / loginURL / homeURL / hosts / cookieNames / storageKeys
+ (NSArray<NSDictionary *> *)loginProfiles;
+ (nullable NSDictionary *)loginProfileForProvider:(NSString *)providerId;

+ (nullable LHPanCredential *)credentialForProvider:(NSString *)providerId;
+ (void)saveCredential:(LHPanCredential *)cred forProvider:(NSString *)providerId;
+ (void)clearCredentialForProvider:(NSString *)providerId;
+ (BOOL)isLoggedIn:(NSString *)providerId;
/// 只清网页会话，保留本机凭据（重新登录换账号）
+ (void)purgeWebSessionForProvider:(NSString *)providerId completion:(nullable void (^)(void))completion;
/// 昵称优先，没有就返回「已登录」
+ (NSString *)displayNameForProvider:(NSString *)providerId;
/// 设置页副标题：未登录 · 点此登录 / 已登录 · 昵称
+ (NSString *)statusTextForProvider:(NSString *)providerId;

/// 判断一组 cookie + localStorage 是否算登录成功
+ (BOOL)cookies:(NSArray<NSHTTPCookie *> *)cookies
       storage:(NSDictionary<NSString *, NSString *> *)storage
   matchProfile:(NSDictionary *)profile;

/// 从 cookie 列表拼 Cookie header（按 hosts 过滤，去掉埋点）
+ (NSString *)cookieHeaderFromCookies:(NSArray<NSHTTPCookie *> *)cookies hosts:(NSArray<NSString *> *)hosts;

/// 从 localStorage 里尽力抽昵称 / uid / 头像
+ (void)enrichCredential:(LHPanCredential *)cred
            fromStorage:(NSDictionary<NSString *, NSString *> *)storage;

/// 运行时凭据自愈：从共享 WKWebView 数据仓重新抓一次登录态，不弹登录页。
/// 用在「账号明明登着，但下载时发现本地凭据缺 Authorization」的场景：
/// 先读 httpCookieStore，再（必要时）静默打开一次网盘首页，从页面请求头里抄回 token。
/// 回调在主线程；拿不到可用的新凭据时返回 nil。
+ (void)healCredentialFromWebForProvider:(NSString *)providerId
                              completion:(nullable void (^)(LHPanCredential *_Nullable cred))completion;

/// force=YES 时忽略本机已有的 token，强制回页面重抓（接口返回 401 后用）
+ (void)healCredentialFromWebForProvider:(NSString *)providerId
                                   force:(BOOL)force
                              completion:(nullable void (^)(LHPanCredential *_Nullable cred))completion;

/// 从一组 cookie / localStorage 里提取 Bearer 令牌（authorization / pan_auth / JWT 形状的值）
+ (nullable NSString *)authTokenFromCookies:(NSArray<NSHTTPCookie *> *)cookies
                                    storage:(NSDictionary<NSString *, NSString *> *)storage;

@end

NS_ASSUME_NONNULL_END
