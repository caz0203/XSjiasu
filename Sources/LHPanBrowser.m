//
//  LHPanBrowser.m
//  文件下载助手 — 网盘目录浏览器
//
//  逐层进入文件夹，勾选或单点下载某个文件；文件夹层级用导航栈表达，
//  返回即回上一层，路径与文件数常驻标题与底部状态条。
//

#import "LHUI.h"
#import "LHPanKit.h"
#import "LHPanLogin.h"
#import "LHPanCenter.h"
#import "LHLog.h"

#pragma mark - 排序

typedef NS_ENUM(NSInteger, LHPanSortField) {
    LHPanSortFieldName = 0,      // 名称（自然序，2 排在 10 前面）
    LHPanSortFieldSize,          // 大小
    LHPanSortFieldModified,      // 修改时间
    LHPanSortFieldKind,          // 类型（扩展名）
};

static NSString *const LHPanSortFieldKey = @"lh.pan.sort.field";
static NSString *const LHPanSortDescKey = @"lh.pan.sort.descending";
static NSString *const LHPanSortFolderFirstKey = @"lh.pan.sort.folderFirst";

static NSString *LHPanSortFieldText(LHPanSortField field) {
    switch (field) {
        case LHPanSortFieldSize: return @"大小";
        case LHPanSortFieldModified: return @"修改时间";
        case LHPanSortFieldKind: return @"类型";
        default: return @"名称";
    }
}

/// 各平台的时间字段名不一样，值也可能是秒、毫秒、ISO 串或 14 位数字。
/// 统一折成 Unix 时间戳，取不到就返回 0。
static NSTimeInterval LHPanTimeValue(id v) {
    if ([v isKindOfClass:NSNumber.class]) {
        double d = [v doubleValue];
        if (d > 1e12) d /= 1000.0;
        return d > 1e8 ? d : 0;
    }
    if (![v isKindOfClass:NSString.class]) return 0;
    NSString *s = [(NSString *)v stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if (s.length == 0) return 0;

    BOOL numeric = [s rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location == NSNotFound;
    if (numeric) {
        if (s.length == 14) {   // 20240318210411
            static NSDateFormatter *compact = nil;
            static dispatch_once_t once;
            dispatch_once(&once, ^{
                compact = [NSDateFormatter new];
                compact.dateFormat = @"yyyyMMddHHmmss";
                compact.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
                compact.timeZone = [NSTimeZone timeZoneWithAbbreviation:@"GMT+8"];
            });
            NSDate *d = [compact dateFromString:s];
            if (d) return d.timeIntervalSince1970;
        }
        double d = s.doubleValue;
        if (d > 1e12) d /= 1000.0;
        return d > 1e8 ? d : 0;
    }

    static NSISO8601DateFormatter *iso = nil;
    static NSDateFormatter *plain = nil;
    static dispatch_once_t once2;
    dispatch_once(&once2, ^{
        iso = [NSISO8601DateFormatter new];
        iso.formatOptions = NSISO8601DateFormatWithInternetDateTime | NSISO8601DateFormatWithFractionalSeconds;
        plain = [NSDateFormatter new];
        plain.dateFormat = @"yyyy-MM-dd HH:mm:ss";
        plain.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    });
    NSDate *d = [iso dateFromString:s];
    if (!d) {
        iso.formatOptions = NSISO8601DateFormatWithInternetDateTime;
        d = [iso dateFromString:s];
    }
    if (!d) d = [plain dateFromString:s];
    return d ? d.timeIntervalSince1970 : 0;
}

static NSTimeInterval LHPanEntryTime(LHPanEntry *e) {
    static NSArray<NSString *> *keys = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        keys = @[@"modified_time", @"modifiedTime", @"updated_at", @"updateAt", @"UpdateAt",
                 @"update_time", @"updateTime", @"updatetime", @"server_mtime", @"client_mtime",
                 @"mtime", @"lastOpTime", @"lastopTime", @"udTime", @"ctTime",
                 @"created_at", @"createTime", @"ctime", @"photo_time"];
    });
    NSDictionary *raw = e.raw;
    if (![raw isKindOfClass:NSDictionary.class]) return 0;
    for (NSString *k in keys) {
        id v = raw[k];
        if (v) {
            NSTimeInterval t = LHPanTimeValue(v);
            if (t > 0) return t;
        }
    }
    // 大小写不敏感兜底：不同平台同一字段的写法会变
    for (NSString *k in raw) {
        if (![k isKindOfClass:NSString.class]) continue;
        NSString *low = k.lowercaseString;
        if (![low containsString:@"time"] && ![low containsString:@"date"] && ![low containsString:@"mtime"]) continue;
        NSTimeInterval t = LHPanTimeValue(raw[k]);
        if (t > 0) return t;
    }
    return 0;
}

#pragma mark - 单元格

@interface LHPanFileCell : UITableViewCell

@property (nonatomic, strong) UIView *card;
@property (nonatomic, strong) UIImageView *icon;
@property (nonatomic, strong) UILabel *name;
@property (nonatomic, strong) UILabel *detail;
@property (nonatomic, strong) UIButton *action;
@property (nonatomic, strong) UIImageView *check;
@property (nonatomic, copy) void (^onAction)(void);

- (void)configure:(LHPanEntry *)entry selecting:(BOOL)selecting selected:(BOOL)selected;

@end

