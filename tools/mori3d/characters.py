"""캐릭터 41종 레시피. 숫자는 앱 그림을 440x440으로 봤을 때의 픽셀 자리다(core.py 참고)."""
import numpy as np
from core import (TAU, W, Character, blob, fib, frame, lathe, mix, noise, rgb, ring, rot, sm, spline, star, tube, unit)

RECIPES = {}
BODY = dict(res=(96, 60), tile=(2048, 1024))
FELT = dict(fiber=0.17, fiber_len=0.14)
FURRY = dict(fiber=0.17, fiber_dir='flow', fiber_len=0.12)
GOLD, GOLD2 = '#ecc583', '#c99a55'


def recipe(id, name):
    def deco(fn):
        def make():
            ch = Character(id, name)
            fn(ch)
            return ch
        RECIPES[id] = make
        return fn
    return deco


# ---------- 여러 캐릭터가 같이 쓰는 조각 ----------
def ball(px, py, rx, ry=None, y=0.0, depth=None, R=None, **k):
    ry = ry or rx
    return blob(W(px, py, y), (rx / 200, (depth or rx) / 200, ry / 200), R, **k)


def body(px, py, rx, ry, depth=None, shape=None, front=0.35):
    return ball(px, py, rx, ry, depth=depth or rx, shape=shape, front=front)


def squat(amount=0.12):
    """아래가 넓고 바닥이 살짝 눌린 인형 몸."""
    def f(d, L):
        L = L.copy()
        k = 1 - amount * d[..., 2] - amount * 0.4 * d[..., 2] ** 2
        L[..., 0] *= k
        L[..., 1] *= k
        return L
    return f


def ear(ch, px, py, w, h, outer, inner=None, tilt=0, y=0.0, depth=0.45, pin=(0.62, 0.70), point=0.0, down=0.08, dent=0.5,
        turn=0, fur=None, fiber=FURRY, inner_soft=0.16):
    """앞이 오목하고 안쪽 색이 다른 귀. point>0이면 뾰족하다."""
    def shape(d, L):
        L = L.copy()
        up = np.clip(d[..., 2], -1, 1)
        L[..., 0] *= 1 - point * (0.5 + 0.5 * up) ** 1.5
        e = np.hypot(d[..., 0] / pin[0], (d[..., 2] + down) / pin[1])
        L[..., 1] += np.where(d[..., 1] < 0, dent * depth * w / 200 * 2 * (1 - sm(0.35, 1.15, e)), 0)
        return L

    def col(q):
        C = q.fill(outer) if not callable(outer) else outer(q)
        if inner is not None:
            e = np.hypot(q.L[..., 0] / pin[0], (q.L[..., 2] + down) / pin[1]) + 0.07 * q.n(9, 2)
            C = mix(C, inner, (1 - sm(1 - inner_soft, 1 + inner_soft, e)) * (q.L[..., 1] < 0))
        return C
    R = rot(y=tilt, z=turn)
    return ch.add(blob(W(px, py, y), (w / 200, w * depth / 200, h / 200), R, shape), col, res=(28, 20), tile=(512, 256), fur=fur, **fiber)


def stem(ch, pts, r, col, mat='felt', **k):
    return ch.add(tube([W(*p) if len(p) == 2 else W(*p) for p in pts], [a / 200 for a in r]), col, res=(12, 16), tile=(128, 256), mat=mat,
                  **{**dict(fiber=0.12, fiber_dir=lambda P: np.array([0.1, 0, 1.0]) + 0 * P, fiber_len=0.1), **k})


def leaf(ch, a, b, w, col, vein, bend=0.0, y=(0, -0.1), side=(0, -0.35, 1), lobes=0, mat='felt', veins=6, thick=0.12, lw=0.05, curl=0.06):
    """a에서 b로 뻗는 잎. 잎맥은 색과 높이로."""
    A, B = W(*a, y[0]), W(*b, y[1])
    mid = (A + B) / 2 + np.array([0, -curl, bend * .4])
    n = np.cross(B - A, np.array([0, 1.0, 0]))
    wide = unit(n) * (1 if n[2] > 0 else -1)
    wide = unit(wide + np.array([0, side[1], 0]))
    f0 = tube([A, mid, B], np.array([0.10, 0.62, 0.92, 1, 0.88, 0.58, 0.05]) * w / 200, flat=thick, side=wide, cap=0.12,
              wobble=(lambda u, v: 1 + 0.13 * np.abs(np.sin(v * np.pi * lobes)) - 0.06) if lobes else None)

    def f(u, v):
        P, L = f0(u, v)
        return P, L

    def vv(q):
        across, along = q.L[..., 0], q.L[..., 2]
        mid_ = np.exp(-(across / lw) ** 2)
        s = np.abs((along * veins - np.abs(across) * 0.9) % 1 - 0.5) * 2
        return np.maximum(mid_, 0.6 * sm(0.80, 0.98, s))
    return ch.add(f, lambda q: mix(mix(rgb(col) * 1.1, rgb(col) * 0.95, 0.5 + 0.5 * q.n(4, 2)), vein, 0.55 * vv(q)), res=(20, 20),
                  tile=(512, 512), mat=mat, height=lambda q: -0.02 * vv(q), fiber=0.14 if mat == 'felt' else 0.04, fiber_len=0.08, ao=False)


def metal_ring(ch, px, py, R, r, y=0.0, col=GOLD, R3=None):
    return ch.add(ring(W(px, py, y), R / 200, r / 200, R3 if R3 is not None else rot(x=90)), brushed(col), res=(12, 32), tile=(128, 256), mat='metal')


def brushed(c, dark=None):
    d = rgb(c) * 0.86 if dark is None else rgb(dark)
    return lambda q: mix(c, d, 0.5 + 0.5 * noise(q.P * np.array([1.5, 1.5, 30]), 1.0, 2))


def grad(q, top, bottom, lo=60, hi=400, wob=0.12):
    return mix(top, bottom, sm(0, 1, (q.py - lo) / (hi - lo) + wob * q.n(2.4, 2)))


def scatter(ch, body_fn, n, keep, make):
    """몸 표면의 고른 자리마다 make(위치, 법선, 방향, 번호) → 4x4."""
    D = fib(n)
    a = np.arctan2(D[:, 0], -D[:, 1])
    # front 뭉침을 되돌리지 않고, 몸의 u를 그대로 찾는다.
    u = np.linspace(0, 1, 721)
    A = (u - 0.5) * TAU
    A = A - body_fn.front * np.sin(A)
    uu = np.interp(a, A, u)
    vv = np.arcsin(np.clip(D[:, 2], -1, 1)) / np.pi + 0.5
    e = 1e-3
    P = body_fn(uu, vv)[0]
    Nn = unit(np.cross(body_fn(np.clip(uu + e, 0, 1), vv)[0] - body_fn(np.clip(uu - e, 0, 1), vv)[0],
                       body_fn(uu, np.clip(vv + e, 0, 1))[0] - body_fn(uu, np.clip(vv - e, 0, 1))[0]))
    Nn = np.where((Nn * D).sum(-1, keepdims=True) < 0, -Nn, Nn)
    out = [make(P[i], Nn[i], i) for i in range(n) if keep(P[i], Nn[i])]
    return [m for m in out if m is not None]


def with_front(f, front=0.35):
    f.front = front
    return f


def knit(d, n, amp, seed=0):
    """뜨개 · 뽀글이 털의 둥근 매듭들: 가장 가까운 매듭 중심까지의 거리로 볼록."""
    from scipy.spatial import cKDTree
    dist, _ = cKDTree(fib(n)).query(d)
    s = np.sqrt(4 * np.pi / n) * 0.62
    return amp * (1 - np.clip(dist / s, 0, 1.2) ** 2)


def paw(ch, px, py, rx, ry, col, y, tilt=0, depth=None, toes=0, **k):
    def h(q):
        if not toes:
            return 0 * q.u
        a = q.L[..., 0]
        return -0.03 * sum(np.exp(-((a - t) / 0.05) ** 2) for t in np.linspace(-0.35, 0.35, toes)) * (q.L[..., 2] < 0.1) * q.front
    return ch.add(ball(px, py, rx, ry, y=y, depth=depth or rx, R=rot(y=tilt)), col, res=(28, 18), tile=(384, 256), height=h, **{**FURRY, **k})


# ---------- 일반 37종 ----------
@recipe('gwiyo', '귀요')
def _(ch):
    c = (220, 258)
    hole = lambda q: np.minimum(np.hypot(q.px - 218, q.py - 355) - 20, np.maximum(np.abs(q.px - 218) - 9.5, np.abs(q.py - 394) - 40))

    def col(q):
        P = q.P - W(*c)
        C = mix(GOLD, GOLD2, 0.5 + 0.5 * noise(P * np.array([2, 2, 26]), 1, 3))
        C = mix(C, '#f3d493', 0.35 * q.spot(150, 170, 90, 60, -30, 0.9))
        d = np.where(q.front, hole(q), 99)
        C = mix(C, '#f0cf8a', 0.7 * (1 - sm(2, 7, np.abs(d - 4))))
        return mix(C, '#3a220d', 1 - sm(-2, 1, d))

    ch.add(body(*c, 181, 179), col, mat='metal', height=lambda q: np.where(q.front, 0.05 * sm(-3, 4, hole(q)) - 0.012 * sm(4, 10, hole(q)), 0),
           **BODY)
    ch.add(ring(W(220, 254), 0.925, 0.075, rot(x=11)), brushed('#f0cb8c'), res=(14, 72), tile=(128, 1024), mat='metal')
    metal_ring(ch, 219, 46, 38, 13.5)
    ch.add(ball(219, 84, 34, 10), brushed(GOLD), res=(20, 10), tile=(128, 64), mat='metal')
    ch.face(185, 264, 211, 6.8, (225, 224), 38)


@recipe('kuru', '쿠르')
def _(ch):
    b = [(225, 235, 0, 112), (225, 152, 0, 97), (82, 170, .05, 60), (68, 250, 0, 64), (345, 188, .05, 66), (368, 252, 0, 65), (200, 305, -.05, 76),
         (290, 300, 0, 68), (125, 290, 0, 66), (150, 215, -.22, 80), (300, 225, -.22, 78), (225, 250, -.28, 85), (150, 200, .3, 80),
         (300, 200, .3, 80), (225, 260, .35, 90), (225, 170, .2, 85)]
    f = star(W(222, 232), [(*W(x, y, d), r / 200) for x, y, d, r in b], k=44)

    def col(q):
        C = grad(q, '#ffffff', '#e6eaf4', 60, 420, 0.2)
        return mix(C, '#d9dfee', 0.35 * sm(0.1, 0.9, q.n(2.6, 2, 3)))
    ch.add(f, col, res=(128, 80), tile=(2048, 1024), fur=(7000, 0.04, 0.007, 0.6), height=lambda q: 0.02 * q.n(5, 3), fiber=0.07, fiber_len=0.12)
    ch.face(195, 256, 227, 5.5, (226, 236), 30)


@recipe('mori', '모리')
def _(ch):
    def col(q):
        C = grad(q, '#8fae4b', '#3f5f2b', 30, 420, 0.25)
        C = mix(C, '#b0c765', 0.45 * q.spot(130, 100, 150, 120, -30, 0.95))
        return C * (1 + 0.22 * q.n(16, 3))[..., None]
    ch.flow = W(219, 230, -1.05)
    ch.add(body(220, 221, 200, 194), col, fiber=0.34, fiber_dir='flow', fiber_len=0.1, bump=1.5, fur=(20000, 0.105, 0.0085, 0.52), vary=0.08, **BODY)
    ch.face(178, 260, 226, 7, (219, 240), 40, ink='#2e2a18')


