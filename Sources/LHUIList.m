#import "LHUI.h"
#import <QuickLook/QuickLook.h>
#import <objc/runtime.h>

static char kPreviewPathKey;

#pragma mark - 任务单元格

@interface LHTaskCell : UITableViewCell
@property (nonatomic, strong) UIView *card;
@property (nonatomic, strong) UIView *iconBox;
@property (nonatomic, strong) UIImageView *icon;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *detailLabel;
@property (nonatomic, strong) UILabel *metaLabel;
@property (nonatomic, strong) UILabel *percentLabel;
@property (nonatomic, strong) UIView *track;
@property (nonatomic, strong) UIView *fill;
@property (nonatomic, strong) UIButton *stateButton;
@property (nonatomic, strong) LHTask *task;
@property (nonatomic, assign) double progressValue;
@property (nonatomic, copy) void (^onAction)(LHTask *task);
- (void)applyTask:(LHTask *)task;
@end

@implementation LHTaskCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if (self = [super initWithStyle:style reuseIdentifier:reuseIdentifier]) {
        self.backgroundColor = [UIColor clearColor];
        self.contentView.backgroundColor = [UIColor clearColor];
        self.selectionStyle = UITableViewCellSelectionStyleNone;

        _card = [LHTheme glassCell];
        _card.layer.cornerRadius = 17;
        [self.contentView addSubview:_card];

        _iconBox = [UIView new];
        _iconBox.layer.cornerRadius = 10;
        [_card addSubview:_iconBox];
        _icon = [[UIImageView alloc] init];
        _icon.contentMode = UIViewContentModeScaleAspectFit;
        [_iconBox addSubview:_icon];

        _titleLabel = [LHTheme label:@"" font:[LHTheme f:14.5 w:UIFontWeightSemibold] color:[LHTheme text]];
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
        [_card addSubview:_titleLabel];

        _detailLabel = [LHTheme label:@"" font:[LHTheme f:11.5 w:UIFontWeightRegular] color:[LHTheme textDim]];
        [_card addSubview:_detailLabel];

        _metaLabel = [LHTheme label:@"" font:[LHTheme f:10.5 w:UIFontWeightMedium] color:[LHTheme textFaint]];
        [_card addSubview:_metaLabel];

        _percentLabel = [LHTheme label:@"" font:[LHTheme f:10.5 w:UIFontWeightSemibold] color:[LHTheme textFaint]];
        _percentLabel.textAlignment = NSTextAlignmentRight;
        [_card addSubview:_percentLabel];

        _track = [UIView new];
        _track.backgroundColor = [LHTheme fill];
        _track.layer.cornerRadius = 2;
        _track.layer.masksToBounds = YES;
        [_card addSubview:_track];

        _fill = [UIView new];
        _fill.backgroundColor = [LHTheme accent];
        _fill.layer.cornerRadius = 2;
        [_track addSubview:_fill];

        _stateButton = [UIButton buttonWithType:UIButtonTypeSystem];
        _stateButton.backgroundColor = [LHTheme cardHi];
        _stateButton.layer.cornerRadius = 15;
        _stateButton.tintColor = [LHTheme text];
        [_stateButton addTarget:self action:@selector(stateTapped) forControlEvents:UIControlEventTouchUpInside];
        [_card addSubview:_stateButton];
    }
    return self;
}

