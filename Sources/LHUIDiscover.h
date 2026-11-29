//
//  LHUIDiscover.h
//  文件下载助手 — 搜索板块
//
//  一块地方放两件事：
//    网盘资源：关键词聚合公开索引，点结果直接进分享目录，挑文件就能下；
//    GitHub：搜仓库、看 README、下载 Release 资产与源码 ZIP。
//

#import <UIKit/UIKit.h>
#import "LHSearchKit.h"

NS_ASSUME_NONNULL_BEGIN

@interface LHSearchViewController : UIViewController

/// githubMode=YES 时直接进入「GitHub 项目」分段
- (instancetype)initWithGithubMode:(BOOL)githubMode;

@end

@interface LHGithubRepoController : UIViewController

- (instancetype)initWithRepo:(LHGithubRepo *)repo;

@end

NS_ASSUME_NONNULL_END
