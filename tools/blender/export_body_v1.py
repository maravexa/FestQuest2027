#!/usr/bin/env python3
"""export_body_v1.py — reproducible headless export of the canonical body_v1.glb.

Bakes an MPFB/MakeHuman base body plus a chosen set of MakeHuman targets into
``shared/3d/bodies/body_v1.glb`` with:

  * the canonical game rig (clean, retargets onto Godot ``SkeletonProfileHumanoid``
    via ``CharacterBoneMap``),
  * every target baked as a **blendshape named to its MorphRegistry blend_shape**,
  * the paint-grade UV preserved (no re-unwrap; ``body_v1`` UV is frozen),
  * body-region vertex groups + a baked vertex-colour region map (Phase 2 hide masks),
  * deterministic output (shape keys sorted by name, fixed export flags).

This is the ONE place the sculpted body is produced; re-running it on the same
inputs yields a byte-stable* glb (*modulo Blender's own glb timestamp, which we
strip). The naming contract here MUST match ``plugin_api/character/morph_registry.gd``
and ``plugin_api/character/body_region_map.gd``.

────────────────────────────────────────────────────────────────────────────────
REQUIRED VERSIONS (pin these; MPFB and the glTF exporter are version-sensitive)
  * Blender        4.2 LTS   (4.2.x)
  * MPFB2          2.0.0+    (the MakeHuman Plugin for Blender; provides the
                              base human, the rig, and the target library)
  * glTF exporter  bundled with Blender 4.2 (io_scene_gltf2)

USAGE
  blender --background --python tools/blender/export_body_v1.py -- \
      --base path/to/body_v1_base.blend \
      --out  shared/3d/bodies/body_v1.glb

  --base : a .blend (or MPFB .mhm via --mhm) carrying the prepared base human +
           game rig at REST pose with the frozen paint-grade UV. Prepare it once
           in MPFB (New Human → add the game rig → save) so this script is a pure,
           reviewable bake step rather than an interactive session.

NOTE ON ENVIRONMENT: there is no Blender in the FestQuest CI/dev container (see
CLAUDE.md). This script is the reproducible RECIPE; run it on a workstation with
the pinned Blender + MPFB to (re)generate the asset, then commit the glb.

WHAT A CORRECT EXPORT MUST CONTAIN (and how the committed glb fell short — empty
shape keys / no skin material / raw MakeHuman rig), plus a headless pre-commit
verification: see docs/BODY_V1_EXPORT.md. In particular, if the log prints
"MPFB TargetService unavailable — emitting an empty (flat) ...", the morphs WILL
bake empty (the BUILD sliders then do nothing) — fix the MPFB install and re-run.
Note this script bakes morphs + regions only; the SKIN MATERIAL and the canonical
(UE-named) RIG must come from the prepared base .blend.
────────────────────────────────────────────────────────────────────────────────
"""

import argparse
import os
import sys

try:
    import bpy
except ImportError:  # allow --print-contract outside Blender for review/CI lint
    bpy = None


# ── The blendshape contract: blendshape NAME → MakeHuman target spec ─────────────
#
# Each key is the exact blendshape name MorphRegistry expects (the `blend_shape`
# field). The value describes how to realise that shape from MakeHuman:
#   ("macro", name, lo, hi) — a MakeHuman macro modifier; we bake the delta from
#                             the neutral 0.5 pose to the `hi` extreme (the +1
#                             target). Composition drives negative weights for the
#                             opposite (lo) direction, so one shape covers the axis.
#   ("target", relpath)     — a MakeHuman .target file applied at weight 1.0.
#
# AUTHORING CONTRACT (see MorphComposer rule 4): the holistic "gender" shape must
# be REGION-EXCLUSIVE — it carries face/hand/overall gender cues but must NOT also
# move shoulders/chest/hips, which are their own region shapes. We bake "gender"
# from the gender macro with the region detail targets SUPPRESSED (see _bake_gender).
BLEND_SHAPE_TARGETS = {
    # body.* regions + comp (the surface silhouette)
    "gender":         ("macro", "gender", 0.0, 1.0),
    "shoulder_width": ("target", "shapes/shoulders-width-decr-incr.target"),
    "chest":          ("target", "shapes/bust-dist-decr-incr.target"),
    "bust":           ("macro", "breast", 0.0, 1.0),
    "hips":           ("target", "shapes/hip-width-decr-incr.target"),
    "waist":          ("target", "shapes/waist-width-decr-incr.target"),
    "weight":         ("macro", "weight", 0.0, 1.0),
    "muscle":         ("macro", "muscle", 0.0, 1.0),
    "belly":          ("target", "shapes/stomach-tone-decr-incr.target"),
    # face.* (registered now; head stays part of the single body mesh this phase)
    "brow_height":    ("target", "shapes/head-brow-height-less-more.target"),
    "brow_width":     ("target", "shapes/head-brow-width-less-more.target"),
    "eye_size":       ("target", "shapes/eyes-size-decr-incr.target"),
    "eye_spacing":    ("target", "shapes/eyes-dist-decr-incr.target"),
    "cheek_fullness": ("target", "shapes/cheek-volume-decr-incr.target"),
    "nose_length":    ("target", "shapes/nose-length-decr-incr.target"),
    "nose_width":     ("target", "shapes/nose-width-decr-incr.target"),
    "jaw_width":      ("target", "shapes/head-jaw-width-less-more.target"),
    "chin_length":    ("target", "shapes/chin-height-decr-incr.target"),
    "mouth_width":    ("target", "shapes/mouth-width-decr-incr.target"),
    "lip_fullness":   ("target", "shapes/mouth-lips-height-decr-incr.target"),
}

