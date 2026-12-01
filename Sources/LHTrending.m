#import "LHTrending.h"
#import "LHUI.h"

@implementation LHTrendingItem
@end

#pragma mark - 配色

/// 封面渐变：低饱和的深色双色，白字压得住；深色模式下也不刺眼
static NSArray<NSArray<UIColor *> *> *LHTrendGradients(void) {
    static NSArray *list = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        list = @[
            @[[UIColor colorWithRed:0.11 green:0.29 blue:0.74 alpha:1.0],
              [UIColor colorWithRed:0.30 green:0.53 blue:0.95 alpha:1.0]],
            @[[UIColor colorWithRed:0.04 green:0.48 blue:0.38 alpha:1.0],
              [UIColor colorWithRed:0.16 green:0.71 blue:0.55 alpha:1.0]],
            @[[UIColor colorWithRed:0.72 green:0.32 blue:0.06 alpha:1.0],
              [UIColor colorWithRed:0.92 green:0.55 blue:0.22 alpha:1.0]],
            @[[UIColor colorWithRed:0.44 green:0.16 blue:0.64 alpha:1.0],
              [UIColor colorWithRed:0.66 green:0.38 blue:0.85 alpha:1.0]],
            @[[UIColor colorWithRed:0.68 green:0.13 blue:0.32 alpha:1.0],
              [UIColor colorWithRed:0.90 green:0.36 blue:0.55 alpha:1.0]],
            @[[UIColor colorWithRed:0.21 green:0.25 blue:0.31 alpha:1.0],
              [UIColor colorWithRed:0.38 green:0.45 blue:0.53 alpha:1.0]]
        ];
    });
    return list;
}

static NSArray<NSString *> *LHPanWordPool(void) {
    return @[@"4K 电影", @"热播剧合集", @"纪录片", @"Python 教程",
             @"考研资料", @"英语学习", @"Adobe 全家桶", @"Office 2021",
             @"Kindle 电子书", @"设计素材", @"无损音乐", @"摄影后期"];
}

/// 按标题猜一个封面用的类别图标，和参考项目一样给占位封面找点辨识度
static NSString *LHTrendGlyph(NSString *text) {
    NSString *t = text.lowercaseString ?: @"";
    NSArray *pairs = @[
        @[@"电影|影视|剧|4k|1080|动画|动漫|纪录片", @"film"],
        @[@"书|kindle|pdf|epub|教程|课程|考研|学习|英语", @"book.closed"],
        @[@"音乐|无损|音频|flac|mp3|歌曲|专辑", @"music.note"],
        @[@"软件|工具|应用|adobe|office|安装|破解|插件", @"square.grid.2x2"],
        @[@"素材|设计|摄影|后期|字体|模板|壁纸", @"paintpalette"],
        @[@"游戏|switch|ps5|steam", @"gamecontroller"]
    ];
    for (NSArray *p in pairs) {
        if ([t rangeOfString:p[0] options:NSRegularExpressionSearch].location != NSNotFound) return p[1];
    }
    return @"folder";
}

static NSCache *LHTrendAvatarCache(void) {
    static NSCache *cache = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSCache new]; cache.countLimit = 120; });
    return cache;
}

static void LHTrendLoadAvatar(NSString *url, UIImageView *iv) {
    if (url.length == 0) {
        iv.image = [LHTheme symbol:@"person.crop.circle.fill" size:24 color:[LHTheme textFaint]];
        return;
    }
    UIImage *hit = [LHTrendAvatarCache() objectForKey:url];
    if (hit) { iv.image = hit; return; }
    iv.image = [LHTheme symbol:@"person.crop.circle.fill" size:24 color:[LHTheme textFaint]];
    NSURL *u = [NSURL URLWithString:url];
    if (!u) return;
    [[NSURLSession.sharedSession dataTaskWithURL:u completionHandler:^(NSData *data, NSURLResponse *resp, NSError *error) {
        if (!data.length) return;
        UIImage *img = [UIImage imageWithData:data];
        if (!img) return;
        [LHTrendAvatarCache() setObject:img forKey:url];
        dispatch_async(dispatch_get_main_queue(), ^{ iv.image = img; });
    }] resume];
}

static NSString *LHTrendShortCount(NSInteger n) {
    if (n >= 10000) return [NSString stringWithFormat:@"%.1f 万", n / 10000.0];
    if (n >= 1000) return [NSString stringWithFormat:@"%.1fk", n / 1000.0];
    return [NSString stringWithFormat:@"%ld", (long)n];
}

