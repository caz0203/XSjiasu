//
//  LHUIDiscover.m
//  文件下载助手 — 搜索板块
//

#import "LHUIDiscover.h"
#import "LHTrending.h"
#import <objc/runtime.h>
#import "LHUI.h"
#import "LHPanKit.h"
#import "LHPanCenter.h"
#import "LHGithubUI.h"
#import "LHReadme.h"

#pragma mark - 小工具

static UIColor *LHDiscoverBrand(NSString *pid) {
    if ([pid isEqualToString:@"quark"]) return [LHTheme hex:0x3A9BF0];
    if ([pid isEqualToString:@"aliyun"]) return [LHTheme hex:0x6E7BF0];
    if ([pid isEqualToString:@"baidu"]) return [LHTheme hex:0x4E8BF0];
    if ([pid isEqualToString:@"xunlei"]) return [LHTheme hex:0x2E7CF6];
    if ([pid isEqualToString:@"uc"]) return [LHTheme hex:0xF2833C];
    if ([pid isEqualToString:@"pan123"]) return [LHTheme hex:0xE0A32E];
    if ([pid isEqualToString:@"tianyi"]) return [LHTheme hex:0x2E86DE];
    if ([pid isEqualToString:@"caiyun"]) return [LHTheme hex:0x18A058];
    if ([pid isEqualToString:@"pan115"]) return [LHTheme hex:0x2F8DE4];
    if ([pid isEqualToString:@"weiyun"]) return [LHTheme hex:0x2BA6F5];
    if ([pid isEqualToString:@"lanzou"]) return [LHTheme hex:0x3B82F6];
    if ([pid isEqualToString:@"pikpak"]) return [LHTheme hex:0x1F8EFA];
    return [LHTheme hex:0x8A8F98];
}

static UIView *LHDiscoverCard(void) {
    UIView *v = [UIView new];
    v.backgroundColor = [LHTheme glassSurface];
    v.layer.cornerRadius = 16;
    v.layer.cornerCurve = kCACornerCurveContinuous;
    v.layer.borderWidth = 0.5;
    v.layer.borderColor = [[LHTheme line] CGColor];
    return v;
}

static UILabel *LHDiscoverLabel(NSString *text, CGFloat size, UIFontWeight weight, UIColor *color) {
    UILabel *l = [LHTheme label:text font:[LHTheme f:size w:weight] color:color];
    l.numberOfLines = 0;
    return l;
}

/// 仓库头像：内存缓存 + 后台下载，失败就留一个占位图标
static NSCache *LHDiscoverAvatarCache(void) {
    static NSCache *cache = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSCache new]; cache.countLimit = 160; });
    return cache;
}

static void LHDiscoverLoadAvatar(NSString *url, UIImageView *iv) {
    UIImage *placeholder = [LHTheme symbol:@"person.crop.circle.fill" size:24 color:[LHTheme textFaint]];
    if (url.length == 0) { iv.image = placeholder; return; }
    UIImage *hit = [LHDiscoverAvatarCache() objectForKey:url];
    if (hit) { iv.image = hit; return; }
    iv.image = placeholder;
    NSURL *u = [NSURL URLWithString:url];
    if (!u) return;
    [[NSURLSession.sharedSession dataTaskWithURL:u completionHandler:^(NSData *data, NSURLResponse *resp, NSError *error) {
        if (!data.length) return;
        UIImage *img = [UIImage imageWithData:data];
        if (!img) return;
        [LHDiscoverAvatarCache() setObject:img forKey:url];
        dispatch_async(dispatch_get_main_queue(), ^{ iv.image = img; });
    }] resume];
}

#pragma mark - 网盘结果卡片

@interface LHPanResultCell : UITableViewCell

@property (nonatomic, strong) UIView *card;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *badge;
@property (nonatomic, strong) UILabel *detailLabel;
@property (nonatomic, strong) UILabel *pwdLabel;
@property (nonatomic, strong) UIImageView *chevron;

- (void)applyItem:(LHSearchLink *)item;

@end

@implementation LHPanResultCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
        self.backgroundColor = UIColor.clearColor;
        self.contentView.backgroundColor = UIColor.clearColor;
        self.selectionStyle = UITableViewCellSelectionStyleNone;

        _card = LHDiscoverCard();
        [self.contentView addSubview:_card];

        _titleLabel = LHDiscoverLabel(@"", 14.5, UIFontWeightSemibold, [LHTheme text]);
        _titleLabel.numberOfLines = 2;
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [_card addSubview:_titleLabel];

        _badge = LHDiscoverLabel(@"", 10, UIFontWeightSemibold, [LHTheme textDim]);
        _badge.textAlignment = NSTextAlignmentCenter;
        _badge.layer.cornerRadius = 5;
        _badge.layer.cornerCurve = kCACornerCurveContinuous;
        _badge.clipsToBounds = YES;
        [_card addSubview:_badge];

        _detailLabel = LHDiscoverLabel(@"", 10.5, UIFontWeightRegular, [LHTheme textFaint]);
        _detailLabel.numberOfLines = 1;
        _detailLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [_card addSubview:_detailLabel];

        _pwdLabel = LHDiscoverLabel(@"", 10.5, UIFontWeightMedium, [LHTheme warn]);
        _pwdLabel.textAlignment = NSTextAlignmentRight;
        [_card addSubview:_pwdLabel];

        _chevron = [[UIImageView alloc] initWithImage:[LHTheme symbol:@"chevron.right" size:10 color:[LHTheme textFaint]]];
        [_card addSubview:_chevron];
    }
    return self;
}

- (void)applyItem:(LHSearchLink *)item {
    self.titleLabel.text = item.title.length ? item.title : @"未命名资源";
    self.badge.text = item.platformName.length ? item.platformName : @"网盘";
    UIColor *brand = LHDiscoverBrand(item.platform);
    self.badge.textColor = brand;
    self.badge.backgroundColor = [brand colorWithAlphaComponent:[LHTheme isDark] ? 0.22 : 0.13];
    self.detailLabel.text = item.detail.length ? item.detail : item.source;
    self.pwdLabel.text = item.password.length ? [NSString stringWithFormat:@"提取码 %@", item.password] : @"";
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width, h = self.contentView.bounds.size.height;
    self.card.frame = CGRectMake(14, 5, w - 28, h - 10);
    CGFloat cw = self.card.bounds.size.width;

    self.chevron.frame = CGRectMake(cw - 18, (self.card.bounds.size.height - 12) / 2, 7, 12);
    self.titleLabel.frame = CGRectMake(14, 11, cw - 14 - 26, 40);

    CGSize bs = [self.badge sizeThatFits:CGSizeMake(90, 18)];
    CGFloat bw = MAX(34, MIN(90, bs.width + 12));
    self.badge.frame = CGRectMake(14, self.card.bounds.size.height - 30, bw, 18);
    CGFloat dx = 14 + bw + 8;
    CGFloat dw = cw - dx - 14 - (self.pwdLabel.text.length ? 76 : 0);
    self.detailLabel.frame = CGRectMake(dx, self.card.bounds.size.height - 30, MAX(0, dw), 18);
    self.pwdLabel.frame = CGRectMake(cw - 14 - 76, self.card.bounds.size.height - 30, 76, 18);
}

@end

#pragma mark - GitHub 仓库卡片

@interface LHRepoCell : UITableViewCell

@property (nonatomic, strong) UIView *card;
@property (nonatomic, strong) UIImageView *avatar;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *descLabel;
@property (nonatomic, strong) UILabel *metaLabel;
@property (nonatomic, strong) UIImageView *chevron;

- (void)applyRepo:(LHGithubRepo *)repo;

@end

@implementation LHRepoCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
        self.backgroundColor = UIColor.clearColor;
        self.contentView.backgroundColor = UIColor.clearColor;
        self.selectionStyle = UITableViewCellSelectionStyleNone;

        _card = LHDiscoverCard();
        [self.contentView addSubview:_card];

        _avatar = [[UIImageView alloc] init];
        _avatar.contentMode = UIViewContentModeScaleAspectFill;
        _avatar.layer.cornerRadius = 17;
        _avatar.clipsToBounds = YES;
        _avatar.backgroundColor = [LHTheme fill];
        [_card addSubview:_avatar];

        _nameLabel = LHDiscoverLabel(@"", 14, UIFontWeightSemibold, [LHTheme text]);
        _nameLabel.numberOfLines = 1;
        _nameLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
        [_card addSubview:_nameLabel];

        _descLabel = LHDiscoverLabel(@"", 11.5, UIFontWeightRegular, [LHTheme textDim]);
        _descLabel.numberOfLines = 2;
        [_card addSubview:_descLabel];

        _metaLabel = LHDiscoverLabel(@"", 10.5, UIFontWeightRegular, [LHTheme textFaint]);
        _metaLabel.numberOfLines = 1;
        [_card addSubview:_metaLabel];

        _chevron = [[UIImageView alloc] initWithImage:[LHTheme symbol:@"chevron.right" size:10 color:[LHTheme textFaint]]];
        [_card addSubview:_chevron];
    }
    return self;
}

