//
//  LHGlassTabBar.h
//  底部悬浮胶囊页签
//
//  参考文析助手（AsterLink）的底部导航：整条胶囊浮在内容上方，
//  选中底板是一枚会在页签间滑动的浅色药丸，未选中只有灰色图标与文字。
//  详情页 push 进来时整条淡出，把屏幕让给内容。
//
//  这一层是自绘容器，不继承 UITabBarController：iOS 26 起系统浮动标签栏
//  即使 tabBar.hidden = YES 仍会自己画一遍标题，和自绘胶囊叠成两排字。
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface LHGlassTabBarController : UIViewController

/// 四个根页面，元素为 UINavigationController
@property (nonatomic, copy) NSArray<UIViewController *> *viewControllers;

/// 当前页签
@property (nonatomic, assign) NSInteger selectedIndex;

/// 主题重建时恢复所在页签
@property (nonatomic, assign) NSInteger restoreIndex;

/// 每一页的图标：@[@{@"title":..., @"icon":..., @"selected":...}]
/// 放在设置 viewControllers 之前或之后都可以
- (void)configureItems:(NSArray<NSDictionary *> *)items;

@end

NS_ASSUME_NONNULL_END
