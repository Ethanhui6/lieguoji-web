#!/usr/bin/env python3
"""Build the shared shoreline layer for historical scenarios.

From the root: python asset-pipeline/bake-regional-coasts.py --fetch
Requires shapely==2.1.2. Source downloads stay outside Git. See
ios-native/Resources/HistoricalAtlas/Coasts/SOURCES.md for provenance.
The much larger LGVT meshes are for simulation topology. LGC1 stores only
the complete geographic contours and river paths needed for map display
and point sampling, with no triangulation or political ownership.
"""
import argparse
from collections import Counter
import hashlib
import io
import json
from pathlib import Path
import struct
import urllib.request
from xml.etree import ElementTree
from zipfile import ZipFile

import shapely as geo
from shapely.affinity import translate

ROOT = Path(__file__).resolve().parents[1]
SCALE = 100_000
# These extents are deliberately independent of the old projected 20K saves.
# East longitudes exceeding 180 denote the continuous, Pacific-centred sheet.
BOUNDS = {
    'china': (73, 15.5, 146.5, 54),
    'huaxia': (95.5, 15.5, 130, 45),
    'japan_detail': (128.2, 29.6, 146.6, 46.2),
    'europe': (-25, 31.5, 55, 72),
    'east_asia_japan': (84, -12, 212, 56),
    'mediterranean': (-11.5, 23, 56, 56),
    'world': (-180, -90, 180, 90),
}
NE = 'https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson/'
INPUTS = {
    'land': ('hotpack-v6-src/ne_10m_land.geojson', NE+'ne_10m_land.geojson',
             '1ac90796408bc6ad6911d69448485d3c4dbf2190370080368a09976e1c9f7416'),
    'lakes': ('hotpack-v6-src/ne_10m_lakes.geojson', NE+'ne_10m_lakes.geojson',
              '2d036f53dedec578001c5c30c2959ee7d4eebc1306900fa4367c49929ec8f2d9'),
    'rivers': ('hotpack-v6-src/ne_10m_rivers_lake_centerlines.geojson', NE+'ne_10m_rivers_lake_centerlines.geojson',
               'bb854a900ecbd3b408df46d5e16e3e0f974ba55993f9d8b5c26e855273c0905a'),
    'jp': ('gis-cache/japan-n03-2026.geojson',
           'https://geo.maderaojen.me/datasets/jp-prefectures/releases/v1/2026-08-04.1/data.geojson',
           'c823cde901bb077cd3f861632bbcdd3676283d9e6f30c76b0d0fab330ebf157e'),
    'jp_lakes': ('gis-cache/W09-05_GML.zip',
                 'https://nlftp.mlit.go.jp/ksj/gml/data/W09/W09-05/W09-05_GML.zip',
                 'e5d0f1bc77427c8c44a855ff361d3b9d94b76fe3c5e31a423ab9abc570950787'),
}


def read_source(root, key, fetch):
    name, url, checksum = INPUTS[key]
    path = root / name
    if path.exists():
        body = path.read_bytes()
    elif fetch:
        with urllib.request.urlopen(url, timeout=100) as response:
            body = response.read()
    else:
        raise FileNotFoundError(f'{path} missing; use --fetch')
    if hashlib.sha256(body).hexdigest() != checksum:
        raise ValueError(f'Unexpected source revision: {name}')
    if not path.exists():
        path.parent.mkdir(exist_ok=True, parents=True)
        path.write_bytes(body)
    return body if key == 'jp_lakes' else json.loads(body)['features']


