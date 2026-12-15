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
# Phase 3 Batch B offline Blender 4.5.17 LTS sculpted ancient land miniatures (+X heading, dye channel, LGM2).
PHASE3_B_UNIT_SOURCES = (
    ("23_heavy_cavalry/budget-2400.glb", "7ec7e541453a243532b6f0bd28121b4f85db21171ae5eb37cc367a10ea422ae7",
     "23_heavy_cavalry/palette-2400.json", "e4f5f6cde414ad1a1994d2e64c4085e5e0d0f0e434d8a351166b9de2d7b96ce4"),
    ("24_horse_archer/budget-2400.glb", "2ba0403217f5590b62dcf3ec9eeb6f4f49d333dca5ba685665482c56b35d301f",
     "24_horse_archer/palette-2400.json", "79cee00597b416a3e7225873d3de934d01b240591c6457f2eb08a6f597616ef6"),
    ("25_west_foot/budget-2400.glb", "68155de2c16fb754bbba9b27b5385fd3e3e9db36c43f835bf0619c352ec93da6",
     "25_west_foot/palette-2400.json", "40196275bf19e69ee622d5a70b8610d702dff3a2218fe45dca79d33fa2d34123"),
    ("26_islamic_foot/budget-2400.glb", "7392fd275dc3175efae59d2beda16d7323eae7bda5943ab0b0a4d4c46e6a7078",
     "26_islamic_foot/palette-2400.json", "769434f35c3d5e348130fc1efd0eb23aaa0a1d8af85b347324087a3455667723"),
)
# Phase 3 Batch C offline Blender 4.5.17 LTS sculpted warships & modern armor (+X heading, dye channel, LGM2).
PHASE3_C_UNIT_SOURCES = (
    ("27_junk_warship/budget-3000.glb", "63bc2ca462dd50d402713a2ba08414e40220183a3b3b4905bf4d21d609a2967f",
     "27_junk_warship/palette-3000.json", "f859e72a69ba8ead844615e134789d5f6331ef17474a1a31ee32315dd964bf90"),
    ("28_galleon/budget-3000.glb", "f319b805f8287ca797a3014057e3b92330b45757fb4e9dcaccd565290eace00c",
     "28_galleon/palette-3000.json", "207c80ac665abec8979c4692fd3024ac77167ed39ec335ee18b9854ba0c90b82"),
    ("29_tank/budget-2400.glb", "6b7c179e7fb633c60259a974e0e3abf961369a9637c641c497a70a7ec8a36269",
     "29_tank/palette-2400.json", "77a05d4aac68c644cc6d45b0b54da8bf84db1c9edd1e0ab586f41efed147a69c"),
    ("30_battleship/budget-3000.glb", "1634269308c1bc09b06ee295e8b611fdc99a5e222e0ec4e2765d20daef35f3ff",
     "30_battleship/palette-3000.json", "d30138644a4cf8a0ebc0cc578d76d2baa589caab0806a5ddb11cd2fff14c3807"),
)
# Phase 3 Batch D offline Blender 4.5.17 LTS sculpted town landmarks (LGM2 smooth normals, 0 Tripo credits).
PHASE3_D_LANDMARK_SOURCES = (
    ("31_mountain_fort/budget-4200.glb", "88aaf7355dee6bfef65cdbc91976df1ae5650db1d39d436861ee354351c5c0a2",
     "31_mountain_fort/palette-4200.json", "a885204bdff8d9a0c19794b80b895083978f7652aea58f34d160d71937edc741"),
    ("32_clock_tower/budget-4200.glb", "57f0ce98924d189da19c7d9c0771e183484154195327547f64280ea10b32fc00",
     "32_clock_tower/palette-4200.json", "f3bd1a8b50ffebe29d669bd935869d068a54e192c0d9ca2b962c68afb21b3e0a"),
)
# Phase 4 Batch E offline Blender 4.5.17 LTS sculpted ancient units (+X heading, dye channel, LGM2, 0 Tripo credits).
PHASE4_E_UNIT_SOURCES = (
    ("33_samurai/budget-2400.glb", "96394692c3e0952043376312e85900081d601387dc813fcb9e5c266ec6b98a37",
     "33_samurai/palette-2400.json", "ba8653fd8973e052f324c4bcdaa0db68ebc2e2d6cf151098fe3f2999f29658a3"),
    ("34_archer/budget-2400.glb", "dc3cf22f6f359bf1aea4bec22bca628cffb2d8a16e21773fd91e755ab3d8535b",
     "34_archer/palette-2400.json", "8a0b0a6e1d66221c43af9987a220305fdd87145895b4ac370e5c0ff2a1ada779"),
    ("35_war_elephant/budget-3000.glb", "1677f7cb33802ff165f903148781786261cdfa3acc51564ca03df0c00b7d8709",
     "35_war_elephant/palette-3000.json", "7764ec1d1db1228b99794a6381b9e6e1c299aa3bdbf88aa5ab91bd315c1b5fa8"),
)
# Phase 4 Batch F offline Blender 4.5.17 LTS sculpted modern land & maritime units (+X heading, dye channel, LGM2).
PHASE4_F_UNIT_SOURCES = (
    ("36_rifleman/budget-2400.glb", "3f27fce8f763febd82cec4839ee500c2d00e429552293b0afba39ec5818292f7",
     "36_rifleman/palette-2400.json", "77a6d4169233a383820f826c73a4001a2b4f3f51734144d4dd8cf625c9218838"),
    ("37_armored_car/budget-2400.glb", "18529b983a63c7ba5fbc9a9c14bd7192bb0c11ff61b28d5a46a70e739138d6ce",
     "37_armored_car/palette-2400.json", "52d3a784264fa0f77f905fe05e46e3f58867a3cef91eff69fd399344b4b68096"),
    ("38_merchant_ship/budget-3000.glb", "d2a4331f6d2079595605bbdff79cde1ad3197898bbf3754ae6d50c2b0c49c73a",
     "38_merchant_ship/palette-3000.json", "ca9c0fa5f1d71b0b6ac763bad8073fb7a97b5ae4ca5202baa1b0e019dee9c16e"),
)
# Phase 4 Batch G offline Blender 4.5.17 LTS sculpted East Asian & Republican landmarks (LGM2, 0 Tripo credits).
PHASE4_G_LANDMARK_SOURCES = (
    ("39_pagoda/budget-4200.glb", "c4016ce7c08211b1f135b5edd141b4e373182e382602baf1f81aeb517cb112fe",
     "39_pagoda/palette-4200.json", "f13376490178ccbb86429004834327665f77bf64932cbbe5691626edc4fe3fbd", True),
    ("40_republican_hall/budget-4200.glb", "c96445b42abeb0b03e829cf67cd5a163537d7889c6a3282a746b7e15b242dda4",
     "40_republican_hall/palette-4200.json", "03e2d2901df33cfd95ec71b8cc506e45b6b9302090e5b3d0b7502d0d3f178e70", False),
)
# Phase 4 Batch H offline Blender 4.5.17 LTS sculpted European & maritime landmarks (LGM2, 0 Tripo credits).
PHASE4_H_LANDMARK_SOURCES = (
    ("41_guild_tower/budget-4200.glb", "b59eb66e52262aacae0daa1db9a0361c408584217c1a32d5975e8ef030b03c19",
     "41_guild_tower/palette-4200.json", "c349192e622ce83453bcf67f4ce4e2dd47a427f6b5b7fbb8ea69d955428a6df0", True),
    ("42_lighthouse/budget-4200.glb", "e1c22b3ddf4283b9f228197f1a424b770ab88fc306d38bbb8784d707db1aafdb",
     "42_lighthouse/palette-4200.json", "87c825dd2a3d59193d4cf48acf667469486e044b7bc6986883bd4b15c52064be", False),
)
# Phase 5 Batch I offline Blender 4.5.17 LTS global units (+X heading, dye channel, LGM2, 0 Tripo credits).
PHASE5_I_UNIT_SOURCES = (
    ("43_halberdier/budget-2400.glb", "74bde9937160e185af5da5c3cb37f391082ef88d34077fdb9dbbf1f03670309f",
     "43_halberdier/palette-2400.json", "3601aa880fa2d09399f606ea196c0d71eaa59669d39d4d1c952b24915ef4d295"),
    ("44_musketeer/budget-2400.glb", "56a62dfde33cb2ce277e280a18085950f9440306595eeba108762167eea5dd38",
     "44_musketeer/palette-2400.json", "119fe13c18f684b8d1f6a208ae8dba5b994f4aaf0499108a66e0d8e76c42e0e9"),
    ("45_field_cannon/budget-2400.glb", "87308f283bec554530c2d04fbc9763e9e5572fdbd3302d63139e7f5f2c0f795a",
     "45_field_cannon/palette-2400.json", "4c1697109845229a4919dc38d40b9bd841dd2fcf6a7c4b417d5747bf061ad644"),
)
# Phase 5 Batch J offline Blender 4.5.17 LTS global units & harbor pier (+X heading, dye channel, LGM2, 0 Tripo credits).
PHASE5_J_UNIT_SOURCES = (
    ("46_steam_transport/budget-3000.glb", "1782a6b77db9722121722d9b45a747ad150633dda3c5c090ada6dff5232a0016",
     "46_steam_transport/palette-3000.json", "0be5f01bdad73f1b91f6cb8e769c7a8c992077bcfde243e465cb50b495eca08d"),
    ("47_steppe_indian_foot/budget-2400.glb", "238090f41204f9032008bff784fe20c4d67a848ce2197a3b695b2ee72d6c0623",
     "47_steppe_indian_foot/palette-2400.json", "f516bd79c91f0ea65f90351b6df6a4f63c828c175805b85a46e25b5e97f10c34"),
    ("48_harbor_pier/budget-3000.glb", "95a9526de4ffec64353b5b50ced53de68d602616b93560fb8a1729a89ffef062",
     "48_harbor_pier/palette-3000.json", "73c35767ac83b00cfd932e311a3551a06ed8b79fba1d322683a5eb54f3c73aa6"),
)
# Phase 5 Batch K offline Blender 4.5.17 LTS global civilization & era town landmarks (LGM2, +Y front, lamp channel, 0 Tripo credits).
PHASE5_K_LANDMARK_SOURCES = (
    ("49_islamic_bazaar/budget-4200.glb", "ecd92e83b6339b19707617b77512361f04224fcd5cb6fcb79dc781c20e5f3811",
     "49_islamic_bazaar/palette-4200.json", "05bd1f32ff8dfa8f57937b70b7b4a0f88aa478ab4b2436199f0a78d17dc0f8a4", False),
    ("50_classical_forum/budget-4200.glb", "fea65bde97f8e5a9e10dfa37d4677fc78b99d61d9881b308f457f847c73cfed5",
     "50_classical_forum/palette-4200.json", "9ea1dd79f0fd40892a0c353bd1146b6790b39679624cf498d3ce55132c5d60f5", False),
    ("51_east_asian_kura/budget-4200.glb", "504fe17f14f7dce23c420ed4a1d143dc4fdfbbe4bd736faad695626f6276fde7",
     "51_east_asian_kura/palette-4200.json", "f4b42e640efb8b5fad5de346540e1399985928dc1a221ae48e079ba4582814d4", False),
    ("52_industrial_station/budget-4200.glb", "42b29bbc625afda376698ff8ed57eb67330d3a495f8772cf78b1e8b039147ea1",
     "52_industrial_station/palette-4200.json", "30681bbfa050ae1b24babd661c8bde6016e5ff435ea2f06ff00b233b27b19591", False),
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


def axes(kind, xyz, is_unit=False):
    # Preserve winding. Units and ships face along +X. Buildings point along +Y.
    x, y, z = xyz
    return (x, -z, y) if (kind == 0 or is_unit) else (z, x, y)


def fit(kind, points, is_unit=False, fit_tall=False):
    if kind == 0:
        # Uniform transform fitted against FieldMiniatures 0-infantry (442).
        # Height 1.12, midpoint of the two soles (0.036, 0). The original
        # carries a projecting flag, so its bounding-box centre is unsuitable.
        scale = 1.1186331469642965
        shift = (0.07148784518628115, -0.002059445989430081, 0.00011053953163967526)
        return [tuple(a * scale + b for a, b in zip(p, shift)) for p in points]
    if is_unit:
        min_z = min(p[2] for p in points)
        shifted = [(p[0], p[1], p[2] - min_z) for p in points]
        max_x = max(abs(p[0]) for p in shifted)
        max_y = max(abs(p[1]) for p in shifted)
        max_z = max(p[2] for p in shifted)
        scale = min(1.0, 0.5 / max(max_x, 1e-6), 0.5 / max(max_y, 1e-6), 1.12 / max(max_z, 1e-6))
        if scale >= 0.999999:
            return shifted
        return [(p[0] * scale, p[1] * scale, p[2] * scale) for p in shifted]
    low = [min(v) for v in zip(*points)]
    high = [max(v) for v in zip(*points)]
    scale = 1 / (high[0] - low[0])
    if fit_tall:
        span_z = high[2] - low[2]
        if span_z * scale > 1.12:
            scale = 1.12 / span_z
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


def read_palette(path, expected_sha=None, is_unit=False, extra_glossy=()):
    raw = path.read_bytes()
    if expected_sha and hashlib.sha256(raw).hexdigest() != expected_sha:
        raise ValueError(f"Unreviewed palette {path}")
    doc = json.loads(raw.decode("utf-8"))
    names = list(doc["materials"].keys())
    dye_map = doc.get("dye", {})
    lamp_map = doc.get("lamp", {})
    rgbs = []
    dyes = []
    lamps = []
    glossy = set()
    base_glossy = {"slate", "tile", "ridge", "jade", "turq", "gold", "bronze", "lightgold", "blue", "aqua", "iron"} | set(extra_glossy)
    unit_glossy = base_glossy | {
        "steel", "brass", "silver", "chrome", "plate", "armor", "armour",
        "helm", "blade", "gunmetal", "copper", "mail", "barding"
    }
    for name in names:
        hx = doc["materials"][name].lstrip("#")
        rgb = (int(hx[0:2], 16) / 255.0, int(hx[2:4], 16) / 255.0, int(hx[4:6], 16) / 255.0)
        rgbs.append(rgb)
        dye_val = float(dye_map.get(name, 0.0))
        dyes.append(max(0.0, min(1.0, dye_val)))
        lamp_val = float(lamp_map.get(name, 0.0))
        lamps.append(max(0.0, min(1.05, lamp_val)))
        if is_unit:
            low = name.lower()
            if low in unit_glossy or (dye_val <= 0.0 and any(tok in low for tok in ("steel", "iron", "brass", "gold", "bronze", "blade", "armor", "helm", "metal"))):
                glossy.add(rgb)
        elif name in base_glossy:
            glossy.add(rgb)
    return rgbs, dyes, lamps, doc["triangleMaterials"], glossy


def encode(kind, points, normals, indices, face_palette=None, lgm_format="lgm1", is_unit=False, fit_tall=False):
    points = fit(kind, [axes(kind, p, is_unit=is_unit) for p in points], is_unit=is_unit, fit_tall=fit_tall)
    attrs = {}
    packed = []
    sums = []
    pal_rgbs, pal_dyes, pal_lamps, pal_tris, pal_glossy = face_palette if face_palette is not None else (None, None, None, None, set())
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
            mat_i = pal_tris[tri_idx]
            material = (pal_rgbs[mat_i], pal_dyes[mat_i], pal_lamps[mat_i])
        else:
            col, dye = pigment(kind, centre, face_normal)
            material = (col, dye, 0.0)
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
    for (vertex, (colour, dye, lamp), _), slot in attrs.items():
        imported = axes(kind, normals[vertex], is_unit=is_unit)
        surface = unit(sums[slot])
        mix = 0.35 if (kind == 0 or is_unit) else 0.87
        nx, ny, nz = unit([a * (1 - mix) + b * mix for a, b in zip(imported, surface)])
        # Warm, indirect fill in shadows, restrained glints on bronze and iron.
        key_light = -0.46 * nx - 0.28 * ny + 0.84 * nz
        light = 0.80 + 0.19 * key_light + 0.116 * max(0., key_light)
        if colour == SKIN:
            light = 0.89 + 0.19 * ny + 0.13 * nz + 0.07 * nx
        is_glossy = colour in (IRON, BRASS, TILE, TURQUOISE, LAPIS, SLATE) or colour in pal_glossy
        if is_glossy and lamp <= 0.0:
            light += 0.145 * max(0., -0.29 * nx + 0.46 * ny + 0.84 * nz) ** 14
        rgb = [min(1, c * light) for c in colour]
        out.extend(VERTEX.pack(*points[vertex], lamp, *rgb, -dye if dye else 0))
        if normal_stream is not None:
            gloss = 0 if lamp > 0.05 else (108 if (is_glossy and not dye) else (22 if dye else 30))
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
    parser.add_argument("--phase4", type=Path, default=None, help="Optional blender_phase4_expanded root directory")
    parser.add_argument("--phase5", type=Path, default=None, help="Optional blender_phase5_expanded root directory")
    parser.add_argument("--format", choices=("lgm1", "lgm2"), default="lgm1", help="Binary mesh format for Phase 1-2 (Phase 3-5 always use lgm2)")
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
        unit_base = base_kind + len(PHASE3_A_SOURCES)
        phase3_units = PHASE3_B_UNIT_SOURCES + PHASE3_C_UNIT_SOURCES
        for offset, (name, digest, pal_rel, pal_sha) in enumerate(phase3_units):
            kind = unit_base + offset
            output = DEST / (Path(name).parent.name.split("_", 1)[1] + ".lgm")
            pal = read_palette(p3_dir / "02_review" / pal_rel, expected_sha=pal_sha, is_unit=True)
            products[output] = encode(kind, *read_glb(p3_dir / "04_lod" / name, digest), face_palette=pal, lgm_format="lgm2", is_unit=True)
        landmark_base = unit_base + len(phase3_units)
        for offset, (name, digest, pal_rel, pal_sha) in enumerate(PHASE3_D_LANDMARK_SOURCES):
            kind = landmark_base + offset
            output = DEST / (Path(name).parent.name.split("_", 1)[1] + ".lgm")
            pal = read_palette(p3_dir / "02_review" / pal_rel, expected_sha=pal_sha)
            products[output] = encode(kind, *read_glb(p3_dir / "04_lod" / name, digest), face_palette=pal, lgm_format="lgm2")
    p4_dir = args.phase4
    if p4_dir is None:
        candidate = args.source.parents[1] / "blender_phase4_expanded"
        if candidate.is_dir():
            p4_dir = candidate
    if p4_dir is not None:
        p4_base = (
            len(SOURCES) + len(PILOT_SOURCES) + len(PHASE2_A_SOURCES) + len(PHASE2_B_SOURCES)
            + len(PHASE3_A_SOURCES) + len(PHASE3_B_UNIT_SOURCES) + len(PHASE3_C_UNIT_SOURCES)
            + len(PHASE3_D_LANDMARK_SOURCES)
        )
        phase4_units = PHASE4_E_UNIT_SOURCES + PHASE4_F_UNIT_SOURCES
        for offset, (name, digest, pal_rel, pal_sha) in enumerate(phase4_units):
            kind = p4_base + offset
            output = DEST / (Path(name).parent.name.split("_", 1)[1] + ".lgm")
            pal = read_palette(p4_dir / "02_review" / pal_rel, expected_sha=pal_sha, is_unit=True)
            products[output] = encode(kind, *read_glb(p4_dir / "04_lod" / name, digest), face_palette=pal, lgm_format="lgm2", is_unit=True)
        p4_landmark_base = p4_base + len(phase4_units)
        phase4_landmarks = PHASE4_G_LANDMARK_SOURCES + PHASE4_H_LANDMARK_SOURCES
        for offset, (name, digest, pal_rel, pal_sha, tall) in enumerate(phase4_landmarks):
            kind = p4_landmark_base + offset
            output = DEST / (Path(name).parent.name.split("_", 1)[1] + ".lgm")
            pal_path = p4_dir / "04_lod" / pal_rel
            if not pal_path.is_file():
                pal_path = p4_dir / "02_review" / pal_rel
            pal = read_palette(pal_path, expected_sha=pal_sha)
            products[output] = encode(kind, *read_glb(p4_dir / "04_lod" / name, digest), face_palette=pal, lgm_format="lgm2", fit_tall=tall)
    p5_dir = args.phase5
    if p5_dir is None:
        candidate = args.source.parents[1] / "blender_phase5_expanded"
        if candidate.is_dir():
            p5_dir = candidate
    if p5_dir is not None:
        p5_base = (
            len(SOURCES) + len(PILOT_SOURCES) + len(PHASE2_A_SOURCES) + len(PHASE2_B_SOURCES)
            + len(PHASE3_A_SOURCES) + len(PHASE3_B_UNIT_SOURCES) + len(PHASE3_C_UNIT_SOURCES)
            + len(PHASE3_D_LANDMARK_SOURCES)
            + len(PHASE4_E_UNIT_SOURCES) + len(PHASE4_F_UNIT_SOURCES)
            + len(PHASE4_G_LANDMARK_SOURCES) + len(PHASE4_H_LANDMARK_SOURCES)
        )
        phase5_units = PHASE5_I_UNIT_SOURCES + PHASE5_J_UNIT_SOURCES
        for offset, (name, digest, pal_rel, pal_sha) in enumerate(phase5_units):
            kind = p5_base + offset
            output = DEST / (Path(name).parent.name.split("_", 1)[1] + ".lgm")
            pal_path = p5_dir / "04_lod" / pal_rel
            if not pal_path.is_file():
                pal_path = p5_dir / "02_review" / pal_rel
            pal = read_palette(pal_path, expected_sha=pal_sha, is_unit=True)
            products[output] = encode(kind, *read_glb(p5_dir / "04_lod" / name, digest), face_palette=pal, lgm_format="lgm2", is_unit=True)
        p5_landmark_base = p5_base + len(phase5_units)
        for offset, (name, digest, pal_rel, pal_sha, tall) in enumerate(PHASE5_K_LANDMARK_SOURCES):
            kind = p5_landmark_base + offset
            output = DEST / (Path(name).parent.name.split("_", 1)[1] + ".lgm")
            pal_path = p5_dir / "04_lod" / pal_rel
            if not pal_path.is_file():
                pal_path = p5_dir / "02_review" / pal_rel
            pal = read_palette(pal_path, expected_sha=pal_sha, extra_glossy=("brass", "steel", "copper", "glass", "lapis"))
            products[output] = encode(kind, *read_glb(p5_dir / "04_lod" / name, digest), face_palette=pal, lgm_format="lgm2", fit_tall=tall)
    # Leave room in the native budget for scene-specific flags, panes and cargo.
    extra = 450_000 if args.format == "lgm2" else 0
    budget = (9_500_000 if p5_dir is not None else (7_600_000 if p4_dir is not None else (6_600_000 if p3_dir is not None else (3_200_000 if p2_dir is not None else (980_000 if pilot_dir is not None else 480_000))))) + extra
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
