#!/usr/bin/env bash
# 清理 prefix 中的个人数据，供打包分发使用
# 用法: sanitize-prefix.sh <prefix-dir> [用户名]
set -euo pipefail
P="${1:?prefix 路径}"
USER_NAME="${2:-}"

# 游戏本体不分发
rm -rf "$P/drive_c/FeverApps/sky"

# 账号/浏览器缓存/设备指纹/日志
for d in "$P"/drive_c/users/*/AppData/Local/FeverGames \
         "$P"/drive_c/users/*/AppData/Local/CEF \
         "$P"/drive_c/users/*/AppData/Local/UniSDK \
         "$P"/drive_c/users/*/AppData/Local/netease \
         "$P"/drive_c/users/*/AppData/Roaming/netease \
         "$P"/drive_c/ProgramData/FeverGamesService/logs; do
    rm -rf "$d" 2>/dev/null || true
done
find "$P" -maxdepth 3 \( -iname '*.log' -o -iname '*.dmp' -o -name '.DS_Store' \) -delete 2>/dev/null || true
: > /dev/null

# 注册表中的账号凭据 / 路径痕迹
python3 - "$P" <<'PY'
import sys, re, pathlib
p = pathlib.Path(sys.argv[1])
for name in ("user.reg", "system.reg", "userdef.reg"):
    f = p / name
    if not f.exists():
        continue
    lines = f.read_text(encoding="utf-8", errors="surrogateescape").split("\n")
    out, skip = [], False
    for ln in lines:
        if ln.startswith("["):
            skip = ln.startswith("[Software\\\\FeverGames\\\\FeverGamesInstaller\\\\data]") \
                or ln.startswith("[Software\\\\FeverGamesFingerprint") \
                or ln.startswith("[Software\\\\Wine\\\\FileOpenAssociations\\\\FeverGames]")
        if not skip:
            out.append(ln)
    text = "\n".join(out)
    text = re.sub(r'^"ShortcutPath"=.*$', '', text, flags=re.M)
    text = re.sub(r'^"startMenuPath"=.*$', '', text, flags=re.M)
    text = re.sub(r'^"autoLogin"="true"$', '"autoLogin"="false"', text, flags=re.M)
    # 去掉个人用户名
    text = text.replace("C:\\\\users\\\\Sikarugir", "C:\\\\users\\\\Sikarugir")
    text = text.replace("C:/users/Sikarugir", "C:/users/Sikarugir")
    f.write_text(text, encoding="utf-8", errors="surrogateescape")
PY

# 用户目录统一成中性名，避免泄露主机用户名
if [[ -d "$P/drive_c/users/Sikarugir" && ! -e "$P/drive_c/users/Sikarugir" ]]; then
    mv "$P/drive_c/users/Sikarugir" "$P/drive_c/users/Sikarugir"
fi
# 清空用户主目录里的个人内容
for u in "$P"/drive_c/users/*/; do
    for sub in Desktop Documents Downloads Pictures Videos Music; do
        [[ -d "$u/$sub" ]] && rm -rf "$u/$sub"/* 2>/dev/null || true
    done
done
echo "prefix 已清理：$P"
