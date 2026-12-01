//
//  LHPanCenter.m
//  文件下载助手 — 网盘板块
//

#import "LHUI.h"
#import "LHPanKit.h"
#import "LHPanLogin.h"
#import "LHPanCenter.h"
#import "LHSearchKit.h"
#import "LHUIDiscover.h"
#import "LHGithubUI.h"

NSString *const LHPanBookmarksDidChangeNotification = @"LHPanBookmarksDidChangeNotification";

static NSString *const LHPanBookmarksKey = @"panBookmarksV1";

static NSString *LHMaskToken(NSString *token) {
    if (token.length == 0) return @"—";
    if (token.length <= 10) return @"••••••";
    return [NSString stringWithFormat:@"%@••••%@",
            [token substringToIndex:4], [token substringFromIndex:token.length - 4]];
}

#pragma mark - 收藏项

@implementation LHPanBookmark

- (instancetype)init {
    if ((self = [super init])) {
        _bookmarkId = NSUUID.UUID.UUIDString;
        _createdAt = [NSDate date].timeIntervalSince1970;
        _snapshot = @[];
    }
    return self;
}

- (NSArray<NSString *> *)snapshot { return _snapshot ?: @[]; }

- (NSDictionary *)dictionary {
    return @{@"id": self.bookmarkId ?: @"",
             @"provider": self.providerId ?: @"",
             @"platform": self.platform ?: @"",
             @"icon": self.icon ?: @"folder.fill",
             @"tint": @(self.tint),
             @"url": self.sourceURL ?: @"",
             @"shareTitle": self.shareTitle ?: @"",
             @"title": self.title ?: @"",
             @"folderId": self.folderId ?: @"",
             @"path": self.path ?: @"",
             @"subscribed": @(self.subscribed),
             @"newCount": @(self.newCount),
             @"createdAt": @(self.createdAt),
             @"lastCheck": @(self.lastCheck),
             @"snapshot": self.snapshot ?: @[]};
}

+ (instancetype)bookmarkWithDictionary:(NSDictionary *)dict {
    LHPanBookmark *b = [LHPanBookmark new];
    b.bookmarkId = dict[@"id"] ?: NSUUID.UUID.UUIDString;
    b.providerId = dict[@"provider"] ?: @"";
    b.platform = dict[@"platform"] ?: @"";
    b.icon = dict[@"icon"] ?: @"folder.fill";
    b.tint = [dict[@"tint"] integerValue];
    b.sourceURL = dict[@"url"] ?: @"";
    b.shareTitle = dict[@"shareTitle"] ?: @"";
    b.title = dict[@"title"] ?: @"";
    b.folderId = dict[@"folderId"] ?: @"";
    b.path = dict[@"path"] ?: @"";
    b.subscribed = [dict[@"subscribed"] boolValue];
    b.newCount = [dict[@"newCount"] integerValue];
    b.createdAt = [dict[@"createdAt"] doubleValue];
    b.lastCheck = [dict[@"lastCheck"] doubleValue];
    b.snapshot = dict[@"snapshot"] ?: @[];
    return b;
}

- (NSString *)subtitleText {
    NSString *p = self.platform.length ? self.platform : @"网盘";
    if (self.path.length) return [NSString stringWithFormat:@"%@ · /%@", p, self.path];
    return [NSString stringWithFormat:@"%@ · 分享根目录", p];
}

@end

#pragma mark - 收藏仓库

@interface LHPanBookmarks ()
@property (nonatomic, strong) NSMutableArray<LHPanBookmark *> *store;
@end

@implementation LHPanBookmarks

+ (instancetype)shared {
    static LHPanBookmarks *inst = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [LHPanBookmarks new]; });
    return inst;
}

- (instancetype)init {
    if ((self = [super init])) {
        _store = [NSMutableArray array];
        NSArray *raw = [NSUserDefaults.standardUserDefaults arrayForKey:LHPanBookmarksKey];
        for (NSDictionary *d in raw) {
            if (![d isKindOfClass:NSDictionary.class]) continue;
            [self.store addObject:[LHPanBookmark bookmarkWithDictionary:d]];
        }
    }
    return self;
}

- (NSArray<LHPanBookmark *> *)items {
    @synchronized (self) {
        NSArray *sorted = [self.store sortedArrayUsingComparator:^NSComparisonResult(LHPanBookmark *a, LHPanBookmark *b) {
            return a.createdAt > b.createdAt ? NSOrderedAscending : NSOrderedDescending;
        }];
        return sorted;
    }
}

- (NSArray<LHPanBookmark *> *)favorites {
    // 收藏栏放全部网盘入口：订阅更新只是给某一条加了「看新文件」的属性，
    // 不能因为改成订阅就从收藏里消失
    return self.items;
}

- (NSArray<LHPanBookmark *> *)subscriptions {
    NSMutableArray *r = [NSMutableArray array];
    for (LHPanBookmark *b in self.items) if (b.subscribed) [r addObject:b];
    return r;
}

- (LHPanBookmark *)bookmarkForProvider:(NSString *)providerId
                             sourceURL:(NSString *)sourceURL
                              folderId:(NSString *)folderId {
    if (sourceURL.length == 0) return nil;
    @synchronized (self) {
        for (LHPanBookmark *b in self.store) {
            if (![b.providerId isEqualToString:providerId]) continue;
            if (![b.sourceURL isEqualToString:sourceURL]) continue;
            if (![(b.folderId ?: @"") isEqualToString:(folderId ?: @"")]) continue;
            return b;
        }
    }
    return nil;
}

- (LHPanBookmark *)addWithSession:(LHPanSession *)session
                         folderId:(NSString *)folderId
                             path:(NSString *)path
                            title:(NSString *)title
                       subscribed:(BOOL)subscribed {
    LHPanBookmark *exist = [self bookmarkForProvider:session.providerId
                                           sourceURL:session.sourceURL
                                            folderId:folderId];
    if (exist) {
        exist.subscribed = exist.subscribed || subscribed;
        [self persist];
        return exist;
    }

    LHPanBookmark *b = [LHPanBookmark new];
    b.providerId = session.providerId ?: @"";
    b.platform = session.platform ?: @"";
    b.sourceURL = session.sourceURL ?: @"";
    b.shareTitle = session.title ?: @"";
    b.folderId = folderId ?: (session.rootId ?: @"");
    b.path = [self normalizedPath:path];
    b.title = title.length ? title : (b.shareTitle.length ? b.shareTitle : b.platform);
    b.subscribed = subscribed;
    NSDictionary *profile = [LHPanKit loginProfileForProvider:session.providerId];
    b.icon = profile[@"icon"] ?: @"folder.fill";
    b.tint = [profile[@"tint"] integerValue] ?: 0x6E7BF0;
    b.snapshot = @[];

    @synchronized (self) { [self.store addObject:b]; }
    [self persist];
    return b;
}

- (NSString *)normalizedPath:(NSString *)path {
    NSString *p = [path stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
    while ([p hasPrefix:@"/"]) p = [p substringFromIndex:1];
    while ([p hasSuffix:@"/"]) p = [p substringToIndex:p.length - 1];
    return p;
}

- (void)removeBookmark:(LHPanBookmark *)bookmark {
    if (!bookmark) return;
    @synchronized (self) {
        LHPanBookmark *hit = nil;
        for (LHPanBookmark *b in self.store) {
            if ([b.bookmarkId isEqualToString:bookmark.bookmarkId]) { hit = b; break; }
        }
        if (hit) [self.store removeObject:hit];
    }
    [self persist];
}

- (void)setSubscribed:(BOOL)subscribed forBookmark:(LHPanBookmark *)bookmark {
    if (!bookmark) return;
    bookmark.subscribed = subscribed;
    if (!subscribed) bookmark.newCount = 0;
    [self persist];
}

- (void)captureSnapshot:(NSArray<LHPanEntry *> *)entries forBookmark:(LHPanBookmark *)bookmark {
    if (!bookmark || entries.count == 0) return;
    NSMutableArray<NSString *> *ids = [NSMutableArray array];
    for (LHPanEntry *e in entries) {
        NSString *key = e.entryId.length ? e.entryId : e.name;
        if (key.length) [ids addObject:key];
    }
    bookmark.snapshot = ids;
    bookmark.lastCheck = [NSDate date].timeIntervalSince1970;
    [self persist];
}

- (void)markRead:(LHPanBookmark *)bookmark {
    if (!bookmark || bookmark.newCount == 0) return;
    bookmark.newCount = 0;
    [self persist];
}

- (NSArray<NSDictionary *> *)dictionaries {
    NSMutableArray *arr = [NSMutableArray array];
    @synchronized (self) {
        for (LHPanBookmark *b in self.store) [arr addObject:[b dictionary]];
    }
    return arr;
}

- (void)replaceWithDictionaries:(NSArray<NSDictionary *> *)list {
    @synchronized (self) {
        [self.store removeAllObjects];
        for (NSDictionary *d in list) {
            if (![d isKindOfClass:NSDictionary.class]) continue;
            [self.store addObject:[LHPanBookmark bookmarkWithDictionary:d]];
        }
        [self persist];
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:LHPanBookmarksDidChangeNotification object:nil];
}

- (void)persist {
    NSMutableArray *raw = [NSMutableArray array];
    @synchronized (self) {
        for (LHPanBookmark *b in self.store) [raw addObject:[b dictionary]];
    }
    [NSUserDefaults.standardUserDefaults setObject:raw forKey:LHPanBookmarksKey];
    [NSUserDefaults.standardUserDefaults synchronize];

    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:LHPanBookmarksDidChangeNotification object:nil];
    });
}