@recipe('nyamo', '냐모')
def _(ch):
    org, cream = '#f7bd7c', '#fdebd3'

    def col(q):
        C = mix(org, '#f9cf9c', sm(-0.6, 0.8, -q.z + 0.35 * q.n(3, 2)))
        C = mix(C, '#fbdcb6', sm(-0.2, 0.9, -q.z) * 0.7)
        stripe = sum(np.exp(-((q.px - 208 - s * 34 * (0.7 + 0.5 * sm(170, 40, q.py))) / 7.5) ** 2) for s in (-1, 0, 1))
        C = mix(C, '#e0934a', 0.75 * stripe * sm(118, 85, q.py + 8 * q.n(6)))
        side = np.maximum(np.exp(-((q.py - 190) / 9) ** 2), np.exp(-((q.py - 235) / 9) ** 2)) * sm(0.72, 0.9, np.abs(q.x + 0.06))
        C = mix(C, '#e59f58', 0.5 * side)
        return mix(C, cream, np.maximum(q.spot(208, 205, 150, 75, 0, 0.35, 0.18), q.spot(208, 300, 170, 130, 0, 0.35, 0.15)))
    ch.add(body(208, 232, 206, 194, shape=squat(0.05)), col, fur=(6500, 0.055, 0.0065, 0.75), **FURRY, **BODY)
    for x, t, s in ((95, -14, -1), (318, 14, 1)):
        ear(ch, x, 70, 54, 68, '#f5bd7c', '#f2a08c', tilt=t, y=-0.02, point=0.72, pin=(0.62, 0.62), fur=(500, 0.05, 0.006, 0.7), down=0.12)
    ch.add(tube([W(370, 240, .55), W(415, 290, .2), W(412, 345, -.3), W(338, 356, -.62)], [.13, .19, .22, .235]), lambda q: mix('#f8cd9b', '#efaa64', sm(0.2, 0.9, q.n(2, 2))),
           res=(22, 28), tile=(512, 512), fur=(1300, 0.055, 0.0065, 0.7), **FURRY)
    ch.face(167, 252, 182, 7.2, (209, 195), 40)
    ch.whiskers([((114, 190), (138, 194)), ((116, 217), (140, 210)), ((280, 194), (304, 190)), ((278, 209), (302, 217))])


@recipe('huu', '후우')
def _(ch):
    brown, cream = '#c9a593', '#fbeadb'
    face = lambda q: np.minimum(np.minimum(q.ell(150, 170, 72, 66, 12), q.ell(290, 170, 72, 66, -12)), q.ell(220, 205, 118, 68))
    f = with_front(body(220, 245, 188, 186, shape=squat(0.07)))

    def col(q):
        C = mix(brown, '#b58f7d', 0.5 + 0.5 * q.n(4, 2))
        return mix(C, cream, (1 - sm(0.9, 1.08, face(q) + 0.05 * q.n(9, 2))) * q.front)
    ch.flow = W(220, 180, -1)
    ch.add(f, col, fur=(5500, 0.075, 0.008, 0.72), **FURRY, **BODY)

    from core import Q

    def keep(P, N):
        q = Q(P[None], P[None], np.zeros(1), np.zeros(1))
        T = P + (np.array([0, 0, -.22]) if P[2] < .5 else 0)
        q2 = Q(T[None], T[None], np.zeros(1), np.zeros(1))
        return not (P[1] < 0 and min(face(q)[0], face(q2)[0]) < 1.10) and P[2] > -0.98

    def make(P, N, i):
        r = ch.rng
        s = (0.115 if P[2] > 0.35 else 0.15 + 0.055 * (abs(P[0]) > 0.6)) * r.uniform(0.9, 1.15)
        down = np.array([P[0] * 0.5, P[1] * 0.2, -1.0]) if P[2] < 0.5 else P - ch.flow
        return frame(P - N * 0.01, N, down, lift=5, scale=(s * 1.05, s, s * 1.3), spin=r.normal(0, 7))
    feather = blob((0, 0, -0.6), (0.62, 0.16, 1.0), shape=lambda d, L: L * np.stack([1 - 0.35 * d[..., 2] ** 2 + 0.12 * d[..., 2], 1 + 0 * d[..., 2], 1 + 0 * d[..., 2]], -1))
    vein = lambda q: np.exp(-(q.L[..., 0] / 0.07) ** 2)
    ch.add(feather, lambda q: mix(mix('#d3b2a0', '#bb9583', sm(-0.2, 1, q.L[..., 2])), '#dcc0af', 0.6 * vein(q) + 0.5 * sm(-0.6, -0.95, q.L[..., 2])),
           res=(8, 5), tile=(256, 256), inst=scatter(ch, f, 560, keep, make), fiber=0.2, fiber_len=0.35,
           fiber_dir=lambda P: np.stack([np.sign(P[:, 0]) * 0.8, 0 * P[:, 0], -1 + 0 * P[:, 0]], -1), height=lambda q: 0.05 * vein(q))
    for s, pts in ((-1, [(140, 72, 62, 22), (92, 30, 40, 17), (88, 60, 34, 14)]), (1, [(300, 72, 62, 22), (347, 30, 40, 17), (352, 60, 34, 14)])):
        for (x, y, _, w), (tx, ty) in zip(pts[1:], ((60 if s < 0 else 380, 4), (62 if s < 0 else 378, 58))):
            leaf(ch, (145 if s < 0 else 295, 88), (tx + s * -8, ty), w * 1.7, '#d9b7a3', '#efd6c5', y=(-.1, -.2), thick=0.4, veins=7)
    ch.face(179, 272, 187, 7.2)
    ch.add(blob(ch.hit(226, 205)[0] + np.array([0, -.03, 0]), (.075, .085, .09), shape=lambda d, L: L * np.stack([1 + .35 * d[..., 2] - .25 * d[..., 2] ** 2, 1 + .2 * d[..., 2], 1 + 0 * d[..., 2]], -1)),
           lambda q: mix('#f0c65a', '#c58f2c', sm(0, 1, -q.L[..., 2])), res=(16, 12), tile=(128, 64), mat='soft', group='Nose', solid=False)


@recipe('chiko', '치코')
def _(ch):
    org, cream = '#f6bd6c', '#fdf0e0'

    def shape(d, L):
        L = squat(0.05)(d, L)
        for s in (-1, 1):
            k = np.linalg.norm(d - unit(np.array([s * 0.62, -0.78, 0.03])), axis=-1)
            L = L * (1 + 0.075 * np.exp(-(k / 0.36) ** 2))[..., None]
        return L

    def col(q):
        C = mix(org, '#f1ab55', 0.5 + 0.5 * q.n(2.5, 2))
        m = np.maximum.reduce([q.spot(112, 236, 96, 48, 8, .22, .14), q.spot(318, 236, 90, 48, -8, .22, .14), q.spot(222, 345, 128, 112, 0, .25, .14),
                               q.spot(222, 262, 74, 70, 0, .3, .1)])
        C = mix(C, cream, m)
        # 머리에서 등까지 이어지는 줄무늬 셋
        for x0, k in ((186, -.10), (225, 0), (263, .10)):
            x = x0 + (q.py - 90) * k
            C = mix(C, '#6d4a2b', (1 - sm(9, 13.5, np.abs(q.px - x) + 2.5 * q.n(9))) * np.where(q.y < 0, 1 - sm(106, 118, q.py), 1 - sm(230, 260, q.py)))
        return C
    ch.add(body(220, 245, 203, 188, shape=shape), col, fur=(6500, 0.055, 0.0065, 0.75), **FURRY, **BODY)
    ear(ch, 103, 68, 58, 56, '#f6c07a', '#f08d78', tilt=-16, y=0.02, fur=(500, .05, .006, .7), pin=(.66, .68), down=.06, depth=.5)
    ear(ch, 330, 58, 56, 56, '#f6c07a', '#f08d78', tilt=16, y=0.02, fur=(500, .05, .006, .7), pin=(.66, .68), down=.06, depth=.5)
    ch.add(ball(330, 330, 34, 30, y=0.92), '#f7c988', res=(20, 14), tile=(128, 128), fur=(300, .05, .006, .7), **FURRY)
    ch.face(177, 276, 177, 8, (227, 199), 40, nose=(227, 182, 13, 11, '#f3a596'))


@recipe('dochi', '도치')
def _(ch):
    f = with_front(body(220, 221, 172, 172))
    skin = lambda px, py: np.hypot((px - 220) / 142, (py - 236) / (150 if py > 236 else 124))

    def col(q):
        e = np.hypot((q.px - 220) / 146, (q.py - 236) / np.where(q.py > 236, 154, 128)) + 0.05 * q.n(8, 2)
        return mix('#7f5538', '#fdeadb', (1 - sm(0.94, 1.06, e)) * q.front)
    ch.flow = W(220, 200, -0.9)
    ch.add(f, col, fur=(6500, 0.075, 0.0075, 0.7), **FURRY, **BODY)

    def keep(P, N):
        return not (P[1] < 0 and skin(P[0] * 200 + 220, 220 - P[2] * 200) < 0.98)

    def make(P, N, i):
        s = ch.rng.uniform(0.9, 1.15)
        away = unit(N * 1.0 + np.array([0, 0.45, 0.0]) + unit(np.array([P[0], 0, P[2]]) + 1e-6) * 0.35)
        side = unit(np.cross(away, np.array([0.1, 1, 0.2])))
        M = np.eye(4)
        M[:3, 0], M[:3, 1], M[:3, 2] = side, np.cross(away, side), away
        M[:3, :3] *= np.array([0.057, 0.045, 0.165]) * s
        M[:3, 3] = P + away * 0.055
        return M
    spike = blob((0, 0, 0), 1, shape=lambda d, L: L * np.stack([(1 - 0.45 * d[..., 2]), (1 - 0.45 * d[..., 2]), 1 + 0 * d[..., 2]], -1))
    ch.add(spike, lambda q: mix('#8f6246', '#dcae89', sm(-0.5, 0.75, q.L[..., 2]) * 0.8 + 0.25 * np.abs(q.L[..., 0])), res=(6, 5), tile=(256, 256),
           inst=scatter(ch, f, 760, keep, make), fiber=0.18, fiber_len=0.4, fiber_dir=lambda P: np.array([0, 0, 1.0]) + 0 * P)
    for x, t in ((115, -18), (324, 18)):
        ear(ch, x, 137, 38, 36, '#e9c5ae', '#f7c4b6', tilt=t, y=-0.66, pin=(.68, .68), down=0, depth=.5, fur=(300, .04, .006, .7))
    ch.face(173, 268, 194, 7.5, (220, 212), 40, nose=(221, 198, 11, 10, '#7a4a33'))


def crater_field(ch, c, r, spots, back=12):
    """구 위의 크레이터: (방향, 각반지름)들."""
    out = []
    for px, py, cr in spots:
        x, z = (px - c[0]) / r, (c[1] - py) / r
        m = np.hypot(x, z)
        if m > 0.96:
            x, z = x / m * .96, z / m * .96
        out.append((np.array([x, -np.sqrt(1 - x * x - z * z), z]), cr / r))
    for d in fib(back * 3):
        if d[1] > 0.25 and ch.rng.random() < 0.55:
            out.append((d, ch.rng.uniform(.06, .22)))
    return out


@recipe('luna', '루나')
def _(ch):
    c = (220, 220)
    cr = crater_field(ch, c, 212, [(114, 116, 47), (199, 44, 26), (350, 108, 19), (50, 192, 18), (354, 280, 39), (87, 310, 20), (284, 358, 25), (404, 225, 12)])

    def dep(d):
        h = 0
        for k, r in cr:
            t = np.linalg.norm(d - k, axis=-1) / r
            h = h - 0.30 * r * (1 - sm(0.5, 1.0, t)) + 0.05 * r * np.exp(-((t - 1.08) / 0.13) ** 2)
        return h

    def col(q):
        d = unit(q.P - W(*c))
        C = mix('#f8eab4', '#edd68d', 0.5 + 0.5 * q.n(1.8, 3))
        return mix(C, '#dfc06c', np.clip(-dep(d) * 16, 0, 1) * .75)
    ch.add(body(*c, 212, 212, shape=lambda d, L: L * (1 + dep(d))[..., None]), col, res=(144, 90), tile=(2048, 1024), height=lambda q: 0.012 * q.n(9, 3), **{**FELT, 'fiber': .07})
    ch.face(180, 274, 185, 7.6, (227, 198), 40)


