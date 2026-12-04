#!/usr/bin/env bash
# SkyPort 诊断包：系统信息、引擎、前缀、日志、崩溃报告打包成 zip
set -uo pipefail

SKYPORT_HOME="${SKYPORT_HOME:-$HOME/Games/SkyPort}"
ENGINE_WINE="${ENGINE_WINE:-$SKYPORT_HOME/Engine/Wine Staging.app/Contents/Resources/wine/bin/wine}"
OUT_DIR="$SKYPORT_HOME/Diagnostics"
STAMP="$(date +%Y%m%d-%H%M%S)"
WORK="$OUT_DIR/SkyPort-$STAMP"
ZIP="$OUT_DIR/SkyPort-$STAMP.zip"

mkdir -p "$WORK"

say() { printf '%s\n' "$*"; }

say "→ 系统信息"
{
    /usr/bin/sw_vers
    /usr/bin/uname -m
    /usr/sbin/sysctl -n machdep.cpu.brand_string 2>/dev/null
    /usr/sbin/system_profiler SPHardwareDataType 2>/dev/null | sed -n '1,40p'
} > "$WORK/system.txt" 2>&1

say "→ Rosetta 与引擎"
{
    /usr/bin/arch -x86_64 /usr/bin/true 2>/dev/null && echo "rosetta: ok" || echo "rosetta: missing"
    if [[ -x "$ENGINE_WINE" ]]; then
        "$ENGINE_WINE" --version 2>&1
    else
        echo "engine: missing ($ENGINE_WINE)"
    fi
} > "$WORK/wine.txt" 2>&1

say "→ 前缀关键项"
if [[ -d "$SKYPORT_HOME/Wrapper/prefix" ]]; then
    WINEPREFIX="$SKYPORT_HOME/Wrapper/prefix" WINEDEBUG=-all \
        "$ENGINE_WINE" reg query 'HKCU\Software\Wine\Mac Driver' \
        > "$WORK/macdrv.txt" 2>&1 || true
    {
        echo "prefix: $SKYPORT_HOME/Wrapper/prefix"
        /usr/bin/du -sh "$SKYPORT_HOME/Wrapper/prefix/drive_c/FeverApps/sky" 2>/dev/null
        /bin/ls "$SKYPORT_HOME/Wrapper/prefix/drive_c/Program Files/FeverGames" 2>/dev/null
    } > "$WORK/prefix.txt" 2>&1
fi

say "→ 日志"
cp -R "$SKYPORT_HOME/Logs" "$WORK/logs" 2>/dev/null || true

say "→ 崩溃报告（近 3 天，wine/sky 相关）"
find "$HOME/Library/Logs/DiagnosticReports" -name '*.ips' -mtime -3 2>/dev/null \
    | grep -iE 'wine|sky|fever' | head -10 \
    | while read -r f; do cp "$f" "$WORK/" 2>/dev/null || true; done

say "→ 运行中进程"
/usr/bin/ps ax -o pid,pcpu,command | grep -iE 'wine|FeverGames|Sky\.exe' | grep -v grep \
    > "$WORK/processes.txt" 2>&1 || true

/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$WORK" "$ZIP" 2>/dev/null \
    || /usr/bin/zip -qr "$ZIP" "$WORK"

/bin/rm -rf "$WORK"
say "诊断包：$ZIP"
