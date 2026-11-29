#import "LHUI.h"
#import <WebKit/WebKit.h>
#import <objc/runtime.h>

#pragma mark - 嗅探结果面板

@interface LHSniffSheet : UIViewController <UITableViewDelegate, UITableViewDataSource>
@property (nonatomic, strong) NSArray<NSDictionary *> *items;
@property (nonatomic, copy) void (^onPick)(NSDictionary *item, BOOL download);
@end

@implementation LHSniffSheet

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [LHTheme bg];
    self.title = @"抓到的媒体地址";

    UITableView *table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    table.translatesAutoresizingMaskIntoConstraints = NO;
    table.backgroundColor = [UIColor clearColor];
    table.separatorStyle = UITableViewCellSeparatorStyleNone;
    table.rowHeight = 64;
    table.delegate = self;
    table.dataSource = self;
    [self.view addSubview:table];
    [NSLayoutConstraint activateConstraints:@[
        [table.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [table.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [table.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [table.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.items.count; }

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"sniff"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"sniff"];
        cell.backgroundColor = [LHTheme card];
        cell.textLabel.textColor = [LHTheme text];
        cell.detailTextLabel.textColor = [LHTheme textFaint];
        cell.textLabel.font = [LHTheme f:13.5 w:UIFontWeightMedium];
        cell.detailTextLabel.font = [LHTheme f:11 w:UIFontWeightRegular];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        UIButton *dl = [UIButton buttonWithType:UIButtonTypeSystem];
        dl.frame = CGRectMake(0, 0, 34, 34);
        dl.backgroundColor = [[LHTheme accent] colorWithAlphaComponent:0.16];
        dl.layer.cornerRadius = 17;
        [dl setImage:[LHTheme symbol:@"arrow.down" size:12 color:[LHTheme accent]] forState:UIControlStateNormal];
        dl.tag = 900;
        cell.accessoryView = dl;
    }
    NSDictionary *d = self.items[indexPath.row];
    NSString *url = d[@"url"];
    cell.textLabel.text = [LHTools fileNameFromURL:url].length ? [LHTools fileNameFromURL:url] : [NSURLComponents componentsWithString:url].host;
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · %@", d[@"kind"], [NSURLComponents componentsWithString:url].host ?: @""];
    UIButton *dl = (UIButton *)[cell.accessoryView viewWithTag:900];
    [dl removeTarget:nil action:NULL forControlEvents:UIControlEventAllEvents];
    objc_setAssociatedObject(dl, "idx", @(indexPath.row), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [dl addTarget:self action:@selector(downloadTapped:) forControlEvents:UIControlEventTouchUpInside];
    return cell;
}

- (void)downloadTapped:(UIButton *)sender {
    NSNumber *idx = objc_getAssociatedObject(sender, "idx");
    if (!idx) return;
    NSDictionary *d = self.items[idx.integerValue];
    void (^pick)(NSDictionary *, BOOL) = self.onPick;
    [self dismissViewControllerAnimated:YES completion:^{ if (pick) pick(d, YES); }];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    NSDictionary *d = self.items[indexPath.row];
    void (^pick)(NSDictionary *, BOOL) = self.onPick;
    [self dismissViewControllerAnimated:YES completion:^{ if (pick) pick(d, NO); }];
}

@end

#pragma mark - 嗅探浏览器

@interface LHBrowserViewController () <WKNavigationDelegate, WKScriptMessageHandler>
@property (nonatomic, strong) WKWebView *web;
@property (nonatomic, copy) NSString *entryURL;
@property (nonatomic, strong) NSDictionary *extraHeaders;
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *sniffed;
@property (nonatomic, strong) UILabel *urlLabel;
@property (nonatomic, strong) UIButton *countButton;
@property (nonatomic, strong) UIProgressView *progressBar;
@end

@implementation LHBrowserViewController

- (instancetype)initWithURL:(NSString *)url headers:(NSDictionary *)headers {
    if (self = [super init]) {
        _entryURL = url;
        _extraHeaders = headers ?: @{};
        _sniffed = [NSMutableArray array];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [LHTheme bg];
    self.title = @"浏览器嗅探";

    WKWebViewConfiguration *cfg = [WKWebViewConfiguration new];
    cfg.allowsInlineMediaPlayback = YES;
    cfg.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeNone;
    WKUserContentController *uc = [WKUserContentController new];
    [uc addScriptMessageHandler:self name:@"sniff"];
    NSString *js =
    @"(function(){if(window.__slHooked)return;window.__slHooked=true;"
     "function send(u){try{if(!u)return;u=String(u);if(u.indexOf('blob:')===0)return;"
     "if(!/^https?:/i.test(u)){try{u=new URL(u,location.href).href}catch(e){return}}"
     "window.webkit.messageHandlers.sniff.postMessage(u)}catch(e){}}"
     "var op=XMLHttpRequest.prototype.open;XMLHttpRequest.prototype.open=function(m,u){send(u);return op.apply(this,arguments)};"
     "var of=window.fetch;if(of){window.fetch=function(i){try{send(typeof i==='string'?i:(i&&i.url))}catch(e){}return of.apply(this,arguments)}};"
     "document.addEventListener('loadedmetadata',function(e){var t=e.target;if(t&&(t.currentSrc||t.src))send(t.currentSrc||t.src)},true);"
     "setInterval(function(){var vs=document.querySelectorAll('video,source,audio');"
     "for(var i=0;i<vs.length;i++){var s=vs[i].currentSrc||vs[i].src;if(s)send(s)}},1800);"
     "})();";
    WKUserScript *us = [[WKUserScript alloc] initWithSource:js injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:NO];
    [uc addUserScript:us];
    cfg.userContentController = uc;

    self.web = [[WKWebView alloc] initWithFrame:CGRectZero configuration:cfg];
    self.web.translatesAutoresizingMaskIntoConstraints = NO;
    self.web.navigationDelegate = self;
    self.web.allowsBackForwardNavigationGestures = YES;
    self.web.backgroundColor = [LHTheme bg];
    self.web.opaque = NO;
    [self.view addSubview:self.web];

    self.progressBar = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleBar];
    self.progressBar.translatesAutoresizingMaskIntoConstraints = NO;
    self.progressBar.progressTintColor = [LHTheme accent];
    self.progressBar.trackTintColor = [LHTheme line];
    [self.view addSubview:self.progressBar];

    UIView *toolbar = [UIView new];
    toolbar.translatesAutoresizingMaskIntoConstraints = NO;
    toolbar.backgroundColor = [LHTheme bgSoft];
    [self.view addSubview:toolbar];

    self.urlLabel = [LHTheme label:@"" font:[LHTheme f:11 w:UIFontWeightRegular] color:[LHTheme textFaint]];
    self.urlLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.urlLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
    [toolbar addSubview:self.urlLabel];

    UIButton *back = [self toolButton:@"chevron.left" action:@selector(goBack)];
    UIButton *fwd = [self toolButton:@"chevron.right" action:@selector(goForward)];
    UIButton *reload = [self toolButton:@"arrow.clockwise" action:@selector(reloadPage)];
    self.countButton = [LHUIStyle miniButton:@"抓到 0 条" color:[LHTheme success]];
    [self.countButton addTarget:self action:@selector(showSniffed) forControlEvents:UIControlEventTouchUpInside];
    [toolbar addSubview:back];
    [toolbar addSubview:fwd];
    [toolbar addSubview:reload];
    [toolbar addSubview:self.countButton];

    [NSLayoutConstraint activateConstraints:@[
        [self.web.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.web.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.web.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.web.bottomAnchor constraintEqualToAnchor:toolbar.topAnchor],

        [self.progressBar.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.progressBar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.progressBar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.progressBar.heightAnchor constraintEqualToConstant:2],

        [toolbar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [toolbar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [toolbar.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor],
        [toolbar.heightAnchor constraintEqualToConstant:84],

        [self.urlLabel.topAnchor constraintEqualToAnchor:toolbar.topAnchor constant:6],
        [self.urlLabel.leadingAnchor constraintEqualToAnchor:toolbar.leadingAnchor constant:16],
        [self.urlLabel.trailingAnchor constraintEqualToAnchor:toolbar.trailingAnchor constant:-16],

        [back.leadingAnchor constraintEqualToAnchor:toolbar.leadingAnchor constant:14],
        [back.topAnchor constraintEqualToAnchor:self.urlLabel.bottomAnchor constant:6],
        [back.widthAnchor constraintEqualToConstant:34],
        [back.heightAnchor constraintEqualToConstant:34],
        [fwd.leadingAnchor constraintEqualToAnchor:back.trailingAnchor constant:8],
        [fwd.centerYAnchor constraintEqualToAnchor:back.centerYAnchor],
        [fwd.widthAnchor constraintEqualToConstant:34],
        [fwd.heightAnchor constraintEqualToConstant:34],
        [reload.leadingAnchor constraintEqualToAnchor:fwd.trailingAnchor constant:8],
        [reload.centerYAnchor constraintEqualToAnchor:back.centerYAnchor],
        [reload.widthAnchor constraintEqualToConstant:34],
        [reload.heightAnchor constraintEqualToConstant:34],
        [self.countButton.trailingAnchor constraintEqualToAnchor:toolbar.trailingAnchor constant:-14],
        [self.countButton.centerYAnchor constraintEqualToAnchor:back.centerYAnchor]
    ]];

    [self.web addObserver:self forKeyPath:@"estimatedProgress" options:NSKeyValueObservingOptionNew context:nil];

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:self.entryURL]];
    if (self.extraHeaders.count) {
        for (NSString *k in self.extraHeaders) {
            if ([k.lowercaseString isEqualToString:@"user-agent"]) continue;
            [req setValue:self.extraHeaders[k] forHTTPHeaderField:k];
        }
    }
    [self.web loadRequest:req];
}

- (UIButton *)toolButton:(NSString *)symbol action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.translatesAutoresizingMaskIntoConstraints = NO;
    b.backgroundColor = [LHTheme card];
    b.layer.cornerRadius = 9;
    [b setImage:[LHTheme symbol:symbol size:13 color:[LHTheme text]] forState:UIControlStateNormal];
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)dealloc {
    @try { [self.web removeObserver:self forKeyPath:@"estimatedProgress"]; } @catch (__unused NSException *e) {}
    [self.web.configuration.userContentController removeScriptMessageHandlerForName:@"sniff"];
}

- (void)closeTapped { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)goBack { if (self.web.canGoBack) [self.web goBack]; }
- (void)goForward { if (self.web.canGoForward) [self.web goForward]; }
- (void)reloadPage { [self.web reload]; }

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if ([keyPath isEqualToString:@"estimatedProgress"]) {
        self.progressBar.progress = self.web.estimatedProgress;
        self.progressBar.hidden = self.web.estimatedProgress >= 1.0;
    }
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    self.urlLabel.text = webView.URL.absoluteString;
    [self harvest];
}

- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    self.urlLabel.text = [NSString stringWithFormat:@"加载失败：%@", error.localizedDescription];
}

