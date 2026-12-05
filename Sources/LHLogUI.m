//
//  LHLogUI.m
//  运行日志查看页：本机日志，可复制 / 导出给维护者
//

#import "LHLogUI.h"
#import "LHLog.h"
#import "LHUI.h"

@interface LHLogViewController ()
@property (nonatomic, strong) UILabel *summaryLabel;
@property (nonatomic, strong) UILabel *hintLabel;
@property (nonatomic, strong) UISegmentedControl *segment;
@property (nonatomic, strong) UITextView *textView;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, copy) NSArray<NSString *> *allLines;
@property (nonatomic, assign) BOOL errorsOnly;
@end

@implementation LHLogViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"运行日志";
    self.view.backgroundColor = [LHTheme bg];

    UIView *backdrop = [LHUIStyle backdrop];
    [self.view addSubview:backdrop];

    UIView *card = [LHTheme cardView];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:card];

    self.summaryLabel = [LHTheme label:@"" font:[LHTheme f:12.5 w:UIFontWeightSemibold] color:[LHTheme text]];
    self.summaryLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.summaryLabel.numberOfLines = 0;
    [card addSubview:self.summaryLabel];

    self.hintLabel = [LHTheme label:@"记录只保存在本机，不上传；Cookie、签名等敏感信息已打码。遇到下载失败，点「导出日志」发给我即可定位。"
                               font:[LHTheme f:11 w:UIFontWeightRegular] color:[LHTheme textFaint]];
    self.hintLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.hintLabel.numberOfLines = 0;
    [self.view addSubview:self.hintLabel];

    self.segment = [[UISegmentedControl alloc] initWithItems:@[@"全部", @"只看报错"]];
    self.segment.selectedSegmentIndex = 0;
    self.segment.translatesAutoresizingMaskIntoConstraints = NO;
    [self.segment addTarget:self action:@selector(segmentChanged:) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:self.segment];

    UIView *logCard = [LHTheme cardView];
    logCard.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:logCard];

    self.textView = [[UITextView alloc] initWithFrame:CGRectZero];
    self.textView.translatesAutoresizingMaskIntoConstraints = NO;
    self.textView.editable = NO;
    self.textView.selectable = YES;
    self.textView.alwaysBounceVertical = YES;
    self.textView.backgroundColor = [UIColor clearColor];
    self.textView.textColor = [LHTheme text];
    self.textView.font = [UIFont monospacedSystemFontOfSize:10.5 weight:UIFontWeightRegular];
    self.textView.textContainerInset = UIEdgeInsetsMake(12, 12, 12, 12);
    self.textView.indicatorStyle = [LHTheme isDark] ? UIScrollViewIndicatorStyleWhite : UIScrollViewIndicatorStyleBlack;
    [logCard addSubview:self.textView];

    self.emptyLabel = [LHTheme label:@"还没有日志\n复现一次下载失败后再回来看看"
                                font:[LHTheme f:13 w:UIFontWeightRegular] color:[LHTheme textFaint]];
    self.emptyLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.emptyLabel.numberOfLines = 0;
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;
    self.emptyLabel.hidden = YES;
    [logCard addSubview:self.emptyLabel];

    UIButton *copy = [LHTheme ghostButton:@"复制" symbol:@"doc.on.doc"];
    UIButton *export = [LHTheme ghostButton:@"导出日志" symbol:@"square.and.arrow.up"];
    UIButton *clear = [LHTheme ghostButton:@"清空" symbol:@"trash"];
    [copy addTarget:self action:@selector(copyTapped) forControlEvents:UIControlEventTouchUpInside];
    [export addTarget:self action:@selector(exportTapped) forControlEvents:UIControlEventTouchUpInside];
    [clear addTarget:self action:@selector(clearTapped) forControlEvents:UIControlEventTouchUpInside];
    UIStackView *actions = [[UIStackView alloc] initWithArrangedSubviews:@[copy, export, clear]];
    actions.axis = UILayoutConstraintAxisHorizontal;
    actions.spacing = 8;
    actions.distribution = UIStackViewDistributionFillEqually;
    actions.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:actions];

    UIBarButtonItem *refresh = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"arrow.clockwise"]
                                                               style:UIBarButtonItemStylePlain
                                                              target:self
                                                              action:@selector(refresh)];

    [NSLayoutConstraint activateConstraints:@[
        [backdrop.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [backdrop.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [backdrop.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [backdrop.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [card.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:6],
        [card.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16],
        [card.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],

        [self.summaryLabel.topAnchor constraintEqualToAnchor:card.topAnchor constant:12],
        [self.summaryLabel.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
        [self.summaryLabel.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
        [self.summaryLabel.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-12],

        [self.hintLabel.topAnchor constraintEqualToAnchor:card.bottomAnchor constant:8],
        [self.hintLabel.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:20],
        [self.hintLabel.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-20],

        [self.segment.topAnchor constraintEqualToAnchor:self.hintLabel.bottomAnchor constant:12],
        [self.segment.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16],
        [self.segment.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],
        [self.segment.heightAnchor constraintEqualToConstant:32],

        [logCard.topAnchor constraintEqualToAnchor:self.segment.bottomAnchor constant:10],
        [logCard.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16],
        [logCard.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],

        [self.textView.topAnchor constraintEqualToAnchor:logCard.topAnchor constant:2],
        [self.textView.leadingAnchor constraintEqualToAnchor:logCard.leadingAnchor constant:2],
        [self.textView.trailingAnchor constraintEqualToAnchor:logCard.trailingAnchor constant:-2],
        [self.textView.bottomAnchor constraintEqualToAnchor:logCard.bottomAnchor constant:-2],

        [self.emptyLabel.centerXAnchor constraintEqualToAnchor:logCard.centerXAnchor],
        [self.emptyLabel.centerYAnchor constraintEqualToAnchor:logCard.centerYAnchor],

        [actions.topAnchor constraintEqualToAnchor:logCard.bottomAnchor constant:12],
        [actions.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16],
        [actions.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],
        [actions.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-12],
        [actions.heightAnchor constraintEqualToConstant:44]
    ]];

    self.navigationItem.rightBarButtonItem = refresh;
    [self refresh];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    // 「我的」根页隐藏了导航栏，推入这一页要把返回按钮放出来
    [self.navigationController setNavigationBarHidden:NO animated:NO];
    [self refresh];
}

- (void)refresh {
    self.allLines = [LHLog tailLines:1200];
    [self render];
    NSString *size = [LHLog sizeText];
    NSInteger errors = [LHLog recentErrorCount];
    self.summaryLabel.text = [NSString stringWithFormat:@"共 %lu 行 · 报错 %ld 条 · %@\n%@",
                              (unsigned long)self.allLines.count, (long)errors, size,
                              self.allLines.firstObject ? [self briefOfLine:self.allLines.firstObject] : @"（暂无记录）"];
}

/// 取一行日志里「时间 + 级别」之后的内容，摘要够用即可
- (NSString *)briefOfLine:(NSString *)line {
    if (line.length <= 68) return line;
    return [[line substringToIndex:68] stringByAppendingString:@"…"];
}

- (void)render {
    NSArray<NSString *> *lines = self.allLines;
    if (self.errorsOnly) {
        NSMutableArray<NSString *> *filtered = [NSMutableArray array];
        for (NSString *l in lines) {
            if ([l containsString:@" E ["] || [l containsString:@" W ["]) [filtered addObject:l];
        }
        lines = filtered;
    }
    NSString *text = [lines componentsJoinedByString:@"\n"];
    self.textView.text = text;
    self.emptyLabel.hidden = text.length > 0;
    if (text.length) {
        NSRange end = NSMakeRange(text.length, 0);
        [self.textView scrollRangeToVisible:end];
    }
}

- (void)segmentChanged:(UISegmentedControl *)seg {
    self.errorsOnly = seg.selectedSegmentIndex == 1;
    [self render];
}

#pragma mark - 动作

- (void)copyTapped {
    NSString *text = [LHLog reportText];
    [UIPasteboard generalPasteboard].string = text;
    [LHTools haptic];
    [LHTools toast:@"日志已复制，可直接粘贴发送"];
}

- (void)exportTapped {
    NSString *text = [LHLog reportText];
    NSDateFormatter *f = [NSDateFormatter new];
    f.dateFormat = @"MMdd-HHmm";
    NSString *name = [NSString stringWithFormat:@"下载助手日志-%@.txt", [f stringFromDate:[NSDate date]]];
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:name];
    NSError *err = nil;
    [text writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:&err];
    if (err) { [LHTools toast:@"导出失败，可先用「复制」"]; return; }

    UIActivityViewController *vc = [[UIActivityViewController alloc] initWithActivityItems:@[[NSURL fileURLWithPath:path]] applicationActivities:nil];
    if (vc.popoverPresentationController) {
        vc.popoverPresentationController.sourceView = self.view;
        vc.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width / 2, self.view.bounds.size.height - 60, 1, 1);
    }
    [self presentViewController:vc animated:YES completion:nil];
}

- (void)clearTapped {
    [LHUIStyle confirm:self
                 title:@"清空运行日志？"
               message:@"清空后之前的报错记录就没有了，建议先把日志导出保存。"
           destructive:YES
            completion:^{
        [LHLog clear];
        [self refresh];
        [LHTools toast:@"日志已清空"];
    }];
}

@end