@recipe('toto', '토토')
def _(ch):
    A = rot(y=-13).T

    def col(q):
        p = (q.P - W(220, 220)) @ A.T
        t = p[..., 2] * 2.35 + .32 * q.n(1.6, 2) + .35
        s = np.abs(t % 1 - .5) * 2
        C = mix('#d6b0dd', '#c59ad0', .5 + .5 * q.n(3, 2))
        return mix(mix(C, '#f8cdbd', .9 * sm(.62, .9, s)), '#e4c8e6', .5 * sm(.3, .5, s) * (1 - sm(.62, .8, s)))
    ch.add(body(220, 220, 170, 175), col, **FELT, **BODY)
    R = rot(y=-17) @ rot(x=13)
    f = ring(W(220, 224), 1.075, .1, R, n=24, flat=.32)
    ch.add(f, lambda q: mix('#f7d3bf', '#e8b49e', .5 - .5 * np.cos(np.arctan2(q.L[..., 1], q.L[..., 0]) * 6)), res=(16, 96), tile=(256, 1024),
           height=lambda q: .012 * np.cos(np.arctan2(q.L[..., 1], q.L[..., 0]) * 6), fiber=.06, fiber_len=.1, ao=False)
    ch.face(179, 248, 174, 6.2, (214, 184), 30)


@recipe('sunny', '써니')
def _(ch):
    def col(q):
        C = mix('#fdd660', '#f7bd3f', sm(-.7, .8, -q.z + .3 * q.n(2, 2)))
        for x in (134, 312):
            C = mix(C, '#f79a55', .75 * q.spot(x, 226, 36, 30, 0, .7))
        return C
    ch.add(body(218, 226, 165, 160, depth=135), col, fur=(3500, .035, .005, .7), **FELT, **BODY)

    def ray(d, L):
        return L * np.stack([1 - .62 * sm(-.5, 1, d[..., 2]), 1 - .55 * sm(-.5, 1, d[..., 2]), 1 + 0 * d[..., 2]], -1)
    inst = []
    for i in range(13):
        a = TAU * i / 13
        M = np.eye(4)
        M[:3, :3] = rot(y=np.degrees(a))
        M[:3, 3] = W(218, 226, .03) + np.array([np.sin(a), 0, np.cos(a)]) * .83
        inst.append(M)
    ch.add(blob((0, 0, 0), (.25, .19, .275), shape=ray), lambda q: mix('#f6b02c', '#fbc64a', sm(-.4, .9, q.L[..., 2] + .3 * q.n(5, 2))), res=(20, 14), tile=(512, 256),
           inst=inst, **FELT)
    ch.face(178, 266, 201, 7.4, (222, 213), 40)


@recipe('suri', '수리')
def _(ch):
    c = W(219, 255)

    def col(q):
        p = q.P - c
        lon = np.arctan2(p[..., 0], -p[..., 1])
        z = p[..., 2] / .91
        wav = .06 * np.sin(z * 15 + 3 * np.round(lon * 7 / TAU)) * np.sqrt(np.clip(1 - z * z, 0, 1)) + .09 * q.n(6, 2)
        s = np.abs(((lon + wav) * 7 / TAU + .5) % 1 - .5) * 2      # 정면은 밝은 띠
        light = mix('#b5d152', '#a1c245', .5 + .5 * q.n(4, 3))
        C = mix(light, '#3f7a31', sm(.62, .70, s))
        C = mix(C, '#356b2a', .6 * sm(-.2, .6, q.n(5, 2)) * sm(.70, .82, s))
        return mix(C, '#86a83f', 1 - sm(.0, .12, 1 - np.abs(z)))
    ch.add(body(219, 255, 183, 181, shape=lambda d, L: L * (1 - .05 * np.exp(-((d[..., 2] - 1) / .02) ** 2))[..., None]), col, **{**FELT, 'fiber': .08}, **BODY)
    stem(ch, [(208, 78), (212, 52), (232, 34), (258, 42), (281, 32), (283, 12), (262, 6)], [13, 11, 9.5, 8.5, 7.5, 6.5, 5], lambda q: mix('#8bb143', '#6d9433', .5 + .5 * q.n(8)))
    ch.face(179, 261, 212, 6.6, (221, 223), 36)


@recipe('mellu', '멜루')
def _(ch):
    from scipy.spatial import cKDTree
    c = W(220, 250)
    pts = unit(fib(300) + ch.rng.normal(0, .04, (300, 3)))
    tree = cKDTree(pts)

    def net(P):
        d, _ = tree.query(unit(P - c + .02 * noise(P, 6)[..., None]), k=2)
        return 1 - sm(.018, .046, d[..., 1] - d[..., 0])
    ch.add(body(220, 250, 187, 187), lambda q: mix(mix('#dbe07e', '#c8d068', .5 + .5 * q.n(6, 2)), '#efe0a4', net(q.P)), height=lambda q: .028 * net(q.P), res=(96, 60), tile=(2048, 1024),
           **{**FELT, 'fiber': .06})
    g = lambda q: mix('#b9cc55', '#9db544', .5 + .5 * q.n(5, 2))
    stem(ch, [(220, 74), (221, 45), (221, 20)], [19, 14, 13], g, mat='soft')
    stem(ch, [(140, 17), (180, 24), (221, 21), (262, 20), (301, 14)], [12, 11, 14, 11, 12], g, mat='soft', fiber_dir=lambda P: np.array([1.0, 0, .1]) + 0 * P)
    ch.face(180, 264, 210, 7.2, (222, 222), 38)


@recipe('riru', '리루')
def _(ch):
    ch.add(body(222, 194, 189, 186), lambda q: mix(mix('#fdf0ec', '#f4d9d6', .5 + .5 * q.n(1.8, 3)), '#ffffff', .5 * q.spot(170, 70, 90, 50, -20, .9)), mat='gloss',
           height=lambda q: .008 * noise(q.P * np.array([3, 3, 1.5]), 3, 2), fiber=.02, fiber_len=.2, fiber_dir='flow', **BODY)
    c, r = W(220, 222), np.array([1.0, 1.0, 1.0])

    def shell(u, v):
        a = (u - .5) * TAU
        a = a - .2 * np.sin(a)
        top = 94 - 23 * np.cos(a) + 2.5 * np.sin(a * 19) + 2 * np.sin(a * 11 + 1)   # 바닥에서 잰 껍질 끝의 각도: 앞이 낮다
        t = np.clip(v / .9, 0, 1)
        phi = np.radians(top) * t
        d = np.stack([np.sin(a) * np.sin(phi), -np.cos(a) * np.sin(phi), -np.cos(phi)], -1)
        edge = sm(1, .93, t)
        R = 1.0 + knit(d, 300, .075) * edge
        R = R - .20 * np.clip((v - .9) / .1, 0, 1)
        return d * R[..., None] * r + c, np.stack([d[..., 0], t, knit(d, 300, 1)], -1)

    def col(q):
        C = mix('#dd4f50', '#f78d80', sm(.1, 1, q.L[..., 2] + .25 * q.n(9, 2)))
        return mix(C, '#fbd9ac', sm(.93, .985, q.L[..., 1]))
    ch.add(shell, col, res=(180, 70), tile=(1536, 640), fiber=.09, fiber_len=.07)
    ch.face(174, 270, 164, 8, (223, 178), 42)


@recipe('popo', '포포')
def _(ch):
    cream, green = '#fbf1dc', '#bfd0b3'

    def glaze(q):
        C = mix(cream, '#efe0c2', .5 + .5 * q.n(2, 3))
        edge = 128 + 14 * noise(q.P * np.array([1, 1, 0]), 5, 2) + 22 * np.abs(noise(q.P * np.array([1, 1, 0]), 2.2))
        return mix(C, mix(green, '#a9c2a0', .5 + .5 * q.n(5, 2)), .95 * (1 - sm(edge, edge + 26, q.py)))
    G = dict(mat='gloss', fiber=.015)
    ch.add(body(218, 250, 158, 157), glaze, **G, **BODY)
    ch.add(lathe(W(217, 128), [(.0, .02), (.52, .0), (.545, .025), (.53, .055), (.0, .06)]), '#f7e9c8', res=(56, 14), tile=(512, 64), ao=False, **G)
    ch.add(lathe(W(217, 120), [(.0, 0), (.5, .0), (.495, .03), (.42, .13), (.25, .22), (.0, .26)]), lambda q: mix('#c3d4b8', '#aac39f', .5 + .5 * q.n(5, 3)), res=(56, 18), tile=(768, 192), **G)
    ch.add(ball(218, 57, 32, 27), lambda q: mix('#bfd0b3', '#a6be9b', .5 + .5 * q.n(5, 2)), res=(28, 18), tile=(256, 128), **G)
    ch.add(tube([W(100, 262), W(62, 220), W(42, 172), W(12, 141)], [.2, .15, .12, .118], cap=.1), lambda q: mix(cream, '#efe0c2', .5 + .5 * q.n(2, 2)), res=(20, 24), tile=(256, 256), **G)
    ax = unit(np.array([-.72, 0, .70]))
    R = np.stack([np.array([.70, 0, .72]), np.array([0, 1.0, 0]), ax], 1)
    ch.add(blob(W(15, 144), (.122, .122, .035), R), lambda q: mix('#fbf3e0', '#8a7355', 1 - sm(.55, .72, np.hypot(q.L[..., 0], q.L[..., 1]))), res=(24, 12), tile=(128, 128), **G)
    ch.add(tube([W(338, 186), W(374, 140), W(410, 148), W(424, 190), W(410, 238), W(368, 272)], [.085, .08, .078, .078, .08, .09]), lambda q: mix(cream, '#efe0c2', .5 + .5 * q.n(2, 2)),
           res=(16, 36), tile=(192, 512), **G)
    ch.face(180, 257, 217, 6.6, (218, 228), 34)


@recipe('tangerine', '귤')
def _(ch):
    from scipy.spatial import cKDTree
    c = W(220, 252)
    tree = cKDTree(unit(fib(2600) + ch.rng.normal(0, .012, (2600, 3))))
    pore = lambda q: np.exp(-(tree.query(unit(q.P - c))[0] / .012) ** 2)

    def shape(d, L):
        t = np.arccos(np.clip(d[..., 2], -1, 1))
        L = L.copy()
        L[..., 2] -= .10 * np.exp(-(t / .22) ** 2)
        return L * (1 + .008 * np.cos(9 * np.arctan2(d[..., 0], d[..., 1])) * np.exp(-(t / .5) ** 2))[..., None]
    ch.add(body(220, 252, 194, 186, shape=shape), lambda q: mix(mix('#ff9a0a', '#f57a06', sm(-.7, .8, -q.z + .3 * q.n(2, 2))), '#e06405', .12 * pore(q)), mat='soft',
           height=lambda q: -.007 * pore(q), **BODY)
    stem(ch, [(212, 86), (214, 62), (221, 42)], [10, 7, 9], '#8d8138')
    leaf(ch, (226, 66), (378, 32), 40, '#6f9f31', '#b7d070', bend=.06, y=(-.02, -.12), mat='soft', veins=5)
    ch.face(178, 265, 210, 7.2, (221, 220), 38)


@recipe('baseball', '도도')
def _(ch):
    c, r = W(219, 221), 1.065
    ch.add(body(219, 221, 213, 213), lambda q: mix('#fbf3e6', '#efe2d0', .5 + .5 * q.n(1.6, 3)), mat='soft', height=lambda q: .003 * q.n(26, 2), fiber=.02, **BODY)
    a_, b_, cc = .79, .21, 2 * np.sqrt(.79 * .21)

    def seam(t):
        p = np.stack([a_ * np.cos(t) + b_ * np.cos(3 * t), a_ * np.sin(t) - b_ * np.sin(3 * t), cc * np.sin(2 * t)], -1)
        return unit(np.stack([(p[..., 0] - p[..., 1]) * .7071, -p[..., 2], (p[..., 0] + p[..., 1]) * .7071], -1))
    # 앞에서 두 솔기가 좌우로 보이게 돌린다
    turn = rot(y=90) if abs(seam(np.array([np.pi / 4]))[0][0]) < abs(seam(np.array([np.pi / 4]))[0][2]) else np.eye(3)
    S = lambda t: seam(t) @ turn.T
    T = np.linspace(0, TAU, 64, endpoint=False)
    ch.add(tube(S(T) * r * .999 + c, [.008], closed=True), '#cbb79c', res=(6, 160), tile=(32, 512), ao=False, solid=False)
    dense = S(np.linspace(0, TAU, 4000))
    seg = np.r_[0, np.cumsum(np.linalg.norm(np.diff(dense, axis=0), axis=1))]
    n = 76
    inst = []
    for i in range(n):
        t = np.interp((i + .5) / n * seg[-1], seg, np.linspace(0, TAU, 4000))
        p, q_ = S(np.array([t]))[0], S(np.array([t + .01]))[0]
        fwd = unit(q_ - p)
        side = unit(np.cross(fwd, p))
        for s in (-1, 1):
            z = unit(side * s * .8 + fwd * .55)
            M = np.eye(4)
            M[:3, 2], M[:3, 1] = z, unit(np.cross(p, z)) * -1
            M[:3, 0] = np.cross(M[:3, 1], z)
            M[:3, 3] = c + unit(p + z * .055) * (r + .004)
            inst.append(M)
    ch.add(blob((0, 0, 0), (.0145, .0145, .062)), lambda q: mix('#d8393a', '#b8262b', .5 + .5 * np.sin(q.L[..., 2] * 24 + q.L[..., 0] * 5)), res=(7, 6), tile=(64, 64), inst=inst)
    ch.face(179, 264, 195, 7.2, (221, 208), 36)


