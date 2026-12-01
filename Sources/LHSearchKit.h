//
//  LHSearchKit.h
//  文件下载助手 — 网盘资源聚合搜索 / GitHub 开源项目搜索
//
//  网盘侧不依赖任何需要密钥的私有服务：直接读公开索引站（yunso 聚合 Bing/Google，
//  quarkres 聚合夸克资源）返回的结构化结果，合并去重后按平台归类。参考实现：
//    fish2018/pansou 的 plugin/yunso、plugin/quarkres（请求参数与解析规则）
//  GitHub 侧走官方 REST API，未登录 10 次/分钟；填了 PAT 后可到 30 次/分钟。
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

#pragma mark - 网盘搜索结果

@interface LHSearchLink : NSObject

@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *url;          // 分享链接（不带提取码）
@property (nonatomic, copy) NSString *password;     // 提取码，可能为空
@property (nonatomic, copy) NSString *platform;     // baidu / aliyun / quark / ...
@property (nonatomic, copy) NSString *platformName; // 百度网盘 / 夸克网盘 ...
@property (nonatomic, copy) NSString *detail;       // 时间 / 文件数 / 简介
@property (nonatomic, copy) NSString *source;       // 索引来源，如「综合索引」
@property (nonatomic, assign) long long size;

/// 拼上提取码的完整分享链接，用于打开目录或复制
- (NSString *)shareURLWithPassword;
/// 平台识别 + 归一化，供去重使用
- (NSString *)dedupeKey;

@end

#pragma mark - 网盘搜索

@interface LHSearchKit : NSObject

/// 并发搜索全部公开索引源，合并去重后按「夸克 / 阿里 / 百度 / 迅雷 ...」排序返回
+ (void)searchPan:(NSString *)keyword
       completion:(void (^)(NSArray<LHSearchLink *> *_Nullable items, NSString *_Nullable error))completion;

/// 由分享链接判断平台 id（无法识别返回 other）
+ (NSString *)platformForURL:(NSString *)url;
/// 平台 id 的中文名
+ (NSString *)platformNameForId:(NSString *)platformId;
/// 筛选条：@[@[id, name], ...]，第一项是 all
+ (NSArray<NSArray<NSString *> *> *)platformFilters;

@end

#pragma mark - GitHub

@interface LHGithubRepo : NSObject

@property (nonatomic, copy) NSString *fullName;     // owner/repo
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *owner;
@property (nonatomic, copy) NSString *summary;
@property (nonatomic, copy) NSString *language;
@property (nonatomic, copy) NSString *updatedText;
@property (nonatomic, copy) NSString *htmlURL;
@property (nonatomic, copy) NSString *defaultBranch;
@property (nonatomic, copy) NSString *license;
@property (nonatomic, copy) NSString *avatar;
@property (nonatomic, assign) NSInteger stars;
@property (nonatomic, assign) NSInteger forks;
@property (nonatomic, assign) NSInteger issues;
@property (nonatomic, assign) BOOL archived;
@property (nonatomic, strong) NSArray<NSString *> *topics;

/// 源码 ZIP 地址（按默认分支）
- (NSString *)archiveURL;

@end

@interface LHGithubAsset : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *url;
@property (nonatomic, assign) long long size;
@property (nonatomic, assign) NSInteger downloads;
@end

@interface LHGithubRelease : NSObject
@property (nonatomic, copy) NSString *tag;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *publishedText;
@property (nonatomic, assign) BOOL prerelease;
@property (nonatomic, strong) NSArray<LHGithubAsset *> *assets;
@end

@interface LHSearchKit (Github)

/// 本机保存的 Personal Access Token（可空）
+ (nullable NSString *)githubToken;
+ (void)setGithubToken:(nullable NSString *)token;
/// 是否已配置令牌（用于设置页展示）
+ (BOOL)hasGithubToken;

/// 校验令牌并读取账号信息；token 传 nil 表示校验当前保存的令牌
+ (void)fetchGithubUserWithToken:(nullable NSString *)token
                      completion:(void (^)(NSString *_Nullable login,
                                           NSString *_Nullable name,
                                           NSString *_Nullable avatar,
                                           NSString *_Nullable error))completion;

/// sort：best / stars / updated
+ (void)searchGithub:(NSString *)keyword
                sort:(NSString *)sort
          completion:(void (^)(NSArray<LHGithubRepo *> *_Nullable repos, NSString *_Nullable error))completion;

/// 最近 days 天创建、按 star 排序的热门项目；days 传 7 或 30，其它值按 7 处理
+ (void)trendingGithubSinceDays:(NSInteger)days
                     completion:(void (^)(NSArray<LHGithubRepo *> *_Nullable repos, NSString *_Nullable error))completion;

/// 仓库详情 + 最近 6 个 Release + README 纯文本
+ (void)githubDetail:(NSString *)fullName
          completion:(void (^)(LHGithubRepo *_Nullable repo,
                               NSArray<LHGithubRelease *> *_Nullable releases,
                               NSString *_Nullable readme,
                               NSString *_Nullable error))completion;

/// 读取仓库里的一个文本文件（多语言 README、文档页等），path 形如 docs/readme/README_zh.md
+ (void)fetchGithubText:(NSString *)fullName
                   path:(NSString *)path
                    ref:(nullable NSString *)ref
             completion:(void (^)(NSString *_Nullable text, NSString *_Nullable error))completion;

@end

NS_ASSUME_NONNULL_END
