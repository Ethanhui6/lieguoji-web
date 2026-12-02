#!/usr/bin/env python3
"""
同步并缓存全部 69+ 幅高清历史事件实景照片与博物馆名画至平台服务器 HOTPACK_DIR/EventScrolls/。
用法：
    python3 sync_hd_event_art.py [--out /var/lib/lieguoji/hotpack/EventScrolls] [--workers 4]
"""
from __future__ import annotations

import argparse
import concurrent.futures
import json
import os
import sys
import urllib.parse
import urllib.request
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent
DEFAULT_MANIFEST = BASE_DIR / "event_art_sources.json"
DEFAULT_OUT = Path(os.environ.get("LIEGUOJI_HOTPACK_DIR", str(Path(os.environ.get("LGJ_PLATFORM_DATA", "/data")) / "hotpack"))) / "EventScrolls"
USER_AGENT = "LieguojiPlatformArtSync/17.1 (https://github.com/lieguoji; public-domain-historical-art)"


def build_wikimedia_url(filename: str, width: int = 1600) -> str:
    encoded = urllib.parse.quote(filename.replace(" ", "_"), safe="")
    return f"https://commons.wikimedia.org/wiki/Special:FilePath/{encoded}?width={width}"


def download_one(key: str, meta: dict, out_dir: Path, width: int, force: bool) -> tuple[str, str]:
    target = out_dir / f"{key}.jpg"
    if not force and target.is_file() and target.stat().st_size >= 12_000:
        return key, "cached"
    url = build_wikimedia_url(meta["file"], width=width)
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT, "Accept": "image/jpeg,image/*;q=0.8"})
    tmp = out_dir / f".{key}.tmp"
    try:
        with urllib.request.urlopen(req, timeout=25) as resp:
            data = resp.read()
        if len(data) < 4096:
            return key, f"too_small({len(data)}B)"
        tmp.write_bytes(data)
        tmp.replace(target)
        return key, f"ok({len(data) // 1024}KB)"
    except Exception as exc:
        try:
            tmp.unlink(missing_ok=True)
        except Exception:
            pass
        return key, f"err({exc})"


def main() -> int:
    parser = argparse.ArgumentParser(description="同步高清历史事件配图至服务器缓存目录")
    parser.add_argument("--manifest", type=Path, default=DEFAULT_MANIFEST)
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT)
    parser.add_argument("--workers", type=int, default=4)
    parser.add_argument("--force", action="store_true")
    args = parser.parse_args()

    spec = json.loads(args.manifest.read_text(encoding="utf-8"))
    width = int(spec.get("width", 1600))
    items: dict = spec.get("items", {})
    args.out.mkdir(parents=True, exist_ok=True)

    ok_cnt = 0
    cached_cnt = 0
    fail_cnt = 0
    with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, min(8, args.workers))) as pool:
        futs = [pool.submit(download_one, k, v, args.out, width, args.force) for k, v in items.items()]
        for fut in concurrent.futures.as_completed(futs):
            key, status = fut.result()
            if status == "cached":
                cached_cnt += 1
            elif status.startswith("ok"):
                ok_cnt += 1
                print(f"[SYNC] {key}: {status}")
            else:
                fail_cnt += 1
                print(f"[WARN] {key}: {status}", file=sys.stderr)
    print(f"Done: {ok_cnt} downloaded, {cached_cnt} cached, {fail_cnt} failed (total {len(items)})")
    return 0 if fail_cnt == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