- (void)harvest {
    NSString *js = @"JSON.stringify(Array.from(document.querySelectorAll('video,source,audio')).map(function(e){return e.currentSrc||e.src}).filter(Boolean).concat(Array.from(performance.getEntriesByType('resource')).map(function(r){return r.name}).filter(function(n){return /\\.(m3u8|mp4|m4a|mp3|flv)(\\?|$)/i.test(n)})))";
    __weak typeof(self) weakSelf = self;
    [self.web evaluateJavaScript:js completionHandler:^(id result, NSError *error) {
        if (![result isKindOfClass:NSString.class]) return;
        NSData *data = [(NSString *)result dataUsingEncoding:NSUTF8StringEncoding];
        NSArray *arr = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
        if (![arr isKindOfClass:NSArray.class]) return;
        for (NSString *u in arr) if ([u isKindOfClass:NSString.class]) [weakSelf addSniffed:u];
    }];
}

- (void)userContentController:(WKUserContentController *)userContentController didReceiveScriptMessage:(WKScriptMessage *)message {
    if (![message.name isEqualToString:@"sniff"]) return;
    id body = message.body;
    if (![body isKindOfClass:NSString.class]) return;
    NSString *url = body;
    if ([url hasPrefix:@"//"]) url = [@"https:" stringByAppendingString:url];
    [self addSniffed:url];
}

