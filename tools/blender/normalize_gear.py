"""normalize_gear.py — normalise the held-gear GLBs to ONE grip convention.

Run headless from the repo root:
    /snap/bin/blender --background --python tools/blender/normalize_gear.py

The overworld bone-mounts held gear at the hand with the model's own ORIGIN at the hand, then applies the
EquipmentData grip offsets (model_pos / model_rot). Authored Quaternius weapons were inconsistent — long
axis along Z (forward), origins anywhere along the shaft — so each needed a hand-tuned offset. This bakes a
single convention into the meshes instead, so EquipmentData's offsets collapse to zero and only MODDED gear
(which can't be re-baked) needs the Character Creator's "Adjust Fit" nudge (GearFit):

  * WEAPONS / FLAT  → principal (long) axis to +Z [Godot +Y, up out of the hand], wider/business end UP,
                      grip placed GRIP_FRAC up the shaft at the ORIGIN (X/Y centred).
  * SHIELDS         → smallest-variance axis (the face normal) to Blender -Y [Godot +Z, forward], centred.

glTF export is Y-up, so Blender +Z → Godot +Y and Blender -Y → Godot +Z (forward). Overwrites the GLBs in
place. After running, reopen the project in Godot once so the .glb reimport regenerates. Idempotent-ish: a
second run on already-normalised meshes is a near-identity (PCA axes are stable), so re-running is safe.
"""
import bpy, numpy as np, os
from mathutils import Vector
GEAR = os.path.join(os.path.dirname(__file__), "..", "..", "ff27", "assets", "gear") + "/"
# weapons: long axis -> +Z (up), business/wide end up, grip ~12% from bottom at origin
WEAPONS = ["Sword", "Dagger", "Knife", "Axe Small", "Axe Double", "WeaponAxeObsidian", "WeaponAxeRusty",
           "Claymore", "Scythe", "Doublesided Hammer", "Mage Staff", "Spear", "Wooden Bow"]
SHIELDS = ["Shield Round", "Shield Heater", "Shield Celtic Golden"]
FLAT = ["Book", "Scroll"]
GRIP_FRAC = 0.12  # grip this far up the shaft from the bottom -> origin

ms = []  # the most-recently-loaded mesh objects (export() reads this as the active set)


def load(name):
    pre = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=GEAR + name + ".glb")
    objs = [o for o in bpy.data.objects if o not in pre]
    meshes = [o for o in objs if o.type == 'MESH']
    return objs, meshes


def export(name, objs):
    bpy.ops.object.select_all(action='DESELECT')
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = ms[0]
    bpy.ops.export_scene.gltf(filepath=GEAR + name + ".glb", use_selection=True, export_format='GLB', export_yup=True)


def allverts(meshes):
    return np.array([[(o.matrix_world @ v.co).x, (o.matrix_world @ v.co).y, (o.matrix_world @ v.co).z]
                     for o in meshes for v in o.data.vertices])


def apply_R_t(meshes, R, t):
    # bake world into each mesh, then rotate verts by R (3x3) about origin and add t
    for o in meshes:
        o.data.transform(o.matrix_world)
        o.matrix_world.identity()
    for o in meshes:
        for v in o.data.vertices:
            p = np.array([v.co.x, v.co.y, v.co.z])
            q = R @ p + t
            v.co = Vector((q[0], q[1], q[2]))
        o.data.update()


def R_align(a, b):  # rotation mapping unit a -> unit b
    a = a / np.linalg.norm(a); b = b / np.linalg.norm(b)
    v = np.cross(a, b); s = np.linalg.norm(v); c = np.dot(a, b)
    if s < 1e-8:
        return np.eye(3) if c > 0 else np.diag([1.0, -1.0, -1.0])
    vx = np.array([[0, -v[2], v[1]], [v[2], 0, -v[0]], [-v[1], v[0], 0]])
    return np.eye(3) + vx + vx @ vx * ((1 - c) / (s * s))


for name in WEAPONS + SHIELDS + FLAT:
    if not os.path.exists(GEAR + name + ".glb"):
        print("SKIP missing", name); continue
    bpy.ops.wm.read_factory_settings(use_empty=True)
    objs, ms = load(name)
    if not ms:
        print("SKIP no mesh", name); continue
    P = allverts(ms); c = P.mean(axis=0); Q = P - c
    _, S, Vt = np.linalg.svd(Q, full_matrices=False)
    if name in SHIELDS:
        # flat: smallest-variance axis = face normal -> Blender -Y (Godot +Z forward); centre at origin
        normal = Vt[2]; R = R_align(normal, np.array([0, -1.0, 0]))
        apply_R_t(ms, R, -R @ c)
        kind = "shield"
    else:
        # elongated: principal axis -> +Z (up). wider end up.
        R = R_align(Vt[0], np.array([0, 0, 1.0]))
        Qr = (Q @ R.T)
        zc = Qr[:, 2]; rad = np.sqrt(Qr[:, 0] ** 2 + Qr[:, 1] ** 2)
        if rad[zc > zc.mean()].mean() < rad[zc <= zc.mean()].mean():
            R = R_align(Vt[0], np.array([0, 0, -1.0])); Qr = (Q @ R.T)  # flip so wide end up
        zmin, zmax = Qr[:, 2].min(), Qr[:, 2].max()
        grip = zmin + (zmax - zmin) * GRIP_FRAC
        apply_R_t(ms, R, -R @ c - np.array([0, 0, grip]))  # grip at origin (X/Y centred, Z at grip)
        kind = "weapon" if name in WEAPONS else "flat"
    export(name, objs)
    P2 = allverts(ms); sz = P2.max(axis=0) - P2.min(axis=0)
    print("NORM %-22s %-7s size=(%.2f,%.2f,%.2f)" % (name, kind, sz[0], sz[1], sz[2]))
print("DONE")
