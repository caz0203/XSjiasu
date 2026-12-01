//
//  LHReadme.m
//  GitHub README 渲染：WKWebView + GitHub 排版
//

#import "LHReadme.h"
#import "LHMarkdownHTML.h"
#import "LHSearchKit.h"
#import "LHCore.h"
#import <WebKit/WebKit.h>

#pragma mark - 视图

@interface LHReadmeScriptProxy : NSObject <WKScriptMessageHandler>
@property (nonatomic, weak) id<WKScriptMessageHandler> target;
- (instancetype)initWithTarget:(id<WKScriptMessageHandler>)target;
@end

@implementation LHReadmeScriptProxy
- (instancetype)initWithTarget:(id<WKScriptMessageHandler>)target {
    if ((self = [super init])) _target = target;
    return self;
}
- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message {
    [self.target userContentController:controller didReceiveScriptMessage:message];
}
@end

static const CGFloat LHReadmeBarHeight = 38.0;

@interface LHReadmeView () <WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler>
@property (nonatomic, strong) WKWebView *web;
@property (nonatomic, copy) NSString *markdown;
@property (nonatomic, copy) NSString *fullName;
@property (nonatomic, copy) NSString *ref;
@property (nonatomic, copy) NSString *basePath;    // 当前文档所在目录，空为仓库根
@property (nonatomic, copy) NSString *docTitle;    // 当前文档名，显示在导航条右侧
@property (nonatomic, assign) CGFloat lastHeight;
@property (nonatomic, assign) BOOL ready;

// 仓库内 Markdown 跳转：和 README 共用同一个 web，返回时不用重新拉接口
@property (nonatomic, strong) UIView *mdBar;
@property (nonatomic, strong) UILabel *mdBarTitle;
@property (nonatomic, strong) UIButton *mdBack;
@property (nonatomic, strong) NSLayoutConstraint *webTop;
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *mdHistory;
@property (nonatomic, assign) BOOL loadingDoc;

// 卡片内网页浏览
@property (nonatomic, strong) UIView *browseLayer;
@property (nonatomic, strong) WKWebView *browseWeb;
@property (nonatomic, strong) UILabel *browseHost;
@property (nonatomic, strong) UIButton *browseOpen;
@property (nonatomic, assign, getter=isBrowsing) BOOL browsing;
@property (nonatomic, copy) NSURL *browseLastURL;
@property (nonatomic, strong) UIView *browseStatusBox;
@property (nonatomic, strong) UIActivityIndicatorView *browseSpinner;
@property (nonatomic, strong) UILabel *browseStatus;
@property (nonatomic, strong) UIButton *browseRetry;
@property (nonatomic, assign) BOOL browseLoading;
@property (nonatomic, assign) NSInteger browseToken;

- (void)loadMarkdown:(NSString *)markdown
             fullName:(NSString *)fullName
                  ref:(NSString *)ref
             basePath:(NSString *)basePath
                title:(NSString *)title;
+ (NSString *)htmlFromMarkdown:(NSString *)markdown
                      fullName:(NSString *)fullName
                           ref:(NSString *)ref
                      basePath:(NSString *)basePath
                        isDark:(BOOL)isDark;
@end

@implementation LHReadmeView

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) [self setup];
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super initWithCoder:coder])) [self setup];
    return self;
}

