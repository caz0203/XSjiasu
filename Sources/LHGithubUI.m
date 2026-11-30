//
//  LHGithubUI.m
//  GitHub 社区浏览界面
//

#import "LHGithubUI.h"
#import "LHUIDiscover.h"
#import "LHUI.h"
#import "LHCore.h"
#import "LHDownload.h"

#pragma mark - 小工具

static UILabel *GHLabel(NSString *text, CGFloat size, UIFontWeight weight, UIColor *color) {
    UILabel *l = [LHTheme label:text font:[LHTheme f:size w:weight] color:color];
    l.numberOfLines = 1;
    return l;
}

static UIView *GHCard(void) {
    UIView *v = [UIView new];
    v.backgroundColor = [LHTheme glassSurface];
    v.layer.cornerRadius = 16;
    v.layer.cornerCurve = kCACornerCurveContinuous;
    v.layer.borderWidth = 0.5;
    v.layer.borderColor = [[LHTheme line] CGColor];
    return v;
}

static NSString *GHShortCount(NSInteger n) {
    if (n >= 1000000) return [NSString stringWithFormat:@"%.1fm", n / 1000000.0];
    if (n >= 1000) return [NSString stringWithFormat:@"%.1fk", n / 1000.0];
    return [NSString stringWithFormat:@"%ld", (long)n];
}

static void GHDownload(NSString *url, NSString *title, NSString *fileName) {
    if (url.length == 0) return;
    NSString *name = fileName.length ? fileName : [LHTools fileNameFromURL:url];
    [[LHDownloadManager shared] enqueueURL:url headers:nil title:title fileName:name];
    [LHTools haptic];
    [LHTools toast:[NSString stringWithFormat:@"已加入下载 · %@", name]];
}

/// 头像缓存：GitHub 头像是公开 CDN，直接拉，失败就算了
static NSCache *GHAvatarCache(void) {
    static NSCache *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSCache new]; cache.countLimit = 120; });
    return cache;
}

static void GHLoadAvatar(NSString *url, UIImageView *iv) {
    if (url.length == 0) { iv.image = [LHTheme symbol:@"person.crop.circle.fill" size:22 color:[LHTheme textFaint]]; return; }
    UIImage *hit = [GHAvatarCache() objectForKey:url];
    if (hit) { iv.image = hit; return; }
    iv.image = [LHTheme symbol:@"person.crop.circle.fill" size:22 color:[LHTheme textFaint]];
    NSURL *u = [NSURL URLWithString:url];
    if (!u) return;
    [[NSURLSession.sharedSession dataTaskWithURL:u completionHandler:^(NSData *data, NSURLResponse *resp, NSError *error) {
        if (!data.length) return;
        UIImage *img = [UIImage imageWithData:data];
        if (!img) return;
        [GHAvatarCache() setObject:img forKey:url];
        dispatch_async(dispatch_get_main_queue(), ^{ iv.image = img; });
    }] resume];
}

#pragma mark - 仓库行

@interface GHRepoCell : UITableViewCell
@property (nonatomic, strong) UIView *card;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *descLabel;
@property (nonatomic, strong) UILabel *metaLabel;
- (void)applyRepo:(LHGithubRepo *)repo;
@end

@implementation GHRepoCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
        self.backgroundColor = UIColor.clearColor;
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        _card = GHCard();
        [self.contentView addSubview:_card];

        _titleLabel = GHLabel(@"", 14.5, UIFontWeightSemibold, [LHTheme text]);
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
        _descLabel = GHLabel(@"", 11.5, UIFontWeightRegular, [LHTheme textDim]);
        _descLabel.numberOfLines = 2;
        _metaLabel = GHLabel(@"", 10.5, UIFontWeightRegular, [LHTheme textFaint]);
        for (UILabel *l in @[_titleLabel, _descLabel, _metaLabel]) [_card addSubview:l];
    }
    return self;
}

- (void)applyRepo:(LHGithubRepo *)repo {
    self.titleLabel.text = repo.fullName;
    self.descLabel.text = repo.summary.length ? repo.summary : @"（作者没有写简介）";
    NSMutableArray *bits = [NSMutableArray array];
    [bits addObject:[NSString stringWithFormat:@"★ %@", GHShortCount(repo.stars)]];
    if (repo.language.length) [bits addObject:repo.language];
    if (repo.updatedText.length) [bits addObject:repo.updatedText];
    if (repo.archived) [bits addObject:@"已归档"];
    self.metaLabel.text = [bits componentsJoinedByString:@"   ·   "];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width;
    self.card.frame = CGRectMake(18, 4, w - 36, 88);
    CGFloat iw = self.card.bounds.size.width - 28;
    self.titleLabel.frame = CGRectMake(14, 12, iw, 20);
    self.descLabel.frame = CGRectMake(14, 34, iw, 34);
    self.metaLabel.frame = CGRectMake(14, 68, iw, 14);
}

@end

#pragma mark - 用户行

@interface GHUserCell : UITableViewCell
@property (nonatomic, strong) UIView *card;
@property (nonatomic, strong) UIImageView *avatar;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *subLabel;
@property (nonatomic, strong) UIImageView *chev;
- (void)applyUser:(LHGithubUser *)user;
@end

@implementation GHUserCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
        self.backgroundColor = UIColor.clearColor;
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        _card = GHCard();
        [self.contentView addSubview:_card];
        _avatar = [UIImageView new];
        _avatar.contentMode = UIViewContentModeScaleAspectFill;
        _avatar.layer.cornerRadius = 21;
        _avatar.clipsToBounds = YES;
        [_card addSubview:_avatar];
        _nameLabel = GHLabel(@"", 14, UIFontWeightSemibold, [LHTheme text]);
        _subLabel = GHLabel(@"", 11, UIFontWeightRegular, [LHTheme textFaint]);
        _chev = [[UIImageView alloc] initWithImage:[LHTheme symbol:@"chevron.right" size:11 color:[LHTheme textFaint]]];
        [_card addSubview:_nameLabel];
        [_card addSubview:_subLabel];
        [_card addSubview:_chev];
    }
    return self;
}

- (void)applyUser:(LHGithubUser *)user {
    self.nameLabel.text = user.login;
    NSMutableArray *bits = [NSMutableArray array];
    if (user.name.length && ![user.name isEqualToString:user.login]) [bits addObject:user.name];
    if (user.isOrg) [bits addObject:@"组织"];
    if (user.bio.length) [bits addObject:user.bio];
    self.subLabel.text = [bits componentsJoinedByString:@" · "];
    GHLoadAvatar(user.avatar, self.avatar);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width;
    self.card.frame = CGRectMake(18, 4, w - 36, 68);
    self.avatar.frame = CGRectMake(14, 13, 42, 42);
    self.chev.frame = CGRectMake(self.card.bounds.size.width - 24, 28, 8, 12);
    CGFloat tw = self.card.bounds.size.width - 14 - 42 - 12 - 30;
    self.nameLabel.frame = CGRectMake(68, 15, tw, 18);
    self.subLabel.frame = CGRectMake(68, 35, tw, 16);
}

