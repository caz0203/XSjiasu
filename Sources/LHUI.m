#import "LHUI.h"

@interface LHBackdropView : UIView
@end

@interface LHLogoView : UIView
@end

@implementation LHLogoView

+ (Class)layerClass { return CAGradientLayer.class; }

- (instancetype)initWithFrame:(CGRect)frame {
    if (self = [super initWithFrame:frame]) {
        CAGradientLayer *g = (CAGradientLayer *)self.layer;
        g.colors = @[(id)[[LHTheme resolve:[LHTheme accent]] CGColor],
                     (id)[[LHTheme resolve:[LHTheme accent2]] CGColor]];
        g.startPoint = CGPointMake(0, 0);
        g.endPoint = CGPointMake(1, 1);
    }
    return self;
}

@end

NSString *const LHOpenLinkNotification = @"LHOpenLinkNotification";

/// 内容列上限。iPad 竖屏 768 时两侧各留 44，横屏 1024 时居中一块 680 的阅读区；
/// iPhone 最大 440，仍按两侧 18 铺满，不受影响。
static const CGFloat LHUIMaxContentWidth = 680.0;


#pragma mark - 液态玻璃卡片

@interface LHGlassCard : UIView
@property (nonatomic, strong) UIVisualEffectView *blur;
@property (nonatomic, strong) UIView *tint;
@property (nonatomic, strong) CAGradientLayer *rim;
@property (nonatomic, strong) CAShapeLayer *rimMask;
@end

@implementation LHGlassCard

- (instancetype)initWithFrame:(CGRect)frame {
    if (self = [super initWithFrame:frame]) {
        self.backgroundColor = [UIColor clearColor];
        self.layer.cornerRadius = 22;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.shadowColor = UIColor.blackColor.CGColor;
        self.layer.shadowOpacity = [LHTheme isDark] ? 0.30 : 0.05;
        self.layer.shadowRadius = [LHTheme isDark] ? 20 : 14;
        self.layer.shadowOffset = CGSizeMake(0, 6);

        _blur = [[UIVisualEffectView alloc] initWithEffect:nil];
        _blur.userInteractionEnabled = NO;
        _blur.layer.cornerRadius = 22;
        _blur.layer.cornerCurve = kCACornerCurveContinuous;
        _blur.clipsToBounds = YES;
        [self addSubview:_blur];

        _tint = [UIView new];
        _tint.backgroundColor = [LHTheme card];
        _tint.userInteractionEnabled = NO;
        _tint.layer.cornerRadius = 22;
        _tint.layer.cornerCurve = kCACornerCurveContinuous;
        _tint.clipsToBounds = YES;
        [self addSubview:_tint];

        _rim = [CAGradientLayer layer];
        UIColor *edge = [LHTheme isDark] ? [UIColor colorWithWhite:1 alpha:0.08]
                                          : [[LHTheme resolve:[LHTheme line]] colorWithAlphaComponent:0.9];
        _rim.colors = @[(id)edge.CGColor, (id)edge.CGColor, (id)edge.CGColor];
        _rim.locations = @[@0.0, @0.55, @1.0];
        _rim.startPoint = CGPointMake(0, 0);
        _rim.endPoint = CGPointMake(1, 1);
        _rimMask = [CAShapeLayer layer];
        _rimMask.fillColor = UIColor.clearColor.CGColor;
        _rimMask.strokeColor = UIColor.whiteColor.CGColor;
        _rimMask.lineWidth = 1.0;
        _rim.mask = _rimMask;
        [self.layer addSublayer:_rim];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.blur.frame = self.bounds;
    self.tint.frame = self.bounds;
    self.blur.layer.cornerRadius = self.layer.cornerRadius;
    self.tint.layer.cornerRadius = self.layer.cornerRadius;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.rim.frame = self.bounds;
    CGFloat radius = MAX(0, self.layer.cornerRadius - 0.5);
    self.rimMask.path = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(self.bounds, 0.5, 0.5)
                                                 cornerRadius:radius].CGPath;
    [CATransaction commit];
}

@end

@implementation LHUIStyle

#pragma mark 响应式宽度

+ (CGFloat)contentMaxWidth { return LHUIMaxContentWidth; }

+ (CGFloat)columnWidth:(CGFloat)available inset:(CGFloat)inset {
    CGFloat w = available - inset * 2;
    if (w <= 0) return 0;
    return MIN(w, LHUIMaxContentWidth);
}

