#!/usr/bin/env python3
"""Compile a read-only, sidecar atlas of traceable geographic names.

Run from repository root with Python 3.11+ and shapely==2.1.2. Existing sources
are reused only when their SHA-256 matches the pinned Natural Earth revision.
The optional --fetch saves missing files under the ignored GIS cache.
"""
import argparse
from collections import Counter, defaultdict
import hashlib
import json
import math
from pathlib import Path
import re
import struct
import urllib.request

import shapely as geo
from shapely.geometry import shape

ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / '.autopilot'
OUTPUT = ROOT / 'ios-native/Resources/HistoricalAtlas/Gazetteer/places.lgp'
REVISION = 'ca96624a56bd078437bca8184e78163e5039ad19'
BASE = f'https://raw.githubusercontent.com/nvkelso/natural-earth-vector/{REVISION}/geojson/'
SOURCES = {
    'populated_places': '9b8e3de09048ef00dfc70357dbb9fa324493f214b5e0ae4daf1aa79a8d10116b',
    'admin_1_states_provinces': '22d0e3ad85eb3e27f17cabf8ba2d50e554fbc27a87796ff891d958185da62fb5',
    'geography_regions_polys': 'b7b26e50ea917d3696aec87f932def2bf5f890f5770e441d59c162c6f4c92a77',
    'geography_regions_points': '25821b530966e62756faebf53699f12bf73550f8228aa4bbdf3e4132dd7cf806',
    'geography_regions_elevation_points': 'f98a16867867146ec4146d6d4b18c823eeedb2825947de666116cf9a4e3f43cb',
    'geography_marine_polys': '53f865e8ffa966cdd402145c82c5cd14ee7ce974cd0eb9a3f59f03a4cfd2d66c',
    'lakes': '2d036f53dedec578001c5c30c2959ee7d4eebc1306900fa4367c49929ec8f2d9',
    'rivers_lake_centerlines': 'bb854a900ecbd3b408df46d5e16e3e0f974ba55993f9d8b5c26e855273c0905a',
    'ports': 'c5a5028f5187a5e1b9fe7f0fab99804a8be7482099a2365d404fb7e9dd6b5457',
}
# Natural Earth does not supply Chinese names for its rivers or ports. Reference
# the original segment IDs, keeping breaks, source coordinates and native names.
# Several rivers change name between countries or in their upper reaches.
RIVERS = {
    '长江': (1, 18, 15), '黄河': (95, 66), '黑龙江': (93, 72), '松花江': (366,),
    '汉江': (270,), '湘江': (457,), '赣江': (278,), '闽江': (473,), '淮河': (458,),
    '渭河': (873,), '汾河': (1070,), '辽河': (246,), '永定河': (609,), '富春江': (385,),
    '大渡河': (309,), '滦河': (908,), '鸭绿江': (680,), '图们江': (1108,),
    '石狩川': (214,), '利根川': (740,), '最上川': (825,), '洛东江': (769,),
    '湄公河': (46, 40), '红河': (306,), '恒河': (55,), '印度河': (56,),
    '莱茵河': (150, 140, 105), '多瑙河': (25, 38), '泰晤士河': (302,),
    '塞纳河': (129,), '卢瓦尔河': (178,), '台伯河': (443,), '伏尔加河': (68,),
    '第聂伯河': (116,), '顿河': (277,), '易北河': (160,), '维斯瓦河': (166,),
    '奥得河': (130,), '美因河': (721,), '伏尔塔瓦河': (1050,), '默兹河': (970, 724),
    '底格里斯河': (135,), '幼发拉底河': (62,), '尼罗河': (4,), '尼日尔河': (59,),
    '密西西比河': (3, 156), '密苏里河': (8,), '亚马孙河': (2,), '哈德孙河': (326,),
}
RIVER_ALIASES = {'长江': ['金沙江'], '亚马孙河': ['亚马逊河'], '湄公河': ['澜沧江']}
PORTS = {
    1730089389: '上海港', 1730089435: '香港港', 1730088497: '汉口港', 1730089087: '厦门港',
    1730089085: '宁波港', 1730088613: '温州港', 1730089387: '青岛港', 1730089383: '大连港',
    1730088493: '南京港', 1730089561: '天津港', 1730087787: '基隆港', 1730088615: '烟台港',
    1730089211: '东京港', 1730089613: '横滨港', 1730089609: '大阪港', 1730089205: '神户港',
    1730089207: '长崎港', 1730088777: '鹿儿岛港', 1730088789: '下关港', 1730087583: '佐世保港',
    1730089479: '新加坡港', 1730089281: '海参崴港', 1730089637: '伊斯坦布尔港',
    1730089605: '马尔盖拉港', 1730089585: '马赛港', 1730089589: '伦敦港', 1730088707: '利物浦港',
    1730089247: '鹿特丹港', 1730089621: '阿姆斯特丹港', 1730089111: '汉堡港', 1730088425: '里斯本港',
}
CATEGORIES = {
    'mountain': '山峰', 'pass': '山口', 'plateau': '高原', 'cape': '海角', 'spot elevation': '高程点',
    'range/mtn': '山脉', 'island': '岛屿', 'island group': '群岛', 'peninsula': '半岛', 'pen/cape': '岬角',
    'desert': '沙漠', 'isthmus': '地峡', 'delta': '三角洲', 'basin': '盆地', 'gorge': '峡谷',
    'coast': '海岸', 'plain': '平原', 'valley': '河谷', 'tundra': '苔原', 'wetlands': '湿地',
    'lowland': '低地', 'depression': '洼地', 'foothills': '山麓', 'waterfall': '瀑布',
    'gulf': '海湾', 'bay': '海湾', 'sound': '水道', 'channel': '水道', 'strait': '海峡',
    'sea': '海域', 'fjord': '峡湾', 'inlet': '水湾', 'reef': '礁群', 'lagoon': '潟湖',
}
# Wikidata CC0 • validated P625 points, sorted by region. Each row stores
# Q-ID, revision, WGS84 longitude and latitude, display name, local alias,
# category and inclusive display interval. See SOURCES.md for dating limits.
# Natural passes are terrain references. A period here describes a dated
# gate site, never a change of political ownership or proof of operation.
PASSES = (
    (2166365, 2515919085, 91.91843, 32.88262, '唐古拉山口', 'Tanggula Pass', '山口', None, None),
    (1137017, 2566706876, 75.42833, 36.85, '红其拉甫山口', 'Khunjerab Pass', '山口', None, None),
    (6191827, 2491511446, 105.56333, 32.215, '剑门关', 'Jianmen Pass', '古关址', 234, None),
    (1330063, 2578174172, 116.06861, 40.28778, '居庸关', 'Juyongguan', '古关址', 1345, None),
    (1193122, 2578213548, 98.21618, 39.80146, '嘉峪关关城', '嘉峪关', '明代关城', 1372, None),
    (1048381, 2551266311, 119.75357, 40.00916, '山海关', 'Shanhai Pass', '明代关城', 1381, None),
    (798826, 2578312643, 116.00649, 40.35428, '八达岭关城', '八达岭', '明代关城', 1505, None),
    (11284656, 2180190097, 139.01389, 35.18194, '箱根山口', '箱根峠', '山口', None, None),
    (847860, 2378390325, 138.651, 36.3446, '碓冰山口', '碓氷峠', '山口', None, None),
    (11517932, 2503234553, 136.14058, 35.71689, '木之芽山口', '木ノ芽峠', '山口', None, None),
    (11514905, 2558745721, 135.67139, 34.66583, '暗岭', '暗峠', '山口', None, None),
    (11417987, 1606677016, 138.14389, 36.145, '和田山口', '和田峠', '山口', None, None),
    (11674894, 2532591335, 138.39694, 36.49028, '鸟居山口', '鳥居峠', '山口', None, None),
    (11354742, 2517994284, 138.8225, 36.76611, '三国山口', '三国峠', '山口', None, None),
    (11431240, 2385106230, 138.33639, 35.6375, '夜叉神山口', '夜叉神峠', '山口', None, None),
    (11602524, 1379653554, 138.77994, 35.61294, '笹子山口', '笹子峠', '山口', None, None),
    (7903283, 1897504325, 138.303, 34.9333, '宇津之谷山口', '宇津ノ谷峠', '山口', None, None),
    (10888140, 2506494791, 136.81669, 36.66175, '俱利伽罗山口', '倶利伽羅峠', '山口', None, None),
    (10868912, 1413058759, 136.45846, 35.35897, '不破关', '不破関', '律令关所', 701, 789),
    (11603393, 2448239626, 139.02614, 35.19236, '箱根关所', '箱根関所', '江户关所', 1619, 1869),
    (212946, 2567935000, 11.50653, 47.00707, '布伦纳山口', 'Brenner Pass', '山口', None, None),
    (623424, 2558541294, 7.17041, 45.86905, '大圣伯纳德山口', 'Great St Bernard Pass', '山口', None, None),
    (25233, 2574514021, 8.56167, 46.55917, '圣哥达山口', 'Gotthard Pass', '山口', None, None),
    (13411496, 2487709832, 6.90090, 45.26016, '塞尼山口', 'Mont Cenis Pass', '山口', None, None),
    (471166, 2558540597, 8.03168, 46.25021, '辛普朗山口', 'Simplon Pass', '山口', None, None),
    (1345705, 2573830505, 6.88389, 45.68028, '小圣伯纳德山口', 'Little St Bernard Pass', '山口', None, None),
    (194450, 2580532686, 22.53667, 38.79556, '温泉关', 'Thermopylae', '山口', None, None),
    (63600, 2464403236, 15.83, 47.63306, '塞默林山口', 'Semmering Pass', '山口', None, None),
    (1305618, 2514910464, -1.32417, 43.01972, '龙塞斯瓦列斯山口', 'Roncevaux Pass', '山口', None, None),
    (1333807, 2581967064, 25.31667, 42.76667, '希普卡山口', 'Shipka Pass', '山口', None, None),
    (289898, 2575587030, 9.72778, 46.47222, '尤利尔山口', 'Julier Pass', '山口', None, None),
    (629324, 2558541325, 9.17110, 46.49710, '圣贝纳迪诺山口', 'San Bernardino Pass', '山口', None, None),
    (1334855, 2575134097, 10.454, 46.53, '斯泰尔维奥山口', 'Stelvio Pass', '山口', None, None),
)
KINDS = ('city', 'administration', 'landform', 'lake', 'sea', 'strait', 'river', 'pass', 'port')
SCALE = 100_000