- (void)setup {
    self.mdHistory = [NSMutableArray array];

    WKWebViewConfiguration *cfg = [WKWebViewConfiguration new];
    WKUserContentController *uc = [WKUserContentController new];
    LHReadmeScriptProxy *proxy = [[LHReadmeScriptProxy alloc] initWithTarget:self];
    [uc addScriptMessageHandler:proxy name:@"lhHeight"];
    cfg.userContentController = uc;

    self.web = [[WKWebView alloc] initWithFrame:CGRectZero configuration:cfg];
    self.web.translatesAutoresizingMaskIntoConstraints = NO;
    self.web.navigationDelegate = self;
    self.web.UIDelegate = self;
    self.web.opaque = NO;
    self.web.backgroundColor = UIColor.clearColor;
    self.web.underPageBackgroundColor = UIColor.clearColor;
    self.web.scrollView.scrollEnabled = NO;
    self.web.scrollView.bounces = NO;
    self.web.scrollView.backgroundColor = UIColor.clearColor;
    self.web.scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    self.web.scrollView.showsVerticalScrollIndicator = NO;
    self.web.scrollView.showsHorizontalScrollIndicator = NO;
    [self addSubview:self.web];

    self.webTop = [self.web.topAnchor constraintEqualToAnchor:self.topAnchor];
    [NSLayoutConstraint activateConstraints:@[
        [self.web.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [self.web.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        self.webTop,
        [self.web.bottomAnchor constraintEqualToAnchor:self.bottomAnchor]
    ]];

    [self setupMarkdownBar];
    [self setupBrowseLayer];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(appearanceChanged)
                                                 name:LHAppearanceDidChangeNotification
                                               object:nil];
}

/// 仓库内文档的返回条：左边返回 README，右边是当前文件名
- (void)setupMarkdownBar {
    self.mdBar = [UIView new];
    self.mdBar.translatesAutoresizingMaskIntoConstraints = NO;
    self.mdBar.backgroundColor = [LHTheme glassSurface];
    self.mdBar.hidden = YES;
    [self addSubview:self.mdBar];

    self.mdBack = [UIButton buttonWithType:UIButtonTypeSystem];
    self.mdBack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.mdBack setImage:[LHTheme symbol:@"chevron.left" size:12 color:[LHTheme accent]] forState:UIControlStateNormal];
    [self.mdBack setTitle:@"README" forState:UIControlStateNormal];
    [self.mdBack setTitleColor:[LHTheme accent] forState:UIControlStateNormal];
    self.mdBack.titleLabel.font = [LHTheme f:12.5 w:UIFontWeightSemibold];
    self.mdBack.tintColor = [LHTheme accent];
    self.mdBack.titleEdgeInsets = UIEdgeInsetsMake(0, 3, 0, -3);
    self.mdBack.contentEdgeInsets = UIEdgeInsetsMake(0, -2, 0, 2);
    [self.mdBack addTarget:self action:@selector(backDocument) forControlEvents:UIControlEventTouchUpInside];
    [self.mdBar addSubview:self.mdBack];

    self.mdBarTitle = [LHTheme label:@"" font:[LHTheme f:11 w:UIFontWeightRegular] color:[LHTheme textFaint]];
    self.mdBarTitle.translatesAutoresizingMaskIntoConstraints = NO;
    self.mdBarTitle.textAlignment = NSTextAlignmentRight;
    self.mdBarTitle.lineBreakMode = NSLineBreakByTruncatingMiddle;
    [self.mdBar addSubview:self.mdBarTitle];

    UIView *hair = [UIView new];
    hair.translatesAutoresizingMaskIntoConstraints = NO;
    hair.backgroundColor = [LHTheme line];
    [self.mdBar addSubview:hair];

    [NSLayoutConstraint activateConstraints:@[
        [self.mdBar.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [self.mdBar.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [self.mdBar.topAnchor constraintEqualToAnchor:self.topAnchor],
        [self.mdBar.heightAnchor constraintEqualToConstant:LHReadmeBarHeight],

        [self.mdBack.leadingAnchor constraintEqualToAnchor:self.mdBar.leadingAnchor constant:12],
        [self.mdBack.centerYAnchor constraintEqualToAnchor:self.mdBar.centerYAnchor],

        [self.mdBarTitle.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.mdBack.trailingAnchor constant:10],
        [self.mdBarTitle.trailingAnchor constraintEqualToAnchor:self.mdBar.trailingAnchor constant:-12],
        [self.mdBarTitle.centerYAnchor constraintEqualToAnchor:self.mdBar.centerYAnchor],

        [hair.leadingAnchor constraintEqualToAnchor:self.mdBar.leadingAnchor],
        [hair.trailingAnchor constraintEqualToAnchor:self.mdBar.trailingAnchor],
        [hair.topAnchor constraintEqualToAnchor:self.mdBar.bottomAnchor],
        [hair.heightAnchor constraintEqualToConstant:0.5]
    ]];
}

/// 卡片内浏览：工具条（返回 README + 当前域名 + 浏览器打开）+ 一个独立的 WKWebView。
/// 单独一层而不是复用 README 的 web，返回时不用重建页面，也不影响已量好的高度。
- (void)setupBrowseLayer {
    self.browseLayer = [UIView new];
    self.browseLayer.translatesAutoresizingMaskIntoConstraints = NO;
    // 必须是不透明底色：页面还没画出来时，下面 README 的内容会透上来，看起来像卡死
    self.browseLayer.backgroundColor = [LHTheme card];
    self.browseLayer.hidden = YES;
    [self addSubview:self.browseLayer];

    UIView *bar = [UIView new];
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    bar.backgroundColor = [LHTheme glassSurface];
    [self.browseLayer addSubview:bar];

    UIButton *back = [UIButton buttonWithType:UIButtonTypeSystem];
    back.translatesAutoresizingMaskIntoConstraints = NO;
    [back setImage:[LHTheme symbol:@"chevron.left" size:12 color:[LHTheme accent]] forState:UIControlStateNormal];
    [back setTitle:@"README" forState:UIControlStateNormal];
    [back setTitleColor:[LHTheme accent] forState:UIControlStateNormal];
    back.titleLabel.font = [LHTheme f:12.5 w:UIFontWeightSemibold];
    back.tintColor = [LHTheme accent];
    back.titleEdgeInsets = UIEdgeInsetsMake(0, 3, 0, -3);
    back.contentEdgeInsets = UIEdgeInsetsMake(0, -2, 0, 2);
    [back addTarget:self action:@selector(closeBrowse) forControlEvents:UIControlEventTouchUpInside];
    back.accessibilityLabel = @"返回 README";
    [bar addSubview:back];

    self.browseOpen = [UIButton buttonWithType:UIButtonTypeSystem];
    self.browseOpen.translatesAutoresizingMaskIntoConstraints = NO;
    [self.browseOpen setImage:[LHTheme symbol:@"safari" size:15 color:[LHTheme textDim]] forState:UIControlStateNormal];
    self.browseOpen.tintColor = [LHTheme textDim];
    self.browseOpen.accessibilityLabel = @"用浏览器打开";
    [self.browseOpen addTarget:self action:@selector(openInSafari) forControlEvents:UIControlEventTouchUpInside];
    [bar addSubview:self.browseOpen];

    self.browseHost = [LHTheme label:@"" font:[LHTheme f:11 w:UIFontWeightRegular] color:[LHTheme textFaint]];
    self.browseHost.translatesAutoresizingMaskIntoConstraints = NO;
    self.browseHost.textAlignment = NSTextAlignmentRight;
    self.browseHost.lineBreakMode = NSLineBreakByTruncatingMiddle;
    [bar addSubview:self.browseHost];

    UIView *hair = [UIView new];
    hair.translatesAutoresizingMaskIntoConstraints = NO;
    hair.backgroundColor = [LHTheme line];
    [self.browseLayer addSubview:hair];

    WKWebViewConfiguration *cfg = [WKWebViewConfiguration new];
    cfg.allowsInlineMediaPlayback = YES;
    cfg.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeNone;
    self.browseWeb = [[WKWebView alloc] initWithFrame:CGRectZero configuration:cfg];
    self.browseWeb.translatesAutoresizingMaskIntoConstraints = NO;
    self.browseWeb.navigationDelegate = self;
    self.browseWeb.UIDelegate = self;
    self.browseWeb.opaque = NO;
    self.browseWeb.backgroundColor = UIColor.clearColor;
    self.browseWeb.scrollView.backgroundColor = UIColor.clearColor;
    self.browseWeb.scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    self.browseWeb.scrollView.alwaysBounceVertical = YES;
    [self.browseLayer addSubview:self.browseWeb];

    [NSLayoutConstraint activateConstraints:@[
        [self.browseLayer.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [self.browseLayer.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [self.browseLayer.topAnchor constraintEqualToAnchor:self.topAnchor],
        [self.browseLayer.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],

        [bar.leadingAnchor constraintEqualToAnchor:self.browseLayer.leadingAnchor],
        [bar.trailingAnchor constraintEqualToAnchor:self.browseLayer.trailingAnchor],
        [bar.topAnchor constraintEqualToAnchor:self.browseLayer.topAnchor],
        [bar.heightAnchor constraintEqualToConstant:42],

        [back.leadingAnchor constraintEqualToAnchor:bar.leadingAnchor constant:12],
        [back.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],

        [self.browseOpen.trailingAnchor constraintEqualToAnchor:bar.trailingAnchor constant:-8],
        [self.browseOpen.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],
        [self.browseOpen.widthAnchor constraintEqualToConstant:32],
        [self.browseOpen.heightAnchor constraintEqualToConstant:32],

        [self.browseHost.leadingAnchor constraintGreaterThanOrEqualToAnchor:back.trailingAnchor constant:10],
        [self.browseHost.trailingAnchor constraintEqualToAnchor:self.browseOpen.leadingAnchor constant:-4],
        [self.browseHost.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],

        [hair.leadingAnchor constraintEqualToAnchor:self.browseLayer.leadingAnchor],
        [hair.trailingAnchor constraintEqualToAnchor:self.browseLayer.trailingAnchor],
        [hair.topAnchor constraintEqualToAnchor:bar.bottomAnchor],
        [hair.heightAnchor constraintEqualToConstant:0.5],

        [self.browseWeb.leadingAnchor constraintEqualToAnchor:self.browseLayer.leadingAnchor],
        [self.browseWeb.trailingAnchor constraintEqualToAnchor:self.browseLayer.trailingAnchor],
        [self.browseWeb.topAnchor constraintEqualToAnchor:hair.bottomAnchor],
        [self.browseWeb.bottomAnchor constraintEqualToAnchor:self.browseLayer.bottomAnchor]
    ]];

    [self setupBrowseStatus];
}

/// 加载状态：转圈 + 一行说明；失败时下面多一个「重新加载」
- (void)setupBrowseStatus {
    UIStackView *box = [[UIStackView alloc] init];
    box.axis = UILayoutConstraintAxisVertical;
    box.alignment = UIStackViewAlignmentCenter;
    box.spacing = 10;
    box.translatesAutoresizingMaskIntoConstraints = NO;
    box.hidden = YES;
    [self.browseLayer addSubview:box];
    self.browseStatusBox = box;

    UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc]
        initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    spinner.color = [LHTheme textDim];
    [box addArrangedSubview:spinner];
    self.browseSpinner = spinner;

    UILabel *status = [LHTheme label:@"" font:[LHTheme f:12 w:UIFontWeightRegular] color:[LHTheme textDim]];
    status.textAlignment = NSTextAlignmentCenter;
    status.numberOfLines = 0;
    [box addArrangedSubview:status];
    self.browseStatus = status;

    UIButton *retry = [UIButton buttonWithType:UIButtonTypeSystem];
    retry.titleLabel.font = [LHTheme f:12 w:UIFontWeightSemibold];
    [retry setTitle:@"重新加载" forState:UIControlStateNormal];
    [retry setTitleColor:[LHTheme accent] forState:UIControlStateNormal];
    retry.backgroundColor = [[LHTheme accent] colorWithAlphaComponent:0.10];
    retry.layer.cornerRadius = 13;
    retry.layer.cornerCurve = kCACornerCurveContinuous;
    retry.contentEdgeInsets = UIEdgeInsetsMake(5, 14, 5, 14);
    retry.hidden = YES;
    [retry addTarget:self action:@selector(retryBrowse) forControlEvents:UIControlEventTouchUpInside];
    [box addArrangedSubview:retry];
    self.browseRetry = retry;

    [NSLayoutConstraint activateConstraints:@[
        [box.centerXAnchor constraintEqualToAnchor:self.browseLayer.centerXAnchor],
        [box.centerYAnchor constraintEqualToAnchor:self.browseLayer.centerYAnchor],
        [box.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.browseLayer.leadingAnchor constant:24],
        [box.trailingAnchor constraintLessThanOrEqualToAnchor:self.browseLayer.trailingAnchor constant:-24]
    ]];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self.web stopLoading];
    [self.browseWeb stopLoading];
    self.web.navigationDelegate = nil;
    self.web.UIDelegate = nil;
    self.browseWeb.navigationDelegate = nil;
    self.browseWeb.UIDelegate = nil;
    @try {
        [self.web.configuration.userContentController removeScriptMessageHandlerForName:@"lhHeight"];
    } @catch (__unused NSException *e) {}
}

- (void)appearanceChanged {
    if (self.markdown.length == 0) return;
    [self applyDocument:[self currentDocument]];
}

#pragma mark - 文档

- (void)loadMarkdown:(NSString *)markdown fullName:(NSString *)fullName ref:(NSString *)ref {
    [self loadMarkdown:markdown fullName:fullName ref:ref basePath:@"" title:@"README"];
}

- (void)loadMarkdown:(NSString *)markdown
             fullName:(NSString *)fullName
                  ref:(NSString *)ref
             basePath:(NSString *)basePath
                title:(NSString *)title {
    [self.mdHistory removeAllObjects];
    self.loadingDoc = NO;
    [self applyDocument:@{
        @"markdown": markdown ?: @"",
        @"fullName": fullName ?: @"",
        @"ref": ref.length ? ref : @"HEAD",
        @"basePath": basePath ?: @"",
        @"title": title.length ? title : @"README"
    }];
}

- (NSDictionary *)currentDocument {
    return @{
        @"markdown": self.markdown ?: @"",
        @"fullName": self.fullName ?: @"",
        @"ref": self.ref ?: @"HEAD",
        @"basePath": self.basePath ?: @"",
        @"title": self.docTitle ?: @"README"
    };
}

- (void)applyDocument:(NSDictionary *)doc {
    self.markdown = doc[@"markdown"] ?: @"";
    self.fullName = doc[@"fullName"] ?: @"";
    self.ref = doc[@"ref"] ?: @"HEAD";
    self.basePath = doc[@"basePath"] ?: @"";
    self.docTitle = doc[@"title"] ?: @"README";

    NSString *html = [[self class] htmlFromMarkdown:self.markdown
                                           fullName:self.fullName
                                                ref:self.ref
                                           basePath:self.basePath
                                             isDark:[LHTheme isDark]];
    [self loadHTML:html];
    [self updateDocumentBar];
}

- (void)updateDocumentBar {
    BOOL show = (self.mdHistory.count > 0);
    [self setDocumentBarVisible:show];
    self.mdBarTitle.text = self.docTitle.length ? self.docTitle : @"README";
    [self.mdBack setTitle:(self.mdHistory.count > 1 ? @"上一页" : @"README") forState:UIControlStateNormal];
}

- (void)setDocumentBarVisible:(BOOL)visible {
    if (self.mdBar.hidden == !visible) return;
    self.mdBar.hidden = !visible;
    self.webTop.constant = visible ? LHReadmeBarHeight : 0;
    [self setNeedsLayout];
    // 内容高度没变，但卡片要跟着多出 / 少掉一条导航条
    if (self.ready && self.lastHeight > 0 && self.onHeightChange) {
        self.onHeightChange(self.lastHeight + (visible ? LHReadmeBarHeight : 0));
    }
}

- (void)backDocument {
    if (self.loadingDoc) return;
    if (self.mdHistory.count == 0) return;
    NSDictionary *doc = self.mdHistory.lastObject;
    [self.mdHistory removeLastObject];
    [self applyDocument:doc];
    [LHTools haptic];
}

- (void)loadHTML:(NSString *)html {
    self.ready = NO;
    [self.web loadHTMLString:html baseURL:nil];
}

#pragma mark - 高度

- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message {
    if (![message.name isEqualToString:@"lhHeight"]) return;
    [self applyHeight:[message.body doubleValue]];
}

- (void)applyHeight:(CGFloat)h {
    if (h <= 0) return;
    if (fabs(h - self.lastHeight) < 1.0 && self.ready) return;
    self.lastHeight = h;
    self.ready = YES;
    CGFloat extra = self.mdBar.hidden ? 0 : LHReadmeBarHeight;
    if (self.onHeightChange) self.onHeightChange(h + extra);
}

/// JS 消息没回来时的兜底：直接问一次页面高度
- (void)measureNow {
    __weak typeof(self) weakSelf = self;
    [self.web evaluateJavaScript:@"Math.max(document.body.scrollHeight,document.documentElement.scrollHeight)"
               completionHandler:^(id result, NSError *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || error) return;
        [self applyHeight:[result doubleValue]];
    }];
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    if (webView == self.browseWeb) {
        [self endBrowseStatus];
        NSURL *url = webView.URL;
        if (url.host.length) self.browseHost.text = url.host;
        return;
    }
    __weak typeof(self) weakSelf = self;
    for (NSNumber *delay in @[@0.35, @1.6]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [weakSelf measureNow];
        });
    }
}

