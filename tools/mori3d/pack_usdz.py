"""app.py가 만든 메시 · 텍스처 · PNG를 앱의 Resources에 넣는다. (pip install usd-core numpy pillow)

    python tools/mori3d/pack_usdz.py tools/mori3d/out/app [--dest ios/SCOO/Resources] [--no-png]
"""
import argparse
import glob
import os
import re
import shutil
import tempfile

import numpy as np
from PIL import Image
from pxr import Gf, Sdf, Usd, UsdGeom, UsdShade, UsdUtils, Vt

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
# 거칠기, 금속, 발광, 알파 (core.py의 MATS와 같다)
MATS = {'felt': (0.92, 0, 0, 1), 'soft': (0.62, 0, 0, 1), 'gloss': (0.24, 0, 0, 1), 'metal': (0.36, 0.6, 0, 1),
        'glow': (0.5, 0, 0.16, 1), 'light': (0.5, 0, 1.4, 1), 'glass': (0.06, 0, 0, 0.13), 'ink': (0.5, 0, 0, 1),
        'cloth': (0.9, 0, 0, 1)}


def material(stage, kind):
    rough, metal, glow, alpha = MATS[kind]
    path = f'/Mori/Materials/{kind}'
    m = UsdShade.Material.Define(stage, path)
    s = UsdShade.Shader.Define(stage, path + '/surface')
    s.CreateIdAttr('UsdPreviewSurface')
    put = lambda n, t, v: s.CreateInput(n, t).Set(v)
    put('roughness', Sdf.ValueTypeNames.Float, rough)
    put('metallic', Sdf.ValueTypeNames.Float, float(metal))
    put('opacity', Sdf.ValueTypeNames.Float, float(alpha))
    m.CreateSurfaceOutput().ConnectToSource(s.ConnectableAPI(), 'surface')
    if kind == 'cloth':     # 무늬는 앱이 입힌다
        put('diffuseColor', Sdf.ValueTypeNames.Color3f, Gf.Vec3f(.8, .8, .8))
        return m
    st = UsdShade.Shader.Define(stage, path + '/st')
    st.CreateIdAttr('UsdPrimvarReader_float2')
    st.CreateInput('varname', Sdf.ValueTypeNames.String).Set('st')
    uv = st.CreateOutput('result', Sdf.ValueTypeNames.Float2)

    def texture(name, file, space):
        t = UsdShade.Shader.Define(stage, f'{path}/{name}')
        t.CreateIdAttr('UsdUVTexture')
        t.CreateInput('file', Sdf.ValueTypeNames.Asset).Set(file)
        t.CreateInput('st', Sdf.ValueTypeNames.Float2).ConnectToSource(uv)
        t.CreateInput('sourceColorSpace', Sdf.ValueTypeNames.Token).Set(space)
        for w in ('wrapS', 'wrapT'):
            t.CreateInput(w, Sdf.ValueTypeNames.Token).Set('clamp')
        return t
    c = texture('color', 'color.jpg', 'sRGB')
    rgb = c.CreateOutput('rgb', Sdf.ValueTypeNames.Float3)
    s.CreateInput('diffuseColor', Sdf.ValueTypeNames.Color3f).ConnectToSource(rgb)
    if glow:
        c2 = texture('light', 'color.jpg', 'sRGB')
        g = min(1.0, glow)
        c2.CreateInput('scale', Sdf.ValueTypeNames.Float4).Set(Gf.Vec4f(g, g, g, 1))
        s.CreateInput('emissiveColor', Sdf.ValueTypeNames.Color3f).ConnectToSource(c2.CreateOutput('rgb', Sdf.ValueTypeNames.Float3))
    if kind not in ('glass', 'ink'):
        n = texture('normal', 'normal.jpg', 'raw')
        n.CreateInput('scale', Sdf.ValueTypeNames.Float4).Set(Gf.Vec4f(2, 2, 2, 1))
        n.CreateInput('bias', Sdf.ValueTypeNames.Float4).Set(Gf.Vec4f(-1, -1, -1, 0))
        s.CreateInput('normal', Sdf.ValueTypeNames.Normal3f).ConnectToSource(n.CreateOutput('rgb', Sdf.ValueTypeNames.Float3))
    return m


