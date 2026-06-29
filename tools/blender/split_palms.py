"""split_palms.py — split the 5-in-a-row "Palm Trees.glb" into single, origin-centred palm GLBs.

Run headless from the repo root:
    /snap/bin/blender --background --python tools/blender/split_palms.py

The source ff27/assets/terrain/Palm Trees.glb holds FIVE palm trees laid out in a row, ~100–126 world
units from the GLB origin. ModelMeshBuilder.dress loads the WHOLE GLB and seats it at the scatter
instance's origin, so every palm rendered ~130 units away (in clusters of five) while the .tscn
collision + coconut overlay stayed at the real spot — the "invisible tree with collision / floating
coconuts" bug. This exports each tree on its own, RECENTRED so its base sits at the origin (Y=0) and it
is centred on X/Z, so a single palm seats exactly where it is scattered.

Outputs: ff27/assets/terrain/palm_tree_1.glb … palm_tree_5.glb. Re-import in Godot. Idempotent.
"""
import bpy, os
from mathutils import Vector

TERRAIN = os.path.normpath(os.path.join(os.path.dirname(__file__), "..", "..", "ff27", "assets", "terrain"))
SRC = os.path.join(TERRAIN, "Palm Trees.glb")

GLTF_EXPORT_FLAGS = dict(
	export_format="GLB", export_apply=False, export_yup=True, export_animations=False,
	export_cameras=False, export_lights=False, export_extras=False, use_selection=True,
)


def _only(obj):
	bpy.ops.object.select_all(action="DESELECT")
	obj.select_set(True)
	bpy.context.view_layer.objects.active = obj


def main():
	if not os.path.exists(SRC):
		print("SKIP missing", SRC)
		return
	bpy.ops.wm.read_factory_settings(use_empty=True)
	pre = set(bpy.data.objects)
	bpy.ops.import_scene.gltf(filepath=SRC)
	trees = [o for o in bpy.data.objects if o not in pre and o.type == "MESH"]
	n = 0
	for obj in trees:
		_only(obj)
		# Bake the node transform (the row layout), then recentre so the tree's base sits at the origin
		# and it is centred on X/Z — a single palm that seats exactly where it is scattered.
		bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
		bpy.ops.object.origin_set(type="ORIGIN_GEOMETRY", center="BOUNDS")
		# Blender is Z-up after the glTF import, so the palm's HEIGHT is Z. Centre the bbox origin on
		# X/Y and lift it half the height along Z, so the base lands at Z=0 (→ glTF Y=0 on export).
		obj.location = Vector((0.0, 0.0, obj.dimensions.z * 0.5))
		bpy.ops.object.transform_apply(location=True)
		n += 1
		out_path = os.path.join(TERRAIN, "palm_tree_%d.glb" % n)
		_only(obj)
		bpy.ops.export_scene.gltf(filepath=out_path, **GLTF_EXPORT_FLAGS)
		print("  OK   palm_tree_%d <- %s" % (n, obj.name))
	print("DONE (%d palms)" % n)


if __name__ == "__main__":
	main()
