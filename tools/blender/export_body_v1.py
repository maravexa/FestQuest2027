#!/usr/bin/env python3
"""export_body_v1.py — reproducible headless export of the canonical body_v1.glb.

Takes the prepared base .blend (produced by build_body_v1_base.py — the MakeHuman body
bound to the real UE skeleton in T-pose with the MH_Skin material) and bakes the
Character-Creator BUILD morphs onto it, then writes shared/3d/bodies/body_v1.glb with:

  * the canonical UE-mannequin game rig (matches the playable Superhero bodies + the
    name-based HumanoidAnimator retarget),
  * every BUILD morph baked as a **blendshape named to its MorphRegistry blend_shape**,
    with a REAL, non-zero delta (contract 1),
  * the paint-grade UV preserved (no re-unwrap; body_v1 UV is frozen — contract 4),
  * MakeHuman helper geometry (skirt/tights/eyelash fit volumes) stripped,
  * body-region vertex groups + a baked vertex-colour region map (Phase 2 hide masks),
  * deterministic output (shape keys sorted by name, fixed export flags).

HOW THE MORPHS ARE BAKED (and why this is robust): MakeHuman targets are per-vertex-index
deltas against the MakeHuman base topology. We bake each morph's delta on a PRISTINE
``HumanService.create_human()`` (where MPFB's TargetService is guaranteed to work), keep
the deltas in memory, then open the base .blend and add them as shape keys by vertex index
(the base mesh shares MakeHuman's vertex count + order). This decouples the morph maths
from the reposed/rebound base mesh — TargetService never has to run on the modified body.

────────────────────────────────────────────────────────────────────────────────
REQUIRED VERSIONS
  * Blender    4.2 LTS .. 5.x   (tested on 5.1 with the MPFB2 extension)
  * MPFB2      the bundled MakeHuman target library must be present (it ships with the
               extension; data/targets/** must resolve). No extra asset downloads needed.

USAGE
  # Verify the name contract (no Blender needed) — must match MorphRegistry:
  python3 tools/blender/export_body_v1.py --print-contract

  # Build the base once, then bake + export:
  blender --background --python tools/blender/build_body_v1_base.py -- \
      --donor "<Superhero_*_FullBody.gltf>" --out tools/blender/body_v1_base.blend
  blender --background --python tools/blender/export_body_v1.py -- \
      --base tools/blender/body_v1_base.blend --out shared/3d/bodies/body_v1.glb

Then gate the result with tools/check_body_v1_glb.py before committing (see
docs/BODY_V1_EXPORT.md).
────────────────────────────────────────────────────────────────────────────────
"""

import argparse
import glob
import importlib
import os
import sys

try:
    import bpy
    import bmesh
    import mathutils
except ImportError:  # allow --print-contract outside Blender for review/CI lint
    bpy = None


