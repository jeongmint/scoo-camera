"""모리 41종을 3D로: 만들기 → .blend → GLB · USDZ → 미리보기.

    python tools/mori3d/build.py --out out/mori3d              # 전부
    python tools/mori3d/build.py --out out/mori3d --ids tori,mori --render 480

필요한 것: pip install "bpy==5.3.1" pillow scipy (Python 3.13)
"""
import argparse
import math
import os
import sys
import time

import bpy
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from characters import RECIPES  # noqa: E402
from core import MATS  # noqa: E402

SIZE = 0.1      # 1단위(200px) = 10cm → 모리 하나가 약 20cm
FPS = 24
IDLE = 72       # 3초 숨쉬기 고리


def material(id, kind, color, normal):
    rough, metal, glow, alpha = MATS[kind]
    m = bpy.data.materials.new(f'{id}_{kind}')
    m.use_backface_culling = kind == 'glass'
    nt = m.node_tree
    b = next(n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED')
    tex = nt.nodes.new('ShaderNodeTexImage')
    tex.image = color
    nt.links.new(tex.outputs['Color'], b.inputs['Base Color'])
    b.inputs['Roughness'].default_value = rough
    b.inputs['Metallic'].default_value = metal
    b.inputs['Specular IOR Level'].default_value = {'felt': 0.25, 'ink': 0.3}.get(kind, 0.5)
    if glow:
        nt.links.new(tex.outputs['Color'], b.inputs['Emission Color'])
        b.inputs['Emission Strength'].default_value = glow
    if alpha < 1:
        b.inputs['Alpha'].default_value = alpha
        m.surface_render_method = 'BLENDED'
    if kind not in ('glass', 'ink'):
        img = nt.nodes.new('ShaderNodeTexImage')
        img.image = normal
        nm = nt.nodes.new('ShaderNodeNormalMap')
        nt.links.new(img.outputs['Color'], nm.inputs['Color'])
        nt.links.new(nm.outputs['Normal'], b.inputs['Normal'])
    return m


def build(id, out, tex):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    ch = RECIPES[id]()
    color, normal = ch.bake()
    folder = os.path.join(out, 'textures')
    os.makedirs(folder, exist_ok=True)
    images = []
    for im, tag in ((color, 'color'), (normal, 'normal')):
        path = os.path.join(folder, f'{id}_{tag}.jpg')
        n = tex if tag == 'color' else tex // 2
        im.resize((n, n), 1 if n == im.width else 3).save(path, quality=84 if tag == 'color' else 80, subsampling=2 if tag == 'color' else 0)
        img = bpy.data.images.load(path)
        if tag == 'normal':
            img.colorspace_settings.name = 'Non-Color'
        images.append(img)
    data = ch.meshes()
    low = min(d[0][:, 2].min() for d in data.values())
    root = bpy.data.objects.new(f'mori_{id}', None)
    root['low'] = float(low)
    bpy.context.scene.collection.objects.link(root)
    mats, objs, tris = {}, {}, 0
    for name, (V, F, N, UV, M, kinds) in data.items():
        V = (V - [0, 0, low]) * SIZE
        pivot = (V.min(0) + V.max(0)) / 2 if name == 'Eyes' else np.zeros(3)
        me = bpy.data.meshes.new(f'{id}_{name}')
        me.from_pydata((V - pivot).tolist(), [], F.tolist())
        me.polygons.foreach_set('material_index', M.astype(np.int32))
        me.polygons.foreach_set('use_smooth', np.ones(len(F), bool))
        uv = me.uv_layers.new(name='UVMap')
        uv.data.foreach_set('uv', UV[F.ravel()].astype(np.float32).ravel())
        for k in kinds:
            mats.setdefault(k, None)
            mats[k] = mats[k] or material(id, k, *images)
            me.materials.append(mats[k])
        me.normals_split_custom_set_from_vertices(N.tolist())
        me.update()
        o = bpy.data.objects.new(f'{id}_{name}', me)
        o.parent = root
        o.location = pivot
        o.visible_shadow = name != 'Fur'     # 미리보기 렌더에서 털 하나하나가 얼룩지지 않게
        bpy.context.scene.collection.objects.link(o)
        objs[name] = o
        tris += len(F)
    animate(root, objs.get('Eyes'))
    bpy.context.scene['title'] = ch.name
    return root, tris


def animate(root, eyes):
    """앱의 떠 있는 모리처럼 숨쉬고 갸웃하고 깜빡인다."""
    s = bpy.context.scene
    s.render.fps, s.frame_start, s.frame_end = FPS, 1, IDLE + 1
    for i in range(0, IDLE + 1, 6):
        t = i / IDLE * math.tau
        b = 0.022 * math.sin(t)
        root.scale = (1 - b * 0.6, 1 - b * 0.6, 1 + b)
        root.rotation_euler = (0, math.radians(2) * math.sin(t + 0.6), 0)
        root.keyframe_insert('scale', frame=i + 1)
        root.keyframe_insert('rotation_euler', frame=i + 1)
    if eyes:
        for f, z in ((1, 1), (46, 1), (48, 0.12), (50, 1), (IDLE + 1, 1)):
            eyes.scale = (1, 1, z)
            eyes.keyframe_insert('scale', frame=f)
    s.frame_set(1)


def export(id, out):
    glb = os.path.join(out, 'glb', f'{id}.glb')
    usdz = os.path.join(out, 'usdz', f'{id}.usdz')
    for p in (glb, usdz):
        os.makedirs(os.path.dirname(p), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=glb, export_format='GLB', export_animation_mode='SCENE', export_yup=True,
                              export_image_format='AUTO')
    bpy.ops.wm.usd_export(filepath=usdz, export_animation=True, export_uvmaps=True, export_normals=True,
                          export_materials=True, generate_preview_surface=True, convert_orientation=True,
                          export_global_forward_selection='NEGATIVE_Z', export_global_up_selection='Y')
    return os.path.getsize(glb), os.path.getsize(usdz)


def setup_render(s, px, samples):
    s.render.engine = 'CYCLES'
    s.cycles.samples, s.cycles.use_denoising = samples, True
    s.render.resolution_x = s.render.resolution_y = px
    s.render.film_transparent = True
    s.view_settings.view_transform = 'Standard'
    if not s.world:
        w = s.world = bpy.data.worlds.new('w')
        next(n for n in w.node_tree.nodes if n.type == 'BACKGROUND').inputs[0].default_value = (1, 0.965, 0.93, 1)
        next(n for n in w.node_tree.nodes if n.type == 'BACKGROUND').inputs[1].default_value = 0.66
        for loc, e, size, c in (((-0.45, -0.7, 0.75), 5.2, 0.9, (1, 0.95, 0.86)), ((0.7, -0.6, 0.3), 1.5, 0.9, (1, 0.96, 0.94)),
                                ((0.3, 0.7, 0.6), 4, 0.6, (1, 0.98, 0.95))):
            l = bpy.data.lights.new('l', 'AREA')
            l.energy, l.size, l.color = e, size, c
            o = bpy.data.objects.new('l', l)
            o.location = loc
            o.rotation_euler = (-(np_vec(loc) - np_vec((0, 0, 0.1)))).to_track_quat('-Z', 'Y').to_euler()
            s.collection.objects.link(o)
        cam = bpy.data.cameras.new('c')
        cam.type, cam.ortho_scale = 'ORTHO', 0.228
        s.camera = bpy.data.objects.new('c', cam)
        s.collection.objects.link(s.camera)


def render(id, path, px, angle=0, samples=40):
    s = bpy.context.scene
    setup_render(s, px, samples)
    pts = [o.matrix_world @ np_vec(c) for o in s.objects if o.type == 'MESH' for c in o.bound_box]
    box = [(min(p[i] for p in pts), max(p[i] for p in pts)) for i in range(3)]
    mid = np_vec([(lo + hi) / 2 for lo, hi in box])
    a, el = math.radians(angle), math.radians(4 if not angle else 14)
    d = np_vec((math.sin(a) * math.cos(el), -math.cos(a) * math.cos(el), math.sin(el)))
    right = np_vec((math.cos(a), math.sin(a), 0))
    up = right.cross(-d)
    s.camera.data.ortho_scale = 2.04 * max(abs((p - mid).dot(k)) for p in pts for k in (right, up)) * (0.88 if angle else 1)
    s.camera.location = mid + d
    s.camera.rotation_euler = (-d).to_track_quat('-Z', 'Y').to_euler()
    s.render.filepath = path
    bpy.ops.render.render(write_still=True)


def np_vec(v):
    from mathutils import Vector
    return Vector(v)


def main():
    a = argparse.ArgumentParser()
    a.add_argument('--out', required=True)
    a.add_argument('--ids', default='')
    a.add_argument('--part', default='', help='i/n: 여러 프로세스로 나눠 돌릴 때')
    a.add_argument('--texture', type=int, default=1536)
    a.add_argument('--render', type=int, default=0, help='미리보기 PNG 크기(px)')
    a.add_argument('--angles', default='0', help='미리보기 각도(도), 쉼표로')
    a.add_argument('--samples', type=int, default=40)
    a.add_argument('--no-export', action='store_true')
    a = a.parse_args()
    ids = a.ids.split(',') if a.ids else list(RECIPES)
    if a.part:
        i, n = map(int, a.part.split('/'))
        ids = ids[i::n]
    out = os.path.abspath(a.out)
    for id in ids:
        t = time.time()
        _, tris = build(id, out, a.texture)
        size = (0, 0)
        if not a.no_export:
            size = export(id, out)
            os.makedirs(os.path.join(out, 'blend'), exist_ok=True)
            bpy.ops.wm.save_as_mainfile(filepath=os.path.join(out, 'blend', f'{id}.blend'), compress=True)
        t1 = time.time()
        if a.render:
            for g in map(int, a.angles.split(',')):
                render(id, os.path.join(out, 'preview', f'{id}_{g}.png'), a.render, g, a.samples)
        print(f'MORI {id} tris={tris} glb={size[0] // 1024}KB usdz={size[1] // 1024}KB build={t1 - t:.1f}s render={time.time() - t1:.1f}s', flush=True)


if __name__ == '__main__':
    main()
