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
# EVERY morph channel the body_v1 mesh carries (shape-key name -> MorphRegistry id). The cloth bake
# drives each in turn and records how the wrapped garment follows; bake_blendshapes() then PRUNES the
# ones that barely move THIS garment. So a torso garment auto-keeps the body-silhouette + age + heritage
# channels (and drops the face ones), while hair/eyebrows keep the head channels (age, heritage, brow,
# …) and drop the body ones — clothes and hair follow age/heritage/face morphs with no clipping, and no
# dead blendshapes bloat the file. (face.ear_pointiness has no body shape key, so it's absent here.)
CLOTH_CHANNELS = [
    # body silhouette
    ("gender",         "body.gender"),
    ("shoulder_width", "body.shoulder_width"),
    ("chest",          "body.chest"),
    ("bust",           "body.bust"),
    ("hips",           "body.hips"),
    ("waist",          "body.waist"),
    ("weight",         "body.weight"),
    ("muscle",         "body.muscle"),
    ("belly",          "body.belly"),
    # body age + heritage (these reshape the whole body — clothes MUST follow or they clip)
    ("age",            "body.age"),
    ("eth_african",    "body.eth_african"),
    ("eth_asian",      "body.eth_asian"),
    ("eth_caucasian",  "body.eth_caucasian"),
    # face / head (these reshape the head — hair + eyebrows MUST follow or they detach)
    ("brow_height",    "face.brow_height"),
    ("brow_width",     "face.brow_width"),
    ("cheek_fullness", "face.cheek_fullness"),
    ("chin_length",    "face.chin_length"),
    ("ear_size",       "face.ear_size"),
    ("eye_size",       "face.eye_size"),
    ("eye_spacing",    "face.eye_spacing"),
    ("jaw_width",      "face.jaw_width"),
    ("lip_fullness",   "face.lip_fullness"),
    ("mouth_width",    "face.mouth_width"),
    ("nose_length",    "face.nose_length"),
    ("nose_width",     "face.nose_width"),
]

# A channel that moves the garment less than this (metres) is dropped — imperceptible (sub-3 mm), not
# worth a full-mesh blendshape. Keeps each asset carrying only the morphs that actually deform it.
PRUNE_THRESHOLD_M = 0.003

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
    p.add_argument("--cloth", help="a single cloth mesh (.glb/.obj/.fbx) aligned to the neutral body.")
    p.add_argument("--parts", default="",
                   help="comma-separated cloth files for a MULTI-PART outfit. They are MERGED into one "
                        "cloth and baked to a single --out-glb (shared textures embed once). Overrides --cloth.")
    p.add_argument("--id", default="outfit")
    p.add_argument("--name", default="Outfit")
    p.add_argument("--slots", default="body", help="comma SlotRegistry ids, e.g. body,arms")
    p.add_argument("--hide", default="", help="comma BodyRegion names, e.g. torso,arms")
    p.add_argument("--fit-mode", default="autofit", choices=["autofit", "ships_morphs"])
    p.add_argument("--no-morphs", action="store_true",
                   help="skip the Surface-Deform wrap + per-morph blendshape bake; just skin the cloth "
                        "and export. For HEAD cosmetics (hair/eyebrows) that ride the Head bone and don't "
                        "follow body-silhouette morphs — keeps them tiny (no wasted blendshape geometry). "
                        "The mesh must already be conformed (mhclo_to_glb.py fits MakeHuman cosmetics).")
    p.add_argument("--tex-size", type=int, default=1024,
                   help="Downscale cloth textures so their longest side is <= this many px before export "
                        "(source garment textures are often 4K — too heavy for the modest-hardware budget). "
                        "0 disables.")
    p.add_argument("--skin-offset", type=float, default=-1.0)
    p.add_argument("--inflate", type=float, default=0.0,
                   help="push every cloth vertex this many METRES out along its normal before wrap/bake "
                        "— enlarges a too-tight garment so the body can't poke through (e.g. a boot shaft "
                        "on the calf). Applied pre-bake so the morph blendshapes inherit the inflation.")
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

def load_body(args):
    bpy.ops.wm.open_mainfile(filepath=os.path.abspath(args.body))
    body = _find_body_mesh()
    arm = _find_armature()
    if body is None or arm is None:
        raise SystemExit("autofit_outfit: body .blend must contain the body mesh + armature.")
    if body.data.shape_keys is None:
        raise SystemExit("autofit_outfit: body has no morph shape keys (run export_body_v1 first).")
    return body, arm


