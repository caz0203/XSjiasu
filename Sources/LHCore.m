#import "LHCore.h"
#import <CommonCrypto/CommonCrypto.h>

#pragma mark - 解析结果

@implementation LHMediaVariant
- (instancetype)init {
    if (self = [super init]) { _label = @"默认"; _kind = @"mp4"; }
    return self;
}
@end

@implementation LHResolvedItem
+ (instancetype)itemWithKind:(LHLinkKind)kind URL:(NSString *)url {
    LHResolvedItem *item = [LHResolvedItem new];
    item.kind = kind;
    item.sourceURL = url ?: @"";
    item.title = @"";
    item.platform = @"";
    item.note = @"";
    item.variants = @[];
    item.extras = @[];
    item.headers = @{};
    return item;
}
- (NSString *)kindName { return [LHLinkDetector kindName:self.kind]; }
@end

#pragma mark - 工具

@implementation LHTools

+ (NSString *)humanSize:(long long)bytes {
    if (bytes <= 0) return @"未知";
    double b = (double)bytes;
    NSArray *units = @[@"B", @"KB", @"MB", @"GB", @"TB"];
    NSInteger i = 0;
    while (b >= 1024.0 && i < (NSInteger)units.count - 1) { b /= 1024.0; i++; }
    if (i == 0) return [NSString stringWithFormat:@"%lld B", bytes];
    return [NSString stringWithFormat:@"%.2f %@", b, units[i]];
}

+ (NSString *)humanSpeed:(double)bps {
    if (bps <= 0) return @"0 KB/s";
    return [[self humanSize:(long long)bps] stringByAppendingString:@"/s"];
}

+ (NSString *)humanETA:(NSTimeInterval)seconds {
    if (seconds <= 0 || seconds > 86400 * 7 || !isfinite(seconds)) return @"--";
    NSInteger s = (NSInteger)seconds;
    if (s < 60) return [NSString stringWithFormat:@"%ld 秒", (long)s];
    if (s < 3600) return [NSString stringWithFormat:@"%ld 分 %ld 秒", (long)(s / 60), (long)(s % 60)];
    return [NSString stringWithFormat:@"%ld 时 %ld 分", (long)(s / 3600), (long)((s % 3600) / 60)];
}

+ (NSString *)sanitizeFileName:(NSString *)name {
    if (name.length == 0) return @"未命名";
    NSCharacterSet *bad = [NSCharacterSet characterSetWithCharactersInString:@"/\\:*?\"<>|\n\r\t"];
    NSString *s = [[name componentsSeparatedByCharactersInSet:bad] componentsJoinedByString:@"_"];
    s = [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (s.length > 120) s = [s substringToIndex:120];
    if (s.length == 0) s = @"未命名";
    return s;
}

+ (NSString *)fileNameFromURL:(NSString *)url {
    if (url.length == 0) return @"";
    NSString *path = url;
    NSRange q = [path rangeOfString:@"?"];
    if (q.location != NSNotFound) path = [path substringToIndex:q.location];
    NSRange h = [path rangeOfString:@"#"];
    if (h.location != NSNotFound) path = [path substringToIndex:h.location];
    NSString *last = [path lastPathComponent];
    NSString *decoded = [last stringByRemovingPercentEncoding] ?: last;
    if ([decoded containsString:@"="] || decoded.length == 0) return @"";
    return decoded;
}

+ (nullable NSString *)firstMatch:(NSString *)pattern in:(NSString *)text group:(NSInteger)group {
    return [self firstMatch:pattern in:text group:group options:0];
}

+ (nullable NSString *)firstMatch:(NSString *)pattern in:(NSString *)text group:(NSInteger)group options:(NSRegularExpressionOptions)options {
    if (pattern.length == 0 || text.length == 0) return nil;
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:pattern options:options error:NULL];
    if (!re) return nil;
    NSTextCheckingResult *m = [re firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
    if (!m || group >= (NSInteger)m.numberOfRanges) return nil;
    NSRange r = [m rangeAtIndex:group];
    if (r.location == NSNotFound) return nil;
    return [text substringWithRange:r];
}

+ (NSArray<NSString *> *)allMatches:(NSString *)pattern in:(NSString *)text group:(NSInteger)group {
    if (pattern.length == 0 || text.length == 0) return @[];
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:pattern options:NSRegularExpressionCaseInsensitive error:NULL];
    if (!re) return @[];
    NSArray<NSTextCheckingResult *> *ms = [re matchesInString:text options:0 range:NSMakeRange(0, text.length)];
    NSMutableArray *out = [NSMutableArray array];
    for (NSTextCheckingResult *m in ms) {
        if (group >= (NSInteger)m.numberOfRanges) continue;
        NSRange r = [m rangeAtIndex:group];
        if (r.location == NSNotFound) continue;
        [out addObject:[text substringWithRange:r]];
    }
    return out;
}

