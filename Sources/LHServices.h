//
//  LHServices.h
//  GitHub / 阿里云盘 / aria2 远程引擎 / 统一解析入口
//

#import <Foundation/Foundation.h>
#import "LHCore.h"

NS_ASSUME_NONNULL_BEGIN

typedef void (^LHResolveBlock)(LHResolvedItem *_Nullable item, NSString *_Nullable error);

@interface LHGithub : NSObject
+ (void)resolveURL:(NSString *)url token:(NSString *)token completion:(LHResolveBlock)completion;
@end

@interface LHAliyun : NSObject
+ (BOOL)matches:(NSString *)url;
+ (void)resolveShare:(NSString *)url completion:(LHResolveBlock)completion;
/// 取单个文件的下载直链
+ (void)downloadURLForFile:(NSString *)fileId
                   shareId:(NSString *)shareId
                shareToken:(NSString *)shareToken
                completion:(void (^)(NSString *_Nullable url, NSString *_Nullable error))completion;
@end

@interface LHAria2 : NSObject
@property (class, readonly) LHAria2 *shared;
@property (nonatomic, readonly) BOOL configured;
- (void)addURI:(NSString *)uri name:(nullable NSString *)name completion:(void (^)(NSString *_Nullable gid, NSString *_Nullable error))completion;
- (void)globalStat:(void (^)(NSDictionary *_Nullable stat, NSString *_Nullable error))completion;
@end

@interface LHResolver : NSObject
+ (void)resolveURL:(NSString *)url completion:(LHResolveBlock)completion;
+ (NSArray<LHMediaVariant *> *)mediaFromHTML:(NSString *)html baseURL:(NSString *)baseURL;
@end

NS_ASSUME_NONNULL_END