- (void)webView:(WKWebView *)webView
    didFailProvisionalNavigation:(WKNavigation *)navigation
                       withError:(NSError *)error {
    if (webView != self.browseWeb) return;
    if (error.code == NSURLErrorCancelled) return;
    [self failBrowse:@"这个页面打不开，可以点右上角用浏览器打开"];
}

- (void)webView:(WKWebView *)webView didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    if (webView != self.browseWeb) return;
    if (error.code == NSURLErrorCancelled) return;
    [self failBrowse:@"这个页面打不开，可以点右上角用浏览器打开"];
}

- (void)webViewWebContentProcessDidTerminate:(WKWebView *)webView {
    if (webView == self.browseWeb) {
        [self failBrowse:@"页面被系统回收了，点「重新加载」再试"];
        return;
    }
    // README 自己的进程被回收：按当前文档重新渲染
    if (self.markdown.length) [self applyDocument:[self currentDocument]];
}

#pragma mark - 导航

- (void)openExternal:(NSURL *)url {
    if (!url) return;
    if (self.onOpenLink) {
        self.onOpenLink(url);
    } else {
        [LHTools openURL:url.absoluteString];
    }
}

- (BOOL)isBrowsableURL:(NSURL *)url {
    NSString *scheme = url.scheme.lowercaseString;
    return [scheme isEqualToString:@"http"] || [scheme isEqualToString:@"https"];
}

