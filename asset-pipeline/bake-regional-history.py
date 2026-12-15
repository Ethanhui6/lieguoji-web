#!/usr/bin/env python3
"""Clip the 1914 Europe supplement, never the 20K map's existing footprint.

Requires Shapely 2.1.2. See HistoricalAtlas/History/SOURCES.md for the
source, licence, scope and reproduction commands. No download by default.
"""
import argparse
from collections import Counter
import hashlib
from itertools import combinations
import json
from pathlib import Path
import urllib.request

from shapely.geometry import Polygon, box, shape
from shapely.geometry.polygon import orient

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / '.autopilot/hotpack-v6-src/world_1914.geojson'
OUTPUT = ROOT / 'ios-native/Resources/HistoricalAtlas/History/1914.json'
REVISION = '1c2afdafb5f63dcb6761cbda57011aa6eab2e41a'
URL = f'https://raw.githubusercontent.com/aourednik/historical-basemaps/{REVISION}/'
SOURCE_SHA = '5adf01da9a7c25c97d89236a90abe7c79ebe04f9dfe01f0cb975775172ad0caf'
LICENSE_SHA = '8ceb4b9ee5adedde47b31e975c1d90c73ad27b6b165a1dcd80c7c545eb65b903'

# Match RegionalProjection(.europe) and HistoricalRegion.europe, respectively.
FRAME = box(-25, 31.5, 55, 72)
LEGACY = box(-11.5, 34.5, 46.5, 67.5)
EXTENSION = FRAME.difference(LEGACY)
# Match NAME exactly. In particular, SUBJECTO alone would also include Sakhalin.
OWNERS = {
    'Russian Empire': 'russia',
    'Grand Duchy of Finland': 'russia',
    'Norway': 'norway',
    'Sweden': 'sweden',
    'Ottoman Empire': 'ottoman',
}


def verified(data, expected, name):
    actual = hashlib.sha256(data).hexdigest()
    if actual != expected:
        raise ValueError(f'{name} SHA-256 mismatch: {actual}')
    return data


def parts(geom):
    if geom.is_empty:
        return
    if geom.geom_type == 'Polygon':
        yield orient(geom.normalize(), sign=1.0)
    elif geom.geom_type in ('MultiPolygon', 'GeometryCollection'):
        for item in geom.geoms:
            yield from parts(item)
    elif geom.area:
        raise ValueError(f'Unexpected clipped geometry: {geom.geom_type}')


def bake(data):
    doc = json.loads(verified(data, SOURCE_SHA, 'world_1914.geojson'))
    seen = Counter()
    polygons = []
    for feature in doc['features']:
        name = feature['properties']['NAME']
        if name not in OWNERS:
            continue
        seen[name] += 1
        original = shape(feature['geometry'])
        if not original.is_valid:
            raise ValueError(f'Invalid source boundary for {name}')
        clip = original.intersection(EXTENSION)
        pieces = list(parts(clip))
        if not pieces or any(not p.is_valid or not EXTENSION.covers(p) for p in pieces):
            raise ValueError(f'Invalid or missing extension for {name}')
        for p in pieces:
            rings = [list(r.coords) for r in (p.exterior, *p.interiors)]
            polygons.append({'nation': OWNERS[name], 'rings': rings})
    expected = Counter(OWNERS.keys())
    expected['Russian Empire'] = 2
    if seen != expected:
        raise ValueError(f'Unexpected set of source features: {seen}')
    polygons.sort(key=lambda p: (p['nation'], p['rings']))
    # Fail on conflicting areas instead of resolving them by file order.
    decoded = [Polygon(p['rings'][0], p['rings'][1:]) for p in polygons]
    if any(a.intersection(b).area > 0 for a, b in combinations(decoded, 2)):
        raise ValueError('Overlapping territories in the supplement')
    return {'schema': 1, 'scenario': 'ww1_1914', 'year': 1914, 'region': 'europe',
            'polygons': polygons}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group()
    source.add_argument('--source', type=Path, default=SOURCE, help='Local world_1914.geojson')
    source.add_argument('--fetch', action='store_true', help='Read the pinned upstream in memory')
    parser.add_argument('--check', action='store_true', help='Compare with the packaged JSON without writing')
    args = parser.parse_args()
    if args.fetch:
        with urllib.request.urlopen(URL + 'LICENSE', timeout=45) as response:
            verified(response.read(), LICENSE_SHA, 'GPL-3.0')
        with urllib.request.urlopen(URL + 'geojson/world_1914.geojson', timeout=45) as response:
            data = response.read()
    else:
        data = args.source.read_bytes()
    doc = bake(data)
    blob = (json.dumps(doc, separators=(',', ':'), allow_nan=False) + '\n').encode('utf-8')
    if args.check:
        notes = OUTPUT.with_name('SOURCES.md').read_bytes().replace(b'\r\n', b'\n')
        licence = notes.partition(b'```text\n')[2].partition(b'```\n')[0]
        verified(licence, LICENSE_SHA, 'Bundled GPL-3.0')
        if OUTPUT.read_bytes().replace(b'\r\n', b'\n') != blob:
            raise ValueError('1914.json differs from the verified source')
    else:
        OUTPUT.parent.mkdir(parents=True, exist_ok=True)
        OUTPUT.write_bytes(blob)
    print(f'ww1_1914: {len(doc["polygons"])} polygons, {len(blob)} bytes, SHA-256 {hashlib.sha256(blob).hexdigest()}')


if __name__ == '__main__':
    main()
