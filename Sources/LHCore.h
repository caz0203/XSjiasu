//
//  LHCore.h
//  文件下载助手 — 链接解析 / 预览 / 多线程极速下载
//

#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, LHLinkKind) {
    LHLinkKindUnknown   = 0,
    LHLinkKindDirect    = 1,   // 直链：mp4 / m3u8 / zip / dmg ...
    LHLinkKindWeb       = 2,   // 普通网页（可嗅探）
    LHLinkKindShortVideo= 3,   // 短视频平台
    LHLinkKindCloud     = 4,   // 网盘分享
    LHLinkKindGitHub    = 5,   // GitHub 仓库 / Release / 文件
    LHLinkKindMagnet    = 6,   // 磁力链接
    LHLinkKindTorrent   = 7,   // .torrent 文件
};

#pragma mark - 解析结果

@interface LHMediaVariant : NSObject
@property (nonatomic, copy) NSString *url;
@property (nonatomic, copy) NSString *label;      // 1080P / 原画 / 备用线路
@property (nonatomic, copy) NSString *kind;       // hls / mp4 / file
@property (nonatomic, assign) long long bandwidth;
@property (nonatomic, assign) long long size;
@end

@interface LHResolvedItem : NSObject
@property (nonatomic, copy) NSString *sourceURL;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *platform;
@property (nonatomic, copy) NSString *note;
@property (nonatomic, copy) NSString *coverURL;
@property (nonatomic, assign) LHLinkKind kind;
@property (nonatomic, assign) long long size;
@property (nonatomic, copy) NSString *mimeType;
@property (nonatomic, strong) NSArray<LHMediaVariant *> *variants;
/// 附加条目（GitHub 资源 / 网盘文件列表），字典键：name、url、detail
@property (nonatomic, strong) NSArray<NSDictionary *> *extras;
/// 网盘目录会话：有值时 extras 是可逐层浏览的目录（每项带 LHPanEntry）
@property (nonatomic, strong, nullable) id panSession;
/// 下载时附带的请求头（Referer / Cookie / UA）
@property (nonatomic, strong) NSDictionary<NSString *, NSString *> *headers;
+ (instancetype)itemWithKind:(LHLinkKind)kind URL:(NSString *)url;
- (NSString *)kindName;
@end

#pragma mark - 工具

@interface LHTools : NSObject
+ (NSString *)humanSize:(long long)bytes;
+ (NSString *)humanSpeed:(double)bytesPerSec;
+ (NSString *)humanETA:(NSTimeInterval)seconds;
+ (NSString *)sanitizeFileName:(NSString *)name;
+ (NSString *)fileNameFromURL:(NSString *)url;
+ (nullable NSString *)firstMatch:(NSString *)pattern in:(NSString *)text group:(NSInteger)group;
+ (NSArray<NSString *> *)allMatches:(NSString *)pattern in:(NSString *)text group:(NSInteger)group;
+ (nullable NSString *)firstMatch:(NSString *)pattern in:(NSString *)text group:(NSInteger)group options:(NSRegularExpressionOptions)options;
+ (NSString *)unescapeHTML:(NSString *)text;
+ (NSString *)normalizedJSONText:(NSString *)text;   // 把 \/ \u002F 等还原，便于正则
+ (BOOL)looksLikeMediaURL:(NSString *)url;
+ (NSString *)mediaKindOfURL:(NSString *)url;
+ (NSString *)encodeURIComponent:(NSString *)text;
+ (NSString *)queryValue:(NSString *)key inURL:(NSString *)url;
/// 分享链接里的 ID 片段统一提取（prefixes 形如 @[@"/s/", @"/share/"]）。
/// 各网盘 ID 字符集并不一致：迅雷是 `VP7turIC-WaOtGYO1RDkSk3gA1` 这种带 `-` 的，
/// 百度/123/夸克会混入 `_` 或 `-`。按平台各写一套 [A-Za-z0-9]+ 会把 ID 截断，
/// 服务端只会回「share_id invalid / 分享不存在」，很难看出是本地正则的问题。
+ (NSString *)shareTokenInURL:(NSString *)url after:(NSArray<NSString *> *)prefixes;
+ (NSString *)md5:(NSString *)text;
+ (void)toast:(NSString *)message;
+ (void)haptic;
+ (NSString *)nowString;
+ (UIViewController *)topViewController;
+ (void)openURL:(NSString *)url;
@end