# ── The morph contract: blendshape NAME → how to realise it from MakeHuman ───────────
#
# Each key is the exact blendshape name MorphRegistry expects (its `blend_shape` field).
#   ("macro",  macro_key)            — a MakeHuman macro detail; we bake the delta from the
#                                      neutral 0.5 pose to the 1.0 extreme. Composition drives
#                                      negative weights for the opposite direction, so one shape
#                                      covers the axis. macro_key ∈ HumanObjectProperties.
#   ("targets", [basename, ...])     — one or more MakeHuman .target files (the "-incr"/extreme
#                                      direction), summed at weight 1.0. Bilateral face features
#                                      list both the l- and r- halves. Basenames are resolved
#                                      against the MPFB target library (data/targets/**).
#
# NOTE on the holistic "gender" shape: MorphComposer rule 4 wants it region-exclusive (it must
# not also drive shoulders/chest/hips, which are their own shapes). The macro gender bake here
# does include some torso movement; that is a known simplification, documented in
# docs/BODY_V1_EXPORT.md — the BUILD sliders work, with a small double-application on the torso.
MORPH_SPECS = {
    # body.* regions + comp (the surface silhouette)
    "gender":         ("macro", "gender"),
    "shoulder_width": ("targets", ["measure-shoulder-dist-incr"]),
    # FRONT chest depth — NOT bust-circ (circumference inflated the whole ribcage incl. the back → hunchback).
    "chest":          ("targets", ["measure-frontchest-dist-incr"]),
    "bust":           ("macro", "cupsize"),
    "hips":           ("targets", ["hip-scale-horiz-incr"]),
    "waist":          ("targets", ["measure-waist-circ-incr"]),
    "weight":         ("macro", "weight"),
    "muscle":         ("macro", "muscle"),
    "belly":          ("targets", ["stomach-tone-incr"]),
    # face.* (registered now; head stays part of the single body mesh this phase)
    "brow_height":    ("targets", ["eyebrows-trans-up"]),
    "brow_width":     ("targets", ["forehead-temple-incr"]),       # nearest proxy (no brow-width target)
    "eye_size":       ("targets", ["l-eye-scale-incr", "r-eye-scale-incr"]),
    "eye_spacing":    ("targets", ["l-eye-trans-out", "r-eye-trans-out"]),
    "cheek_fullness": ("targets", ["l-cheek-volume-incr", "r-cheek-volume-incr"]),
    "nose_length":    ("targets", ["nose-scale-vert-incr"]),
    "nose_width":     ("targets", ["nose-scale-horiz-incr"]),
    "jaw_width":      ("targets", ["chin-width-incr"]),
    "chin_length":    ("targets", ["chin-height-incr"]),
    "mouth_width":    ("targets", ["mouth-scale-horiz-incr"]),
    "lip_fullness":   ("targets", ["mouth-upperlip-volume-incr", "mouth-lowerlip-volume-incr"]),
    "ear_size":       ("targets", ["l-ear-scale-incr", "r-ear-scale-incr"]),
    # elf ears: the stock MakeHuman "pointed" ear-shape target (both ears). Additive (0 = human, +1 = point).
    "ear_pointiness": ("targets", ["l-ear-shape-pointed", "r-ear-shape-pointed"]),
    # macro: age is a signed axis (0.5 adult -> +1 old / -1 young).
    "age":            ("macro", "age"),
    # ethnicity: ADDITIVE race blendshapes (0 = the base blend, +1 = full that heritage). Driven additively,
    # not signed — see MorphComposer ADDITIVE_CHANNELS.
    "eth_african":    ("macro", "african"),
    "eth_asian":      ("macro", "asian"),
    "eth_caucasian":  ("macro", "caucasian"),
}

# ── Region segmentation (Phase 2 hide masks) ────────────────────────────────────
# A vertex's body region is derived from the deform bone it is most weighted to. Bone-name
# SUBSTRING (lower-cased) → BodyRegion. First match wins (most specific first). UE-mannequin
# names (Head, clavicle_l, upperarm_l, hand_l, thigh_l, calf_l, foot_l, ball_l, spine_01,
# neck_01, pelvis) all resolve here.
BONE_REGION_SUBSTRINGS = [
    ("hand", "hands"), ("finger", "hands"), ("thumb", "hands"),
    ("index", "hands"), ("middle", "hands"), ("ring", "hands"), ("pinky", "hands"),
    ("foot", "feet"), ("toe", "feet"), ("ball", "feet"),
    ("clavicle", "arms"), ("shoulder", "arms"), ("upperarm", "arms"),
    ("lowerarm", "arms"), ("forearm", "arms"), ("wrist", "arms"), ("arm", "arms"),
    ("upperleg", "legs"), ("lowerleg", "legs"), ("thigh", "legs"),
    ("calf", "legs"), ("shin", "legs"), ("knee", "legs"), ("leg", "legs"),
    ("head", "head"), ("eye", "head"), ("jaw", "head"), ("face", "head"),
    ("neck", "torso"), ("spine", "torso"), ("chest", "torso"), ("breast", "torso"),
    ("pelvis", "torso"), ("hip", "torso"), ("abdomen", "torso"), ("torso", "torso"),
]

