//
//  LHLinkServer.m
//  设备互联：局域网 HTTP 服务
//

#import "LHLinkServer.h"
#import "LHCore.h"
#import <UIKit/UIKit.h>
#import <sys/socket.h>
#import <netinet/in.h>
#import <netinet/tcp.h>
#import <arpa/inet.h>
#import <ifaddrs.h>
#import <net/if.h>
#import <unistd.h>
#import <fcntl.h>
#import <errno.h>
#import <signal.h>

#pragma mark - 模型

static NSString *LHLinkHTMLPage(NSString *device);

@implementation LHLinkItem
@end

#pragma mark - 工具

static void LHWriteAll(int fd, const void *buf, size_t len) {
    const char *p = (const char *)buf;
    size_t left = len;
    while (left > 0) {
        ssize_t n = send(fd, p, left, 0);
        if (n <= 0) {
            if (n < 0 && errno == EINTR) continue;
            return;
        }
        p += n;
        left -= (size_t)n;
    }
}

static void LHRespond(int fd, int status, NSString *type, NSData *body, NSDictionary<NSString *, NSString *> *extra) {
    NSString *reason = status == 200 ? @"OK" : (status == 404 ? @"Not Found" : (status == 400 ? @"Bad Request" : @"Error"));
    NSMutableString *head = [NSMutableString stringWithFormat:
        @"HTTP/1.1 %d %@\r\nContent-Type: %@\r\nContent-Length: %lu\r\nConnection: close\r\nCache-Control: no-store\r\n",
        status, reason, type ?: @"text/plain; charset=utf-8", (unsigned long)body.length];
    [extra enumerateKeysAndObjectsUsingBlock:^(NSString *k, NSString *v, BOOL *stop) {
        [head appendFormat:@"%@: %@\r\n", k, v];
    }];
    [head appendString:@"\r\n"];
    NSData *h = [head dataUsingEncoding:NSUTF8StringEncoding];
    LHWriteAll(fd, h.bytes, h.length);
    if (body.length) LHWriteAll(fd, body.bytes, body.length);
}

static void LHRespondJSON(int fd, id obj) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:obj options:0 error:NULL];
    LHRespond(fd, 200, @"application/json; charset=utf-8", data ?: [NSData data], nil);
}

static NSString *LHURLDecode(NSString *s) {
    return [s stringByRemovingPercentEncoding] ?: s;
}

static NSString *LHQueryValue(NSString *query, NSString *key) {
    if (query.length == 0) return nil;
    for (NSString *pair in [query componentsSeparatedByString:@"&"]) {
        NSRange r = [pair rangeOfString:@"="];
        if (r.location == NSNotFound) continue;
        if ([[pair substringToIndex:r.location] isEqualToString:key]) {
            return LHURLDecode([pair substringFromIndex:r.location + 1]);
        }
    }
    return nil;
}

static NSString *LHSafeName(NSString *name) {
    NSString *s = name.lastPathComponent ?: @"file";
    s = [s stringByReplacingOccurrencesOfString:@":" withString:@"-"];
    s = [s stringByReplacingOccurrencesOfString:@"/" withString:@"-"];
    s = [s stringByReplacingOccurrencesOfString:@"\\" withString:@"-"];
    s = [s stringByReplacingOccurrencesOfString:@"\0" withString:@""];
    if (s.length == 0) s = @"file";
    if (s.length > 120) {
        NSString *ext = s.pathExtension;
        NSString *base = [s stringByDeletingPathExtension];
        s = [base substringToIndex:MIN((NSUInteger)100, base.length)];
        if (ext.length) s = [s stringByAppendingPathExtension:ext];
    }
    return s;
}

static NSString *LHString(id obj) {
    return [obj isKindOfClass:NSString.class] ? obj : @"";
}

static NSString *LHHtmlEscape(NSString *s) {
    return [[[s stringByReplacingOccurrencesOfString:@"&" withString:@"&amp;"]
             stringByReplacingOccurrencesOfString:@"<" withString:@"&lt;"]
            stringByReplacingOccurrencesOfString:@">" withString:@"&gt;"];
}

static NSString *LHPercentEncode(NSString *s) {
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:
        @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"];
    return [s stringByAddingPercentEncodingWithAllowedCharacters:allowed] ?: s;
}