@end

#pragma mark - 代码行

@interface GHCodeCell : UITableViewCell
@property (nonatomic, strong) UIView *card;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subLabel;
- (void)applyHit:(LHGithubCodeHit *)hit;
@end

@implementation GHCodeCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
        self.backgroundColor = UIColor.clearColor;
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        _card = GHCard();
        [self.contentView addSubview:_card];
        _titleLabel = GHLabel(@"", 13, UIFontWeightSemibold, [LHTheme text]);
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
        _subLabel = GHLabel(@"", 10.5, UIFontWeightRegular, [LHTheme textFaint]);
        _subLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
        [_card addSubview:_titleLabel];
        [_card addSubview:_subLabel];
    }
    return self;
}

- (void)applyHit:(LHGithubCodeHit *)hit {
    self.titleLabel.text = hit.path;
    self.subLabel.text = hit.repoFullName;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width;
    self.card.frame = CGRectMake(18, 4, w - 36, 58);
    CGFloat iw = self.card.bounds.size.width - 28;
    self.titleLabel.frame = CGRectMake(14, 11, iw, 18);
    self.subLabel.frame = CGRectMake(14, 31, iw, 14);
}

@end

#pragma mark - 快捷入口

@interface GHQuickCell : UITableViewCell
@property (nonatomic, copy) void (^action)(NSInteger index);
@property (nonatomic, strong) UIView *card;
- (void)applyLoggedIn:(BOOL)logged;
@end

@implementation GHQuickCell {
    UIButton *_newRepo;
    UIButton *_mine;
    UIButton *_starred;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
        self.backgroundColor = UIColor.clearColor;
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        _card = GHCard();
        [self.contentView addSubview:_card];

        _newRepo = [self tile:@"新建仓库" symbol:@"plus.circle.fill" index:0];
        _mine = [self tile:@"我的仓库" symbol:@"shippingbox.fill" index:1];
        _starred = [self tile:@"我的 Star" symbol:@"star.fill" index:2];
        for (UIButton *b in @[_newRepo, _mine, _starred]) [_card addSubview:b];
    }
    return self;
}

- (UIButton *)tile:(NSString *)title symbol:(NSString *)symbol index:(NSInteger)index {
    UIButtonConfiguration *cfg = [UIButtonConfiguration plainButtonConfiguration];
    cfg.image = [LHTheme symbol:symbol size:20 color:[LHTheme accent]];
    cfg.title = title;
    cfg.imagePlacement = NSDirectionalRectEdgeTop;
    cfg.imagePadding = 7;
    cfg.baseForegroundColor = [LHTheme text];
    cfg.titleTextAttributesTransformer = ^NSDictionary<NSAttributedStringKey, id> *(NSDictionary<NSAttributedStringKey, id> *incoming) {
        NSMutableDictionary *out = [incoming mutableCopy];
        out[NSFontAttributeName] = [LHTheme f:11 w:UIFontWeightMedium];
        return out;
    };
    UIButton *b = [UIButton buttonWithConfiguration:cfg primaryAction:nil];
    b.tag = index;
    [b addTarget:self action:@selector(tileTapped:) forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)applyLoggedIn:(BOOL)logged {
    _mine.enabled = logged;
    _starred.enabled = logged;
    _newRepo.enabled = logged;
    for (UIButton *b in @[_newRepo, _mine, _starred]) b.alpha = logged ? 1 : 0.4;
}

- (void)tileTapped:(UIButton *)sender {
    if (self.action) self.action(sender.tag);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width;
    self.card.frame = CGRectMake(18, 4, w - 36, 84);
    CGFloat bw = self.card.bounds.size.width / 3.0;
    _newRepo.frame = CGRectMake(0, 6, bw, 72);
    _mine.frame = CGRectMake(bw, 6, bw, 72);
    _starred.frame = CGRectMake(bw * 2, 6, bw, 72);
}

@end

#pragma mark - 分组标题

@interface GHSectionHeader : UIView
@property (nonatomic, strong) UILabel *label;
@end

@implementation GHSectionHeader
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _label = GHLabel(@"", 12.5, UIFontWeightSemibold, [LHTheme textDim]);
        [self addSubview:_label];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    self.label.frame = CGRectMake(18, self.bounds.size.height - 24, self.bounds.size.width - 36, 18);
}
@end

#pragma mark - GitHub 首页

@interface LHGithubHomeController () <UITextFieldDelegate, UITableViewDelegate, UITableViewDataSource>
@property (nonatomic, strong) UITextField *field;
@property (nonatomic, strong) UIView *searchBox;
@property (nonatomic, strong) UIView *segmentBox;
@property (nonatomic, strong) NSArray<UIButton *> *typeButtons;
@property (nonatomic, strong) UIScrollView *chips;
@property (nonatomic, strong) UITableView *table;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) UILabel *footLabel;

@property (nonatomic, assign) NSInteger type;      // 0 仓库 / 1 用户 / 2 代码
@property (nonatomic, copy) NSString *sort;        // best / stars / updated
@property (nonatomic, copy) NSString *keyword;

@property (nonatomic, strong) NSArray<LHGithubRepo *> *trending;
@property (nonatomic, strong) NSMutableArray *results;
@property (nonatomic, assign) NSInteger page;
@property (nonatomic, assign) BOOL hasMore;
@property (nonatomic, assign) BOOL loading;
@property (nonatomic, assign) BOOL trendingLoaded;
@property (nonatomic, copy) NSString *errorText;
@end

@implementation LHGithubHomeController

- (instancetype)init {
    if ((self = [super init])) {
        _type = 0;
        _sort = @"best";
        _results = [NSMutableArray array];
        _trending = @[];
    }
    return self;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    // 从账号页 / 建仓页回来时，登录态和列表都可能变了
    [self.table reloadData];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [LHTheme bg];
    self.title = @"GitHub";

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithImage:[LHTheme symbol:@"person.crop.circle" size:18 color:[LHTheme text]]
                style:UIBarButtonItemStylePlain
               target:self
               action:@selector(openAccount)];

    [self buildTop];
    [self loadTrending];
}

