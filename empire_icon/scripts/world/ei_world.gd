## EIWorld — the 3D match field: ground, lighting, resource scatter, buildings, and units, plus
## the helper API every sim object calls (height sampling, spawning, camp lookup, target
## acquisition, area effects, win/lose). Lives inside the match's own SubViewport (own_world_3d)
## so it never touches the FF27 base world.
##
## Terrain is a flat ground plane for this bootstrap (robust + consistent picking; the editor
## isn't available to bake a TerrainGenerator collider here). get_height_at() is the seam to swap
## in real heightmapped terrain later. Resource nodes are tinted primitives (EIResourceNode) — the
## seam to swap in the FF27 harvestable prop scenes.
class_name EIWorld
extends Node3D

signal match_over(player_won: bool)
signal factions_ready

var half_size: float = 60.0
var player_faction: int = Constants.GuildFaction.IMPERIAL_LEGION
var enemy_faction: int = Constants.GuildFaction.SHADOW_LEGION

## Clear gap (world units) required between a new building's footprint and any existing building's,
## so structures keep breathing room instead of stacking flush. The placement ghost shows it as a ring.
const PLACEMENT_BUFFER: float = 2.0

## Sight radii (world units) that reveal fog of war around friendly things.
const VISION_UNIT: float = 22.0
const VISION_HERO: float = 26.0
const VISION_BUILDING: float = 26.0
const VISION_HQ: float = 34.0

var _rng := RandomNumberGenerator.new()
var _units: Array[EIUnit] = []
var _buildings: Array[EIBuilding] = []
var _resource_nodes: Array[EIResourceNode] = []
## Rock/ore nodes only — the (small) subset that blocks building placement. Trees/bushes don't block
## (they're cleared under a new building), so placement checks never scan the 12 000+ forest nodes.
var _blocking_nodes: Array[EIResourceNode] = []
## Uniform spatial hash over resource nodes (cell → Array[EIResourceNode]) so "what's near here"
## queries (gather target, cursor hover/pick) stay cheap with 12 000+ trees instead of O(n).
const NODE_CELL: float = 8.0
var _node_grid: Dictionary = {}
## Uniform spatial hash over LIVE units (cell → Array[EIUnit]), rebuilt at most once per physics frame
## (keyed by frame number, so the first query that frame rebuilds it and the rest reuse it). Units
## move, so unlike the static resource grid it can't be maintained incrementally — but rebuilding it
## once and reading it turns the per-unit separation/target-acquisition queries from O(n) each (O(n²)
## across all units) into a local-cell scan.
var _unit_grid: Dictionary = {}
var _unit_grid_frame: int = -1
var _faction_states: Dictionary = {}  # faction int → EIFactionState
## Every non-player faction in the match (one per occupied spoke on FASTEST8; a single guild on the
## classic 1v1 maps). Kept distinct from player_faction. enemy_faction stays the "primary" enemy (the
## first of these) for the handful of legacy single-enemy references.
var _enemy_factions: Array[int] = []
## One AI controller per enemy faction (was a single _ai). Ticked together in _process.
var _ai_controllers: Array[EIAIController] = []
var _content_root: Node3D = null
var _terrain: EITerrain = null
## The live battlefield mesh node and the match seed, kept so a Terrain Density change can re-bake
## the terrain at a new resolution and swap the mesh in place mid-match.
var _terrain_mesh: MeshInstance3D = null
var _map_seed: int = 12345
var _fog: EIFogOfWar = null
var _fog_t: float = 0.0
var _resource_fog_generation: int = -1
var _resource_fog_count: int = -1
## Batches the wood-resource trees into a few MultiMeshes (built from the scatter plan) so the forest
## costs ~4–8 draw calls instead of one-per-tree. See EIForest.
var _forest: EIForest = null
## EITerrain.MapType for the active map — selects which biome props the resource nodes render as.
var _map_type: int = EITerrain.MapType.ISLAND
var _over: bool = false
## Dead HERO units queued to respawn after EILibrary.HERO_RESPAWN_SECONDS. Each entry is
## {faction:int, card:CardDefinition, remaining:float}; ticked down in _process and, on expiry,
## re-summoned fresh at level 1 via EIFactionState.respawn_hero. Only heroes respawn (villagers /
## fighters / ships do not). Frozen once the match ends (_process early-returns on _over).
var _hero_respawns: Array = []


# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------

