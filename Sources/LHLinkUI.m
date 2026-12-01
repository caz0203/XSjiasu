//
//  LHLinkUI.m
//  设备互联页面：开关、二维码、分享、收件箱、扫码
//

#import "LHLinkUI.h"
#import "LHLinkServer.h"
#import "LHUI.h"
#import <AVFoundation/AVFoundation.h>
#import <CoreImage/CoreImage.h>
#import <QuickLook/QuickLook.h>
#import <objc/runtime.h>

#pragma mark - 小工具

static UILabel *LHLinkLabel(NSString *text, CGFloat size, UIFontWeight weight, UIColor *color) {
    UILabel *l = [LHTheme label:text font:[LHTheme f:size w:weight] color:color];
    l.numberOfLines = 0;
    return l;
}

static UIView *LHLinkCard(void) {
    UIView *v = [UIView new];
    v.backgroundColor = [LHTheme glassSurface];
    v.layer.cornerRadius = 18;
    v.layer.cornerCurve = kCACornerCurveContinuous;
    v.layer.borderWidth = 0.5;
    v.layer.borderColor = [[LHTheme line] CGColor];
    return v;
}

static NSString *LHLinkSizeText(long long size) {
    if (size <= 0) return @"0 B";
    double n = (double)size;
    NSArray *units = @[@"B", @"KB", @"MB", @"GB"];
    NSInteger i = 0;
    while (n >= 1024 && i < units.count - 1) { n /= 1024; i++; }
    return [NSString stringWithFormat:(i == 0 ? @"%.0f %@" : @"%.1f %@"), n, units[i]];
}

static NSString *LHLinkTimeText(NSTimeInterval t) {
    if (t <= 0) return @"";
    NSDate *date = [NSDate dateWithTimeIntervalSince1970:t];
    NSDateFormatter *f = [NSDateFormatter new];
    f.dateFormat = [[NSCalendar currentCalendar] isDateInToday:date] ? @"HH:mm" : @"MM-dd HH:mm";
    return [f stringFromDate:date];
}

static NSString *LHLinkClientName(NSString *agent) {
    NSString *a = agent.lowercaseString ?: @"";
    NSString *sys = @"浏览器";
    if ([a containsString:@"iphone"] || [a containsString:@"ipad"]) sys = @"Safari · iOS";
    else if ([a containsString:@"macintosh"] || [a containsString:@"mac os"]) sys = @"Safari · Mac";
    else if ([a containsString:@"windows"]) sys = @"浏览器 · Windows";
    else if ([a containsString:@"android"]) sys = @"浏览器 · Android";
    else if ([a containsString:@"edg"]) sys = @"Edge";
    else if ([a containsString:@"chrome"]) sys = @"Chrome";
    else if ([a containsString:@"firefox"]) sys = @"Firefox";
    return sys;
}

static UIImage *LHLinkQRCode(NSString *text, CGFloat side) {
    if (text.length == 0) return nil;
    CIFilter *filter = [CIFilter filterWithName:@"CIQRCodeGenerator"];
    [filter setValue:[text dataUsingEncoding:NSUTF8StringEncoding] forKey:@"inputMessage"];
    [filter setValue:@"M" forKey:@"inputCorrectionLevel"];
    CIImage *image = filter.outputImage;
    if (!image) return nil;
    CGFloat scale = side / image.extent.size.width;
    CIImage *scaled = [image imageByApplyingTransform:CGAffineTransformMakeScale(scale, scale)];
    CIContext *ctx = [CIContext contextWithOptions:nil];
    CGImageRef cg = [ctx createCGImage:scaled fromRect:scaled.extent];
    if (!cg) return nil;
    UIImage *result = [UIImage imageWithCGImage:cg];
    CGImageRelease(cg);
    return result;
}

static NSString *LHLinkSymbolName(NSString *symbol) {
    return symbol.length ? symbol : @"doc";
}

#pragma mark - 二维码大图

@interface LHQRCodeViewController : UIViewController
- (instancetype)initWithText:(NSString *)text title:(NSString *)title;
@end

@interface LHQRCodeViewController ()
@property (nonatomic, copy) NSString *text;
@property (nonatomic, copy) NSString *titleText;
@end

@implementation LHQRCodeViewController