- (void)buildTop {
    self.searchBox = [UIView new];
    self.searchBox.backgroundColor = [LHTheme fill];
    self.searchBox.layer.cornerRadius = 13;
    self.searchBox.layer.cornerCurve = kCACornerCurveContinuous;
    self.searchBox.layer.borderWidth = 0.5;
    self.searchBox.layer.borderColor = [[LHTheme line] CGColor];
    [self.view addSubview:self.searchBox];

    UIImageView *icon = [[UIImageView alloc] initWithImage:[LHTheme symbol:@"magnifyingglass" size:15 color:[LHTheme textFaint]]];
    icon.frame = CGRectMake(12, 13, 17, 17);
    [self.searchBox addSubview:icon];

    self.field = [[UITextField alloc] init];
    self.field.font = [LHTheme f:14 w:UIFontWeightRegular];
    self.field.textColor = [LHTheme text];
    self.field.attributedPlaceholder = [[NSAttributedString alloc]
        initWithString:@"搜仓库、用户或代码"
        attributes:@{NSForegroundColorAttributeName: [LHTheme textFaint],
                     NSFontAttributeName: [LHTheme f:14 w:UIFontWeightRegular]}];
    self.field.returnKeyType = UIReturnKeySearch;
    self.field.clearButtonMode = UITextFieldViewModeWhileEditing;
    self.field.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.field.autocorrectionType = UITextAutocorrectionTypeNo;
    self.field.delegate = self;
    [self.searchBox addSubview:self.field];

    self.segmentBox = [UIView new];
    self.segmentBox.backgroundColor = [LHTheme fill];
    self.segmentBox.layer.cornerRadius = 10;
    self.segmentBox.layer.cornerCurve = kCACornerCurveContinuous;
    [self.view addSubview:self.segmentBox];

    NSMutableArray *types = [NSMutableArray array];
    NSArray *titles = @[@"仓库", @"用户", @"代码"];
    for (NSInteger i = 0; i < (NSInteger)titles.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
        [b setTitle:titles[i] forState:UIControlStateNormal];
        b.titleLabel.font = [LHTheme f:12.5 w:UIFontWeightSemibold];
        b.tag = i;
        [b addTarget:self action:@selector(typeTapped:) forControlEvents:UIControlEventTouchUpInside];
        [self.segmentBox addSubview:b];
        [types addObject:b];
    }
    self.typeButtons = types;

    self.chips = [UIScrollView new];
    self.chips.showsHorizontalScrollIndicator = NO;
    [self.view addSubview:self.chips];

    self.table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.table.backgroundColor = UIColor.clearColor;
    self.table.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.table.delegate = self;
    self.table.dataSource = self;
    self.table.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.table.rowHeight = 96;
    [self.table registerClass:GHRepoCell.class forCellReuseIdentifier:@"repo"];
    [self.table registerClass:GHUserCell.class forCellReuseIdentifier:@"user"];
    [self.table registerClass:GHCodeCell.class forCellReuseIdentifier:@"code"];
    [self.table registerClass:GHQuickCell.class forCellReuseIdentifier:@"quick"];
    [self.view addSubview:self.table];

    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.spinner.color = [LHTheme accent];
    self.spinner.hidesWhenStopped = YES;
    [self.view addSubview:self.spinner];

    [self updateSegmentAppearance];
    [self rebuildChips];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat w = self.view.bounds.size.width;
    CGFloat top = self.view.safeAreaInsets.top + 8;

    // 搜索框、分段、列表收在同一条居中内容列里；chips / table 往外扩 18，
    // 让它们内部的 18 留白正好落在列边上
    CGFloat colW = [LHUIStyle columnWidth:w inset:18];
    CGFloat colX = (w - colW) / 2.0;

    self.searchBox.frame = CGRectMake(colX, top, colW, 44);
    self.field.frame = CGRectMake(35, 6, self.searchBox.bounds.size.width - 47, 32);

    self.segmentBox.frame = CGRectMake(colX, CGRectGetMaxY(self.searchBox.frame) + 10, colW, 34);
    CGFloat sw = (self.segmentBox.bounds.size.width - 8) / 3.0;
    for (NSInteger i = 0; i < (NSInteger)self.typeButtons.count; i++) {
        self.typeButtons[i].frame = CGRectMake(4 + sw * i, 4, sw, 26);
    }

    CGFloat chipsY = CGRectGetMaxY(self.segmentBox.frame) + 6;
    self.chips.frame = CGRectMake(colX - 18, chipsY, colW + 36, 30);
    [self layoutChips];

    CGFloat tableY = chipsY + 30;
    self.table.frame = [LHUIStyle tableFrameIn:CGRectMake(0, tableY, w, self.view.bounds.size.height - tableY) cellInset:18];
    self.table.contentInset = UIEdgeInsetsMake(2, 0, self.view.safeAreaInsets.bottom + 24, 0);
    self.spinner.center = CGPointMake(w / 2, tableY + 80);
}

- (void)layoutChips {
    CGFloat x = 18;
    for (UIView *v in self.chips.subviews) {
        if (![v isKindOfClass:UIButton.class]) continue;
        UIButton *b = (UIButton *)v;
        CGSize s = [b.titleLabel sizeThatFits:CGSizeMake(160, 26)];
        CGFloat bw = MAX(48, s.width + 20);
        b.frame = CGRectMake(x, 2, bw, 26);
        x += bw + 8;
    }
    self.chips.contentSize = CGSizeMake(x + 8, 30);
}

#pragma mark 外观

- (void)updateSegmentAppearance {
    for (UIButton *b in self.typeButtons) {
        BOOL on = b.tag == self.type;
        b.backgroundColor = on ? [[LHTheme accent] colorWithAlphaComponent:0.14] : UIColor.clearColor;
        [b setTitleColor:on ? [LHTheme accent] : [LHTheme textDim] forState:UIControlStateNormal];
    }
}

- (void)rebuildChips {
    for (UIView *v in self.chips.subviews) [v removeFromSuperview];

    NSArray *items;
    if (self.type == 1) items = @[@"最佳匹配"];
    else if (self.type == 2) items = @[@"最佳匹配"];
    else items = @[@"最佳匹配", @"最多星标", @"最近更新"];

    NSArray *keys = @[@"best", @"stars", @"updated"];
    for (NSInteger i = 0; i < (NSInteger)items.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
        [b setTitle:items[i] forState:UIControlStateNormal];
        b.titleLabel.font = [LHTheme f:11.5 w:UIFontWeightMedium];
        b.tag = i;
        BOOL on = [self.sort isEqualToString:keys[i]] || (i == 0 && ![keys containsObject:self.sort]);
        b.backgroundColor = on ? [[LHTheme accent] colorWithAlphaComponent:0.13] : [LHTheme fill];
        [b setTitleColor:on ? [LHTheme accent] : [LHTheme textDim] forState:UIControlStateNormal];
        b.layer.cornerRadius = 8;
        b.layer.cornerCurve = kCACornerCurveContinuous;
        [b addTarget:self action:@selector(sortTapped:) forControlEvents:UIControlEventTouchUpInside];
        [self.chips addSubview:b];
    }
    [self layoutChips];
}

#pragma mark 数据

- (BOOL)isDiscovering {
    return self.keyword.length == 0;
}

- (void)loadTrending {
    if (self.trendingLoaded) return;
    self.trendingLoaded = YES;
    __weak typeof(self) weakSelf = self;
    [LHSearchKit ghTrending:^(NSArray<LHGithubRepo *> *repos, NSString *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self.trending = repos ?: @[];
        if (error.length) self.errorText = error;
        [self.table reloadData];
        [self refreshEmptyState];
    }];
}