## enemy_guilds: the AI-controlled guild(s) — one entry per opponent (an Array so FASTEST8 can seat a
## faction on each spoke; the classic maps pass a single guild). ai_personalities: aligned personality
## per enemy (falls back to the first / ATTRITION when short). A single-int enemy_guilds / int
## ai_personalities is accepted too, so older single-enemy callers keep working.
func build_match(map: Dictionary, player_guild: int, enemy_guilds, hero_deck: Array, ai_personalities) -> void:
	half_size = float(map.get("half_size", 60.0))
	player_faction = player_guild
	_map_seed = int(map.get("seed", 12345))
	_rng.seed = _map_seed
	_map_type = int(map.get("map_type", EITerrain.MapType.ISLAND))

	# Build the distinct enemy roster (guilds ≠ player, deduped). Accept either an Array or a lone int.
	var enemy_list: Array = enemy_guilds if enemy_guilds is Array else [enemy_guilds]
	_enemy_factions = []
	for g in enemy_list:
		var gi: int = int(g)
		if gi != player_faction and not _enemy_factions.has(gi):
			_enemy_factions.append(gi)
	if _enemy_factions.is_empty():
		_enemy_factions.append((player_faction + 3) % 6)  # guarantee a distinct S25 opponent
	enemy_faction = _enemy_factions[0]  # primary enemy (legacy single-enemy references)
	var personalities: Array = ai_personalities if ai_personalities is Array else [ai_personalities]

	_content_root = Node3D.new()
	_content_root.name = "Content"
	add_child(_content_root)

	_build_environment()

	# Bounded, typed terrain (island / meadows / archipelago / highlands / fastest8). A map may override
	# the water-plane look (FASTEST8 renders a glowing lava sea) — apply that before building the water.
	_terrain = EITerrain.new()
	_terrain.configure(_map_type, _map_seed, half_size)
	if map.has("water_albedo"):
		_terrain.water_albedo = map["water_albedo"]
	if map.has("water_emission"):
		_terrain.water_emission = map["water_emission"]
	if map.has("water_emission_energy"):
		_terrain.water_emission_energy = float(map["water_emission_energy"])
	if map.has("water_roughness"):
		_terrain.water_roughness = float(map["water_roughness"])
	_terrain_mesh = _terrain.build_terrain_mesh()
	_content_root.add_child(_terrain_mesh)
	_content_root.add_child(_terrain.build_water())
	# Re-tessellate the battlefield when the player changes the Terrain Density video setting.
	VideoSettings.changed.connect(_on_video_setting_changed)

	# Fog of war: dark everywhere except around the player's own units and buildings.
	_fog = EIFogOfWar.new()
	_content_root.add_child(_fog)
	_fog.configure(half_size, Callable(self, "get_height_at"))

	# One base per faction (player + each enemy). On FASTEST8 these are spoke-end pads; on the classic
	# maps they're set BACK from the shore so the (larger) command center clears the coast.
	var cc_foot: float = EILibrary.building_def(&"command_center").footprint
	var factions: Array[int] = [player_faction]
	factions.append_array(_enemy_factions)
	var bases: Array = _compute_base_positions(factions.size(), cc_foot)

	# Plan the resource scatter on a background thread (pure terrain reads + RNG → plain data), then
	# instantiate the nodes on the main thread spread across frames. Node creation MUST happen on the
	# main thread (Godot's scene tree is not thread-safe), so the heavy part is amortized behind the
	# loading veil — whose spinner keeps animating because we yield each batch — exactly like the FF27
	# overworld defers a finite map's WorldBuilder pass across frames.
	var plan: Array = await _plan_scatter_threaded(map, bases)
	# Presize the batched forest from the plan (one MultiMesh per tree-GLB sub-mesh) before the nodes
	# are instantiated, so each tree can register its visual instead of building its own meshes.
	_forest = EIForest.new()
	_forest.name = "Forest"
	_content_root.add_child(_forest)
	_forest.build_from_plan(plan)
	await _instantiate_scatter(plan)

	# Player on the first base, each AI enemy on the next. One AI controller per enemy faction.
	_setup_faction(player_faction, true, hero_deck, bases[0])
	for i in range(_enemy_factions.size()):
		var guild: int = _enemy_factions[i]
		_setup_faction(guild, false, [], bases[i + 1])
		var pers: int = int(personalities[i]) if i < personalities.size() \
			else (int(personalities[0]) if not personalities.is_empty() else Constants.AIPersonalityMode.ATTRITION)
		var ai := EIAIController.new()
		ai.setup(_faction_states[guild], self, pers)
		_ai_controllers.append(ai)
	factions_ready.emit()


## One base position per faction. FASTEST8 seats them on its 8 spoke-end pads (spread apart so
## opponents aren't adjacent); the classic procedural maps use opposite corners for a 1v1 and an even
## ring for 3+ factions — each walked inland with _base_position so the HQ footprint clears the coast.
func _compute_base_positions(count: int, cc_foot: float) -> Array:
	var out: Array = []
	if _map_type == EITerrain.MapType.FASTEST8:
		var spokes: Array = _terrain.fastest8_base_positions()
		# Spread factions across non-adjacent spokes (0, opposite, quarters, then the diagonals).
		var order: Array = [0, 4, 2, 6, 1, 5, 3, 7]
		for i in range(count):
			var p: Vector3 = spokes[order[i % order.size()]]
			out.append(Vector3(p.x, 0.0, p.z))
		return out
	if count <= 2:
		out.append(_base_position(Vector3(-half_size * 0.72, 0.0, -half_size * 0.72), cc_foot))
		out.append(_base_position(Vector3(half_size * 0.72, 0.0, half_size * 0.72), cc_foot))
		return out.slice(0, count)
	for i in range(count):
		var ang: float = TAU * float(i) / float(count)
		var corner := Vector3(cos(ang) * half_size * 0.72, 0.0, sin(ang) * half_size * 0.72)
		out.append(_base_position(corner, cc_foot))
	return out


## Re-bakes the terrain at the new Terrain Density and swaps the battlefield mesh in place. The bake
## is deterministic from (map_type, seed), so the terrain shape is unchanged — only its tessellation
## (and thus how low-poly it reads) changes. The water plane is resolution-independent, so it stays.
## Unit/building Y positions are queried from get_height_at, which now reads the re-baked grid; any
## sub-unit shift from the finer sampling is imperceptible at the isometric match camera distance.
func _on_video_setting_changed(key: StringName) -> void:
	if key != &"terrain_density" and key != &"":
		return
	if _terrain == null or _content_root == null:
		return
	var old_res: int = _terrain.res
	_terrain.configure(_map_type, _map_seed, half_size)
	if _terrain.res == old_res:
		return  # density tier didn't change this map's grid
	if is_instance_valid(_terrain_mesh):
		_terrain_mesh.queue_free()
	_terrain_mesh = _terrain.build_terrain_mesh()
	_content_root.add_child(_terrain_mesh)


func _build_environment() -> void:
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55.0, -45.0, 0.0)
	light.light_energy = 1.1
	add_child(light)

	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.45, 0.62, 0.85)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.55, 0.58, 0.62)
	e.ambient_light_energy = 1.0
	# No atmospheric haze — visibility is governed by the fog-of-war overlay (EIFogOfWar) instead, so
	# explored ground reads crisp and only the unseen map is dark.
	e.fog_enabled = false
	env.environment = e
	add_child(env)


## Wall-clock budget (ms) spent instantiating scatter nodes each frame before yielding, so every
## frame of the build stays short enough that the loading veil's spinner animates smoothly. A fixed
## node COUNT per frame stuttered ("lags and buffers") because per-node cost varies wildly — a real
## GLB tree model is far heavier to instantiate than a primitive — so a heavy batch blew the frame.
## Time-boxing bounds the frame regardless of how expensive each node turns out to be.
const SCATTER_FRAME_BUDGET_MS: float = 6.0


## Plans the whole resource scatter off the main thread on JobSystem's MINIGAME lane (idle
## during Empire Icon world generation — no AI decisions are in flight yet), yielding frames
## until it finishes so the loading veil animates. The compute only reads the (already-baked)
## terrain grid + a local RNG and builds plain data, so it never touches the scene tree, and
## the result is handed back on the main thread by JobSystem.pump() — no member is ever
## written from a worker. Returns the plan: Array of {res, x, z, amount, visual}.
func _plan_scatter_threaded(map: Dictionary, avoid: Array) -> Array:
	# A Dictionary, not two locals: GDScript lambdas capture by value, but a captured
	# Dictionary is a shared reference, so the on_done mutation is visible to this loop.
	var state: Dictionary = {&"done": false, &"plan": []}
	JobSystem.submit_minigame(_plan_scatter.bind(map, avoid), func(result: Variant) -> void:
		state[&"plan"] = result
		state[&"done"] = true)
	while not state[&"done"]:
		await get_tree().process_frame
		if not is_inside_tree():
			return []
	return state[&"plan"]


