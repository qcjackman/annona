#!/bin/bash
# Annona 一键发版
#
# 用法：
#   ./scripts/release.sh 0.3.0                     # 发 0.3.0（自动生成 Release Notes）
#   ./scripts/release.sh 0.3.0 --notes-file n.md   # 用自定义 Notes
#   ./scripts/release.sh 0.3.0 --title "标题"
#   ./scripts/release.sh 0.3.0 --dry-run           # 只做检查，不改任何东西
#   ./scripts/release.sh 0.3.0 --skip-tests        # 跳过单元测试
#   ./scripts/release.sh 0.3.0 --disable-sandbox   # 受限环境（SwiftPM 沙箱起不来）
#
# 做的事（每步失败即停，不会带病继续）：
#   1. 检查分支 / 工作区 / gh 登录 / tag 与 Release 是否已存在
#   2. 跑单元测试
#   3. 打 tag（版本号从这里来，build-app.sh 会读 tag 注入 Info.plist）
#   4. 构建 .app + dmg + zip，并挂载验证 dmg 内容
#   5. 推送 main 与 tag
#   6. gh release create 并上传产物
#
# 续跑：若 tag 已推送但 Release 没建成（例如上次 gh 未授权），
# 只要 tag 仍指向当前 HEAD，直接重跑同样命令即可，会跳过建 tag 继续发。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

# MARK: - 参数

usage() {
    sed -n '2,25p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

VERSION=""
NOTES_FILE=""
TITLE=""
DRY_RUN=0
SKIP_TESTS=0
SWIFT_FLAGS="${ANNONA_SWIFT_FLAGS:-}"

while [ $# -gt 0 ]; do
    case "$1" in
        --notes-file)   NOTES_FILE="${2:-}"; shift 2 ;;
        --title)        TITLE="${2:-}"; shift 2 ;;
        --dry-run)      DRY_RUN=1; shift ;;
        --skip-tests)   SKIP_TESTS=1; shift ;;
        --disable-sandbox) SWIFT_FLAGS="--disable-sandbox"; shift ;;
        -h|--help)      usage; exit 0 ;;
        -*)             echo "未知参数：$1"; echo; usage; exit 1 ;;
        *)              VERSION="$1"; shift ;;
    esac
done

if [ -z "$VERSION" ]; then
    echo "❌ 缺少版本号。例如：./scripts/release.sh 0.3.0"
    echo
    usage
    exit 1
fi

# 允许 0.3.0 或 v0.3.0
VERSION="${VERSION#v}"
TAG="v$VERSION"

if ! [[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]]; then
    echo "❌ 版本号格式不对：${VERSION}（应形如 0.3.0，或预发版 0.3.0-rc1）"
    exit 1
fi

step() { echo; echo "==> $*"; }
die()  { echo "❌ $*"; exit 1; }

# MARK: - 1. 前置检查

step "前置检查"

BRANCH="$(git branch --show-current)"
[ "$BRANCH" = "main" ] || die "当前分支是 ${BRANCH}，发版只允许在 main 上（先切回 main）"
echo "  分支：main ✓"

if [ -n "$(git status --porcelain)" ]; then
    echo "  未提交的改动："
    git status --short | sed 's/^/    /'
    die "工作区不干净。发版包的版本号与内容必须可追溯到某个 commit，先提交或 stash"
fi
echo "  工作区：干净 ✓"

# gh：优先 PATH，其次 ~/bin（Intel Mac 上 brew 装不了，装在 ~/bin）
GH="$(command -v gh || true)"
if [ -z "$GH" ] && [ -x "$HOME/bin/gh" ]; then GH="$HOME/bin/gh"; fi
[ -n "$GH" ] || die "找不到 gh。装一个：见 README「发版流程」；或把 ~/bin 加进 PATH"
"$GH" auth status >/dev/null 2>&1 || die "gh 未登录。先跑：gh auth login"
echo "  gh：$GH ✓（$( "$GH" auth status 2>&1 | grep -o 'account [A-Za-z0-9_-]*' | head -1)）"

# tag / Release 状态
TAG_LOCAL=0
RELEASE_EXISTS=0
RESUME=0
git rev-parse -q --verify "refs/tags/$TAG" >/dev/null 2>&1 && TAG_LOCAL=1
if "$GH" release view "$TAG" >/dev/null 2>&1; then RELEASE_EXISTS=1; fi

if [ "$RELEASE_EXISTS" -eq 1 ]; then
    die "Release $TAG 已存在（https://github.com/$(git remote get-url origin | sed -E 's#.*[:/]([^/]+/[^/.]+)(\.git)?$#\1#')/releases/tag/${TAG}）。要重发请先手动删掉它"
fi

if [ "$TAG_LOCAL" -eq 1 ]; then
    TAG_COMMIT="$(git rev-parse "$TAG^{commit}")"
    HEAD_COMMIT="$(git rev-parse HEAD)"
    if [ "$TAG_COMMIT" != "$HEAD_COMMIT" ]; then
        die "tag $TAG 已存在，但不指向当前 HEAD（${HEAD_COMMIT}）。
   这是危险状态：重发会让 tag 与代码不一致。请先决定：
   - 若上一版作废：git tag -d $TAG && git push origin :$TAG
   - 若只是想续发这一版：切到 $TAG 指向的 commit 再跑"
    fi
    RESUME=1
    echo "  tag ${TAG}：已存在且指向 HEAD → 续跑模式（跳过建 tag）"
else
    echo "  tag ${TAG}：尚不存在 ✓"