- (void)runSearchWithKeyword:(NSString *)kw reset:(BOOL)reset {
    NSString *clean = [kw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    self.keyword = clean;
    if (clean.length == 0) {
        [self.table reloadData];
        return;
    }
    if (reset) {
        self.page = 1;
        [self.results removeAllObjects];
        self.hasMore = NO;
        self.errorText = nil;
    }
    if (self.loading) return;
    self.loading = YES;
    [self.spinner startAnimating];
    [self.table reloadData];
    [self refreshEmptyState];
    __weak typeof(self) weakSelf = self;

    if (self.type == 0) {
        [LHSearchKit ghSearchRepos:clean sort:self.sort page:self.page completion:^(NSArray<LHGithubRepo *> *repos, BOOL hasMore, NSString *error) {
            [weakSelf finishWithItems:repos hasMore:hasMore error:error];
        }];
    } else if (self.type == 1) {
        [LHSearchKit ghSearchUsers:clean page:self.page completion:^(NSArray<LHGithubUser *> *users, BOOL hasMore, NSString *error) {
            [weakSelf finishWithItems:users hasMore:hasMore error:error];
        }];
    } else {
        [LHSearchKit ghSearchCode:clean page:self.page completion:^(NSArray<LHGithubCodeHit *> *hits, BOOL hasMore, NSString *error) {
            [weakSelf finishWithItems:hits hasMore:hasMore error:error];
        }];
    }
}

- (void)refreshEmptyState {
    UILabel *none = nil;
    // 发现页至少有快捷入口一行，铺背景字只会被卡片压住，这里不设
    if (![self isDiscovering] && self.results.count == 0) {
        NSString *text = self.loading ? @"正在搜索…" : (self.errorText.length ? self.errorText : @"没有找到结果，换个关键词试试");
        none = GHLabel(text, 12, UIFontWeightRegular, [LHTheme textFaint]);
        none.numberOfLines = 0;
        none.textAlignment = NSTextAlignmentCenter;
    }
    self.table.backgroundView = none;
}

- (void)finishWithItems:(NSArray *)items hasMore:(BOOL)hasMore error:(NSString *)error {
    self.loading = NO;
    [self.spinner stopAnimating];
    if (error.length) {
        self.errorText = error;
        self.hasMore = NO;
    } else {
        self.errorText = nil;
        if (items.count) [self.results addObjectsFromArray:items];
        self.hasMore = hasMore && items.count > 0;
        if (items.count) self.page += 1;
    }
    [self.table reloadData];
    [self refreshEmptyState];
}

#pragma mark 交互

- (void)typeTapped:(UIButton *)sender {
    if (sender.tag == self.type) return;
    self.type = sender.tag;
    self.sort = @"best";
    [self updateSegmentAppearance];
    [self rebuildChips];
    if (self.keyword.length) [self runSearchWithKeyword:self.keyword reset:YES];
    else [self.table reloadData];
}

- (void)sortTapped:(UIButton *)sender {
    NSArray *keys = @[@"best", @"stars", @"updated"];
    if (sender.tag >= (NSInteger)keys.count) return;
    NSString *key = keys[sender.tag];
    if ([self.sort isEqualToString:key]) return;
    self.sort = key;
    [self rebuildChips];
    if (self.keyword.length) [self runSearchWithKeyword:self.keyword reset:YES];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    [self runSearchWithKeyword:textField.text reset:YES];
    return YES;
}

- (void)openAccount {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"GitHub 账号"
                                                                  message:[LHSearchKit hasGithubToken] ? [NSString stringWithFormat:@"已登录 · @%@", [LHStore shared].githubLogin ?: @"github"] : @"当前未登录，只能浏览公开内容"
                                                           preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    [sheet addAction:[UIAlertAction actionWithTitle:@"新建仓库" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [weakSelf presentNewRepo];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"我的仓库" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [weakSelf pushList:LHGithubListModeMine];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"我 Star 的" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [weakSelf pushList:LHGithubListModeStarred];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.barButtonItem = self.navigationItem.rightBarButtonItem;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)presentNewRepo {
    if (![LHSearchKit hasGithubToken]) {
        [LHTools toast:@"先到「网盘与账号 → GitHub」登录"];
        return;
    }
    LHGithubNewRepoController *vc = [LHGithubNewRepoController new];
    UINavigationController *nav = [LHUIStyle wrap:vc title:@"新建仓库"];
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)pushList:(LHGithubListMode)mode {
    if (![LHSearchKit hasGithubToken]) {
        [LHTools toast:@"先到「网盘与账号 → GitHub」登录"];
        return;
    }
    LHGithubRepoListController *vc = [[LHGithubRepoListController alloc] initWithMode:mode];
    vc.hidesBottomBarWhenPushed = YES;
    [self.navigationController pushViewController:vc animated:YES];
}

#pragma mark 表格

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return [self isDiscovering] ? 2 : 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if ([self isDiscovering]) {
        return section == 0 ? 1 : self.trending.count;
    }
    return self.results.count;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    if ([self isDiscovering]) return indexPath.section == 0 ? 96 : 96;
    if (self.type == 1) return 76;
    if (self.type == 2) return 66;
    return 96;
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    if ([self isDiscovering]) return section == 0 ? 0 : 36;
    return 0;
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    if (![self isDiscovering] || section == 0) return nil;
    GHSectionHeader *h = [[GHSectionHeader alloc] initWithFrame:CGRectMake(0, 0, tableView.bounds.size.width, 36)];
    h.label.text = @"本周热门";
    return h;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if ([self isDiscovering]) {
        if (indexPath.section == 0) {
            GHQuickCell *cell = [tableView dequeueReusableCellWithIdentifier:@"quick" forIndexPath:indexPath];
            [cell applyLoggedIn:[LHSearchKit hasGithubToken]];
            __weak typeof(self) weakSelf = self;
            cell.action = ^(NSInteger index) {
                if (index == 0) [weakSelf presentNewRepo];
                else if (index == 1) [weakSelf pushList:LHGithubListModeMine];
                else [weakSelf pushList:LHGithubListModeStarred];
            };
            return cell;
        }
        GHRepoCell *cell = [tableView dequeueReusableCellWithIdentifier:@"repo" forIndexPath:indexPath];
        [cell applyRepo:self.trending[indexPath.row]];
        return cell;
    }

    if (self.type == 1) {
        GHUserCell *cell = [tableView dequeueReusableCellWithIdentifier:@"user" forIndexPath:indexPath];
        [cell applyUser:self.results[indexPath.row]];
        return cell;
    }
    if (self.type == 2) {
        GHCodeCell *cell = [tableView dequeueReusableCellWithIdentifier:@"code" forIndexPath:indexPath];
        [cell applyHit:self.results[indexPath.row]];
        return cell;
    }
    GHRepoCell *cell = [tableView dequeueReusableCellWithIdentifier:@"repo" forIndexPath:indexPath];
    [cell applyRepo:self.results[indexPath.row]];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    if ([self isDiscovering]) {
        if (indexPath.section == 0) return;
        [self openRepo:self.trending[indexPath.row]];
        return;
    }
    if (self.type == 1) {
        LHGithubUser *u = self.results[indexPath.row];
        LHGithubUserController *vc = [[LHGithubUserController alloc] initWithLogin:u.login];
        vc.hidesBottomBarWhenPushed = YES;
        [self.navigationController pushViewController:vc animated:YES];
    } else if (self.type == 2) {
        LHGithubCodeHit *hit = self.results[indexPath.row];
        if (hit.htmlURL.length) [LHTools openURL:hit.htmlURL];
    } else {
        [self openRepo:self.results[indexPath.row]];
    }
}

- (void)openRepo:(LHGithubRepo *)repo {
    LHGithubRepoController *vc = [[LHGithubRepoController alloc] initWithRepo:repo];
    vc.hidesBottomBarWhenPushed = YES;
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    if (self.loading || !self.hasMore || [self isDiscovering]) return;
    CGFloat offset = scrollView.contentOffset.y + scrollView.bounds.size.height;
    if (offset > scrollView.contentSize.height - 320) {
        [self runSearchWithKeyword:self.keyword reset:NO];
    }
}

@end

#pragma mark - 我的仓库 / Star

@interface LHGithubRepoListController () <UITableViewDelegate, UITableViewDataSource>
@property (nonatomic, assign) LHGithubListMode mode;
@property (nonatomic, strong) UITableView *table;
@property (nonatomic, strong) NSMutableArray<LHGithubRepo *> *repos;
@property (nonatomic, assign) NSInteger page;
@property (nonatomic, assign) BOOL hasMore;
@property (nonatomic, assign) BOOL loading;
@property (nonatomic, copy) NSString *errorText;
@end

@implementation LHGithubRepoListController

- (instancetype)initWithMode:(LHGithubListMode)mode {
    if ((self = [super init])) {
        _mode = mode;
        _repos = [NSMutableArray array];
        _page = 1;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [LHTheme bg];
    self.title = self.mode == LHGithubListModeMine ? @"我的仓库" : @"我的 Star";

    self.table = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStylePlain];
    self.table.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.table.backgroundColor = UIColor.clearColor;
    self.table.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.table.delegate = self;
    self.table.dataSource = self;
    self.table.rowHeight = 96;
    [self.table registerClass:GHRepoCell.class forCellReuseIdentifier:@"repo"];
    [self.view addSubview:self.table];

    UIRefreshControl *rc = [UIRefreshControl new];
    [rc addTarget:self action:@selector(reload) forControlEvents:UIControlEventValueChanged];
    self.table.refreshControl = rc;

    [self loadPage:1];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    self.table.frame = [LHUIStyle tableFrameIn:self.view.bounds cellInset:18];
}

- (void)reload {
    [self loadPage:1];
}

- (void)loadPage:(NSInteger)page {
    if (self.loading) return;
    self.loading = YES;
    __weak typeof(self) weakSelf = self;
    void (^done)(NSArray *, BOOL, NSString *) = ^(NSArray *repos, BOOL hasMore, NSString *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self.loading = NO;
        [self.table.refreshControl endRefreshing];
        if (page == 1) [self.repos removeAllObjects];
        if (error.length) self.errorText = error;
        else {
            self.errorText = nil;
            if (repos.count) [self.repos addObjectsFromArray:repos];
            self.hasMore = hasMore && repos.count > 0;
            if (repos.count) self.page = page + 1;
        }
        [self.table reloadData];
        [self updateEmpty];
    };

    if (self.mode == LHGithubListModeMine) [LHSearchKit ghMyRepos:page completion:done];
    else [LHSearchKit ghStarredRepos:page completion:done];
}

- (void)updateEmpty {
    if (self.repos.count) { self.table.backgroundView = nil; return; }
    UILabel *l = GHLabel(self.errorText.length ? self.errorText : @"这里还没有仓库", 12, UIFontWeightRegular, [LHTheme textFaint]);
    l.numberOfLines = 0;
    l.textAlignment = NSTextAlignmentCenter;
    self.table.backgroundView = l;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.repos.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    GHRepoCell *cell = [tableView dequeueReusableCellWithIdentifier:@"repo" forIndexPath:indexPath];
    [cell applyRepo:self.repos[indexPath.row]];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    LHGithubRepoController *vc = [[LHGithubRepoController alloc] initWithRepo:self.repos[indexPath.row]];
    vc.hidesBottomBarWhenPushed = YES;
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    if (self.loading || !self.hasMore) return;
    if (scrollView.contentOffset.y + scrollView.bounds.size.height > scrollView.contentSize.height - 300) {
        [self loadPage:self.page];
    }
}

@end

#pragma mark - 文件浏览

@interface LHGithubFileController () <UITableViewDelegate, UITableViewDataSource>
@property (nonatomic, copy) NSString *fullName;
@property (nonatomic, copy) NSString *path;
@property (nonatomic, copy) NSString *ref;
@property (nonatomic, strong) NSArray<LHGithubEntry *> *entries;
@property (nonatomic, strong) UITableView *table;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, copy) NSString *errorText;
@property (nonatomic, assign) BOOL loaded;
@end

@implementation LHGithubFileController

- (instancetype)initWithFullName:(NSString *)fullName path:(NSString *)path ref:(NSString *)ref {
    if ((self = [super init])) {
        _fullName = [fullName copy];
        _path = [path copy] ?: @"";
        _ref = [ref copy];
        _entries = @[];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [LHTheme bg];
    NSString *last = self.path.pathComponents.lastObject;
    self.title = last.length ? last : self.fullName;

    self.table = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStylePlain];
    self.table.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.table.backgroundColor = UIColor.clearColor;
    self.table.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.table.delegate = self;
    self.table.dataSource = self;
    self.table.rowHeight = 60;
    [self.table registerClass:UITableViewCell.class forCellReuseIdentifier:@"entry"];
    [self.view addSubview:self.table];

    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.spinner.color = [LHTheme accent];
    self.spinner.hidesWhenStopped = YES;
    [self.view addSubview:self.spinner];

    [self updateBranchButton];
    [self load];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    self.table.frame = [LHUIStyle tableFrameIn:self.view.bounds cellInset:18];
    self.spinner.center = CGPointMake(self.view.bounds.size.width / 2, 90);
}

- (void)updateBranchButton {
    NSString *title = self.ref.length ? self.ref : @"默认分支";
    UIBarButtonItem *item = [[UIBarButtonItem alloc] initWithTitle:title
                                                            style:UIBarButtonItemStylePlain
                                                           target:self
                                                           action:@selector(pickBranch)];
    item.tintColor = [LHTheme accent];
    self.navigationItem.rightBarButtonItem = item;
}

- (void)load {
    [self.spinner startAnimating];
    __weak typeof(self) weakSelf = self;
    [LHSearchKit ghContents:self.fullName path:self.path ref:self.ref completion:^(NSArray<LHGithubEntry *> *entries, NSString *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        [self.spinner stopAnimating];
        self.loaded = YES;
        self.entries = entries ?: @[];
        self.errorText = error;
        [self.table reloadData];
        if (self.entries.count == 0) {
            UILabel *none = GHLabel(error.length ? error : @"这个目录是空的", 12, UIFontWeightRegular, [LHTheme textFaint]);
            none.numberOfLines = 0;
            none.textAlignment = NSTextAlignmentCenter;
            self.table.backgroundView = none;
        } else {
            self.table.backgroundView = nil;
        }
    }];
}

- (void)pickBranch {
    __weak typeof(self) weakSelf = self;
    [LHSearchKit ghBranches:self.fullName completion:^(NSArray<LHGithubBranch *> *branches, NSString *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        if (error.length || branches.count == 0) {
            [LHTools toast:error.length ? error : @"这个仓库没有分支"];
            return;
        }
        UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"切换分支"
                                                                      message:nil
                                                               preferredStyle:UIAlertControllerStyleActionSheet];
        NSInteger n = MIN(20, (NSInteger)branches.count);
        for (NSInteger i = 0; i < n; i++) {
            NSString *name = branches[i].name;
            [sheet addAction:[UIAlertAction actionWithTitle:name style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                self.ref = name;
                [self updateBranchButton];
                [self load];
            }]];
        }
        [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        sheet.popoverPresentationController.barButtonItem = self.navigationItem.rightBarButtonItem;
        [self presentViewController:sheet animated:YES completion:nil];
    }];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.entries.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"entry" forIndexPath:indexPath];
    [cell.contentView.subviews makeObjectsPerformSelector:@selector(removeFromSuperview)];
    cell.backgroundColor = UIColor.clearColor;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;

    LHGithubEntry *e = self.entries[indexPath.row];
    UIView *card = GHCard();
    card.frame = CGRectMake(18, 3, tableView.bounds.size.width - 36, 54);
    [cell.contentView addSubview:card];

    UIImageView *icon = [[UIImageView alloc] initWithImage:[LHTheme symbol:[e symbolName] size:17
                                                           color:e.isDir ? [LHTheme accent] : [LHTheme textDim]]];
    icon.frame = CGRectMake(13, 18, 20, 20);
    [card addSubview:icon];

    UILabel *name = GHLabel(e.name, 13, UIFontWeightMedium, [LHTheme text]);
    name.lineBreakMode = NSLineBreakByTruncatingMiddle;
    name.frame = CGRectMake(43, 10, card.bounds.size.width - 43 - 70, 18);
    [card addSubview:name];

    UILabel *sub = GHLabel(e.isDir ? @"文件夹" : [LHTools humanSize:e.size], 10, UIFontWeightRegular, [LHTheme textFaint]);
    sub.frame = CGRectMake(43, 29, card.bounds.size.width - 43 - 70, 14);
    [card addSubview:sub];

    if (e.isDir) {
        UIImageView *chev = [[UIImageView alloc] initWithImage:[LHTheme symbol:@"chevron.right" size:11 color:[LHTheme textFaint]]];
        chev.frame = CGRectMake(card.bounds.size.width - 24, 21, 8, 12);
        [card addSubview:chev];
    } else {
        UIImageView *dl = [[UIImageView alloc] initWithImage:[LHTheme symbol:@"arrow.down.circle" size:16 color:[LHTheme accent]]];
        dl.frame = CGRectMake(card.bounds.size.width - 30, 19, 18, 18);
        [card addSubview:dl];
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    LHGithubEntry *e = self.entries[indexPath.row];
    if (e.isDir) {
        LHGithubFileController *vc = [[LHGithubFileController alloc] initWithFullName:self.fullName path:e.path ref:self.ref];
        vc.hidesBottomBarWhenPushed = YES;
        [self.navigationController pushViewController:vc animated:YES];
        return;
    }
    [self openEntry:e];
}

