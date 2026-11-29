//
//  LHDownloadPath.m
//  文件下载助手 — 下载目录选择
//

#import "LHDownloadPath.h"
#import "LHUI.h"

#pragma mark - 路径单元格

@interface LHDownloadPathCell : UITableViewCell
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *valueLabel;
- (void)setTitle:(NSString *)title path:(NSString *)path;
@end

@implementation LHDownloadPathCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
        self.backgroundColor = [LHTheme glassSurface];
        self.selectionStyle = UITableViewCellSelectionStyleDefault;

        _titleLabel = [LHTheme label:@"" font:[LHTheme f:15.5 w:UIFontWeightRegular] color:[LHTheme text]];
        [self.contentView addSubview:_titleLabel];

        _valueLabel = [LHTheme label:@"" font:[LHTheme f:11.5 w:UIFontWeightRegular] color:[LHTheme textFaint]];
        _valueLabel.numberOfLines = 2;
        _valueLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
        [self.contentView addSubview:_valueLabel];
    }
    return self;
}

- (void)setTitle:(NSString *)title path:(NSString *)path {
    self.titleLabel.text = title;
    self.valueLabel.text = path;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width;
    self.titleLabel.frame = CGRectMake(16, 9, w - 32, 19);
    self.valueLabel.frame = CGRectMake(16, 29, w - 32, 30);
}

@end

#pragma mark - 下载目录页

@interface LHDownloadFolderViewController () <UITableViewDelegate, UITableViewDataSource, UIDocumentPickerDelegate>
@property (nonatomic, strong) UITableView *table;
@property (nonatomic, strong) NSArray<NSDictionary *> *sections;
@end

@implementation LHDownloadFolderViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"下载目录";
    self.view.backgroundColor = [LHTheme bg];
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;

    self.table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.table.translatesAutoresizingMaskIntoConstraints = NO;
    self.table.backgroundColor = UIColor.clearColor;
    self.table.delegate = self;
    self.table.dataSource = self;
    self.table.separatorColor = [LHTheme line];
    self.table.indicatorStyle = [LHTheme isDark] ? UIScrollViewIndicatorStyleWhite : UIScrollViewIndicatorStyleBlack;
    [self.view addSubview:self.table];
    [NSLayoutConstraint activateConstraints:@[
        [self.table.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.table.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.table.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.table.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];

    [self rebuild];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self rebuild];
}

static UIImage *LHDirIcon(NSString *symbol, UIColor *color) {
    CGSize size = CGSizeMake(29, 29);
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:size];
    return [r imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [color setFill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, size.width, size.height) cornerRadius:7] fill];
        UIImage *glyph = [LHTheme symbol:symbol size:15 color:UIColor.whiteColor];
        [glyph drawInRect:CGRectMake((size.width - glyph.size.width) / 2,
                                     (size.height - glyph.size.height) / 2,
                                     glyph.size.width, glyph.size.height)];
    }];
}

