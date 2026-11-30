//
//  LHGithubUI.h
//  GitHub 社区浏览界面
//

#import <UIKit/UIKit.h>
#import "LHGithubPro.h"

NS_ASSUME_NONNULL_BEGIN

/// GitHub 首页：搜索（仓库 / 用户 / 代码）+ 热门 + 快捷入口
@interface LHGithubHomeController : UIViewController
@end

typedef NS_ENUM(NSInteger, LHGithubListMode) {
    LHGithubListModeMine = 0,
    LHGithubListModeStarred = 1
};

/// 我的仓库 / 我的 Star
@interface LHGithubRepoListController : UIViewController
- (instancetype)initWithMode:(LHGithubListMode)mode;
@end

/// 仓库文件浏览（逐层进入，可切分支）
@interface LHGithubFileController : UIViewController
- (instancetype)initWithFullName:(NSString *)fullName
                            path:(NSString *)path
                             ref:(nullable NSString *)ref;
@end

/// 用户 / 组织主页
@interface LHGithubUserController : UIViewController
- (instancetype)initWithLogin:(NSString *)login;
@end

/// 新建仓库
@interface LHGithubNewRepoController : UIViewController
@end

/// 纯文本文件预览
@interface LHGithubTextController : UIViewController
- (instancetype)initWithTitle:(NSString *)title text:(nullable NSString *)text rawURL:(nullable NSString *)rawURL;
@end

NS_ASSUME_NONNULL_END