@implementation LHPanFileCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
        self.backgroundColor = UIColor.clearColor;
        self.selectionStyle = UITableViewCellSelectionStyleNone;

        _card = [LHTheme glassCell];
        _card.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:_card];

        _icon = [[UIImageView alloc] init];
        _icon.contentMode = UIViewContentModeScaleAspectFit;
        _icon.translatesAutoresizingMaskIntoConstraints = NO;
        [_card addSubview:_icon];

        _name = [LHTheme label:@"" font:[LHTheme f:14.5 w:UIFontWeightMedium] color:[LHTheme text]];
        _name.lineBreakMode = NSLineBreakByTruncatingMiddle;
        _name.translatesAutoresizingMaskIntoConstraints = NO;
        [_card addSubview:_name];

        _detail = [LHTheme label:@"" font:[LHTheme f:11.5 w:UIFontWeightRegular] color:[LHTheme textFaint]];
        _detail.translatesAutoresizingMaskIntoConstraints = NO;
        [_card addSubview:_detail];

        _action = [UIButton buttonWithType:UIButtonTypeSystem];
        _action.translatesAutoresizingMaskIntoConstraints = NO;
        [_action addTarget:self action:@selector(actionTapped) forControlEvents:UIControlEventTouchUpInside];
        [_card addSubview:_action];

        _check = [[UIImageView alloc] init];
        _check.contentMode = UIViewContentModeScaleAspectFit;
        _check.hidden = YES;
        _check.translatesAutoresizingMaskIntoConstraints = NO;
        [_card addSubview:_check];

        [NSLayoutConstraint activateConstraints:@[
            [_card.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:12],
            [_card.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-12],
            [_card.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:4],
            [_card.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-4],

            [_icon.leadingAnchor constraintEqualToAnchor:_card.leadingAnchor constant:14],
            [_icon.centerYAnchor constraintEqualToAnchor:_card.centerYAnchor],
            [_icon.widthAnchor constraintEqualToConstant:26],
            [_icon.heightAnchor constraintEqualToConstant:26],

            [_name.leadingAnchor constraintEqualToAnchor:_icon.trailingAnchor constant:11],
            [_name.topAnchor constraintEqualToAnchor:_card.topAnchor constant:12],
            [_name.trailingAnchor constraintLessThanOrEqualToAnchor:_action.leadingAnchor constant:-10],

            [_detail.leadingAnchor constraintEqualToAnchor:_name.leadingAnchor],
            [_detail.topAnchor constraintEqualToAnchor:_name.bottomAnchor constant:3],
            [_detail.trailingAnchor constraintLessThanOrEqualToAnchor:_action.leadingAnchor constant:-10],

            [_action.trailingAnchor constraintEqualToAnchor:_card.trailingAnchor constant:-12],
            [_action.centerYAnchor constraintEqualToAnchor:_card.centerYAnchor],
            [_action.widthAnchor constraintEqualToConstant:34],
            [_action.heightAnchor constraintEqualToConstant:34],

            [_check.trailingAnchor constraintEqualToAnchor:_card.trailingAnchor constant:-16],
            [_check.centerYAnchor constraintEqualToAnchor:_card.centerYAnchor],
            [_check.widthAnchor constraintEqualToConstant:22],
            [_check.heightAnchor constraintEqualToConstant:22]
        ]];
    }
    return self;
}

- (void)configure:(LHPanEntry *)entry selecting:(BOOL)selecting selected:(BOOL)selected {
    self.name.text = entry.name.length ? entry.name : @"未命名";
    self.detail.text = entry.detail ?: @"";

    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightRegular];
    if (entry.folder) {
        self.icon.image = [[UIImage systemImageNamed:@"folder.fill" withConfiguration:cfg]
                           imageWithTintColor:[LHTheme accent] renderingMode:UIImageRenderingModeAlwaysOriginal];
    } else {
        NSString *sym = @"doc.fill";
        NSString *lower = entry.name.lowercaseString;
        if ([lower hasSuffix:@".mp4"] || [lower hasSuffix:@".mkv"] || [lower hasSuffix:@".mov"] || [lower hasSuffix:@".avi"]) sym = @"play.rectangle.fill";
        else if ([lower hasSuffix:@".mp3"] || [lower hasSuffix:@".flac"] || [lower hasSuffix:@".m4a"]) sym = @"music.note";
        else if ([lower hasSuffix:@".zip"] || [lower hasSuffix:@".rar"] || [lower hasSuffix:@".7z"] || [lower hasSuffix:@".tar"] || [lower hasSuffix:@".gz"]) sym = @"archivebox.fill";
        else if ([lower hasSuffix:@".jpg"] || [lower hasSuffix:@".png"] || [lower hasSuffix:@".heic"] || [lower hasSuffix:@".webp"]) sym = @"photo.fill";
        else if ([lower hasSuffix:@".pdf"]) sym = @"doc.richtext.fill";
        else if ([lower hasSuffix:@".ipa"] || [lower hasSuffix:@".apk"] || [lower hasSuffix:@".dmg"] || [lower hasSuffix:@".exe"]) sym = @"shippingbox.fill";
        self.icon.image = [[UIImage systemImageNamed:sym withConfiguration:cfg]
                           imageWithTintColor:[LHTheme textDim] renderingMode:UIImageRenderingModeAlwaysOriginal];
    }

    self.check.hidden = !selecting;
    self.action.hidden = selecting;

    if (selecting) {
        NSString *sym = selected ? @"checkmark.circle.fill" : @"circle";
        UIColor *c = selected ? [LHTheme accent] : [LHTheme textFaint];
        self.check.image = [[UIImage systemImageNamed:sym withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:20]]
                            imageWithTintColor:c renderingMode:UIImageRenderingModeAlwaysOriginal];
        self.card.backgroundColor = selected ? [[LHTheme accent] colorWithAlphaComponent:0.10] : [LHTheme glassSurface];
    } else {
        self.card.backgroundColor = [LHTheme glassSurface];
        BOOL folder = entry.folder;
        [self.action setImage:[LHTheme symbol:folder ? @"chevron.right" : @"arrow.down"
                                        size:13
                                       color:folder ? [LHTheme textFaint] : [LHTheme accent]]
                     forState:UIControlStateNormal];
        self.action.backgroundColor = folder ? [[LHTheme textFaint] colorWithAlphaComponent:0.10]
                                             : [[LHTheme accent] colorWithAlphaComponent:0.15];
        self.action.layer.cornerRadius = 17;
        self.action.layer.cornerCurve = kCACornerCurveContinuous;
    }
}

- (void)actionTapped {
    if (self.onAction) self.onAction();
}

- (void)prepareForReuse {
    [super prepareForReuse];
    self.onAction = nil;
    self.check.hidden = YES;
    self.action.hidden = NO;
}

@end

#pragma mark - 浏览器

@interface LHPanBrowserController () <UITableViewDataSource, UITableViewDelegate>

@property (nonatomic, strong) LHPanSession *session;
@property (nonatomic, strong) LHPanProvider *provider;
@property (nonatomic, strong) NSString *folderId;
@property (nonatomic, copy) NSString *folderPath;      // 相对分享根的路径，根为 @""
@property (nonatomic, copy) NSString *shareTitle;
@property (nonatomic, strong) NSMutableArray<LHPanEntry *> *entries;
@property (nonatomic, strong) NSMutableSet<NSString *> *selectedIds;

@property (nonatomic, strong) UITableView *table;
@property (nonatomic, strong) UIView *stateBox;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) UILabel *stateTitle;
@property (nonatomic, strong) UILabel *stateSub;
@property (nonatomic, strong) UIButton *retryButton;

@property (nonatomic, strong) UIView *bottomBar;
@property (nonatomic, strong) UILabel *bottomInfo;
@property (nonatomic, strong) UIButton *downloadButton;
@property (nonatomic, strong) UIBarButtonItem *selectItem;
@property (nonatomic, strong) UIBarButtonItem *bookmarkItem;
@property (nonatomic, strong) UIBarButtonItem *sortItem;

@property (nonatomic, strong) UIView *sortBar;
@property (nonatomic, strong) UIView *loginBar;
@property (nonatomic, strong) NSLayoutConstraint *loginBarHeight;
@property (nonatomic, strong) UILabel *sortLabel;
@property (nonatomic, strong) UILabel *sortCount;
@property (nonatomic, assign) LHPanSortField sortField;
@property (nonatomic, assign) BOOL sortDescending;
@property (nonatomic, assign) BOOL folderFirst;

