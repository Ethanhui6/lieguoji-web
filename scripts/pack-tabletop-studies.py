#!/usr/bin/env python3
"""Offline conversion of the four reviewed Tripo + Blender tabletop studies.

python scripts/pack-tabletop-studies.py D:/lgj-art/tripo/04_lod [--check]

Only the small LGM files are bundled. Inputs are the public text-only Tripo
models from the first batch, rebuilt and decimated in Blender 4.5.17. IDs in
the GLB node names and the following hashes identify the exact art pass.
This narrow reader is deliberately restricted to those untextured exports.
"""

import argparse
import hashlib
import json
import math
from pathlib import Path
import struct


DEST = Path(__file__).resolve().parents[1] / "ios-native/Resources/Art/Studies"
SOURCES = (
    ("01_foot/budget-2400.glb", "bccbe624277d224375d6dceedb75f1410ed33836e29ef83277d872a17bcc0a22"),
    ("03_gate/budget-6000.glb", "d83f92122a985629d139d8dfe4f17213ac6fa6bb3aef43fa9140488536433ba4"),
    ("05_dome/budget-6000.glb", "8e1339d6029357dbcf5972602a16d1fb8283a0cbd1d9e36615b2f86a05576bae"),
    ("08_wharf/budget-6000.glb", "f3a23ff2627953a69b180e6cd8e986d4f952428121c3a58c93a4adcbc6b1d7d8"),
)
HEADER = struct.Struct("<4sIII")
VERTEX = struct.Struct("<8f")  # PalaceMesh.Vertex: site (xyz, lamp), paint (rgb, -dye)


def read_glb(path, expected):
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != expected:
        raise ValueError(f"Unreviewed input {path}")
    size = struct.unpack_from("<I", data, 12)[0]
    doc = json.loads(data[20:20 + size])
    payload = memoryview(data)[28 + size:]
    primitive, = doc["meshes"][0]["primitives"]

    def stream(accessor, fmt, kind):
        a = doc["accessors"][accessor]
        view = doc["bufferViews"][a["bufferView"]]
        stride = struct.calcsize(fmt)
        if a["componentType"] != kind or view.get("byteStride", stride) != stride:
            raise ValueError(f"Unexpected accessor in {path}")
        start = view.get("byteOffset", 0) + a.get("byteOffset", 0)
        return struct.iter_unpack(fmt, payload[start:start + stride * a["count"]])

    attrs = primitive["attributes"]
    points = list(stream(attrs["POSITION"], "<3f", 5126))
    normals = list(stream(attrs["NORMAL"], "<3f", 5126))
    indices = [i for i, in stream(primitive["indices"], "<H", 5123)]
    if len(normals) != len(points) or len(indices) % 3 or set(indices) != set(range(len(points))):
        raise ValueError(f"Invalid topology in {path}")
    return points, normals, indices


def axes(kind, xyz):
    # Preserve winding. The soldier marches along +X. The arch, front steps
    # and overhanging cargo beam point along the settlement's +Y instead.
    x, y, z = xyz
    return (x, -z, y) if kind == 0 else (z, x, y)


def fit(kind, points):
    if kind == 0:
        # Uniform transform fitted against FieldMiniatures 0-infantry (442).
        # Height 1.12, midpoint of the two soles (0.036, 0). The original
        # carries a projecting flag, so its bounding-box centre is unsuitable.
        scale = 1.1186331469642965
        shift = (0.07148784518628115, -0.002059445989430081, 0.00011053953163967526)
    else:
        low = [min(v) for v in zip(*points)]
        high = [max(v) for v in zip(*points)]
        scale = 1 / (high[0] - low[0])
        base = ((low[0] + high[0]) / 2, (low[1] + high[1]) / 2, low[2])
        shift = [-b * scale for b in base]
    return [tuple(a * scale + b for a, b in zip(p, shift)) for p in points]


# Pigments follow PalaceMesh and FieldMiniatures. Use triangle regions to
# avoid interpolating skin onto cloth, or stone onto a post across a long face.
TILE = (0.29, 0.382, 0.412)
STONE = (0.71, 0.645, 0.55)
TIMBER = (0.56, 0.315, 0.185)
BRASS = (0.835, 0.63, 0.32)
IRON = (0.34, 0.405, 0.44)
SKIN = (0.875, 0.655, 0.475)