#pragma mark - 卡片

@interface LHTrendingCard : UIControl
@property (nonatomic, strong) CAGradientLayer *gradient;
@property (nonatomic, strong) UIView *cover;
@property (nonatomic, strong) UIView *glowTop;
@property (nonatomic, strong) UIView *glowBottom;
@property (nonatomic, strong) UIImageView *glyph;
@property (nonatomic, strong) UILabel *badge;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subLabel;
// GitHub 行
@property (nonatomic, strong) UIView *repoCard;
@property (nonatomic, strong) UIImageView *avatar;
@property (nonatomic, strong) UILabel *repoName;
@property (nonatomic, strong) UILabel *repoDesc;
@property (nonatomic, strong) UILabel *repoMeta;
@property (nonatomic, strong) UIImageView *chevron;
@property (nonatomic, assign) CGFloat coverH;
@property (nonatomic, assign) BOOL github;
- (void)applyItem:(LHTrendingItem *)item index:(NSInteger)index;
@end

@implementation LHTrendingCard

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;

    self.backgroundColor = UIColor.clearColor;

    _cover = [UIView new];
    _cover.clipsToBounds = YES;
    _cover.layer.cornerRadius = 14;
    _cover.layer.cornerCurve = kCACornerCurveContinuous;
    _cover.userInteractionEnabled = NO;
    [self addSubview:_cover];

    _gradient = [CAGradientLayer layer];
    _gradient.startPoint = CGPointMake(0, 0);
    _gradient.endPoint = CGPointMake(1, 1);
    [_cover.layer addSublayer:_gradient];

    _glowTop = [UIView new];
    _glowTop.backgroundColor = [UIColor colorWithWhite:1 alpha:0.07];
    _glowTop.userInteractionEnabled = NO;
    [_cover addSubview:_glowTop];

    _glowBottom = [UIView new];
    _glowBottom.backgroundColor = [UIColor colorWithWhite:0 alpha:0.14];
    _glowBottom.userInteractionEnabled = NO;
    [_cover addSubview:_glowBottom];

    _glyph = [[UIImageView alloc] init];
    _glyph.contentMode = UIViewContentModeScaleAspectFit;
    _glyph.tintColor = [UIColor colorWithWhite:1 alpha:0.88];
    _glyph.userInteractionEnabled = NO;
    [_cover addSubview:_glyph];

    _badge = [[UILabel alloc] init];
    _badge.textAlignment = NSTextAlignmentCenter;
    _badge.textColor = [UIColor colorWithWhite:0.14 alpha:1];
    _badge.backgroundColor = [UIColor colorWithWhite:1 alpha:0.94];
    _badge.font = [LHTheme f:9.5 w:UIFontWeightSemibold];
    _badge.layer.cornerRadius = 5;
    _badge.layer.cornerCurve = kCACornerCurveContinuous;
    _badge.clipsToBounds = YES;
    [_cover addSubview:_badge];

    _titleLabel = [[UILabel alloc] init];
    _titleLabel.numberOfLines = 2;
    _titleLabel.textColor = [LHTheme text];
    _titleLabel.font = [LHTheme f:13.5 w:UIFontWeightSemibold];
    [self addSubview:_titleLabel];

    _subLabel = [[UILabel alloc] init];
    _subLabel.numberOfLines = 1;
    _subLabel.textColor = [LHTheme textFaint];
    _subLabel.font = [LHTheme f:10.5 w:UIFontWeightRegular];
    _subLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [self addSubview:_subLabel];

    // GitHub 行：头像 + owner/repo + 简介 + 语言/star/fork，按 GitHub 列表的读法排
    _repoCard = [UIView new];
    _repoCard.backgroundColor = [LHTheme glassSurface];
    _repoCard.layer.cornerRadius = 14;
    _repoCard.layer.cornerCurve = kCACornerCurveContinuous;
    _repoCard.layer.borderWidth = 0.5;
    _repoCard.layer.borderColor = [[LHTheme line] CGColor];
    _repoCard.userInteractionEnabled = NO;
    [self addSubview:_repoCard];

    _avatar = [[UIImageView alloc] init];
    _avatar.contentMode = UIViewContentModeScaleAspectFill;
    _avatar.layer.cornerRadius = 17;
    _avatar.clipsToBounds = YES;
    _avatar.backgroundColor = [LHTheme fill];
    [_repoCard addSubview:_avatar];

    _repoName = [[UILabel alloc] init];
    _repoName.numberOfLines = 1;
    _repoName.lineBreakMode = NSLineBreakByTruncatingMiddle;
    [_repoCard addSubview:_repoName];

    _repoDesc = [[UILabel alloc] init];
    _repoDesc.numberOfLines = 2;
    _repoDesc.textColor = [LHTheme textDim];
    _repoDesc.font = [LHTheme f:11.5 w:UIFontWeightRegular];
    [_repoCard addSubview:_repoDesc];

    _repoMeta = [[UILabel alloc] init];
    _repoMeta.numberOfLines = 1;
    _repoMeta.textColor = [LHTheme textFaint];
    _repoMeta.font = [LHTheme f:10.5 w:UIFontWeightRegular];
    [_repoCard addSubview:_repoMeta];

    _chevron = [[UIImageView alloc] initWithImage:[LHTheme symbol:@"chevron.right" size:11 color:[LHTheme textFaint]]];
    [_repoCard addSubview:_chevron];

    return self;
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = highlighted ? 0.72 : 1.0;
}

