//
//  LHSecrets.h
//  本机私有配置的读取入口。
//
//  真实 Token 放在同目录的 LHSecrets.local.h（已被 .gitignore 忽略），
//  公开仓库中该文件不存在，默认值就是空字符串——
//  此时「网盘与账号 → GitHub」需要用户自己填 Token，功能不受影响。
//

#ifndef LHSecrets_h
#define LHSecrets_h

#if !defined(LH_RELEASE_BUILD) && __has_include("LHSecrets.local.h")
#import "LHSecrets.local.h"
#endif

// 没有本机覆盖文件时的默认值
#ifndef LH_GITHUB_TOKEN_DEFAULT
#define LH_GITHUB_TOKEN_DEFAULT @""
#endif

#endif /* LHSecrets_h */
