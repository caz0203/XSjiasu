#import "LHUI.h"
#import "LHPanKit.h"
#import "LHPanLogin.h"
#import "LHPanCenter.h"
#import "LHDownloadPath.h"
#import "LHSearchKit.h"
#import "LHLog.h"
#import "LHLogUI.h"

#pragma mark - 外观选择单元格

@interface LHSegmentCell : UITableViewCell
@property (nonatomic, strong) UISegmentedControl *segment;
@property (nonatomic, copy) void (^onChange)(LHAppearance appearance);
@end

@implementation LHSegmentCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if (self = [super initWithStyle:style reuseIdentifier:reuseIdentifier]) {
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        self.backgroundColor = [LHTheme card];

        _segment = [[UISegmentedControl alloc] initWithItems:@[@"跟随系统", @"浅色", @"深色"]];
        _segment.selectedSegmentIndex = [LHTheme appearance];
        _segment.translatesAutoresizingMaskIntoConstraints = NO;
        if (@available(iOS 13.0, *)) {
            _segment.backgroundColor = [LHTheme fill];
            _segment.selectedSegmentTintColor = [LHTheme isDark] ? [LHTheme hex:0x3A465C] : [LHTheme card];
            [_segment setTitleTextAttributes:@{NSForegroundColorAttributeName: [LHTheme textDim],
                                               NSFontAttributeName: [LHTheme f:13 w:UIFontWeightMedium]}
                                    forState:UIControlStateNormal];
            [_segment setTitleTextAttributes:@{NSForegroundColorAttributeName: [LHTheme text],
                                               NSFontAttributeName: [LHTheme f:13 w:UIFontWeightSemibold]}
                                    forState:UIControlStateSelected];
        }
        [_segment addTarget:self action:@selector(changed:) forControlEvents:UIControlEventValueChanged];
        [self.contentView addSubview:_segment];
        [NSLayoutConstraint activateConstraints:@[
            [_segment.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
            [_segment.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],
            [_segment.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:12],
            [_segment.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-12],
            [_segment.heightAnchor constraintEqualToConstant:34]
        ]];
    }
    return self;
}

- (void)changed:(UISegmentedControl *)seg {
    if (self.onChange) self.onChange((LHAppearance)seg.selectedSegmentIndex);
}

@end

#pragma mark - 设置页

@interface LHSettingsViewController () <UITableViewDelegate, UITableViewDataSource, UIDocumentPickerDelegate>
@property (nonatomic, strong) UITableView *table;
@property (nonatomic, strong) NSArray<NSDictionary *> *sections;
@end

@implementation LHSettingsViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [LHTheme bg];

    UIView *backdrop = [LHUIStyle backdrop];
    backdrop.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:backdrop];

    self.table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.table.translatesAutoresizingMaskIntoConstraints = NO;
    self.table.backgroundColor = [UIColor clearColor];
    self.table.delegate = self;
    self.table.dataSource = self;
    self.table.separatorColor = [[LHTheme line] colorWithAlphaComponent:0.7];
    self.table.separatorInset = UIEdgeInsetsMake(0, 58, 0, 0);
    self.table.indicatorStyle = [LHTheme isDark] ? UIScrollViewIndicatorStyleWhite : UIScrollViewIndicatorStyleBlack;
    [self.view addSubview:self.table];
    [NSLayoutConstraint activateConstraints:@[
        [backdrop.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [backdrop.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [backdrop.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [backdrop.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [self.table.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.table.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];
    // 系统分组表自带 20 的边距，宽屏时表格收到 720，内容正好是 680 的阅读列
    [LHUIStyle pinColumn:self.table to:self.view inset:0 maxWidth:[LHUIStyle contentMaxWidth] + 40];
    [self buildBrandHeader];
    [self rebuild];
}

- (void)buildBrandHeader {
    CGFloat w = MAX(self.view.bounds.size.width, 320);
    UIView *head = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 148)];
    head.backgroundColor = UIColor.clearColor;

    UILabel *title = [LHTheme label:@"我的" font:[LHTheme f:25 w:UIFontWeightBold] color:[LHTheme text]];
    title.tag = 1001;
    [head addSubview:title];

    UILabel *subtitle = [LHTheme label:@"外观、下载、账号与备份" font:[LHTheme f:12 w:UIFontWeightRegular] color:[LHTheme textDim]];
    subtitle.tag = 1002;
    [head addSubview:subtitle];

    UIView *card = [[UIView alloc] initWithFrame:CGRectZero];
    card.tag = 1003;
    card.backgroundColor = [LHTheme card];
    card.layer.cornerRadius = 18;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.layer.borderWidth = 0.5;
    card.layer.borderColor = [[LHTheme line] CGColor];
    [head addSubview:card];

    UIImageView *icon = [[UIImageView alloc] initWithFrame:CGRectMake(14, 14, 48, 48)];
    NSString *path = [[NSBundle mainBundle] pathForResource:@"AppIcon60x60@3x" ofType:@"png"];
    if (path) icon.image = [UIImage imageWithContentsOfFile:path];
    icon.contentMode = UIViewContentModeScaleAspectFill;
    icon.layer.cornerRadius = 11;
    icon.layer.cornerCurve = kCACornerCurveContinuous;
    icon.layer.masksToBounds = YES;
    icon.layer.borderWidth = 0.5;
    icon.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.25].CGColor;
    [card addSubview:icon];

    NSString *shortVer = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"3.4.0";
    UILabel *name = [LHTheme label:@"文件下载助手" font:[LHTheme f:16.5 w:UIFontWeightBold] color:[LHTheme text]];
    name.tag = 1004;
    [card addSubview:name];

    UILabel *sub = [LHTheme label:[NSString stringWithFormat:@"版本 %@ · 作者 小帅", shortVer]
                            font:[LHTheme f:11 w:UIFontWeightRegular] color:[LHTheme textDim]];
    sub.tag = 1005;
    [card addSubview:sub];

    UILabel *author = [LHTheme label:@"57844458@qq.com" font:[LHTheme f:10 w:UIFontWeightRegular] color:[LHTheme textFaint]];
    author.tag = 1006;
    [card addSubview:author];

    [self layoutBrandHeader:head width:w];
    self.table.tableHeaderView = head;

    UIView *foot = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 64)];
    UILabel *line = [LHTheme label:@"仅供个人学习与合法用途，请遵守各平台条款\n文件下载助手 · Made by 小帅"
                              font:[LHTheme f:11 w:UIFontWeightRegular] color:[LHTheme textFaint]];
    line.numberOfLines = 2;
    line.textAlignment = NSTextAlignmentCenter;
    line.frame = foot.bounds;
    line.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [foot addSubview:line];
    self.table.tableFooterView = foot;
}

