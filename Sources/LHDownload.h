//
//  LHDownload.h
//  文件下载助手 — 分片调度 / 断点续传 / 多线程 HLS
//

#import <Foundation/Foundation.h>
#import "LHCore.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, LHTaskState) {
    LHTaskStateQueued  = 0,
    LHTaskStateRunning = 1,
    LHTaskStatePaused  = 2,
    LHTaskStateDone    = 3,
    LHTaskStateFailed  = 4,
};

extern NSString *const LHDownloadDidUpdateNotification;

/// 分片：一段连续字节区间。整文件被切成很多片，连接逐个领取，先完成的连接继续领下一片
@interface LHSegment : NSObject
@property (nonatomic, assign) long long start;
@property (nonatomic, assign) long long end;       // 含末字节，-1 表示未知（单流）
@property (nonatomic, assign) long long received;
- (BOOL)finished;
@end

@interface LHTask : NSObject
@property (nonatomic, copy) NSString *taskId;
@property (nonatomic, copy) NSString *urlString;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *fileName;
@property (nonatomic, copy) NSString *filePath;
@property (nonatomic, copy) NSString *mimeType;
@property (nonatomic, copy) NSString *errorText;
@property (nonatomic, copy) NSString *referer;
@property (nonatomic, assign) LHTaskState state;
@property (nonatomic, assign) long long totalSize;
@property (nonatomic, assign) long long received;
@property (nonatomic, assign) BOOL isHLS;
@property (nonatomic, assign) BOOL supportsRange;
@property (nonatomic, assign) NSInteger hlsTotal;
@property (nonatomic, assign) NSInteger hlsDone;
@property (nonatomic, assign) double speed;
@property (nonatomic, assign) NSTimeInterval createdAt;
/// 当前实际在跑的连接数（界面展示用）
@property (nonatomic, assign) NSInteger activeConnections;
/// 智能加速后的目标连接数
@property (nonatomic, assign) NSInteger plannedConnections;
@property (nonatomic, strong) NSDictionary<NSString *, NSString *> *headers;
/// 直链过期 / 被风控（401 / 403 / 410 / 412）时重新签名一次。
/// 只在内存里，由网盘解析入口挂上；重启后失效，走正常重新解析。
@property (nonatomic, copy, nullable) void (^linkRefresher)(void (^done)(NSString *_Nullable url,
                                                                     NSDictionary<NSString *, NSString *> *_Nullable headers,
                                                                     NSString *_Nullable error));
@property (nonatomic, strong) NSMutableArray<LHSegment *> *segments;
- (double)progress;
- (NSString *)stateText;
- (NSString *)detailText;
- (NSString *)metaText;
@end

@interface LHDownloadManager : NSObject
@property (class, readonly) LHDownloadManager *shared;
@property (nonatomic, readonly) NSArray<LHTask *> *tasks;
@property (nonatomic, readonly) double totalSpeed;
@property (nonatomic, readonly) NSInteger totalConnections;
- (void)loadTasks;
- (LHTask *)enqueueURL:(NSString *)url
               headers:(nullable NSDictionary *)headers
                 title:(nullable NSString *)title
              fileName:(nullable NSString *)fileName;
- (void)startTask:(LHTask *)task;
- (void)pauseTask:(LHTask *)task;
- (void)resumeTask:(LHTask *)task;
- (void)removeTask:(LHTask *)task deleteFile:(BOOL)deleteFile;
- (void)pauseAll;
- (void)resumeAll;
- (void)clearFinished;
- (void)saveNow;

#pragma mark - 预探测（解析阶段预热，下载时省一次往返）

/// 解析结果出来后调用：提前把尺寸 / 是否支持分段 / ETag 探好并缓存 5 分钟，
/// 用户点「下载」时不再等探测，直接满线程开跑。
- (void)prewarmURL:(NSString *)url headers:(nullable NSDictionary<NSString *, NSString *> *)headers;

/// 主动探测（命中缓存则立即回调），解析直链时也能省掉一次 HEAD
- (void)probeURL:(NSString *)url
         headers:(nullable NSDictionary<NSString *, NSString *> *)headers
      completion:(void (^)(long long size, BOOL ranges, NSString *mime, NSString *name, NSURL *finalURL))completion;
@end

NS_ASSUME_NONNULL_END
