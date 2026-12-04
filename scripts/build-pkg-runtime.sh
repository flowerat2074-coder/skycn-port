#!/usr/bin/env bash
# 构建 0.5.x 安装包：原生 App + Sikarugir 运行时（wrapper + 引擎）+ prefix 模板
# 不含游戏本体与网易账号数据；游戏由官方启动器下载。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="${VERSION:-0.5.0}"
SKYPORT_HOME="${SKYPORT_HOME:-$HOME/Games/SkyPort5}"     # 已验证可运行的源环境
APP="$ROOT/build/光·遇.app"
STAGE="$ROOT/build/pkg-runtime"
OUT="$ROOT/build/SkyPort-$VERSION.pkg"
TPL="$ROOT/build/stage/prefix-template"

W="$SKYPORT_HOME/Wrapper/SkyCN.app"
E="$SKYPORT_HOME/Diagnostics/wine-build/engine-socketbuf"
PATCHES="$SKYPORT_HOME/Patches"

[[ -d "$W" && -d "$E" ]] || { echo "缺运行时：$W / $E" >&2; exit 1; }
[[ -d "$TPL" ]] || { echo "缺 prefix 模板：$TPL" >&2; exit 1; }
[[ -d "$APP" ]] || bash "$ROOT/scripts/build-app.sh"

rm -rf "$STAGE"
mkdir -p "$STAGE/Applications" "$STAGE/Library/Application Support/SkyPort/Runtime/Diagnostics/wine-build"

cp -R "$APP" "$STAGE/Applications/"
echo "复制 wrapper（约 380 MB）…"
ditto "$W" "$STAGE/Library/Application Support/SkyPort/Runtime/Wrapper/SkyCN.app"
echo "复制引擎（约 740 MB）…"
ditto "$E" "$STAGE/Library/Application Support/SkyPort/Runtime/Diagnostics/wine-build/engine-socketbuf"
echo "复制补丁（约 50 KB）…"
ditto "$PATCHES" "$STAGE/Library/Application Support/SkyPort/Runtime/Patches"
echo "复制 prefix 模板（约 1.4 GB）…"
ditto "$TPL" "$STAGE/Library/Application Support/SkyPort/Runtime/prefix-template"

mkdir -p "$ROOT/build/pkg-scripts"
cat > "$ROOT/build/pkg-scripts/postinstall" <<'POST'
#!/bin/bash
set -e
USER_NAME=$(stat -f '%Su' /dev/console)
USER_HOME=$(dscl . -read "/Users/$USER_NAME" NFSHomeDirectory | sed 's/^NFSHomeDirectory: //')
SRC="/Library/Application Support/SkyPort/Runtime"
TARGET="$USER_HOME/Games/SkyPort"

mkdir -p "$TARGET"
if [[ ! -d "$TARGET/Diagnostics" ]]; then
    mkdir -p "$TARGET/Diagnostics/wine-build"
    ditto "$SRC/Diagnostics/wine-build/engine-socketbuf" "$TARGET/Diagnostics/wine-build/engine-socketbuf"
fi
if [[ ! -d "$TARGET/Wrapper/SkyCN.app" ]]; then
    mkdir -p "$TARGET/Wrapper"
    ditto "$SRC/Wrapper/SkyCN.app" "$TARGET/Wrapper/SkyCN.app"
fi
mkdir -p "$TARGET/Patches" "$TARGET/Logs"
ditto "$SRC/Patches/" "$TARGET/Patches/" 2>/dev/null || true

PREFIX="$TARGET/Wrapper/SkyCN.app/Contents/SharedSupport/prefix"
if [[ ! -d "$PREFIX" ]]; then
    ditto "$SRC/prefix-template" "$PREFIX"
fi

# 与官方安装器一致的目录约定
USERS="$PREFIX/drive_c/users"
if [[ ! -e "$USERS/$USER_NAME" && -e "$USERS/Sikarugir" ]]; then
    ln -s Sikarugir "$USERS/$USER_NAME"
fi
[[ -e "$PREFIX/dosdevices/z:" ]] || ln -s / "$PREFIX/dosdevices/z:"

chown -R "$USER_NAME":staff "$TARGET" 2>/dev/null || true
rm -rf "/Library/Application Support/SkyPort"
exit 0
POST
chmod +x "$ROOT/build/pkg-scripts/postinstall"

pkgbuild --root "$STAGE" \
         --scripts "$ROOT/build/pkg-scripts" \
         --identifier com.skyport.mac.runtime \
         --version "$VERSION" \
         --install-location "/" \
         "$OUT"

echo "已生成：${OUT}（$(du -h "${OUT}" | cut -f1)）"
shasum -a 256 "$OUT" | tee "$OUT.sha256"
