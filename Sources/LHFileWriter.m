#import "LHDownloadInternal.h"
#import <fcntl.h>
#import <unistd.h>
#import <errno.h>

/// 每个任务一个串行队列上的写入器：所有写入按调用顺序执行，
/// close/finish 会先把已排队的写入排空，避免「暂停时丢最后一块」和 fd 复用写错文件。
@implementation LHFileWriter {
    int _fd;
    BOOL _closed;
    dispatch_queue_t _q;
}

- (nullable instancetype)initWithPath:(NSString *)path size:(long long)totalSize {
    if (self = [super init]) {
        _q = dispatch_queue_create("com.xiaoshuai.download.file", DISPATCH_QUEUE_SERIAL);
        _fd = open(path.fileSystemRepresentation, O_WRONLY | O_CREAT, 0644);
        if (_fd < 0) return nil;
        if (totalSize > 0) ftruncate(_fd, (off_t)totalSize);
    }
    return self;
}

- (void)write:(NSData *)data at:(long long)offset {
    if (data.length == 0) return;
    // 调用方会在交接后清空复用同一块 NSMutableData，这里必须取快照
    NSData *payload = [data copy];
    dispatch_async(_q, ^{
        if (self->_closed || self->_fd < 0) return;
        const uint8_t *bytes = payload.bytes;
        long long left = (long long)payload.length;
        long long at = offset;
        while (left > 0) {
            ssize_t wrote = pwrite(self->_fd, bytes, (size_t)left, (off_t)at);
            if (wrote <= 0) {
                if (errno == EINTR) continue;
                break;
            }
            bytes += wrote;
            left -= wrote;
            at += wrote;
        }
    });
}

- (void)truncateTo:(long long)size {
    dispatch_sync(_q, ^{
        if (!self->_closed && self->_fd >= 0) ftruncate(self->_fd, (off_t)size);
    });
}

- (void)close {
    dispatch_sync(_q, ^{
        if (self->_closed) return;
        self->_closed = YES;
        if (self->_fd >= 0) {
            close(self->_fd);
            self->_fd = -1;
        }
    });
}

- (void)finish {
    dispatch_sync(_q, ^{
        if (self->_closed) return;
        self->_closed = YES;
        if (self->_fd >= 0) {
            fsync(self->_fd);
            close(self->_fd);
            self->_fd = -1;
        }
    });
}

- (void)dealloc {
    if (!_closed && _fd >= 0) {
        close(_fd);
        _fd = -1;
    }
}

@end