/// 页头跟着表格宽度重排：宽屏时表格限宽，卡片也不再横跨整块屏
- (void)layoutBrandHeader:(UIView *)head width:(CGFloat)w {
    CGFloat pad = 20;
    CGFloat inner = w - pad * 2;
    UILabel *title = (UILabel *)[head viewWithTag:1001];
    UILabel *subtitle = (UILabel *)[head viewWithTag:1002];
    UIView *card = [head viewWithTag:1003];
    UILabel *name = (UILabel *)[head viewWithTag:1004];
    UILabel *sub = (UILabel *)[head viewWithTag:1005];
    UILabel *author = (UILabel *)[head viewWithTag:1006];

    title.frame = CGRectMake(pad, 4, inner, 32);
    subtitle.frame = CGRectMake(pad, 37, inner, 17);
    card.frame = CGRectMake(pad, 60, inner, 76);

    CGFloat textX = 74;
    CGFloat textW = MAX(0, inner - textX - 16);
    name.frame = CGRectMake(textX, 13, textW, 21);
    sub.frame = CGRectMake(textX, 35, textW, 16);
    author.frame = CGRectMake(textX, 51, textW, 14);
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat w = self.table.bounds.size.width;
    if (w <= 40) return;
    UIView *head = self.table.tableHeaderView;
    if (head && fabs(head.frame.size.width - w) > 0.5) {
        head.frame = CGRectMake(0, 0, w, 148);
        [self layoutBrandHeader:head width:w];
    }
    UIView *foot = self.table.tableFooterView;
    if (foot && fabs(foot.frame.size.width - w) > 0.5) {
        foot.frame = CGRectMake(0, 0, w, 64);
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:YES animated:NO];
    [self rebuild];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (self.navigationController.viewControllers.firstObject == self) {
        [self.navigationController setNavigationBarHidden:NO animated:animated];
    }
}

/// 29pt 圆角图标，保持系统 cell 的图文排版
static UIImage *LHSettingIcon(NSString *symbol, UIColor *color) {
    // 参考文析助手：浅色圆角底 + 品牌色线稿图标，比整块实色更轻
    CGSize size = CGSizeMake(30, 30);
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:size];
    return [r imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [[color colorWithAlphaComponent:0.14] setFill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, size.width, size.height) cornerRadius:8] fill];
        UIImage *glyph = [LHTheme symbol:symbol size:16 color:color];
        [glyph drawInRect:CGRectMake((size.width - glyph.size.width) / 2,
                                     (size.height - glyph.size.height) / 2,
                                     glyph.size.width, glyph.size.height)];
    }];
}