+ (CGRect)tableFrameIn:(CGRect)bounds cellInset:(CGFloat)inset {
    CGFloat col = [self columnWidth:bounds.size.width inset:inset];
    // 表格本身没有内边距，单元格里还有一层 inset，所以表格要比内容列多出两侧
    CGFloat width = MIN(bounds.size.width, col + inset * 2);
    return CGRectMake((bounds.size.width - width) / 2.0, bounds.origin.y, width, bounds.size.height);
}

+ (void)pinColumn:(UIView *)view to:(UIView *)host inset:(CGFloat)inset {
    [self pinColumn:view to:host inset:inset maxWidth:LHUIMaxContentWidth + inset * 2];
}

+ (void)pinColumn:(UIView *)view to:(UIView *)host inset:(CGFloat)inset maxWidth:(CGFloat)maxWidth {
    if (!view || !host) return;
    view.translatesAutoresizingMaskIntoConstraints = NO;
    CGFloat cap = MAX(maxWidth, 1);
    // 宽度用「等于」而不是「左边贴住」：约束被打破时宽度仍然有解，
    // 不会退化成由内部 intrinsic 宽度决定的细条。
    NSLayoutConstraint *fill = [view.widthAnchor constraintEqualToAnchor:host.widthAnchor
                                                               constant:-inset * 2];
    fill.priority = 999;
    NSLayoutConstraint *preferMax = [view.widthAnchor constraintEqualToConstant:cap];
    preferMax.priority = 998;
    [NSLayoutConstraint activateConstraints:@[
        [view.centerXAnchor constraintEqualToAnchor:host.centerXAnchor],
        [view.widthAnchor constraintLessThanOrEqualToConstant:cap],
        [view.leadingAnchor constraintGreaterThanOrEqualToAnchor:host.leadingAnchor constant:inset],
        [view.trailingAnchor constraintLessThanOrEqualToAnchor:host.trailingAnchor constant:-inset],
        fill,
        preferMax
    ]];
}

+ (void)pinColumnInScroll:(UIView *)view scroll:(UIScrollView *)scroll inset:(CGFloat)inset {
    if (!view || !scroll) return;
    view.translatesAutoresizingMaskIntoConstraints = NO;
    // 先把内容区宽度钉在可视区宽度上，纵向滚动的内容才不会算出一条横向可滚的缝
    NSLayoutConstraint *track = [scroll.contentLayoutGuide.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor];
    track.priority = 999;
    track.active = YES;
    NSLayoutConstraint *fill = [view.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor
                                                               constant:-inset * 2];
    fill.priority = 999;
    NSLayoutConstraint *preferMax = [view.widthAnchor constraintEqualToConstant:LHUIMaxContentWidth];
    preferMax.priority = 998;
    [NSLayoutConstraint activateConstraints:@[
        [view.centerXAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.centerXAnchor],
        [view.widthAnchor constraintLessThanOrEqualToConstant:LHUIMaxContentWidth],
        fill,
        preferMax
    ]];
}

+ (UINavigationController *)wrap:(UIViewController *)vc title:(NSString *)title {
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    vc.title = title;

    // 参考文析助手：顶部与页面同色、没有分割线，标题居中加粗，
    // 滚动时也不出现模糊条，让卡片一直滚到标题下面。
    UINavigationBarAppearance *ap = [UINavigationBarAppearance new];
    [ap configureWithOpaqueBackground];
    ap.backgroundColor = [LHTheme bg];
    ap.shadowColor = [UIColor clearColor];
    ap.titleTextAttributes = @{NSForegroundColorAttributeName: [LHTheme text],
                               NSFontAttributeName: [LHTheme f:17 w:UIFontWeightBold]};
    ap.largeTitleTextAttributes = ap.titleTextAttributes;

    if (title.length == 0) {
        [ap configureWithTransparentBackground];
        ap.backgroundColor = [UIColor clearColor];
        ap.shadowColor = [UIColor clearColor];
        ap.titleTextAttributes = @{NSForegroundColorAttributeName: [LHTheme text],
                                   NSFontAttributeName: [LHTheme f:17 w:UIFontWeightBold]};
    }

    nav.navigationBar.standardAppearance = ap;
    nav.navigationBar.scrollEdgeAppearance = ap;
    nav.navigationBar.compactAppearance = ap;
    nav.navigationBar.tintColor = [LHTheme accent];
    return nav;
}

