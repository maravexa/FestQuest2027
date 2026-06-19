#!/usr/bin/env python3
"""build_body_v1_base.py — fully automated build of tools/blender/body_v1_base.blend.

This is the headless, scripted version of "docs/BODY_V1_EXPORT.md §4.2 — prepare the
base .blend once". It produces the reviewable INPUT that export_body_v1.py then bakes
morphs onto. It satisfies body_v1 contract (2)-(4) with no interactive Blender work:

  (2) skin material   — assigns a material whose name contains a skin hint ("MH_Skin"),
                        so PlayerAvatar._tint_cosmetics binds the skin tint.
  (3) UE-mannequin rig — the body is bound to the EXACT 65-bone UE skeleton the playable
                        Superhero_*_FullBody bodies use (so it shares bone NAMES *and*
                        the T-pose rest the name-based HumanoidAnimator retarget assumes),
                        with skin weights transferred from the donor body.
  (4) paint-grade UV  — the MakeHuman UV is never touched (no re-unwrap).

Strategy (why it is shaped this way — see the long comment in main()):
  1. MPFB create_human() -> the MakeHuman base mesh (frozen paint-grade UV), A-pose.
  2. add_builtin_rig("default") -> MakeHuman's own high-quality weights, so we can
     repose the mesh cleanly.
  3. Repose the arms/legs to the UE T-pose and BAKE that shape (apply armature as shape).
     Now the MH mesh sits in the same T-pose as the donor.
  4. Import the donor Superhero_*_FullBody.gltf -> the real UE armature (65 bones, T-rest)
     + its body mesh (weight donor, also T-pose -> matched pose for a clean transfer).
  5. Data-transfer skin weights donor -> MH (nearest surface, matched T-pose).
  6. Bind the MH mesh to the UE armature at its T-rest -> consistent rest, correct for
     the name-based animation retarget.
  7. Assign the MH_Skin material (optionally with a skin albedo texture).
  8. Save tools/blender/body_v1_base.blend (single mesh "Human" + the UE "Armature").

REQUIRES: Blender 4.2+/5.x with the MPFB2 extension enabled (its bundled MakeHuman
target/rig data library is sufficient; no extra asset downloads needed for the rig).

USAGE
  blender --background --python tools/blender/build_body_v1_base.py -- \
      --donor "ff27/assets/characters/Universal Base Characters[Standard]/Base Characters/Godot - UE/Superhero_Male_FullBody.gltf" \
      --out   tools/blender/body_v1_base.blend \
      [--skin-texture path/to/skin_albedo.png] \
      [--render-check /tmp/body_v1_base_check.png]

The optional --render-check writes a front+side QA render so you can eyeball the rest
pose and skin weights without opening Blender (the one place auto weight transfer may
need a touch-up; see docs/BODY_V1_EXPORT.md §4.2).
"""

import argparse
import importlib
import math
import os
import sys

try:
    import bpy
    import mathutils
except ImportError:
    bpy = None
    mathutils = None


# ── MPFB import shim ─────────────────────────────────────────────────────────────
# MPFB ships as a plain "mpfb" addon on Blender 4.2 but as the "bl_ext.<repo>.mpfb"
# extension on 4.3/5.x. Resolve whichever is present so this script is version-portable.
def _mpfb_root() -> str:
    for name in list(sys.modules):
        if name.endswith(".mpfb") and name.startswith("bl_ext") and name.count(".") <= 2:
            return name
    try:
        importlib.import_module("mpfb")
        return "mpfb"
    except Exception:
        pass
    # Not auto-loaded yet — enable then re-scan (covers a fresh --factory-startup).
    import addon_utils
    for mod in addon_utils.modules():
        nm = getattr(mod, "__name__", "")
        if "mpfb" in nm.lower():
            addon_utils.enable(nm, default_set=True, persistent=True)
            return nm
    raise SystemExit("build_body_v1_base: MPFB is not installed/enabled in this Blender.")


def _svc(root: str, module: str, cls: str):
    return getattr(importlib.import_module("%s.services.%s" % (root, module)), cls)


def _log(msg: str) -> None:
    print("[build_body_v1_base] %s" % msg)


