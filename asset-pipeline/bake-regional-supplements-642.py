#!/usr/bin/env python3
"""Build only the reviewed additions to the 1914 extent. See docs/HISTORY_BOUNDARIES_642.md."""
import argparse
import hashlib
from itertools import combinations
import json
from pathlib import Path
import runpy

base = runpy.run_path(str(Path(__file__).with_name('bake-regional-history.py')))
OUTPUT = base['OUTPUT'].with_name('1914_additions.json')

# The second value checks SUBJECTO in the *source*, not the opening country.
# Separate records for Iceland and the Caucasus describe areas in this dataset.
# The political assignment is based on the historical sources in the notes.
SOURCE_2010_SHA = 'd18dcbe41df5e68ec174e5f3887578142bf70fba72f56e204c9de5a8571ae0f4'
DPRK = "Korea, Democratic People's Republic of"
REVIEWED = {
    'Algeria': ('france', 'France'),
    'Denmark': ('denmark', 'Denmark'),
    'Iceland': ('denmark', 'Iceland'),
    'Georgia': ('russia', 'Georgia'),
    'Armenia': ('russia', 'Armenia'),
    'Azerbaijan': ('russia', 'Azerbaijan'),
}


def make(data):
    original = base['bake'](data)  # Also checks the pinned 1914 input SHA-256.
    additions = []
    seen = set()
    for feature in json.loads(data)['features']:
        props = feature['properties']
        name = props['NAME']
        if name not in REVIEWED:
            continue
        nation, subject = REVIEWED[name]
        if name in seen or props['SUBJECTO'] != subject:
            raise ValueError(f'Source changed for {name}')
        seen.add(name)
        source = base['shape'](feature['geometry'])
        if not source.is_valid:
            raise ValueError(f'Invalid source polygon for {name}')
        pieces = list(base['parts'](source.intersection(base['EXTENSION'])))
        if not pieces or any(not p.is_valid or not base['EXTENSION'].covers(p) for p in pieces):
            raise ValueError(f'Invalid clipping result for {name}')
        for part in pieces:
            additions.append({'nation': nation, 'source': name,
                              'rings': [list(r.coords) for r in (part.exterior, *part.interiors)]})
    if seen != set(REVIEWED):
        raise ValueError('Missing reviewed features')
    additions.sort(key=lambda row: (row['nation'], row['source'], row['rings']))
    combined = original['polygons'] + additions
    shapes = [base['Polygon'](r['rings'][0], r['rings'][1:]) for r in combined]
    if any(a.intersection(b).area > 0 for a, b in combinations(shapes, 2)):
        raise ValueError('Supplement would overlap an existing shape')
    return {**original, 'polygons': additions}


def korean_exclusion(data):
    archive = json.loads(base['verified'](data, SOURCE_2010_SHA, 'world_2010.geojson'))
    matches = [f for f in archive['features'] if f['properties']['NAME'] == DPRK]
    if len(matches) != 1 or matches[0]['properties']['SUBJECTO'] != DPRK:
        raise ValueError('Expected one DPRK feature')
    geometry = base['shape'](matches[0]['geometry'])
    if not geometry.is_valid:
        raise ValueError('Invalid DPRK boundary')
    polygons = [{'nation': 'north_korea', 'source': DPRK,
                 'rings': [list(r.coords) for r in (p.exterior, *p.interiors)]}
                for p in base['parts'](geometry)]
    return {'schema': 1, 'scenario': 'modern_2025', 'year': 2010, 'region': 'world',
            'polygons': polygons}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group()
    source.add_argument('--source', type=Path, default=base['SOURCE'])
    source.add_argument('--fetch', action='store_true', help='Read the same pinned 1914 data as the base layer')
    parser.add_argument('--source-2010', type=Path, default=base['SOURCE'].with_name('world_2010.geojson'))
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args()
    if args.fetch:
        from urllib.request import urlopen
        with urlopen(base['URL'] + 'geojson/world_1914.geojson', timeout=45) as response:
            raw = response.read()
        with urlopen(base['URL'] + 'geojson/world_2010.geojson', timeout=45) as response:
            korea = response.read()
    else:
        raw = args.source.read_bytes()
        korea = args.source_2010.read_bytes()
    store(make(raw), OUTPUT, args.check)
    store(korean_exclusion(korea), OUTPUT.with_name('2010_dprk.json'), args.check)


def store(doc, output, check):
    data = (json.dumps(doc, separators=(',', ':'), allow_nan=False) + '\n').encode('utf8')
    if check:
        if output.read_bytes().replace(b'\r\n', b'\n') != data:
            raise ValueError(f'{output.name} does not match the reviewed sources')
    else:
        output.write_bytes(data)
    print(f'{output.name}: {len(doc["polygons"])} polygons, {len(data)} bytes, SHA-256 {hashlib.sha256(data).hexdigest()}')


if __name__ == '__main__':
    main()
