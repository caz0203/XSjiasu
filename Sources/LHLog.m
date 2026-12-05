//
//  LHLog.m
//  文件下载助手 — 本地运行日志
//

#import "LHLog.h"
#import <UIKit/UIKit.h>
#import <sys/stat.h>
#import <sys/fcntl.h>
#import <unistd.h>
#import <signal.h>
#import <string.h>
#import <sys/time.h>

static const NSInteger kLHLogMaxBytes = 1200 * 1024;   // 单文件 1.2MB，超出滚动一份 .1
static const NSInteger kLHLogMemLines = 1200;

static int LHLogFD = -1;
static long long LHLogBytes = 0;
static NSString *LHLogFilePath = nil;
static NSString *LHLogDirPath = nil;
static NSMutableArray<NSString *> *LHLogMem = nil;
static NSLock *LHLogMemLock = nil;
static dispatch_queue_t LHLogQueue = NULL;
static BOOL LHLogReady = NO;
/// 信号处理里不能调 NSFileManager，置位后只追加不滚动
static volatile sig_atomic_t LHLogInSignal = 0;

#pragma mark - 底层写入（信号处理里也能用）

static void LHLogOpenFile(void) {
    if (!LHLogFilePath.length) return;
    LHLogFD = open(LHLogFilePath.fileSystemRepresentation, O_WRONLY | O_CREAT | O_APPEND, 0644);
    struct stat st;
    LHLogBytes = (LHLogFD >= 0 && fstat(LHLogFD, &st) == 0) ? (long long)st.st_size : 0;
}

static void LHLogRotate(void) {
    if (LHLogInSignal) return;   // 崩溃现场只保证把最后一行写进去
    if (LHLogFD >= 0) { close(LHLogFD); LHLogFD = -1; }
    NSString *old = [LHLogFilePath stringByAppendingString:@".1"];
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm removeItemAtPath:old error:NULL];
    [fm moveItemAtPath:LHLogFilePath toPath:old error:NULL];
    LHLogOpenFile();
}

static void LHLogWriteRaw(const char *bytes, size_t len) {
    if (LHLogFD < 0 || !bytes || len == 0) return;
    size_t off = 0;
    while (off < len) {
        ssize_t n = write(LHLogFD, bytes + off, len - off);
        if (n <= 0) break;
        off += (size_t)n;
    }
    LHLogBytes += (long long)len;
    if (LHLogBytes > kLHLogMaxBytes) LHLogRotate();
}

static void LHLogWriteNSString(NSString *text) {
    if (!text.length || LHLogFD < 0) return;
    NSData *d = [text dataUsingEncoding:NSUTF8StringEncoding];
    if (d.length) LHLogWriteRaw((const char *)d.bytes, d.length);
}

#pragma mark - 崩溃钩子

static void LHLogUncaughtException(NSException *exception) {
    NSMutableString *s = [NSMutableString string];
    [s appendFormat:@"\n===== 未捕获异常 %@ =====\n", exception.name];
    [s appendFormat:@"原因：%@\n", exception.reason ?: @"(nil)"];
    NSArray<NSString *> *stack = exception.callStackSymbols;
    if (stack.count) [s appendFormat:@"%@\n", [stack componentsJoinedByString:@"\n"]];
    [s appendString:@"===== 异常结束 =====\n"];
    LHLogWriteNSString(s);
    if (LHLogFD >= 0) fsync(LHLogFD);
}

static const char *LHLogSignalText(int sig) {
    switch (sig) {
        case SIGSEGV: return "\n===== 崩溃信号 SIGSEGV（野指针 / 内存越界） =====\n";
        case SIGABRT: return "\n===== 崩溃信号 SIGABRT（断言 / 异常终止） =====\n";
        case SIGBUS:  return "\n===== 崩溃信号 SIGBUS（内存访问错误） =====\n";
        case SIGILL:  return "\n===== 崩溃信号 SIGILL（非法指令） =====\n";
        case SIGFPE:  return "\n===== 崩溃信号 SIGFPE（算术异常） =====\n";
        case SIGPIPE: return "\n===== 崩溃信号 SIGPIPE（管道断开） =====\n";
        default:      return "\n===== 崩溃信号 =====\n";
    }
}