- (void)applyItem:(LHTrendingItem *)item index:(NSInteger)index {
    self.github = item.kind == LHTrendingKindGithub;
    _cover.hidden = self.github;
    _titleLabel.hidden = self.github;
    _subLabel.hidden = self.github;
    _repoCard.hidden = !self.github;

    if (self.github) {
        LHGithubRepo *repo = [item.payload isKindOfClass:LHGithubRepo.class] ? item.payload : nil;
        NSString *full = repo.fullName.length ? repo.fullName : item.title;
        NSString *owner = repo.owner.length ? repo.owner : (full.length && [full containsString:@"/"] ? [full componentsSeparatedByString:@"/"][0] : @"");
        NSString *name = repo.name.length ? repo.name : (full.length && [full containsString:@"/"] ? [full componentsSeparatedByString:@"/"][1] : full);

        NSMutableAttributedString *title = [[NSMutableAttributedString alloc] init];
        if (owner.length) {
            [title appendAttributedString:[[NSAttributedString alloc] initWithString:[owner stringByAppendingString:@" / "]
                attributes:@{NSForegroundColorAttributeName: [LHTheme textDim],
                             NSFontAttributeName: [LHTheme f:13 w:UIFontWeightRegular]}]];
        }
        [title appendAttributedString:[[NSAttributedString alloc] initWithString:name ?: @""
            attributes:@{NSForegroundColorAttributeName: [LHTheme accent],
                         NSFontAttributeName: [LHTheme f:14 w:UIFontWeightSemibold]}]];
        _repoName.attributedText = title;

        NSString *desc = repo.summary.length ? repo.summary : @"作者没有写简介";
        _repoDesc.text = desc;

        NSMutableArray *bits = [NSMutableArray array];
        if (repo.language.length) [bits addObject:repo.language];
        [bits addObject:[NSString stringWithFormat:@"★ %@", LHTrendShortCount(repo.stars)]];
        if (repo.forks > 0) [bits addObject:[NSString stringWithFormat:@"⑂ %@", LHTrendShortCount(repo.forks)]];
        if (repo.updatedText.length) [bits addObject:[@"更新 " stringByAppendingString:repo.updatedText]];
        _repoMeta.text = [bits componentsJoinedByString:@"   ·   "];

        LHTrendLoadAvatar(repo.avatar, _avatar);
        self.accessibilityLabel = [NSString stringWithFormat:@"%@，%@", full ?: @"", desc];
        self.accessibilityTraits = UIAccessibilityTraitButton;
        return;
    }

    // 网盘 / 关键词卡：封面是深色渐变 + 类别图标，左下角一枚平台小胶囊
    NSArray<UIColor *> *pair = LHTrendGradients()[index % LHTrendGradients().count];
    _gradient.colors = @[(id)pair[0].CGColor, (id)pair[1].CGColor];

    BOOL keyword = item.kind == LHTrendingKindKeyword;
    NSString *icon = keyword ? @"magnifyingglass" : LHTrendGlyph(item.title);
    _glyph.image = [LHTheme symbol:icon size:44 color:[UIColor colorWithWhite:1 alpha:0.86]];

    _badge.text = item.badge.length ? item.badge : @"";
    _badge.hidden = item.badge.length == 0;
    _titleLabel.text = item.title;
    _subLabel.text = item.subtitle;

    self.accessibilityLabel = [NSString stringWithFormat:@"%@，%@", item.title ?: @"", item.subtitle ?: @""];
    self.accessibilityTraits = UIAccessibilityTraitButton;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;

    if (self.github) {
        _repoCard.frame = CGRectMake(0, 0, w, h);
        CGFloat x = 60;
        CGFloat tw = MAX(0, w - x - 30);
        _avatar.frame = CGRectMake(14, 15, 34, 34);
        _repoName.frame = CGRectMake(x, 13, tw, 20);
        _repoDesc.frame = CGRectMake(x, 35, tw, 30);
        _repoMeta.frame = CGRectMake(x, h - 25, tw, 14);
        _chevron.frame = CGRectMake(w - 22, (h - 12) / 2, 7, 12);
        return;
    }

    CGFloat ch = self.coverH;
    _cover.frame = CGRectMake(0, 0, w, ch);
    _gradient.frame = _cover.bounds;

    _glowTop.frame = CGRectMake(w * 0.52, -ch * 0.5, w * 0.86, w * 0.86);
    _glowTop.layer.cornerRadius = w * 0.43;
    _glowBottom.frame = CGRectMake(-w * 0.30, ch * 0.52, w * 0.80, w * 0.80);
    _glowBottom.layer.cornerRadius = w * 0.40;

    CGFloat gh = MIN(52, ch * 0.46);
    _glyph.frame = CGRectMake(w - gh - 16, (ch - gh) / 2 - 2, gh, gh);

    CGSize badgeSize = [_badge sizeThatFits:CGSizeMake(w - 20, 18)];
    _badge.frame = CGRectMake(8, ch - 26, MIN(w - 16, badgeSize.width + 12), 18);

    _titleLabel.frame = CGRectMake(0, ch + 8, w, 36);
    _subLabel.frame = CGRectMake(0, ch + 8 + 36 + 2, w, 14);
}

