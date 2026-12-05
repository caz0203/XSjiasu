#import "LHUI.h"
#import "LHLinkUI.h"
#import "LHLinkServer.h"
#import "LHPanKit.h"
#import "LHPanCenter.h"
#import "LHUIDiscover.h"

static NSString *LHHostOf(NSString *url) {
    NSString *h = [NSURLComponents componentsWithString:url].host ?: @"";
    return h.length ? h : url;
}

static UIView *LHIconBadge(NSString *symbol, UIColor *color, CGFloat size) {
    UIView *box = [UIView new];
    box.translatesAutoresizingMaskIntoConstraints = NO;
    box.backgroundColor = [color colorWithAlphaComponent:0.16];
    box.layer.cornerRadius = size * 0.28;
    box.layer.cornerCurve = kCACornerCurveContinuous;
    UIImageView *iv = [[UIImageView alloc] initWithImage:[LHTheme symbol:symbol size:size * 0.44 color:color]];
    iv.translatesAutoresizingMaskIntoConstraints = NO;
    iv.contentMode = UIViewContentModeScaleAspectFit;
    [box addSubview:iv];
    [NSLayoutConstraint activateConstraints:@[
        [box.widthAnchor constraintEqualToConstant:size],
        [box.heightAnchor constraintEqualToConstant:size],
        [iv.centerXAnchor constraintEqualToAnchor:box.centerXAnchor],
        [iv.centerYAnchor constraintEqualToAnchor:box.centerYAnchor]
    ]];
    return box;
}

static NSString *LHFileNameForVariant(LHResolvedItem *item, LHMediaVariant *v) {
    NSString *base = [LHTools sanitizeFileName:item.title.length ? item.title : @"视频"];
    NSString *ext = [LHTools mediaKindOfURL:v.url];
    NSString *use = [ext isEqualToString:@"hls"] ? @"ts" : ([ext isEqualToString:@"mp4"] ? @"mp4" : @"");
    if (use.length == 0) return nil;
    if (![[base pathExtension].lowercaseString isEqualToString:use]) {
        base = [base stringByAppendingPathExtension:use];
    }
    return base;
}

#pragma mark - 首页

@interface LHHomeViewController () <UITextViewDelegate>
@property (nonatomic, strong) UIScrollView *scroll;
@property (nonatomic, strong) UIStackView *stack;
@property (nonatomic, strong) UITextView *input;
@property (nonatomic, strong) UILabel *placeholder;
@property (nonatomic, strong) UILabel *hint;
@property (nonatomic, strong) UIButton *resolveButton;
@property (nonatomic, strong) UIButton *linkButton;
@property (nonatomic, strong) UIStackView *recentStack;
@property (nonatomic, strong) UIView *recentHeader;
@property (nonatomic, strong) UIView *loadingOverlay;
@property (nonatomic, copy) NSString *pendingLink;
@property (nonatomic, strong) UILabel *recognizeLabel;
@property (nonatomic, strong) UIView *favCard;
@property (nonatomic, strong) UIStackView *favStack;
@property (nonatomic, strong) UILabel *favCountLabel;
@property (nonatomic, strong) UIControl *clipBanner;
@property (nonatomic, strong) UILabel *clipLabel;
@property (nonatomic, copy) NSString *clipURL;
@end

