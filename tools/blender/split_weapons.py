"""split_weapons.py — split the fantasy weapon GLBs into reusable weapon COMPONENTS.

Run headless from the repo root (after the gear is normalised by normalize_gear.py):
    /snap/bin/blender --background --python tools/blender/split_weapons.py

The Blacksmith assembles weapons from interchangeable components (handle / guard / blade / head /
bow / string). The source weapon GLBs under ff27/assets/gear/ are a SINGLE mesh, but the artist
authored one PRIMITIVE PER MATERIAL — and those materials happen to map cleanly onto the components:

    Sword  : DarkWood+LightWood = handle | DarkSteel = guard | Steel+LightSteel = blade
    Axe    : DarkWood+LightWood = handle | Steel+LightSteel = head
    Spear  : DarkWood+LightWood = handle | Steel+LightSteel = head
    Hammer : DarkWood+LightWood = handle | Steel+LightSteel = head
    Bow    : DarkWood+LightWood = bow    | White            = string

So the split is a pure SEPARATE-BY-MATERIAL + regroup — no geometry cutting. Each component is
exported KEEPING THE SOURCE WEAPON'S LOCAL COORDS (origin not recentred): placing every component of
a weapon at identity under one root reproduces the original weapon, so the assembled weapon's bounds
match the original and it mounts via the existing EquipmentData model_height fit. The component meshes
keep their imported materials (DarkWood / Steel / White / …), so ClothingDyer can recolour them by
material name into the wood / iron / gold / leather / shadow / hunter / imperial varieties at runtime
(see register_weapon_components.py for the dye presets).

Outputs: ff27/assets/gear/components/<component_id>.glb (one per geometry; varieties are dye-only).

There is no Blender in CI/dev (CLAUDE.md). This is the reproducible RECIPE; run it on a workstation
and commit the component GLBs. Idempotent: re-running overwrites the same outputs.
"""
import bpy, os

GEAR = os.path.normpath(os.path.join(os.path.dirname(__file__), "..", "..", "ff27", "assets", "gear"))
OUT = os.path.join(GEAR, "components")

# source GLB -> { component_id: [material base-names that make up that component] }
WEAPONS = {
	"Sword.glb": {
		"sword_handle": ["DarkWood", "LightWood"],
		"sword_guard": ["DarkSteel"],
		"sword_blade": ["Steel", "LightSteel"],
	},
	# Blade-only splits: dagger + knife blades are reused as single-handed blade options in the Blacksmith
	# (their handles/guards are not split — the single-blade handle set replaces them). Same Steel material
	# convention as the sword, so the assembler seats them through the same blade socket.
	"Dagger.glb": {
		"dagger_blade": ["Steel", "LightSteel"],
	},
	"Knife.glb": {
		"knife_blade": ["Steel", "LightSteel"],
	},
	"Axe Small.glb": {
		"axe_handle": ["DarkWood", "LightWood"],
		"axe_head": ["Steel", "LightSteel"],
	},
	"Spear.glb": {
		"spear_handle": ["DarkWood", "LightWood"],
		"spear_head": ["Steel", "LightSteel"],
	},
	"Doublesided Hammer.glb": {
		"hammer_handle": ["DarkWood", "LightWood"],
		"hammer_head": ["Steel", "LightSteel"],
	},
	"Wooden Bow.glb": {
		"bow": ["DarkWood", "LightWood"],
		"bowstring": ["White"],
	},
}

GLTF_EXPORT_FLAGS = dict(
	export_format="GLB", export_apply=False, export_yup=True, export_animations=False,
	export_cameras=False, export_lights=False, export_extras=False, use_selection=True,
)


def _base_name(name):
	"""Strip Blender's '.001' dedup suffix so 'Steel.002' matches the config's 'Steel'."""
	dot = name.rfind(".")
	if dot > 0 and name[dot + 1:].isdigit():
		return name[:dot]
	return name


def _import(path):
	pre = set(bpy.data.objects)
	bpy.ops.import_scene.gltf(filepath=path)
	return [o for o in bpy.data.objects if o not in pre and o.type == "MESH"]


def _separate_by_material(meshes):
	"""Split each source mesh into one object per material. Returns the resulting mesh objects."""
	bpy.ops.object.select_all(action="DESELECT")
	for o in meshes:
		o.select_set(True)
	bpy.context.view_layer.objects.active = meshes[0]
	bpy.ops.object.mode_set(mode="EDIT")
	bpy.ops.mesh.select_all(action="SELECT")
	bpy.ops.mesh.separate(type="MATERIAL")
	bpy.ops.object.mode_set(mode="OBJECT")
	return [o for o in bpy.data.objects if o.type == "MESH"]


def _material_of(obj):
	"""The (deduped) material name carried by a single-material separated object, or '' if none."""
	idxs = set(p.material_index for p in obj.data.polygons)
	if len(idxs) != 1:
		return ""  # not cleanly single-material — skip
	slot = obj.material_slots[list(idxs)[0]]
	return _base_name(slot.material.name) if slot.material else ""


def _export_group(objs, out_path):
	bpy.ops.object.select_all(action="DESELECT")
	for o in objs:
		o.select_set(True)
	bpy.context.view_layer.objects.active = objs[0]
	if len(objs) > 1:
		bpy.ops.object.join()  # merge multi-material components (e.g. handle = Dark+Light wood)
	bpy.ops.export_scene.gltf(filepath=out_path, **GLTF_EXPORT_FLAGS)


def main():
	os.makedirs(OUT, exist_ok=True)
	for glb, components in WEAPONS.items():
		src = os.path.join(GEAR, glb)
		if not os.path.exists(src):
			print("SKIP missing", glb)
			continue
		bpy.ops.wm.read_factory_settings(use_empty=True)
		meshes = _import(src)
		if not meshes:
			print("SKIP no mesh", glb)
			continue
		parts = _separate_by_material(meshes)
		by_mat = {}
		for o in parts:
			mat = _material_of(o)
			if mat:
				by_mat.setdefault(mat, []).append(o)
		for comp_id, mats in components.items():
			group = []
			for m in mats:
				group.extend(by_mat.get(m, []))
			if not group:
				print("  MISS %-16s wanted %s (have %s)" % (comp_id, mats, sorted(by_mat.keys())))
				continue
			out_path = os.path.join(OUT, comp_id + ".glb")
			_export_group(group, out_path)
			print("  OK   %-16s <- %-22s mats=%s" % (comp_id, glb, mats))
	print("DONE")


if __name__ == "__main__":
	main()
