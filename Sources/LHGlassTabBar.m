#import "LHGlassTabBar.h"
#import "LHCore.h"

static const CGFloat LHBarHeight = 64.0;
static const CGFloat LHBarSide = 18.0;
/// 宽屏（iPad / 横屏）下胶囊不再拉长，收成一条居中的 520 宽
static const CGFloat LHBarMaxWidth = 520.0;
/// 内容底部在胶囊之上再留一点空，滚到底最后一行不会被压住
static const CGFloat LHBarClearance = 20.0;

#pragma mark - 单个页签

@interface LHGlassTabItem : UIControl
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, copy) NSString *iconName;
@property (nonatomic, copy) NSString *selectedIconName;
@property (nonatomic, assign) BOOL on;
- (instancetype)initWithTitle:(NSString *)title icon:(NSString *)icon selected:(NSString *)selected;
- (void)setOn:(BOOL)on animated:(BOOL)animated;
@end

@implementation LHGlassTabItem

- (instancetype)initWithTitle:(NSString *)title icon:(NSString *)icon selected:(NSString *)selected {
    if ((self = [super initWithFrame:CGRectZero])) {
        _iconName = [icon copy];
        _selectedIconName = [selected copy];

        _iconView = [[UIImageView alloc] init];
        _iconView.contentMode = UIViewContentModeScaleAspectFit;
        _iconView.userInteractionEnabled = NO;
        [self addSubview:_iconView];

        _titleLabel = [LHTheme label:title font:[LHTheme f:10.5 w:UIFontWeightMedium] color:[LHTheme textFaint]];
        _titleLabel.textAlignment = NSTextAlignmentCenter;
        _titleLabel.userInteractionEnabled = NO;
        [self addSubview:_titleLabel];

        self.accessibilityLabel = title;
        self.accessibilityTraits = UIAccessibilityTraitButton;

        [self setOn:NO animated:NO];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    // 图标 22 + 间距 3 + 文字 14 = 39，在 64 高里上下各留 12.5，视觉居中
    self.iconView.frame = CGRectMake(round((w - 22) / 2.0), 12, 22, 22);
    self.titleLabel.frame = CGRectMake(0, 37, w, 14);
}

- (void)setOn:(BOOL)on animated:(BOOL)animated {
    _on = on;
    self.accessibilityTraits = on ? (UIAccessibilityTraitButton | UIAccessibilityTraitSelected) : UIAccessibilityTraitButton;
    UIColor *tint = on ? [LHTheme accent] : [LHTheme textFaint];
    UIImage *image = [LHTheme symbol:(on ? self.selectedIconName : self.iconName) size:22 color:tint];
    UIFont *font = [LHTheme f:10.5 w:(on ? UIFontWeightBold : UIFontWeightMedium)];
    void (^apply)(void) = ^{
        self.iconView.image = image;
        self.titleLabel.textColor = tint;
        self.titleLabel.font = font;
        self.iconView.transform = CGAffineTransformIdentity;
    };
    if (!animated) {
        apply();
        return;
    }
    [UIView animateWithDuration:0.22 delay:0 usingSpringWithDamping:0.78 initialSpringVelocity:0.5 options:UIViewAnimationOptionBeginFromCurrentState animations:apply completion:nil];
    // 图标轻弹一下，点在胶囊上有回弹感
    self.iconView.transform = CGAffineTransformMakeScale(0.84, 0.84);
    [UIView animateWithDuration:0.36 delay:0.02 usingSpringWithDamping:0.55 initialSpringVelocity:0.9 options:UIViewAnimationOptionBeginFromCurrentState animations:^{
        self.iconView.transform = CGAffineTransformIdentity;
    } completion:nil];
}

@end

#pragma mark - 容器

@interface LHGlassTabBarController () <UINavigationControllerDelegate>
@property (nonatomic, strong) UIView *container;
@property (nonatomic, strong) UIVisualEffectView *blur;
@property (nonatomic, strong) UIView *bar;
@property (nonatomic, strong) UIView *indicator;
@property (nonatomic, strong) UIView *border;
@property (nonatomic, strong) NSMutableArray<LHGlassTabItem *> *items;
@property (nonatomic, strong) NSArray<NSDictionary *> *configs;
@property (nonatomic, weak) UIViewController *visibleController;
@property (nonatomic, assign) BOOL barHidden;
@property (nonatomic, assign) BOOL restored;
@property (nonatomic, assign) BOOL appeared;
@property (nonatomic, assign) BOOL animatingIndicator;
@end

@implementation LHGlassTabBarController

@synthesize viewControllers = _viewControllers;
@synthesize selectedIndex = _selectedIndex;

- (instancetype)initWithNibName:(NSString *)nibNameOrNil bundle:(NSBundle *)nibBundleOrNil {
    if ((self = [super initWithNibName:nibNameOrNil bundle:nibBundleOrNil])) {
        _viewControllers = @[];
        _items = [NSMutableArray array];
        _configs = @[];
        _selectedIndex = 0;
        _restoreIndex = 0;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];

    self.view.backgroundColor = [LHTheme bg];

    // 内容层：四个根页面都挂在这里，胶囊永远盖在最上面
    _container = [[UIView alloc] initWithFrame:self.view.bounds];
    _container.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _container.backgroundColor = UIColor.clearColor;
    [self.view addSubview:_container];

    [self buildBar];
    [self syncItems];
    [self showIndex:self.selectedIndex];
    [self refreshSelectionAnimated:NO];
}

- (void)configureItems:(NSArray<NSDictionary *> *)items {
    self.configs = items ?: @[];
    if (self.isViewLoaded) {
        [self syncItems];
        [self refreshSelectionAnimated:NO];
        [self.view setNeedsLayout];
    }
}

#pragma mark - 页面切换

- (void)setViewControllers:(NSArray<UIViewController *> *)viewControllers {
    NSArray *list = viewControllers ?: @[];

    for (UIViewController *old in _viewControllers) {
        if (old.parentViewController == self) {
            [old willMoveToParentViewController:nil];
            if (old.isViewLoaded) [old.view removeFromSuperview];
            [old removeFromParentViewController];
        }
    }
    _visibleController = nil;
    _viewControllers = [list copy];

    // 四页一次性挂成子控制器，切换只换视图，各页的滚动位置与导航栈都留着
    for (UIViewController *vc in _viewControllers) {
        if ([vc isKindOfClass:UINavigationController.class]) {
            ((UINavigationController *)vc).delegate = self;
        }
        [self addChildViewController:vc];
        [vc didMoveToParentViewController:self];
    }

    if (self.selectedIndex >= (NSInteger)_viewControllers.count) {
        _selectedIndex = MAX(0, (NSInteger)_viewControllers.count - 1);
    }
    // 之前没有子页面时也要把新的一批挂上去
    if (self.isViewLoaded) {
        [self syncItems];
        [self showIndex:self.selectedIndex];
        [self refreshSelectionAnimated:NO];
        [self.view setNeedsLayout];
    }
}

- (void)setSelectedIndex:(NSInteger)selectedIndex {
    if (selectedIndex < 0 || selectedIndex >= (NSInteger)_viewControllers.count) return;
    if (_selectedIndex == selectedIndex && _visibleController) return;
    _selectedIndex = selectedIndex;
    if (!self.isViewLoaded) return;
    [self showIndex:selectedIndex];
    [self refreshSelectionAnimated:YES];
}

- (void)showIndex:(NSInteger)index {
    if (index < 0 || index >= (NSInteger)_viewControllers.count) return;
    UIViewController *target = _viewControllers[index];
    if (target == _visibleController) return;

    UIViewController *old = _visibleController;

    // 出现/消失自己转发：容器不自动转发，避免四页一起收到 viewWillAppear
    if (self.appeared && old) [old beginAppearanceTransition:NO animated:NO];
    if (self.appeared) [target beginAppearanceTransition:YES animated:NO];

    if (old.isViewLoaded) [old.view removeFromSuperview];
    UIView *view = target.view;
    view.frame = _container.bounds;
    view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [_container addSubview:view];
    _visibleController = target;

    if (self.appeared) {
        [target endAppearanceTransition];
        if (old) [old endAppearanceTransition];
    }

    // 从详情页切走再切回来时，胶囊要跟着当前栈顶重新收起
    [self syncBarWithTopViewController];
    [self applyContentInsets];
    [self setNeedsStatusBarAppearanceUpdate];
}

- (void)itemTapped:(LHGlassTabItem *)sender {
    NSInteger idx = sender.tag;
    if (idx < 0 || idx >= (NSInteger)_viewControllers.count) return;

    if (idx == self.selectedIndex) {
        // 再点一次回到该页顶部
        UIViewController *vc = _viewControllers[idx];
        if ([vc isKindOfClass:UINavigationController.class]) {
            UINavigationController *nav = (UINavigationController *)vc;
            if (nav.viewControllers.count > 1) {
                [nav popToRootViewControllerAnimated:YES];
            } else {
                UIViewController *root = nav.viewControllers.firstObject;
                if ([root.view isKindOfClass:UIScrollView.class]) {
                    UIScrollView *scroll = (UIScrollView *)root.view;
                    [scroll setContentOffset:CGPointMake(0, -scroll.adjustedContentInset.top) animated:YES];
                }
            }
        }
        return;
    }

    self.selectedIndex = idx;
    UIImpactFeedbackGenerator *h = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    [h impactOccurred];
}

- (void)itemDown:(LHGlassTabItem *)sender {
    [UIView animateWithDuration:0.12 animations:^{ sender.transform = CGAffineTransformMakeScale(0.94, 0.94); }];
}

- (void)itemUp:(LHGlassTabItem *)sender {
    [UIView animateWithDuration:0.2 delay:0 usingSpringWithDamping:0.6 initialSpringVelocity:0.5 options:UIViewAnimationOptionBeginFromCurrentState animations:^{ sender.transform = CGAffineTransformIdentity; } completion:nil];
}

- (BOOL)shouldAutomaticallyForwardAppearanceMethods {
    return NO;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (!self.restored) {
        self.restored = YES;
        if (self.restoreIndex > 0 && self.restoreIndex < (NSInteger)_viewControllers.count) {
            _selectedIndex = self.restoreIndex;
            [self showIndex:_selectedIndex];
        }
    }
    self.appeared = YES;
    [_visibleController beginAppearanceTransition:YES animated:animated];
    [self refreshSelectionAnimated:NO];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [_visibleController endAppearanceTransition];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [_visibleController beginAppearanceTransition:NO animated:animated];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [_visibleController endAppearanceTransition];
    self.appeared = NO;
}

#pragma mark - 胶囊

- (void)buildBar {
    _bar = [UIView new];
    _bar.layer.shadowColor = UIColor.blackColor.CGColor;
    _bar.layer.shadowOpacity = [LHTheme isDark] ? 0.42 : 0.12;
    _bar.layer.shadowRadius = 24;
    _bar.layer.shadowOffset = CGSizeMake(0, 10);
    [self.view addSubview:_bar];

    _blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterial]];
    _blur.layer.cornerRadius = LHBarHeight / 2.0;
    _blur.layer.cornerCurve = kCACornerCurveContinuous;
    _blur.clipsToBounds = YES;
    _blur.backgroundColor = [[LHTheme bgSoft] colorWithAlphaComponent:[LHTheme isDark] ? 0.58 : 0.74];
    [_bar addSubview:_blur];

    // 选中底板：在页签下方滑动，玻璃胶囊里的一枚浅色药丸
    _indicator = [UIView new];
    _indicator.backgroundColor = [[LHTheme accent] colorWithAlphaComponent:[LHTheme isDark] ? 0.20 : 0.13];
    _indicator.layer.cornerRadius = 16;
    _indicator.layer.cornerCurve = kCACornerCurveContinuous;
    _indicator.layer.borderWidth = 0.6;
    _indicator.layer.borderColor = [[[LHTheme accent] colorWithAlphaComponent:0.22] CGColor];
    _indicator.layer.shadowColor = [[LHTheme accent] CGColor];
    _indicator.layer.shadowOpacity = [LHTheme isDark] ? 0.30 : 0.16;
    _indicator.layer.shadowRadius = 8;
    _indicator.layer.shadowOffset = CGSizeMake(0, 3);
    _indicator.userInteractionEnabled = NO;
    [_bar addSubview:_indicator];

    _border = [UIView new];
    _border.userInteractionEnabled = NO;
    _border.backgroundColor = UIColor.clearColor;
    _border.layer.cornerRadius = LHBarHeight / 2.0;
    _border.layer.cornerCurve = kCACornerCurveContinuous;
    _border.layer.borderWidth = 0.8;
    _border.layer.borderColor = ([LHTheme isDark] ? [UIColor colorWithWhite:1 alpha:0.12] : [UIColor colorWithWhite:1 alpha:0.92]).CGColor;
    [_bar addSubview:_border];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];

    _container.frame = self.view.bounds;

    CGFloat bottomSafe = self.view.safeAreaInsets.bottom;
    // 横屏时刘海在左右两侧，胶囊要跟着躲开
    CGFloat side = LHBarSide + MAX(self.view.safeAreaInsets.left, self.view.safeAreaInsets.right);
    CGFloat width = MIN(MAX(0, self.view.bounds.size.width - side * 2), LHBarMaxWidth);
    CGFloat x = (self.view.bounds.size.width - width) / 2.0;
    // 有 home indicator 时贴着安全区上沿 2pt，没有就离底 16pt
    CGFloat bottom = bottomSafe > 0 ? bottomSafe + 2 : 16;
    // 收起时 bar 带着位移 transform，先归零再排 frame，避免 frame/transform 互相打架
    CGAffineTransform saved = _bar.transform;
    _bar.transform = CGAffineTransformIdentity;
    _bar.frame = CGRectMake(x, self.view.bounds.size.height - bottom - LHBarHeight, width, LHBarHeight);
    _bar.transform = saved;
    _blur.frame = _bar.bounds;
    _border.frame = _bar.bounds;

    CGFloat itemW = width / MAX((CGFloat)self.items.count, 1);
    for (NSInteger i = 0; i < (NSInteger)self.items.count; i++) {
        self.items[i].frame = CGRectMake(i * itemW, 0, itemW, LHBarHeight);
    }

    if (!self.animatingIndicator) {
        [self placeIndicatorAtIndex:self.selectedIndex animated:NO];
    }

    // 旋转 / 分屏后跟着容器一起变
    if (_visibleController.isViewLoaded && _visibleController.view.superview == _container) {
        _visibleController.view.frame = _container.bounds;
    }

    [self applyContentInsets];
}