- (void)addSniffed:(NSString *)url {
    if (url.length > 3000) return;
    if (![LHTools looksLikeMediaURL:url]) return;
    NSString *low = url.lowercaseString;
    if ([low containsString:@".ts"] && ![low containsString:@".m3u8"]) {
        // 分片太多，只在没有其他结果时保留 1 条
    }
    for (NSDictionary *d in self.sniffed) if ([d[@"url"] isEqual:url]) return;
    NSDictionary *d = @{@"url": url, @"kind": [LHTools mediaKindOfURL:url]};
    [self.sniffed addObject:d];
    [self.countButton setTitle:[NSString stringWithFormat:@"抓到 %lu 条", (unsigned long)self.sniffed.count] forState:UIControlStateNormal];
    [self.countButton setTitleColor:[LHTheme success] forState:UIControlStateNormal];
}

- (void)showSniffed {
    if (self.sniffed.count == 0) {
        [LHTools toast:@"还没抓到媒体地址\n在页面里点一次播放，或等几秒"];
        return;
    }
    LHSniffSheet *sheet = [LHSniffSheet new];
    sheet.items = [self.sniffed copy];
    __weak typeof(self) weakSelf = self;
    sheet.onPick = ^(NSDictionary *item, BOOL download) {
        NSString *url = item[@"url"];
        if (download) {
            LHTask *t = [[LHDownloadManager shared] enqueueURL:url
                                                       headers:[LHHTTP mediaHeadersForURL:url]
                                                         title:[LHTools fileNameFromURL:url]
                                                      fileName:nil];
            (void)t;
            [LHTools toast:@"已加入下载"];
        } else {
            [LHPlayerViewController presentURL:url headers:[LHHTTP mediaHeadersForURL:url] from:weakSelf title:[LHTools fileNameFromURL:url]];
        }
    };
    UINavigationController *nav = [LHUIStyle wrap:sheet title:@"抓到的媒体地址"];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    [self presentViewController:nav animated:YES completion:nil];
}