@implementation LHHomeViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.backButtonDisplayMode = UINavigationItemBackButtonDisplayModeMinimal;
    self.view.backgroundColor = [LHTheme bg];

    // 首页沉浸式：导航栏完全透明，背景渐变一直延伸到状态栏
    UINavigationBarAppearance *clear = [UINavigationBarAppearance new];
    [clear configureWithTransparentBackground];
    clear.backgroundColor = [UIColor clearColor];
    clear.shadowColor = [UIColor clearColor];
    self.navigationController.navigationBar.standardAppearance = clear;
    self.navigationController.navigationBar.scrollEdgeAppearance = clear;
    self.navigationController.navigationBar.compactAppearance = clear;

    UIView *backdrop = [LHUIStyle backdrop];
    [self.view addSubview:backdrop];
    [NSLayoutConstraint activateConstraints:@[
        [backdrop.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [backdrop.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [backdrop.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [backdrop.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];

    self.scroll = [UIScrollView new];
    self.scroll.translatesAutoresizingMaskIntoConstraints = NO;
    self.scroll.showsVerticalScrollIndicator = NO;
    self.scroll.alwaysBounceVertical = YES;
    self.scroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    [self.view addSubview:self.scroll];
    [NSLayoutConstraint activateConstraints:@[
        [self.scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];

    self.stack = [[UIStackView alloc] init];
    self.stack.axis = UILayoutConstraintAxisVertical;
    self.stack.spacing = 16;
    self.stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.scroll addSubview:self.stack];
    [LHUIStyle pinColumnInScroll:self.stack scroll:self.scroll inset:18];
    [NSLayoutConstraint activateConstraints:@[
        [self.stack.topAnchor constraintEqualToAnchor:self.scroll.contentLayoutGuide.topAnchor constant:10],
        [self.stack.bottomAnchor constraintEqualToAnchor:self.scroll.contentLayoutGuide.bottomAnchor constant:-30]
    ]];

    [self buildHeader];
    [self buildClipboardBanner];
    [self buildInputCard];
    [self buildEntries];
    [self buildRecent];
    [self buildFooter];
    [self buildLoadingOverlay];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(handleOpenLink:) name:LHOpenLinkNotification object:nil];
    // 键盘弹起时给滚动区垫底，最后一张卡片不会被键盘挡住
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(keyboardChanged:) name:UIKeyboardWillShowNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(keyboardChanged:) name:UIKeyboardWillHideNotification object:nil];
    if (self.pendingLink.length) {
        NSString *p = self.pendingLink;
        self.pendingLink = nil;
        [self fillLink:p autoResolve:YES];
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:YES animated:animated];
    [self reloadRecent];
    [self reloadFavorites];
    [self checkClipboard];
    [self refreshLinkState];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (self.navigationController.viewControllers.firstObject == self) {
        [self.navigationController setNavigationBarHidden:NO animated:animated];
    }
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)keyboardChanged:(NSNotification *)note {
    BOOL showing = ![note.name isEqualToString:UIKeyboardWillHideNotification];
    CGRect end = [note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    CGFloat overlap = showing ? MAX(0, CGRectGetHeight(self.view.bounds) - CGRectGetMinY([self.view convertRect:end fromView:nil])) : 0;
    // 首页底部已经有胶囊的让位，键盘再叠加会多出一大截空白；只补键盘超出的部分
    CGFloat safe = self.view.safeAreaInsets.bottom;
    CGFloat extra = showing ? MAX(0, overlap - safe) : 0;
    UIEdgeInsets inset = self.scroll.contentInset;
    if (fabs(inset.bottom - extra) < 0.5) return;
    inset.bottom = extra;
    [UIView animateWithDuration:0.24 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        self.scroll.contentInset = inset;
        self.scroll.scrollIndicatorInsets = inset;
    } completion:nil];
}

- (void)buildHeader {
    UIButton *link = [UIButton buttonWithType:UIButtonTypeSystem];
    link.titleLabel.font = [LHTheme f:12.5 w:UIFontWeightSemibold];
    link.layer.cornerRadius = 19;
    link.imageEdgeInsets = UIEdgeInsetsMake(0, -3, 0, 3);
    link.titleEdgeInsets = UIEdgeInsetsMake(0, 3, 0, -3);
    [link addTarget:self action:@selector(openLinkTapped) forControlEvents:UIControlEventTouchUpInside];
    self.linkButton = link;
    [self refreshLinkState];

    UIView *head = [LHUIStyle pageHeader:@"分享解析" subtitle:@"粘贴链接、网盘分享或磁力，一键解析" accessoryView:link width:74];
    [self.stack addArrangedSubview:head];
    [self.stack setCustomSpacing:8 afterView:head];
}

/// 互联开着的时候胶囊变绿，回到首页一眼能看出来服务还在跑
- (void)refreshLinkState {
    if (!self.linkButton) return;
    BOOL on = [LHLinkServer shared].isRunning;
    UIColor *tint = on ? [UIColor systemGreenColor] : [LHTheme accent];
    NSString *title = on ? @"互联中" : @"互联";
    [self.linkButton setTitle:title forState:UIControlStateNormal];
    [self.linkButton setImage:[LHTheme symbol:@"antenna.radiowaves.left.and.right" size:13 color:tint]
                     forState:UIControlStateNormal];
    [self.linkButton setTitleColor:tint forState:UIControlStateNormal];
    self.linkButton.tintColor = tint;
    self.linkButton.backgroundColor = [tint colorWithAlphaComponent:on ? 0.15 : 0.10];
    self.linkButton.accessibilityLabel = on ? @"设备互联已开启" : @"设备互联";
}

- (void)buildClipboardBanner {
    UIControl *bar = [UIControl new];
    bar.backgroundColor = [[LHTheme accent] colorWithAlphaComponent:0.10];
    bar.layer.cornerRadius = 14;
    bar.layer.cornerCurve = kCACornerCurveContinuous;
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    [bar.heightAnchor constraintEqualToConstant:46].active = YES;
    [bar addTarget:self action:@selector(useClipboard) forControlEvents:UIControlEventTouchUpInside];
    bar.hidden = YES;
    [self.stack addArrangedSubview:bar];
    self.clipBanner = bar;

    UIImageView *icon = [[UIImageView alloc] initWithImage:[LHTheme symbol:@"doc.on.clipboard.fill" size:15 color:[LHTheme accent]]];
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    icon.userInteractionEnabled = NO;
    [bar addSubview:icon];

    UILabel *text = [LHTheme label:@"检测到剪贴板里的链接" font:[LHTheme f:13 w:UIFontWeightMedium] color:[LHTheme accent]];
    text.translatesAutoresizingMaskIntoConstraints = NO;
    text.userInteractionEnabled = NO;
    text.lineBreakMode = NSLineBreakByTruncatingMiddle;
    [bar addSubview:text];
    self.clipLabel = text;

    UILabel *action = [LHTheme label:@"粘贴" font:[LHTheme f:12.5 w:UIFontWeightSemibold] color:UIColor.whiteColor];
    action.textAlignment = NSTextAlignmentCenter;
    action.backgroundColor = [LHTheme accent];
    action.layer.cornerRadius = 12;
    action.layer.cornerCurve = kCACornerCurveContinuous;
    action.layer.masksToBounds = YES;
    action.translatesAutoresizingMaskIntoConstraints = NO;
    action.userInteractionEnabled = NO;
    [bar addSubview:action];

    [NSLayoutConstraint activateConstraints:@[
        [icon.leadingAnchor constraintEqualToAnchor:bar.leadingAnchor constant:14],
        [icon.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],
        [text.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:8],
        [text.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],
        [text.trailingAnchor constraintLessThanOrEqualToAnchor:action.leadingAnchor constant:-8],
        [action.trailingAnchor constraintEqualToAnchor:bar.trailingAnchor constant:-8],
        [action.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],
        [action.widthAnchor constraintEqualToConstant:54],
        [action.heightAnchor constraintEqualToConstant:26]
    ]];
    [self.stack setCustomSpacing:10 afterView:bar];
}

- (void)checkClipboard {
    if (![LHStore shared].clipboardDetect) {
        self.clipBanner.hidden = YES;
        return;
    }
    UIPasteboard *pb = UIPasteboard.generalPasteboard;
    // iOS 16 用模式检测，不读取内容就不会弹「允许粘贴」
    [pb detectPatternsForPatterns:[NSSet setWithObject:UIPasteboardDetectionPatternProbableWebURL]
                completionHandler:^(NSSet<UIPasteboardDetectionPattern> *patterns, NSError *error) {
        BOOL has = [patterns containsObject:UIPasteboardDetectionPatternProbableWebURL];
        NSString *current = self.input.text ?: @"";
        dispatch_async(dispatch_get_main_queue(), ^{
            BOOL show = has && current.length == 0;
            if (self.clipBanner.hidden == !show) return;
            self.clipBanner.hidden = !show;
            if (show) {
                self.clipBanner.alpha = 0;
                [UIView animateWithDuration:0.24 animations:^{ self.clipBanner.alpha = 1; }];
            }
        });
    }];
}

- (void)useClipboard {
    NSString *text = UIPasteboard.generalPasteboard.string ?: @"";
    if (text.length == 0) {
        [LHTools toast:@"剪贴板是空的"];
        return;
    }
    self.clipBanner.hidden = YES;
    [self fillLink:text autoResolve:NO];
    [LHTools haptic];
}

- (void)buildInputCard {
    UIView *card = [LHUIStyle glassCard];
    card.layer.cornerRadius = 20;
    [self.stack addArrangedSubview:card];
    [card.heightAnchor constraintEqualToConstant:232].active = YES;

    UILabel *title = [LHTheme label:@"粘贴内容" font:[LHTheme f:17 w:UIFontWeightBold] color:[LHTheme text]];
    title.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:title];

    self.recognizeLabel = [LHTheme label:@"粘贴分享文案、链接或 magnet" font:[LHTheme f:11.5 w:UIFontWeightMedium] color:[LHTheme textFaint]];
    self.recognizeLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:self.recognizeLabel];

    UIButton *history = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *hcfg = [UIButtonConfiguration plainButtonConfiguration];
    hcfg.title = @"历史";
    hcfg.image = [LHTheme symbol:@"clock.arrow.circlepath" size:12 color:[LHTheme accent]];
    hcfg.imagePadding = 4;
    hcfg.contentInsets = NSDirectionalEdgeInsetsMake(5, 9, 5, 10);
    hcfg.baseForegroundColor = [LHTheme accent];
    hcfg.background.backgroundColor = [[LHTheme accent] colorWithAlphaComponent:0.10];
    hcfg.background.cornerRadius = 13;
    hcfg.titleTextAttributesTransformer = ^NSDictionary<NSAttributedStringKey, id> *(NSDictionary<NSAttributedStringKey, id> *attrs) {
        NSMutableDictionary *m = [attrs mutableCopy];
        m[NSFontAttributeName] = [LHTheme f:12 w:UIFontWeightSemibold];
        return m;
    };
    history.configuration = hcfg;
    [history addTarget:self action:@selector(historyTapped) forControlEvents:UIControlEventTouchUpInside];
    history.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:history];

    self.input = [UITextView new];
    self.input.translatesAutoresizingMaskIntoConstraints = NO;
    self.input.backgroundColor = [UIColor clearColor];
    self.input.textColor = [LHTheme text];
    self.input.font = [LHTheme f:15.5 w:UIFontWeightRegular];
    self.input.textContainerInset = UIEdgeInsetsMake(0, 0, 0, 0);
    self.input.textContainer.lineFragmentPadding = 0;
    self.input.delegate = self;
    self.input.keyboardType = UIKeyboardTypeURL;
    self.input.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.input.autocorrectionType = UITextAutocorrectionTypeNo;
    self.input.showsVerticalScrollIndicator = NO;
    [card addSubview:self.input];

    self.placeholder = [LHTheme label:@"我分享了「旅行影像」\nhttps://pan.quark.cn/s/xxxx\n提取码：a1B2" font:[LHTheme f:15 w:UIFontWeightRegular] color:[LHTheme textFaint]];
    self.placeholder.numberOfLines = 3;
    self.placeholder.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:self.placeholder];

    UIView *divider = [UIView new];
    divider.backgroundColor = [LHTheme line];
    divider.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:divider];

    UIButton *paste = [UIButton buttonWithType:UIButtonTypeSystem];
    paste.backgroundColor = [[LHTheme accent] colorWithAlphaComponent:0.10];
    paste.tintColor = [LHTheme accent];
    paste.layer.cornerRadius = 14;
    paste.layer.cornerCurve = kCACornerCurveContinuous;
    [paste setTitle:@"粘贴" forState:UIControlStateNormal];
    [paste setImage:[LHTheme symbol:@"doc.on.clipboard" size:13 color:[LHTheme accent]] forState:UIControlStateNormal];
    paste.titleLabel.font = [LHTheme f:14 w:UIFontWeightSemibold];
    paste.imageEdgeInsets = UIEdgeInsetsMake(0, -4, 0, 4);
    paste.titleEdgeInsets = UIEdgeInsetsMake(0, 4, 0, -4);
    [paste addTarget:self action:@selector(pasteTapped) forControlEvents:UIControlEventTouchUpInside];
    paste.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:paste];

    self.resolveButton = [LHTheme primaryButton:@"开始解析" symbol:nil];
    self.resolveButton.layer.cornerRadius = 14;
    self.resolveButton.titleLabel.font = [LHTheme f:15.5 w:UIFontWeightBold];
    [self.resolveButton addTarget:self action:@selector(resolveTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.resolveButton addTarget:self action:@selector(buttonDown:) forControlEvents:UIControlEventTouchDown];
    [self.resolveButton addTarget:self action:@selector(buttonUp:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    [card addSubview:self.resolveButton];

    [NSLayoutConstraint activateConstraints:@[
        [title.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:18],
        [title.topAnchor constraintEqualToAnchor:card.topAnchor constant:16],

        [self.recognizeLabel.leadingAnchor constraintEqualToAnchor:title.leadingAnchor],
        [self.recognizeLabel.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:3],
        [self.recognizeLabel.trailingAnchor constraintLessThanOrEqualToAnchor:history.leadingAnchor constant:-8],

        [history.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
        [history.centerYAnchor constraintEqualToAnchor:title.centerYAnchor],
        [history.heightAnchor constraintEqualToConstant:28],

        [self.input.topAnchor constraintEqualToAnchor:card.topAnchor constant:68],
        [self.input.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:18],
        [self.input.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-18],
        [self.input.heightAnchor constraintEqualToConstant:82],

        [self.placeholder.topAnchor constraintEqualToAnchor:self.input.topAnchor],
        [self.placeholder.leadingAnchor constraintEqualToAnchor:self.input.leadingAnchor],
        [self.placeholder.trailingAnchor constraintEqualToAnchor:self.input.trailingAnchor],

        [divider.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16],
        [divider.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16],
        [divider.topAnchor constraintEqualToAnchor:card.topAnchor constant:158],
        [divider.heightAnchor constraintEqualToConstant:0.6],

        [paste.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
        [paste.widthAnchor constraintEqualToConstant:104],
        [paste.heightAnchor constraintEqualToConstant:48],
        [paste.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-14],

        [self.resolveButton.leadingAnchor constraintEqualToAnchor:paste.trailingAnchor constant:10],
        [self.resolveButton.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
        [self.resolveButton.heightAnchor constraintEqualToConstant:48],
        [self.resolveButton.centerYAnchor constraintEqualToAnchor:paste.centerYAnchor]
    ]];

    [self.stack setCustomSpacing:10 afterView:card];
    [self updateRecognition];
}

- (void)buttonDown:(UIButton *)sender {
    [LHTheme press:sender];
}

- (void)buttonUp:(UIButton *)sender {
    [LHTheme release:sender];
}

- (UIControl *)entryCardWithIcon:(NSString *)symbol
                            tint:(UIColor *)tint
                           title:(NSString *)title
                        subtitle:(NSString *)subtitle
                          action:(SEL)action {
    UIControl *card = [UIControl new];
    card.backgroundColor = [LHTheme card];
    card.layer.cornerRadius = 18;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.translatesAutoresizingMaskIntoConstraints = NO;
    [card.heightAnchor constraintEqualToConstant:70].active = YES;
    [card addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [card addTarget:self action:@selector(rowDown:) forControlEvents:UIControlEventTouchDown];
    [card addTarget:self action:@selector(rowUp:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];

    UIView *iconBox = [UIView new];
    iconBox.backgroundColor = [tint colorWithAlphaComponent:0.12];
    iconBox.layer.cornerRadius = 12;
    iconBox.layer.cornerCurve = kCACornerCurveContinuous;
    iconBox.userInteractionEnabled = NO;
    iconBox.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:iconBox];

    UIImageView *icon = [[UIImageView alloc] initWithImage:[LHTheme symbol:symbol size:19 color:tint]];
    icon.contentMode = UIViewContentModeScaleAspectFit;
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    [iconBox addSubview:icon];

    UILabel *t = [LHTheme label:title font:[LHTheme f:15.5 w:UIFontWeightSemibold] color:[LHTheme text]];
    t.userInteractionEnabled = NO;
    t.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:t];

    UILabel *sub = [LHTheme label:subtitle font:[LHTheme f:12 w:UIFontWeightRegular] color:[LHTheme textDim]];
    sub.userInteractionEnabled = NO;
    sub.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:sub];

    UIImageView *arrow = [[UIImageView alloc] initWithImage:[LHTheme symbol:@"chevron.right" size:12 color:[LHTheme textFaint]]];
    arrow.userInteractionEnabled = NO;
    arrow.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:arrow];

    [NSLayoutConstraint activateConstraints:@[
        [iconBox.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
        [iconBox.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
        [iconBox.widthAnchor constraintEqualToConstant:42],
        [iconBox.heightAnchor constraintEqualToConstant:42],
        [icon.centerXAnchor constraintEqualToAnchor:iconBox.centerXAnchor],
        [icon.centerYAnchor constraintEqualToAnchor:iconBox.centerYAnchor],

        [t.leadingAnchor constraintEqualToAnchor:iconBox.trailingAnchor constant:12],
        [t.topAnchor constraintEqualToAnchor:card.topAnchor constant:16],
        [t.trailingAnchor constraintLessThanOrEqualToAnchor:arrow.leadingAnchor constant:-8],
        [sub.leadingAnchor constraintEqualToAnchor:t.leadingAnchor],
        [sub.topAnchor constraintEqualToAnchor:t.bottomAnchor constant:3],
        [sub.trailingAnchor constraintLessThanOrEqualToAnchor:arrow.leadingAnchor constant:-8],

        [arrow.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16],
        [arrow.centerYAnchor constraintEqualToAnchor:card.centerYAnchor]
    ]];
    return card;
}

- (void)buildEntries {
    [self.stack addArrangedSubview:[self entryCardWithIcon:@"laptopcomputer.and.iphone"
                                                     tint:[LHTheme accent]
                                                    title:@"设备互联"
                                                 subtitle:@"手机与电脑互传文字、链接和文件"
                                                   action:@selector(openLinkTapped)]];
    [self.stack setCustomSpacing:10 afterView:self.stack.arrangedSubviews.lastObject];

    // 网盘收藏：标题行 + 最多两条，和参考项目的首页收藏卡一致
    UIControl *fav = [UIControl new];
    fav.backgroundColor = [LHTheme card];
    fav.layer.cornerRadius = 18;
    fav.layer.cornerCurve = kCACornerCurveContinuous;
    fav.translatesAutoresizingMaskIntoConstraints = NO;
    [self.stack addArrangedSubview:fav];
    self.favCard = fav;

    UILabel *star = [LHTheme label:@"★" font:[LHTheme f:14 w:UIFontWeightBold] color:[LHTheme warn]];
    star.translatesAutoresizingMaskIntoConstraints = NO;
    [fav addSubview:star];

    UILabel *favTitle = [LHTheme label:@"网盘收藏" font:[LHTheme f:15.5 w:UIFontWeightSemibold] color:[LHTheme text]];
    favTitle.translatesAutoresizingMaskIntoConstraints = NO;
    [fav addSubview:favTitle];

    self.favCountLabel = [LHTheme label:@"全部" font:[LHTheme f:12 w:UIFontWeightMedium] color:[LHTheme textDim]];
    self.favCountLabel.textAlignment = NSTextAlignmentRight;
    self.favCountLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.favCountLabel.userInteractionEnabled = NO;
    [fav addSubview:self.favCountLabel];

    UIImageView *arrow = [[UIImageView alloc] initWithImage:[LHTheme symbol:@"chevron.right" size:11 color:[LHTheme textFaint]]];
    arrow.translatesAutoresizingMaskIntoConstraints = NO;
    [fav addSubview:arrow];

    UIControl *all = [UIControl new];
    all.translatesAutoresizingMaskIntoConstraints = NO;
    [all addTarget:self action:@selector(openAllFavorites) forControlEvents:UIControlEventTouchUpInside];
    [fav addSubview:all];

    self.favStack = [UIStackView new];
    self.favStack.axis = UILayoutConstraintAxisVertical;
    self.favStack.spacing = 0;
    self.favStack.translatesAutoresizingMaskIntoConstraints = NO;
    [fav addSubview:self.favStack];

    [NSLayoutConstraint activateConstraints:@[
        [star.leadingAnchor constraintEqualToAnchor:fav.leadingAnchor constant:16],
        [star.topAnchor constraintEqualToAnchor:fav.topAnchor constant:16],
        [favTitle.leadingAnchor constraintEqualToAnchor:star.trailingAnchor constant:6],
        [favTitle.centerYAnchor constraintEqualToAnchor:star.centerYAnchor],

        [arrow.trailingAnchor constraintEqualToAnchor:fav.trailingAnchor constant:-14],
        [arrow.centerYAnchor constraintEqualToAnchor:favTitle.centerYAnchor],
        [self.favCountLabel.trailingAnchor constraintEqualToAnchor:arrow.leadingAnchor constant:-4],
        [self.favCountLabel.centerYAnchor constraintEqualToAnchor:favTitle.centerYAnchor],
        [all.trailingAnchor constraintEqualToAnchor:fav.trailingAnchor],
        [all.topAnchor constraintEqualToAnchor:fav.topAnchor],
        [all.widthAnchor constraintEqualToConstant:92],
        [all.heightAnchor constraintEqualToConstant:48],

        [self.favStack.leadingAnchor constraintEqualToAnchor:fav.leadingAnchor constant:14],
        [self.favStack.trailingAnchor constraintEqualToAnchor:fav.trailingAnchor constant:-14],
        [self.favStack.topAnchor constraintEqualToAnchor:fav.topAnchor constant:50],
        [self.favStack.bottomAnchor constraintEqualToAnchor:fav.bottomAnchor constant:-12]
    ]];

    [self reloadFavorites];
}

- (void)reloadFavorites {
    for (UIView *v in self.favStack.arrangedSubviews) {
        [self.favStack removeArrangedSubview:v];
        [v removeFromSuperview];
    }
    NSArray<LHPanBookmark *> *items = [LHPanBookmarks shared].favorites;
    self.favCountLabel.text = items.count ? [NSString stringWithFormat:@"全部 %lu", (unsigned long)items.count] : @"";
    if (items.count == 0) {
        UILabel *empty = [LHTheme label:@"还没有收藏 · 在分享目录点右上角收藏夹" font:[LHTheme f:12 w:UIFontWeightRegular] color:[LHTheme textFaint]];
        empty.numberOfLines = 1;
        [self.favStack addArrangedSubview:empty];
        [empty.heightAnchor constraintEqualToConstant:26].active = YES;
        return;
    }

    NSInteger n = MIN((NSInteger)items.count, 2);
    for (NSInteger i = 0; i < n; i++) {
        LHPanBookmark *bm = items[i];
        UIControl *row = [UIControl new];
        row.tag = i;
        row.translatesAutoresizingMaskIntoConstraints = NO;
        [row.heightAnchor constraintEqualToConstant:44].active = YES;
        [row addTarget:self action:@selector(favRowTapped:) forControlEvents:UIControlEventTouchUpInside];

        UIView *iconBox = [UIView new];
        iconBox.backgroundColor = [LHTheme hex:bm.tint];
        iconBox.backgroundColor = [[LHTheme hex:bm.tint] colorWithAlphaComponent:0.14];
        iconBox.layer.cornerRadius = 8;
        iconBox.layer.cornerCurve = kCACornerCurveContinuous;
        iconBox.userInteractionEnabled = NO;
        iconBox.translatesAutoresizingMaskIntoConstraints = NO;
        [row addSubview:iconBox];

        UIImageView *iv = [[UIImageView alloc] initWithImage:[LHTheme symbol:@"folder.fill" size:14 color:[LHTheme hex:bm.tint]]];
        iv.translatesAutoresizingMaskIntoConstraints = NO;
        iv.userInteractionEnabled = NO;
        [iconBox addSubview:iv];

        UILabel *t = [LHTheme label:bm.title.length ? bm.title : @"未命名" font:[LHTheme f:13.5 w:UIFontWeightMedium] color:[LHTheme text]];
        t.lineBreakMode = NSLineBreakByTruncatingMiddle;
        t.userInteractionEnabled = NO;
        t.translatesAutoresizingMaskIntoConstraints = NO;
        [row addSubview:t];

        UILabel *sub = [LHTheme label:bm.subtitleText font:[LHTheme f:11 w:UIFontWeightRegular] color:[LHTheme textFaint]];
        sub.lineBreakMode = NSLineBreakByTruncatingMiddle;
        sub.userInteractionEnabled = NO;
        sub.translatesAutoresizingMaskIntoConstraints = NO;
        [row addSubview:sub];

        UIImageView *a = [[UIImageView alloc] initWithImage:[LHTheme symbol:@"arrow.up.right" size:10 color:[LHTheme textFaint]]];
        a.translatesAutoresizingMaskIntoConstraints = NO;
        a.userInteractionEnabled = NO;
        [row addSubview:a];

        [NSLayoutConstraint activateConstraints:@[
            [iconBox.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:2],
            [iconBox.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
            [iconBox.widthAnchor constraintEqualToConstant:30],
            [iconBox.heightAnchor constraintEqualToConstant:30],
            [iv.centerXAnchor constraintEqualToAnchor:iconBox.centerXAnchor],
            [iv.centerYAnchor constraintEqualToAnchor:iconBox.centerYAnchor],

            [t.leadingAnchor constraintEqualToAnchor:iconBox.trailingAnchor constant:10],
            [t.topAnchor constraintEqualToAnchor:row.topAnchor constant:5],
            [t.trailingAnchor constraintLessThanOrEqualToAnchor:a.leadingAnchor constant:-8],
            [sub.leadingAnchor constraintEqualToAnchor:t.leadingAnchor],
            [sub.topAnchor constraintEqualToAnchor:t.bottomAnchor constant:1],
            [sub.trailingAnchor constraintLessThanOrEqualToAnchor:a.leadingAnchor constant:-8],

            [a.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-4],
            [a.centerYAnchor constraintEqualToAnchor:row.centerYAnchor]
        ]];
        [self.favStack addArrangedSubview:row];
    }
    [self.stack setCustomSpacing:10 afterView:self.favCard];
}

- (void)favRowTapped:(UIControl *)sender {
    NSArray<LHPanBookmark *> *items = [LHPanBookmarks shared].favorites;
    NSInteger i = sender.tag;
    if (i < 0 || i >= (NSInteger)items.count) return;
    LHPanBookmark *bm = items[i];
    LHPanProvider *provider = [LHPanKit providerForURL:bm.sourceURL];
    if (!provider) {
        [LHTools toast:@"这个分享暂不支持目录浏览"];
        return;
    }
    [LHTools toast:@"正在打开收藏…"];
    __weak typeof(self) weakSelf = self;
    [provider openShare:bm.sourceURL completion:^(LHPanSession *session, NSString *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!session) {
                [LHTools toast:error.length ? error : @"打开失败"];
                return;
            }
            [[LHPanBookmarks shared] markRead:bm];
            LHPanBrowserController *vc = [[LHPanBrowserController alloc] initWithSession:session
                                                                              folderId:bm.folderId
                                                                                 title:bm.title
                                                                                  path:bm.path];
            vc.hidesBottomBarWhenPushed = YES;
            [weakSelf.navigationController pushViewController:vc animated:YES];
        });
    }];
}

- (void)openAllFavorites {
    LHGlassTabBarController *tabs = [LHUIStyle rootTabsFor:self];
    UINavigationController *nav = tabs.viewControllers.count > 1 ? (UINavigationController *)tabs.viewControllers[1] : nil;
    [nav popToRootViewControllerAnimated:NO];
    tabs.selectedIndex = 1;
}

- (void)historyTapped {
    CGRect r = [self.recentHeader convertRect:self.recentHeader.bounds toView:self.scroll];
    CGFloat y = MAX(0, CGRectGetMinY(r) - 12);
    CGFloat maxY = MAX(0, self.scroll.contentSize.height - self.scroll.bounds.size.height);
    [self.scroll setContentOffset:CGPointMake(0, MIN(y, maxY)) animated:YES];
}

- (void)searchTapped {
    LHSearchViewController *vc = [LHSearchViewController new];
    vc.hidesBottomBarWhenPushed = YES;
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)openLinkTapped {
    LHLinkViewController *vc = [LHLinkViewController new];
    vc.hidesBottomBarWhenPushed = YES;
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)updateRecognition {
    NSString *text = self.input.text ?: @"";
    if (text.length == 0) {
        self.recognizeLabel.text = @"粘贴分享文案、链接或 magnet";
        self.recognizeLabel.textColor = [LHTheme textFaint];
        return;
    }
    NSString *url = [LHLinkDetector extractURLFromText:text];
    if (url.length == 0) {
        self.recognizeLabel.text = @"还没识别到链接";
        self.recognizeLabel.textColor = [LHTheme textFaint];
        return;
    }
    LHPanProvider *provider = [LHPanKit providerForURL:url];
    NSString *name = provider ? [provider.class platformName] : [LHLinkDetector kindName:[LHLinkDetector kindOfURL:url]];
    NSString *pwd = [LHTools firstMatch:@"(?:提取码|密码|访问码|pwd)[：:\\s]*([A-Za-z0-9]{4,8})" in:text group:1];
    self.recognizeLabel.text = pwd.length ? [NSString stringWithFormat:@"已识别 · %@ · 提取码 %@", name, pwd]
                                          : [NSString stringWithFormat:@"已识别 · %@", name];
    self.recognizeLabel.textColor = [LHTheme accent];
}

- (void)buildChips {
    UIScrollView *chipScroll = [UIScrollView new];
    chipScroll.showsHorizontalScrollIndicator = NO;
    chipScroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.stack addArrangedSubview:chipScroll];
    [chipScroll.heightAnchor constraintEqualToConstant:34].active = YES;

    UIStackView *row = [[UIStackView alloc] init];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.spacing = 8;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [chipScroll addSubview:row];
    [NSLayoutConstraint activateConstraints:@[
        [row.leadingAnchor constraintEqualToAnchor:chipScroll.contentLayoutGuide.leadingAnchor],
        [row.trailingAnchor constraintEqualToAnchor:chipScroll.contentLayoutGuide.trailingAnchor],
        [row.topAnchor constraintEqualToAnchor:chipScroll.contentLayoutGuide.topAnchor],
        [row.bottomAnchor constraintEqualToAnchor:chipScroll.contentLayoutGuide.bottomAnchor],
        [row.heightAnchor constraintEqualToAnchor:chipScroll.frameLayoutGuide.heightAnchor]
    ]];

    NSArray *chips = @[@[@"externaldrive.fill", @"网盘", @(LHLinkKindCloud)],
                       @[@"play.rectangle.fill", @"短视频", @(LHLinkKindShortVideo)],
                       @[@"globe.asia.australia.fill", @"网页视频", @(LHLinkKindWeb)],
                       @[@"chevron.left.forwardslash.chevron.right", @"GitHub", @(LHLinkKindGitHub)],
                       @[@"dot.radiowaves.left.and.right", @"磁力", @(LHLinkKindMagnet)]];
    for (NSArray *c in chips) {
        UIColor *tint = [LHTheme colorForKind:(LHLinkKind)[c[2] integerValue]];
        UIView *chip = [UIView new];
        chip.backgroundColor = [LHTheme fill];
        chip.layer.cornerRadius = 10;
        chip.layer.cornerCurve = kCACornerCurveContinuous;
        chip.translatesAutoresizingMaskIntoConstraints = NO;

        UIImageView *iv = [[UIImageView alloc] initWithImage:[LHTheme symbol:c[0] size:12 color:tint]];
        iv.translatesAutoresizingMaskIntoConstraints = NO;
        [chip addSubview:iv];
        UILabel *l = [LHTheme label:c[1] font:[LHTheme f:12.5 w:UIFontWeightMedium] color:[LHTheme textDim]];
        l.translatesAutoresizingMaskIntoConstraints = NO;
        [chip addSubview:l];
        [NSLayoutConstraint activateConstraints:@[
            [chip.heightAnchor constraintEqualToConstant:34],
            [iv.leadingAnchor constraintEqualToAnchor:chip.leadingAnchor constant:11],
            [iv.centerYAnchor constraintEqualToAnchor:chip.centerYAnchor],
            [l.leadingAnchor constraintEqualToAnchor:iv.trailingAnchor constant:6],
            [l.centerYAnchor constraintEqualToAnchor:chip.centerYAnchor],
            [l.trailingAnchor constraintEqualToAnchor:chip.trailingAnchor constant:-11]
        ]];
        [row addArrangedSubview:chip];
    }
}

- (void)buildRecent {
    self.recentHeader = [UIView new];
    self.recentHeader.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *title = [LHUIStyle sectionTitle:@"最近解析"];
    [self.recentHeader addSubview:title];
    UIButton *clear = [LHUIStyle miniButton:@"清空" color:[LHTheme textDim]];
    [clear addTarget:self action:@selector(clearHistory) forControlEvents:UIControlEventTouchUpInside];
    [self.recentHeader addSubview:clear];
    [NSLayoutConstraint activateConstraints:@[
        [title.leadingAnchor constraintEqualToAnchor:self.recentHeader.leadingAnchor],
        [title.centerYAnchor constraintEqualToAnchor:self.recentHeader.centerYAnchor],
        [clear.trailingAnchor constraintEqualToAnchor:self.recentHeader.trailingAnchor],
        [clear.centerYAnchor constraintEqualToAnchor:self.recentHeader.centerYAnchor],
        [self.recentHeader.heightAnchor constraintEqualToConstant:26]
    ]];
    [self.stack addArrangedSubview:self.recentHeader];
    [self.stack setCustomSpacing:8 afterView:self.recentHeader];

    self.recentStack = [UIStackView new];
    self.recentStack.axis = UILayoutConstraintAxisVertical;
    self.recentStack.spacing = 8;
    [self.stack addArrangedSubview:self.recentStack];
}

- (void)buildFooter {
    UILabel *note = [LHTheme label:@"仅供个人学习与合法用途，请遵守各平台条款与著作权法"
                              font:[LHTheme f:11 w:UIFontWeightRegular] color:[LHTheme textFaint]];
    note.numberOfLines = 0;
    note.textAlignment = NSTextAlignmentCenter;
    [self.stack addArrangedSubview:note];
    [self.stack setCustomSpacing:6 afterView:note];

    UILabel *author = [LHTheme label:@"文件下载助手 3.1 · 作者 小帅 · 57844458@qq.com"
                                font:[LHTheme f:11 w:UIFontWeightMedium] color:[LHTheme textFaint]];
    author.textAlignment = NSTextAlignmentCenter;
    author.userInteractionEnabled = YES;
    [author addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(authorTapped)]];
    [self.stack addArrangedSubview:author];
}

- (void)authorTapped {
    NSURL *u = [NSURL URLWithString:@"mailto:57844458@qq.com?subject=%E6%96%87%E4%BB%B6%E4%B8%8B%E8%BD%BD%E5%8A%A9%E6%89%8B"];
    if (u) [UIApplication.sharedApplication openURL:u options:@{} completionHandler:nil];
}

- (void)buildLoadingOverlay {
    self.loadingOverlay = [UIView new];
    self.loadingOverlay.translatesAutoresizingMaskIntoConstraints = NO;
    self.loadingOverlay.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:[LHTheme isDark] ? 0.55 : 0.22];
    self.loadingOverlay.hidden = YES;
    [self.view addSubview:self.loadingOverlay];
    [NSLayoutConstraint activateConstraints:@[
        [self.loadingOverlay.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.loadingOverlay.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.loadingOverlay.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.loadingOverlay.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];

    UIView *box = [UIView new];
    box.translatesAutoresizingMaskIntoConstraints = NO;
    box.backgroundColor = [LHTheme card];
    box.layer.cornerRadius = 16;
    [self.loadingOverlay addSubview:box];

    UIActivityIndicatorView *sp = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    sp.color = [LHTheme accent];
    sp.translatesAutoresizingMaskIntoConstraints = NO;
    [sp startAnimating];
    [box addSubview:sp];
    UILabel *l = [LHTheme label:@"正在解析…" font:[LHTheme f:14 w:UIFontWeightMedium] color:[LHTheme text]];
    l.translatesAutoresizingMaskIntoConstraints = NO;
    [box addSubview:l];

    [NSLayoutConstraint activateConstraints:@[
        [box.centerXAnchor constraintEqualToAnchor:self.loadingOverlay.centerXAnchor],
        [box.centerYAnchor constraintEqualToAnchor:self.loadingOverlay.centerYAnchor],
        [sp.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:20],
        [sp.centerYAnchor constraintEqualToAnchor:box.centerYAnchor],
        [l.leadingAnchor constraintEqualToAnchor:sp.trailingAnchor constant:12],
        [l.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-20],
        [l.topAnchor constraintEqualToAnchor:box.topAnchor constant:18],
        [l.bottomAnchor constraintEqualToAnchor:box.bottomAnchor constant:-18]
    ]];
}

#pragma mark 交互

- (void)pasteTapped {
    NSString *s = UIPasteboard.generalPasteboard.string;
    if (s.length == 0) { [LHTools toast:@"剪贴板是空的"]; return; }
    NSString *url = [LHLinkDetector extractURLFromText:s];
    self.input.text = url.length ? url : s;
    [self textViewDidChange:self.input];
    [LHTools haptic];
}

- (void)resolveTapped {
    NSString *link = [LHLinkDetector extractURLFromText:self.input.text];
    if (link.length == 0) {
        [LHTools toast:@"没有找到可解析的链接"];
        return;
    }
    [self.input resignFirstResponder];
    [self beginLoading];
    __weak typeof(self) weakSelf = self;
    [LHResolver resolveURL:link completion:^(LHResolvedItem *item, NSString *error) {
        [weakSelf endLoading];
        if (error.length || !item) {
            [LHTools toast:error.length ? error : @"解析失败，换条链接试试"];
            return;
        }
        [[LHStore shared] addHistory:item];
        [weakSelf reloadRecent];
        // 解析结果一出来就把前两个地址预热：用户点「下载」时探测已完成、连接已握好
        [weakSelf prewarmItem:item];
        LHResultViewController *vc = [[LHResultViewController alloc] initWithItem:item];
        UINavigationController *nav = [LHUIStyle wrap:vc title:@"解析结果"];
        nav.modalPresentationStyle = UIModalPresentationPageSheet;
        [weakSelf presentViewController:nav animated:YES completion:nil];
    }];
}

/// 解析阶段预热：前两个可直下的地址先探好，点下载时省掉一次往返与握手
- (void)prewarmItem:(LHResolvedItem *)item {
    NSInteger n = 0;
    for (LHMediaVariant *v in item.variants) {
        if (n >= 2) break;
        if (v.url.length == 0) continue;
        if ([v.kind isEqualToString:@"hls"] || [v.url containsString:@".m3u8"]) continue;
        [[LHDownloadManager shared] prewarmURL:v.url headers:item.headers];
        n++;
    }
}

- (void)beginLoading {
    self.loadingOverlay.hidden = NO;
    self.loadingOverlay.alpha = 0;
    [UIView animateWithDuration:0.15 animations:^{ self.loadingOverlay.alpha = 1; }];
}

- (void)endLoading {
    [UIView animateWithDuration:0.15 animations:^{ self.loadingOverlay.alpha = 0; } completion:^(BOOL finished) {
        self.loadingOverlay.hidden = YES;
    }];
}

- (void)textViewDidChange:(UITextView *)textView {
    self.placeholder.hidden = textView.text.length > 0;
    [self updateRecognition];
    NSString *link = [LHLinkDetector extractURLFromText:textView.text];
    if (link.length == 0) {
        self.hint.text = textView.text.length ? @"还没识别到链接，记得带上 https://" : @"等待粘贴链接…";
        self.hint.textColor = [LHTheme textFaint];
        return;
    }
    LHLinkKind kind = [LHLinkDetector kindOfURL:link];
    LHRule *rule = [[LHRuleEngine shared] ruleForURL:link];
    NSString *name = rule.name.length ? rule.name : [LHLinkDetector kindName:kind];
    self.hint.text = [NSString stringWithFormat:@"识别为 %@ · %@", [LHLinkDetector kindName:kind], name];
    self.hint.textColor = [LHTheme colorForKind:kind];
}

- (void)clearHistory {
    [LHUIStyle confirm:self title:@"清空最近解析？" message:@"不会删除已下载的文件" destructive:YES completion:^{
        [LHStore shared].history = [NSMutableArray array];
        [[LHStore shared] save];
        [self reloadRecent];
    }];
}

- (void)reloadRecent {
    for (UIView *v in self.recentStack.arrangedSubviews) {
        [self.recentStack removeArrangedSubview:v];
        [v removeFromSuperview];
    }
    NSArray *history = [LHStore shared].history;
    self.recentHeader.hidden = history.count == 0;
    if (history.count == 0) {
        UIView *empty = [LHUIStyle emptyState:@"clock.arrow.circlepath" title:@"还没有解析记录" subtitle:@"粘贴一条链接，解析结果会留在这里"];
        [self.recentStack addArrangedSubview:empty];
        return;
    }
    NSInteger n = MIN((NSInteger)history.count, 6);
    for (NSInteger i = 0; i < n; i++) {
        NSDictionary *d = history[i];
        UIControl *row = [UIControl new];
        row.backgroundColor = [LHTheme glassSurface];
        row.layer.cornerRadius = 16;
        row.layer.cornerCurve = kCACornerCurveContinuous;
        row.translatesAutoresizingMaskIntoConstraints = NO;
        [row.heightAnchor constraintEqualToConstant:66].active = YES;
        [row addTarget:self action:@selector(recentRowTapped:) forControlEvents:UIControlEventTouchUpInside];
        [row addTarget:self action:@selector(rowDown:) forControlEvents:UIControlEventTouchDown];
        [row addTarget:self action:@selector(rowUp:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
        row.tag = i;

        LHLinkKind kind = [d[@"kind"] integerValue];
        UIView *icon = LHIconBadge([LHLinkDetector symbolForKind:kind], [LHTheme colorForKind:kind], 36);
        icon.userInteractionEnabled = NO;
        icon.translatesAutoresizingMaskIntoConstraints = NO;
        [row addSubview:icon];

        UILabel *t = [LHTheme label:d[@"title"] ?: d[@"url"] font:[LHTheme f:14 w:UIFontWeightMedium] color:[LHTheme text]];
        t.translatesAutoresizingMaskIntoConstraints = NO;
        t.lineBreakMode = NSLineBreakByTruncatingMiddle;
        t.userInteractionEnabled = NO;
        [row addSubview:t];
        UILabel *s = [LHTheme label:[NSString stringWithFormat:@"%@ · %@", [LHLinkDetector kindName:kind], d[@"date"] ?: @""]
                              font:[LHTheme f:11.5 w:UIFontWeightRegular] color:[LHTheme textFaint]];
        s.translatesAutoresizingMaskIntoConstraints = NO;
        s.userInteractionEnabled = NO;
        [row addSubview:s];
        UIImageView *arrow = [[UIImageView alloc] initWithImage:[LHTheme symbol:@"chevron.right" size:11 color:[LHTheme textFaint]]];
        arrow.translatesAutoresizingMaskIntoConstraints = NO;
        [row addSubview:arrow];

        [NSLayoutConstraint activateConstraints:@[
            [icon.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:13],
            [icon.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
            [t.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:11],
            [t.topAnchor constraintEqualToAnchor:row.topAnchor constant:14],
            [t.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-30],
            [s.leadingAnchor constraintEqualToAnchor:t.leadingAnchor],
            [s.topAnchor constraintEqualToAnchor:t.bottomAnchor constant:3],
            [s.trailingAnchor constraintEqualToAnchor:t.trailingAnchor],
            [arrow.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-14],
            [arrow.centerYAnchor constraintEqualToAnchor:row.centerYAnchor]
        ]];
        [self.recentStack addArrangedSubview:row];
    }
}

- (void)rowDown:(UIControl *)sender {
    [LHTheme press:sender];
}

- (void)rowUp:(UIControl *)sender {
    [LHTheme release:sender];
}

- (void)recentRowTapped:(UIControl *)sender {
    NSArray *history = [LHStore shared].history;
    if (sender.tag >= (NSInteger)history.count) return;
    NSString *url = history[sender.tag][@"url"];
    if (url.length) [self fillLink:url autoResolve:YES];
}

- (void)fillLink:(NSString *)link autoResolve:(BOOL)autoResolve {
    if (!self.viewLoaded) {
        self.pendingLink = link;
        return;
    }
    self.input.text = link;
    [self textViewDidChange:self.input];
    if (autoResolve) [self resolveTapped];
    else [self.input becomeFirstResponder];
}

- (void)handleOpenLink:(NSNotification *)note {
    NSString *link = note.object;
    if (![link isKindOfClass:NSString.class] || link.length == 0) return;
    if ([link hasPrefix:@"/"]) {
        NSString *name = link.lastPathComponent;
        [LHTools toast:[NSString stringWithFormat:@"已导入「%@」", name ?: @"文件"]];
        return;
    }
    [LHUIStyle rootTabsFor:self].selectedIndex = 0;
    [self fillLink:link autoResolve:YES];
}

@end

#pragma mark - 解析结果

@interface LHResultViewController ()
@property (nonatomic, strong) LHResolvedItem *item;
@property (nonatomic, strong) UIScrollView *scroll;
@property (nonatomic, strong) UIStackView *stack;
@end

@implementation LHResultViewController

- (instancetype)initWithItem:(LHResolvedItem *)item {
    if (self = [super init]) { _item = item; }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"解析结果";
    self.view.backgroundColor = [LHTheme bg];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"完成" style:UIBarButtonItemStyleDone target:self action:@selector(closeTapped)];

    UIView *backdrop = [LHUIStyle backdrop];
    [self.view addSubview:backdrop];
    [NSLayoutConstraint activateConstraints:@[
        [backdrop.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [backdrop.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [backdrop.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [backdrop.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];

    self.scroll = [UIScrollView new];
    self.scroll.translatesAutoresizingMaskIntoConstraints = NO;
    self.scroll.alwaysBounceVertical = YES;
    self.scroll.showsVerticalScrollIndicator = NO;
    [self.view addSubview:self.scroll];
    [NSLayoutConstraint activateConstraints:@[
        [self.scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];

    self.stack = [[UIStackView alloc] init];
    self.stack.axis = UILayoutConstraintAxisVertical;
    self.stack.spacing = 14;
    self.stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.scroll addSubview:self.stack];
    [LHUIStyle pinColumnInScroll:self.stack scroll:self.scroll inset:18];
    [NSLayoutConstraint activateConstraints:@[
        [self.stack.topAnchor constraintEqualToAnchor:self.scroll.contentLayoutGuide.topAnchor constant:14],
        [self.stack.bottomAnchor constraintEqualToAnchor:self.scroll.contentLayoutGuide.bottomAnchor constant:-30]
    ]];

    [self buildContent];
}

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)buildContent {
    LHLinkKind kind = self.item.kind;
    UIColor *tint = [LHTheme colorForKind:kind];

    UIView *headCard = [LHTheme cardView];
    [self.stack addArrangedSubview:headCard];
    headCard.layoutMargins = UIEdgeInsetsMake(16, 16, 16, 16);

    UIView *icon = LHIconBadge([LHLinkDetector symbolForKind:kind], tint, 48);
    [headCard addSubview:icon];
    UILabel *platform = [LHTheme label:[NSString stringWithFormat:@"%@ · %@", self.item.platform.length ? self.item.platform : @"链接", self.item.kindName]
                                  font:[LHTheme f:12 w:UIFontWeightSemibold] color:tint];
    platform.translatesAutoresizingMaskIntoConstraints = NO;
    [headCard addSubview:platform];
    UILabel *title = [LHTheme label:self.item.title.length ? self.item.title : self.item.sourceURL
                               font:[LHTheme f:17 w:UIFontWeightSemibold] color:[LHTheme text]];
    title.numberOfLines = 3;
    title.translatesAutoresizingMaskIntoConstraints = NO;
    [headCard addSubview:title];

    NSMutableArray *metaParts = [NSMutableArray array];
    if (self.item.size > 0) [metaParts addObject:[LHTools humanSize:self.item.size]];
    if (self.item.mimeType.length) [metaParts addObject:self.item.mimeType];
    [metaParts addObject:LHHostOf(self.item.sourceURL)];
    UILabel *meta = [LHTheme label:[metaParts componentsJoinedByString:@"  ·  "] font:[LHTheme f:11.5 w:UIFontWeightRegular] color:[LHTheme textFaint]];
    meta.translatesAutoresizingMaskIntoConstraints = NO;
    [headCard addSubview:meta];

    [NSLayoutConstraint activateConstraints:@[
        [icon.leadingAnchor constraintEqualToAnchor:headCard.layoutMarginsGuide.leadingAnchor],
        [icon.topAnchor constraintEqualToAnchor:headCard.layoutMarginsGuide.topAnchor],
        [platform.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:10],
        [platform.topAnchor constraintEqualToAnchor:icon.topAnchor constant:3],
        [platform.trailingAnchor constraintLessThanOrEqualToAnchor:headCard.layoutMarginsGuide.trailingAnchor],
        [title.leadingAnchor constraintEqualToAnchor:headCard.layoutMarginsGuide.leadingAnchor],
        [title.trailingAnchor constraintEqualToAnchor:headCard.layoutMarginsGuide.trailingAnchor],
        [title.topAnchor constraintEqualToAnchor:icon.bottomAnchor constant:12],
        [meta.leadingAnchor constraintEqualToAnchor:title.leadingAnchor],
        [meta.trailingAnchor constraintEqualToAnchor:title.trailingAnchor],
        [meta.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:6],
        [meta.bottomAnchor constraintEqualToAnchor:headCard.layoutMarginsGuide.bottomAnchor]
    ]];

    if (self.item.note.length) {
        UIView *noteCard = [UIView new];
        noteCard.backgroundColor = [[LHTheme warn] colorWithAlphaComponent:0.09];
        noteCard.layer.cornerRadius = 14;
        noteCard.translatesAutoresizingMaskIntoConstraints = NO;
        noteCard.layoutMargins = UIEdgeInsetsMake(12, 12, 12, 12);
        [self.stack addArrangedSubview:noteCard];

        UIImageView *iv = [[UIImageView alloc] initWithImage:[LHTheme symbol:@"info.circle.fill" size:13 color:[LHTheme warn]]];
        iv.translatesAutoresizingMaskIntoConstraints = NO;
        [noteCard addSubview:iv];
        UILabel *l = [LHTheme label:self.item.note font:[LHTheme f:12.5 w:UIFontWeightRegular] color:[[LHTheme warn] colorWithAlphaComponent:0.92]];
        l.numberOfLines = 0;
        l.translatesAutoresizingMaskIntoConstraints = NO;
        [noteCard addSubview:l];
        [NSLayoutConstraint activateConstraints:@[
            [iv.leadingAnchor constraintEqualToAnchor:noteCard.layoutMarginsGuide.leadingAnchor],
            [iv.topAnchor constraintEqualToAnchor:noteCard.layoutMarginsGuide.topAnchor constant:2],
            [l.leadingAnchor constraintEqualToAnchor:iv.trailingAnchor constant:8],
            [l.trailingAnchor constraintEqualToAnchor:noteCard.layoutMarginsGuide.trailingAnchor],
            [l.topAnchor constraintEqualToAnchor:noteCard.layoutMarginsGuide.topAnchor],
            [l.bottomAnchor constraintEqualToAnchor:noteCard.layoutMarginsGuide.bottomAnchor]
        ]];
    }

    if (kind == LHLinkKindMagnet) {
        [self buildMagnetActions];
    } else {
        if (self.item.variants.count) {
            [self.stack addArrangedSubview:[LHUIStyle sectionTitle:[NSString stringWithFormat:@"可用地址 · %lu", (unsigned long)self.item.variants.count]]];
            for (LHMediaVariant *v in self.item.variants) [self.stack addArrangedSubview:[self variantRow:v]];
        }
        if (self.item.extras.count) {
            [self.stack addArrangedSubview:[LHUIStyle sectionTitle:[NSString stringWithFormat:@"文件列表 · %lu", (unsigned long)self.item.extras.count]]];
            if (self.item.panSession) [self.stack addArrangedSubview:[self panBrowserCard]];
            for (NSDictionary *d in self.item.extras) [self.stack addArrangedSubview:[self extraRow:d]];
        }
    }

    [self buildActionBar];
}

- (UIView *)variantRow:(LHMediaVariant *)v {
    UIView *row = [UIView new];
    row.backgroundColor = [LHTheme card];
    row.layer.cornerRadius = 14;
    row.layer.cornerCurve = kCACornerCurveContinuous;
    row.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *name = [LHTheme label:v.label font:[LHTheme f:14.5 w:UIFontWeightSemibold] color:[LHTheme text]];
    name.translatesAutoresizingMaskIntoConstraints = NO;
    name.lineBreakMode = NSLineBreakByTruncatingMiddle;
    [row addSubview:name];

    NSString *sub = [NSString stringWithFormat:@"%@  ·  %@", [v.kind isEqualToString:@"hls"] ? @"HLS 流" : ([v.kind isEqualToString:@"mp4"] ? @"MP4" : @"文件"), LHHostOf(v.url)];
    UILabel *detail = [LHTheme label:sub font:[LHTheme f:11 w:UIFontWeightRegular] color:[LHTheme textFaint]];
    detail.translatesAutoresizingMaskIntoConstraints = NO;
    [row addSubview:detail];

    BOOL playable = [v.kind isEqualToString:@"hls"] || [v.kind isEqualToString:@"mp4"];
    UIButton *play = [UIButton buttonWithType:UIButtonTypeSystem];
    play.backgroundColor = [[LHTheme accent2] colorWithAlphaComponent:0.14];
    play.layer.cornerRadius = 17;
    [play setImage:[LHTheme symbol:@"play.fill" size:13 color:[LHTheme accent2]] forState:UIControlStateNormal];
    play.translatesAutoresizingMaskIntoConstraints = NO;
    play.tag = [self.item.variants indexOfObject:v];
    [play addTarget:self action:@selector(playVariant:) forControlEvents:UIControlEventTouchUpInside];
    if (playable) [row addSubview:play];

    UIButton *dl = [UIButton buttonWithType:UIButtonTypeSystem];
    dl.backgroundColor = [[LHTheme accent] colorWithAlphaComponent:0.16];
    dl.layer.cornerRadius = 17;
    [dl setImage:[LHTheme symbol:@"arrow.down" size:13 color:[LHTheme accent]] forState:UIControlStateNormal];
    dl.translatesAutoresizingMaskIntoConstraints = NO;
    dl.tag = [self.item.variants indexOfObject:v];
    [dl addTarget:self action:@selector(downloadVariantButton:) forControlEvents:UIControlEventTouchUpInside];
    [row addSubview:dl];

    [row addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(rowTapped:)]];
    row.tag = [self.item.variants indexOfObject:v];

    NSMutableArray *cs = [NSMutableArray array];
    [cs addObjectsFromArray:@[
        [name.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:14],
        [name.topAnchor constraintEqualToAnchor:row.topAnchor constant:14],
        [name.trailingAnchor constraintLessThanOrEqualToAnchor:dl.leadingAnchor constant:-12],
        [detail.leadingAnchor constraintEqualToAnchor:name.leadingAnchor],
        [detail.topAnchor constraintEqualToAnchor:name.bottomAnchor constant:4],
        [detail.trailingAnchor constraintLessThanOrEqualToAnchor:dl.leadingAnchor constant:-12],
        [row.heightAnchor constraintEqualToConstant:72],
        [dl.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-12],
        [dl.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [dl.widthAnchor constraintEqualToConstant:34],
        [dl.heightAnchor constraintEqualToConstant:34]
    ]];
    if (playable) {
        [cs addObjectsFromArray:@[
            [play.trailingAnchor constraintEqualToAnchor:dl.leadingAnchor constant:-8],
            [play.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
            [play.widthAnchor constraintEqualToConstant:34],
            [play.heightAnchor constraintEqualToConstant:34]
        ]];
    }
    [NSLayoutConstraint activateConstraints:cs];
    return row;
}

- (UIView *)panBrowserCard {
    UIView *card = [LHUIStyle glassCard];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.userInteractionEnabled = YES;
    [card addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(openPanBrowser)]];

    UIView *badge = [UIView new];
    badge.backgroundColor = [[LHTheme accent] colorWithAlphaComponent:0.15];
    badge.layer.cornerRadius = 11;
    badge.layer.cornerCurve = kCACornerCurveContinuous;
    badge.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:badge];

    UIImageView *icon = [[UIImageView alloc] initWithImage:[LHTheme symbol:@"folder.fill" size:18 color:[LHTheme accent]]];
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    [badge addSubview:icon];

    UILabel *title = [LHTheme label:@"浏览文件夹 · 逐层选文件" font:[LHTheme f:14 w:UIFontWeightSemibold] color:[LHTheme text]];
    title.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:title];

    UILabel *sub = [LHTheme label:@"进入任意子目录，可只下载其中一个文件" font:[LHTheme f:11 w:UIFontWeightRegular] color:[LHTheme textFaint]];
    sub.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:sub];

    UIImageView *chev = [[UIImageView alloc] initWithImage:[LHTheme symbol:@"chevron.right" size:13 color:[LHTheme textFaint]]];
    chev.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:chev];

    [NSLayoutConstraint activateConstraints:@[
        [badge.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
        [badge.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
        [badge.widthAnchor constraintEqualToConstant:36],
        [badge.heightAnchor constraintEqualToConstant:36],
        [icon.centerXAnchor constraintEqualToAnchor:badge.centerXAnchor],
        [icon.centerYAnchor constraintEqualToAnchor:badge.centerYAnchor],

        [title.leadingAnchor constraintEqualToAnchor:badge.trailingAnchor constant:11],
        [title.topAnchor constraintEqualToAnchor:card.topAnchor constant:14],
        [title.trailingAnchor constraintLessThanOrEqualToAnchor:chev.leadingAnchor constant:-8],

        [sub.leadingAnchor constraintEqualToAnchor:title.leadingAnchor],
        [sub.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:3],
        [sub.trailingAnchor constraintLessThanOrEqualToAnchor:chev.leadingAnchor constant:-8],

        [chev.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
        [chev.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
        [card.heightAnchor constraintEqualToConstant:68]
    ]];
    return card;
}

- (void)openPanBrowser {
    if (!self.item.panSession) return;
    LHPanBrowserController *vc = [[LHPanBrowserController alloc] initWithSession:self.item.panSession folderId:nil title:nil];
    vc.hidesBottomBarWhenPushed = YES;
    [self.navigationController pushViewController:vc animated:YES];
}

- (UIView *)extraRow:(NSDictionary *)d {
    UIView *row = [UIView new];
    row.backgroundColor = [LHTheme card];
    row.layer.cornerRadius = 14;
    row.translatesAutoresizingMaskIntoConstraints = NO;

    BOOL folder = [d[@"folder"] boolValue];
    UILabel *name = [LHTheme label:d[@"name"] ?: @"未命名" font:[LHTheme f:14 w:UIFontWeightMedium] color:[LHTheme text]];
    name.translatesAutoresizingMaskIntoConstraints = NO;
    name.lineBreakMode = NSLineBreakByTruncatingMiddle;
    [row addSubview:name];

    UILabel *detail = [LHTheme label:d[@"detail"] ?: @"" font:[LHTheme f:11 w:UIFontWeightRegular] color:[LHTheme textFaint]];
    detail.translatesAutoresizingMaskIntoConstraints = NO;
    [row addSubview:detail];

    UIButton *dl = [UIButton buttonWithType:UIButtonTypeSystem];
    dl.backgroundColor = folder ? [[LHTheme textFaint] colorWithAlphaComponent:0.12] : [[LHTheme accent] colorWithAlphaComponent:0.16];
    dl.layer.cornerRadius = 16;
    [dl setImage:[LHTheme symbol:folder ? @"chevron.right" : @"arrow.down" size:12 color:folder ? [LHTheme textFaint] : [LHTheme accent]] forState:UIControlStateNormal];
    dl.translatesAutoresizingMaskIntoConstraints = NO;
    dl.tag = [self.item.extras indexOfObject:d];
    [dl addTarget:self action:@selector(downloadExtraTapped:) forControlEvents:UIControlEventTouchUpInside];
    [row addSubview:dl];

    [NSLayoutConstraint activateConstraints:@[
        [name.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:14],
        [name.topAnchor constraintEqualToAnchor:row.topAnchor constant:12],
        [name.trailingAnchor constraintLessThanOrEqualToAnchor:dl.leadingAnchor constant:-12],
        [detail.leadingAnchor constraintEqualToAnchor:name.leadingAnchor],
        [detail.topAnchor constraintEqualToAnchor:name.bottomAnchor constant:3],
        [detail.trailingAnchor constraintLessThanOrEqualToAnchor:dl.leadingAnchor constant:-12],
        [row.heightAnchor constraintEqualToConstant:64],
        [dl.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-12],
        [dl.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [dl.widthAnchor constraintEqualToConstant:32],
        [dl.heightAnchor constraintEqualToConstant:32]
    ]];
    return row;
}

- (void)buildMagnetActions {
    UILabel *l = [LHTheme label:@"磁力 / BT 下载方式" font:[LHTheme f:13 w:UIFontWeightSemibold] color:[LHTheme textFaint]];
    [self.stack addArrangedSubview:l];

    UIView *card = [LHTheme cardView];
    card.layoutMargins = UIEdgeInsetsMake(16, 16, 16, 16);
    [self.stack addArrangedSubview:card];

    UILabel *desc = [LHTheme label:@"App 内置引擎不做 P2P 做种。选一种方式：\n① 推送到 aria2（NAS / 电脑 / 路由器）\n② 交给 iTorrent 等 BT 客户端"
                              font:[LHTheme f:12.5 w:UIFontWeightRegular] color:[LHTheme textDim]];
    desc.numberOfLines = 0;
    desc.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:desc];

    UIButton *aria = [LHTheme primaryButton:@"推送到 aria2" symbol:@"server.rack"];
    [aria addTarget:self action:@selector(pushToAria2) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:aria];
    UIButton *copy = [LHTheme ghostButton:@"复制磁力链接" symbol:@"doc.on.doc"];
    [copy addTarget:self action:@selector(copyLink) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:copy];
    UIButton *open = [LHTheme ghostButton:@"用 iTorrent 打开" symbol:@"arrow.up.right.square"];
    [open addTarget:self action:@selector(openInTorrent) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:open];

    CGFloat gap = 10;
    [NSLayoutConstraint activateConstraints:@[
        [desc.topAnchor constraintEqualToAnchor:card.layoutMarginsGuide.topAnchor],
        [desc.leadingAnchor constraintEqualToAnchor:card.layoutMarginsGuide.leadingAnchor],
        [desc.trailingAnchor constraintEqualToAnchor:card.layoutMarginsGuide.trailingAnchor],

        [aria.topAnchor constraintEqualToAnchor:desc.bottomAnchor constant:16],
        [aria.leadingAnchor constraintEqualToAnchor:card.layoutMarginsGuide.leadingAnchor],
        [aria.trailingAnchor constraintEqualToAnchor:card.layoutMarginsGuide.trailingAnchor],
        [aria.heightAnchor constraintEqualToConstant:46],

        [copy.topAnchor constraintEqualToAnchor:aria.bottomAnchor constant:gap],
        [copy.leadingAnchor constraintEqualToAnchor:aria.leadingAnchor],
        [copy.heightAnchor constraintEqualToConstant:46],

        [open.topAnchor constraintEqualToAnchor:copy.topAnchor],
        [open.leadingAnchor constraintEqualToAnchor:copy.trailingAnchor constant:gap],
        [open.trailingAnchor constraintEqualToAnchor:aria.trailingAnchor],
        [open.widthAnchor constraintEqualToAnchor:copy.widthAnchor],
        [open.heightAnchor constraintEqualToConstant:46],
        [open.bottomAnchor constraintEqualToAnchor:card.layoutMarginsGuide.bottomAnchor],

        [copy.widthAnchor constraintGreaterThanOrEqualToConstant:120]
    ]];
}

- (void)buildActionBar {
    UIStackView *row = [[UIStackView alloc] init];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.spacing = 10;
    row.distribution = UIStackViewDistributionFillEqually;

    UIButton *copy = [LHTheme ghostButton:@"复制直链" symbol:@"link"];
    [copy addTarget:self action:@selector(copyLink) forControlEvents:UIControlEventTouchUpInside];
    UIButton *browser = [LHTheme ghostButton:@"浏览器嗅探" symbol:@"safari"];
    [browser addTarget:self action:@selector(openBrowser) forControlEvents:UIControlEventTouchUpInside];
    UIButton *share = [LHTheme ghostButton:@"分享" symbol:@"square.and.arrow.up"];
    [share addTarget:self action:@selector(shareTapped) forControlEvents:UIControlEventTouchUpInside];
    [row addArrangedSubview:copy];
    [row addArrangedSubview:browser];
    [row addArrangedSubview:share];
    [row.heightAnchor constraintEqualToConstant:46].active = YES;
    [self.stack addArrangedSubview:row];

    UILabel *tip = [LHTheme label:@"小提示：多个分段同时下载会更快；服务器不支持 Range 时自动退化为单线程。"
                             font:[LHTheme f:11 w:UIFontWeightRegular] color:[LHTheme textFaint]];
    tip.numberOfLines = 0;
    [self.stack addArrangedSubview:tip];
}

#pragma mark 动作

- (void)rowTapped:(UITapGestureRecognizer *)g {
    NSInteger idx = g.view.tag;
    if (idx < 0 || idx >= (NSInteger)self.item.variants.count) return;
    LHMediaVariant *v = self.item.variants[idx];
    if ([v.kind isEqualToString:@"hls"] || [v.kind isEqualToString:@"mp4"]) {
        [LHPlayerViewController presentURL:v.url headers:self.item.headers from:self title:self.item.title];
    } else {
        [self enqueueVariant:v];
    }
}

- (void)playVariant:(UIButton *)sender {
    NSInteger idx = sender.tag;
    if (idx < 0 || idx >= (NSInteger)self.item.variants.count) return;
    LHMediaVariant *v = self.item.variants[idx];
    [LHPlayerViewController presentURL:v.url headers:self.item.headers from:self title:self.item.title];
}

- (void)downloadVariantButton:(UIButton *)sender {
    NSInteger idx = sender.tag;
    if (idx < 0 || idx >= (NSInteger)self.item.variants.count) return;
    [self enqueueVariant:self.item.variants[idx]];
}

- (void)enqueueVariant:(LHMediaVariant *)v {
    NSString *name = LHFileNameForVariant(self.item, v);
    // 万一没赶上解析阶段的预热，这里补一次（命中缓存时是空操作）
    if (v.url.length && ![v.kind isEqualToString:@"hls"] && ![v.url containsString:@".m3u8"]) {
        [[LHDownloadManager shared] prewarmURL:v.url headers:self.item.headers];
    }
    [[LHDownloadManager shared] enqueueURL:v.url headers:self.item.headers title:self.item.title fileName:name];
    [LHTools haptic];
    [LHTools toast:@"已加入下载，可在「下载」页查看"];
}

- (void)downloadExtraTapped:(UIButton *)sender {
    NSInteger idx = sender.tag;
    if (idx < 0 || idx >= (NSInteger)self.item.extras.count) return;
    NSDictionary *d = self.item.extras[idx];

    // 网盘目录项：文件夹进去，文件取直链
    LHPanEntry *panEntry = d[@"entry"];
    if (panEntry && self.item.panSession) {
        if (panEntry.folder) {
            LHPanBrowserController *vc = [[LHPanBrowserController alloc] initWithSession:self.item.panSession
                                                                               folderId:panEntry.entryId
                                                                                  title:panEntry.name];
            vc.hidesBottomBarWhenPushed = YES;
            [self.navigationController pushViewController:vc animated:YES];
        } else {
            [self downloadPanEntry:panEntry];
        }
        return;
    }

    if ([d[@"folder"] boolValue]) {
        [LHTools toast:@"文件夹请用「浏览器嗅探」进入网页版下载"];
        return;
    }
    NSString *fileId = d[@"fileId"];
    if (fileId.length) {
        [LHTools toast:@"正在获取直链…"];
        __weak typeof(self) weakSelf = self;
        [LHAliyun downloadURLForFile:fileId shareId:d[@"shareId"] shareToken:d[@"shareToken"] completion:^(NSString *url, NSString *error) {
            if (url.length == 0) { [LHTools toast:error ?: @"获取直链失败"]; return; }
            [[LHDownloadManager shared] enqueueURL:url headers:weakSelf.item.headers title:d[@"name"] fileName:d[@"name"]];
            [LHTools toast:@"已加入下载"];
        }];
        return;
    }
    NSString *url = d[@"url"];
    if (url.length) {
        [[LHDownloadManager shared] enqueueURL:url headers:self.item.headers title:d[@"name"] fileName:d[@"name"]];
        [LHTools toast:@"已加入下载"];
    }
}

- (void)downloadPanEntry:(LHPanEntry *)entry {
    LHPanSession *session = self.item.panSession;
    LHPanProvider *provider = [LHPanKit providerForURL:session.sourceURL];
    if (!session || !provider) return;
    [LHTools haptic];
    [LHTools toast:@"正在获取直链…"];
    __weak typeof(self) weakSelf = self;
    [provider resolveDownloadFresh:entry session:session completion:^(NSString *url, NSDictionary *headers, NSString *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        if (url.length == 0) {
            NSString *hint = [provider loginHintForError:error ?: @""];
            [LHTools toast:hint.length ? hint : (error ?: @"获取直链失败")];
            return;
        }
        NSMutableDictionary *h = [headers mutableCopy] ?: [NSMutableDictionary dictionary];
        for (NSString *k in session.headers) if (!h[k]) h[k] = session.headers[k];
        LHTask *task = [[LHDownloadManager shared] enqueueURL:url headers:h title:entry.name fileName:entry.name];
        // 直链过期时自动重签一次，任务不用重新解析
        LHPanProvider *p = provider;
        LHPanSession *sess = session;
        LHPanEntry *en = entry;
        task.linkRefresher = ^(void (^done)(NSString *, NSDictionary *, NSString *)) {
            [p resolveDownload:en session:sess completion:done];
        };
        [LHTools toast:@"已加入下载"];
    }];
}

- (void)copyLink {
    NSString *text = self.item.variants.firstObject.url ?: self.item.sourceURL;
    if (text.length == 0) return;
    UIPasteboard.generalPasteboard.string = text;
    [LHTools toast:@"已复制"];
}

- (void)shareTapped {
    NSString *text = self.item.sourceURL;
    if (text.length == 0) return;
    UIActivityViewController *vc = [[UIActivityViewController alloc] initWithActivityItems:@[text] applicationActivities:nil];
    vc.popoverPresentationController.sourceView = self.view;
    [self presentViewController:vc animated:YES completion:nil];
}

- (void)openBrowser {
    if (self.item.sourceURL.length == 0) return;
    LHBrowserViewController *vc = [[LHBrowserViewController alloc] initWithURL:self.item.sourceURL headers:self.item.headers];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)pushToAria2 {
    if (![LHAria2 shared].configured) {
        [LHTools toast:@"请先在「设置 → 远程引擎」里填写 aria2 RPC 地址"];
        return;
    }
    [[LHAria2 shared] addURI:self.item.sourceURL name:self.item.title completion:^(NSString *gid, NSString *error) {
        [LHTools toast:gid.length ? [NSString stringWithFormat:@"已推送 aria2：%@", gid] : (error ?: @"推送失败")];
    }];
}

- (void)openInTorrent {
    NSString *plain = [self.item.sourceURL stringByReplacingOccurrencesOfString:@"magnet:?" withString:@""];
    NSString *encoded = [plain stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet];
    NSURL *u = [NSURL URLWithString:[NSString stringWithFormat:@"itorrent://%@", encoded]];
    if (u && [UIApplication.sharedApplication canOpenURL:u]) {
        [UIApplication.sharedApplication openURL:u options:@{} completionHandler:nil];
        return;
    }
    [LHTools toast:@"未检测到 iTorrent，已复制链接，请手动粘贴"];
    UIPasteboard.generalPasteboard.string = self.item.sourceURL;
}

@end