fi

if [ "$DRY_RUN" -eq 1 ]; then
    step "dry-run：检查全部通过，未做任何改动"
    echo "  将执行：测试 → 打 tag $TAG → 构建 dmg/zip → push → gh release create"
    exit 0
fi

# MARK: - 2. 单元测试

if [ "$SKIP_TESTS" -eq 1 ]; then
    step "跳过单元测试（--skip-tests）"
else
    step "单元测试"
    # 受限环境（应用内终端 / CI 容器）里 SwiftPM 沙箱起不来，探测一次
    if ! swift test $SWIFT_FLAGS 2>&1 | tail -6; then
        die "单元测试失败。修好再发版"
    fi
fi

# MARK: - 3. 打 tag

if [ "$RESUME" -eq 0 ]; then
    step "打 tag $TAG"
    git tag "$TAG"
    echo "  已创建 tag $TAG → $(git rev-parse --short HEAD)"
else
    step "复用已有 tag $TAG"
fi

# 构建失败时要能回滚到"没打 tag"的状态
TAG_CREATED_BY_ME=1
[ "$RESUME" -eq 1 ] && TAG_CREATED_BY_ME=0
cleanup_tag() {
    if [ "$TAG_CREATED_BY_ME" -eq 1 ]; then
        git tag -d "$TAG" >/dev/null 2>&1 || true
        echo "  已回滚本地 tag $TAG"
    fi
}
trap 'cleanup_tag' ERR

# MARK: - 4. 构建与打包

step "构建 .app + dmg + zip"
if [ -z "$SWIFT_FLAGS" ] && ! swift package describe >/dev/null 2>&1; then
    SWIFT_FLAGS="--disable-sandbox"
    echo "  ⚠️ 检测到 SwiftPM 沙箱不可用，自动加 --disable-sandbox"
fi
ANNONA_MAKE_DMG=1 ANNONA_SWIFT_FLAGS="$SWIFT_FLAGS" ./scripts/build-app.sh release | tail -12

DMG="$ROOT/outputs/Annona-${VERSION}.dmg"
ZIP="$ROOT/outputs/Annona-${VERSION}.zip"
[ -f "$DMG" ] || die "没有产出 $DMG"
[ -f "$ZIP" ] || die "没有产出 $ZIP"

# 挂载验证：固定 mountpoint，避开「卷名含空格时按空格切分指到旧卷」的坑
step "验证 dmg 内容"
MOUNT="$(mktemp -d)"
hdiutil attach "$DMG" -mountpoint "$MOUNT" -nobrowse -quiet
DMG_VER="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$MOUNT/Annona.app/Contents/Info.plist")"
[ -L "$MOUNT/Applications" ] || { hdiutil detach "$MOUNT" -quiet; die "dmg 里缺 Applications 软链"; }
hdiutil detach "$MOUNT" -quiet
rmdir "$MOUNT" 2>/dev/null || true
[ "$DMG_VER" = "$VERSION" ] || die "dmg 内版本是 ${DMG_VER}，与预期 $VERSION 不一致"
SHA="$(shasum -a 256 "$DMG" | cut -d' ' -f1)"
echo "  版本：$DMG_VER ✓  Applications 软链 ✓"
echo "  sha256：$SHA"

# MARK: - 5. Release Notes

step "准备 Release Notes"
if [ -z "$NOTES_FILE" ]; then
    NOTES_FILE="$(mktemp)"
    PREV="$(git describe --tags --abbrev=0 "$TAG^" 2>/dev/null || true)"
    {
        echo "## 变更"
        echo
        if [ -n "$PREV" ]; then
            echo "对比 \`$PREV..$TAG\`"
            echo
            git log --pretty=format:"- %s" "$PREV..$TAG"
        else
            git log --pretty=format:"- %s" -20
        fi
        echo
        echo
        echo "## 安装"
        echo
        echo "1. 下载 \`Annona-${VERSION}.dmg\`，拖进 Applications"
        echo "2. 首次打开若提示「无法验证开发者」（本项目未做 Apple 公证）："
        echo "   **系统设置 → 隐私与安全性 → 仍要打开**"
        echo
        echo "需要 macOS 15 及以上。"
        echo
        echo "## 校验"
        echo
        echo '```'
        echo "SHA-256 (Annona-${VERSION}.dmg) = $SHA"
        echo '```'
    } > "$NOTES_FILE"
    echo "  已按 $PREV..$TAG 的提交自动生成"
else
    echo "  使用指定文件：$NOTES_FILE"
fi

# MARK: - 6. 推送与发布

step "推送 main 与 tag"
git push origin main
if [ "$RESUME" -eq 0 ]; then git push origin "$TAG"; fi
echo "  已推送 ✓"

step "创建 GitHub Release"
TITLE="${TITLE:-Annona $TAG}"
"$GH" release create "$TAG" "$DMG" "$ZIP" --title "$TITLE" --notes-file "$NOTES_FILE" | tail -1

trap - ERR

# MARK: - 完成

REPO_SLUG="$(git remote get-url origin | sed -E 's#.*[:/]([^/]+/[^/.]+)(\.git)?$#\1#')"
echo
echo "✅ 发布完成"
echo "   版本：$VERSION"
echo "   页面：https://github.com/$REPO_SLUG/releases/tag/$TAG"
echo "   产物：Annona-${VERSION}.dmg / .zip"
echo "   校验：$SHA"
echo
echo "提醒：App 的「检查更新」读 releases/latest，现在应该能拿到 $TAG 了。"
