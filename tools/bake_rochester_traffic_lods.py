"""Offline Blender bake from FestQuest's pinned CC0 Spectral GT RS.

blender -b --factory-startup --python tools/bake_rochester_traffic_lods.py -- SOURCE.glb /tmp/spectral-traffic.json
Use tools/pack_rochester_traffic_lods.gd to package the resulting mesh arrays.
"""
from collections import defaultdict
import json
import sys
from pathlib import Path

import bpy
import bmesh
from mathutils import Vector

SRC, OUT = map(Path, sys.argv[sys.argv.index("--") + 1:])
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=str(SRC.resolve()))
SOURCE_SCALE = (1.09, 1.12, 1.16)
BUCKETS = ("Paint", "Trim", "Glazing", "Lamps")
SOURCES = {slot: {"verts": [], "faces": [], "colors": [], "smooth": []} for slot in BUCKETS}
COLORS = {
    "Machined Chrome": (0.62, 0.65, 0.70), "Midnight Blue": (0.08, 0.095, 0.125),
    "Carbon Fiber": (0.092, 0.11, 0.125), "Soft Touch": (0.105, 0.112, 0.12),
    "Headlamp White": (0.74, 0.89, 1.0), "Ice Blue Emission": (0.59, 0.78, 1.0),
    "Tail Lamp Red": (1.0, 0.080, 0.044), "Indicator Amber": (1.0, 0.45, 0.035),
    "Carbon Leather": (0.125, 0.14, 0.16), "Burgundy": (0.25, 0.082, 0.10),
    "Brushed Aluminum": (0.53, 0.57, 0.61), "Performance Rubber": (0.075, 0.082, 0.09),
    "Tire Sidewall": (0.22, 0.24, 0.27), "Caliper Red": (0.68, 0.12, 0.077),
}
LAMPS = ("Headlamp White", "Ice Blue Emission", "Tail Lamp Red", "Indicator Amber")
# Identity source units are metres; adjust to the existing 1.72 x 4.13 body footprint.
BUDGETS = {"Near": {"Paint": 4900, "Trim": 4650, "Glazing": 100, "Lamps": 520},
           "Far": {"Paint": 880, "Trim": 660, "Glazing": 100, "Lamps": 225}}


def rounded(values):
    return [round(float(x), 5) for x in values]


for obj in bpy.context.scene.objects:
    if obj.type != "MESH":
        continue
    mesh = obj.data
    used = defaultdict(dict)
    for poly in mesh.polygons:
        material = obj.material_slots[poly.material_index].material.name
        if obj.name.startswith("Glazing"):
            key = "Glazing"
        elif material.startswith("Spectral Blue"):
            key = "Paint"
        elif material.startswith(LAMPS) and not obj.name.startswith(("Cabin", "Door")):
            key = "Lamps"
        else:
            key = "Trim"
        if obj.name.startswith("Cabin") and not material.startswith(("Carbon Leather","Burgundy","Brushed Aluminum","Soft Touch")):
            continue  # Leave usable seats/dash, skip instrumentation behind traffic glass.
        color = ((1.0,1.0,1.0) if key == "Paint" else
                 next((v for prefix,v in COLORS.items() if material.startswith(prefix)), (0.20,0.22,0.24)))
        out = SOURCES[key]
        indexes = used[key]
        face = []
        for i in poly.vertices:
            if i not in indexes:
                indexes[i] = len(out["verts"])
                out["verts"].append(obj.matrix_world @ mesh.vertices[i].co)
            face.append(indexes[i])
        out["faces"].append(face)
        out["colors"].append(color)
        out["smooth"].append(key != "Lamps")


def bake(key, label, budget):
    data = SOURCES[key]
    name = label + key
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(data["verts"], [], data["faces"])
    mesh.update()
    index = {}
    colors = []
    for face, color, smooth in zip(mesh.polygons, data["colors"], data["smooth"]):
        if color not in index:
            index[color] = len(colors)
            colors.append(color)
            mesh.materials.append(bpy.data.materials.new(f"{name}.{len(colors)}"))
        face.material_index = index[color]
        face.use_smooth = smooth
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=0.00004)
    bmesh.ops.triangulate(bm, faces=list(bm.faces))
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    if len(mesh.polygons) > budget:
        mod = obj.modifiers.new("Traffic geometric decimation", "DECIMATE")
        mod.decimate_type = "COLLAPSE"
        mod.ratio = budget / len(mesh.polygons)
        mod.use_collapse_triangulate = True
    out_mesh = obj.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh()
    out_mesh.calc_loop_triangles()
    vertices, normals, rgb, indices, memo = [], [], [], [], {}
    for tri in out_mesh.loop_triangles:
        color = colors[out_mesh.polygons[tri.polygon_index].material_index]
        tri_indices = []
        for loop_i in tri.loops:
            vert = out_mesh.vertices[out_mesh.loops[loop_i].vertex_index].co
            normal = out_mesh.corner_normals[loop_i].vector
            p = rounded((vert.x * SOURCE_SCALE[0], (vert.z + 0.18) * SOURCE_SCALE[1], -vert.y * SOURCE_SCALE[2]))
            n = rounded(Vector((normal.x / SOURCE_SCALE[0], normal.z / SOURCE_SCALE[1], -normal.y / SOURCE_SCALE[2])).normalized())
            sig = (tuple(p), tuple(n), color)
            if sig not in memo:
                memo[sig] = len(vertices) // 3
                vertices.extend(p)
                normals.extend(n)
                rgb.extend(color)
            tri_indices.append(memo[sig])
        indices.extend(reversed(tri_indices))  # Godot front faces wind clockwise.
    print(name, f"{len(indices)//3} triangles, {len(vertices)//3} vertices")
    return {"vertices": vertices, "normals": normals, "colors": rgb, "indices": indices}


result = {tier + slot: bake(slot, tier, budget[slot])
          for tier, budget in BUDGETS.items() for slot in BUCKETS}
OUT.write_text(json.dumps(result, separators=(",", ":")))