static void LHLogSignalHandler(int sig) {
    LHLogInSignal = 1;
    const char *text = LHLogSignalText(sig);
    LHLogWriteRaw(text, strlen(text));
    if (LHLogFD >= 0) fsync(LHLogFD);
    signal(sig, SIG_DFL);
    raise(sig);
}

#pragma mark - 读取

static NSString *LHLogReadTail(NSUInteger maxBytes) {
    if (!LHLogFilePath.length) return @"";
    NSFileHandle *fh = [NSFileHandle fileHandleForReadingAtPath:LHLogFilePath];
    if (!fh) return @"";
    @try {
        unsigned long long size = [fh seekToEndOfFile];
        unsigned long long from = size > maxBytes ? size - maxBytes : 0;
        [fh seekToFileOffset:from];
        NSData *d = [fh readDataToEndOfFile];
        [fh closeFile];
        NSString *s = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
        if (!s.length) s = [[NSString alloc] initWithData:d encoding:NSISOLatin1StringEncoding];
        return s ?: @"";
    } @catch (NSException *e) {
        return @"";
    }
}

#pragma mark - 实现

@implementation LHLog

+ (void)setup {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        LHLogMem = [NSMutableArray array];
        LHLogMemLock = [NSLock new];
        LHLogQueue = dispatch_queue_create("com.shilian.log", DISPATCH_QUEUE_SERIAL);

        NSArray *dirs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
        NSString *base = dirs.firstObject ?: NSTemporaryDirectory();
        LHLogDirPath = [base stringByAppendingPathComponent:@"logs"];
        [[NSFileManager defaultManager] createDirectoryAtPath:LHLogDirPath
                                  withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:NULL];
        LHLogFilePath = [LHLogDirPath stringByAppendingPathComponent:@"app.log"];

        // 上次是否正常退出：文件尾部有启动横幅但没有退出标记，基本就是崩溃 / 被强杀
        BOOL existed = [[NSFileManager defaultManager] fileExistsAtPath:LHLogFilePath];
        NSString *tail = existed ? LHLogReadTail(4096) : @"";
        BOOL unclean = (tail.length > 0 && [tail containsString:@"--- 启动 ---"] && ![tail containsString:@"--- 退出 ---"]);

        LHLogOpenFile();
        LHLogReady = YES;

        NSSetUncaughtExceptionHandler(&LHLogUncaughtException);
        int signals[] = {SIGSEGV, SIGABRT, SIGBUS, SIGILL, SIGFPE};
        for (size_t i = 0; i < sizeof(signals) / sizeof(signals[0]); i++) {
            signal(signals[i], LHLogSignalHandler);
        }

        [self log:LHLogLevelInfo tag:@"日志" format:@"--- 启动 ---"];
        [self log:LHLogLevelInfo tag:@"日志" format:@"%@", [self environmentSummary]];
        [self log:LHLogLevelInfo tag:@"日志" format:@"日志文件 %@", LHLogFilePath];
        if (unclean) {
            [self log:LHLogLevelWarn tag:@"日志" format:@"上次运行没有正常退出（崩溃或被系统强杀），崩溃信息已记在上一段日志里"];
        }
    });
}

+ (void)markCleanExit {
    if (!LHLogReady) return;
    [self log:LHLogLevelInfo tag:@"日志" format:@"--- 退出 ---"];
    dispatch_sync(LHLogQueue, ^{
        if (LHLogFD >= 0) fsync(LHLogFD);
    });
}