#pragma mark - 服务

@interface LHLinkServer ()
@property (nonatomic, assign, getter=isRunning) BOOL running;
@property (nonatomic, assign) uint16_t port;
@property (nonatomic, assign) int listenFD;
@property (nonatomic, strong) dispatch_queue_t acceptQueue;
@property (nonatomic, strong) dispatch_queue_t workQueue;
@property (nonatomic, strong) NSMutableArray<LHLinkItem *> *inboxItems;
@property (nonatomic, strong) NSMutableArray<LHLinkItem *> *shareItems;
@property (nonatomic, strong) NSMutableArray<LHLinkItem *> *messageItems;
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *clientItems;
@end

@implementation LHLinkServer

+ (instancetype)shared {
    static LHLinkServer *server;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ server = [LHLinkServer new]; });
    return server;
}

- (instancetype)init {
    if ((self = [super init])) {
        _listenFD = -1;
        _deviceName = UIDevice.currentDevice.name ?: @"iPhone";
        _acceptQueue = dispatch_queue_create("lh.link.accept", DISPATCH_QUEUE_SERIAL);
        _workQueue = dispatch_queue_create("lh.link.work", DISPATCH_QUEUE_CONCURRENT);
        _inboxItems = [NSMutableArray array];
        _shareItems = [NSMutableArray array];
        _messageItems = [NSMutableArray array];
        _clientItems = [NSMutableArray array];
        signal(SIGPIPE, SIG_IGN);
    }
    return self;
}

#pragma mark 生命周期

- (BOOL)start {
    if (self.running) return YES;
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) return NO;

    int yes = 1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof(yes));
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, sizeof(yes));

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = htonl(INADDR_ANY);
    addr.sin_port = 0;

    if (bind(fd, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
        close(fd);
        return NO;
    }
    if (listen(fd, 16) != 0) {
        close(fd);
        return NO;
    }

    struct sockaddr_in bound;
    socklen_t len = sizeof(bound);
    if (getsockname(fd, (struct sockaddr *)&bound, &len) != 0) {
        close(fd);
        return NO;
    }

    self.listenFD = fd;
    self.port = ntohs(bound.sin_port);
    self.running = YES;

    __weak typeof(self) weakSelf = self;
    dispatch_async(self.acceptQueue, ^{ [weakSelf acceptLoop]; });
    return YES;
}

- (void)stop {
    if (!self.running) return;
    self.running = NO;
    int fd = self.listenFD;
    self.listenFD = -1;
    if (fd >= 0) {
        shutdown(fd, SHUT_RDWR);
        close(fd);
    }
}

- (void)acceptLoop {
    while (self.running) {
        int fd = self.listenFD;
        if (fd < 0) break;
        struct sockaddr_in peer;
        socklen_t len = sizeof(peer);
        int client = accept(fd, (struct sockaddr *)&peer, &len);
        if (client < 0) {
            if (errno == EINTR) continue;
            if (!self.running) break;
            // 连接队列暂时打满，歇一下再收
            usleep(60 * 1000);
            continue;
        }
        int yes = 1;
        setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &yes, sizeof(yes));
        __weak typeof(self) weakSelf = self;
        dispatch_async(self.workQueue, ^{ [weakSelf handleClient:client]; });
    }
}

#pragma mark 地址

- (NSString *)address {
    NSString *ip = [LHLinkServer localAddress];
    if (ip.length == 0 || self.port == 0) return nil;
    return [NSString stringWithFormat:@"http://%@:%u", ip, self.port];
}

+ (NSString *)localAddress {
    struct ifaddrs *addrs = NULL;
    if (getifaddrs(&addrs) != 0) return nil;

    NSString *wifi = nil;
    NSString *bridge = nil;
    NSString *other = nil;

    for (struct ifaddrs *ifa = addrs; ifa != NULL; ifa = ifa->ifa_next) {
        if (!ifa->ifa_addr || ifa->ifa_addr->sa_family != AF_INET) continue;
        if (!(ifa->ifa_flags & IFF_UP) || (ifa->ifa_flags & IFF_LOOPBACK)) continue;

        char buf[INET_ADDRSTRLEN] = {0};
        struct sockaddr_in *sin = (struct sockaddr_in *)ifa->ifa_addr;
        if (!inet_ntop(AF_INET, &sin->sin_addr, buf, sizeof(buf))) continue;
        NSString *ip = @(buf);
        if ([ip hasPrefix:@"169.254."]) continue;
        NSString *name = @(ifa->ifa_name);

        if ([name isEqualToString:@"en0"]) wifi = ip;
        else if ([name hasPrefix:@"bridge"]) bridge = bridge ?: ip;
        else if (![name hasPrefix:@"pdp_ip"] && [name hasPrefix:@"en"]) other = other ?: ip;
    }

    freeifaddrs(addrs);
    return wifi ?: bridge ?: other;
}

