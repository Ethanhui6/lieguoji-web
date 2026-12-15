#!/usr/bin/env python3
"""Independent GSHHG 2.3.7 cross-check. No third-party polygons are exported.
Inputs are the result of RegionalCoastlineProbe and a local GSHHG binary ZIP.
See ios-native/Resources/HistoricalAtlas/Coasts/SOURCES.md.
"""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import struct
from zipfile import ZipFile

import numpy as np
import shapely as geo


def audit(rows, package):
    checksum = '28600e8f7a08645aab43079326df6504212ec5ccb2b4bcf3b5f4f12ed60e82bc'
    if hashlib.sha256(package.read_bytes()).hexdigest() != checksum:
        raise ValueError('Expected GSHHG 2.3.7 binary distribution')
    # Some polygons use longitudes above 180 degrees, others straddle
    # Greenwich. Keep both longitude representations in the spatial index.
    sites = np.asarray([(row['lon'], row['lat']) for row in rows])
    both = np.concatenate((sites, sites + [360, 0], sites - [360, 0]))
    tree = geo.STRtree(geo.points(both))
    level = np.zeros(len(sites), dtype=int)
    with ZipFile(package) as src:
        binary = src.read('gshhs_f.b')
    offset = 0
    while offset < len(binary):
        _, n, flags, w, e, s, north, *_ = struct.unpack_from('>11i', binary, offset)
        offset += 44
        start = offset
        offset += 8*n
        if (flags & 255) > 4:
            continue
        # Do not materialize polygons unless their bounds contain a site.
        candidates = tree.query(geo.box(w/1e6, s/1e6, e/1e6, north/1e6))
        if not len(candidates):
            continue
        xy = np.frombuffer(binary, count=2*n, offset=start, dtype='>i4').reshape(-1, 2).astype(float)/1e6
        if w < 0:
            xy[xy[:, 0] > e/1e6 + 1e-6, 0] -= 360
        polygon = geo.Polygon(xy)
        inside = geo.intersects_xy(polygon, both[candidates, 0], both[candidates, 1])
        nearby = candidates[inside] % len(sites)
        np.maximum.at(level, nearby, flags & 255)
    if offset != len(binary):
        raise ValueError('Invalid shoreline file')
    return [('sea', 'land', 'lake', 'land', 'lake')[v] for v in level]


def report(rows):
    labels = {'sea': '海面', 'lake': '湖面', 'land': '陆地'}
    heading = [
        '# 列国纪 · 42.1.4 城址与据点复核表', '',
        '[返回十版主计划](IOS_39_8_3_PLAN.md#regional622) · '
        '[数据说明](../ios-native/Resources/HistoricalAtlas/Coasts/SOURCES.md)', '',
        '按剧本逐条列出原坐标。经纬度采用十进制度，西经和南纬用负数。'
        '游戏底图取七区地理轮廓，对照取 GSHHG 2.3.7 全分辨率水陆数据。'
        '同名地点在不同年份或不同用途下分列。海岸与河口会变化，水面判断无法单独证明原城址错误。', '',
        'Codex 负责找当地细图及当年城址依据，核对坐标、归属与通行。'
        '反重力负责从剧本卡片进入同一位置，记录进局点选、城基、港位和读档画面。'
        '先查都城，再查据点。缺少依据时保留剧本原点。', '',
    ]
    for capital in (True, False):
        for both in (True, False):
            group = [r for r in rows if r['capital'] == capital and
                     (r['surface'] != 'land' or r['control'] != 'land') and
                     ((r['surface'] != 'land' and r['control'] != 'land') == both)]
            section = ('都城' if capital else '据点') + (' · 两图落水' if both else ' · 水陆判断不同')
            heading += [f'## {section}（{len(group)} 条）', '',
                        '| 剧本 | 势力 | 原名 | 经度 | 纬度 | 游戏底图 | 独立对照 |',
                        '|---|---|---|---:|---:|---|---|']
            for r in group:
                heading.append(f"| {r['title']} | {r['nation']} | {r['city']} | "
                               f"{r['lon']} | {r['lat']} | {labels[r['surface']]} | {labels[r['control']]} |")
            heading.append('')
    return '\n'.join(heading)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('sites', type=Path)
    parser.add_argument('gshhg', type=Path)
    parser.add_argument('output', type=Path)
    parser.add_argument('--review', type=Path, help='Optional Markdown review table')
    args = parser.parse_args()
    rows = json.loads(args.sites.read_text(encoding='utf-8'))
    result = audit(rows, args.gshhg)
    for row, source in zip(rows, result):
        row['control'] = source
    print('All', Counter((r['surface'], r['control']) for r in rows))
    print('Capitals', Counter((r['surface'], r['control']) for r in rows if r['capital']))
    issues = [r for r in rows if r['surface'] != 'land' or r['control'] != 'land']
    for name, n in Counter((r['city'], r['surface'], r['control']) for r in issues if r['capital']).items():
        print(name, n)
    args.output.write_text(json.dumps(rows, ensure_ascii=False, indent=2), encoding='utf-8')
    if args.review:
        args.review.write_text(report(rows), encoding='utf-8', newline='\n')


if __name__ == '__main__':
    main()