@property (nonatomic, assign) BOOL selecting;
@property (nonatomic, assign) BOOL loading;
@property (nonatomic, assign) BOOL loadedOnce;
@property (nonatomic, assign) BOOL needsLogin;
@property (nonatomic, assign) NSInteger pendingLinks;
@property (nonatomic, strong) NSMutableArray<NSString *> *failedNames;

@end

@implementation LHPanBrowserController

- (instancetype)initWithSession:(LHPanSession *)session folderId:(NSString *)folderId title:(NSString *)title {
    return [self initWithSession:session folderId:folderId title:title path:nil];
}

- (instancetype)initWithSession:(LHPanSession *)session
                       folderId:(NSString *)folderId
                          title:(NSString *)title
                           path:(NSString *)path {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _session = session;
        _provider = [LHPanKit providerForURL:session.sourceURL];
        // 根 ID 交给各平台自己解释：迅雷的根是空字符串，阿里是 root，
        // 123/夸克是 0。之前兜底成 "0"，迅雷会把根当成 parent_id=0 的子目录，
        // 列出来的内容自然不全。
        _folderId = folderId.length ? folderId : (session.rootId ?: @"");
        _folderPath = [path stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
        while ([_folderPath hasPrefix:@"/"]) _folderPath = [_folderPath substringFromIndex:1];
        _shareTitle = session.title;
        _entries = [NSMutableArray array];
        _selectedIds = [NSMutableSet set];
        _failedNames = [NSMutableArray array];
        self.title = title.length ? title : session.title;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.clearColor;

    UIView *bg = [LHUIStyle backdrop];
    bg.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:bg];
    [NSLayoutConstraint activateConstraints:@[
        [bg.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [bg.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [bg.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [bg.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];

    [self loadSortPreference];
    [self buildSortBar];

    [self buildLoginBar];

    self.table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.table.backgroundColor = UIColor.clearColor;
    self.table.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.table.rowHeight = 74;
    self.table.dataSource = self;
    self.table.delegate = self;
    self.table.contentInset = UIEdgeInsetsMake(6, 0, 88, 0);
    self.table.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.table];

    UIRefreshControl *rc = [UIRefreshControl new];
    [rc addTarget:self action:@selector(reload) forControlEvents:UIControlEventValueChanged];
    self.table.refreshControl = rc;

    [NSLayoutConstraint activateConstraints:@[
        [self.table.topAnchor constraintEqualToAnchor:self.loginBar.bottomAnchor],
        [self.table.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];
    // 目录列表与排序条收在同一条居中列里，iPad 上不会横跨整屏。
    // 单元格自带 12 的内边距，表格本身按整屏铺，卡片左右才落在 12 上。
    [LHUIStyle pinColumn:self.table to:self.view inset:0 maxWidth:[LHUIStyle contentMaxWidth] + 24];

    [self buildStateBox];
    [self buildBottomBar];

    self.selectItem = [[UIBarButtonItem alloc] initWithTitle:@"选择" style:UIBarButtonItemStylePlain target:self action:@selector(toggleSelecting)];
    self.bookmarkItem = [[UIBarButtonItem alloc] initWithImage:nil style:UIBarButtonItemStylePlain target:self action:@selector(bookmarkTapped)];
    self.sortItem = [[UIBarButtonItem alloc] initWithImage:[LHTheme symbol:@"arrow.up.arrow.down" size:17 color:[LHTheme textDim]]
                                                     style:UIBarButtonItemStylePlain
                                                    target:self
                                                    action:@selector(sortBarTapped)];
    self.sortItem.accessibilityLabel = @"排序";
    self.navigationItem.rightBarButtonItems = @[self.bookmarkItem, self.sortItem, self.selectItem];
    [self updateBookmarkItem];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(bookmarkChanged:)
                                                 name:LHPanBookmarksDidChangeNotification
                                               object:nil];

    [self loadFolder];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshLoginBar];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)buildStateBox {
    UIView *box = [UIView new];
    box.translatesAutoresizingMaskIntoConstraints = NO;
    box.hidden = YES;
    [self.view addSubview:box];
    self.stateBox = box;

    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.spinner.color = [LHTheme textFaint];
    self.spinner.translatesAutoresizingMaskIntoConstraints = NO;
    [box addSubview:self.spinner];

    self.stateTitle = [LHTheme label:@"" font:[LHTheme f:15 w:UIFontWeightSemibold] color:[LHTheme text]];
    self.stateTitle.textAlignment = NSTextAlignmentCenter;
    self.stateTitle.numberOfLines = 0;
    self.stateTitle.translatesAutoresizingMaskIntoConstraints = NO;
    [box addSubview:self.stateTitle];

    self.stateSub = [LHTheme label:@"" font:[LHTheme f:12 w:UIFontWeightRegular] color:[LHTheme textFaint]];
    self.stateSub.textAlignment = NSTextAlignmentCenter;
    self.stateSub.numberOfLines = 0;
    self.stateSub.translatesAutoresizingMaskIntoConstraints = NO;
    [box addSubview:self.stateSub];

    self.retryButton = [LHTheme ghostButton:@"重试" symbol:@"arrow.clockwise"];
    self.retryButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.retryButton addTarget:self action:@selector(retryTapped) forControlEvents:UIControlEventTouchUpInside];
    [box addSubview:self.retryButton];

    [NSLayoutConstraint activateConstraints:@[
        [box.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [box.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor constant:-40],
        [box.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:36],
        [box.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-36],

        [self.spinner.centerXAnchor constraintEqualToAnchor:box.centerXAnchor],
        [self.spinner.topAnchor constraintEqualToAnchor:box.topAnchor],

        [self.stateTitle.topAnchor constraintEqualToAnchor:self.spinner.bottomAnchor constant:12],
        [self.stateTitle.leadingAnchor constraintEqualToAnchor:box.leadingAnchor],
        [self.stateTitle.trailingAnchor constraintEqualToAnchor:box.trailingAnchor],

        [self.stateSub.topAnchor constraintEqualToAnchor:self.stateTitle.bottomAnchor constant:6],
        [self.stateSub.leadingAnchor constraintEqualToAnchor:box.leadingAnchor],
        [self.stateSub.trailingAnchor constraintEqualToAnchor:box.trailingAnchor],

        [self.retryButton.topAnchor constraintEqualToAnchor:self.stateSub.bottomAnchor constant:14],
        [self.retryButton.centerXAnchor constraintEqualToAnchor:box.centerXAnchor],
        [self.retryButton.heightAnchor constraintEqualToConstant:36],
        [self.retryButton.bottomAnchor constraintEqualToAnchor:box.bottomAnchor]
    ]];
}

- (void)buildBottomBar {
    UIView *bar = [UIView new];
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    bar.hidden = YES;
    [self.view addSubview:bar];
    self.bottomBar = bar;

    UIView *glass = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial]];
    glass.translatesAutoresizingMaskIntoConstraints = NO;
    glass.layer.cornerRadius = 20;
    glass.layer.cornerCurve = kCACornerCurveContinuous;
    glass.clipsToBounds = YES;
    [bar addSubview:glass];
    [NSLayoutConstraint activateConstraints:@[
        [glass.leadingAnchor constraintEqualToAnchor:bar.leadingAnchor],
        [glass.trailingAnchor constraintEqualToAnchor:bar.trailingAnchor],
        [glass.topAnchor constraintEqualToAnchor:bar.topAnchor],
        [glass.bottomAnchor constraintEqualToAnchor:bar.bottomAnchor]
    ]];

    self.bottomInfo = [LHTheme label:@"" font:[LHTheme f:12 w:UIFontWeightMedium] color:[LHTheme textDim]];
    self.bottomInfo.translatesAutoresizingMaskIntoConstraints = NO;
    [bar addSubview:self.bottomInfo];

    self.downloadButton = [LHTheme primaryButton:@"下载所选" symbol:@"arrow.down.circle.fill"];
    self.downloadButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.downloadButton addTarget:self action:@selector(downloadSelected) forControlEvents:UIControlEventTouchUpInside];
    [bar addSubview:self.downloadButton];

    [NSLayoutConstraint activateConstraints:@[
        [bar.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-10],
        [bar.heightAnchor constraintEqualToConstant:60],

        [self.bottomInfo.leadingAnchor constraintEqualToAnchor:bar.leadingAnchor constant:12],
        [self.bottomInfo.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],
        [self.bottomInfo.trailingAnchor constraintLessThanOrEqualToAnchor:self.downloadButton.leadingAnchor constant:-10],

        [self.downloadButton.trailingAnchor constraintEqualToAnchor:bar.trailingAnchor constant:-12],
        [self.downloadButton.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],
        [self.downloadButton.heightAnchor constraintEqualToConstant:42],
        [self.downloadButton.widthAnchor constraintEqualToConstant:132]
    ]];
    [LHUIStyle pinColumn:bar to:self.view inset:12 maxWidth:[LHUIStyle contentMaxWidth] + 24];
}

#pragma mark - 排序

- (void)loadSortPreference {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSInteger field = [d integerForKey:LHPanSortFieldKey];
    self.sortField = (field >= LHPanSortFieldName && field <= LHPanSortFieldKind) ? (LHPanSortField)field : LHPanSortFieldName;
    self.sortDescending = [d boolForKey:LHPanSortDescKey];
    // 默认文件夹置顶；用户关掉过一次就按关掉记
    self.folderFirst = [d objectForKey:LHPanSortFolderFirstKey] ? [d boolForKey:LHPanSortFolderFirstKey] : YES;
}

- (void)persistSortPreference {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    [d setInteger:self.sortField forKey:LHPanSortFieldKey];
    [d setBool:self.sortDescending forKey:LHPanSortDescKey];
    [d setBool:self.folderFirst forKey:LHPanSortFolderFirstKey];
}

/// 没登录时给一条能点的提示：很多平台的匿名浏览能用，但下载大文件要账号。
/// 之前只有出错后才在空态里出现「去登录」，用户找不到入口。
- (void)buildLoginBar {
    UIView *bar = [UIView new];
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    bar.backgroundColor = [LHTheme fill];
    bar.layer.cornerRadius = 12;
    bar.layer.cornerCurve = kCACornerCurveContinuous;
    [self.view addSubview:bar];
    self.loginBar = bar;

    UIImageView *icon = [[UIImageView alloc] initWithImage:[LHTheme symbol:@"person.crop.circle.badge.exclamationmark" size:16 color:[LHTheme accent]]];
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    icon.contentMode = UIViewContentModeScaleAspectFit;
    [bar addSubview:icon];

    UILabel *text = [LHTheme label:@"未登录 · 匿名可浏览，下载大文件需登录" font:[LHTheme f:11.5 w:UIFontWeightRegular] color:[LHTheme textDim]];
    text.translatesAutoresizingMaskIntoConstraints = NO;
    text.lineBreakMode = NSLineBreakByTruncatingTail;
    [bar addSubview:text];

    UIButton *go = [UIButton buttonWithType:UIButtonTypeSystem];
    go.translatesAutoresizingMaskIntoConstraints = NO;
    [go setTitle:@"登录" forState:UIControlStateNormal];
    go.titleLabel.font = [LHTheme f:12 w:UIFontWeightSemibold];
    [go setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    go.backgroundColor = [LHTheme accent];
    go.layer.cornerRadius = 14;
    go.layer.cornerCurve = kCACornerCurveContinuous;
    [go addTarget:self action:@selector(loginTapped) forControlEvents:UIControlEventTouchUpInside];
    [bar addSubview:go];

    [NSLayoutConstraint activateConstraints:@[
        [bar.topAnchor constraintEqualToAnchor:self.sortBar.bottomAnchor constant:2],
        [icon.leadingAnchor constraintEqualToAnchor:bar.leadingAnchor constant:12],
        [icon.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],
        [icon.widthAnchor constraintEqualToConstant:17],
        [icon.heightAnchor constraintEqualToConstant:17],
        [text.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:7],
        [text.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],
        [text.trailingAnchor constraintLessThanOrEqualToAnchor:go.leadingAnchor constant:-8],
        [go.trailingAnchor constraintEqualToAnchor:bar.trailingAnchor constant:-8],
        [go.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],
        [go.widthAnchor constraintEqualToConstant:58],
        [go.heightAnchor constraintEqualToConstant:28]
    ]];
    [LHUIStyle pinColumn:bar to:self.view inset:12 maxWidth:[LHUIStyle contentMaxWidth] + 24];

    self.loginBarHeight = [bar.heightAnchor constraintEqualToConstant:46];
    self.loginBarHeight.active = YES;
    bar.hidden = [LHPanKit isLoggedIn:self.session.providerId];
    if (bar.hidden) self.loginBarHeight.constant = 0;
}

- (void)refreshLoginBar {
    if (!self.loginBar) return;
    BOOL logged = [LHPanKit isLoggedIn:self.session.providerId];
    self.loginBar.hidden = logged;
    self.loginBarHeight.constant = logged ? 0 : 46;
}

- (void)loginTapped {
    NSString *pid = self.session.providerId ?: @"";
    __weak typeof(self) weakSelf = self;
    [LHPanLoginController presentForProvider:pid from:self completion:^(BOOL ok, NSString *nickname) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || !ok) return;
        [LHPanKit healCredentialFromWebForProvider:pid completion:^(LHPanCredential *cred) {
            __strong typeof(weakSelf) self2 = weakSelf;
            if (!self2) return;
            [self2 refreshLoginBar];
            [self2.provider refreshSessionAuth:self2.session];
            [self2 loadFolder];
            [LHTools toast:nickname.length ? [NSString stringWithFormat:@"已登录 %@", nickname] : @"已登录"];
        }];
    }];
}

