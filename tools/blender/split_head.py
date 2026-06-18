#!/usr/bin/env python3
"""split_head.py — reproducible headless split of the base body into body_v1 (neck-down) + face_v1 (head).

The head becomes its own mesh so faces can be authored, swapped, and morphed independently of the body
(character Phase 3). The two meshes meet at the frozen neck_seam_v1 ring: a SHARED loop of vertices with
identical positions + UVs + normals on both sides, so the join is seamless with NO runtime cut and no
per-frame cost. Continuity is therefore baked here, once.

Input: the prepared base body (`tools/blender/export_body_v1.py`'s base) — a single mesh carrying the
body.* + face.* shape keys and the `region.<name>` vertex groups. The split is taken along the boundary
between the `region.head` vertices and the rest (which is the neck/head line), so the seam is topology-
following, not a flat plane cut.

Outputs (deterministic):
  * shared/3d/bodies/body_v1.glb   — neck-DOWN body (head faces removed), keeps body.* shape keys + region tags.
  * shared/3d/bodies/face_v1.glb   — the head (head faces + the seam ring), keeps face.* shape keys.
  * plugin_api/character/snapshots/neck_seam_v1.json — the ordered seam ring (positions + UVs): the contract.

Because both meshes are carved from ONE source, the shared ring vertices are bit-identical (position, UV,
normal) on both — that is what makes the seam invisible. A head and a body mix freely as long as both target
body_v1 / face_v1 / skeleton_v1 / neck_seam_v1 (NeckSeam.rings_match validates a modded head's ring).

────────────────────────────────────────────────────────────────────────────────
REQUIRED VERSIONS
  * Blender 4.2 LTS. MPFB2 not required (operates on the already-built base). Uses bmesh + the glTF exporter.

USAGE
  blender --background --python tools/blender/split_head.py -- \
      --base path/to/body_v1_base.blend \
      --out-body  shared/3d/bodies/body_v1.glb \
      --out-head  shared/3d/bodies/face_v1.glb \
      --out-seam  plugin_api/character/snapshots/neck_seam_v1.json

There is no Blender in CI/dev (CLAUDE.md). This is the reproducible RECIPE; run it on a workstation and
commit the two glbs + the seam json.
────────────────────────────────────────────────────────────────────────────────
"""

import argparse
import json
import os
import sys

try:
    import bpy
    import bmesh
    from mathutils import Vector
except ImportError:
    bpy = None

# The region vertex group whose vertices define the HEAD (baked by export_body_v1.py).
HEAD_REGION_GROUP = "region.head"

# face.* / body.* blendshape names (must match MorphRegistry); used to keep the right shapes on each half.
FACE_SHAPES = [
    "brow_height", "brow_width", "eye_size", "eye_spacing", "cheek_fullness",
    "nose_length", "nose_width", "jaw_width", "chin_length", "mouth_width", "lip_fullness",
]
BODY_SHAPES = [
    "gender", "shoulder_width", "chest", "bust", "hips", "waist", "weight", "muscle", "belly",
]

GLTF_EXPORT_FLAGS = dict(
    export_format="GLB", export_apply=False, export_morph=True, export_morph_normal=True,
    export_morph_tangent=False, export_skins=True, export_yup=True, export_animations=False,
    export_cameras=False, export_lights=False, export_extras=False,
    export_vertex_color="ACTIVE", use_selection=True,
)


def _log(msg):
    print("[split_head] %s" % msg)


def parse_args(argv):
    argv = argv[argv.index("--") + 1:] if "--" in argv else []
    p = argparse.ArgumentParser(description="Split the base body into neck-down body + head.")
    p.add_argument("--base", required="--print-contract" not in argv)
    p.add_argument("--out-body", default="shared/3d/bodies/body_v1.glb")
    p.add_argument("--out-head", default="shared/3d/bodies/face_v1.glb")
    p.add_argument("--out-seam", default="plugin_api/character/snapshots/neck_seam_v1.json")
    p.add_argument("--print-contract", action="store_true")
    return p.parse_args(argv)


# ── Blender-side ──────────────────────────────────────────────────────────────────────────────────────

def load_base(path):
    bpy.ops.wm.open_mainfile(filepath=os.path.abspath(path))
    body = _find_body_mesh()
    arm = _find_armature()
    if body is None or arm is None:
        raise SystemExit("split_head: base must contain the body mesh + armature.")
    if body.vertex_groups.get(HEAD_REGION_GROUP) is None:
        raise SystemExit("split_head: base mesh has no '%s' group (run export_body_v1 first)." % HEAD_REGION_GROUP)
    return body, arm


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


def head_vertex_set(body):
    """The set of vertex indices belonging to the head (region.head weight > 0.5)."""
    gi = body.vertex_groups[HEAD_REGION_GROUP].index
    head = set()
    for v in body.data.vertices:
        for g in v.groups:
            if g.group == gi and g.weight > 0.5:
                head.add(v.index)
    return head