## Build the scatter plan (thread-safe — no scene access). Trees and food scatter in GROVES with open
## ground between them (so the map reads as forests/meadows with clearings, not a uniform fill);
## stone/metal scatter in tight clusters. Each entry carries its rolled yield + biome visual config.
func _plan_scatter(map: Dictionary, avoid: Array) -> Array:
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
func _instantiate_scatter(plan: Array) -> void:
	var frame_start: int = Time.get_ticks_usec()
	for entry: Dictionary in plan:
		_instantiate_node(entry)
		if float(Time.get_ticks_usec() - frame_start) / 1000.0 >= SCATTER_FRAME_BUDGET_MS:
			await get_tree().process_frame
			frame_start = Time.get_ticks_usec()


## Create one resource node from a plan entry (main thread only — touches the scene tree).
func _instantiate_node(entry: Dictionary) -> void:
	var res: int = int(entry["res"])
	var x: float = float(entry["x"])
	var z: float = float(entry["z"])
	var node := EIResourceNode.new()
	node.forest = _forest  # tree nodes register their visual in the batched forest instead of self-building
	_content_root.add_child(node)
	node.global_position = Vector3(x, get_height_at(x, z), z)
	node.setup(res, int(entry["amount"]), entry["visual"])
	var is_blocker: bool = res == EILibrary.ResourceKind.STONE or res == EILibrary.ResourceKind.METAL
	var cell: Vector2i = _cell_of(node.global_position)
	node.tree_exited.connect(func():
		_resource_nodes.erase(node)
		_grid_remove(node, cell)
		if is_blocker:
			_blocking_nodes.erase(node))
	_resource_nodes.append(node)
	_grid_add(node, cell)
	if is_blocker:
		_blocking_nodes.append(node)


# ---------------------------------------------------------------------------
# Resource spatial hash
# ---------------------------------------------------------------------------

func _cell_of(pos: Vector3) -> Vector2i:
	return Vector2i(int(floor(pos.x / NODE_CELL)), int(floor(pos.z / NODE_CELL)))


func _grid_add(node: EIResourceNode, cell: Vector2i) -> void:
	if not _node_grid.has(cell):
		_node_grid[cell] = []
	_node_grid[cell].append(node)


func _grid_remove(node: EIResourceNode, cell: Vector2i) -> void:
	var arr: Array = _node_grid.get(cell, [])
	arr.erase(node)


## Live resource nodes within `radius` of a world point (cheap — scans only the overlapping cells).
func nodes_near(pos: Vector3, radius: float) -> Array:
	var out: Array = []
	var cr: int = int(ceil(radius / NODE_CELL))
	var cc: Vector2i = _cell_of(pos)
	var r_sq: float = radius * radius
	for dz in range(-cr, cr + 1):
		for dx in range(-cr, cr + 1):
			var arr: Array = _node_grid.get(Vector2i(cc.x + dx, cc.y + dz), [])
			for n in arr:
				if not is_instance_valid(n) or not n.has_amount():
					continue
				var d := Vector2(n.global_position.x - pos.x, n.global_position.z - pos.z)
				if d.length_squared() <= r_sq:
					out.append(n)
	return out


## A base position set BACK from the shore: walk inland from the first coast point (toward the map
## centre) until the command center's whole footprint sits on land, so the HQ never spawns half on the
## water. Falls back to the furthest-inland land point found if no full fit turns up (small islands).
func _base_position(corner: Vector3, footprint: float) -> Vector3:
	var coast: Vector3 = _terrain.nearest_land(corner)
	if coast == Vector3.ZERO:
		return corner
	var inland := Vector3(-coast.x, 0.0, -coast.z)
	inland = inland.normalized() if inland.length() > 0.01 else Vector3(0.0, 0.0, 1.0)
	var best: Vector3 = coast
	var p: Vector3 = coast
	for i in range(28):
		if _terrain.is_land(p.x, p.z):
			best = p
			if _footprint_on_land(p, footprint):
				return p
		p += inland * 1.0
	return best


## True if (x,z) and a ring at `footprint` around it are all land — i.e. a building of that footprint
## would sit entirely on dry land there (used to set the command center back from the shore).
func _footprint_on_land(p: Vector3, footprint: float) -> bool:
	if not _terrain.is_land(p.x, p.z):
		return false
	for a in range(0, 360, 45):
		var rad: float = deg_to_rad(float(a))
		if not _terrain.is_land(p.x + cos(rad) * footprint, p.z + sin(rad) * footprint):
			return false
	return true


func _setup_faction(guild: int, is_player: bool, hero_deck: Array, hq_pos: Vector3) -> void:
	var fs := EIFactionState.new()
	fs.world = self
	fs.configure(guild, is_player, hero_deck)
	_faction_states[guild] = fs

	# Command center (instant at start).
	var hq := place_building(EILibrary.building_def(&"command_center"), guild, is_player, hq_pos, true)
	fs.hq = hq

	# The player starts with ONLY the command center — build your own barracks (it's in the build bar)
	# to train fighters. The AI still gets a free starting barracks so it can field an army (it does
	# not yet build its own).
	if not is_player:
		var to_hub := Vector3(-hq_pos.x, 0.0, -hq_pos.z)
		to_hub = to_hub.normalized() if to_hub.length() > 0.01 else Vector3(0.0, 0.0, 1.0)
		var bdef := EILibrary.building_def(&"barracks")
		# Clear the command center's (larger) footprint plus the barracks' plus the placement buffer.
		var barracks_gap: float = hq.def.footprint + bdef.footprint + 3.0
		place_building(bdef, guild, is_player, hq_pos + to_hub * barracks_gap, true)

	# Wire civ-tier listeners: each level-up summons a hero, and (only when the faction did NOT author
	# god-unlock research) reveals the next two god abilities. Research-gated factions instead unlock
	# their abilities by researching the SPECIAL cards at the command center (EIFactionState).
	fs.civ.levelup_finished.connect(func(tier: int):
		if not fs.god.research_gated:
			fs.god.unlock_for_tier(tier)
		fs.summon_hero_for_tier(tier))

	# A completed research item re-applies the faction's buffs to its whole standing army immediately.
	fs.civ.research_changed.connect(fs.reapply_research_all)

	# Three starting villagers, spawned toward the map center (inland from a coastal HQ).
	var to_center := Vector3(-hq_pos.x, 0.0, -hq_pos.z)
	to_center = to_center.normalized() if to_center.length() > 0.01 else Vector3(0.0, 0.0, 1.0)
	var perp := Vector3(-to_center.z, 0.0, to_center.x)
	# Spawn clear of the command center's footprint (it's larger now) so villagers don't appear inside it.
	var vill_dist: float = hq.def.footprint + 2.5
	for i in range(3):
		var vpos: Vector3 = hq_pos + to_center * vill_dist + perp * (float(i) - 1.0) * 1.6
		var cost: int = EILibrary.pop_cost_for(Constants.Rarity.COMMON)
		fs.economy.add_pop_used(cost)
		var v := spawn_unit(fs.villager_card(), guild, is_player, vpos)
		if not is_player and v != null:
			var node := nearest_resource_node(vpos, -1)
			if node != null:
				v.command_gather(node)

	# Summon the first hero (COMMON tier).
	fs.summon_hero_for_tier(Constants.Rarity.COMMON)