+ (UINavigationController *)wrapLarge:(UIViewController *)vc title:(NSString *)title {
    // 新版界面统一用居中标题，不再用大标题，保留方法兼容旧调用
    return [self wrap:vc title:title];
}

+ (UIView *)backdrop {
    LHBackdropView *v = [[LHBackdropView alloc] initWithFrame:CGRectZero];
    // 全部调用方都用约束铺满；这里统一关掉自动转换，
    // 否则零尺寸 frame 会变成必需约束，把父视图宽度挤成 0。
    v.translatesAutoresizingMaskIntoConstraints = NO;
    return v;
}

+ (UIView *)glassCard {
    LHGlassCard *v = [[LHGlassCard alloc] initWithFrame:CGRectZero];
    v.translatesAutoresizingMaskIntoConstraints = NO;
    return v;
}

+ (nullable UIImage *)appIconImage {
    static UIImage *img = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSBundle *b = [NSBundle mainBundle];
        NSString *path = [b pathForResource:@"AppIcon60x60@3x" ofType:@"png"]
                      ?: [b pathForResource:@"AppIcon1024" ofType:@"png"];
        if (path) img = [UIImage imageWithContentsOfFile:path];
    });
    return img;
}

+ (UIView *)appLogo:(CGFloat)size {
    UIView *wrap = [UIView new];
    wrap.translatesAutoresizingMaskIntoConstraints = NO;
    [wrap.widthAnchor constraintEqualToConstant:size].active = YES;
    [wrap.heightAnchor constraintEqualToConstant:size].active = YES;
    wrap.layer.shadowColor = [UIColor blackColor].CGColor;
    wrap.layer.shadowOpacity = [LHTheme isDark] ? 0.45 : 0.16;
    wrap.layer.shadowRadius = 12;
    wrap.layer.shadowOffset = CGSizeMake(0, 6);

    UIImage *icon = [self appIconImage];
    if (icon) {
        UIImageView *iv = [[UIImageView alloc] initWithImage:icon];
        iv.frame = CGRectMake(0, 0, size, size);
        iv.contentMode = UIViewContentModeScaleAspectFill;
        iv.layer.cornerRadius = size * 0.225;
        iv.layer.cornerCurve = kCACornerCurveContinuous;
        iv.layer.masksToBounds = YES;
        iv.layer.borderWidth = 0.5;
        iv.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.25].CGColor;
        [wrap addSubview:iv];
        return wrap;
    }

    LHLogoView *v = [[LHLogoView alloc] initWithFrame:CGRectMake(0, 0, size, size)];
    v.layer.cornerRadius = size * 0.225;
    v.layer.cornerCurve = kCACornerCurveContinuous;
    v.layer.masksToBounds = YES;
    UIImageView *iv = [[UIImageView alloc] initWithImage:[LHTheme symbol:@"folder.fill" size:size * 0.46 color:UIColor.whiteColor]];
    iv.translatesAutoresizingMaskIntoConstraints = NO;
    iv.contentMode = UIViewContentModeScaleAspectFit;
    [v addSubview:iv];
    [NSLayoutConstraint activateConstraints:@[
        [iv.centerXAnchor constraintEqualToAnchor:v.centerXAnchor],
        [iv.centerYAnchor constraintEqualToAnchor:v.centerYAnchor]
    ]];
    [wrap addSubview:v];
    return wrap;
}

+ (UIButton *)headerButton:(NSString *)symbol {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.backgroundColor = [LHTheme fill];
    b.layer.cornerRadius = 12;
    b.layer.cornerCurve = kCACornerCurveContinuous;
    b.tintColor = [LHTheme accent];
    [b setImage:[LHTheme symbol:symbol size:17 color:[LHTheme accent]] forState:UIControlStateNormal];
    b.translatesAutoresizingMaskIntoConstraints = NO;
    return b;
}

+ (nullable LHGlassTabBarController *)rootTabsFor:(UIViewController *)vc {
    UIViewController *cur = vc;
    while (cur) {
        if ([cur isKindOfClass:LHGlassTabBarController.class]) return (LHGlassTabBarController *)cur;
        cur = cur.parentViewController;
    }
    UIViewController *root = vc.view.window.rootViewController;
    while (root.parentViewController) root = root.parentViewController;
    return [root isKindOfClass:LHGlassTabBarController.class] ? (LHGlassTabBarController *)root : nil;
}

+ (UIView *)pageHeader:(NSString *)title subtitle:(NSString *)subtitle accessory:(UIButton *)accessory {
    return [self pageHeader:title subtitle:subtitle accessoryView:accessory width:38];
}

