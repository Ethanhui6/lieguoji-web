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
PILOT_SOURCES = (
    ("09_cathedral/budget-6000.glb", "babf31f1e727ee9b9f3cd3fcf3f4de0e0352cf4a78ec2d568d66ea369004201d"),
    ("10_mosque/budget-6000.glb", "d016fba2ada16fc5d9f1282b132b064e1fbbf17ec2196a4ec10fbcc55168d228"),
    ("11_temple/budget-6000.glb", "e7d6f21d776c8167aceaf380c3d021f92012fc7cc0b3b6615bd8fdf0561f7577"),
)
# Phase 2 Batch A offline Blender 4.5.17 LTS sculpted capitals (0 Tripo credits) with per-face palettes.
PHASE2_A_SOURCES = (
    ("12_tenshu/budget-6000.glb", "4821400774373f850709440dc4445ed7a6e2dbdf77965ed5b2079e260a0cad40",
     "12_tenshu/palette-6000.json", "1bf9ee46a26c3bdf0d9ce18879981deab908e09a14e05024cf607fac94015fb2"),
    ("13_geunjeongjeon/budget-6000.glb", "684dbc3a9ae94264d4df2344db6bd7cd061cace2be0b2f2b348c4ed0bf8197ee",
     "13_geunjeongjeon/palette-6000.json", "b78c793c2484b03ec9cc038cce6a33efbc5ac8b9016d08062a99a551f973cbb5"),
    ("14_shikhara/budget-6000.glb", "afd0f423a85c9030b58ffcfc0b2269abb3908f859d6e9ba95e2a83ac3f7b0c4b",
     "14_shikhara/palette-6000.json", "52c35b20b532ce30b6ffb3c933c510e9f705f1d36bfc9cd074ccb6b55ba02f3f"),
    ("15_angkor/budget-6000.glb", "ada8dbbe87ac05082dc4cceea66ab60e1cb70d9577bf4d3b43aba18f30afd6fe",
     "15_angkor/palette-6000.json", "d1030f03763a98890e21f56c1d11eb7ac3380f664229b7959428e9dd1a886c74"),
    ("16_nordic_hall/budget-6000.glb", "d0be7a3c22e8b12383cccacfad3d1732aae0912bca2d77161e5c78af35e56fba",
     "16_nordic_hall/palette-6000.json", "d7ac4142cc9ac5da11f672a6956b734450a7914e7c244bc5372a50143430f31c"),
    ("17_ordu_palace/budget-6000.glb", "06eaa96dce09b4661433f862e4ed828322c80e47eaaefa6e51cfd5803fae57ff",
     "17_ordu_palace/palette-6000.json", "03316363f9ad0592d89f18e049faa140a653f44f3dfef5c2a8ebe9a60b3eac36"),
)
# Phase 2 Batch B offline Blender 4.5.17 LTS sculpted capitals (0 Tripo credits) with per-face palettes.
PHASE2_B_SOURCES = (
    ("18_potala/budget-6000.glb", "0b7bac6235d52059dc77fcc2e28bba8a48570f3eb0c18a7f527cb6e5e117515f",
     "18_potala/palette-6000.json", "077d7da9c1798a0e1c077aa6cf592889259bd2c31bce05c0b36e90bba728ef14"),
    ("19_andes_sun/budget-6000.glb", "8302f08ad4b3d816b9b44396d88551fc817d957caa68072de48a72e936d22944",
     "19_andes_sun/palette-6000.json", "d71ceb444a9e21fcecb0af694f16ce2dce76609d9eee04d2aec98baeb31dcb73"),
    ("20_teocalli/budget-6000.glb", "2cf0f2b8dc60533bbf0dadcde8e20a921e569069399f9b138ea0f48b741799cd",
     "20_teocalli/palette-6000.json", "a7db5bf18caa37a25a5e3e08abddf29a5dec520324d46a5fea88b62bae07c708"),
)
# Phase 3 Batch A offline Blender 4.5.17 LTS sculpted capitals (LGM2 smooth normals, 0 Tripo credits).
PHASE3_A_SOURCES = (
    ("21_imperial_hall/budget-6000.glb", "0279211ac5aa15dde3cf7efbe06638b11adb92bb768c8f92cb3a0284650d50ea",
     "21_imperial_hall/palette-6000.json", "13dc6ee198d29a0ce3c76827a8af97e417378815bbdc0713c748afb008b6c608"),
    ("22_onion_cathedral/budget-6000.glb", "2abd3c580c6bcc690a0d4a1395c9c7450fd6dcdb653f1a706ccf51842abe04b5",
     "22_onion_cathedral/palette-6000.json", "7d2b38e0d9ffe43c5f8f6280664ae2a8b83fbb4240673f881a3a2a2f926423fd"),
)
HEADER = struct.Struct("<4sIII")
VERTEX = struct.Struct("<8f")  # PalaceMesh.Vertex: site (xyz, lamp), paint (rgb, -dye)
NORMAL_GLOSS = struct.Struct("<4b")  # LGM2 packed snorm8x3 smooth normal + unorm7 gloss [0, 127]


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
# Pilot capital architectural pigments (matching CapitalWestern/Islamic/Classical).
LIMESTONE = (0.835, 0.79, 0.70)
ASHLAR = (0.715, 0.67, 0.59)
SLATE = (0.285, 0.34, 0.42)
CREAM_STONE = (0.915, 0.85, 0.72)
SANDSTONE = (0.80, 0.69, 0.52)
TURQUOISE = (0.15, 0.60, 0.64)
LAPIS = (0.17, 0.36, 0.64)
MARBLE = (0.925, 0.895, 0.835)
TRAVERTINE = (0.825, 0.765, 0.655)
TERRACOTTA = (0.745, 0.375, 0.24)
AZURE = (0.24, 0.44, 0.64)