REGION_INDEX = {"head": 0, "torso": 1, "arms": 2, "hands": 3, "legs": 4, "feet": 5}

# Deterministic glTF export flags (sorted-stable, morph-preserving, no apply).
GLTF_EXPORT_FLAGS = dict(
    export_format="GLB",
    export_apply=False,          # keep shape keys (apply=True would bake/destroy them)
    export_morph=True,
    export_morph_normal=True,
    export_morph_tangent=False,
    export_skins=True,
    export_yup=True,
    export_animations=False,
    export_cameras=False,
    export_lights=False,
    export_extras=False,
    export_vertex_color="ACTIVE",  # carry the region colour attribute
    use_selection=True,
)


def _log(msg):
    print("[export_body_v1] %s" % msg)


# ── MPFB import shim (plain "mpfb" on 4.2, "bl_ext.<repo>.mpfb" on 4.3/5.x) ──────────
def _mpfb_root():
    for name in list(sys.modules):
        if name.endswith(".mpfb") and name.startswith("bl_ext") and name.count(".") <= 2:
            return name
    try:
        importlib.import_module("mpfb")
        return "mpfb"
    except Exception:
        pass
    import addon_utils
    for mod in addon_utils.modules():
        nm = getattr(mod, "__name__", "")
        if "mpfb" in nm.lower():
            addon_utils.enable(nm, default_set=True, persistent=True)
            return nm
    raise SystemExit("export_body_v1: MPFB is not installed/enabled in this Blender.")


def _svc(root, module, cls):
    return getattr(importlib.import_module("%s.services.%s" % (root, module)), cls)


def parse_args(argv):
    # Blender passes script args after "--"; a direct `python3 …` call has none.
    argv = argv[argv.index("--") + 1:] if "--" in argv else argv[1:]
    p = argparse.ArgumentParser(description="Bake body_v1.glb (reproducible).")
    p.add_argument("--base", help="Prepared base .blend (build_body_v1_base.py output).")
    p.add_argument("--out", default="shared/3d/bodies/body_v1.glb")
    p.add_argument("--out-blend", default="",
                   help="Also save the morphed/rigged body as a .blend (input for autofit_outfit.py).")
    p.add_argument("--print-contract", action="store_true",
                   help="Print the blendshape name list and exit (no Blender needed).")
    return p.parse_args(argv)


def print_contract():
    """Emit the blendshape names this script bakes — diff against MorphRegistry."""
    for name in sorted(MORPH_SPECS):
        print(name)


# ── Morph delta baking (on a pristine MPFB human) ────────────────────────────────────
def _full_coords(mesh):
    """Vertex coords of `mesh` with all modifiers (esp. the helper MASK) disabled, so the
    full MakeHuman topology is read. Shape-key mix IS reflected (keys aren't modifiers)."""
    saved = [(m, m.show_viewport) for m in mesh.modifiers]
    for m in mesh.modifiers:
        m.show_viewport = False
    deps = bpy.context.evaluated_depsgraph_get()
    ev = mesh.evaluated_get(deps)
    me = ev.to_mesh()
    coords = [v.co.copy() for v in me.vertices]
    ev.to_mesh_clear()
    for m, s in saved:
        m.show_viewport = s
    return coords


def _find_target(targets_dir, basename):
    hits = glob.glob(os.path.join(targets_dir, "**", basename + ".target.gz"), recursive=True)
    return hits[0] if hits else None


