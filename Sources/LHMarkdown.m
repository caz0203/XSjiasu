//
//  LHMarkdown.m
//

#import "LHMarkdown.h"
#import "LHCore.h"

static UIFont *MDCodeFont(CGFloat size) {
    return [UIFont monospacedSystemFontOfSize:size weight:UIFontWeightRegular];
}

/// 行内：`code`、**粗体**、*斜体*、[文字](链接)
static void MDAppendInline(NSMutableAttributedString *out,
                           NSString *text,
                           UIFont *font,
                           UIColor *color,
                           UIColor *codeColor,
                           UIColor *linkColor) {
    NSUInteger i = 0, n = text.length;
    NSMutableString *buffer = [NSMutableString string];

    void (^flush)(void) = ^{
        if (buffer.length == 0) return;
        NSAttributedString *chunk = [[NSAttributedString alloc] initWithString:buffer attributes:@{
            NSFontAttributeName: font,
            NSForegroundColorAttributeName: color
        }];
        [out appendAttributedString:chunk];
        [buffer setString:@""];
    };

    while (i < n) {
        unichar c = [text characterAtIndex:i];

        // 行内代码
        if (c == '`') {
            NSRange rest = NSMakeRange(i + 1, n - i - 1);
            NSRange close = [text rangeOfString:@"`" options:0 range:rest];
            if (close.location != NSNotFound) {
                flush();
                NSString *code = [text substringWithRange:NSMakeRange(i + 1, close.location - i - 1)];
                NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
                ps.lineSpacing = 1;
                NSAttributedString *chunk = [[NSAttributedString alloc] initWithString:code attributes:@{
                    NSFontAttributeName: MDCodeFont(font.pointSize - 0.5),
                    NSForegroundColorAttributeName: codeColor,
                    NSBackgroundColorAttributeName: [codeColor colorWithAlphaComponent:0.10],
                    NSParagraphStyleAttributeName: ps
                }];
                [out appendAttributedString:chunk];
                i = close.location + 1;
                continue;
            }
        }

        // 粗体 / 斜体
        if (c == '*') {
            BOOL strong = (i + 1 < n && [text characterAtIndex:i + 1] == '*');
            NSString *marker = strong ? @"**" : @"*";
            NSUInteger start = i + marker.length;
            if (start < n) {
                NSRange close = [text rangeOfString:marker options:0 range:NSMakeRange(start, n - start)];
                if (close.location != NSNotFound && close.location > start) {
                    flush();
                    NSString *inner = [text substringWithRange:NSMakeRange(start, close.location - start)];
                    UIFont *f = strong ? [UIFont systemFontOfSize:font.pointSize weight:UIFontWeightSemibold]
                                       : [UIFont italicSystemFontOfSize:font.pointSize];
                    NSMutableAttributedString *tmp = [[NSMutableAttributedString alloc] init];
                    MDAppendInline(tmp, inner, f, color, codeColor, linkColor);
                    [out appendAttributedString:tmp];
                    i = close.location + marker.length;
                    continue;
                }
            }
        }

        // 链接
        if (c == '[') {
            NSRange rest = NSMakeRange(i, n - i);
            NSRange closeBracket = [text rangeOfString:@"](" options:0 range:rest];
            if (closeBracket.location != NSNotFound) {
                NSRange closeParen = [text rangeOfString:@")" options:0
                                                  range:NSMakeRange(closeBracket.location + 2,
                                                                    n - closeBracket.location - 2)];
                if (closeParen.location != NSNotFound) {
                    flush();
                    NSString *label = [text substringWithRange:NSMakeRange(i + 1, closeBracket.location - i - 1)];
                    NSString *url = [text substringWithRange:NSMakeRange(closeBracket.location + 2,
                                                                         closeParen.location - closeBracket.location - 2)];
                    NSMutableAttributedString *chunk = [[NSMutableAttributedString alloc]
                        initWithString:label.length ? label : url
                            attributes:@{NSFontAttributeName: font,
                                         NSForegroundColorAttributeName: linkColor}];
                    NSURL *u = [NSURL URLWithString:url];
                    if (u) [chunk addAttribute:NSLinkAttributeName value:u range:NSMakeRange(0, chunk.length)];
                    [out appendAttributedString:chunk];
                    i = closeParen.location + 1;
                    continue;
                }
            }
        }

        [buffer appendFormat:@"%C", c];
        i++;
    }
    flush();
}

