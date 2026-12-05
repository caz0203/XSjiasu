#import <UIKit/UIKit.h>
#import "LHUI.h"
#import "LHPanCenter.h"
#import "LHUIDiscover.h"
#import "LHSearchKit.h"
#import "LHLog.h"

@interface LHAppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation LHAppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    // 日志最先起：后面任何一步崩了都能留下记录
    [LHLog setup];
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.backgroundColor = [LHTheme bg];
    [LHTheme bindWindow:self.window];
    self.window.rootViewController = [LHRootTabBarController new];
    [self.window makeKeyAndVisible];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(appearanceChanged:)
                                                 name:LHAppearanceDidChangeNotification
                                               object:nil];

    // 内置了 GitHub 账号时，启动后静默读一次账号名；失败不影响匿名搜索
    if ([LHStore shared].githubToken.length && [LHStore shared].githubLogin.length == 0) {
        [LHSearchKit fetchGithubUserWithToken:nil completion:^(NSString *login, NSString *name, NSString *avatar, NSString *error) {}];
    }
    return YES;
}

/// 切换深浅色：图标是按主题着色的位图，重建根界面并交叉淡入
- (void)appearanceChanged:(NSNotification *)note {
    UIWindow *win = self.window;
    if (!win) return;

    NSInteger index = 0;
    if ([win.rootViewController isKindOfClass:LHGlassTabBarController.class]) {
        index = ((LHGlassTabBarController *)win.rootViewController).selectedIndex;
    }

    win.overrideUserInterfaceStyle = [LHTheme interfaceStyle];

    LHRootTabBarController *root = [LHRootTabBarController new];
    root.restoreIndex = index;
    [UIView transitionWithView:win
                      duration:0.30
                       options:UIViewAnimationOptionTransitionCrossDissolve
                    animations:^{ win.rootViewController = root; }
                    completion:nil];
}

- (void)applicationDidEnterBackground:(UIApplication *)application {
    [LHLog flush];
}

- (void)applicationWillTerminate:(UIApplication *)application {
    [LHLog markCleanExit];
}

- (BOOL)application:(UIApplication *)app openURL:(NSURL *)url options:(NSDictionary<UIApplicationOpenURLOptionsKey, id> *)options {
    NSString *s = url.absoluteString ?: @"";
    if ([url.scheme.lowercaseString isEqualToString:@"shilian"] || [url.scheme.lowercaseString isEqualToString:@"filedl"]) {
        NSString *target = [LHTools queryValue:@"url" inURL:s];
        if (target.length) {
            [[NSNotificationCenter defaultCenter] postNotificationName:LHOpenLinkNotification object:target];
        }
        return YES;
    }
    if ([s hasPrefix:@"magnet:"] || [s hasPrefix:@"http"]) {
        [[NSNotificationCenter defaultCenter] postNotificationName:LHOpenLinkNotification object:s];
        return YES;
    }
    if (url.isFileURL) {
        NSString *name = url.lastPathComponent ?: @"file.torrent";
        NSString *dest = [[LHStore downloadsPath] stringByAppendingPathComponent:name];
        [[NSFileManager defaultManager] copyItemAtPath:url.path toPath:dest error:NULL];
        [[NSNotificationCenter defaultCenter] postNotificationName:LHOpenLinkNotification object:dest];
        return YES;
    }
    return NO;
}

@end

@interface LHRootTabBarController ()
@property (nonatomic, assign) BOOL readyForTraitRebuild;
@end

@implementation LHRootTabBarController

- (void)viewDidLoad {
    [super viewDidLoad];

    LHHomeViewController *home = [LHHomeViewController new];
    LHSearchViewController *search = [LHSearchViewController new];
    LHPanCenterViewController *pan = [LHPanCenterViewController new];
    LHTransferViewController *transfer = [LHTransferViewController new];
    LHSettingsViewController *settings = [LHSettingsViewController new];

    self.viewControllers = @[
        [LHUIStyle wrap:home title:@""],
        [LHUIStyle wrap:search title:@"资源"],
        [LHUIStyle wrap:pan title:@"网盘"],
        [LHUIStyle wrap:transfer title:@"传输"],
        [LHUIStyle wrap:settings title:@"我的"]
    ];
    [self configureItems:@[
        @{@"title": @"解析", @"icon": @"link", @"selected": @"link"},
        @{@"title": @"资源", @"icon": @"magnifyingglass", @"selected": @"magnifyingglass"},
        @{@"title": @"网盘", @"icon": @"cloud", @"selected": @"cloud.fill"},
        @{@"title": @"传输", @"icon": @"arrow.down", @"selected": @"arrow.down.circle.fill"},
        @{@"title": @"我的", @"icon": @"person", @"selected": @"person.fill"}
    ]];
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return [LHTheme isDark] ? UIStatusBarStyleLightContent : UIStatusBarStyleDarkContent;
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    self.readyForTraitRebuild = YES;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (previousTraitCollection.userInterfaceStyle != self.traitCollection.userInterfaceStyle) {
        [self setNeedsStatusBarAppearanceUpdate];
        // 跟随系统时，系统切换深浅色也需要重建，位图图标才会重新着色。
        // 首次挂载时的 trait 变化不触发，避免重建循环。
        if (self.readyForTraitRebuild && [LHTheme appearance] == LHAppearanceSystem) {
            [[NSNotificationCenter defaultCenter] postNotificationName:LHAppearanceDidChangeNotification object:nil];
        }
    }
}

@end