# MakeHuman face helper geometry to keep (group name -> source helper vgroups) and the material + base
# colour each gets. "eye" also gets a centred UV (project_eye_uv) + the procedural eye shader at runtime.
EXTRA_PARTS = {
    "eye":    ["helper-l-eye", "helper-r-eye"],
    "lash":   ["helper-l-eyelashes-1", "helper-l-eyelashes-2",
               "helper-r-eyelashes-1", "helper-r-eyelashes-2"],
    "teeth":  ["helper-lower-teeth", "helper-upper-teeth"],
    "tongue": ["helper-tongue"],
}
# group -> (material name, base colour RGBA, roughness). MH_Eye is the eye-hinted skin/eye name the runtime
# binds the procedural eye shader to; the others are simple toon-ish materials.
EXTRA_MATERIALS = {
    "eye":    ("MH_Eye",    (0.92, 0.92, 0.93, 1.0), 0.25),
    "lash":   ("MH_Lash",   (0.05, 0.04, 0.03, 1.0), 0.6),
    "teeth":  ("MH_Teeth",  (0.93, 0.92, 0.88, 1.0), 0.35),
    "tongue": ("MH_Tongue", (0.72, 0.36, 0.36, 1.0), 0.5),
}


# ── Small bpy helpers ────────────────────────────────────────────────────────────
def _deselect() -> None:
    bpy.ops.object.select_all(action="DESELECT")


def _activate(obj) -> None:
    _deselect()
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj


def _apply_transforms(obj, location=True, rotation=True, scale=True) -> None:
    _activate(obj)
    bpy.ops.object.transform_apply(location=location, rotation=rotation, scale=scale)


def _world_bbox(obj):
    cs = [obj.matrix_world @ mathutils.Vector(c) for c in obj.bound_box]
    mn = mathutils.Vector((min(c.x for c in cs), min(c.y for c in cs), min(c.z for c in cs)))
    mx = mathutils.Vector((max(c.x for c in cs), max(c.y for c in cs), max(c.z for c in cs)))
    return mn, mx


def _align_bone_to_dir(arm, bone_name: str, target_dir) -> None:
    """Rotate a pose bone (and its children) about its head so it points along
    target_dir (armature space). Used to flatten the A-pose arms/legs to the UE T-pose."""
    pb = arm.pose.bones.get(bone_name)
    if pb is None:
        return
    head = pb.head.copy()
    cur = (pb.tail - pb.head).normalized()
    tgt = mathutils.Vector(target_dir).normalized()
    rot = cur.rotation_difference(tgt).to_matrix().to_4x4()
    T = mathutils.Matrix.Translation(head)
    pb.matrix = T @ rot @ T.inverted() @ pb.matrix
    bpy.context.view_layer.update()


# ── Pipeline steps ───────────────────────────────────────────────────────────────
def create_makehuman_mesh(root: str):
    HumanService = _svc(root, "humanservice", "HumanService")
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mesh = HumanService.create_human()          # neutral macro (gender/age/… = 0.5)
    mesh.name = "Human"
    # create_human ships the neutral macro as a shape-key mix; bake it into the base
    # geometry and drop the keys so the mesh is reposable (the real BUILD morphs are
    # baked later by export_body_v1.py, after the repose — sidestepping the
    # "can't apply a modifier to a mesh with shape keys" conflict).
    _activate(mesh)
    if mesh.data.shape_keys and len(mesh.data.shape_keys.key_blocks) > 0:
        bpy.ops.object.shape_key_remove(all=True, apply_mix=True)
    _log("created MakeHuman mesh: %d verts, %d MakeHuman vgroups, dims=%s"
         % (len(mesh.data.vertices), len(mesh.vertex_groups),
            tuple(round(d, 3) for d in mesh.dimensions)))
    return mesh