#pragma mark 导航拦截

- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)navigationAction decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler {
    NSURL *url = navigationAction.request.URL;
    NSString *s = url.absoluteString ?: @"";
    if (navigationAction.navigationType == WKNavigationTypeLinkActivated && [LHTools looksLikeMediaURL:s]) {
        [self addSniffed:s];
        decisionHandler(WKNavigationActionPolicyCancel);
        [self showSniffed];
        return;
    }
    decisionHandler(WKNavigationActionPolicyAllow);
}

@end

#pragma mark - 播放器

@interface LHPlayerViewController ()
@property (nonatomic, strong) AVPlayerItem *observedItem;
@end

@implementation LHPlayerViewController

+ (instancetype)makeWithItem:(AVPlayerItem *)item title:(NSString *)title {
    LHPlayerViewController *vc = [LHPlayerViewController new];
    vc.player = [AVPlayer playerWithPlayerItem:item];
    vc.title = title;
    vc.modalPresentationStyle = UIModalPresentationFullScreen;
    vc.entersFullScreenWhenPlaybackBegins = NO;
    vc.exitsFullScreenWhenPlaybackEnds = NO;
    vc.showsPlaybackControls = YES;
    vc.observedItem = item;
    [vc.player play];

    return vc;
}

+ (void)presentURL:(NSString *)url headers:(NSDictionary *)headers from:(UIViewController *)vc title:(NSString *)title {
    NSURL *u = [NSURL URLWithString:url];
    if (!u) { [LHTools toast:@"地址无效"]; return; }
    NSDictionary *opts = headers.count ? @{@"AVURLAssetHTTPHeaderFieldsKey": headers} : nil;
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:u options:opts];
    AVPlayerItem *item = [AVPlayerItem playerItemWithAsset:asset];
    LHPlayerViewController *p = [self makeWithItem:item title:title];
    [vc presentViewController:p animated:YES completion:nil];
    [p observeStatus];
}

+ (void)presentFile:(NSString *)path from:(UIViewController *)vc title:(NSString *)title {
    if (![[NSFileManager defaultManager] fileExistsAtPath:path]) { [LHTools toast:@"文件不存在"]; return; }
    AVPlayerItem *item = [AVPlayerItem playerItemWithURL:[NSURL fileURLWithPath:path]];
    LHPlayerViewController *p = [self makeWithItem:item title:title ?: path.lastPathComponent];
    [vc presentViewController:p animated:YES completion:nil];
    [p observeStatus];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;
    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    close.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
    close.layer.cornerRadius = 19;
    [close setImage:[LHTheme symbol:@"xmark" size:14 color:UIColor.whiteColor] forState:UIControlStateNormal];
    [close addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    close.translatesAutoresizingMaskIntoConstraints = NO;
    UIView *overlay = self.contentOverlayView ?: self.view;
    [overlay addSubview:close];
    [NSLayoutConstraint activateConstraints:@[
        [close.trailingAnchor constraintEqualToAnchor:overlay.trailingAnchor constant:-18],
        [close.topAnchor constraintEqualToAnchor:overlay.topAnchor constant:18],
        [close.widthAnchor constraintEqualToConstant:38],
        [close.heightAnchor constraintEqualToConstant:38]
    ]];
}

- (void)observeStatus {
    __weak typeof(self) weakSelf = self;
    [self.observedItem addObserver:self forKeyPath:@"status" options:NSKeyValueObservingOptionNew context:nil];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(6.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (weakSelf.observedItem.status == AVPlayerItemStatusFailed) {
            [LHTools toast:[NSString stringWithFormat:@"播放失败：%@", weakSelf.observedItem.error.localizedDescription ?: @"格式或网络问题"]];
        }
    });
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if ([keyPath isEqualToString:@"status"]) {
        if (self.observedItem.status == AVPlayerItemStatusFailed) {
            [LHTools toast:[NSString stringWithFormat:@"播放失败：%@", self.observedItem.error.localizedDescription ?: @"无法解码"]];
        }
    }
}

- (void)closeTapped {
    [self.player pause];
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.player pause];
}

- (void)dealloc {
    @try { [self.observedItem removeObserver:self forKeyPath:@"status"]; } @catch (__unused NSException *e) {}
}

@end