- (void)buildSortBar {
    UIView *bar = [UIView new];
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    bar.backgroundColor = UIColor.clearColor;
    bar.userInteractionEnabled = YES;
    [self.view addSubview:bar];
    self.sortBar = bar;

    UIImageView *icon = [[UIImageView alloc] initWithImage:[LHTheme symbol:@"arrow.up.arrow.down" size:11 color:[LHTheme textFaint]]];
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    icon.contentMode = UIViewContentModeScaleAspectFit;
    [bar addSubview:icon];

    self.sortLabel = [LHTheme label:@"" font:[LHTheme f:11.5 w:UIFontWeightMedium] color:[LHTheme textDim]];
    self.sortLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [bar addSubview:self.sortLabel];

    self.sortCount = [LHTheme label:@"" font:[LHTheme f:11 w:UIFontWeightRegular] color:[LHTheme textFaint]];
    self.sortCount.textAlignment = NSTextAlignmentRight;
    self.sortCount.translatesAutoresizingMaskIntoConstraints = NO;
    [self.sortCount setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    [bar addSubview:self.sortCount];

    UIView *hair = [UIView new];
    hair.translatesAutoresizingMaskIntoConstraints = NO;
    hair.backgroundColor = [[LHTheme line] colorWithAlphaComponent:0.55];
    [bar addSubview:hair];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(sortBarTapped)];
    [bar addGestureRecognizer:tap];
    bar.accessibilityLabel = @"排序方式";
    bar.accessibilityTraits = UIAccessibilityTraitButton;

    [NSLayoutConstraint activateConstraints:@[
        [bar.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [bar.heightAnchor constraintEqualToConstant:34],

        [icon.leadingAnchor constraintEqualToAnchor:bar.leadingAnchor constant:12],
        [icon.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],
        [icon.widthAnchor constraintEqualToConstant:13],
        [icon.heightAnchor constraintEqualToConstant:13],

        [self.sortLabel.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:6],
        [self.sortLabel.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],

        [self.sortCount.trailingAnchor constraintEqualToAnchor:bar.trailingAnchor constant:-12],
        [self.sortCount.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],
        [self.sortCount.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.sortLabel.trailingAnchor constant:10],

        [hair.leadingAnchor constraintEqualToAnchor:bar.leadingAnchor constant:12],
        [hair.trailingAnchor constraintEqualToAnchor:bar.trailingAnchor constant:-12],
        [hair.bottomAnchor constraintEqualToAnchor:bar.bottomAnchor],
        [hair.heightAnchor constraintEqualToConstant:1.0 / UIScreen.mainScreen.scale]
    ]];
    [LHUIStyle pinColumn:bar to:self.view inset:12 maxWidth:[LHUIStyle contentMaxWidth] + 24];

    [self updateSortBar];
}

- (void)sortBarTapped {
    [self presentSortSheet];
}

/// UIBarButtonItem 的 menu 在 iPhone 上点一下就会弹出；
/// 排序条是普通视图，用 actionSheet 保持同样的选项结构。
- (void)presentSortSheet {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"排序"
                                                                  message:[NSString stringWithFormat:@"当前：按%@ · %@",
                                                                           LHPanSortFieldText(self.sortField),
                                                                           self.sortDescending ? @"降序" : @"升序"]
                                                           preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    NSArray<NSString *> *names = @[@"名称", @"大小", @"修改时间", @"类型"];
    for (NSInteger i = 0; i < names.count; i++) {
        BOOL on = (self.sortField == (LHPanSortField)i);
        NSString *title = [NSString stringWithFormat:@"%@%@", names[i], on ? @"  ✓" : @""];
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            self.sortField = (LHPanSortField)i;
            [self sortDidChange];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:(self.sortDescending ? @"改为升序" : @"改为降序")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *a) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self.sortDescending = !self.sortDescending;
        [self sortDidChange];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:(self.folderFirst ? @"文件夹不再置顶" : @"文件夹置顶")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *a) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self.folderFirst = !self.folderFirst;
        [self sortDidChange];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = self.sortBar;
    sheet.popoverPresentationController.sourceRect = self.sortBar.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)sortDidChange {
    [self persistSortPreference];
    [self applySort];
    [self.table reloadData];
    [self updateSortBar];
    [LHTools haptic];
}

