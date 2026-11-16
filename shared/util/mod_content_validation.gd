extends RefCounted
## Pure bounded validation for authored resources and JSON conversion boundaries.
const MAX_FILE_BYTES := 2 * 1024 * 1024
const MAX_ENTRIES := 128

static func number(value: Variant, low: float, high: float, whole := false) -> bool:
	return (value is int or value is float) and is_finite(float(value)) \
		and float(value) >= low and float(value) <= high and (not whole or float(value) == floorf(float(value)))

static func raw_errors(kind: String, data: Dictionary) -> Array[String]:
	var out: Array[String] = []
	if not _bounded(data): out.append("Content contains nonfinite values or exceeds nested count/string limits.")
	if kind != "ei_faction" and (not data.get("id", null) is String or not _safe_id(str(data.get("id", "")))): out.append("ID must be a nonempty safe filename (maximum 128 characters).")
	var lists := {"path": 1200, "waves": 80, "obstacles": 256, "spawns": 32, "command_posts": 32,
		"flags": 32, "weapon_pickups": 32, "platforms": 128, "pass_through": 128, "keywords": 64}
	for field: String in lists:
		if data.has(field) and (not data[field] is Array or data[field].size() > int(lists[field])):
			out.append(field + " exceeds its count limit or is not an array.")
	if kind == "card":
		for field: String in ["base_health", "base_damage", "base_shield", "base_speed"]:
			if not number(data.get(field, 1), 1 if field == "base_health" else 0, 9999, true): out.append("Invalid " + field)
	if kind == "brawl_move":
		for field: String in ["kind", "startup", "active", "recovery", "damage_mult", "knockback_scale", "priority", "reach", "radius", "charge_bonus"]:
			if data.has(field) and not number(data[field], 0, 10, field in ["kind", "priority"]): out.append("Invalid " + field)
		if data.has("chargeable") and not data.chargeable is bool: out.append("chargeable must be boolean")
	if kind == "td_level":
		if data.get("path", []) is Array:
			for cell: Variant in data.get("path", []):
				if not _raw_vector(cell, 2) or not number(cell[0], 0, 39, true) or not number(cell[1], 0, 29, true): out.append("Lane coordinates must be whole in-bounds cells")
		for field: String in ["cols", "rows", "base_hp", "start_essence"]:
			if data.has(field) and not number(data[field], 0, 1000000, true): out.append("Invalid " + field)
		if data.get("waves", null) is Array:
			for wave: Variant in data.waves:
				if not wave is Dictionary:
					out.append("Waves must be dictionaries")
					continue
				for field: String in ["count", "reward", "hp_mult", "interval", "speed_mult"]:
					if wave.has(field) and not number(wave[field], 0, 1000000, field in ["count", "reward"]): out.append("Invalid wave " + field)
				if wave.has("boss") and not wave.boss is bool: out.append("Wave boss must be boolean")
				if wave.has("groups"):
					if not wave.groups is Array or wave.groups.is_empty() or wave.groups.size() > 16:
						out.append("A wave needs 1–16 groups")
					else:
						for group: Variant in wave.groups:
							if not group is Dictionary: out.append("Groups must be dictionaries")
							else:
								if not number(group.get("count", 1), 0, 200, true) or not number(group.get("speed", 1), 0.001, 100): out.append("Invalid group count/speed")
	if kind == "arena_map" and data.has("default_mode") and not data.default_mode is String: out.append("default_mode must be a registered mode identity")
	var vectors := {"ground_size": 2, "blast_min": 2, "blast_max": 2, "respawn_center": 2}
	for field: String in vectors:
		if data.has(field) and data[field] != null and not _raw_vector(data[field], vectors[field]): out.append("Invalid " + field + " vector")
	for field: String in ["spawns", "command_posts", "flags", "weapon_pickups", "path", "platforms"]:
		if not data.get(field, []) is Array: continue
		var dimensions := 2 if field == "path" else (4 if field == "platforms" else 3)
		for value: Variant in data.get(field, []):
			if not _raw_vector(value, dimensions): out.append("Invalid " + field + " entry")
	if data.get("obstacles", []) is Array:
		for obstacle: Variant in data.get("obstacles", []):
			if not obstacle is Dictionary or not _raw_vector(obstacle.get("pos"), 3) or not _raw_vector(obstacle.get("size"), 3): out.append("Invalid obstacle shape")
	if data.get("pass_through", []) is Array:
		for flag: Variant in data.get("pass_through", []):
			if not flag is bool: out.append("Pass-through flags must be boolean")
	if kind in ["ei_building", "ei_ship"]:
		for field: String in ["hp", "model_shape", "model_height", "build_cost", "footprint", "pop_provided", "max_level", "build_time", "pop_cost", "garrison_capacity", "attack_range", "projectile_damage", "fire_window", "move_speed", "model_radius", "length_scale"]:
			if data.has(field) and not number(data[field], 0, 1000000): out.append("Invalid " + field)
		if not data.get("cost", {}) is Dictionary: out.append("Cost must be a dictionary")
		else:
			for amount: Variant in data.get("cost", {}).values():
				if not number(amount, 0, 1000000, true): out.append("Invalid cost amount")
	if kind == "card":
		for field: String in ["name", "subclass", "flavor_text", "model_scene", "model_character_id"]:
			if data.has(field) and not data[field] is String: out.append(field + " must be text")
	return out

