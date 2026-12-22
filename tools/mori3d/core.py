"""모리 3D 엔진: 매개변수 곡면(u, v 격자)으로 모양을 만들고, 같은 격자 위에 색 · 높이를 그려 텍스처와 노멀맵으로 굽는다.

좌표: 원본 그림을 440x440으로 봤을 때의 픽셀(px, py)을 그대로 쓴다. 200px = 1단위, 앞은 -Y, 위는 +Z.
곡면 함수는 (u, v) 배열 → (월드 좌표, 로컬 좌표). 색 함수는 Q를 받아 RGB(0~1)를 돌려준다.
"""
import math
import numpy as np
from PIL import Image, ImageDraw
from scipy.ndimage import gaussian_filter, gaussian_filter1d, map_coordinates, zoom
from scipy.spatial import cKDTree

TAU = math.tau
ATLAS = 2048
INK = '#3d2415'


# ---------- 작은 도구 ----------
def rgb(c):
    if isinstance(c, str):
        c = c.lstrip('#')
        return np.array([int(c[i:i + 2], 16) / 255 for i in (0, 2, 4)])
    return np.asarray(c, float)


def W(px, py, y=0.0):
    """그림 픽셀 → 월드."""
    return np.array([(px - 220) / 200, y, (220 - py) / 200])


def sm(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def mix(a, b, t):
    a, b = rgb(a), rgb(b)
    return a + (b - a) * np.asarray(t)[..., None]


def unit(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-9)


def rot(x=0, y=0, z=0):
    """도 단위 오일러(X → Y → Z). y가 +면 앞에서 볼 때 시계 방향으로 기운다."""
    x, y, z = map(math.radians, (x, y, z))
    cx, sx, cy, sy, cz, sz = math.cos(x), math.sin(x), math.cos(y), math.sin(y), math.cos(z), math.sin(z)
    X = np.array([[1, 0, 0], [0, cx, -sx], [0, sx, cx]])
    Y = np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]])
    Z = np.array([[cz, -sz, 0], [sz, cz, 0], [0, 0, 1]])
    return Z @ Y @ X


_T = np.random.default_rng(7).random((64, 64, 64))


def noise(p, f=1.0, octaves=1, seed=0):
    """부드러운 3D 값 노이즈, 대략 -1..1."""
    out, amp, tot = 0, 1.0, 0
    for o in range(octaves):
        q = np.moveaxis(p * f * 2 ** o + seed * 7.31 + o * 3.7, -1, 0)
        i = np.floor(q)
        t = q - i
        out = out + amp * (map_coordinates(_T, i + t * t * (3 - 2 * t), order=1, mode='grid-wrap') * 2 - 1)
        tot += amp
        amp *= 0.5
    return out / tot


def fib(n):
    """구 위에 고르게 놓인 n개 방향."""
    i = np.arange(n) + 0.5
    z = 1 - 2 * i / n
    a = i * math.pi * (3 - math.sqrt(5))
    r = np.sqrt(1 - z * z)
    return np.stack([r * np.cos(a), r * np.sin(a), z], -1)


def spline(pts, t):
    """점들을 지나는 Catmull-Rom, t는 0..1."""
    pts = np.asarray(pts, float)
    if pts.ndim == 1:
        pts = pts[:, None]
    n = len(pts) - 1
    ext = np.vstack([2 * pts[0] - pts[1], pts, 2 * pts[-1] - pts[-2]])
    s = np.clip(np.asarray(t) * n, 0, n - 1e-9)
    i = s.astype(int)
    f = (s - i)[..., None]
    a, b, c, d = ext[i], ext[i + 1], ext[i + 2], ext[i + 3]
    return 0.5 * (2 * b + (c - a) * f + (2 * a - 5 * b + 4 * c - d) * f ** 2 + (3 * b - a - 3 * c + d) * f ** 3)


# ---------- 곡면 ----------
def sphere_dir(u, v, front=0.0):
    """u=0.5가 정면(-Y), 이음매는 뒤. front>0이면 앞쪽에 격자와 픽셀을 더 준다."""
    a = (u - 0.5) * TAU
    a = a - front * np.sin(a)
    t = (v - 0.5) * math.pi
    c = np.cos(t)
    return np.stack([np.sin(a) * c, -np.cos(a) * c, np.sin(t)], -1)


def blob(c, r, R=None, shape=None, front=0.0, power=1.0):
    """타원체. shape(d, p) → 바뀐 로컬 좌표."""
    r = np.broadcast_to(np.asarray(r, float), 3)
    c = np.asarray(c, float)

    def f(u, v):
        d = sphere_dir(u, v, front)
        L = d * r
        if shape is not None:
            L = shape(d, L)
        return (L @ R.T if R is not None else L) + c, d
    return f