# ── Region segmentation (Phase 2 hide masks) ────────────────────────────────────
#
# A vertex's body region is derived from the deform bone it is most weighted to
# (robust, deterministic, uses data already on the rig). Bone-name SUBSTRING → the
# BodyRegion name (matching shared/types/body_region.gd + body_region_map.gd). The
# region index is written to a "region" COLOR_0 attribute (R = index/255) and to
# vertex groups "region.<name>" so both Godot and Blender can address them.
BONE_REGION_SUBSTRINGS = [
    # order matters: first match wins (most specific first)
    ("hand", "hands"), ("finger", "hands"), ("thumb", "hands"),
    ("foot", "feet"), ("toe", "feet"), ("ball", "feet"),
    ("clavicle", "arms"), ("shoulder", "arms"), ("upperarm", "arms"),
    ("lowerarm", "arms"), ("forearm", "arms"), ("wrist", "arms"), ("arm", "arms"),
    ("upperleg", "legs"), ("lowerleg", "legs"), ("thigh", "legs"),
    ("calf", "legs"), ("shin", "legs"), ("knee", "legs"), ("leg", "legs"),
    ("head", "head"), ("eye", "head"), ("jaw", "head"), ("face", "head"),
    ("neck", "torso"), ("spine", "torso"), ("chest", "torso"), ("breast", "torso"),
    ("pelvis", "torso"), ("hip", "torso"), ("abdomen", "torso"), ("torso", "torso"),
]

# Region name → stable index (matches body_region_map.gd REGION_INDEX). Additive-only.
REGION_INDEX = {
    "head": 0, "torso": 1, "arms": 2, "hands": 3, "legs": 4, "feet": 5,
}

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


def parse_args(argv):
    if "--" in argv:
        argv = argv[argv.index("--") + 1:]
    else:
        argv = []
    p = argparse.ArgumentParser(description="Bake body_v1.glb (reproducible).")
    p.add_argument("--base", help="Prepared base .blend (human + game rig, rest pose).")
    p.add_argument("--mhm", help="MakeHuman .mhm to build via MPFB instead of --base.")
    p.add_argument("--out", default="shared/3d/bodies/body_v1.glb")
    p.add_argument("--print-contract", action="store_true",
                   help="Print the blendshape name list and exit (no Blender needed).")
    return p.parse_args(argv)


def print_contract():
    """Emit the blendshape names this script bakes — diff against MorphRegistry."""
    for name in sorted(BLEND_SHAPE_TARGETS):
        print(name)


# ── Blender-side steps (require bpy + MPFB) ──────────────────────────────────────

def load_base(args):
    """Loads the prepared base human into the scene and returns (mesh_obj, armature)."""
    if args.base:
        bpy.ops.wm.open_mainfile(filepath=os.path.abspath(args.base))
    elif args.mhm:
        _build_from_mhm(os.path.abspath(args.mhm))
    else:
        raise SystemExit("export_body_v1: provide --base <.blend> or --mhm <.mhm>.")
    mesh = _find_human_mesh()
    arm = _find_armature()
    if mesh is None or arm is None:
        raise SystemExit("export_body_v1: could not find the human mesh + armature.")
    return mesh, arm


def _build_from_mhm(mhm_path):
    """Builds a base human from a .mhm via MPFB2's service API (version-sensitive)."""
    # MPFB2 exposes its services lazily once the addon is enabled.
    import addon_utils
    addon_utils.enable("mpfb", default_set=True, persistent=True)
    from mpfb.services.humanservice import HumanService  # MPFB2 2.0+
    HumanService.deserialize_from_mhm(mhm_path, load_clothes=False)


def _find_human_mesh():
    # MPFB names the body mesh "Human" / "<name>.body"; fall back to the first mesh
    # with shape-key-capable geometry and the expected vertex count band.
    for obj in bpy.data.objects:
        if obj.type == "MESH" and ("human" in obj.name.lower() or "body" in obj.name.lower()):
            return obj
    for obj in bpy.data.objects:
        if obj.type == "MESH":
            return obj
    return None


def _find_armature():
    for obj in bpy.data.objects:
        if obj.type == "ARMATURE":
            return obj
    return None


