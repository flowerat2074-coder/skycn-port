#!/usr/bin/env bash
# SkyPort 公共函数：代理探测与下载
# 用法： source "$(dirname "$0")/lib.sh"

set -euo pipefail

# 探测可用代理，优先级：$PROXY > $HTTPS_PROXY > 系统 HTTPS 代理
detect_proxy() {
    if [[ -n "${PROXY:-}" ]]; then printf '%s' "$PROXY"; return 0; fi
    if [[ -n "${HTTPS_PROXY:-}" ]]; then printf '%s' "$HTTPS_PROXY"; return 0; fi
    local host port
    host=$(scutil --proxy 2>/dev/null | awk -F' : ' '/HTTPSProxy/{print $2; exit}')
    port=$(scutil --proxy 2>/dev/null | awk -F' : ' '/HTTPSPort/{print $2; exit}')
    if [[ -n "$host" && -n "$port" ]]; then printf 'http://%s:%s' "$host" "$port"; fi
}

# dl <url> <out>  先直连，失败再用代理，最后再直连一次
dl() {
    local url=$1 out=$2 proxy=""
    proxy=$(detect_proxy) || true
    if curl -fL --retry 2 --retry-delay 2 --no-progress-meter -m 3600 -o "$out" "$url"; then
        return 0
    fi
    if [[ -n "$proxy" ]]; then
        echo "直连失败，改用代理 $proxy 重试…" >&2
        curl -fL --retry 3 --retry-delay 2 --no-progress-meter -x "$proxy" -m 3600 -o "$out" "$url"
        return $?
    fi
    return 1
}

# verify_sha256 <file> <expected>
verify_sha256() {
    local file=$1 want=$2 got
    got=$(shasum -a 256 "$file" | awk '{print $1}')
    if [[ "$got" != "$want" ]]; then
        echo "SHA-256 不匹配：期望 $want，实际 $got" >&2
        return 1
    fi
    echo "SHA-256 校验通过：$got"
}

# verify_md5 <file> <expected>
verify_md5() {
    local file=$1 want=$2 got
    got=$(md5 -q "$file")
    if [[ "$got" != "$want" ]]; then
        echo "MD5 不匹配：期望 $want，实际 $got" >&2
        return 1
    fi
    echo "MD5 校验通过：$got"
}
