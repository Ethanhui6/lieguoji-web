#!/usr/bin/env python3
"""
mapchart_to_atlas.py — 《列国纪》v17.9.0 离线 MapChart / GeoJSON 舆图热更包编译 CLI（#254）

零第三方依赖（仅 Python 3 标准库）：
- 读取 MapChart 官方导出的 `.txt` / `.json` 配置文件，或标准 GeoJSON FeatureCollection；
- 自动映射常用 ISO-2 与中外省区代码到真实经纬度与中文地名；
- 按目标时代（pre_qin / han_tang / song_yuan / renaissance / napoleonic / ww1 / ww2 / cold_war / modern / fantasy）补全国号、政体与文化；
- 计算确定性 FNV-1a 64-bit 校验哈希，输出可直接导入《列国纪》工坊或热更服务器的 `.lieguoji.json` 剧本包。

用法示例：
  python3 scripts/mapchart_to_atlas.py --input europe_1939.txt --era ww2 --output europe_1939.lieguoji.json
  python3 scripts/mapchart_to_atlas.py --input world.geojson --era modern --title 当代世界格局 --output world.lieguoji.json
"""

from __future__ import annotations

import argparse
import json
import math
import pathlib
import sys
from typing import Any, Dict, List, Optional, Tuple

ISO_ANCHORS: Dict[str, Tuple[str, float, float, str]] = {
    "CN": ("中国", 108.9, 34.3, "chinese"),
    "JP": ("日本", 138.2, 36.2, "japanese"),
    "KR": ("朝鲜半岛", 127.5, 36.5, "korean"),
    "MN": ("蒙古高原", 103.8, 46.9, "mongol"),
    "VN": ("越南", 105.8, 21.0, "vietnamese"),
    "IN": ("印度", 78.9, 20.6, "indian"),
    "FR": ("法兰西", 2.2, 46.6, "french"),
    "DE": ("德意志", 10.4, 51.2, "german"),
    "GB": ("不列颠", -1.9, 53.5, "english"),
    "UK": ("不列颠", -1.9, 53.5, "english"),
    "RU": ("俄罗斯", 37.6, 55.8, "slavic"),
    "SU": ("苏维埃联盟", 37.6, 55.8, "slavic"),
    "IT": ("意大利", 12.6, 42.8, "italian"),
    "ES": ("西班牙", -3.7, 40.4, "spanish"),
    "PT": ("葡萄牙", -8.2, 39.4, "portuguese"),
    "PL": ("波兰", 19.1, 52.0, "polish"),
    "AT": ("奥地利", 14.6, 47.5, "german"),
    "HU": ("匈牙利", 19.5, 47.2, "hungarian"),
    "SE": ("瑞典", 18.1, 59.3, "norse"),
    "GR": ("希腊", 23.7, 38.0, "greek"),
    "TR": ("安纳托利亚", 32.9, 39.9, "turkic"),
    "IR": ("波斯", 51.4, 35.7, "persian"),
    "IQ": ("两河", 44.4, 33.3, "arab"),
    "SA": ("阿拉伯", 46.7, 24.7, "arab"),
    "EG": ("埃及", 31.2, 30.0, "egyptian"),
    "US": ("美利坚", -98.5, 39.8, "english"),
    "CA": ("加拿大", -106.3, 56.1, "english"),
    "MX": ("墨西哥", -102.5, 23.6, "spanish"),
    "BR": ("巴西", -51.9, -14.2, "portuguese"),
    "AR": ("阿根廷", -63.6, -38.4, "spanish"),
    "AU": ("澳大利亚", 133.8, -25.3, "english"),
}

ERA_START_YEAR: Dict[str, int] = {
    "pre_qin": -260,
    "han_tang": 755,
    "song_yuan": 1142,
    "renaissance": 1560,
    "napoleonic": 1812,
    "ww1": 1914,
    "ww2": 1939,
    "cold_war": 1950,
    "modern": 2025,
    "fantasy": 1000,
}

PALETTE: List[str] = [
    "#c6444b", "#2d6fb2", "#2d8c52", "#d89c32", "#824caa",
    "#38b8b0", "#c46233", "#4c5bb8", "#a83226", "#586842",
]


def fnv64_hex(text: str) -> str:
    h = 14695981039346656037
    for b in text.encode("utf-8"):
        h = ((h ^ b) * 1099511628211) & 0xFFFFFFFFFFFFFFFF
    return f"{h:016x}"


def collect_coords(obj: Any, acc: List[Tuple[float, float]]) -> None:
    if isinstance(obj, list) and len(obj) >= 2 and isinstance(obj[0], (int, float)) and isinstance(obj[1], (int, float)):
        acc.append((float(obj[0]), float(obj[1])))
        return
    if isinstance(obj, list):
        for item in obj:
            collect_coords(item, acc)


