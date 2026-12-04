#!/usr/bin/env bash
# 启动启动器并自动注入 CPU 伪装（绕过 Rosetta 2 无 AVX2 的限制）
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SKYPORT_HOME="${SKYPORT_HOME:-$HOME/Games/SkyPort}"
WINEPREFIX="${WINEPREFIX:-$SKYPORT_HOME/Wrapper/prefix}"
ENGINE="${ENGINE:-$SKYPORT_HOME/Engine/Wine Staging.app/Contents/Resources/wine}"
WINE="$ENGINE/bin/wine"
CTL='Z:\Users\Sikarugir\Documents\deepseek-harness\default-workspace\skycn-port\tools\skyport-ctl.exe'
DLL='C:\windows\system32\skyport_cpu.dll'

export WINEPREFIX WINEDEBUG="${WINEDEBUG:--all}" WINEARCH=win64
export LANG="${LANG:-zh_CN.UTF-8}" LC_ALL="${LC_ALL:-zh_CN.UTF-8}"

if [[ "${1:-}" == "--restart" ]]; then
    "$ENGINE/bin/wineserver" -k 2>/dev/null || true
    sleep 3
fi

echo "启动启动器…"
cd "$WINEPREFIX/drive_c/Program Files/FeverGames"
nohup "$WINE" FeverGamesLauncher.exe >> "$SKYPORT_HOME/Logs/launcher.log" 2>&1 &

# 等待主进程出现后注入
for i in $(seq 1 40); do
    if "$WINE" cmd /c tasklist 2>/dev/null | grep -qi FeverGamesInstaller; then
        break
    fi
    sleep 1
done

sleep 2
"$WINE" "$CTL" inject "$DLL" FeverGamesInstaller >/dev/null 2>&1 || {
    echo "注入失败（进程可能尚未就绪），稍后重试" >&2
}

echo "完成：启动器已启动并注入 CPU 伪装"