+ (void)log:(LHLogLevel)level tag:(NSString *)tag format:(NSString *)fmt, ... {
    if (!fmt) return;
    va_list ap;
    va_start(ap, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    if (!msg) return;

    NSString *line = [NSString stringWithFormat:@"%@ %@ [%@] %@",
                      [self timestamp], [self markForLevel:level], tag.length ? tag : @"通用", msg];
    if (!LHLogReady) {
#ifdef DEBUG
        NSLog(@"%@", line);
#endif
        return;
    }
    [LHLogMemLock lock];
    [LHLogMem addObject:line];
    if ((NSInteger)LHLogMem.count > kLHLogMemLines) {
        [LHLogMem removeObjectsInRange:NSMakeRange(0, LHLogMem.count - kLHLogMemLines)];
    }
    [LHLogMemLock unlock];

    dispatch_async(LHLogQueue, ^{
        LHLogWriteNSString([line stringByAppendingString:@"\n"]);
    });
}

+ (void)httpTag:(NSString *)tag request:(NSURLRequest *)request response:(NSHTTPURLResponse *)response body:(NSData *)body {
    if (!request) return;
    NSString *method = request.HTTPMethod ?: @"GET";
    NSString *url = request.URL.absoluteString ?: @"";
    NSInteger status = response ? response.statusCode : 0;
    NSMutableString *s = [NSMutableString string];
    [s appendFormat:@"%@ %@", method, [self summaryForURL:url]];
    if (status > 0) [s appendFormat:@" → %ld", (long)status];
    NSDictionary *reqHeaders = request.allHTTPHeaderFields;
    if (reqHeaders.count) [s appendFormat:@"  req{%@}", [self maskedHeaders:reqHeaders]];
    if (response) {
        NSMutableArray<NSString *> *picked = [NSMutableArray array];
        for (NSString *k in @[@"Content-Type", @"Content-Length", @"Content-Range", @"Accept-Ranges", @"Location", @"Retry-After", @"X-Quark-Error", @"Server"]) {
            NSString *v = [response valueForHTTPHeaderField:k];
            if (v.length) [picked addObject:[NSString stringWithFormat:@"%@=%@", k, v]];
        }
        if (picked.count) [s appendFormat:@"  resp{%@}", [picked componentsJoinedByString:@", "]];
    }
    NSString *bodyText = [self snippetFromBody:body];
    if (bodyText.length) [s appendFormat:@"  body{%@}", bodyText];

    LHLogLevel level = (status >= 400) ? LHLogLevelWarn : LHLogLevelDebug;
    [self log:level tag:tag format:@"%@", s];
}

+ (NSString *)snippetFromBody:(NSData *)body {
    if (body.length == 0) return @"";
    NSUInteger len = MIN(body.length, (NSUInteger)600);
    NSData *cut = [body subdataWithRange:NSMakeRange(0, len)];
    NSString *text = [[NSString alloc] initWithData:cut encoding:NSUTF8StringEncoding];
    if (!text.length) text = [[NSString alloc] initWithData:cut encoding:NSISOLatin1StringEncoding];
    if (!text.length) return @"";
    // HTML 错误页只留可读文字
    if ([text containsString:@"<"]) {
        text = [text stringByReplacingOccurrencesOfString:@"<[^>]+>" withString:@" " options:NSRegularExpressionSearch range:NSMakeRange(0, text.length)];
    }
    text = [text stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
    text = [text stringByReplacingOccurrencesOfString:@"\r" withString:@" "];
    text = [text stringByReplacingOccurrencesOfString:@"  " withString:@" "];
    text = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (text.length > 300) text = [[text substringToIndex:300] stringByAppendingString:@"…"];
    return text;
}

+ (NSString *)summaryForURL:(NSString *)url {
    if (!url.length) return @"(空)";
    NSURLComponents *c = [NSURLComponents componentsWithString:url];
    if (!c.host.length) {
        // 非标准 URL（magnet 等）：只留前缀
        return url.length > 60 ? [[url substringToIndex:60] stringByAppendingString:@"…"] : url;
    }
    NSMutableString *s = [NSMutableString stringWithFormat:@"%@://%@%@", c.scheme ?: @"https", c.host, c.path ?: @"/"];
    NSArray<NSURLQueryItem *> *items = c.queryItems;
    if (items.count) {
        NSMutableArray<NSString *> *parts = [NSMutableArray array];
        NSSet *secret = [NSSet setWithObjects:@"sign", @"signature", @"token", @"auth", @"auth_key", @"key", @"secret",
                         @"password", @"passwd", @"pwd", @"ut", @"access_token", @"download_token", @"sig", @"x-sign", nil];
        for (NSURLQueryItem *it in items) {
            NSString *name = it.name ?: @"";
            NSString *v = it.value ?: @"";
            if ([secret containsObject:name.lowercaseString]) {
                [parts addObject:[NSString stringWithFormat:@"%@=***", name]];
            } else if (v.length > 28) {
                [parts addObject:[NSString stringWithFormat:@"%@=%@…", name, [v substringToIndex:28]]];
            } else {
                [parts addObject:[NSString stringWithFormat:@"%@=%@", name, v]];
            }
        }
        [s appendFormat:@"?%@", [parts componentsJoinedByString:@"&"]];
    }
    return s;
}

+ (NSString *)maskedHeaders:(NSDictionary<NSString *, NSString *> *)headers {
    if (headers.count == 0) return @"";
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    NSSet *secret = [NSSet setWithObjects:@"cookie", @"set-cookie", @"authorization", @"x-token", @"token", @"x-sign", @"x-auth", nil];
    for (NSString *k in headers) {
        NSString *v = headers[k] ?: @"";
        if ([secret containsObject:k.lowercaseString]) {
            [parts addObject:[NSString stringWithFormat:@"%@=***%luB", k, (unsigned long)v.length]];
        } else if ([k.lowercaseString isEqualToString:@"user-agent"]) {
            NSString *ua = v.length > 90 ? [[v substringToIndex:90] stringByAppendingString:@"…"] : v;
            [parts addObject:[NSString stringWithFormat:@"UA=%@", ua]];
        } else if (v.length > 60) {
            [parts addObject:[NSString stringWithFormat:@"%@=%@…", k, [v substringToIndex:60]]];
        } else {
            [parts addObject:[NSString stringWithFormat:@"%@=%@", k, v]];
        }
    }
    return [parts componentsJoinedByString:@", "];
}

+ (NSArray<NSString *> *)tailLines:(NSInteger)maxLines {
    NSString *text = [self tailText:maxLines];
    if (!text.length) return @[];
    NSArray<NSString *> *all = [text componentsSeparatedByString:@"\n"];
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    for (NSString *l in all) if (l.length) [out addObject:l];
    if (maxLines > 0 && (NSInteger)out.count > maxLines) {
        return [out subarrayWithRange:NSMakeRange(out.count - maxLines, maxLines)];
    }
    return out;
}

+ (NSString *)tailText:(NSInteger)maxLines {
    NSString *disk = LHLogReadTail(360 * 1024);
    if (disk.length) return disk;
    [LHLogMemLock lock];
    NSArray *copy = [LHLogMem copy];
    [LHLogMemLock unlock];
    NSInteger from = (maxLines > 0 && (NSInteger)copy.count > maxLines) ? copy.count - maxLines : 0;
    return [[copy subarrayWithRange:NSMakeRange(from, copy.count - from)] componentsJoinedByString:@"\n"];
}

+ (NSString *)reportText {
    NSMutableString *s = [NSMutableString string];
    [s appendString:@"===== 文件下载助手 · 运行日志 =====\n"];
    [s appendFormat:@"%@\n", [self environmentSummary]];
    [s appendFormat:@"导出时间：%@\n", [self fullTimestamp]];
    [s appendFormat:@"日志大小：%@\n", [self sizeText]];
    [s appendString:@"\n（日志仅保存在本机，不含账号密码；Cookie / 签名已打码）\n"];
    [s appendString:@"\n---------- 日志正文 ----------\n"];
    NSString *text = LHLogReadTail(600 * 1024);
    if (!text.length) text = [self tailText:0];
    [s appendString:text.length ? text : @"（暂无日志）\n"];
    return s;
}

+ (NSInteger)recentErrorCount {
    NSString *text = LHLogReadTail(240 * 1024);
    if (!text.length) text = [self tailText:0];
    if (!text.length) return 0;
    NSInteger n = 0;
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        if ([line containsString:@" E ["]) n++;
    }
    return n;
}

+ (NSString *)sizeText {
    long long bytes = 0;
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *p in @[LHLogFilePath ?: @"", [LHLogFilePath ?: @"" stringByAppendingString:@".1"]]) {
        if (!p.length) continue;
        NSDictionary *attr = [fm attributesOfItemAtPath:p error:NULL];
        bytes += [attr[NSFileSize] longLongValue];
    }
    if (bytes < 1024) return [NSString stringWithFormat:@"%lld B", bytes];
    if (bytes < 1024 * 1024) return [NSString stringWithFormat:@"%.0f KB", bytes / 1024.0];
    return [NSString stringWithFormat:@"%.1f MB", bytes / 1024.0 / 1024.0];
}