def pigment(kind, centre, normal=(0.0, 0.0, 1.0)):
    x, y, z = centre
    nz = normal[2]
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
    if kind == 3:
        if z < 0.061:
            return STONE, 0
        if y > 0.27:
            return (0.725, 0.49, 0.255), 0
        if z > 0.793 and y < 0.255:
            return TILE, 0
        return TIMBER, 0
    if kind == 4:
        # 09_cathedral: French Gothic limestone, blue-slate spires & pitched roofs, gilded tips.
        if z > 1.045 or (z > 0.795 and y < 0.12 and abs(x) < 0.07):
            return BRASS, 0
        if z > 0.79 and y > 0.24:
            return SLATE, 0
        if z > 0.685 and y < 0.24:
            return SLATE, 0
        if z > 0.45 and nz > 0.42 and y < 0.34:
            return SLATE, 0
        if z < 0.075:
            return ASHLAR, 0
        return LIMESTONE, 0
    if kind == 5:
        # 10_mosque: warm cream sandstone, glazed turquoise domes, lapis pishtaq & drum, brass finials.
        if (abs(x) < 0.08 and z >= 0.735) or (abs(x) > 0.34 and z >= 0.80):
            return BRASS, 0
        if abs(x) > 0.34 and (0.42 < z < 0.465 or 0.62 < z < 0.665):
            return BRASS, 0
        if abs(x) > 0.34 and z >= 0.68:
            return TURQUOISE, 0
        if abs(x) < 0.30 and -0.31 < y < 0.19 and z > 0.46:
            return TURQUOISE, 0
        if abs(x) < 0.27 and -0.29 < y < 0.17 and 0.39 < z <= 0.46:
            return LAPIS, 0
        if abs(x) < 0.36 and y < 0.24 and 0.26 < z <= 0.44 and nz > 0.28:
            return TURQUOISE, 0
        if abs(x) < 0.145 and y > 0.22 and 0.06 <= z < 0.395:
            return LAPIS, 0
        if z < 0.065:
            return SANDSTONE, 0
        return CREAM_STONE, 0
    # kind == 6: 11_temple: Pentelic marble columns/pediments, terracotta roof slopes, azure frieze, bronze ridge.
    if z > 0.702:
        return BRASS, 0
    if z > 0.552 and nz > 0.28 and abs(y) < 0.505:
        return TERRACOTTA, 0
    if 0.49 < z < 0.53 and abs(nz) < 0.45 and (abs(x) > 0.35 or abs(y) > 0.44):
        return AZURE, 0
    if z < 0.085:
        return TRAVERTINE, 0
    if 0.085 <= z < 0.46 and abs(x) < 0.27 and abs(y) < 0.37:
        return TRAVERTINE, 0
    return MARBLE, 0