- (void)applyRepo:(LHGithubRepo *)repo {
    NSString *owner = repo.owner.length ? repo.owner : @"";
    NSString *name = repo.name.length ? repo.name : repo.fullName;
    NSMutableAttributedString *as = [[NSMutableAttributedString alloc] initWithString:
        [NSString stringWithFormat:@"%@ / ", owner]
        attributes:@{NSForegroundColorAttributeName: [LHTheme textFaint],
                     NSFontAttributeName: [LHTheme f:12.5 w:UIFontWeightRegular]}];
    [as appendAttributedString:[[NSAttributedString alloc] initWithString:name
        attributes:@{NSForegroundColorAttributeName: [LHTheme text],
                     NSFontAttributeName: [LHTheme f:14.5 w:UIFontWeightSemibold]}]];
    self.nameLabel.attributedText = as;
    self.descLabel.text = repo.summary.length ? repo.summary : @"（没有简介）";

    NSMutableArray *bits = [NSMutableArray array];
    [bits addObject:[NSString stringWithFormat:@"★ %@", [self shortCount:repo.stars]]];
    [bits addObject:[NSString stringWithFormat:@"⑂ %@", [self shortCount:repo.forks]]];
    if (repo.language.length) [bits addObject:repo.language];
    if (repo.updatedText.length) [bits addObject:[@"更新 " stringByAppendingString:repo.updatedText]];
    if (repo.archived) [bits addObject:@"已归档"];
    self.metaLabel.text = [bits componentsJoinedByString:@"  ·  "];
    LHDiscoverLoadAvatar(repo.avatar, self.avatar);
    [self setNeedsLayout];
}

- (NSString *)shortCount:(NSInteger)n {
    if (n >= 1000000) return [NSString stringWithFormat:@"%.1fm", n / 1000000.0];
    if (n >= 1000) return [NSString stringWithFormat:@"%.1fk", n / 1000.0];
    return [NSString stringWithFormat:@"%ld", (long)n];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width, h = self.contentView.bounds.size.height;
    self.card.frame = CGRectMake(14, 5, w - 28, h - 10);
    CGFloat cw = self.card.bounds.size.width, ch = self.card.bounds.size.height;
    self.chevron.frame = CGRectMake(cw - 18, (ch - 12) / 2, 7, 12);
    self.avatar.frame = CGRectMake(13, 13, 34, 34);
    CGFloat x = 59;
    CGFloat tw = MAX(0, cw - x - 28);
    self.nameLabel.frame = CGRectMake(x, 11, tw, 20);
    self.descLabel.frame = CGRectMake(x, 33, tw, 30);
    self.metaLabel.frame = CGRectMake(x, ch - 25, tw, 15);
}

@end

#pragma mark - 搜索页

@interface LHSearchViewController () <UITextFieldDelegate, UITableViewDelegate, UITableViewDataSource>

@property (nonatomic, strong) UITextField *field;
@property (nonatomic, strong) UIButton *searchButton;
@property (nonatomic, strong) UIView *segmentBox;
@property (nonatomic, strong) UIButton *panSegment;
@property (nonatomic, strong) UIButton *gitSegment;
@property (nonatomic, strong) UIScrollView *chips;
@property (nonatomic, strong) UITableView *table;
@property (nonatomic, strong) UIView *emptyView;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIView *head;
@property (nonatomic, strong) UIView *banner;
@property (nonatomic, strong) LHTrendingView *trending;

@property (nonatomic, strong) NSArray<LHSearchLink *> *panAll;
@property (nonatomic, strong) NSArray<LHSearchLink *> *panItems;
@property (nonatomic, strong) NSArray<LHGithubRepo *> *repos;
@property (nonatomic, copy) NSString *platform;
@property (nonatomic, copy) NSString *sort;
@property (nonatomic, assign) BOOL githubMode;
@property (nonatomic, assign) BOOL loading;
@property (nonatomic, assign) BOOL searched;

@end

@implementation LHSearchViewController

- (instancetype)init {
    return [self initWithGithubMode:NO];
}

- (instancetype)initWithGithubMode:(BOOL)githubMode {
    if ((self = [super init])) {
        _platform = @"all";
        _sort = @"best";
        _githubMode = githubMode;
        _panItems = @[];
        _repos = @[];
    }
    return self;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    // 作为页签根页面时用沉浸式布局；从账号页推进来时保留导航栏和返回按钮
    BOOL root = self.navigationController.viewControllers.firstObject == self;
    [self.navigationController setNavigationBarHidden:root animated:animated];
    self.head.hidden = !root;
    [self.view setNeedsLayout];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (self.navigationController.viewControllers.firstObject == self) {
        [self.navigationController setNavigationBarHidden:NO animated:animated];
    }
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [LHTheme bg];
    self.title = @"搜索";

    // 搜索框
    UIView *box = [UIView new];
    box.backgroundColor = [LHTheme fill];
    box.layer.cornerRadius = 23;
    box.layer.cornerCurve = kCACornerCurveContinuous;
    box.layer.borderWidth = 0.5;
    box.layer.borderColor = [[LHTheme line] CGColor];
    [self.view addSubview:box];

    UIImageView *icon = [[UIImageView alloc] initWithImage:[LHTheme symbol:@"magnifyingglass" size:15 color:[LHTheme textFaint]]];
    icon.frame = CGRectMake(14, 14, 17, 17);
    [box addSubview:icon];

    self.field = [[UITextField alloc] initWithFrame:CGRectMake(35, 6, 0, 32)];
    self.field.placeholder = @"搜网盘资源，或 GitHub 开源项目";
    self.field.font = [LHTheme f:14 w:UIFontWeightRegular];
    self.field.textColor = [LHTheme text];
    self.field.attributedPlaceholder = [[NSAttributedString alloc] initWithString:self.field.placeholder
        attributes:@{NSForegroundColorAttributeName: [LHTheme textFaint],
                     NSFontAttributeName: [LHTheme f:14 w:UIFontWeightRegular]}];
    self.field.returnKeyType = UIReturnKeySearch;
    self.field.enablesReturnKeyAutomatically = NO;
    self.field.clearButtonMode = UITextFieldViewModeWhileEditing;
    self.field.delegate = self;
    [box addSubview:self.field];

    self.searchButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.searchButton setTitle:@"搜索" forState:UIControlStateNormal];
    self.searchButton.titleLabel.font = [LHTheme f:13 w:UIFontWeightSemibold];
    [self.searchButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    self.searchButton.backgroundColor = [LHTheme accent];
    self.searchButton.layer.cornerRadius = 18;
    self.searchButton.layer.cornerCurve = kCACornerCurveContinuous;
    [self.searchButton addTarget:self action:@selector(runSearch) forControlEvents:UIControlEventTouchUpInside];
    [box addSubview:self.searchButton];

    // 分段
    self.segmentBox = [UIView new];
    self.segmentBox.backgroundColor = [LHTheme fill];
    self.segmentBox.layer.cornerRadius = 10;
    self.segmentBox.layer.cornerCurve = kCACornerCurveContinuous;
    [self.view addSubview:self.segmentBox];

    self.panSegment = [self segmentButton:@"网盘资源" tag:0];
    self.gitSegment = [self segmentButton:@"GitHub 项目" tag:1];
    [self.segmentBox addSubview:self.panSegment];
    [self.segmentBox addSubview:self.gitSegment];

    // 提示条：索引是第三方的，先把话说清楚（参考项目的同位置提示）
    self.banner = [UIView new];
    self.banner.backgroundColor = [LHTheme fill];
    self.banner.layer.cornerRadius = 12;
    self.banner.layer.cornerCurve = kCACornerCurveContinuous;
    [self.view addSubview:self.banner];

    UIImageView *bIcon = [[UIImageView alloc] initWithImage:[LHTheme symbol:@"info.circle" size:14 color:[LHTheme accent]]];
    bIcon.tag = 200;
    [self.banner addSubview:bIcon];

    UILabel *bText = LHDiscoverLabel(@"聚合公开索引，需自行辨别资源安全", 11.5, UIFontWeightRegular, [LHTheme textDim]);
    bText.numberOfLines = 1;
    bText.tag = 201;
    [self.banner addSubview:bText];

    UIImageView *bChev = [[UIImageView alloc] initWithImage:[LHTheme symbol:@"chevron.right" size:9 color:[LHTheme textFaint]]];
    bChev.tag = 202;
    [self.banner addSubview:bChev];

    [self.banner addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(bannerTapped)]];

    // 筛选 / 排序 chips
    self.chips = [UIScrollView new];
    self.chips.showsHorizontalScrollIndicator = NO;
    self.chips.alwaysBounceHorizontal = YES;
    [self.view addSubview:self.chips];

    // 结果表
    self.table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.table.backgroundColor = UIColor.clearColor;
    self.table.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.table.delegate = self;
    self.table.dataSource = self;
    self.table.rowHeight = 96;
    self.table.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.table.contentInset = UIEdgeInsetsMake(4, 0, 28, 0);
    self.table.scrollIndicatorInsets = self.table.contentInset;
    [self.view addSubview:self.table];

    // 加载
    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.spinner.color = [LHTheme accent];
    self.spinner.hidesWhenStopped = YES;
    [self.view addSubview:self.spinner];

    self.statusLabel = LHDiscoverLabel(@"", 11, UIFontWeightRegular, [LHTheme textFaint]);
    self.statusLabel.textAlignment = NSTextAlignmentCenter;
    [self.view addSubview:self.statusLabel];

    // 空态
    [self buildEmptyView];

    // 没搜索时展示的热门发现
    self.trending = [[LHTrendingView alloc] initWithFrame:CGRectZero];
    self.trending.githubMode = self.githubMode;
    self.trending.days = 7;
    __weak typeof(self) weakSelf = self;
    self.trending.onSelect = ^(LHTrendingItem *item) {
        __strong typeof(weakSelf) self = weakSelf;
        [self handleTrending:item];
    };
    self.trending.hidden = YES;
    [self.view addSubview:self.trending];

    UIView *head = [LHUIStyle pageHeader:@"资源搜索" subtitle:@"网盘公开分享 · GitHub 开源项目" accessory:nil];
    head.translatesAutoresizingMaskIntoConstraints = YES;
    [self.view addSubview:head];
    self.head = head;

    [self updateSegmentAppearance];
    [self rebuildChips];
    [self refreshEmptyState];
}