- (void)openEntry:(LHGithubEntry *)e {
    if (e.isText && e.size < 400 * 1024) {
        NSString *raw = [LHSearchKit ghRawURLForRepo:self.fullName path:e.path ref:self.ref];
        LHGithubTextController *vc = [[LHGithubTextController alloc] initWithTitle:e.name text:nil rawURL:raw];
        vc.hidesBottomBarWhenPushed = YES;
        [self.navigationController pushViewController:vc animated:YES];
        return;
    }
    __weak typeof(self) weakSelf = self;
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:e.name
                                                                  message:[NSString stringWithFormat:@"%@ · %@", e.name.pathExtension.uppercaseString ?: @"文件", [LHTools humanSize:e.size]]
                                                           preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:@"下载这个文件" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [weakSelf downloadEntry:e];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"在浏览器打开" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        if (e.htmlURL.length) [LHTools openURL:e.htmlURL];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = self.view;
    sheet.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width / 2, self.view.bounds.size.height / 2, 1, 1);
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)downloadEntry:(LHGithubEntry *)e {
    NSString *raw = [LHSearchKit ghRawURLForRepo:self.fullName path:e.path ref:self.ref];
    GHDownload(raw, self.fullName, e.name);
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    LHGithubEntry *e = self.entries[indexPath.row];
    if (e.isDir) return nil;
    UIContextualAction *dl = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal
                                                                     title:@"下载"
                                                                   handler:^(UIContextualAction *action, UIView *source, void (^completion)(BOOL)) {
        [self downloadEntry:e];
        completion(YES);
    }];
    dl.backgroundColor = [LHTheme accent];
    return [UISwipeActionsConfiguration configurationWithActions:@[dl]];
}