def _import_cloth(paths):
    """Imports one or more garment files and returns a SINGLE static cloth mesh at its rest shape.
    Real source garments are rigged + multi-part (a body + arms + belts skinned to the UE rig), and a
    multi-part OUTFIT is several files sharing one material/texture set. We strip each part's rig
    (removing the Armature modifier leaves the bind/rest shape, which aligns to the body's neutral
    pose), join EVERYTHING into one cloth, and drop the imported armatures + the stray bounds meshes.
    Merging into one mesh is what keeps the baked glb lean: the shared textures embed ONCE, not once
    per part. Surface Deform / the bake then operate on a clean static mesh."""
    before = set(bpy.data.objects)
    for path in paths:
        low = path.lower()
        if low.endswith(".glb") or low.endswith(".gltf"):
            bpy.ops.import_scene.gltf(filepath=path)
        elif low.endswith(".obj"):
            bpy.ops.wm.obj_import(filepath=path)
        elif low.endswith(".fbx"):
            bpy.ops.import_scene.fbx(filepath=path)
    imported = [o for o in bpy.data.objects if o not in before]
    all_meshes = [o for o in imported if o.type == "MESH"]
    if not all_meshes:
        return None
    # Keep only the SKINNED garment parts: the modular glTFs ship a stray unskinned "Icosphere"
    # bounds mesh alongside the cloth. Garment parts carry vertex groups; the bounds mesh has none.
    garment = [m for m in all_meshes if len(m.vertex_groups) > 0]
    if not garment:                         # fallback: no groups anywhere → take the largest mesh
        garment = [max(all_meshes, key=lambda m: len(m.data.vertices))]
    for m in garment:                       # static-ify each part (drop rig, keep rest shape)
        m.modifiers.clear()
        m.parent = None
    bpy.ops.object.mode_set(mode="OBJECT")
    bpy.ops.object.select_all(action="DESELECT")
    for m in garment:
        m.select_set(True)
    cloth = garment[0]
    bpy.context.view_layer.objects.active = cloth
    if len(garment) > 1:                    # merge all parts into one cloth mesh (one material set)
        bpy.ops.object.join()
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    for o in list(bpy.data.objects):        # drop the imported armature(s) + the bounds mesh
        if o in imported and o is not cloth:
            bpy.data.objects.remove(o, do_unlink=True)
    _log("imported cloth '%s': %d verts (%d source part(s))"
         % (cloth.name, len(cloth.data.vertices), len(paths)))
    return cloth


def inflate_cloth(cloth, dist):
    """Push every vertex `dist` metres along its (recomputed) normal — uniformly enlarges the garment so
    a too-tight piece clears the body. Called before the wrap so the baked morphs inherit it."""
    me = cloth.data
    normals = [v.normal.copy() for v in me.vertices]  # auto-computed smooth vertex normals
    for v, n in zip(me.vertices, normals):
        v.co = v.co + n * dist
    _log("  inflated cloth by %.1f mm along normals" % (dist * 1000.0))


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
    """Bake a cloth shape key per body morph channel (drive the body to that channel, read the wrapped
    cloth), then PRUNE the channels that barely move THIS garment. So a torso garment auto-keeps the
    body-silhouette + age + heritage channels and drops the face ones, while hair/eyebrows keep the
    head channels and drop the body ones — every garment follows the morphs that actually reshape the
    body under it, with no dead full-mesh blendshapes. Channels are sorted for determinism. Returns the
    surviving [(name, morph_id)] for the .tres driven_channels list."""
    if cloth.data.shape_keys is None:
        cloth.shape_key_add(name="Basis", from_mix=False)
    body_keys = body.data.shape_keys.key_blocks
    neutral = _evaluated_coords(cloth)  # the wrapped cloth on the NEUTRAL body — the prune baseline
    survived = []
    for name, mid in sorted(CLOTH_CHANNELS):
        if name not in body_keys:
            continue  # body doesn't carry this morph (e.g. ear_pointiness) — nothing to follow
        body_keys[name].value = 1.0
        coords = _evaluated_coords(cloth)
        body_keys[name].value = 0.0
        max_delta = max((c - n).length for c, n in zip(coords, neutral)) if neutral else 0.0
        if max_delta < PRUNE_THRESHOLD_M:
            continue  # this garment doesn't move for this channel — don't carry a dead blendshape
        key = cloth.shape_key_add(name=name, from_mix=False)
        for i, co in enumerate(coords):
            key.data[i].co = co
        key.value = 0.0
        survived.append((name, mid))
        _log("  baked cloth shape '%s' (max %.1f mm)" % (name, max_delta * 1000.0))
    _log("  kept %d/%d morph channels for this garment" % (len(survived), len(CLOTH_CHANNELS)))
    return survived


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