- (UIButton *)segmentButton:(NSString *)title tag:(NSInteger)tag {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    [b setTitle:title forState:UIControlStateNormal];
    b.titleLabel.font = [LHTheme f:12.5 w:UIFontWeightSemibold];
    b.tag = tag;
    [b addTarget:self action:@selector(segmentTapped:) forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)buildEmptyView {
    self.emptyView = [UIView new];
    [self.view addSubview:self.emptyView];

    UIImageView *icon = [[UIImageView alloc] initWithImage:[LHTheme symbol:@"sparkle.magnifyingglass" size:34 color:[[LHTheme accent] colorWithAlphaComponent:0.75]]];
    icon.tag = 100;
    icon.contentMode = UIViewContentModeScaleAspectFit;
    [self.emptyView addSubview:icon];

    UILabel *title = LHDiscoverLabel(@"", 15, UIFontWeightSemibold, [LHTheme text]);
    title.textAlignment = NSTextAlignmentCenter;
    title.tag = 101;
    [self.emptyView addSubview:title];

    UILabel *sub = LHDiscoverLabel(@"", 11.5, UIFontWeightRegular, [LHTheme textFaint]);
    sub.textAlignment = NSTextAlignmentCenter;
    sub.tag = 102;
    [self.emptyView addSubview:sub];

    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 8;
    stack.tag = 103;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.emptyView addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:self.emptyView.leadingAnchor constant:24],
        [stack.trailingAnchor constraintEqualToAnchor:self.emptyView.trailingAnchor constant:-24],
        [stack.topAnchor constraintEqualToAnchor:sub.bottomAnchor constant:16]
    ]];
}

- (void)bannerTapped {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"关于这些资源"
        message:@"列表来自公开的第三方索引站，App 只做聚合展示，不存储也不分发文件。\n\n下载前请自行确认资源来源与授权；分享链接可能随时失效。"
        preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)updateSegmentAppearance {
    UIColor *on = [LHTheme accent];
    UIColor *off = [LHTheme textDim];
    self.panSegment.backgroundColor = self.githubMode ? UIColor.clearColor : [[LHTheme accent] colorWithAlphaComponent:0.14];
    self.gitSegment.backgroundColor = self.githubMode ? [[LHTheme accent] colorWithAlphaComponent:0.14] : UIColor.clearColor;
    [self.panSegment setTitleColor:self.githubMode ? off : on forState:UIControlStateNormal];
    [self.gitSegment setTitleColor:self.githubMode ? on : off forState:UIControlStateNormal];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat w = self.view.bounds.size.width;
    CGFloat top = self.view.safeAreaInsets.top + 8;
    CGFloat pad = 16;
    // 宽屏时收成居中的阅读列，搜索框、分段、结果和空态共用同一条边
    CGFloat colW = [LHUIStyle columnWidth:w inset:pad];
    CGFloat colX = (w - colW) / 2.0;

    if (self.head && !self.head.hidden) {
        self.head.frame = CGRectMake(colX, top, colW, 50);
        top = CGRectGetMaxY(self.head.frame) + 10;
    }

    UIView *box = self.field.superview;
    box.frame = CGRectMake(colX, top, colW, 46);
    self.field.frame = CGRectMake(38, 7, box.bounds.size.width - 38 - 76, 32);
    self.searchButton.frame = CGRectMake(box.bounds.size.width - 70, 5, 62, 36);

    self.banner.frame = CGRectMake(colX, CGRectGetMaxY(box.frame) + 10, colW, 36);
    UIImageView *bIcon = (UIImageView *)[self.banner viewWithTag:200];
    UILabel *bText = (UILabel *)[self.banner viewWithTag:201];
    UIImageView *bChev = (UIImageView *)[self.banner viewWithTag:202];
    bIcon.frame = CGRectMake(12, 11, 14, 14);
    bText.frame = CGRectMake(33, 0, colW - 33 - 26, 36);
    bChev.frame = CGRectMake(colW - 17, 13.5, 6, 10);

    self.segmentBox.frame = CGRectMake(colX, CGRectGetMaxY(self.banner.frame) + 10, colW, 34);
    CGFloat sw = (self.segmentBox.bounds.size.width - 8) / 2;
    self.panSegment.frame = CGRectMake(4, 4, sw, 26);
    self.gitSegment.frame = CGRectMake(4 + sw, 4, sw, 26);

    CGFloat chipsY = CGRectGetMaxY(self.segmentBox.frame) + 8;
    self.chips.frame = CGRectMake(colX - pad, chipsY, colW + pad * 2, 32);
    [self layoutChips];

    CGFloat tableY = chipsY + 32 + 4;
    CGRect tableF = [LHUIStyle tableFrameIn:CGRectMake(0, tableY, w, self.view.bounds.size.height - tableY) cellInset:pad];
    self.table.frame = tableF;
    UIEdgeInsets inset = UIEdgeInsetsMake(4, 0, self.view.safeAreaInsets.bottom + 12, 0);
    if (!UIEdgeInsetsEqualToEdgeInsets(self.table.contentInset, inset)) {
        self.table.contentInset = inset;
        self.table.scrollIndicatorInsets = inset;
    }

    CGFloat emptyY = tableY + 24;
    self.emptyView.frame = CGRectMake(tableF.origin.x, emptyY, tableF.size.width,
                                      MAX(0, self.view.bounds.size.height - emptyY - 40));
    self.trending.frame = self.emptyView.frame;
    UIEdgeInsets trendInset = UIEdgeInsetsMake(0, 0, self.view.safeAreaInsets.bottom + 92, 0);
    if (!UIEdgeInsetsEqualToEdgeInsets(self.trending.contentInset, trendInset)) {
        self.trending.contentInset = trendInset;
        self.trending.scrollIndicatorInsets = trendInset;
    }
    CGFloat ew = tableF.size.width;
    UIImageView *icon = (UIImageView *)[self.emptyView viewWithTag:100];
    UILabel *title = (UILabel *)[self.emptyView viewWithTag:101];
    UILabel *sub = (UILabel *)[self.emptyView viewWithTag:102];
    icon.frame = CGRectMake((ew - 40) / 2, 14, 40, 40);
    title.frame = CGRectMake(24, 66, ew - 48, 20);
    sub.frame = CGRectMake(24, 92, ew - 48, 34);

    self.spinner.center = CGPointMake(w / 2, tableY + 70);
    self.statusLabel.frame = CGRectMake(tableF.origin.x + 24, tableY + 16, ew - 48, 18);
}

- (void)layoutChips {
    CGFloat x = 16;
    for (UIView *v in self.chips.subviews) {
        if (![v isKindOfClass:UIButton.class]) continue;
        UIButton *b = (UIButton *)v;
        CGSize s = [b.titleLabel sizeThatFits:CGSizeMake(160, 26)];
        CGFloat bw = MAX(44, s.width + 20);
        b.frame = CGRectMake(x, 2, bw, 26);
        x += bw + 8;
    }
    self.chips.contentSize = CGSizeMake(x + 8, 32);
}