@end

#pragma mark - 容器

@interface LHTrendingView ()
@property (nonatomic, strong) UIView *header;
@property (nonatomic, strong) UIImageView *flame;
@property (nonatomic, strong) UILabel *headerTitle;
@property (nonatomic, strong) UIButton *headerAction;
@property (nonatomic, strong) NSMutableArray<LHTrendingCard *> *cards;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) UILabel *status;
@property (nonatomic, strong) UILabel *footer;
@property (nonatomic, strong) NSArray<LHTrendingItem *> *items;
@property (nonatomic, assign) NSInteger batch;
@property (nonatomic, assign) NSInteger requestID;
@property (nonatomic, assign) BOOL loading;
@property (nonatomic, assign) BOOL failed;
@end

@implementation LHTrendingView

static NSString *const LHTrendPanCache = @"lh.trend.pan.v1";
static NSString *const LHTrendGithubCache = @"lh.trend.gh.v1";
static const NSTimeInterval LHTrendCacheTTL = 600;

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;

    self.backgroundColor = UIColor.clearColor;
    self.showsVerticalScrollIndicator = NO;
    self.alwaysBounceVertical = YES;
    self.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _days = 7;
    _cards = [NSMutableArray array];

    _header = [UIView new];
    [self addSubview:_header];

    _flame = [[UIImageView alloc] initWithImage:[LHTheme symbol:@"flame.fill" size:13 color:[LHTheme accent]]];
    _flame.contentMode = UIViewContentModeScaleAspectFit;
    [_header addSubview:_flame];

    _headerTitle = [LHTheme label:@"" font:[LHTheme f:16.5 w:UIFontWeightBold] color:[LHTheme text]];
    [_header addSubview:_headerTitle];

    _headerAction = [UIButton buttonWithType:UIButtonTypeSystem];
    _headerAction.titleLabel.font = [LHTheme f:12 w:UIFontWeightMedium];
    [_headerAction setTitleColor:[LHTheme textDim] forState:UIControlStateNormal];
    [_headerAction addTarget:self action:@selector(actionTapped) forControlEvents:UIControlEventTouchUpInside];
    [_header addSubview:_headerAction];

    _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    _spinner.color = [LHTheme accent];
    _spinner.hidesWhenStopped = YES;
    [self addSubview:_spinner];

    _status = [LHTheme label:@"" font:[LHTheme f:11.5 w:UIFontWeightRegular] color:[LHTheme textFaint]];
    _status.textAlignment = NSTextAlignmentCenter;
    _status.numberOfLines = 2;
    [self addSubview:_status];

    _footer = [LHTheme label:@"" font:[LHTheme f:10 w:UIFontWeightRegular] color:[LHTheme textFaint]];
    _footer.textAlignment = NSTextAlignmentCenter;
    _footer.numberOfLines = 2;
    [self addSubview:_footer];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(appearanceChanged)
                                                 name:LHAppearanceDidChangeNotification
                                               object:nil];
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)appearanceChanged {
    self.headerTitle.textColor = [LHTheme text];
    [self.headerAction setTitleColor:[LHTheme textDim] forState:UIControlStateNormal];
    self.status.textColor = [LHTheme textFaint];
    self.footer.textColor = [LHTheme textFaint];
    for (LHTrendingCard *c in self.cards) {
        c.titleLabel.textColor = [LHTheme text];
        c.subLabel.textColor = [LHTheme textFaint];
    }
    [self setNeedsLayout];
}

