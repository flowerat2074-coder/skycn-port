#!/usr/bin/env bash
# 组装开发态 SkyPort.app（原生外壳未就位前先用 shell stub 启动）
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SKYPORT_HOME="${SKYPORT_HOME:-$HOME/Games/SkyPort}"
APP="$ROOT/build/SkyPort.app"

# 引擎来源：优先 $SKYPORT_ENGINE，其次仓库 build/engine，最后本地 Games 目录
if [[ -n "${SKYPORT_ENGINE:-}" ]]; then
    ENGINE_SRC="$SKYPORT_ENGINE"
elif [[ -d "$ROOT/build/engine/Wine Staging.app/Contents/Resources/wine" ]]; then
    ENGINE_SRC="$ROOT/build/engine/Wine Staging.app/Contents/Resources/wine"
else
    ENGINE_SRC="$SKYPORT_HOME/Engine/Wine Staging.app/Contents/Resources/wine"
fi

[[ -d "$ENGINE_SRC" ]] || { echo "缺引擎，先运行 scripts/fetch-engine.sh" >&2; exit 1; }

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Frameworks" "$APP/Contents/Resources"

echo "复制引擎（约 700 MB）…"
cp -R "$ENGINE_SRC" "$APP/Contents/Frameworks/wine"

echo "写入 Info.plist…"
sed -e "s|@@VERSION@@|0.1.0|g" \
    -e "s|@@BUILD@@|$(date +%Y%m%d%H%M)|g" \
    "$ROOT/wrapper/Info.plist.template" > "$APP/Contents/Info.plist"

echo "写入启动 stub…"
cat > "$APP/Contents/MacOS/SkyPort" <<'SH'
#!/bin/bash
set -euo pipefail
APP="$(cd "$(dirname "$0")/../.." && pwd)"
HOME_DIR="${SKYPORT_HOME:-$HOME/Games/SkyPort}"
export WINEPREFIX="${WINEPREFIX:-$HOME_DIR/Wrapper/prefix}"
export WINEDEBUG="${WINEDEBUG:--all}"
export LANG="${LANG:-zh_CN.UTF-8}"
export LC_ALL="${LC_ALL:-zh_CN.UTF-8}"
export WINEARCH=win64
export SKYPORT_LOOPBACK_BUF="${SKYPORT_LOOPBACK_BUF:-1048576}"
mkdir -p "$HOME_DIR/Logs"
exec "$APP/Contents/Frameworks/wine/bin/wine" \
    "C:\\Program Files\\FeverGames\\FeverGamesLauncher.exe" \
    >>"$HOME_DIR/Logs/launcher.log" 2>&1
SH
chmod +x "$APP/Contents/MacOS/SkyPort"

echo "初始化 prefix（若不存在）…"
export WINEPREFIX="$SKYPORT_HOME/Wrapper/prefix"
export WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml="
WINE="$APP/Contents/Frameworks/wine/bin/wine"
if [[ ! -d "$WINEPREFIX/drive_c" ]]; then
    "$WINE" wineboot --init >/dev/null 2>&1
fi

echo "写入基线注册表（Retina / 字体映射）…"
"$WINE" reg add "HKCU\\Software\\Wine\\Mac Driver" /v RetinaMode /t REG_SZ /d y /f >/dev/null 2>&1 || true
"$WINE" reg add "HKCU\\Software\\Wine\\Mac Driver" /v EnableHiDPI /t REG_SZ /d y /f >/dev/null 2>&1 || true

echo "登记中文字体…"
WINE="$WINE" WINEPREFIX="$WINEPREFIX" SKYPORT_HOME="$SKYPORT_HOME" \
    bash "$ROOT/scripts/install-fonts.sh" >/dev/null 2>&1 || true

echo "完成：$APP"
echo "启动：open \"$APP\"（需先安装官方启动器）"
