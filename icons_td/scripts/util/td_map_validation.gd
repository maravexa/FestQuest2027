## Validation shared by the map editor's save boundary and focused content checks.
extends RefCounted
const MAX_WAVE_SPAWNS := 800
const MAX_TOTAL_SPAWNS := 16000
const MAX_GROUPS := 16

static func errors(def: TDMapDef) -> Array[String]:
	var out: Array[String] = []
	if def == null:
		return ["No map is loaded."]
	var id := String(def.id)
	if id.is_empty() or id != id.get_file() or id.contains("..") or id.contains(":") or id.contains("\\"):
		out.append("Map ID must be a nonempty filename without directories.")
	if def.display_name.strip_edges().is_empty():
		out.append("Give the map a name.")
	if def.cols < 4 or def.cols > 40 or def.rows < 4 or def.rows > 30:
		out.append("Grid dimensions must be 4–40 columns and 4–30 rows.")
	if def.base_hp <= 0 or def.start_essence < 0:
		out.append("Base HP must be positive and starting Essence cannot be negative.")
	if def.tier not in Constants.Rarity.values():
		out.append("Map rarity is invalid.")
	if def.creep_faction != -1 and def.creep_faction not in Constants.GUILD_LOAD_ORDER:
		out.append("Creep faction is invalid.")
	var seen: Dictionary = {}
	if def.path.size() < 2:
		out.append("A lane needs at least two cells.")
	for i: int in def.path.size():
		var cell: Vector2i = def.path[i]
		if not _inside(cell, def) or seen.has(cell):
			out.append("Lane cells must be unique and inside the grid.")
		if i > 0:
			var step: Vector2i = cell - def.path[i - 1]
			if absi(step.x) + absi(step.y) != 1:
				out.append("The lane must connect through adjacent cells without gaps.")
		seen[cell] = true
	if seen.size() >= def.cols * def.rows:
		out.append("Leave at least one buildable cell outside the lane.")
	if (def.waves.is_empty() and not def.endless) or def.waves.size() > 80:
		out.append("A finite map needs 1–80 waves; Endless may use an empty opening table.")
	var total_spawns := 0
	for i: int in def.waves.size():
		var wave: Dictionary = def.waves[i]
		var prefix := "Wave %d: " % (i + 1)
		for key: String in ["hp_mult", "interval", "speed_mult"]:
			var value: Variant = wave.get(key, 1.0)
			if not _number(value) or not is_finite(float(value)) or float(value) <= 0 or float(value) > (3600 if key == "interval" else 1000):
				out.append(prefix + key + " must be a finite positive number.")
		var reward: Variant = wave.get("reward", 0)
		if not _whole(reward) or int(reward) < 0 or int(reward) > 1000000:
			out.append(prefix + "reward must be a nonnegative integer.")
		var groups: Variant = wave.get("groups", [wave])
		if not groups is Array or groups.is_empty() or groups.size() > MAX_GROUPS:
			out.append(prefix + "add at least one spawn group.")
			continue
		var count: int = 0
		for group: Variant in groups:
			if not group is Dictionary:
				out.append(prefix + "spawn groups must be dictionaries.")
				continue
			if not _number(group.get("speed", 1.0)) or not is_finite(float(group.get("speed", 1.0))) or float(group.get("speed", 1.0)) <= 0 or float(group.get("speed", 1.0)) > 100:
				out.append(prefix + "spawn speed must be finite and between 0 and 100.")
			var amount: Variant = group.get("count", 1)
			var rarity: Variant = group.get("rarity", 0)
			if not _whole(amount) or int(amount) < 0 or int(amount) > 200:
				out.append(prefix + "group count must be an integer from 0 to 200.")
			else:
				count += int(amount)
			if not _whole(rarity) or int(rarity) not in Constants.Rarity.values():
				out.append(prefix + "group rarity is invalid.")
			if not group.get("boss", false) is bool:
				out.append(prefix + "Icon flag must be true or false.")
		total_spawns += count
		if count > MAX_WAVE_SPAWNS:
			out.append(prefix + "at most 800 creeps may spawn in a wave.")
		if count <= 0:
			out.append(prefix + "at least one creep must spawn.")
	if total_spawns > MAX_TOTAL_SPAWNS:
		out.append("A map supports at most 16000 authored spawns.")
	for channel: Dictionary in [def.cell_colors, def.cell_textures]:
		for key: Variant in channel:
			var parts := String(key).split(",") if key is String else PackedStringArray()
			if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int() \
					or not _inside(Vector2i(int(parts[0]), int(parts[1])), def):
				out.append("Cell styles must use in-bounds x,y coordinates.")
	for value: Variant in def.cell_colors.values():
		if not value is Color:
			out.append("Cell colors must be colors.")
	for value: Variant in def.cell_textures.values():
		if not value is String or not String(value).begins_with("res://") \
				or not ResourceLoader.exists(String(value), "Texture2D"):
			out.append("Cell textures must reference existing project textures.")
	return out

static func snapshot(def: TDMapDef) -> Dictionary:
	var out: Dictionary = {}
	for key: String in ["id", "display_name", "tier", "season", "endless", "opponent_id", "cols", "rows", "path", "creep_faction",
			"base_hp", "start_essence", "waves", "path_color", "tower_color", "cell_colors", "cell_textures"]:
		out[key] = def.get(key)
	return out.duplicate(true)

static func _inside(cell: Vector2i, def: TDMapDef) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < def.cols and cell.y < def.rows

static func _number(value: Variant) -> bool:
	return value is int or value is float

static func _whole(value: Variant) -> bool:
	return _number(value) and is_finite(float(value)) and float(value) == floorf(float(value))