def _morph_coords(human, spec, targets_dir, TS, HOP):
    """Coords of the pristine human with `spec` applied at full strength, restored after."""
    kind = spec[0]
    if kind == "targets":
        before = set(kb.name for kb in human.data.shape_keys.key_blocks) \
            if human.data.shape_keys else set()
        for base in spec[1]:
            path = _find_target(targets_dir, base)
            if path is None:
                _log("  ! target file not found: %s (morph left flatter)" % base)
                continue
            TS.load_target(human, path, weight=1.0, name=base)
        coords = _full_coords(human)
        # Remove whatever load_target added, restoring the neutral state for the next morph.
        for kb in list(human.data.shape_keys.key_blocks):
            if kb.name not in before:
                human.shape_key_remove(kb)
        return coords
    # macro — snapshot the FULL macro state (the race components african/asian/caucasian are interdependent
    # and reapply_macro_details renormalises them), set the target to its 1.0 extreme, reapply, read, then
    # restore everything so the next morph bakes from the neutral macro again.
    macro = spec[1]
    macro_keys = ("gender", "age", "muscle", "weight", "proportions", "height",
                  "cupsize", "firmness", "asian", "caucasian", "african")
    saved = {k: HOP.get_value(k, entity_reference=human) for k in macro_keys}
    HOP.set_value(macro, 1.0, entity_reference=human)
    TS.reapply_macro_details(human)
    coords = _full_coords(human)
    for k, v in saved.items():
        HOP.set_value(k, v, entity_reference=human)
    TS.reapply_macro_details(human)
    return coords


def bake_morph_deltas(root):
    """On a fresh MPFB human, bake each MORPH_SPECS entry as a per-vertex delta from the
    neutral pose. Returns (deltas: {name: [Vector]}, vert_count)."""
    HumanService = _svc(root, "humanservice", "HumanService")
    TargetService = _svc(root, "targetservice", "TargetService")
    LocationService = _svc(root, "locationservice", "LocationService")
    HOP = getattr(importlib.import_module("%s.entities.objectproperties" % root),
                  "HumanObjectProperties")
    targets_dir = LocationService.get_mpfb_data("targets")

    bpy.ops.wm.read_factory_settings(use_empty=True)
    human = HumanService.create_human()         # neutral macro (gender/age/… = 0.5)
    neutral = _full_coords(human)
    n = len(neutral)
    _log("pristine human: %d verts; baking %d morphs" % (n, len(MORPH_SPECS)))

    deltas = {}
    for name in sorted(MORPH_SPECS):
        coords = _morph_coords(human, MORPH_SPECS[name], targets_dir, TargetService, HOP)
        d = [coords[i] - neutral[i] for i in range(n)]
        mx = max((v.length for v in d), default=0.0)
        deltas[name] = d
        flag = "" if mx > 1e-4 else "   ! EMPTY"
        _log("  morph '%s': max delta %.4f%s" % (name, mx, flag))
    return deltas, n


# ── Base-mesh assembly ───────────────────────────────────────────────────────────────
def open_base(base_path):
    bpy.ops.wm.open_mainfile(filepath=os.path.abspath(base_path))
    mesh = None
    arm = None
    for obj in bpy.data.objects:
        if obj.type == "MESH" and (mesh is None or len(obj.data.vertices) > len(mesh.data.vertices)):
            mesh = obj
        elif obj.type == "ARMATURE":
            arm = obj
    if mesh is None or arm is None:
        raise SystemExit("export_body_v1: base .blend lacks a mesh + armature.")
    return mesh, arm


def _find_armature_in_scene():
    for o in bpy.data.objects:
        if o.type == "ARMATURE":
            return o
    raise SystemExit("export_body_v1: no armature in the base scene.")


def _arm_ramp(basis, arm):
    """Per-vertex 1.0->0.0 taper along the arms (1.0 over torso/shoulders, 0.0 from the wrist out).
    Morph deltas are baked in the MakeHuman A-pose but applied to the T-pose body, so on the rotated arm
    they point the wrong way (shoulder-width curled the fingers; gender triple-jointed the wrist). Tapering
    the delta CONTINUOUSLY along the arm removes that without the seam a hard hand-hold left at the wrist.
    Arms run along +-X in the T-pose, so |x| separates arm from body cleanly."""
    bones = {b.name: b for b in arm.data.bones}
    start = abs(bones["upperarm_l"].head_local.x) if "upperarm_l" in bones else 0.18
    end = abs(bones["hand_l"].head_local.x) if "hand_l" in bones else 0.55
    span = max(end - start, 1e-4)
    ramp = [1.0] * len(basis)
    for i, co in enumerate(basis):
        rx = abs(co.x)
        ramp[i] = 1.0 if rx <= start else (0.0 if rx >= end else (end - rx) / span)
    return ramp