- (instancetype)initWithText:(NSString *)text title:(NSString *)title {
    if ((self = [super init])) {
        _text = text ?: @"";
        _titleText = title ?: @"扫码连接";
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [LHTheme bg];

    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    close.translatesAutoresizingMaskIntoConstraints = NO;
    [close setImage:[LHTheme symbol:@"xmark" size:14 color:[LHTheme textDim]] forState:UIControlStateNormal];
    close.backgroundColor = [LHTheme fill];
    close.layer.cornerRadius = 17;
    [close addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:close];

    UILabel *title = LHLinkLabel(self.titleText, 19, UIFontWeightBold, [LHTheme text]);
    title.textAlignment = NSTextAlignmentCenter;
    title.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:title];

    UIView *qrBox = [UIView new];
    qrBox.backgroundColor = UIColor.whiteColor;
    qrBox.layer.cornerRadius = 18;
    qrBox.layer.cornerCurve = kCACornerCurveContinuous;
    qrBox.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:qrBox];

    UIImageView *qr = [[UIImageView alloc] initWithImage:LHLinkQRCode(self.text, 230)];
    qr.contentMode = UIViewContentModeScaleAspectFit;
    qr.translatesAutoresizingMaskIntoConstraints = NO;
    [qrBox addSubview:qr];

    UILabel *link = LHLinkLabel(self.text, 12, UIFontWeightRegular, [LHTheme textDim]);
    link.textAlignment = NSTextAlignmentCenter;
    link.lineBreakMode = NSLineBreakByCharWrapping;
    link.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:link];

    UIButton *copy = [UIButton buttonWithType:UIButtonTypeSystem];
    copy.translatesAutoresizingMaskIntoConstraints = NO;
    [copy setTitle:@"复制地址" forState:UIControlStateNormal];
    [copy setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    copy.titleLabel.font = [LHTheme f:15 w:UIFontWeightSemibold];
    copy.backgroundColor = [LHTheme accent];
    copy.layer.cornerRadius = 14;
    [copy addTarget:self action:@selector(copyTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:copy];

    [NSLayoutConstraint activateConstraints:@[
        [close.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:10],
        [close.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-18],
        [close.widthAnchor constraintEqualToConstant:34],
        [close.heightAnchor constraintEqualToConstant:34],

        [title.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:26],
        [title.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:28],
        [title.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-28],

        [qrBox.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:20],
        [qrBox.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [qrBox.widthAnchor constraintEqualToConstant:260],
        [qrBox.heightAnchor constraintEqualToConstant:260],

        [qr.widthAnchor constraintEqualToConstant:230],
        [qr.heightAnchor constraintEqualToConstant:230],
        [qr.centerXAnchor constraintEqualToAnchor:qrBox.centerXAnchor],
        [qr.centerYAnchor constraintEqualToAnchor:qrBox.centerYAnchor],

        [link.topAnchor constraintEqualToAnchor:qrBox.bottomAnchor constant:16],
        [link.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:28],
        [link.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-28],

        [copy.topAnchor constraintEqualToAnchor:link.bottomAnchor constant:20],
        [copy.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [copy.widthAnchor constraintEqualToConstant:170],
        [copy.heightAnchor constraintEqualToConstant:46]
    ]];
}

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)copyTapped {
    UIPasteboard.generalPasteboard.string = self.text;
    [LHTools haptic];
    [LHTools toast:@"已复制地址"];
}

@end

#pragma mark - 扫码

@interface LHScanViewController : UIViewController <AVCaptureMetadataOutputObjectsDelegate>
@property (nonatomic, copy, nullable) void (^onCode)(NSString *code);
@property (nonatomic, strong) AVCaptureSession *session;
@property (nonatomic, strong) AVCaptureVideoPreviewLayer *preview;
@property (nonatomic, assign) BOOL handled;
@end

@implementation LHScanViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;
    self.session = [AVCaptureSession new];
    self.session.sessionPreset = AVCaptureSessionPresetHigh;

    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    close.translatesAutoresizingMaskIntoConstraints = NO;
    [close setImage:[LHTheme symbol:@"xmark" size:15 color:UIColor.whiteColor] forState:UIControlStateNormal];
    close.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
    close.layer.cornerRadius = 18;
    [close addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:close];

    UILabel *tip = LHLinkLabel(@"把取景框对准电脑上的二维码", 13, UIFontWeightMedium, UIColor.whiteColor);
    tip.textAlignment = NSTextAlignmentCenter;
    tip.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:tip];

    [NSLayoutConstraint activateConstraints:@[
        [close.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:12],
        [close.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:18],
        [close.widthAnchor constraintEqualToConstant:36],
        [close.heightAnchor constraintEqualToConstant:36],
        [tip.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-36],
        [tip.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:24],
        [tip.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-24]
    ]];

    [self requestCamera];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    self.preview.frame = self.view.bounds;

    CGFloat side = MIN(self.view.bounds.size.width - 80, 240);
    CGFloat y = CGRectGetMidY(self.view.bounds) - side / 2;
    CGFloat x = (self.view.bounds.size.width - side) / 2;
    UIView *frameView = [self.view viewWithTag:901];
    if (!frameView) {
        frameView = [UIView new];
        frameView.tag = 901;
        frameView.backgroundColor = UIColor.clearColor;
        frameView.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.92].CGColor;
        frameView.layer.borderWidth = 2;
        frameView.layer.cornerRadius = 18;
        frameView.userInteractionEnabled = NO;
        [self.view addSubview:frameView];
    }
    // 旋转或 iPad 上重排时取景框跟着走，不能只算一次
    frameView.frame = CGRectMake(x, y, side, side);
}

- (void)requestCamera {
    __weak typeof(self) weakSelf = self;
    [AVCaptureDevice requestAccessForMediaType:AVMediaTypeVideo completionHandler:^(BOOL granted) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            if (!granted) {
                [LHTools toast:@"没有相机权限，去系统设置里打开"];
                [self dismissViewControllerAnimated:YES completion:nil];
                return;
            }
            [self startSession];
        });
    }];
}

- (void)startSession {
    NSError *error = nil;
    AVCaptureDevice *device = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
    if (!device) {
        [LHTools toast:@"这台设备没有可用的相机"];
        [self closeTapped];
        return;
    }
    AVCaptureDeviceInput *input = [AVCaptureDeviceInput deviceInputWithDevice:device error:&error];
    if (!input || error) {
        [LHTools toast:@"相机打不开"];
        [self closeTapped];
        return;
    }
    if ([self.session canAddInput:input]) [self.session addInput:input];

    AVCaptureMetadataOutput *output = [AVCaptureMetadataOutput new];
    if ([self.session canAddOutput:output]) {
        [self.session addOutput:output];
        [output setMetadataObjectsDelegate:self queue:dispatch_get_main_queue()];
        output.metadataObjectTypes = @[AVMetadataObjectTypeQRCode, AVMetadataObjectTypeEAN13Code, AVMetadataObjectTypeCode128Code];
    }

    self.preview = [AVCaptureVideoPreviewLayer layerWithSession:self.session];
    self.preview.videoGravity = AVLayerVideoGravityResizeAspectFill;
    self.preview.frame = self.view.bounds;
    if ([self.preview.connection isVideoOrientationSupported]) {
        self.preview.connection.videoOrientation = AVCaptureVideoOrientationPortrait;
    }
    [self.view.layer insertSublayer:self.preview atIndex:0];

    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        [self.session startRunning];
    });
}

- (void)captureOutput:(AVCaptureOutput *)output
    didOutputMetadataObjects:(NSArray<AVMetadataObject *> *)metadataObjects
              fromConnection:(AVCaptureConnection *)connection {
    if (self.handled) return;
    for (AVMetadataObject *obj in metadataObjects) {
        if (![obj isKindOfClass:AVMetadataMachineReadableCodeObject.class]) continue;
        NSString *code = ((AVMetadataMachineReadableCodeObject *)obj).stringValue;
        if (code.length == 0) continue;
        self.handled = YES;
        [self.session stopRunning];
        void (^cb)(NSString *) = self.onCode;
        [self dismissViewControllerAnimated:YES completion:^{ if (cb) cb(code); }];
        return;
    }
}

- (void)closeTapped {
    [self.session stopRunning];
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end

#pragma mark - 互联页

@interface LHLinkViewController () <UIDocumentPickerDelegate, QLPreviewControllerDataSource>
@property (nonatomic, strong) UIScrollView *scroll;
@property (nonatomic, strong) UIStackView *stack;
@property (nonatomic, strong) LHLinkServer *server;
@property (nonatomic, assign) NSInteger segment;
@property (nonatomic, strong) NSArray<UIButton *> *segmentButtons;
@property (nonatomic, strong) UIView *segmentIndicator;
@property (nonatomic, strong) UIView *segmentBox;
@property (nonatomic, strong) NSURL *previewURL;
@property (nonatomic, assign) BOOL pickingFolder;
@end

@implementation LHLinkViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"设备互联";
    self.view.backgroundColor = [LHTheme bg];
    self.server = [LHLinkServer shared];
    self.segment = 0;

    self.scroll = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    self.scroll.alwaysBounceVertical = YES;
    self.scroll.showsVerticalScrollIndicator = NO;
    self.scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.scroll];

    self.stack = [[UIStackView alloc] init];
    self.stack.axis = UILayoutConstraintAxisVertical;
    self.stack.spacing = 12;
    self.stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.scroll addSubview:self.stack];

    [LHUIStyle pinColumnInScroll:self.stack scroll:self.scroll inset:16];
    [NSLayoutConstraint activateConstraints:@[
        [self.scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [self.stack.topAnchor constraintEqualToAnchor:self.scroll.contentLayoutGuide.topAnchor constant:12],
        [self.stack.bottomAnchor constraintEqualToAnchor:self.scroll.contentLayoutGuide.bottomAnchor constant:-30]
    ]];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(rebuild)
                                                 name:UIApplicationDidBecomeActiveNotification
                                               object:nil];

    [self rebuild];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    __weak typeof(self) weakSelf = self;
    self.server.onChange = ^{
        __strong typeof(weakSelf) self = weakSelf;
        [self rebuild];
    };
    [self rebuild];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    self.server.onChange = nil;
}