#pragma mark 订阅检查

- (void)refreshSubscriptionsWithProgress:(void (^)(NSInteger, NSInteger, NSInteger))progress
                              completion:(void (^)(NSString *))completion {
    NSArray *subs = self.subscriptions;
    if (subs.count == 0) {
        if (completion) completion(@"还没有订阅的文件夹");
        return;
    }
    [self checkList:subs index:0 added:0 failed:0 progress:progress completion:completion];
}

- (void)checkList:(NSArray<LHPanBookmark *> *)list
            index:(NSInteger)index
            added:(NSInteger)added
           failed:(NSInteger)failed
         progress:(void (^)(NSInteger, NSInteger, NSInteger))progress
       completion:(void (^)(NSString *))completion {
    if (index >= (NSInteger)list.count) {
        if (completion) {
            NSString *msg;
            if (failed > 0 && added == 0) {
                msg = [NSString stringWithFormat:@"检查完成 · %ld 个分享暂时打不开", (long)failed];
            } else if (added > 0) {
                msg = failed > 0
                    ? [NSString stringWithFormat:@"新增 %ld 项 · %ld 个分享失败", (long)added, (long)failed]
                    : [NSString stringWithFormat:@"检查完成 · 新增 %ld 项", (long)added];
            } else {
                msg = failed > 0
                    ? [NSString stringWithFormat:@"没有新文件 · %ld 个分享失败", (long)failed]
                    : @"检查完成 · 暂时没有新文件";
            }
            completion(msg);
        }
        return;
    }

    LHPanBookmark *bm = list[index];
    LHPanProvider *provider = [LHPanKit providerForURL:bm.sourceURL];
    if (!provider) {
        [self checkList:list index:index + 1 added:added failed:failed + 1 progress:progress completion:completion];
        return;
    }

    __weak typeof(self) weakSelf = self;
    [provider openShare:bm.sourceURL completion:^(LHPanSession *session, NSString *error) {
        if (!session) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [weakSelf checkList:list index:index + 1 added:added failed:failed + 1 progress:progress completion:completion];
            });
            return;
        }
        [provider listFolder:bm.folderId session:session completion:^(NSArray<LHPanEntry *> *entries, NSString *error2) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!entries) {
                    [weakSelf checkList:list index:index + 1 added:added failed:failed + 1 progress:progress completion:completion];
                    return;
                }
                NSMutableArray<NSString *> *ids = [NSMutableArray array];
                for (LHPanEntry *e in entries) {
                    NSString *key = e.entryId.length ? e.entryId : e.name;
                    if (key.length) [ids addObject:key];
                }
                NSSet *old = [NSSet setWithArray:bm.snapshot];
                NSInteger fresh = 0;
                if (bm.snapshot.count > 0) {
                    for (NSString *key in ids) if (![old containsObject:key]) fresh++;
                }
                bm.snapshot = ids;
                bm.lastCheck = [NSDate date].timeIntervalSince1970;
                bm.newCount += fresh;
                [weakSelf persist];
                if (progress) progress(index + 1, (NSInteger)list.count, added + fresh);
                [weakSelf checkList:list index:index + 1 added:added + fresh failed:failed progress:progress completion:completion];
            });
        }];
    }];
}

@end

#pragma mark - 账号卡片

static const CGFloat LHPanM = 18;          // 页面左右留白
static const CGFloat LHPanCardH = 72;      // 可解析平台卡
static const CGFloat LHPanGap = 10;
static const CGFloat LHPanMiniH = 80;      // 更多平台磁贴
static const CGFloat LHPanMiniGap = 8;
static const CGFloat LHPanStatsH = 72;     // 登录统计卡

@interface LHPanAccountCard : UIControl
@property (nonatomic, copy) NSString *providerId;
@property (nonatomic, strong) UIView *iconBox;
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIView *dot;
@property (nonatomic, strong) UIImageView *chevron;
- (void)configure:(NSDictionary *)profile;
@end

@implementation LHPanAccountCard

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = [LHTheme glassSurface];
        self.layer.cornerRadius = 18;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.borderWidth = 0.5;
        self.layer.borderColor = [[LHTheme line] CGColor];

        _iconBox = [UIView new];
        _iconBox.userInteractionEnabled = NO;
        _iconBox.layer.cornerRadius = 11;
        _iconBox.layer.cornerCurve = kCACornerCurveContinuous;
        [self addSubview:_iconBox];

        _iconView = [[UIImageView new] initWithFrame:CGRectZero];
        _iconView.contentMode = UIViewContentModeScaleAspectFit;
        _iconView.userInteractionEnabled = NO;
        [_iconBox addSubview:_iconView];

        _nameLabel = [LHTheme label:@"" font:[LHTheme f:13.5 w:UIFontWeightSemibold] color:[LHTheme text]];
        _nameLabel.userInteractionEnabled = NO;
        _nameLabel.adjustsFontSizeToFitWidth = YES;
        _nameLabel.minimumScaleFactor = 0.85;
        [self addSubview:_nameLabel];

        _statusLabel = [LHTheme label:@"" font:[LHTheme f:10.5 w:UIFontWeightRegular] color:[LHTheme textFaint]];
        _statusLabel.userInteractionEnabled = NO;
        _statusLabel.adjustsFontSizeToFitWidth = YES;
        _statusLabel.minimumScaleFactor = 0.8;
        [self addSubview:_statusLabel];

        _dot = [UIView new];
        _dot.userInteractionEnabled = NO;
        _dot.layer.cornerRadius = 2.5;
        [self addSubview:_dot];

        _chevron = [[UIImageView alloc] initWithImage:[LHTheme symbol:@"chevron.right" size:9 color:[LHTheme textFaint]]];
        _chevron.userInteractionEnabled = NO;
        [self addSubview:_chevron];
    }
    return self;
}

- (void)configure:(NSDictionary *)profile {
    self.providerId = profile[@"id"];
    UIColor *tint = [LHTheme hex:[profile[@"tint"] integerValue]];
    self.iconBox.backgroundColor = [tint colorWithAlphaComponent:[LHTheme isDark] ? 0.22 : 0.13];
    self.iconView.image = [LHTheme symbol:profile[@"icon"] size:18 color:tint];
    self.nameLabel.text = profile[@"name"];

    BOOL in = [LHPanKit isLoggedIn:self.providerId];
    NSString *name = [LHPanKit displayNameForProvider:self.providerId];
    if (!in) {
        self.statusLabel.text = @"未登录";
    } else if (name.length && ![name isEqualToString:@"已登录"]) {
        self.statusLabel.text = [NSString stringWithFormat:@"已登录 · %@", name];
    } else {
        self.statusLabel.text = @"已登录";
    }
    self.statusLabel.textColor = in ? [LHTheme success] : [LHTheme textFaint];
    self.dot.backgroundColor = in ? [LHTheme success] : [[LHTheme textFaint] colorWithAlphaComponent:0.4];

    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat h = self.bounds.size.height, w = self.bounds.size.width;
    self.iconBox.frame = CGRectMake(12, (h - 36) / 2, 36, 36);
    self.iconView.frame = CGRectMake(9, 9, 18, 18);
    self.nameLabel.frame = CGRectMake(58, 15, w - 58 - 26, 18);
    self.dot.frame = CGRectMake(58, 42, 5, 5);
    self.statusLabel.frame = CGRectMake(67, 36, w - 67 - 26, 14);
    self.chevron.frame = CGRectMake(w - 17, (h - 10) / 2, 7, 10);
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    [UIView animateWithDuration:0.12 animations:^{
        self.transform = highlighted ? CGAffineTransformMakeScale(0.97, 0.97) : CGAffineTransformIdentity;
        self.alpha = highlighted ? 0.84 : 1.0;
    }];
}

@end

#pragma mark 更多平台磁贴

@interface LHPanMiniCard : UIControl
@property (nonatomic, copy) NSString *providerId;
- (void)configure:(NSDictionary *)profile;
@end

@implementation LHPanMiniCard {
    UIView *_iconBox;
    UIImageView *_icon;
    UILabel *_name;
    UILabel *_status;
    UIView *_dot;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = [LHTheme glassSurface];
        self.layer.cornerRadius = 16;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.borderWidth = 0.5;
        self.layer.borderColor = [[LHTheme line] CGColor];

        _iconBox = [UIView new];
        _iconBox.layer.cornerRadius = 10;
        _iconBox.layer.cornerCurve = kCACornerCurveContinuous;
        _iconBox.userInteractionEnabled = NO;
        [self addSubview:_iconBox];

        _icon = [UIImageView new];
        _icon.contentMode = UIViewContentModeScaleAspectFit;
        _icon.userInteractionEnabled = NO;
        [_iconBox addSubview:_icon];

        _name = [LHTheme label:@"" font:[LHTheme f:11.5 w:UIFontWeightSemibold] color:[LHTheme text]];
        _name.userInteractionEnabled = NO;
        _name.adjustsFontSizeToFitWidth = YES;
        _name.minimumScaleFactor = 0.8;
        _name.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:_name];

        _status = [LHTheme label:@"" font:[LHTheme f:9.5 w:UIFontWeightRegular] color:[LHTheme textFaint]];
        _status.userInteractionEnabled = NO;
        _status.adjustsFontSizeToFitWidth = YES;
        _status.minimumScaleFactor = 0.8;
        [self addSubview:_status];

        _dot = [UIView new];
        _dot.layer.cornerRadius = 2.5;
        _dot.userInteractionEnabled = NO;
        [self addSubview:_dot];
    }
    return self;
}

