"""Bake optional facade and roof inlays from this project's own detailed mesh.
Build export.swift with SettlementArt and its mesh sources. Pass the same scratch
directory to that executable and this script. No external art or simulation data.
"""
import hashlib
import json
import math
from pathlib import Path
import struct
import sys

root = Path(__file__).resolve().parent
source = Path(sys.argv[1])
groups = [
    ('east', '东亚坊市', '宫阙、城町、庭院与水乡', [0, 3, 4, 13, 15]),
    ('west', '市镇与商馆', '山墙、木构集市与沿海仓楼', [1, 7, 14, 60, 62]),
    ('courts', '庭院与台地', '拱廊、驿站、石台与高地市集', [5, 6, 8, 9, 10, 11, 12]),
    ('modern', '近现代街区', '城市楼群与拱顶车站', [2, 61])
]


def facade(shape):
    vertices = list(struct.iter_unpack('<8f', (source / f'{shape}.mesh').read_bytes()))
    out = bytearray()

    def line(a, b, tint, width, lift):
        # A ribbon follows the plane of the source wall or roof. Positions
        # are quantised locally. The game applies the same transform to both.
        p, q = a[:3], b[:3]
        delta = [v-u for u, v in zip(p, q)]
        z = math.hypot(*delta[:2])
        if z < 0.03:
            return
        x, y = width * delta[1] / z, -width * delta[0] / z
        def point(v, k):
            return (v[0]+k*x, v[1]+k*y, v[2]+lift)
        quad = [point(p, 1), point(q, 1), point(q, -1), point(p, -1)]
        # Two triangles share four vertices. One RGB triplet for the entire trim.
        out.extend(struct.pack('<12h3B', *(round(c*4096) for v in quad for c in v),
                               *(min(255, round(c*255)) for c in tint)))

    def mix(a, b, t):
        return [x+(y-x)*t for x, y in zip(a, b)]

    for i in range(0, len(vertices)-5, 3):
        a, b, c, aa, cc, d = vertices[i:i+6]
        if a != aa or c != cc or a[7] or a[3] or a[2] < -0.01:
            continue
        width = math.dist(a[:2], b[:2])
        height = d[2]-a[2]
        run = math.dist(a[:2], d[:2])
        if width < 0.095 or abs(a[2]-b[2]) > 0.036 or abs(c[2]-d[2]) > 0.036:
            continue
        tone = a[4:7]
        if run > 0.065 and height > 0.021 and a[2] > 0.115:
            # Thin standing seams up each pitch and a warm fascia on the eave.
            for k in range(1, min(8, int(width/0.078)+1)):
                t = k/min(8, int(width/0.078)+1)
                line(mix(a,b,t), mix(d,c,t), [x*1.20 for x in tone], 0.009, 0.009)
            line(a, b, [x*0.68 for x in tone], 0.012, 0.010)
        elif run < 0.002 and height > 0.19 and width >= 0.27:
            # Continuous stone plinths and lintels following the original wall faces.
            for t, shade in [(0.10,0.64),(0.87,1.15)]:
                l, r = mix(a,d,t), mix(b,c,t)
                nx, ny = (b[1]-a[1])/width*0.008, (a[0]-b[0])/width*0.008
                def wall(u, h):
                    v = mix(l,r,u)
                    return [v[0]+nx, v[1]+ny, v[2]+h]
                verts = [wall(0.02,-0.012), wall(0.98,-0.012), wall(0.98,0.012), wall(0.02,0.012)]
                out.extend(struct.pack('<12h3B', *(round(c*4096) for v in verts for c in v),
                                       *(min(255, round(c*255*shade)) for c in tone)))
    assert 0 < len(out) <= 700000
    return out


catalog = []
for key, name, subtitle, indices in groups:
    data = bytearray()
    parts = []
    for shape in indices:
        mesh = facade(shape)
        parts.append(dict(shape=shape, quads=len(mesh)//27))
        data.extend(mesh)
    digest = lambda b: hashlib.sha256(b).hexdigest()
    checks = []
    path = root / 'v1'
    path.mkdir(exist_ok=True)
    for start in range(0, len(data), 32768):
        block = data[start:start+32768]
        checks.append(digest(block))
        (path/(checks[-1]+'.bin')).write_bytes(block)
    print(key, len(data), len(checks), parts)
    catalog.append(dict(id=key,name=name,subtitle=subtitle,parts=parts,sha256=digest(data),pieces=checks))
target = root.parents[1]/'ios-native/Resources/Catalog/settlement-detail.json'
target.write_text(json.dumps(catalog, ensure_ascii=False, indent=2)+'\n',encoding='utf8')