+ (NSString *)filePath { return LHLogFilePath ?: @""; }

+ (void)clear {
    // 同步删：界面紧接着就会刷新，异步删会读到旧内容
    dispatch_sync(LHLogQueue, ^{
        if (LHLogFD >= 0) { close(LHLogFD); LHLogFD = -1; }
        [[NSFileManager defaultManager] removeItemAtPath:LHLogFilePath error:NULL];
        [[NSFileManager defaultManager] removeItemAtPath:[LHLogFilePath stringByAppendingString:@".1"] error:NULL];
        LHLogOpenFile();
    });
    [LHLogMemLock lock];
    [LHLogMem removeAllObjects];
    [LHLogMemLock unlock];
    [self log:LHLogLevelInfo tag:@"日志" format:@"日志已清空"];
}

+ (void)flush {
    dispatch_sync(LHLogQueue, ^{
        if (LHLogFD >= 0) fsync(LHLogFD);
    });
}

#pragma mark - 辅助

+ (NSString *)timestamp {
    // NSDateFormatter 不是线程安全的，日志又来自任意线程，这里直接用 strftime
    struct timeval tv;
    gettimeofday(&tv, NULL);
    struct tm tmv;
    localtime_r(&tv.tv_sec, &tmv);
    char buf[32] = {0};
    strftime(buf, sizeof(buf), "%m-%d %H:%M:%S", &tmv);
    return [NSString stringWithFormat:@"%s.%03d", buf, (int)(tv.tv_usec / 1000)];
}