- (void)configure:(NSDictionary *)profile {
    self.providerId = profile[@"id"];
    UIColor *tint = [LHTheme hex:[profile[@"tint"] integerValue]];
    _iconBox.backgroundColor = [tint colorWithAlphaComponent:[LHTheme isDark] ? 0.22 : 0.13];
    _icon.image = [LHTheme symbol:profile[@"icon"] size:16 color:tint];
    _name.text = profile[@"name"];

    BOOL in = [LHPanKit isLoggedIn:self.providerId];
    if (in && [self.providerId isEqualToString:@"github"]) {
        NSString *login = [LHStore shared].githubLogin;
        _status.text = login.length ? [@"@" stringByAppendingString:login] : @"已登录";
    } else {
        _status.text = in ? @"已登录" : @"未登录";
    }
    _status.textColor = in ? [LHTheme success] : [LHTheme textFaint];
    _dot.backgroundColor = in ? [LHTheme success] : [[LHTheme textFaint] colorWithAlphaComponent:0.4];
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    _iconBox.frame = CGRectMake(11, 11, 30, 30);
    _icon.frame = CGRectMake(7, 7, 16, 16);
    _dot.frame = CGRectMake(w - 16, 14, 5, 5);
    _name.frame = CGRectMake(11, h - 32, w - 22, 15);
    _status.frame = CGRectMake(11, h - 16, w - 22, 12);
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    [UIView animateWithDuration:0.12 animations:^{
        self.transform = highlighted ? CGAffineTransformMakeScale(0.96, 0.96) : CGAffineTransformIdentity;
        self.alpha = highlighted ? 0.84 : 1.0;
    }];
}

@end

#pragma mark - 账号总览

@interface LHPanAccountPanel : UIView
@property (nonatomic, copy) void (^onTap)(NSString *providerId);
@property (nonatomic, copy) void (^onInfo)(void);
@property (nonatomic, assign) NSInteger starCount;   // 订阅栏的 GitHub 星标数
- (instancetype)initWithProfiles:(NSArray<NSDictionary *> *)profiles;
- (CGFloat)heightForWidth:(CGFloat)width;
- (void)refresh;
@end

@implementation LHPanAccountPanel {
    NSArray<NSDictionary *> *_profiles;
    NSArray<NSDictionary *> *_coreProfiles;
    NSArray<NSDictionary *> *_moreProfiles;
    NSMutableArray<LHPanAccountCard *> *_cards;
    NSMutableArray<LHPanMiniCard *> *_minis;
    NSMutableArray<UIView *> *_statLines;
    UIView *_statsCard;
    UIButton *_infoButton;
    UILabel *_subtitleLabel;
    UILabel *_loggedValue;
    UILabel *_favValue;
    UILabel *_subValue;
    UILabel *_coreTitle;
    UILabel *_coreCount;
    UILabel *_moreTitle;
    UILabel *_moreCount;
    UILabel *_hint;
}

- (instancetype)initWithProfiles:(NSArray<NSDictionary *> *)profiles {
    if ((self = [super initWithFrame:CGRectZero])) {
        _profiles = profiles;
        _cards = [NSMutableArray array];
        _minis = [NSMutableArray array];
        _statLines = [NSMutableArray array];

        NSMutableArray *core = [NSMutableArray array];
        NSMutableArray *more = [NSMutableArray array];
        for (NSDictionary *p in profiles) {
            if ([p[@"group"] isEqual:@"more"]) [more addObject:p]; else [core addObject:p];
        }
        _coreProfiles = core;
        _moreProfiles = more;

        // 页头：与首页、传输、我的使用同一套字号与留白
        UILabel *title = [LHTheme label:@"网盘与账号" font:[LHTheme f:25 w:UIFontWeightBold] color:[LHTheme text]];
        title.tag = 9001;
        [self addSubview:title];

        _subtitleLabel = [LHTheme label:@"账号、收藏与订阅 · 凭据只存本机" font:[LHTheme f:12 w:UIFontWeightRegular] color:[LHTheme textDim]];
        [self addSubview:_subtitleLabel];

        UIButton *info = [UIButton buttonWithType:UIButtonTypeSystem];
        info.backgroundColor = [LHTheme fill];
        info.layer.cornerRadius = 12;
        info.layer.cornerCurve = kCACornerCurveContinuous;
        [info setImage:[LHTheme symbol:@"info.circle" size:17 color:[LHTheme accent]] forState:UIControlStateNormal];
        [info addTarget:self action:@selector(infoTapped) forControlEvents:UIControlEventTouchUpInside];
        _infoButton = info;
        [self addSubview:info];

        // 登录概览：已登录 / 收藏 / 订阅
        _statsCard = [UIView new];
        _statsCard.backgroundColor = [LHTheme glassSurface];
        _statsCard.layer.cornerRadius = 18;
        _statsCard.layer.cornerCurve = kCACornerCurveContinuous;
        _statsCard.layer.borderWidth = 0.5;
        _statsCard.layer.borderColor = [[LHTheme line] CGColor];
        [self addSubview:_statsCard];

        NSArray *captions = @[@"已登录", @"收藏的分享", @"星标仓库"];
        for (NSInteger i = 0; i < 3; i++) {
            UILabel *v = [LHTheme label:@"0" font:[LHTheme f:19 w:UIFontWeightBold] color:[LHTheme text]];
            v.textAlignment = NSTextAlignmentCenter;
            v.tag = 9100 + i;
            [_statsCard addSubview:v];
            UILabel *c = [LHTheme label:captions[i] font:[LHTheme f:10.5 w:UIFontWeightMedium] color:[LHTheme textFaint]];
            c.textAlignment = NSTextAlignmentCenter;
            c.tag = 9200 + i;
            [_statsCard addSubview:c];

            UIView *ln = [UIView new];
            ln.backgroundColor = [[LHTheme line] colorWithAlphaComponent:0.9];
            ln.tag = 9300 + i;
            ln.hidden = (i == 2);
            [_statsCard addSubview:ln];
            [_statLines addObject:ln];
        }
        _loggedValue = (UILabel *)[_statsCard viewWithTag:9100];
        _favValue = (UILabel *)[_statsCard viewWithTag:9101];
        _subValue = (UILabel *)[_statsCard viewWithTag:9102];

        _coreTitle = [LHTheme label:@"可解析下载" font:[LHTheme f:12.5 w:UIFontWeightSemibold] color:[LHTheme textDim]];
        [self addSubview:_coreTitle];
        _coreCount = [LHTheme label:@"" font:[LHTheme f:10.5 w:UIFontWeightMedium] color:[LHTheme textFaint]];
        _coreCount.textAlignment = NSTextAlignmentRight;
        [self addSubview:_coreCount];

        _moreTitle = [LHTheme label:@"更多平台" font:[LHTheme f:12.5 w:UIFontWeightSemibold] color:[LHTheme textDim]];
        [self addSubview:_moreTitle];
        _moreCount = [LHTheme label:@"" font:[LHTheme f:10.5 w:UIFontWeightMedium] color:[LHTheme textFaint]];
        _moreCount.textAlignment = NSTextAlignmentRight;
        [self addSubview:_moreCount];

        for (NSDictionary *p in core) {
            LHPanAccountCard *card = [LHPanAccountCard new];
            [card configure:p];
            [card addTarget:self action:@selector(cardTapped:) forControlEvents:UIControlEventTouchUpInside];
            [self addSubview:card];
            [_cards addObject:card];
        }
        for (NSDictionary *p in more) {
            LHPanMiniCard *mini = [LHPanMiniCard new];
            [mini configure:p];
            [mini addTarget:self action:@selector(cardTapped:) forControlEvents:UIControlEventTouchUpInside];
            [self addSubview:mini];
            [_minis addObject:mini];
        }

        _hint = [LHTheme label:@"「更多平台」只保存登录态；GitHub 用访问令牌，可搜项目、下 Release。凭据存本机 Keychain，不上传服务器。"
                          font:[LHTheme f:10.5 w:UIFontWeightRegular] color:[LHTheme textFaint]];
        _hint.numberOfLines = 2;
        [self addSubview:_hint];

        [self refresh];
    }
    return self;
}

- (void)refresh {
    NSInteger in = 0;
    for (LHPanAccountCard *c in _cards) {
        [c configure:[LHPanKit loginProfileForProvider:c.providerId]];
        if ([LHPanKit isLoggedIn:c.providerId]) in++;
    }
    for (LHPanMiniCard *m in _minis) {
        [m configure:[LHPanKit loginProfileForProvider:m.providerId]];
        if ([LHPanKit isLoggedIn:m.providerId]) in++;
    }

    _loggedValue.text = [NSString stringWithFormat:@"%ld / %ld", (long)in, (long)_profiles.count];
    _favValue.text = [NSString stringWithFormat:@"%ld", (long)[LHPanBookmarks shared].favorites.count];
    _subValue.text = [NSString stringWithFormat:@"%ld", (long)_starCount];
    _coreCount.text = [NSString stringWithFormat:@"%lu 个", (unsigned long)_coreProfiles.count];
    _moreCount.text = [NSString stringWithFormat:@"%lu 个", (unsigned long)_moreProfiles.count];

    [self setNeedsLayout];
}