@implementation LHMarkdown

+ (NSAttributedString *)render:(NSString *)markdown {
    UIColor *text = [LHTheme text];
    UIColor *dim = [LHTheme textDim];
    UIColor *faint = [LHTheme textFaint];
    UIColor *accent = [LHTheme accent];
    UIColor *codeColor = [LHTheme isDark] ? [LHTheme hex:0xE6B980] : [LHTheme hex:0xA05A2C];

    NSMutableAttributedString *out = [[NSMutableAttributedString alloc] init];
    if (markdown.length == 0) return out;

    UIFont *bodyFont = [LHTheme f:12.5 w:UIFontWeightRegular];
    NSArray<NSString *> *lines = [markdown componentsSeparatedByString:@"\n"];

    __block BOOL inFence = NO;
    NSMutableArray<NSString *> *fenceLines = [NSMutableArray array];

    void (^appendCodeBlock)(void) = ^{
        if (fenceLines.count == 0) return;
        NSString *code = [fenceLines componentsJoinedByString:@"\n"];
        NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
        ps.lineSpacing = 2;
        ps.paragraphSpacingBefore = 6;
        ps.paragraphSpacing = 8;
        ps.firstLineHeadIndent = 10;
        ps.headIndent = 10;
        NSAttributedString *chunk = [[NSAttributedString alloc] initWithString:[code stringByAppendingString:@"\n"] attributes:@{
            NSFontAttributeName: MDCodeFont(10.8),
            NSForegroundColorAttributeName: [LHTheme isDark] ? [LHTheme hex:0xC9D4E3] : [LHTheme hex:0x2C3444],
            NSBackgroundColorAttributeName: [LHTheme isDark] ? [LHTheme hex:0x141A24] : [LHTheme hex:0xF2F4F8],
            NSParagraphStyleAttributeName: ps
        }];
        [out appendAttributedString:chunk];
    };

    for (NSString *rawLine in lines) {
        NSString *line = [rawLine stringByReplacingOccurrencesOfString:@"\t" withString:@"    "];
        NSString *trim = [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];

        // 代码围栏
        if ([trim hasPrefix:@"```"]) {
            if (inFence) {
                appendCodeBlock();
                [fenceLines removeAllObjects];
                inFence = NO;
            } else {
                inFence = YES;
            }
            continue;
        }
        if (inFence) {
            [fenceLines addObject:line];
            continue;
        }

        if (trim.length == 0) {
            [out appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n" attributes:@{
                NSFontAttributeName: [LHTheme f:5 w:UIFontWeightRegular]
            }]];
            continue;
        }

        // 分割线
        if ((trim.length >= 3) &&
            ([[trim stringByReplacingOccurrencesOfString:@"-" withString:@""] length] == 0 ||
             [[trim stringByReplacingOccurrencesOfString:@"*" withString:@""] length] == 0 ||
             [[trim stringByReplacingOccurrencesOfString:@"_" withString:@""] length] == 0)) {
            NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
            ps.paragraphSpacingBefore = 8;
            ps.paragraphSpacing = 8;
            [out appendAttributedString:[[NSAttributedString alloc] initWithString:@"──────────────\n" attributes:@{
                NSFontAttributeName: [LHTheme f:9 w:UIFontWeightRegular],
                NSForegroundColorAttributeName: [LHTheme line],
                NSParagraphStyleAttributeName: ps
            }]];
            continue;
        }

        // 标题
        if ([trim hasPrefix:@"#"]) {
            NSInteger level = 0;
            while (level < (NSInteger)trim.length && level < 6 && [trim characterAtIndex:level] == '#') level++;
            if (level > 0 && level < (NSInteger)trim.length && [trim characterAtIndex:level] == ' ') {
                NSString *content = [[trim substringFromIndex:level + 1]
                    stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
                // 去掉行尾的 # 号
                while ([content hasSuffix:@"#"] && content.length > 1) {
                    content = [[content substringToIndex:content.length - 1]
                        stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
                }
                CGFloat size = level == 1 ? 19 : (level == 2 ? 16 : 14);
                NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
                ps.paragraphSpacingBefore = level == 1 ? 4 : 10;
                ps.paragraphSpacing = 6;
                NSMutableAttributedString *head = [[NSMutableAttributedString alloc] init];
                MDAppendInline(head, content, [LHTheme f:size w:UIFontWeightBold], text, codeColor, accent);
                [head addAttributes:@{NSParagraphStyleAttributeName: ps}
                              range:NSMakeRange(0, head.length)];
                [out appendAttributedString:head];
                [out appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n" attributes:@{
                    NSFontAttributeName: [LHTheme f:4 w:UIFontWeightRegular]
                }]];
                continue;
            }
        }

        // 引用
        if ([trim hasPrefix:@">"]) {
            NSString *content = [[trim substringFromIndex:1]
                stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
            ps.firstLineHeadIndent = 10;
            ps.headIndent = 10;
            ps.paragraphSpacing = 4;
            NSMutableAttributedString *q = [[NSMutableAttributedString alloc] init];
            MDAppendInline(q, [@"│ " stringByAppendingString:content], [LHTheme f:12 w:UIFontWeightRegular], dim, codeColor, accent);
            [q addAttribute:NSParagraphStyleAttributeName value:ps range:NSMakeRange(0, q.length)];
            [out appendAttributedString:q];
            [out appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n"]];
            continue;
        }

        // 列表
        BOOL bullet = ([trim hasPrefix:@"- "] || [trim hasPrefix:@"* "] || [trim hasPrefix:@"+ "]);
        NSRange ordered = [trim rangeOfString:@"^\\d+[.)]\\s" options:NSRegularExpressionSearch];
        if (bullet || ordered.location != NSNotFound) {
            NSString *content = bullet ? [trim substringFromIndex:2] : [trim substringFromIndex:ordered.length];
            NSString *marker = bullet ? @"•  " : [NSString stringWithFormat:@"%@ ", [trim substringToIndex:ordered.length - 1]];
            NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
            ps.firstLineHeadIndent = 8;
            ps.headIndent = 22;
            ps.paragraphSpacing = 3;
            ps.lineSpacing = 1.5;
            NSMutableAttributedString *item = [[NSMutableAttributedString alloc] init];
            MDAppendInline(item, content, bodyFont, dim, codeColor, accent);
            [item insertAttributedString:[[NSAttributedString alloc] initWithString:marker attributes:@{
                NSFontAttributeName: bodyFont,
                NSForegroundColorAttributeName: faint
            }] atIndex:0];
            [item addAttribute:NSParagraphStyleAttributeName value:ps range:NSMakeRange(0, item.length)];
            [out appendAttributedString:item];
            [out appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n"]];
            continue;
        }

        // 普通段落
        NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
        ps.lineSpacing = 2.5;
        ps.paragraphSpacing = 6;
        NSMutableAttributedString *para = [[NSMutableAttributedString alloc] init];
        MDAppendInline(para, trim, bodyFont, dim, codeColor, accent);
        [para addAttribute:NSParagraphStyleAttributeName value:ps range:NSMakeRange(0, para.length)];
        [out appendAttributedString:para];
        [out appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n"]];
    }

    if (inFence) appendCodeBlock();

    return out;
}

@end
