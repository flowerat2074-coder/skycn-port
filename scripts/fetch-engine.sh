#!/usr/bin/env bash
# 下载并解包 Gcenx Wine 引擎（x86_64，Apple Silicon 下经 Rosetta 2 运行）
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/lib.sh"

WINE_VERSION="${WINE_VERSION:-11.21}"
ASSET="wine-staging-${WINE_VERSION}-macos-x64.tar.xz"
URL="https://github.com/Gcenx/macOS_Wine_builds/releases/download/${WINE_VERSION}/${ASSET}"

# 已在本机验证过的版本固定哈希；换版本时更新
EXPECTED_SHA256="${ENGINE_SHA256:-d7bcd5abf4df27aae397a7898aef074fea4a2e0b51e0a55aa9659517bbf9d452}"

DL="$ROOT/build/downloads"
ENGINE="$ROOT/build/engine"
mkdir -p "$DL" "$ENGINE"

if [[ ! -f "$DL/$ASSET" ]]; then
    echo "下载 $ASSET …"
    dl "$URL" "$DL/$ASSET"
else
    echo "已存在 $DL/$ASSET"
fi

if [[ -n "$EXPECTED_SHA256" ]]; then
    verify_sha256 "$DL/$ASSET" "$EXPECTED_SHA256"
fi

rm -rf "$ENGINE"/*
tar -xf "$DL/$ASSET" -C "$ENGINE"
echo "引擎解包完成：$ENGINE/Wine Staging.app"