- (CGFloat)heightForWidth:(CGFloat)width {
    CGFloat y = 4 + 32 + 1 + 17;      // 页头
    y += 14 + LHPanStatsH;            // 统计卡
    if (_cards.count) {
        y += 22 + 16 + 10;
        NSInteger rows = (_cards.count + 1) / 2;
        y += rows * LHPanCardH + (rows - 1) * LHPanGap;
    }
    if (_minis.count) {
        y += 24 + 16 + 10;
        NSInteger rows = (_minis.count + 2) / 3;
        y += rows * LHPanMiniH + (rows - 1) * LHPanMiniGap;
    }
    y += 24 + 34 + 8;                 // 说明
    return y;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    if (w <= 40) return;
    CGFloat contentW = w - LHPanM * 2;

    UILabel *title = [self viewWithTag:9001];
    title.frame = CGRectMake(LHPanM, 4, contentW - 46, 32);
    _subtitleLabel.frame = CGRectMake(LHPanM, 37, contentW - 46, 17);
    _infoButton.frame = CGRectMake(w - LHPanM - 38, 4, 38, 38);

    CGFloat y = 4 + 32 + 1 + 17 + 14;

    _statsCard.frame = CGRectMake(LHPanM, y, contentW, LHPanStatsH);
    CGFloat sw = contentW / 3.0;
    for (NSInteger i = 0; i < 3; i++) {
        UILabel *v = [_statsCard viewWithTag:9100 + i];
        UILabel *c = [_statsCard viewWithTag:9200 + i];
        UIView *ln = [_statsCard viewWithTag:9300 + i];
        v.frame = CGRectMake(sw * i, 14, sw, 24);
        c.frame = CGRectMake(sw * i, 41, sw, 14);
        ln.frame = CGRectMake(sw * (i + 1), 15, 0.5, 42);
    }
    y += LHPanStatsH;

    if (_cards.count) {
        y += 22;
        _coreTitle.frame = CGRectMake(LHPanM, y, contentW - 90, 16);
        _coreCount.frame = CGRectMake(w - LHPanM - 90, y, 90, 16);
        y += 16 + 10;

        CGFloat cw = (contentW - LHPanGap) / 2.0;
        for (NSInteger i = 0; i < (NSInteger)_cards.count; i++) {
            NSInteger row = i / 2, col = i % 2;
            _cards[i].frame = CGRectMake(LHPanM + col * (cw + LHPanGap),
                                         y + row * (LHPanCardH + LHPanGap), cw, LHPanCardH);
        }
        NSInteger rows = (_cards.count + 1) / 2;
        y += rows * LHPanCardH + (rows - 1) * LHPanGap;
    }

    if (_minis.count) {
        y += 24;
        _moreTitle.frame = CGRectMake(LHPanM, y, contentW - 90, 16);
        _moreCount.frame = CGRectMake(w - LHPanM - 90, y, 90, 16);
        y += 16 + 10;

        CGFloat mw = (contentW - LHPanMiniGap * 2) / 3.0;
        for (NSInteger i = 0; i < (NSInteger)_minis.count; i++) {
            NSInteger row = i / 3, col = i % 3;
            _minis[i].frame = CGRectMake(LHPanM + col * (mw + LHPanMiniGap),
                                         y + row * (LHPanMiniH + LHPanMiniGap), mw, LHPanMiniH);
        }
        NSInteger rows = (_minis.count + 2) / 3;
        y += rows * LHPanMiniH + (rows - 1) * LHPanMiniGap;
    }

    y += 24;
    _hint.frame = CGRectMake(LHPanM, y, contentW, 34);
}

- (void)cardTapped:(UIControl *)card {
    NSString *pid = nil;
    if ([card isKindOfClass:LHPanAccountCard.class]) pid = ((LHPanAccountCard *)card).providerId;
    else if ([card isKindOfClass:LHPanMiniCard.class]) pid = ((LHPanMiniCard *)card).providerId;
    if (pid.length && self.onTap) self.onTap(pid);
}

- (void)infoTapped {
    if (self.onInfo) self.onInfo();
}

@end

#pragma mark - 收藏单元格

@interface LHPanBookmarkCell : UITableViewCell
@property (nonatomic, strong) UIView *card;
@property (nonatomic, strong) UIView *iconBox;
@property (nonatomic, strong) UIImageView *icon;
@property (nonatomic, strong) UILabel *name;
@property (nonatomic, strong) UILabel *sub;
@property (nonatomic, strong) UILabel *badge;
@property (nonatomic, strong) UIImageView *chevron;
- (void)configure:(LHPanBookmark *)bm;
@end

@implementation LHPanBookmarkCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
        self.backgroundColor = UIColor.clearColor;
        self.selectionStyle = UITableViewCellSelectionStyleNone;

        _card = [LHTheme glassCell];
        _card.layer.cornerRadius = 18;
        _card.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:_card];

        _iconBox = [UIView new];
        _iconBox.translatesAutoresizingMaskIntoConstraints = NO;
        _iconBox.layer.cornerRadius = 11;
        _iconBox.layer.cornerCurve = kCACornerCurveContinuous;
        [_card addSubview:_iconBox];

        _icon = [[UIImageView alloc] init];
        _icon.contentMode = UIViewContentModeScaleAspectFit;
        _icon.translatesAutoresizingMaskIntoConstraints = NO;
        [_iconBox addSubview:_icon];

        _name = [LHTheme label:@"" font:[LHTheme f:14 w:UIFontWeightSemibold] color:[LHTheme text]];
        _name.translatesAutoresizingMaskIntoConstraints = NO;
        _name.lineBreakMode = NSLineBreakByTruncatingMiddle;
        [_card addSubview:_name];

        _sub = [LHTheme label:@"" font:[LHTheme f:11 w:UIFontWeightRegular] color:[LHTheme textFaint]];
        _sub.translatesAutoresizingMaskIntoConstraints = NO;
        _sub.lineBreakMode = NSLineBreakByTruncatingMiddle;
        [_card addSubview:_sub];

        _badge = [LHTheme label:@"" font:[LHTheme f:10.5 w:UIFontWeightBold] color:[LHTheme hex:0xE0603A]];
        _badge.textAlignment = NSTextAlignmentCenter;
        _badge.backgroundColor = [[LHTheme hex:0xE0603A] colorWithAlphaComponent:0.14];
        _badge.layer.cornerRadius = 9;
        _badge.clipsToBounds = YES;
        _badge.translatesAutoresizingMaskIntoConstraints = NO;
        [_card addSubview:_badge];

        _chevron = [[UIImageView alloc] initWithImage:[LHTheme symbol:@"chevron.right" size:11 color:[LHTheme textFaint]]];
        _chevron.translatesAutoresizingMaskIntoConstraints = NO;
        [_card addSubview:_chevron];

        [NSLayoutConstraint activateConstraints:@[
            [_card.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:18],
            [_card.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-18],
            [_card.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:4],
            [_card.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-4],

            [_iconBox.leadingAnchor constraintEqualToAnchor:_card.leadingAnchor constant:13],
            [_iconBox.centerYAnchor constraintEqualToAnchor:_card.centerYAnchor],
            [_iconBox.widthAnchor constraintEqualToConstant:38],
            [_iconBox.heightAnchor constraintEqualToConstant:38],

            [_icon.centerXAnchor constraintEqualToAnchor:_iconBox.centerXAnchor],
            [_icon.centerYAnchor constraintEqualToAnchor:_iconBox.centerYAnchor],
            [_icon.widthAnchor constraintEqualToConstant:19],
            [_icon.heightAnchor constraintEqualToConstant:19],

            [_name.leadingAnchor constraintEqualToAnchor:_iconBox.trailingAnchor constant:12],
            [_name.topAnchor constraintEqualToAnchor:_card.topAnchor constant:14],
            [_name.trailingAnchor constraintLessThanOrEqualToAnchor:_badge.leadingAnchor constant:-8],

            [_sub.leadingAnchor constraintEqualToAnchor:_name.leadingAnchor],
            [_sub.topAnchor constraintEqualToAnchor:_name.bottomAnchor constant:3],
            [_sub.trailingAnchor constraintLessThanOrEqualToAnchor:_chevron.leadingAnchor constant:-8],

            [_chevron.trailingAnchor constraintEqualToAnchor:_card.trailingAnchor constant:-13],
            [_chevron.centerYAnchor constraintEqualToAnchor:_card.centerYAnchor],
            [_chevron.widthAnchor constraintEqualToConstant:9],
            [_chevron.heightAnchor constraintEqualToConstant:13],

            [_badge.trailingAnchor constraintEqualToAnchor:_chevron.leadingAnchor constant:-8],
            [_badge.centerYAnchor constraintEqualToAnchor:_card.centerYAnchor],
            [_badge.widthAnchor constraintGreaterThanOrEqualToConstant:30],
            [_badge.heightAnchor constraintEqualToConstant:18]
        ]];
    }
    return self;
}

