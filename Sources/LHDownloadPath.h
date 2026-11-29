//
//  LHDownloadPath.h
//  文件下载助手 — 下载目录选择
//
//  两种位置：
//    1. 应用沙盒 Documents（默认「下载」子目录，可改多层子目录）；
//    2. 系统「文件」App 里的任意文件夹（iCloud Drive / 我的 iPhone / 外接存储），
//       通过 UIDocumentPicker 授权，书签保存在本机，重启后仍然可写。
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface LHDownloadFolderViewController : UIViewController
@end

NS_ASSUME_NONNULL_END