def read(layer, fetch):
    filename = f'ne_10m_{layer}.geojson'
    dest = CACHE / 'gis-cache/geo616' / filename
    candidates = [dest, CACHE / 'hotpack-v6-src' / filename]
    if layer == 'admin_1_states_provinces':
        candidates.append(CACHE / 'gis-cache/ne_10m_admin_1.geojson')
    for path in candidates:
        if path.exists():
            body = path.read_bytes()
            if hashlib.sha256(body).hexdigest() == SOURCES[layer]:
                break
    else:
        if not fetch:
            raise ValueError(f'No matching source for {filename}. Use --fetch.')
        with urllib.request.urlopen(BASE + filename, timeout=180) as response:
            body = response.read()
        if hashlib.sha256(body).hexdigest() != SOURCES[layer]:
            raise ValueError(f'Unexpected source for {filename}')
        dest.parent.mkdir(exist_ok=True, parents=True)
        dest.write_bytes(body)
    for feature in json.loads(body)['features']:
        geom = shape(feature['geometry'])
        if not geom.is_empty:
            yield {k.lower(): v for k, v in feature['properties'].items()}, geom


def fixed(x, y):
    if not (-180 <= x <= 180 and -90 <= y <= 90):
        raise ValueError(f'Invalid coordinates {x}, {y}')
    return round(x * SCALE), round(y * SCALE)