def _neutralize_height(delta, basis, n):
    """Removes a morph's net VERTICAL stretch so it changes shape without changing overall height — the
    head-top and feet stay put. Height is its own (skeletal) slider in the creator, which moves the bones so
    head-attached hair follows; the gender morph otherwise raised the head ~7.6 cm via a blendshape the Head
    bone can't track, so hair floated/clipped. Subtracts the linear z-stretch (avg dz of the top + bottom
    bands, lerped by height), preserving local vertical detail."""
    zs = [c.z for c in basis]
    zmin, zmax = min(zs), max(zs)
    span = max(zmax - zmin, 1e-4)
    top_sum, top_n, bot_sum, bot_n = 0.0, 0, 0.0, 0
    for i in range(n):
        if basis[i].z > zmax - 0.05:
            top_sum += delta[i].z; top_n += 1
        elif basis[i].z < zmin + 0.05:
            bot_sum += delta[i].z; bot_n += 1
    dz_top = top_sum / top_n if top_n else 0.0
    dz_bot = bot_sum / bot_n if bot_n else 0.0
    for i in range(n):
        t = (basis[i].z - zmin) / span
        delta[i].z -= dz_bot + t * (dz_top - dz_bot)


def apply_morphs(mesh, deltas, n):
    """Add one shape key per morph (sorted) to `mesh`, as basis + delta. Each delta is height-neutralised,
    tapered along the arms, and scaled by the builder's morph-scale factor (base body is native UE scale,
    deltas were baked at MakeHuman scale)."""
    if len(mesh.data.vertices) != n:
        raise SystemExit("export_body_v1: base mesh has %d verts but morphs were baked on "
                         "%d — topology mismatch." % (len(mesh.data.vertices), n))
    scale = float(mesh.data.get("body_v1_morph_scale", 1.0))
    if mesh.data.shape_keys is None:
        mesh.shape_key_add(name="Basis", from_mix=False)
    basis = [v.co.copy() for v in mesh.data.vertices]
    ramp = _arm_ramp(basis, _find_armature_in_scene())
    for name in sorted(deltas):
        key = mesh.shape_key_add(name=name, from_mix=False)
        d = [v.copy() for v in deltas[name]]
        _neutralize_height(d, basis, n)
        for i in range(n):
            key.data[i].co = basis[i] + d[i] * (scale * ramp[i])
        key.value = 0.0          # ship at rest; weights driven at runtime by MorphComposer
    _log("applied %d morph shape keys (delta x%.3f, height-neutralised, arm-tapered)"
         % (len(deltas), scale))


def strip_helpers(mesh):
    """Delete MakeHuman helper geometry (verts not in the 'body' group) so the exported body
    is just the skin. Done via bmesh on the deform layer — selection-independent (the mesh
    may carry a stale full selection from the builder) and shape-key-preserving (bmesh removes
    deleted verts from every shape layer)."""
    if "body" not in mesh.vertex_groups:
        _log("no 'body' group — skipping helper strip")
        return
    # Keep the skin ('body') AND the kept face parts (eyeballs/lashes/teeth/tongue) — delete every other
    # helper vert (skirt/tights/etc.).
    _KEEP = ("body", "eye", "lash", "teeth", "tongue")
    keep_idx = {mesh.vertex_groups[n].index for n in _KEEP if n in mesh.vertex_groups}
    n_before = len(mesh.data.vertices)
    bm = bmesh.new()
    bm.from_mesh(mesh.data)
    dl = bm.verts.layers.deform.active

    def _kept(v):
        return dl is not None and any(v[dl].get(gi, 0.0) >= 0.5 for gi in keep_idx)
    todel = [v for v in bm.verts if not _kept(v)]
    bmesh.ops.delete(bm, geom=todel, context="VERTS")
    bm.to_mesh(mesh.data)
    bm.free()
    mesh.data.update()
    # Drop the now-redundant mask groups and the helper MASK modifier (materials already mark the parts).
    for n in _KEEP:
        if n in mesh.vertex_groups:
            mesh.vertex_groups.remove(mesh.vertex_groups[n])
    for m in list(mesh.modifiers):
        if m.type != "ARMATURE":
            mesh.modifiers.remove(m)
    _log("stripped helpers: %d -> %d verts" % (n_before, len(mesh.data.vertices)))