#pragma mark 对外

- (void)setGithubMode:(BOOL)githubMode {
    _githubMode = githubMode;
    self.headerTitle.text = githubMode ? @"热门 Star" : @"热门推荐";
    [self refreshActionTitle];
}

- (void)reload {
    self.requestID += 1;
    NSInteger rid = self.requestID;
    self.failed = NO;
    self.footer.text = @"";
    [self refreshActionTitle];

    NSArray *cached = [self cachedItemsForCurrentTab];
    if (cached.count) {
        [self renderItems:cached];
        return;
    }
    [self showLoading];
    if (self.githubMode) [self loadGithub:rid];
    else [self loadPan:rid];
}

- (NSUInteger)itemCount {
    return self.items.count;
}

- (void)reloadIfNeeded {
    if (self.items.count == 0 && !self.loading) [self reload];
}

- (void)refreshActionTitle {
    if (self.githubMode) {
        NSString *t = self.days >= 30 ? @"近 30 天" : @"近 7 天";
        [self.headerAction setTitle:[NSString stringWithFormat:@"%@  ›", t] forState:UIControlStateNormal];
    } else {
        [self.headerAction setTitle:@"换一批  ↻" forState:UIControlStateNormal];
    }
}

- (void)actionTapped {
    if (self.failed) {
        self.failed = NO;
        [self reload];
        return;
    }
    if (self.githubMode) {
        self.days = self.days >= 30 ? 7 : 30;
    } else {
        self.batch += 1;
    }
    [LHTools haptic];
    [self reload];
}

#pragma mark 网盘热门

- (NSArray<NSString *> *)wordsForBatch:(NSInteger)batch {
    NSArray *pool = LHPanWordPool();
    NSInteger start = (batch * 6) % pool.count;
    NSMutableArray *words = [NSMutableArray array];
    for (NSInteger i = 0; i < 6; i++) {
        [words addObject:pool[(start + i) % pool.count]];
    }
    return words;
}

- (void)loadPan:(NSInteger)rid {
    NSArray<NSString *> *words = [self wordsForBatch:self.batch];
    NSMutableArray *slots = [NSMutableArray array];
    for (NSInteger i = 0; i < words.count; i++) [slots addObject:NSNull.null];

    dispatch_group_t group = dispatch_group_create();
    dispatch_semaphore_t gate = dispatch_semaphore_create(3);
    __block BOOL finished = NO;

    void (^finish)(void) = ^{
        if (finished) return;
        finished = YES;
        if (rid != self.requestID) return;
        NSMutableArray<LHTrendingItem *> *items = [NSMutableArray array];
        for (NSInteger i = 0; i < slots.count; i++) {
            id slot = slots[i];
            if ([slot isKindOfClass:LHSearchLink.class]) {
                [items addObject:[self itemFromLink:slot]];
            } else {
                [items addObject:[self keywordItem:words[i]]];
            }
        }
        BOOL anyReal = NO;
        for (LHTrendingItem *it in items) if (it.kind == LHTrendingKindPan) anyReal = YES;
        // 全是关键词兜底卡就不写缓存，下次进来重试真实结果
        if (anyReal) [self cacheItems:items];
        [self renderItems:items];
    };

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(8 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ finish(); });

    for (NSInteger i = 0; i < words.count; i++) {
        NSString *word = words[i];
        dispatch_group_enter(group);
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            dispatch_semaphore_wait(gate, DISPATCH_TIME_FOREVER);
            [LHSearchKit searchPan:word completion:^(NSArray<LHSearchLink *> *links, NSString *error) {
                LHSearchLink *hit = nil;
                for (LHSearchLink *l in links) {
                    if (l.title.length && l.url.length) { hit = l; break; }
                }
                if (hit) slots[i] = hit;
                dispatch_semaphore_signal(gate);
                dispatch_group_leave(group);
            }];
        });
    }

    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        finish();
    });
}