- (void)rebuild {
    BOOL external = [LHStore usesExternalDownloadFolder];
    NSString *path = [LHStore downloadsPath];
    NSString *sub = [LHStore shared].downloadSubdir;
    NSString *folderName = [LHStore externalDownloadFolderName];
    NSString *free = [LHTools humanSize:(long long)[LHStore freeSpaceAtDownloadsPath]];

    NSString *location = external
        ? [NSString stringWithFormat:@"系统文件夹 · %@", folderName.length ? folderName : @"已选择"]
        : @"应用内文件夹";

    self.sections = @[
        @{@"title": @"当前位置",
          @"footer": external
              ? @"已获得这个系统文件夹的访问授权。App 只在这里读写下载文件，不会访问「文件」App 的其他位置；文件夹被删除或权限失效时会自动回到应用内目录。"
              : @"应用内目录卸载 App 时会一起删除。可在「文件」App → 我的 iPhone → 文件下载助手 里查看，也可以改成 iCloud Drive 或其他文件夹。",
          @"rows": @[
              @{@"id": @"type", @"title": @"目录类型", @"detail": location, @"icon": external ? @"folder.fill" : @"iphone", @"tint": external ? @0x4E8BF0 : @0x6E7BF0},
              @{@"id": @"path", @"title": @"完整路径", @"detail": path, @"path": @YES},
              @{@"id": @"space", @"title": @"可用空间", @"detail": free, @"icon": @"internaldrive", @"tint": @0x8A93A4}
          ]},
        @{@"title": @"子目录",
          @"footer": @"留空表示直接放在上面的目录里。可以填多层，例如「电影/2026」，最多 4 层；修改后只影响新的下载任务。",
          @"rows": @[
              @{@"id": @"subdir", @"title": @"文件夹名称", @"detail": sub.length ? sub : @"直接放在根目录", @"icon": @"folder.badge.plus", @"tint": @0x22B8CF}
          ]},
        @{@"title": @"系统文件夹",
          @"footer": @"支持 iCloud Drive、「我的 iPhone」和外接存储。首次选择后 App 会保存访问书签，下次启动仍然可用。",
          @"rows": @[
              @{@"id": @"pick", @"title": @"选择文件夹…", @"detail": @"文件 App", @"icon": @"folder.fill", @"tint": @0x4E8BF0},
              @{@"id": @"reset", @"title": @"恢复默认目录", @"detail": @"应用内「下载」", @"icon": @"arrow.counterclockwise", @"tint": @0xE06060, @"danger": @YES}
          ]}
    ];
    [self.table reloadData];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return self.sections.count; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return [self.sections[section][@"rows"] count]; }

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

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    NSDictionary *row = self.sections[indexPath.section][@"rows"][indexPath.row];
    return row[@"path"] ? 64 : 50;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    NSDictionary *row = self.sections[indexPath.section][@"rows"][indexPath.row];

    if (row[@"path"]) {
        LHDownloadPathCell *cell = [tableView dequeueReusableCellWithIdentifier:@"path"];
        if (!cell) cell = [[LHDownloadPathCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"path"];
        [cell setTitle:row[@"title"] path:row[@"detail"]];
        return cell;
    }

    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"dir"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:@"dir"];
    cell.backgroundColor = [LHTheme glassSurface];
    cell.textLabel.text = row[@"title"];
    cell.textLabel.textColor = row[@"danger"] ? [LHTheme hex:0xE06060] : [LHTheme text];
    cell.textLabel.font = [LHTheme f:15.5 w:UIFontWeightRegular];
    cell.detailTextLabel.text = row[@"detail"];
    cell.detailTextLabel.textColor = [LHTheme textFaint];
    cell.detailTextLabel.font = [LHTheme f:12.5 w:UIFontWeightRegular];
    cell.detailTextLabel.adjustsFontSizeToFitWidth = YES;
    cell.detailTextLabel.minimumScaleFactor = 0.8;
    cell.imageView.image = nil;

    if (row[@"icon"]) {
        cell.imageView.image = LHDirIcon(row[@"icon"], [LHTheme hex:[row[@"tint"] integerValue]]);
    }

    if ([row[@"id"] isEqualToString:@"space"] || [row[@"id"] isEqualToString:@"type"]) {
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.accessoryType = UITableViewCellAccessoryNone;
    } else {
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *row = self.sections[indexPath.section][@"rows"][indexPath.row];
    NSString *rid = row[@"id"];

    if ([rid isEqualToString:@"path"]) {
        UIPasteboard.generalPasteboard.string = [LHStore downloadsPath];
        [LHTools toast:@"路径已复制"];
        return;
    }
    if ([rid isEqualToString:@"subdir"]) {
        [self editSubdir];
        return;
    }
    if ([rid isEqualToString:@"pick"]) {
        [self pickFolder];
        return;
    }
    if ([rid isEqualToString:@"reset"]) {
        [self resetFolder];
        return;
    }
}

#pragma mark 操作

- (void)editSubdir {
    LHStore *store = [LHStore shared];
    BOOL external = [LHStore usesExternalDownloadFolder];
    NSString *message = external
        ? @"在所选系统文件夹里再建一层子目录。留空表示直接放在所选文件夹根目录。"
        : @"相对应用内 Documents 的子目录。留空表示直接放在 Documents 根目录。";
    __weak typeof(self) weakSelf = self;
    [LHUIStyle input:self
               title:@"下载子目录"
             message:message
                text:store.downloadSubdir
         placeholder:@"例如 下载 或 电影/2026"
          completion:^(NSString *value) {
        NSString *clean = [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        store.downloadSubdir = clean;
        [store save];
        [weakSelf rebuild];
        [LHTools toast:clean.length ? [NSString stringWithFormat:@"子目录：%@", clean] : @"已改为直接放在根目录"];
    }];
}

- (void)pickFolder {
    UIDocumentPickerViewController *picker =
        [[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[@"public.folder"]
                                                              inMode:UIDocumentPickerModeOpen];
    picker.delegate = self;
    picker.allowsMultipleSelection = NO;
    picker.modalPresentationStyle = UIModalPresentationFormSheet;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)resetFolder {
    BOOL external = [LHStore usesExternalDownloadFolder];
    NSString *sub = [LHStore shared].downloadSubdir;
    if (!external && [sub isEqualToString:@"下载"]) {
        [LHTools toast:@"已经是默认目录"];
        return;
    }
    __weak typeof(self) weakSelf = self;
    [LHUIStyle confirm:self
                 title:@"恢复默认下载目录？"
               message:@"恢复为应用内 Documents/下载，已下载的文件不会被删除，需要的话请先到原目录里整理。"
          destructive:YES
            completion:^{
        [LHStore resetDownloadFolder];
        [[LHStore shared] save];
        [weakSelf rebuild];
        [LHTools toast:@"已恢复默认目录"];
    }];
}

#pragma mark 文件夹选择

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject;
    if (!url) return;
    NSError *error = nil;
    if ([LHStore setExternalDownloadFolder:url error:&error]) {
        [[LHStore shared] save];
        [self rebuild];
        [LHTools toast:[NSString stringWithFormat:@"下载目录已改为「%@」", url.lastPathComponent ?: @"所选文件夹"]];
        return;
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"无法使用这个文件夹"
                                                                   message:error.localizedDescription ?: @"换一个位置再试，或改用应用内目录。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    // 用户取消，不改动当前目录
}

@end
