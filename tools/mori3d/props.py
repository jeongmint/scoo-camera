"""워치의 '내 상태' 화면에 모리와 같이 나오는 소품(방석 · 매트 · 차)을 3D로 그려 PNG로 넣는다.

    python tools/mori3d/props.py [--dest ios/SCOOWatch/Assets.xcassets]
"""
import argparse
import math
import os
import sys

import bpy
import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build as B  # noqa: E402

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
U = 0.1                 # 소품 좌표 1 = 장면 0.1


def material(color, rough=0.85, bump=0.0, metal=0.0):
    m = bpy.data.materials.new('m')
    m.use_nodes = True
    t = m.node_tree
    b = next(n for n in t.nodes if n.type == 'BSDF_PRINCIPLED')
    rgb = [int(color[i:i + 2], 16) / 255 for i in (1, 3, 5)]
    b.inputs['Base Color'].default_value = (*[c ** 2.2 for c in rgb], 1)
    b.inputs['Roughness'].default_value, b.inputs['Metallic'].default_value = rough, metal
    if bump:
        n, k = t.nodes.new('ShaderNodeTexNoise'), t.nodes.new('ShaderNodeBump')
        n.inputs['Scale'].default_value, k.inputs['Strength'].default_value = 900, bump
        k.inputs['Distance'].default_value = 0.0006
        t.links.new(n.outputs[0], k.inputs['Height'])
        t.links.new(k.outputs[0], b.inputs['Normal'])
    return m


def add(kind, size, at, mat, bevel=0.0, turn=(0, 0, 0)):
    if kind == 'box':
        bpy.ops.mesh.primitive_cube_add(size=1)
    elif kind == 'ball':
        bpy.ops.mesh.primitive_uv_sphere_add(radius=.5, segments=64, ring_count=32)
    elif kind == 'ring':
        bpy.ops.mesh.primitive_torus_add(major_radius=.5, minor_radius=bevel, major_segments=96, minor_segments=20)
    else:
        bpy.ops.mesh.primitive_cylinder_add(radius=.5, depth=1, vertices=64)
    o = bpy.context.object
    o.scale = [s * U for s in size]
    o.rotation_euler = turn
    o.location = [a * U for a in at]
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    if bevel and kind != 'ring':
        m = o.modifiers.new('b', 'BEVEL')
        m.width, m.segments = bevel * U, 8
    bpy.ops.object.shade_smooth()
    o.data.materials.append(mat)


def cushion():
    felt, seam = material('#f0a878', bump=.6), material('#d98a5c', bump=.6)
    add('ball', (1.9, 1.7, .62), (0, 0, .3), felt)
    add('ring', (1.86, 1.66, 1.6), (0, 0, .29), seam, .022)


def mat():
    cloth, edge, pillow = material('#b9cbe6', bump=.6), material('#8fa8cf', bump=.6), material('#fbf6ea', bump=.6)
    add('box', (2.5, 1.3, .14), (0, 0, .07), edge, .07)
    add('box', (2.36, 1.16, .1), (0, 0, .13), cloth, .05)
    add('ball', (.62, .95, .26), (-.86, 0, .27), pillow)


def car():
    paint, dark = material('#f0a878', .35), material('#3a3433', .7)
    lamp, metal, tire = material('#fff3c4', .2), material('#d8d8dc', .3, metal=.8), material('#6b6564', .9)
    add('box', (2.1, 1.5, .72), (0, 0, .56), paint, .3)
    add('box', (1.5, .5, .1), (0, -.3, .9), dark, .04)
    for x in (-.68, .68):
        add('ball', (.36, .2, .36), (x, -.74, .62), lamp)
        add('ring', (.36, .36, .5), (x, -.76, .62), metal, .07, (math.pi / 2, 0, 0))
        add('tube', (.46, .46, .34), (x * 1.18, -.42, .23), tire, .08, (0, math.pi / 2, 0))
    add('box', (.62, .08, .16), (0, -.76, .5), dark, .06)
    add('box', (1.7, .16, .13), (0, -.76, .3), metal, .06)


def main():
    a = argparse.ArgumentParser()
    a.add_argument('--dest', default=os.path.join(ROOT, 'ios/SCOOWatch/Assets.xcassets'))
    a = a.parse_args()
    for name, make in (('cushion', cushion), ('mat', mat), ('car', car)):
        bpy.ops.wm.read_factory_settings(use_empty=True)
        make()
        s = bpy.context.scene
        B.setup_render(s, 480, 48)
        el = math.radians(16)
        d = B.np_vec((0, -math.cos(el), math.sin(el)))
        s.camera.data.ortho_scale = .3
        s.camera.location = B.np_vec((0, 0, .04)) + d
        s.camera.rotation_euler = d.to_track_quat('Z', 'Y').to_euler()
        path = os.path.join(a.dest, f'Prop-{name}.imageset', f'{name}.png')
        os.makedirs(os.path.dirname(path), exist_ok=True)
        s.render.filepath = path
        bpy.ops.render.render(write_still=True)
        im = Image.open(path).convert('RGBA')
        alpha = np.asarray(im)[..., 3] > 8
        ys, xs = np.where(alpha)
        im = im.crop((xs.min(), ys.min(), xs.max() + 1, ys.max() + 1))
        im = im.resize((280, round(280 * im.height / im.width)), Image.LANCZOS)
        im.save(path, optimize=True)
        print(name, im.size)


if __name__ == '__main__':
    main()