- (LHTrendingItem *)itemFromLink:(LHSearchLink *)link {
    LHTrendingItem *it = [LHTrendingItem new];
    it.kind = LHTrendingKindPan;
    it.title = link.title;
    it.badge = link.platformName.length ? link.platformName : @"网盘";
    it.subtitle = link.detail.length ? link.detail : @"点开进分享目录挑文件";
    it.mark = [self markForText:link.title];
    it.payload = link;
    return it;
}

- (LHTrendingItem *)keywordItem:(NSString *)word {
    LHTrendingItem *it = [LHTrendingItem new];
    it.kind = LHTrendingKindKeyword;
    it.title = word;
    it.badge = @"热门搜索";
    it.subtitle = @"点一下搜这个词";
    it.mark = [self markForText:word];
    it.payload = word;
    return it;
}

#pragma mark GitHub 热门

- (void)loadGithub:(NSInteger)rid {
    __weak typeof(self) weakSelf = self;
    [LHSearchKit trendingGithubSinceDays:self.days completion:^(NSArray<LHGithubRepo *> *repos, NSString *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || rid != self.requestID) return;

        if (repos.count) {
            NSMutableArray *items = [NSMutableArray array];
            for (LHGithubRepo *r in repos) [items addObject:[self itemFromRepo:r]];
            [self cacheItems:items];
            [self renderItems:items];
            return;
        }

        NSArray *stale = [self cachedItemsForCurrentTabAllowStale:YES];
        if (stale.count) {
            [self renderItems:stale];
            self.footer.text = [NSString stringWithFormat:@"%@，下面是上次取到的榜单", error ?: @"网络不通"];
            [self setNeedsLayout];
            return;
        }
        [self showError:error ?: @"热门项目暂时取不到"];
    }];
}

- (LHTrendingItem *)itemFromRepo:(LHGithubRepo *)repo {
    LHTrendingItem *it = [LHTrendingItem new];
    it.kind = LHTrendingKindGithub;
    it.title = repo.fullName;
    it.badge = repo.language.length ? repo.language : @"GitHub";
    double stars = (double)repo.stars;
    NSString *starText = stars >= 10000 ? [NSString stringWithFormat:@"%.1f 万", stars / 10000.0]
                                        : [NSString stringWithFormat:@"%ld", (long)repo.stars];
    it.subtitle = [NSString stringWithFormat:@"★ %@ · %@", starText,
                   repo.summary.length ? repo.summary : @"作者没写简介"];
    it.mark = [self markForText:repo.name];
    it.payload = repo;
    return it;
}

- (NSString *)markForText:(NSString *)text {
    NSString *t = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (t.length == 0) return @"·";
    NSString *first = [t substringToIndex:1];
    // 英文取前两个字母，中文取一个字
    unichar c = [first characterAtIndex:0];
    if (c < 128) {
        NSMutableString *s = [NSMutableString string];
        for (NSInteger i = 0; i < t.length && s.length < 2; i++) {
            unichar u = [t characterAtIndex:i];
            if (u >= 'a' && u <= 'z') [s appendFormat:@"%C", (unichar)(u - 32)];
            else if ((u >= 'A' && u <= 'Z') || (u >= '0' && u <= '9')) [s appendFormat:@"%C", u];
        }
        return s.length ? s : first.uppercaseString;
    }
    return first;
}

#pragma mark 渲染

- (void)showLoading {
    self.loading = YES;
    self.status.text = self.githubMode ? @"正在取近期热门项目…" : @"正在整理热门推荐…";
    self.status.hidden = NO;
    [self.spinner startAnimating];
    for (LHTrendingCard *c in self.cards) c.hidden = YES;
    [self setNeedsLayout];
}