# ---------------------------------------------------------------------------
# Spawning / placement
# ---------------------------------------------------------------------------

func spawn_unit(card: CardDefinition, faction: int, is_player: bool, pos: Vector3) -> EIUnit:
	var u := EIUnit.new()
	_content_root.add_child(u)
	u.global_position = Vector3(pos.x, get_height_at(pos.x, pos.z), pos.z)
	u.setup(card, faction, is_player, self)
	var fs = faction_state(faction)
	if fs != null:
		fs.apply_research_to_unit(u)
	_units.append(u)
	return u


func place_building(def: EIBuildingDef, faction: int, is_player: bool, pos: Vector3, instant: bool = false) -> EIBuilding:
	_clear_vegetation_at(pos, def.footprint + 0.8)
	var b := EIBuilding.new()
	_content_root.add_child(b)
	# The dock sits at the shoreline: seat its base at the dry-land threshold (just ABOVE the waterline,
	# the same level as the lowest coastal land) so the dock is fully out of the water rather than
	# half-submerged. Everything else stands on the sampled ground.
	var by: float = (EITerrain.WATER_LEVEL + EITerrain.LAND_MARGIN) if def.is_dock else get_height_at(pos.x, pos.z)
	b.global_position = Vector3(pos.x, by, pos.z)
	b.setup(def, faction, is_player, self, instant)
	if def.is_dock and _terrain != null:
		# Face the water and remember a seaward water point where produced ships appear.
		var wdir: Vector3 = _terrain.water_direction(pos.x, pos.z, def.footprint)
		b.rotation.y = atan2(wdir.x, wdir.z)
		var sx: float = pos.x + wdir.x * (def.footprint + 2.0)
		var sz: float = pos.z + wdir.z * (def.footprint + 2.0)
		b.set_water_spawn(_terrain.nearest_water(sx, sz))
	_buildings.append(b)
	return b


## Spawn a water unit (ship) at a water point. Ships live in `_units` like any other unit, so they
## are selectable, fog-tracked, targetable, and counted in population.
func spawn_ship(sdef: EIShipDef, faction: int, is_player: bool, pos: Vector3) -> EIUnit:
	var u := EIUnit.new()
	_content_root.add_child(u)
	u.global_position = Vector3(pos.x, EITerrain.WATER_LEVEL, pos.z)
	u.setup_ship(sdef, faction, is_player, self)
	var fs = faction_state(faction)
	if fs != null:
		fs.apply_research_to_unit(u)
	_units.append(u)
	return u


## Nearest water point to a world position (for snapping ship move/rally targets + fishing spots).
func nearest_water(pos: Vector3) -> Vector3:
	if _terrain == null:
		return pos
	return _terrain.nearest_water(pos.x, pos.z)


## Nearest finished friendly dock to from_pos (where fishing boats deposit their catch), or null.
func find_nearest_dock(faction: int, from_pos: Vector3):
	var best = null
	var best_d: float = INF
	for b in _buildings:
		if not is_instance_valid(b) or b.faction != faction or b.under_construction:
			continue
		if b.def == null or not b.def.is_dock:
			continue
		var d: float = b.global_position.distance_to(from_pos)
		if d < best_d:
			best_d = d
			best = b
	return best


## Remove trees/bushes whose position falls under a building footprint (rocks already block
## placement so they never overlap). Uses the spatial hash, so it never scans the whole forest.
func _clear_vegetation_at(pos: Vector3, radius: float) -> void:
	for n in nodes_near(pos, radius):
		if n.resource_type == EILibrary.ResourceKind.WOOD or n.resource_type == EILibrary.ResourceKind.FOOD:
			n.queue_free()


# ---------------------------------------------------------------------------
# Sim helper API (called by EIUnit / EIBuilding / EIAIController / EIGodAbilities)
# ---------------------------------------------------------------------------

## Surface height for units/picking. Clamped to the waterline so units wade on the water
## surface instead of sinking when they cross shallow water.
func get_height_at(x: float, z: float) -> float:
	if _terrain == null:
		return 0.0
	return maxf(_terrain.height_at(x, z), EITerrain.WATER_LEVEL)


func in_bounds(pos: Vector3) -> bool:
	return absf(pos.x) <= half_size and absf(pos.z) <= half_size


## True if (x,z) is dry land (above the waterline margin). Land units steer with this so only ships
## may travel on water — see EIUnit._move_toward.
func is_land_at(x: float, z: float) -> bool:
	return _terrain != null and _terrain.is_land(x, z)


## Nearest land point to `pos` (walking toward map center, ring-search fallback). A land-unit move
## ordered onto water snaps here, so it walks to the shore instead of sliding along the coastline.
func nearest_land_point(pos: Vector3) -> Vector3:
	if _terrain == null:
		return pos
	var land: Vector3 = _terrain.nearest_land(pos)
	return land if land != Vector3.ZERO else pos


## True if a building of the given footprint can be placed at pos (in-bounds and not overlapping
## an existing building or resource node).
func can_place_building(pos: Vector3, footprint: float, requires_shoreline: bool = false) -> bool:
	return placement_reason(pos, footprint, requires_shoreline) == ""


