extends RefCounted
class_name BuildLayoutSerializer

## File/format layer for build-mode layouts, extracted from BuildModeController.
##
## SAVE (pure data → file): turns the current placements — plus any terrain sculpt/paint/
## vegetation/path/territory edits, zone-profile edits, and deleted-scenery ids — into a
## committable .tres BuildLayout (editor) or a user:// JSON snapshot (exported build).
##
## LOAD (file → records, PARSE only): reads a saved file back into structured data — a
## BuildLayout resource for the .tres path, a parsed Dictionary (+ normalized placement
## records) for the JSON path. Re-instantiating world objects from those records stays in
## BuildModeController, which owns the spawn + terrain-apply logic those records feed.


# ── Save ────────────────────────────────────────────────────────────────────────

## Editor path — builds a BuildLayout resource and saves it as a .tres at `path` that can
## be committed so the placements ship with the game. `terrain` supplies any sculpt/paint/
## mask edits to capture; `deleted_world_ids` is the set (keys) of removed WorldBuilder ids.
static func save_resource(placements: Array, terrain: TerrainGenerator, deleted_world_ids: Dictionary, path: String) -> bool:
	var dir: String = path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)

	var layout: BuildLayout = BuildLayout.new()
	for p: Dictionary in placements:
		var entry: BuildPlacement = BuildPlacement.new()
		entry.asset_id = p.id
		entry.position = p.position
		entry.rotation = p.rotation
		entry.scale_mult = float(p.get("scale", 1.0))
		entry.extra = p.get("extra", {})
		layout.placements.append(entry)

	# Capture any terrain the sculpt tool has deformed so it ships with the layout.
	if terrain and terrain.has_sculpt_edits():
		layout.terrain_offsets = terrain.get_height_offsets()
		layout.terrain_resolution = terrain.get_sculpt_resolution()

	# Capture any ground the paint tool has recoloured so it ships with the layout.
	if terrain and terrain.has_paint_edits():
		layout.terrain_paint_colors = terrain.get_vertex_colors()
		layout.terrain_paint_resolution = terrain.get_sculpt_resolution()

	# Capture any vegetation mask the Vegetation painter has edited so it ships with the layout.
	if terrain and terrain.has_vegetation_edits():
		layout.vegetation_mask = terrain.get_vegetation_mask()
		layout.vegetation_resolution = terrain.get_sculpt_resolution()

	# Capture any path mask the Path painter has edited so it ships with the layout.
	if terrain and terrain.has_path_edits():
		layout.path_mask = terrain.get_path_mask()
		layout.path_resolution = terrain.get_sculpt_resolution()

	# Capture any painted territory borders (Zone painter) so they ship with the layout.
	if terrain and terrain.has_territory_edits():
		layout.territory_mask = terrain.get_territory_mask()
		layout.territory_resolution = terrain.get_sculpt_resolution()

	# Capture any zone-profile edits (Zone tab) so they ship with the layout.
	layout.zone_profiles = ZoneProfiles.get_runtime_if_edited()

	# Capture Delete-tool removals of WorldBuilder scenery so they ship with the layout.
	layout.deleted_world_ids = _deleted_ids_array(deleted_world_ids)

	var err: int = ResourceSaver.save(layout, path)
	if err != OK:
		push_warning("BuildLayoutSerializer: could not save layout resource (%s)" % error_string(err))
		return false
	return true