- (void)showError:(NSString *)message {
    self.loading = NO;
    self.failed = YES;
    [self.headerAction setTitle:@"重试  ↻" forState:UIControlStateNormal];
    self.status.text = message;
    self.status.hidden = NO;
    [self.spinner stopAnimating];
    for (LHTrendingCard *c in self.cards) c.hidden = YES;
    [self setNeedsLayout];
}

- (void)renderItems:(NSArray<LHTrendingItem *> *)items {
    self.loading = NO;
    self.failed = NO;
    self.items = items;
    [self.spinner stopAnimating];
    self.status.hidden = YES;

    for (LHTrendingCard *c in self.cards) [c removeFromSuperview];
    [self.cards removeAllObjects];

    for (NSInteger i = 0; i < items.count; i++) {
        LHTrendingCard *card = [[LHTrendingCard alloc] initWithFrame:CGRectZero];
        [card applyItem:items[i] index:i];
        card.tag = i;
        [card addTarget:self action:@selector(cardTapped:) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:card];
        [self.cards addObject:card];
    }

    self.footer.text = self.githubMode
        ? [NSString stringWithFormat:@"GitHub 近 %ld 天新建项目，按 star 排序", (long)(self.days >= 30 ? 30 : 7)]
        : @"公开索引实时搜索，点开进分享目录挑文件";
    self.contentOffset = CGPointMake(0, -self.contentInset.top);
    [self setNeedsLayout];
}

- (void)cardTapped:(LHTrendingCard *)sender {
    NSInteger idx = sender.tag;
    if (idx < 0 || idx >= (NSInteger)self.items.count) return;
    if (self.onSelect) self.onSelect(self.items[idx]);
}

#pragma mark 缓存

- (NSString *)cacheKey {
    if (self.githubMode) {
        return [NSString stringWithFormat:@"%@.%ld", LHTrendGithubCache, (long)(self.days >= 30 ? 30 : 7)];
    }
    return [NSString stringWithFormat:@"%@.%ld", LHTrendPanCache, (long)(self.batch % 2)];
}

- (void)cacheItems:(NSArray<LHTrendingItem *> *)items {
    NSMutableArray *raw = [NSMutableArray array];
    for (LHTrendingItem *it in items) {
        NSMutableDictionary *d = [NSMutableDictionary dictionary];
        d[@"kind"] = @(it.kind);
        if (it.title) d[@"title"] = it.title;
        if (it.subtitle) d[@"subtitle"] = it.subtitle;
        if (it.badge) d[@"badge"] = it.badge;
        if (it.mark) d[@"mark"] = it.mark;
        if ([it.payload isKindOfClass:LHSearchLink.class]) {
            LHSearchLink *l = it.payload;
            if (l.url) d[@"url"] = l.url;
            if (l.password) d[@"pwd"] = l.password;
            if (l.platform) d[@"platform"] = l.platform;
            if (l.platformName) d[@"platformName"] = l.platformName;
            if (l.detail) d[@"detail"] = l.detail;
            if (l.source) d[@"source"] = l.source;
            d[@"size"] = @(l.size);
        } else if ([it.payload isKindOfClass:LHGithubRepo.class]) {
            LHGithubRepo *r = it.payload;
            if (r.fullName) d[@"fullName"] = r.fullName;
            if (r.name) d[@"name"] = r.name;
            if (r.owner) d[@"owner"] = r.owner;
            if (r.summary) d[@"summary"] = r.summary;
            if (r.language) d[@"language"] = r.language;
            if (r.avatar) d[@"avatar"] = r.avatar;
            if (r.htmlURL) d[@"htmlURL"] = r.htmlURL;
            if (r.defaultBranch) d[@"defaultBranch"] = r.defaultBranch;
            d[@"stars"] = @(r.stars);
            d[@"forks"] = @(r.forks);
        }
        [raw addObject:d];
    }
    NSDictionary *box = @{@"time": @([[NSDate date] timeIntervalSince1970]), @"items": raw};
    [[NSUserDefaults standardUserDefaults] setObject:box forKey:[self cacheKey]];
}

- (NSArray<LHTrendingItem *> *)cachedItemsForCurrentTab {
    return [self cachedItemsForCurrentTabAllowStale:NO];
}