@recipe('otter', '튜브를 한 수달')
def _(ch):
    br, cream = '#a67d60', '#fbe9d5'

    def col(q):
        C = mix(br, '#94694d', .5 + .5 * q.n(3, 2))
        return mix(C, cream, np.maximum(q.spot(211, 150, 132, 48, 0, .12, .1), q.spot(211, 235, 104, 95, 0, .2, .1)))
    ch.flow = W(212, 118, -.9)
    ch.add(body(210, 220, 180, 207, depth=172, shape=squat(.02)), col, fur=(6000, .055, .0065, .75), **FURRY, **BODY)
    for x, s in ((106, -1), (317, 1)):
        ear(ch, x, 46, 33, 33, br, '#85593f', tilt=s * 25, y=0, depth=.6, pin=(.6, .6), down=.1, fur=(300, .045, .006, .7))
    R = rot(x=9)

    def tube_col(q):
        a = np.arctan2(q.P[..., 0] - W(210, 0)[0], -q.P[..., 1])
        g = np.exp(-(((a * 14 / TAU) % 1 - .5) / .035) ** 2)
        return mix(mix('#98e6cd', '#7bd3b9', .5 + .5 * q.n(2)), '#5fbea4', .6 * g)

    def tube_h(q):
        a = np.arctan2(q.P[..., 0] - W(210, 0)[0], -q.P[..., 1])
        return -.03 * np.exp(-(((a * 14 / TAU) % 1 - .5) / .05) ** 2)
    ch.add(ring(W(210, 296), .93, .235, R, n=20, ry=.93), tube_col, res=(24, 84), tile=(512, 1024), mat='gloss', height=tube_h)
    for x, t in ((117, 18), (304, -18)):
        paw(ch, x, 247, 46, 37, br, -.93, tilt=t, depth=40, toes=3, fur=(500, .045, .006, .7))
    ch.add(tube([W(330, 330, .7), W(400, 275, .85), W(425, 210, .8)], [.2, .15, .08]), br, res=(18, 18), tile=(256, 256), fur=(500, .045, .006, .7), **FURRY)
    ch.face(167, 257, 109, 6.6, (212, 125), 42, 'w', nose=(212, 113, 13, 9, '#5a3524'))
    for x, y in ((143, 128), (157, 130), (149, 137), (268, 137), (274, 128), (282, 127)):
        ch.dot(x, y, .0095, '#7a5236', group='Body', res=(8, 6), tile=(16, 16), keep=False)


@recipe('yarn', '실타래')
def _(ch):
    c = W(219, 221)
    tw = lambda q, k=150: np.sin(q.L[..., 2] * k + np.arctan2(q.L[..., 1], q.L[..., 0]) * 2)
    pk, dk = '#f0a8a6', '#dc8688'
    base_n = unit(np.array([-.45, .25, .85]))
    ch.add(body(219, 221, 199, 199), lambda q: mix(pk, dk, .5 + .5 * np.sin((q.P - c) @ base_n * 62)), height=lambda q: .022 * np.sin((q.P - c) @ base_n * 62), **{**FELT, 'fiber': .12}, **BODY)
    # 실 묶음: (감는 축, 축을 따라 민 거리들). 얼굴 앞(가운데)은 비워 둔다.
    groups = [((.30, -.30, .90), (.42, .50, .58, .66)), ((-.42, -.35, .84), (.40, .48, .56, .64)), ((.50, -.35, -.80), (.36, .44, .52, .60, .68)), ((-.45, -.30, -.84), (.44, .52, .60, .68)),
              ((.95, -.25, .2), (.55, .63, .71)), ((-.95, -.25, .1), (.58, .66, .74)), ((.2, .95, .3), (.1, .2, .3, .4, .5)), ((-.5, .8, .4), (.25, .35, .45, .55)), ((.6, .7, -.4), (.2, .3, .4, .5))]
    for g, (ax, offs) in enumerate(groups):
        ax = unit(np.array(ax, float))
        R0 = .985 + .016 * (g % 3)
        look = ax @ unit(np.array([0, -1.0, .1]))
        e1 = unit(np.cross(ax, [0.3, .2, .9]))
        e2 = np.cross(ax, e1)
        for o in np.arange(offs[0], offs[0] + .083 * len(offs), .083):
            if abs(look - o) < .27:       # 얼굴을 가로지르는 실은 뺀다
                continue
            a = np.arange(28) * TAU / 28
            p = ax * o * R0 + (np.cos(a)[:, None] * e1 + np.sin(a)[:, None] * e2) * R0 * np.sqrt(1 - o * o)
            ch.add(tube(p + c, [.048], closed=True), lambda q: mix(pk, dk, .35 + .35 * tw(q)), res=(7, 60), tile=(48, 640), height=lambda q: .01 * tw(q), fiber=.1, fiber_len=.06, ao=False)
    ch.add(tube([W(330, 352, -.72), W(368, 376, -.62), W(402, 356, -.52), (W(398, 322, -.5))], [.05]), lambda q: mix(pk, dk, .35 + .35 * tw(q, 22)), res=(10, 24), tile=(64, 256), height=lambda q: .01 * tw(q, 22), fiber=.1)
    ch.face(174, 262, 192, 7.4, (218, 204), 38)


@recipe('tori', '토리')
def _(ch):
    wh = '#fffaf6'
    soft = lambda q: mix(wh, '#f0e2dc', sm(-.1, 1.1, -q.z * .7 + .4 * q.n(2, 2)))
    ch.add(body(208, 268, 181, 162, shape=squat(.06)), soft, fur=(7500, .06, .0065, .72), **{**FURRY, 'fiber': .06}, **BODY)
    for x, t in ((156, -7), (274, 9)):
        ear(ch, x, 76, 50, 78, '#fffaf6', '#fbbdb0', tilt=t, y=0, pin=(.48, .60), down=.10, depth=.5, fur=(700, .05, .006, .7), fiber={**FURRY, 'fiber': .06})
    ch.add(ball(383, 350, 33, 34, y=.25), soft, res=(24, 16), tile=(256, 128), fur=(700, .055, .006, .55), **{**FURRY, 'fiber': .06})
    ch.face(168, 252, 223, 7, (210, 239), 40, 'w', nose=(210, 226, 10, 8.5, '#f4a99d'))


@recipe('mupu', '무푸')
def _(ch):
    br, dk, cr = '#bd9672', '#6b4d3b', '#f3dcba'

    def col(q):
        C = mix(br, '#a98261', .5 + .5 * q.n(3, 2))
        C = mix(C, cr, np.maximum.reduce([q.spot(130, 152, 78, 32, -14, .3, .12), q.spot(284, 152, 78, 32, 14, .3, .12), q.spot(206, 262, 118, 84, 0, .4, .14)]))
        C = mix(C, dk, np.maximum(q.spot(121, 183, 66, 36, -24, .16, .1), q.spot(291, 183, 66, 36, 24, .16, .1)))
        C = mix(C, br, q.spot(206, 128, 18, 44, 0, .4, .1))
        return mix(C, cr, q.spot(206, 203, 38, 26, 0, .3))
    ch.add(body(205, 230, 198, 180, shape=squat(.05)), col, fur=(7500, .062, .007, .74), **FURRY, **BODY)
    for x, s in ((117, -1), (311, 1)):
        ear(ch, x, 76, 44, 52, br, dk, tilt=s * 16, y=0, depth=.55, pin=(.55, .58), down=.12, fur=(600, .05, .0065, .7), inner_soft=.3)
    ch.add(tube([W(300, 345, .15), W(330, 352, -.45), W(372, 318, -.62), W(402, 268, -.42)], [.2, .25, .26, .2]), lambda q: mix('#8f6b53', '#775645', .5 + .5 * q.n(3, 2)),
           res=(22, 28), tile=(512, 512), fur=(1400, .062, .007, .7), **FURRY)
    ch.face(160, 251, 177, 7, (206, 199), 42, 'w', nose=(206, 184, 13, 9.5, '#4a2e20'))


@recipe('deogi', '더기')
def _(ch):
    cr, ca = '#fdeccf', '#dc9a4c'

    def col(q):
        C = mix(cr, '#f8deb4', sm(0, 1.1, -q.z + .35 * q.n(2, 2)))
        m = np.where(q.y < .35, 1 - sm(.88, 1.1, q.ell(290, 100, 62, 88, -28) + .08 * q.n(8, 2)), 0)
        m = np.maximum(m, np.where(q.y < .1, 1 - sm(.85, 1.1, q.ell(128, 66, 34, 40, 30) + .08 * q.n(8, 2)), 0))
        m = np.maximum(m, np.where(q.y > 0, 1 - sm(.88, 1.1, q.ell(150, 250, 80, 65) + .08 * q.n(8, 2)), 0))
        return mix(C, ca, m)
    ch.add(body(208, 220, 187, 179, shape=squat(.05)), col, fur=(6500, .055, .0065, .75), **FURRY, **BODY)
    lob = lambda q: mix(ca, '#c98640', .5 + .5 * q.n(3, 2))
    ch.add(tube([W(128, 58, -.18), W(80, 92, -.38), W(38, 178, -.36)], [.13, .24, .25, .19]), lob, res=(20, 24), tile=(512, 512), fur=(1100, .05, .0065, .72), **FURRY)
    ch.add(tube([W(272, 56, -.22), W(328, 92, -.42), W(376, 178, -.38)], [.14, .25, .26, .19]), lob, res=(20, 24), tile=(512, 512), fur=(1100, .05, .0065, .72), **FURRY)
    ch.add(tube([W(350, 335, .35), W(400, 335, .2), W(424, 300, .1), W(412, 268, .1)], [.15, .15, .125, .07]), '#f3cf9b', res=(18, 20), tile=(256, 256), fur=(500, .05, .006, .7), **FURRY)
    ch.face(157, 244, 180, 6.6, (201, 197), 42, 'w', nose=(201, 184, 13, 9.5, '#5a3524'))


@recipe('hechi', '헤치')
def _(ch):
    br = '#ab8165'
    ch.add(body(189, 220, 184, 177, shape=squat(.05)), lambda q: mix(br, '#987055', .5 + .5 * q.n(3, 2)), fur=(7500, .058, .007, .74), **FURRY, **BODY)

    def bill(d, L):
        L = L.copy()
        k = np.abs(d[..., 0])
        L[..., 2] *= 1 - .15 * sm(.4, .95, k)
        L[..., 2] += .06 * np.exp(-(d[..., 0] / .3) ** 2) * (d[..., 2] > 0)
        return L
    ch.flow = W(184, 175, -.9)
    ch.add(blob(W(184, 206, -.86), (.40, .27, .185), rot(x=-4), bill), lambda q: mix('#c6ada0', '#b2988c', .5 + .5 * q.n(5, 3)), res=(40, 24), tile=(512, 256), mat='soft', fiber=.04)
    for x in (131, 234):
        ch.dot(x, 169, .035, '#3d2415', glint=True)
    t = np.linspace(-1, 1, 7)
    ch.draw(np.c_[184 + t * 20, 194 + 10 * (1 - t ** 2)], .012, '#4b3228')

    def tail_h(q):
        a, b = q.L[..., 0] * 9, q.L[..., 2] * 9
        return -.012 * np.maximum(np.exp(-(((a + b) % 1 - .5) / .1) ** 2), np.exp(-(((a - b) % 1 - .5) / .1) ** 2))
    ch.add(blob(W(362, 318, .3), (.27, .10, .42), rot(y=38) @ rot(z=-14), lambda d, L: L * np.stack([1 + .25 * d[..., 2], 1 + 0 * d[..., 2], 1 + 0 * d[..., 2]], -1)),
           lambda q: mix('#a48679', '#8f7165', .5 + .5 * q.n(5, 2)), res=(30, 22), tile=(512, 256), height=tail_h, **FELT)