#pragma mark 数据

- (void)notifyChange {
    void (^cb)(void) = self.onChange;
    if (!cb) return;
    dispatch_async(dispatch_get_main_queue(), ^{ cb(); });
}

- (NSArray<LHLinkItem *> *)inbox {
    @synchronized (self) { return [self.inboxItems copy]; }
}

- (NSArray<LHLinkItem *> *)shares {
    @synchronized (self) { return [self.shareItems copy]; }
}

- (NSArray<LHLinkItem *> *)messages {
    @synchronized (self) { return [self.messageItems copy]; }
}

- (NSArray<NSDictionary *> *)clients {
    @synchronized (self) { return [self.clientItems copy]; }
}

- (NSString *)documentsSubdir:(NSString *)name {
    NSString *docs = [LHStore documentsPath];
    NSString *dir = [docs stringByAppendingPathComponent:name];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    return dir;
}

- (LHLinkItem *)addShareFile:(NSString *)path name:(NSString *)name {
    if (path.length == 0 || ![[NSFileManager defaultManager] fileExistsAtPath:path]) return nil;
    @synchronized (self) {
        for (LHLinkItem *item in self.shareItems) {
            if ([item.path isEqualToString:path]) return item;
        }
        LHLinkItem *item = [LHLinkItem new];
        item.ident = [NSUUID.UUID.UUIDString substringToIndex:8].lowercaseString;
        item.kind = @"file";
        item.name = LHSafeName(name.length ? name : path.lastPathComponent);
        item.path = path;
        NSDictionary *attr = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL];
        item.size = [attr[NSFileSize] longLongValue];
        item.time = NSDate.date.timeIntervalSince1970;
        item.incoming = NO;
        [self.shareItems insertObject:item atIndex:0];
        return item;
    }
}

- (void)addMessage:(NSString *)text {
    if (text.length == 0) return;
    LHLinkItem *item = [LHLinkItem new];
    item.ident = [NSUUID.UUID.UUIDString substringToIndex:8].lowercaseString;
    item.kind = @"text";
    item.name = @"文字消息";
    item.text = text;
    item.time = NSDate.date.timeIntervalSince1970;
    item.incoming = NO;
    @synchronized (self) { [self.messageItems insertObject:item atIndex:0]; }
    [self notifyChange];
}

- (void)removeItem:(LHLinkItem *)item {
    if (!item) return;
    @synchronized (self) {
        if (item.incoming) {
            if (item.kind.length && [item.kind isEqualToString:@"file"] && item.path.length) {
                [[NSFileManager defaultManager] removeItemAtPath:item.path error:NULL];
            }
            [self.inboxItems removeObject:item];
        } else {
            [self.shareItems removeObject:item];
        }
    }
    [self notifyChange];
}

- (void)clearInbox {
    @synchronized (self) {
        for (LHLinkItem *item in self.inboxItems) {
            if ([item.kind isEqualToString:@"file"] && item.path.length) {
                [[NSFileManager defaultManager] removeItemAtPath:item.path error:NULL];
            }
        }
        [self.inboxItems removeAllObjects];
    }
    [self notifyChange];
}

- (NSString *)shareURLFor:(LHLinkItem *)item {
    NSString *base = [self address];
    if (base.length == 0 || item.ident.length == 0) return nil;
    return [NSString stringWithFormat:@"%@/f/%@", base, item.ident];
}

#pragma mark 连接处理

