## Detached map scatter planning: immutable terrain samples and a private map RNG.
extends RefCounted
var half_size: float
var _map_type: int
var _terrain: EITerrain
var _rng := RandomNumberGenerator.new()

func configure(map: Dictionary, terrain: EITerrain) -> void:
	half_size = terrain.half_size
	_map_type = terrain.map_type
	_rng.seed = int(map.get("seed", 12345))
	_terrain = EITerrain.new()
	_terrain.map_type = terrain.map_type
	_terrain.half_size = terrain.half_size
	_terrain.res = terrain.res
	_terrain.step = terrain.step
	_terrain._elev = terrain._elev.duplicate()

## Build the scatter plan (thread-safe — no scene access). Trees and food scatter in GROVES with open
## ground between them (so the map reads as forests/meadows with clearings, not a uniform fill);
## stone/metal scatter in tight clusters. Each entry carries its rolled yield + biome visual config.
func plan(map: Dictionary, avoid: Array) -> Array:
	var plan: Array = []
	# FASTEST8: the OVERSIZED landmark resources ringing every spoke's command center are the real
	# economy; plan them first (avoid list keeps the scatter off the bases too).
	if _map_type == EITerrain.MapType.FASTEST8:
		_plan_fastest8_landmarks(plan)
	_plan_groves(plan, EILibrary.ResourceKind.WOOD, int(map.get("tree_count", 1500)), avoid, -1.0, 10.0, 40)
	_plan_groves(plan, EILibrary.ResourceKind.FOOD, int(map.get("food_count", 260)), avoid, 2.5, 6.0, 18)
	_plan_clusters(plan, EILibrary.ResourceKind.STONE, int(map.get("stone_clusters", 14)), avoid)
	_plan_clusters(plan, EILibrary.ResourceKind.METAL, int(map.get("metal_clusters", 10)), avoid)
	return plan


## Ring each of the FASTEST8 spoke pads with four huge landmark resources — one per side: a large tree
## (Wood, +Z), berry bush (Food, −Z), boulder (Stone, +X) and gold-ore vein (Metal, −X), each holding
## LARGE_RESOURCE_AMOUNT. Placed at EVERY spoke (not just occupied ones) so the arena is symmetric and
## any spoke is playable. Thread-safe: only reads the baked terrain grid + appends plain data.
func _plan_fastest8_landmarks(plan: Array) -> void:
	const RING: float = 14.0  # distance from the command center; well inside the pad, clear of its footprint
	var sides: Array = [
		{"res": EILibrary.ResourceKind.WOOD, "off": Vector3(0.0, 0.0, RING)},
		{"res": EILibrary.ResourceKind.FOOD, "off": Vector3(0.0, 0.0, -RING)},
		{"res": EILibrary.ResourceKind.STONE, "off": Vector3(RING, 0.0, 0.0)},
		{"res": EILibrary.ResourceKind.METAL, "off": Vector3(-RING, 0.0, 0.0)},
	]
	for center: Vector3 in _terrain.fastest8_base_positions():
		for side: Dictionary in sides:
			var off: Vector3 = side["off"]
			var x: float = center.x + off.x
			var z: float = center.z + off.z
			plan.append({
				"res": int(side["res"]),
				"x": x,
				"z": z,
				"amount": EILibrary.LARGE_RESOURCE_AMOUNT,
				"visual": EILibrary.large_resource_visual(int(side["res"])),
			})


## Plan `total` nodes of `res` distributed across spaced-out groves (so open "fields" of bare ground
## remain between them). grove_radius is each grove's spread; per_grove the target nodes per grove.
## max_height < 0 = any elevation; otherwise nodes above that height are skipped (keeps food coastal).
func _plan_groves(plan: Array, res: int, total: int, avoid: Array, max_height: float,
		grove_radius: float, per_grove: int) -> void:
	if total <= 0:
		return
	var grove_count: int = maxi(1, int(ceil(float(total) / float(maxi(per_grove, 1)))))
	# Pick spaced grove centres on land; the min-spacing leaves clearings between groves.
	var centers: Array = []
	var c_attempts: int = 0
	var max_c_attempts: int = grove_count * 50
	while centers.size() < grove_count and c_attempts < max_c_attempts:
		c_attempts += 1
		var cx: float = _rng.randf_range(-half_size, half_size)
		var cz: float = _rng.randf_range(-half_size, half_size)
		if not _terrain.is_land(cx, cz) or _too_close(cx, cz, avoid, 14.0):
			continue
		if _too_close(cx, cz, centers, grove_radius * 2.4):
			continue
		centers.append(Vector3(cx, 0.0, cz))
	if centers.is_empty():
		return
	var per: int = maxi(1, int(round(float(total) / float(centers.size()))))
	var placed: int = 0
	for c in centers:
		var made: int = 0
		var attempts: int = 0
		var max_attempts: int = per * 6
		while made < per and placed < total and attempts < max_attempts:
			attempts += 1
			var ang: float = _rng.randf() * TAU
			var rr: float = sqrt(_rng.randf()) * grove_radius
			var x: float = c.x + cos(ang) * rr
			var z: float = c.z + sin(ang) * rr
			if absf(x) > half_size or absf(z) > half_size or not _terrain.is_land(x, z):
				continue
			if max_height >= 0.0 and _terrain.height_at(x, z) > max_height:
				continue
			if _too_close(x, z, avoid, 9.0):
				continue
			plan.append(_plan_entry(res, x, z))
			made += 1
			placed += 1


## Plan `cluster_count` tight clusters of `res` (CLUSTER_MIN..MAX nodes each), away from the bases.
func _plan_clusters(plan: Array, res: int, cluster_count: int, avoid: Array) -> void:
	var made: int = 0
	var attempts: int = 0
	var max_attempts: int = cluster_count * 30
	while made < cluster_count and attempts < max_attempts:
		attempts += 1
		var cx: float = _rng.randf_range(-half_size, half_size)
		var cz: float = _rng.randf_range(-half_size, half_size)
		if not _terrain.is_land(cx, cz) or _too_close(cx, cz, avoid, 16.0):
			continue
		var size: int = _rng.randi_range(EILibrary.CLUSTER_MIN, EILibrary.CLUSTER_MAX)
		var radius: float = 1.4 + float(size) * 0.45
		for i in range(size):
			var ang: float = _rng.randf() * TAU
			var rr: float = sqrt(_rng.randf()) * radius
			var rx: float = cx + cos(ang) * rr
			var rz: float = cz + sin(ang) * rr
			if _terrain.is_land(rx, rz):
				plan.append(_plan_entry(res, rx, rz))
		made += 1


## One scatter-plan entry: position + rolled yield + biome visual config (all thread-safe data).
func _plan_entry(res: int, x: float, z: float) -> Dictionary:
	return {
		"res": res,
		"x": x,
		"z": z,
		"amount": EILibrary.roll_node_amount(res, _rng),
		"visual": EILibrary.resource_visual(_map_type, res, _rng),
	}


func _too_close(x: float, z: float, avoid: Array, min_dist: float) -> bool:
	for a in avoid:
		if Vector2(x - a.x, z - a.z).length() < min_dist:
			return true
	return false


## Instantiate the planned scatter on the main thread, yielding a frame whenever this frame's
## instantiation has spent SCATTER_FRAME_BUDGET_MS, so the loading veil's spinner keeps animating
## instead of freezing during the multi-thousand-node build. Node creation can't leave the main
## thread (Godot's scene tree isn't thread-safe), so only the cheap-but-numerous node creation is
## amortized here — the heavy planning already ran on a worker (_plan_scatter_threaded).