- (NSArray<LHTrendingItem *> *)cachedItemsForCurrentTabAllowStale:(BOOL)allowStale {
    NSDictionary *box = [[NSUserDefaults standardUserDefaults] dictionaryForKey:[self cacheKey]];
    if (![box isKindOfClass:NSDictionary.class]) return @[];
    NSTimeInterval time = [box[@"time"] doubleValue];
    if (!allowStale && fabs([[NSDate date] timeIntervalSince1970] - time) > LHTrendCacheTTL) return @[];
    NSArray *raw = box[@"items"];
    if (![raw isKindOfClass:NSArray.class] || raw.count == 0) return @[];

    NSMutableArray *items = [NSMutableArray array];
    for (NSDictionary *d in raw) {
        if (![d isKindOfClass:NSDictionary.class]) continue;
        LHTrendingItem *it = [LHTrendingItem new];
        it.kind = [d[@"kind"] integerValue];
        it.title = d[@"title"] ?: @"";
        it.subtitle = d[@"subtitle"] ?: @"";
        it.badge = d[@"badge"] ?: @"";
        it.mark = d[@"mark"] ?: @"";
        if (it.kind == LHTrendingKindPan) {
            LHSearchLink *l = [LHSearchLink new];
            l.title = it.title;
            l.url = d[@"url"] ?: @"";
            l.password = d[@"pwd"] ?: @"";
            l.platform = d[@"platform"] ?: @"other";
            l.platformName = d[@"platformName"] ?: @"网盘";
            l.detail = d[@"detail"] ?: @"";
            l.source = d[@"source"] ?: @"";
            l.size = [d[@"size"] longLongValue];
            it.payload = l;
        } else if (it.kind == LHTrendingKindGithub) {
            LHGithubRepo *r = [LHGithubRepo new];
            r.fullName = d[@"fullName"] ?: it.title;
            r.name = d[@"name"] ?: it.title;
            r.owner = d[@"owner"] ?: @"";
            r.summary = d[@"summary"] ?: @"";
            r.language = d[@"language"] ?: @"";
            r.avatar = d[@"avatar"] ?: @"";
            r.htmlURL = d[@"htmlURL"] ?: @"";
            r.defaultBranch = d[@"defaultBranch"] ?: @"main";
            r.stars = [d[@"stars"] integerValue];
            r.forks = [d[@"forks"] integerValue];
            it.payload = r;
        } else {
            it.payload = it.title;
        }
        [items addObject:it];
    }
    return items;
}

#pragma mark 布局

- (void)layoutSubviews {
    [super layoutSubviews];

    CGFloat w = self.bounds.size.width;
    if (w < 60) return;

    self.header.frame = CGRectMake(0, 0, w, 30);
    self.flame.frame = CGRectMake(0, 8, 15, 15);
    self.headerTitle.frame = CGRectMake(20, 0, w - 110, 30);

    CGSize actionSize = [self.headerAction.titleLabel sizeThatFits:CGSizeMake(120, 24)];
    CGFloat actionW = MAX(64, actionSize.width + 8);
    self.headerAction.frame = CGRectMake(w - actionW, 3, actionW, 24);

    self.spinner.center = CGPointMake(w / 2, 78);
    self.status.frame = CGRectMake(16, 98, w - 32, 36);

    CGFloat y = 38;

    if (self.githubMode) {
        // GitHub 用一个通栏列表，和 GitHub 自己的搜索结果一个读法
        CGFloat rowH = 96;
        for (NSInteger i = 0; i < self.cards.count; i++) {
            LHTrendingCard *card = self.cards[i];
            card.frame = CGRectMake(0, y, w, rowH);
            y += rowH + 10;
            card.hidden = self.loading;
        }
    } else {
        CGFloat gap = 10;
        CGFloat colW = (w - gap) / 2.0;
        CGFloat coverH = MIN(150, MAX(96, colW * 0.70));
        CGFloat cardH = coverH + 68;
        for (NSInteger i = 0; i < self.cards.count; i++) {
            LHTrendingCard *card = self.cards[i];
            card.coverH = coverH;
            CGFloat x = (i % 2 == 0) ? 0 : (colW + gap);
            card.frame = CGRectMake(x, y, colW, cardH);
            if (i % 2 == 1) y += cardH + 14;
            card.hidden = self.loading;
        }
        if (self.cards.count % 2 == 1) y += cardH + 14;
    }

    if (y > 38 && self.cards.count) y += 2;
    self.footer.frame = CGRectMake(8, y + 6, w - 16, 28);

    CGFloat height = MAX(y + 40, 200);
    self.contentSize = CGSizeMake(w, height);
}

@end