def downscale_textures(max_dim):
    """Shrinks every loaded image so its longest side is <= max_dim, then PACKS it so the glTF exporter
    embeds the resized pixels (not the original external file). The merged-outfit glb otherwise embeds the
    source garment's 4K textures, which blows the modest-hardware texture budget (CLAUDE.md). No-op for
    max_dim <= 0. Only the cloth carries textures here (the body's MH_Skin is plain), so this is scoped."""
    if max_dim <= 0:
        return
    for img in bpy.data.images:
        w, h = img.size
        if w == 0 or h == 0:
            continue
        longest = max(w, h)
        if longest <= max_dim:
            continue
        s = float(max_dim) / float(longest)
        nw, nh = max(1, int(round(w * s))), max(1, int(round(h * s)))
        img.scale(nw, nh)
        try:
            img.pack()  # decouple from the external file so the scaled pixels are what gets embedded
        except RuntimeError:
            pass
        _log("  downscaled texture '%s' %dx%d -> %dx%d" % (img.name, w, h, nw, nh))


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


def write_tres(args, glb_res_paths, baked_channels):
    slots = [s.strip() for s in args.slots.split(",") if s.strip()]
    hide_mask = hide_mask_from(args.hide)
    fit_mode = 1 if args.fit_mode == "autofit" else 0
    # Only the channels actually baked onto THIS garment (post-prune) are driven at runtime.
    driven = sorted(mid for _name, mid in baked_channels)

    def sn_array(items):
        return "Array[StringName]([%s])" % ", ".join('&"%s"' % i for i in items)

    mesh_paths_str = "Array[String]([%s])" % ", ".join('"%s"' % p for p in glb_res_paths)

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
        "mesh_paths = %s" % mesh_paths_str,
        "material_maps = {}",
        "",
    ]
    out_abs = os.path.abspath(args.out_tres)
    os.makedirs(os.path.dirname(out_abs), exist_ok=True)
    with open(out_abs, "w") as f:
        f.write("\n".join(lines))
    _log("wrote %s (hide_mask=%d, slots=%s)" % (out_abs, hide_mask, slots))


def _res_path(out_glb):
    """res://-relative path for the glb, relative to the project root (the CWD when the tool is
    run from the repo, as documented). Falls back to a basename if it lands outside the project."""
    ap = os.path.abspath(out_glb)
    root = os.getcwd()
    rel = os.path.relpath(ap, root)
    if rel.startswith(".."):
        return "res://" + os.path.basename(ap)
    return "res://" + rel.replace("\\", "/")


def main():
    args = parse_args(sys.argv)
    if args.print_contract:
        print_contract()
        return
    if bpy is None:
        raise SystemExit("autofit_outfit: run inside Blender (bpy not importable).")
    if not args.out_tres or not args.out_glb:
        raise SystemExit("autofit_outfit: --out-glb and --out-tres are required.")
    # An outfit's parts are MERGED into one cloth + baked to a single glb (shared textures embed once).
    if args.parts:
        part_files = [os.path.abspath(p.strip()) for p in args.parts.split(",") if p.strip()]
    elif args.cloth:
        part_files = [os.path.abspath(args.cloth)]
    else:
        raise SystemExit("autofit_outfit: provide --cloth or --parts.")

    body, arm = load_body(args)
    cloth = _import_cloth(part_files)
    if cloth is None:
        raise SystemExit("autofit_outfit: could not import any cloth from %s." % part_files)
    if args.inflate > 0.0:
        inflate_cloth(cloth, args.inflate)
    baked_channels = []
    if args.no_morphs:
        _log("no-morphs: skinning the (already-conformed) cloth as-is, no blendshapes")
    elif args.fit_mode == "autofit":
        mod = bind_wrap(cloth, body)
        baked_channels = bake_blendshapes(cloth, body)
        remove_wrap(cloth, mod)
    else:
        _log("ships_morphs: using the cloth's authored shape keys as-is")
        baked_channels = list(CLOTH_CHANNELS)  # cloth ships its own morph-id shape keys
    transfer_weights(cloth, body, arm)
    downscale_textures(args.tex_size)
    export(cloth, arm, args.out_glb)
    write_tres(args, [_res_path(args.out_glb)], baked_channels)


if __name__ == "__main__":
    main()
