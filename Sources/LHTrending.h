//
//  LHTrending.h
//  资源页的热门发现：网盘热门推荐 / GitHub 近期热门
//
//  没输入关键词时，资源页显示两列卡片墙：
//    · 网盘：取一组热门关键词，各搜一条最靠前的分享，做成可点开的卡片；
//            索引取不到时退化成「热门搜索」词卡，点一下直接搜。
//    · GitHub：最近 7 天 / 30 天新建、按 star 排序的仓库，点了进仓库详情。
//

#import <UIKit/UIKit.h>
#import "LHSearchKit.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, LHTrendingKind) {
    LHTrendingKindPan = 0,      // 一条网盘分享，payload 是 LHSearchLink
    LHTrendingKindGithub = 1,   // 一个仓库，payload 是 LHGithubRepo
    LHTrendingKindKeyword = 2,  // 一个搜索词，payload 是 NSString
};

@interface LHTrendingItem : NSObject
@property (nonatomic, assign) LHTrendingKind kind;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *subtitle;
@property (nonatomic, copy) NSString *badge;
@property (nonatomic, copy) NSString *mark;
@property (nonatomic, strong, nullable) id payload;
@end

@interface LHTrendingView : UIScrollView

/// 网盘模式还是 GitHub 模式，切换后要调 reload
@property (nonatomic, assign) BOOL githubMode;
/// GitHub 的时间窗口：7 或 30 天
@property (nonatomic, assign) NSInteger days;
/// 点卡片
@property (nonatomic, copy, nullable) void (^onSelect)(LHTrendingItem *item);

/// 当前展示的卡片数
@property (nonatomic, readonly) NSUInteger itemCount;

- (void)reload;
/// 还没内容且不在加载中时才请求
- (void)reloadIfNeeded;

@end

NS_ASSUME_NONNULL_END
