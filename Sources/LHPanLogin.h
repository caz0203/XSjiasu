//
//  LHPanLogin.h
//  文件下载助手 — 网盘账号网页登录
//
//  不再要求用户去浏览器里翻开发者工具复制 Cookie：
//  直接内嵌官方登录页，扫码 / 短信 / 账号密码都行，登录完成自动收下凭据。
//

#import <UIKit/UIKit.h>
#import "LHPanKit.h"

NS_ASSUME_NONNULL_BEGIN

@interface LHPanLoginController : UIViewController

/// providerId 见 LHPanKit.loginProfiles：7 个可解析平台 + 9 个登录型平台 + GitHub
- (instancetype)initWithProvider:(NSString *)providerId;

/// 登录并保存成功后回调（在主线程）
@property (nonatomic, copy, nullable) void (^onFinished)(BOOL ok, NSString *_Nullable nickname);

/// 从任意页面拉起登录（全屏）。ok=YES 表示已保存凭据。
+ (void)presentForProvider:(NSString *)providerId
                      from:(UIViewController *)vc
                completion:(nullable void (^)(BOOL ok, NSString *_Nullable nickname))completion;

@end

NS_ASSUME_NONNULL_END
