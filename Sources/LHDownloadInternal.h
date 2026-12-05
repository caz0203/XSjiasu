//
//  LHDownloadInternal.h
//  下载引擎内部结构（主实现与引擎实现共享）
//

#import "LHDownload.h"
#import <objc/runtime.h>

NS_ASSUME_NONNULL_BEGIN

/// 一条在途连接：从 offset 开始写，remaining 字节后结束当前分片
@interface LHPieceConn : NSObject
@property (nonatomic, assign) long long offset;
/// 已交给写盘器的位置；offset - flushed 就是还压在内存里的字节
@property (nonatomic, assign) long long flushed;
@property (nonatomic, strong) NSMutableData *pending;
@property (nonatomic, assign) long long remaining;
@property (nonatomic, assign) NSInteger pieceIndex;
@property (nonatomic, assign) NSInteger attempt;
@property (nonatomic, assign) CFTimeInterval startedAt;
@property (nonatomic, assign) BOOL gotFirstByte;
/// 首字节迟迟不来，被别的连接接管（MDM 的 preempt）
@property (nonatomic, assign) BOOL preempted;
/// 速度远低于同批连接，被剔除重连（MDM 的 shed_slow）
@property (nonatomic, assign) BOOL shed;
@property (nonatomic, assign) long long lastTick;
@property (nonatomic, assign) double speed;
/// 连续多少个采样周期没收到新字节（中途卡死检测）
@property (nonatomic, assign) NSInteger stalls;
/// 响应是 4xx/5xx：错误页的字节不能写进文件，只留一小段给日志
@property (nonatomic, assign) BOOL httpError;
@property (nonatomic, strong, nullable) NSMutableData *errorBody;
@property (nonatomic, strong) LHTask *task;
@property (nonatomic, strong) id job;
@end

/// 串行的文件写入器：pwrite 按偏移写，不共享 seek；close/finish 会先排空已排队的写入
@interface LHFileWriter : NSObject
- (nullable instancetype)initWithPath:(NSString *)path size:(long long)totalSize;
- (void)write:(NSData *)data at:(long long)offset;
- (void)truncateTo:(long long)size;
- (void)close;
- (void)finish;
@end

/// 一个下载任务的运行时状态，只在 schedQueue 上读写
@interface LHJob : NSObject
@property (nonatomic, strong) LHTask *task;
@property (nonatomic, strong) LHFileWriter *writer;
@property (nonatomic, strong) NSMutableArray<LHSegment *> *pieces;
@property (nonatomic, assign) NSInteger cursor;
@property (nonatomic, assign) NSInteger active;
@property (nonatomic, assign) NSInteger target;
@property (nonatomic, assign) NSInteger baseTarget;
@property (nonatomic, assign) BOOL singleStream;
@property (nonatomic, assign) BOOL closed;
@property (nonatomic, copy) NSString *path;
@property (nonatomic, strong) NSMutableArray<NSURLSessionDataTask *> *conns;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSNumber *> *retries;
@property (nonatomic, assign) CFTimeInterval lastAdapt;
@property (nonatomic, assign) double lastBytes;
@property (nonatomic, assign) double lastSpeed;
@property (nonatomic, assign) NSInteger boostStreak;
@property (nonatomic, assign) NSInteger slowStreak;
@property (nonatomic, assign) CFTimeInterval lastErrorAt;
@property (nonatomic, assign) NSInteger errorBurst;
@property (nonatomic, assign) NSInteger pendingRetries;
@property (nonatomic, assign) CFTimeInterval lastActivity;
/// 探测响应里的 ETag / Last-Modified，续传时用 If-Range 校验文件没变
@property (nonatomic, copy, nullable) NSString *validator;
/// 首字节基准时间（秒），抢占阈值按它的若干倍算
@property (nonatomic, assign) double ttfb;
/// 上次剔除慢连接的时间，避免连续踢人
@property (nonatomic, assign) CFTimeInterval lastShed;
/// 累计抢占次数，防止服务端整体慢时无限换连接
@property (nonatomic, assign) NSInteger preempts;
/// 累计剔除次数，同上
@property (nonatomic, assign) NSInteger sheds;
/// 触发风控（401/403/410/412）后的收敛模式：少连接 + 错峰，避免越撞越封
@property (nonatomic, assign) BOOL calm;
@property (nonatomic, assign) NSInteger authErrors;
/// 收敛模式下的连接上限（默认 48）
@property (nonatomic, assign) NSInteger maxTarget;
/// 上一次发起连接的时间，用于错峰
@property (nonatomic, assign) CFTimeInterval lastLaunch;
@property (nonatomic, assign) BOOL staggerScheduled;
/// 已经重新签过一次直链
@property (nonatomic, assign) BOOL refreshed;
/// 正在试不同的请求头组合（UA / Referer / Cookie），避免重复进入
@property (nonatomic, assign) BOOL negotiating;
/// 已经试过一轮请求头组合
@property (nonatomic, assign) BOOL headerTried;
/// 最近一次失败的状态码，供择优兜底时判断
@property (nonatomic, assign) NSInteger lastStatus;
/// 是否记录过首条响应（避免每片都刷日志）
@property (nonatomic, assign) BOOL loggedFirstResponse;
@end

@interface LHDownloadManager () <NSURLSessionDataDelegate, NSURLSessionTaskDelegate>
@property (nonatomic, strong) NSMutableArray<LHTask *> *mutableTasks;
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, strong) NSOperationQueue *delegateQueue;
@property (nonatomic, strong) NSMutableDictionary<NSString *, LHJob *> *jobs;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSDictionary *> *hlsCtx;
@property (nonatomic, strong) dispatch_queue_t schedQueue;
@property (nonatomic, strong) dispatch_queue_t ioQueue;
@property (nonatomic, assign) CFTimeInterval lastNotify;
@property (nonatomic, assign) UIBackgroundTaskIdentifier bgTask;
@property (nonatomic, strong, nullable) NSTimer *ticker;
@property (nonatomic, assign) BOOL saveScheduled;
/// 探测结果缓存：解析阶段预热，点下载时直接开跑（省一次 RTT 与握手）
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSDictionary *> *probeCache;

- (nullable LHTask *)taskWithId:(NSString *)taskId;
- (void)notifyThrottled:(BOOL)force;
- (void)scheduleSave;
- (void)failTask:(LHTask *)task message:(NSString *)message;
- (void)finishTask:(LHTask *)task;
- (void)ensureFileForTask:(LHTask *)task;
- (void)startTicker;
- (void)beginBackgroundGrace;
- (NSString *)uniquePathForName:(NSString *)name;
/// 预探测缓存（LHDownload.m 实现，引擎复用）
- (nullable NSDictionary *)cachedProbeForURL:(NSString *)url;
- (void)storeProbe:(NSDictionary *)info forURL:(NSString *)url;
- (void)invalidateProbeForURL:(NSString *)url;
@end

/// 引擎实现（LHDownloadEngine.m / LHDownloadHLS.m）
@interface LHDownloadManager (Engine)
- (void)prepareJobForTask:(LHTask *)task resume:(BOOL)resume;
- (void)pumpJob:(LHJob *)job;
- (void)closeJobFile:(LHJob *)job;
- (void)cancelJobForTask:(LHTask *)task;
- (void)adaptiveTick;
- (void)probe:(NSString *)url headers:(nullable NSDictionary *)headers completion:(void (^)(long long size, BOOL ranges, NSString *mime, NSString *name, NSURL *finalURL))completion;
@end

@interface LHDownloadManager (HLS)
- (void)startHLS:(LHTask *)task;
@end

NS_ASSUME_NONNULL_END