+ (NSString *)unescapeHTML:(NSString *)text {
    if (text.length == 0) return @"";
    NSMutableString *s = [text mutableCopy];
    NSDictionary *map = @{@"&amp;": @"&", @"&lt;": @"<", @"&gt;": @">", @"&quot;": @"\"", @"&#39;": @"'", @"&apos;": @"'", @"&nbsp;": @" "};
    for (NSString *k in map) [s replaceOccurrencesOfString:k withString:map[k] options:0 range:NSMakeRange(0, s.length)];
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"&#x?([0-9a-fA-F]{2,6});" options:0 error:NULL];
    if (re) {
        NSArray<NSTextCheckingResult *> *ms = [re matchesInString:s options:0 range:NSMakeRange(0, s.length)];
        for (NSInteger i = (NSInteger)ms.count - 1; i >= 0; i--) {
            NSTextCheckingResult *m = ms[i];
            NSRange r1 = [m rangeAtIndex:1];
            if (r1.location == NSNotFound) continue;
            NSString *num = [s substringWithRange:r1];
            BOOL hex = [num.lowercaseString containsString:@"x"] || [[s substringWithRange:NSMakeRange(m.range.location + 2, 1)] isEqualToString:@"x"];
            unsigned int code = 0;
            if (hex) sscanf(num.UTF8String, "%x", &code);
            else code = (unsigned int)num.integerValue;
            if (code > 0 && code < 0x110000) {
                NSString *ch;
                if (code > 0xFFFF) {
                    unsigned int v = code - 0x10000;
                    unichar pair[2] = {(unichar)(0xD800 + (v >> 10)), (unichar)(0xDC00 + (v & 0x3FF))};
                    ch = [NSString stringWithCharacters:pair length:2];
                } else {
                    ch = [NSString stringWithFormat:@"%C", (unichar)code];
                }
                [s replaceCharactersInRange:m.range withString:ch];
            }
        }
    }
    return s;
}

+ (NSString *)normalizedJSONText:(NSString *)text {
    if (text.length == 0) return @"";
    NSString *s = text;
    s = [s stringByReplacingOccurrencesOfString:@"\\/" withString:@"/"];
    s = [s stringByReplacingOccurrencesOfString:@"\\u002F" withString:@"/"];
    s = [s stringByReplacingOccurrencesOfString:@"\\u002f" withString:@"/"];
    s = [s stringByReplacingOccurrencesOfString:@"\\u0026" withString:@"&"];
    s = [s stringByReplacingOccurrencesOfString:@"\\u003D" withString:@"="];
    s = [s stringByReplacingOccurrencesOfString:@"\\u003d" withString:@"="];
    s = [s stringByReplacingOccurrencesOfString:@"\\u003F" withString:@"?"];
    s = [s stringByReplacingOccurrencesOfString:@"\\u003f" withString:@"?"];
    s = [s stringByReplacingOccurrencesOfString:@"\\u0025" withString:@"%"];
    return s;
}

+ (BOOL)looksLikeMediaURL:(NSString *)url {
    NSString *low = url.lowercaseString;
    if (low.length == 0) return NO;
    NSArray *exts = @[@".m3u8", @".mp4", @".m4v", @".mov", @".flv", @".mkv", @".webm", @".ts", @".mp3", @".m4a", @".aac", @".mpd"];
    for (NSString *e in exts) if ([low containsString:e]) return YES;
    if ([low containsString:@"m3u8"] || [low containsString:@"/video/tos/"] || [low containsString:@"douyinvod"] ||
        [low containsString:@"xhscdn.com"] || [low containsString:@"video.weibo"] || [low containsString:@"bilivideo"]) return YES;
    return NO;
}

+ (NSString *)mediaKindOfURL:(NSString *)url {
    NSString *low = url.lowercaseString;
    if ([low containsString:@"m3u8"] || [low containsString:@".mpd"]) return @"hls";
    if ([low containsString:@".mp4"] || [low containsString:@".m4v"] || [low containsString:@".mov"] || [low containsString:@".flv"]) return @"mp4";
    return @"file";
}

+ (NSString *)encodeURIComponent:(NSString *)text {
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.~"];
    return [text stringByAddingPercentEncodingWithAllowedCharacters:allowed] ?: text;
}

