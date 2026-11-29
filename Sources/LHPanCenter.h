//
//  LHPanCenter.h
//  文件下载助手 — 网盘板块
//
//  把原来散在设置页里的七个平台账号收进一个独立板块：上面是账号网格，
//  下面是「收藏 / 订阅」的分享文件夹。收藏只是存一个入口，订阅会记下
//  上次看到的文件清单，下次检查时把新增的文件数标在行尾。
//
//  交互参考：
//    OpenList / AList 的存储卡片（品牌色徽标 + 状态点 + 一行副标题）
//    Nextcloud iOS 的账号列表（已登录绿点、点击进账号详情）
//    NetNewsWire / FreshRSS 的订阅列表（未读角标、下拉检查更新）
//

#import <UIKit/UIKit.h>
#import "LHPanKit.h"

NS_ASSUME_NONNULL_BEGIN

/// 收藏 / 订阅发生变化（网盘页与目录页共用）
extern NSString *const LHPanBookmarksDidChangeNotification;

#pragma mark - 收藏项

@interface LHPanBookmark : NSObject

@property (nonatomic, copy) NSString *bookmarkId;
@property (nonatomic, copy) NSString *providerId;   // aliyun / baidu / quark ...
@property (nonatomic, copy) NSString *platform;     // 阿里云盘 / 夸克网盘 ...
@property (nonatomic, copy) NSString *icon;         // SF Symbol
@property (nonatomic, assign) NSInteger tint;       // 品牌色
@property (nonatomic, copy) NSString *sourceURL;    // 原始分享链接（含提取码）
@property (nonatomic, copy) NSString *shareTitle;   // 分享本身的标题
@property (nonatomic, copy) NSString *title;        // 文件夹名（根目录用分享标题）
@property (nonatomic, copy) NSString *folderId;     // 目录 ID
@property (nonatomic, copy) NSString *path;         // 相对分享根的路径，根为 @""
@property (nonatomic, assign) BOOL subscribed;      // YES=订阅更新，NO=仅收藏
@property (nonatomic, assign) NSInteger newCount;   // 未查看的新增文件数
@property (nonatomic, assign) NSTimeInterval createdAt;
@property (nonatomic, assign) NSTimeInterval lastCheck;
@property (nonatomic, copy) NSArray<NSString *> *snapshot;   // 上次看到的文件 ID

- (NSDictionary *)dictionary;
+ (instancetype)bookmarkWithDictionary:(NSDictionary *)dict;

/// 「分享名 · /子目录」这种一行副标题
- (NSString *)subtitleText;

@end

#pragma mark - 收藏仓库

@interface LHPanBookmarks : NSObject

+ (instancetype)shared;

@property (nonatomic, readonly) NSArray<LHPanBookmark *> *items;
@property (nonatomic, readonly) NSArray<LHPanBookmark *> *favorites;
@property (nonatomic, readonly) NSArray<LHPanBookmark *> *subscriptions;

/// 同一分享的同一层目录只留一条
- (nullable LHPanBookmark *)bookmarkForProvider:(NSString *)providerId
                                      sourceURL:(NSString *)sourceURL
                                       folderId:(NSString *)folderId;

/// 收藏或订阅；已存在时只把 subscribed 置为 YES
- (LHPanBookmark *)addWithSession:(LHPanSession *)session
                         folderId:(NSString *)folderId
                             path:(NSString *)path
                            title:(NSString *)title
                       subscribed:(BOOL)subscribed;

- (void)removeBookmark:(LHPanBookmark *)bookmark;
- (void)setSubscribed:(BOOL)subscribed forBookmark:(LHPanBookmark *)bookmark;
/// 订阅时如果当前目录已经读出来了，直接记成基线，下次检查就能算出新增
- (void)captureSnapshot:(NSArray<LHPanEntry *> *)entries forBookmark:(LHPanBookmark *)bookmark;
/// 进入过就把红点清掉
- (void)markRead:(LHPanBookmark *)bookmark;

/// 备份 / 恢复：导出全部收藏的原始字典，或用备份替换本机收藏
- (NSArray<NSDictionary *> *)dictionaries;
- (void)replaceWithDictionaries:(NSArray<NSDictionary *> *)list;

/// 串行检查全部订阅：重新建会话、列目录、和上次快照对比
/// progress 参数：已完成 / 总数 / 本次新增文件数
- (void)refreshSubscriptionsWithProgress:(nullable void (^)(NSInteger done, NSInteger total, NSInteger added))progress
                              completion:(void (^)(NSString *summary))completion;

@end

#pragma mark - 网盘板块页

@interface LHPanCenterViewController : UIViewController
@end

NS_ASSUME_NONNULL_END