@recipe('sia', '시아')
def _(ch):
    ch.add(body(220, 237, 210, 198), lambda q: mix(mix('#8799d2', '#6071b7', sm(-.8, .9, -q.z + .5 * q.n(2, 3))), '#a3b3e4', .4 * sm(.1, .8, q.n(3.5, 3, 2))), **{**FELT, 'fiber': .15}, **BODY)
    R, c = rot(x=22), W(220, 66, -.18)

    def crown(u, v):
        a = (u - .5) * TAU
        k = .5 + .5 * np.cos(5 * a)
        s = v * 2
        out = np.clip(s, 0, 1)
        back = np.clip(s - 1, 0, 1)
        t = out - back                                  # 바깥벽을 올라가 끝에서 안쪽으로 내려온다
        r = .33 + .055 * t + .17 * k ** 1.3 * t ** 1.6 - np.where(s > 1, .045 * (1 - t) + .03, 0)
        z = -.05 + .15 * t + .07 * k * t
        L = np.stack([np.sin(a) * r, -np.cos(a) * r, z], -1)
        return L @ R.T + c, np.stack([np.sin(a), t, s], -1)
    ch.add(crown, lambda q: mix(mix('#7280bf', '#8f9cd4', q.L[..., 1]), '#9a86c0', .6 * sm(.85, 1, q.L[..., 1])), res=(80, 14), tile=(1024, 192), **FELT)
    ch.add(blob(c + np.array([0, 0, -.02]), (.33, .33, .05), R), lambda q: mix(mix('#8693cd', '#707fbd', .5 + .5 * q.n(4, 2)), '#5a4a5e', 1 - sm(.06, .14, np.hypot(q.L[..., 0], q.L[..., 1]))), res=(32, 10), tile=(256, 256), **FELT)
    ch.face(177, 266, 204, 7.4, (222, 217), 40)


@recipe('dia', '디아')
def _(ch):
    ch.add(body(220, 248, 157, 187, shape=lambda d, L: L * (1 - .06 * np.exp(-((d[..., 2] - 1) / .03) ** 2))[..., None]),
           lambda q: mix(mix('#ec3a32', '#cf1f22', sm(-.8, .9, -q.z + .35 * q.n(2, 2))), '#f58a72', .45 * q.spot(165, 140, 60, 80, 20, .95)), mat='gloss', fiber=.05, fiber_len=.18,
           fiber_dir=lambda P: np.array([0, 0, 1.0]) + 0 * P, bump=.25, **BODY)
    stem(ch, [(217, 74), (222, 40), (233, 10)], [11, 9, 9.5], '#8f6438')
    leaf(ch, (234, 54), (374, 62), 36, '#8caf3c', '#c4d67c', bend=.09, y=(-.02, -.12), mat='soft', veins=5)
    ch.face(184, 262, 204, 6.4, (223, 214), 37)


@recipe('komi', '코미')
def _(ch):
    c = W(220, 270)
    Rx = rot(x=90)          # 회전축을 앞(-Y)으로
    ch.add(lathe(c, [(.0, -.27), (.45, -.26), (.72, -.17), (.82, 0), (.79, .14), (.70, .215), (.655, .225), (.64, .15), (.0, .15)], Rx), brushed('#dcb06a', '#b98a4a'), res=(72, 30), tile=(1024, 512), mat='metal')
    ch.add(ring(c + np.array([0, -.205, 0]), .645, .03, Rx, n=24), brushed('#eac27d'), res=(10, 72), tile=(64, 1024), mat='metal')

    def dial(q):
        x, z = q.P[..., 0] - c[0], q.P[..., 2] - c[2]
        r, a = np.hypot(x, z), np.arctan2(x, z)
        C = mix('#fbeedd', '#f2dfc8', .5 + .5 * q.n(3, 3))
        t = np.abs((a * 40 / TAU + .5) % 1 - .5) / 40 * TAU * r
        return mix(C, '#c9a27c', (1 - sm(.003, .007, t)) * sm(.545, .55, r) * (1 - sm(.60, .605, r)))
    ch.add(lathe(c, [(.0, .16), (.3, .175), (.6, .175), (.64, .15)], Rx), dial, res=(64, 8), tile=(1536, 512), fiber=.05, fiber_len=.1, ao=False)
    for x, y, h in ((226, 155, 1), (226, 366, 1), (120, 258, 0), (328, 258, 0)):
        x = 220 + (x - 226) * 1.0 if h else x
        ch.draw([(x, y - 11), (x, y + 11)] if h else [(x - 11, y), (x + 11, y)], .019, '#6b3f22', group='Body', smooth=6, res=(8, 8), keep=False)
    n = c + np.array([0, -.235, .06])
    tip, tail = W(286, 194, -.24), W(166, 304, -.24)
    side = np.cross(unit(tip - tail), [0, 1.0, 0])
    for e, a, b in ((tip, '#e8705c', '#d2543f'), (tail, '#86a27c', '#6b8a66')):
        ch.add(tube([W(226, 250, -.24), e], [.095, .07, .035, .004], flat=.22, side=side, cap=.2), lambda q, a=a, b=b: mix(a, b, (q.L[..., 0] > 0) * .8), res=(10, 10), tile=(128, 128), group='Needle', solid=False, fiber=.06)
    ch.add(blob(W(226, 250, -.27), (.085, .05, .085)), brushed('#e2b468'), res=(20, 14), tile=(64, 64), mat='metal', group='Needle', solid=False)
    ch.add(ball(223, 92, 28, 24), brushed(GOLD), res=(24, 16), tile=(128, 128), mat='metal')
    metal_ring(ch, 223, 52, 45, 9.5)
    ch.face(186, 267, 306, 6.8, (227, 306), 26)


@recipe('mello', '멜로')
def _(ch):
    pu, dk = '#d2aed4', '#bb93c0'
    felt = lambda q: mix(pu, dk, .5 + .5 * q.n(5, 3))
    ch.add(lathe(W(185, 320), [(.0, -.56), (.42, -.50), (.70, -.24), (.765, .04), (.70, .32), (.57, .52), (.0, .53)], front=.3), felt, res=(96, 40), tile=(2048, 768), **FELT)
    ch.add(ring(W(186, 212), .585, .032, n=20), brushed('#d8a950'), res=(10, 64), tile=(64, 768), mat='metal')
    ch.add(blob(W(186, 208), (.56, .56, .055)), '#fbecd6', res=(40, 10), tile=(256, 128), **FELT)
    R = rot(x=-16)
    lid = W(187, 114, .40)

    def dome(d, L):
        L = L.copy()
        e = np.hypot(d[..., 0], d[..., 2])
        fr = d[..., 1] < 0
        L[..., 1] = np.where(fr, .30 * (1 - sm(.0, .9, e)) - .05 * sm(.86, .97, e), L[..., 1])
        return L
    ch.add(blob(lid, (.67, .42, .47), R, dome), lambda q: mix(felt(q), mix('#f6e3c6', '#e6cfae', .5 + .5 * q.n(4, 2)), 1.0 * (q.L[..., 1] < -.01) * (np.hypot(q.L[..., 0], q.L[..., 2]) < .92)), res=(64, 40), tile=(1024, 512), **FELT)
    a = np.arange(28) * TAU / 28
    ch.add(tube((np.stack([.605 * np.cos(a), 0 * a - .035, .405 * np.sin(a)], -1) @ R.T) + lid, [.03], closed=True), brushed('#d8a950'), res=(10, 72), tile=(64, 768), mat='metal')
    for x in (178, 192, 206):
        ch.add(ball(x, 20 if x == 192 else 21, 8, 7, y=.44), brushed('#d8a950'), res=(12, 8), tile=(32, 32), mat='metal')
    g = dict(mat='metal', group='Note', solid=False, ao=False)
    ch.add(blob(W(180, 170, -.12), (.115, .06, .085), rot(y=-18)), brushed('#e3b14c'), res=(22, 14), tile=(128, 64), **g)
    ch.add(tube([W(199, 166, -.12), W(198, 104, -.12)], [.026]), brushed('#e3b14c'), res=(10, 8), tile=(32, 128), **g)
    ch.add(tube([W(198, 106, -.12), W(222, 108, -.12), W(236, 122, -.12), W(230, 142, -.12)], [.045, .05, .035, .015], flat=.6, side=(.5, 0, 1), cap=.4), brushed('#e3b14c'), res=(12, 14), tile=(64, 128), **g)
    ch.add(lathe(W(185, 198, -.12), [(0, -.03), (.09, -.03), (.085, 0), (.03, .02), (.02, .06), (0, .06)]), brushed('#e3b14c'), res=(20, 10), tile=(64, 64), **g)
    # 레이스와 금구슬: 몸 전체를 두른다
    N = 9
    T = ch.parts[0].f(np.full(300, .5), np.linspace(.4, 1, 300))[0]
    tz, tr = T[:240, 2], -T[:240, 1]
    for i in range(N):
        pts = []
        for t in np.linspace(0, 1, 7):
            an = (i + t - .5) / N * TAU
            z = W(0, 236)[2] - .155 * np.sin(np.pi * t)
            r = np.interp(z, tz, tr) + .008
            pts.append([np.sin(an) * r + W(185, 0)[0], -np.cos(an) * r, z])
        ch.add(tube(pts, [.021]), '#fbf0dc', res=(8, 16), tile=(64, 256), fiber=.08, solid=False, ao=False)
        for t, dz in ((0, -.05), (.5, -.045)):
            p = np.array(pts[0 if t == 0 else 3])
            ax = np.array([p[0] - W(185, 0)[0], p[1], 0])
            ch.add(blob(p + unit(ax) * .01 + [0, 0, dz], .022), brushed('#dba742'), res=(10, 8), tile=(32, 32), mat='metal', solid=False, ao=False)
    ch.add(tube([W(328, 284, 0), W(362, 284, 0)], [.075, .05]), brushed('#d8a950'), res=(14, 10), tile=(64, 64), mat='metal')
    for z in (258, 306):
        metal_ring(ch, 376, z, 20, 9, col='#d8a950')
    ch.add(ball(362, 283, 14, 22, depth=9), brushed('#d8a950'), res=(16, 12), tile=(64, 64), mat='metal')
    ch.face(147, 232, 314, 7.2, (190, 319), 26)