/// 在 README 卡片里打开网页，不离开详情页
- (void)openInside:(NSURL *)url {
    if (!url) return;
    if (![self isBrowsableURL:url]) {
        [self openExternal:url];
        return;
    }
    if (!self.browsing) {
        self.browsing = YES;
        self.browseLayer.hidden = NO;
        [self bringSubviewToFront:self.browseLayer];
        if (self.onBrowseModeChange) self.onBrowseModeChange(YES);
    }
    self.browseLastURL = url;
    self.browseHost.text = url.host.length ? url.host : url.absoluteString;
    [self beginBrowseStatus];
    [self.browseWeb loadRequest:[NSURLRequest requestWithURL:url]];
}

- (void)closeBrowse {
    if (!self.browsing) return;
    self.browsing = NO;
    [self endBrowseStatus];
    [self.browseWeb stopLoading];
    self.browseLayer.hidden = YES;
    if (self.onBrowseModeChange) self.onBrowseModeChange(NO);
}

- (void)openInSafari {
    NSURL *url = self.browseWeb.URL ?: self.browseLastURL;
    if (url) [self openExternal:url];
}

- (void)retryBrowse {
    if (self.browseWeb.URL) {
        [self beginBrowseStatus];
        [self.browseWeb reload];
    } else if (self.browseLastURL) {
        [self openInside:self.browseLastURL];
    }
}

