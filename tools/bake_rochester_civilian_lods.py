"""Bake the CC0 Graphite four-door sedan into two occupied traffic LODs.

blender -b --factory-startup --python tools/bake_rochester_civilian_lods.py -- \
    GRAPHITE_FOUR_DOOR_SEDAN.glb OUTPUT.json
Then run tools/pack_rochester_traffic_lods.gd to build the compressed Godot scene.
"""
from collections import defaultdict
import hashlib
import json
import sys
from pathlib import Path

import bpy
import bmesh
from mathutils import Vector
from mathutils.bvhtree import BVHTree

SOURCE, OUTPUT = map(Path, sys.argv[sys.argv.index("--") + 1:])
SOURCE_SHA = "736f2fb92e8606db76714344d0c732ce1d033b74d9822b95da89c41e1c006308"
assert hashlib.sha256(SOURCE.read_bytes()).hexdigest() == SOURCE_SHA
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=str(SOURCE.resolve()))
OBJECTS = [x for x in bpy.context.scene.objects if x.type == "MESH"]
SLOTS = ("Paint", "Trim", "Glazing", "Lamps")
SCALE = (.96, 1.0, .884)
# Palette is the author's tiny constant-color textures interpreted as linear
# colors. The paint is white here for per-ID in-game paint selection.
SRGB = {"chrome": (205,215,222), "steel": (123,136,143),
        "rubber": (29,33,37), "interior": (54,60,65), "black": (23,28,33),
        "white": (225,229,230), "glass": (150,174,183)}
DROP = ("107 reused Valve", "107 reused Lug", "Rotor drill", "Brake caliper",
        "Brake rotor hat", "Ventilated brake rotor", "Siped tread",
        "Rear parking sensor", "Wiper arm")
FAR_KEEP = ("Watertight", "Crowned roof", "Surface integrated", "Flush pressed",
            "Flush roof", "Flat black B pillar", "Painted door glazing",
            "Painted rear glazing", "Formed painted rear bumper", "Aerodynamic mirror",
            "Rolled fender", "107 reused Sculpted", "107 reused Alloy", "Satin grille",
            "Grille shadow", "Flush swept", "Flush corner", "Raked laminated windshield",
            "Sloping rear glass", "Front side door glass", "Rear side door glass")
# These are per source part. In particular a full cabin shell or one wheel
# must not consume another wheel's or a pane's budget.
NEAR_CAP = {"Watertight": 5350, "Crowned roof": 1030, "Surface integrated": 270,
            "107 reused Sculpted": 400, "107 reused Alloy": 425, "Painted door": 100,
            "Formed painted rear bumper": 170, "Rolled fender": 220, "Grille inner": 92,
            "Door panel shut line": 100, "Recessed projector": 65, "Hood shut": 160,
            "Contoured seat": 84, "Steering rim": 200, "Wheelhouse inner": 115,
            "Front side door glass": 240, "Rear side door glass": 240,
            "Raked laminated windshield": 275, "Sloping rear glass": 250}
FAR_CAP = {"Watertight": 1160, "Crowned roof": 180, "Surface integrated": 54,
           "107 reused Sculpted": 98, "107 reused Alloy": 92, "Aerodynamic mirror": 25,
           "Formed painted rear bumper": 66, "Rolled fender": 38, "Painted rear": 66,
           "Raked laminated windshield": 58, "Sloping rear glass": 54,
           "Front side door glass": 55, "Rear side door glass": 55}
DRIVER_SEAT = Vector((-0.392,0.702,-0.410))


def linear(channel):
    c = channel/255.0
    return c/12.92 if c < .04045 else ((c+.055)/1.055)**2.4


def material(name):
    if name == "paint":
        return "Paint", (1.0,1.0,1.0)
    if name == "glass":
        return "Glazing", tuple(map(linear,SRGB[name]))
    if name == "redlens":
        return "Lamps", (.81,.015,.024)
    if name == "clearlens":
        return "Lamps", (.83,.91,1.0)
    return "Trim", tuple(map(linear,SRGB[name]))


def game(p, is_normal=False):
    if is_normal:
        return Vector((p.y/SCALE[0],p.z/SCALE[1],p.x/SCALE[2])).normalized()
    return Vector((p.y*SCALE[0],p.z*SCALE[1],p.x*SCALE[2]))