- (void)handleClient:(int)fd {
    @autoreleasepool {
        struct timeval tv;
        tv.tv_sec = 12;
        tv.tv_usec = 0;
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));

        NSMutableData *head = [NSMutableData data];
        NSData *marker = [@"\r\n\r\n" dataUsingEncoding:NSUTF8StringEncoding];
        char buf[4096];
        NSRange found = NSMakeRange(NSNotFound, 0);
        while (found.location == NSNotFound) {
            if (head.length > 65536) { close(fd); return; }
            ssize_t n = recv(fd, buf, sizeof(buf), 0);
            if (n <= 0) { close(fd); return; }
            [head appendBytes:buf length:(NSUInteger)n];
            found = [head rangeOfData:marker options:0 range:NSMakeRange(0, head.length)];
        }

        NSData *headerData = [head subdataWithRange:NSMakeRange(0, found.location)];
        NSData *leftover = [head subdataWithRange:NSMakeRange(NSMaxRange(found), head.length - NSMaxRange(found))];
        NSString *headerText = [[NSString alloc] initWithData:headerData encoding:NSUTF8StringEncoding] ?: @"";
        NSArray<NSString *> *lines = [headerText componentsSeparatedByString:@"\r\n"];
        NSArray<NSString *> *first = [lines.firstObject componentsSeparatedByString:@" "];
        if (first.count < 2) { close(fd); return; }

        NSString *method = first[0];
        NSString *target = first[1];
        NSMutableDictionary<NSString *, NSString *> *headers = [NSMutableDictionary dictionary];
        for (NSUInteger i = 1; i < lines.count; i++) {
            NSString *line = lines[i];
            NSRange r = [line rangeOfString:@":"];
            if (r.location == NSNotFound) continue;
            NSString *key = [[line substringToIndex:r.location] lowercaseString];
            NSString *value = [[line substringFromIndex:r.location + 1] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            if (key.length) headers[key] = value;
        }

        NSString *path = target;
        NSString *query = nil;
        NSRange q = [target rangeOfString:@"?"];
        if (q.location != NSNotFound) {
            path = [target substringToIndex:q.location];
            query = [target substringFromIndex:q.location + 1];
        }
        path = LHURLDecode(path);

        unsigned long long length = [headers[@"content-length"] longLongValue];
        NSString *agent = headers[@"user-agent"] ?: @"";

        // 上传：边收边写，不把整个文件读进内存
        if ([method isEqualToString:@"POST"] && [path isEqualToString:@"/api/upload"]) {
            [self handleUpload:fd query:query length:length leftover:leftover];
            close(fd);
            return;
        }

        NSData *body = [self readBody:fd length:length leftover:leftover];
        if (!body) {
            LHRespond(fd, 400, nil, [@"请求太大" dataUsingEncoding:NSUTF8StringEncoding], nil);
            close(fd);
            return;
        }

        [self route:fd method:method path:path query:query body:body agent:agent];

        close(fd);
    }
}

- (NSData *)readBody:(int)fd length:(unsigned long long)length leftover:(NSData *)leftover {
    if (length == 0) return [NSData data];
    if (length > 2 * 1024 * 1024) return nil;
    NSMutableData *body = [NSMutableData dataWithCapacity:(NSUInteger)length];
    NSUInteger take = (NSUInteger)MIN((unsigned long long)leftover.length, length);
    if (take) [body appendData:[leftover subdataWithRange:NSMakeRange(0, take)]];
    while (body.length < length) {
        char buf[8192];
        ssize_t n = recv(fd, buf, MIN(sizeof(buf), (size_t)(length - body.length)), 0);
        if (n <= 0) break;
        [body appendBytes:buf length:(NSUInteger)n];
    }
    if (body.length < length) return nil;
    return body;
}