#pragma mark 组装

- (void)rebuild {
    for (UIView *v in self.stack.arrangedSubviews) {
        [self.stack removeArrangedSubview:v];
        [v removeFromSuperview];
    }

    UIView *hero = [self heroCard];
    [self.stack addArrangedSubview:hero];
    [self.stack setCustomSpacing:14 afterView:hero];

    UIView *row1 = [self gridRow:@[
        @{@"symbol": @"paperplane", @"title": @"发送文件", @"sub": @"选文件发给电脑", @"action": @"pickFiles"},
        @{@"symbol": @"folder", @"title": @"发送文件夹", @"sub": @"整个文件夹一起发", @"action": @"pickFolder"}
    ]];
    UIView *row2 = [self gridRow:@[
        @{@"symbol": @"arrow.down.circle", @"title": @"分享已下载", @"sub": @"从下载目录里挑", @"action": @"pickDownloaded"},
        @{@"symbol": @"text.bubble", @"title": @"发送消息", @"sub": @"文字和链接都能发", @"action": @"composeMessage"}
    ]];
    [self.stack addArrangedSubview:row1];
    [self.stack addArrangedSubview:row2];

    UIView *entries = [self entryCard];
    [self.stack setCustomSpacing:14 afterView:row2];
    [self.stack addArrangedSubview:entries];
    [self.stack setCustomSpacing:16 afterView:entries];

    UIView *segment = [self segmentBar];
    [self.stack addArrangedSubview:segment];
    [self.stack setCustomSpacing:8 afterView:segment];

    [self.stack addArrangedSubview:[self listCard]];
}

- (UIView *)heroCard {
    UIView *card = LHLinkCard();
    UIStackView *v = [[UIStackView alloc] init];
    v.axis = UILayoutConstraintAxisVertical;
    v.alignment = UIStackViewAlignmentFill;
    v.spacing = 12;
    v.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:v];
    [NSLayoutConstraint activateConstraints:@[
        [v.topAnchor constraintEqualToAnchor:card.topAnchor constant:20],
        [v.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:18],
        [v.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-18],
        [v.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-18]
    ]];

    if (!self.server.running) {
        UIImageView *icon = [[UIImageView alloc] initWithImage:[LHTheme symbol:@"laptopcomputer.and.iphone" size:34 color:[LHTheme accent]]];
        icon.contentMode = UIViewContentModeScaleAspectFit;
        icon.translatesAutoresizingMaskIntoConstraints = NO;
        UIView *iconBox = [UIView new];
        iconBox.backgroundColor = [[LHTheme accent] colorWithAlphaComponent:0.10];
        iconBox.layer.cornerRadius = 18;
        iconBox.translatesAutoresizingMaskIntoConstraints = NO;
        [iconBox addSubview:icon];
        [NSLayoutConstraint activateConstraints:@[
            [iconBox.widthAnchor constraintEqualToConstant:64],
            [iconBox.heightAnchor constraintEqualToConstant:64],
            [icon.centerXAnchor constraintEqualToAnchor:iconBox.centerXAnchor],
            [icon.centerYAnchor constraintEqualToAnchor:iconBox.centerYAnchor]
        ]];
        UIView *iconWrap = [UIView new];
        [iconWrap addSubview:iconBox];
        iconBox.translatesAutoresizingMaskIntoConstraints = NO;
        [NSLayoutConstraint activateConstraints:@[
            [iconBox.centerXAnchor constraintEqualToAnchor:iconWrap.centerXAnchor],
            [iconBox.topAnchor constraintEqualToAnchor:iconWrap.topAnchor],
            [iconBox.bottomAnchor constraintEqualToAnchor:iconWrap.bottomAnchor]
        ]];
        [v addArrangedSubview:iconWrap];

        UILabel *title = LHLinkLabel(@"手机和电脑，连在一起", 19, UIFontWeightBold, [LHTheme text]);
        title.textAlignment = NSTextAlignmentCenter;
        [v addArrangedSubview:title];

        UILabel *sub = LHLinkLabel(@"两台设备连接同一 Wi-Fi，开启后即可互传文字、链接和文件。",
                                   12.5, UIFontWeightRegular, [LHTheme textDim]);
        sub.textAlignment = NSTextAlignmentCenter;
        [v addArrangedSubview:sub];
        [v setCustomSpacing:16 afterView:sub];

        UIButton *start = [self filledButton:@"开启设备互联" symbol:@"wifi" action:@selector(startTapped)];
        [v addArrangedSubview:start];
        [v addArrangedSubview:[self ghostButton:@"扫码连接" symbol:@"qrcode.viewfinder" action:@selector(scanTapped)]];
    } else {
        NSString *address = [self.server address];
        NSInteger clients = self.server.clients.count;

        UIView *status = [UIView new];
        UIView *dot = [UIView new];
        dot.backgroundColor = [LHTheme hex:0x34C759];
        dot.layer.cornerRadius = 4;
        dot.translatesAutoresizingMaskIntoConstraints = NO;
        [status addSubview:dot];
        UILabel *on = LHLinkLabel(@"已开启", 13, UIFontWeightSemibold, [LHTheme text]);
        on.translatesAutoresizingMaskIntoConstraints = NO;
        [status addSubview:on];
        UILabel *count = LHLinkLabel(clients > 0 ? [NSString stringWithFormat:@"%ld 台设备在线", (long)clients] : @"等待设备连接",
                                     11, UIFontWeightRegular, [LHTheme textFaint]);
        count.textAlignment = NSTextAlignmentRight;
        count.translatesAutoresizingMaskIntoConstraints = NO;
        [status addSubview:count];
        [NSLayoutConstraint activateConstraints:@[
            [dot.leadingAnchor constraintEqualToAnchor:status.leadingAnchor],
            [dot.centerYAnchor constraintEqualToAnchor:status.centerYAnchor],
            [dot.widthAnchor constraintEqualToConstant:8],
            [dot.heightAnchor constraintEqualToConstant:8],
            [on.leadingAnchor constraintEqualToAnchor:dot.trailingAnchor constant:7],
            [on.centerYAnchor constraintEqualToAnchor:dot.centerYAnchor],
            [count.trailingAnchor constraintEqualToAnchor:status.trailingAnchor],
            [count.centerYAnchor constraintEqualToAnchor:status.centerYAnchor],
            [status.heightAnchor constraintEqualToConstant:20]
        ]];
        [v addArrangedSubview:status];

        UIView *addrRow = [UIView new];
        UILabel *addr = LHLinkLabel(address ?: @"先连上 Wi-Fi", 15.5, UIFontWeightSemibold,
                                    address ? [LHTheme accent] : [LHTheme warn]);
        addr.lineBreakMode = NSLineBreakByTruncatingMiddle;
        addr.translatesAutoresizingMaskIntoConstraints = NO;
        [addrRow addSubview:addr];
        UIButton *copy = [UIButton buttonWithType:UIButtonTypeSystem];
        copy.translatesAutoresizingMaskIntoConstraints = NO;
        [copy setImage:[LHTheme symbol:@"doc.on.doc" size:14 color:[LHTheme accent]] forState:UIControlStateNormal];
        copy.backgroundColor = [[LHTheme accent] colorWithAlphaComponent:0.10];
        copy.layer.cornerRadius = 16;
        [copy addTarget:self action:@selector(copyAddressTapped) forControlEvents:UIControlEventTouchUpInside];
        [addrRow addSubview:copy];
        [NSLayoutConstraint activateConstraints:@[
            [addr.leadingAnchor constraintEqualToAnchor:addrRow.leadingAnchor],
            [addr.centerYAnchor constraintEqualToAnchor:addrRow.centerYAnchor],
            [addr.trailingAnchor constraintLessThanOrEqualToAnchor:copy.leadingAnchor constant:-8],
            [copy.trailingAnchor constraintEqualToAnchor:addrRow.trailingAnchor],
            [copy.centerYAnchor constraintEqualToAnchor:addrRow.centerYAnchor],
            [copy.widthAnchor constraintEqualToConstant:32],
            [copy.heightAnchor constraintEqualToConstant:32],
            [addrRow.heightAnchor constraintGreaterThanOrEqualToConstant:36]
        ]];
        [v addArrangedSubview:addrRow];

        UIImageView *qr = [[UIImageView alloc] initWithImage:LHLinkQRCode(address, 132)];
        qr.backgroundColor = UIColor.whiteColor;
        qr.layer.cornerRadius = 12;
        qr.layer.cornerCurve = kCACornerCurveContinuous;
        qr.contentMode = UIViewContentModeScaleAspectFit;
        qr.clipsToBounds = YES;
        qr.userInteractionEnabled = YES;
        qr.translatesAutoresizingMaskIntoConstraints = NO;
        [qr addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(qrTapped)]];
        UIView *qrWrap = [UIView new];
        [qrWrap addSubview:qr];
        [NSLayoutConstraint activateConstraints:@[
            [qr.widthAnchor constraintEqualToConstant:144],
            [qr.heightAnchor constraintEqualToConstant:144],
            [qr.centerXAnchor constraintEqualToAnchor:qrWrap.centerXAnchor],
            [qr.topAnchor constraintEqualToAnchor:qrWrap.topAnchor],
            [qr.bottomAnchor constraintEqualToAnchor:qrWrap.bottomAnchor]
        ]];
        [v addArrangedSubview:qrWrap];

        UILabel *tip = LHLinkLabel(@"电脑连同一个 Wi-Fi，浏览器打开上面的地址，或直接扫这个码。",
                                   11.5, UIFontWeightRegular, [LHTheme textFaint]);
        tip.textAlignment = NSTextAlignmentCenter;
        [v addArrangedSubview:tip];
        [v setCustomSpacing:16 afterView:tip];

        [v addArrangedSubview:[self ghostButton:@"关闭互联" symbol:@"power" action:@selector(stopTapped)]];
    }
    return card;
}

