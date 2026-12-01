//
//  LHMarkdownHTML.m
//  Markdown / README 内嵌 HTML → GitHub 风格网页（纯 Foundation，便于单测）
//

#import "LHMarkdownHTML.h"

#pragma mark - 小工具
#pragma mark - 小工具

static BOOL MDIsBlank(NSString *line) {
    for (NSUInteger i = 0; i < line.length; i++) {
        unichar c = [line characterAtIndex:i];
        if (c != ' ' && c != '\t' && c != '\r') return NO;
    }
    return YES;
}

static NSString *MDTrim(NSString *s) {
    return [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static NSString *MDTrimLeft(NSString *s) {
    NSUInteger i = 0;
    while (i < s.length) {
        unichar c = [s characterAtIndex:i];
        if (c != ' ' && c != '\t') break;
        i++;
    }
    return [s substringFromIndex:i];
}

/// tab 记 4 个空格
static NSInteger MDIndent(NSString *s) {
    NSInteger n = 0;
    for (NSUInteger i = 0; i < s.length; i++) {
        unichar c = [s characterAtIndex:i];
        if (c == ' ') n += 1;
        else if (c == '\t') n += 4;
        else break;
    }
    return n;
}

static NSString *MDStripIndent(NSString *s, NSInteger count) {
    NSInteger removed = 0;
    NSUInteger i = 0;
    while (i < s.length && removed < count) {
        unichar c = [s characterAtIndex:i];
        if (c == ' ') { removed += 1; i++; }
        else if (c == '\t') { removed += 4; i++; }
        else break;
    }
    return [s substringFromIndex:i];
}

static BOOL MDIsAlphaNum(unichar c) {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9');
}

static NSString *MDEscape(NSString *s) {
    if (s.length == 0) return @"";
    NSMutableString *m = [s mutableCopy];
    [m replaceOccurrencesOfString:@"&" withString:@"&amp;" options:0 range:NSMakeRange(0, m.length)];
    [m replaceOccurrencesOfString:@"<" withString:@"&lt;" options:0 range:NSMakeRange(0, m.length)];
    [m replaceOccurrencesOfString:@">" withString:@"&gt;" options:0 range:NSMakeRange(0, m.length)];
    [m replaceOccurrencesOfString:@"\"" withString:@"&quot;" options:0 range:NSMakeRange(0, m.length)];
    return m;
}

static NSString *MDRepeat(unichar c, NSUInteger n) {
    NSMutableString *s = [NSMutableString stringWithCapacity:n];
    for (NSUInteger i = 0; i < n; i++) [s appendFormat:@"%C", c];
    return s;
}

#pragma mark - 块级识别

/// ``` 或 ~~~ 开头的围栏；返回围栏字符串与语言
static BOOL MDFenceStart(NSString *trim, NSString **fence, NSString **info) {
    if (trim.length < 3) return NO;
    unichar c = [trim characterAtIndex:0];
    if (c != '`' && c != '~') return NO;
    NSUInteger k = 0;
    while (k < trim.length && [trim characterAtIndex:k] == c) k++;
    if (k < 3) return NO;
    if (fence) *fence = MDRepeat(c, k);
    if (info) *info = MDTrim([trim substringFromIndex:k]);
    return YES;
}

static NSInteger MDHeadingLevel(NSString *trim, NSString **content) {
    NSInteger k = 0;
    while (k < (NSInteger)trim.length && k < 7 && [trim characterAtIndex:k] == '#') k++;
    if (k == 0 || k > 6) return 0;
    if (k < (NSInteger)trim.length && [trim characterAtIndex:k] != ' ') return 0;
    NSString *c = k < (NSInteger)trim.length ? MDTrim([trim substringFromIndex:k]) : @"";
    while (c.length > 1 && [c hasSuffix:@"#"]) c = MDTrim([c substringToIndex:c.length - 1]);
    if (content) *content = c;
    return k;
}

/// 整行只有同一种符号（- * _），至少 3 个
static BOOL MDIsHROutline(NSString *trim) {
    if (trim.length < 3) return NO;
    unichar c = [trim characterAtIndex:0];
    if (c != '-' && c != '*' && c != '_') return NO;
    NSInteger count = 0;
    for (NSUInteger i = 0; i < trim.length; i++) {
        unichar x = [trim characterAtIndex:i];
        if (x == c) count++;
        else if (x == ' ' || x == '\t') continue;
        else return NO;
    }
    return count >= 3;
}

/// setext 下划线：=== 或 ---
static NSInteger MDSetextLevel(NSString *trim) {
    if (trim.length == 0) return 0;
    unichar c = [trim characterAtIndex:0];
    if (c != '=' && c != '-') return 0;
    for (NSUInteger i = 0; i < trim.length; i++) {
        unichar x = [trim characterAtIndex:i];
        if (x != c && x != ' ' && x != '\t') return 0;
    }
    return c == '=' ? 1 : 2;
}

/// 列表项：返回缩进、是否有序、marker、内容、marker 总宽度
static BOOL MDListMarker(NSString *line,
                         NSInteger *indentOut,
                         BOOL *orderedOut,
                         NSString **markerOut,
                         NSString **contentOut,
                         NSInteger *markerWidthOut) {
    NSInteger indent = MDIndent(line);
    NSString *rest = MDStripIndent(line, indent);
    if (rest.length < 2) return NO;
    unichar c = [rest characterAtIndex:0];
    if (c == '-' || c == '*' || c == '+') {
        if (rest.length < 2 || [rest characterAtIndex:1] != ' ') return NO;
        if (indentOut) *indentOut = indent;
        if (orderedOut) *orderedOut = NO;
        if (markerOut) *markerOut = [NSString stringWithFormat:@"%C", c];
        if (contentOut) *contentOut = [rest substringFromIndex:2];
        if (markerWidthOut) *markerWidthOut = 2;
        return YES;
    }
    NSInteger digits = 0;
    while (digits < (NSInteger)rest.length && digits < 9 &&
           [rest characterAtIndex:digits] >= '0' && [rest characterAtIndex:digits] <= '9') digits++;
    if (digits == 0 || digits >= (NSInteger)rest.length) return NO;
    unichar dot = [rest characterAtIndex:digits];
    if (dot != '.' && dot != ')') return NO;
    if (digits + 1 >= (NSInteger)rest.length || [rest characterAtIndex:digits + 1] != ' ') return NO;
    if (indentOut) *indentOut = indent;
    if (orderedOut) *orderedOut = YES;
    if (markerOut) *markerOut = [rest substringWithRange:NSMakeRange(0, digits + 1)];
    if (contentOut) *contentOut = [rest substringFromIndex:digits + 2];
    if (markerWidthOut) *markerWidthOut = digits + 2;
    return YES;
}

/// CommonMark 的 HTML block type 6 标签表：只有这些标签开头的行才整块当 HTML
static NSSet<NSString *> *MDBlockTags(void) {
    static NSSet<NSString *> *set = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        set = [NSSet setWithArray:@[
            @"address", @"article", @"aside", @"base", @"basefont", @"blockquote", @"body",
            @"caption", @"center", @"col", @"colgroup", @"dd", @"details", @"dialog", @"dir",
            @"div", @"dl", @"dt", @"fieldset", @"figcaption", @"figure", @"footer", @"form",
            @"frame", @"frameset", @"h1", @"h2", @"h3", @"h4", @"h5", @"h6", @"head",
            @"header", @"hr", @"html", @"iframe", @"legend", @"li", @"link", @"main", @"menu",
            @"menuitem", @"nav", @"noframes", @"ol", @"optgroup", @"option", @"p", @"param",
            @"search", @"section", @"summary", @"table", @"tbody", @"td", @"tfoot", @"th",
            @"thead", @"title", @"tr", @"track", @"ul", @"pre", @"script", @"style", @"textarea"
        ]];
    });
    return set;
}

