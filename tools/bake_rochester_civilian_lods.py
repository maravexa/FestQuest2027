"""Adapt the original CC0 Innerscene sedan for occupied Rochester traffic.

blender -b --factory-startup --python tools/bake_rochester_civilian_lods.py -- \
    INNERSCENE.glb SPECTRAL.glb OUTPUT.json
Then use the same Godot packer as the Spectral traffic asset.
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

SOURCE, INTERIOR, OUTPUT = map(Path, sys.argv[sys.argv.index("--") + 1:])
SOURCE_SHA = "187c9935c40f952837fe2d98200b390415e695196d7b1280c9ec3ebb1bf4961b"
INTERIOR_SHA = "8cbadfa633778381ac4d7c689636865ce110e1db1c41e2a2e4811624b4463d42"
assert hashlib.sha256(SOURCE.read_bytes()).hexdigest() == SOURCE_SHA
assert hashlib.sha256(INTERIOR.read_bytes()).hexdigest() == INTERIOR_SHA
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=str(SOURCE.resolve()))
outer_objects = list(bpy.context.scene.objects)
shell_obj = next(item for item in outer_objects if item.name == "Cab and roof")
slots = ("Paint", "Trim", "Glazing", "Lamps")
buckets = {slot: {"verts": [], "faces": [], "colors": []} for slot in slots}
SCALE = (0.955, 0.995, 0.886)
BUDGET = {"Near": (2600, 3550, 180, 360), "Far": (800, 900, 180, 125)}
COLORS = {"white": (0.64,0.67,0.72), "black": (0.075,0.085,0.096),
          "blue": (0.12,0.14,0.18), "chrome": (0.54,0.60,0.67),
          "steel": (0.32,0.35,0.41), "rubber": (0.056,0.059,0.063),
          "glass": (0.32,0.49,0.57), "lamp": (0.75,0.87,1.0), "tail": (1.0,0.071,0.035)}


def build_bvh(objects):
    verts, polys = [], []
    for obj in objects:
        insertion = len(verts)
        verts.extend(obj.matrix_world @ v.co for v in obj.data.vertices)
        polys.extend([insertion + i for i in poly.vertices] for poly in obj.data.polygons)
    return BVHTree.FromPolygons(verts, polys)


# The catalog glazing is an overlay, not an opening. Open its exact footprint
# in the paint loft; keep the roof, edges and real glass objects.
glass_objects = [item for item in outer_objects
                 if item.type == "MESH" and "glass" in [s.material.name for s in item.material_slots]]
# Preserve the authored closed upper roof band. The source roof loft has
# imported seams; an exact cut on the whole part can discard its cap.
roof = shell_obj.copy()
roof.data = shell_obj.data.copy()
roof.name = "Cab and roof retained cap"
bpy.context.collection.objects.link(roof)
outer_objects.append(roof)
bmroof = bmesh.new()
bmroof.from_mesh(roof.data)
zcut = roof.matrix_world.inverted() @ Vector((0,0,1.401))
up = (roof.matrix_world.to_3x3().transposed() @ Vector((0,0,1))).normalized()
bmesh.ops.bisect_plane(bmroof, geom=list(bmroof.verts)+list(bmroof.edges)+list(bmroof.faces),
                     dist=0.000001, plane_co=zcut, plane_no=up, clear_inner=True)
assert len(bmroof.faces)>40
bmroof.to_mesh(roof.data)
roof.data.update()
bmroof.free()

# Weld export seams so each Exact operation sees one closed car shell.
shell = bmesh.new()
shell.from_mesh(shell_obj.data)
bmesh.ops.remove_doubles(shell, verts=list(shell.verts), dist=0.000028)
bmesh.ops.recalc_face_normals(shell, faces=list(shell.faces))
shell.to_mesh(shell_obj.data)
shell_obj.data.update()
shell.free()

opened_panes = 0
for glass in glass_objects:
    if len(glass.data.vertices)<3:
        continue
    coords = [glass.matrix_world @ v.co for v in glass.data.vertices]
    largest = max(glass.data.polygons,key=lambda face:face.area)
    axis = (glass.matrix_world.to_3x3() @ largest.normal).normalized()
    if axis.length<0.5:
        continue
    # Convex hull of the actual pane footprint extruded on both sides.
    # Each original pane (including tapered front quarter panes) remains its own cut.
    bm = bmesh.new()
    for p in coords:
        bm.verts.new(p+axis*0.093)
        bm.verts.new(p-axis*0.093)
    bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=0.000034)
    if len(bm.verts)<4:
        bm.free()
        continue
    hull=bmesh.ops.convex_hull(bm,input=list(bm.verts),use_existing_faces=False)
    unused=[v for v in hull["geom_unused"] if isinstance(v,bmesh.types.BMVert)]
    if unused:
        bmesh.ops.delete(bm,geom=unused,context="VERTS")
    bmesh.ops.recalc_face_normals(bm,faces=list(bm.faces))
    cutter_mesh=bpy.data.meshes.new("GlassCut")
    bm.to_mesh(cutter_mesh)
    bm.free()
    cutter=bpy.data.objects.new("GlassCut",cutter_mesh)
    bpy.context.collection.objects.link(cutter)
    modifier=shell_obj.modifiers.new("Exact original glazing aperture","BOOLEAN")
    modifier.operation="DIFFERENCE"
    modifier.solver="EXACT"
    modifier.object=cutter
    modifier.use_hole_tolerant=True
    bpy.context.view_layer.objects.active=shell_obj
    bpy.ops.object.modifier_apply(modifier=modifier.name)
    bpy.data.objects.remove(cutter,do_unlink=True)
    opened_panes+=1
assert opened_panes>=10,"At least the source's six side and four windscreen pieces must be retained"
# The source is an opaque full loft, not a true frame. Rebuild the slender
# pillar blanks on the measured seams between the original glazing pieces.
# In source glTF coordinates +Z is forward; Blender's +Z is up.
def install_pillar(material, name, lower, upper, depth, width):
    def source_coord(p):
        return Vector((p[0],-p[2],p[1]))
    a,b = map(source_coord,(lower,upper))
    tangent=(b-a).normalized()
    outward=Vector((1 if a.x>0 else -1,0,0))
    outward=(outward-tangent*tangent.dot(outward)).normalized()
    along=tangent.cross(outward)
    ring=[(-.6,-1),(.6,-1),(1,-.55),(1,.55),(.6,1),(-.6,1),(-1,.55),(-1,-.55)]
    ring_positions=[p+outward*(u*depth)+along*(v*width) for p in (a,b) for u,v in ring]
    faces=[list(reversed(range(8))),list(range(8,16))]
    faces.extend((i,(i+1)%8,8+(i+1)%8,8+i) for i in range(8))
    part=bpy.data.meshes.new(name)
    part.from_pydata(ring_positions,[],faces)
    part.materials.append(material)
    normals=bmesh.new()
    normals.from_mesh(part)
    bmesh.ops.recalc_face_normals(normals,faces=list(normals.faces))
    normals.to_mesh(part)
    normals.free()
    obj=bpy.data.objects.new(name,part)
    bpy.context.collection.objects.link(obj)
    outer_objects.append(obj)


for side in (-1,1):
    for tag,start,end,depth,width in [
        ("A",(.758,.986,1.015),(.650,1.445,.707),.031,.061),
        ("B",(.716,.994,.101),(.652,1.437,.101),.034,.056),
        ("C",(.775,.986,-1.029),(.650,1.443,-.663),.040,.083),
    ]:
        a=(side*start[0],start[1],start[2])
        b=(side*end[0],end[1],end[2])
        install_pillar(roof.data.materials[0],f"Cab and roof {tag} pillar {side}",a,b,depth,width)

glass_index = build_bvh(glass_objects)

# Authoritative aperture check against the baked opaque cab in Blender space.
# Window centers must hit the actual glass, and no nearer opaque surface.
opaque = build_bvh([obj for obj in outer_objects if obj.name.startswith("Cab and roof")])
rays = [((.34, -0.35, 1.28), (0,-1,0)),
        ((.34, -0.35, 1.21), (1,0,0)),
        ((-.34,-0.35, 1.30),(-1,0,0)),
        ((0,0,1.25),(0,-1,0)),
        ((0,0,1.25),(0,1,0))]
for start, direction in rays:
    _point, _normal, _i, glass_d = glass_index.ray_cast(start, direction, 5.0)
    _point, _normal, _i, paint_d = opaque.ray_cast(start, direction, 5.0)
    assert glass_d is not None and (paint_d is None or paint_d > glass_d + .015), (start, direction, glass_d, paint_d)
print("Civilian apertures pass",len(rays),"front, side and rear glazing rays;",opened_panes,"exact cut pane volumes")


def collect(obj, is_interior=False):
    indexes = defaultdict(dict)
    for face in obj.data.polygons:
        mat = obj.material_slots[face.material_index].material.name
        if is_interior:
            if not mat.startswith(("Carbon Leather","Burgundy","Brushed Aluminum","Soft Touch")):
                continue
            slot = "Trim"
            color = ((0.21,0.15,0.13) if mat.startswith("Burgundy") else (0.095,0.105,0.115))
        elif mat == "glass":
            slot, color = "Glazing", COLORS[mat]
        elif mat in ("lamp","tail"):
            slot, color = "Lamps", COLORS[mat]
        elif obj.name.startswith(("Cab and roof","Coachwork lower body","Mirror shell")) and mat in ("white","blue"):
            slot, color = "Paint", (1.0,1.0,1.0)
        else:
            slot, color = "Trim", COLORS.get(mat,(0.18,0.20,0.22))
        b = buckets[slot]
        values = []
        for vertex in face.vertices:
            if vertex not in indexes[slot]:
                p = obj.matrix_world @ obj.data.vertices[vertex].co
                if is_interior:
                    # Insert the existing source seats/dash; no opaque black-box cabin.
                    p = Vector((-p.x * 1.16,-p.y*1.08,p.z + 0.35))
                indexes[slot][vertex] = len(b["verts"])
                b["verts"].append(p)
            values.append(indexes[slot][vertex])
        b["faces"].append(values)
        b["colors"].append(color)


for obj in outer_objects:
    if obj.type == "MESH":
        collect(obj)
bpy.ops.import_scene.gltf(filepath=str(INTERIOR.resolve()))
for obj in bpy.context.scene.objects:
    if obj not in outer_objects and obj.type=="MESH" and obj.name.startswith("Cabin"):
        collect(obj,True)


def bake(slot, name, limit):
    source = buckets[slot]
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(source["verts"], [], source["faces"])
    mesh.update()
    mats = {}
    colors = []
    for face, color in zip(mesh.polygons, source["colors"]):
        if color not in mats:
            mats[color] = len(colors)
            colors.append(color)
            mesh.materials.append(bpy.data.materials.new(name+"-palette-"+str(len(colors))))
        face.material_index = mats[color]
        face.use_smooth = slot in ("Paint","Trim")
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=0.000025)
    bmesh.ops.triangulate(bm, faces=list(bm.faces))
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name,mesh)
    bpy.context.collection.objects.link(obj)
    if len(mesh.polygons)>limit:
        decimate = obj.modifiers.new("Traffic geometry decimation","DECIMATE")
        decimate.ratio = limit / len(mesh.polygons)
        decimate.use_collapse_triangulate = True
    exported = obj.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh()
    exported.calc_loop_triangles()
    points, normals, rgb, indices, seen = [],[],[],[],{}
    for tri in exported.loop_triangles:
        row = []
        color = colors[exported.polygons[tri.polygon_index].material_index]
        for loop in tri.loops:
            p = exported.vertices[exported.loops[loop].vertex_index].co
            n = exported.corner_normals[loop].vector
            xyz = tuple(round(x,5) for x in (-p.x*SCALE[0],p.z*SCALE[1],p.y*SCALE[2]))
            normal = tuple(round(x,5) for x in Vector((-n.x/SCALE[0],n.z/SCALE[1],n.y/SCALE[2])).normalized())
            key = xyz,normal,color
            if key not in seen:
                seen[key] = len(points)//3
                points.extend(xyz)
                normals.extend(normal)
                rgb.extend(color)
            row.append(seen[key])
        indices.extend(reversed(row))
    print(name,len(indices)//3,"triangles",len(points)//3,"vertices")
    return {"vertices":points,"normals":normals,"colors":rgb,"indices":indices}


result = {tier + slot: bake(slot,tier+slot,limit) for tier, limits in BUDGET.items()
          for slot, limit in zip(slots,limits)}
OUTPUT.write_text(json.dumps(result,separators=(",",":")))