def pigment(kind, centre):
    x, y, z = centre
    if kind == 0:
        h, side = z / 1.12, abs(y) / 1.12
        if h < 0.095:
            return (0.255, 0.205, 0.17), 0
        if (0.838 < h < 0.91 and x > 0.099 and side < 0.038) or (0.385 < h < 0.488 and side > 0.167):
            return SKIN, 0
        if 0.524 < h < 0.559 and side < 0.112:
            return (BRASS if x > 0.16 and side < 0.028 else (0.45, 0.295, 0.175)), 0
        if h > 0.815 or (0.625 < h < 0.79 and side > 0.12) or h < 0.215:
            return IRON, 0
        if 0.559 < h < 0.787 and side < 0.122:
            return (0.47, 0.51, 0.52), 0.19
        return (0.36, 0.425, 0.48), 0.75
    if kind == 1:
        if z < 0.37:
            return STONE, 0
        if z > 0.983:
            return BRASS, 0
        if z >= 0.72 or 0.411 < z < 0.537:
            return TILE, 0
        return TIMBER, 0
    if kind == 2:
        if z > 0.655:
            return BRASS, 0
        if z > 0.545:
            return (0.32, 0.535, 0.49), 0
        # Deep openings are irregular after decimation. Keep masonry neutral:
        # hard-painting whole triangles would extend glass onto the pilasters.
        if z < 0.046:
            return STONE, 0
        return (0.885, 0.825, 0.71), 0
    if z < 0.061:
        return STONE, 0
    if y > 0.27:
        return (0.725, 0.49, 0.255), 0
    if z > 0.793 and y < 0.255:
        return TILE, 0
    return TIMBER, 0


def unit(v):
    length = math.hypot(*v)
    return tuple(c / length for c in v)


def encode(kind, points, normals, indices):
    points = fit(kind, [axes(kind, p) for p in points])
    attrs = {}
    packed = []
    sums = []
    # Weight each surface by area so broad flat walls retain their direction
    # even where many tiny bevels share one vertex. Keep soft detail on cloth.
    for start in range(0, len(indices), 3):
        face = indices[start:start + 3]
        a, b, c = [points[i] for i in face]
        u = [r - l for l, r in zip(a, b)]
        v = [r - l for l, r in zip(a, c)]
        cross = [u[j-2] * v[j-1] - u[j-1] * v[j-2] for j in range(3)]
        centre = [sum(p) / 3 for p in zip(a, b, c)]
        material = pigment(kind, centre)
        plane = 0
        if kind == 1 and centre[2] < 0.37:
            # Separate the gate piers' corner normals into the six wall planes.
            axis = max(range(3), key=lambda j: abs(cross[j]))
            plane = (axis + 1) * (1 if cross[axis] > 0 else -1)
        for vertex in face:
            key = (vertex, material, plane)
            slot = attrs.setdefault(key, len(attrs))
            if slot == len(sums):
                sums.append([0., 0., 0.])
            packed.append(slot)
            for j in range(3):
                sums[slot][j] += cross[j]

    if len(attrs) > 4300 or len(packed) > 18000:
        raise ValueError(f"Native mesh limit exceeded for kind {kind}")
    out = bytearray(HEADER.pack(b"LGM1", kind, len(attrs), len(packed)))
    for (vertex, (colour, dye), _), slot in attrs.items():
        imported = axes(kind, normals[vertex])
        surface = unit(sums[slot])
        mix = 0.35 if kind == 0 else 0.87
        nx, ny, nz = unit([a * (1 - mix) + b * mix for a, b in zip(imported, surface)])
        # Warm, indirect fill in shadows, restrained glints on bronze and iron.
        key_light = -0.46 * nx - 0.28 * ny + 0.84 * nz
        light = 0.80 + 0.19 * key_light + 0.116 * max(0., key_light)
        if colour == SKIN:
            light = 0.89 + 0.19 * ny + 0.13 * nz + 0.07 * nx
        if colour in (IRON, BRASS, TILE):
            light += 0.145 * max(0., -0.29 * nx + 0.46 * ny + 0.84 * nz) ** 14
        rgb = [min(1, c * light) for c in colour]
        out.extend(VERTEX.pack(*points[vertex], 0, *rgb, -dye if dye else 0))
    out.extend(struct.pack(f"<{len(packed)}H", *packed))
    return out


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="Reviewed Blender 04_lod directory")
    parser.add_argument("--check", action="store_true", help="Compare bytes without writing files")
    args = parser.parse_args()
    products = {}
    for kind, (name, digest) in enumerate(SOURCES):
        output = DEST / (Path(name).parent.name.split("_", 1)[1] + ".lgm")
        products[output] = encode(kind, *read_glb(args.source / name, digest))
    # Leave room in the native budget for scene-specific flags, panes and cargo.
    if sum(map(len, products.values())) > 480_000:
        raise ValueError("Tabletop study pack exceeds budget")
    for output, data in products.items():
        if not args.check:
            output.parent.mkdir(parents=True, exist_ok=True)
            output.write_bytes(data)
        if output.read_bytes() != data:
            raise ValueError(f"Pack mismatch: {output}")
        print(output.name, len(data), hashlib.sha256(data).hexdigest())


if __name__ == "__main__":
    main()
