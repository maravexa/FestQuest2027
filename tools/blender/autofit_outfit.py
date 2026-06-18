#!/usr/bin/env python3
"""autofit_outfit.py — reproducible headless auto-fit of a plain cloth mesh to body_v1.

Turns a static (modder-supplied, CC0-friendly) garment aligned to the body_v1 NEUTRAL pose into a
FestQuest outfit that follows the body across the full morph range, with NO runtime wrap and NO cloth
sim. It does this by baking, per body morph channel, the wrapped cloth deformation as a **cloth
blendshape named to the same MorphRegistry id as the body**. At runtime, HumanoidBodyShape then drives
body + cloth from one weight set (see HumanoidOutfit / CharacterAssembler.equip).

Pipeline (per the Phase 2 design):
  1. Load body_v1 (with its morph shape keys) + the cloth mesh (aligned to the neutral body).
  2. Bind the cloth to the body surface with a Surface Deform modifier (Mesh Deform cage fallback for
     loose / floating geometry that Surface Deform can't bind).
  3. For EACH body morph channel: drive the body to that morph, read the wrapped cloth, and bake it as a
     matching cloth blendshape named to the morph id. Deterministic (channels sorted).
  4. Transfer skin weights body → cloth (Data Transfer, nearest-face interpolated; nearest-bone fallback)
     so the cloth animates under the rig.
  5. Emit the cloth GLB + an OutfitItem .tres (fit_mode = AUTOFIT, occupied_slots, hide_mask,
     target_body_version, driven_channels). Deterministic output.

────────────────────────────────────────────────────────────────────────────────
REQUIRED VERSIONS
  * Blender 4.2 LTS (4.2.x). MPFB2 is NOT required here (the body is already built); only core Blender
    modifiers (Surface Deform / Mesh Deform / Data Transfer) and the bundled glTF exporter are used.

USAGE
  blender --background --python tools/blender/autofit_outfit.py -- \
      --body  path/to/body_v1.blend \
      --cloth path/to/plain_tshirt.glb \
      --id    festival_tshirt --name "Festival T-Shirt" \
      --slots body,arms --hide torso,arms \
      --fit-mode autofit \
      --out-glb mods/example/outfits/festival_tshirt.glb \
      --out-tres mods/example/outfits/festival_tshirt.tres

  --print-contract : print the cloth blendshape names + region bits and exit (no Blender needed) so you
                     can diff them against MorphRegistry / BodyRegion.

There is no Blender in CI/dev (CLAUDE.md). This is the reproducible RECIPE; run it on a workstation with
the pinned Blender, then commit the glb + tres. SHIPS_MORPHS outfits skip this tool entirely (they already
carry morph-id blendshapes) — see docs/modding/making_an_outfit.md.
────────────────────────────────────────────────────────────────────────────────
"""

import argparse
import os
import sys

try:
    import bpy
except ImportError:
    bpy = None


# ── The cloth morph channels (the body.* SILHOUETTE subset — cloth doesn't follow face shape) ───────────
#
# Each is (blendshape_name, morph_registry_id). The blendshape names MUST match the body's shape keys
# (tools/blender/export_body_v1.py) and the MorphRegistry blend_shape fields; the ids are what the runtime
# records in OutfitItem.driven_channels. Sorted at use for determinism.
CLOTH_CHANNELS = [
    ("gender",         "body.gender"),
    ("shoulder_width", "body.shoulder_width"),
    ("chest",          "body.chest"),
    ("bust",           "body.bust"),
    ("hips",           "body.hips"),
    ("waist",          "body.waist"),
    ("weight",         "body.weight"),
    ("muscle",         "body.muscle"),
    ("belly",          "body.belly"),
]

# BodyRegion bit values — mirror shared/types/body_region.gd. Used to pack --hide into hide_mask.
REGION_BITS = {
    "none": 0, "head": 1, "torso": 2, "arms": 4, "hands": 8, "legs": 16, "feet": 32,
    "below_neck": 2 | 4 | 8 | 16 | 32,
}

TARGET_BODY_VERSION = "body_v1"

GLTF_EXPORT_FLAGS = dict(
    export_format="GLB",
    export_apply=False,        # keep the baked cloth shape keys
    export_morph=True,
    export_morph_normal=True,
    export_morph_tangent=False,
    export_skins=True,
    export_yup=True,
    export_animations=False,
    export_cameras=False,
    export_lights=False,
    export_extras=False,
    use_selection=True,
)


def _log(msg):
    print("[autofit_outfit] %s" % msg)