- (void)rebuild {
    LHStore *s = [LHStore shared];
    NSString *uaName = @"iPhone Safari";
    if ([s.userAgentPreset isEqualToString:@"android"]) uaName = @"Android Chrome";
    else if ([s.userAgentPreset isEqualToString:@"desktop"]) uaName = @"桌面 Chrome";
    else if ([s.userAgentPreset isEqualToString:@"custom"]) uaName = @"自定义";

    NSString *shortVer = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"2.6.0";
    NSString *buildVer = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleVersion"] ?: @"8";
    NSInteger panTotal = 0, panLogged = 0;
    for (NSDictionary *p in [LHPanKit loginProfiles]) {
        panTotal++;
        if ([LHPanKit isLoggedIn:p[@"id"]]) panLogged++;
    }
    NSInteger favCount = [LHPanBookmarks shared].favorites.count + [LHPanBookmarks shared].subscriptions.count;
    NSString *panDetail = favCount > 0
        ? [NSString stringWithFormat:@"%ld/%ld 已登录 · %ld 项收藏", (long)panLogged, (long)panTotal, (long)favCount]
        : [NSString stringWithFormat:@"%ld/%ld 已登录", (long)panLogged, (long)panTotal];

    NSString *folderDetail;
    if ([LHStore usesExternalDownloadFolder]) {
        folderDetail = [NSString stringWithFormat:@"系统 · %@", [LHStore externalDownloadFolderName]];
    } else {
        folderDetail = s.downloadSubdir.length ? [NSString stringWithFormat:@"应用内 · %@", s.downloadSubdir] : @"应用内根目录";
    }

    self.sections = @[
        @{@"title": @"外观", @"footer": @"深色适合夜间与 OLED 屏幕，浅色在强光下更清晰；跟随系统会随「设置 → 显示与亮度」自动切换。",
          @"rows": @[
              @{@"id": @"appearance", @"title": @"界面模式", @"segment": @YES}
          ]},
        @{@"title": @"链接识别", @"footer": @"只在回到首页时检测剪贴板里是否有链接，不会读取具体内容；点横幅上的「粘贴」才会读入。", @"rows": @[
              @{@"id": @"clipboard", @"title": @"自动识别剪贴板链接", @"icon": @"doc.on.clipboard.fill", @"tint": @0x3A9BF0, @"switch": @(s.clipboardDetect)}
        ]},
        @{@"title": @"下载引擎", @"footer": @"分片调度：整个文件切成小片，哪条连接先下完就继续领下一片，不再等最慢的那条。首字节超时会被新连接接管，明显偏慢的连接会断开重连；解析后自动预热链接，点下载即满线程起跑。智能加速最高 32 线程。", @"rows": @[
              @{@"id": @"segments", @"title": @"并发线程", @"icon": @"bolt.horizontal.fill", @"tint": @0x5B8CFF, @"detail": [NSString stringWithFormat:@"%ld 线程", (long)s.segmentCount]},
              @{@"id": @"smart", @"title": @"智能加速", @"icon": @"wand.and.rays.fill", @"tint": @0x22B8CF, @"switch": @(s.smartBoost)},
              @{@"id": @"wifi", @"title": @"仅 Wi-Fi 下载", @"icon": @"wifi", @"tint": @0x2BB6A3, @"switch": @(s.wifiOnly)},
              @{@"id": @"referer", @"title": @"附带 Referer", @"icon": @"link", @"tint": @0x7A6BF0, @"switch": @(s.sendReferer)}
        ]},
        @{@"title": @"网盘", @"footer": [NSString stringWithFormat:@"账号登录、收藏与订阅都收在这一页：%ld 个平台的登录态、收藏的分享文件夹、订阅更新都在这里管理。", (long)panTotal], @"rows": @[
              @{@"id": @"pancenter", @"title": @"网盘与账号", @"icon": @"externaldrive.fill", @"tint": @0x6E7BF0,
                @"detail": panDetail}
        ]},
        @{@"title": @"解析", @"rows": @[
              @{@"id": @"ua", @"title": @"默认 User-Agent", @"icon": @"safari.fill", @"tint": @0x3A9BF0, @"detail": uaName},
              @{@"id": @"token", @"title": @"GitHub Token", @"icon": @"key.fill", @"tint": @0xE0A32E, @"detail": s.githubToken.length ? (s.githubLogin.length ? [@"@" stringByAppendingString:s.githubLogin] : @"已配置") : @"未配置"},
              @{@"id": @"rulesurl", @"title": @"规则订阅地址", @"icon": @"arrow.triangle.2.circlepath", @"tint": @0x3DBE7A, @"detail": s.rulesURL.length ? @"已配置" : @"未配置"},
              @{@"id": @"updaterules", @"title": @"立即更新解析规则", @"icon": @"arrow.down.doc.fill", @"tint": @0x3DBE7A, @"detail": [NSString stringWithFormat:@"%lu 条", (unsigned long)[LHRuleEngine shared].rules.count]}
        ]},
        @{@"title": @"远程引擎（aria2）", @"rows": @[
              @{@"id": @"ariaurl", @"title": @"RPC 地址", @"icon": @"server.rack", @"tint": @0xF07A5B, @"detail": s.aria2Endpoint.length ? @"已配置" : @"未配置"},
              @{@"id": @"ariasecret", @"title": @"RPC 密钥", @"icon": @"lock.fill", @"tint": @0xF07A5B, @"detail": s.aria2Secret.length ? @"已配置" : @"未配置"},
              @{@"id": @"ariatest", @"title": @"测试连接", @"icon": @"bolt.horizontal.fill", @"tint": @0xF07A5B, @"detail": @""}
        ]},
        @{@"title": @"数据", @"rows": @[
              @{@"id": @"folder", @"title": @"下载目录", @"icon": @"folder.fill", @"tint": @0x4E8BF0, @"detail": folderDetail},
              @{@"id": @"backup", @"title": @"备份与恢复", @"icon": @"externaldrive.badge.timemachine", @"tint": @0x6E7BF0, @"detail": @"设置 · 收藏 · 历史"},
              @{@"id": @"clearhistory", @"title": @"清空解析记录", @"icon": @"clock.arrow.circlepath", @"tint": @0xE06060, @"detail": [NSString stringWithFormat:@"%lu 条", (unsigned long)[LHStore shared].history.count]},
              @{@"id": @"cleartasks", @"title": @"清除已完成任务", @"icon": @"trash.fill", @"tint": @0xE06060, @"detail": @""}
        ]},
        @{@"title": @"关于", @"footer": @"遇到下载失败、闪退，可以打开「运行日志」导出后发给我。日志只写在本机，包含失败原因、接口状态码和崩溃堆栈；Cookie、直链签名等敏感内容已打码。", @"rows": @[
              @{@"id": @"logs", @"title": @"运行日志", @"icon": @"doc.text.magnifyingglass", @"tint": @0x8A93A4,
                @"detail": [NSString stringWithFormat:@"%ld 条报错 · 可导出", (long)[LHLog recentErrorCount]]},
              @{@"id": @"author", @"title": @"作者", @"icon": @"person.crop.circle.fill", @"tint": @0x3A9BF0, @"detail": @"小帅"},
              @{@"id": @"mail", @"title": @"联系邮箱", @"icon": @"envelope.fill", @"tint": @0x3DBE7A, @"detail": @"57844458@qq.com"},
              @{@"id": @"version", @"title": @"版本", @"icon": @"info.circle.fill", @"tint": @0x8A93A4, @"detail": [NSString stringWithFormat:@"%@ (%@)", shortVer, buildVer]},
              @{@"id": @"refs", @"title": @"开源项目参考", @"icon": @"book.fill", @"tint": @0x6E7BF0, @"detail": @""},
              @{@"id": @"disclaimer", @"title": @"免责声明", @"icon": @"exclamationmark.shield.fill", @"tint": @0x8A93A4, @"detail": @""}
        ]}
    ];
    [self.table reloadData];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return self.sections.count; }

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    UIView *v = [[UIView alloc] initWithFrame:CGRectMake(0, 0, tableView.bounds.size.width, 34)];
    UILabel *l = [LHTheme label:self.sections[section][@"title"] ?: @"" font:[LHTheme f:13 w:UIFontWeightSemibold] color:[LHTheme textDim]];
    l.frame = CGRectMake(4, 12, tableView.bounds.size.width - 8, 18);
    [v addSubview:l];
    return v;
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    return 34;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section >= (NSInteger)self.sections.count) return 50;
    NSArray *rows = self.sections[indexPath.section][@"rows"];
    if (indexPath.row >= (NSInteger)rows.count) return 50;
    return rows[indexPath.row][@"segment"] ? 62 : 56;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return [self.sections[section][@"rows"] count];
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return self.sections[section][@"title"];
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return self.sections[section][@"footer"];
}