- (void)applyTask:(LHTask *)task {
    self.task = task;
    self.titleLabel.text = task.fileName.length ? task.fileName : (task.title.length ? task.title : task.urlString);
    self.detailLabel.text = [task detailText];
    self.metaLabel.text = [task metaText];
    self.metaLabel.textColor = task.state == LHTaskStateFailed ? [LHTheme danger] : [LHTheme textFaint];

    UIColor *tint = [LHTheme accent];
    NSString *symbol = @"arrow.down";
    if (task.state == LHTaskStateDone) { tint = [LHTheme success]; symbol = @"checkmark"; }
    else if (task.state == LHTaskStateFailed) { tint = [LHTheme danger]; symbol = @"exclamationmark"; }
    else if (task.state == LHTaskStatePaused) { tint = [LHTheme warn]; symbol = @"pause"; }
    self.iconBox.backgroundColor = [tint colorWithAlphaComponent:0.14];
    self.icon.image = [LHTheme symbol:symbol size:15 color:tint];

    double p = [task progress];
    self.percentLabel.text = task.state == LHTaskStateDone ? @"100%" : (task.state == LHTaskStateFailed ? @"失败" : [NSString stringWithFormat:@"%.0f%%", p * 100]);
    self.percentLabel.textColor = tint;
    self.fill.backgroundColor = tint;
    self.progressValue = p;

    self.stateButton.backgroundColor = [tint colorWithAlphaComponent:0.13];
    NSString *btnSymbol = @"pause.fill";
    if (task.state == LHTaskStateDone) btnSymbol = @"play.fill";
    else if (task.state == LHTaskStatePaused || task.state == LHTaskStateFailed) btnSymbol = @"arrow.clockwise";
    else if (task.state == LHTaskStateQueued) btnSymbol = @"clock";
    [self.stateButton setImage:[LHTheme symbol:btnSymbol size:12 color:tint] forState:UIControlStateNormal];
    [self setNeedsLayout];
}

- (void)setProgressValue:(double)value {
    _progressValue = value;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat pad = 18;
    CGFloat rowH = self.contentView.bounds.size.height;
    self.card.frame = CGRectMake(pad, 4, self.contentView.bounds.size.width - pad * 2, rowH - 8);
    CGFloat w = self.card.bounds.size.width;
    CGFloat h = self.card.bounds.size.height;
    self.iconBox.frame = CGRectMake(14, 14, 34, 34);
    self.icon.frame = CGRectMake(9, 9, 16, 16);
    self.stateButton.frame = CGRectMake(w - 14 - 30, 13, 30, 30);
    self.titleLabel.frame = CGRectMake(58, 10, w - 58 - 74, 19);
    self.percentLabel.frame = CGRectMake(w - 66, 11, 52, 14);
    self.detailLabel.frame = CGRectMake(58, 31, w - 58 - 16, 14);
    self.metaLabel.frame = CGRectMake(58, 46, w - 58 - 16, 13);
    // 进度条贴着卡片底部 15pt，上方内容与下方留白对称
    self.track.frame = CGRectMake(14, h - 19, w - 28, 4);
    CGFloat fillW = MAX(0, MIN(1.0, _progressValue)) * (w - 28);
    self.fill.frame = CGRectMake(0, 0, fillW, 4);
}

- (void)stateTapped {
    if (self.onAction) self.onAction(self.task);
}

@end

#pragma mark - 下载页

@interface LHDownloadsViewController () <UITableViewDelegate, UITableViewDataSource>
@property (nonatomic, strong) UITableView *table;
@property (nonatomic, strong) UILabel *speedLabel;
@property (nonatomic, strong) UILabel *countLabel;
@property (nonatomic, strong) UIButton *toggleAll;
@property (nonatomic, strong) UIView *summary;
@property (nonatomic, copy) NSArray<LHTask *> *shown;
@property (nonatomic, assign) NSInteger filter;          // 0 全部 1 进行中 2 已完成 3 失败
@property (nonatomic, strong) NSMutableArray<UIButton *> *filterButtons;
@property (nonatomic, strong) UIView *filterLine;
@end