#pragma mark - 主题

typedef NS_ENUM(NSInteger, LHAppearance) {
    LHAppearanceSystem = 0,   // 跟随系统
    LHAppearanceLight  = 1,   // 浅色
    LHAppearanceDark   = 2    // 深色
};

/// 外观切换后广播；根控制器监听并重建界面（图标按新主题重新着色）
extern NSString *const LHAppearanceDidChangeNotification;

@interface LHTheme : NSObject

/// 外观偏好（持久化）
+ (LHAppearance)appearance;
+ (void)setAppearance:(LHAppearance)appearance;
/// 启动时绑定主窗口，保证视图创建期间就按最终外观解析颜色
+ (void)bindWindow:(UIWindow *)window;
/// 解析后的界面风格，未指定时读取当前窗口
+ (UIUserInterfaceStyle)interfaceStyle;
+ (BOOL)isDark;
+ (NSString *)appearanceName:(LHAppearance)appearance;
/// 把动态色强制解析成当前模式下的具体色（CGColor / 位图着色必须用）
+ (UIColor *)resolve:(UIColor *)color;

+ (UIColor *)bg;
+ (UIColor *)bgSoft;
+ (UIColor *)card;
+ (UIColor *)cardHi;
+ (UIColor *)fill;          // 输入框、分组填充
+ (UIColor *)line;
+ (UIColor *)text;
+ (UIColor *)textDim;
+ (UIColor *)textFaint;
+ (UIColor *)accent;
+ (UIColor *)accent2;
+ (UIColor *)success;
+ (UIColor *)danger;
+ (UIColor *)warn;
+ (UIColor *)glowA;         // 背景光晕渐变色
+ (UIColor *)glowB;
+ (UIColor *)glassSurface;   // 半透明玻璃卡面
+ (UIColor *)glassTint;      // 卡片上的淡色叠加
+ (UIColor *)hex:(NSInteger)v;
+ (UIColor *)colorForKind:(LHLinkKind)kind;
+ (UIColor *)softColorForKind:(LHLinkKind)kind;   // 低饱和底色

+ (UIFont *)f:(CGFloat)size w:(UIFontWeight)weight;
+ (UILabel *)label:(NSString *)text font:(UIFont *)font color:(UIColor *)color;
+ (UIView *)cardView;
+ (UIView *)glassCell;       // 无阴影的玻璃卡（列表用）
+ (void)cardShadow:(UIView *)view;
+ (void)round:(UIView *)view radius:(CGFloat)radius;
+ (void)glow:(UIView *)view color:(UIColor *)color radius:(CGFloat)radius;
+ (UIImage *)symbol:(NSString *)name size:(CGFloat)size color:(UIColor *)color;
+ (UIButton *)primaryButton:(NSString *)title symbol:(nullable NSString *)symbol;
+ (UIButton *)ghostButton:(NSString *)title symbol:(nullable NSString *)symbol;
+ (void)stylePrimary:(UIButton *)button;
+ (void)styleGhost:(UIButton *)button;
+ (void)press:(UIView *)view;      // 按压缩放反馈
+ (void)release:(UIView *)view;
@end

#pragma mark - 链接识别

@interface LHLinkDetector : NSObject
+ (nullable NSString *)extractURLFromText:(NSString *)text;
+ (LHLinkKind)kindOfURL:(NSString *)url;
+ (NSString *)kindName:(LHLinkKind)kind;
+ (NSString *)symbolForKind:(LHLinkKind)kind;
+ (NSArray<NSString *> *)supportedExamples;
@end

#pragma mark - 设置

