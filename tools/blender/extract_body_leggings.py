#!/usr/bin/env python3
"""extract_body_leggings.py — derive skintight LEGGINGS variants from the body's own leg geometry.

A legging is the body's leg surface, carved out and pushed ~2 mm along its normals so it sits just outside
the skin. Because it IS the body geometry, it carries the body's exact skin weights AND morph shape keys —
so it fits every character perfectly and CANNOT clip (it's the body + epsilon, in every morph state). It
becomes an ordinary conforming OutfitItem (SHIPS_MORPHS), so it dyes (Clothing Editor) and thickens
(inflate_baked_glb.py) like any other garment.

This bakes a MATRIX of variants by two cuts on the vertical (Z) axis:
  * RISE  = the TOP cut (waistband height): thigh-high / low-rise / high-waist.
  * LENGTH = the BOTTOM cut (hem): footed / ankle / capri / shorts.
Cut heights come from the rig's bone landmarks (hip, knee, ankle, …). A vertex is kept when it is in the
leg column — region.legs/feet, plus region.torso BELOW the rise height (the pelvis ring that joins the two
legs into a waistband; a thigh-high sits below the pelvis so it stays two separate tubes) — and within the
[bottom_z, top_z] band, excluding arms/hands.

Input: tools/blender/body_v1_morphed.blend (the body carrying body.*/face.* shape keys + region.* groups).
Output (per variant): shared/data/outfits/items/<id>.glb + .tres (OutfitItem) and shared/data/outfits/<id>.tres
(OutfitDefinition). Pure recipe — run on a workstation, commit the glbs + tres (no Blender in CI; see CLAUDE.md).

USAGE
    blender --background --python tools/blender/extract_body_leggings.py -- \
        --blend tools/blender/body_v1_morphed.blend [--only lowrise_ankle,highwaist_full] [--offset 0.002]
"""
import argparse
import os
import sys

import bmesh
import bpy
from mathutils import Vector

REGION_GROUPS = ("region.legs", "region.feet", "region.torso", "region.arms", "region.hands")
ITEMS_DIR = "shared/data/outfits/items"
DEFS_DIR = "shared/data/outfits"
PRUNE_M = 0.002                     # drop a shape key that moves the kept verts < 2 mm (imperceptible).
                                    # Kept < the default offset so a dropped morph can't poke the body
                                    # through the legging (the body always stays inside the offset shell).
DEFAULT_COLOR = (0.16, 0.16, 0.18)  # heather grey "Main" — dye it in the Clothing Editor

# Rise = top cut. (id, display, top_z). Heights are bone-landmark Z (body is Z-up, ~1.81 m tall):
#   hip≈0.95 (pelvis/thigh head), waist≈1.05 (spine_01), mid-thigh≈0.76.
RISES = [
    ("thighhigh", "Thigh-High", 0.76),
    ("lowrise", "Low-Rise", 0.95),
    ("highwaist", "High-Waist", 1.05),
]
# Length = bottom cut. (id, display, bottom_z): floor≈0 / ankle≈0.086 / mid-calf≈0.31 / mid-thigh≈0.76.
LENGTHS = [
    ("full", "Footed", -0.05),
    ("ankle", "Ankle", 0.086),
    ("capri", "Capri", 0.31),
    ("short", "Shorts", 0.76),
]
MIN_BAND = 0.12   # skip a rise×length combo whose band is shorter than this (top must clear bottom)

GLTF_FLAGS = dict(
    export_format="GLB", export_apply=False, export_morph=True, export_morph_normal=True,
    export_morph_tangent=False, export_skins=True, export_yup=True, export_animations=False,
    export_cameras=False, export_lights=False, export_extras=True,
    export_vertex_color="NONE", use_selection=True,
)


def _log(m):
    print("[extract_leggings] %s" % m)


def _find(kind):
    for o in bpy.data.objects:
        if o.type == kind:
            return o
    return None


def _group_sets(body):
    """{group_name: set(vertex indices with weight > 0.5)} for the region groups present."""
    idx = {g.name: g.index for g in body.vertex_groups}
    out = {name: set() for name in REGION_GROUPS}
    for v in body.data.vertices:
        for g in v.groups:
            for name in REGION_GROUPS:
                if name in idx and g.group == idx[name] and g.weight > 0.5:
                    out[name].add(v.index)
    return out