@implementation LHDownloadsViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [LHTheme bg];

    UIView *backdrop = [LHUIStyle backdrop];
    [self.view addSubview:backdrop];
    [NSLayoutConstraint activateConstraints:@[
        [backdrop.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [backdrop.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [backdrop.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [backdrop.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];

    self.summary = [UIView new];
    self.summary.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.summary];
    [NSLayoutConstraint activateConstraints:@[
        [self.summary.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.summary.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.summary.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.summary.heightAnchor constraintEqualToConstant:84]
    ]];

    UIView *summaryCard = [LHUIStyle glassCard];
    summaryCard.layer.cornerRadius = 18;
    [self.summary addSubview:summaryCard];
    [NSLayoutConstraint activateConstraints:@[
        [summaryCard.leadingAnchor constraintEqualToAnchor:self.summary.leadingAnchor constant:18],
        [summaryCard.trailingAnchor constraintEqualToAnchor:self.summary.trailingAnchor constant:-18],
        [summaryCard.topAnchor constraintEqualToAnchor:self.summary.topAnchor],
        [summaryCard.bottomAnchor constraintEqualToAnchor:self.summary.bottomAnchor constant:-10]
    ]];

    self.speedLabel = [LHTheme label:@"0 KB/s" font:[LHTheme f:24 w:UIFontWeightBold] color:[LHTheme text]];
    self.speedLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [summaryCard addSubview:self.speedLabel];
    self.countLabel = [LHTheme label:@"暂无任务" font:[LHTheme f:11.5 w:UIFontWeightMedium] color:[LHTheme textFaint]];
    self.countLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [summaryCard addSubview:self.countLabel];

    self.toggleAll = [LHUIStyle miniButton:@"全部暂停" color:[LHTheme accent]];
    [self.toggleAll addTarget:self action:@selector(toggleAllTapped) forControlEvents:UIControlEventTouchUpInside];
    [summaryCard addSubview:self.toggleAll];
    [NSLayoutConstraint activateConstraints:@[
        [self.speedLabel.leadingAnchor constraintEqualToAnchor:summaryCard.leadingAnchor constant:16],
        [self.speedLabel.topAnchor constraintEqualToAnchor:summaryCard.topAnchor constant:10],
        [self.countLabel.leadingAnchor constraintEqualToAnchor:self.speedLabel.leadingAnchor],
        [self.countLabel.topAnchor constraintEqualToAnchor:self.speedLabel.bottomAnchor constant:0],
        [self.countLabel.bottomAnchor constraintLessThanOrEqualToAnchor:summaryCard.bottomAnchor constant:-10],
        [self.toggleAll.trailingAnchor constraintEqualToAnchor:summaryCard.trailingAnchor constant:-12],
        [self.toggleAll.centerYAnchor constraintEqualToAnchor:summaryCard.centerYAnchor]
    ]];

    [self buildFilters];

    self.table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.table.translatesAutoresizingMaskIntoConstraints = NO;
    self.table.backgroundColor = [UIColor clearColor];
    self.table.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.table.rowHeight = 98;
    self.table.contentInset = UIEdgeInsetsMake(0, 0, 24, 0);
    self.table.delegate = self;
    self.table.dataSource = self;
    self.table.allowsSelection = NO;
    if (@available(iOS 15.0, *)) self.table.sectionHeaderTopPadding = 0;
    [self.view addSubview:self.table];
    [NSLayoutConstraint activateConstraints:@[
        [self.table.topAnchor constraintEqualToAnchor:self.filterLine.bottomAnchor constant:6],
        [self.table.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.table.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.table.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refresh) name:LHDownloadDidUpdateNotification object:nil];
    [self refresh];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refresh];
}

- (void)buildFilters {
    UIView *row = [UIView new];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:row];
    self.filterLine = row;

    NSArray *names = @[@"全部", @"进行中", @"已完成", @"失败"];
    self.filterButtons = [NSMutableArray array];
    NSMutableArray *arr = [NSMutableArray array];
    for (NSInteger i = 0; i < names.count; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        [b setTitle:names[i] forState:UIControlStateNormal];
        b.titleLabel.font = [LHTheme f:13 w:UIFontWeightMedium];
        b.tag = i;
        [b addTarget:self action:@selector(filterTapped:) forControlEvents:UIControlEventTouchUpInside];
        [self.filterButtons addObject:b];
        [arr addObject:b];
    }
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:arr];
    stack.axis = UILayoutConstraintAxisHorizontal;
    stack.distribution = UIStackViewDistributionFillEqually;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [row addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [row.topAnchor constraintEqualToAnchor:self.summary.bottomAnchor],
        [row.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:18],
        [row.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-18],
        [row.heightAnchor constraintEqualToConstant:38],
        [stack.leadingAnchor constraintEqualToAnchor:row.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:row.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:row.topAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:row.bottomAnchor]
    ]];
    [self updateFilterButtons];
}

- (void)filterTapped:(UIButton *)sender {
    self.filter = sender.tag;
    [self updateFilterButtons];
    [self refresh];
    [LHTools haptic];
}

- (void)updateFilterButtons {
    for (UIButton *b in self.filterButtons) {
        BOOL on = b.tag == self.filter;
        [b setTitleColor:(on ? [LHTheme accent] : [LHTheme textDim]) forState:UIControlStateNormal];
        b.titleLabel.font = [LHTheme f:13 w:(on ? UIFontWeightSemibold : UIFontWeightMedium)];
        b.backgroundColor = on ? [[LHTheme accent] colorWithAlphaComponent:0.10] : UIColor.clearColor;
        b.layer.cornerRadius = 10;
        b.layer.cornerCurve = kCACornerCurveContinuous;
    }
}