- (UIButton *)filledButton:(NSString *)title symbol:(NSString *)symbol action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:title forState:UIControlStateNormal];
    [b setImage:[LHTheme symbol:symbol size:15 color:UIColor.whiteColor] forState:UIControlStateNormal];
    [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    b.titleLabel.font = [LHTheme f:15 w:UIFontWeightSemibold];
    b.backgroundColor = [LHTheme accent];
    b.layer.cornerRadius = 14;
    b.layer.cornerCurve = kCACornerCurveContinuous;
    b.tintColor = UIColor.whiteColor;
    b.imageEdgeInsets = UIEdgeInsetsMake(0, -4, 0, 4);
    b.titleEdgeInsets = UIEdgeInsetsMake(0, 4, 0, -4);
    [b.heightAnchor constraintEqualToConstant:46].active = YES;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (UIButton *)ghostButton:(NSString *)title symbol:(NSString *)symbol action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:title forState:UIControlStateNormal];
    [b setImage:[LHTheme symbol:symbol size:15 color:[LHTheme text]] forState:UIControlStateNormal];
    [b setTitleColor:[LHTheme text] forState:UIControlStateNormal];
    b.titleLabel.font = [LHTheme f:15 w:UIFontWeightSemibold];
    b.backgroundColor = [LHTheme fill];
    b.layer.cornerRadius = 14;
    b.layer.cornerCurve = kCACornerCurveContinuous;
    b.layer.borderWidth = 0.6;
    b.layer.borderColor = [[LHTheme line] CGColor];
    b.tintColor = [LHTheme text];
    b.imageEdgeInsets = UIEdgeInsetsMake(0, -4, 0, 4);
    b.titleEdgeInsets = UIEdgeInsetsMake(0, 4, 0, -4);
    [b.heightAnchor constraintEqualToConstant:46].active = YES;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (UIView *)gridRow:(NSArray<NSDictionary *> *)items {
    UIStackView *row = [[UIStackView alloc] init];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.spacing = 10;
    row.distribution = UIStackViewDistributionFillEqually;
    for (NSDictionary *d in items) {
        [row addArrangedSubview:[self tile:d[@"symbol"] title:d[@"title"] subtitle:d[@"sub"]
                                   action:NSSelectorFromString(d[@"action"])]];
    }
    return row;
}