def star(c, balls, k=22, front=0.2):
    """한 점에서 다 보이는 공들의 부드러운 합집합(구름)."""
    c = np.asarray(c, float)
    B = [(np.asarray(b[:3]) - c, b[3]) for b in balls]

    def f(u, v):
        d = sphere_dir(u, v, front)
        acc = 0
        for o, r in B:
            b = d @ o
            disc = b * b - (o @ o - r * r)
            hit = np.where(disc > 0, b + np.sqrt(np.maximum(disc, 0)), 0)
            acc = acc + np.exp(k * hit)
        return d * (np.log(acc) / k)[..., None] + c, d
    return f


def tube(pts, rad, flat=1.0, side=None, closed=False, cap=None, wobble=None):
    """길을 따라가는 관. flat<1이면 side에 수직인 쪽으로 납작(잎 · 리본). rad는 길을 따른 반지름들."""
    pts = np.asarray(pts, float)
    rad = np.atleast_1d(np.asarray(rad, float))
    N = 240
    s = np.linspace(0, 1, N + 1)
    if closed:
        ext = np.vstack([pts[-3:], pts, pts[:4]])
        m = len(ext) - 1
        path = spline(ext, (3 + s * len(pts)) / m)
    else:
        path = spline(pts, s)
    seg = np.r_[0, np.cumsum(np.linalg.norm(np.diff(path, axis=0), axis=1))]
    total = seg[-1]
    path = np.stack([np.interp(s * total, seg, path[:, i]) for i in range(3)], -1)
    keys = np.interp(s * total, seg, s)
    rr = spline(rad, keys)[:, 0] if len(rad) > 1 else np.full(N + 1, rad[0])
    T = unit(np.gradient(path, axis=0))
    if closed:
        T[0] = T[-1] = unit(path[1] - path[-2])
    if side is not None:
        S = np.broadcast_to(np.asarray(side, float), T.shape)
        S = unit(S - T * (S * T).sum(-1, keepdims=True))
    else:
        S = np.zeros_like(T)
        h = np.array([0, -1.0, 0]) if abs(T[0][1]) < 0.9 else np.array([1.0, 0, 0])
        for i in range(N + 1):
            h = h - T[i] * (h @ T[i])
            h = h / np.linalg.norm(h)
            S[i] = h
        if closed:
            end = math.atan2(np.cross(S[-1], S[0]) @ T[0], S[-1] @ S[0])
            a = (s * end)[:, None]
            S = S * np.cos(a) + np.cross(T, S) * np.sin(a)
    B = np.cross(T, S)
    if not closed:
        q = (cap if cap is not None else 1.0) * rr.max()
        d = np.minimum(s, 1 - s) * total
        rr = rr * np.sqrt(np.clip(1 - (1 - np.clip(d / max(q, 1e-6), 0, 1)) ** 2, 0, 1))

    def f(u, v):
        # u: 둘레, v: 길이. 끝 뚜껑에 격자를 더 준다.
        vv = v if closed else (1 - np.cos(v * math.pi)) / 2 * 0.5 + v * 0.5
        get = lambda A: np.stack([np.interp(vv, s, A[:, i]) for i in range(3)], -1)
        a = u * TAU
        r = np.interp(vv, s, rr)
        if wobble is not None:
            r = r * wobble(u, vv)
        P = get(path) + get(S) * (np.cos(a) * r)[..., None] + get(B) * (np.sin(a) * r * flat)[..., None]
        return P, np.stack([np.cos(a), np.sin(a), vv], -1)
    f.length = total
    return f


def ring(c, R, r, rot_=None, n=16, flat=1.0, ry=None):
    a = np.arange(n) * TAU / n
    p = np.stack([R * np.sin(a), -(ry or R) * np.cos(a), 0 * a], -1)
    side = np.array([0, 0, 1.0])
    if rot_ is not None:
        p = p @ rot_.T
        side = rot_ @ side
    return tube(p + c, [r], flat=flat, side=side, closed=True)


def lathe(c, prof, R=None, mod=None, front=0.0):
    """(반지름, 높이) 단면을 아래에서 위로 돌린다. mod(각도, v) → 반지름 배율."""
    prof = np.asarray(prof, float)
    c = np.asarray(c, float)
    s = np.linspace(0, 1, 300)
    q = spline(prof, s)
    seg = np.r_[0, np.cumsum(np.linalg.norm(np.diff(q, axis=0), axis=1))]
    seg /= seg[-1]

    def f(u, v):
        a = (u - 0.5) * TAU
        a = a - front * np.sin(a)
        r = np.maximum(np.interp(v, seg, q[:, 0]), 0)
        z = np.interp(v, seg, q[:, 1])
        if mod is not None:
            r = r * mod(a, v)
        L = np.stack([np.sin(a) * r, -np.cos(a) * r, z], -1)
        return (L @ R.T if R is not None else L) + c, np.stack([np.sin(a), -np.cos(a), v], -1)
    return f