- (void)refresh {
    NSArray<LHTask *> *tasks = [LHDownloadManager shared].tasks;
    NSMutableArray *shown = [NSMutableArray array];
    for (LHTask *t in tasks) {
        BOOL keep = YES;
        if (self.filter == 1) keep = (t.state == LHTaskStateRunning || t.state == LHTaskStateQueued || t.state == LHTaskStatePaused);
        else if (self.filter == 2) keep = (t.state == LHTaskStateDone);
        else if (self.filter == 3) keep = (t.state == LHTaskStateFailed);
        if (keep) [shown addObject:t];
    }
    self.shown = shown;
    NSInteger running = 0;
    for (LHTask *t in tasks) if (t.state == LHTaskStateRunning) running++;
    self.speedLabel.text = [LHTools humanSpeed:[LHDownloadManager shared].totalSpeed];
    self.countLabel.text = tasks.count ? [NSString stringWithFormat:@"%lu 个任务 · %ld 个进行中 · %ld 线程", (unsigned long)tasks.count, (long)running, (long)[LHDownloadManager shared].totalConnections] : @"暂无任务";
    [self.toggleAll setTitle:running > 0 ? @"全部暂停" : @"全部继续" forState:UIControlStateNormal];
    self.toggleAll.hidden = tasks.count == 0;

    if ([self.table numberOfRowsInSection:0] != (NSInteger)shown.count) {
        [self.table reloadData];
    } else {
        for (UITableViewCell *cell in self.table.visibleCells) {
            if ([cell isKindOfClass:LHTaskCell.class] && [(LHTaskCell *)cell task]) {
                NSUInteger idx = [shown indexOfObject:[(LHTaskCell *)cell task]];
                if (idx != NSNotFound) [(LHTaskCell *)cell applyTask:shown[idx]];
            }
        }
    }
    [self updateEmptyState];
}

- (void)updateEmptyState {
    if (self.shown.count > 0) {
        self.table.backgroundView = nil;
        return;
    }
    NSString *title = @"还没有下载任务";
    NSString *subtitle = @"回到首页粘贴链接，解析后即可开始下载";
    if (self.filter == 1) { title = @"没有进行中的任务"; subtitle = @"新任务开始后会出现在这里"; }
    else if (self.filter == 2) { title = @"还没有已完成的任务"; subtitle = @"下载完成的文件会同时出现在「文件」里"; }
    else if (self.filter == 3) { title = @"没有失败的任务"; subtitle = @"连接失败的任务会留在这里，可一键重试"; }
    UIView *empty = [LHUIStyle emptyState:@"arrow.down.circle" title:title subtitle:subtitle];
    UIView *wrap = [UIView new];
    [wrap addSubview:empty];
    [NSLayoutConstraint activateConstraints:@[
        [empty.centerXAnchor constraintEqualToAnchor:wrap.centerXAnchor],
        [empty.centerYAnchor constraintEqualToAnchor:wrap.centerYAnchor constant:-40],
        [empty.leadingAnchor constraintGreaterThanOrEqualToAnchor:wrap.leadingAnchor constant:20],
        [empty.trailingAnchor constraintLessThanOrEqualToAnchor:wrap.trailingAnchor constant:-20]
    ]];
    self.table.backgroundView = wrap;
}