- (void)beginBrowseStatus {
    self.browseLoading = YES;
    self.browseStatusBox.hidden = NO;
    self.browseRetry.hidden = YES;
    self.browseStatus.text = @"正在加载页面…";
    [self.browseSpinner startAnimating];

    NSInteger token = ++self.browseToken;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(20 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || token != self.browseToken || !self.browseLoading) return;
        [self failBrowse:@"加载超时了，可以点右上角用浏览器打开"];
    });
}

- (void)endBrowseStatus {
    self.browseLoading = NO;
    self.browseToken += 1;
    [self.browseSpinner stopAnimating];
    self.browseStatusBox.hidden = YES;
}

- (void)failBrowse:(NSString *)message {
    self.browseLoading = NO;
    self.browseToken += 1;
    [self.browseSpinner stopAnimating];
    self.browseStatusBox.hidden = NO;
    self.browseStatus.text = message.length ? message : @"这个页面打不开";
    self.browseRetry.hidden = NO;
}

#pragma mark - 站内 Markdown

- (BOOL)isMarkdownPath:(NSString *)path {
    NSString *ext = path.pathExtension.lowercaseString;
    return [ext isEqualToString:@"md"] || [ext isEqualToString:@"markdown"] || [ext isEqualToString:@"mdx"];
}