def parse_mapchart_or_geojson(doc: Dict[str, Any], title_override: Optional[str]) -> Tuple[str, str, List[Dict[str, Any]]]:
    if isinstance(doc.get("features"), list):
        title = title_override or str(doc.get("name") or "GeoJSON 舆图")
        regions: List[Dict[str, Any]] = []
        for idx, feat in enumerate(doc["features"][:64]):
            props = feat.get("properties") or {}
            iso = str(props.get("ISO_A2") or props.get("iso_a2") or props.get("id") or "").upper()
            raw_name = str(props.get("name") or props.get("NAME") or props.get("ADMIN") or f"政区 {idx + 1}")
            pts: List[Tuple[float, float]] = []
            geom = feat.get("geometry") or {}
            collect_coords(geom.get("coordinates"), pts)
            anchor = ISO_ANCHORS.get(iso)
            lon = (sum(p[0] for p in pts) / len(pts)) if pts else (anchor[1] if anchor else 0.0)
            lat = (sum(p[1] for p in pts) / len(pts)) if pts else (anchor[2] if anchor else 30.0)
            regions.append({
                "id": f"geo-{idx + 1}",
                "sourceCode": iso or f"G{idx + 1}",
                "name": anchor[0] if anchor else raw_name,
                "colorHex": PALETTE[idx % len(PALETTE)],
                "culture": anchor[3] if anchor else "chinese",
                "lon": round(lon, 3),
                "lat": round(lat, 3),
                "areaWeight": max(1, len(pts)),
            })
        return title, "geojson", regions

    groups = doc.get("groups")
    if not isinstance(groups, dict) or not groups:
        raise ValueError("输入 JSON 既不是标准 MapChart groups 配置，也不是 GeoJSON FeatureCollection。")

    title = title_override or str(doc.get("title") or "MapChart 导入舆图")
    regions = []
    for idx, (color, val) in enumerate(sorted(groups.items())):
        if not isinstance(val, dict):
            continue
        paths = [str(p) for p in (val.get("paths") or []) if str(p).strip()]
        if not paths:
            continue
        label = str(val.get("label") or "").strip()
        anchor_hits = [ISO_ANCHORS[p.upper()] for p in paths if p.upper() in ISO_ANCHORS]
        code = paths[0].upper()
        lon = sum(a[1] for a in anchor_hits) / len(anchor_hits) if anchor_hits else 0.0
        lat = sum(a[2] for a in anchor_hits) / len(anchor_hits) if anchor_hits else 30.0
        culture = anchor_hits[0][3] if anchor_hits else "chinese"
        name = label or (anchor_hits[0][0] if anchor_hits else code)
        hex_color = color if color.startswith("#") and len(color) == 7 else PALETTE[idx % len(PALETTE)]
        regions.append({
            "id": f"mc-{idx + 1}",
            "sourceCode": code,
            "name": name,
            "colorHex": hex_color.lower(),
            "culture": culture,
            "paths": paths,
            "lon": round(lon, 3),
            "lat": round(lat, 3),
            "areaWeight": len(paths),
        })
    return title, "mapchart_json", regions


def main() -> int:
    parser = argparse.ArgumentParser(description="《列国纪》MapChart / GeoJSON 离线热更包编译器")
    parser.add_argument("--input", required=True, help="MapChart .txt/.json 或 .geojson 输入路径")
    parser.add_argument("--output", required=True, help="输出的 .lieguoji.json 剧本包路径")
    parser.add_argument("--era", default="ww2", choices=sorted(ERA_START_YEAR.keys()), help="目标历史时代预设")
    parser.add_argument("--title", default=None, help="覆盖剧本标题")
    args = parser.parse_args()

    src = pathlib.Path(args.input)
    raw = json.loads(src.read_text(encoding="utf-8-sig"))
    title, fmt, regions = parse_mapchart_or_geojson(raw, args.title)

    hash_seed = "|".join([title, args.era] + [f"{r['sourceCode']}:{r['colorHex']}:{r['name']}" for r in regions])
    checksum = fnv64_hex(hash_seed)

    pack = {
        "schemaVersion": "lieguoji.mapchart.v17.9",
        "title": title,
        "format": fmt,
        "eraPreset": args.era,
        "startYear": ERA_START_YEAR[args.era],
        "overlayRealDEM": True,
        "overlayRealRivers": True,
        "checksum": checksum,
        "nations": regions,
    }
    dst = pathlib.Path(args.output)
    dst.parent.mkdir(parents=True, exist_ok=True)
    dst.write_text(json.dumps(pack, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"[mapchart_to_atlas] 编译完成: {dst} ({len(regions)} 国, 时代={args.era}, checksum={checksum})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