def japanese_lakes(blob):
    # W09 includes reservoirs. Limit the local layer to named natural lakes.
    names = set('''琵琶湖 諏訪湖 霞ヶ浦 北浦 猪苗代湖 浜名湖 十和田湖（東湖・中湖・西湖）
                   田沢湖 中禅寺湖 支笏湖 洞爺湖 摩周湖 阿寒湖 屈斜路湖 サロマ湖 宍道湖 中海
                   小川原湖 網走湖 能取湖 河口湖 山中湖 精進湖 本栖湖 西湖 芦ノ湖 池田湖 風蓮湖
                   十三湖 東郷池 余呉湖 青木湖 木崎湖 野尻湖'''.split())
    with ZipFile(io.BytesIO(blob)) as archive:
        doc = ElementTree.fromstring(archive.read('W09-05-g.xml'))
    id_key = '{http://www.opengis.net/gml/3.2}id'
    href = '{http://www.w3.org/1999/xlink}href'
    lookup = {item.get(id_key): item for item in doc if item.get(id_key)}

    def ring(boundary):
        link = boundary.find('.//{*}curveMember').attrib[href][1:]
        # Each W09 ring uses one curve, possibly with reversed orientation.
        curve = lookup[link.lstrip('_')]
        data = curve.find('.//{*}posList').text.split()
        coords = [(float(x), float(y)) for y, x in zip(data[::2], data[1::2])]
        return coords[::-1] if link.startswith('_') else coords

    for item in doc.findall('{*}Lake'):
        name = item.findtext('{*}lakeName')
        if name not in names:
            continue
        names.remove(name)
        surface = lookup[item.find('{*}bounds').attrib[href][1:]]
        outer = ring(surface.find('.//{*}exterior'))
        holes = [ring(b) for b in surface.findall('.//{*}interior')]
        yield from flatten(geo.make_valid(geo.Polygon(outer, holes)))
    if names:
        raise ValueError(f'Missing Japanese lakes: {names}')


def flatten(shape, kind='Polygon'):
    if shape.is_empty:
        return
    if shape.geom_type == kind:
        yield shape
    elif shape.geom_type.startswith('Multi') or shape.geom_type == 'GeometryCollection':
        for part in shape.geoms:
            yield from flatten(part, kind)


def polygons(features):
    for f in features:
        shape = geo.geometry.shape(f['geometry'])
        for p in flatten(shape):
            yield from flatten(p if p.is_valid else geo.make_valid(p))


def clip_parts(shapes, bounds, kind='Polygon'):
    west, south, east, north = bounds
    for shift in ([0, 360] if east > 180 else [0]):
        frame = geo.box(west-shift, south, min(180, east-shift), north)
        geo.prepare(frame)
        for shape in shapes:
            if not frame.intersects(shape):
                continue
            cut = shape if frame.covers(shape) else shape.intersection(frame)
            if shift:
                cut = translate(cut, xoff=shift)
            yield from flatten(cut, kind)


def outlines(shape, layer):
    for p in flatten(geo.normalize(shape)):
        yield layer, p.exterior.coords
        for hole in p.interiors:
            yield layer, hole.coords


def regional_paths(key, land, lakes, rivers, japanese, local_lakes):
    bounds = BOUNDS[key]
    pieces = list(clip_parts(land, bounds))
    if key == 'japan_detail':
        # The island chains replace the corresponding NE islands. Never use
        # modern administrative borders as the domains of the 1560 clans.
        old_count = sum(geo.get_num_coordinates(p) for p in pieces)
        detailed = geo.union_all(list(clip_parts(japanese, bounds)))
        geo.prepare(detailed)
        context = [p for p in pieces if not detailed.intersects(p)
                   or p.intersection(detailed).area < p.area * 0.5]
        pieces = context + [detailed]
        high = geo.union_all(local_lakes)
        lakes = [lake for lake in lakes if not high.intersects(lake)] + local_lakes
        print('Japan baseline vertices', old_count, 'prefectures dissolved', geo.get_num_coordinates(detailed), flush=True)
    ground = geo.union_all(pieces)
    wet = geo.union_all(list(clip_parts(lakes, bounds))).intersection(ground)
    yield from outlines(ground, 0)
    yield from outlines(wet, 1)
    for line, rank in rivers:
        for cut in clip_parts([line], bounds, 'LineString'):
            yield 2 + rank, cut.coords