## "" if a building of the given footprint can be placed at pos, else a short reason why not
## (drives the red placement-ghost error text). Shoreline buildings (the dock) need a coast cell
## under the footprint instead of solid land.
func placement_reason(pos: Vector3, footprint: float, requires_shoreline: bool = false) -> String:
	if not in_bounds(pos):
		return "Out of bounds"
	if _terrain != null:
		if requires_shoreline:
			if not _terrain.is_shoreline(pos.x, pos.z, footprint):
				return "Must build on a shoreline"
		elif not _terrain.is_land(pos.x, pos.z):
			return "Cannot build on water"
	# Must be able to SEE the spot — no building blind into the fog of war.
	if _fog != null and not _fog.is_visible_now(pos):
		return "Cannot build in fog"
	for b in _buildings:
		if not is_instance_valid(b):
			continue
		# Require a clear BUFFER beyond the two footprints so buildings never sit flush against each
		# other (the placement ghost draws this radius as a ring — see EIPlacement).
		if b.global_position.distance_to(pos) < (footprint + b.def.footprint + PLACEMENT_BUFFER):
			return "Too close to a building"
	# Only rock/ore clusters block (trees/bushes under the footprint are cleared on placement).
	for n in _blocking_nodes:
		if is_instance_valid(n) and n.global_position.distance_to(pos) < footprint + 0.8:
			return "Blocked by resources"
	return ""


func player_economy() -> EIEconomy:
	return economy(player_faction)


func player_state() -> EIFactionState:
	return faction_state(player_faction)


func get_all_buildings() -> Array[EIBuilding]:
	var out: Array[EIBuilding] = []
	for b in _buildings:
		if is_instance_valid(b):
			out.append(b)
	return out


## Show/hide the faction-colored perimeter border on every building at once — the match controller
## reveals them all while a building is being placed so the player sees every keep-out border. Only
## currently-visible (un-fogged) buildings are revealed; a hide always applies.
func set_all_building_perimeters(v: bool) -> void:
	for b in _buildings:
		if is_instance_valid(b):
			b.set_perimeter_visible(v and b.visible)


func get_resource_nodes() -> Array[EIResourceNode]:
	var out: Array[EIResourceNode] = []
	for n in _resource_nodes:
		if is_instance_valid(n) and n.has_amount():
			out.append(n)
	return out


func faction_state(faction: int) -> EIFactionState:
	return _faction_states.get(faction, null)


func economy(faction: int) -> EIEconomy:
	var fs: EIFactionState = faction_state(faction)
	return fs.economy if fs != null else null


func deposit(faction: int, res: int, amount: int) -> void:
	if amount <= 0:
		return
	var fs: EIFactionState = faction_state(faction)
	if fs == null or fs.economy == null:
		return
	# Efficient Processing research (DEPOSIT_BONUS) adds a flat bonus to every deposited resource stack.
	fs.economy.add(res, amount + fs.deposit_bonus())


## Harvest-speed multiplier for a `faction` unit gathering at `pos`: 1.0 normally, boosted by the
## strongest friendly camp / command-center AURA whose field covers the point (camps +10%, command
## centers +20%). Auras don't stack — only the single best one applies. Cheap: one pass over the
## (few) buildings, filtered to the faction's aura buildings.
func harvest_multiplier_at(faction: int, pos: Vector3) -> float:
	var best_bonus: float = 0.0
	for b in _buildings:
		if not is_instance_valid(b) or b.faction != faction or b.under_construction:
			continue
		var bonus: float = b.aura_bonus()
		if bonus <= best_bonus:
			continue  # can't beat the best aura found so far (or this building has none)
		if b.global_position.distance_to(pos) <= b.aura_radius():
			best_bonus = bonus
	return 1.0 + best_bonus


## Move-speed multiplier for a `faction` unit standing at `pos`: 1.0 normally, or 1 + the faction's
## researched aura move bonus (Dirt/Cobblestone Roads) while the point lies inside a friendly camp/CC
## aura. Short-circuits to 1.0 when the faction hasn't researched any aura-move bonus, so no building
## scan happens until the research exists.
func aura_move_multiplier_at(faction: int, pos: Vector3) -> float:
	var fs: EIFactionState = faction_state(faction)
	if fs == null:
		return 1.0
	var bonus: float = fs.aura_move_bonus()
	if bonus <= 0.0:
		return 1.0
	return (1.0 + bonus) if _aura_covers(faction, pos) else 1.0


## Carry-capacity multiplier for a `faction` unit gathering at `pos`: 1.0 normally, or the faction's
## researched aura carry multiplier (Carts) while the point lies inside a friendly camp/CC aura.
## Short-circuits to 1.0 when no aura-carry research exists.
func aura_carry_multiplier_at(faction: int, pos: Vector3) -> float:
	var fs: EIFactionState = faction_state(faction)
	if fs == null:
		return 1.0
	var mult: float = fs.aura_carry_mult()
	if mult <= 1.0:
		return 1.0
	return mult if _aura_covers(faction, pos) else 1.0


## True if any finished friendly camp / command-center aura covers `pos` (shared by the aura move /
## carry multipliers above — the same coverage test harvest_multiplier_at uses).
func _aura_covers(faction: int, pos: Vector3) -> bool:
	for b in _buildings:
		if not is_instance_valid(b) or b.faction != faction or b.under_construction:
			continue
		if b.aura_bonus() > 0.0 and b.global_position.distance_to(pos) <= b.aura_radius():
			return true
	return false


## Nearest finished friendly drop-off (a camp or the command center) that accepts at least ONE of the
## given resource kinds (to from_pos). A carrying worker returns its (possibly mixed) load here — camps
## / command centers accept all four, a dock only food — so this lands the load somewhere valid.
func find_nearest_dropoff(faction: int, kinds: Array, from_pos: Vector3):
	var best = null
	var best_d: float = INF
	for b in _buildings:
		if not is_instance_valid(b) or b.faction != faction or b.under_construction:
			continue
		if not _accepts_any(b, kinds):
			continue
		var d: float = b.global_position.distance_to(from_pos)
		if d < best_d:
			best_d = d
			best = b
	return best


## True if building `b` accepts any of the resource kinds in `kinds` (delegates to EIBuilding.accepts_
## resource — command centers accept all four, camps their listed set, docks only food).
func _accepts_any(b, kinds: Array) -> bool:
	for k in kinds:
		if b.accepts_resource(k):
			return true
	return false


func nearest_resource_node(pos: Vector3, res: int) -> EIResourceNode:
	# Grow the search radius until a (matching) node turns up — usually the first ring hits, so this
	# is O(local cells), not O(all 12 000 nodes).
	for radius in [16.0, 40.0, 90.0, 180.0, half_size * 2.0]:
		var best: EIResourceNode = null
		var best_d: float = radius
		for n in nodes_near(pos, radius):
			if res >= 0 and n.resource_type != res:
				continue
			var d: float = Vector2(n.global_position.x - pos.x, n.global_position.z - pos.z).length()
			if d < best_d:
				best_d = d
				best = n
		if best != null:
			return best
	return null


