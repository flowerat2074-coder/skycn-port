#!/usr/bin/env bash
# 清理 prefix 中的个人数据，供打包分发使用
# 用法: sanitize-prefix.sh <prefix-dir>
set -euo pipefail
P="${1:?prefix 路径}"
HOST_USER="${USER:-}"

# 游戏本体不分发
rm -rf "$P/drive_c/FeverApps/sky"

# 账号 / 浏览器缓存 / 设备指纹 / 日志
for d in "$P"/drive_c/users/*/AppData/Local/FeverGames \
         "$P"/drive_c/users/*/AppData/Local/CEF \
         "$P"/drive_c/users/*/AppData/Local/UniSDK \
         "$P"/drive_c/users/*/AppData/Local/netease \
         "$P"/drive_c/users/*/AppData/Roaming/netease \
         "$P"/drive_c/ProgramData/FeverGamesService/logs; do
    rm -rf "$d" 2>/dev/null || true
done
find "$P" -maxdepth 3 \( -iname '*.log' -o -iname '*.dmp' -o -name '.DS_Store' \) -delete 2>/dev/null || true

# 注册表中的账号凭据
python3 - "$P" "$HOST_USER" <<'PY'
import sys, re, pathlib
p = pathlib.Path(sys.argv[1])
host = sys.argv[2] if len(sys.argv) > 2 else ""
drop = ("[Software\\\\FeverGames\\\\FeverGamesInstaller\\\\data]",
        "[Software\\\\FeverGamesFingerprint",
        "[Software\\\\Wine\\\\FileOpenAssociations\\\\FeverGames]")
for name in ("user.reg", "system.reg", "userdef.reg"):
    f = p / name
    if not f.exists():
        continue
    lines = f.read_text(encoding="utf-8", errors="surrogateescape").split("\n")
    out, skip = [], False
    for ln in lines:
        if ln.startswith("["):
            skip = ln.startswith(drop)
        if skip:
            continue
        if re.search(r'^"[^"]*\(TrueType\)"=.*Z:\\\\Users\\\\[^"]*\\\\', ln):
            continue
        out.append(ln)
    text = "\n".join(out)
    text = re.sub(r'^"ShortcutPath"=.*$', '', text, flags=re.M)
    text = re.sub(r'^"startMenuPath"=.*$', '', text, flags=re.M)
    text = re.sub(r'^"autoLogin"="true"$', '"autoLogin"="false"', text, flags=re.M)
    if host:
        text = text.replace(f"\\users\\{host}", "\\users\\Sikarugir")
        text = text.replace(f"/users/{host}", "/users/Sikarugir")
        text = text.replace(host, "Sikarugir")
    f.write_text(text, encoding="utf-8", errors="surrogateescape")
PY

# 用户目录统一成中性名
for d in "$P"/drive_c/users/*/; do
    name="$(basename "$d")"
    if [[ "$name" != "Public" && "$name" != "Sikarugir" && ! -e "$P/drive_c/users/Sikarugir" ]]; then
        mv "$d" "$P/drive_c/users/Sikarugir"
    fi
done
for u in "$P"/drive_c/users/*/; do
    for sub in Desktop Documents Downloads Pictures Videos Music; do
        [[ -d "$u/$sub" ]] && rm -rf "$u/$sub"/* 2>/dev/null || true
    done
done
echo "prefix 已清理：$P"