# ── Region tagging (unchanged behaviour, UE-name aware) ──────────────────────────────
def _region_for_bone(bone_name):
    low = bone_name.lower()
    for substr, region in BONE_REGION_SUBSTRINGS:
        if substr in low:
            return region
    return None


def tag_regions(mesh, armature):
    """Assign each vertex a body region from its dominant deform bone; write
    'region.<name>' vertex groups and a 'region' COLOR_0 attribute (R = index/255)."""
    bone_region = {b.name: _region_for_bone(b.name) for b in armature.data.bones}
    vgroup_names = {vg.index: vg.name for vg in mesh.vertex_groups}
    per_vertex = []
    for v in mesh.data.vertices:
        best_w, best_region = -1.0, REGION_INDEX["torso"]
        for g in v.groups:
            region = bone_region.get(vgroup_names.get(g.group, ""))
            if region is not None and g.weight > best_w:
                best_w, best_region = g.weight, REGION_INDEX[region]
        per_vertex.append(best_region)
    _write_region_vgroups(mesh, per_vertex)
    _write_region_colors(mesh, per_vertex)
    _log("tagged regions")


def _write_region_vgroups(mesh, per_vertex):
    index_region = {v: k for k, v in REGION_INDEX.items()}
    groups = {idx: mesh.vertex_groups.new(name="region.%s" % name)
              for idx, name in index_region.items()}
    for vi, region_idx in enumerate(per_vertex):
        groups[region_idx].add([vi], 1.0, "REPLACE")


def _write_region_colors(mesh, per_vertex):
    me = mesh.data
    attr = me.color_attributes.new(name="region", type="BYTE_COLOR", domain="POINT")
    for vi, region_idx in enumerate(per_vertex):
        attr.data[vi].color = (region_idx / 255.0, 0.0, 0.0, 1.0)
    me.color_attributes.active_color = attr


def export_glb(mesh, arm, out_path):
    out_abs = os.path.abspath(out_path)
    os.makedirs(os.path.dirname(out_abs), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    mesh.select_set(True)
    arm.select_set(True)
    bpy.context.view_layer.objects.active = mesh
    bpy.ops.export_scene.gltf(filepath=out_abs, **GLTF_EXPORT_FLAGS)
    _log("wrote %s" % out_abs)


def main():
    args = parse_args(sys.argv)
    if args.print_contract:
        print_contract()
        return
    if bpy is None:
        raise SystemExit("export_body_v1: run inside Blender (bpy not importable).")
    if not args.base:
        raise SystemExit("export_body_v1: provide --base <body_v1_base.blend>.")
    root = _mpfb_root()
    _log("MPFB root module: %s" % root)

    # 1) Bake morph deltas on a pristine human (TargetService is reliable here). The deltas
    #    are plain Python data and survive the file-open in step 2.
    deltas, n = bake_morph_deltas(root)
    # 2) Open the prepared base body and add the deltas as shape keys by vertex index.
    mesh, arm = open_base(args.base)
    apply_morphs(mesh, deltas, n)
    # 3) Strip helper geometry, tag regions, export.
    strip_helpers(mesh)
    tag_regions(mesh, arm)
    # Optionally save the morphed/rigged body as a .blend — autofit_outfit.py needs a body
    # carrying the morph shape keys to bake cloth blendshapes against.
    if args.out_blend:
        blend_abs = os.path.abspath(args.out_blend)
        os.makedirs(os.path.dirname(blend_abs), exist_ok=True)
        bpy.ops.wm.save_as_mainfile(filepath=blend_abs, compress=True)
        _log("wrote %s" % blend_abs)
    export_glb(mesh, arm, args.out)


if __name__ == "__main__":
    main()
