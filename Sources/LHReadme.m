//
//  LHReadme.m
//  GitHub README 渲染：WKWebView + GitHub 排版
//

#import "LHReadme.h"
#import "LHMarkdownHTML.h"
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

@interface LHReadmeView () <WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler>
@property (nonatomic, strong) WKWebView *web;
@property (nonatomic, copy) NSString *markdown;
@property (nonatomic, copy) NSString *fullName;
@property (nonatomic, copy) NSString *ref;
@property (nonatomic, assign) CGFloat lastHeight;
@property (nonatomic, assign) BOOL ready;
@property (nonatomic, strong) UIView *browseLayer;
@property (nonatomic, strong) WKWebView *browseWeb;
@property (nonatomic, strong) UILabel *browseHost;
@property (nonatomic, assign, getter=isBrowsing) BOOL browsing;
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

    [NSLayoutConstraint activateConstraints:@[
        [self.web.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [self.web.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [self.web.topAnchor constraintEqualToAnchor:self.topAnchor],
        [self.web.bottomAnchor constraintEqualToAnchor:self.bottomAnchor]
    ]];

    [self setupBrowseLayer];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(appearanceChanged)
                                                 name:LHAppearanceDidChangeNotification
                                               object:nil];
}

/// 卡片内浏览：工具条（返回 README + 当前域名）+ 一个独立的 WKWebView。
/// 单独一层而不是复用 README 的 web，返回时不用重建页面，也不影响已量好的高度。
- (void)setupBrowseLayer {
    self.browseLayer = [UIView new];
    self.browseLayer.translatesAutoresizingMaskIntoConstraints = NO;
    self.browseLayer.backgroundColor = [LHTheme glassSurface];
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
    [back addTarget:self action:@selector(closeBrowse) forControlEvents:UIControlEventTouchUpInside];
    back.accessibilityLabel = @"返回 README";
    [bar addSubview:back];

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

        [self.browseHost.leadingAnchor constraintGreaterThanOrEqualToAnchor:back.trailingAnchor constant:10],
        [self.browseHost.trailingAnchor constraintEqualToAnchor:bar.trailingAnchor constant:-12],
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
    [self loadMarkdown:self.markdown fullName:self.fullName ref:self.ref];
}

- (void)loadMarkdown:(NSString *)markdown fullName:(NSString *)fullName ref:(NSString *)ref {
    self.markdown = markdown ?: @"";
    self.fullName = fullName ?: @"";
    self.ref = ref.length ? ref : @"HEAD";
    NSString *html = [[self class] htmlFromMarkdown:self.markdown
                                           fullName:self.fullName
                                                ref:self.ref
                                             isDark:[LHTheme isDark]];
    [self loadHTML:html];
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
    if (self.onHeightChange) self.onHeightChange(h);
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
    [LHTools toast:@"这个页面打不开"];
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
    self.browseHost.text = url.host.length ? url.host : url.absoluteString;
    [self.browseWeb loadRequest:[NSURLRequest requestWithURL:url]];
}

- (void)closeBrowse {
    if (!self.browsing) return;
    self.browsing = NO;
    [self.browseWeb stopLoading];
    self.browseLayer.hidden = YES;
    if (self.onBrowseModeChange) self.onBrowseModeChange(NO);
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
            [self.browseWeb loadRequest:navigationAction.request];
        } else {
            [self openExternal:url];
        }
        return nil;
    }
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
                                         isDark:isDark];
}

@end