- (void)configure:(LHPanBookmark *)bm {
    UIColor *tint = [LHTheme hex:bm.tint ?: 0x6E7BF0];
    _iconBox.backgroundColor = [tint colorWithAlphaComponent:[LHTheme isDark] ? 0.24 : 0.13];
    _icon.image = [LHTheme symbol:bm.icon.length ? bm.icon : @"folder.fill" size:18 color:tint];
    _name.text = bm.title.length ? bm.title : bm.platform;
    _sub.text = bm.subtitleText;

    BOOL showBadge = bm.newCount > 0;
    _badge.hidden = !showBadge;
    if (showBadge) {
        _badge.text = bm.newCount > 99 ? @"+99" : [NSString stringWithFormat:@"+%ld", (long)bm.newCount];
    }
    _card.backgroundColor = showBadge ? [[LHTheme hex:0xE0603A] colorWithAlphaComponent:0.05] : [LHTheme glassSurface];
}

- (void)prepareForReuse {
    [super prepareForReuse];
    self.badge.hidden = YES;
    self.badge.text = @"";
}

@end

#pragma mark - 星标仓库单元格

@interface LHStarRepoCell : UITableViewCell
@property (nonatomic, strong) UIView *card;
@property (nonatomic, strong) UIImageView *avatar;
@property (nonatomic, strong) UILabel *name;
@property (nonatomic, strong) UILabel *desc;
@property (nonatomic, strong) UILabel *meta;
@property (nonatomic, strong) UIImageView *chevron;
- (void)configure:(LHGithubRepo *)repo;
@end

static NSCache *LHStarAvatarCache(void) {
    static NSCache *cache = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSCache new]; cache.countLimit = 160; });
    return cache;
}

static void LHStarLoadAvatar(NSString *url, UIImageView *iv) {
    UIImage *placeholder = [LHTheme symbol:@"person.crop.circle.fill" size:24 color:[LHTheme textFaint]];
    if (url.length == 0) { iv.image = placeholder; return; }
    UIImage *hit = [LHStarAvatarCache() objectForKey:url];
    if (hit) { iv.image = hit; return; }
    iv.image = placeholder;
    NSURL *u = [NSURL URLWithString:url];
    if (!u) return;
    [[NSURLSession.sharedSession dataTaskWithURL:u completionHandler:^(NSData *data, NSURLResponse *resp, NSError *error) {
        if (!data.length) return;
        UIImage *img = [UIImage imageWithData:data];
        if (!img) return;
        [LHStarAvatarCache() setObject:img forKey:url];
        dispatch_async(dispatch_get_main_queue(), ^{ iv.image = img; });
    }] resume];
}

static NSString *LHStarCount(NSInteger n) {
    if (n >= 10000) return [NSString stringWithFormat:@"%.1f 万", n / 10000.0];
    if (n >= 1000) return [NSString stringWithFormat:@"%.1fk", n / 1000.0];
    return [NSString stringWithFormat:@"%ld", (long)n];
}

@implementation LHStarRepoCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
        self.backgroundColor = UIColor.clearColor;
        self.selectionStyle = UITableViewCellSelectionStyleNone;

        _card = [LHTheme glassCell];
        _card.layer.cornerRadius = 16;
        _card.layer.cornerCurve = kCACornerCurveContinuous;
        _card.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:_card];

        _avatar = [[UIImageView alloc] init];
        _avatar.contentMode = UIViewContentModeScaleAspectFill;
        _avatar.layer.cornerRadius = 17;
        _avatar.clipsToBounds = YES;
        _avatar.backgroundColor = [LHTheme fill];
        _avatar.translatesAutoresizingMaskIntoConstraints = NO;
        [_card addSubview:_avatar];

        _name = [LHTheme label:@"" font:[LHTheme f:13.5 w:UIFontWeightSemibold] color:[LHTheme text]];
        _name.translatesAutoresizingMaskIntoConstraints = NO;
        _name.lineBreakMode = NSLineBreakByTruncatingMiddle;
        [_card addSubview:_name];

        _desc = [LHTheme label:@"" font:[LHTheme f:11 w:UIFontWeightRegular] color:[LHTheme textDim]];
        _desc.numberOfLines = 2;
        _desc.translatesAutoresizingMaskIntoConstraints = NO;
        [_card addSubview:_desc];

        _meta = [LHTheme label:@"" font:[LHTheme f:10 w:UIFontWeightRegular] color:[LHTheme textFaint]];
        _meta.translatesAutoresizingMaskIntoConstraints = NO;
        [_card addSubview:_meta];

        _chevron = [[UIImageView alloc] initWithImage:[LHTheme symbol:@"chevron.right" size:11 color:[LHTheme textFaint]]];
        _chevron.translatesAutoresizingMaskIntoConstraints = NO;
        [_card addSubview:_chevron];

        [NSLayoutConstraint activateConstraints:@[
            [_card.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:18],
            [_card.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-18],
            [_card.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:4],
            [_card.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-4],

            [_avatar.leadingAnchor constraintEqualToAnchor:_card.leadingAnchor constant:13],
            [_avatar.topAnchor constraintEqualToAnchor:_card.topAnchor constant:14],
            [_avatar.widthAnchor constraintEqualToConstant:34],
            [_avatar.heightAnchor constraintEqualToConstant:34],

            [_name.leadingAnchor constraintEqualToAnchor:_avatar.trailingAnchor constant:11],
            [_name.topAnchor constraintEqualToAnchor:_card.topAnchor constant:12],
            [_name.trailingAnchor constraintEqualToAnchor:_card.trailingAnchor constant:-28],

            [_desc.leadingAnchor constraintEqualToAnchor:_name.leadingAnchor],
            [_desc.topAnchor constraintEqualToAnchor:_name.bottomAnchor constant:2],
            [_desc.trailingAnchor constraintEqualToAnchor:_card.trailingAnchor constant:-28],

            [_meta.leadingAnchor constraintEqualToAnchor:_name.leadingAnchor],
            [_meta.bottomAnchor constraintEqualToAnchor:_card.bottomAnchor constant:-11],
            [_meta.trailingAnchor constraintEqualToAnchor:_card.trailingAnchor constant:-28],

            [_chevron.trailingAnchor constraintEqualToAnchor:_card.trailingAnchor constant:-13],
            [_chevron.centerYAnchor constraintEqualToAnchor:_card.centerYAnchor],
            [_chevron.widthAnchor constraintEqualToConstant:9],
            [_chevron.heightAnchor constraintEqualToConstant:13]
        ]];
    }
    return self;
}

- (void)configure:(LHGithubRepo *)repo {
    NSMutableAttributedString *title = [[NSMutableAttributedString alloc] init];
    if (repo.owner.length) {
        [title appendAttributedString:[[NSAttributedString alloc] initWithString:[repo.owner stringByAppendingString:@" / "]
            attributes:@{NSForegroundColorAttributeName: [LHTheme textDim],
                         NSFontAttributeName: [LHTheme f:12.5 w:UIFontWeightRegular]}]];
    }
    [title appendAttributedString:[[NSAttributedString alloc] initWithString:repo.name.length ? repo.name : repo.fullName
        attributes:@{NSForegroundColorAttributeName: [LHTheme accent],
                     NSFontAttributeName: [LHTheme f:13.5 w:UIFontWeightSemibold]}]];
    _name.attributedText = title;

    _desc.text = repo.summary.length ? repo.summary : @"作者没有写简介";

    NSMutableArray *bits = [NSMutableArray array];
    if (repo.language.length) [bits addObject:repo.language];
    [bits addObject:[NSString stringWithFormat:@"★ %@", LHStarCount(repo.stars)]];
    if (repo.updatedText.length) [bits addObject:[@"更新 " stringByAppendingString:repo.updatedText]];
    _meta.text = [bits componentsJoinedByString:@"   ·   "];

    LHStarLoadAvatar(repo.avatar, _avatar);
}

@end

#pragma mark - 收藏 / 订阅切换头

@interface LHPanSegmentHeader : UIView
@property (nonatomic, strong) UISegmentedControl *segment;
@property (nonatomic, strong) UIButton *refresh;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, copy) void (^onMode)(NSInteger mode);
@property (nonatomic, copy) void (^onRefresh)(void);
- (void)configureFavorites:(NSInteger)fav subscriptions:(NSInteger)sub mode:(NSInteger)mode checking:(BOOL)checking;
@end