static BOOL MDHTMLBlockStart(NSString *trim) {
    if (trim.length < 2 || [trim characterAtIndex:0] != '<') return NO;
    NSString *low = trim.lowercaseString;
    if ([low hasPrefix:@"<http://"] || [low hasPrefix:@"<https://"] || [low hasPrefix:@"<mailto:"]) return NO;
    unichar c = [trim characterAtIndex:1];
    if (!(c == '/' || c == '!' || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z'))) return NO;

    // 块级标签：整块原样输出，直到空行
    NSUInteger nameStart = (c == '/') ? 2 : 1;
    NSString *tag = nil;
    if (nameStart < trim.length) {
        NSUInteger span = MIN((NSUInteger)24, trim.length - nameStart);
        NSRange bad = [trim rangeOfCharacterFromSet:[[NSCharacterSet alphanumericCharacterSet] invertedSet]
                                            options:0
                                              range:NSMakeRange(nameStart, span)];
        NSUInteger nameEnd = (bad.location == NSNotFound) ? nameStart + span : bad.location;
        if (nameEnd > nameStart) {
            tag = [[trim substringWithRange:NSMakeRange(nameStart, nameEnd - nameStart)] lowercaseString];
        }
    }
    if (tag.length && [MDBlockTags() containsObject:tag]) return YES;

    // 行内标签：只有整行就是一个完整标签（后面没有别的文字）才算 HTML block
    if ([trim hasSuffix:@">"] &&
        [[trim componentsSeparatedByString:@"<"] count] == 2 &&
        [[trim componentsSeparatedByString:@">"] count] == 2) {
        return YES;
    }
    return NO;
}

static BOOL MDTableSeparator(NSString *line) {
    NSString *t = MDTrim(line);
    if (t.length < 2) return NO;
    if ([t hasPrefix:@"|"]) t = [t substringFromIndex:1];
    if ([t hasSuffix:@"|"]) t = [t substringToIndex:t.length - 1];
    NSArray<NSString *> *parts = [t componentsSeparatedByString:@"|"];
    if (parts.count == 0) return NO;
    for (NSString *p in parts) {
        NSString *cell = MDTrim(p);
        if (cell.length < 1) return NO;
        if ([cell hasPrefix:@":"]) cell = [cell substringFromIndex:1];
        if ([cell hasSuffix:@":"]) cell = [cell substringToIndex:cell.length - 1];
        if (cell.length < 1) return NO;
        for (NSUInteger i = 0; i < cell.length; i++) {
            if ([cell characterAtIndex:i] != '-') return NO;
        }
    }
    return YES;
}

static NSArray<NSString *> *MDTableCells(NSString *line) {
    NSString *t = MDTrim(line);
    if ([t hasPrefix:@"|"]) t = [t substringFromIndex:1];
    if ([t hasSuffix:@"|"]) t = [t substringToIndex:t.length - 1];
    NSMutableArray *cells = [NSMutableArray array];
    NSMutableString *cur = [NSMutableString string];
    for (NSUInteger i = 0; i < t.length; i++) {
        unichar c = [t characterAtIndex:i];
        if (c == '\\' && i + 1 < t.length && [t characterAtIndex:i + 1] == '|') {
            [cur appendString:@"|"];
            i++;
            continue;
        }
        if (c == '|') {
            [cells addObject:cur];
            cur = [NSMutableString string];
            continue;
        }
        [cur appendFormat:@"%C", c];
    }
    [cells addObject:cur];
    return cells;
}

#pragma mark - 行内解析

static NSString *MDInline(NSString *text, NSDictionary<NSString *, NSString *> *refs);

/// 从 '[' 找配对的 ']'，允许嵌套
static BOOL MDFindBracket(NSString *text, NSUInteger open, NSString **label, NSInteger *closeIdx) {
    NSInteger depth = 0;
    for (NSUInteger i = open; i < text.length; i++) {
        unichar c = [text characterAtIndex:i];
        if (c == '\\') { i++; continue; }
        if (c == '[') depth++;
        else if (c == ']') {
            depth--;
            if (depth == 0) {
                if (label) *label = [text substringWithRange:NSMakeRange(open + 1, i - open - 1)];
                if (closeIdx) *closeIdx = (NSInteger)i;
                return YES;
            }
        }
    }
    return NO;
}

/// 解析 (url "title")，start 指向 '(' 之后
static NSString *MDParseDestination(NSString *text, NSUInteger start, NSInteger *endIdx) {
    NSInteger depth = 1;
    NSUInteger i = start;
    while (i < text.length) {
        unichar c = [text characterAtIndex:i];
        if (c == '(') depth++;
        else if (c == ')') { depth--; if (depth == 0) break; }
        i++;
    }
    if (i >= text.length) return nil;
    NSString *raw = [text substringWithRange:NSMakeRange(start, i - start)];
    if (endIdx) *endIdx = (NSInteger)i;
    raw = MDTrim(raw);
    if ([raw hasPrefix:@"<"]) {
        NSRange gt = [raw rangeOfString:@">"];
        if (gt.location != NSNotFound) return [raw substringWithRange:NSMakeRange(1, gt.location - 1)];
    }
    NSRange space = [raw rangeOfCharacterFromSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (space.location != NSNotFound) raw = [raw substringToIndex:space.location];
    return raw;
}

static BOOL MDIsSafeHref(NSString *url) {
    NSString *low = url.lowercaseString;
    return ![low hasPrefix:@"javascript:"] && ![low hasPrefix:@"vbscript:"];
}

static NSString *MDAutoLink(NSString *url, NSString *label) {
    if (!MDIsSafeHref(url)) return MDEscape(label.length ? label : url);
    return [NSString stringWithFormat:@"<a href=\"%@\">%@</a>",
            MDEscape(url), MDEscape(label.length ? label : url)];
}

static NSString *MDInline(NSString *text, NSDictionary<NSString *, NSString *> *refs) {
    if (text.length == 0) return @"";
    NSMutableString *out = [NSMutableString string];
    NSMutableString *plain = [NSMutableString string];
    NSUInteger i = 0, n = text.length;

    void (^flush)(void) = ^{
        if (plain.length == 0) return;
        [out appendString:MDEscape(plain)];
        [plain setString:@""];
    };

    while (i < n) {
        unichar c = [text characterAtIndex:i];

        // 反斜杠转义
        if (c == '\\' && i + 1 < n) {
            unichar nx = [text characterAtIndex:i + 1];
            if (nx >= 33 && nx <= 126) {
                [plain appendFormat:@"%C", nx];
                i += 2;
                continue;
            }
        }

        // 行内代码
        if (c == '`') {
            NSUInteger k = 0;
            while (i + k < n && [text characterAtIndex:i + k] == '`') k++;
            NSString *fence = MDRepeat('`', k);
            NSRange search = NSMakeRange(i + k, n - i - k);
            NSRange close = [text rangeOfString:fence options:0 range:search];
            if (close.location != NSNotFound) {
                flush();
                NSString *code = [text substringWithRange:NSMakeRange(i + k, close.location - i - k)];
                if (code.length > 1 && [code hasPrefix:@" "] && [code hasSuffix:@" "]) {
                    code = [code substringWithRange:NSMakeRange(1, code.length - 2)];
                }
                [out appendFormat:@"<code>%@</code>", MDEscape(code)];
                i = close.location + k;
                continue;
            }
        }

        // 图片
        if (c == '!' && i + 1 < n && [text characterAtIndex:i + 1] == '[') {
            NSString *alt = nil;
            NSInteger closeBracket = -1;
            if (MDFindBracket(text, i + 1, &alt, &closeBracket)) {
                NSInteger endParen = -1;
                if ((NSUInteger)(closeBracket + 1) < n && [text characterAtIndex:closeBracket + 1] == '(') {
                    NSString *dest = MDParseDestination(text, closeBracket + 2, &endParen);
                    if (dest) {
                        flush();
                        [out appendFormat:@"<img src=\"%@\" alt=\"%@\">",
                         MDEscape(dest), MDEscape(alt)];
                        i = endParen + 1;
                        continue;
                    }
                }
            }
        }

        // 链接
        if (c == '[') {
            NSString *label = nil;
            NSInteger closeBracket = -1;
            if (MDFindBracket(text, i, &label, &closeBracket)) {
                // [label](url)
                if ((NSUInteger)(closeBracket + 1) < n && [text characterAtIndex:closeBracket + 1] == '(') {
                    NSInteger endParen = -1;
                    NSString *dest = MDParseDestination(text, closeBracket + 2, &endParen);
                    if (dest) {
                        flush();
                        NSString *inner = MDInline(label, refs);
                        if (MDIsSafeHref(dest)) {
                            [out appendFormat:@"<a href=\"%@\">%@</a>", MDEscape(dest), inner];
                        } else {
                            [out appendString:inner];
                        }
                        i = endParen + 1;
                        continue;
                    }
                }
                // [label][id]
                if ((NSUInteger)(closeBracket + 1) < n && [text characterAtIndex:closeBracket + 1] == '[') {
                    NSInteger idClose = -1;
                    NSString *ident = nil;
                    if (MDFindBracket(text, closeBracket + 1, &ident, &idClose)) {
                        NSString *key = MDTrim(ident).length ? MDTrim(ident) : label;
                        NSString *dest = refs[key.lowercaseString];
                        if (dest) {
                            flush();
                            [out appendString:MDAutoLink(dest, label)];
                            i = idClose + 1;
                            continue;
                        }
                    }
                }
                // [label] 引用式
                NSString *dest = refs[MDTrim(label).lowercaseString];
                if (dest) {
                    flush();
                    [out appendString:MDAutoLink(dest, label)];
                    i = closeBracket + 1;
                    continue;
                }
            }
        }

        // 自动链接 / 行内 HTML
        if (c == '<') {
            NSUInteger limit = MIN(n, i + 400);
            NSRange gtRange = [text rangeOfString:@">" options:0 range:NSMakeRange(i, limit - i)];
            if (gtRange.location != NSNotFound) {
                NSString *inner = [text substringWithRange:NSMakeRange(i + 1, gtRange.location - i - 1)];
                NSString *low = inner.lowercaseString;
                if ([low hasPrefix:@"http://"] || [low hasPrefix:@"https://"] || [low hasPrefix:@"mailto:"]) {
                    flush();
                    [out appendString:MDAutoLink(inner, inner)];
                    i = gtRange.location + 1;
                    continue;
                }
                if (inner.length && [inner rangeOfString:@"<"].location == NSNotFound) {
                    unichar c1 = [inner characterAtIndex:0];
                    if (c1 == '/' || c1 == '!' || (c1 >= 'a' && c1 <= 'z') || (c1 >= 'A' && c1 <= 'Z')) {
                        flush();
                        [out appendString:[text substringWithRange:NSMakeRange(i, gtRange.location - i + 1)]];
                        i = gtRange.location + 1;
                        continue;
                    }
                }
            }
        }

        // 粗体 / 斜体 / 删除线
        if (c == '*' || c == '_' || c == '~') {
            NSUInteger k = 0;
            while (i + k < n && [text characterAtIndex:i + k] == c) k++;
            BOOL leftOK = (i == 0) || !MDIsAlphaNum([text characterAtIndex:i - 1]);
            NSUInteger markerLen = 0;
            NSString *tagOpen = nil, *tagClose = nil;

            if (c == '~' && k >= 2) {
                markerLen = 2; tagOpen = @"<del>"; tagClose = @"</del>";
            } else if (c == '*') {
                if (k >= 3) { markerLen = 3; tagOpen = @"<strong><em>"; tagClose = @"</em></strong>"; }
                else if (k == 2) { markerLen = 2; tagOpen = @"<strong>"; tagClose = @"</strong>"; }
                else { markerLen = 1; tagOpen = @"<em>"; tagClose = @"</em>"; }
            } else if (c == '_' && leftOK) {
                if (k >= 2) { markerLen = 2; tagOpen = @"<strong>"; tagClose = @"</strong>"; }
                else { markerLen = 1; tagOpen = @"<em>"; tagClose = @"</em>"; }
            }

            if (markerLen > 0) {
                NSString *marker = MDRepeat(c, markerLen);
                NSRange search = NSMakeRange(i + markerLen, n - i - markerLen);
                NSRange close = [text rangeOfString:marker options:0 range:search];
                if (close.location != NSNotFound && close.location > i + markerLen) {
                    BOOL rightOK = YES;
                    NSUInteger after = close.location + markerLen;
                    if (c == '_') {
                        rightOK = (after >= n) || !MDIsAlphaNum([text characterAtIndex:after]);
                    }
                    if (rightOK) {
                        flush();
                        NSString *inner = [text substringWithRange:NSMakeRange(i + markerLen,
                                                                              close.location - i - markerLen)];
                        [out appendFormat:@"%@%@%@", tagOpen, MDInline(inner, refs), tagClose];
                        i = close.location + markerLen;
                        continue;
                    }
                }
            }
        }

        // 裸链接
        if ((c == 'h' || c == 'H') && (i == 0 || !MDIsAlphaNum([text characterAtIndex:i - 1]))) {
            NSString *rest = [text substringFromIndex:i];
            NSString *low = rest.lowercaseString;
            BOOL isHTTP = [low hasPrefix:@"http://"] || [low hasPrefix:@"https://"];
            if (isHTTP) {
                NSUInteger j = i;
                while (j < n) {
                    unichar x = [text characterAtIndex:j];
                    if (x == ' ' || x == '\t' || x == '<' || x == '>' || x == '"' || x == '`' || x == '\n') break;
                    j++;
                }
                // 去掉尾部标点
                while (j > i) {
                    unichar x = [text characterAtIndex:j - 1];
                    if (x == '.' || x == ',' || x == ';' || x == ':' || x == '!' || x == '?' || x == ')') j--;
                    else break;
                }
                if (j > i + 7) {
                    flush();
                    NSString *url = [text substringWithRange:NSMakeRange(i, j - i)];
                    [out appendString:MDAutoLink(url, url)];
                    i = j;
                    continue;
                }
            }
        }

        [plain appendFormat:@"%C", c];
        i++;
    }
    flush();
    return out;
}

#pragma mark - 块级解析

static NSString *MDRenderBlocks(NSArray<NSString *> *lines, NSDictionary<NSString *, NSString *> *refs);

static BOOL MDStartsBlock(NSString *line) {
    NSString *trim = MDTrimLeft(line);
    if (trim.length == 0) return YES;
    if (MDIndent(line) >= 4) return YES;
    NSString *fence = nil, *info = nil;
    if (MDFenceStart(trim, &fence, &info)) return YES;
    NSString *head = nil;
    if (MDHeadingLevel(trim, &head) > 0) return YES;
    if (MDIsHROutline(trim)) return YES;
    if ([trim hasPrefix:@">"]) return YES;
    if (MDHTMLBlockStart(trim)) return YES;
    NSInteger ind = 0, mw = 0; BOOL ord = NO; NSString *mk = nil, *ct = nil;
    if (MDListMarker(line, &ind, &ord, &mk, &ct, &mw)) return YES;
    return NO;
}

static NSString *MDStripParagraph(NSString *html) {
    NSString *t = MDTrim(html);
    if ([t hasPrefix:@"<p>"] && [t hasSuffix:@"</p>"]) {
        NSString *inner = [t substringWithRange:NSMakeRange(3, t.length - 7)];
        if ([inner rangeOfString:@"<p>"].location == NSNotFound) return inner;
    }
    return t;
}

static NSString *MDAnchorSlug(NSString *text, NSInteger index) {
    NSMutableString *s = [NSMutableString string];
    NSString *low = text.lowercaseString;
    for (NSUInteger i = 0; i < low.length; i++) {
        unichar c = [low characterAtIndex:i];
        if ((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-' || c == '_') {
            [s appendFormat:@"%C", c];
        } else if (c == ' ') {
            [s appendString:@"-"];
        }
    }
    return [NSString stringWithFormat:@"user-content-%@-%ld", s, (long)index];
}

static NSString *MDRenderBlocks(NSArray<NSString *> *lines, NSDictionary<NSString *, NSString *> *refs) {
    NSMutableString *html = [NSMutableString string];
    NSInteger i = 0, n = (NSInteger)lines.count;
    NSInteger headingIndex = 0;

    while (i < n) {
        NSString *line = lines[i];
        if (MDIsBlank(line)) { i++; continue; }

        NSString *trim = MDTrimLeft(line);
        NSInteger indent = MDIndent(line);

        // 围栏代码
        NSString *fence = nil, *info = nil;
        if (MDFenceStart(trim, &fence, &info)) {
            NSMutableArray<NSString *> *code = [NSMutableArray array];
            i++;
            while (i < n) {
                NSString *t = MDTrimLeft(lines[i]);
                if ([t hasPrefix:fence]) {
                    NSString *after = MDTrim([t substringFromIndex:fence.length]);
                    if (after.length == 0) { i++; break; }
                }
                [code addObject:lines[i]];
                i++;
            }
            NSString *lang = info.length ? [[info componentsSeparatedByCharactersInSet:
                                            [NSCharacterSet whitespaceCharacterSet]] firstObject] : @"";
            NSString *cls = lang.length ? [NSString stringWithFormat:@" class=\"language-%@\"", MDEscape(lang)] : @"";
            [html appendFormat:@"<pre><code%@>%@</code></pre>\n", cls,
             MDEscape([code componentsJoinedByString:@"\n"])];
            continue;
        }

        // HTML 块：原样输出到空行
        if (MDHTMLBlockStart(trim)) {
            NSMutableArray<NSString *> *block = [NSMutableArray array];
            while (i < n && !MDIsBlank(lines[i])) {
                [block addObject:lines[i]];
                i++;
            }
            [html appendString:[block componentsJoinedByString:@"\n"]];
            [html appendString:@"\n"];
            continue;
        }

        // 标题
        NSString *heading = nil;
        NSInteger level = MDHeadingLevel(trim, &heading);
        if (level > 0) {
            headingIndex++;
            [html appendFormat:@"<h%ld id=\"%@\">%@</h%ld>\n", (long)level,
             MDAnchorSlug(heading, headingIndex), MDInline(heading, refs), (long)level];
            i++;
            continue;
        }

        // 分割线
        if (MDIsHROutline(trim)) {
            [html appendString:@"<hr>\n"];
            i++;
            continue;
        }

        // 引用 / GitHub alert
        if ([trim hasPrefix:@">"]) {
            NSMutableArray<NSString *> *inner = [NSMutableArray array];
            while (i < n) {
                NSString *t = MDTrimLeft(lines[i]);
                if ([t hasPrefix:@">"]) {
                    NSString *s = [t substringFromIndex:1];
                    if ([s hasPrefix:@" "]) s = [s substringFromIndex:1];
                    [inner addObject:s];
                    i++;
                } else if (MDIsBlank(lines[i])) {
                    if (i + 1 < n && [MDTrimLeft(lines[i + 1]) hasPrefix:@">"]) {
                        [inner addObject:@""];
                        i++;
                    } else {
                        break;
                    }
                } else {
                    break;
                }
            }

            // [!NOTE] / [!TIP] / [!IMPORTANT] / [!WARNING] / [!CAUTION]
            NSString *alertKind = nil;
            if (inner.count) {
                NSString *first = MDTrim(inner[0]);
                NSRegularExpression *alertRe = [NSRegularExpression
                    regularExpressionWithPattern:@"^\\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\\]$"
                                         options:NSRegularExpressionCaseInsensitive error:nil];
                NSTextCheckingResult *am = [alertRe firstMatchInString:first options:0
                                                                 range:NSMakeRange(0, first.length)];
                if (am) {
                    alertKind = [[first substringWithRange:[am rangeAtIndex:1]] lowercaseString];
                    [inner removeObjectAtIndex:0];
                    while (inner.count && MDIsBlank(inner[0])) [inner removeObjectAtIndex:0];
                }
            }

            NSString *innerHTML = MDRenderBlocks(inner, refs);
            if (alertKind) {
                NSDictionary<NSString *, NSString *> *labels = @{
                    @"note": @"Note", @"tip": @"Tip", @"important": @"Important",
                    @"warning": @"Warning", @"caution": @"Caution"
                };
                NSDictionary<NSString *, NSString *> *icons = @{
                    @"note": @"i", @"tip": @"*", @"important": @"!",
                    @"warning": @"!", @"caution": @"×"
                };
                [html appendFormat:
                 @"<div class=\"markdown-alert markdown-alert-%@\">"
                  "<p class=\"markdown-alert-title\"><span class=\"alert-icon\">%@</span>%@</p>"
                  "%@</div>\n",
                 alertKind, icons[alertKind] ?: @"!", labels[alertKind] ?: @"Note", innerHTML];
            } else {
                [html appendFormat:@"<blockquote>\n%@</blockquote>\n", innerHTML];
            }
            continue;
        }

        // 表格
        if ([trim containsString:@"|"] && i + 1 < n && MDTableSeparator(lines[i + 1])) {
            NSArray<NSString *> *header = MDTableCells(lines[i]);
            NSArray<NSString *> *seps = MDTableCells(lines[i + 1]);
            NSMutableArray<NSString *> *aligns = [NSMutableArray array];
            for (NSUInteger k = 0; k < header.count; k++) {
                NSString *s = k < seps.count ? MDTrim(seps[k]) : @"---";
                BOOL left = [s hasPrefix:@":"];
                BOOL right = [s hasSuffix:@":"];
                if (left && right) [aligns addObject:@"center"];
                else if (right) [aligns addObject:@"right"];
                else if (left) [aligns addObject:@"left"];
                else [aligns addObject:@""];
            }
            i += 2;
            [html appendString:@"<table>\n<thead>\n<tr>\n"];
            for (NSUInteger k = 0; k < header.count; k++) {
                NSString *al = k < aligns.count ? aligns[k] : @"";
                [html appendFormat:@"<th%@>%@</th>\n",
                 al.length ? [NSString stringWithFormat:@" align=\"%@\"", al] : @"",
                 MDInline(MDTrim(header[k]), refs)];
            }
            [html appendString:@"</tr>\n</thead>\n<tbody>\n"];
            while (i < n && !MDIsBlank(lines[i]) && [lines[i] containsString:@"|"]) {
                NSArray<NSString *> *cells = MDTableCells(lines[i]);
                [html appendString:@"<tr>\n"];
                for (NSUInteger k = 0; k < header.count; k++) {
                    NSString *cell = k < cells.count ? cells[k] : @"";
                    NSString *al = k < aligns.count ? aligns[k] : @"";
                    [html appendFormat:@"<td%@>%@</td>\n",
                     al.length ? [NSString stringWithFormat:@" align=\"%@\"", al] : @"",
                     MDInline(MDTrim(cell), refs)];
                }
                [html appendString:@"</tr>\n"];
                i++;
            }
            [html appendString:@"</tbody>\n</table>\n"];
            continue;
        }

        // 列表
        NSInteger listIndent = 0, markerWidth = 0;
        BOOL listOrdered = NO;
        NSString *listMarker = nil, *listContent = nil;
        if (MDListMarker(line, &listIndent, &listOrdered, &listMarker, &listContent, &markerWidth)) {
            NSInteger baseIndent = listIndent;
            BOOL ordered = listOrdered;
            NSMutableString *list = [NSMutableString string];
            [list appendFormat:@"<%@>\n", ordered ? @"ol" : @"ul"];

            while (i < n) {
                NSString *cur = lines[i];
                if (MDIsBlank(cur)) {
                    NSInteger j = i + 1;
                    while (j < n && MDIsBlank(lines[j])) j++;
                    if (j < n) {
                        NSInteger i2 = 0, mw2 = 0; BOOL o2 = NO; NSString *m2 = nil, *c2 = nil;
                        if (MDListMarker(lines[j], &i2, &o2, &m2, &c2, &mw2) && i2 == baseIndent) {
                            i = j;
                            continue;
                        }
                        if (MDIndent(lines[j]) > baseIndent) {
                            i = j;
                            continue;
                        }
                    }
                    break;
                }

                NSInteger i2 = 0, mw2 = 0; BOOL o2 = NO; NSString *m2 = nil, *c2 = nil;
                BOOL isItem = MDListMarker(cur, &i2, &o2, &m2, &c2, &mw2);
                if (isItem && i2 == baseIndent) {
                    BOOL task = NO, checked = NO;
                    NSString *first = c2;
                    if ([first hasPrefix:@"[ ] "] || [first hasPrefix:@"[x] "] || [first hasPrefix:@"[X] "]) {
                        task = YES;
                        checked = ([first characterAtIndex:1] != ' ');
                        c2 = [first substringFromIndex:4];
                    }
                    NSMutableArray<NSString *> *itemLines = [NSMutableArray arrayWithObject:c2];
                    NSInteger strip = baseIndent + mw2;
                    BOOL tight = YES;
                    i++;
                    while (i < n) {
                        NSString *l = lines[i];
                        if (MDIsBlank(l)) {
                            NSInteger j = i + 1;
                            while (j < n && MDIsBlank(lines[j])) j++;
                            if (j < n && MDIndent(lines[j]) > baseIndent) {
                                [itemLines addObject:@""];
                                tight = NO;
                                i = j;
                                continue;
                            }
                            break;
                        }
                        NSInteger i3 = 0, mw3 = 0; BOOL o3 = NO; NSString *m3 = nil, *c3 = nil;
                        if (MDListMarker(l, &i3, &o3, &m3, &c3, &mw3) && i3 == baseIndent) break;
                        if (MDIndent(l) > baseIndent) {
                            [itemLines addObject:MDStripIndent(l, strip)];
                            i++;
                            continue;
                        }
                        [itemLines addObject:MDTrim(l)];
                        i++;
                    }
                    NSString *inner = MDRenderBlocks(itemLines, refs);
                    if (tight) inner = MDStripParagraph(inner);
                    if (task) {
                        NSString *box = [NSString stringWithFormat:@"<input type=\"checkbox\" disabled%@> ",
                                         checked ? @" checked" : @""];
                        if ([inner hasPrefix:@"<p>"]) {
                            inner = [NSString stringWithFormat:@"<p>%@%@", box,
                                     [inner substringFromIndex:3]];
                        } else {
                            inner = [box stringByAppendingString:inner];
                        }
                    }
                    [list appendFormat:@"<li%@>%@</li>\n",
                     task ? @" class=\"task-list-item\"" : @"", inner];
                    continue;
                }
                if (i2 > baseIndent) { i++; continue; }
                break;
            }
            [list appendFormat:@"</%@>\n", ordered ? @"ol" : @"ul"];
            [html appendString:list];
            continue;
        }

        // 缩进代码块
        if (indent >= 4) {
            NSMutableArray<NSString *> *code = [NSMutableArray array];
            while (i < n && (MDIsBlank(lines[i]) || MDIndent(lines[i]) >= 4)) {
                if (MDIsBlank(lines[i])) {
                    NSInteger j = i + 1;
                    if (j < n && MDIndent(lines[j]) >= 4) {
                        [code addObject:@""];
                        i++;
                        continue;
                    }
                    break;
                }
                [code addObject:MDStripIndent(lines[i], 4)];
                i++;
            }
            [html appendFormat:@"<pre><code>%@</code></pre>\n",
             MDEscape([code componentsJoinedByString:@"\n"])];
            continue;
        }

        // setext 标题
        if (i + 1 < n) {
            NSInteger st = MDSetextLevel(MDTrim(lines[i + 1]));
            if (st > 0) {
                headingIndex++;
                [html appendFormat:@"<h%ld id=\"%@\">%@</h%ld>\n", (long)st,
                 MDAnchorSlug(trim, headingIndex), MDInline(trim, refs), (long)st];
                i += 2;
                continue;
            }
        }

        // 段落
        NSMutableArray<NSString *> *para = [NSMutableArray arrayWithObject:trim];
        NSMutableArray<NSNumber *> *breaks = [NSMutableArray arrayWithObject:@([line hasSuffix:@"  "])];
        i++;
        while (i < n && !MDIsBlank(lines[i]) && !MDStartsBlock(lines[i])) {
            if (i + 1 < n && MDSetextLevel(MDTrim(lines[i + 1])) > 0) break;
            if ([lines[i] containsString:@"|"] && i + 1 < n && MDTableSeparator(lines[i + 1])) break;
            [para addObject:MDTrim(lines[i])];
            [breaks addObject:@([lines[i] hasSuffix:@"  "])];
            i++;
        }
        NSMutableString *joined = [NSMutableString string];
        for (NSUInteger k = 0; k < para.count; k++) {
            if (k > 0) [joined appendString:(breaks[k - 1].boolValue ? @"<br>" : @" ")];
            [joined appendString:para[k]];
        }
        [html appendFormat:@"<p>%@</p>\n", MDInline(joined, refs)];
    }

    return html;
}

#pragma mark - 后处理：相对路径、清理

/// 把 https://host/a/../b 这类路径里的 . / .. 吃掉。
/// NSURL 大多数时候会自己处理，但 base 末尾没斜杠或路径带百分号编码时不稳，这里兜一层。
static NSString *MDNormalizeDotSegments(NSString *url) {
    NSRange scheme = [url rangeOfString:@"://"];
    if (scheme.location == NSNotFound) return url;
    NSUInteger start = NSMaxRange(scheme);
    NSRange slash = [url rangeOfString:@"/" options:0 range:NSMakeRange(start, url.length - start)];
    if (slash.location == NSNotFound) return url;

    NSString *prefix = [url substringToIndex:start];
    NSString *host = [url substringWithRange:NSMakeRange(start, slash.location - start)];
    NSString *path = [url substringFromIndex:slash.location];

    NSMutableArray<NSString *> *stack = [NSMutableArray array];
    for (NSString *c in [path componentsSeparatedByString:@"/"]) {
        if (c.length == 0 || [c isEqualToString:@"."]) continue;
        if ([c isEqualToString:@".."]) {
            if (stack.count) [stack removeLastObject];
            continue;
        }
        [stack addObject:c];
    }
    return [NSString stringWithFormat:@"%@%@/%@", prefix, host, [stack componentsJoinedByString:@"/"]];
}

static NSString *MDResolveURL(NSString *value, NSString *base) {
    NSString *t = MDTrim(value);
    if (t.length == 0) return value;
    NSString *low = t.lowercaseString;
    if ([low hasPrefix:@"http://"]) return [@"https://" stringByAppendingString:[t substringFromIndex:7]];
    if ([low hasPrefix:@"https://"] || [low hasPrefix:@"data:"] || [low hasPrefix:@"mailto:"] ||
        [low hasPrefix:@"tel:"] || [low hasPrefix:@"#"] || [low hasPrefix:@"about:"]) {
        return t;
    }
    if ([low hasPrefix:@"javascript:"] || [low hasPrefix:@"vbscript:"]) return @"#";
    if ([low hasPrefix:@"//"]) return [@"https:" stringByAppendingString:t];

    // GitHub 常见的站内绝对路径：/owner/repo/raw|blob|tree/ref/path
    if ([t hasPrefix:@"/"]) {
        NSArray<NSString *> *parts = [t componentsSeparatedByString:@"/"];
        if (parts.count >= 6) {
            NSString *owner = parts[1], *repo = parts[2], *kind = parts[3].lowercaseString, *branch = parts[4];
            if (owner.length && repo.length && branch.length &&
                ([kind isEqualToString:@"raw"] || [kind isEqualToString:@"blob"] || [kind isEqualToString:@"tree"])) {
                NSString *tail = [[parts subarrayWithRange:NSMakeRange(5, parts.count - 5)]
                                  componentsJoinedByString:@"/"];
                if ([kind isEqualToString:@"raw"]) {
                    return [NSString stringWithFormat:@"https://raw.githubusercontent.com/%@/%@/%@/%@",
                            owner, repo, branch, tail];
                }
                return [NSString stringWithFormat:@"https://github.com/%@/%@/%@/%@/%@",
                        owner, repo, kind, branch, tail];
            }
        }
    }

    NSString *path = t;
    while ([path hasPrefix:@"./"]) path = [path substringFromIndex:2];
    if ([path hasPrefix:@"/"]) path = [path substringFromIndex:1];

    NSURL *baseURL = [NSURL URLWithString:base];
    NSURL *u = [NSURL URLWithString:path relativeToURL:baseURL];
    if (!u) {
        NSString *encoded = [path stringByAddingPercentEncodingWithAllowedCharacters:
                             [NSCharacterSet URLPathAllowedCharacterSet]];
        u = [NSURL URLWithString:encoded relativeToURL:baseURL];
    }
    NSString *resolved = u.absoluteString ?: value;
    return MDNormalizeDotSegments(resolved);
}

static NSString *MDReplaceURLAttributes(NSString *html, NSString *rawBase, NSString *blobBase) {
    NSMutableString *out = [html mutableCopy];
    NSRegularExpression *re = [NSRegularExpression
        regularExpressionWithPattern:@"(src|href|poster|data-src)\\s*=\\s*\"([^\"]*)\""
                             options:NSRegularExpressionCaseInsensitive
                               error:nil];
    NSArray<NSTextCheckingResult *> *matches = [re matchesInString:html options:0 range:NSMakeRange(0, html.length)];
    for (NSTextCheckingResult *m in [matches reverseObjectEnumerator]) {
        NSString *name = [[html substringWithRange:[m rangeAtIndex:1]] lowercaseString];
        NSString *value = [html substringWithRange:[m rangeAtIndex:2]];
        NSString *fixed = MDResolveURL(value, [name isEqualToString:@"href"] ? blobBase : rawBase);
        if (![fixed isEqualToString:value]) {
            [out replaceCharactersInRange:[m rangeAtIndex:2] withString:fixed];
        }
    }
    return out;
}

static NSString *MDFixSrcset(NSString *html, NSString *rawBase) {
    NSMutableString *out = [html mutableCopy];
    NSRegularExpression *re = [NSRegularExpression
        regularExpressionWithPattern:@"srcset\\s*=\\s*\"([^\"]*)\""
                             options:NSRegularExpressionCaseInsensitive
                               error:nil];
    NSArray<NSTextCheckingResult *> *matches = [re matchesInString:html options:0 range:NSMakeRange(0, html.length)];
    for (NSTextCheckingResult *m in [matches reverseObjectEnumerator]) {
        NSString *value = [html substringWithRange:[m rangeAtIndex:1]];
        NSMutableArray<NSString *> *parts = [NSMutableArray array];
        for (NSString *piece in [value componentsSeparatedByString:@","]) {
            NSString *p = MDTrim(piece);
            if (p.length == 0) continue;
            NSArray<NSString *> *bits = [p componentsSeparatedByCharactersInSet:
                                         [NSCharacterSet whitespaceCharacterSet]];
            NSMutableArray<NSString *> *clean = [NSMutableArray array];
            for (NSString *b in bits) if (b.length) [clean addObject:b];
            if (clean.count == 0) continue;
            NSString *u = MDResolveURL(clean[0], rawBase);
            [clean replaceObjectAtIndex:0 withObject:u];
            [parts addObject:[clean componentsJoinedByString:@" "]];
        }
        [out replaceCharactersInRange:[m rangeAtIndex:1] withString:[parts componentsJoinedByString:@", "]];
    }
    return out;
}

static NSString *MDSanitize(NSString *html) {
    NSMutableString *s = [html mutableCopy];
    NSArray<NSString *> *patterns = @[
        @"(?is)<script\\b[^>]*>.*?</script>",
        @"(?is)<style\\b[^>]*>.*?</style>",
        @"(?is)<iframe\\b[^>]*>.*?</iframe>",
        @"(?is)<object\\b[^>]*>.*?</object>",
        @"(?is)<embed\\b[^>]*>",
        @"\\son[a-z]+\\s*=\\s*\"[^\"]*\"",
        @"\\son[a-z]+\\s*=\\s*'[^']*'",
        @"\\sstyle\\s*=\\s*\"[^\"]*\"",
        @"\\sstyle\\s*=\\s*'[^']*'",
    ];
    for (NSString *p in patterns) {
        NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:p options:0 error:nil];
        if (!re) continue;
        NSString *next = [re stringByReplacingMatchesInString:s options:0
                                                        range:NSMakeRange(0, s.length)
                                                 withTemplate:@""];
        s = [next mutableCopy];
    }
    return s;
}

#pragma mark - 样式

static NSString *const kMDCSS =
@"*{box-sizing:border-box}"
@":root{color-scheme:light dark}"
@"html{-webkit-text-size-adjust:100%;}"
@"body{margin:0;padding:14px 14px 16px;background:transparent;"
"font-family:-apple-system,BlinkMacSystemFont,'SF Pro Text','PingFang SC','Helvetica Neue',sans-serif;"
"font-size:15px;line-height:1.55;color:#1f2328;word-wrap:break-word;-webkit-font-smoothing:antialiased}"
@"body.dark{color:#e6edf3}"
@"a{color:#0969da;text-decoration:none}"
@"body.dark a{color:#4493f8}"
@"p{margin:0 0 14px}"
@"h1,h2,h3,h4,h5,h6{margin:22px 0 14px;font-weight:600;line-height:1.3}"
@"h1{font-size:1.75em;padding-bottom:.3em;border-bottom:1px solid #d1d9e0}"
@"h2{font-size:1.4em;padding-bottom:.3em;border-bottom:1px solid #d1d9e0}"
@"h3{font-size:1.18em}"
@"h4{font-size:1em}"
@"h5{font-size:.9em}"
@"h6{font-size:.85em;color:#59636e}"
@"body.dark h1,body.dark h2{border-bottom-color:#3d444d}"
@"body.dark h6{color:#9198a1}"
@"p:first-child,h1:first-child,h2:first-child,h3:first-child{margin-top:0}"
@"ul,ol{margin:0 0 14px;padding-left:1.9em}"
@"li+li{margin-top:.25em}"
@"li>p{margin-bottom:8px}"
@"blockquote{margin:0 0 14px;padding:0 1em;color:#59636e;border-left:.25em solid #d1d9e0}"
@"body.dark blockquote{color:#9198a1;border-left-color:#3d444d}"
@"blockquote>:first-child{margin-top:0}blockquote>:last-child{margin-bottom:0}"
@".markdown-alert{margin:0 0 14px;padding:4px 14px 2px;border-left:.25em solid #0969da}"
@".markdown-alert-title{display:flex;align-items:center;margin:4px 0 8px;font-weight:600;font-size:14px;color:#0969da}"
@".alert-icon{display:inline-flex;align-items:center;justify-content:center;width:15px;height:15px;"
"margin-right:6px;border:1.5px solid currentColor;border-radius:50%;font-size:10px;"
"font-weight:700;line-height:1;flex:none}"
@".markdown-alert>:last-child{margin-bottom:12px}"
@".markdown-alert-tip{border-left-color:#1a7f37}"
@".markdown-alert-tip .markdown-alert-title{color:#1a7f37}"
@".markdown-alert-important{border-left-color:#8250df}"
@".markdown-alert-important .markdown-alert-title{color:#8250df}"
@".markdown-alert-warning{border-left-color:#9a6700}"
@".markdown-alert-warning .markdown-alert-title{color:#9a6700}"
@".markdown-alert-caution{border-left-color:#cf222e}"
@".markdown-alert-caution .markdown-alert-title{color:#cf222e}"
@"body.dark .markdown-alert{border-left-color:#4493f8}"
@"body.dark .markdown-alert .markdown-alert-title{color:#4493f8}"
@"body.dark .markdown-alert-tip{border-left-color:#3fb950}"
@"body.dark .markdown-alert-tip .markdown-alert-title{color:#3fb950}"
@"body.dark .markdown-alert-important{border-left-color:#ab7df8}"
@"body.dark .markdown-alert-important .markdown-alert-title{color:#ab7df8}"
@"body.dark .markdown-alert-warning{border-left-color:#d29922}"
@"body.dark .markdown-alert-warning .markdown-alert-title{color:#d29922}"
@"body.dark .markdown-alert-caution{border-left-color:#f85149}"
@"body.dark .markdown-alert-caution .markdown-alert-title{color:#f85149}"
@"code{font-family:ui-monospace,'SF Mono',SFMono-Regular,Menlo,Consolas,monospace;font-size:85%;"
"padding:.2em .4em;border-radius:6px;background:rgba(175,184,193,.22)}"
@"body.dark code{background:rgba(101,108,118,.28)}"
@"pre{margin:0 0 14px;padding:13px;overflow:auto;border-radius:8px;background:#f6f8fa;line-height:1.45}"
@"pre code{padding:0;background:transparent;font-size:12px;white-space:pre}"
@"body.dark pre{background:#151b23}"
@"hr{height:.25em;padding:0;margin:22px 0;background:#d1d9e0;border:0}"
@"body.dark hr{background:#3d444d}"
@"table{border-collapse:collapse;border-spacing:0;margin:0 0 14px;display:block;width:max-content;"
"max-width:100%;overflow:auto}"
@"table th,table td{padding:6px 12px;border:1px solid #d1d9e0}"
@"table th{font-weight:600;background:#f6f8fa}"
@"table tr:nth-child(2n){background:#f6f8fa}"
@"body.dark table th,body.dark table td{border-color:#3d444d}"
@"body.dark table th,body.dark table tr:nth-child(2n){background:#151b23}"
@"img{max-width:100%;border-style:none;vertical-align:middle}"
@"p img{margin:0 2px}"
@"[align='center'],center{text-align:center}"
@"details{margin:0 0 14px;padding:6px 0}"
@"summary{cursor:pointer;font-weight:600;outline:none}"
@"summary h1,summary h2,summary h3{display:inline;border:0;margin:0;font-size:1em}"
@"kbd{display:inline-block;padding:2px 5px;font-size:11px;line-height:1.4;color:#1f2328;"
"background:#f6f8fa;border:1px solid #d1d9e0;border-bottom-width:2px;border-radius:5px;"
"font-family:ui-monospace,Menlo,monospace}"
@"body.dark kbd{color:#e6edf3;background:#151b23;border-color:#3d444d}"
@".task-list-item{list-style:none}"
@".task-list-item input{margin:0 .35em .2em -1.35em;vertical-align:middle}"
@"input[type=checkbox]{vertical-align:middle}"
@"sub,sup{font-size:75%;line-height:0;position:relative;vertical-align:baseline}"
@"sup{top:-.5em}sub{bottom:-.25em}"
@"del{color:#59636e}"
@"body.dark del{color:#9198a1}"
@"img.lh-broken{display:none}";

static NSString *const kMDHeightJS =
@"(function(){"
 "var last=-1;"
 "function measure(){"
 " var b=document.body;if(!b)return;"
 " var h=Math.max(b.scrollHeight,document.documentElement.scrollHeight,b.offsetHeight);"
 " h=Math.ceil(h);"
 " if(Math.abs(h-last)>1){last=h;try{window.webkit.messageHandlers.lhHeight.postMessage(h)}catch(e){}}"
 "}"
 "function bind(){"
 " var imgs=document.querySelectorAll('img');"
 " for(var i=0;i<imgs.length;i++){imgs[i].addEventListener('error',function(){this.className='lh-broken'});}"
 " measure();"
 "}"
 "document.addEventListener('DOMContentLoaded',bind);"
 "window.addEventListener('load',measure);"
 "if(window.ResizeObserver){try{new ResizeObserver(measure).observe(document.body)}catch(e){}}"
 "var ts=[60,180,400,800,1500,2600,4000];"
 "for(var k=0;k<ts.length;k++){setTimeout(measure,ts[k])}"
 "window.lhMeasure=measure;"
 "})();";

static NSString *MDDocument(NSString *body, BOOL dark) {
    return [NSString stringWithFormat:
            @"<!doctype html><html><head><meta charset=\"utf-8\">"
             "<meta name=\"viewport\" content=\"width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no\">"
             "<meta name=\"color-scheme\" content=\"light dark\">"
             "<style>%@</style></head>"
             "<body class=\"markdown-body%@\">%@"
             "<script>%@</script></body></html>",
            kMDCSS, dark ? @" dark" : @"", body, kMDHeightJS];
}



#pragma mark - 入口

@implementation LHMarkdownHTML

+ (NSString *)documentFromMarkdown:(NSString *)markdown
                          fullName:(NSString *)fullName
                               ref:(NSString *)ref
                            isDark:(BOOL)isDark
{
    return [self documentFromMarkdown:markdown fullName:fullName ref:ref basePath:nil isDark:isDark];
}

+ (NSString *)documentFromMarkdown:(NSString *)markdown
                          fullName:(NSString *)fullName
                               ref:(NSString *)ref
                          basePath:(NSString *)basePath
                            isDark:(BOOL)isDark
{
    if (markdown.length == 0) {
        return MDDocument(@"<p style=\"color:#8b949e\">这个项目没有 README</p>", isDark);
    }

    NSString *normalized = [markdown stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"];
    normalized = [normalized stringByReplacingOccurrencesOfString:@"\r" withString:@"\n"];
    normalized = [normalized stringByReplacingOccurrencesOfString:@"\t" withString:@"    "];
    NSArray<NSString *> *rawLines = [normalized componentsSeparatedByString:@"\n"];

    // 收集引用式链接定义 [id]: url "title"
    NSMutableDictionary<NSString *, NSString *> *refs = [NSMutableDictionary dictionary];
    NSMutableArray<NSString *> *lines = [NSMutableArray arrayWithCapacity:rawLines.count];
    NSRegularExpression *defRe = [NSRegularExpression
        regularExpressionWithPattern:@"^ {0,3}\\[([^\\]]+)\\]:\\s*(\\S+)(?:\\s+[\"'(].*)?$"
                             options:0 error:nil];
    for (NSString *line in rawLines) {
        NSTextCheckingResult *m = [defRe firstMatchInString:line options:0 range:NSMakeRange(0, line.length)];
        if (m) {
            NSString *key = [[line substringWithRange:[m rangeAtIndex:1]] lowercaseString];
            NSString *url = [line substringWithRange:[m rangeAtIndex:2]];
            if (key.length && url.length) refs[key] = url;
            [lines addObject:@""];
            continue;
        }
        [lines addObject:line];
    }

    NSString *body = MDRenderBlocks(lines, refs);

    if (fullName.length) {
        NSString *branch = ref.length ? ref : @"HEAD";
        NSString *dir = basePath ?: @"";
        while ([dir hasPrefix:@"/"]) dir = [dir substringFromIndex:1];
        if (dir.length && ![dir hasSuffix:@"/"]) dir = [dir stringByAppendingString:@"/"];
        if (dir.length) {
            dir = [dir stringByAddingPercentEncodingWithAllowedCharacters:
                   [NSCharacterSet URLPathAllowedCharacterSet]] ?: @"";
        }
        NSString *rawBase = [NSString stringWithFormat:@"https://raw.githubusercontent.com/%@/%@/%@",
                             fullName, branch, dir];
        NSString *blobBase = [NSString stringWithFormat:@"https://github.com/%@/blob/%@/%@",
                              fullName, branch, dir];
        body = MDReplaceURLAttributes(body, rawBase, blobBase);
        body = MDFixSrcset(body, rawBase);
    }

    body = MDSanitize(body);
    return MDDocument(body, isDark);
}

@end