- (void)tableView:(UITableView *)tableView willDisplayHeaderView:(UIView *)view forSection:(NSInteger)section {
    if ([view isKindOfClass:UITableViewHeaderFooterView.class]) {
        UITableViewHeaderFooterView *h = (UITableViewHeaderFooterView *)view;
        h.textLabel.textColor = [LHTheme textFaint];
        h.textLabel.font = [LHTheme f:12 w:UIFontWeightSemibold];
    }
}

- (void)tableView:(UITableView *)tableView willDisplayFooterView:(UIView *)view forSection:(NSInteger)section {
    if ([view isKindOfClass:UITableViewHeaderFooterView.class]) {
        UITableViewHeaderFooterView *f = (UITableViewHeaderFooterView *)view;
        f.textLabel.textColor = [LHTheme textFaint];
        f.textLabel.font = [LHTheme f:11.5 w:UIFontWeightRegular];
    }
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    NSDictionary *row = self.sections[indexPath.section][@"rows"][indexPath.row];

    if (row[@"segment"]) {
        LHSegmentCell *cell = [tableView dequeueReusableCellWithIdentifier:@"seg"];
        if (!cell) cell = [[LHSegmentCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"seg"];
        cell.onChange = ^(LHAppearance appearance) {
            [LHTheme setAppearance:appearance];
        };
        return cell;
    }

    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"set"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:@"set"];
    cell.backgroundColor = [LHTheme card];
    cell.textLabel.text = row[@"title"];
    cell.textLabel.textColor = [LHTheme text];
    cell.textLabel.font = [LHTheme f:16 w:UIFontWeightRegular];
    cell.detailTextLabel.textColor = row[@"detailColor"] ? [LHTheme hex:[row[@"detailColor"] integerValue]] : [LHTheme textFaint];
    cell.detailTextLabel.font = [LHTheme f:13 w:UIFontWeightRegular];
    cell.detailTextLabel.adjustsFontSizeToFitWidth = YES;
    cell.detailTextLabel.minimumScaleFactor = 0.85;
    cell.detailTextLabel.text = row[@"detail"];
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    cell.accessoryView = nil;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.imageView.image = nil;

    if (row[@"icon"]) {
        cell.imageView.image = LHSettingIcon(row[@"icon"], [LHTheme hex:[row[@"tint"] integerValue]]);
    }

    if (row[@"switch"]) {
        UISwitch *sw = [UISwitch new];
        sw.onTintColor = [LHTheme accent];
        sw.on = [row[@"switch"] boolValue];
        sw.tag = indexPath.section * 100 + indexPath.row;
        [sw addTarget:self action:@selector(switchChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = sw;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (![row[@"id"] isEqualToString:@"version"]) {
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else {
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    return cell;
}

- (void)switchChanged:(UISwitch *)sw {
    NSInteger section = sw.tag / 100;
    NSInteger row = sw.tag % 100;
    NSDictionary *d = self.sections[section][@"rows"][row];
    NSString *sid = d[@"id"];
    if ([sid isEqualToString:@"wifi"]) [LHStore shared].wifiOnly = sw.on;
    if ([sid isEqualToString:@"referer"]) [LHStore shared].sendReferer = sw.on;
    if ([sid isEqualToString:@"smart"]) [LHStore shared].smartBoost = sw.on;
    if ([sid isEqualToString:@"clipboard"]) [LHStore shared].clipboardDetect = sw.on;
    [[LHStore shared] save];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *row = self.sections[indexPath.section][@"rows"][indexPath.row];
    NSString *sid = row[@"id"];
    LHStore *store = [LHStore shared];

    if ([sid isEqualToString:@"segments"]) {
        UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"并发线程" message:@"线程越多，多连接限速的服务器上越快，但会占用更多内存与流量。默认 24；网盘直链大多按连接限速，觉得没跑满可以拉到 32 / 48。" preferredStyle:UIAlertControllerStyleActionSheet];
        NSArray *opts = @[@[@8, @"8 线程 · 省电"], @[@16, @"16 线程 · 均衡"], @[@24, @"24 线程 · 推荐"], @[@32, @"32 线程 · 极速"], @[@48, @"48 线程 · 极限"]];
        for (NSArray *o in opts) {
            NSString *title = [NSString stringWithFormat:@"%@%@", o[1], [store segmentCount] == [o[0] integerValue] ? @"  ✓" : @""];
            [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                store.segmentCount = [o[0] integerValue];
                [store save];
                [self rebuild];
            }]];
        }
        [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        sheet.popoverPresentationController.sourceView = tableView;
        sheet.popoverPresentationController.sourceRect = [tableView rectForRowAtIndexPath:indexPath];
        [self presentViewController:sheet animated:YES completion:nil];
        return;
    }
    if ([sid isEqualToString:@"wifi"] || [sid isEqualToString:@"referer"]) return;

    if ([sid isEqualToString:@"backup"]) {
        UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"备份与恢复"
                                                                      message:@"备份包含设置、网盘收藏订阅与解析历史，不含网盘登录凭据。"
                                                               preferredStyle:UIAlertControllerStyleActionSheet];
        [sheet addAction:[UIAlertAction actionWithTitle:@"导出备份文件" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [self exportBackupFrom:tableView rect:[tableView rectForRowAtIndexPath:indexPath]];
        }]];
        [sheet addAction:[UIAlertAction actionWithTitle:@"从文件恢复" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [self importBackup];
        }]];
        [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        sheet.popoverPresentationController.sourceView = tableView;
        sheet.popoverPresentationController.sourceRect = [tableView rectForRowAtIndexPath:indexPath];
        [self presentViewController:sheet animated:YES completion:nil];
        return;
    }

    if ([sid isEqualToString:@"logs"]) {
        LHLogViewController *vc = [LHLogViewController new];
        vc.hidesBottomBarWhenPushed = YES;
        [self.navigationController pushViewController:vc animated:YES];
        return;
    }

    if ([sid isEqualToString:@"pancenter"]) {
        LHPanCenterViewController *vc = [LHPanCenterViewController new];
        vc.hidesBottomBarWhenPushed = YES;
        [self.navigationController pushViewController:vc animated:YES];
        return;
    }

    if ([sid isEqualToString:@"ua"]) {
        UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"默认 User-Agent" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
        NSArray *options = @[@[@"iphone", @"iPhone Safari"], @[@"android", @"Android Chrome"], @[@"desktop", @"桌面 Chrome"], @[@"custom", @"自定义…"]];
        for (NSArray *o in options) {
            [sheet addAction:[UIAlertAction actionWithTitle:o[1] style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                store.userAgentPreset = o[0];
                if ([o[0] isEqualToString:@"custom"]) {
                    [LHUIStyle input:self title:@"自定义 UA" message:nil text:store.customUserAgent placeholder:@"Mozilla/5.0 …" completion:^(NSString *v) {
                        store.customUserAgent = v;
                        [store save];
                        [self rebuild];
                    }];
                } else {
                    [store save];
                    [self rebuild];
                }
            }]];
        }
        [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        sheet.popoverPresentationController.sourceView = tableView;
        sheet.popoverPresentationController.sourceRect = [tableView rectForRowAtIndexPath:indexPath];
        [self presentViewController:sheet animated:YES completion:nil];
        return;
    }
    if ([sid isEqualToString:@"token"]) {
        [LHUIStyle input:self
                   title:@"GitHub 访问令牌"
                 message:@"用于搜索开源项目、下载 Release 资产，并把 API 限额提高到每小时 5000 次。\nclassic token 勾选 public_repo 即可；留空表示退出登录。"
                    text:store.githubToken
             placeholder:@"ghp_…"
              completion:^(NSString *v) {
            NSString *token = [v stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (token.length == 0) {
                store.githubToken = @"";
                store.githubLogin = @"";
                [store save];
                [self rebuild];
                [LHTools toast:@"已清除 GitHub 登录"];
                return;
            }
            [LHTools toast:@"正在验证令牌…"];
            [LHSearchKit fetchGithubUserWithToken:token completion:^(NSString *login, NSString *name, NSString *avatar, NSString *error) {
                if (error.length) {
                    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"令牌不可用"
                                                                               message:error
                                                                        preferredStyle:UIAlertControllerStyleAlert];
                    [a addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
                    [self presentViewController:a animated:YES completion:nil];
                    return;
                }
                store.githubToken = token;
                store.githubLogin = login;
                [store save];
                [self rebuild];
                [LHTools toast:[NSString stringWithFormat:@"已登录 · @%@", login]];
            }];
        }];
        return;
    }
    if ([sid isEqualToString:@"rulesurl"]) {
        [LHUIStyle input:self title:@"规则订阅地址" message:@"指向包含 rules 数组的 JSON" text:store.rulesURL placeholder:@"https://example.com/rules.json" completion:^(NSString *v) {
            store.rulesURL = v;
            [store save];
            [self rebuild];
        }];
        return;
    }
    if ([sid isEqualToString:@"updaterules"]) {
        [LHTools toast:@"正在更新规则…"];
        [[LHRuleEngine shared] updateFromRemote:nil completion:^(BOOL ok, NSString *message) {
            [LHTools toast:message];
            [self rebuild];
        }];
        return;
    }
    if ([sid isEqualToString:@"ariaurl"]) {
        [LHUIStyle input:self title:@"aria2 RPC 地址" message:@"例如 http://192.168.1.10:6800/jsonrpc" text:store.aria2Endpoint placeholder:@"http://host:6800/jsonrpc" completion:^(NSString *v) {
            store.aria2Endpoint = v;
            [store save];
            [self rebuild];
        }];
        return;
    }
    if ([sid isEqualToString:@"ariasecret"]) {
        [LHUIStyle input:self title:@"aria2 RPC 密钥" message:@"对应 --rpc-secret" text:store.aria2Secret placeholder:@"可留空" completion:^(NSString *v) {
            store.aria2Secret = v;
            [store save];
            [self rebuild];
        }];
        return;
    }
    if ([sid isEqualToString:@"ariatest"]) {
        if (![LHAria2 shared].configured) { [LHTools toast:@"先填写 RPC 地址"]; return; }
        [LHTools toast:@"正在连接…"];
        [[LHAria2 shared] globalStat:^(NSDictionary *stat, NSString *error) {
            if (stat) {
                [LHTools toast:[NSString stringWithFormat:@"连接成功 · 下载 %@/s · 活动 %@", [LHTools humanSpeed:[stat[@"downloadSpeed"] doubleValue]], stat[@"numActive"] ?: @"0"]];
            } else {
                [LHTools toast:error ?: @"连接失败"];
            }
        }];
        return;
    }
    if ([sid isEqualToString:@"folder"]) {
        LHDownloadFolderViewController *vc = [LHDownloadFolderViewController new];
        vc.hidesBottomBarWhenPushed = YES;
        [self.navigationController pushViewController:vc animated:YES];
        return;
    }
    if ([sid isEqualToString:@"clearhistory"]) {
        [LHUIStyle confirm:self title:@"清空解析记录？" message:nil destructive:YES completion:^{
            [LHStore shared].history = [NSMutableArray array];
            [[LHStore shared] save];
            [self rebuild];
        }];
        return;
    }
    if ([sid isEqualToString:@"cleartasks"]) {
        [[LHDownloadManager shared] clearFinished];
        [LHTools toast:@"已清理"];
        [self rebuild];
        return;
    }
    if ([sid isEqualToString:@"author"]) {
        NSURL *u = [NSURL URLWithString:@"mailto:57844458@qq.com?subject=%E6%96%87%E4%BB%B6%E4%B8%8B%E8%BD%BD%E5%8A%A9%E6%89%8B"];
        if (u) [UIApplication.sharedApplication openURL:u options:@{} completionHandler:nil];
        return;
    }
    if ([sid isEqualToString:@"mail"]) {
        UIPasteboard.generalPasteboard.string = @"57844458@qq.com";
        [LHTools toast:@"邮箱已复制：57844458@qq.com"];
        return;
    }
    if ([sid isEqualToString:@"refs"]) {
        UIAlertController *a = [UIAlertController alertControllerWithTitle:@"开源项目参考" message:@"解析思路参考 yt-dlp / cobalt 的 extractor 与规则模型；\n分片下载参考 aria2 的 range 分段 / piece 调度与断点续传，连接复用与自适应并发参考 IDM / Motrix 的实践；\nBT / 磁力交由 aria2、iTorrent；\n播放内核为 AVFoundation，播放器交互参考 VLC for iOS 与 KSPlayer；\n网盘目录参考 Alist 的目录抽象；\n列表与分组交互参考 Zebra / Sileo 的卡片式设置；\n构建使用 Theos 维护的 iPhoneOS 16.5 SDK。" preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:a animated:YES completion:nil];
        return;
    }
    if ([sid isEqualToString:@"disclaimer"]) {
        UIAlertController *a = [UIAlertController alertControllerWithTitle:@"免责声明" message:@"本 App 仅提供通用链接解析与下载能力，不内置、不提供任何受版权保护的内容源，也不绕过任何付费或 DRM 保护。\n\n请仅下载你有权获取的内容，并遵守所在地区法律及各平台服务条款。因使用本工具产生的一切后果由使用者自行承担。" preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"我已知晓" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:a animated:YES completion:nil];
        return;
    }
}


#pragma mark - 备份与恢复

- (NSDictionary *)backupPayload {
    LHStore *s = [LHStore shared];
    NSString *ver = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"";
    return @{
        @"app": @"文件下载助手",
        @"version": ver,
        @"date": [LHTools nowString] ?: @"",
        @"settings": @{
            @"segmentCount": @(s.segmentCount),
            @"smartBoost": @(s.smartBoost),
            @"wifiOnly": @(s.wifiOnly),
            @"sendReferer": @(s.sendReferer),
            @"clipboardDetect": @(s.clipboardDetect),
            @"userAgentPreset": s.userAgentPreset ?: @"iphone",
            @"customUserAgent": s.customUserAgent ?: @"",
            @"downloadSubdir": s.downloadSubdir ?: @"下载",
            @"aria2Endpoint": s.aria2Endpoint ?: @"",
            @"aria2Secret": s.aria2Secret ?: @"",
            @"rulesURL": s.rulesURL ?: @"",
            @"appearance": @([LHTheme appearance])
        },
        @"bookmarks": [[LHPanBookmarks shared] dictionaries],
        @"history": s.history ?: @[]
    };
}

- (void)exportBackupFrom:(UIView *)source rect:(CGRect)rect {
    NSDictionary *payload = [self backupPayload];
    NSError *err = nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:payload options:NSJSONWritingPrettyPrinted error:&err];
    if (!data) {
        [LHTools toast:@"备份生成失败"];
        return;
    }
    NSString *name = [NSString stringWithFormat:@"文件下载助手-备份-%@.json", [LHTools nowString] ?: @"now"];
    name = [name stringByReplacingOccurrencesOfString:@"/" withString:@"-"];
    name = [name stringByReplacingOccurrencesOfString:@":" withString:@"-"];
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:name];
    [data writeToFile:path atomically:YES];

    UIActivityViewController *vc = [[UIActivityViewController alloc] initWithActivityItems:@[[NSURL fileURLWithPath:path]] applicationActivities:nil];
    vc.popoverPresentationController.sourceView = source;
    vc.popoverPresentationController.sourceRect = rect;
    [self presentViewController:vc animated:YES completion:nil];
}