def encode(key, paths):
    buf = bytearray(48)
    limits = [round(x*SCALE) for x in BOUNDS[key]]
    counts = Counter()
    n = 0
    for layer, coords in paths:
        fixed = []
        for lon, lat in coords:
            xy = (round(lon*SCALE), round(lat*SCALE))
            if not fixed or fixed[-1] != xy:
                fixed.append(xy)
        if layer < 2 and fixed[0] == fixed[-1]:
            fixed.pop()
        if len(fixed) < (3 if layer < 2 else 2):
            continue
        # Straight cut edges in lon/lat become curves under projection. In
        # particular, never draw the South Pole closure across Antarctica.
        if layer < 2:
            ring = fixed
            fixed = []
            for i, (x, y) in enumerate(ring):
                fixed.append((x, y))
                u, v = ring[(i+1) % len(ring)]
                if ((x == u and x in limits[::2]) or (y == v and y in limits[1::2])):
                    steps = 1 + max(abs(u-x), abs(v-y)) // 40000
                    for j in range(1, steps):
                        fixed.append((x + (u-x)*j//steps, y + (v-y)*j//steps))
        if any(abs(a[0]-b[0]) > 180*SCALE for a, b in zip(fixed, fixed[1:])):
            # The South Pole closing edge is a boundary of the map, not a route.
            if not (key == 'world' and any(y == -90*SCALE for x, y in fixed)):
                raise ValueError(f'Unexpected longitude jump in {key}')
        buf += struct.pack('<II', layer, len(fixed))
        for xy in fixed:
            buf += struct.pack('<ii', *xy)
        counts[min(layer, 2)] += 1
        n += len(fixed)
    struct.pack_into('<4sI16s4iII', buf, 0, b'LGC1', 1, key.encode(), *limits, sum(counts.values()), n)
    buf += hashlib.sha256(buf).digest()
    return buf, n, dict(counts)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--fetch', action='store_true')
    parser.add_argument('--source', type=Path, default=ROOT/'.autopilot')
    parser.add_argument('--output', type=Path, default=ROOT/'ios-native/Resources/HistoricalAtlas/Coasts')
    parser.add_argument('--region', choices=BOUNDS, action='append')
    args = parser.parse_args()
    keys = args.region or BOUNDS
    # The 10m file includes a dummy polygon at (0,0) for geocoding errors.
    land = list(polygons([f for f in read_source(args.source, 'land', args.fetch)
                          if f['properties']['featurecla'] != 'Null island']))
    # Avoid putting the full modern reservoir inventory into the ancient scenarios.
    lakes = list(polygons([f for f in read_source(args.source, 'lakes', args.fetch)
                           if f['properties']['featurecla'] != 'Reservoir']))
    japanese, local_lakes = [], []
    if 'japan_detail' in keys:
        jp = read_source(args.source, 'jp', args.fetch)
        if len(jp) != 47:
            raise ValueError('Incomplete Japanese source')
        japanese = list(polygons(jp))
        local_lakes = list(japanese_lakes(read_source(args.source, 'jp_lakes', args.fetch)))
    rivers = [(line, int(f['properties']['scalerank']))
              for f in read_source(args.source, 'rivers', args.fetch)
              if f['properties']['featurecla'] == 'River'
              for line in flatten(geo.geometry.shape(f['geometry']), 'LineString')]
    args.output.mkdir(exist_ok=True, parents=True)
    for key in keys:
        blob, n, counts = encode(key, regional_paths(key, land, lakes, rivers, japanese, local_lakes))
        print(key, n, counts, len(blob), hashlib.sha256(blob).hexdigest(), flush=True)
        out = args.output / (key+'.lgc')
        out.with_suffix('.partial').write_bytes(blob)
        out.with_suffix('.partial').replace(out)


if __name__ == '__main__':
    main()