def _keep_vertices(body, groups, top_z, bottom_z):
    """Indices in the leg column within [bottom_z, top_z]: legs/feet, plus torso below the rise (the
    waistband ring), never arms/hands."""
    legs, feet = groups["region.legs"], groups["region.feet"]
    torso, arms, hands = groups["region.torso"], groups["region.arms"], groups["region.hands"]
    keep = set()
    for v in body.data.vertices:
        z = v.co.z
        if z < bottom_z or z > top_z:
            continue
        i = v.index
        if i in arms or i in hands:
            continue
        in_column = (i in legs) or (i in feet) or (i in torso and z <= top_z)
        if in_column:
            keep.add(i)
    return keep


def _carve(body, keep, name):
    """Duplicate the body and delete every face NOT mostly in `keep` (≥2 of 3 verts), then loose verts.
    bmesh preserves the per-vertex shape keys + weights of the survivors."""
    dup = body.copy()
    dup.data = body.data.copy()
    dup.name = name
    dup.data.name = name   # the glTF mesh takes the data-block name
    bpy.context.collection.objects.link(dup)
    bm = bmesh.new()
    bm.from_mesh(dup.data)
    bm.verts.ensure_lookup_table()
    drop = [f for f in bm.faces if sum(1 for v in f.verts if v.index in keep) < 2]
    bmesh.ops.delete(bm, geom=drop, context="FACES")
    loose = [v for v in bm.verts if not v.link_faces]
    bmesh.ops.delete(bm, geom=loose, context="VERTS")
    bm.to_mesh(dup.data)
    bm.free()
    return dup


def _prune_shapes(obj):
    """Remove shape keys whose max displacement over the carved verts is < PRUNE_M. Returns kept body.*
    morph names (Basis excluded)."""
    me = obj.data
    sk = me.shape_keys
    kept = []
    if sk is None:
        return kept
    basis = sk.key_blocks[0]
    for kb in list(sk.key_blocks):
        if kb == basis:
            continue
        max_d = 0.0
        for i in range(len(kb.data)):
            d = (kb.data[i].co - basis.data[i].co).length
            if d > max_d:
                max_d = d
        if max_d < PRUNE_M:
            obj.shape_key_remove(kb)
        else:
            kept.append(kb.name)
    return kept


def _offset_along_normals(obj, dist):
    """Push the carved surface `dist` out along basis normals — applied to the mesh + EVERY shape key by the
    same per-vertex vector, so the offset holds in all morph states and the morph deltas are unchanged."""
    me = obj.data
    me.update()
    normals = [v.normal.copy() for v in me.vertices]
    offs = [n * dist for n in normals]
    if me.shape_keys is not None:
        for kb in me.shape_keys.key_blocks:
            for i, o in enumerate(offs):
                kb.data[i].co = kb.data[i].co + o
    for i, o in enumerate(offs):
        me.vertices[i].co = me.vertices[i].co + o


def _set_material(obj, color):
    me = obj.data
    me.materials.clear()
    # Reuse ONE shared "Main" material across all variants in this session, so Blender doesn't auto-suffix
    # it to "Main.001" etc. (ClothingDyer maps the "Main" surface to the MAIN dye role).
    mat = bpy.data.materials.get("Main")
    if mat is not None:
        me.materials.append(mat)
        return
    mat = bpy.data.materials.new("Main")
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf is not None:
        bsdf.inputs["Base Color"].default_value = (color[0], color[1], color[2], 1.0)
        bsdf.inputs["Roughness"].default_value = 0.85
        if "Metallic" in bsdf.inputs:
            bsdf.inputs["Metallic"].default_value = 0.0
    me.materials.append(mat)