def verify_passes():
    """Check each point against the cited, immutable Wikidata revision."""
    import time
    for key, rev, lon, lat, name, *_ in PASSES:
        item = f'Q{key}'
        url = f'https://www.wikidata.org/wiki/Special:EntityData/{item}.json?revision={rev}'
        request = urllib.request.Request(url, headers={
            'User-Agent': 'LieguojiGazetteer/1.0 (https://github.com/Ethanhui6/lieguoji-web) Python-urllib'
        })
        for attempt in range(3):
            try:
                with urllib.request.urlopen(request, timeout=30) as response:
                    entity = json.load(response)['entities'][item]
                break
            except OSError:
                if attempt == 2:
                    raise
                time.sleep(2 ** attempt)
        points = [claim['mainsnak']['datavalue']['value'] for claim in entity['claims']['P625']
                  if claim['rank'] != 'deprecated']
        if (entity['lastrevid'] != rev or len(points) != 1 or not points[0]['globe'].endswith('/Q2') or
                fixed(points[0]['longitude'], points[0]['latitude']) != fixed(lon, lat)):
            raise ValueError(f'Check {name}: {url}')
        print(name, item, rev, flush=True)


def paths_for(parts):
    lines = []
    for part in parts:
        if part.geom_type == 'LineString':
            lines.append(part.simplify(0.002))
        elif part.geom_type == 'Polygon':
            poly = part.simplify(0.012)
            lines.extend([poly.exterior, *poly.interiors])
    paths = [[fixed(*xy) for xy in line.coords] for line in lines if not line.is_empty]
    # Two polar label envelopes close at the pole across the whole map.
    # Keep their names, but never stroke a line across the wrap seam.
    if any(abs(a[0] - b[0]) > 180 * SCALE for path in paths for a, b in zip(path, path[1:])):
        return []
    return paths