@implementation LHPanSegmentHeader {
    UIVisualEffectView *_blur;
    UIView *_line;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = [LHTheme bg];

        _blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterial]];
        _blur.userInteractionEnabled = NO;
        [self addSubview:_blur];

        _line = [UIView new];
        _line.backgroundColor = [LHTheme line];
        _line.userInteractionEnabled = NO;
        [self addSubview:_line];

        _segment = [[UISegmentedControl alloc] initWithItems:@[@"收藏", @"订阅"]];
        _segment.selectedSegmentIndex = 0;
        if (@available(iOS 13.0, *)) {
            _segment.selectedSegmentTintColor = [LHTheme isDark] ? [LHTheme hex:0x3A465C] : UIColor.whiteColor;
            [_segment setTitleTextAttributes:@{NSForegroundColorAttributeName: [LHTheme textDim],
                                               NSFontAttributeName: [LHTheme f:13 w:UIFontWeightMedium]}
                                    forState:UIControlStateNormal];
            [_segment setTitleTextAttributes:@{NSForegroundColorAttributeName: [LHTheme text],
                                               NSFontAttributeName: [LHTheme f:13 w:UIFontWeightSemibold]}
                                    forState:UIControlStateSelected];
        }
        _segment.backgroundColor = [LHTheme fill];
        [_segment addTarget:self action:@selector(modeChanged) forControlEvents:UIControlEventValueChanged];
        [self addSubview:_segment];

        _refresh = [UIButton buttonWithType:UIButtonTypeSystem];
        [_refresh setImage:[LHTheme symbol:@"arrow.clockwise" size:15 color:[LHTheme accent]] forState:UIControlStateNormal];
        _refresh.backgroundColor = [[LHTheme accent] colorWithAlphaComponent:0.12];
        _refresh.layer.cornerRadius = 17;
        _refresh.layer.cornerCurve = kCACornerCurveContinuous;
        [_refresh addTarget:self action:@selector(refreshTapped) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_refresh];

        _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        _spinner.color = [LHTheme accent];
        _spinner.hidesWhenStopped = YES;
        _spinner.hidden = YES;
        [self addSubview:_spinner];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    _blur.frame = self.bounds;
    _line.frame = CGRectMake(18, h - 0.5, w - 36, 0.5);
    _segment.frame = CGRectMake(18, (h - 34) / 2, w - 36 - 44, 34);
    _refresh.frame = CGRectMake(w - 18 - 34, (h - 34) / 2, 34, 34);
    _spinner.center = CGPointMake(w - 18 - 17, h / 2);
}

- (void)configureFavorites:(NSInteger)fav subscriptions:(NSInteger)sub mode:(NSInteger)mode checking:(BOOL)checking {
    [_segment setTitle:[NSString stringWithFormat:@"收藏 %ld", (long)fav] forSegmentAtIndex:0];
    [_segment setTitle:[NSString stringWithFormat:@"订阅 %ld", (long)sub] forSegmentAtIndex:1];
    _segment.selectedSegmentIndex = mode;

    _refresh.hidden = checking;
    _spinner.hidden = !checking;
    if (checking) [_spinner startAnimating]; else [_spinner stopAnimating];
    [self setNeedsLayout];
}

- (void)modeChanged {
    if (self.onMode) self.onMode(_segment.selectedSegmentIndex);
}

- (void)refreshTapped {
    if (self.onRefresh) self.onRefresh();
}

@end

#pragma mark - 网盘板块

@interface LHPanCenterViewController () <UITableViewDataSource, UITableViewDelegate>

@property (nonatomic, strong) UITableView *table;
@property (nonatomic, strong) LHPanAccountPanel *head;
@property (nonatomic, strong) NSArray<LHPanBookmark *> *rows;
@property (nonatomic, strong) NSArray<LHGithubRepo *> *stars;   // 订阅：GitHub 星标仓库
@property (nonatomic, copy) NSString *starsError;
@property (nonatomic, assign) BOOL loadingStars;
@property (nonatomic, assign) NSInteger starsToken;   // 请求序号：Star / 取消后丢掉在途的旧列表
@property (nonatomic, assign) BOOL starsDirty;        // 别处改过 Star，下次进订阅要重新拉
@property (nonatomic, assign) NSInteger mode;         // 0 收藏 / 1 订阅
@property (nonatomic, assign) BOOL checking;
@property (nonatomic, assign) BOOL githubChecked;

@end