## Runtime path — writes the player's layout to `path` (user://) as JSON.
static func save_json(placements: Array, terrain: TerrainGenerator, deleted_world_ids: Dictionary, path: String) -> bool:
	var arr: Array = []
	for p: Dictionary in placements:
		var pos: Vector3 = p.position
		var rot: Vector3 = p.rotation
		arr.append({
			"id": String(p.id),
			"position": {"x": pos.x, "y": pos.y, "z": pos.z},
			"rotation": {"x": rot.x, "y": rot.y, "z": rot.z},
			"scale": float(p.get("scale", 1.0)),
			"extra": p.get("extra", {}),
		})

	var data: Dictionary = {"placements": arr}

	# Persist sculpted terrain as a flat array of per-vertex height offsets.
	if terrain and terrain.has_sculpt_edits():
		var offsets: PackedFloat32Array = terrain.get_height_offsets()
		var off_arr: Array = []
		for v: float in offsets:
			off_arr.append(v)
		data["terrain"] = {
			"resolution": terrain.get_sculpt_resolution(),
			"offsets": off_arr,
		}

	# Persist painted terrain as a flat r,g,b triple per vertex (alpha is always 1).
	if terrain and terrain.has_paint_edits():
		var colors: PackedColorArray = terrain.get_vertex_colors()
		var col_arr: Array = []
		for c: Color in colors:
			col_arr.append(c.r)
			col_arr.append(c.g)
			col_arr.append(c.b)
		data["terrain_paint"] = {
			"resolution": terrain.get_sculpt_resolution(),
			"colors": col_arr,
		}

	# Persist the vegetation mask as a flat array of per-vertex coverage values.
	if terrain and terrain.has_vegetation_edits():
		var mask: PackedFloat32Array = terrain.get_vegetation_mask()
		var mask_arr: Array = []
		for v: float in mask:
			mask_arr.append(v)
		data["vegetation"] = {
			"resolution": terrain.get_sculpt_resolution(),
			"mask": mask_arr,
		}

	# Persist the path mask as a flat array of per-vertex coverage values.
	if terrain and terrain.has_path_edits():
		var path_mask_data: PackedFloat32Array = terrain.get_path_mask()
		var path_mask_arr: Array = []
		for v: float in path_mask_data:
			path_mask_arr.append(v)
		data["path"] = {
			"resolution": terrain.get_sculpt_resolution(),
			"mask": path_mask_arr,
		}

	# Persist the painted territory borders as a flat array of per-vertex territory ids.
	if terrain and terrain.has_territory_edits():
		var territory_mask_data: PackedInt32Array = terrain.get_territory_mask()
		var territory_arr: Array = []
		for v: int in territory_mask_data:
			territory_arr.append(v)
		data["territory"] = {
			"resolution": terrain.get_sculpt_resolution(),
			"mask": territory_arr,
		}

	# Persist any zone-profile edits (Zone tab) as a JSON-safe block.
	var edited_profiles: Dictionary = ZoneProfiles.get_runtime_if_edited()
	if not edited_profiles.is_empty():
		data["zone_profiles"] = ZoneProfiles.serialize_json(edited_profiles)

	# Persist Delete-tool removals of WorldBuilder scenery (build-order ids).
	if not deleted_world_ids.is_empty():
		var del_arr: Array = []
		for id: int in deleted_world_ids:
			del_arr.append(id)
		data["deleted_world_objects"] = del_arr

	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("BuildLayoutSerializer: could not write layout to " + path)
		return false
	file.store_string(JSON.stringify(data, "  "))
	file.close()
	return true


## The set of removed WorldBuilder-scenery ids as a PackedInt32Array, for the .tres path.
static func _deleted_ids_array(deleted_world_ids: Dictionary) -> PackedInt32Array:
	var ids := PackedInt32Array()
	for id: int in deleted_world_ids:
		ids.append(id)
	return ids


# ── Load (parse only) ───────────────────────────────────────────────────────────

## Loads the committed BuildLayout .tres at `path`. Returns null when the file is
## missing or unreadable, so the caller can fall back to a generated baseline. The
## caller is responsible for applying the layout (terrain first, then spawning).
static func load_resource(path: String) -> BuildLayout:
	if not ResourceLoader.exists(path):
		return null
	var layout: BuildLayout = load(path) as BuildLayout
	if layout == null:
		push_warning("BuildLayoutSerializer: could not load layout " + path)
		return null
	return layout


## Reads + parses the player's user:// JSON layout at `path`, returning the raw parsed
## Dictionary (the terrain / zone / deleted-scenery blocks the caller applies directly).
## Returns an empty Dictionary when the file is missing, unparseable, or malformed, so
## the caller can fall back to a generated baseline. Use `records_from_json()` to pull
## the normalized placement records the caller's spawn loop consumes.
static func load_json(path: String) -> Dictionary:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var text: String = file.get_as_text()
	file.close()

	var json: JSON = JSON.new()
	if json.parse(text) != OK:
		push_warning("BuildLayoutSerializer: could not parse layout " + path)
		return {}
	var data: Variant = json.data
	if not (data is Dictionary) or not ("placements" in data):
		return {}
	return data


## Normalizes the "placements" block of a parsed JSON layout into typed placement records:
## {id: StringName, position: Vector3, rotation: Vector3, scale: float, extra: Dictionary}.
## The caller's spawn loop instantiates each record at its saved transform.
static func records_from_json(data: Dictionary) -> Array:
	var out: Array = []
	for entry: Variant in data.get("placements", []):
		if not (entry is Dictionary):
			continue
		var pos: Dictionary = entry.get("position", {})
		var rot: Dictionary = entry.get("rotation", {})
		var extra_v: Variant = entry.get("extra", {})
		out.append({
			"id": StringName(entry.get("id", "")),
			"position": Vector3(pos.get("x", 0.0), pos.get("y", 0.0), pos.get("z", 0.0)),
			"rotation": Vector3(rot.get("x", 0.0), rot.get("y", 0.0), rot.get("z", 0.0)),
			"scale": float(entry.get("scale", 1.0)),
			"extra": extra_v if extra_v is Dictionary else {},
		})
	return out