/// 解析 GitHub 仓库文件链接：github.com/o/r/(blob|raw)/ref/path 或 raw.githubusercontent.com/o/r/ref/path
- (NSDictionary *)githubFileForURL:(NSURL *)url {
    NSString *host = url.host.lowercaseString;
    if (host.length == 0) return nil;

    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    for (NSString *raw in url.pathComponents) {
        NSString *c = [raw stringByRemovingPercentEncoding] ?: raw;
        if (c.length == 0 || [c isEqualToString:@"/"] || [c isEqualToString:@"."]) continue;
        if ([c isEqualToString:@".."]) {
            if (parts.count) [parts removeLastObject];
            continue;
        }
        [parts addObject:c];
    }

    if ([host isEqualToString:@"github.com"]) {
        if (parts.count < 5) return nil;
        NSString *kind = parts[2].lowercaseString;
        if (![kind isEqualToString:@"blob"] && ![kind isEqualToString:@"raw"]) return nil;
        NSString *path = [[parts subarrayWithRange:NSMakeRange(4, parts.count - 4)]
                          componentsJoinedByString:@"/"];
        if (path.length == 0) return nil;
        return @{@"fullName": [NSString stringWithFormat:@"%@/%@", parts[0], parts[1]],
                 @"ref": parts[3],
                 @"path": path};
    }

    if ([host isEqualToString:@"raw.githubusercontent.com"]) {
        if (parts.count < 4) return nil;
        NSString *path = [[parts subarrayWithRange:NSMakeRange(3, parts.count - 3)]
                          componentsJoinedByString:@"/"];
        if (path.length == 0) return nil;
        return @{@"fullName": [NSString stringWithFormat:@"%@/%@", parts[0], parts[1]],
                 @"ref": parts[2],
                 @"path": path};
    }
    return nil;
}