- (void)importBackup {
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[@"public.json", @"public.text"]
                                                                                                  inMode:UIDocumentPickerModeImport];
    picker.delegate = self;
    picker.allowsMultipleSelection = NO;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject;
    if (!url) return;
    [url startAccessingSecurityScopedResource];
    NSData *data = [NSData dataWithContentsOfURL:url];
    [url stopAccessingSecurityScopedResource];
    if (!data) {
        [LHTools toast:@"读不到这个文件"];
        return;
    }
    NSError *err = nil;
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:&err];
    if (![obj isKindOfClass:NSDictionary.class]) {
        [LHTools toast:@"不是有效的备份文件"];
        return;
    }
    NSDictionary *dict = obj;
    if (![dict[@"bookmarks"] isKindOfClass:NSArray.class] && ![dict[@"settings"] isKindOfClass:NSDictionary.class]) {
        [LHTools toast:@"备份里没有可恢复的数据"];
        return;
    }
    NSInteger favs = [dict[@"bookmarks"] isKindOfClass:NSArray.class] ? [dict[@"bookmarks"] count] : 0;
    NSInteger his = [dict[@"history"] isKindOfClass:NSArray.class] ? [dict[@"history"] count] : 0;
    [LHUIStyle confirm:self
                 title:@"恢复这份备份？"
               message:[NSString stringWithFormat:@"将用备份里的设置覆盖本机设置，并替换收藏（%ld 项）与解析记录（%ld 条）。网盘登录状态不受影响。", (long)favs, (long)his]
           destructive:YES
            completion:^{
        [self applyBackup:dict];
    }];
}

