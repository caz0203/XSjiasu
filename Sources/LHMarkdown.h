//
//  LHMarkdown.h
//  轻量 Markdown 渲染：标题、粗斜体、行内代码、代码块、列表、引用、链接、分割线
//
//  只做 README 里最常见的语法，不追求完整规范；渲染失败就退回纯文本。
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface LHMarkdown : NSObject

/// 把 Markdown 渲染成富文本（用于 UITextView，isScrollEnabled = NO 时高度自适应）
+ (NSAttributedString *)render:(NSString *)markdown;

@end

NS_ASSUME_NONNULL_END