+ (NSString *)shareTokenInURL:(NSString *)url after:(NSArray<NSString *> *)prefixes {
    if (url.length == 0) return @"";
    // URL 里可能带 # 或 ? 后缀，也可能整段是「链接 + 提取码:ab12」的粘贴文本；
    // 只认 path 段，遇到分隔符自然停下。
    for (NSString *prefix in prefixes) {
        if (prefix.length == 0) continue;
        NSMutableString *quoted = [prefix mutableCopy];
        [quoted replaceOccurrencesOfString:@"?" withString:@"\\?" options:0
                                     range:NSMakeRange(0, quoted.length)];
        NSString *pattern = [NSString stringWithFormat:@"%@([A-Za-z0-9_-]+)", quoted];
        NSString *v = [self firstMatch:pattern in:url group:1];
        if (v.length == 0) continue;
        // /s/abc-?pwd=1234 这种尾随分隔符不属于 ID
        v = [v stringByTrimmingCharactersInSet:
             [NSCharacterSet characterSetWithCharactersInString:@"-_"]];
        if (v.length) return v;
    }
    return @"";
}

+ (NSString *)queryValue:(NSString *)key inURL:(NSString *)url {
    NSURLComponents *c = [NSURLComponents componentsWithString:url];
    for (NSURLQueryItem *q in c.queryItems) if ([q.name isEqualToString:key]) return q.value ?: @"";
    return @"";
}

+ (NSString *)md5:(NSString *)text {
    const char *c = text.UTF8String;
    unsigned char digest[16];
    CC_MD5(c, (CC_LONG)strlen(c), digest);
    NSMutableString *out = [NSMutableString stringWithCapacity:32];
    for (int i = 0; i < 16; i++) [out appendFormat:@"%02x", digest[i]];
    return out;
}

+ (void)toast:(NSString *)message {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow *win = nil;
        for (UIWindow *w in UIApplication.sharedApplication.windows) if (w.isKeyWindow) { win = w; break; }
        if (!win) win = UIApplication.sharedApplication.windows.firstObject;
        if (!win) return;
        UILabel *lab = [LHTheme label:message font:[LHTheme f:14 w:UIFontWeightMedium] color:[LHTheme resolve:[LHTheme text]]];
        lab.numberOfLines = 0;
        lab.textAlignment = NSTextAlignmentCenter;
        CGSize size = [lab sizeThatFits:CGSizeMake(MIN(win.bounds.size.width - 96, 320), 400)];

        UIView *box = [UIView new];
        box.frame = CGRectMake(0, 0, size.width + 34, size.height + 24);
        box.center = CGPointMake(win.bounds.size.width / 2, win.bounds.size.height - 150);
        box.layer.cornerRadius = 16;
        box.layer.cornerCurve = kCACornerCurveContinuous;
        box.layer.shadowColor = UIColor.blackColor.CGColor;
        box.layer.shadowOpacity = 0.28;
        box.layer.shadowRadius = 18;
        box.layer.shadowOffset = CGSizeMake(0, 8);

        UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterial]];
        blur.frame = box.bounds;
        blur.layer.cornerRadius = 16;
        blur.layer.cornerCurve = kCACornerCurveContinuous;
        blur.clipsToBounds = YES;
        [box addSubview:blur];

        UIView *tint = [[UIView alloc] initWithFrame:box.bounds];
        tint.backgroundColor = [LHTheme glassTint];
        tint.userInteractionEnabled = NO;
        [box addSubview:tint];

        lab.frame = CGRectMake(17, 12, size.width, size.height);
        [box addSubview:lab];

        box.alpha = 0;
        box.transform = CGAffineTransformMakeScale(0.94, 0.94);
        [win addSubview:box];
        [UIView animateWithDuration:0.22 delay:0 usingSpringWithDamping:0.8 initialSpringVelocity:0.6 options:0 animations:^{
            box.alpha = 1;
            box.transform = CGAffineTransformIdentity;
        } completion:^(BOOL finished) {
            [UIView animateWithDuration:0.3 delay:1.7 options:0 animations:^{ box.alpha = 0; } completion:^(BOOL f2) { [box removeFromSuperview]; }];
        }];
    });
}

+ (void)haptic {
    UIImpactFeedbackGenerator *g = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    [g impactOccurred];
}

+ (NSString *)nowString {
    NSDateFormatter *f = [NSDateFormatter new];
    f.dateFormat = @"MM-dd HH:mm";
    return [f stringFromDate:[NSDate date]];
}

+ (UIViewController *)topViewController {
    UIWindow *win = nil;
    for (UIWindow *w in UIApplication.sharedApplication.windows) if (w.isKeyWindow) { win = w; break; }
    if (!win) win = UIApplication.sharedApplication.windows.firstObject;
    UIViewController *vc = win.rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    if ([vc isKindOfClass:UINavigationController.class]) vc = ((UINavigationController *)vc).topViewController;
    if ([vc isKindOfClass:UITabBarController.class]) {
        vc = ((UITabBarController *)vc).selectedViewController;
        if ([vc isKindOfClass:UINavigationController.class]) vc = ((UINavigationController *)vc).topViewController;
    }
    return vc;
}