#pragma mark 交互

- (void)segmentTapped:(UIButton *)sender {
    BOOL git = sender.tag == 1;
    if (git == self.githubMode) return;
    self.githubMode = git;
    [self updateSegmentAppearance];
    [self rebuildChips];
    self.trending.githubMode = git;
    if (!self.searched) [self.trending reload];
    [self refreshEmptyState];
    [self.table reloadData];
    if (self.field.text.length) [self runSearch];
}

- (void)handleTrending:(LHTrendingItem *)item {
    if (!item) return;
    if (item.kind == LHTrendingKindKeyword) {
        self.field.text = item.title;
        [self runSearch];
        return;
    }
    if (item.kind == LHTrendingKindGithub) {
        if (![item.payload isKindOfClass:LHGithubRepo.class]) return;
        LHGithubRepoController *vc = [[LHGithubRepoController alloc] initWithRepo:item.payload];
        vc.hidesBottomBarWhenPushed = YES;
        [self.navigationController pushViewController:vc animated:YES];
        return;
    }
    if ([item.payload isKindOfClass:LHSearchLink.class]) {
        [self openPanItem:item.payload];
    }
}

- (void)runSearch {
    [self.field resignFirstResponder];
    NSString *kw = [self.field.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (kw.length == 0) {
        [LHTools toast:self.githubMode ? @"输入项目关键词" : @"输入资源关键词"];
        return;
    }
    [self addHistory:kw];
    self.searched = YES;
    self.loading = YES;
    self.statusLabel.text = self.githubMode ? @"正在搜 GitHub…" : @"正在聚合搜索…";
    self.statusLabel.hidden = NO;
    [self.spinner startAnimating];
    self.emptyView.hidden = YES;
    self.table.hidden = NO;

    __weak typeof(self) weakSelf = self;
    if (self.githubMode) {
        [LHSearchKit searchGithub:kw sort:self.sort completion:^(NSArray<LHGithubRepo *> *repos, NSString *error) {
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            self.loading = NO;
            [self.spinner stopAnimating];
            if (error.length) {
                self.repos = @[];
                self.statusLabel.text = error;
                [self.table reloadData];
                return;
            }
            self.repos = repos ?: @[];
            self.statusLabel.text = self.repos.count ? [NSString stringWithFormat:@"%lu 个仓库", (unsigned long)self.repos.count] : @"没有找到相关项目";
            self.statusLabel.hidden = self.repos.count > 0;
            [self.table reloadData];
            [self refreshEmptyState];
        }];
    } else {
        [LHSearchKit searchPan:kw completion:^(NSArray<LHSearchLink *> *items, NSString *error) {
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            self.loading = NO;
            [self.spinner stopAnimating];
            self.panAll = items ?: @[];
            if (error.length && self.panAll.count == 0) {
                self.statusLabel.text = error;
                self.panItems = @[];
                [self.table reloadData];
                return;
            }
            [self applyPlatformFilter];
            self.statusLabel.text = [NSString stringWithFormat:@"%lu 条结果 · 来自公开索引", (unsigned long)self.panItems.count];
            self.statusLabel.hidden = self.panItems.count > 0;
            [self.table reloadData];
            [self refreshEmptyState];
        }];
    }
}

- (void)applyPlatformFilter {
    if ([self.platform isEqualToString:@"all"]) {
        self.panItems = self.panAll ?: @[];
        return;
    }
    NSMutableArray *out = [NSMutableArray array];
    for (LHSearchLink *it in self.panAll ?: @[]) {
        if ([it.platform isEqualToString:self.platform]) [out addObject:it];
    }
    self.panItems = out;
}

- (void)rebuildChips {
    [self.chips.subviews makeObjectsPerformSelector:@selector(removeFromSuperview)];
    if (self.githubMode) {
        NSArray *sorts = @[@[@"best", @"最佳匹配"], @[@"stars", @"Star 最多"], @[@"updated", @"最近更新"]];
        for (NSArray *s in sorts) {
            [self.chips addSubview:[self chipButton:s[1] selected:[self.sort isEqualToString:s[0]] tag:[sorts indexOfObject:s] action:@selector(sortTapped:)]];
        }
    } else {
        for (NSArray *f in [LHSearchKit platformFilters]) {
            [self.chips addSubview:[self chipButton:f[1] selected:[self.platform isEqualToString:f[0]] tag:[[LHSearchKit platformFilters] indexOfObject:f] action:@selector(filterTapped:)]];
        }
    }
    [self layoutChips];
}

- (UIButton *)chipButton:(NSString *)title selected:(BOOL)selected tag:(NSInteger)tag action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    [b setTitle:title forState:UIControlStateNormal];
    b.titleLabel.font = [LHTheme f:11.5 w:selected ? UIFontWeightSemibold : UIFontWeightRegular];
    [b setTitleColor:selected ? [LHTheme accent] : [LHTheme textDim] forState:UIControlStateNormal];
    b.backgroundColor = selected ? [[LHTheme accent] colorWithAlphaComponent:0.13] : [LHTheme glassSurface];
    b.layer.cornerRadius = 13;
    b.layer.cornerCurve = kCACornerCurveContinuous;
    b.layer.borderWidth = selected ? 0 : 0.5;
    b.layer.borderColor = [[LHTheme line] CGColor];
    b.tag = tag;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)filterTapped:(UIButton *)sender {
    NSArray *filters = [LHSearchKit platformFilters];
    if (sender.tag < 0 || sender.tag >= (NSInteger)filters.count) return;
    self.platform = filters[sender.tag][0];
    [self rebuildChips];
    [self applyPlatformFilter];
    self.statusLabel.text = [NSString stringWithFormat:@"%lu 条结果 · 来自公开索引", (unsigned long)self.panItems.count];
    self.statusLabel.hidden = self.panItems.count > 0;
    [self.table reloadData];
    [self refreshEmptyState];
}

- (void)sortTapped:(UIButton *)sender {
    NSArray *sorts = @[@"best", @"stars", @"updated"];
    if (sender.tag < 0 || sender.tag >= (NSInteger)sorts.count) return;
    self.sort = sorts[sender.tag];
    [self rebuildChips];
    if (self.field.text.length) [self runSearch];
}

- (BOOL)textFieldShouldClear:(UITextField *)textField {
    [self resetToTrending];
    return YES;
}

- (BOOL)textField:(UITextField *)textField
    shouldChangeCharactersInRange:(NSRange)range
                replacementString:(NSString *)string {
    NSString *next = [textField.text stringByReplacingCharactersInRange:range withString:string];
    if (next.length == 0 && self.searched) [self resetToTrending];
    return YES;
}

- (void)resetToTrending {
    self.searched = NO;
    self.panItems = @[];
    self.panAll = @[];
    self.repos = @[];
    self.statusLabel.hidden = YES;
    [self.table reloadData];
    [self refreshEmptyState];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [self runSearch];
    return YES;
}

#pragma mark 空态

- (void)refreshEmptyState {
    BOOL has = self.githubMode ? self.repos.count > 0 : self.panItems.count > 0;

    // 还没搜过、也没有结果时，空态换成热门推荐 / 热门 Star
    BOOL wantTrending = !self.searched && !self.loading && !has;
    self.trending.hidden = !wantTrending;
    if (wantTrending) {
        self.emptyView.hidden = YES;
        self.statusLabel.hidden = YES;
        self.chips.hidden = YES;
        [self.trending reloadIfNeeded];
        return;
    }
    self.chips.hidden = NO;

    self.emptyView.hidden = has || self.loading;
    if (has || self.loading) return;

    UIImageView *icon = (UIImageView *)[self.emptyView viewWithTag:100];
    UILabel *title = (UILabel *)[self.emptyView viewWithTag:101];
    UILabel *sub = (UILabel *)[self.emptyView viewWithTag:102];
    UIStackView *stack = (UIStackView *)[self.emptyView viewWithTag:103];
    [stack.arrangedSubviews makeObjectsPerformSelector:@selector(removeFromSuperview)];

    if (self.searched) {
        title.text = self.githubMode ? @"没有找到相关项目" : @"没有找到相关资源";
        sub.text = self.githubMode ? @"换英文关键词，或调整排序再看一次" : @"换个更短的关键词，或去掉季数、年份等限定词";
        icon.image = [LHTheme symbol:@"exclamationmark.magnifyingglass" size:34 color:[[LHTheme textFaint] colorWithAlphaComponent:0.8]];
    } else {
        title.text = self.githubMode ? @"搜索 GitHub 开源项目" : @"搜索全网网盘资源";
        sub.text = self.githubMode ? @"输入项目名或功能关键词，可直接下载 Release 与源码" : @"聚合公开索引，点结果直接进入分享目录挑文件";
        icon.image = [LHTheme symbol:@"sparkle.magnifyingglass" size:34 color:[[LHTheme accent] colorWithAlphaComponent:0.75]];
    }

    NSArray *words = self.githubMode
        ? @[@"awesome", @"ios downloader", @"m3u8", @"aria2"]
        : @[@"Python 教程", @"4K 电影", @"考研资料", @"Kindle 电子书"];
    NSArray *history = [self historyList];
    if (history.count) {
        [stack addArrangedSubview:[self hintRow:@"最近搜索"]];
        for (NSString *h in history) [stack addArrangedSubview:[self wordButton:h]];
    }
    [stack addArrangedSubview:[self hintRow:history.count ? @"试试这些" : @"热门搜索"]];
    for (NSString *wd in words) [stack addArrangedSubview:[self wordButton:wd]];
}