def parse_args(argv):
    argv = argv[argv.index("--") + 1:] if "--" in argv else []
    p = argparse.ArgumentParser(description="Auto-fit a cloth mesh to body_v1 (reproducible).")
    p.add_argument("--body", help="body_v1 .blend carrying the morph shape keys.")
    p.add_argument("--cloth", help="cloth mesh (.glb/.obj/.fbx) aligned to the neutral body.")
    p.add_argument("--id", default="outfit")
    p.add_argument("--name", default="Outfit")
    p.add_argument("--slots", default="body", help="comma SlotRegistry ids, e.g. body,arms")
    p.add_argument("--hide", default="", help="comma BodyRegion names, e.g. torso,arms")
    p.add_argument("--fit-mode", default="autofit", choices=["autofit", "ships_morphs"])
    p.add_argument("--skin-offset", type=float, default=-1.0)
    p.add_argument("--out-glb", default="")
    p.add_argument("--out-tres", default="")
    p.add_argument("--print-contract", action="store_true")
    return p.parse_args(argv)


def print_contract():
    print("# cloth blendshape names (must match MorphRegistry blend_shape + body shape keys):")
    for name, mid in sorted(CLOTH_CHANNELS):
        print("%-16s %s" % (name, mid))
    print("# BodyRegion bits:")
    for k, v in REGION_BITS.items():
        print("%-12s %d" % (k, v))


# ── Blender-side steps ──────────────────────────────────────────────────────────────────────────────

def load_inputs(args):
    bpy.ops.wm.open_mainfile(filepath=os.path.abspath(args.body))
    body = _find_body_mesh()
    arm = _find_armature()
    if body is None or arm is None:
        raise SystemExit("autofit_outfit: body .blend must contain the body mesh + armature.")
    if body.data.shape_keys is None:
        raise SystemExit("autofit_outfit: body has no morph shape keys (run export_body_v1 first).")
    cloth = _import_cloth(os.path.abspath(args.cloth))
    if cloth is None:
        raise SystemExit("autofit_outfit: could not import cloth '%s'." % args.cloth)
    return body, arm, cloth


def _import_cloth(path):
    low = path.lower()
    before = set(bpy.data.objects)
    if low.endswith(".glb") or low.endswith(".gltf"):
        bpy.ops.import_scene.gltf(filepath=path)
    elif low.endswith(".obj"):
        bpy.ops.wm.obj_import(filepath=path)
    elif low.endswith(".fbx"):
        bpy.ops.import_scene.fbx(filepath=path)
    new = [o for o in bpy.data.objects if o not in before and o.type == "MESH"]
    return new[0] if new else None


def _find_body_mesh():
    for o in bpy.data.objects:
        if o.type == "MESH" and ("human" in o.name.lower() or "body" in o.name.lower()):
            return o
    for o in bpy.data.objects:
        if o.type == "MESH":
            return o
    return None


def _find_armature():
    for o in bpy.data.objects:
        if o.type == "ARMATURE":
            return o
    return None


def bind_wrap(cloth, body):
    """Binds cloth → body with Surface Deform; falls back to Mesh Deform (cage) for loose geometry that
    Surface Deform refuses to bind. Returns the modifier name to read/remove later."""
    bpy.context.view_layer.objects.active = cloth
    sd = cloth.modifiers.new(name="AutofitSurfaceDeform", type="SURFACE_DEFORM")
    sd.target = body
    try:
        bpy.ops.object.surfacedeform_bind(modifier=sd.name)
        if sd.is_bound:
            _log("bound via Surface Deform")
            return sd.name
    except RuntimeError as e:
        _log("Surface Deform bind failed (%s); falling back to Mesh Deform" % e)
    cloth.modifiers.remove(sd)
    md = cloth.modifiers.new(name="AutofitMeshDeform", type="MESH_DEFORM")
    md.object = body
    md.precision = 5
    bpy.ops.object.meshdeform_bind(modifier=md.name)
    _log("bound via Mesh Deform (cage fallback)")
    return md.name


def bake_blendshapes(cloth, body):
    """Bakes one cloth shape key per body morph channel by driving the body and reading the wrapped cloth.
    Channels are sorted for determinism. Leaves the cloth carrying Basis + the channel shapes."""
    if cloth.data.shape_keys is None:
        cloth.shape_key_add(name="Basis", from_mix=False)
    body_keys = body.data.shape_keys.key_blocks
    for name, _mid in sorted(CLOTH_CHANNELS):
        if name not in body_keys:
            _log("  ! body has no shape key '%s' — skipping that cloth channel" % name)
            continue
        body_keys[name].value = 1.0
        coords = _evaluated_coords(cloth)
        body_keys[name].value = 0.0
        key = cloth.shape_key_add(name=name, from_mix=False)
        for i, co in enumerate(coords):
            key.data[i].co = co
        key.value = 0.0
        _log("  baked cloth shape '%s' (%d verts)" % (name, len(coords)))


def _evaluated_coords(obj):
    deps = bpy.context.evaluated_depsgraph_get()
    me = obj.evaluated_get(deps).to_mesh()
    coords = [v.co.copy() for v in me.vertices]
    obj.evaluated_get(deps).to_mesh_clear()
    return coords


def remove_wrap(cloth, modifier_name):
    m = cloth.modifiers.get(modifier_name)
    if m is not None:
        cloth.modifiers.remove(m)