def seam_ring(body, head_verts):
    """The ordered seam loop: head vertices that share an edge with a non-head vertex (the head/body
    boundary), ordered by walking edge-adjacency for a stable, same-winding ring on both halves."""
    me = body.data
    boundary = set()
    adj = {}
    for e in me.edges:
        a, b = e.vertices[0], e.vertices[1]
        if (a in head_verts) != (b in head_verts):
            ring_v = a if a in head_verts else b
            boundary.add(ring_v)
    # Build adjacency among boundary verts (edges of the base that connect two boundary verts).
    for e in me.edges:
        a, b = e.vertices[0], e.vertices[1]
        if a in boundary and b in boundary:
            adj.setdefault(a, []).append(b)
            adj.setdefault(b, []).append(a)
    # Walk the loop from the lowest index for determinism.
    if not boundary:
        return []
    start = min(boundary)
    ordered = [start]
    seen = {start}
    cur = start
    while True:
        nxts = [n for n in sorted(adj.get(cur, [])) if n not in seen]
        if not nxts:
            break
        cur = nxts[0]
        ordered.append(cur)
        seen.add(cur)
    return ordered


def make_half(body, keep_head_side, name):
    """Duplicates `body` and deletes the faces NOT on the requested side, by majority vote: a triangle is
    head-side when ≥2 of its verts are head verts. The seam ring verts are shared by both halves (identical
    position/UV/normal), so the join is watertight. Returns the new object."""
    head_verts = head_vertex_set(body)
    dup = body.copy()
    dup.data = body.data.copy()
    dup.name = name
    bpy.context.collection.objects.link(dup)

    bm = bmesh.new()
    bm.from_mesh(dup.data)
    bm.verts.ensure_lookup_table()
    to_delete = []
    for f in bm.faces:
        head_count = sum(1 for v in f.verts if v.index in head_verts)
        is_head_face = head_count >= 2
        if is_head_face != keep_head_side:
            to_delete.append(f)
    bmesh.ops.delete(bm, geom=to_delete, context="FACES")
    # Drop now-orphaned verts so each half is clean (the shared ring verts stay — they're still used).
    loose = [v for v in bm.verts if not v.link_faces]
    bmesh.ops.delete(bm, geom=loose, context="VERTS")
    bm.to_mesh(dup.data)
    bm.free()
    return dup


def keep_shapes(obj, keep_names):
    """Removes shape keys NOT in `keep_names` (plus always keeps 'Basis'), so the head carries only face.*
    and the body only body.*."""
    if obj.data.shape_keys is None:
        return
    keep = set(keep_names) | {"Basis"}
    for kb in list(obj.data.shape_keys.key_blocks):
        if kb.name not in keep:
            obj.shape_key_remove(kb)


def export(obj, arm, out_path):
    out_abs = os.path.abspath(out_path)
    os.makedirs(os.path.dirname(out_abs), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    arm.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.export_scene.gltf(filepath=out_abs, **GLTF_EXPORT_FLAGS)
    _log("wrote %s" % out_abs)


def write_seam(body, ring, out_path):
    """Emits the neck_seam_v1 contract: the ordered ring vertex positions + UVs (from the base, so both
    halves share them exactly)."""
    me = body.data
    uv_layer = me.uv_layers.active
    # Map vert index → a UV (first loop referencing it). UVs are per-loop in Blender.
    vert_uv = {}
    if uv_layer is not None:
        for poly in me.polygons:
            for li in poly.loop_indices:
                vi = me.loops[li].vertex_index
                if vi not in vert_uv:
                    uv = uv_layer.data[li].uv
                    vert_uv[vi] = [round(uv.x, 6), round(uv.y, 6)]
    positions = []
    uvs = []
    for vi in ring:
        co = me.vertices[vi].co
        positions.append([round(co.x, 6), round(co.y, 6), round(co.z, 6)])
        uvs.append(vert_uv.get(vi, [0.0, 0.0]))
    data = {
        "_comment": "neck_seam_v1 contract — the shared head/body weld ring. Emitted by split_head.py.",
        "version": 1,
        "seam_bone": "Neck",
        "positions": positions,
        "uvs": uvs,
    }
    out_abs = os.path.abspath(out_path)
    os.makedirs(os.path.dirname(out_abs), exist_ok=True)
    with open(out_abs, "w") as f:
        json.dump(data, f, indent="\t")
    _log("wrote %s (%d ring verts)" % (out_abs, len(ring)))


def main():
    args = parse_args(sys.argv)
    if args.print_contract:
        print("face shapes kept on head:", ", ".join(sorted(FACE_SHAPES)))
        print("body shapes kept on body:", ", ".join(sorted(BODY_SHAPES)))
        return
    if bpy is None:
        raise SystemExit("split_head: run inside Blender (bpy not importable).")
    body, arm = load_base(args.base)
    ring = seam_ring(body, head_vertex_set(body))
    if not ring:
        raise SystemExit("split_head: found no seam ring — is region.head tagged?")
    write_seam(body, ring, args.out_seam)

    head = make_half(body, keep_head_side=True, name="face_v1")
    keep_shapes(head, FACE_SHAPES)
    export(head, arm, args.out_head)

    neck_down = make_half(body, keep_head_side=False, name="body_v1")
    keep_shapes(neck_down, BODY_SHAPES)
    export(neck_down, arm, args.out_body)


if __name__ == "__main__":
    main()