/// 仓库里的 .md 直接在本卡片里换内容，不再丢给 WKWebView 去渲染整页 GitHub
- (BOOL)openDocumentForURL:(NSURL *)url {
    NSDictionary *file = [self githubFileForURL:url];
    if (!file) return NO;
    if (![self isMarkdownPath:file[@"path"]]) return NO;
    if (self.loadingDoc) return YES;

    self.loadingDoc = YES;
    if (self.browsing) [self closeBrowse];

    NSString *full = file[@"fullName"];
    NSString *path = file[@"path"];
    NSString *ref = file[@"ref"];
    NSString *title = path.lastPathComponent;

    [self setDocumentBarVisible:YES];
    self.mdBarTitle.text = [NSString stringWithFormat:@"正在读取 %@…", title];

    __weak typeof(self) weakSelf = self;
    [LHSearchKit fetchGithubText:full path:path ref:ref completion:^(NSString *text, NSString *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self.loadingDoc = NO;
        if (text.length == 0) {
            [self updateDocumentBar];
            if (self.mdHistory.count == 0) [self setDocumentBarVisible:NO];
            [LHTools toast:error.length ? error : @"这个文件读不出来"];
            return;
        }
        if (self.markdown.length) {
            [self.mdHistory addObject:[self currentDocument]];
        }
        [self applyDocument:@{
            @"markdown": text,
            @"fullName": full ?: @"",
            @"ref": ref.length ? ref : @"HEAD",
            @"basePath": [path stringByDeletingLastPathComponent] ?: @"",
            @"title": title
        }];
        [LHTools haptic];
    }];
    return YES;
}