def repose_to_tpose(root: str, mesh):
    """Add MakeHuman's Default rig (good weights), straighten arms to horizontal and
    legs to vertical (the UE T-pose), then bake the deformation into the mesh shape and
    drop the MakeHuman rig. Leaves `mesh` as a clean, parentless T-pose mesh."""
    HumanService = _svc(root, "humanservice", "HumanService")
    rig = HumanService.add_builtin_rig(mesh, "default", import_weights=True)
    _apply_transforms(rig)
    # Only the ARMS differ materially between the MakeHuman A-pose and the UE T-pose
    # (MakeHuman ~35° down vs UE horizontal); the legs are near-vertical in both, so
    # reposing them only introduces splay. Flatten the arm chain to horizontal.
    arms = [("upperarm01.L", (1, 0, 0)), ("lowerarm01.L", (1, 0, 0)), ("wrist.L", (1, 0, 0)),
            ("upperarm01.R", (-1, 0, 0)), ("lowerarm01.R", (-1, 0, 0)), ("wrist.R", (-1, 0, 0))]
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="POSE")
    for name, d in arms:
        _align_bone_to_dir(rig, name, d)
    bpy.ops.object.mode_set(mode="OBJECT")
    bpy.context.view_layer.update()
    # Bake the posed shape into the mesh (apply the armature modifier).
    _activate(mesh)
    for m in list(mesh.modifiers):
        if m.type == "ARMATURE":
            bpy.ops.object.modifier_apply(modifier=m.name)
    mesh.parent = None
    mesh.matrix_world = mathutils.Matrix.Identity(4)
    bpy.data.objects.remove(rig, do_unlink=True)
    # Drop the MakeHuman bone/joint/helper vertex groups (the UE ones come from the
    # transfer) BUT keep "body" — the "Hide helpers" MASK modifier masks to it, and the
    # export step uses it to delete the helper geometry. Removing them also stops them
    # diluting the transferred weights. ("body" is not a UE bone, so it never enters the
    # exported skin.)
    # Preserve the MakeHuman face geometry (eyeballs / eyelashes / teeth / tongue) as named groups so the
    # export keeps them (they fit the MakeHuman head exactly) and each gets its own material. Eye-region
    # morphs then reshape real eyeballs, and the mouth/eyes read correctly with lashes + teeth + tongue.
    for part, srcs in EXTRA_PARTS.items():
        idx = []
        for gname in srcs:
            vg = mesh.vertex_groups.get(gname)
            if vg is None:
                continue
            gi = vg.index
            for v in mesh.data.vertices:
                if any(g.group == gi and g.weight > 0.5 for g in v.groups):
                    idx.append(v.index)
        if idx:
            mesh.vertex_groups.new(name=part).add(idx, 1.0, "REPLACE")
    keep = {"body"} | set(EXTRA_PARTS.keys())
    for vg in list(mesh.vertex_groups):
        if vg.name not in keep:
            mesh.vertex_groups.remove(vg)
    _log("preserved face parts: %s" % ", ".join(p for p in EXTRA_PARTS if p in mesh.vertex_groups))
    # NOTE: do NOT spin the mesh to face the donor. The MakeHuman mesh faces -Y, which is the creator/game
    # forward (DEFAULT_YAW_DEG = 0); a 180° flip turned the whole character backward in-game (facing, arms,
    # hair) and inverted the morph deltas (sliders backward). The cross-facing weight transfer still gives
    # correct deform under animation (verified upright under Idle_Loop) because torso weights are spine-
    # central; the apparent "hunch" was the removed rest-pose straightening, not the mesh facing.
    _log("reposed to T-pose, dims=%s" % (tuple(round(d, 3) for d in mesh.dimensions),))
    return mesh


def import_ue_donor(donor_path: str):
    """Import the donor glTF, keep its UE armature + body mesh, drop the rest."""
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.abspath(donor_path))
    new_names = [o.name for o in bpy.data.objects if o not in before]
    arm = None
    body = None
    # The body mesh is the largest skinned mesh; the armature is the lone ARMATURE.
    for nm in new_names:
        o = bpy.data.objects.get(nm)
        if o is None:
            continue
        if o.type == "ARMATURE":
            arm = o
        elif o.type == "MESH" and (body is None or len(o.data.vertices) > len(body.data.vertices)):
            body = o
    if arm is None or body is None:
        raise SystemExit("build_body_v1_base: donor glTF lacks an armature + body mesh.")
    # Drop the donor's other meshes (eyes/brows/stray helpers).
    for nm in new_names:
        o = bpy.data.objects.get(nm)
        if o is not None and o.type == "MESH" and o is not body:
            bpy.data.objects.remove(o, do_unlink=True)
    _apply_transforms(arm)
    _apply_transforms(body)
    bone_names = [b.name for b in arm.data.bones]
    _log("imported UE donor: armature '%s' (%d bones, Head=%s), body '%s' (%d verts)"
         % (arm.name, len(bone_names), "Head" in bone_names, body.name, len(body.data.vertices)))
    return arm, body


