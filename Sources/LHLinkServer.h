//
//  LHLinkServer.h
//  设备互联：局域网 HTTP 服务 + 收件箱 / 分享列表
//
//  手机在同一 Wi-Fi 下开一个只读不了外网的本地服务，电脑浏览器打开手机地址，
//  就能互传文字、链接和文件；二维码里放的就是这个地址。
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface LHLinkItem : NSObject
@property (nonatomic, copy) NSString *ident;
@property (nonatomic, copy) NSString *kind;      // text / file
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *text;
@property (nonatomic, copy) NSString *path;
@property (nonatomic, assign) long long size;
@property (nonatomic, assign) NSTimeInterval time;
@property (nonatomic, assign) BOOL incoming;     // YES 收件箱，NO 我的分享
@end

@interface LHLinkServer : NSObject

@property (nonatomic, assign, readonly, getter=isRunning) BOOL running;
@property (nonatomic, assign, readonly) uint16_t port;
@property (nonatomic, copy) NSString *deviceName;

/// 收件箱 / 分享 / 连接设备发生变化，主线程回调
@property (nonatomic, copy, nullable) void (^onChange)(void);

+ (instancetype)shared;

/// 监听 0.0.0.0 的随机端口，成功后 address 可用
- (BOOL)start;
- (void)stop;

/// http://192.168.x.x:port，没连 Wi-Fi 时返回 nil
- (nullable NSString *)address;

/// 当前 Wi-Fi IPv4，没有则 nil
+ (nullable NSString *)localAddress;

- (NSArray<LHLinkItem *> *)inbox;
- (NSArray<LHLinkItem *> *)shares;
- (NSArray<LHLinkItem *> *)messages;
/// 最近访问过的浏览器：@[@{@"ip":..., @"agent":..., @"time":...}]
- (NSArray<NSDictionary *> *)clients;

/// 手机分享一个本地文件给浏览器
- (nullable LHLinkItem *)addShareFile:(NSString *)path name:(nullable NSString *)name;
/// 手机给浏览器发一条消息
- (void)addMessage:(NSString *)text;
- (void)removeItem:(LHLinkItem *)item;
- (void)clearInbox;
/// 分享下载地址，形如 http://ip:port/f/xxxx
- (nullable NSString *)shareURLFor:(LHLinkItem *)item;

@end

NS_ASSUME_NONNULL_END
