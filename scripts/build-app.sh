#!/bin/bash
# 把 SwiftPM 产出的可执行文件打包成可双击运行的 Annona.app
# 用法：./scripts/build-app.sh [debug|release]
set -euo pipefail

CONFIG="${1:-release}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

echo "==> 编译（$CONFIG）"
swift build -c "$CONFIG"

BIN="$(swift build -c "$CONFIG" --show-bin-path)/Annona"
APP="$ROOT/build/Annona.app"

echo "==> 组装 App Bundle"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Annona"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"

echo "==> ad-hoc 签名"
codesign --force --sign - --timestamp=none "$APP" >/dev/null 2>&1 || \
  echo "    签名失败（不影响本机运行）"

echo
echo "完成：$APP"
echo
echo "运行：open \"$APP\""
echo "提示：首次运行若被 Gatekeeper 拦，去 系统设置 → 隐私与安全性 → 仍要打开"
