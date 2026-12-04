#!/usr/bin/env python3
"""按网易官方下发的清单直接下载《光·遇》国服客户端文件。

用法:
    scripts/fetch-game.py /tmp/sky_manifest.json <目标目录>

特性: 断点续传、md5 校验、4 并发、走环境变量里的代理。
"""
import hashlib
import json
import os
import sys
import threading
import time
import urllib.request

DEST = sys.argv[2] if len(sys.argv) > 2 else os.path.expanduser(
    "~/Games/SkyPort/Wrapper/prefix/drive_c/FeverApps/sky")
MANIFEST = sys.argv[1] if len(sys.argv) > 1 else "/tmp/sky_manifest.json"

PROXY = os.environ.get("HTTPS_PROXY") or os.environ.get("HTTP_PROXY")
opener = urllib.request.build_opener(
    urllib.request.ProxyHandler({"http": PROXY, "https": PROXY}) if PROXY
    else urllib.request.ProxyHandler({}))

lock = threading.Lock()
done_bytes = 0
done_files = 0
failed = []


def md5_of(path):
    h = hashlib.md5()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def fetch(item):
    global done_bytes, done_files
    rel = item["path"].replace("\\", "/")
    url = item["url"]
    size = item["size"]
    want = item["md5"]
    dest = os.path.join(DEST, rel)
    os.makedirs(os.path.dirname(dest), exist_ok=True)

    if os.path.exists(dest) and os.path.getsize(dest) == size:
        if md5_of(dest) == want:
            with lock:
                done_bytes += size
                done_files += 1
            print(f"[skip] {rel}", flush=True)
            return

    part = dest + ".part"
    have = os.path.getsize(part) if os.path.exists(part) else 0
    if have > size:
        os.remove(part)
        have = 0

    req = urllib.request.Request(url)
    if have:
        req.add_header("Range", f"bytes={have}-")
    with opener.open(req, timeout=120) as r:
        mode = "ab" if have and r.status == 206 else "wb"
        if mode == "wb":
            have = 0
        with open(part, mode) as f:
            while True:
                chunk = r.read(1 << 20)
                if not chunk:
                    break
                f.write(chunk)
                with lock:
                    done_bytes += len(chunk)

    got = md5_of(part)
    if got != want:
        print(f"[FAIL md5] {rel} got={got} want={want}", flush=True)
        with lock:
            failed.append(rel)
        return

    os.replace(part, dest)
    with lock:
        done_files += 1
    print(f"[ok] {rel} ({size/1e6:.0f} MB)", flush=True)


def main():
    data = json.load(open(MANIFEST))
    files = data["data"]["main_content"]["files"]
    total = sum(f["size"] for f in files)
    print(f"共 {len(files)} 个文件，{total/1e9:.2f} GB -> {DEST}", flush=True)

    from concurrent.futures import ThreadPoolExecutor
    with ThreadPoolExecutor(max_workers=4) as ex:
        list(ex.map(lambda f: safe(f), files))

    print(f"完成 {done_files}/{len(files)}，失败 {len(failed)}", flush=True)
    if failed:
        sys.exit(1)


def safe(item):
    try:
        fetch(item)
    except Exception as e:  # noqa: BLE001
        print(f"[error] {item['path']}: {e}", flush=True)
        with lock:
            failed.append(item["path"])


if __name__ == "__main__":
    main()