- (UILabel *)hintRow:(NSString *)text {
    UILabel *l = LHDiscoverLabel(text, 11, UIFontWeightSemibold, [LHTheme textFaint]);
    l.textAlignment = NSTextAlignmentLeft;
    return l;
}

- (UIButton *)wordButton:(NSString *)word {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    [b setTitle:[NSString stringWithFormat:@"  %@", word] forState:UIControlStateNormal];
    [b setTitleColor:[LHTheme textDim] forState:UIControlStateNormal];
    b.titleLabel.font = [LHTheme f:12.5 w:UIFontWeightRegular];
    b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    b.backgroundColor = [LHTheme glassSurface];
    b.layer.cornerRadius = 10;
    b.layer.cornerCurve = kCACornerCurveContinuous;
    b.layer.borderWidth = 0.5;
    b.layer.borderColor = [[LHTheme line] CGColor];
    [b.heightAnchor constraintEqualToConstant:36].active = YES;
    b.tag = 0;
    objc_setAssociatedObject(b, "lh.word", word, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [b addTarget:self action:@selector(wordTapped:) forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)wordTapped:(UIButton *)sender {
    NSString *word = objc_getAssociatedObject(sender, "lh.word");
    if (word.length == 0) return;
    self.field.text = word;
    [self runSearch];
}

#pragma mark 历史

- (NSArray<NSString *> *)historyList {
    NSArray *a = [NSUserDefaults.standardUserDefaults arrayForKey:@"lh.search.history"];
    return [a isKindOfClass:NSArray.class] ? a : @[];
}

- (void)addHistory:(NSString *)kw {
    NSMutableArray *a = [[self historyList] mutableCopy];
    [a removeObject:kw];
    [a insertObject:kw atIndex:0];
    while (a.count > 8) [a removeLastObject];
    [NSUserDefaults.standardUserDefaults setObject:a forKey:@"lh.search.history"];
}

#pragma mark 表格

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.githubMode ? self.repos.count : self.panItems.count;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    return self.githubMode ? 108 : 96;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.githubMode) {
        LHRepoCell *cell = [tableView dequeueReusableCellWithIdentifier:@"repo"];
        if (!cell) cell = [[LHRepoCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"repo"];
        [cell applyRepo:self.repos[indexPath.row]];
        return cell;
    }
    LHPanResultCell *cell = [tableView dequeueReusableCellWithIdentifier:@"pan"];
    if (!cell) cell = [[LHPanResultCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"pan"];
    [cell applyItem:self.panItems[indexPath.row]];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.githubMode) {
        if (indexPath.row >= (NSInteger)self.repos.count) return;
        LHGithubRepoController *vc = [[LHGithubRepoController alloc] initWithRepo:self.repos[indexPath.row]];
        vc.hidesBottomBarWhenPushed = YES;
        [self.navigationController pushViewController:vc animated:YES];
        return;
    }
    if (indexPath.row >= (NSInteger)self.panItems.count) return;
    [self openPanItem:self.panItems[indexPath.row]];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.githubMode) {
        if (indexPath.row >= (NSInteger)self.repos.count) return nil;
        LHGithubRepo *repo = self.repos[indexPath.row];
        UIContextualAction *copy = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal
                                                                          title:@"复制链接"
                                                                        handler:^(UIContextualAction *action, UIView *source, void (^done)(BOOL)) {
            UIPasteboard.generalPasteboard.string = repo.htmlURL;
            [LHTools toast:@"已复制仓库地址"];
            done(YES);
        }];
        copy.backgroundColor = [LHTheme accent];
        return [UISwipeActionsConfiguration configurationWithActions:@[copy]];
    }
    if (indexPath.row >= (NSInteger)self.panItems.count) return nil;
    LHSearchLink *item = self.panItems[indexPath.row];
    UIContextualAction *copy = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal
                                                                      title:@"复制链接"
                                                                    handler:^(UIContextualAction *action, UIView *source, void (^done)(BOOL)) {
        UIPasteboard.generalPasteboard.string = [item shareURLWithPassword];
        [LHTools toast:@"已复制分享链接"];
        done(YES);
    }];
    copy.backgroundColor = [LHTheme accent];
    UIContextualAction *web = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal
                                                                     title:@"浏览器"
                                                                   handler:^(UIContextualAction *action, UIView *source, void (^done)(BOOL)) {
        [LHTools openURL:[item shareURLWithPassword]];
        done(YES);
    }];
    web.backgroundColor = [LHTheme hex:0x5B6472];
    UIContextualAction *fav = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal
                                                                     title:@"收藏"
                                                                   handler:^(UIContextualAction *action, UIView *source, void (^done)(BOOL)) {
        NSString *share = [item shareURLWithPassword];
        LHPanProvider *provider = [LHPanKit providerForURL:share];
        if (!provider) {
            [LHTools toast:@"这个分享暂不支持收藏"];
            done(NO);
            return;
        }
        [LHTools toast:@"正在收藏…"];
        [provider openShare:share completion:^(LHPanSession *session, NSString *error) {
            if (!session) {
                [LHTools toast:error.length ? error : @"收藏失败"];
                done(NO);
                return;
            }
            [[LHPanBookmarks shared] addWithSession:session
                                          folderId:session.rootId
                                              path:@""
                                             title:session.title
                                        subscribed:NO];
            [LHTools toast:@"已收藏 · 在「网盘」→ 收藏里查看"];
            done(YES);
        }];
    }];
    fav.backgroundColor = [LHTheme hex:0xE0A32E];
    return [UISwipeActionsConfiguration configurationWithActions:@[copy, fav, web]];
}

#pragma mark 打开结果

- (void)openPanItem:(LHSearchLink *)item {
    NSString *url = [item shareURLWithPassword];
    LHPanProvider *provider = [LHPanKit providerForURL:url];
    if (!provider) {
        [LHTools openURL:url];
        return;
    }
    [LHTools toast:@"正在打开分享…"];
    __weak typeof(self) weakSelf = self;
    [provider openShare:url completion:^(LHPanSession *session, NSString *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            if (!session) {
                UIAlertController *a = [UIAlertController alertControllerWithTitle:@"打不开这个分享"
                    message:[NSString stringWithFormat:@"%@\n\n分享可能已失效，可以在浏览器里看看。", error ?: @""]
                    preferredStyle:UIAlertControllerStyleAlert];
                [a addAction:[UIAlertAction actionWithTitle:@"浏览器打开" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
                    [LHTools openURL:url];
                }]];
                [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
                [self presentViewController:a animated:YES completion:nil];
                return;
            }
            LHPanBrowserController *vc = [[LHPanBrowserController alloc] initWithSession:session
                                                                              folderId:nil
                                                                                 title:item.title];
            vc.hidesBottomBarWhenPushed = YES;
            [self.navigationController pushViewController:vc animated:YES];
        });
    }];
}

@end

#pragma mark - GitHub 仓库详情

@interface LHGithubRepoController ()
@property (nonatomic, strong) LHGithubRepo *repo;
@property (nonatomic, strong) UIScrollView *scroll;
@property (nonatomic, strong) UIStackView *stack;
@property (nonatomic, strong) NSArray<LHGithubRelease *> *releases;
@property (nonatomic, copy) NSString *readme;
@property (nonatomic, assign) BOOL loaded;
@property (nonatomic, strong) UIButton *starButton;
@property (nonatomic, assign) BOOL starred;
@end

@implementation LHGithubRepoController

