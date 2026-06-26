"""align_axes.py — rotate the rusty / obsidian axe GLBs about their long axis to match Axe Small.

After normalize_gear.py the three one-handed axes share a long axis (+Y up) but PCA left their heads
pointing in inconsistent directions about that axis — Rusty + Obsidian were ~90° off from Axe Small (the
correct one). This measures each axe's head azimuth (mean XY of the top 30% of verts) and rotates the two
strays about the long axis (Blender Z) by the nearest quarter-turn to line their heads up with Axe Small,
then re-exports in place. Run headless:  /snap/bin/blender --background --python tools/blender/align_axes.py
Reopen Godot afterwards so the two GLBs reimport. Idempotent (a second run measures ~0° delta and no-ops).
"""
import bpy, numpy as np, os, math
from mathutils import Vector
GEAR = "/home/mara/git/FestQuest2027/ff27/assets/gear/"
REF = "Axe Small"            # the one already in the correct orientation
FIX = ["WeaponAxeRusty", "WeaponAxeObsidian"]

ms = []

def load(name):
    pre = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=GEAR + name + ".glb")
    objs = [o for o in bpy.data.objects if o not in pre]
    return objs, [o for o in objs if o.type == 'MESH']

def verts(meshes):
    return np.array([[(o.matrix_world @ v.co).x, (o.matrix_world @ v.co).y, (o.matrix_world @ v.co).z]
                     for o in meshes for v in o.data.vertices])

def head_azimuth(P):
    # long axis is Blender +Z (post-normalise). The head is the off-axis mass near the TOP.
    z = P[:, 2]
    top = P[z > (z.min() + 0.7 * (z.max() - z.min()))]   # top 30% by height
    cx, cy = top[:, 0].mean(), top[:, 1].mean()
    return math.degrees(math.atan2(cy, cx)), (cx, cy)

def export(name, objs):
    bpy.ops.object.select_all(action='DESELECT')
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = ms[0]
    bpy.ops.export_scene.gltf(filepath=GEAR + name + ".glb", use_selection=True, export_format='GLB', export_yup=True)

# reference azimuth
bpy.ops.wm.read_factory_settings(use_empty=True)
_, ms = load(REF)
ref_az, ref_c = head_azimuth(verts(ms))
print("REF  %-20s head_az=%7.1f  (cx,cy)=(%.3f,%.3f)" % (REF, ref_az, ref_c[0], ref_c[1]))

for name in FIX:
    if not os.path.exists(GEAR + name + ".glb"):
        print("SKIP missing", name); continue
    bpy.ops.wm.read_factory_settings(use_empty=True)
    objs, ms = load(name)
    az, c = head_azimuth(verts(ms))
    raw = ref_az - az
    delta = round(raw / 90.0) * 90.0          # snap to the nearest quarter turn (user said ~90°)
    print("FIX  %-20s head_az=%7.1f  raw_delta=%7.1f  -> rotate Z %+.0f" % (name, az, raw, delta))
    if delta != 0.0:
        rad = math.radians(delta)
        for o in ms:
            o.data.transform(o.matrix_world)
            o.matrix_world.identity()
        ca, sa = math.cos(rad), math.sin(rad)
        for o in ms:
            for v in o.data.vertices:
                x, y = v.co.x, v.co.y
                v.co = Vector((x * ca - y * sa, x * sa + y * ca, v.co.z))   # rotate about Z
            o.data.update()
        az2, _ = head_azimuth(verts(ms))
        print("     %-20s after head_az=%7.1f (target %.1f)" % (name, az2, ref_az))
    export(name, objs)
print("DONE")