static func _raw_vector(value: Variant, dimensions: int) -> bool:
	if not value is Array or value.size() != dimensions: return false
	for item: Variant in value:
		if not number(item, -1000000, 1000000): return false
	return true

static func _bounded(value: Variant, depth := 0) -> bool:
	if depth > 12: return false
	if value == null or value is bool or value is int: return true
	if value is float: return is_finite(value)
	if value is String: return value.length() <= 16384
	if value is Array:
		if value.size() > 1200: return false
		for item: Variant in value:
			if not _bounded(item, depth + 1): return false
		return true
	if value is Dictionary:
		if value.size() > 256: return false
		for key: Variant in value:
			if not key is String or not _bounded(key, depth + 1) or not _bounded(value[key], depth + 1): return false
		return true
	return false

static func _safe_id(id: String) -> bool:
	return not id.is_empty() and id.length() <= 128 and id == id.get_file() \
		and not id.contains("..") and not id.contains(":") and not id.contains("\\")

static func errors(kind: String, definition: Resource) -> Array[String]:
	var out: Array[String] = []
	if definition == null: return ["Missing content definition."]
	if not _safe_id(str(definition.get("id"))): out.append("Invalid content ID.")
	if str(definition.get("display_name")).strip_edges().is_empty(): out.append("Content name is required.")
	if kind == "arena_map":
		var ground: Vector2 = definition.get("ground_size")
		if not number(ground.x, 4, 512) or not number(ground.y, 4, 512): out.append("Ground extents must be finite and between 4 and 512.")
		var obstacles: Array = definition.get("obstacles")
		if obstacles.size() > 256: out.append("At most 256 obstacles are supported.")
		for obstacle: Dictionary in obstacles:
			var pos: Variant = obstacle.get("pos")
			var extent: Variant = obstacle.get("size")
			if not pos is Vector3 or not extent is Vector3 or not _arena_position(pos, ground) \
					or not number(extent.x, 0.05, 256) or not number(extent.y, 0.05, 256) or not number(extent.z, 0.05, 256):
				out.append("Obstacle positions/extents must be finite, positive and inside the arena.")
		for field: String in ["spawns", "command_posts", "flags", "weapon_pickups"]:
			var positions: Array = definition.get(field)
			if positions.size() > 32 or (field == "spawns" and positions.size() < 2): out.append(field + " needs bounded positions; at least two spawns are required.")
			for position: Vector3 in positions:
				if not _arena_position(position, ground): out.append(field + " position is outside arena bounds.")
		var mode := StringName(str(definition.get("default_mode")))
		var mode_path := "res://icon_arena/scripts/sim/ia_mode_registry.gd"
		if BuildProfile.has_3d() and ResourceLoader.exists(mode_path):
			var registry: GDScript = load(mode_path) as GDScript
			if mode not in registry.mode_ids(): out.append("Unsupported Arena mode: " + str(mode))
	elif kind == "brawl_stage":
		var low: Vector2 = definition.get("blast_min")
		var high: Vector2 = definition.get("blast_max")
		if not _point2(low) or not _point2(high) or high.x - low.x < 4 or high.y - low.y < 4: out.append("Blast bounds must be finite, ordered and at least 4 units apart.")
		var platforms: Array = definition.get("platforms")
		if platforms.is_empty() or platforms.size() > 128: out.append("A stage needs 1–128 platforms.")
		var flags: Array = definition.get("pass_through")
		if flags.size() != platforms.size(): out.append("Pass-through flags must match platform count.")
		for platform: Vector4 in platforms:
			if not number(platform.x, low.x, high.x) or not number(platform.y, low.y, high.y) \
					or not number(platform.z, 0.05, 256) or not number(platform.w, 0.01, 64): out.append("Platforms need finite positive sizes and centers inside blast bounds.")
		var respawn: Vector2 = definition.get("respawn_center")
		if not number(respawn.x, low.x, high.x) or not number(respawn.y, low.y, high.y): out.append("Respawn must be inside blast bounds.")
	elif kind in ["ei_building", "ei_ship"]:
		for field: String in ["hp", "model_shape"]:
			if not number(definition.get(field), 1 if field == "hp" else 0, 1000000 if field == "hp" else 32, true): out.append("Invalid " + field)
		for amount: Variant in definition.get("cost").values():
			if not number(amount, 0, 1000000, true): out.append("Resource costs must be bounded nonnegative integers.")
		var ranges := {"build_cost": [0.01, 3600], "footprint": [0.1, 32], "max_level": [1, 100], "pop_provided": [0, 10000]} if kind == "ei_building" else {"build_time": [0.01, 3600], "pop_cost": [0, 10000], "attack_range": [0, 256], "projectile_damage": [0, 100000], "fire_window": [0.01, 3600], "move_speed": [0, 100], "model_height": [0, 64], "model_radius": [0.05, 32], "length_scale": [0.1, 32], "garrison_capacity": [0, 128]}
		for field: String in ranges:
			if not number(definition.get(field), ranges[field][0], ranges[field][1]): out.append("Invalid " + field)
	return out

static func _arena_position(pos: Vector3, ground: Vector2) -> bool:
	return number(pos.x, -ground.x / 2, ground.x / 2) and number(pos.z, -ground.y / 2, ground.y / 2) and number(pos.y, -1, 256)

static func _point2(pos: Vector2) -> bool:
	return number(pos.x, -512, 512) and number(pos.y, -512, 512)