# ---------- 색을 칠할 때 쓰는 점 ----------
class Q:
    def __init__(self, P, L, u, v):
        self.P, self.L, self.u, self.v = P, L, u, v
        self.x, self.y, self.z = P[..., 0], P[..., 1], P[..., 2]
        self.px, self.py = self.x * 200 + 220, 220 - self.z * 200
        self.front = self.y < 0
        self.shape = u.shape

    def ell(self, cx, cy, rx, ry=None, a=0):
        """그림 위 타원까지의 정규화 거리(1이 테두리)."""
        a = math.radians(a)
        dx, dy = self.px - cx, self.py - cy
        X, Y = dx * math.cos(a) + dy * math.sin(a), -dx * math.sin(a) + dy * math.cos(a)
        return np.hypot(X / rx, Y / (ry or rx))

    def spot(self, cx, cy, rx, ry=None, a=0, soft=0.1, wob=0.0, wf=6):
        """앞면에만 있는 부드러운 타원 마스크."""
        e = self.ell(cx, cy, rx, ry, a)
        if wob:
            e = e + wob * noise(self.P, wf, 2)
        return (1 - sm(1 - soft, 1 + soft, e)) * self.front

    def n(self, f, o=1, seed=0):
        return noise(self.P, f, o, seed)

    def fill(self, c):
        return np.broadcast_to(rgb(c), self.shape + (3,)).copy()


# ---------- 캐릭터 ----------
MATS = {  # 거칠기, 금속, 발광, 알파
    'felt': (0.92, 0, 0, 1), 'soft': (0.62, 0, 0, 1), 'gloss': (0.24, 0, 0, 1), 'metal': (0.36, 0.6, 0, 1),
    'glow': (0.5, 0, 0.16, 1), 'light': (0.5, 0, 1.4, 1), 'glass': (0.06, 0, 0, 0.13),
    'ink': (0.5, 0, 0, 1)}


def smile(x, y, w, deep=0.36):
    a = np.linspace(0.12, 0.88, 11) * math.pi
    s = np.sin(a) - math.sin(0.12 * math.pi)
    return np.c_[x - np.cos(a) / math.cos(0.12 * math.pi) * w / 2, y + w * deep * s / s.max()]


class Part:
    pass