def unit(v):
    length = math.hypot(*v)
    return tuple(c / length for c in v)


def read_palette(path, expected_sha=None):
    raw = path.read_bytes()
    if expected_sha and hashlib.sha256(raw).hexdigest() != expected_sha:
        raise ValueError(f"Unreviewed palette {path}")
    doc = json.loads(raw.decode("utf-8"))
    names = list(doc["materials"].keys())
    rgbs = []
    glossy = set()
    for name in names:
        hx = doc["materials"][name].lstrip("#")
        rgb = (int(hx[0:2], 16) / 255.0, int(hx[2:4], 16) / 255.0, int(hx[4:6], 16) / 255.0)
        rgbs.append(rgb)
        if name in ("slate", "tile", "ridge", "jade", "turq", "gold", "bronze", "lightgold", "blue", "aqua", "iron"):
            glossy.add(rgb)
    return rgbs, doc["triangleMaterials"], glossy


def encode(kind, points, normals, indices, face_palette=None, lgm_format="lgm1"):
    points = fit(kind, [axes(kind, p) for p in points])
    attrs = {}
    packed = []
    sums = []
    pal_rgbs, pal_tris, pal_glossy = face_palette if face_palette is not None else (None, None, set())
    if pal_tris is not None and len(pal_tris) * 3 != len(indices):
        raise ValueError(f"Palette triangle count mismatch for kind {kind}")
    # Weight each surface by area so broad flat walls retain their direction
    # even where many tiny bevels share one vertex. Keep soft detail on cloth.
    for tri_idx, start in enumerate(range(0, len(indices), 3)):
        face = indices[start:start + 3]
        a, b, c = [points[i] for i in face]
        u = [r - l for l, r in zip(a, b)]
        v = [r - l for l, r in zip(a, c)]
        cross = [u[j-2] * v[j-1] - u[j-1] * v[j-2] for j in range(3)]
        centre = [sum(p) / 3 for p in zip(a, b, c)]
        face_normal = unit(cross) if math.hypot(*cross) > 1e-9 else (0.0, 0.0, 1.0)
        if pal_tris is not None:
            material = (pal_rgbs[pal_tris[tri_idx]], 0)
        else:
            material = pigment(kind, centre, face_normal)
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

    max_verts = 6600 if kind >= 7 else 4300
    if len(attrs) > max_verts or len(packed) > 18000:
        raise ValueError(f"Native mesh limit exceeded for kind {kind}: {len(attrs)} verts, {len(packed)} indices")
    magic = b"LGM2" if lgm_format == "lgm2" else b"LGM1"
    out = bytearray(HEADER.pack(magic, kind, len(attrs), len(packed)))
    normal_stream = bytearray() if lgm_format == "lgm2" else None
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
        is_glossy = colour in (IRON, BRASS, TILE, TURQUOISE, LAPIS, SLATE) or colour in pal_glossy
        if is_glossy:
            light += 0.145 * max(0., -0.29 * nx + 0.46 * ny + 0.84 * nz) ** 14
        rgb = [min(1, c * light) for c in colour]
        out.extend(VERTEX.pack(*points[vertex], 0, *rgb, -dye if dye else 0))
        if normal_stream is not None:
            gloss = 108 if is_glossy else (22 if dye else 30)
            q = lambda val: max(-127, min(127, int(round(val * 127.0))))
            normal_stream.extend(NORMAL_GLOSS.pack(q(nx), q(ny), q(nz), gloss))
    if normal_stream is not None:
        out.extend(normal_stream)
    out.extend(struct.pack(f"<{len(packed)}H", *packed))
    return out


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="Reviewed Blender 04_lod directory")
    parser.add_argument("--pilot", type=Path, default=None, help="Optional pilot_capitals/04_lod directory")
    parser.add_argument("--phase2", type=Path, default=None, help="Optional blender_phase2_capitals root directory")
    parser.add_argument("--phase3", type=Path, default=None, help="Optional blender_phase3_units_landmarks root directory")
    parser.add_argument("--format", choices=("lgm1", "lgm2"), default="lgm1", help="Binary mesh format for Phase 1-2 (Phase 3 always uses lgm2)")
    parser.add_argument("--check", action="store_true", help="Compare bytes without writing files")
    args = parser.parse_args()
    products = {}
    for kind, (name, digest) in enumerate(SOURCES):
        output = DEST / (Path(name).parent.name.split("_", 1)[1] + ".lgm")
        products[output] = encode(kind, *read_glb(args.source / name, digest), lgm_format=args.format)
    pilot_dir = args.pilot
    if pilot_dir is None:
        candidate = args.source.parent / "pilot_capitals/04_lod"
        if candidate.is_dir():
            pilot_dir = candidate
    if pilot_dir is not None:
        for offset, (name, digest) in enumerate(PILOT_SOURCES):
            kind = len(SOURCES) + offset
            output = DEST / (Path(name).parent.name.split("_", 1)[1] + ".lgm")
            products[output] = encode(kind, *read_glb(pilot_dir / name, digest), lgm_format=args.format)
    p2_dir = args.phase2
    if p2_dir is None:
        candidate = args.source.parents[1] / "blender_phase2_capitals"
        if candidate.is_dir():
            p2_dir = candidate
    if p2_dir is not None:
        phase2_all = PHASE2_A_SOURCES + PHASE2_B_SOURCES
        for offset, (name, digest, pal_rel, pal_sha) in enumerate(phase2_all):
            kind = len(SOURCES) + len(PILOT_SOURCES) + offset
            output = DEST / (Path(name).parent.name.split("_", 1)[1] + ".lgm")
            pal = read_palette(p2_dir / "02_review" / pal_rel, expected_sha=pal_sha)
            products[output] = encode(kind, *read_glb(p2_dir / "04_lod" / name, digest), face_palette=pal, lgm_format=args.format)
    p3_dir = args.phase3
    if p3_dir is None:
        candidate = args.source.parents[1] / "blender_phase3_units_landmarks"
        if candidate.is_dir():
            p3_dir = candidate
    if p3_dir is not None:
        base_kind = len(SOURCES) + len(PILOT_SOURCES) + len(PHASE2_A_SOURCES) + len(PHASE2_B_SOURCES)
        for offset, (name, digest, pal_rel, pal_sha) in enumerate(PHASE3_A_SOURCES):
            kind = base_kind + offset
            output = DEST / (Path(name).parent.name.split("_", 1)[1] + ".lgm")
            pal = read_palette(p3_dir / "02_review" / pal_rel, expected_sha=pal_sha)
            products[output] = encode(kind, *read_glb(p3_dir / "04_lod" / name, digest), face_palette=pal, lgm_format="lgm2")
    # Leave room in the native budget for scene-specific flags, panes and cargo.
    extra = 450_000 if args.format == "lgm2" else 0
    budget = (4_200_000 if p3_dir is not None else (3_200_000 if p2_dir is not None else (980_000 if pilot_dir is not None else 480_000))) + extra
    if sum(map(len, products.values())) > budget:
        raise ValueError(f"Tabletop study pack exceeds budget ({sum(map(len, products.values()))} > {budget})")
    for output, data in products.items():
        if not args.check:
            output.parent.mkdir(parents=True, exist_ok=True)
            output.write_bytes(data)
        if output.read_bytes() != data:
            raise ValueError(f"Pack mismatch: {output}")
        print(output.name, len(data), hashlib.sha256(data).hexdigest())


if __name__ == "__main__":
    main()
