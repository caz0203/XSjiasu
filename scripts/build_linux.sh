#!/usr/bin/env bash
# 在 Linux 上交叉编译 iOS 16+ arm64 IPA（无需 macOS / Xcode）
# 依赖：clang(>=15) + lld + zip + ldid
#   SDK 获取（Theos 维护的 iPhoneOS16.5.sdk）：
#     git clone --depth=1 --filter=blob:none --sparse https://github.com/theos/sdks.git
#     cd sdks && git sparse-checkout set iPhoneOS16.5.sdk
set -euo pipefail
cd "$(dirname "$0")/.."

SDK="${SDK:-$HOME/sdks/iPhoneOS16.5.sdk}"
CLANG="${CLANG:-clang}"
LDID="${LDID:-ldid}"
APP_NAME="ShiLian"
VERSION="3.6.0"
IPA_NAME="FileDownloadAssistant-$VERSION-ios16.ipa"
BUILD_DIR="build"

[ -d "$SDK/System/Library/Frameworks/UIKit.framework" ] || { echo "找不到 iOS SDK: $SDK（用环境变量 SDK 指定）"; exit 1; }

# 对外分发的包默认不带本机令牌；要打自用包时 INCLUDE_LOCAL_SECRETS=1 再跑一次
SECRET_FLAGS="-DLH_RELEASE_BUILD"
if [ "${INCLUDE_LOCAL_SECRETS:-0}" = "1" ]; then
  SECRET_FLAGS=""
  echo "!! 本次构建会把 LHSecrets.local.h 里的令牌编进二进制，请勿外发"
fi

rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR/obj"

echo "==> 编译 (arm64, ios16.0)"
for f in Sources/*.m; do
  echo "    $(basename "$f")"
  "$CLANG" -c -target arm64-apple-ios16.0 -isysroot "$SDK" \
    -fobjc-arc -O2 -Wno-deprecated-declarations $SECRET_FLAGS -I Sources \
    "$f" -o "$BUILD_DIR/obj/$(basename "$f" .m).o"
done

echo "==> 链接"
"$CLANG" -target arm64-apple-ios16.0 -isysroot "$SDK" -fuse-ld=lld \
  -Wl,-platform_version,ios,16.0,16.0 \
  -o "$BUILD_DIR/$APP_NAME" "$BUILD_DIR"/obj/*.o \
  -framework UIKit -framework Foundation -framework AVKit -framework AVFoundation \
  -framework WebKit -framework QuickLook -framework QuartzCore -framework CoreMedia \
  -framework CoreImage \
  -framework Security -lz \
  -framework CoreGraphics -framework CoreFoundation

echo "==> 组装 Payload"
APP="$BUILD_DIR/Payload/$APP_NAME.app"
mkdir -p "$APP"
cp "$BUILD_DIR/$APP_NAME" "$APP/"
cp Resources/Info.plist "$APP/"
cp Resources/rules.json "$APP/"
cp Resources/icons/*.png "$APP/"
printf 'APPL????' > "$APP/PkgInfo"
chmod 755 "$APP/$APP_NAME"

if command -v "$LDID" >/dev/null 2>&1; then
  echo "==> ldid 伪签名"
  "$LDID" -S "$APP/$APP_NAME"
else
  echo "==> 未找到 ldid，输出无签名包（TrollStore 可直接安装）"
fi

echo "==> 打包 IPA"
(cd "$BUILD_DIR" && rm -f "../$IPA_NAME" && zip -qry "../$IPA_NAME" Payload)
ls -lh "$IPA_NAME"
echo "完成。"