- (instancetype)initWithRepo:(LHGithubRepo *)repo {
    if ((self = [super init])) {
        _repo = repo;
        _releases = @[];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [LHTheme bg];
    self.title = self.repo.name.length ? self.repo.name : @"仓库";

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithImage:[LHTheme symbol:@"safari" size:17 color:[LHTheme text]]
                style:UIBarButtonItemStylePlain
               target:self
               action:@selector(openInBrowser)];

    self.scroll = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    self.scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.scroll.alwaysBounceVertical = YES;
    [self.view addSubview:self.scroll];

    self.stack = [[UIStackView alloc] init];
    self.stack.axis = UILayoutConstraintAxisVertical;
    self.stack.spacing = 12;
    self.stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.scroll addSubview:self.stack];
    [LHUIStyle pinColumnInScroll:self.stack scroll:self.scroll inset:16];
    [NSLayoutConstraint activateConstraints:@[
        [self.stack.topAnchor constraintEqualToAnchor:self.scroll.contentLayoutGuide.topAnchor constant:12],
        [self.stack.bottomAnchor constraintEqualToAnchor:self.scroll.contentLayoutGuide.bottomAnchor constant:-28]
    ]];

    [self rebuild];
    [self loadDetail];
}

- (void)loadDetail {
    __weak typeof(self) weakSelf = self;
    [LHSearchKit githubDetail:self.repo.fullName completion:^(LHGithubRepo *repo, NSArray<LHGithubRelease *> *releases, NSString *readme, NSString *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        if (repo) self.repo = repo;
        self.releases = releases ?: @[];
        self.readme = readme;
        self.loaded = YES;
        [self rebuild];
        if (error.length && !repo) [LHTools toast:error];
    }];

    // Star 状态与详情并行查，失败就保持未选中，不打扰
    [LHSearchKit ghIsStarred:self.repo.fullName completion:^(BOOL starred, NSString *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || error.length) return;
        self.starred = starred;
        [self updateStarButton];
    }];
}

- (void)updateStarButton {
    if (!self.starButton) return;
    NSString *title = self.starred ? @"已 Star" : @"Star";
    NSString *symbol = self.starred ? @"star.fill" : @"star";
    UIColor *fg = self.starred ? [LHTheme warn] : [LHTheme text];
    [self.starButton setTitle:title forState:UIControlStateNormal];
    [self.starButton setImage:[LHTheme symbol:symbol size:15 color:fg] forState:UIControlStateNormal];
    self.starButton.tintColor = fg;
    [self.starButton setTitleColor:fg forState:UIControlStateNormal];
}

- (void)toggleStar {
    if (![LHSearchKit hasGithubToken]) {
        [LHTools toast:@"Star 需要先登录 GitHub"];
        return;
    }
    BOOL target = !self.starred;
    self.starButton.enabled = NO;
    __weak typeof(self) weakSelf = self;
    [LHSearchKit ghSetStarred:target fullName:self.repo.fullName completion:^(NSString *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self.starButton.enabled = YES;
        if (error.length) {
            [LHTools toast:error];
            return;
        }
        self.starred = target;
        [self updateStarButton];
        [LHTools haptic];
        // 网盘页的「订阅」就是 GitHub 星标，星标一变就让它重新拉一次
        [[NSNotificationCenter defaultCenter] postNotificationName:LHPanBookmarksDidChangeNotification object:nil];
        [LHTools toast:target ? @"已 Star · 已收进「网盘」的订阅" : @"已取消 Star"];
    }];
}

- (void)openFiles {
    if (self.repo.fullName.length == 0) return;
    LHGithubFileController *vc = [[LHGithubFileController alloc] initWithFullName:self.repo.fullName
                                                                            path:@""
                                                                             ref:self.repo.defaultBranch];
    vc.hidesBottomBarWhenPushed = YES;
    [self.navigationController pushViewController:vc animated:YES];
}

- (UIView *)cardWithColor:(UIColor *)color {
    UIView *v = [UIView new];
    v.backgroundColor = color ?: [LHTheme glassSurface];
    v.layer.cornerRadius = 16;
    v.layer.cornerCurve = kCACornerCurveContinuous;
    v.layer.borderWidth = 0.5;
    v.layer.borderColor = [[LHTheme line] CGColor];
    return v;
}

