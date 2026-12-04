#!/usr/bin/env bash
# 从网易官方配置接口解析当前发烧启动器安装包地址并下载
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/lib.sh"

API="https://loadingbaycn.webapp.163.com/app/v1/config/init"
DL="$ROOT/build/downloads"
mkdir -p "$DL"

PROXY="$(detect_proxy || true)"
if curl -fsS -m 40 --no-progress-meter "$API" -H 'Referer: https://fever.163.com/' -o "$DL/config.json"; then
    :
elif [[ -n "$PROXY" ]]; then
    curl -fsS -m 40 --no-progress-meter -x "$PROXY" "$API" -H 'Referer: https://fever.163.com/' -o "$DL/config.json"
else
    echo "无法获取启动器配置" >&2; exit 1
fi

read -r URL VERSION MD5 SIZE < <(python3 - "$DL/config.json" <<'PY'
import json,sys
w=json.load(open(sys.argv[1]))["data"]["version"]["windows"]
print(w["upgrade_url"], w["latest"], w["package_md5"], w["size"])
PY
)

OUT="$DL/FeverGames_${VERSION}_setup.exe"
echo "启动器版本：$VERSION（$SIZE 字节）"
if [[ -f "$OUT" ]]; then
    echo "已存在 $OUT"
else
    dl "$URL" "$OUT"
fi
verify_md5 "$OUT" "$MD5"
echo "启动器安装包就绪：$OUT"