@end

#pragma mark - 用户主页

@interface LHGithubUserController () <UITableViewDelegate, UITableViewDataSource>
@property (nonatomic, copy) NSString *login;
@property (nonatomic, strong) LHGithubUser *user;
@property (nonatomic, strong) UITableView *table;
@property (nonatomic, strong) NSMutableArray<LHGithubRepo *> *repos;
@property (nonatomic, assign) NSInteger page;
@property (nonatomic, assign) BOOL hasMore;
@property (nonatomic, assign) BOOL loading;
@property (nonatomic, copy) NSString *errorText;
@end

@implementation LHGithubUserController

- (instancetype)initWithLogin:(NSString *)login {
    if ((self = [super init])) {
        _login = [login copy];
        _repos = [NSMutableArray array];
        _page = 1;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [LHTheme bg];
    self.title = self.login;

    self.table = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStylePlain];
    self.table.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.table.backgroundColor = UIColor.clearColor;
    self.table.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.table.delegate = self;
    self.table.dataSource = self;
    self.table.rowHeight = 96;
    [self.table registerClass:GHRepoCell.class forCellReuseIdentifier:@"repo"];
    [self.view addSubview:self.table];

    [self loadProfile];
    [self loadPage:1];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    self.table.frame = [LHUIStyle tableFrameIn:self.view.bounds cellInset:18];
    UIView *head = self.table.tableHeaderView;
    if (self.user && (!head || fabs(head.frame.size.width - self.table.bounds.size.width) > 0.5)) {
        self.table.tableHeaderView = [self headerForUser:self.user];
    }
}