def fit_mesh_to_donor(donor, mesh) -> float:
    """Uniformly scale + translate the MAKEHUMAN MESH so it overlaps the donor at the
    donor's NATIVE scale — i.e. the body ends up filling the native 65-bone UE skeleton.
    This matters because every hairstyle / worn outfit is skinned to that skeleton with a
    NATIVE bind pose (see HumanoidCosmetics._rebind_skin_by_name); if body_v1's bones were
    scaled down, those attachments would float/offset (hair as an ill-fitting wig, feet
    clothing offset). Returns the scale factor applied (so the export can scale the morph
    deltas, which are baked at MakeHuman scale, to match)."""
    mhmin, mhmax = _world_bbox(mesh)
    dmin, dmax = _world_bbox(donor)
    s = (dmax.z - dmin.z) / max(mhmax.z - mhmin.z, 1e-6)
    mesh.scale = (s, s, s)
    bpy.context.view_layer.update()
    _apply_transforms(mesh, location=False, rotation=False, scale=True)
    mhmin, mhmax = _world_bbox(mesh)
    off = mathutils.Vector((
        (dmin.x + dmax.x) / 2 - (mhmin.x + mhmax.x) / 2,
        (dmin.y + dmax.y) / 2 - (mhmin.y + mhmax.y) / 2,
        dmin.z - mhmin.z,
    ))
    mesh.location = off
    bpy.context.view_layer.update()
    _apply_transforms(mesh, location=True, rotation=False, scale=True)
    _log("fitted mesh to native donor scale (×%.4f); body height now %.3f"
         % (s, (_world_bbox(mesh)[1].z - _world_bbox(mesh)[0].z)))
    return s


def transfer_weights(mesh, donor) -> int:
    """Transfer all vertex-group (bone) weights donor -> mesh by nearest surface point,
    creating the UE-named vertex groups on the mesh. Returns the group count.

    Uses the one-shot bpy.ops.object.data_transfer operator (active = source donor,
    selected = destination mesh): the DATA_TRANSFER *modifier* + modifier_apply path is
    unreliable headless (it errors "meshes have no vertices" and leaves empty groups)."""
    _deselect()
    mesh.select_set(True)               # destination
    donor.select_set(True)              # source must be ACTIVE
    bpy.context.view_layer.objects.active = donor
    bpy.ops.object.data_transfer(
        use_reverse_transfer=False,     # active(donor) -> selected(mesh)
        vert_mapping="POLYINTERP_NEAREST",
        data_type="VGROUP_WEIGHTS",
        layers_select_src="ALL",
        layers_select_dst="NAME",
        mix_mode="REPLACE",
        use_create=True,
    )
    _activate(mesh)
    # No normalize_all here: the donor weights are already normalised and copied by REPLACE, and
    # normalising across the "body"/"eye" mask groups would corrupt them.
    # Mask groups (0/1 markers, not bone weights) to exclude from the verify + restore after smoothing.
    mask_idx = {mesh.vertex_groups[n].index for n in ("body", "eye") if n in mesh.vertex_groups}
    weighted = 0
    for v in mesh.data.vertices:
        if any(g.weight > 1e-4 and g.group not in mask_idx for g in v.groups):
            weighted += 1
    frac = weighted / max(len(mesh.data.vertices), 1)
    if frac < 0.95:
        raise SystemExit("build_body_v1_base: weight transfer left %.1f%% of verts "
                         "unweighted — transfer failed." % (100.0 * (1 - frac)))
    # Smooth the transferred bone weights so posing deforms cleanly (nearest-surface transfer leaves
    # noisy weights at joints, esp. the fingers). vertex_group_smooth(ALL) also touches the mask groups,
    # so snapshot + restore them (they are 0/1 masks, not weights).
    saved_masks = {}
    for gi in mask_idx:
        col = [0.0] * len(mesh.data.vertices)
        for v in mesh.data.vertices:
            for gg in v.groups:
                if gg.group == gi:
                    col[v.index] = gg.weight
        saved_masks[gi] = col
    _activate(mesh)
    mesh.vertex_groups.active_index = 0
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.object.vertex_group_smooth(group_select_mode="ALL", factor=0.5, repeat=4)
    bpy.ops.object.mode_set(mode="OBJECT")
    for gi, col in saved_masks.items():
        g = mesh.vertex_groups[gi]
        for vi, w in enumerate(col):
            g.add([vi], w, "REPLACE")
    _log("transferred + smoothed weights: %d vertex groups, %.1f%% of verts weighted"
         % (len(mesh.vertex_groups), 100.0 * frac))
    return len(mesh.vertex_groups)