class Character:
    # 앱용 로우폴리: 원래 표면에서 이만큼(원래 좌표) 넘게 벗어나지 않는 가장 성긴 격자를 고른다. 법선은 고운 표면의
    # 것을 그대로 쓰고(소프트 엣지), 사라진 굴곡은 노멀맵에 굽는다. 0이면 원래 격자.
    error = 0.0
    budget = 1100       # 한 조각의 칸 수 상한(삼각형은 두 배). 넘치는 굴곡은 노멀맵 몫
    fur_detail = 1.0    # 앱용은 털을 줄이고 그만큼 넓게

    def __init__(self, id, name):
        self.id, self.name = id, name
        self.parts = []
        self.rng = np.random.default_rng(sum(map(ord, id)))
        self.keep = []          # 털이 비켜 줄 얼굴 자리 (월드 점, 반지름)
        self.flow = None        # 털이 퍼져 나가는 중심

    def add(self, f, col, res=(24, 16), tile=(256, 128), mat='felt', group='Body', height=None, fiber=0.0,
            fiber_dir='felt', fiber_len=0.12, fiber_n=1.0, bump=1.0, fur=None, inst=None, solid=True, ao=True, vary=0.03):
        """fiber: 섬유 결의 색 세기, fur: (개수, 길이, 너비, 눕기 0..1), inst: 4x4 행렬들(같은 조각 복사)."""
        p = Part()
        p.__dict__.update(f=f, col=col if callable(col) else (lambda q, c=col: q.fill(c)), res=res, tile=tile, mat=mat,
                          group=group, height=height, fiber=fiber, fiber_dir=fiber_dir, fiber_len=fiber_len,
                          fiber_n=fiber_n, bump=bump, fur=fur, inst=inst, solid=solid, ao=ao, vary=vary)
        nu, nv = res
        u, v = np.meshgrid(np.linspace(0, 1, nu + 1), np.linspace(0, 1, nv + 1))
        P, L = f(u, v)
        idx = np.arange((nu + 1) * (nv + 1)).reshape(nv + 1, nu + 1)
        a, b, c, d = idx[:-1, :-1].ravel(), idx[:-1, 1:].ravel(), idx[1:, 1:].ravel(), idx[1:, :-1].ravel()
        F = np.vstack([np.c_[a, b, c], np.c_[a, c, d]])
        V = P.reshape(-1, 3)
        A = np.linalg.norm(np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]]), axis=1)
        F = F[A > 1e-9]
        if self._volume(V, F) < 0:
            F = F[:, ::-1]
        N = self._normals(V, F)
        p.V, p.F, p.N, p.UV, p.grid = V, F, N, np.c_[u.ravel(), v.ravel()], (nv + 1, nu + 1)
        self.parts.append(p)
        self._bvh = None
        return p

    @staticmethod
    def _volume(V, F):
        C = V - V.mean(0)
        return (C[F[:, 0]] * np.cross(C[F[:, 1]], C[F[:, 2]])).sum()

    @staticmethod
    def _normals(V, F):
        """같은 자리의 정점(이음매 · 극점)은 법선을 합친다."""
        key = np.round(V, 5)
        _, inv = np.unique(key, axis=0, return_inverse=True)
        inv = inv.ravel()
        n = np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]])
        acc = np.zeros((inv.max() + 1, 3))
        for k in range(3):
            np.add.at(acc, inv[F[:, k]], n)
        return unit(acc)[inv]

    def low(self, p):
        """조각의 (정점, 삼각형, 법선, UV): error가 있으면 격자 줄을 솎아낸 로우폴리."""
        if not self.error:
            return p.V, p.F, p.N, p.auv
        if hasattr(p, 'lowpoly'):
            return p.lowpoly
        h, w = p.grid
        G = p.V.reshape(h, w, 3)
        limit = min(self.error, 0.022 * np.ptp(p.V, axis=0).max())      # 눈처럼 작은 것은 제 크기에 맞춰
        many = p.inst is not None and len(p.inst) > 60                  # 가시 · 깃털
        steps = (3, 4, 5, 6, 7, 8, 10, 12, 14, 16, 20, 24, 28, 32, 40, 48, 64, 96)
        pick = lambda n, k: np.unique(np.round(np.linspace(0, n - 1, k + 1)).astype(int))

        def loss(rows, cols):
            r, c = np.arange(h), np.arange(w)
            i = np.clip(np.searchsorted(rows, r, 'right') - 1, 0, len(rows) - 2)
            j = np.clip(np.searchsorted(cols, c, 'right') - 1, 0, len(cols) - 2)
            a = ((r - rows[i]) / (rows[i + 1] - rows[i]))[:, None, None]
            b = ((c - cols[j]) / (cols[j + 1] - cols[j]))[None, :, None]
            g = lambda y, x: G[rows[y]][:, cols[x]]
            P = (g(i, j) * (1 - b) + g(i, j + 1) * b) * (1 - a) + (g(i + 1, j) * (1 - b) + g(i + 1, j + 1) * b) * a
            return np.percentile(np.linalg.norm(P - G, axis=-1), 97)
        fits, close = None, None
        for ku in [k for k in steps if k < w - 1] + [w - 1]:
            for kv in [k for k in steps if k < h - 1] + [h - 1]:
                if ku * kv > self.budget or fits and ku * kv >= fits[0]:
                    break
                rows, cols = pick(h, kv), pick(w, ku)
                e = loss(rows, cols)
                if close is None or e < close[0]:
                    close = (e, rows, cols)
                if e <= limit:
                    fits = (ku * kv, rows, cols)
                    break
        _, rows, cols = fits or close
        if many:
            rows, cols = pick(h, 3), pick(w, 4)
        keep = (rows[:, None] * w + cols[None, :]).ravel()
        n, m = len(cols), len(rows)
        idx = np.arange(n * m).reshape(m, n)
        a, b, c, d = idx[:-1, :-1].ravel(), idx[:-1, 1:].ravel(), idx[1:, 1:].ravel(), idx[1:, :-1].ravel()
        F = np.vstack([np.c_[a, b, c], np.c_[a, c, d]])
        V = p.V[keep]
        # 정점 법선은 정점 간격만큼 고른 표면의 것: 잔굴곡이 정점에 걸려 얼룩지지 않고, 굴곡은 모두 노멀맵에 남는다
        M = p.N.reshape(h, w, 3)
        sv, su = .4 * (h - 1) / (m - 1), .4 * (w - 1) / (n - 1)
        round_ = np.abs(G[:, 0] - G[:, -1]).max() < 1e-6
        if m < h:
            M = gaussian_filter1d(M, sv, axis=0, mode='nearest')
        if n < w:
            M = gaussian_filter1d(M[:, :-1], su, axis=1, mode='wrap') if round_ else gaussian_filter1d(M, su, axis=1, mode='nearest')
            M = np.concatenate([M, M[:, :1]], 1) if round_ else M
        p.soft = unit(M)
        N = p.soft.reshape(-1, 3)[keep]
        g = np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]])
        F, g = F[np.linalg.norm(g, axis=1) > 1e-9], g[np.linalg.norm(g, axis=1) > 1e-9]
        if (g * N[F].mean(1)).sum() < 0:
            F = F[:, ::-1]
        p.rows, p.cols = rows, cols
        p.lowpoly = V, F, N, p.auv[keep]
        return p.lowpoly

    def _lost_detail(self, p, u, v, Pu, Pv):
        """로우폴리가 잃은 굴곡을 노멀맵 기울기로: 고운 법선을 성긴 격자의 보간 법선 기준으로 적는다."""
        p.auv = np.zeros((len(p.V), 2))
        self.low(p)
        h, w = p.grid
        M = p.soft[p.rows][:, p.cols]
        at = lambda A, y, x: unit(np.stack([map_coordinates(A[..., k], [y, x], order=1, mode='nearest') for k in range(3)], -1))
        gy, gx = v * (h - 1), u * (w - 1)
        base = at(M, np.interp(gy, p.rows, np.arange(len(p.rows))), np.interp(gx, p.cols, np.arange(len(p.cols))))
        fine = at(p.N.reshape(h, w, 3), gy, gx)     # 원래 격자가 보여 주던 만큼만 (더 고운 무늬까지 살리면 원래보다 거칠다)
        flat = lambda T: unit(T - base * (T * base).sum(-1, keepdims=True))
        z = np.maximum((fine * base).sum(-1), 0.35)
        del p.lowpoly
        return (fine * flat(Pu)).sum(-1) / z, (fine * flat(Pv)).sum(-1) / z

    # ----- 표면에 붙이기 -----
    def hit(self, px, py):
        """앞에서 (px, py)를 찔렀을 때 닿는 점과 법선."""
        from mathutils.bvhtree import BVHTree
        if self._bvh is None:
            V, F, k = [], [], 0
            for p in self.parts:
                if p.solid and p.inst is None:
                    V += p.V.tolist()
                    F += (p.F + k).tolist()
                    k += len(p.V)
            self._bvh = BVHTree.FromPolygons(V, F)
        o = W(px, py, -6)
        loc, nor, _, _ = self._bvh.ray_cast(o.tolist(), (0, 1, 0))
        if loc is None:
            loc, nor, _, _ = self._bvh.find_nearest(W(px, py, -0.6).tolist())
        n = np.array(nor)
        return np.array(loc), n if n[1] < 0 else -n

    def draw(self, pts, r, col, mat='ink', group='Mouth', lift=0.3, smooth=24, res=None, fiber=0.0, keep=True, flat=1.0):
        """그림 픽셀로 그린 선을 표면 위의 관으로."""
        q = spline(np.asarray(pts, float), np.linspace(0, 1, smooth))
        H = [self.hit(*a) for a in q]
        P = np.array([h + n * r * lift for h, n in H])
        P[1:-1] = (P[:-2] + 2 * P[1:-1] + P[2:]) / 4
        side = None
        if keep:
            self.keep += [(p, r * 2.2) for p in P]
        return self.add(tube(P, [r], flat=flat, side=side), col, res=res or (8, max(8, smooth)), tile=(32, 64), mat=mat,
                        group=group, fiber=fiber, solid=False, ao=False)

    def dot(self, px, py, r, col, mat='ink', group='Eyes', depth=0.55, ry=None, res=(20, 12), rz=0, glint=False, keep=True,
            tile=(64, 64), fiber=0.0):
        """표면에 붙인 납작한 알(눈 · 코 · 구슬)."""
        c, n = self.hit(px, py)
        n = unit(n + np.array([0, -0.6, 0]))
        s = unit(np.cross(np.array([0, 0, 1.0]), -n))
        up = np.cross(-n, s)
        a = math.radians(rz)
        s, up = s * math.cos(a) + up * math.sin(a), up * math.cos(a) - s * math.sin(a)
        R = np.stack([s, -n, up], 1)

        def paint(q):
            C = q.fill(col)
            if glint:
                d = q.L
                g = np.linalg.norm(d - unit(np.array([-0.38, -0.8, 0.46])), axis=-1)
                C = mix(C, '#7a5238', 0.35 * (1 - sm(0.2, 0.9, np.linalg.norm(d - unit(np.array([0.3, -0.8, -0.5])), axis=-1))))
                C = mix(C, '#ffffff', 0.85 * (1 - sm(0.13, 0.21, g)))
            return C
        if keep:
            self.keep.append((c, r * 1.5))
        return self.add(blob(c, (r, r * depth, ry or r), R), paint, res=res, tile=tile, mat=mat, group=group, solid=False,
                        ao=False, fiber=fiber)

    def face(self, x1, x2, ey, r=7.5, mouth=None, w=36, style='smile', nose=None, thick=2.6, ink=INK):
        """눈 두 개와 입. mouth=(x, y)는 입의 양 끝 높이."""
        for x in (x1, x2):
            self.dot(x, ey, r / 200, ink, glint=True)
        if self.flow is None:
            self.flow = self.hit((x1 + x2) / 2, ey + 8)[0]
        if nose:
            self.dot(nose[0], nose[1], nose[2] / 200, nose[4], mat='soft', group='Nose', depth=0.75, ry=nose[3] / 200, glint=True)
        if mouth:
            mx, my = mouth
            if style == 'smile':
                self.draw(smile(mx, my, w), thick / 200, ink)
            else:   # 동물 입: ω
                h = w / 2
                for s in (-1, 1):
                    self.draw(smile(mx + s * h / 2, my, h, 0.42), thick / 200, ink, smooth=16)
                if nose:
                    self.draw([(mx, nose[1] + nose[3] * 0.6), (mx, my)], thick / 200, ink, smooth=8)

    def whiskers(self, lines, col='#7a5236', r=1.7):
        for a, b in lines:
            m = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2 - 1.5)
            self.draw([a, m, b], r / 200, col, mat='felt', group='Body', smooth=10, res=(6, 8), keep=False)

    # ----- 굽기 -----
    def _place_tiles(self):
        """큰 것부터 선반에 채운다. 넘치면 전체를 줄인다."""
        order = sorted(self.parts, key=lambda p: (-p.tile[1], -p.tile[0]))
        k = 1.0
        while True:
            x = y = shelf = 0
            ok = True
            for p in order:
                w, h = max(8, int(p.tile[0] * k)), max(8, int(p.tile[1] * k))
                if x + w > ATLAS:
                    x, y, shelf = 0, y + shelf, 0
                if y + h > ATLAS:
                    ok = False
                    break
                p.box = (x, y, w, h)
                x += w
                shelf = max(shelf, h)
            if ok:
                return
            k *= 0.93

    def _occlusion(self):
        """다른 조각이 가까운 곳을 살짝 어둡게(실시간 렌더러에는 접촉 그림자가 없다)."""
        big = [p for p in self.parts if p.ao]
        for p in self.parts:
            p.occ = np.ones(p.grid)
            if not p.ao or not p.solid or p.inst is not None:
                continue
            for o in big:
                if o is p or o.inst is not None:
                    continue
                d = cKDTree(o.V).query(p.V)[0]
                span = min(0.15, 0.3 * np.ptp(o.V, axis=0).max(), 0.3 * np.ptp(p.V, axis=0).max())
                a = 0.4 + 0.6 * sm(0.1, 1, d / span)
                p.occ = np.minimum(p.occ, a.reshape(p.grid))

    def _strokes(self, p, P, w, h, Pu, Pv, lu, lv, N):
        """섬유 결: 방향을 따라 짧은 선을 잔뜩 긋는다. 128이 평평."""
        area = (lu * lv).ravel()
        total = area.sum()
        lpx = p.fiber_len
        n = int(min(60000, max(150, total / (lpx * 0.0034) * p.fiber_n)))
        pick = self.rng.choice(area.size, n, p=area / total)
        y, x = np.divmod(pick, w)
        PP, NN = P.reshape(-1, 3)[pick], N.reshape(-1, 3)[pick]
        if p.fiber_dir == 'flow':
            t = PP - self.flow + np.array([0, 0, -0.25]) + self.rng.normal(0, 0.16, (n, 3))
        elif callable(p.fiber_dir):
            t = p.fiber_dir(PP) + self.rng.normal(0, 0.1, (n, 3))
        else:
            t = self.rng.normal(0, 1, (n, 3))
        t = unit(t - NN * (t * NN).sum(-1, keepdims=True))
        LU, LV = lu.ravel()[pick], lv.ravel()[pick]
        lens = lpx * self.rng.uniform(0.5, 1.3, n)
        du = (t * Pu.reshape(-1, 3)[pick]).sum(-1) / LU ** 2 * lens
        dv = (t * Pv.reshape(-1, 3)[pick]).sum(-1) / LV ** 2 * lens
        du = np.clip(du, -w * 0.12, w * 0.12)
        bend = self.rng.normal(0, 0.18 if p.fiber_dir == 'felt' else 0.06, n)
        # 두 겹으로 나눠 그리고 평균내면 섬유가 서로 비쳐 보인다.
        layers = [Image.new('L', (w, h), 128) for _ in range(2)]
        pens = [ImageDraw.Draw(im) for im in layers]
        tone = np.clip(self.rng.normal(128, 44, n), 20, 236).astype(int)
        for k in range(n):
            x0, y0, a, b, e = x[k], y[k], du[k], dv[k], bend[k]
            pens[k % 2].line([(x0, y0), (x0 + a / 2 - b * e, y0 + b / 2 + a * e), (x0 + a, y0 + b)], fill=int(tone[k]), width=2 + (k % 4 == 0))
        return gaussian_filter(sum(np.asarray(im, float) for im in layers) / 2, 1.0) / 128 - 1

    def bake(self):
        if self.flow is None:
            self.flow = np.array([0, -1.0, 0])
        self._place_tiles()
        self._occlusion()
        color = np.full((ATLAS, ATLAS, 3), 0.5, np.float32)
        normal = np.zeros((ATLAS, ATLAS, 3), np.float32)
        normal[..., 2] = 1
        for p in self.parts:
            x, y, w, h = p.box
            pad = 2 if min(w, h) > 16 else 1
            u = np.clip((np.arange(w) + 0.5 - pad) / (w - 2 * pad), 0, 1)
            v = np.clip((np.arange(h) + 0.5 - pad) / (h - 2 * pad), 0, 1)
            u, v = np.meshgrid(u, v)
            P, L = p.f(u, v)
            q = Q(P, L, u, v)
            C = np.array(p.col(q), float)
            Pu, Pv = np.gradient(P, axis=1), np.gradient(P, axis=0)
            floor = 0.02 * max(np.linalg.norm(Pu, axis=-1).max(), np.linalg.norm(Pv, axis=-1).max())
            lu, lv = (np.maximum(np.linalg.norm(A, axis=-1), floor) for A in (Pu, Pv))
            N = unit(np.cross(Pu, Pv))
            H = np.zeros((h, w)) if p.height is None else np.array(p.height(q), float)
            if p.fiber:
                S = self._strokes(p, P, w, h, Pu, Pv, lu, lv, N)
                C = C * (1 + p.fiber * S[..., None])
                H = H + S * 0.006 * p.bump * min(1, p.fiber / 0.16)
            if p.vary:
                C = C * (1 + p.vary * noise(P, 3.1, 2, 5))[..., None]
            occ = zoom(p.occ, (h / p.grid[0], w / p.grid[1]), order=1)[:h, :w]
            # 가려진 곳은 검게가 아니라 진하고 따뜻하게.
            C = np.clip(C, 0, 1)
            C = C * occ[..., None] + (C ** 1.35 * np.array([0.70, 0.60, 0.56])) * (1 - occ[..., None])
            color[y:y + h, x:x + w] = np.clip(C, 0, 1)
            gx, gy = np.gradient(H, axis=1) / lu, np.gradient(H, axis=0) / lv
            if self.error and p.inst is None:
                a, b = self._lost_detail(p, u, v, Pu, Pv)
                gx, gy = gx - a, gy - b
            normal[y:y + h, x:x + w] = unit(np.stack([-np.clip(gx, -2, 2), -np.clip(gy, -2, 2), np.ones_like(gx)], -1))
            p.auv = np.c_[(x + pad + p.UV[:, 0] * (w - 2 * pad)) / ATLAS, (y + pad + p.UV[:, 1] * (h - 2 * pad)) / ATLAS]
        # 배열의 0행이 UV의 v=0(아래)이므로 저장할 때 뒤집는다.
        to = lambda a: Image.fromarray((np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8)[::-1])
        return to(color), to(normal * 0.5 + 0.5)

    def _fur(self, p):
        n, length, width, lay = p.fur
        n, width = int(n * self.fur_detail), width / self.fur_detail ** 0.6
        V, F, N = p.V, p.F, p.N
        A = np.linalg.norm(np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]]), axis=1)
        t = self.rng.choice(len(F), n, p=A / A.sum())
        b = self.rng.dirichlet((1, 1, 1), n)
        at = lambda X: (X[F[t]] * b[..., None]).sum(1)
        P, NN, U = at(V), unit(at(N)), at(p.auv)
        length, lay = length * 0.8, lay * 0.8 + 0.2      # 짧고 눕게: 윤곽이 뾰족하지 않다
        L = length * self.rng.uniform(0.5, 1.2, n)
        for c, r in self.keep:                      # 얼굴 앞은 짧게
            L = np.where(np.linalg.norm(P - c, axis=1) < r + length * 0.4, 0, L)
        for o in self.parts:                        # 다른 조각 속에 묻힌 털은 버린다
            if o is not p and o.solid and o.inst is None and o.ao:
                d, i = cKDTree(o.V).query(P)
                L = np.where((((P - o.V[i]) * o.N[i]).sum(-1) < 0) & (d < 0.6), 0, L)
        k = L > 0
        P, NN, U, L = P[k], NN[k], U[k], L[k]
        T = P - self.flow + np.array([0, 0, -0.3])
        T = unit(T - NN * (T * NN).sum(-1, keepdims=True))
        T = unit(T + self.rng.normal(0, 0.45, T.shape))
        D = unit(NN * (1 - lay) + T * lay)
        S = unit(np.cross(D, NN) + 1e-6)
        w = width * self.rng.uniform(0.7, 1.3, len(P))[:, None]
        base = P - NN * 0.012
        tri = np.stack([base - S * w, base + S * w, P + D * L[:, None]], 1)
        g = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])
        flip = (g * NN).sum(-1) < 0
        tri[flip] = tri[flip][:, [1, 0, 2]]
        jit = self.rng.normal(0, 0.004, (len(P), 1, 2))
        lo, hi = p.auv.min(0) + 0.002, p.auv.max(0) - 0.002
        uv = np.clip(np.repeat(U[:, None], 3, 1) + jit + self.rng.normal(0, 0.0008, (len(P), 3, 2)), lo, hi)
        return tri.reshape(-1, 3), np.arange(len(P) * 3).reshape(-1, 3), np.repeat(NN, 3, 0), uv.reshape(-1, 2)

    def meshes(self):
        """그룹 이름 → (정점, 삼각형, 법선, UV, 재질 번호, 재질 목록). bake() 다음에 부른다."""
        out, fur = {}, []
        for p in self.parts:
            pieces = [self.low(p)]
            if p.inst is not None:
                pieces = []
                V, F, N, U = self.low(p)
                for M in p.inst:
                    A = M[:3, :3]
                    pieces.append((V @ A.T + M[:3, 3], F, unit(N @ np.linalg.inv(A)), U))
            if p.fur:       # 털은 따로: 멀리서는 이 오브젝트만 끄면 된다
                V, F, N, U = self._fur(p)
                fur.append((V, F, N, U, p.mat))
            g = out.setdefault(p.group, dict(V=[], F=[], N=[], UV=[], M=[], mats=[], k=0))
            if p.mat not in g['mats']:
                g['mats'].append(p.mat)
            for V, F, N, U in pieces:
                g['V'].append(V)
                g['F'].append(F + g['k'])
                g['N'].append(N)
                g['UV'].append(U)
                g['M'].append(np.full(len(F), g['mats'].index(p.mat)))
                g['k'] += len(V)
        if fur:
            k = np.cumsum([0] + [len(f[0]) for f in fur])
            mats = sorted({f[4] for f in fur})
            out['Fur'] = dict(V=[f[0] for f in fur], F=[f[1] + a for f, a in zip(fur, k)], N=[f[2] for f in fur], UV=[f[3] for f in fur],
                              M=[np.full(len(f[1]), mats.index(f[4])) for f in fur], mats=mats)
        return {n: tuple(np.concatenate(g[k]) for k in ('V', 'F', 'N', 'UV', 'M')) + (g['mats'],) for n, g in out.items()}


def frame(pos, normal, down=(0, 0, -1), lift=0.0, scale=1.0, spin=0.0):
    """표면에 눕힌 조각의 4x4: 로컬 -Z가 down 쪽, 로컬 -Y가 바깥(법선). lift는 끝이 들리는 각도(도)."""
    n = np.asarray(normal, float)
    d = np.asarray(down, float)
    d = unit(d - n * (d @ n))
    x = np.cross(n, d)
    a = math.radians(lift)
    d, n = d * math.cos(a) + n * math.sin(a), n * math.cos(a) - d * math.sin(a)
    if spin:
        s = math.radians(spin)
        d, x = d * math.cos(s) + x * math.sin(s), x * math.cos(s) - d * math.sin(s)
    M = np.eye(4)
    M[:3, 0], M[:3, 1], M[:3, 2], M[:3, 3] = x, -n, -d, pos
    if np.linalg.det(M[:3, :3]) < 0:
        M[:3, 0] *= -1
    M[:3, :3] = M[:3, :3] * np.asarray(scale)
    return M