def compile_places(fetch):
    admins = list(read('admin_1_states_provinces', fetch))
    tree = geo.STRtree([g for _, g in admins])
    seen = set()
    same_name = defaultdict(list)
    dropped = Counter()
    records = []

    def add(a, kind, category, point, paths=(), name=None, aliases=()):
        name = (name or a.get('name_zh') or '').strip()
        if not re.search('[\u3400-\u9fff]', name):
            dropped['no Chinese name'] += 1
            return
        x, y = fixed(point.x, point.y)
        key = int(a['ne_id'])
        # The upstream Chinese label maps Fox Bay to an entire archipelago,
        # Point Hope to the Cape of Good Hope, and a lagoon to Kaliningrad.
        if key in (1159146031, 1159105001, 1159120003, 1159103775, 1159104713):
            dropped['unreliable label or geometry'] += 1
            return
        code = a.get('iso_a2') or ''
        if not re.fullmatch('[A-Z]{2}', code):
            code = ''
        region = ''
        if kind in ('city', 'port', 'pass'):
            matches = [admins[i][0] for i in tree.query(point, predicate='covered_by')]
            valid = [adm for adm in matches if (not code or code == adm.get('iso_a2')) and adm.get('name_zh')]
            if len(valid) == 1:
                region = valid[0]['name_zh']
        # NE IDs can repeat across map fragments. A shared Wikidata item or
        # coincident label coordinate cannot increase the independent total.
        ids = [('ne', key), ('xy', x, y)]
        if re.fullmatch('Q[1-9][0-9]*', a.get('wikidataid') or ''):
            ids.append(('wd', a['wikidataid']))
        if kind == 'city' and (a.get('geonamesid') or 0) > 0:
            ids.append(('gn', a['geonamesid']))
        if kind in ('city', 'administration') and code:
            ids.append(('name', code, name))
        # A second marker for an island group (or its administrative unit)
        # can have a different NE ID. Consolidate nearby homonyms conservatively.
        def close(p):
            lon, lat = p
            dx = abs(point.x - lon)
            dx = min(dx, 360 - dx) * math.cos(math.radians((point.y + lat) / 2))
            return math.hypot(dx, point.y - lat) <= 3.6
        if any(v in seen for v in ids) or any(map(close, same_name[name])):
            dropped['shared ID, name or coordinates'] += 1
            return
        seen.update(ids)
        same_name[name].append((point.x, point.y))
        rank = max(0, min(15, int(a.get('scalerank', 6))))
        names = [name, category, region, code]
        for value in [*aliases, a.get('name'), a.get('name_en')]:
            candidate = ' '.join((value or '').split())
            if candidate and candidate not in names:
                names.append(candidate)
        if any('\t' in n or '\n' in n for n in names):
            raise ValueError(f'Unexpected delimiter {key}')
        fields = '\t'.join(names).encode()
        row = bytearray(struct.pack('<IiiBBHH', key, x, y, rank, KINDS.index(kind), len(fields), len(paths)))
        if key & 0x80000000:
            # Source namespace bit, followed by a signed interval on Wikidata
            # records only. Zero means open on the corresponding side.
            row.extend(struct.pack('<hh', a['start'] or 0, a['end'] or 0))
        row.extend(fields)
        for path in paths:
            row.extend(struct.pack('<H', len(path)))
            for xy in path:
                row.extend(struct.pack('<ii', *xy))
        records.append((rank, key, kind, name, row))

    for a, g in read('populated_places', fetch):
        if a['featurecla'] not in ('Scientific station', 'Meteorological Station'):
            add(a, 'city', '城镇', g)
    for layer, kind in [('geography_regions_elevation_points', 'landform'), ('geography_regions_points', 'landform'),
                        ('lakes', 'lake'), ('geography_marine_polys', 'sea'), ('geography_regions_polys', 'landform')]:
        grouped = defaultdict(list)
        for a, g in read(layer, fetch):
            label = a['featurecla'].lower()
            if label in ('reservoir', 'dragons-be-here', 'river', 'ocean', 'pole', 'continent'):
                continue
            grouped[a['ne_id']].append((a, g))
        for features in grouped.values():
            a, _ = features[0]
            if not a['name_zh']:
                continue
            label = a['featurecla'].lower()
            parts = [p for _, g in features for p in geo.get_parts(g if g.is_valid else geo.make_valid(g))
                     if p.geom_type in ('Polygon', 'Point')]
            if not parts:
                continue
            marker = max(parts, key=lambda part: part.area).representative_point()
            category = CATEGORIES.get(label, {'lake': '湖泊', 'landform': '地貌', 'sea': '海域'}[kind])
            add(a, label if label in ('strait', 'pass') else kind, category, marker, paths_for(parts))
    for a, g in read('ports', fetch):
        if a['ne_id'] in PORTS:
            add(a, 'port', '港口', g, name=PORTS[a['ne_id']])
    rivers = defaultdict(list)
    for a, g in read('rivers_lake_centerlines', fetch):
        if a['featurecla'] == 'River':
            rivers[a['rivernum']].append((a, g))
    for name, ids in RIVERS.items():
        if any(key not in rivers for key in ids):
            raise ValueError(f'River segments missing for {name}')
        features = [item for i in ids for item in rivers[i]]
        aliases = [a['name'] for a, _ in features] + [a['name_en'] for a, _ in features]
        lines = [line for _, g in features for line in geo.get_parts(g)]
        marker = max(lines, key=lambda line: line.length).interpolate(0.5, normalized=True)
        add({'ne_id': ids[0], 'scalerank': min(a['scalerank'] for a, _ in features)}, 'river', '河流',
            marker, paths_for(lines), name, [*RIVER_ALIASES.get(name, ()), *aliases])
    for key, _, lon, lat, name, alias, category, start, end in PASSES:
        add({'ne_id': 0x80000000 | key, 'wikidataid': f'Q{key}', 'name': alias,
             'scalerank': 6, 'start': start, 'end': end},
            'pass', category, geo.Point(lon, lat), name=name)
    for a, g in admins:
        # Store only an orientation point. Historical control is taken from the
        # scenario and the played world, never from a modern administrative ring.
        marker = max(geo.get_parts(g), key=lambda part: part.area).representative_point()
        add(a, 'administration', '现代区划', marker)
    print('Unique records:', len(records), Counter(r[2] for r in records), 'Excluded:', dropped)
    critical = set('西安 北京 东京 长江 黄河 莱茵河 多瑙河 鄱阳湖 贝加尔湖 台湾海峡 马六甲海峡 青藏高原 阿尔卑斯山 秦岭'.split())
    missing = critical - {r[3] for r in records}
    missing.update({p[4] for p in PASSES} - {r[3] for r in records if r[2] == 'pass'})
    if len(records) < 12_000 or missing:
        raise ValueError(f'Gazetteer incomplete: {len(records)} records, missing {missing}')
    payload = struct.pack('<4sI', b'LGP1', len(records)) + b''.join(r[-1] for r in sorted(records))
    return payload + hashlib.sha256(payload).digest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--fetch', action='store_true', help='Fetch missing pinned input files')
    parser.add_argument('--check', action='store_true', help='Compare against the bundled atlas without writing')
    parser.add_argument('--verify-passes', action='store_true', help='Recheck the cited Wikidata revisions online')
    args = parser.parse_args()
    if args.verify_passes:
        verify_passes()
    binary = compile_places(args.fetch)
    if args.check:
        if binary != OUTPUT.read_bytes():
            raise ValueError('The bundled gazetteer differs from a clean build')
    else:
        OUTPUT.parent.mkdir(parents=True, exist_ok=True)
        OUTPUT.write_bytes(binary)
    print(OUTPUT.name, len(binary), 'bytes, SHA-256', hashlib.sha256(binary).hexdigest())


if __name__ == '__main__':
    main()