def transfer_weights(cloth, body, arm):
    """Transfers the body's deform vertex groups onto the cloth (Data Transfer, nearest interpolated face),
    then parents the cloth to the armature so it skins. Joints (shoulders/hips) inherit the body's smooth
    weights, which is exactly what avoids the candy-wrapper pinch a nearest-BONE assignment would give."""
    # Ensure the cloth has the body's vertex groups by name (Data Transfer needs matching groups).
    for vg in body.vertex_groups:
        if vg.name not in cloth.vertex_groups:
            cloth.vertex_groups.new(name=vg.name)
    bpy.context.view_layer.objects.active = cloth
    dt = cloth.modifiers.new(name="AutofitWeights", type="DATA_TRANSFER")
    dt.object = body
    dt.use_vert_data = True
    dt.data_types_verts = {"VGROUP_WEIGHTS"}
    dt.vert_mapping = "POLYINTERP_NEAREST"  # nearest face, interpolated — smooth across joints
    bpy.ops.object.datalayout_transfer(modifier=dt.name)
    bpy.ops.object.modifier_apply(modifier=dt.name)
    # Parent to the armature with an Armature modifier so the GLB exports skin weights.
    arm_mod = cloth.modifiers.new(name="Armature", type="ARMATURE")
    arm_mod.object = arm
    cloth.parent = arm


def export(cloth, arm, out_glb):
    out_abs = os.path.abspath(out_glb)
    os.makedirs(os.path.dirname(out_abs), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    cloth.select_set(True)
    arm.select_set(True)
    bpy.context.view_layer.objects.active = cloth
    bpy.ops.export_scene.gltf(filepath=out_abs, **GLTF_EXPORT_FLAGS)
    _log("wrote %s" % out_abs)


# ── OutfitItem .tres emission ─────────────────────────────────────────────────────────────────────────

def hide_mask_from(names):
    mask = 0
    for n in [s.strip().lower() for s in names.split(",") if s.strip()]:
        if n in REGION_BITS:
            mask |= REGION_BITS[n]
        else:
            _log("  ! unknown region '%s' ignored" % n)
    return mask


def write_tres(args, glb_res_path):
    slots = [s.strip() for s in args.slots.split(",") if s.strip()]
    hide_mask = hide_mask_from(args.hide)
    fit_mode = 1 if args.fit_mode == "autofit" else 0
    driven = [mid for _name, mid in sorted(CLOTH_CHANNELS)]

    def sn_array(items):
        return "Array[StringName]([%s])" % ", ".join('&"%s"' % i for i in items)

    lines = [
        '[gd_resource type="Resource" script_class="OutfitItem" load_steps=2 format=3]',
        "",
        '[ext_resource type="Script" path="res://plugin_api/character/outfit_item.gd" id="1"]',
        "",
        "[resource]",
        'script = ExtResource("1")',
        "schema_version = 2",
        'id = &"%s"' % args.id,
        'display_name = "%s"' % args.name,
        'target_body_version = &"%s"' % TARGET_BODY_VERSION,
        "occupied_slots = %s" % sn_array(slots),
        "hide_mask = %d" % hide_mask,
        "skin_offset = %s" % repr(args.skin_offset),
        "fit_mode = %d" % fit_mode,
        "driven_channels = %s" % sn_array(driven),
        "rigid_attach_bones = Array[StringName]([])",
        'mesh_paths = Array[String](["%s"])' % glb_res_path,
        "material_maps = {}",
        "",
    ]
    out_abs = os.path.abspath(args.out_tres)
    os.makedirs(os.path.dirname(out_abs), exist_ok=True)
    with open(out_abs, "w") as f:
        f.write("\n".join(lines))
    _log("wrote %s (hide_mask=%d, slots=%s)" % (out_abs, hide_mask, slots))


def _res_path(out_glb):
    """Best-effort res://-relative path for the glb (assumes it lands under the project)."""
    p = os.path.abspath(out_glb).replace("\\", "/")
    return "res://" + p.split("/")[-3] + "/" + "/".join(p.split("/")[-2:]) if "/" in p else p


def main():
    args = parse_args(sys.argv)
    if args.print_contract:
        print_contract()
        return
    if bpy is None:
        raise SystemExit("autofit_outfit: run inside Blender (bpy not importable).")
    if not args.out_glb or not args.out_tres:
        raise SystemExit("autofit_outfit: --out-glb and --out-tres are required.")
    body, arm, cloth = load_inputs(args)
    if args.fit_mode == "autofit":
        mod = bind_wrap(cloth, body)
        bake_blendshapes(cloth, body)
        remove_wrap(cloth, mod)
    else:
        _log("ships_morphs: skipping wrap/bake; using the cloth's authored shape keys as-is")
    transfer_weights(cloth, body, arm)
    export(cloth, arm, args.out_glb)
    write_tres(args, _res_path(args.out_glb))


if __name__ == "__main__":
    main()