+ (void)openURL:(NSString *)url {
    NSURL *u = [NSURL URLWithString:url];
    if (!u) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        [UIApplication.sharedApplication openURL:u options:@{} completionHandler:nil];
    });
}

@end

#pragma mark - 主题

NSString *const LHAppearanceDidChangeNotification = @"LHAppearanceDidChangeNotification";

#pragma mark 渐变主按钮

@interface LHTheme (ThemePrivate)
+ (UIColor *)dark:(NSInteger)dark light:(NSInteger)light;
@end

/// 主操作按钮：底色是主题蓝的对角渐变，比纯色更有层次（参考 Linear / Craft 的 CTA）
@interface LHGradientButton : UIButton
@property (nonatomic, strong) CAGradientLayer *gradient;
@property (nonatomic, strong) CAGradientLayer *gloss;
@property (nonatomic, strong) CAGradientLayer *rim;
@property (nonatomic, strong) CAShapeLayer *rimMask;
@end

@implementation LHGradientButton

- (instancetype)initWithFrame:(CGRect)frame {
    if (self = [super initWithFrame:frame]) {
        _gradient = [CAGradientLayer layer];
        _gradient.colors = @[(id)[[LHTheme resolve:[[LHTheme accent] colorWithAlphaComponent:0.95]] CGColor],
                             (id)[[LHTheme resolve:[LHTheme dark:0x3F6AE0 light:0x2B57D8]] CGColor]];
        _gradient.startPoint = CGPointMake(0, 0);
        _gradient.endPoint = CGPointMake(1, 1);
        [self.layer insertSublayer:_gradient atIndex:0];

        // 上缘高光 + 斜向光泽，让纯色按钮有玻璃厚度
        _gloss = [CAGradientLayer layer];
        _gloss.colors = @[(id)[UIColor colorWithWhite:1 alpha:0.26].CGColor,
                          (id)[UIColor colorWithWhite:1 alpha:0.05].CGColor,
                          (id)[UIColor clearColor].CGColor];
        _gloss.locations = @[@0.0, @0.45, @1.0];
        _gloss.startPoint = CGPointMake(0, 0);
        _gloss.endPoint = CGPointMake(0.35, 1);
        [self.layer insertSublayer:_gloss above:_gradient];

        _rim = [CAGradientLayer layer];
        _rim.colors = @[(id)[UIColor colorWithWhite:1 alpha:0.55].CGColor,
                        (id)[UIColor colorWithWhite:1 alpha:0.06].CGColor,
                        (id)[UIColor colorWithWhite:1 alpha:0.22].CGColor];
        _rim.startPoint = CGPointMake(0, 0);
        _rim.endPoint = CGPointMake(1, 1);
        _rimMask = [CAShapeLayer layer];
        _rimMask.fillColor = UIColor.clearColor.CGColor;
        _rimMask.strokeColor = UIColor.whiteColor.CGColor;
        _rimMask.lineWidth = 1.0;
        _rim.mask = _rimMask;
        [self.layer insertSublayer:_rim above:_gloss];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.gradient.frame = self.bounds;
    self.gradient.cornerRadius = self.layer.cornerRadius;
    self.gloss.frame = self.bounds;
    self.gloss.cornerRadius = self.layer.cornerRadius;
    self.rim.frame = self.bounds;
    CGFloat radius = MAX(0, self.layer.cornerRadius - 0.5);
    self.rimMask.path = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(self.bounds, 0.5, 0.5)
                                                 cornerRadius:radius].CGPath;
    [CATransaction commit];
}

@end


static NSString *const kLHAppearanceKey = @"LHAppearance";
static __weak UIWindow *LHThemeWindow;

#pragma mark 玻璃卡片

/// 半透明卡面 + 1px 渐变描边：模拟液态玻璃的边缘高光
@interface LHCardView : UIView
@property (nonatomic, strong) CAGradientLayer *rimLayer;
@property (nonatomic, strong) CAShapeLayer *rimMask;
@end

@implementation LHCardView

- (instancetype)initWithFrame:(CGRect)frame {
    if (self = [super initWithFrame:frame]) {
        self.backgroundColor = [LHTheme glassSurface];
        self.layer.cornerRadius = 18;
        self.layer.cornerCurve = kCACornerCurveContinuous;

        _rimLayer = [CAGradientLayer layer];
        _rimLayer.startPoint = CGPointMake(0, 0);
        _rimLayer.endPoint = CGPointMake(1, 1);
        _rimMask = [CAShapeLayer layer];
        _rimMask.fillColor = UIColor.clearColor.CGColor;
        _rimMask.strokeColor = UIColor.whiteColor.CGColor;
        _rimMask.lineWidth = 1.0;
        _rimLayer.mask = _rimMask;
        [self.layer addSublayer:_rimLayer];

        [self applyTheme];
    }
    return self;
}