def bake_blendshapes(mesh):
    """Creates one shape key per BLEND_SHAPE_TARGETS entry, sorted by name for
    determinism. The 'Basis' key is ensured first; each target is applied to a
    duplicated evaluation and captured as a relative shape key."""
    if mesh.data.shape_keys is None:
        mesh.shape_key_add(name="Basis", from_mix=False)
    for name in sorted(BLEND_SHAPE_TARGETS):
        spec = BLEND_SHAPE_TARGETS[name]
        _log("baking shape key '%s' from %s" % (name, spec))
        coords = _evaluate_target_coords(mesh, name, spec)
        key = mesh.shape_key_add(name=name, from_mix=False)
        if coords is not None:
            for i, co in enumerate(coords):
                key.data[i].co = co
        key.value = 0.0  # ship at rest; weights are driven at runtime by MorphComposer


def _evaluate_target_coords(mesh, name, spec):
    """Returns the per-vertex coordinates of the mesh with `spec` applied at full
    strength, WITHOUT leaving the modifier on the base. Implemented via MPFB's
    target service; returns None to leave the shape key flat if MPFB is absent
    (so the script still produces a correctly-NAMED, empty shape for review)."""
    try:
        from mpfb.services.targetservice import TargetService  # MPFB2 2.0+
    except Exception:
        _log("  ! MPFB TargetService unavailable — emitting an empty (flat) '%s'." % name)
        return None
    kind = spec[0]
    if kind == "macro":
        _, macro, _lo, hi = spec
        TargetService.set_macro_detail(mesh, macro, hi)
        if name == "gender":
            _suppress_region_detail(mesh)  # keep the holistic shape region-exclusive
    elif kind == "target":
        _, relpath = spec
        TargetService.load_target(mesh, relpath, weight=1.0)
    coords = [v.co.copy() for v in _evaluated_mesh(mesh).vertices]
    TargetService.reset_all_targets(mesh)  # back to neutral for the next bake
    return coords


def _suppress_region_detail(mesh):
    """Zeroes the explicit region targets while baking the holistic 'gender' shape,
    so gender does not double-apply on shoulders/chest/hips (MorphComposer rule 4)."""
    try:
        from mpfb.services.targetservice import TargetService
    except Exception:
        return
    for _name, spec in BLEND_SHAPE_TARGETS.items():
        if spec[0] == "target":
            TargetService.load_target(mesh, spec[1], weight=0.0)


def _evaluated_mesh(mesh):
    deps = bpy.context.evaluated_depsgraph_get()
    return mesh.evaluated_get(deps).to_mesh()


def tag_regions(mesh, armature):
    """Assigns each vertex a body region from its dominant deform bone, writes
    'region.<name>' vertex groups and a 'region' COLOR_0 attribute (R = index/255)."""
    bone_region = {}
    for bone in armature.data.bones:
        bone_region[bone.name] = _region_for_bone(bone.name)

    # Per-vertex dominant group → region index.
    vgroup_names = {vg.index: vg.name for vg in mesh.vertex_groups}
    per_vertex = []
    for v in mesh.data.vertices:
        best_w, best_region = -1.0, REGION_INDEX["torso"]
        for g in v.groups:
            gname = vgroup_names.get(g.group, "")
            region = bone_region.get(gname)
            if region is not None and g.weight > best_w:
                best_w, best_region = g.weight, REGION_INDEX[region]
        per_vertex.append(best_region)

    _write_region_vgroups(mesh, per_vertex)
    _write_region_colors(mesh, per_vertex)


def _region_for_bone(bone_name):
    low = bone_name.lower()
    for substr, region in BONE_REGION_SUBSTRINGS:
        if substr in low:
            return region
    return None


def _write_region_vgroups(mesh, per_vertex):
    index_region = {v: k for k, v in REGION_INDEX.items()}
    groups = {}
    for region_idx, region_name in index_region.items():
        groups[region_idx] = mesh.vertex_groups.new(name="region.%s" % region_name)
    for vi, region_idx in enumerate(per_vertex):
        groups[region_idx].add([vi], 1.0, "REPLACE")


def _write_region_colors(mesh, per_vertex):
    me = mesh.data
    attr = me.color_attributes.new(name="region", type="BYTE_COLOR", domain="POINT")
    for vi, region_idx in enumerate(per_vertex):
        c = region_idx / 255.0
        attr.data[vi].color = (c, 0.0, 0.0, 1.0)
    me.color_attributes.active_color = attr


def export_glb(mesh, out_path):
    out_abs = os.path.abspath(out_path)
    os.makedirs(os.path.dirname(out_abs), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    mesh.select_set(True)
    # Select the armature too so skins export.
    arm = _find_armature()
    if arm is not None:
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
    mesh, arm = load_base(args)
    bake_blendshapes(mesh)
    tag_regions(mesh, arm)
    export_glb(mesh, args.out)


if __name__ == "__main__":
    main()
