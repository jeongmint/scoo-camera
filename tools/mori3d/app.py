"""앱에 들어가는 모리: 가벼운 메시와 텍스처(→ pack_usdz.py가 USDZ로), 그리고 3D 렌더 그림(PNG).

    python tools/mori3d/app.py --out tools/mori3d/out/app [--ids tori,mori] [--part 0/4]
    python tools/mori3d/pack_usdz.py tools/mori3d/out/app        # 앱의 Resources에 넣는다

앱 좌표: 위 +Y, 앞 +Z. 앱 그림의 정사각형이 x -0.5..0.5, y 0..1이고 모리의 윤곽이 거기에 꽉 찬다. 카메라는
(0, 0.5, DIST)에서 화각 FOV로 보며, PNG도 같은 카메라로 찍어서 화면의 3D와 사진 속 그림이 겹친다
(ios/SCOO/Mori3D/MoriStage.swift와 숫자가 같아야 한다).
"""
import argparse
import math
import os
import re
import sys
import time

import bpy
import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build as B  # noqa: E402
from characters import FELT, RECIPES  # noqa: E402
from core import Character, blob, mix, rot, unit  # noqa: E402

FOV, FILL = 20.0, 0.96
DIST = 0.5 / FILL / math.tan(math.radians(FOV / 2))
BAND = 0.32             # 옷은 몸 아래쪽 이만큼 (OutfitLayer.swift의 bandTop = 0.68)
SIDE = 512
TEXTURE = 512           # 색 · 노멀
ERROR = 0.0028          # 로우폴리 윤곽 오차: 그림 너비의 0.28%
FUR = 0.17              # 남기는 털의 비율
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
SPECIES = open(os.path.join(ROOT, 'ios/SCOO/Models/Species.swift'), encoding='utf-8').read()


def daisy_spot(id):
    line = re.search(r'Species\(id: "%s".*?(?=Species\(id|\n    \])' % id, SPECIES, re.S).group(0)
    m = re.search(r'DaisySpot\(x: ([\d.]+)(, belowEars: true)?(?:, drop: ([\d.]+))?\)', line)
    return (float(m[1]), bool(m[2]), float(m[3] or 0)) if m else (0.27, False, 0.0)


def place_daisy(alpha, spot):
    """DaisyPlacement.swift와 같은 규칙. (가운데 x, y, 너비) 0..1."""
    x0, below, drop = spot
    a = np.asarray(Image.fromarray(alpha).resize((200, 200), Image.BILINEAR)) > 128
    ys, xs = np.where(a)
    left, right, top, bottom = xs.min(), xs.max(), ys.min(), ys.max()
    span = right - left + 1
    x = min(right, left + int(span * x0))
    floor = top
    if below:
        for y in range(top, bottom + 1):
            r = np.where(a[y])[0]
            if len(r) and r[-1] - r[0] + 1 == len(r) and len(r) >= span * 0.4:
                floor = y
                break
    edge = next((y for y in range(floor, bottom + 1) if a[y, x]), floor)
    w = span * 0.26
    return x / 200, (edge + w * 1.1 * (0.12 + drop)) / 200, w / 200


def fit(V):
    """윤곽(원근 포함)이 정사각형에 꽉 차게 하는 (가운데, 배율). V는 원래 좌표(앞 -Y, 위 +Z)."""
    c, k = (V.min(0) + V.max(0)) / 2, 1 / np.ptp(V, axis=0)[[0, 2]].max()
    for _ in range(12):
        P = (V - c) * k
        s = DIST / (DIST + P[:, 1])
        x, z = P[:, 0] * s, P[:, 2] * s
        c = c + np.array([(x.min() + x.max()) / 2, 0, (z.min() + z.max()) / 2]) / k
        k = k / max(np.ptp(x), np.ptp(z))
    return c, k


def add_daisy(ch, c, n, w):
    """펠트 데이지. w는 꽃 너비(원래 좌표)."""
    n = unit(np.array([n[0] * .55, -1.0, n[2] * .55]))
    x = unit(np.cross(np.array([0, 0, 1.0]), -n))
    R = np.stack([x, -n, np.cross(x, -n)], 1) @ rot(y=-12)
    if np.linalg.det(R) < 0:
        R[:, 0] *= -1
    r = w / 2
    k = dict(mat='felt', group='Daisy', solid=False, ao=False, **{**FELT, 'fiber': .08})
    for i in range(5):
        a = i * 72
        Q = R @ rot(y=a)
        ch.add(blob(c + Q @ np.array([0, 0, r * .60]), (r * .37, r * .17, r * .42), Q),
               lambda q: mix('#fff6e6', '#e9d6b8', np.clip(-q.L[..., 2] * .9, 0, 1) ** 2), res=(18, 12), tile=(160, 96), **k)
    ch.add(blob(c + R @ np.array([0, -r * .12, 0]), (r * .29, r * .19, r * .29), R), '#f6c445', res=(18, 12), tile=(128, 96), **k)