- (void)applyTheme {
    // 参考文析助手：实色卡片 + 极细描边，去掉毛玻璃的灰雾感
    BOOL dark = [LHTheme isDark];
    UIColor *edge = dark ? [UIColor colorWithWhite:1 alpha:0.08] : [[LHTheme resolve:[LHTheme line]] colorWithAlphaComponent:0.9];
    self.rimLayer.colors = @[(id)edge.CGColor, (id)edge.CGColor, (id)edge.CGColor];
    self.rimLayer.locations = @[@0.0, @0.55, @1.0];
    self.backgroundColor = [LHTheme card];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.rimLayer.frame = self.bounds;
    CGFloat radius = MAX(0, self.layer.cornerRadius - 0.5);
    self.rimMask.path = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(self.bounds, 0.5, 0.5)
                                                 cornerRadius:radius].CGPath;
    [CATransaction commit];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (previousTraitCollection.userInterfaceStyle != self.traitCollection.userInterfaceStyle) {
        [self applyTheme];
    }
}

@end

@implementation LHTheme

+ (UIColor *)hex:(NSInteger)v {
    return [UIColor colorWithRed:((v >> 16) & 0xFF) / 255.0 green:((v >> 8) & 0xFF) / 255.0 blue:(v & 0xFF) / 255.0 alpha:1.0];
}

/// 双主题色：深色用 dark，浅色用 light，跟随 trait 自动解析
+ (UIColor *)dark:(NSInteger)dark light:(NSInteger)light {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        return [LHTheme hex:(tc.userInterfaceStyle == UIUserInterfaceStyleDark ? dark : light)];
    }];
}

+ (LHAppearance)appearance {
    NSInteger v = [[NSUserDefaults standardUserDefaults] integerForKey:kLHAppearanceKey];
    if (v < LHAppearanceSystem || v > LHAppearanceDark) return LHAppearanceSystem;
    return (LHAppearance)v;
}

+ (void)bindWindow:(UIWindow *)window {
    LHThemeWindow = window;
    window.overrideUserInterfaceStyle = [self interfaceStyle];
}

+ (void)setAppearance:(LHAppearance)appearance {
    [[NSUserDefaults standardUserDefaults] setInteger:appearance forKey:kLHAppearanceKey];
    [[NSUserDefaults standardUserDefaults] synchronize];

    UIWindow *win = LHThemeWindow;
    if (!win) {
        for (UIWindow *w in UIApplication.sharedApplication.windows) {
            if (w.isKeyWindow) { win = w; break; }
        }
    }
    if (!win) win = UIApplication.sharedApplication.windows.firstObject;
    win.overrideUserInterfaceStyle = [self interfaceStyle];

    // 图标是按当前主题着色的位图，必须重建界面才能正确换色；
    // 延后一轮，避免在按钮回调里释放正在执行方法的控制器
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:LHAppearanceDidChangeNotification object:nil];
    });
}

+ (UIUserInterfaceStyle)interfaceStyle {
    switch ([self appearance]) {
        case LHAppearanceLight: return UIUserInterfaceStyleLight;
        case LHAppearanceDark: return UIUserInterfaceStyleDark;
        default: return UIUserInterfaceStyleUnspecified;
    }
}

+ (BOOL)isDark {
    LHAppearance a = [self appearance];
    if (a == LHAppearanceDark) return YES;
    if (a == LHAppearanceLight) return NO;
    UIWindow *win = LHThemeWindow;
    if (!win) {
        for (UIWindow *w in UIApplication.sharedApplication.windows) {
            if (w.isKeyWindow) { win = w; break; }
        }
    }
    if (win) return win.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    return [UIScreen mainScreen].traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
}

+ (NSString *)appearanceName:(LHAppearance)appearance {
    switch (appearance) {
        case LHAppearanceLight: return @"浅色";
        case LHAppearanceDark: return @"深色";
        default: return @"跟随系统";
    }
}

+ (UIColor *)resolve:(UIColor *)color {
    if (!color) return UIColor.clearColor;
    UITraitCollection *tc = [UITraitCollection traitCollectionWithUserInterfaceStyle:([self isDark] ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight)];
    return [color resolvedColorWithTraitCollection:tc];
}