## True if a ship may begin fishing at `pos`: no OTHER fishing boat's bubble (radius each) overlaps,
## so fishing boats can't be stacked on one spot — each needs its own patch of open sea. This caps
## how much food a contested coastline yields and stops early fishing-boat spam.
func fishing_spot_clear(asker, pos: Vector3, radius: float) -> bool:
	var min_d: float = radius * 2.0
	for u in _units:
		if u == asker or not is_instance_valid(u) or not u.is_alive():
			continue
		if u.is_ship and u.is_fishing():
			if Vector2(u.fish_point.x - pos.x, u.fish_point.z - pos.z).length() < min_d:
				return false
	return true


## Rebuild the unit spatial hash if it hasn't been built yet this physics frame. Cheap (one O(n) pass)
## and amortized across every unit query that frame.
func _ensure_unit_grid() -> void:
	var frame: int = Engine.get_physics_frames()
	if _unit_grid_frame == frame:
		return
	_unit_grid_frame = frame
	_unit_grid.clear()
	for u in _units:
		if not is_instance_valid(u):
			continue
		var cell: Vector2i = _cell_of(u.global_position)
		if not _unit_grid.has(cell):
			_unit_grid[cell] = []
		_unit_grid[cell].append(u)


## Living, non-garrisoned LAND units within `radius` of `pos`, excluding `exclude` — for unit-vs-unit
## separation steering. Reads the per-frame unit grid (local cells only), not the whole unit list, so
## per-unit separation stays cheap at RTS counts; ships are excluded (water domain).
func units_near(pos: Vector3, radius: float, exclude = null) -> Array:
	_ensure_unit_grid()
	var out: Array = []
	var r_sq: float = radius * radius
	var cr: int = int(ceil(radius / NODE_CELL))
	var cc: Vector2i = _cell_of(pos)
	for dz in range(-cr, cr + 1):
		for dx in range(-cr, cr + 1):
			for u in _unit_grid.get(Vector2i(cc.x + dx, cc.y + dz), []):
				if u == exclude or not is_instance_valid(u) or not u.is_alive() or u.garrisoned or u.is_ship:
					continue
				var ddx: float = u.global_position.x - pos.x
				var ddz: float = u.global_position.z - pos.z
				if ddx * ddx + ddz * ddz <= r_sq:
					out.append(u)
	return out


## Nearest enemy unit to `unit` within radius (no buildings — keeps villagers from being hunted).
## Local-cell scan over the per-frame unit grid.
func acquire_target(unit: EIUnit, radius: float):
	return acquire_enemy_unit(unit.faction, unit.global_position, radius)


## Nearest enemy (non-`faction`) targetable unit to a world position within radius. Used by idle-unit
## auto-aggro and garrisoned-outpost projectile fire. Local-cell scan over the per-frame unit grid.
func acquire_enemy_unit(faction: int, from_pos: Vector3, radius: float):
	_ensure_unit_grid()
	var best = null
	var best_d_sq: float = radius * radius
	var cr: int = int(ceil(radius / NODE_CELL))
	var cc: Vector2i = _cell_of(from_pos)
	for dz in range(-cr, cr + 1):
		for dx in range(-cr, cr + 1):
			for u in _unit_grid.get(Vector2i(cc.x + dx, cc.y + dz), []):
				if not is_instance_valid(u) or not u.is_targetable() or u.faction == faction:
					continue
				# Full 3D squared distance (matches the original distance_to test); the planar cell
				# range above is a safe superset since 3D distance >= planar distance.
				var d_sq: float = u.global_position.distance_squared_to(from_pos)
				if d_sq < best_d_sq:
					best_d_sq = d_sq
					best = u
	return best


## Free list of spent projectiles, reused so continuous ranged/ship/outpost fire doesn't churn nodes.
var _projectile_pool: Array[EIProjectile] = []


## Spawn an outpost projectile that homes to `target` and deals `damage` on arrival. Reuses a pooled
## bolt when one is free (mesh + color material are shared statically, so this allocates nothing in
## the common case).
func spawn_projectile(from_pos: Vector3, target, damage: int, color: Color, source = null) -> void:
	var p: EIProjectile
	if _projectile_pool.is_empty():
		p = EIProjectile.new()
		p.recycler = Callable(self, "_recycle_projectile")
		_content_root.add_child(p)
	else:
		p = _projectile_pool.pop_back()
		p.visible = true
		p.set_physics_process(true)
	p.global_position = from_pos
	p.setup(target, damage, color, source)


## Return a spent bolt to the pool (called by EIProjectile._expire) instead of freeing it.
func _recycle_projectile(p: EIProjectile) -> void:
	if not is_instance_valid(p):
		return
	p.visible = false
	p.set_physics_process(false)
	_projectile_pool.append(p)


## A brief RED "hit spark" sphere at pos — shown wherever a unit or building takes damage so the
## player can see combat actually landing (called from EIUnit/EIBuilding.take_hit). Cheap: one
## low-poly unshaded sphere that scales up and fades, then frees itself.
func spawn_hit_spark(pos: Vector3) -> void:
	if not ParticleQuality.can_spawn(&"empire"): return
	var mi := MeshInstance3D.new()
	mi.mesh = _hit_spark_mesh()  # shared geometry; only the fading material is per-instance
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.22, 0.18, 0.85)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.2, 0.15)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	_content_root.add_child(mi)
	mi.global_position = pos
	ParticleQuality.track(mi, &"empire")
	var tw := mi.create_tween()
	tw.tween_property(mi, "scale", Vector3.ONE * 1.6, 0.25)
	tw.parallel().tween_property(mat, "albedo_color:a", 0.0, 0.25)
	tw.tween_callback(mi.queue_free)


## Shared hit-spark sphere (radius 0.5, low-poly), built once. The spark's material can't be shared
## (its alpha is tweened per spark, and the Compatibility renderer doesn't support per-instance
## GeometryInstance3D.transparency), but the geometry is identical every time.
static var _spark_mesh: SphereMesh = null
static func _hit_spark_mesh() -> SphereMesh:
	if _spark_mesh == null:
		var sph := SphereMesh.new()
		sph.radius = 0.5
		sph.height = 1.0
		sph.radial_segments = 8
		sph.rings = 4
		_spark_mesh = sph
	return _spark_mesh


