#!/bin/bash
#
# 从一张方形源图生成 App 的全部图标尺寸。
# 源图默认取仓库根目录的 icon-source.jpg（也接受第一个参数指定路径）。
#
# 用法:
#   ./scripts/make_appicons.sh [源图路径]
#
# 依赖 macOS 自带 sips（本地 Mac 与 GitHub Actions 的 macOS runner 都有）。
# 生成结果会覆盖 Gnoix/AppIcons、AppIcon.appiconset 与 AppLogo 中的图标文件。

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ICONSET="$ROOT/Gnoix/Assets.xcassets/AppIcon.appiconset"
APPDIR="$ROOT/Gnoix/AppIcons"
LOGODIR="$ROOT/Gnoix/Assets.xcassets/AppLogo.imageset"

SRC="${1:-$ROOT/icon-source.jpg}"
if [ ! -f "$SRC" ]; then
    echo "❌ 找不到源图: $SRC"
    exit 1
fi

if ! command -v sips >/dev/null 2>&1; then
    echo "❌ 需要 macOS 自带的 sips 命令"
    exit 1
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# 统一先转成无损 PNG 母版
sips -s format png "$SRC" --out "$TMP/base.png" >/dev/null

resize() { # 输出路径 边长
    sips -z "$2" "$2" "$TMP/base.png" --out "$1" >/dev/null
}

# 主 AppIcon（iPhone + iPad 全尺寸）
resize "$ICONSET/icon-20@1x.png"        20
resize "$ICONSET/icon-20@2x.png"        40
resize "$ICONSET/icon-20@2x~ipad.png"   40
resize "$ICONSET/icon-20@3x.png"        60
resize "$ICONSET/icon-29@1x.png"        29
resize "$ICONSET/icon-29@2x.png"        58
resize "$ICONSET/icon-29@2x~ipad.png"   58
resize "$ICONSET/icon-29@3x.png"        87
resize "$ICONSET/icon-40@1x.png"        40
resize "$ICONSET/icon-40@2x.png"        80
resize "$ICONSET/icon-40@2x~ipad.png"   80
resize "$ICONSET/icon-40@3x.png"        120
resize "$ICONSET/icon-60@2x.png"        120
resize "$ICONSET/icon-60@3x.png"        180
resize "$ICONSET/icon-76@1x.png"        76
resize "$ICONSET/icon-76@2x.png"        152
resize "$ICONSET/icon-83.5@2x.png"      167
resize "$ICONSET/icon-1024.png"         1024

# 宿主运行期使用的图标副本（通知、插件页、切换器等）
mkdir -p "$APPDIR"
for name in icon-20@1x icon-20@2x icon-20@3x icon-29@1x icon-29@2x icon-29@3x \
            icon-40@1x icon-40@2x icon-40@3x icon-60@2x icon-60@3x \
            icon-76@1x icon-76@2x icon-83.5@2x icon-1024; do
    cp "$ICONSET/$name.png" "$APPDIR/$name.png"
done

# 品牌大图（设置页品牌卡片回退、关于页）
mkdir -p "$LOGODIR"
cp "$ICONSET/icon-1024.png" "$LOGODIR/AppLogo.png"

echo "✅ 图标已生成: $(basename "$SRC") → AppIcon / AppIcons / AppLogo"