+ (UIColor *)bg { return [self dark:0x0A0C11 light:0xF3F5FA]; }
+ (UIColor *)bgSoft { return [self dark:0x10141C light:0xFFFFFF]; }
+ (UIColor *)card { return [self dark:0x161B25 light:0xFFFFFF]; }
+ (UIColor *)cardHi { return [self dark:0x1E2532 light:0xEDF1F8]; }
+ (UIColor *)fill { return [self dark:0x1B2230 light:0xF1F4FA]; }
+ (UIColor *)line { return [self dark:0x272F3F light:0xE3E8F1]; }
+ (UIColor *)text { return [self dark:0xF3F5F9 light:0x11141B]; }
+ (UIColor *)textDim { return [self dark:0x98A1B4 light:0x565F70]; }
+ (UIColor *)textFaint { return [self dark:0x7B869B light:0x6E7789]; }
+ (UIColor *)accent { return [self dark:0x5B8CFF light:0x3A6DF0]; }
+ (UIColor *)accent2 { return [self dark:0x22D3EE light:0x0E93AC]; }
+ (UIColor *)success { return [self dark:0x34D399 light:0x0E9E68]; }
+ (UIColor *)danger { return [self dark:0xF87171 light:0xD94848]; }
+ (UIColor *)warn { return [self dark:0xFBBF24 light:0xB87A06]; }
+ (UIColor *)glowA { return [self dark:0x0C1226 light:0xE7EEFF]; }
+ (UIColor *)glowB { return [self dark:0x0F1A33 light:0xEFF6FF]; }

+ (UIColor *)glassSurface {
    // 新版改为实色卡面：浅色接近纯白，深色接近炭灰，避免灰雾感
    UIColor *base = [self dark:0x181D27 light:0xFFFFFF];
    return [base colorWithAlphaComponent:[self isDark] ? 0.94 : 0.98];
}

+ (UIColor *)glassTint {
    UIColor *base = [self dark:0x0F1521 light:0xFFFFFF];
    return [base colorWithAlphaComponent:[self isDark] ? 0.55 : 0.70];
}

+ (UIColor *)colorForKind:(LHLinkKind)kind {
    switch (kind) {
        case LHLinkKindShortVideo: return [self dark:0xFF6B8A light:0xE0446B];
        case LHLinkKindCloud: return [self dark:0x3DDC97 light:0x0F9E6B];
        case LHLinkKindGitHub: return [self dark:0xC9D1DC light:0x3C4454];
        case LHLinkKindMagnet: return [self dark:0xF7B267 light:0xC07614];
        case LHLinkKindTorrent: return [self dark:0xF7B267 light:0xC07614];
        case LHLinkKindDirect: return [self dark:0x7AA2FF light:0x3A6DF0];
        case LHLinkKindWeb: return [self dark:0x9AA6FF light:0x5B63D8];
        default: return [self textDim];
    }
}

+ (UIColor *)softColorForKind:(LHLinkKind)kind {
    return [[self colorForKind:kind] colorWithAlphaComponent:[self isDark] ? 0.16 : 0.10];
}

+ (UIFont *)f:(CGFloat)size w:(UIFontWeight)weight {
    UIFont *base = [UIFont systemFontOfSize:size weight:weight];
    UIFontDescriptor *d = [base.fontDescriptor fontDescriptorWithDesign:UIFontDescriptorSystemDesignRounded];
    if (d) {
        UIFont *rounded = [UIFont fontWithDescriptor:d size:size];
        if (rounded) return rounded;
    }
    return base;
}

+ (UILabel *)label:(NSString *)text font:(UIFont *)font color:(UIColor *)color {
    UILabel *l = [UILabel new];
    l.text = text;
    l.font = font;
    l.textColor = color;
    return l;
}

+ (UIView *)cardView {
    UIView *v = [[LHCardView alloc] initWithFrame:CGRectZero];
    v.translatesAutoresizingMaskIntoConstraints = NO;
    return v;
}

+ (UIView *)glassCell {
    UIView *v = [[LHCardView alloc] initWithFrame:CGRectZero];
    v.layer.cornerRadius = 16;
    v.translatesAutoresizingMaskIntoConstraints = NO;
    return v;
}

+ (void)cardShadow:(UIView *)view {
    view.layer.shadowColor = UIColor.blackColor.CGColor;
    view.layer.shadowOpacity = [self isDark] ? 0.36 : 0.07;
    view.layer.shadowRadius = [self isDark] ? 20 : 18;
    view.layer.shadowOffset = CGSizeMake(0, 8);
    view.layer.masksToBounds = NO;
    view.layer.shouldRasterize = NO;
}