## Brief floating world text (resource name on harvest, garrison confirmation, etc.).
func spawn_floating_text(pos: Vector3, text: String, color: Color = Color.WHITE) -> void:
	var lbl := Label3D.new()
	lbl.text = text
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.font_size = 28
	lbl.outline_size = 8
	lbl.modulate = color
	lbl.fixed_size = true
	lbl.no_depth_test = true
	_content_root.add_child(lbl)
	lbl.global_position = pos
	var tw := lbl.create_tween()
	tw.tween_property(lbl, "global_position", pos + Vector3(0.0, 2.2, 0.0), 0.9)
	tw.parallel().tween_property(lbl, "modulate:a", 0.0, 0.9)
	tw.tween_callback(lbl.queue_free)


func get_units(faction: int) -> Array:
	var out: Array = []
	for u in _units:
		if is_instance_valid(u) and u.is_alive() and u.faction == faction:
			out.append(u)
	return out


## Every live unit NOT owned by the player — across all enemy factions (there can be several on
## FASTEST8). The match controller's hover/target picks iterate this instead of a single enemy guild.
func get_enemy_units() -> Array:
	var out: Array = []
	for u in _units:
		if is_instance_valid(u) and u.is_alive() and u.faction != player_faction:
			out.append(u)
	return out


## The AI-controlled factions in the match (one per occupied spoke on FASTEST8).
func all_enemy_factions() -> Array:
	return _enemy_factions.duplicate()


func get_units_by_role(faction: int, role: int) -> Array:
	var out: Array = []
	for u in _units:
		if is_instance_valid(u) and u.is_alive() and u.faction == faction and u.role == role:
			out.append(u)
	return out


func get_combat_units(faction: int) -> Array:
	var out: Array = []
	for u in _units:
		if is_instance_valid(u) and u.is_alive() and u.faction == faction and u.role != EIUnit.Role.VILLAGER:
			out.append(u)
	return out


## Idle villagers owned by `faction` (not gathering / building / moving / garrisoned) — for the HUD's
## Idle Villager button, which jumps the camera+selection to one so the player can put it to work.
func get_idle_villagers(faction: int) -> Array:
	var out: Array = []
	for u in _units:
		if not is_instance_valid(u) or not u.is_alive() or u.faction != faction:
			continue
		if u.role == EIUnit.Role.VILLAGER and not u.garrisoned and u.state == EIUnit.State.IDLE:
			out.append(u)
	return out


func enemy_hq(faction: int):
	for b in _buildings:
		if is_instance_valid(b) and b.faction != faction and b.is_command_center():
			return b
	# Fall back to any enemy building.
	for b in _buildings:
		if is_instance_valid(b) and b.faction != faction:
			return b
	return null


func enemy_hq_pos(faction: int) -> Vector3:
	var hq = enemy_hq(faction)
	return hq.global_position if hq != null else Vector3.ZERO


## Nearest friendly building still UNDER CONSTRUCTION within `radius` of `pos`, excluding `exclude`.
## Lets a unit that just finished a build hop to the next nearby construction site (within sight)
## instead of going idle — only construction sites qualify (repairs aren't auto-sought).
func nearest_construction(faction: int, pos: Vector3, radius: float, exclude = null) -> EIBuilding:
	var best: EIBuilding = null
	var best_d: float = radius
	for b in _buildings:
		if not is_instance_valid(b) or b == exclude or b.faction != faction or not b.under_construction:
			continue
		var d: float = b.global_position.distance_to(pos)
		if d < best_d:
			best_d = d
			best = b
	return best


## First finished barracks owned by `faction` (where that faction summons fighters), or null.
func find_barracks(faction: int) -> EIBuilding:
	for b in _buildings:
		if is_instance_valid(b) and b.faction == faction and not b.under_construction \
				and b.def != null and b.def.is_barracks:
			return b
	return null


## Damage enemies (or heal friendlies) within def.radius of pos.
func apply_area_effect(caster_faction: int, pos: Vector3, def: EIGodAbilityDef) -> void:
	_spawn_blast_fx(pos, def.radius, def.is_heal)
	for u in _units:
		if not is_instance_valid(u) or not u.is_alive():
			continue
		if u.global_position.distance_to(pos) > def.radius:
			continue
		if def.is_heal:
			if u.faction == caster_faction:
				u.current_hp = mini(u.current_hp + def.power, u.max_hp)
		else:
			if u.faction != caster_faction:
				u.take_hit(def.power, null)
	# God damage also hits enemy buildings.
	if not def.is_heal:
		for b in _buildings:
			if is_instance_valid(b) and b.faction != caster_faction and b.global_position.distance_to(pos) <= def.radius:
				b.take_hit(int(def.power / 2), null)


func _spawn_blast_fx(pos: Vector3, radius: float, is_heal: bool) -> void:
	if not ParticleQuality.can_spawn(&"empire"): return
	var sph := SphereMesh.new()
	sph.radius = radius
	sph.height = radius * 2.0
	sph.radial_segments = 12
	sph.rings = 6
	var mi := MeshInstance3D.new()
	mi.mesh = sph
	var mat := StandardMaterial3D.new()
	mat.albedo_color = (Color(0.3, 1.0, 0.4, 0.4) if is_heal else Color(1.0, 0.4, 0.2, 0.4))
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = mat
	_content_root.add_child(mi)
	mi.global_position = pos + Vector3(0.0, 0.5, 0.0)
	ParticleQuality.track(mi, &"empire")
	var tw := mi.create_tween()
	tw.tween_property(mi, "scale", Vector3.ONE * 1.4, 0.4)
	tw.parallel().tween_property(mat, "albedo_color:a", 0.0, 0.4)
	tw.tween_callback(mi.queue_free)


# ---------------------------------------------------------------------------
# Death bookkeeping + victory
# ---------------------------------------------------------------------------

func report_unit_died(unit: EIUnit) -> void:
	_units.erase(unit)
	var eco: EIEconomy = economy(unit.faction)
	if eco != null:
		eco.add_pop_used(-unit.pop_cost)
	# Heroes come back: queue a fresh (level-1) respawn on a cooldown. Skipped once the match is over, so
	# a hero dying on the final blow doesn't schedule a respawn into a finished match. Ships are Role.SHIP
	# (never HERO), and only card-backed heroes can be re-summoned, so the guards cover both.
	if not _over and unit.role == EIUnit.Role.HERO and unit.definition != null:
		_hero_respawns.append({
			"faction": unit.faction,
			"card": unit.definition,
			"remaining": EILibrary.HERO_RESPAWN_SECONDS,
		})


