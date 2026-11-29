//
//  LHUI.h
//  界面
//

#import <UIKit/UIKit.h>
#import <AVKit/AVKit.h>
#import "LHCore.h"
#import "LHDownload.h"
#import "LHServices.h"
#import "LHGlassTabBar.h"

NS_ASSUME_NONNULL_BEGIN

extern NSString *const LHOpenLinkNotification;

@interface LHUIStyle : NSObject
+ (UINavigationController *)wrap:(UIViewController *)vc title:(NSString *)title;
+ (UINavigationController *)wrapLarge:(UIViewController *)vc title:(NSString *)title;
+ (UIView *)backdrop;
+ (UIView *)glassCard;   // 液态玻璃卡：毛玻璃 + 渐变描边 + 阴影
+ (UIView *)appLogo:(CGFloat)size;
/// 统一页头：25pt 粗标题 + 12pt 副标题 + 可选 38×38 右侧按钮；高度 50
+ (UIView *)pageHeader:(NSString *)title subtitle:(nullable NSString *)subtitle accessory:(nullable UIButton *)accessory;
/// 同一页头，右侧可换成任意控件（如分段切换），宽度自定、高度 38
+ (UIView *)pageHeader:(NSString *)title subtitle:(nullable NSString *)subtitle accessoryView:(nullable UIView *)accessory width:(CGFloat)width;
+ (UIButton *)headerButton:(NSString *)symbol;
/// 从任意页面往上找到底部胶囊容器（替代已移除的 tabBarController）
+ (nullable LHGlassTabBarController *)rootTabsFor:(UIViewController *)vc;
+ (UILabel *)sectionTitle:(NSString *)text;
+ (UIView *)emptyState:(NSString *)symbol title:(NSString *)title subtitle:(NSString *)subtitle;
+ (UIButton *)miniButton:(NSString *)title color:(UIColor *)color;
+ (void)input:(UIViewController *)vc title:(NSString *)title message:(nullable NSString *)message text:(NSString *)text placeholder:(NSString *)placeholder completion:(void (^)(NSString *value))completion;
+ (void)confirm:(UIViewController *)vc title:(NSString *)title message:(nullable NSString *)message destructive:(BOOL)destructive completion:(void (^)(void))completion;
@end

@interface LHRootTabBarController : LHGlassTabBarController
@end
@interface LHHomeViewController : UIViewController
- (void)fillLink:(NSString *)link autoResolve:(BOOL)autoResolve;
@end

@interface LHResultViewController : UIViewController
- (instancetype)initWithItem:(LHResolvedItem *)item;
@end

@interface LHDownloadsViewController : UIViewController
@end

@interface LHFilesViewController : UIViewController
@end

/// 传输：下载任务 + 已下载文件，同一页用分段切换
@interface LHTransferViewController : UIViewController
@end

@interface LHSettingsViewController : UIViewController
@end

@interface LHBrowserViewController : UIViewController
- (instancetype)initWithURL:(NSString *)url headers:(nullable NSDictionary *)headers;
@end

@class LHPanSession;
@interface LHPanBrowserController : UIViewController
/// 进入某个分享的目录：folderId 为空时用会话根目录
- (instancetype)initWithSession:(LHPanSession *)session
                       folderId:(nullable NSString *)folderId
                          title:(nullable NSString *)title;
/// path 为相对分享根的路径（根传 nil 或 @""），用于收藏时还原层级
- (instancetype)initWithSession:(LHPanSession *)session
                       folderId:(nullable NSString *)folderId
                          title:(nullable NSString *)title
                           path:(nullable NSString *)path;
@end

@interface LHPlayerViewController : AVPlayerViewController
+ (void)presentURL:(NSString *)url headers:(nullable NSDictionary *)headers from:(UIViewController *)vc title:(nullable NSString *)title;
+ (void)presentFile:(NSString *)path from:(UIViewController *)vc title:(nullable NSString *)title;
@end

NS_ASSUME_NONNULL_END
