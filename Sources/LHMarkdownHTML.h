//
//  LHMarkdownHTML.h
//  Markdown / README 内嵌 HTML → GitHub 风格网页
//
//  纯 Foundation：不依赖 UIKit，便于在命令行里拿真实 README 做输出比对。
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface LHMarkdownHTML : NSObject

/// 生成完整 HTML 文档（含 GitHub 排版样式与高度上报脚本）
/// fullName 形如 owner/repo，ref 是分支名；为空时相对路径保持原样。
/// basePath 是当前文件所在目录（如 docs/readme/），用来把子目录里的 README 相对链接补对
+ (NSString *)documentFromMarkdown:(NSString *)markdown
                          fullName:(nullable NSString *)fullName
                               ref:(nullable NSString *)ref
                            isDark:(BOOL)isDark;

+ (NSString *)documentFromMarkdown:(NSString *)markdown
                          fullName:(nullable NSString *)fullName
                               ref:(nullable NSString *)ref
                          basePath:(nullable NSString *)basePath
                            isDark:(BOOL)isDark;

@end

NS_ASSUME_NONNULL_END
