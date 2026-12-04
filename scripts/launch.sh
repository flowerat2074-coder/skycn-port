#!/usr/bin/env bash
# 启动网易发烧启动器，可选注入 P1（下载链路）补丁
#   scripts/launch.sh            # 不注入，基线
#   scripts/launch.sh --patched  # 注入 libsky_socketbuf.dylib
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SKYPORT_HOME="${SKYPORT_HOME:-$HOME/Games/SkyPort}"
WINEPREFIX="${WINEPREFIX:-$SKYPORT_HOME/Wrapper/prefix}"
WINE="${WINE:-$SKYPORT_HOME/Engine/Wine Staging.app/Contents/Resources/wine/bin/wine}"
PATCH="$ROOT/build/patches/libsky_socketbuf.dylib"

PATCHED=0
[[ "${1:-}" == "--patched" ]] && PATCHED=1

export WINEPREFIX WINEDEBUG="${WINEDEBUG:--all}" WINEARCH=win64
export LANG="${LANG:-zh_CN.UTF-8}" LC_ALL="${LC_ALL:-zh_CN.UTF-8}"

if [[ $PATCHED -eq 1 ]]; then
    [[ -f "$PATCH" ]] || { echo "缺补丁：$PATCH（先 make -C patches/socketbuf）" >&2; exit 1; }
    export DYLD_INSERT_LIBRARIES="$PATCH"
    export SKYPORT_LOOPBACK_BUF="${SKYPORT_LOOPBACK_BUF:-1048576}"
    export SKYPORT_SOCKETBUF_DEBUG="${SKYPORT_SOCKETBUF_DEBUG:-1}"
    echo "P1 已启用：$PATCH（SO_SNDBUF=$SKYPORT_LOOPBACK_BUF）"
else
    echo "基线模式：不注入 P1"
fi

mkdir -p "$SKYPORT_HOME/Logs"
cd "$WINEPREFIX/drive_c/Program Files/FeverGames"
exec "$WINE" FeverGamesLauncher.exe >> "$SKYPORT_HOME/Logs/launcher.log" 2>&1