def _export(obj, arm, out_glb):
    out_abs = os.path.abspath(out_glb)
    os.makedirs(os.path.dirname(out_abs), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    arm.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.export_scene.gltf(filepath=out_abs, **GLTF_FLAGS)


def _write_tres(item_id, name, desc, channels):
    chan = ", ".join('&"body.%s"' % c for c in channels)
    item = (
        '[gd_resource type="Resource" script_class="OutfitItem" load_steps=2 format=3]\n\n'
        '[ext_resource type="Script" path="res://plugin_api/character/outfit_item.gd" id="1"]\n\n'
        '[resource]\n'
        'script = ExtResource("1")\n'
        'schema_version = 3\n'
        'id = &"%s"\n'
        'display_name = "%s"\n'
        'target_body_version = &"body_v1"\n'
        'occupied_slots = Array[StringName]([&"legs"])\n'
        'hide_mask = 0\n'
        'skin_offset = -1.0\n'
        'fit_mode = 0\n'
        'driven_channels = Array[StringName]([%s])\n'
        'rigid_attach_bones = Array[StringName]([])\n'
        'mesh_paths = Array[String](["res://%s/%s.glb"])\n'
        'material_maps = {}\n'
        'fit_scale = 1.0\n'
    ) % (item_id, name, chan, ITEMS_DIR, item_id)
    defn = (
        '[gd_resource type="Resource" script_class="OutfitDefinition" load_steps=2 format=3]\n\n'
        '[ext_resource type="Script" path="res://shared/types/outfit_definition.gd" id="1"]\n\n'
        '[resource]\n'
        'script = ExtResource("1")\n'
        'id = &"%s"\n'
        'display_name = "%s"\n'
        'description = "%s"\n'
        'slot = 7\n'
        'parts = Array[String](["res://%s/%s.glb"])\n'
        'hides = 0\n'
        'fit_scale = 1.0\n'
        'fit_offset = Vector3(0, 0, 0)\n'
        'neck_clip_offset = 0.0\n'
    ) % (item_id, name, desc, ITEMS_DIR, item_id)
    with open(os.path.abspath("%s/%s.tres" % (ITEMS_DIR, item_id)), "w") as f:
        f.write(item)
    with open(os.path.abspath("%s/%s.tres" % (DEFS_DIR, item_id)), "w") as f:
        f.write(defn)


def _bake(body, arm, groups, rise, length, offset):
    rise_id, rise_disp, top_z = rise
    len_id, len_disp, bottom_z = length
    item_id = "leggings_%s_%s" % (rise_id, len_id)
    name = "Leggings — %s %s" % (rise_disp, len_disp)
    keep = _keep_vertices(body, groups, top_z, bottom_z)
    if len(keep) < 50:
        _log("SKIP %s — only %d verts in band" % (item_id, len(keep)))
        return None
    dup = _carve(body, keep, item_id)
    channels = _prune_shapes(dup)
    _offset_along_normals(dup, offset)
    _set_material(dup, DEFAULT_COLOR)
    _export(dup, arm, "%s/%s.glb" % (ITEMS_DIR, item_id))
    _write_tres(item_id, name, "Skintight %s %s leggings, derived from the body." % (rise_disp.lower(), len_disp.lower()), channels)
    verts = len(dup.data.vertices)
    bpy.data.objects.remove(dup, do_unlink=True)
    _log("baked %-26s verts=%d morphs=%d" % (item_id, verts, len(channels)))
    return item_id


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser()
    ap.add_argument("--blend", default="tools/blender/body_v1_morphed.blend")
    ap.add_argument("--offset", type=float, default=0.003)
    ap.add_argument("--only", default="", help="comma list of <rise>_<length> ids to bake (default: all valid)")
    args = ap.parse_args(argv)

    bpy.ops.wm.open_mainfile(filepath=os.path.abspath(args.blend))
    body, arm = _find("MESH"), _find("ARMATURE")
    if body is None or arm is None:
        raise SystemExit("extract_leggings: blend needs a body mesh + armature")
    groups = _group_sets(body)
    only = set(s.strip() for s in args.only.split(",") if s.strip())

    baked = []
    for rise in RISES:
        for length in LENGTHS:
            combo = "%s_%s" % (rise[0], length[0])
            if only and combo not in only:
                continue
            if rise[2] - length[2] < MIN_BAND:   # top must clear bottom
                continue
            r = _bake(body, arm, groups, rise, length, args.offset)
            if r:
                baked.append(r)
    _log("DONE — %d variants: %s" % (len(baked), ", ".join(baked)))


if __name__ == "__main__":
    main()
