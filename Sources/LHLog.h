//
//  LHLog.h
//  文件下载助手 — 本地运行日志
//
//  只写本机沙盒，不上传任何内容。用来记录下载失败、网盘接口报错与崩溃，
//  在「我的 → 关于 → 运行日志」里查看 / 复制 / 导出。
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, LHLogLevel) {
    LHLogLevelDebug = 0,
    LHLogLevelInfo  = 1,
    LHLogLevelWarn  = 2,
    LHLogLevelError = 3,
};

@interface LHLog : NSObject

/// 启动时调用一次：建目录、装崩溃钩子、写启动横幅
+ (void)setup;
+ (void)markCleanExit;

+ (void)log:(LHLogLevel)level tag:(NSString *)tag format:(NSString *)fmt, ...;

/// 一条 HTTP 往返：方法/主机/路径、状态码、脱敏后的请求头与响应头、错误响应体摘要
+ (void)httpTag:(NSString *)tag
        request:(NSURLRequest *)request
       response:(nullable NSHTTPURLResponse *)response
           body:(nullable NSData *)body;

/// 直链摘要：只保留主机、路径和参数名，签名类参数值打码
+ (NSString *)summaryForURL:(nullable NSString *)url;
/// 请求头脱敏：Cookie / Authorization / token 只留长度
+ (NSString *)maskedHeaders:(NSDictionary<NSString *, NSString *> *)headers;

/// 日志尾部（供界面显示）
+ (NSArray<NSString *> *)tailLines:(NSInteger)maxLines;
+ (NSString *)tailText:(NSInteger)maxLines;
/// 反馈用完整报告：设备信息 + 日志正文
+ (NSString *)reportText;
+ (NSInteger)recentErrorCount;
+ (NSString *)sizeText;
+ (NSString *)filePath;
+ (void)clear;
+ (void)flush;

@end

#define LHLogD(t, f, ...) [LHLog log:LHLogLevelDebug tag:(t) format:(f), ##__VA_ARGS__]
#define LHLogI(t, f, ...) [LHLog log:LHLogLevelInfo tag:(t) format:(f), ##__VA_ARGS__]
#define LHLogW(t, f, ...) [LHLog log:LHLogLevelWarn tag:(t) format:(f), ##__VA_ARGS__]
#define LHLogE(t, f, ...) [LHLog log:LHLogLevelError tag:(t) format:(f), ##__VA_ARGS__]

NS_ASSUME_NONNULL_END
