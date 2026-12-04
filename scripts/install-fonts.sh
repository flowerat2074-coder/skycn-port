#!/usr/bin/env bash
# 把 macOS 自带中文字体登记进 Wine prefix，缓解启动器（CEF）与游戏的中文方块问题。
# 仅在本机从系统字体目录复制，不随仓库分发字体文件。
set -euo pipefail

SKYPORT_HOME="${SKYPORT_HOME:-$HOME/Games/SkyPort}"
WINEPREFIX="${WINEPREFIX:-$SKYPORT_HOME/Wrapper/prefix}"
WINE="${WINE:-$SKYPORT_HOME/Engine/Wine Staging.app/Contents/Resources/wine/bin/wine}"
FONTS="$WINEPREFIX/drive_c/windows/Fonts"

mkdir -p "$FONTS"

copy_font() {
    local src=$1
    [[ -f "$src" ]] || return 0
    cp -f "$src" "$FONTS/" 2>/dev/null && echo "  字体：$(basename "$src")"
}

copy_font "/System/Library/Fonts/Hiragino Sans GB.ttc"
copy_font "/System/Library/Fonts/STHeiti Light.ttc"
copy_font "/System/Library/Fonts/STHeiti Medium.ttc"
copy_font "/System/Library/Fonts/Supplemental/Songti.ttc"
copy_font "/System/Library/Fonts/Supplemental/Arial Unicode.ttf"

export WINEDEBUG=-all
subst() {
    "$WINE" reg add 'HKCU\Software\Wine\Fonts\Replacements' /v "$1" /t REG_SZ /d "$2" /f >/dev/null 2>&1 || true
}
subst "Microsoft YaHei" "Hiragino Sans GB"
subst "Microsoft YaHei UI" "Hiragino Sans GB"
subst "SimSun" "Songti SC"
subst "NSimSun" "Songti SC"
subst "SimHei" "Heiti SC"
subst "MS Shell Dlg" "Hiragino Sans GB"
subst "MS Shell Dlg 2" "Hiragino Sans GB"
subst "Tahoma" "Hiragino Sans GB"

echo "中文字体与替换规则已写入 prefix"