- (void)toggleAllTapped {
    NSInteger running = 0;
    for (LHTask *t in [LHDownloadManager shared].tasks) if (t.state == LHTaskStateRunning) running++;
    if (running > 0) [[LHDownloadManager shared] pauseAll];
    else [[LHDownloadManager shared] resumeAll];
    [self refresh];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.shown.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    LHTaskCell *cell = [tableView dequeueReusableCellWithIdentifier:@"task"];
    if (!cell) cell = [[LHTaskCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"task"];
    LHTask *task = self.shown[indexPath.row];
    [cell applyTask:task];
    __weak typeof(self) weakSelf = self;
    cell.onAction = ^(LHTask *t) { [weakSelf handleAction:t]; };
    return cell;
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.row >= (NSInteger)self.shown.count) return nil;
    LHTask *task = self.shown[indexPath.row];
    UIContextualAction *del = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:@"删除" handler:^(UIContextualAction *action, UIView *sourceView, void (^completionHandler)(BOOL)) {
        [LHUIStyle confirm:self title:@"删除任务？" message:@"同时删除已下载的文件" destructive:YES completion:^{
            [[LHDownloadManager shared] removeTask:task deleteFile:YES];
            [self refresh];
        }];
        completionHandler(YES);
    }];
    del.backgroundColor = [LHTheme danger];
    UISwipeActionsConfiguration *cfg = [UISwipeActionsConfiguration configurationWithActions:@[del]];
    cfg.performsFirstActionWithFullSwipe = NO;
    return cfg;
}

- (void)handleAction:(LHTask *)task {
    if (!task) return;
    if (task.state == LHTaskStateDone) {
        if ([[NSFileManager defaultManager] fileExistsAtPath:task.filePath]) {
            [LHPlayerViewController presentFile:task.filePath from:self title:task.fileName];
        } else {
            [LHTools toast:@"文件已被移动或删除"];
        }
        return;
    }
    if (task.state == LHTaskStateRunning) {
        [[LHDownloadManager shared] pauseTask:task];
    } else {
        [[LHDownloadManager shared] resumeTask:task];
    }
    [self refresh];
}

@end

#pragma mark - 文件页

@interface LHFileCell : UITableViewCell
@property (nonatomic, strong) UIView *card;
@property (nonatomic, strong) UIView *iconBox;
@property (nonatomic, strong) UIImageView *icon;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *detailLabel;
@end

@implementation LHFileCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if (self = [super initWithStyle:style reuseIdentifier:reuseIdentifier]) {
        self.backgroundColor = [UIColor clearColor];
        self.contentView.backgroundColor = [UIColor clearColor];
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        _card = [LHTheme glassCell];
        _card.layer.cornerRadius = 16;
        [self.contentView addSubview:_card];
        _iconBox = [UIView new];
        _iconBox.layer.cornerRadius = 10;
        _iconBox.layer.cornerCurve = kCACornerCurveContinuous;
        [_card addSubview:_iconBox];
        _icon = [[UIImageView alloc] init];
        _icon.contentMode = UIViewContentModeScaleAspectFit;
        [_iconBox addSubview:_icon];
        _nameLabel = [LHTheme label:@"" font:[LHTheme f:14.5 w:UIFontWeightMedium] color:[LHTheme text]];
        _nameLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
        [_card addSubview:_nameLabel];
        _detailLabel = [LHTheme label:@"" font:[LHTheme f:11 w:UIFontWeightRegular] color:[LHTheme textFaint]];
        [_card addSubview:_detailLabel];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width;
    self.card.frame = CGRectMake(18, 4, w - 36, 62);
    self.iconBox.frame = CGRectMake(12, 15, 32, 32);
    self.icon.frame = CGRectMake(8, 8, 16, 16);
    self.nameLabel.frame = CGRectMake(56, 13, w - 36 - 56 - 16, 19);
    self.detailLabel.frame = CGRectMake(56, 34, w - 36 - 56 - 16, 15);
}

@end

@interface LHFilesViewController () <UITableViewDelegate, UITableViewDataSource, QLPreviewControllerDataSource>
@property (nonatomic, strong) UITableView *table;
@property (nonatomic, strong) NSMutableArray<NSString *> *files;
@property (nonatomic, strong) UILabel *summary;
@end

