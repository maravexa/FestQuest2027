#!/usr/bin/env python3
"""Blender 5.x: bake transparent CC0 vegetation views on CPU.

blender --background -t 2 --python tools/bake_rochester_tree_atlas.py -- TREE.glb scratch/
Pack the 8 cells (PNG files) in row order into a 4 × 2 atlas afterwards.
"""
import argparse
import math
import sys
from pathlib import Path
import bpy
from mathutils import Vector

cli = argparse.ArgumentParser(description=__doc__)
cli.add_argument("source")
cli.add_argument("output")
cli.add_argument("--size", type=int, choices=(192,384), default=384)
args = cli.parse_args(sys.argv[sys.argv.index("--")+1:])
src, output = args.source,args.output
root = Path(output)
root.mkdir(parents=True,exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
obj = [o for o in bpy.context.scene.objects if o.type=="MESH"]
bounds=[o.matrix_world@Vector(corner) for o in obj for corner in o.bound_box]
lo=Vector(map(min,zip(*bounds)));hi=Vector(map(max,zip(*bounds)))
center=(hi+lo)*0.5
radius=max((p-center).xy.length for p in bounds)
width=2.0*radius*1.04
height=(hi.z-lo.z)*1.04
print("FQ_TREE_BOUNDS",width/height,"height",height,"width",width,flush=True)
scene=bpy.context.scene
scene.render.engine="CYCLES"
scene.cycles.device="CPU"
scene.cycles.samples=8
scene.cycles.use_denoising=False
scene.cycles.max_bounces=2
scene.render.threads_mode="FIXED"
scene.render.threads=2
scene.render.resolution_x=args.size
scene.render.resolution_y=args.size
scene.render.pixel_aspect_x=width/height
scene.render.pixel_aspect_y=1.0
scene.render.resolution_percentage=100
scene.render.film_transparent=True
scene.render.image_settings.file_format="PNG"
scene.render.image_settings.color_mode="RGBA"
scene.view_settings.view_transform="Standard"
if scene.world is None:
    scene.world=bpy.data.worlds.new("Diffuse daylight")
scene.world.use_nodes=True
scene.world.node_tree.nodes.get("Background").inputs[0].default_value=(0.70,0.78,0.85,1.0)
scene.world.node_tree.nodes.get("Background").inputs[1].default_value=0.62
sun=bpy.data.lights.new("soft overhead","SUN")
sun.energy=0.92
sun.angle=math.radians(42)
lamp=bpy.data.objects.new("soft overhead",sun)
scene.collection.objects.link(lamp)
lamp.rotation_euler=Vector((-.15,.38,-1)).to_track_quat("-Z","Y").to_euler()
cam_data=bpy.data.cameras.new("Atlas camera")
cam_data.type="ORTHO"
cam_data.ortho_scale=max(width,height)
camera=bpy.data.objects.new("Atlas camera",cam_data)
scene.collection.objects.link(camera)
scene.camera=camera
for i in range(8):
    theta=i*math.tau/8
    camera.location=center+Vector((math.sin(theta),-math.cos(theta),0))*max(width,height)*2
    camera.rotation_euler=(center-camera.location).to_track_quat("-Z","Y").to_euler()
    scene.render.filepath=str(root/f"{i}.png")
    bpy.ops.render.render(write_still=True)
