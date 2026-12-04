#!/usr/bin/env bash
# 组装 SkyPort.app：原生外壳 + 兼容钩子 + 诊断脚本，可选内置完整运行时
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SKYPORT_HOME="${SKYPORT_HOME:-$HOME/Games/SkyPort}"
BIN="$ROOT/build/app/SkyPort"
APP="$ROOT/build/SkyPort.app"
VERSION="${VERSION:-0.6.1}"

[[ -x "$BIN" ]] || { echo "先编译 app/main.swift：swiftc -O -o build/app/SkyPort app/main.swift -framework Cocoa" >&2; exit 1; }

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN" "$APP/Contents/MacOS/SkyPort"
chmod +x "$APP/Contents/MacOS/SkyPort"

sed -e "s|@@VERSION@@|${VERSION}|g" -e "s|@@BUILD@@|$(date +%Y%m%d%H%M)|g" \
    "$ROOT/wrapper/Info.plist.template" > "$APP/Contents/Info.plist"

cp "$ROOT/patches/cpu-spoof/skyport_hooks.dll" "$APP/Contents/Resources/" 2>/dev/null || true
cp "$ROOT/tools/skyport-ctl.exe" "$APP/Contents/Resources/" 2>/dev/null || true
cp "$ROOT/scripts/diagnose.sh" "$APP/Contents/Resources/" 2>/dev/null || true
# 输入法切换工具
if command -v swiftc >/dev/null && [[ -f "$ROOT/tools/imeswitch.swift" ]]; then
    swiftc -O -o "$APP/Contents/Resources/imeswitch" "$ROOT/tools/imeswitch.swift" -framework Carbon 2>/dev/null || true
fi
# 麦克风自检探针（mingw 交叉编译）
if command -v x86_64-w64-mingw32-gcc >/dev/null && [[ -f "$ROOT/tools/micprobe.c" ]]; then
    x86_64-w64-mingw32-gcc -O2 -o "$APP/Contents/Resources/micprobe.exe" "$ROOT/tools/micprobe.c" -lwinmm 2>/dev/null || true
    x86_64-w64-mingw32-gcc -O2 -o "$APP/Contents/Resources/wasapiprobe.exe" "$ROOT/tools/wasapiprobe.c" -lole32 -luuid -lmmdevapi 2>/dev/null || true
fi
# 输入法桥接组件（本地运行时目录，属第三方，不入库）
if [[ -d "$SKYPORT_HOME/Logs/InputMethod" ]]; then
    mkdir -p "$APP/Contents/Resources/InputMethod"
    for f in focus_observer.exe native_focus_bridge skycn_ime_candidate.dylib; do
        [[ -f "$SKYPORT_HOME/Logs/InputMethod/$f" ]] && cp "$SKYPORT_HOME/Logs/InputMethod/$f" "$APP/Contents/Resources/InputMethod/"
    done
fi

# 把完整运行时打进 App（单文件分发，首次运行自动展开）
if [[ "${BUNDLE_RUNTIME:-1}" == 1 && -d "$SKYPORT_HOME/Wrapper/SkyCN.app/Contents/SharedSupport/wine" ]]; then
    RT="$APP/Contents/SharedSupport/Runtime"
    mkdir -p "$RT/Diagnostics/wine-build" "$RT/Wrapper"
    ditto "$SKYPORT_HOME/Diagnostics/wine-build/engine-socketbuf" \
          "$RT/Diagnostics/wine-build/engine-socketbuf"
    # Vulkan 层：wrapper 脚本会强制加载，缺失会导致游戏报“设备无法支持”
    if [[ -d "$SKYPORT_HOME/Diagnostics/gpu-spoof" ]]; then
        ditto "$SKYPORT_HOME/Diagnostics/gpu-spoof" "$RT/Diagnostics/gpu-spoof"
    fi
    rsync -a --exclude 'Contents/SharedSupport/prefix' \
          "$SKYPORT_HOME/Wrapper/SkyCN.app/" "$RT/Wrapper/SkyCN.app/"
    rsync -a "$SKYPORT_HOME/Patches/" "$RT/Patches/" 2>/dev/null || true
    rsync -a --exclude 'drive_c/FeverApps/sky' \
          "$SKYPORT_HOME/Wrapper/SkyCN.app/Contents/SharedSupport/prefix/" \
          "$RT/prefix-template/" 2>/dev/null || true
    printf '%s\n' "${RUNTIME_STAMP:-$(date +%Y%m%d%H%M)}" > "$RT/STAMP"
    echo "已内置运行时（$(du -sh "$RT" | cut -f1)）"
fi

# 开发态：控制工具放到项目目录
mkdir -p "$SKYPORT_HOME/Tools"
cp "$ROOT/tools/skyport-ctl.exe" "$SKYPORT_HOME/Tools/" 2>/dev/null || true

codesign --force --deep -s - "$APP" >/dev/null 2>&1 || true
echo "已生成：$APP"