+ (UIView *)pageHeader:(NSString *)title subtitle:(NSString *)subtitle accessoryView:(UIView *)accessory width:(CGFloat)width {
    UIView *head = [UIView new];
    head.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *t = [LHTheme label:title font:[LHTheme f:25 w:UIFontWeightBold] color:[LHTheme text]];
    t.translatesAutoresizingMaskIntoConstraints = NO;
    t.adjustsFontSizeToFitWidth = YES;
    t.minimumScaleFactor = 0.85;
    [head addSubview:t];

    UILabel *s = [LHTheme label:subtitle ?: @"" font:[LHTheme f:12 w:UIFontWeightRegular] color:[LHTheme textDim]];
    s.translatesAutoresizingMaskIntoConstraints = NO;
    s.lineBreakMode = NSLineBreakByTruncatingTail;
    [head addSubview:s];

    CGFloat right = 0;
    if (accessory) {
        accessory.translatesAutoresizingMaskIntoConstraints = NO;
        [head addSubview:accessory];
        [NSLayoutConstraint activateConstraints:@[
            [accessory.trailingAnchor constraintEqualToAnchor:head.trailingAnchor],
            [accessory.centerYAnchor constraintEqualToAnchor:head.centerYAnchor],
            [accessory.widthAnchor constraintEqualToConstant:MAX(width, 24)],
            [accessory.heightAnchor constraintEqualToConstant:38]
        ]];
        right = MAX(width, 24) + 10;
    }

    [NSLayoutConstraint activateConstraints:@[
        [t.leadingAnchor constraintEqualToAnchor:head.leadingAnchor],
        [t.topAnchor constraintEqualToAnchor:head.topAnchor],
        [t.trailingAnchor constraintLessThanOrEqualToAnchor:head.trailingAnchor constant:-right],
        [t.heightAnchor constraintEqualToConstant:32],
        [s.leadingAnchor constraintEqualToAnchor:t.leadingAnchor],
        [s.trailingAnchor constraintLessThanOrEqualToAnchor:head.trailingAnchor constant:-right],
        [s.topAnchor constraintEqualToAnchor:t.bottomAnchor constant:1],
        [s.heightAnchor constraintEqualToConstant:17],
        [s.bottomAnchor constraintEqualToAnchor:head.bottomAnchor]
    ]];
    return head;
}

+ (UILabel *)sectionTitle:(NSString *)text {
    UILabel *l = [LHTheme label:text font:[LHTheme f:13 w:UIFontWeightSemibold] color:[LHTheme textFaint]];
    l.translatesAutoresizingMaskIntoConstraints = NO;
    return l;
}

+ (UIView *)emptyState:(NSString *)symbol title:(NSString *)title subtitle:(NSString *)subtitle {
    UIView *box = [UIView new];
    box.translatesAutoresizingMaskIntoConstraints = NO;

    UIView *circle = [UIView new];
    circle.backgroundColor = [LHTheme fill];
    circle.translatesAutoresizingMaskIntoConstraints = NO;
    circle.layer.cornerRadius = 36;
    circle.layer.cornerCurve = kCACornerCurveContinuous;

    UIImageView *icon = [[UIImageView alloc] initWithImage:[LHTheme symbol:symbol size:24 color:[LHTheme textFaint]]];
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    icon.contentMode = UIViewContentModeScaleAspectFit;
    [circle addSubview:icon];
    [box addSubview:circle];

    UILabel *t = [LHTheme label:title font:[LHTheme f:16 w:UIFontWeightSemibold] color:[LHTheme text]];
    t.textAlignment = NSTextAlignmentCenter;
    t.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *s = [LHTheme label:subtitle font:[LHTheme f:13 w:UIFontWeightRegular] color:[LHTheme textFaint]];
    s.textAlignment = NSTextAlignmentCenter;
    s.numberOfLines = 0;
    s.translatesAutoresizingMaskIntoConstraints = NO;

    [box addSubview:t];
    [box addSubview:s];
    [NSLayoutConstraint activateConstraints:@[
        [circle.centerXAnchor constraintEqualToAnchor:box.centerXAnchor],
        [circle.topAnchor constraintEqualToAnchor:box.topAnchor constant:8],
        [circle.widthAnchor constraintEqualToConstant:72],
        [circle.heightAnchor constraintEqualToConstant:72],
        [icon.centerXAnchor constraintEqualToAnchor:circle.centerXAnchor],
        [icon.centerYAnchor constraintEqualToAnchor:circle.centerYAnchor],
        [t.topAnchor constraintEqualToAnchor:circle.bottomAnchor constant:16],
        [t.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:24],
        [t.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-24],
        [s.topAnchor constraintEqualToAnchor:t.bottomAnchor constant:6],
        [s.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:32],
        [s.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-32],
        [s.bottomAnchor constraintEqualToAnchor:box.bottomAnchor]
    ]];
    return box;
}