+ (void)round:(UIView *)view radius:(CGFloat)radius {
    view.layer.cornerRadius = radius;
    view.layer.cornerCurve = kCACornerCurveContinuous;
    view.layer.masksToBounds = YES;
}

+ (void)glow:(UIView *)view color:(UIColor *)color radius:(CGFloat)radius {
    view.layer.shadowColor = [[self resolve:color] CGColor];
    view.layer.shadowOpacity = 0.35;
    view.layer.shadowRadius = radius;
    view.layer.shadowOffset = CGSizeMake(0, 6);
}

+ (UIImage *)symbol:(NSString *)name size:(CGFloat)size color:(UIColor *)color {
    UIImageConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:size weight:UIImageSymbolWeightSemibold];
    UIImage *img = [UIImage systemImageNamed:name withConfiguration:cfg];
    return [img imageWithTintColor:[self resolve:color] renderingMode:UIImageRenderingModeAlwaysOriginal];
}

+ (void)stylePrimary:(UIButton *)button {
    button.backgroundColor = [self accent];
    [button setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    button.titleLabel.font = [self f:16 w:UIFontWeightSemibold];
    button.layer.cornerRadius = 14;
    button.layer.cornerCurve = kCACornerCurveContinuous;
    button.layer.shadowColor = [[self resolve:[self accent]] CGColor];
    button.layer.shadowOpacity = [self isDark] ? 0.28 : 0.18;
    button.layer.shadowRadius = 10;
    button.layer.shadowOffset = CGSizeMake(0, 4);
}

+ (void)styleGhost:(UIButton *)button {
    button.backgroundColor = [self cardHi];
    [button setTitleColor:[self text] forState:UIControlStateNormal];
    button.titleLabel.font = [self f:15 w:UIFontWeightSemibold];
    button.layer.cornerRadius = 14;
    button.layer.cornerCurve = kCACornerCurveContinuous;
}

+ (UIButton *)primaryButton:(NSString *)title symbol:(nullable NSString *)symbol {
    UIButton *b = [[LHGradientButton alloc] initWithFrame:CGRectZero];
    [b setTitle:title forState:UIControlStateNormal];
    if (symbol.length) {
        [b setImage:[self symbol:symbol size:16 color:UIColor.whiteColor] forState:UIControlStateNormal];
        b.tintColor = UIColor.whiteColor;
        b.imageEdgeInsets = UIEdgeInsetsMake(0, -6, 0, 0);
    }
    [self stylePrimary:b];
    b.translatesAutoresizingMaskIntoConstraints = NO;
    return b;
}

+ (UIButton *)ghostButton:(NSString *)title symbol:(nullable NSString *)symbol {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:title forState:UIControlStateNormal];
    if (symbol.length) {
        [b setImage:[self symbol:symbol size:15 color:[self text]] forState:UIControlStateNormal];
        b.tintColor = [self text];
        b.imageEdgeInsets = UIEdgeInsetsMake(0, -6, 0, 0);
    }
    [self styleGhost:b];
    b.translatesAutoresizingMaskIntoConstraints = NO;
    return b;
}

+ (void)press:(UIView *)view {
    [UIView animateWithDuration:0.13 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionCurveEaseOut animations:^{
        view.transform = CGAffineTransformMakeScale(0.97, 0.97);
    } completion:nil];
}

+ (void)release:(UIView *)view {
    [UIView animateWithDuration:0.34 delay:0 usingSpringWithDamping:0.62 initialSpringVelocity:0.6 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{
        view.transform = CGAffineTransformIdentity;
    } completion:nil];
}

@end

#pragma mark - 链接识别

@implementation LHLinkDetector

+ (nullable NSString *)extractURLFromText:(NSString *)text {
    if (text.length == 0) return nil;
    NSString *trim = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSRange m = [trim rangeOfString:@"magnet:?"];
    if (m.location != NSNotFound) {
        NSString *tail = [trim substringFromIndex:m.location];
        NSRange sp = [tail rangeOfString:@" "];
        if (sp.location != NSNotFound) tail = [tail substringToIndex:sp.location];
        return tail;
    }
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"(https?://[^\\s\"'<>，。；、）】\\]]+)" options:NSRegularExpressionCaseInsensitive error:NULL];
    NSTextCheckingResult *r = [re firstMatchInString:trim options:0 range:NSMakeRange(0, trim.length)];
    if (r) {
        NSString *u = [trim substringWithRange:[r rangeAtIndex:1]];
        while (u.length) {
            NSString *last = [u substringFromIndex:u.length - 1];
            if ([@",.;:!?，。" containsString:last]) u = [u substringToIndex:u.length - 1];
            else break;
        }
        return u;
    }
    return nil;
}

