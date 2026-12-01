//
//  LHReadme.h
//  GitHub README 渲染：Markdown / 内嵌 HTML → GitHub 风格网页（WKWebView）
//
//  网页端 README 大量使用 <div align="center">、<img> 徽章、表格、<details>，
//  纯文本富文本渲染无法还原，这里直接生成 HTML 交给 WebKit，排版按 GitHub
//  markdown-body 的规则重写，深色/浅色各一套。
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface LHReadmeView : UIView

/// 内容高度变化时回调，外部据此更新高度约束
@property (nonatomic, copy, nullable) void (^onHeightChange)(CGFloat height);

/// 点击链接的回调；不设置时用系统浏览器打开。http(s) 链接默认在卡片内浏览，不会走到这里
@property (nonatomic, copy, nullable) void (^onOpenLink)(NSURL *url);

/// 进入 / 退出卡片内浏览。进入时外部应把高度收成一个固定值，退出时恢复内容高度
@property (nonatomic, copy, nullable) void (^onBrowseModeChange)(BOOL entering);

/// 是否正在卡片内浏览网页
@property (nonatomic, assign, readonly, getter=isBrowsing) BOOL browsing;

/// 退出卡片内浏览，回到 README
- (void)closeBrowse;

/// 渲染 markdown。fullName 形如 owner/repo，ref 是分支名，用来把相对图片和链接补成绝对地址
- (void)loadMarkdown:(NSString *)markdown fullName:(NSString *)fullName ref:(nullable NSString *)ref;

/// 直接加载一段已经带样式的 HTML
- (void)loadHTML:(NSString *)html;

/// 供预览/测试：把 Markdown 转成完整 HTML
+ (NSString *)htmlFromMarkdown:(NSString *)markdown
                      fullName:(nullable NSString *)fullName
                           ref:(nullable NSString *)ref
                        isDark:(BOOL)isDark;

/// basePath 是当前文件所在目录，用来把子目录 README 里的相对图片 / 链接补对
+ (NSString *)htmlFromMarkdown:(NSString *)markdown
                      fullName:(nullable NSString *)fullName
                           ref:(nullable NSString *)ref
                      basePath:(nullable NSString *)basePath
                        isDark:(BOOL)isDark;

@end

NS_ASSUME_NONNULL_END
