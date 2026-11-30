//
//  LHGithubPro.h
//  GitHub 社区浏览增强：搜索分页、文件树、分支、Star、建仓、用户主页
//
//  参照的开源实现：
//    - ExistOrLive/GithubClient（ZLGithubClient）：搜索仓库/开发者、我的仓库、star/watch 的接口组合
//    - buptwsg/SwiftyGitClient：分页严格按 Link 响应头取 rel="next"，不自己拼 page
//    - khoren93/SwiftHub：按语言筛选、文件查看器的交互取舍
//
//  与 LHSearchKit (Github) 共用 LHGithubRepo / LHGithubRelease 模型与令牌存储。
//

#import <Foundation/Foundation.h>
#import "LHSearchKit.h"

NS_ASSUME_NONNULL_BEGIN

#pragma mark - 模型

/// 用户 / 组织
@interface LHGithubUser : NSObject
@property (nonatomic, copy) NSString *login;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *avatar;
@property (nonatomic, copy) NSString *bio;
@property (nonatomic, copy) NSString *htmlURL;
@property (nonatomic, copy) NSString *company;
@property (nonatomic, copy) NSString *location;
@property (nonatomic, assign) NSInteger followers;
@property (nonatomic, assign) NSInteger following;
@property (nonatomic, assign) NSInteger publicRepos;
@property (nonatomic, assign) BOOL isOrg;
@end

/// 仓库里的一个条目（文件或目录）
@interface LHGithubEntry : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *path;
@property (nonatomic, copy) NSString *type;       // file / dir / symlink / submodule
@property (nonatomic, copy) NSString *htmlURL;
@property (nonatomic, assign) long long size;
- (BOOL)isDir;
/// 按扩展名给一个 SF Symbol
- (NSString *)symbolName;
/// 能否当文本预览
- (BOOL)isText;
/// 能否当图片预览
- (BOOL)isImage;
@end

/// 代码搜索结果
@interface LHGithubCodeHit : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *path;
@property (nonatomic, copy) NSString *repoFullName;
@property (nonatomic, copy) NSString *htmlURL;
@end

@interface LHGithubBranch : NSObject
@property (nonatomic, copy) NSString *name;
@end

#pragma mark - 接口

/// 复用 LHSearchKit(Github) 里已有的字典转换（实现在 LHSearchKit.m）
@interface LHSearchKit (GithubInternal)
+ (nullable LHGithubRepo *)repoFromDictionary:(NSDictionary *)d;
@end

@interface LHSearchKit (GithubPro)

/// 仓库搜索。sort：best / stars / updated；page 从 1 开始
+ (void)ghSearchRepos:(NSString *)keyword
                 sort:(NSString *)sort
                 page:(NSInteger)page
           completion:(void (^)(NSArray<LHGithubRepo *> *_Nullable repos,
                                BOOL hasMore,
                                NSString *_Nullable error))completion;

/// 用户搜索
+ (void)ghSearchUsers:(NSString *)keyword
                 page:(NSInteger)page
           completion:(void (^)(NSArray<LHGithubUser *> *_Nullable users,
                                BOOL hasMore,
                                NSString *_Nullable error))completion;

/// 代码搜索（GitHub 要求登录，未登录会直接报错）
+ (void)ghSearchCode:(NSString *)keyword
                page:(NSInteger)page
          completion:(void (^)(NSArray<LHGithubCodeHit *> *_Nullable hits,
                               BOOL hasMore,
                               NSString *_Nullable error))completion;

/// 仓库文件列表；path 为空表示根目录，ref 为空表示默认分支
+ (void)ghContents:(NSString *)fullName
              path:(NSString *)path
               ref:(nullable NSString *)ref
        completion:(void (^)(NSArray<LHGithubEntry *> *_Nullable entries,
                             NSString *_Nullable error))completion;

/// 分支列表
+ (void)ghBranches:(NSString *)fullName
        completion:(void (^)(NSArray<LHGithubBranch *> *_Nullable branches,
                             NSString *_Nullable error))completion;

/// 是否已 Star
+ (void)ghIsStarred:(NSString *)fullName
         completion:(void (^)(BOOL starred, NSString *_Nullable error))completion;

/// Star / 取消 Star
+ (void)ghSetStarred:(BOOL)starred
            fullName:(NSString *)fullName
          completion:(void (^)(NSString *_Nullable error))completion;

/// 新建仓库
+ (void)ghCreateRepo:(NSString *)name
         description:(nullable NSString *)desc
             private:(BOOL)isPrivate
         autoReadme:(BOOL)autoReadme
          completion:(void (^)(LHGithubRepo *_Nullable repo, NSString *_Nullable error))completion;

/// 登录用户自己的仓库
+ (void)ghMyRepos:(NSInteger)page
       completion:(void (^)(NSArray<LHGithubRepo *> *_Nullable repos,
                            BOOL hasMore,
                            NSString *_Nullable error))completion;

/// 登录用户 Star 过的仓库
+ (void)ghStarredRepos:(NSInteger)page
            completion:(void (^)(NSArray<LHGithubRepo *> *_Nullable repos,
                                 BOOL hasMore,
                                 NSString *_Nullable error))completion;

/// 用户主页
+ (void)ghUserProfile:(NSString *)login
           completion:(void (^)(LHGithubUser *_Nullable user, NSString *_Nullable error))completion;

/// 某个用户的仓库
+ (void)ghUserRepos:(NSString *)login
               page:(NSInteger)page
         completion:(void (^)(NSArray<LHGithubRepo *> *_Nullable repos,
                              BOOL hasMore,
                              NSString *_Nullable error))completion;

/// 本周热门：按最近推送 + 星标数筛，等价于网页 Trending 的近似口径
+ (void)ghTrending:(void (^)(NSArray<LHGithubRepo *> *_Nullable repos,
                             NSString *_Nullable error))completion;

/// 读取纯文本文件（raw 地址）
+ (void)ghTextAtRawURL:(NSString *)rawURL
            completion:(void (^)(NSString *_Nullable text, NSString *_Nullable error))completion;

/// 剩余额度（用于页头展示）
+ (void)ghRateLimit:(void (^)(NSInteger limit, NSInteger remaining, NSString *_Nullable error))completion;

/// raw 文件地址（按分支与路径拼）
+ (NSString *)ghRawURLForRepo:(NSString *)fullName path:(NSString *)path ref:(nullable NSString *)ref;

@end

NS_ASSUME_NONNULL_END