## Tick down queued hero respawns; when one elapses, re-summon that hero fresh at level 1 near its
## faction's HQ (a death wipes all of the hero's levels/XP). Iterates back-to-front so finished entries
## can be removed in place. The respawn is dropped if the faction no longer exists.
func _tick_hero_respawns(delta: float) -> void:
	var i: int = _hero_respawns.size() - 1
	while i >= 0:
		var entry: Dictionary = _hero_respawns[i]
		entry["remaining"] = float(entry["remaining"]) - delta
		if entry["remaining"] <= 0.0:
			_hero_respawns.remove_at(i)
			var fs: EIFactionState = faction_state(int(entry["faction"]))
			if fs != null:
				fs.respawn_hero(entry["card"])
		i -= 1


func report_building_died(b: EIBuilding) -> void:
	_buildings.erase(b)
	if b.is_command_center():
		# If the faction's DEFAULT command center fell, promote the next highest-level surviving one so
		# the bottom-bar Research / Level Up (which act on the default HQ) keep working.
		var fs: EIFactionState = faction_state(b.faction)
		if fs != null and fs.hq == b:
			fs.hq = best_command_center(b.faction)
		_check_victory()


## The highest-level living command center of a faction — the auto-pick for the default HQ when the
## current default is destroyed. Null when the faction has no command center left. (Command centers
## are all level 1 today; the level sort future-proofs it and ties resolve to the first found.)
func best_command_center(faction: int) -> EIBuilding:
	var best: EIBuilding = null
	for b in _buildings:
		if not is_instance_valid(b) or b.faction != faction or not b.is_command_center():
			continue
		if best == null or b.level > best.level:
			best = b
	return best


## Convert a finished, max-level camp into a brand-new (level-1) command center at the same spot — the
## camp's "Upgrade to Command Center" 60 s task completing. The camp is removed and a command center
## placed in its place (instant). The new command center is NOT made the default HQ (the player can pick
## it via its popup's "Set as Default HQ"); it carries the larger command-center aura automatically.
func convert_camp_to_command_center(camp: EIBuilding) -> void:
	if camp == null or not is_instance_valid(camp):
		return
	var fac: int = camp.faction
	var is_player: bool = camp.is_player
	var pos: Vector3 = camp.global_position
	# Drop the camp first so the new (larger) command center can occupy the same footprint cleanly.
	_buildings.erase(camp)
	camp.queue_free()
	place_building(EILibrary.building_def(&"command_center"), fac, is_player, pos, true)
	spawn_floating_text(pos + Vector3(0.0, 4.0, 0.0), "Command Center!", EILibrary.faction_fill_color(fac))


func on_building_finished(b: EIBuilding) -> void:
	grant_building_pop(b)


## Grant a building's population contribution (pop_provided) to its faction's cap. Called once when
## the building finishes construction AND again on each level-up, so levelling a tent raises the pop
## cap by pop_provided (5) per level. Buildings with pop_provided == 0 are a no-op.
func grant_building_pop(b: EIBuilding) -> void:
	var eco: EIEconomy = economy(b.faction)
	if eco != null and b.def != null and b.def.pop_provided > 0:
		eco.add_pop_cap(b.def.pop_provided)


func _check_victory() -> void:
	if _over:
		return
	var player_has_hq: bool = false
	var enemy_has_hq: bool = false
	for b in _buildings:
		if not is_instance_valid(b) or not b.is_command_center():
			continue
		if b.faction == player_faction:
			player_has_hq = true
		else:  # any non-player faction still holding a command center keeps the match alive
			enemy_has_hq = true
	if not enemy_has_hq:
		_over = true
		match_over.emit(true)
	elif not player_has_hq:
		_over = true
		match_over.emit(false)


# ---------------------------------------------------------------------------
# Tick
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	if _over:
		return
	for fs in _faction_states.values():
		fs.civ.tick(delta)
		fs.god.tick(delta)
	for ai in _ai_controllers:
		ai.tick(delta)
	_tick_hero_respawns(delta)
	_fog_t -= delta
	if _fog_t <= 0.0:
		_fog_t = EIFogOfWar.UPDATE_INTERVAL
		_update_fog()


# ---------------------------------------------------------------------------
# Fog of war
# ---------------------------------------------------------------------------

## Recompute vision from the player's units/buildings, then hide everything the player can't see:
## enemy units (only while currently in sight), enemy buildings + resource nodes (until explored).
func _update_fog() -> void:
	if _fog == null:
		return
	var sources: Array = []
	for u in _units:
		if not is_instance_valid(u) or not u.is_alive() or u.faction != player_faction or u.garrisoned:
			continue
		var r: float = VISION_HERO if u.role == EIUnit.Role.HERO else VISION_UNIT
		sources.append({"pos": u.global_position, "radius": r})
	for b in _buildings:
		if not is_instance_valid(b) or b.faction != player_faction:
			continue
		var br: float = VISION_HQ if b.is_command_center() else VISION_BUILDING
		sources.append({"pos": b.global_position, "radius": br})
	_fog.update_vision(sources)
	_apply_fog_visibility()


func _apply_fog_visibility() -> void:
	for u in _units:
		if not is_instance_valid(u) or u.faction == player_faction or u.garrisoned:
			continue
		u.visible = _fog.is_visible_now(u.global_position)
	for b in _buildings:
		if not is_instance_valid(b):
			continue
		if b.faction == player_faction:
			b.visible = true
		else:
			# Reveal an enemy building only once it has actually been in the player's CURRENT vision, then
			# keep it as a sticky snapshot. Gating on explored_at(pos) alone leaked buildings the enemy
			# raised on previously-explored-but-now-fogged ground — the player could hover/see a structure
			# they never actually witnessed. ever_seen latches on first sighting (AoE-style memory).
			if not b.ever_seen and _fog.is_visible_now(b.global_position):
				b.ever_seen = true
			b.visible = b.ever_seen
	# Resource nodes (incl. the batched-forest trees) reveal once explored, then stay as a map-memory
	# snapshot. Trees live in the MultiMesh forest, so set_fog_visible reveals THAT, not the node.
	# Static resources need another scan only when knowledge or the resource roster changes.
	if _resource_fog_generation != _fog.explored_generation or _resource_fog_count != _resource_nodes.size():
		_resource_fog_generation = _fog.explored_generation
		_resource_fog_count = _resource_nodes.size()
		for n in _resource_nodes:
			if is_instance_valid(n):
				n.set_fog_visible(_fog.explored_at(n.global_position))


## Read-only fog accessor (the match controller uses it to filter hover/target picks).
func fog() -> EIFogOfWar:
	return _fog