def pack(id, src, dest):
    z = np.load(os.path.join(src, 'mesh', f'{id}.npz'))
    with tempfile.TemporaryDirectory() as d:
        shutil.copy(os.path.join(src, 'tex', f'{id}.jpg'), os.path.join(d, 'color.jpg'))
        shutil.copy(os.path.join(src, 'tex', f'{id}_n.jpg'), os.path.join(d, 'normal.jpg'))
        path = os.path.join(d, 'mori.usdc')
        stage = Usd.Stage.CreateNew(path)
        UsdGeom.SetStageUpAxis(stage, UsdGeom.Tokens.y)
        UsdGeom.SetStageMetersPerUnit(stage, 1.0)
        top = UsdGeom.Xform.Define(stage, '/Mori')
        stage.SetDefaultPrim(top.GetPrim())
        UsdGeom.Scope.Define(stage, '/Mori/Materials')
        mats, groups = {}, {}
        for key in sorted({k.rsplit('|', 1)[0] for k in z.files}):
            group, kind = key.split('|')
            V, N, U, F = (z[f'{key}|{a}'] for a in 'VNUF')
            groups.setdefault(group, []).append((kind, V, N, U, F))
        for group, parts in groups.items():
            allv = np.concatenate([p[1] for p in parts])
            pivot = (allv.min(0) + allv.max(0)) / 2 if group == 'Eyes' else np.zeros(3)
            x = UsdGeom.Xform.Define(stage, f'/Mori/{group}')
            if group == 'Eyes':     # 깜빡임이 눈 가운데를 기준으로 되게
                x.AddTranslateOp().Set(Gf.Vec3d(*map(float, pivot)))
            for i, (kind, V, N, U, F) in enumerate(parts):
                kind = kind.rstrip('_')
                m = UsdGeom.Mesh.Define(stage, f'/Mori/{group}/{group}_{kind}_{i}')
                P = (V - pivot).astype(np.float32)
                m.CreatePointsAttr(Vt.Vec3fArray.FromNumpy(P))
                m.CreateNormalsAttr(Vt.Vec3fArray.FromNumpy(N))
                m.SetNormalsInterpolation(UsdGeom.Tokens.vertex)
                m.CreateFaceVertexCountsAttr(Vt.IntArray(len(F), 3))
                m.CreateFaceVertexIndicesAttr(Vt.IntArray.FromNumpy(F.ravel()))
                m.CreateSubdivisionSchemeAttr(UsdGeom.Tokens.none)
                m.CreateDoubleSidedAttr(group.startswith('Fur') or group == 'Cloth')
                m.CreateExtentAttr(Vt.Vec3fArray.FromNumpy(np.stack([P.min(0), P.max(0)])))
                st = UsdGeom.PrimvarsAPI(m).CreatePrimvar('st', Sdf.ValueTypeNames.TexCoord2fArray, UsdGeom.Tokens.vertex)
                st.Set(Vt.Vec2fArray.FromNumpy(U))
                if kind not in mats:
                    mats[kind] = material(stage, kind)
                UsdShade.MaterialBindingAPI.Apply(m.GetPrim()).Bind(mats[kind])
        stage.GetRootLayer().Save()
        out = os.path.join(dest, 'Mori', f'Mori-{id}.usdz')
        assert UsdUtils.CreateNewUsdzPackage(Sdf.AssetPath(path), out)
        check = Usd.Stage.Open(out)
        assert check.GetDefaultPrim() and {'Body', 'Eyes', 'Cloth', 'Daisy'} <= {p.GetName() for p in check.GetDefaultPrim().GetChildren()}, id
    shutil.copy(os.path.join(src, 'tex', f'{id}_gray.jpg'), os.path.join(dest, 'Mori', f'MoriGray-{id}.jpg'))
    return os.path.getsize(out)


def main():
    a = argparse.ArgumentParser()
    a.add_argument('src')
    a.add_argument('--dest', default=os.path.join(ROOT, 'ios/SCOO/Resources'))
    a.add_argument('--ids', default='')
    a.add_argument('--no-png', action='store_true')
    a = a.parse_args()
    os.makedirs(os.path.join(a.dest, 'Mori'), exist_ok=True)
    ids = a.ids.split(',') if a.ids else sorted(os.path.basename(p)[:-4] for p in glob.glob(os.path.join(a.src, 'mesh', '*.npz')))
    sizes = {id: pack(id, a.src, a.dest) for id in ids}
    print(f'USDZ {len(sizes)}개, 합계 {sum(sizes.values()) / 1e6:.1f}MB, 가장 큰 것 {max(sizes, key=sizes.get)} {max(sizes.values()) / 1e6:.2f}MB')
    for id in ids:                       # app.py --big로 만든 것이 있으면 사진용 그림도
        big = os.path.join(a.src, 'big', f'{id}.png')
        if os.path.exists(big):
            Image.open(big).save(os.path.join(a.dest, 'Mori', f'MoriBig-{id}.webp'), quality=88, method=6)
    if a.no_png:
        return
    swift = open(os.path.join(ROOT, 'ios/SCOO/Models/Species.swift'), encoding='utf-8').read()
    assets = dict(re.findall(r'Species\(id: "(\w+)", name: "[^"]+", assetName: "([\w-]+)"', swift), daisy='Daisy')
    for id, name in assets.items():
        png = os.path.join(a.src, 'png', f'{id}.png')
        if not os.path.exists(png) or (a.ids and id not in ids):
            continue
        folder = os.path.join(a.dest, 'Assets.xcassets', f'{name}.imageset')
        shutil.copy(png, glob.glob(os.path.join(folder, '*.png'))[0])
        if id == 'mori':
            Image.open(png).resize((240, 240), Image.LANCZOS).save(
                glob.glob(os.path.join(ROOT, 'ios/SCOOWatch/Assets.xcassets/Companion-mori.imageset/*.png'))[0], optimize=True)


if __name__ == '__main__':
    main()