- (void)loadProfile {
    __weak typeof(self) weakSelf = self;
    [LHSearchKit ghUserProfile:self.login completion:^(LHGithubUser *user, NSString *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        if (!user) {
            [LHTools toast:error.length ? error : @"用户信息读取失败"];
            return;
        }
        self.user = user;
        self.table.tableHeaderView = [self headerForUser:user];
    }];
}

- (UIView *)headerForUser:(LHGithubUser *)user {
    // 表格在宽屏上限宽，表头必须跟着表格宽度走，否则卡片会被裁掉
    CGFloat w = self.table.bounds.size.width > 40 ? self.table.bounds.size.width : self.view.bounds.size.width;
    UIView *head = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 158)];
    UIView *card = GHCard();
    card.frame = CGRectMake(18, 6, w - 36, 140);
    [head addSubview:card];

    UIImageView *avatar = [[UIImageView alloc] init];
    avatar.frame = CGRectMake(16, 16, 56, 56);
    avatar.layer.cornerRadius = 28;
    avatar.clipsToBounds = YES;
    avatar.contentMode = UIViewContentModeScaleAspectFill;
    GHLoadAvatar(user.avatar, avatar);
    [card addSubview:avatar];

    UILabel *name = GHLabel(user.name.length ? user.name : user.login, 16, UIFontWeightBold, [LHTheme text]);
    name.frame = CGRectMake(84, 16, card.bounds.size.width - 100, 20);
    [card addSubview:name];

    UILabel *login = GHLabel([NSString stringWithFormat:@"@%@%@", user.login, user.isOrg ? @"  ·  组织" : @""],
                             11, UIFontWeightRegular, [LHTheme textFaint]);
    login.frame = CGRectMake(84, 38, card.bounds.size.width - 100, 16);
    [card addSubview:login];

    UILabel *bio = GHLabel(user.bio.length ? user.bio : @"（没有简介）", 11.5, UIFontWeightRegular, [LHTheme textDim]);
    bio.numberOfLines = 2;
    bio.frame = CGRectMake(16, 82, card.bounds.size.width - 32, 34);
    [card addSubview:bio];

    UILabel *meta = GHLabel([NSString stringWithFormat:@"%ld 关注者   ·   %ld 仓库   ·   %ld 正在关注",
                             (long)user.followers, (long)user.publicRepos, (long)user.following],
                            10.5, UIFontWeightMedium, [LHTheme textFaint]);
    meta.frame = CGRectMake(16, 116, card.bounds.size.width - 32, 14);
    [card addSubview:meta];
    return head;
}

- (void)loadPage:(NSInteger)page {
    if (self.loading) return;
    self.loading = YES;
    __weak typeof(self) weakSelf = self;
    [LHSearchKit ghUserRepos:self.login page:page completion:^(NSArray<LHGithubRepo *> *repos, BOOL hasMore, NSString *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self.loading = NO;
        if (page == 1) [self.repos removeAllObjects];
        if (error.length) self.errorText = error;
        else {
            self.errorText = nil;
            if (repos.count) [self.repos addObjectsFromArray:repos];
            self.hasMore = hasMore && repos.count > 0;
            if (repos.count) self.page = page + 1;
        }
        [self.table reloadData];
    }];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.repos.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    GHRepoCell *cell = [tableView dequeueReusableCellWithIdentifier:@"repo" forIndexPath:indexPath];
    [cell applyRepo:self.repos[indexPath.row]];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    LHGithubRepoController *vc = [[LHGithubRepoController alloc] initWithRepo:self.repos[indexPath.row]];
    vc.hidesBottomBarWhenPushed = YES;
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    if (self.loading || !self.hasMore) return;
    if (scrollView.contentOffset.y + scrollView.bounds.size.height > scrollView.contentSize.height - 300) {
        [self loadPage:self.page];
    }
}

@end

#pragma mark - 新建仓库

@interface LHGithubNewRepoController ()
@property (nonatomic, strong) UITextField *nameField;
@property (nonatomic, strong) UITextField *descField;
@property (nonatomic, strong) UISwitch *privateSwitch;
@property (nonatomic, strong) UISwitch *readmeSwitch;
@property (nonatomic, strong) UIButton *createButton;
@property (nonatomic, strong) UIScrollView *scroll;
@property (nonatomic, assign) BOOL busy;
@end

@implementation LHGithubNewRepoController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [LHTheme bg];

    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"取消"
                                                                             style:UIBarButtonItemStylePlain
                                                                            target:self
                                                                            action:@selector(close)];

    UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    scroll.alwaysBounceVertical = YES;
    scroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.scroll = scroll;
    [self.view addSubview:scroll];

    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 14;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];
    [LHUIStyle pinColumnInScroll:stack scroll:scroll inset:18];
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:16],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-32]
    ]];

    [stack addArrangedSubview:[self caption:@"仓库名"]];
    self.nameField = [self fieldWithPlaceholder:@"例如 my-tools"];
    [stack addArrangedSubview:self.nameField];

    [stack addArrangedSubview:[self caption:@"简介（可空）"]];
    self.descField = [self fieldWithPlaceholder:@"一句话说明它是做什么的"];
    [stack addArrangedSubview:self.descField];

    self.privateSwitch = [UISwitch new];
    self.privateSwitch.onTintColor = [LHTheme accent];
    [stack addArrangedSubview:[self switchRow:@"私有仓库" detail:@"只有你自己能看到" toggle:self.privateSwitch]];

    self.readmeSwitch = [UISwitch new];
    self.readmeSwitch.on = YES;
    self.readmeSwitch.onTintColor = [LHTheme accent];
    [stack addArrangedSubview:[self switchRow:@"自动生成 README" detail:@"建好后就能直接写说明" toggle:self.readmeSwitch]];

    self.createButton = [LHTheme primaryButton:@"创建仓库" symbol:@"plus.circle.fill"];
    [self.createButton addTarget:self action:@selector(create) forControlEvents:UIControlEventTouchUpInside];
    [self.createButton.heightAnchor constraintEqualToConstant:46].active = YES;
    [stack addArrangedSubview:self.createButton];

    UILabel *tip = GHLabel(@"仓库会建在登录账号名下；同一个名字已存在时会失败。", 10.5, UIFontWeightRegular, [LHTheme textFaint]);
    tip.numberOfLines = 0;
    [stack addArrangedSubview:tip];

    // 键盘弹起时把滚动区底部垫高，创建按钮不会被挡住
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(keyboardChanged:) name:UIKeyboardWillShowNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(keyboardChanged:) name:UIKeyboardWillHideNotification object:nil];
}