- (void)webView:(WKWebView *)webView
    decidePolicyForNavigationAction:(WKNavigationAction *)navigationAction
                    decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler {
    NSURL *url = navigationAction.request.URL;

    if (webView == self.browseWeb) {
        if (![self isBrowsableURL:url] && ![url.scheme isEqualToString:@"about"]) {
            decisionHandler(WKNavigationActionPolicyCancel);
            [self openExternal:url];
            return;
        }
        decisionHandler(WKNavigationActionPolicyAllow);
        return;
    }

    if (navigationAction.navigationType == WKNavigationTypeLinkActivated) {
        decisionHandler(WKNavigationActionPolicyCancel);
        if (url.fragment.length > 0 && (url.scheme.length == 0 || [url.scheme isEqualToString:@"about"])) return;
        if ([url.scheme isEqualToString:@"about"]) return;
        if ([self openDocumentForURL:url]) return;
        [self openInside:url];
        return;
    }
    decisionHandler(WKNavigationActionPolicyAllow);
}

- (WKWebView *)webView:(WKWebView *)webView
    createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration
               forNavigationAction:(WKNavigationAction *)navigationAction
                    windowFeatures:(WKWindowFeatures *)windowFeatures {
    NSURL *url = navigationAction.request.URL;
    if (webView == self.browseWeb) {
        // 网页里的 target="_blank" 也塞回同一个浏览视图
        if ([self isBrowsableURL:url]) {
            [self beginBrowseStatus];
            [self.browseWeb loadRequest:navigationAction.request];
        } else {
            [self openExternal:url];
        }
        return nil;
    }
    if ([self openDocumentForURL:url]) return nil;
    [self openInside:url];
    return nil;
}

#pragma mark - Markdown → HTML

+ (NSString *)htmlFromMarkdown:(NSString *)markdown
                      fullName:(NSString *)fullName
                           ref:(NSString *)ref
                        isDark:(BOOL)isDark {
    return [LHMarkdownHTML documentFromMarkdown:markdown
                                       fullName:fullName
                                            ref:ref
                                       basePath:nil
                                         isDark:isDark];
}

+ (NSString *)htmlFromMarkdown:(NSString *)markdown
                      fullName:(NSString *)fullName
                           ref:(NSString *)ref
                      basePath:(NSString *)basePath
                        isDark:(BOOL)isDark {
    return [LHMarkdownHTML documentFromMarkdown:markdown
                                       fullName:fullName
                                            ref:ref
                                       basePath:basePath
                                         isDark:isDark];
}

@end
