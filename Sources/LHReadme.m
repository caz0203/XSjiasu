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

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(appearanceChanged)
                                                 name:LHAppearanceDidChangeNotification
                                               object:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self.web stopLoading];
    self.web.navigationDelegate = nil;
    self.web.UIDelegate = nil;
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
    __weak typeof(self) weakSelf = self;
    for (NSNumber *delay in @[@0.35, @1.6]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [weakSelf measureNow];
        });
    }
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

- (void)webView:(WKWebView *)webView
    decidePolicyForNavigationAction:(WKNavigationAction *)navigationAction
                    decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler {
    NSURL *url = navigationAction.request.URL;
    if (navigationAction.navigationType == WKNavigationTypeLinkActivated) {
        decisionHandler(WKNavigationActionPolicyCancel);
        if (url.fragment.length > 0 && (url.scheme.length == 0 || [url.scheme isEqualToString:@"about"])) return;
        if ([url.scheme isEqualToString:@"about"]) return;
        [self openExternal:url];
        return;
    }
    decisionHandler(WKNavigationActionPolicyAllow);
}

- (WKWebView *)webView:(WKWebView *)webView
    createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration
               forNavigationAction:(WKNavigationAction *)navigationAction
                    windowFeatures:(WKWindowFeatures *)windowFeatures {
    [self openExternal:navigationAction.request.URL];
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