@recipe('bandi', '반디')
def _(ch):
    fl = [(223, 184), (156, 245), (296, 254)]

    def col(q):
        C = mix('#8fab80', '#a9b97c', sm(-.6, .5, -q.z + .2 * q.n(2, 2)))
        C = mix(C, '#f9cc66', .9 * q.spot(220, 385, 150, 120, 0, .85))
        C = mix(C, '#f3cf72', .75 * sm(-.15, -.8, q.z) * ~q.front)
        for x, y in fl:
            C = mix(C, '#ffd873', .7 * q.spot(x, y, 34, 34, 0, .95))
        return C
    ch.add(body(220, 266, 165, 150), col, mat='glow', fiber=.02, **BODY)
    m = lambda q: brushed('#d9ad63', '#b98d4c')(q)
    ch.add(lathe(W(220, 128), [(0, -.03), (.53, -.03), (.545, .0), (.53, .05), (.36, .15), (.15, .205), (0, .21)]), m, res=(56, 20), tile=(768, 192), mat='metal')
    ch.add(ball(220, 76, 26, 17), m, res=(22, 14), tile=(128, 64), mat='metal')
    ch.add(lathe(W(220, 430), [(0, 0), (.5, 0), (.515, .03), (.485, .06), (.485, .13), (.46, .165), (0, .17)]), m, res=(56, 18), tile=(768, 192), mat='metal')
    ch.add(tube([W(114, 118), W(120, 75), W(155, 35), W(220, 16), W(285, 35), W(321, 75), W(327, 118)], [.034]), m, res=(12, 48), tile=(96, 768), mat='metal')
    for x in (114, 327):
        ch.add(ball(x, 124, 14, 17), m, res=(18, 12), tile=(64, 64), mat='metal')
        ch.add(ball(x + (12 if x < 220 else -12), 119, 9, 9), m, res=(14, 10), tile=(32, 32), mat='metal')
    for x, y in fl:
        ch.dot(x, y, .058, '#ffcf52', mat='light', group='Fireflies', depth=.9, keep=False)
        c, n = ch.hit(x, y)
        for s in (-1, 1):
            ch.add(blob(c + n * .06 + np.array([s * .055 + .015, 0, .105]), (.042, .012, .075), rot(y=s * 28)), '#fdf0d8', res=(14, 10), tile=(64, 64), mat='soft', group='Fireflies', solid=False, ao=False)
    ch.face(179, 262, 304, 7, (221, 309), 24)


@recipe('lumi', '루미')
def _(ch):
    c = W(220, 240)
    nv, nu = 13, 24
    pal = np.array([rgb(h) for h in ('#d9c4ea', '#bfa6dc', '#f3d3e2', '#f8ecd2', '#c5d6c6', '#cfc9dc', '#b9cbd8', '#efe0ee')])
    pick, tilt = ch.rng.integers(0, len(pal), (nv, nu)), ch.rng.normal(0, 1, (nv, nu, 2))

    def cell(q):
        fv, fu = q.v * nv, q.u * nu + .5
        return fv.astype(int).clip(0, nv - 1), fu.astype(int) % nu, fv % 1, fu % 1

    def edge(q):
        i, j, a, b = cell(q)
        w = np.maximum(np.sin(q.v * np.pi), .15)
        return np.minimum(np.minimum(a, 1 - a) * np.pi * .9 / nv, np.minimum(b, 1 - b) * TAU * .9 / nu * w)

    def col(q):
        i, j, a, b = cell(q)
        C = pal[pick[i, j]] * (1 + .16 * (a - .5) + .16 * (b - .5) * np.sign(tilt[i, j, 0]))[..., None]
        C = mix(C, '#fff8e6', .4 * sm(.2, .9, q.n(1.6, 2)))
        face = q.spot(222, 238, 62, 30, 0, .2)
        C = mix(C, '#f9dcdc', .8 * face)
        return mix(C, '#dccfd6', .9 * (1 - sm(.006, .013, edge(q))))

    def h(q):
        i, j, a, b = cell(q)
        return .022 * sm(.004, .02, edge(q)) + .016 * ((a - .5) * tilt[i, j, 0] + (b - .5) * tilt[i, j, 1])
    ch.add(body(220, 240, 180, 180, front=0), col, mat='gloss', height=h, res=(112, 60), tile=(2048, 1024), vary=0)
    sil = brushed('#ddd0cb', '#bfb2ae')
    ch.add(lathe(W(221, 78), [(0, 0), (.165, 0), (.165, .05), (.14, .08), (.13, .13), (0, .14)]), sil, res=(36, 14), tile=(256, 96), mat='metal')
    metal_ring(ch, 221, 40, 27, 6, col='#ddd0cb')
    ch.face(176, 267, 234, 7.4, (221, 238), 26)


def fluffy(ch, px, py, rx, ry, col, n=230, amp=.06, depth=None, fur=6000, **k):
    c = W(px, py)
    base = squat(.05)
    ch.add(body(px, py, rx, ry, depth=depth, shape=lambda d, L: base(d, L) * (1 + knit(d, n, amp))[..., None]), col, res=(144, 90), tile=(2048, 1024),
           fur=(fur, .045, .006, .6), **{**FELT, 'fiber': .10, 'fiber_len': .09, **k})


@recipe('bosong', '보송')
def _(ch):
    fluffy(ch, 220, 220, 194, 186, lambda q: mix('#fff3e8', '#f8e3d2', sm(-.5, 1, -q.z * .6 + .5 * q.n(3, 2))), depth=185)
    pk = lambda q: mix('#f8b3b1', '#ee9fa0', .5 + .5 * q.n(5, 2))
    a = np.arange(24) * TAU / 24
    p = np.stack([1.035 * np.sin(a), -.99 * np.cos(a), 0 * a], -1) + W(220, 256)
    ch.add(tube(p, [.17], flat=.16, side=(0, 0, 1), closed=True), pk, res=(14, 88), tile=(256, 1536), ao=False, **FELT)
    F = dict(res=(18, 18), tile=(256, 256), **FELT)
    for s in (-1, 1):
        x = lambda d: 220 - 4 + s * d
        ch.add(tube([W(x(8), 256, -1.06), W(x(50), 238, -1.12), W(x(98), 240, -1.0)], [.07, .16, .22, .20], flat=.42, side=(0, 0, 1), cap=.25), pk, height=lambda q: -.02 * np.exp(-(q.L[..., 0] / .12) ** 2) * (1 - q.L[..., 2]), **F)
        ch.add(tube([W(x(10), 268, -1.04), W(x(45), 305, -1.03), W(x(82), 342, -.97)], [.06, .10, .125, .14], flat=.25, side=(s * -.6, 0, -.8) if s > 0 else (.6, 0, -.8), cap=.1), pk, **F)
    ch.add(blob(W(217, 256, -1.09), (.11, .10, .12)), pk, res=(22, 16), tile=(256, 128), **FELT)
    ch.face(171, 272, 155, 10, (221, 160), 30, thick=3.4)


@recipe('chiru', '치루')
def _(ch):
    gr, dk = '#bab4c9', '#a39db5'
    base = squat(.13)

    def col(q):
        C = mix(gr, dk, .5 + .5 * q.n(4, 2))
        return mix(C, '#f5e6cc', q.spot(177, 420, 135, 116, 0, .2, .1))
    ch.add(body(177, 268, 166, 149, shape=lambda d, L: base(d, L) * (1 + knit(d, 700, .016))[..., None]), col, fur=(6500, .05, .0065, .7), **{**FURRY, 'fiber': .14}, res=(120, 76), tile=(2048, 1024))
    ear(ch, 74, 98, 58, 64, gr, '#f6b9a2', tilt=-14, y=0, depth=.45, pin=(.68, .74), down=.02, fur=(500, .04, .006, .7))
    ear(ch, 275, 98, 58, 64, gr, '#f6b9a2', tilt=14, y=0, depth=.45, pin=(.68, .74), down=.02, fur=(500, .04, .006, .7))
    wob = lambda u, v: 1 + .10 * np.maximum(0, np.sin(v * 46 + 2.2 * np.cos(u * TAU))) * (np.abs(np.sin(u * TAU * 4)) * .5 + .5)
    ch.add(tube([W(290, 372, .3), W(345, 335, .3), W(370, 260, .28), W(350, 185, .25)], [.15, .25, .29, .24], wobble=wob), lambda q: mix(gr, '#958fa9', .5 + .5 * np.sin(q.v * 46)), res=(40, 72), tile=(512, 768),
           fur=(1500, .045, .006, .6), **{**FELT, 'fiber': .14})
    for x in (116, 244):
        paw(ch, x, 296, 25, 25, '#bdb8cd', -.80, toes=2, fur=(250, .035, .005, .7), depth=24)
    ch.face(128, 223, 206, 9.4, (176, 212), 26, thick=3.4)
    ch.whiskers([((72, 214), (104, 219)), ((76, 239), (105, 233)), ((249, 218), (280, 215)), ((249, 232), (280, 238))], r=2)


@recipe('cro', '크로')
def _(ch):
    cx, cz = 232, 190

    def spiral(px, py):
        x, y = (px - cx) / 200, (py - cz) / 200
        r, a = np.hypot(x, y), np.arctan2(y, x)
        t = (r - .045) / .37 - a / TAU          # 한 바퀴에 .37씩 바깥으로
        return t, r

    def dark(q):
        t, r = spiral(q.px, q.py + 5 * q.n(5, 2))
        w = .27
        s = np.abs((t + .12) % 1 - .5)
        out = np.hypot(q.px - 220, q.py - 220) / 200
        return (1 - sm(w * .55, w * .85, s)) * (1 - sm(.80, .90, out)) * (r < .80) * sm(.03, .1, r)

    def groove(d, L):
        L = L.copy()
        q = type('q', (), {})
        px, py = L[..., 0] * 200 + 220, 220 - L[..., 2] * 200
        t, r = spiral(px, py)
        s = np.abs((t + .12) % 1 - .5)
        m = (1 - sm(.10, .30, s)) * (1 - sm(.74, .88, np.hypot(L[..., 0], L[..., 2]))) * (r < .78) * sm(.03, .1, r) * (1 - sm(.30, .42, -L[..., 2] - np.abs(L[..., 0]) * .3))
        L[..., 1] *= 1 - .16 * m
        return L * (1 + .006 * np.sin(20 * np.arctan2(L[..., 0], L[..., 2])))[..., None]

    def col(q):
        out = np.hypot(q.px - 220, q.py - 220) / 200
        C = mix('#fae0a0', '#f3c66f', .5 + .5 * q.n(4, 3))
        C = mix(C, '#d9892f', sm(.72, 1.02, out + .06 * q.n(4, 2)))
        C = mix(C, '#d98f3a', .85 * ~q.front)
        m = dark(q)
        m = m * (1 - q.spot(220, 336, 95, 38, 0, .25))
        return mix(C, mix('#8d431d', '#6f3114', .5 + .5 * q.n(8, 2)), .95 * m * q.front)

    def slab(d, L):
        L = L.copy()
        L[..., 1] = np.sign(d[..., 1]) * np.abs(d[..., 1]) ** .62 * .5
        return groove(d, L)
    ch.add(blob(W(220, 220), (1.02, .5, 1.0), shape=slab, front=.0), col, res=(160, 100), tile=(2048, 1024), fur=(4500, .035, .0055, .7), **{**FELT, 'fiber': .13, 'fiber_len': .11})
    ch.face(175, 266, 328, 10.5, (220, 335), 32, thick=3.6)


@recipe('inky', '잉키')
def _(ch):
    nv = lambda q: mix('#474a80', '#34366a', .5 + .5 * q.n(4, 3))
    ch.add(body(200, 288, 183, 138, depth=165, shape=lambda d, L: squat(.05)(d, L) * np.stack([1 + .16 * d[..., 2] ** 2 * (1 - d[..., 2] ** 2) * 2.4] * 2 + [1 + 0 * d[..., 2]], -1)), nv, **{**FELT, 'fiber': .22}, **BODY)
    ch.add(lathe(W(196, 142), [(0, -.12), (.42, -.12), (.455, -.05), (.455, .03), (.42, .1), (0, .1)]), nv, res=(56, 18), tile=(768, 192), **{**FELT, 'fiber': .2})
    rib = lambda a, v: 1 + .022 * np.cos(a * 34) * ((v > .3) & (v < .76))
    ch.add(lathe(W(193, 127), [(0, 0), (.46, 0), (.50, .03), (.50, .39), (.46, .45), (.2, .47), (0, .47)], mod=rib), lambda q: mix('#e9b14a', '#cf9330', .5 + .5 * q.n(5, 2)), res=(140, 24), tile=(1024, 384), **FELT)
    from scipy.interpolate import LinearNDInterpolator
    V = ch.parts[0].V
    V = V[V[:, 1] < .05]
    depth = LinearNDInterpolator(V[:, [0, 2]], V[:, 1], fill_value=0)
    # 라벨: 몸 앞면에 붙인 펠트 조각
    def label(u, v):
        a, t = (u - .5) * TAU, (v - .5) * np.pi
        se = lambda c, p: np.sign(c) * np.abs(c) ** p
        x, z = se(np.sin(a), .32) * np.cos(t), se(-np.cos(a), .32) * np.cos(t)
        px, py = 198 + x * 118, 330 - z * 50 - x * 2
        yy = depth((px - 220) / 200, (220 - py) / 200)
        P = np.stack([(px - 220) / 200, yy - .045 * np.sign(t) * sm(1, .9, np.cos(t)), (220 - py) / 200], -1)
        return P, np.stack([x, np.sin(t), z], -1)
    ch.add(label, '#fbecd0', res=(56, 24), tile=(768, 384), ao=False, **FELT)
    st = [(x, 290) for x in np.linspace(100, 296, 11)] + [(x, 370) for x in np.linspace(100, 296, 11)] + [(91, y) for y in np.linspace(305, 355, 4)] + [(305, y) for y in np.linspace(305, 355, 4)]
    for x, y in st:
        h = y in (290, 370)
        ch.draw([(x - 6, y), (x + 6, y)] if h else [(x, y - 6), (x, y + 6)], .013, '#e2c48e', mat='felt', group='Body', smooth=5, res=(6, 5), keep=False)
    leaf(ch, (318, 225), (404, 22), 60, '#a5c3e0', '#dcebf6', bend=.0, y=(-.55, -.40), side=(0, -.1, 1), lobes=8, veins=9, thick=.16, curl=.05)
    ch.add(tube([W(306, 258, -.80), W(326, 205, -.70), W(356, 128, -.60), W(388, 62, -.50)], [.028, .03, .026, .012]), '#f4e3c2', res=(10, 24), tile=(64, 256), fiber=.06, solid=False)
    ch.add(blob(W(306, 262, -.82), (.05, .05, .062)), '#8a5a34', res=(16, 12), tile=(64, 64), solid=False, fiber=.1)
    ch.face(146, 254, 218, 11, (200, 226), 34, thick=4)


