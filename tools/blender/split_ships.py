"""split_ships.py — split the three Empire Icon ship GLBs into hull-only + standalone sail GLBs.

Run headless from the repo root:
    /snap/bin/blender --background --python tools/blender/split_ships.py

The ShipAssembler builds a ship from a hull GLB + interchangeable rigging parts seated on the hull's
sockets. The source ship GLBs carry the cloth SAILS as their own nodes, separate from the hull (which
includes the masts/poles). So the split lets us (a) ship a hull WITHOUT baked sails — no more doubled
rigging when the assembler also adds sail parts — and (b) reuse each artist sail as a premium,
purchasable sail part on the hull's sail sockets.

For each ship we export:
  • hull_<id>.glb  — every node EXCEPT the sail cloth (hull body + masts + rudder), KEEPING the source
                     coordinates (origin not recentred) so the hull fits exactly as the original did.
  • sail_<id>.glb  — each sail cloth, RECENTRED to its own origin (so a normalised hull socket places
                     it cleanly; the Ship Builder's Sockets tab dials it onto the mast).
The sail meshes keep their imported materials (Sail / Fabric / White / Red …) so ClothingDyer can
recolour them by the blueprint's sail colour at runtime, exactly like the procedural sail.

Outputs next to the originals: empire_icon/assets/. There is no Blender in CI/dev — run this on a
workstation, commit the GLBs, then re-import them in Godot. Idempotent: re-running overwrites.
"""
import bpy, os

ASSETS = os.path.normpath(os.path.join(os.path.dirname(__file__), "..", "..", "empire_icon", "assets"))

# source GLB -> { "hull": out-id, "sails": { source-node-base-name: out-id } }
SHIPS = {
	"Light Boat.glb": {
		"hull": "hull_light_boat",
		"sails": {"Sail": "sail_light_boat"},
	},
	"Transport Ship.glb": {
		"hull": "hull_transport",
		"sails": {"Sail": "sail_transport"},
	},
	"War Ship.glb": {
		"hull": "hull_war_ship",
		"sails": {"Front Sail": "sail_warship_front", "MidleSail": "sail_warship_mid", "BackSail": "sail_warship_back"},
	},
}

GLTF_EXPORT_FLAGS = dict(
	export_format="GLB", export_apply=False, export_yup=True, export_animations=False,
	export_cameras=False, export_lights=False, export_extras=False, use_selection=True,
)


def _base_name(name):
	"""Strip Blender's '.001' dedup suffix so 'Sail.002' matches the config's 'Sail'."""
	dot = name.rfind(".")
	if dot > 0 and name[dot + 1:].isdigit():
		return name[:dot]
	return name


def _import(path):
	pre = set(bpy.data.objects)
	bpy.ops.import_scene.gltf(filepath=path)
	return [o for o in bpy.data.objects if o not in pre and o.type == "MESH"]


def _export(objs, out_path, recenter):
	bpy.ops.object.select_all(action="DESELECT")
	for o in objs:
		o.select_set(True)
	bpy.context.view_layer.objects.active = objs[0]
	if len(objs) > 1:
		bpy.ops.object.join()  # one hull mesh (body + masts + rudder)
	obj = bpy.context.view_layer.objects.active
	if recenter:
		# Bake the node transform, then move the origin to the geometry centre and sit it at the world
		# origin, so a hull socket (a normalised offset onto the fitted hull AABB) places it predictably.
		bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
		bpy.ops.object.origin_set(type="ORIGIN_GEOMETRY")
		obj.location = (0.0, 0.0, 0.0)
	bpy.ops.export_scene.gltf(filepath=out_path, **GLTF_EXPORT_FLAGS)


def main():
	for glb, cfg in SHIPS.items():
		src = os.path.join(ASSETS, glb)
		if not os.path.exists(src):
			print("SKIP missing", glb)
			continue
		bpy.ops.wm.read_factory_settings(use_empty=True)
		meshes = _import(src)
		if not meshes:
			print("SKIP no mesh", glb)
			continue
		sail_ids = cfg["sails"]
		hull_objs = [o for o in meshes if _base_name(o.name) not in sail_ids]
		sail_objs = [(o, sail_ids[_base_name(o.name)]) for o in meshes if _base_name(o.name) in sail_ids]
		# Sails FIRST — each is standalone and recentred (mutating only itself), so the hull objects
		# stay intact for the join below (which would otherwise free references the sail loop reads).
		for o, out_id in sail_objs:
			_export([o], os.path.join(ASSETS, out_id + ".glb"), recenter=True)
			print("  OK   sail   %-18s <- %s / %s" % (out_id, glb, o.name))
		# Hull LAST — everything that is not a sail, joined into one mesh, keeping source coords.
		if hull_objs:
			_export(list(hull_objs), os.path.join(ASSETS, cfg["hull"] + ".glb"), recenter=False)
			print("  OK   hull   %-18s <- %s" % (cfg["hull"], glb))
		else:
			print("  MISS hull for", glb)
	print("DONE")


if __name__ == "__main__":
	main()