- (void)applyBackup:(NSDictionary *)dict {
    LHStore *s = [LHStore shared];
    NSDictionary *st = dict[@"settings"];
    if ([st isKindOfClass:NSDictionary.class]) {
        if (st[@"segmentCount"]) s.segmentCount = MAX(1, MIN(32, [st[@"segmentCount"] integerValue]));
        if (st[@"smartBoost"]) s.smartBoost = [st[@"smartBoost"] boolValue];
        if (st[@"wifiOnly"]) s.wifiOnly = [st[@"wifiOnly"] boolValue];
        if (st[@"sendReferer"]) s.sendReferer = [st[@"sendReferer"] boolValue];
        if (st[@"clipboardDetect"]) s.clipboardDetect = [st[@"clipboardDetect"] boolValue];
        if ([st[@"userAgentPreset"] isKindOfClass:NSString.class]) s.userAgentPreset = st[@"userAgentPreset"];
        if ([st[@"customUserAgent"] isKindOfClass:NSString.class]) s.customUserAgent = st[@"customUserAgent"];
        if ([st[@"downloadSubdir"] isKindOfClass:NSString.class]) s.downloadSubdir = st[@"downloadSubdir"];
        if ([st[@"aria2Endpoint"] isKindOfClass:NSString.class]) s.aria2Endpoint = st[@"aria2Endpoint"];
        if ([st[@"aria2Secret"] isKindOfClass:NSString.class]) s.aria2Secret = st[@"aria2Secret"];
        if ([st[@"rulesURL"] isKindOfClass:NSString.class]) s.rulesURL = st[@"rulesURL"];
    }
    if ([dict[@"bookmarks"] isKindOfClass:NSArray.class]) {
        [[LHPanBookmarks shared] replaceWithDictionaries:dict[@"bookmarks"]];
    }
    if ([dict[@"history"] isKindOfClass:NSArray.class]) {
        s.history = [dict[@"history"] mutableCopy];
    }
    [s save];

    NSInteger appearance = [st[@"appearance"] integerValue];
    if (appearance >= LHAppearanceSystem && appearance <= LHAppearanceDark) {
        // 切外观会重建根界面，放到最后
        [LHTheme setAppearance:(LHAppearance)appearance];
    }
    [self rebuild];
    [LHTools toast:@"已恢复备份"];
}

@end



