#!/usr/bin/env python3
"""Run in Blender: --background -t 2 --python ... -- INPUT OUTPUT [glTF mesh name].

Join original source props before Godot instancing. Preserve leaf materials,
normals and UVs. A mesh name isolates one Poly Haven shrub silhouette.
"""
import sys
from pathlib import Path
import bpy

src, dest, *selected = sys.argv[sys.argv.index("--")+1:]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
meshes = [ob for ob in bpy.context.scene.objects if ob.type=="MESH"]
if selected:
    assert sum(ob.name==selected[0] for ob in meshes)==1
    for ob in meshes:
        if ob.name!=selected[0]:
            bpy.data.objects.remove(ob,do_unlink=True)
    meshes=[ob for ob in bpy.context.scene.objects if ob.type=="MESH"]
assert meshes
bpy.ops.object.select_all(action="DESELECT")
for ob in meshes:
    ob.select_set(True)
bpy.context.view_layer.objects.active=meshes[0]
bpy.ops.object.join()
obj=bpy.context.object
obj.name=Path(dest).stem
# Metric height is assigned by the runtime fitting bounds. Export one resource,
# not hundreds of transforms/nodes; fewer materials means fewer draw calls.
print(obj.name,len(obj.data.polygons),"source polygons;",len(obj.data.materials),"materials")
budget=1000 if Path(dest).stem.endswith("-far") else 7000
if len(obj.data.polygons)>budget:
    mod=obj.modifiers.new("Geometry budget","DECIMATE")
    mod.ratio=(budget-8.0)/len(obj.data.polygons)
    bpy.ops.object.modifier_apply(modifier=mod.name)
print(obj.name,len(obj.data.polygons),"retained polygons")
bpy.ops.export_scene.gltf(filepath=dest,export_format="GLB",use_selection=True,export_cameras=False,export_lights=False)