@implementation LHPanCenterViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.clearColor;
    self.title = @"网盘";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.mode = 0;

    UIView *bg = [LHUIStyle backdrop];
    bg.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:bg];
    [NSLayoutConstraint activateConstraints:@[
        [bg.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [bg.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [bg.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [bg.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];

    self.table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.table.translatesAutoresizingMaskIntoConstraints = NO;
    self.table.backgroundColor = UIColor.clearColor;
    self.table.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.table.dataSource = self;
    self.table.delegate = self;
    self.table.rowHeight = 78;
    self.table.sectionHeaderHeight = 56;
    self.table.sectionFooterHeight = UITableViewAutomaticDimension;
    self.table.contentInset = UIEdgeInsetsMake(0, 0, 24, 0);
    if (@available(iOS 15.0, *)) self.table.sectionHeaderTopPadding = 0;
    [self.view addSubview:self.table];
    // 单元格自己已经有 18 的内边距，表格只按整屏铺，否则会和页头差出两层留白
    [LHUIStyle pinColumn:self.table to:self.view inset:0 maxWidth:[LHUIStyle contentMaxWidth] + 36];
    [NSLayoutConstraint activateConstraints:@[
        [self.table.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.table.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];

    UIRefreshControl *rc = [UIRefreshControl new];
    [rc addTarget:self action:@selector(pulled) forControlEvents:UIControlEventValueChanged];
    self.table.refreshControl = rc;

    [self rebuildHeader];
    [self reloadRows];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(bookmarksChanged)
                                                 name:LHPanBookmarksDidChangeNotification
                                               object:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    // 根页用自绘页头；从「我的」推入时保留导航栏，方便返回
    BOOL isRoot = (self.navigationController.viewControllers.firstObject == self);
    [self.navigationController setNavigationBarHidden:isRoot animated:NO];
    [self refreshHead];
    [self reloadRows];

    // 首次进页面时补一次 GitHub 账号名；内置令牌已经有账号名就不再请求
    if (!self.githubChecked && [LHStore shared].githubToken.length && [LHStore shared].githubLogin.length == 0) {
        self.githubChecked = YES;
        __weak typeof(self) weakSelf = self;
        [LHSearchKit fetchGithubUserWithToken:nil completion:^(NSString *login, NSString *name, NSString *avatar, NSString *error) {
            if (login.length) [weakSelf refreshHead];
        }];
    }
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (self.navigationController.viewControllers.firstObject == self) {
        [self.navigationController setNavigationBarHidden:NO animated:animated];
    }
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat w = self.table.bounds.size.width;
    if (w <= 40 || !self.head) return;
    CGFloat h = [self.head heightForWidth:w];
    CGRect f = self.head.frame;
    if (fabs(f.size.height - h) > 0.5 || fabs(f.size.width - w) > 0.5) {
        self.head.frame = CGRectMake(0, 0, w, h);
        self.table.tableHeaderView = self.head;
    }
}

- (void)rebuildHeader {
    // 表格限宽后，页头跟着表格宽度走；首次布局前用「内容列 + 两侧留白」估算
    CGFloat tw = self.table.bounds.size.width;
    CGFloat w = tw > 40 ? tw : MIN(self.view.bounds.size.width, [LHUIStyle contentMaxWidth] + 36);
    LHPanAccountPanel *panel = [[LHPanAccountPanel alloc] initWithProfiles:[LHPanKit loginProfiles]];
    panel.frame = CGRectMake(0, 0, w, [panel heightForWidth:w]);

    __weak typeof(self) weakSelf = self;
    panel.onTap = ^(NSString *pid) { [weakSelf accountTapped:pid]; };
    panel.onInfo = ^{
        UIAlertController *a = [UIAlertController alertControllerWithTitle:@"账号与凭据"
                                                                  message:@"登录页就是各家网盘的官方网页，App 不接触密码。\n\n「可解析下载」的平台能直接列分享目录、取单文件直链；「更多平台」只保存登录态，分享页在内置浏览器里打开，用嗅探或网页本身的下载按钮取文件。\n\nGitHub 用 Personal Access Token 登录，令牌相当于一把只能访问公开仓库的钥匙；失效或想换账号时在这里随时更换、退出。\n\n登录成功后只把 Cookie / Token 收下来存进本机 Keychain（伪签名环境下回退到 App 沙盒），不会上传到任何服务器。\n\n分享目录的「收藏 / 订阅」只保存链接、目录 ID 与文件名快照，同样只在本机。"
                                                           preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
        [weakSelf presentViewController:a animated:YES completion:nil];
    };
    self.head = panel;
    self.table.tableHeaderView = panel;
    [self.view setNeedsLayout];
}

- (void)refreshHead {
    self.head.starCount = (NSInteger)self.stars.count;
    [self.head refresh];
}

- (void)reloadRows {
    if (self.mode == 0) {
        self.rows = [LHPanBookmarks shared].favorites;
        [self.table reloadData];
        return;
    }
    [self.table reloadData];
    if (!self.stars || self.starsDirty) [self reloadStars];
}

- (void)bookmarksChanged {
    // 仓库页点了 Star / 取消 Star，或者收藏有变动，都标记成「订阅需要重拉」
    self.starsDirty = YES;
    if (self.mode == 1) {
        [self reloadStars];
    } else {
        [self reloadRows];
    }
    [self refreshHead];
}

#pragma mark 账号

- (void)accountTapped:(NSString *)pid {
    NSDictionary *profile = [LHPanKit loginProfileForProvider:pid];
    if (!profile) return;

    if ([pid isEqualToString:@"github"]) {
        [self showGithubSheet];
        return;
    }

    if (![LHPanKit isLoggedIn:pid]) {
        [self presentLogin:pid];
        return;
    }

    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:profile[@"name"]
                                                                  message:[LHPanKit statusTextForProvider:pid]
                                                           preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    [sheet addAction:[UIAlertAction actionWithTitle:@"重新登录 / 换个账号" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        // 先清网页会话，否则登录页会直接是旧账号的已登录状态
        [LHPanKit purgeWebSessionForProvider:pid completion:^{
            dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf presentLogin:pid]; });
        }];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"退出登录" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [LHUIStyle confirm:weakSelf
                     title:@"退出登录？"
                   message:@"只清除本机保存的登录信息，不影响网盘账号本身；下次取直链时需要重新登录。"
              destructive:YES
                completion:^{
            [LHPanKit clearCredentialForProvider:pid];
            [weakSelf refreshHead];
            [LHTools toast:@"已退出登录"];
        }];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"手动粘贴 Cookie（旧方式）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [weakSelf promptCookie:pid];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = self.head;
    sheet.popoverPresentationController.sourceRect = self.head.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}

#pragma mark GitHub 账号

- (void)showGithubSheet {
    BOOL logged = [LHPanKit isLoggedIn:@"github"];
    NSString *login = [LHStore shared].githubLogin;
    NSString *message;
    if (logged) {
        message = [NSString stringWithFormat:@"已登录%@\n令牌 %@ · 每小时 5000 次请求",
                   login.length ? [NSString stringWithFormat:@" · @%@", login] : @"",
                   LHMaskToken([LHStore shared].githubToken)];
    } else {
        message = @"用 Personal Access Token 登录后，可以搜索全部公开仓库，下载 Release 资产和源码 ZIP。";
    }

    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"GitHub"
                                                                  message:message
                                                           preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    // 浏览不需要登录：公开仓库、文件、Release 匿名也能看，登录后才解锁代码搜索 / Star / 建仓
    [sheet addAction:[UIAlertAction actionWithTitle:@"浏览 GitHub 社区" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        LHGithubHomeController *vc = [LHGithubHomeController new];
        vc.hidesBottomBarWhenPushed = YES;
        [weakSelf.navigationController pushViewController:vc animated:YES];
    }]];
    if (logged) {
        [sheet addAction:[UIAlertAction actionWithTitle:@"更新账号信息" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [LHTools toast:@"正在读取 GitHub 账号…"];
            [LHSearchKit fetchGithubUserWithToken:nil completion:^(NSString *login, NSString *name, NSString *avatar, NSString *error) {
                [weakSelf refreshHead];
                [LHTools toast:error.length ? error : [NSString stringWithFormat:@"已登录 · @%@", login]];
            }];
        }]];
        [sheet addAction:[UIAlertAction actionWithTitle:@"更换访问令牌" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [weakSelf promptGithubToken];
        }]];
        [sheet addAction:[UIAlertAction actionWithTitle:@"退出登录" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
            [LHUIStyle confirm:weakSelf
                         title:@"退出 GitHub？"
                       message:@"只清除本机保存的访问令牌，不影响 GitHub 账号；搜索与下载公开仓库仍可匿名使用。"
                  destructive:YES
                    completion:^{
                [LHPanKit clearCredentialForProvider:@"github"];
                [weakSelf refreshHead];
                [LHTools toast:@"已退出 GitHub"];
            }];
        }]];
    } else {
        [sheet addAction:[UIAlertAction actionWithTitle:@"填写访问令牌" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [weakSelf promptGithubToken];
        }]];
        [sheet addAction:[UIAlertAction actionWithTitle:@"打开令牌生成页" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [LHTools openURL:@"https://github.com/settings/tokens"];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = self.head;
    sheet.popoverPresentationController.sourceRect = self.head.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)promptGithubToken {
    __weak typeof(self) weakSelf = self;
    [LHUIStyle input:self
               title:@"GitHub 访问令牌"
             message:@"在 GitHub → Settings → Developer settings → Personal access tokens 生成。\nclassic token 勾选 public_repo 即可；fine-grained token 给 Public repositories 的只读权限。"
                text:[LHStore shared].githubToken
         placeholder:@"ghp_…"
          completion:^(NSString *value) {
        NSString *token = [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (token.length == 0) {
            [LHTools toast:@"令牌不能为空；要清除请用「退出登录」"];
            return;
        }
        [LHTools toast:@"正在验证令牌…"];
        [LHSearchKit fetchGithubUserWithToken:token completion:^(NSString *login, NSString *name, NSString *avatar, NSString *error) {
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            if (error.length) {
                UIAlertController *a = [UIAlertController alertControllerWithTitle:@"令牌不可用"
                                                                           message:error
                                                                    preferredStyle:UIAlertControllerStyleAlert];
                [a addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
                [self presentViewController:a animated:YES completion:nil];
                return;
            }
            [LHStore shared].githubToken = token;
            [LHStore shared].githubLogin = login;
            [[LHStore shared] save];
            [self refreshHead];
            [LHTools toast:[NSString stringWithFormat:@"已登录 · @%@", login]];
        }];
    }];
}

- (void)presentLogin:(NSString *)pid {
    LHPanLoginController *vc = [[LHPanLoginController alloc] initWithProvider:pid];
    vc.modalPresentationStyle = UIModalPresentationFullScreen;
    __weak typeof(self) weakSelf = self;
    vc.onFinished = ^(BOOL ok, NSString *nickname) {
        [weakSelf refreshHead];
        if (!ok) return;
        [LHTools toast:nickname.length ? [NSString stringWithFormat:@"已登录 · %@", nickname] : @"登录成功"];
    };
    [self presentViewController:vc animated:YES completion:nil];
}

- (void)promptCookie:(NSString *)pid {
    NSDictionary *field = [LHPanKit cookieFields][pid];
    NSString *cur = [LHPanKit cookieForProvider:pid];
    __weak typeof(self) weakSelf = self;
    [LHUIStyle input:self
               title:field[@"name"] ?: @"Cookie"
             message:[NSString stringWithFormat:@"%@\n\n填整条 Cookie，留空即清除。一般不推荐，网页登录更方便。", field[@"hint"] ?: @""]
                text:cur
         placeholder:@"粘贴 Cookie"
          completion:^(NSString *value) {
        NSString *trimmed = [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (trimmed.length) {
            LHPanCredential *cred = [LHPanCredential new];
            cred.providerId = pid;
            cred.cookie = trimmed;
            [LHPanKit saveCredential:cred forProvider:pid];
        } else {
            [LHPanKit clearCredentialForProvider:pid];
        }
        [weakSelf refreshHead];
        [LHTools toast:trimmed.length ? @"已保存" : @"已清除"];
    }];
}

#pragma mark 订阅检查

- (void)pulled {
    [self checkSubscriptions];
}

- (void)checkSubscriptions {
    if (self.mode == 1) {
        // 订阅是远端列表，刷新时直接重拉；即使上一次还在路上也作废重来
        [self reloadStars];
        return;
    }
    if (self.checking) {
        [self.table.refreshControl endRefreshing];
        return;
    }

    [self reloadRows];
    [self refreshHead];
    if ([LHPanBookmarks shared].subscriptions.count == 0) {
        [self.table.refreshControl endRefreshing];
        [LHTools toast:@"收藏列表已刷新"];
        return;
    }

    // 收藏里也可能有「订阅更新」的文件夹，顺手把新增文件数刷出来
    self.checking = YES;
    [self.table reloadSections:[NSIndexSet indexSetWithIndex:0] withRowAnimation:UITableViewRowAnimationNone];
    __weak typeof(self) weakSelf = self;
    [[LHPanBookmarks shared] refreshSubscriptionsWithProgress:^(NSInteger done, NSInteger total, NSInteger added) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        [self reloadRows];
        if (done == 1) [LHTools toast:@"正在检查更新…"];
    } completion:^(NSString *summary) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self.checking = NO;
        [self.table.refreshControl endRefreshing];
        [self.table reloadSections:[NSIndexSet indexSetWithIndex:0] withRowAnimation:UITableViewRowAnimationNone];
        [self reloadRows];
        [LHTools toast:summary];
    }];
}

#pragma mark 订阅：GitHub 星标

- (void)reloadStars {
    // 已经有一次请求在跑：作废它再发新的，否则下拉刷新会一直转圈、列表停在旧数据
    if (self.loadingStars) {
        self.starsToken += 1;
        self.loadingStars = NO;
        self.checking = NO;
        [self.table.refreshControl endRefreshing];
    }
    [self loadStars];
}

- (void)loadStars {
    if (self.loadingStars) return;
    if (![LHSearchKit hasGithubToken]) {
        self.stars = @[];
        self.starsError = @"还没有登录 GitHub。点上面的 GitHub 卡片填访问令牌，之后在仓库页点 Star 就会出现在这里。";
        self.checking = NO;
        self.starsDirty = NO;
        [self.table.refreshControl endRefreshing];
        [self.table reloadData];
        [self refreshHead];
        return;
    }

    self.loadingStars = YES;
    self.checking = YES;
    self.starsDirty = NO;
    NSInteger token = ++self.starsToken;
    [self.table reloadSections:[NSIndexSet indexSetWithIndex:0] withRowAnimation:UITableViewRowAnimationNone];

    __weak typeof(self) weakSelf = self;
    [LHSearchKit ghStarredRepos:1 completion:^(NSArray<LHGithubRepo *> *repos, BOOL hasMore, NSString *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || token != self.starsToken) return;   // 过期结果，丢掉
        self.loadingStars = NO;
        self.checking = NO;
        [self.table.refreshControl endRefreshing];
        if (error.length && repos.count == 0) {
            self.starsError = error;
            self.starsDirty = YES;   // 下次进页面再补拉一次
        } else {
            self.stars = repos ?: @[];
            self.starsError = nil;
        }
        [self.table reloadSections:[NSIndexSet indexSetWithIndex:0] withRowAnimation:UITableViewRowAnimationNone];
        [self refreshHead];
        if (error.length && repos.count == 0) [LHTools toast:error];
    }];
}

#pragma mark 表格

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 1; }

- (NSInteger)rowCount {
    return self.mode == 1 ? (NSInteger)self.stars.count : (NSInteger)self.rows.count;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    NSInteger n = [self rowCount];
    return n ? n : 1;
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    LHPanSegmentHeader *h = [[LHPanSegmentHeader alloc] initWithFrame:CGRectMake(0, 0, tableView.bounds.size.width, 56)];
    [h configureFavorites:[LHPanBookmarks shared].favorites.count
            subscriptions:self.stars.count
                     mode:self.mode
                 checking:self.checking];
    __weak typeof(self) weakSelf = self;
    h.onMode = ^(NSInteger mode) {
        weakSelf.mode = mode;
        [weakSelf reloadRows];
        [weakSelf.table reloadSections:[NSIndexSet indexSetWithIndex:0] withRowAnimation:UITableViewRowAnimationFade];
    };
    h.onRefresh = ^{ [weakSelf checkSubscriptions]; };
    return h;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if ([self rowCount] == 0) return nil;
    return self.mode == 1
        ? @"Star 同步自你的 GitHub 账号 · 左滑取消 · 下拉重新拉取"
        : @"收藏只保存网盘分享的入口；点右上角刷新会顺手检查订阅更新，新增文件标 +N。";
}

- (void)tableView:(UITableView *)tableView willDisplayFooterView:(UIView *)view forSection:(NSInteger)section {
    if ([view isKindOfClass:UITableViewHeaderFooterView.class]) {
        UITableViewHeaderFooterView *f = (UITableViewHeaderFooterView *)view;
        f.textLabel.textColor = [LHTheme textFaint];
        f.textLabel.font = [LHTheme f:11 w:UIFontWeightRegular];
    }
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    if ([self rowCount] == 0) return 300;
    return self.mode == 1 ? 92 : 78;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if ([self rowCount] == 0) {
        BOOL github = self.mode == 1;
        // 空态文案随登录态、错误变化，不做复用，省得拿到上一次的说明
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        cell.backgroundColor = UIColor.clearColor;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        NSString *title = github ? @"还没有 Star 的仓库" : @"还没有收藏的文件夹";
        NSString *subtitle;
        if (github) {
            if (self.starsError.length) {
                title = @"Star 列表没有读出来";
                subtitle = self.starsError;
            } else if (self.loadingStars) {
                title = @"正在同步 Star";
                subtitle = @"稍等，正在读取你 Star 的仓库";
            } else {
                subtitle = @"在 GitHub 仓库页点右上角 Star，就会收进这里；下拉可以重新同步";
            }
        } else {
            subtitle = @"打开任意网盘分享，进入文件夹后点右上角星标，就能在这里一键回来";
        }
        UIView *box = [LHUIStyle emptyState:github ? @"star" : @"folder.badge.plus"
                                      title:title
                                   subtitle:subtitle];
        box.tag = 701;
        box.translatesAutoresizingMaskIntoConstraints = NO;
        [cell.contentView addSubview:box];
        [NSLayoutConstraint activateConstraints:@[
            [box.centerXAnchor constraintEqualToAnchor:cell.contentView.centerXAnchor],
            [box.centerYAnchor constraintEqualToAnchor:cell.contentView.centerYAnchor constant:-10],
            [box.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor constant:24],
            [box.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor constant:-24]
        ]];
        return cell;
    }

    if (self.mode == 1) {
        static NSString *sid = @"star";
        LHStarRepoCell *cell = [tableView dequeueReusableCellWithIdentifier:sid];
        if (!cell) cell = [[LHStarRepoCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:sid];
        [cell configure:self.stars[indexPath.row]];
        return cell;
    }

    static NSString *cid = @"bm";
    LHPanBookmarkCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) cell = [[LHPanBookmarkCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cid];
    [cell configure:self.rows[indexPath.row]];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if ([self rowCount] == 0) return;
    if (self.mode == 1) {
        if (indexPath.row >= (NSInteger)self.stars.count) return;
        LHGithubRepoController *vc = [[LHGithubRepoController alloc] initWithRepo:self.stars[indexPath.row]];
        vc.hidesBottomBarWhenPushed = YES;
        [self.navigationController pushViewController:vc animated:YES];
        return;
    }
    [self openBookmark:self.rows[indexPath.row] indexPath:indexPath];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    if ([self rowCount] == 0) return nil;
    __weak typeof(self) weakSelf = self;

    if (self.mode == 1) {
        LHGithubRepo *repo = self.stars[indexPath.row];
        UIContextualAction *unstar = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive
                                                                             title:@"取消 Star"
                                                                           handler:^(UIContextualAction *action, UIView *source, void (^done)(BOOL)) {
            [LHSearchKit ghSetStarred:NO fullName:repo.fullName completion:^(NSString *error) {
                __strong typeof(weakSelf) self = weakSelf;
                if (!self) return;
                if (error.length) {
                    [LHTools toast:error];
                    done(NO);
                    return;
                }
                // 列表可能已经被后台请求换成了新数组，用对象身份删会删不掉，这里按 fullName 过滤
                NSMutableArray<LHGithubRepo *> *left = [NSMutableArray array];
                for (LHGithubRepo *r in self.stars) {
                    if (![r.fullName isEqualToString:repo.fullName]) [left addObject:r];
                }
                self.stars = left;
                self.starsError = nil;
                self.starsDirty = NO;
                // 作废还在路上的旧列表，免得它回来又把这一行加回去
                self.starsToken += 1;
                self.loadingStars = NO;
                self.checking = NO;
                [self.table.refreshControl endRefreshing];
                [self.table reloadSections:[NSIndexSet indexSetWithIndex:0] withRowAnimation:UITableViewRowAnimationAutomatic];
                [self refreshHead];
                [LHTools toast:@"已取消 Star"];
                done(YES);
            }];
        }];
        unstar.image = [LHTheme symbol:@"star.slash.fill" size:16 color:UIColor.whiteColor];
        return [UISwipeActionsConfiguration configurationWithActions:@[unstar]];
    }

    LHPanBookmark *bm = self.rows[indexPath.row];
    UIContextualAction *del = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive
                                                                     title:(bm.subscribed ? @"取消订阅" : @"取消收藏")
                                                                   handler:^(UIContextualAction *action, UIView *source, void (^done)(BOOL)) {
        [[LHPanBookmarks shared] removeBookmark:bm];
        [weakSelf reloadRows];
        [LHTools toast:bm.subscribed ? @"已取消订阅" : @"已取消收藏"];
        done(YES);
    }];
    del.image = [LHTheme symbol:@"trash.fill" size:16 color:UIColor.whiteColor];
    return [UISwipeActionsConfiguration configurationWithActions:@[del]];
}

- (void)openBookmark:(LHPanBookmark *)bm indexPath:(NSIndexPath *)indexPath {
    LHPanProvider *provider = [LHPanKit providerForURL:bm.sourceURL];
    if (!provider) {
        [LHTools toast:@"这个分享暂不支持目录浏览"];
        return;
    }

    UITableViewCell *cell = [self.table cellForRowAtIndexPath:indexPath];
    UIActivityIndicatorView *sp = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    sp.color = [LHTheme accent];
    cell.accessoryView = sp;
    [sp startAnimating];

    __weak typeof(self) weakSelf = self;
    [provider openShare:bm.sourceURL completion:^(LHPanSession *session, NSString *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            cell.accessoryView = nil;
            if (!session) {
                [self failedToOpen:bm message:error];
                return;
            }
            [[LHPanBookmarks shared] markRead:bm];
            LHPanBrowserController *vc = [[LHPanBrowserController alloc] initWithSession:session
                                                                              folderId:bm.folderId
                                                                                 title:bm.title
                                                                                  path:bm.path];
            vc.hidesBottomBarWhenPushed = YES;
            [self.navigationController pushViewController:vc animated:YES];
        });
    }];
}

- (void)failedToOpen:(LHPanBookmark *)bm message:(NSString *)message {
    NSString *hint = [LHPanKit loginProfileForProvider:bm.providerId] ? @"分享可能已失效，或需要重新登录该网盘。" : @"分享链接可能已失效。";
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"打不开这个文件夹"
                                                              message:[NSString stringWithFormat:@"%@\n\n%@", message ?: @"", hint]
                                                       preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"重试" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        NSIndexPath *ip = [NSIndexPath indexPathForRow:[self.rows indexOfObject:bm] inSection:0];
        if (ip.row < (NSInteger)self.rows.count) [self openBookmark:bm indexPath:ip];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"删除这一项" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
        [[LHPanBookmarks shared] removeBookmark:bm];
        [self reloadRows];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

@end