def reduced_geometry(obj, cap):
    # The input is already triangulated glTF with generator-provided curved
    # normals. Weld split export duplicates at tiny tolerance before local
    # decimation; keep all other components, material IDs and actual wheels.
    q = obj.copy()
    q.data = obj.data.copy()
    bpy.context.collection.objects.link(q)
    bmesh_model = bmesh.new()
    bmesh_model.from_mesh(q.data)
    bmesh.ops.remove_doubles(bmesh_model, verts=list(bmesh_model.verts), dist=.000012)
    bmesh_model.to_mesh(q.data)
    bmesh_model.free()
    for face in q.data.polygons:
        face.use_smooth = True
    if len(q.data.polygons) > cap:
        m = q.modifiers.new("Per part silhouette preserving LOD","DECIMATE")
        m.ratio = cap/len(q.data.polygons)
        m.use_collapse_triangulate=True
    return q


def bake(tier):
    out = {tier+s: {"vertices":[],"normals":[],"colors":[],"indices":[]} for s in SLOTS}
    seen = defaultdict(dict)
    for obj in OBJECTS:
        if obj.name.startswith(DROP):
            continue
        if tier=="Far" and not obj.name.startswith(FAR_KEEP):
            continue
        limits = NEAR_CAP if tier=="Near" else FAR_CAP
        # Put glazing core names before their seals: every independent pane
        # is authored, and no opaque displacement exists behind those panes.
        cap = next((limit for label,limit in limits.items() if obj.name.startswith(label)),
                   65 if tier=="Near" else 42)
        q = reduced_geometry(obj,cap)
        evaluated = q.evaluated_get(bpy.context.evaluated_depsgraph_get())
        mesh = evaluated.to_mesh()
        mesh.calc_loop_triangles()
        world = q.matrix_world
        normal_matrix = world.to_3x3().inverted().transposed()
        for face in mesh.loop_triangles:
            mat = q.material_slots[mesh.polygons[face.polygon_index].material_index].material.name.split(".")[0]
            name, color = material(mat)
            target, index = out[tier+name], seen[name]
            row = []
            for loop in face.loops:
                point = game(world@mesh.vertices[mesh.loops[loop].vertex_index].co)
                normal = game(normal_matrix@mesh.corner_normals[loop].vector,True)
                p,n = tuple(round(v,5) for v in point),tuple(round(v,5) for v in normal)
                key = p,n,color
                if key not in index:
                    index[key]=len(target["vertices"])//3
                    target["vertices"].extend(p)
                    target["normals"].extend(n)
                    target["colors"].extend(color)
                row.append(index[key])
            target["indices"].extend(reversed(row))
        evaluated.to_mesh_clear()
        orphan = q.data
        bpy.data.objects.remove(q,do_unlink=True)
        bpy.data.meshes.remove(orphan)
    return out


def test_glazing(data, tier):
    def make_bvh(names):
        vertices, polys = [],[]
        for name in names:
            part=data[tier+name]
            p,q=part["vertices"],part["indices"]
            index=len(vertices)
            vertices.extend(Vector(p[i:i+3]) for i in range(0,len(p),3))
            polys.extend([index+j for j in q[i:i+3]] for i in range(0,len(q),3))
        return BVHTree.FromPolygons(vertices,polys)
    glass = make_bvh(["Glazing"])
    opaque = make_bvh(["Paint","Trim"])
    # Assert the *baked* driver left/front visibility, both sides and
    # windscreen/rear lobes; merely assigning alpha to windows is not enough.
    rays = [((-.39,1.25,-.46),(0,0,-1)),((-.39,1.25,-.46),(-1,0,0)),
            ((.39,1.25,-.46),(1,0,0)),((0,1.25,0),(0,0,-1)),
            ((0,1.29,.10),(0,0,1))]
    for start,direction in rays:
        _p,_n,_i,g = glass.ray_cast(start,direction,5.0)
        _p,_n,_i,o = opaque.ray_cast(start,direction,5.0)
        assert g is not None and (o is None or o > g+.006), (tier,start,direction,g,o)
    _p,_n,_i,roof=opaque.ray_cast(DRIVER_SEAT+Vector((0,.18,0)),Vector((0,1,0)),3.0)
    # A real roof should clear the 0.630 m seated driver envelope.
    assert roof is not None and roof>.475, (tier,roof)
    print(tier,"baked glass sightlines:",len(rays),"head clearance:",round(roof+.18-.630,3))


result = {}
for tier in ("Near","Far"):
    lod = bake(tier)
    for label,part in lod.items():
        print(label,len(part["indices"])//3,"triangles")
    test_glazing(lod,tier)
    result.update(lod)
OUTPUT.write_text(json.dumps(result,separators=(",",":")))