def bind_to_ue(mesh, arm) -> None:
    """Parent the T-pose mesh to the UE armature at its NATIVE T-rest (the mesh was already
    fitted to the armature's native scale/position, so we must NOT move the armature)."""
    bpy.context.view_layer.update()
    mod = mesh.modifiers.new("Armature", "ARMATURE")
    mod.object = arm
    mesh.parent = arm
    bpy.context.view_layer.update()




def _simple_material(name, base_color, roughness, tex_path=None):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf is not None:
        bsdf.inputs["Base Color"].default_value = base_color
        if "Roughness" in bsdf.inputs:
            bsdf.inputs["Roughness"].default_value = roughness
        if tex_path and os.path.isfile(tex_path):
            img = bpy.data.images.load(os.path.abspath(tex_path))
            tex = mat.node_tree.nodes.new("ShaderNodeTexImage")
            tex.image = img
            mat.node_tree.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    return mat


def assign_skin_material(mesh, skin_texture: str | None) -> None:
    """Assign the skin-hinted 'MH_Skin' material (slot 0; the runtime skin tint binds — plug an albedo if
    supplied) AND, when the body has eyeball geometry, an 'MH_Eye' material (slot 1, eye-hinted so the eye
    colour tints it) on the eye faces. The MH_Eye base colour is a sclera-ish off-white; a proper iris needs
    a real eye texture (see the FLAG in docs — the MakeHuman eye-texture library isn't present here)."""
    skin = _simple_material("MH_Skin", (0.82, 0.64, 0.52, 1.0), 0.7, skin_texture)
    mesh.data.materials.clear()
    mesh.data.materials.append(skin)
    parts = []
    for part, (mat_name, col, rough) in EXTRA_MATERIALS.items():
        if part not in mesh.vertex_groups:
            continue
        mesh.data.materials.append(_simple_material(mat_name, col, rough))
        slot = len(mesh.data.materials) - 1
        gi = mesh.vertex_groups[part].index
        vset = {v.index for v in mesh.data.vertices
                if any(g.group == gi and g.weight > 0.5 for g in v.groups)}
        n = 0
        for poly in mesh.data.polygons:
            if all(vi in vset for vi in poly.vertices):
                poly.material_index = slot
                n += 1
        parts.append("%s(%d)" % (mat_name, n))
    _log("assigned MH_Skin + face materials: %s" % ", ".join(parts))


def project_eye_uv(mesh) -> None:
    """Rewrite ONLY the eyeball verts' UV to a per-eye centred front projection: the eye's gaze pole maps
    to UV (0.5,0.5) and the equator to UV radius 0.5. This lets procedural_eye.gdshader's HUMAN mode draw
    the iris/pupil from UV with no texture. Skin verts' (paint-grade) UV is untouched — the eyeballs are a
    separate material/island, so the tattoo UV contract is preserved."""
    eg = mesh.vertex_groups.get("eye")
    if eg is None or mesh.data.uv_layers.active is None:
        return
    gi = eg.index
    eye_vi = [v.index for v in mesh.data.vertices
              if any(g.group == gi and g.weight > 0.5 for g in v.groups)]
    if not eye_vi:
        return
    co = {i: mesh.data.vertices[i].co for i in eye_vi}
    # Split into the two eyeballs by X sign (head centre at x=0); project each about its own centre, with
    # the gaze axis (Y) dropped so the front pole lands at the UV centre.
    uv = mesh.data.uv_layers.active.data
    for side in (lambda x: x >= 0.0, lambda x: x < 0.0):
        grp = [i for i in eye_vi if side(co[i].x)]
        if not grp:
            continue
        cx = sum(co[i].x for i in grp) / len(grp)
        cz = sum(co[i].z for i in grp) / len(grp)
        rad = max(((co[i].x - cx) ** 2 + (co[i].z - cz) ** 2) ** 0.5 for i in grp) or 1e-4
        gset = set(grp)
        for poly in mesh.data.polygons:
            for li in poly.loop_indices:
                vi = mesh.data.loops[li].vertex_index
                if vi in gset:
                    c = co[vi]
                    uv[li].uv = (0.5 + 0.5 * (c.x - cx) / rad, 0.5 + 0.5 * (c.z - cz) / rad)
    _log("projected centred UV onto %d eye verts" % len(eye_vi))