+ (UIButton *)miniButton:(NSString *)title color:(UIColor *)color {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:color forState:UIControlStateNormal];
    b.titleLabel.font = [LHTheme f:13 w:UIFontWeightSemibold];
    b.backgroundColor = [color colorWithAlphaComponent:0.14];
    b.layer.cornerRadius = 9;
    b.contentEdgeInsets = UIEdgeInsetsMake(7, 12, 7, 12);
    b.translatesAutoresizingMaskIntoConstraints = NO;
    return b;
}

+ (void)input:(UIViewController *)vc title:(NSString *)title message:(NSString *)message text:(NSString *)text placeholder:(NSString *)placeholder completion:(void (^)(NSString *))completion {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.text = text;
        tf.placeholder = placeholder;
        tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
        tf.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        completion(alert.textFields.firstObject.text ?: @"");
    }]];
    [vc presentViewController:alert animated:YES completion:nil];
}

+ (void)confirm:(UIViewController *)vc title:(NSString *)title message:(NSString *)message destructive:(BOOL)destructive completion:(void (^)(void))completion {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:destructive ? UIAlertActionStyleDestructive : UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        completion();
    }]];
    [vc presentViewController:alert animated:YES completion:nil];
}

@end

@implementation LHBackdropView {
    CAGradientLayer *_orbA;
    CAGradientLayer *_orbB;
}

+ (Class)layerClass { return CAGradientLayer.class; }

- (instancetype)initWithFrame:(CGRect)frame {
    if (self = [super initWithFrame:frame]) {
        self.userInteractionEnabled = NO;
        CAGradientLayer *g = (CAGradientLayer *)self.layer;
        g.locations = @[@0.0, @0.45, @1.0];
        g.startPoint = CGPointMake(0, 0);
        g.endPoint = CGPointMake(1, 1);

        // 两团柔光，模拟液态玻璃背后的环境折射
        _orbA = [CAGradientLayer layer];
        _orbA.type = kCAGradientLayerRadial;
        _orbA.startPoint = CGPointMake(0.5, 0.5);
        _orbA.endPoint = CGPointMake(1.0, 1.0);
        _orbA.locations = @[@0.0, @1.0];
        [self.layer addSublayer:_orbA];

        _orbB = [CAGradientLayer layer];
        _orbB.type = kCAGradientLayerRadial;
        _orbB.startPoint = CGPointMake(0.5, 0.5);
        _orbB.endPoint = CGPointMake(1.0, 1.0);
        _orbB.locations = @[@0.0, @1.0];
        [self.layer addSublayer:_orbB];

        [self applyTheme];
    }
    return self;
}

- (void)applyTheme {
    CAGradientLayer *g = (CAGradientLayer *)self.layer;
    g.colors = @[(id)[[LHTheme resolve:[LHTheme bg]] CGColor],
                 (id)[[LHTheme resolve:[LHTheme glowA]] CGColor],
                 (id)[[LHTheme resolve:[LHTheme glowB]] CGColor]];

    BOOL dark = [LHTheme isDark];
    UIColor *a = [LHTheme resolve:[LHTheme accent]];
    UIColor *b = [LHTheme resolve:[LHTheme accent2]];
    _orbA.colors = @[(id)[a colorWithAlphaComponent:dark ? 0.20 : 0.14].CGColor,
                     (id)[a colorWithAlphaComponent:0].CGColor];
    _orbB.colors = @[(id)[b colorWithAlphaComponent:dark ? 0.16 : 0.10].CGColor,
                     (id)[b colorWithAlphaComponent:0].CGColor];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    _orbA.frame = CGRectMake(w * 0.32, -h * 0.12, w * 1.05, w * 1.05);
    _orbB.frame = CGRectMake(-w * 0.45, h * 0.42, w * 1.0, w * 1.0);
    [CATransaction commit];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (previousTraitCollection.userInterfaceStyle != self.traitCollection.userInterfaceStyle) {
        [self applyTheme];
    }
}

@end