- (UIControl *)tile:(NSString *)symbol title:(NSString *)title subtitle:(NSString *)sub action:(SEL)action {
    UIControl *c = [UIControl new];
    c.backgroundColor = [LHTheme glassSurface];
    c.layer.cornerRadius = 16;
    c.layer.cornerCurve = kCACornerCurveContinuous;
    c.layer.borderWidth = 0.5;
    c.layer.borderColor = [[LHTheme line] CGColor];
    [c.heightAnchor constraintEqualToConstant:92].active = YES;
    [c addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];

    UIImageView *icon = [[UIImageView alloc] initWithImage:[LHTheme symbol:symbol size:18 color:[LHTheme accent]]];
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    icon.contentMode = UIViewContentModeScaleAspectFit;
    icon.userInteractionEnabled = NO;
    [c addSubview:icon];

    UILabel *t = LHLinkLabel(title, 13.5, UIFontWeightSemibold, [LHTheme text]);
    t.numberOfLines = 1;
    t.translatesAutoresizingMaskIntoConstraints = NO;
    t.userInteractionEnabled = NO;
    [c addSubview:t];

    UILabel *s = LHLinkLabel(sub, 10.5, UIFontWeightRegular, [LHTheme textFaint]);
    s.numberOfLines = 1;
    s.translatesAutoresizingMaskIntoConstraints = NO;
    s.userInteractionEnabled = NO;
    [c addSubview:s];

    [NSLayoutConstraint activateConstraints:@[
        [icon.leadingAnchor constraintEqualToAnchor:c.leadingAnchor constant:14],
        [icon.topAnchor constraintEqualToAnchor:c.topAnchor constant:15],
        [icon.widthAnchor constraintEqualToConstant:22],
        [icon.heightAnchor constraintEqualToConstant:22],
        [t.leadingAnchor constraintEqualToAnchor:c.leadingAnchor constant:14],
        [t.trailingAnchor constraintEqualToAnchor:c.trailingAnchor constant:-12],
        [t.topAnchor constraintEqualToAnchor:icon.bottomAnchor constant:8],
        [s.leadingAnchor constraintEqualToAnchor:t.leadingAnchor],
        [s.trailingAnchor constraintEqualToAnchor:c.trailingAnchor constant:-12],
        [s.topAnchor constraintEqualToAnchor:t.bottomAnchor constant:3]
    ]];
    return c;
}

- (UIView *)entryCard {
    UIView *card = LHLinkCard();
    UIStackView *v = [[UIStackView alloc] init];
    v.axis = UILayoutConstraintAxisVertical;
    v.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:v];
    [NSLayoutConstraint activateConstraints:@[
        [v.topAnchor constraintEqualToAnchor:card.topAnchor constant:4],
        [v.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:4],
        [v.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-4],
        [v.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-4]
    ]];

    NSArray *rows = @[
        @{@"symbol": @"qrcode.viewfinder", @"title": @"扫二维码连接", @"action": @"scanTapped"},
        @{@"symbol": @"keyboard", @"title": @"输入设备地址", @"action": @"inputAddressTapped"},
        @{@"symbol": @"link", @"title": @"打开分享链接", @"action": @"openShareTapped"}
    ];
    for (NSInteger i = 0; i < (NSInteger)rows.count; i++) {
        NSDictionary *d = rows[i];
        UIControl *row = [UIControl new];
        [row addTarget:self action:NSSelectorFromString(d[@"action"]) forControlEvents:UIControlEventTouchUpInside];
        [row.heightAnchor constraintEqualToConstant:46].active = YES;

        UIImageView *icon = [[UIImageView alloc] initWithImage:[LHTheme symbol:d[@"symbol"] size:16 color:[LHTheme textDim]]];
        icon.translatesAutoresizingMaskIntoConstraints = NO;
        icon.userInteractionEnabled = NO;
        [row addSubview:icon];

        UILabel *t = LHLinkLabel(d[@"title"], 13.5, UIFontWeightMedium, [LHTheme text]);
        t.translatesAutoresizingMaskIntoConstraints = NO;
        t.userInteractionEnabled = NO;
        [row addSubview:t];

        UIImageView *chev = [[UIImageView alloc] initWithImage:[LHTheme symbol:@"chevron.right" size:11 color:[LHTheme textFaint]]];
        chev.translatesAutoresizingMaskIntoConstraints = NO;
        chev.userInteractionEnabled = NO;
        [row addSubview:chev];

        [NSLayoutConstraint activateConstraints:@[
            [icon.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:14],
            [icon.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
            [t.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:11],
            [t.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
            [chev.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-14],
            [chev.centerYAnchor constraintEqualToAnchor:row.centerYAnchor]
        ]];
        [v addArrangedSubview:row];

        if (i < (NSInteger)rows.count - 1) {
            UIView *line = [UIView new];
            line.backgroundColor = [LHTheme line];
            line.translatesAutoresizingMaskIntoConstraints = NO;
            [line.heightAnchor constraintEqualToConstant:0.5].active = YES;
            UIView *wrap = [UIView new];
            [wrap addSubview:line];
            [NSLayoutConstraint activateConstraints:@[
                [line.leadingAnchor constraintEqualToAnchor:wrap.leadingAnchor constant:41],
                [line.trailingAnchor constraintEqualToAnchor:wrap.trailingAnchor],
                [line.topAnchor constraintEqualToAnchor:wrap.topAnchor],
                [line.bottomAnchor constraintEqualToAnchor:wrap.bottomAnchor]
            ]];
            [v addArrangedSubview:wrap];
        }
    }
    return card;
}

- (UIView *)segmentBar {
    UIView *box = [UIView new];
    box.backgroundColor = [LHTheme fill];
    box.layer.cornerRadius = 11;
    box.layer.cornerCurve = kCACornerCurveContinuous;
    [box.heightAnchor constraintEqualToConstant:38].active = YES;
    self.segmentBox = box;

    UIView *indicator = [UIView new];
    indicator.backgroundColor = [LHTheme glassSurface];
    indicator.layer.cornerRadius = 8.5;
    indicator.layer.cornerCurve = kCACornerCurveContinuous;
    indicator.layer.shadowColor = UIColor.blackColor.CGColor;
    indicator.layer.shadowOpacity = 0.10;
    indicator.layer.shadowRadius = 4;
    indicator.layer.shadowOffset = CGSizeMake(0, 1);
    [box addSubview:indicator];
    self.segmentIndicator = indicator;

    NSArray *titles = @[@"附近设备", @"我的分享", @"收件箱"];
    NSMutableArray *buttons = [NSMutableArray array];
    for (NSInteger i = 0; i < 3; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
        [b setTitle:titles[i] forState:UIControlStateNormal];
        b.titleLabel.font = [LHTheme f:12.5 w:UIFontWeightSemibold];
        b.tag = i;
        [b addTarget:self action:@selector(segmentTapped:) forControlEvents:UIControlEventTouchUpInside];
        [box addSubview:b];
        [buttons addObject:b];
    }
    self.segmentButtons = buttons;
    [self updateSegmentAppearance];
    return box;
}

- (void)segmentTapped:(UIButton *)sender {
    if (sender.tag == self.segment) return;
    self.segment = sender.tag;
    [self updateSegmentAppearance];
    [self rebuild];
}

- (void)updateSegmentAppearance {
    if (!self.segmentBox) return;
    CGFloat w = self.segmentBox.bounds.size.width;
    if (w <= 1) w = self.view.bounds.size.width - 32;
    CGFloat itemW = w / 3.0;
    for (UIButton *b in self.segmentButtons) {
        BOOL on = b.tag == self.segment;
        [b setTitleColor:on ? [LHTheme text] : [LHTheme textDim] forState:UIControlStateNormal];
        b.frame = CGRectMake(b.tag * itemW, 0, itemW, 38);
    }
    self.segmentIndicator.frame = CGRectMake(self.segment * itemW + 4, 4, itemW - 8, 30);
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self updateSegmentAppearance];
}