+ (LHLinkKind)kindOfURL:(NSString *)url {
    NSString *low = url.lowercaseString;
    if ([low hasPrefix:@"magnet:"]) return LHLinkKindMagnet;
    if ([low containsString:@".torrent"]) return LHLinkKindTorrent;

    NSString *host = [NSURLComponents componentsWithString:low].host ?: low;

    // 微盘挂在 weibo.com 下，先于短视频判定，否则会被当成微博视频
    if ([host hasSuffix:@"vdisk.weibo.com"] || [host hasSuffix:@"vdisk.weibo.cn"]) return LHLinkKindCloud;

    NSArray *shortVideo = @[@"douyin.com", @"iesdouyin.com", @"kuaishou.com", @"chenzhongtech.com", @"xhslink.com",
                            @"xiaohongshu.com", @"weibo.com", @"weibo.cn", @"bilibili.com", @"b23.tv", @"ixigua.com",
                            @"pearvideo.com", @"haokan.baidu.com", @"pipix.com", @"huoshan.com", @"douyinpic.com"];
    for (NSString *h in shortVideo) if ([host hasSuffix:h]) return LHLinkKindShortVideo;

    NSArray *cloud = @[@"pan.baidu.com", @"yun.baidu.com", @"alipan.com", @"aliyundrive.com", @"pan.quark.cn",
                       @"pan.uc.cn", @"drive.quark.cn", @"drive.uc.cn",
                       @"123pan.com", @"123684.com", @"123865.com", @"123912.com", @"123592.com", @"123pan.cn",
                       @"lanzou", @"ilanzou", @"1drv.ms", @"onedrive.live.com",
                       @"drive.google.com", @"dropbox.com", @"jianguoyun.com", @"115.com", @"115cdn.com",
                       @"pan.xunlei.com", @"weiyun.com", @"cloud.huawei.com", @"i.mi.com",
                       @"mypikpak.com", @"pikpak.com", @"vdisk.weibo.com",
                       @"cloud.189.cn", @"caiyun.139.com", @"yun.139.com", @"alist"];
    for (NSString *h in cloud) if ([host hasSuffix:h] || [host containsString:h]) return LHLinkKindCloud;

    if ([host hasSuffix:@"github.com"] || [host hasSuffix:@"githubusercontent.com"] || [host hasSuffix:@"github.io"]) return LHLinkKindGitHub;

    if ([self looksLikeMedia:low]) return LHLinkKindDirect;
    if ([low containsString:@".zip"] || [low containsString:@".dmg"] || [low containsString:@".ipa"] ||
        [low containsString:@".pdf"] || [low containsString:@".apk"] || [low containsString:@".exe"] ||
        [low containsString:@".rar"] || [low containsString:@".7z"]) return LHLinkKindDirect;
    return LHLinkKindWeb;
}

+ (BOOL)looksLikeMedia:(NSString *)low {
    NSArray *exts = @[@".m3u8", @".mp4", @".m4v", @".mov", @".flv", @".mkv", @".webm", @".ts", @".mp3", @".m4a", @".aac", @".mpd", @".wav"];
    for (NSString *e in exts) if ([low containsString:e]) return YES;
    return NO;
}

+ (NSString *)kindName:(LHLinkKind)kind {
    switch (kind) {
        case LHLinkKindDirect: return @"直链";
        case LHLinkKindWeb: return @"网页";
        case LHLinkKindShortVideo: return @"短视频";
        case LHLinkKindCloud: return @"网盘";
        case LHLinkKindGitHub: return @"GitHub";
        case LHLinkKindMagnet: return @"磁力";
        case LHLinkKindTorrent: return @"种子";
        default: return @"未知";
    }
}

+ (NSString *)symbolForKind:(LHLinkKind)kind {
    switch (kind) {
        case LHLinkKindDirect: return @"bolt.horizontal.fill";
        case LHLinkKindWeb: return @"globe.asia.australia.fill";
        case LHLinkKindShortVideo: return @"play.rectangle.fill";
        case LHLinkKindCloud: return @"externaldrive.fill.badge.icloud";
        case LHLinkKindGitHub: return @"chevron.left.forwardslash.chevron.right";
        case LHLinkKindMagnet: return @"dot.radiowaves.left.and.right";
        case LHLinkKindTorrent: return @"arrow.down.doc.fill";
        default: return @"link";
    }
}

+ (NSArray<NSString *> *)supportedExamples {
    return @[@"抖音 / 快手 / 小红书 / B站 分享链接",
             @"阿里云盘 / WebDAV 网盘分享",
             @"网页视频（自动嗅探 m3u8 / mp4）",
             @"GitHub 仓库 / Release / 单文件",
             @"magnet:?xt=urn:btih:… 磁力链接"];
}

@end
