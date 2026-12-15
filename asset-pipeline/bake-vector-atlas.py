#!/usr/bin/env python3
"""Build the first two regional vector meshes, independently of the old 20K grid.

Requires Shapely 2.1.2 / GEOS 3.13.1. Example from the repository root:
    python asset-pipeline/bake-vector-atlas.py --output .autopilot/vector-atlas
    python asset-pipeline/bake-vector-atlas.py --audit .autopilot/vector-atlas/capitals.json
Source coordinates stay in longitude/latitude. Administrative IDs are spatial
references only. The historical owner and city name belong to the scenario.
"""
import argparse
from collections import Counter, defaultdict
from hashlib import sha256
import json
from pathlib import Path
import struct

import shapely as geo


REGIONS = {"china": (73, 17.5, 146.5, 54), "huaxia": (95.5, 18, 129, 44.5)}
SCALE = 100_000
SEA, LAKE, LAND = 0, 1, 2
HEADER = struct.Struct("<4sI16s4iII")
POINT = struct.Struct("<ii")
FACE = struct.Struct("<IIII")


def polygons(shape):
    if shape.is_empty:
        return
    if shape.geom_type == "Polygon":
        yield shape
    elif shape.geom_type in ("MultiPolygon", "GeometryCollection"):
        for child in shape.geoms:
            yield from polygons(child)


def read_features(path):
    for feature in json.loads(path.read_bytes())["features"]:
        props = feature["properties"]
        for part in polygons(geo.geometry.shape(feature["geometry"])):
            if part.intersects(STUDY_AREA):
                valid = part if part.is_valid else geo.make_valid(part)
                for polygon in polygons(valid):
                    yield props, geo.set_precision(polygon, 1 / SCALE)


STUDY_AREA = geo.box(*REGIONS["china"])


def load_sources(root):
    hydro = root / "hotpack-v6-src"
    def mask(name):
        return geo.union_all([shape.intersection(STUDY_AREA)
                              for _, shape in read_features(hydro / name)])
    land = mask("ne_10m_land.geojson")
    lakes = mask("ne_10m_lakes.geojson").intersection(land)
    units = defaultdict(list)
    for props, shape in read_features(root / "gis-cache" / "cn_prefectures.json"):
        if props.get("level") not in ("city", "district", "province"):
            continue
        code = props["parent"]["adcode"] if props["level"] == "district" else props["adcode"]
        units[int(code)].append(shape)
    return land, lakes, {code: geo.union_all(parts) for code, parts in sorted(units.items())}


def faces_for_box(bounds, land, lakes, units):
    """Node coast, holes, and every shared administrative border together.

    Retain raw shoreline vertices. Coverage simplification at 0.012 degrees
    changed the 1946 Hong Kong classification and the Xiamen shore candidate.
    """
    frame = geo.set_precision(geo.box(*bounds), 1 / SCALE)
    land = land.intersection(frame)
    lakes = lakes.intersection(frame)
    lines = [frame.boundary, land.boundary, lakes.boundary]
    codes = list(units)
    index = geo.STRtree(list(units.values()))
    # Node the linework once. Clipping each district separately against all
    # islands and lakes would repeat the same expensive overlay hundreds of times.
    borders = [units[codes[i]].boundary.intersection(frame)
               for i in sorted(index.query(frame, predicate="intersects"))]
    if borders:
        lines.append(geo.union_all(borders, grid_size=1 / SCALE).intersection(land.difference(lakes)))
    noded = geo.union_all(lines, grid_size=1 / SCALE)
    cells = geo.get_parts(geo.polygonize(geo.get_parts(noded)))
    geo.prepare(land)
    geo.prepare(lakes)
    tags = []
    for cell in cells:
        p = cell.representative_point()
        if not land.covers(p):
            tags.append(SEA)
        elif lakes.covers(p):
            tags.append(LAKE)
        else:
            hits = index.query(p, predicate="within")
            tags.append(min((codes[i] for i in hits), default=LAND))
    if not geo.coverage_is_valid(cells):
        raise ValueError("Input lines produced overlapping polygons")
    for cell, tag in zip(cells, tags):
        for tri in geo.get_parts(geo.constrained_delaunay_triangles(cell)):
            yield [tuple(round(v * SCALE) for v in xy) for xy in tri.exterior.coords[:-1]], tag