- (void)applySort {
    LHPanSortField field = self.sortField;
    BOOL desc = self.sortDescending;
    BOOL folderFirst = self.folderFirst;

    [self.entries sortUsingComparator:^NSComparisonResult(LHPanEntry *a, LHPanEntry *b) {
        if (folderFirst && a.folder != b.folder) {
            return a.folder ? NSOrderedAscending : NSOrderedDescending;
        }
        NSComparisonResult r = NSOrderedSame;
        switch (field) {
            case LHPanSortFieldSize:
                if (a.size != b.size) r = a.size < b.size ? NSOrderedAscending : NSOrderedDescending;
                break;
            case LHPanSortFieldModified: {
                NSTimeInterval ta = LHPanEntryTime(a);
                NSTimeInterval tb = LHPanEntryTime(b);
                if (ta != tb) r = ta < tb ? NSOrderedAscending : NSOrderedDescending;
                break;
            }
            case LHPanSortFieldKind: {
                NSString *ea = a.name.pathExtension.lowercaseString ?: @"";
                NSString *eb = b.name.pathExtension.lowercaseString ?: @"";
                r = [ea localizedStandardCompare:eb];
                break;
            }
            default:
                break;
        }
        // 同一大小/时间/类型时按名称兜底，保证顺序稳定
        if (r == NSOrderedSame) r = [a.name localizedStandardCompare:b.name ?: @""];
        if (desc && r != NSOrderedSame) {
            return r == NSOrderedAscending ? NSOrderedDescending : NSOrderedAscending;
        }
        return r;
    }];
}

- (void)updateSortBar {
    if (!self.sortLabel) return;
    self.sortLabel.text = [NSString stringWithFormat:@"按%@ · %@",
                           LHPanSortFieldText(self.sortField),
                           self.sortDescending ? @"降序" : @"升序"];
    NSInteger folders = 0;
    for (LHPanEntry *e in self.entries) {
        if (e.folder) folders++;
    }
    NSInteger files = (NSInteger)self.entries.count - folders;
    if (self.entries.count == 0) {
        self.sortCount.text = @"";
    } else if (folders > 0 && files > 0) {
        self.sortCount.text = [NSString stringWithFormat:@"%ld 个文件夹 · %ld 个文件", (long)folders, (long)files];
    } else {
        self.sortCount.text = [NSString stringWithFormat:@"共 %ld 项", (long)self.entries.count];
    }
}

#pragma mark - 数据