/// 仓库全名一行：点一下复制仓库地址，右侧小图标提示这一行可点
- (UIView *)copyableNameRow:(UILabel *)name {
    UIView *row = [UIView new];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    row.userInteractionEnabled = YES;

    UIImageView *hint = [[UIImageView alloc] initWithImage:[LHTheme symbol:@"doc.on.doc" size:12 color:[LHTheme textFaint]]];
    hint.translatesAutoresizingMaskIntoConstraints = NO;
    hint.contentMode = UIViewContentModeScaleAspectFit;
    hint.userInteractionEnabled = NO;

    [row addSubview:name];
    [row addSubview:hint];
    [NSLayoutConstraint activateConstraints:@[
        [row.heightAnchor constraintGreaterThanOrEqualToConstant:30],
        [name.leadingAnchor constraintEqualToAnchor:row.leadingAnchor],
        [name.topAnchor constraintGreaterThanOrEqualToAnchor:row.topAnchor],
        [name.bottomAnchor constraintLessThanOrEqualToAnchor:row.bottomAnchor],
        [name.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [name.trailingAnchor constraintLessThanOrEqualToAnchor:hint.leadingAnchor constant:-8],
        [hint.trailingAnchor constraintEqualToAnchor:row.trailingAnchor],
        [hint.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [hint.widthAnchor constraintEqualToConstant:15],
        [hint.heightAnchor constraintEqualToConstant:15]
    ]];

    [row addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(copyRepoAddress)]];
    row.isAccessibilityElement = YES;
    row.accessibilityTraits = UIAccessibilityTraitButton;
    row.accessibilityLabel = self.repo.fullName;
    row.accessibilityHint = @"复制仓库地址";
    return row;
}

- (void)copyRepoAddress {
    if (self.repo.fullName.length == 0) return;
    NSString *url = self.repo.htmlURL.length ? self.repo.htmlURL
                                             : [NSString stringWithFormat:@"https://github.com/%@", self.repo.fullName];
    UIPasteboard.generalPasteboard.string = url;
    [LHTools haptic];
    [LHTools toast:@"已复制仓库地址"];
}

- (void)rebuild {
    for (UIView *v in self.stack.arrangedSubviews) {
        [self.stack removeArrangedSubview:v];
        [v removeFromSuperview];
    }

    // 头部：按 GitHub 仓库页的读法——头像、owner/repo、Public、简介、三项计数
    UIView *head = [self cardWithColor:[LHTheme glassSurface]];

    UIImageView *avatar = [[UIImageView alloc] init];
    avatar.translatesAutoresizingMaskIntoConstraints = NO;
    avatar.contentMode = UIViewContentModeScaleAspectFill;
    avatar.layer.cornerRadius = 12;
    avatar.layer.cornerCurve = kCACornerCurveContinuous;
    avatar.clipsToBounds = YES;
    avatar.backgroundColor = [LHTheme fill];
    LHDiscoverLoadAvatar(self.repo.avatar, avatar);
    [head addSubview:avatar];

    NSMutableAttributedString *repoTitle = [[NSMutableAttributedString alloc] init];
    if (self.repo.owner.length) {
        [repoTitle appendAttributedString:[[NSAttributedString alloc] initWithString:[self.repo.owner stringByAppendingString:@" / "]
            attributes:@{NSForegroundColorAttributeName: [LHTheme textDim],
                         NSFontAttributeName: [LHTheme f:14 w:UIFontWeightRegular]}]];
    }
    [repoTitle appendAttributedString:[[NSAttributedString alloc] initWithString:self.repo.name.length ? self.repo.name : self.repo.fullName
        attributes:@{NSForegroundColorAttributeName: [LHTheme text],
                     NSFontAttributeName: [LHTheme f:16 w:UIFontWeightBold]}]];
    UILabel *name = LHDiscoverLabel(@"", 16, UIFontWeightBold, [LHTheme text]);
    name.numberOfLines = 2;
    name.attributedText = repoTitle;
    name.translatesAutoresizingMaskIntoConstraints = NO;
    UIView *nameRow = [self copyableNameRow:name];

    UILabel *pub = LHDiscoverLabel(@"Public", 9.5, UIFontWeightSemibold, [LHTheme textDim]);
    pub.textAlignment = NSTextAlignmentCenter;
    pub.layer.cornerRadius = 8;
    pub.layer.cornerCurve = kCACornerCurveContinuous;
    pub.layer.borderWidth = 0.5;
    pub.layer.borderColor = [[LHTheme line] CGColor];
    pub.translatesAutoresizingMaskIntoConstraints = NO;

    UIView *titleRow = [UIView new];
    titleRow.translatesAutoresizingMaskIntoConstraints = NO;
    [titleRow addSubview:nameRow];
    [titleRow addSubview:pub];
    [NSLayoutConstraint activateConstraints:@[
        [nameRow.leadingAnchor constraintEqualToAnchor:titleRow.leadingAnchor],
        [nameRow.topAnchor constraintEqualToAnchor:titleRow.topAnchor],
        [nameRow.bottomAnchor constraintEqualToAnchor:titleRow.bottomAnchor],
        [nameRow.trailingAnchor constraintLessThanOrEqualToAnchor:pub.leadingAnchor constant:-8],
        [pub.trailingAnchor constraintEqualToAnchor:titleRow.trailingAnchor],
        [pub.topAnchor constraintEqualToAnchor:titleRow.topAnchor constant:2],
        [pub.widthAnchor constraintEqualToConstant:48],
        [pub.heightAnchor constraintEqualToConstant:18]
    ]];

    UILabel *desc = LHDiscoverLabel(self.repo.summary.length ? self.repo.summary : @"作者没有写简介",
                                    12.5, UIFontWeightRegular, [LHTheme textDim]);
    desc.numberOfLines = 0;

    UILabel *stats = LHDiscoverLabel([self statsText], 11, UIFontWeightRegular, [LHTheme textDim]);
    stats.numberOfLines = 0;
    UILabel *owner = LHDiscoverLabel([NSString stringWithFormat:@"@%@%@", self.repo.owner,
                                      self.repo.license.length ? [NSString stringWithFormat:@"   ·   %@ License", self.repo.license] : @""],
                                     11, UIFontWeightMedium, [LHTheme textFaint]);

    UIStackView *textCol = [[UIStackView alloc] initWithArrangedSubviews:@[titleRow, desc, stats, owner]];
    textCol.axis = UILayoutConstraintAxisVertical;
    textCol.spacing = 7;
    textCol.translatesAutoresizingMaskIntoConstraints = NO;
    [head addSubview:textCol];

    [NSLayoutConstraint activateConstraints:@[
        [avatar.leadingAnchor constraintEqualToAnchor:head.leadingAnchor constant:14],
        [avatar.topAnchor constraintEqualToAnchor:head.topAnchor constant:14],
        [avatar.widthAnchor constraintEqualToConstant:44],
        [avatar.heightAnchor constraintEqualToConstant:44],
        [textCol.topAnchor constraintEqualToAnchor:head.topAnchor constant:14],
        [textCol.leadingAnchor constraintEqualToAnchor:avatar.trailingAnchor constant:12],
        [textCol.trailingAnchor constraintEqualToAnchor:head.trailingAnchor constant:-14],
        [textCol.bottomAnchor constraintEqualToAnchor:head.bottomAnchor constant:-15]
    ]];
    [self.stack addArrangedSubview:head];

    // topics
    if (self.repo.topics.count) {
        UIScrollView *topicScroll = [UIScrollView new];
        topicScroll.showsHorizontalScrollIndicator = NO;
        UIStackView *row = [[UIStackView alloc] init];
        row.axis = UILayoutConstraintAxisHorizontal;
        row.spacing = 7;
        row.translatesAutoresizingMaskIntoConstraints = NO;
        [topicScroll addSubview:row];
        [NSLayoutConstraint activateConstraints:@[
            [row.leadingAnchor constraintEqualToAnchor:topicScroll.contentLayoutGuide.leadingAnchor],
            [row.trailingAnchor constraintEqualToAnchor:topicScroll.contentLayoutGuide.trailingAnchor],
            [row.topAnchor constraintEqualToAnchor:topicScroll.contentLayoutGuide.topAnchor],
            [row.bottomAnchor constraintEqualToAnchor:topicScroll.contentLayoutGuide.bottomAnchor],
            [row.heightAnchor constraintEqualToAnchor:topicScroll.frameLayoutGuide.heightAnchor]
        ]];
        [topicScroll.heightAnchor constraintEqualToConstant:26].active = YES;
        NSInteger n = MIN(8, (NSInteger)self.repo.topics.count);
        for (NSInteger i = 0; i < n; i++) {
            UILabel *t = LHDiscoverLabel([NSString stringWithFormat:@"  %@  ", self.repo.topics[i]], 10.5, UIFontWeightMedium, [LHTheme accent]);
            t.backgroundColor = [[LHTheme accent] colorWithAlphaComponent:0.10];
            t.layer.cornerRadius = 8;
            t.clipsToBounds = YES;
            [row addArrangedSubview:t];
        }
        [self.stack addArrangedSubview:topicScroll];
    }

    // 操作按钮
    UIStackView *actions = [[UIStackView alloc] init];
    actions.axis = UILayoutConstraintAxisHorizontal;
    actions.spacing = 10;
    actions.distribution = UIStackViewDistributionFillEqually;
    [actions.heightAnchor constraintEqualToConstant:44].active = YES;
    [actions addArrangedSubview:[self actionButton:@"源码 ZIP" icon:@"arrow.down.circle.fill" primary:YES action:@selector(downloadArchive)]];
    [actions addArrangedSubview:[self actionButton:@"浏览文件" icon:@"folder" primary:NO action:@selector(openFiles)]];
    self.starButton = [self actionButton:@"Star" icon:@"star" primary:NO action:@selector(toggleStar)];
    [actions addArrangedSubview:self.starButton];
    [self.stack addArrangedSubview:actions];
    [self updateStarButton];

    // Releases
    UILabel *relTitle = LHDiscoverLabel(@"Releases", 14, UIFontWeightBold, [LHTheme text]);
    [self.stack addArrangedSubview:relTitle];

    if (self.releases.count == 0) {
        UILabel *none = LHDiscoverLabel(self.loaded ? @"这个项目没有发布 Release" : @"正在读取 Release…",
                                        11.5, UIFontWeightRegular, [LHTheme textFaint]);
        none.backgroundColor = [LHTheme glassSurface];
        none.layer.cornerRadius = 14;
        none.layer.cornerCurve = kCACornerCurveContinuous;
        none.clipsToBounds = YES;
        none.textAlignment = NSTextAlignmentCenter;
        [none.heightAnchor constraintEqualToConstant:56].active = YES;
        [self.stack addArrangedSubview:none];
    } else {
        for (LHGithubRelease *rel in self.releases) {
            [self.stack addArrangedSubview:[self releaseCard:rel]];
        }
    }

    // README
    UILabel *readTitle = LHDiscoverLabel(@"README", 14, UIFontWeightBold, [LHTheme text]);
    [self.stack addArrangedSubview:readTitle];

    if (self.readme.length) {
        LHReadmeView *readmeView = [[LHReadmeView alloc] initWithFrame:CGRectZero];
        readmeView.translatesAutoresizingMaskIntoConstraints = NO;
        readmeView.backgroundColor = [LHTheme glassSurface];
        readmeView.layer.cornerRadius = 14;
        readmeView.layer.cornerCurve = kCACornerCurveContinuous;
        readmeView.layer.borderWidth = 0.5;
        readmeView.layer.borderColor = [[LHTheme line] CGColor];
        readmeView.clipsToBounds = YES;
        NSLayoutConstraint *readmeHeight = [readmeView.heightAnchor constraintEqualToConstant:180];
        readmeHeight.active = YES;
        __weak NSLayoutConstraint *weakHeight = readmeHeight;
        __weak LHReadmeView *weakReadme = readmeView;
        __block CGFloat contentHeight = 180;

        __weak typeof(self) weakSelf = self;
        readmeView.onHeightChange = ^(CGFloat height) {
            contentHeight = MAX(80, height);
            __strong typeof(weakSelf) self = weakSelf;
            LHReadmeView *rv = weakReadme;
            NSLayoutConstraint *c = weakHeight;
            if (!self || !rv || !c || rv.browsing) return;
            if (fabs(c.constant - contentHeight) < 1) return;
            c.constant = contentHeight;
            [self.view layoutIfNeeded];
        };
        readmeView.onBrowseModeChange = ^(BOOL entering) {
            __strong typeof(weakSelf) self = weakSelf;
            LHReadmeView *rv = weakReadme;
            NSLayoutConstraint *c = weakHeight;
            if (!self || !rv || !c) return;

            if (!entering) {
                if (fabs(c.constant - contentHeight) < 1) return;
                c.constant = contentHeight;
                [self.view layoutIfNeeded];
                return;
            }

            // 浏览网页时卡片收成固定高度，网页在卡片内滚动；顺手把卡片顶部滚进视野，返回条才看得见
            CGFloat top = [rv convertRect:rv.bounds toView:self.scroll].origin.y;
            CGFloat target = MIN(MAX(380, self.view.bounds.size.height * 0.6), 600);
            if (fabs(c.constant - target) >= 1) c.constant = target;
            [self.view layoutIfNeeded];
            [self.scroll layoutIfNeeded];

            CGFloat minY = -self.scroll.adjustedContentInset.top;
            CGFloat maxY = MAX(minY, self.scroll.contentSize.height - self.scroll.bounds.size.height + self.scroll.adjustedContentInset.bottom);
            CGFloat y = MIN(MAX(minY, top - 8), maxY);
            [self.scroll setContentOffset:CGPointMake(self.scroll.contentOffset.x, y) animated:NO];
        };
        [readmeView loadMarkdown:self.readme fullName:self.repo.fullName ref:self.repo.defaultBranch];
        [self.stack addArrangedSubview:readmeView];
    } else {
        UILabel *none = LHDiscoverLabel(self.loaded ? @"这个项目没有 README" : @"正在读取 README…",
                                        11.5, UIFontWeightRegular, [LHTheme textFaint]);
        none.backgroundColor = [LHTheme glassSurface];
        none.layer.cornerRadius = 14;
        none.layer.cornerCurve = kCACornerCurveContinuous;
        none.clipsToBounds = YES;
        none.textAlignment = NSTextAlignmentCenter;
        [none.heightAnchor constraintEqualToConstant:56].active = YES;
        [self.stack addArrangedSubview:none];
    }

    UILabel *foot = LHDiscoverLabel(@"内容来自 GitHub 公开接口 · 下载走本机多线程引擎", 10, UIFontWeightRegular, [LHTheme textFaint]);
    foot.textAlignment = NSTextAlignmentCenter;
    [self.stack addArrangedSubview:foot];
}

- (NSString *)statsText {
    NSMutableArray *bits = [NSMutableArray array];
    [bits addObject:[NSString stringWithFormat:@"★  %@", [self countText:self.repo.stars]]];
    [bits addObject:[NSString stringWithFormat:@"⑂  %@", [self countText:self.repo.forks]]];
    [bits addObject:[NSString stringWithFormat:@"◉  %@", [self countText:self.repo.issues]]];
    if (self.repo.language.length) [bits addObject:self.repo.language];
    return [bits componentsJoinedByString:@"      "];
}

- (NSString *)countText:(NSInteger)n {
    if (n >= 10000) return [NSString stringWithFormat:@"%.1f 万", n / 10000.0];
    if (n >= 1000) return [NSString stringWithFormat:@"%.1fk", n / 1000.0];
    return [NSString stringWithFormat:@"%ld", (long)n];
}

- (NSString *)metaText {
    NSMutableArray *bits = [NSMutableArray array];
    [bits addObject:[NSString stringWithFormat:@"★ %ld", (long)self.repo.stars]];
    [bits addObject:[NSString stringWithFormat:@"⑂ %ld", (long)self.repo.forks]];
    [bits addObject:[NSString stringWithFormat:@"◉ %ld", (long)self.repo.issues]];
    if (self.repo.language.length) [bits addObject:self.repo.language];
    if (self.repo.updatedText.length) [bits addObject:[@"最近提交 " stringByAppendingString:self.repo.updatedText]];
    if (self.repo.archived) [bits addObject:@"已归档"];
    return [bits componentsJoinedByString:@"   ·   "];
}

- (UIButton *)actionButton:(NSString *)title icon:(NSString *)icon primary:(BOOL)primary action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    [b setTitle:title forState:UIControlStateNormal];
    b.titleLabel.font = [LHTheme f:12.5 w:UIFontWeightSemibold];
    [b setImage:[LHTheme symbol:icon size:15 color:primary ? UIColor.whiteColor : [LHTheme text]] forState:UIControlStateNormal];
    b.tintColor = primary ? UIColor.whiteColor : [LHTheme text];
    b.backgroundColor = primary ? [LHTheme accent] : [LHTheme fill];
    [b setTitleColor:primary ? UIColor.whiteColor : [LHTheme text] forState:UIControlStateNormal];
    b.layer.cornerRadius = 12;
    b.layer.cornerCurve = kCACornerCurveContinuous;
    b.imageEdgeInsets = UIEdgeInsetsMake(0, 0, 0, 6);
    b.titleEdgeInsets = UIEdgeInsetsMake(0, 6, 0, 0);
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (UIView *)releaseCard:(LHGithubRelease *)rel {
    UIView *card = [self cardWithColor:[LHTheme glassSurface]];
    UIStackView *inner = [[UIStackView alloc] init];
    inner.axis = UILayoutConstraintAxisVertical;
    inner.spacing = 6;
    inner.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:inner];
    [NSLayoutConstraint activateConstraints:@[
        [inner.topAnchor constraintEqualToAnchor:card.topAnchor constant:12],
        [inner.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
        [inner.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
        [inner.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-12]
    ]];

    NSString *sub = [NSString stringWithFormat:@"%@%@", rel.publishedText ?: @"", rel.prerelease ? @"   ·   预发布" : @""];
    UILabel *tag = LHDiscoverLabel([NSString stringWithFormat:@"%@   %@", rel.tag, sub], 12.5, UIFontWeightSemibold, [LHTheme text]);
    tag.numberOfLines = 1;
    tag.lineBreakMode = NSLineBreakByTruncatingTail;
    [inner addArrangedSubview:tag];

    if (rel.assets.count == 0) {
        UILabel *none = LHDiscoverLabel(@"这个版本没有上传附件", 10.5, UIFontWeightRegular, [LHTheme textFaint]);
        [inner addArrangedSubview:none];
        return card;
    }

    NSInteger n = MIN(5, (NSInteger)rel.assets.count);
    for (NSInteger i = 0; i < n; i++) {
        LHGithubAsset *as = rel.assets[i];
        [inner addArrangedSubview:[self assetRow:as]];
    }
    if ((NSInteger)rel.assets.count > n) {
        UILabel *more = LHDiscoverLabel([NSString stringWithFormat:@"还有 %lu 个附件，去浏览器看全部",
                                         (unsigned long)(rel.assets.count - n)], 10, UIFontWeightRegular, [LHTheme textFaint]);
        [inner addArrangedSubview:more];
    }
    return card;
}

- (UIView *)assetRow:(LHGithubAsset *)asset {
    UIControl *row = [UIControl new];
    row.backgroundColor = [LHTheme isDark] ? [[LHTheme text] colorWithAlphaComponent:0.045] : [[LHTheme text] colorWithAlphaComponent:0.035];
    row.layer.cornerRadius = 9;
    [row.heightAnchor constraintEqualToConstant:38].active = YES;

    UILabel *name = LHDiscoverLabel(asset.name, 11, UIFontWeightMedium, [LHTheme text]);
    name.numberOfLines = 1;
    name.lineBreakMode = NSLineBreakByTruncatingMiddle;
    name.translatesAutoresizingMaskIntoConstraints = NO;
    [row addSubview:name];

    UILabel *size = LHDiscoverLabel([LHTools humanSize:asset.size], 10, UIFontWeightRegular, [LHTheme textFaint]);
    size.translatesAutoresizingMaskIntoConstraints = NO;
    [row addSubview:size];

    UIImageView *dl = [[UIImageView alloc] initWithImage:[LHTheme symbol:@"arrow.down.circle.fill" size:18 color:[LHTheme accent]]];
    dl.translatesAutoresizingMaskIntoConstraints = NO;
    [row addSubview:dl];

    [NSLayoutConstraint activateConstraints:@[
        [name.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:10],
        [name.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [name.trailingAnchor constraintLessThanOrEqualToAnchor:size.leadingAnchor constant:-8],
        [size.trailingAnchor constraintEqualToAnchor:dl.leadingAnchor constant:-8],
        [size.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [size.widthAnchor constraintEqualToConstant:64],
        [dl.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-10],
        [dl.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [dl.widthAnchor constraintEqualToConstant:18]
    ]];

    objc_setAssociatedObject(row, "lh.asset", asset, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [row addTarget:self action:@selector(assetTapped:) forControlEvents:UIControlEventTouchUpInside];
    return row;
}

- (void)assetTapped:(UIControl *)sender {
    LHGithubAsset *asset = objc_getAssociatedObject(sender, "lh.asset");
    if (!asset.url.length) return;
    [self downloadURL:asset.url name:asset.name];
}

- (void)downloadArchive {
    if (self.repo.fullName.length == 0) return;
    NSString *name = [NSString stringWithFormat:@"%@-%@-source.zip", self.repo.name ?: @"repo", self.repo.defaultBranch ?: @"main"];
    [self downloadURL:self.repo.archiveURL name:name];
}

- (void)downloadURL:(NSString *)url name:(NSString *)name {
    if (url.length == 0) return;
    NSString *file = name.length ? name : [LHTools fileNameFromURL:url];
    [[LHDownloadManager shared] enqueueURL:url headers:nil title:self.repo.fullName ?: name fileName:file];
    [LHTools haptic];
    [LHTools toast:[NSString stringWithFormat:@"已加入下载 · %@", file]];
}

- (void)openInBrowser {
    if (self.repo.htmlURL.length) [LHTools openURL:self.repo.htmlURL];
}

@end