- (void)syncItems {
    for (LHGlassTabItem *item in self.items) {
        [item removeFromSuperview];
    }
    [self.items removeAllObjects];

    NSInteger count = MIN((NSInteger)self.configs.count, (NSInteger)_viewControllers.count);
    for (NSInteger i = 0; i < count; i++) {
        NSDictionary *c = self.configs[i];
        LHGlassTabItem *item = [[LHGlassTabItem alloc] initWithTitle:c[@"title"] ?: @""
                                                                icon:c[@"icon"] ?: @"circle"
                                                            selected:c[@"selected"] ?: c[@"icon"] ?: @"circle"];
        item.tag = i;
        [item addTarget:self action:@selector(itemTapped:) forControlEvents:UIControlEventTouchUpInside];
        [item addTarget:self action:@selector(itemDown:) forControlEvents:UIControlEventTouchDown];
        [item addTarget:self action:@selector(itemUp:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
        [_bar addSubview:item];
        [self.items addObject:item];
    }
}

- (CGRect)indicatorFrameForIndex:(NSInteger)idx {
    if (idx < 0 || idx >= (NSInteger)self.items.count) return CGRectZero;
    CGFloat itemW = _bar.bounds.size.width / MAX((CGFloat)self.items.count, 1);
    if (itemW <= 1) return CGRectZero;
    // iPhone 上药丸约 74 宽；iPad 页签变宽后药丸跟着长一点，但不超过 96
    CGFloat w = MIN(96.0, MAX(44.0, itemW - 10));
    CGFloat h = 46;
    CGFloat x = idx * itemW + (itemW - w) / 2.0;
    return CGRectMake(x, (LHBarHeight - h) / 2.0, w, h);
}

- (void)placeIndicatorAtIndex:(NSInteger)idx animated:(BOOL)animated {
    CGRect target = [self indicatorFrameForIndex:idx];
    if (CGRectIsEmpty(target)) {
        self.indicator.hidden = YES;
        return;
    }
    self.indicator.hidden = self.barHidden;

    if (!animated || CGRectIsEmpty(self.indicator.frame)) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        self.indicator.frame = target;
        [CATransaction commit];
        return;
    }

    self.animatingIndicator = YES;
    [UIView animateWithDuration:0.38 delay:0 usingSpringWithDamping:0.82 initialSpringVelocity:0.5 options:UIViewAnimationOptionBeginFromCurrentState animations:^{
        self.indicator.frame = target;
    } completion:^(BOOL finished) {
        self.animatingIndicator = NO;
    }];
}

- (void)refreshSelectionAnimated:(BOOL)animated {
    NSInteger sel = self.selectedIndex;
    for (LHGlassTabItem *item in self.items) {
        [item setOn:(item.tag == sel) animated:animated];
    }
    [self placeIndicatorAtIndex:sel animated:animated];
}

#pragma mark - 内容让位

/// 胶囊浮在内容上，滚到底要能看见最后一行
- (void)applyContentInsets {
    // 还没上屏时 safeAreaInsets 还是 0，等第一次布局再算，避免启动时列表跳一下
    if (!self.view.window) return;
    CGFloat safe = self.view.safeAreaInsets.bottom;
    CGFloat lift = safe > 0 ? safe + 2 : 16;          // 胶囊底边离屏幕底的距离
    CGFloat bottom = self.barHidden ? 0 : (lift + LHBarHeight + LHBarClearance - safe);
    for (UIViewController *vc in _viewControllers) {
        UIViewController *root = vc;
        if ([vc isKindOfClass:UINavigationController.class]) {
            root = ((UINavigationController *)vc).viewControllers.firstObject ?: vc;
        }
        if (fabs(root.additionalSafeAreaInsets.bottom - bottom) > 0.5) {
            root.additionalSafeAreaInsets = UIEdgeInsetsMake(root.additionalSafeAreaInsets.top, 0, bottom, 0);
        }
    }
}

#pragma mark - 详情页自动收起

- (void)navigationController:(UINavigationController *)navigationController willShowViewController:(UIViewController *)viewController animated:(BOOL)animated {
    // 只有当前显示的这页才归它管，其它页签在后台 push 不影响胶囊
    if (navigationController != _visibleController) return;
    BOOL root = (navigationController.viewControllers.firstObject == viewController);
    [self setBarHidden:!root animated:animated];
}

- (void)syncBarWithTopViewController {
    if ([_visibleController isKindOfClass:UINavigationController.class]) {
        UINavigationController *nav = (UINavigationController *)_visibleController;
        [self setBarHidden:(nav.viewControllers.count > 1) animated:NO];
    } else {
        [self setBarHidden:NO animated:NO];
    }
}

- (void)setBarHidden:(BOOL)hidden animated:(BOOL)animated {
    if (_barHidden == hidden) return;
    _barHidden = hidden;
    [self applyContentInsets];
    [self.view setNeedsLayout];
    self.indicator.hidden = hidden;
    if (!animated) {
        self.bar.alpha = hidden ? 0 : 1;
        self.bar.transform = hidden ? CGAffineTransformMakeTranslation(0, 100) : CGAffineTransformIdentity;
        [self.view layoutIfNeeded];
        return;
    }
    [UIView animateWithDuration:0.26 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        self.bar.alpha = hidden ? 0 : 1;
        self.bar.transform = hidden ? CGAffineTransformMakeTranslation(0, 100) : CGAffineTransformIdentity;
        [self.view layoutIfNeeded];
    } completion:nil];
}

#pragma mark - 状态栏

- (UIStatusBarStyle)preferredStatusBarStyle {
    return [LHTheme isDark] ? UIStatusBarStyleLightContent : UIStatusBarStyleDarkContent;
}

@end