- (UIView *)listCard {
    UIView *card = LHLinkCard();
    UIStackView *v = [[UIStackView alloc] init];
    v.axis = UILayoutConstraintAxisVertical;
    v.spacing = 0;
    v.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:v];
    [NSLayoutConstraint activateConstraints:@[
        [v.topAnchor constraintEqualToAnchor:card.topAnchor constant:6],
        [v.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:6],
        [v.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-6],
        [v.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-6]
    ]];

    if (self.segment == 0) {
        NSArray<NSDictionary *> *clients = self.server.clients;
        if (clients.count == 0) {
            [v addArrangedSubview:[self emptyRow:@"safari" title:@"还没有设备连进来"
                                        subtitle:@"电脑浏览器打开上面的地址后，会出现在这里"]];
        } else {
            for (NSDictionary *c in clients) {
                NSString *ip = c[@"ip"] ?: @"";
                NSString *time = LHLinkTimeText([c[@"time"] doubleValue]);
                UIControl *row = [self listRow:@"safari" title:LHLinkClientName(c[@"agent"])
                                      subtitle:[NSString stringWithFormat:@"%@ · %@", ip, time]
                                         color:[LHTheme accent] action:@selector(openClientTapped:)];
                objc_setAssociatedObject(row, "lh.client", c, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                [v addArrangedSubview:row];
            }
        }
    } else if (self.segment == 1) {
        NSArray<LHLinkItem *> *items = self.server.shares;
        if (items.count == 0) {
            [v addArrangedSubview:[self emptyRow:@"paperplane" title:@"还没有分享文件"
                                        subtitle:@"点上面的「发送文件」或「分享已下载」"]];
        } else {
            for (LHLinkItem *item in items) {
                UIControl *row = [self listRow:@"doc.fill" title:item.name
                                      subtitle:[NSString stringWithFormat:@"%@ · %@", LHLinkSizeText(item.size), LHLinkTimeText(item.time)]
                                         color:[LHTheme accent] action:@selector(shareTapped:)];
                objc_setAssociatedObject(row, "lh.item", item, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                [v addArrangedSubview:row];
            }
        }
    } else {
        NSArray<LHLinkItem *> *items = self.server.inbox;
        if (items.count == 0) {
            [v addArrangedSubview:[self emptyRow:@"tray" title:@"收件箱是空的"
                                        subtitle:@"电脑网页发来的文字和文件会出现在这里"]];
        } else {
            for (LHLinkItem *item in items) {
                NSString *title = [item.kind isEqualToString:@"text"] ? item.text : item.name;
                NSString *sub = [item.kind isEqualToString:@"text"]
                    ? [NSString stringWithFormat:@"文字 · %@", LHLinkTimeText(item.time)]
                    : [NSString stringWithFormat:@"%@ · %@", LHLinkSizeText(item.size), LHLinkTimeText(item.time)];
                NSString *symbol = [item.kind isEqualToString:@"text"] ? @"text.bubble.fill" : @"doc.fill";
                UIControl *row = [self listRow:symbol title:title subtitle:sub
                                         color:[item.kind isEqualToString:@"text"] ? [LHTheme accent2] : [LHTheme accent]
                                        action:@selector(inboxTapped:)];
                objc_setAssociatedObject(row, "lh.item", item, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                [v addArrangedSubview:row];
            }

            UIButton *clear = [UIButton buttonWithType:UIButtonTypeSystem];
            [clear setTitle:@"清空收件箱" forState:UIControlStateNormal];
            [clear setTitleColor:[LHTheme hex:0xE5534B] forState:UIControlStateNormal];
            clear.titleLabel.font = [LHTheme f:12.5 w:UIFontWeightMedium];
            [clear.heightAnchor constraintEqualToConstant:40].active = YES;
            [clear addTarget:self action:@selector(clearInboxTapped) forControlEvents:UIControlEventTouchUpInside];
            [v addArrangedSubview:clear];
        }
    }
    return card;
}

- (UIControl *)listRow:(NSString *)symbol title:(NSString *)title subtitle:(NSString *)subtitle
                 color:(UIColor *)color action:(SEL)action {
    UIControl *row = [UIControl new];
    [row.heightAnchor constraintGreaterThanOrEqualToConstant:56].active = YES;
    [row addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];

    UIImageView *icon = [[UIImageView alloc] initWithImage:[LHTheme symbol:symbol size:16 color:color]];
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    icon.contentMode = UIViewContentModeScaleAspectFit;
    icon.userInteractionEnabled = NO;
    [row addSubview:icon];

    UILabel *t = LHLinkLabel(title, 13.5, UIFontWeightMedium, [LHTheme text]);
    t.numberOfLines = 2;
    t.lineBreakMode = NSLineBreakByTruncatingTail;
    t.translatesAutoresizingMaskIntoConstraints = NO;
    t.userInteractionEnabled = NO;
    [row addSubview:t];

    UILabel *s = LHLinkLabel(subtitle, 10.5, UIFontWeightRegular, [LHTheme textFaint]);
    s.numberOfLines = 1;
    s.translatesAutoresizingMaskIntoConstraints = NO;
    s.userInteractionEnabled = NO;
    [row addSubview:s];

    UIImageView *chev = [[UIImageView alloc] initWithImage:[LHTheme symbol:@"chevron.right" size:10 color:[LHTheme textFaint]]];
    chev.translatesAutoresizingMaskIntoConstraints = NO;
    chev.userInteractionEnabled = NO;
    [row addSubview:chev];

    [NSLayoutConstraint activateConstraints:@[
        [icon.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:12],
        [icon.topAnchor constraintEqualToAnchor:row.topAnchor constant:13],
        [icon.widthAnchor constraintEqualToConstant:20],
        [icon.heightAnchor constraintEqualToConstant:20],
        [t.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:10],
        [t.trailingAnchor constraintEqualToAnchor:chev.leadingAnchor constant:-8],
        [t.topAnchor constraintEqualToAnchor:row.topAnchor constant:11],
        [s.leadingAnchor constraintEqualToAnchor:t.leadingAnchor],
        [s.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-18],
        [s.topAnchor constraintEqualToAnchor:t.bottomAnchor constant:2],
        [s.bottomAnchor constraintLessThanOrEqualToAnchor:row.bottomAnchor constant:-10],
        [chev.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-12],
        [chev.centerYAnchor constraintEqualToAnchor:row.centerYAnchor]
    ]];
    return row;
}

- (UIView *)emptyRow:(NSString *)symbol title:(NSString *)title subtitle:(NSString *)subtitle {
    UIView *box = [UIView new];
    UIImageView *icon = [[UIImageView alloc] initWithImage:[LHTheme symbol:symbol size:22 color:[LHTheme textFaint]]];
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    [box addSubview:icon];
    UILabel *t = LHLinkLabel(title, 13, UIFontWeightSemibold, [LHTheme textDim]);
    t.textAlignment = NSTextAlignmentCenter;
    t.translatesAutoresizingMaskIntoConstraints = NO;
    [box addSubview:t];
    UILabel *s = LHLinkLabel(subtitle, 11, UIFontWeightRegular, [LHTheme textFaint]);
    s.textAlignment = NSTextAlignmentCenter;
    s.translatesAutoresizingMaskIntoConstraints = NO;
    [box addSubview:s];
    [NSLayoutConstraint activateConstraints:@[
        [icon.centerXAnchor constraintEqualToAnchor:box.centerXAnchor],
        [icon.topAnchor constraintEqualToAnchor:box.topAnchor constant:22],
        [t.topAnchor constraintEqualToAnchor:icon.bottomAnchor constant:8],
        [t.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:20],
        [t.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-20],
        [s.topAnchor constraintEqualToAnchor:t.bottomAnchor constant:4],
        [s.leadingAnchor constraintEqualToAnchor:t.leadingAnchor],
        [s.trailingAnchor constraintEqualToAnchor:t.trailingAnchor],
        [s.bottomAnchor constraintEqualToAnchor:box.bottomAnchor constant:-22]
    ]];
    return box;
}

#pragma mark 动作：开关

- (void)startTapped {
    if ([[LHLinkServer localAddress] length] == 0) {
        [LHTools toast:@"先连上同一个 Wi-Fi"];
        return;
    }
    if ([self.server start]) {
        [LHTools haptic];
        [LHTools toast:@"设备互联已开启"];
        [self rebuild];
    } else {
        [LHTools toast:@"端口被占用了，稍后再试"];
    }
}

- (void)stopTapped {
    [self.server stop];
    [LHTools toast:@"已关闭设备互联"];
    [self rebuild];
}

- (void)copyAddressTapped {
    NSString *address = [self.server address];
    if (address.length == 0) {
        [LHTools toast:@"先连上同一个 Wi-Fi"];
        return;
    }
    UIPasteboard.generalPasteboard.string = address;
    [LHTools haptic];
    [LHTools toast:@"已复制访问地址"];
}

- (void)qrTapped {
    NSString *address = [self.server address];
    if (address.length == 0) return;
    LHQRCodeViewController *vc = [[LHQRCodeViewController alloc] initWithText:address title:@"扫码连接"];
    [self presentViewController:vc animated:YES completion:nil];
}

#pragma mark 动作：分享

- (void)pickFiles {
    if (![self ensureRunning]) return;
    self.pickingFolder = NO;
    UIDocumentPickerViewController *p = [[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[@"public.item"]
                                                                                             inMode:UIDocumentPickerModeImport];
    p.allowsMultipleSelection = YES;
    p.delegate = self;
    [self presentViewController:p animated:YES completion:nil];
}

- (void)pickFolder {
    if (![self ensureRunning]) return;
    self.pickingFolder = YES;
    UIDocumentPickerViewController *p = [[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[@"public.folder"]
                                                                                             inMode:UIDocumentPickerModeOpen];
    p.delegate = self;
    [self presentViewController:p animated:YES completion:nil];
}

- (void)pickDownloaded {
    if (![self ensureRunning]) return;
    NSString *dir = [LHStore downloadsPath];
    NSArray *names = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:NULL] ?: @[];
    NSMutableArray *files = [NSMutableArray array];
    for (NSString *name in names) {
        if ([name hasPrefix:@"."]) continue;
        NSString *p = [dir stringByAppendingPathComponent:name];
        BOOL isDir = NO;
        if ([[NSFileManager defaultManager] fileExistsAtPath:p isDirectory:&isDir] && !isDir) [files addObject:name];
    }
    files = [[[files sortedArrayUsingSelector:@selector(localizedStandardCompare:)] reverseObjectEnumerator] allObjects].mutableCopy;

    if (files.count == 0) {
        [LHTools toast:@"下载目录里还没有文件"];
        return;
    }

    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"分享哪个文件"
                                                                   message:nil
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    NSInteger n = MIN((NSInteger)files.count, 24);
    __weak typeof(self) weakSelf = self;
    for (NSInteger i = 0; i < n; i++) {
        NSString *name = files[i];
        [sheet addAction:[UIAlertAction actionWithTitle:name style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            __strong typeof(weakSelf) self = weakSelf;
            NSString *path = [[LHStore downloadsPath] stringByAppendingPathComponent:name];
            if ([self.server addShareFile:path name:name]) {
                [LHTools toast:@"已加入分享"];
                self.segment = 1;
                [self rebuild];
            }
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = self.view;
    sheet.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width / 2, self.view.bounds.size.height - 80, 1, 1);
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)composeMessage {
    if (![self ensureRunning]) return;
    __weak typeof(self) weakSelf = self;
    [LHUIStyle input:self title:@"发送消息" message:@"电脑网页上会立刻显示，链接会变成可点的文字"
                text:@"" placeholder:@"文字或链接" completion:^(NSString *value) {
        __strong typeof(weakSelf) self = weakSelf;
        NSString *text = [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (text.length == 0) return;
        [self.server addMessage:text];
        [LHTools haptic];
        [LHTools toast:@"已发到电脑网页"];
    }];
}

- (BOOL)ensureRunning {
    if (self.server.running) return YES;
    [LHTools toast:@"先点「开启设备互联」"];
    return NO;
}

#pragma mark 动作：列表

- (void)openClientTapped:(UIControl *)sender {
    NSDictionary *c = objc_getAssociatedObject(sender, "lh.client");
    NSString *ip = c[@"ip"];
    if (ip.length == 0) return;
    UIPasteboard.generalPasteboard.string = ip;
    [LHTools haptic];
    [LHTools toast:@"已复制对方地址"];
}

- (void)shareTapped:(UIControl *)sender {
    LHLinkItem *item = objc_getAssociatedObject(sender, "lh.item");
    if (!item) return;
    NSString *url = [self.server shareURLFor:item];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:item.name
                                                                   message:[NSString stringWithFormat:@"%@ · 电脑网页可下载", LHLinkSizeText(item.size)]
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    if (url.length) {
        [sheet addAction:[UIAlertAction actionWithTitle:@"复制下载链接" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            UIPasteboard.generalPasteboard.string = url;
            [LHTools toast:@"已复制下载链接"];
        }]];
        [sheet addAction:[UIAlertAction actionWithTitle:@"显示二维码" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            LHQRCodeViewController *vc = [[LHQRCodeViewController alloc] initWithText:url title:@"扫码下载"];
            [self presentViewController:vc animated:YES completion:nil];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"从分享里移除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [self.server removeItem:item];
        [self rebuild];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = sender;
    sheet.popoverPresentationController.sourceRect = sender.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)inboxTapped:(UIControl *)sender {
    LHLinkItem *item = objc_getAssociatedObject(sender, "lh.item");
    if (!item) return;

    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:[item.kind isEqualToString:@"text"] ? item.text : item.name
                                                                   message:[item.kind isEqualToString:@"text"] ? nil : LHLinkSizeText(item.size)
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    if ([item.kind isEqualToString:@"text"]) {
        [sheet addAction:[UIAlertAction actionWithTitle:@"复制文字" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            UIPasteboard.generalPasteboard.string = item.text;
            [LHTools haptic];
            [LHTools toast:@"已复制"];
        }]];
        NSString *url = [LHTools firstMatch:@"https?://[^\\s]+" in:item.text group:0];
        if (url.length) {
            [sheet addAction:[UIAlertAction actionWithTitle:@"打开链接" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                [self openWeb:url];
            }]];
        }
    } else {
        [sheet addAction:[UIAlertAction actionWithTitle:@"预览" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [self previewFile:item.path];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"删除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [self.server removeItem:item];
        [self rebuild];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = sender;
    sheet.popoverPresentationController.sourceRect = sender.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)clearInboxTapped {
    if (self.server.inbox.count == 0) return;
    __weak typeof(self) weakSelf = self;
    [LHUIStyle confirm:self title:@"清空收件箱" message:@"收到的文件会一起删掉，手机里的分享不受影响。"
           destructive:YES completion:^{
        __strong typeof(weakSelf) self = weakSelf;
        [self.server clearInbox];
        [self rebuild];
    }];
}

- (void)previewFile:(NSString *)path {
    if (![[NSFileManager defaultManager] fileExistsAtPath:path]) {
        [LHTools toast:@"文件不在了"];
        return;
    }
    self.previewURL = [NSURL fileURLWithPath:path];
    QLPreviewController *ql = [QLPreviewController new];
    ql.dataSource = self;
    [self presentViewController:ql animated:YES completion:nil];
}

- (NSInteger)numberOfPreviewItemsInPreviewController:(QLPreviewController *)controller {
    return self.previewURL ? 1 : 0;
}

- (id<QLPreviewItem>)previewController:(QLPreviewController *)controller previewItemAtIndex:(NSInteger)index {
    return self.previewURL;
}

#pragma mark 动作：入口

- (void)scanTapped {
    __weak typeof(self) weakSelf = self;
    LHScanViewController *vc = [LHScanViewController new];
    vc.onCode = ^(NSString *code) {
        __strong typeof(weakSelf) self = weakSelf;
        [self handleScanned:code];
    };
    [self presentViewController:vc animated:YES completion:nil];
}

- (void)handleScanned:(NSString *)code {
    NSString *text = [code stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSRange r = [text rangeOfString:@"https?://[^\\s]+" options:NSRegularExpressionSearch];
    NSString *url = r.location != NSNotFound ? [text substringWithRange:r] : nil;
    if (url.length == 0) {
        [LHTools toast:@"这个码里没有网页地址"];
        return;
    }
    [self openWeb:url];
}

- (void)inputAddressTapped {
    __weak typeof(self) weakSelf = self;
    [LHUIStyle input:self title:@"输入设备地址" message:@"形如 192.168.1.5:8080，同一 Wi-Fi 下的设备"
                text:@"" placeholder:@"192.168.1.5:8080" completion:^(NSString *value) {
        __strong typeof(weakSelf) self = weakSelf;
        NSString *text = [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (text.length == 0) return;
        if (![text hasPrefix:@"http://"] && ![text hasPrefix:@"https://"]) text = [@"http://" stringByAppendingString:text];
        [self openWeb:text];
    }];
}

- (void)openShareTapped {
    __weak typeof(self) weakSelf = self;
    [LHUIStyle input:self title:@"打开分享链接" message:@"粘贴别人发来的设备地址或分享链接"
                text:@"" placeholder:@"http://192.168.1.5:8080/f/abcd1234" completion:^(NSString *value) {
        __strong typeof(weakSelf) self = weakSelf;
        NSString *text = [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (text.length == 0) return;
        if (![text hasPrefix:@"http://"] && ![text hasPrefix:@"https://"]) text = [@"http://" stringByAppendingString:text];
        [self openWeb:text];
    }];
}

- (void)openWeb:(NSString *)url {
    if (url.length == 0) return;
    LHBrowserViewController *b = [[LHBrowserViewController alloc] initWithURL:url headers:@{}];
    b.hidesBottomBarWhenPushed = YES;
    [self.navigationController pushViewController:b animated:YES];
}

#pragma mark 文件选择

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (urls.count == 0) return;
    BOOL folderMode = self.pickingFolder;
    NSInteger added = 0;

    if (folderMode) {
        for (NSURL *url in urls) {
            BOOL access = [url startAccessingSecurityScopedResource];
            NSDirectoryEnumerator *e = [[NSFileManager defaultManager] enumeratorAtPath:url.path];
            for (NSString *rel in e) {
                NSString *full = [url.path stringByAppendingPathComponent:rel];
                BOOL isDir = NO;
                if (![[NSFileManager defaultManager] fileExistsAtPath:full isDirectory:&isDir] || isDir) continue;
                if ([self importShareAtPath:full name:rel.lastPathComponent]) added++;
            }
            if (access) [url stopAccessingSecurityScopedResource];
        }
    } else {
        for (NSURL *url in urls) {
            if ([self importShareAtPath:url.path name:url.lastPathComponent]) added++;
        }
    }

    if (added == 0) {
        [LHTools toast:@"没有可分享的文件"];
        return;
    }
    [LHTools haptic];
    [LHTools toast:[NSString stringWithFormat:@"已分享 %ld 个文件", (long)added]];
    self.segment = 1;
    [self rebuild];
}

- (BOOL)importShareAtPath:(NSString *)path name:(NSString *)name {
    if (path.length == 0) return NO;
    NSString *docs = [LHStore documentsPath];
    NSString *dir = [docs stringByAppendingPathComponent:@"LinkShare"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];

    NSString *safe = name.length ? name.lastPathComponent : path.lastPathComponent;
    NSString *dest = [dir stringByAppendingPathComponent:safe];
    NSString *base = [dest stringByDeletingPathExtension];
    NSString *ext = dest.pathExtension;
    NSInteger n = 1;
    while ([[NSFileManager defaultManager] fileExistsAtPath:dest]) {
        NSString *suffix = [NSString stringWithFormat:@"-%ld", (long)n++];
        dest = ext.length ? [NSString stringWithFormat:@"%@%@.%@", base, suffix, ext]
                          : [NSString stringWithFormat:@"%@%@", base, suffix];
    }
    NSError *error = nil;
    if (![[NSFileManager defaultManager] copyItemAtPath:path toPath:dest error:&error]) {
        return NO;
    }
    return [self.server addShareFile:dest name:safe] != nil;
}

@end