def encode(region, bounds, faces):
    """LGVT v1. Fixed-point coordinates, CCW triangles and a trailing SHA-256."""
    limits = tuple(round(v * SCALE) for v in bounds)
    xmin, ymin, xmax, ymax = limits
    vertices = sorted({xy for ring, _ in faces for xy in ring})
    ids = {v: i for i, v in enumerate(vertices)}
    records = []
    edges = set()
    area2 = 0
    for ring, tag in faces:
        a, b, c = ring
        cross = (b[0]-a[0])*(c[1]-a[1]) - (b[1]-a[1])*(c[0]-a[0])
        if not cross:
            raise ValueError("Degenerate triangle")
        area2 += abs(cross)
        v = [ids[xy] for xy in (ring if cross > 0 else reversed(ring))]
        start = v.index(min(v))
        v = v[start:] + v[:start]
        records.append((*v, tag))
        for x, y in zip(v, v[1:] + v[:1]):
            if (x, y) in edges:
                raise ValueError("Duplicated directed edge")
            edges.add((x, y))
    for x, y in edges:
        if (y, x) not in edges:
            a, b = vertices[x], vertices[y]
            if not ((a[0] == b[0] and a[0] in (xmin, xmax)) or
                    (a[1] == b[1] and a[1] in (ymin, ymax))):
                raise ValueError(f"Unmatched internal edge {a} -> {b}")
    if area2 != 2 * (xmax - xmin) * (ymax - ymin):
        raise ValueError("Mesh does not cover the exact frame")
    body = bytearray(HEADER.pack(b"LGVT", 1, region.encode("ascii"), *limits,
                                 len(vertices), len(records)))
    for v in vertices:
        body += POINT.pack(*v)
    for record in sorted(records):
        body += FACE.pack(*record)
    checksum = sha256(body).digest()
    return body + checksum, len(vertices), checksum.hex()


def audit_capitals(path, land, lakes, units):
    """Compare the Swift probe with source geometry before clipping or meshing."""
    rows = json.loads(path.read_bytes())
    if not rows or set(r["region"] for r in rows) != set(REGIONS):
        raise ValueError("Expected capital records from both regional maps")
    geo.prepare(land)
    geo.prepare(lakes)
    checks = {"厦门": 350200, "澳门": 820000, "香港": 810000}
    dry_count = candidates = 0
    for r in rows:
        p = geo.Point(r["lon"], r["lat"])
        dry = land.covers(p) and not lakes.covers(p)
        if dry != r["land"]:
            raise ValueError(f"Land mismatch: {r['scenario']} {r['city']}")
        dry_count += int(dry)
        if "candidate" not in r:
            continue
        lon, lat, km = r["candidate"]
        q = geo.Point(lon, lat)
        code = checks.get(r["city"])
        if (dry or not 0 < km <= 1 or not land.covers(q) or lakes.covers(q)
                or (code is not None and not units[code].covers(q))):
            raise ValueError(f"Invalid candidate: {r['scenario']} {r['city']}")
        candidates += 1
    print("Matches", len(rows), "original land", dry_count, "candidate land", candidates,
          "unresolved", len(rows) - dry_count - candidates)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=Path(__file__).resolve().parents[1] / ".autopilot")
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--output", type=Path)
    mode.add_argument("--audit", type=Path, help="JSON report produced by VectorAtlasProbe")
    parser.add_argument("--region", choices=REGIONS, action="append")
    args = parser.parse_args()
    inputs = load_sources(args.source)
    print("Loaded coast, lakes and", len(inputs[2]), "administrative units", flush=True)
    if args.audit:
        audit_capitals(args.audit, *inputs)
        return
    args.output.mkdir(parents=True, exist_ok=True)
    for region in args.region or REGIONS:
        bounds = REGIONS[region]
        triangles = list(faces_for_box(bounds, *inputs))
        blob, vertices, digest = encode(region, bounds, triangles)
        counts = Counter(tag for _, tag in triangles)
        print(region, "vertices", vertices, "faces", len(triangles), "sea", counts[SEA],
              "lake", counts[LAKE], "districts", sum(t > LAND for t in counts),
              "bytes", len(blob), "sha256", digest, flush=True)
        (args.output / f"{region}.lgvt").write_bytes(blob)


if __name__ == "__main__":
    main()