- (void)loadFolder {
    if (self.loading) return;
    self.loading = YES;
    // 用户可能刚去设置里登录过，先把会话里的旧 Cookie 换成新的
    [self.provider refreshSessionAuth:self.session];
    [self showStateLoading];

    if (!self.provider) {
        self.loading = NO;
        [self.table.refreshControl endRefreshing];
        [self showStateError:@"该网盘暂不支持目录浏览"];
        return;
    }

    __weak typeof(self) weakSelf = self;
    [self.provider listFolder:self.folderId session:self.session completion:^(NSArray<LHPanEntry *> *entries, NSString *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self.loading = NO;
        [self.table.refreshControl endRefreshing];

        if (error.length) {
            // 翻页中途失败：已经拿到的条目照常显示，不能因为后面一页失败
            // 就把整个目录清空，那样看起来就是「文件不全」。
            if (entries.count) {
                self.loadedOnce = YES;
                self.entries = [entries mutableCopy];
                [self applySort];
                [self.selectedIds removeAllObjects];
                [self hideState];
                [self.table reloadData];
                [self updateSortBar];
                [self updateBottomInfo];
                NSString *msg = error.length > 42 ? [[error substringToIndex:42] stringByAppendingString:@"…"] : error;
                [LHTools toast:[NSString stringWithFormat:@"只取到 %ld 项：%@", (long)entries.count, msg]];
            } else {
                [self showStateError:error];
            }
            return;
        }
        self.loadedOnce = YES;
        self.entries = [entries mutableCopy] ?: [NSMutableArray array];
        [self applySort];
        [self.selectedIds removeAllObjects];
        [self hideState];
        [self.table reloadData];
        [self updateSortBar];
        [self updateBottomInfo];
    }];
}

- (void)reload {
    [self loadFolder];
}

- (void)showStateLoading {
    if (self.loadedOnce && self.entries.count) return;   // 已有内容时静默刷新
    self.stateBox.hidden = NO;
    self.table.hidden = YES;
    [self.spinner startAnimating];
    self.spinner.hidden = NO;
    self.stateTitle.text = @"正在读取目录…";
    self.stateSub.text = self.session.platform;
    self.retryButton.hidden = YES;
}

- (void)showStateError:(NSString *)message {
    self.stateBox.hidden = NO;
    self.table.hidden = self.entries.count == 0;
    [self.spinner stopAnimating];
    self.spinner.hidden = YES;
    self.stateTitle.text = @"读取失败";
    NSString *hint = [self.provider loginHintForError:message];
    self.needsLogin = hint.length > 0;
    self.stateSub.text = hint.length ? [NSString stringWithFormat:@"%@\n\n%@", message, hint] : message;
    [self.retryButton setTitle:self.needsLogin ? @"去登录" : @"重试" forState:UIControlStateNormal];
    self.retryButton.hidden = NO;
}

- (void)retryTapped {
    if (!self.needsLogin) {
        [self loadFolder];
        return;
    }
    __weak typeof(self) weakSelf = self;
    [LHPanLoginController presentForProvider:self.session.providerId from:self completion:^(BOOL ok, NSString *nickname) {
        if (!ok) return;
        weakSelf.needsLogin = NO;
        [weakSelf loadFolder];
    }];
}

- (void)hideState {
    self.needsLogin = NO;
    [self.retryButton setTitle:@"重试" forState:UIControlStateNormal];
    self.stateBox.hidden = YES;
    self.table.hidden = NO;
    [self.spinner stopAnimating];
}

#pragma mark - 表格

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.entries.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"panfile";
    LHPanFileCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) cell = [[LHPanFileCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cid];

    LHPanEntry *e = self.entries[indexPath.row];
    BOOL selected = [self.selectedIds containsObject:e.entryId ?: e.name];
    [cell configure:e selecting:self.selecting selected:selected];

    __weak typeof(self) weakSelf = self;
    LHPanEntry *entryRef = e;
    cell.onAction = ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || ![self.entries containsObject:entryRef]) return;
        if (entryRef.folder) {
            [self openFolder:entryRef];
        } else {
            [self downloadEntry:entryRef];
        }
    };
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.row >= (NSInteger)self.entries.count) return;
    LHPanEntry *e = self.entries[indexPath.row];

    if (self.selecting) {
        NSString *key = e.entryId ?: e.name;
        if ([self.selectedIds containsObject:key]) [self.selectedIds removeObject:key];
        else [self.selectedIds addObject:key];
        [self.table reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
        [self updateBottomInfo];
        [LHTools haptic];
        return;
    }

    if (e.folder) {
        [self openFolder:e];
    } else {
        [self downloadEntry:e];
    }
}

#pragma mark - 收藏 / 订阅

- (void)bookmarkChanged:(NSNotification *)note {
    [self updateBookmarkItem];
}

- (void)updateBookmarkItem {
    LHPanBookmark *bm = [[LHPanBookmarks shared] bookmarkForProvider:self.session.providerId
                                                          sourceURL:self.session.sourceURL
                                                           folderId:self.folderId];
    NSString *sym = bm ? (bm.subscribed ? @"bell.fill" : @"star.fill") : @"star";
    UIColor *color = bm ? (bm.subscribed ? [LHTheme hex:0xF0A030] : [LHTheme hex:0xE8B93A]) : [LHTheme textDim];
    self.bookmarkItem.image = [LHTheme symbol:sym size:17 color:color];
    self.bookmarkItem.accessibilityLabel = bm ? (bm.subscribed ? @"已订阅" : @"已收藏") : @"收藏";
}

- (NSString *)bookmarkLocationText {
    if (self.folderPath.length) {
        return [NSString stringWithFormat:@"分享「%@」· /%@", self.shareTitle ?: @"", self.folderPath];
    }
    return [NSString stringWithFormat:@"分享「%@」的根目录", self.shareTitle ?: @""];
}