- (UILabel *)caption:(NSString *)text {
    return GHLabel(text, 12, UIFontWeightSemibold, [LHTheme textDim]);
}

- (UITextField *)fieldWithPlaceholder:(NSString *)placeholder {
    UITextField *f = [UITextField new];
    f.font = [LHTheme f:14 w:UIFontWeightRegular];
    f.textColor = [LHTheme text];
    f.backgroundColor = [LHTheme fill];
    f.layer.cornerRadius = 12;
    f.layer.cornerCurve = kCACornerCurveContinuous;
    f.layer.borderWidth = 0.5;
    f.layer.borderColor = [[LHTheme line] CGColor];
    f.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 14, 44)];
    f.leftViewMode = UITextFieldViewModeAlways;
    f.attributedPlaceholder = [[NSAttributedString alloc] initWithString:placeholder
        attributes:@{NSForegroundColorAttributeName: [LHTheme textFaint],
                     NSFontAttributeName: [LHTheme f:14 w:UIFontWeightRegular]}];
    f.autocapitalizationType = UITextAutocapitalizationTypeNone;
    f.autocorrectionType = UITextAutocorrectionTypeNo;
    [f.heightAnchor constraintEqualToConstant:46].active = YES;
    return f;
}

- (UIView *)switchRow:(NSString *)title detail:(NSString *)detail toggle:(UISwitch *)toggle {
    UIView *card = GHCard();
    UILabel *t = GHLabel(title, 13, UIFontWeightMedium, [LHTheme text]);
    UILabel *d = GHLabel(detail, 10.5, UIFontWeightRegular, [LHTheme textFaint]);
    t.translatesAutoresizingMaskIntoConstraints = NO;
    d.translatesAutoresizingMaskIntoConstraints = NO;
    toggle.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:t];
    [card addSubview:d];
    [card addSubview:toggle];
    [NSLayoutConstraint activateConstraints:@[
        [card.heightAnchor constraintEqualToConstant:58],
        [t.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
        [t.topAnchor constraintEqualToAnchor:card.topAnchor constant:12],
        [t.trailingAnchor constraintLessThanOrEqualToAnchor:toggle.leadingAnchor constant:-10],
        [d.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
        [d.topAnchor constraintEqualToAnchor:t.bottomAnchor constant:3],
        [d.trailingAnchor constraintLessThanOrEqualToAnchor:toggle.leadingAnchor constant:-10],
        [toggle.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
        [toggle.centerYAnchor constraintEqualToAnchor:card.centerYAnchor]
    ]];
    return card;
}

- (void)keyboardChanged:(NSNotification *)note {
    BOOL hiding = [note.name isEqualToString:UIKeyboardWillHideNotification];
    CGFloat overlap = 0;
    if (!hiding) {
        // iPad 上键盘可能是浮动/分屏的，按与当前视图的实际重叠算，别直接用键盘总高
        CGRect kb = [self.view convertRect:[note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue] fromView:nil];
        overlap = MAX(0, CGRectGetHeight(self.view.bounds) - CGRectGetMinY(kb));
    }
    UIEdgeInsets inset = UIEdgeInsetsMake(0, 0, overlap, 0);
    [UIView animateWithDuration:0.2 animations:^{
        self.scroll.contentInset = inset;
        self.scroll.scrollIndicatorInsets = inset;
    }];
}

- (void)close {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)create {
    if (self.busy) return;
    NSString *name = [self.nameField.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (name.length == 0) {
        [LHTools toast:@"先给仓库起个名字"];
        [self.nameField becomeFirstResponder];
        return;
    }
    self.busy = YES;
    self.createButton.enabled = NO;
    self.createButton.alpha = 0.6;
    __weak typeof(self) weakSelf = self;
    [LHSearchKit ghCreateRepo:name
                  description:self.descField.text
                      private:self.privateSwitch.isOn
                   autoReadme:self.readmeSwitch.isOn
                   completion:^(LHGithubRepo *repo, NSString *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self.busy = NO;
        self.createButton.enabled = YES;
        self.createButton.alpha = 1;
        if (!repo) {
            [LHTools toast:error.length ? error : @"创建失败"];
            return;
        }
        [LHTools haptic];
        [LHTools toast:[NSString stringWithFormat:@"已创建 %@", repo.fullName]];
        LHGithubRepoController *vc = [[LHGithubRepoController alloc] initWithRepo:repo];
        [self.navigationController pushViewController:vc animated:YES];
    }];
}

@end

#pragma mark - 文本预览

@interface LHGithubTextController ()
@property (nonatomic, strong) UITextView *textView;
@property (nonatomic, copy) NSString *rawURL;
@property (nonatomic, copy) NSString *initialText;
@end

@implementation LHGithubTextController

- (instancetype)initWithTitle:(NSString *)title text:(NSString *)text rawURL:(NSString *)rawURL {
    if ((self = [super init])) {
        self.title = title;
        _initialText = [text copy];
        _rawURL = [rawURL copy];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [LHTheme bg];

    self.textView = [[UITextView alloc] initWithFrame:self.view.bounds];
    self.textView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.textView.editable = NO;
    self.textView.selectable = YES;
    self.textView.backgroundColor = [LHTheme bg];
    self.textView.textContainerInset = UIEdgeInsetsMake(14, 16, 28, 16);
    self.textView.font = [UIFont monospacedSystemFontOfSize:11.5 weight:UIFontWeightRegular];
    self.textView.textColor = [LHTheme textDim];
    [self.view addSubview:self.textView];

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithImage:[LHTheme symbol:@"square.and.arrow.down" size:17 color:[LHTheme text]]
                style:UIBarButtonItemStylePlain
               target:self
               action:@selector(saveToDownloads)];

    if (self.initialText.length) {
        self.textView.text = self.initialText;
    } else if (self.rawURL.length) {
        self.textView.text = @"正在读取…";
        __weak typeof(self) weakSelf = self;
        [LHSearchKit ghTextAtRawURL:self.rawURL completion:^(NSString *text, NSString *error) {
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            if (text.length) self.textView.text = text;
            else {
                self.textView.text = nil;
                UILabel *l = GHLabel(error.length ? error : @"读取失败", 12, UIFontWeightRegular, [LHTheme textFaint]);
                l.numberOfLines = 0;
                CGRect col = [LHUIStyle tableFrameIn:self.view.bounds cellInset:16];
                l.frame = CGRectMake(col.origin.x + 16, 20, col.size.width - 32, 60);
                [self.view addSubview:l];
            }
        }];
    }
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    // 代码预览也不再横跨整块 iPad 屏，收成居中的阅读列
    self.textView.frame = [LHUIStyle tableFrameIn:self.view.bounds cellInset:16];
}

- (void)saveToDownloads {
    if (self.rawURL.length) GHDownload(self.rawURL, self.title, self.title);
}

@end