@recipe('momo', '모모')
def _(ch):
    c = (220, 248)
    # 골: 앞에서 오른쪽으로 치우친 곡선, 뒤로도 이어진다
    def cleft(P):
        x, y, z = P[..., 0], P[..., 1], P[..., 2]
        lon = np.arctan2(x, -y)
        return lon - (.36 + .16 * np.cos(z * 1.6) - .25 * np.clip(z, 0, 1) ** 2)

    def shape(d, L):
        a = cleft(d)
        hor = np.hypot(d[..., 0], d[..., 1])
        t = np.arccos(np.clip(d[..., 2], -1, 1))
        L = L * (1 - (.10 * np.exp(-np.abs(a * hor) / .085)))[..., None]
        L = L.copy()
        L[..., 2] -= .10 * np.exp(-(t / .28) ** 2)
        return L

    def col(q):
        C = mix('#f6907c', '#fcc695', sm(-.5, .9, -q.z * .9 + .5 * q.n(1.6, 3)))
        P = q.P - W(*c)
        a = np.abs(cleft(unit(P))) * np.hypot(unit(P)[..., 0], unit(P)[..., 1])
        return mix(C, '#e36a62', .75 * np.exp(-a / .06) + .25 * np.exp(-a / .3))
    ch.add(body(*c, 199, 181, shape=shape, front=.45), col, res=(150, 72), tile=(2048, 1024), fur=(5000, .03, .005, .75), **FELT)
    stem(ch, [(222, 100), (218, 72), (214, 50)], [13, 14, 17], '#a4673a')
    leaf(ch, (232, 96), (408, 48), 48, '#a3b45c', '#7f9140', bend=.10, y=(-.05, -.2), veins=7, thick=.16)
    ch.face(177, 276, 214, 10.6, (227, 220), 32, thick=4)


@recipe('mumu', '무무')
def _(ch):
    prof = [(0, -.74), (.05, -.72), (.075, -.65), (.18, -.585), (.45, -.50), (.70, -.27), (.785, .05), (.70, .36), (.42, .60), (.15, .67), (0, .67)]
    f = lathe(W(217, 275), prof, front=.35)
    ch.add(f, lambda q: mix(mix('#fbf0da', '#f0dfc0', .5 + .5 * q.n(2, 3)), mix('#f093b7', '#e2749f', sm(.55, .9, q.v)), sm(.62, .80, q.v + .03 * q.n(5, 3))), res=(96, 60), tile=(2048, 1024), **FELT)
    st, gr = '#e6e8b4', '#a4b560'
    for bx, tx, ty, w, y, tilt in ((217, 190, 30, 40, .10, -6), (205, 92, 78, 36, -.10, -58), (228, 336, 78, 36, -.10, 58), (225, 285, 55, 32, .22, 28), (210, 140, 50, 32, .24, -28)):
        ch.add(tube([W(bx, 162, y * .5), W((bx + tx) / 2, (150 + ty) / 2 + 8, y), W(tx, ty, y - .02)], [.05, .034, .012]), st, res=(10, 16), tile=(64, 128), fiber=.08)

        def lobed(d, L, w=w):
            a = np.arctan2(d[..., 0], d[..., 2])
            e = np.hypot(d[..., 0], d[..., 2])
            k = 1.08 - .30 * (1 - np.abs(np.cos(2.5 * a)) ** .55) * e - .2 * sm(.2, -1, d[..., 2]) * np.abs(d[..., 0])
            L = L * np.stack([k, 1 + 0 * k, k], -1)
            L[..., 1] -= .05 * e ** 2
            return L
        vein = lambda q: np.maximum(np.exp(-(q.L[..., 0] / .06) ** 2), .8 * np.exp(-(((np.arctan2(np.abs(q.L[..., 0]), q.L[..., 2] + .75) - .55)) / .07) ** 2)) * sm(.95, .6, np.hypot(q.L[..., 0], q.L[..., 2]))
        ch.add(blob(W(tx, ty, y), (w / 200 * 1.2, .055, w / 200 * 1.35), rot(y=tilt) @ rot(x=8), lobed), lambda q, v=vein: mix(mix(gr, '#8fa14c', .5 + .5 * q.n(5, 2)), '#d8dfa0', .7 * v(q)), res=(48, 22), tile=(512, 256), height=lambda q, v=vein: -.015 * v(q), **FELT)
    ch.face(176, 268, 243, 10.4, (223, 250), 30, thick=4)


@recipe('pico', '피코')
def _(ch):
    prof = [(0, -.72), (.42, -.68), (.76, -.45), (.89, -.08), (.83, .28), (.64, .56), (.40, .78), (.23, .95), (.155, 1.12), (.14, 1.26), (.145, 1.34), (.10, 1.36), (0, 1.33)]
    c = W(220, 290)

    def col(q):
        lon = np.arctan2(q.P[..., 0] - c[0], -q.P[..., 1])
        z = q.P[..., 2] - c[2]
        C = mix('#bd5589', '#a03e75', .5 + .5 * q.n(2.4, 3))
        s = np.abs(((lon + .05 * q.n(3)) * 15 / TAU + .5) % 1 - .5) * TAU / 15 * np.maximum(np.hypot(q.P[..., 0] - c[0], q.P[..., 1]), .05)
        C = mix(C, '#e0797c', .65 * (1 - sm(.006, .03, s)) * sm(-.6, .1, z))
        seeds = np.linalg.norm(q.P[..., None, :] - sd, axis=-1).min(-1) if q.u.size < 4e4 else tree.query(q.P)[0]
        C = mix(C, '#f3c268', .9 * (1 - sm(.012, .022, seeds)))
        C = mix(C, '#d9b24a', sm(.55, .95, z + .10 * np.cos(lon * 15) + .08 * q.n(5)))
        return mix(C, '#b99a4c', sm(1.15, 1.32, z))
    from scipy.spatial import cKDTree
    f = lathe(c, prof, front=.35)
    r = np.random.default_rng(3)
    sd = f(r.random(64), r.uniform(.22, .60, 64))[0]
    tree = cKDTree(sd)
    ch.add(f, col, res=(96, 72), tile=(2048, 1024), fiber=.14, fiber_len=.12)
    ch.face(177, 273, 221, 10.4, (225, 225), 30, thick=4)


@recipe('posil', '포실')
def _(ch):
    pk = lambda q: mix('#fbe6d6', '#f2d2bf', sm(-.6, 1, -q.z * .5 + .6 * q.n(3, 2)))
    fluffy(ch, 197, 222, 178, 162, pk, n=300, amp=.045, depth=175)
    for x, s in ((95, -1), (290, 1)):
        ch.add(blob(W(x, 325, -.80), (.27, .21, .20), rot(y=-s * 40)), pk, res=(32, 20), tile=(384, 192), fur=(500, .035, .0055, .7), **FURRY)
    ch.add(blob(W(392, 292, .42), (.18, .10, .115), rot(y=-22)), pk, res=(24, 16), tile=(256, 128), fur=(250, .035, .0055, .7), **FURRY)
    ch.add(blob(W(388, 328, .36), (.225, .12, .115), rot(y=6)), pk, res=(24, 16), tile=(256, 128), fur=(250, .035, .0055, .7), **FURRY)
    ch.face(139, 242, 184, 10.4, (190, 190), 30, thick=4)
    ch.whiskers([((84, 203), (117, 206)), ((86, 229), (118, 219)), ((267, 205), (301, 201)), ((268, 217), (299, 227))], r=2)


@recipe('rora', '로라')
def _(ch):
    c = (220, 220)
    bands = ['#f2a3c4', '#f9d79b', '#9aa6e8', '#a9d3f0']

    def col(q):
        p = (q.P - W(*c)) / .97
        x, z = p[..., 0], p[..., 2]
        k = np.cos(np.radians(-54)), np.sin(np.radians(-54))
        along, across = x * k[0] - z * k[1], x * k[1] + z * k[0]
        s = (across + .30 * np.sin(along * 2.5) + .04) / np.sqrt(np.clip(1 - (along / 1.0) ** 4, .02, 1))
        t = (s + .56) / 1.12 * 4                 # 0..4: 네 줄
        C = mix('#cba5de', '#b58bd0', .5 + .5 * q.n(2, 3))
        for i in range(4):
            j = 3 - i
            C = mix(C, bands[i], sm(j - .03, j + .05, t) * (1 - sm(j + .97, j + 1.03, t)) * (1 - sm(.90, .97, np.abs(along))))
        return C

    def h(q):
        p = (q.P - W(*c)) / .97
        k = np.cos(np.radians(-54)), np.sin(np.radians(-54))
        along, across = p[..., 0] * k[0] - p[..., 2] * k[1], p[..., 0] * k[1] + p[..., 2] * k[0]
        t = ((across + .30 * np.sin(along * 2.5) + .04) / np.sqrt(np.clip(1 - along ** 4, .02, 1)) + .56) / 1.12 * 4
        return .05 * np.sqrt(np.clip(np.abs(np.sin(np.pi * t)), 0, 1)) * ((t > 0) & (t < 4)) * (1 - sm(.85, .95, np.abs(along)))
    ch.add(body(*c, 202, 202), col, height=h, **{**FELT, 'fiber': .15}, **BODY)
    ch.face(164, 274, 180, 10.8, (221, 184), 34, thick=4)
    ch.add(body(*c, 209, 209, front=0), '#e7d3f7', res=(64, 40), tile=(64, 32), mat='glass', group='Glass', ao=False, solid=False)
    for x, y, rx, ry, a in ((132, 82, 31, 16, -32), (82, 124, 22, 12, -52), (346, 338, 27, 13, -48)):
        x0, z0 = (x - 220) / 209, (220 - y) / 209
        d = np.array([x0, -np.sqrt(1 - x0 * x0 - z0 * z0), z0])
        s = unit(np.cross([0, 0, 1.0], -d))
        up = np.cross(-d, s)
        R = np.stack([s, -d, up], 1) @ rot(y=a)
        ch.add(blob(W(*c) + d * 1.046, (rx / 200, .008, ry / 200), R), '#ffffff', res=(20, 8), tile=(32, 32), mat='glow', group='Glass', ao=False, solid=False, vary=0)