def daisy_character():
    ch = Character('daisy', '데이지')
    add_daisy(ch, np.zeros(3), np.array([0, -1.0, 0]), 2.0)
    for p in ch.parts:
        p.group = 'Body'
    return ch


def clip(V, N, F, z, keep_low):
    """평면 z로 삼각형을 자른다. 새 정점은 (V, N)을 섞는다."""
    s = V[:, 2] - z
    s = -s if not keep_low else s
    ins = s <= 0
    n = ins[F].sum(1)
    out, VV, NN, cache = [F[n == 3]], [V], [N], {}
    base = len(V)
    extra_v, extra_n = [], []

    def cut(a, b):
        key = (min(a, b), max(a, b))
        if key not in cache:
            t = s[a] / (s[a] - s[b])
            cache[key] = base + len(extra_v)
            extra_v.append(V[a] + (V[b] - V[a]) * t)
            extra_n.append(N[a] + (N[b] - N[a]) * t)
        return cache[key]
    new = []
    for f in F[(n > 0) & (n < 3)]:
        poly = []
        for i in range(3):
            a, b = f[i], f[(i + 1) % 3]
            if ins[a]:
                poly.append(a)
            if ins[a] != ins[b]:
                poly.append(cut(a, b))
        new += [(poly[0], poly[i], poly[i + 1]) for i in range(1, len(poly) - 1)]
    if new:
        out.append(np.array(new))
        VV.append(np.array(extra_v))
        NN.append(unit(np.array(extra_n)))
    F = np.concatenate(out)
    V, N = np.concatenate(VV), np.concatenate(NN)
    used, inv = np.unique(F, return_inverse=True)
    return V[used], N[used], inv.reshape(-1, 3)


def cloth(ch, z, k):
    """몸 아래쪽을 살짝 부풀린 옷. UV는 앞에서 비춘 정사각형."""
    out, base = [[], [], []], 0
    for p in ch.parts:
        if p.group != 'Body' or p.mat == 'glass' or not p.solid and p.inst is None:
            continue
        for M in (p.inst if p.inst is not None else [np.eye(4)]):
            A = M[:3, :3]
            V, F, N, _ = ch.low(p)
            V, N = V @ A.T + M[:3, 3], unit(N @ np.linalg.inv(A))
            V, N, F = clip(V + N * 0.014 / k, N, F, z, True)
            if len(F):
                for o, a in zip(out, (V, N, F + base)):
                    o.append(a)
                base += len(V)
    return [np.concatenate(a) for a in out] if base else None


def still(c, k, path, px=SIDE, samples=40):
    """앱 카메라와 같은 자리에서 찍은 투명 PNG."""
    s = bpy.context.scene
    B.setup_render(s, px, samples)
    u = B.SIZE / k                       # 앱 1단위 = 장면 u
    mid = c * B.SIZE
    cam = s.camera
    cam.data.type, cam.data.angle = 'PERSP', math.radians(FOV)
    cam.location = (mid[0], mid[1] - DIST * u, mid[2])
    cam.rotation_euler = (math.pi / 2, 0, 0)
    s.render.filepath = path
    bpy.ops.render.render(write_still=True)