- (void)bookmarkTapped {
    if (!self.session) return;

    LHPanBookmark *bm = [[LHPanBookmarks shared] bookmarkForProvider:self.session.providerId
                                                          sourceURL:self.session.sourceURL
                                                           folderId:self.folderId];
    NSString *title = bm.title.length ? bm.title : (self.title ?: @"这个文件夹");
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:title
                                                                  message:bm ? (bm.subscribed ? @"已订阅更新 · 有新文件会标 +N" : @"已收藏")
                                                                           : [self bookmarkLocationText]
                                                           preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;

    if (bm) {
        if (bm.subscribed) {
            [sheet addAction:[UIAlertAction actionWithTitle:@"取消订阅（保留收藏）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                [[LHPanBookmarks shared] setSubscribed:NO forBookmark:bm];
                [LHTools toast:@"已取消订阅，仍保留收藏"];
            }]];
        } else {
            [sheet addAction:[UIAlertAction actionWithTitle:@"改为订阅更新" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                [[LHPanBookmarks shared] setSubscribed:YES forBookmark:bm];
                [[LHPanBookmarks shared] captureSnapshot:weakSelf.entries forBookmark:bm];
                [LHTools toast:@"已订阅 · 有新文件会标 +N"];
            }]];
        }
        [sheet addAction:[UIAlertAction actionWithTitle:@"取消收藏" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
            [[LHPanBookmarks shared] removeBookmark:bm];
            [LHTools toast:@"已取消收藏"];
        }]];
    } else {
        [sheet addAction:[UIAlertAction actionWithTitle:@"收藏此文件夹" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [[LHPanBookmarks shared] addWithSession:weakSelf.session
                                          folderId:weakSelf.folderId
                                              path:weakSelf.folderPath
                                             title:weakSelf.title
                                        subscribed:NO];
            [LHTools toast:@"已收藏 · 在「网盘」板块查看"];
        }]];
        [sheet addAction:[UIAlertAction actionWithTitle:@"订阅更新（新文件提醒）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            LHPanBookmark *fresh = [[LHPanBookmarks shared] addWithSession:weakSelf.session
                                                                 folderId:weakSelf.folderId
                                                                     path:weakSelf.folderPath
                                                                    title:weakSelf.title
                                                               subscribed:YES];
            [[LHPanBookmarks shared] captureSnapshot:weakSelf.entries forBookmark:fresh];
            [LHTools toast:@"已订阅 · 下次检查会标出新增文件"];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];

    sheet.popoverPresentationController.barButtonItem = self.bookmarkItem;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)openFolder:(LHPanEntry *)entry {
    // 记录分享内目录链：迅雷转存子目录里的文件要带 ancestor_ids，
    // 不记录的话服务端定位不到源文件，任务会一直不完成。
    NSMutableArray<NSString *> *chain = [NSMutableArray arrayWithArray:entry.ancestors ?: @[]];
    if (entry.entryId.length) [chain addObject:entry.entryId];
    NSMutableDictionary *chains = self.session.extra[@"folderChains"];
    if (![chains isKindOfClass:NSMutableDictionary.class]) {
        chains = [NSMutableDictionary dictionary];
        self.session.extra[@"folderChains"] = chains;
    }
    chains[entry.entryId ?: @""] = chain;

    NSString *childPath = [self.folderPath stringByAppendingPathComponent:entry.name ?: @""];
    LHPanBrowserController *vc = [[LHPanBrowserController alloc] initWithSession:self.session
                                                                       folderId:entry.entryId
                                                                          title:entry.name
                                                                           path:childPath];
    vc.hidesBottomBarWhenPushed = YES;
    [self.navigationController pushViewController:vc animated:YES];
}

#pragma mark - 选择

- (void)toggleSelecting {
    self.selecting = !self.selecting;
    self.selectItem.title = self.selecting ? @"完成" : @"选择";
    if (!self.selecting) [self.selectedIds removeAllObjects];
    self.bottomBar.hidden = !self.selecting;
    [self.table reloadData];
    [self updateBottomInfo];
    [UIView animateWithDuration:0.25 animations:^{
        self.table.contentInset = UIEdgeInsetsMake(6, 0, self.selecting ? 88 : 0, 0);
    }];
}

- (void)updateBottomInfo {
    if (!self.selecting) return;
    long long total = 0;
    NSInteger count = 0;
    for (LHPanEntry *e in self.entries) {
        if (![self.selectedIds containsObject:e.entryId ?: e.name]) continue;
        if (e.folder) continue;
        total += e.size;
        count++;
    }
    self.bottomInfo.text = count ? [NSString stringWithFormat:@"已选 %ld 个 · %@", (long)count, [LHTools humanSize:total]]
                                 : @"点选文件后下载";
    self.downloadButton.enabled = count > 0;
    self.downloadButton.alpha = count > 0 ? 1.0 : 0.45;
}

#pragma mark - 下载

- (void)downloadEntry:(LHPanEntry *)entry {
    [self downloadEntry:entry healed:NO];
}

- (void)downloadEntry:(LHPanEntry *)entry healed:(BOOL)healed {
    if (!entry) return;
    [LHTools haptic];
    [self.provider refreshSessionAuth:self.session];
    [LHTools toast:healed ? @"登录态已更新，正在重试…" : @"正在获取直链…"];

    NSString *pid = self.session.providerId ?: @"";
    __weak typeof(self) weakSelf = self;
    [self.provider resolveDownloadFresh:entry session:self.session completion:^(NSString *url, NSDictionary *headers, NSString *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        if (url.length == 0) {
            // 已登录但接口说鉴权失败（含「没有可用的登录令牌」）：先静默补抓一次再重试，别直接弹登录。
            // 迅雷「转存超时 / 空间不足」这类不是鉴权问题，不走这里。
            if (!healed && [self errorLooksLikeAuth:error] && [LHPanKit isLoggedIn:pid]) {
                [LHTools toast:@"登录态可能过期，正在补抓…"];
                [LHPanKit healCredentialFromWebForProvider:pid force:YES completion:^(LHPanCredential *cred) {
                    __strong typeof(weakSelf) self2 = weakSelf;
                    if (!self2) return;
                    if (cred) [self2 downloadEntry:entry healed:YES];
                    else [self2 showResolveFailure:error entry:entry];
                }];
                return;
            }
            [self showResolveFailure:error entry:entry];
            return;
        }
        NSMutableDictionary *h = [headers mutableCopy] ?: [NSMutableDictionary dictionary];
        for (NSString *k in self.session.headers) if (!h[k]) h[k] = self.session.headers[k];
        LHTask *task = [[LHDownloadManager shared] enqueueURL:url headers:h title:entry.name fileName:entry.name];
        LHPanProvider *p = self.provider;
        LHPanSession *sess = self.session;
        LHPanEntry *en = entry;
        task.linkRefresher = ^(void (^done)(NSString *, NSDictionary *, NSString *)) {
            [p resolveDownload:en session:sess completion:done];
        };
        [LHTools toast:[NSString stringWithFormat:@"已加入下载 · %@", entry.name]];
    }];
}

- (BOOL)errorLooksLikeAuth:(NSString *)error {
    NSString *s = (error ?: @"").lowercaseString;
    // 业务限制类错误即使句子里带 401/403 也不是登录问题：
    // 分享方设了限制、账号会员等级不够、网盘空间不足，重新登录一遍照样失败。
    for (NSString *k in @[@"空间不足", @"容量不足", @"会员", @"分享方", @"转存超时", @"任务超时", @"违规", @"审核不通过"]) {
        if ([s containsString:k.lowercaseString]) return NO;
    }
    return [s containsString:@"登录"] || [s containsString:@"401"] || [s containsString:@"403"]
        || [s containsString:@"unauthorized"] || [s containsString:@"未授权"]
        || [s containsString:@"cookie"] || [s containsString:@"令牌"]
        || [s containsString:@"鉴权"] || [s containsString:@"token"];
}

