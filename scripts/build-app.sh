#!/bin/bash
# 把 SwiftPM 产出的可执行文件打包成可双击运行的 Annona.app
#
# 用法：
#   ./scripts/build-app.sh [debug|release]
#
# 版本号自动来自 git tag，无需手改 Info.plist：
#   CFBundleShortVersionString  ← 最近一个 tag（去掉前缀 v），如 v0.1.0 → 0.1.0
#   CFBundleVersion             ← 提交数，单调递增（Apple 对构建号的要求）
#
# 也可临时覆盖：
#   ANNONA_VERSION=0.2.0-rc1 ANNONA_BUILD=120 ./scripts/build-app.sh release
#
# 注意：源文件 Resources/Info.plist 里的版本只是占位，**构建时才注入**，
# 这样就不会出现「忘了改版本号就发版」。
set -euo pipefail

CONFIG="${1:-release}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

# MARK: - 版本号

if [ -n "${ANNONA_VERSION:-}" ]; then
    VERSION="$ANNONA_VERSION"
    VERSION_SOURCE="环境变量"
else
    RAW_TAG="$(git describe --tags --abbrev=0 2>/dev/null || true)"
    if [ -n "$RAW_TAG" ]; then
        VERSION="${RAW_TAG#v}"
        VERSION="${VERSION#V}"
        VERSION_SOURCE="git tag $RAW_TAG"
    else
        VERSION="0.0.0"
        VERSION_SOURCE="无 tag（默认 0.0.0）"
    fi
fi

if [ -n "${ANNONA_BUILD:-}" ]; then
    BUILD="$ANNONA_BUILD"
else
    # 提交数是单调递增的整数，正好符合 Apple 对 CFBundleVersion 的要求；
    # 同一版本多次构建也能靠它区分。
    BUILD="$(git rev-list --count HEAD 2>/dev/null || echo 1)"
fi

# 工作区脏时提醒（不影响版本号，但发布前应该提交干净）
DIRTY=""
if [ -n "$(git status --porcelain 2>/dev/null)" ]; then
    DIRTY=" ⚠️ 工作区有未提交改动"
fi

# 某些受限环境（如应用内终端、CI 容器）里 SwiftPM 自己的沙箱起不来，
# 此时可传 ANNONA_SWIFT_FLAGS=--disable-sandbox 绕过；正常开发不需要。
SWIFT_FLAGS="${ANNONA_SWIFT_FLAGS:-}"

echo "==> 编译（${CONFIG}）"
# shellcheck disable=SC2086
swift build -c "$CONFIG" $SWIFT_FLAGS

# shellcheck disable=SC2086
BIN="$(swift build -c "$CONFIG" $SWIFT_FLAGS --show-bin-path)/Annona"
APP="$ROOT/build/Annona.app"

echo "==> 组装 App Bundle"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Annona"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/Annona.icns" "$APP/Contents/Resources/Annona.icns"
cp "$ROOT/Sources/Annona/Resources/MenuBarLogo.png" "$APP/Contents/Resources/MenuBarLogo.png"

echo "==> 注入版本号：${VERSION} (${BUILD})  ← ${VERSION_SOURCE}${DIRTY}"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD" "$APP/Contents/Info.plist"

echo "==> ad-hoc 签名"
codesign --force --sign - --timestamp=none "$APP" >/dev/null 2>&1 || \
  echo "    签名失败（不影响本机运行）"

# 回读确认，避免 PlistBuddy 静默失败
FINAL_VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")"
FINAL_BUILD="$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$APP/Contents/Info.plist")"

echo
echo "完成：$APP"
echo "版本：${FINAL_VERSION} (${FINAL_BUILD})"
if [ "$FINAL_VERSION" != "$VERSION" ] || [ "$FINAL_BUILD" != "$BUILD" ]; then
    echo "⚠️ 版本注入与预期不一致，请检查 Info.plist"
    exit 1
fi
# MARK: - 分发包（dmg + zip）
#
# 用法：ANNONA_MAKE_DMG=1 ./scripts/build-app.sh release
# dmg 里放 Annona.app + 指向 /Applications 的软链，用户拖一下就装好。
# 用 -srcfolder 直接压，不需要先 attach——README 记录过 attach 后按空格切分
# 取挂载点在卷名含空格时会指到旧卷的坑，这里从根上绕开。
if [ "${ANNONA_MAKE_DMG:-0}" = "1" ]; then
    echo
    echo "==> 打包分发包"
    mkdir -p "$ROOT/outputs"
    DMG="$ROOT/outputs/Annona-${FINAL_VERSION}.dmg"
    ZIP="$ROOT/outputs/Annona-${FINAL_VERSION}.zip"
    STAGE="$(mktemp -d)"
    cp -R "$APP" "$STAGE/"
    ln -s /Applications "$STAGE/Applications"

    rm -f "$DMG" "$ZIP"
    hdiutil create -volname "Annona" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
    # zip 作为备用（某些工具链只吃 zip）
    ( cd "$ROOT/build" && ditto -c -k --sequesterRsrc --keepParent "Annona.app" "$ZIP" )
    rm -rf "$STAGE"
    echo "完成：$DMG"
    echo "完成：$ZIP"
    echo "校验：$(shasum -a 256 "$DMG" | cut -d' ' -f1)"
fi

echo
echo "运行：open \"$APP\""
echo "提示：首次运行若被 Gatekeeper 拦，去 系统设置 → 隐私与安全性 → 仍要打开"
