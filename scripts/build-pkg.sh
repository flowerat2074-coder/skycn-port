#!/usr/bin/env bash
# 构建一键安装包（不含游戏本体与网易启动器安装包）
#
# 产物：build/SkyPort-<version>.pkg
# 安装内容：
#   /Applications/光·遇.app           原生外壳
#   /Library/Application Support/SkyPort/Engine    Wine 引擎（postinstall 搬到用户目录）
#   ~/Games/SkyPort/{Engine,Tools,Patches,Logs}   postinstall 创建
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="${VERSION:-0.4.0}"
SKYPORT_HOME="${SKYPORT_HOME:-$HOME/Games/SkyPort}"
ENGINE="${ENGINE:-$SKYPORT_HOME/Engine/Wine Staging.app}"
STAGE="$ROOT/build/pkg"
APP="$ROOT/build/光·遇.app"
OUT="$ROOT/build/SkyPort-$VERSION.pkg"

[[ -d "$ENGINE" ]] || { echo "缺引擎：$ENGINE" >&2; exit 1; }
[[ -d "$APP" ]] || bash "$ROOT/scripts/build-app.sh"

rm -rf "$STAGE"
mkdir -p "$STAGE/Applications" "$STAGE/Library/Application Support/SkyPort/Engine"

cp -R "$APP" "$STAGE/Applications/"
echo "复制引擎（约 740 MB）…"
ditto "$ENGINE" "$STAGE/Library/Application Support/SkyPort/Engine/Wine Staging.app"

mkdir -p "$ROOT/build/pkg-scripts"
cat > "$ROOT/build/pkg-scripts/postinstall" <<'POST'
#!/bin/bash
set -e
USER_NAME=$(stat -f '%Su' /dev/console)
USER_HOME=$(dscl . -read "/Users/$USER_NAME" NFSHomeDirectory | sed 's/^NFSHomeDirectory: //')
TARGET="$USER_HOME/Games/SkyPort"
SRC="/Library/Application Support/SkyPort"

mkdir -p "$TARGET"/{Logs,Tools,Patches}
if [[ ! -d "$TARGET/Engine" ]]; then
    ditto "$SRC/Engine" "$TARGET/Engine"
fi
chown -R "$USER_NAME":staff "$USER_HOME/Games/SkyPort" 2>/dev/null || true
rm -rf "$SRC"
exit 0
POST
chmod +x "$ROOT/build/pkg-scripts/postinstall"

pkgbuild --root "$STAGE" \
         --scripts "$ROOT/build/pkg-scripts" \
         --identifier com.skyport.mac \
         --version "$VERSION" \
         --install-location "/" \
         "$OUT"

echo "已生成：$OUT（$(du -h "$OUT" | cut -f1)）"
shasum -a 256 "$OUT" | tee "$OUT.sha256"