def app_model(id, out, mesh_only=False, big=False):
    t = time.time()
    recipe = RECIPES.get(id, daisy_character)
    RECIPES.setdefault(id, recipe)
    Character.error, Character.fur_detail = 0.0, 1.0
    root, _ = B.build(id, os.path.join(out, 'full'), 1536)
    scene = [o for o in bpy.context.scene.objects if o.type == 'MESH']
    V = np.concatenate([np.array([o.matrix_world @ v.co for v in o.data.vertices]) for o in scene]) / B.SIZE
    c, k = fit(V)
    if big:                              # 사진에 크게 찍힐 때 쓰는 그림
        path = os.path.join(out, 'big', f'{id}.png')
        os.makedirs(os.path.dirname(path), exist_ok=True)
        still(c, k, path, SIDE * 2, 24)
        return
    png = os.path.join(out, 'png', f'{id}.png')
    os.makedirs(os.path.dirname(png), exist_ok=True)
    if not mesh_only:
        still(c, k, png)
    if id == 'daisy':
        return
    alpha = np.asarray(Image.open(png))[..., 3]
    # 가벼운 모델: 같은 자리 · 배율
    Character.error, Character.fur_detail = ERROR / k, FUR
    ch = recipe()
    low = root['low']
    c = c + np.array([0, 0, low])        # B.build는 바닥을 0으로 옮긴다
    x, y, w = place_daisy(alpha, daisy_spot(id))
    v = 1 / FILL
    px, pz = (x - .5) * v, (.5 - y) * v  # 앱 단위, 가운데 기준
    o = c + np.array([0, -DIST, 0]) / k
    d = unit(np.array([px, DIST, pz]))
    from mathutils.bvhtree import BVHTree
    ch.hit(220, 220)
    loc, nor, _, _ = ch._bvh.ray_cast(o.tolist(), d.tolist())
    if loc is None:
        loc, nor, _, _ = ch._bvh.find_nearest((o + d * DIST / k).tolist())
    n = np.array(nor)
    n = n if n[1] < 0 else -n
    depth = np.array(loc)[1]
    at = o + d * ((depth - o[1]) / d[1])
    size = w * v / k * (depth - o[1]) / (DIST / k)
    add_daisy(ch, at + np.array([0, -size * .10, 0]), n, size)
    color, normal = ch.bake()
    tex = os.path.join(out, 'tex')
    os.makedirs(tex, exist_ok=True)
    img = color.resize((TEXTURE, TEXTURE), Image.LANCZOS)
    img.save(os.path.join(tex, f'{id}.jpg'), quality=90)
    normal.resize((TEXTURE, TEXTURE), Image.LANCZOS).save(os.path.join(tex, f'{id}_n.jpg'), quality=80, subsampling=0)
    img.convert('L').point(lambda v: min(255, v + 31)).save(os.path.join(tex, f'{id}_gray.jpg'), quality=80)
    data = ch.meshes()
    to = lambda P: np.stack([P[:, 0], P[:, 2], -P[:, 1]], 1)
    zs = (V[:, 2] + low)
    line = zs.min() + BAND * (zs.max() - zs.min())
    save, tris, mats = {}, 0, []

    def put(group, mat, V, N, U, F):
        nonlocal tris
        used, inv = np.unique(F, return_inverse=True)
        key = f'{group}|{mat}'
        save[key + '|V'] = (to((V[used] - c) * k) + [0, .5, 0]).astype(np.float32)
        save[key + '|N'] = to(N[used]).astype(np.float32)
        save[key + '|U'] = U[used].astype(np.float32)
        save[key + '|F'] = inv.reshape(-1, 3).astype(np.int32)
        tris += len(F)
        mats.append(mat)
    for name, (P, F, N, U, M, kinds) in data.items():
        group = name if name in ('Body', 'Eyes', 'Daisy', 'Fur', 'Glass') else 'Face' if name in ('Mouth', 'Nose') else 'Extra'
        for i, kind in enumerate(kinds):
            f = F[M == i]
            if name == 'Fur':
                under = P[f].mean(1)[:, 2] < line
                for g, sel in (('Fur', ~under), ('FurLow', under)):
                    if sel.any():
                        put(g, kind, P, N, U, f[sel])
            else:
                key = f'{group}|{kind}'
                while key + '|V' in save:
                    key += '_'
                put(*key.split('|'), P, N, U, f)
    shell = cloth(ch, line, k)
    if shell:
        P, N, F = shell
        q = (P - c) * k
        put('Cloth', 'cloth', P, N, np.stack([q[:, 0] + .5, q[:, 2] + .5], 1), F)
    os.makedirs(os.path.join(out, 'mesh'), exist_ok=True)
    np.savez(os.path.join(out, 'mesh', f'{id}.npz'), **save)
    print(f'APP {id} tris={tris} {time.time() - t:.0f}s', flush=True)


def main():
    a = argparse.ArgumentParser()
    a.add_argument('--out', required=True)
    a.add_argument('--ids', default='')
    a.add_argument('--part', default='')
    a.add_argument('--big', action='store_true', help='사진용 1024px 그림만')
    a.add_argument('--mesh-only', action='store_true', help='PNG는 이미 있는 것을 쓴다')
    a = a.parse_args()
    ids = a.ids.split(',') if a.ids else list(RECIPES) + ['daisy']
    if a.part:
        i, n = map(int, a.part.split('/'))
        ids = ids[i::n]
    for id in ids:
        app_model(id, os.path.abspath(a.out), a.mesh_only, a.big)


if __name__ == '__main__':
    main()