@implementation LHFilesViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [LHTheme bg];
    self.files = [NSMutableArray array];

    UIView *backdrop = [LHUIStyle backdrop];
    [self.view addSubview:backdrop];
    [NSLayoutConstraint activateConstraints:@[
        [backdrop.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [backdrop.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [backdrop.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [backdrop.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];

    UIView *bar = [UIView new];
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:bar];
    [NSLayoutConstraint activateConstraints:@[
        [bar.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [bar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [bar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [bar.heightAnchor constraintEqualToConstant:42]
    ]];
    self.summary = [LHTheme label:@"0 个文件" font:[LHTheme f:13 w:UIFontWeightMedium] color:[LHTheme textDim]];
    self.summary.translatesAutoresizingMaskIntoConstraints = NO;
    [bar addSubview:self.summary];
    UIButton *refresh = [LHUIStyle miniButton:@"刷新" color:[LHTheme textDim]];
    [refresh addTarget:self action:@selector(reload) forControlEvents:UIControlEventTouchUpInside];
    [bar addSubview:refresh];
    [NSLayoutConstraint activateConstraints:@[
        [self.summary.leadingAnchor constraintEqualToAnchor:bar.leadingAnchor constant:18],
        [self.summary.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],
        [refresh.trailingAnchor constraintEqualToAnchor:bar.trailingAnchor constant:-18],
        [refresh.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor]
    ]];

    self.table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.table.translatesAutoresizingMaskIntoConstraints = NO;
    self.table.backgroundColor = [UIColor clearColor];
    self.table.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.table.rowHeight = 70;
    self.table.delegate = self;
    self.table.dataSource = self;
    self.table.contentInset = UIEdgeInsetsMake(0, 0, 24, 0);
    if (@available(iOS 15.0, *)) self.table.sectionHeaderTopPadding = 0;
    [self.view addSubview:self.table];
    [NSLayoutConstraint activateConstraints:@[
        [self.table.topAnchor constraintEqualToAnchor:bar.bottomAnchor],
        [self.table.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.table.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.table.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(reload) name:LHDownloadDidUpdateNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(reload) name:LHDownloadDirectoryDidChangeNotification object:nil];
    [self reload];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reload];
}

- (void)reload {
    NSString *dir = [LHStore downloadsPath];
    NSArray *names = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:NULL] ?: @[];
    self.files = [[names filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSString *name, NSDictionary *bindings) {
        return ![name hasPrefix:@"."];
    }]] mutableCopy];
    [self.files sortUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        NSDictionary *aa = [[NSFileManager defaultManager] attributesOfItemAtPath:[dir stringByAppendingPathComponent:a] error:NULL];
        NSDictionary *bb = [[NSFileManager defaultManager] attributesOfItemAtPath:[dir stringByAppendingPathComponent:b] error:NULL];
        return [bb[NSFileModificationDate] compare:aa[NSFileModificationDate]];
    }];
    long long total = 0;
    for (NSString *n in self.files) {
        NSDictionary *attr = [[NSFileManager defaultManager] attributesOfItemAtPath:[dir stringByAppendingPathComponent:n] error:NULL];
        total += [attr fileSize];
    }
    self.summary.text = self.files.count ? [NSString stringWithFormat:@"%lu 个文件 · %@", (unsigned long)self.files.count, [LHTools humanSize:total]] : @"文件";
    [self.table reloadData];
    [self updateEmptyState];
}

- (void)updateEmptyState {
    if (self.files.count) { self.table.backgroundView = nil; return; }
    UIView *empty = [LHUIStyle emptyState:@"folder" title:@"还没有下载文件" subtitle:@"下载完成后会出现在这里，也可以在「文件」App 里访问"];
    UIView *wrap = [UIView new];
    [wrap addSubview:empty];
    [NSLayoutConstraint activateConstraints:@[
        [empty.centerXAnchor constraintEqualToAnchor:wrap.centerXAnchor],
        [empty.centerYAnchor constraintEqualToAnchor:wrap.centerYAnchor constant:-40],
        [empty.leadingAnchor constraintGreaterThanOrEqualToAnchor:wrap.leadingAnchor constant:20],
        [empty.trailingAnchor constraintLessThanOrEqualToAnchor:wrap.trailingAnchor constant:-20]
    ]];
    self.table.backgroundView = wrap;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.files.count;
}

- (NSString *)pathAt:(NSIndexPath *)indexPath {
    return [[LHStore downloadsPath] stringByAppendingPathComponent:self.files[indexPath.row]];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    LHFileCell *cell = [tableView dequeueReusableCellWithIdentifier:@"file"];
    if (!cell) cell = [[LHFileCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"file"];
    NSString *path = [self pathAt:indexPath];
    NSDictionary *attr = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL];
    cell.nameLabel.text = self.files[indexPath.row];
    NSDateFormatter *df = [NSDateFormatter new];
    df.dateFormat = @"MM-dd HH:mm";
    cell.detailLabel.text = [NSString stringWithFormat:@"%@ · %@", [LHTools humanSize:[attr fileSize]], [df stringFromDate:attr[NSFileModificationDate] ?: [NSDate date]]];

    NSString *ext = [path pathExtension].lowercaseString;
    NSString *symbol = @"doc.fill";
    UIColor *color = [LHTheme textDim];
    if ([@[@"mp4", @"mov", @"m4v", @"ts", @"mkv", @"webm", @"flv"] containsObject:ext]) { symbol = @"film.fill"; color = [LHTheme accent2]; }
    else if ([@[@"mp3", @"m4a", @"aac", @"wav"] containsObject:ext]) { symbol = @"music.note"; color = [LHTheme accent]; }
    else if ([@[@"jpg", @"jpeg", @"png", @"heic", @"gif"] containsObject:ext]) { symbol = @"photo.fill"; color = [LHTheme warn]; }
    else if ([@[@"zip", @"rar", @"7z", @"ipa", @"dmg"] containsObject:ext]) { symbol = @"archivebox.fill"; color = [LHTheme success]; }
    else if ([@[@"pdf"] containsObject:ext]) { symbol = @"doc.richtext.fill"; color = [LHTheme danger]; }
    cell.icon.image = [LHTheme symbol:symbol size:17 color:color];
    cell.iconBox.backgroundColor = [color colorWithAlphaComponent:[LHTheme isDark] ? 0.16 : 0.11];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    [self previewPath:[self pathAt:indexPath]];
}

- (void)previewPath:(NSString *)path {
    QLPreviewController *ql = [QLPreviewController new];
    ql.dataSource = self;
    objc_setAssociatedObject(ql, &kPreviewPathKey, path, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [self presentViewController:ql animated:YES completion:nil];
}

- (NSInteger)numberOfPreviewItemsInPreviewController:(QLPreviewController *)controller { return 1; }

- (id<QLPreviewItem>)previewController:(QLPreviewController *)controller previewItemAtIndex:(NSInteger)index {
    NSString *path = objc_getAssociatedObject(controller, &kPreviewPathKey);
    return [NSURL fileURLWithPath:path];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    NSString *path = [self pathAt:indexPath];
    UIContextualAction *share = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal title:@"分享" handler:^(UIContextualAction *action, UIView *sourceView, void (^completionHandler)(BOOL)) {
        UIActivityViewController *vc = [[UIActivityViewController alloc] initWithActivityItems:@[[NSURL fileURLWithPath:path]] applicationActivities:nil];
        vc.popoverPresentationController.sourceView = self.view;
        [self presentViewController:vc animated:YES completion:nil];
        completionHandler(YES);
    }];
    share.backgroundColor = [LHTheme accent];

    UIContextualAction *del = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:@"删除" handler:^(UIContextualAction *action, UIView *sourceView, void (^completionHandler)(BOOL)) {
        [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
        [self reload];
        completionHandler(YES);
    }];
    del.backgroundColor = [LHTheme danger];

    UISwipeActionsConfiguration *cfg = [UISwipeActionsConfiguration configurationWithActions:@[del, share]];
    cfg.performsFirstActionWithFullSwipe = NO;
    return cfg;
}

- (UIContextMenuConfiguration *)tableView:(UITableView *)tableView contextMenuConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath point:(CGPoint)point {
    NSString *path = [self pathAt:indexPath];
    return [UIContextMenuConfiguration configurationWithIdentifier:nil previewProvider:nil actionProvider:^UIMenu *(NSArray<UIMenuElement *> *suggestedActions) {
        UIAction *play = [UIAction actionWithTitle:@"播放 / 预览" image:[LHTheme symbol:@"play.rectangle" size:14 color:[LHTheme text]] identifier:nil handler:^(UIAction *a) {
            [self previewPath:path];
        }];
        UIAction *share = [UIAction actionWithTitle:@"分享 / 存储到「文件」" image:[LHTheme symbol:@"square.and.arrow.up" size:14 color:[LHTheme text]] identifier:nil handler:^(UIAction *a) {
            UIActivityViewController *vc = [[UIActivityViewController alloc] initWithActivityItems:@[[NSURL fileURLWithPath:path]] applicationActivities:nil];
            vc.popoverPresentationController.sourceView = self.view;
            [self presentViewController:vc animated:YES completion:nil];
        }];
        UIAction *copy = [UIAction actionWithTitle:@"复制文件名" image:[LHTheme symbol:@"doc.on.doc" size:14 color:[LHTheme text]] identifier:nil handler:^(UIAction *a) {
            UIPasteboard.generalPasteboard.string = path.lastPathComponent;
            [LHTools toast:@"已复制文件名"];
        }];
        return [UIMenu menuWithChildren:@[play, share, copy]];
    }];
}

@end

#pragma mark - 传输页（下载 + 文件）

@interface LHTransferViewController ()
@property (nonatomic, strong) UISegmentedControl *segment;
@property (nonatomic, strong) LHDownloadsViewController *downloads;
@property (nonatomic, strong) LHFilesViewController *files;
@end

@implementation LHTransferViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [LHTheme bg];

    UIView *backdrop = [LHUIStyle backdrop];
    backdrop.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:backdrop];

    self.segment = [[UISegmentedControl alloc] initWithItems:@[@"下载", @"文件"]];
    self.segment.selectedSegmentIndex = 0;
    self.segment.selectedSegmentTintColor = [LHTheme isDark] ? [LHTheme hex:0x3A465C] : UIColor.whiteColor;
    self.segment.backgroundColor = [LHTheme fill];
    [self.segment setTitleTextAttributes:@{NSForegroundColorAttributeName: [LHTheme textDim],
                                           NSFontAttributeName: [LHTheme f:13 w:UIFontWeightMedium]}
                                forState:UIControlStateNormal];
    [self.segment setTitleTextAttributes:@{NSForegroundColorAttributeName: [LHTheme text],
                                           NSFontAttributeName: [LHTheme f:13 w:UIFontWeightSemibold]}
                                forState:UIControlStateSelected];
    [self.segment addTarget:self action:@selector(segmentChanged) forControlEvents:UIControlEventValueChanged];

    UIView *head = [LHUIStyle pageHeader:@"传输" subtitle:@"下载任务与已保存文件" accessoryView:self.segment width:138];
    [self.view addSubview:head];

    UIView *container = [UIView new];
    container.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:container];

    [NSLayoutConstraint activateConstraints:@[
        [backdrop.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [backdrop.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [backdrop.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [backdrop.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [head.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [head.heightAnchor constraintEqualToConstant:50],

        [container.topAnchor constraintEqualToAnchor:head.bottomAnchor constant:10],
        [container.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];
    // 页头直接是内容列；容器按整屏铺，子页面里的卡片自己留 18，
    // 两边刚好落在同一条竖线上，不会叠成 36。
    [LHUIStyle pinColumn:head to:self.view inset:18 maxWidth:[LHUIStyle contentMaxWidth]];
    [LHUIStyle pinColumn:container to:self.view inset:0 maxWidth:[LHUIStyle contentMaxWidth] + 36];

    self.downloads = [LHDownloadsViewController new];
    self.files = [LHFilesViewController new];
    for (UIViewController *child in @[self.downloads, self.files]) {
        [self addChildViewController:child];
        child.view.translatesAutoresizingMaskIntoConstraints = NO;
        [container addSubview:child.view];
        [NSLayoutConstraint activateConstraints:@[
            [child.view.topAnchor constraintEqualToAnchor:container.topAnchor],
            [child.view.leadingAnchor constraintEqualToAnchor:container.leadingAnchor],
            [child.view.trailingAnchor constraintEqualToAnchor:container.trailingAnchor],
            [child.view.bottomAnchor constraintEqualToAnchor:container.bottomAnchor]
        ]];
        [child didMoveToParentViewController:self];
    }
    self.files.view.hidden = YES;
}

- (void)segmentChanged {
    BOOL showFiles = self.segment.selectedSegmentIndex == 1;
    self.downloads.view.hidden = showFiles;
    self.files.view.hidden = !showFiles;
    UIViewController *shown = showFiles ? self.files : self.downloads;
    [shown viewWillAppear:NO];
    [LHTools haptic];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:YES animated:NO];
    UIViewController *shown = self.segment.selectedSegmentIndex == 1 ? self.files : self.downloads;
    [shown viewWillAppear:animated];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (self.navigationController.viewControllers.firstObject == self) {
        [self.navigationController setNavigationBarHidden:NO animated:animated];
    }
}

@end