@recipe('bomi', '보미')
def _(ch):
    gr = lambda q: mix('#c6cf94', '#b2bd7e', .5 + .5 * q.n(3, 3))

    def col(q):
        return mix(gr(q), '#efdcb6', q.spot(215, 334, 136, 95, 0, .035))
    ch.add(body(217, 246, 207, 176, depth=185, shape=squat(.06)), col, height=lambda q: .02 * q.spot(215, 334, 136, 95, 0, .05), **{**FELT, 'fiber': .15}, **BODY)
    for x in (134, 287):
        ch.add(ball(x, 76, 60, 62, y=-.12, depth=62), gr, res=(36, 24), tile=(512, 256), **{**FELT, 'fiber': .15})
    for x, t in ((131, -12), (297, 12)):
        paw(ch, x, 398, 36, 28, gr, -.44, tilt=t, depth=66, fiber_dir='felt')
    ch.flow = W(217, 150, -1)
    for x in (136, 285):
        ch.dot(x, 65, .047, '#3d2415', glint=True)
    t = np.linspace(-1, 1, 7)
    ch.draw(np.c_[217 + t * 20, 167 + 17 * (1 - t ** 2)], .02, '#3d2415')
    petal = lambda q: mix('#f7b3b0', '#ee938f', sm(.3, -1, q.L[..., 2]) + .2 * q.n(6))

    def heart(d, L):
        L = L * np.stack([.78 + .40 * d[..., 2], 1 + 0 * d[..., 2], 1 + 0 * d[..., 2]], -1)
        L[..., 2] -= .22 * L[..., 2].max() * np.exp(-(d[..., 0] / .16) ** 2) * (d[..., 2] > .3)
        return L
    for x, t in ((106, 70), (333, -70)):
        c, n = ch.hit(x, 194)
        y = unit(-n)
        s = unit(np.cross(y, [0, 0, 1.0]))
        R = np.stack([s, y, np.cross(s, y)], 1) @ rot(y=t)
        ch.add(blob(c + n * .01, (.10, .022, .115), R, heart), petal, res=(24, 14), tile=(128, 128), group='Cheeks', solid=False, **FELT)
    F = W(363, 104, -.56)
    Rf = rot(z=14) @ rot(x=-6)
    for i in range(5):
        a = 14 + 72 * i
        R = Rf @ rot(y=a)
        ch.add(blob(F + R @ np.array([0, 0, .175]), (.135, .032, .17), R @ rot(x=-10), heart), petal, res=(24, 16), tile=(192, 192), group='Flower', solid=False, **FELT)
        for da in (0, 36):
            R2 = Rf @ rot(y=a + da)
            e = F + R2 @ np.array([0, -.075, .085 if da else .11])
            ch.add(tube([F + R2 @ np.array([0, -.03, .02]), e], [.009]), '#f3cf6a', res=(6, 5), tile=(16, 32), group='Flower', solid=False, ao=False)
            ch.add(blob(e, .021), '#f5c94c', res=(9, 7), tile=(16, 16), group='Flower', solid=False, ao=False)
    ch.add(blob(F + Rf @ np.array([0, -.03, 0]), (.04, .025, .04)), '#f0bb4a', res=(12, 8), tile=(32, 32), group='Flower', solid=False, ao=False)


@recipe('soru', '소르')
def _(ch):
    # 크림: 아래 끝이 물결치며 흘러내린다
    c = W(219, 205)

    def cream(u, v):
        a = (u - .5) * TAU
        a = a - .3 * np.sin(a)
        drip = 6 * np.sin(a * 7 + .5) + 4 * np.sin(a * 12)
        for d0, w, h in ((-.72, .085, 44), (.74, .085, 42), (2.2, .1, 36), (-2.1, .09, 46), (3.0, .09, 30)):
            d = np.angle(np.exp(1j * (a - d0)))
            drip = drip + h * np.exp(-(d / w) ** 4)
        zb = W(0, 292)[2] - drip / 200 - c[2]
        t = np.clip((v - .12) / .88, 0, 1)
        phi = np.pi / 2 * t
        r0, zt = .925, .885
        low = np.clip(1 - t / .32, 0, 1)
        z = np.where(t < .32, zb + (0 - zb) * (t / .32), np.sin((t - .32) / .68 * np.pi / 2) * zt)
        r = np.where(t < .32, r0 + .035 * np.sin(np.pi * low) - .10 * low ** 3, r0 * np.cos((t - .32) / .68 * np.pi / 2) ** .92)
        ins = np.clip(1 - v / .12, 0, 1)
        r = r - .16 * ins
        z = z + .03 * np.sin(ins * np.pi)
        P = np.stack([np.sin(a) * r, -np.cos(a) * r, z], -1)
        swirl = P @ unit(np.array([.42, .1, 1.0]))
        k = 1 + .014 * np.sin(swirl * 17 + 1.2 * noise(P, 2, 2)) * (t > .3)
        return P * np.stack([k, k, 1 + 0 * k], -1) + c, np.stack([a, t, swirl], -1)
    ch.add(cream, lambda q: mix(mix('#b9def6', '#93c9ee', .5 + .5 * np.sin(q.L[..., 2] * 17 + 1.2 * noise(q.P - c, 2, 2) + 2.4)), '#ddf1fc', .6 * (1 - sm(.18, .42, q.L[..., 1])) + .35 * sm(.2, .8, q.n(2, 2))), res=(160, 70), tile=(2048, 1024),
           mat='felt', **{**FELT, 'fiber': .07})

    def waffle(q):
        a = np.arctan2(q.P[..., 0] - c[0], -q.P[..., 1]) * 26 / TAU
        z = q.P[..., 2] * 4.4
        g = lambda t: np.exp(-((t % 1 - .5) / .15) ** 2)
        return np.maximum(g(a * .5 + z * .5), g(a * .5 - z * .5))
    ch.add(lathe(W(219, 430), [(0, 0), (.40, .0), (.50, .04), (.68, .32), (.80, .68), (.82, .78), (0, .80)]), lambda q: mix('#eaa84e', '#fbd48c', waffle(q)), res=(96, 24), tile=(1536, 512), height=lambda q: .05 * waffle(q), fiber=.08)
    for a, b in (((286, 72), (245, 14)), ((292, 74), (386, 94))):
        leaf(ch, a, b, 27, '#9dbd5f', '#7a9c42', bend=.03, y=(-.60, -.45), lobes=6, veins=6, thick=.2)
    ch.face(175, 275, 177, 8.4, (225, 180), 32, thick=3.4)


@recipe('doto', '도토')
def _(ch):
    og, dk, cr = '#e8984f', '#d27c38', '#fbe6c4'

    def col(q):
        C = mix(og, dk, .5 + .5 * q.n(3, 3))
        m = np.maximum.reduce([q.spot(108, 262, 84, 68, 0, .05), q.spot(224, 262, 84, 68, 0, .05), q.spot(166, 292, 142, 100, 0, .05)])
        C = mix(C, cr, m)
        for x0 in (144, 180):
            C = mix(C, '#96501f', (1 - sm(7, 11, np.abs(q.px - x0 - (q.py - 120) * .03 * np.sign(x0 - 160)))) * np.where(q.y < 0, 1 - sm(136, 146, q.py), 1 - sm(260, 280, q.py)))
        return C
    F = {**FELT, 'fiber': .15}
    ch.add(body(167, 248, 157, 142, depth=145, shape=squat(.07)), col, **F, **BODY)
    for x, t in ((97, -12), (229, 12)):
        ear(ch, x, 98, 37, 48, og, cr, tilt=t, y=-.02, depth=.55, point=.35, pin=(.50, .60), down=.12, fiber=F, inner_soft=.06)
    ch.add(tube([W(240, 366, .50), W(305, 335, .48), W(322, 245, .46), W(298, 150, .44), W(335, 88, .40), W(392, 116, .34), W(398, 178, .28), W(362, 186, .26)],
                [.12, .20, .19, .21, .27, .26, .21, .12]), lambda q: mix(og, dk, .5 + .5 * np.sin(q.u * TAU * 5 + q.n(3, 2) * 2)), res=(28, 56), tile=(512, 1024), fur=(1500, .035, .0055, .7), **F)
    ch.face(122, 209, 186, 7.4, (166, 190), 28, thick=3.4)
    ac = W(166, 282, -.82)
    ch.add(blob(ac, (.165, .15, .19), shape=lambda d, L: L * np.stack([1 + .12 * d[..., 2], 1 + .12 * d[..., 2], 1 + 0 * d[..., 2]], -1)), lambda q: mix('#d08437', '#b26822', .5 + .5 * q.n(5, 2)), res=(28, 18), tile=(256, 128), group='Acorn', **F)
    ch.add(blob(ac + np.array([0, 0, -.19]), .02), '#a05d22', res=(10, 8), tile=(32, 32), group='Acorn')
    ch.add(lathe(ac + np.array([0, 0, .02]), [(0, .0), (.19, .0), (.205, .03), (.18, .10), (.10, .165), (0, .18)], rot(y=6)), lambda q: mix('#a06c4b', '#835339', .5 + .5 * q.n(18, 2)), res=(36, 16), tile=(384, 128), height=lambda q: .02 * q.n(22, 2), group='Acorn', **F)
    ch.add(tube([ac + np.array([.02, 0, .18]), ac + np.array([.065, 0, .27])], [.028, .036]), '#7a4a30', res=(10, 8), tile=(64, 64), group='Acorn', fiber=.1)
    for x in (105, 226):
        ch.add(ball(x, 273, 29, 27, y=-.80, depth=28), og, res=(24, 16), tile=(256, 128), **F)
    for x in (101, 229):
        ch.add(ball(x, 366, 27, 19, y=-.36, depth=62), og, res=(24, 14), tile=(256, 128), **F)


# ---------- 계절: 해피(겨울) ----------
@recipe('happy', '해피')
def _(ch):
    snow = lambda q: mix(mix('#ffffff', '#eceef6', sm(-.5, 1.2, -q.z * .5 + .6 * q.n(2.5, 3))), '#e0e4f0', .3 * sm(.2, .9, q.n(6, 2, 4)))
    lump = lambda d, L: L * (1 + .018 * noise(d, 4.5, 3))[..., None]
    K = dict(height=lambda q: .022 * q.n(9, 3), fiber=.07, fiber_len=.08)
    ch.add(body(217, 316, 182, 118, depth=165, shape=lambda d, L: lump(d, squat(.06)(d, L))), snow, res=(96, 56), tile=(2048, 768), fur=(3500, .035, .006, .5), **K)
    ch.add(body(217, 120, 134, 114, depth=125, shape=lump), snow, res=(80, 48), tile=(1536, 768), fur=(3000, .035, .006, .5), **K)
    gr = lambda q: mix('#c8d5b2', '#adbf96', .5 + .5 * np.sin(q.v * q.k + np.abs(((q.u * 10) % 1) - .5) * 9))

    def knitted(k):
        def f(q):
            q.k = k
            return gr(q)
        return f
    hk = lambda k: (lambda q: .016 * np.sin(q.v * k + np.abs(((q.u * 10) % 1) - .5) * 9))
    ch.add(ring(W(220, 200), .61, .135, rot(y=1), n=20, flat=.8, ry=.60), knitted(420), res=(20, 84), tile=(384, 1536), height=hk(420), fiber=.1, fiber_len=.06)
    for pts, w in (([(282, 212, -.66), (306, 262, -.86), (318, 318, -.96)], .115), ([(292, 212, -.62), (335, 262, -.74), (352, 312, -.84)], .10)):
        P = [W(*p) for p in pts]
        ch.add(tube(P, [w * .8, w, w * 1.15], flat=.4, side=(1, -.35, .3), cap=.3), knitted(100), res=(18, 20), tile=(256, 384), height=hk(100), fiber=.1, fiber_len=.06)
        for t in np.linspace(-.8, .8, 4):
            e = P[2] + np.array([t * w * 1.05, -.0 - t * .03, .02 + t * .03])
            ch.add(tube([e, e + np.array([.015 + t * .012, -.01, -.11])], [.021]), '#bccaa5', res=(8, 8), tile=(32, 64), fiber=.1)
    ch.face(178, 261, 113, 6.2, (220, 126), 40)
    p, n = ch.hit(219, 112)
    ch.add(blob(p + n * .03, (.056, .07, .056)), lambda q: mix('#f79a35', '#e47717', .5 + .5 * q.n(6, 2)), res=(20, 14), tile=(128, 64), mat='soft', group='Nose', solid=False, fiber=.05)