+ (NSString *)fullTimestamp {
    time_t now = time(NULL);
    struct tm tmv;
    localtime_r(&now, &tmv);
    char buf[32] = {0};
    strftime(buf, sizeof(buf), "%Y-%m-%d %H:%M:%S", &tmv);
    return [NSString stringWithUTF8String:buf];
}

+ (NSString *)markForLevel:(LHLogLevel)level {
    switch (level) {
        case LHLogLevelDebug: return @"D";
        case LHLogLevelInfo:  return @"I";
        case LHLogLevelWarn:  return @"W";
        case LHLogLevelError: return @"E";
    }
    return @"I";
}

+ (NSString *)environmentSummary {
    NSDictionary *info = [NSBundle mainBundle].infoDictionary;
    NSString *ver = info[@"CFBundleShortVersionString"] ?: @"?";
    NSString *build = info[@"CFBundleVersion"] ?: @"?";
    UIDevice *d = [UIDevice currentDevice];
    CGRect screen = [UIScreen mainScreen].bounds;
    unsigned long long mem = [NSProcessInfo processInfo].physicalMemory;
    return [NSString stringWithFormat:@"版本 %@ (%@) · %@ %@ · %@ · 屏幕 %.0f×%.0f · 内存 %.1fGB · %@",
            ver, build, d.systemName, d.systemVersion, d.model,
            screen.size.width, screen.size.height,
            mem / 1024.0 / 1024.0 / 1024.0,
            NSLocale.preferredLanguages.firstObject ?: @"zh"];
}

@end