@interface LHStore : NSObject
@property (class, readonly) LHStore *shared;
@property (nonatomic, assign) NSInteger segmentCount;      // 基础并发，1...32
@property (nonatomic, assign) BOOL smartBoost;                 // 智能加速：跑满后自动加线程
@property (nonatomic, copy) NSString *userAgentPreset;     // iphone / desktop / custom
@property (nonatomic, copy) NSString *customUserAgent;
@property (nonatomic, copy) NSString *githubToken;
@property (nonatomic, copy) NSString *githubLogin;         // GitHub 登录名，仅用于展示
@property (nonatomic, copy) NSString *downloadSubdir;      // 下载根目录下的子目录，默认「下载」
@property (nonatomic, copy) NSString *aria2Endpoint;
@property (nonatomic, copy) NSString *aria2Secret;
@property (nonatomic, copy) NSString *rulesURL;
@property (nonatomic, assign) BOOL sendReferer;
@property (nonatomic, assign) BOOL wifiOnly;
@property (nonatomic, assign) BOOL clipboardDetect;   // 回到首页时检测剪贴板里的链接
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *history;   // 最近解析
- (NSString *)userAgent;
- (void)addHistory:(LHResolvedItem *)item;
- (void)save;
+ (NSString *)documentsPath;
+ (NSString *)downloadsPath;          // 实际写入目录：根目录 + 子目录，自动创建
+ (NSString *)downloadRootPath;       // 应用沙盒 Documents，或用户选择的系统文件夹
+ (BOOL)usesExternalDownloadFolder;
+ (NSString *)externalDownloadFolderName;
+ (BOOL)setExternalDownloadFolder:(NSURL *)url error:(NSError **)error;
+ (void)resetDownloadFolder;
+ (unsigned long long)freeSpaceAtDownloadsPath;
@end

/// 下载目录被修改（切换系统文件夹、改子目录、恢复默认）
extern NSString *const LHDownloadDirectoryDidChangeNotification;

#pragma mark - HTTP

typedef void (^LHDataBlock)(NSData *_Nullable data, NSHTTPURLResponse *_Nullable resp, NSError *_Nullable error);

@interface LHHTTP : NSObject
+ (NSURLSession *)session;
+ (NSMutableURLRequest *)requestWithURL:(NSString *)url headers:(nullable NSDictionary *)headers;
+ (void)GET:(NSString *)url headers:(nullable NSDictionary *)headers completion:(LHDataBlock)completion;
+ (void)POST:(NSString *)url headers:(nullable NSDictionary *)headers body:(nullable id)json completion:(LHDataBlock)completion;
+ (void)HEAD:(NSString *)url headers:(nullable NSDictionary *)headers completion:(void (^)(long long size, BOOL supportsRange, NSString *_Nullable mime, NSString *_Nullable fileName, NSURL *_Nullable finalURL, NSInteger status))completion;
+ (void)resolveFinalURL:(NSString *)url headers:(nullable NSDictionary *)headers completion:(void (^)(NSString *finalURL, NSString *_Nullable body))completion;
+ (NSDictionary *)browserHeaders;
+ (NSDictionary *)mediaHeadersForURL:(NSString *)url;
@end

#pragma mark - 规则

@interface LHRule : NSObject
@property (nonatomic, copy) NSString *ruleId;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *kind;
@property (nonatomic, copy) NSString *note;
@property (nonatomic, assign) BOOL follow;
@property (nonatomic, strong) NSArray<NSString *> *hosts;
@property (nonatomic, strong) NSDictionary *headers;
@property (nonatomic, strong) NSArray<NSString *> *titlePatterns;
@property (nonatomic, strong) NSArray<NSDictionary *> *mediaPatterns;
- (BOOL)matchesURL:(NSString *)url;
@end

@interface LHRuleEngine : NSObject
@property (class, readonly) LHRuleEngine *shared;
@property (nonatomic, readonly) NSArray<LHRule *> *rules;
@property (nonatomic, readonly) NSInteger version;
- (nullable LHRule *)ruleForURL:(NSString *)url;
- (void)reload;
- (void)updateFromRemote:(nullable NSString *)url completion:(void (^)(BOOL ok, NSString *message))completion;
@end

NS_ASSUME_NONNULL_END