def render_check(mesh, out_png: str) -> None:
    """Front + side orthographic QA render (workbench, flat) so weights/pose are eyeballable."""
    for cam in [o for o in bpy.data.objects if o.type == "CAMERA"]:
        bpy.data.objects.remove(cam, do_unlink=True)
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_WORKBENCH"
    sc.render.resolution_x, sc.render.resolution_y = 900, 700
    ld = bpy.data.lights.new("Sun", "SUN")
    light = bpy.data.objects.new("Sun", ld)
    bpy.context.collection.objects.link(light)
    light.rotation_euler = (math.radians(55), 0, math.radians(25))
    mn, mx = _world_bbox(mesh)
    cz = (mn.z + mx.z) / 2
    span = max(mx.x - mn.x, mx.z - mn.z) * 1.15
    for tag, loc, rot in (("front", (0, -6, cz), (math.radians(90), 0, 0)),
                          ("side", (6, 0, cz), (math.radians(90), 0, math.radians(90)))):
        cd = bpy.data.cameras.new(tag)
        cd.type = "ORTHO"
        cd.ortho_scale = span
        cam = bpy.data.objects.new(tag, cd)
        bpy.context.collection.objects.link(cam)
        cam.location = loc
        cam.rotation_euler = rot
        sc.camera = cam
        sc.render.filepath = out_png.replace(".png", "_%s.png" % tag)
        bpy.ops.render.render(write_still=True)
        _log("render: %s" % sc.render.filepath)


def purge_orphans() -> None:
    """Remove 0-user datablocks left by the import (deleted donor mesh/armature, its
    materials, the missing-texture images) so the saved .blend stays small."""
    collections = (bpy.data.meshes, bpy.data.armatures, bpy.data.materials,
                   bpy.data.images, bpy.data.cameras, bpy.data.lights)
    for _ in range(4):  # a few passes to catch newly-orphaned dependents
        removed = 0
        for coll in collections:
            for blk in list(coll):
                if blk.users == 0:
                    coll.remove(blk)
                    removed += 1
        if removed == 0:
            break
    _log("purged orphan datablocks")


def parse_args(argv):
    if "--" in argv:
        argv = argv[argv.index("--") + 1:]
    else:
        argv = []
    p = argparse.ArgumentParser(description="Build body_v1_base.blend (automated).")
    p.add_argument("--donor", required=True, help="Superhero_*_FullBody.gltf (the UE rig source).")
    p.add_argument("--out", default="tools/blender/body_v1_base.blend")
    p.add_argument("--skin-texture", default=None, help="Optional skin albedo PNG for MH_Skin.")
    p.add_argument("--render-check", default=None, help="Write a QA render to this PNG path.")
    return p.parse_args(argv)


def main():
    if bpy is None:
        raise SystemExit("build_body_v1_base: run inside Blender (bpy not importable).")
    args = parse_args(sys.argv)
    root = _mpfb_root()
    _log("MPFB root module: %s" % root)

    # The build is shaped by two hard constraints discovered from the codebase:
    #  * HumanoidAnimator retargets clips by BONE NAME with no rest-pose normalisation,
    #    so body_v1 must carry the UE bone names AND sit in the UE T-pose rest.
    #  * The MakeHuman mesh (paint-grade UV + MPFB morphs) is the only valid body, and it
    #    ships in an A-pose. So we repose IT to T (via its own good rig) before binding to
    #    the real UE skeleton — rather than fight a cross-pose weight transfer.
    mesh = create_makehuman_mesh(root)
    repose_to_tpose(root, mesh)
    arm, donor = import_ue_donor(args.donor)
    morph_scale = fit_mesh_to_donor(donor, mesh)
    # Stash the scale on the mesh data so export_body_v1.py scales its MakeHuman-scale morph
    # deltas to match this native-UE-scale body.
    mesh.data["body_v1_morph_scale"] = morph_scale
    transfer_weights(mesh, donor)
    bpy.data.objects.remove(donor, do_unlink=True)
    bind_to_ue(mesh, arm)
    # NOTE: no rest-pose "straightening" — body_v1 keeps the pristine UE skeleton rest so animations
    # authored for that rest (the idle, etc.) drive it exactly like the playable Superhero bodies. The
    # apparent hunch was the facing/weight inversion fixed in repose_to_tpose, NOT a real posture offset.
    assign_skin_material(mesh, args.skin_texture)
    project_eye_uv(mesh)

    if args.render_check:
        render_check(mesh, args.render_check)

    purge_orphans()
    out_abs = os.path.abspath(args.out)
    os.makedirs(os.path.dirname(out_abs), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=out_abs, compress=True)
    _log("wrote %s" % out_abs)


if __name__ == "__main__":
    main()