/// 取链失败不再一律让人重新登录：
///   鉴权问题 → 刷新登录态 / 重新登录
///   转存超时、空间不足、分享限制 → 重试 / 浏览器打开
- (void)showResolveFailure:(NSString *)error entry:(LHPanEntry *)entry {
    NSString *pid = self.session.providerId ?: @"";
    LHLogW(@"网盘", @"%@ 取链失败 · %@ · %@", pid, entry.name ?: @"未命名", error ?: @"接口没有返回直链");
    NSString *name = [self.provider.class platformName] ?: @"该网盘";
    BOOL tokenMissing = [error containsString:@"没有可用的登录令牌"] || [error containsString:@"重新登录一次"];
    BOOL authIssue = [self errorLooksLikeAuth:error] || tokenMissing;
    BOOL logged = [LHPanKit isLoggedIn:pid] && !tokenMissing;
    UIAlertController *sheet = nil;
    __weak typeof(self) weakSelf = self;

    if (!authIssue) {
        // 接口返回的是业务错误（转存没完成、直链没生成、空间不足……），
        // 账号本身没问题，再让用户登录只会白折腾一遍。
        sheet = [UIAlertController alertControllerWithTitle:@"取链失败"
                                                    message:[NSString stringWithFormat:@"%@\n\n这不是登录问题，可以直接重试；多次失败可用浏览器打开分享页下载。", error ?: @"接口没有返回直链"]
                                             preferredStyle:UIAlertControllerStyleAlert];
        [sheet addAction:[UIAlertAction actionWithTitle:@"重试" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
            __strong typeof(weakSelf) self = weakSelf;
            if (self) [self downloadEntry:entry];
        }]];
        if (self.session.sourceURL.length) {
            [sheet addAction:[UIAlertAction actionWithTitle:@"浏览器打开" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
                __strong typeof(weakSelf) self = weakSelf;
                if (!self) return;
                LHBrowserViewController *b = [[LHBrowserViewController alloc] initWithURL:self.session.sourceURL
                                                                                 headers:self.session.headers];
                b.hidesBottomBarWhenPushed = YES;
                [self.navigationController pushViewController:b animated:YES];
            }]];
        }
    } else if (logged) {
        sheet = [UIAlertController alertControllerWithTitle:@"取链失败"
                                                    message:[NSString stringWithFormat:@"%@\n\n账号是登录状态，这次没拿到直链。点「刷新登录态」会从网页会话里重新抓一次凭据再重试，不用重新登录。", error ?: @"接口没有返回直链"]
                                             preferredStyle:UIAlertControllerStyleAlert];
        [sheet addAction:[UIAlertAction actionWithTitle:@"刷新登录态" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            [LHTools toast:@"正在从网页会话补抓登录态…"];
            [LHPanKit healCredentialFromWebForProvider:pid force:YES completion:^(LHPanCredential *cred) {
                __strong typeof(weakSelf) self2 = weakSelf;
                if (!self2) return;
                if (cred) [self2 downloadEntry:entry];
                else [LHTools toast:@"网页会话里也没找到登录态，请重新登录"];
            }];
        }]];
        [sheet addAction:[UIAlertAction actionWithTitle:@"重新登录" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            [LHPanLoginController presentForProvider:pid from:self completion:^(BOOL ok, NSString *nickname) {
                if (ok) [self downloadEntry:entry];
            }];
        }]];
    } else {
        NSString *hint = [self.provider loginHintForError:error ?: @""];
        if (hint.length == 0) {
            hint = [NSString stringWithFormat:@"%@：到「设置 → 网盘与账号」登录一次再试。", name];
        }
        sheet = [UIAlertController alertControllerWithTitle:@"需要登录"
                                                    message:[NSString stringWithFormat:@"%@\n\n%@", error ?: @"", hint]
                                             preferredStyle:UIAlertControllerStyleAlert];
        [sheet addAction:[UIAlertAction actionWithTitle:@"去登录" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            [LHPanLoginController presentForProvider:pid from:self completion:^(BOOL ok, NSString *nickname) {
                if (ok) [self downloadEntry:entry];
            }];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)downloadSelected {
    NSMutableArray<LHPanEntry *> *picked = [NSMutableArray array];
    for (LHPanEntry *e in self.entries) {
        if (e.folder) continue;
        if ([self.selectedIds containsObject:e.entryId ?: e.name]) [picked addObject:e];
    }
    if (picked.count == 0) { [LHTools toast:@"先选择要下载的文件"]; return; }

    [LHTools haptic];
    [self.provider refreshSessionAuth:self.session];
    self.pendingLinks = picked.count;
    [self.failedNames removeAllObjects];
    [LHTools toast:[NSString stringWithFormat:@"正在获取 %ld 个直链…", (long)picked.count]];
    // 批量下载前先补一次凭据，避免第一个文件等完自愈、后面每个再等一遍。
    // 所有已登录平台都做：Cookie 快过期/只剩会话串时，先换成新的再并发取链。
    NSString *pid = self.session.providerId ?: @"";
    if ([LHPanKit isLoggedIn:pid]) {
        __weak typeof(self) weakSelf = self;
        [LHPanKit healCredentialFromWebForProvider:pid completion:^(LHPanCredential *cred) {
            __strong typeof(weakSelf) self = weakSelf;
            if (self) [self drainQueue:picked index:0 total:picked.count];
        }];
        return;
    }
    [self drainQueue:picked index:0 total:picked.count];
}

/// 串行取直链：一次性并发打接口容易被限流
- (void)drainQueue:(NSArray<LHPanEntry *> *)list index:(NSInteger)index total:(NSInteger)total {
    if (index >= (NSInteger)list.count) {
        NSString *msg = self.failedNames.count
            ? [NSString stringWithFormat:@"已加入 %ld 个，%ld 个失败", (long)(total - (NSInteger)self.failedNames.count), (long)self.failedNames.count]
            : [NSString stringWithFormat:@"已加入 %ld 个下载任务", (long)total];
        [LHTools toast:msg];
        if (self.failedNames.count) {
            NSString *names = [self.failedNames componentsJoinedByString:@"、"];
            if (names.length > 60) names = [[names substringToIndex:60] stringByAppendingString:@"…"];
            [LHTools toast:[NSString stringWithFormat:@"失败：%@", names]];
        }
        [self toggleSelecting];
        return;
    }

    LHPanEntry *e = list[index];
    __weak typeof(self) weakSelf = self;
    [self.provider resolveDownloadFresh:e session:self.session completion:^(NSString *url, NSDictionary *headers, NSString *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        if (url.length) {
            NSMutableDictionary *h = [headers mutableCopy] ?: [NSMutableDictionary dictionary];
            for (NSString *k in self.session.headers) if (!h[k]) h[k] = self.session.headers[k];
            LHTask *task = [[LHDownloadManager shared] enqueueURL:url headers:h title:e.name fileName:e.name];
            LHPanProvider *p = self.provider;
            LHPanSession *sess = self.session;
            task.linkRefresher = ^(void (^done)(NSString *, NSDictionary *, NSString *)) {
                [p resolveDownload:e session:sess completion:done];
            };
        } else {
            [self.failedNames addObject:e.name ?: @"未命名"];
        }
        // 间隔 120ms，给服务端留出签名时间
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.12 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self drainQueue:list index:index + 1 total:total];
        });
    }];
}

@end