- (void)handleUpload:(int)fd query:(NSString *)query length:(unsigned long long)length leftover:(NSData *)leftover {
    NSString *name = LHSafeName(LHQueryValue(query, @"name") ?: @"file");
    NSString *dir = [self documentsSubdir:@"LinkInbox"];
    NSString *path = [dir stringByAppendingPathComponent:name];
    NSString *base = [path stringByDeletingPathExtension];
    NSString *ext = path.pathExtension;
    NSInteger n = 1;
    while ([[NSFileManager defaultManager] fileExistsAtPath:path]) {
        NSString *suffix = [NSString stringWithFormat:@"-%ld", (long)n++];
        path = ext.length ? [NSString stringWithFormat:@"%@%@.%@", base, suffix, ext]
                          : [NSString stringWithFormat:@"%@%@", base, suffix];
    }

    int out = open(path.UTF8String, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (out < 0) {
        LHRespond(fd, 500, nil, [@"写不进去" dataUsingEncoding:NSUTF8StringEncoding], nil);
        return;
    }

    unsigned long long written = 0;
    if (leftover.length) {
        NSUInteger take = (NSUInteger)MIN((unsigned long long)leftover.length, length);
        if (take) {
            ssize_t w = write(out, leftover.bytes, take);
            if (w > 0) written += (unsigned long long)w;
        }
    }

    char buf[64 * 1024];
    while (written < length) {
        ssize_t n = recv(fd, buf, MIN(sizeof(buf), (size_t)(length - written)), 0);
        if (n <= 0) break;
        ssize_t off = 0;
        while (off < n) {
            ssize_t w = write(out, buf + off, (size_t)(n - off));
            if (w <= 0) break;
            off += w;
        }
        written += (unsigned long long)n;
    }
    close(out);

    if (written < length) {
        [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
        LHRespond(fd, 400, nil, [@"上传中断" dataUsingEncoding:NSUTF8StringEncoding], nil);
        return;
    }

    LHLinkItem *item = [LHLinkItem new];
    item.ident = [NSUUID.UUID.UUIDString substringToIndex:8].lowercaseString;
    item.kind = @"file";
    item.name = path.lastPathComponent;
    item.path = path;
    item.size = (long long)written;
    item.time = NSDate.date.timeIntervalSince1970;
    item.incoming = YES;
    @synchronized (self) { [self.inboxItems insertObject:item atIndex:0]; }
    [self notifyChange];

    LHRespondJSON(fd, @{@"ok": @YES, @"name": item.name, @"size": @(item.size)});
}

- (void)route:(int)fd method:(NSString *)method path:(NSString *)path query:(NSString *)query body:(NSData *)body agent:(NSString *)agent {
    if ([path isEqualToString:@"/"] || [path isEqualToString:@"/index.html"]) {
        NSData *html = [LHLinkHTMLPage(self.deviceName) dataUsingEncoding:NSUTF8StringEncoding];
        LHRespond(fd, 200, @"text/html; charset=utf-8", html, nil);
        return;
    }
    if ([path isEqualToString:@"/favicon.ico"]) {
        LHRespond(fd, 200, @"image/x-icon", [NSData data], nil);
        return;
    }
    if ([path isEqualToString:@"/api/ping"]) {
        LHRespondJSON(fd, @{@"ok": @YES, @"name": self.deviceName ?: @"iPhone"});
        return;
    }
    if ([path isEqualToString:@"/api/state"]) {
        [self noteClient:fd agent:agent];
        LHRespondJSON(fd, [self stateJSON]);
        return;
    }
    if ([path isEqualToString:@"/api/text"] && [method isEqualToString:@"POST"]) {
        NSString *text = nil;
        id obj = body.length ? [NSJSONSerialization JSONObjectWithData:body options:0 error:NULL] : nil;
        if ([obj isKindOfClass:NSDictionary.class]) text = LHString(((NSDictionary *)obj)[@"text"]);
        if (text.length == 0) text = LHQueryValue(query, @"text");
        text = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (text.length == 0) {
            LHRespond(fd, 400, nil, [@"内容为空" dataUsingEncoding:NSUTF8StringEncoding], nil);
            return;
        }

        LHLinkItem *item = [LHLinkItem new];
        item.ident = [NSUUID.UUID.UUIDString substringToIndex:8].lowercaseString;
        item.kind = @"text";
        item.name = @"文字 / 链接";
        item.text = text;
        item.time = NSDate.date.timeIntervalSince1970;
        item.incoming = YES;
        @synchronized (self) { [self.inboxItems insertObject:item atIndex:0]; }
        [self notifyChange];
        LHRespondJSON(fd, @{@"ok": @YES});
        return;
    }
    if ([path hasPrefix:@"/f/"] && [method isEqualToString:@"GET"]) {
        NSString *ident = [path substringFromIndex:3];
        LHLinkItem *hit = nil;
        @synchronized (self) {
            for (LHLinkItem *item in self.shareItems) {
                if ([item.ident isEqualToString:ident]) { hit = item; break; }
            }
        }
        if (!hit || hit.path.length == 0 || ![[NSFileManager defaultManager] fileExistsAtPath:hit.path]) {
            LHRespond(fd, 404, nil, [@"文件不在了" dataUsingEncoding:NSUTF8StringEncoding], nil);
            return;
        }
        [self sendFile:fd path:hit.path name:hit.name];
        return;
    }

    LHRespond(fd, 404, nil, [@"Not Found" dataUsingEncoding:NSUTF8StringEncoding], nil);
}

- (void)sendFile:(int)fd path:(NSString *)path name:(NSString *)name {
    NSDictionary *attr = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL];
    unsigned long long size = [attr[NSFileSize] longLongValue];

    NSString *encoded = LHPercentEncode(name.length ? name : @"file");
    NSString *disposition = [NSString stringWithFormat:@"attachment; filename=\"file\"; filename*=UTF-8''%@", encoded];
    NSString *head = [NSString stringWithFormat:
        @"HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\nContent-Length: %llu\r\n"
         "Content-Disposition: %@\r\nConnection: close\r\nCache-Control: no-store\r\n\r\n",
        size, disposition];
    NSData *h = [head dataUsingEncoding:NSUTF8StringEncoding];
    LHWriteAll(fd, h.bytes, h.length);

    int in = open(path.UTF8String, O_RDONLY);
    if (in < 0) return;
    char buf[64 * 1024];
    while (YES) {
        ssize_t n = read(in, buf, sizeof(buf));
        if (n <= 0) break;
        LHWriteAll(fd, buf, (size_t)n);
    }
    close(in);
}

- (void)noteClient:(int)fd agent:(NSString *)agent {
    struct sockaddr_in peer;
    socklen_t len = sizeof(peer);
    if (getpeername(fd, (struct sockaddr *)&peer, &len) != 0) return;
    char buf[INET_ADDRSTRLEN] = {0};
    if (!inet_ntop(AF_INET, &peer.sin_addr, buf, sizeof(buf))) return;
    NSString *ip = @(buf);

    BOOL changed = NO;
    @synchronized (self) {
        NSMutableDictionary *hit = nil;
        for (NSMutableDictionary *c in self.clientItems) {
            if ([c[@"ip"] isEqualToString:ip]) { hit = c; break; }
        }
        NSTimeInterval now = NSDate.date.timeIntervalSince1970;
        if (!hit) {
            hit = [@{@"ip": ip, @"agent": agent ?: @"", @"time": @(now)} mutableCopy];
            [self.clientItems insertObject:hit atIndex:0];
            if (self.clientItems.count > 8) [self.clientItems removeLastObject];
            changed = YES;
        } else {
            NSString *oldAgent = LHString(hit[@"agent"]);
            NSString *newAgent = agent ?: @"";
            if (![oldAgent isEqualToString:newAgent]) {
                hit[@"agent"] = newAgent;
                changed = YES;
            }
            hit[@"time"] = @(now);
        }
    }
    if (changed) [self notifyChange];
}

- (NSDictionary *)stateJSON {
    NSMutableArray *shares = [NSMutableArray array];
    NSArray<LHLinkItem *> *shareCopy = [self shares];
    for (LHLinkItem *item in shareCopy) {
        [shares addObject:@{
            @"id": item.ident ?: @"",
            @"name": item.name ?: @"文件",
            @"size": @(item.size),
            @"url": [NSString stringWithFormat:@"/f/%@", item.ident ?: @""]
        }];
    }

    NSMutableArray *messages = [NSMutableArray array];
    for (LHLinkItem *item in [self messages]) {
        [messages addObject:@{@"text": item.text ?: @"", @"time": @(item.time)}];
    }

    NSArray *inbox = [self inbox];
    return @{
        @"device": self.deviceName ?: @"iPhone",
        @"shares": shares,
        @"messages": messages,
        @"inboxCount": @(inbox.count)
    };
}

#pragma mark - 网页

static NSString *LHLinkHTMLPage(NSString *device) {
    NSString *dev = LHHtmlEscape(device ?: @"iPhone");
    return [NSString stringWithFormat:@"<!doctype html>"
    "<html lang=\"zh-CN\"><head><meta charset=\"utf-8\">"
    "<meta name=\"viewport\" content=\"width=device-width,initial-scale=1,viewport-fit=cover\">"
    "<title>文件下载助手 · 设备互联</title>"
    "<style>"
    ":root{--bg:#f3f5fa;--card:#fff;--line:#e3e8f1;--text:#11141b;--dim:#565f70;--faint:#8a93a4;--accent:#3a6df0;--soft:rgba(58,109,240,.10)}"
    "@media(prefers-color-scheme:dark){:root{--bg:#0a0c11;--card:#161b25;--line:#272f3f;--text:#f3f5f9;--dim:#98a1b4;--faint:#7b869b;--accent:#5b8cff;--soft:rgba(91,140,255,.14)}}"
    "*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--text);font:15px/1.55 -apple-system,BlinkMacSystemFont,'SF Pro Text','PingFang SC',sans-serif;padding:28px 16px 48px}"
    ".wrap{max-width:680px;margin:0 auto}"
    ".top{display:flex;align-items:center;gap:12px;margin-bottom:22px}"
    ".logo{width:46px;height:46px;border-radius:14px;background:var(--accent);color:#fff;display:flex;align-items:center;justify-content:center;font-size:22px}"
    "h1{font-size:23px;margin:0;letter-spacing:-.4px}h2{font-size:15px;margin:0 0 12px}"
    ".sub{color:var(--dim);font-size:12.5px;margin-top:3px}"
    ".card{background:var(--card);border:1px solid var(--line);border-radius:18px;padding:18px;margin-bottom:14px}"
    "textarea{width:100%%;min-height:92px;border:1px solid var(--line);background:var(--bg);color:var(--text);border-radius:12px;padding:12px;font:inherit;resize:vertical;outline:none}"
    "textarea:focus{border-color:var(--accent)}"
    "button{border:0;border-radius:12px;padding:11px 18px;font:inherit;font-weight:650;background:var(--accent);color:#fff;cursor:pointer}"
    "button.ghost{background:var(--soft);color:var(--accent)}button:disabled{opacity:.5}"
    ".row{display:flex;gap:10px;align-items:center;margin-top:12px;flex-wrap:wrap}"
    ".hint{color:var(--faint);font-size:12px}"
    ".drop{border:1.5px dashed var(--line);border-radius:14px;padding:24px 16px;text-align:center;color:var(--dim);transition:.2s}"
    ".drop.on{border-color:var(--accent);background:var(--soft);color:var(--accent)}"
    ".item{display:flex;align-items:center;gap:10px;padding:10px 0;border-top:1px solid var(--line)}"
    ".item:first-child{border-top:0}.grow{flex:1;min-width:0}"
    ".name{font-weight:600;font-size:14px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}"
    ".meta{color:var(--faint);font-size:11.5px;margin-top:2px}"
    "a{color:var(--accent);text-decoration:none;font-weight:600;font-size:13px}"
    ".empty{color:var(--faint);font-size:13px;padding:8px 0}"
    ".msg{background:var(--soft);border-radius:12px;padding:10px 12px;margin-bottom:8px;word-break:break-word;font-size:14px;white-space:pre-wrap}"
    ".bar{height:4px;border-radius:2px;background:var(--line);overflow:hidden;margin-top:8px;display:none}"
    ".bar.on{display:block}.bar i{display:block;height:100%%;width:0;background:var(--accent);transition:width .2s}"
    "</style></head><body><div class=\"wrap\">"
    "<div class=\"top\"><div class=\"logo\">⇄</div><div><h1>文件下载助手</h1><div class=\"sub\">已连接 · %@ · 同一 Wi-Fi</div></div></div>"

    "<div class=\"card\"><h2>发文字或链接到手机</h2>"
    "<textarea id=\"txt\" placeholder=\"粘贴链接、提取码或一段文字…\"></textarea>"
    "<div class=\"row\"><button id=\"send\" onclick=\"sendText()\">发送到手机</button><span class=\"hint\" id=\"sendTip\">手机上会出现在「收件箱」</span></div></div>"

    "<div class=\"card\"><h2>传文件到手机</h2>"
    "<div class=\"drop\" id=\"drop\">把文件拖到这里，或点下面选择<br><span class=\"hint\">支持多选，原文件名保存</span></div>"
    "<div class=\"row\"><button class=\"ghost\" onclick=\"document.getElementById('file').click()\">选择文件</button>"
    "<input id=\"file\" type=\"file\" multiple hidden onchange=\"uploadFiles(this.files)\">"
    "<span class=\"hint\" id=\"upTip\"></span></div><div class=\"bar\" id=\"bar\"><i id=\"barIn\"></i></div></div>"

    "<div class=\"card\"><h2>手机发来的消息</h2><div id=\"msgs\"><div class=\"empty\">暂时没有消息</div></div></div>"
    "<div class=\"card\"><h2>手机分享的文件</h2><div id=\"shares\"><div class=\"empty\">手机上点「分享已下载」或「发送文件」后会出现在这里</div></div></div>"
    "<div class=\"hint\" style=\"text-align:center;margin-top:18px\">手机端保持「设备互联」页打开，页面会自动刷新</div>"
    "</div><script>"
    "const $=s=>document.querySelector(s);"
    "function fmt(n){if(!n)return'0 B';const u=['B','KB','MB','GB'];let i=0;while(n>=1024&&i<3){n/=1024;i++}return n.toFixed(i?1:0)+' '+u[i]}"
    "async function sendText(){const t=$('#txt').value.trim();if(!t)return;const b=$('#send');b.disabled=true;"
    "try{const r=await fetch('/api/text',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({text:t})});"
    "if(r.ok){$('#txt').value='';$('#sendTip').textContent='已发送，去手机收件箱看看'}else{$('#sendTip').textContent='发送失败'}}"
    "catch(e){$('#sendTip').textContent='连接断开了'}b.disabled=false;setTimeout(()=>$('#sendTip').textContent='手机上会出现在「收件箱」',4000)}"
    "function uploadFiles(files){if(!files||!files.length)return;let i=0;"
    "const next=()=>{if(i>=files.length){$('#upTip').textContent='全部传完了';$('#bar').classList.remove('on');refresh();return}"
    "const f=files[i++];$('#upTip').textContent='正在传 '+f.name;$('#bar').classList.add('on');$('#barIn').style.width='0%%';"
    "const xhr=new XMLHttpRequest();xhr.open('POST','/api/upload?name='+encodeURIComponent(f.name));"
    "xhr.upload.onprogress=e=>{if(e.lengthComputable)$('#barIn').style.width=(e.loaded/e.total*100)+'%%'};"
    "xhr.onload=()=>next();xhr.onerror=()=>{$('#upTip').textContent='传不上去，检查 Wi-Fi';$('#bar').classList.remove('on')};xhr.send(f)};next()}"
    "const drop=$('#drop');['dragenter','dragover'].forEach(e=>drop.addEventListener(e,v=>{v.preventDefault();drop.classList.add('on')}));"
    "['dragleave','drop'].forEach(e=>drop.addEventListener(e,v=>{v.preventDefault();drop.classList.remove('on')}));"
    "drop.addEventListener('drop',e=>uploadFiles(e.dataTransfer.files));"
    "async function refresh(){try{const r=await fetch('/api/state',{cache:'no-store'});if(!r.ok)return;const d=await r.json();"
    "const m=$('#msgs');m.innerHTML=d.messages.length?d.messages.map(x=>'<div class=\"msg\">'+esc(x.text)+'</div>').join(''):'<div class=\"empty\">暂时没有消息</div>';"
    "const s=$('#shares');s.innerHTML=d.shares.length?d.shares.map(x=>'<div class=\"item\"><div class=\"grow\"><div class=\"name\">'+esc(x.name)+'</div><div class=\"meta\">'+fmt(x.size)+'</div></div><a href=\"'+x.url+'\" download>下载</a></div>').join(''):'<div class=\"empty\">手机上点「分享已下载」或「发送文件」后会出现在这里</div>';"
    "}catch(e){}}"
    "function esc(s){return String(s).replace(/[&<>\"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','\"':'&quot;',\"'\":'&#39;'}[c]))}"
    "refresh();setInterval(refresh,2000);"
    "</script></body></html>", dev];
}

@end
