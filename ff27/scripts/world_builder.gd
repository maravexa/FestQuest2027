## WorldBuilder — instantiates all buildings, gates, props, and paths at runtime.
## Added as a child of the overworld scene, runs after TerrainGenerator.
class_name WorldBuilder
extends Node3D

const TOON_SHADER: Shader = preload("res://ff27/shaders/toon.gdshader")
const EMISSIVE_SHADER: Shader = preload("res://ff27/shaders/emissive.gdshader")

## Meta key stamped on every spawned world object once the build finishes. The value
## is the object's deterministic build-order index — stable across launches because the
## whole world is generated from a fixed seed in a fixed order — so build mode's Delete
## tool can record a removed object and re-remove it after this rebuilds on the next run.
const WORLD_OBJECT_ID_META: StringName = &"world_object_id"

## Emitted once _build_world() has finished spawning and stamping every object, so the
## BuildModeController can replay any persisted scenery deletions against a complete world.
signal world_built

## True after _build_world() completes. Lets a late listener (one that connected after
## the build already finished) apply persisted deletions immediately instead of waiting.
var _world_built: bool = false

## Which content profile this map builds. &"full" spawns the festival's authored content
## (landmarks, guild offices, gates, props, paths, NPCs, shopkeepers, terminals) plus the
## map-agnostic layers; &"scatter" — used by the procedural map scenes — skips the authored
## content, keeping only what derives from the active MapDefinition and the painted masks
## (one mushroom per cell + the vegetation / path-NPC scatter).
@export var profile: StringName = &"full"

## Uniform scale applied to all buildings (landmarks + guild offices). Their scene
## origins sit at the base (y=0), so scaling grows them upward from the ground.
const BUILDING_SCALE: float = 3.0

## Hero landmarks (the Castle / Imperial Palace and the Mages Tower / Mages Spire)
## stand twice as large as the other guild buildings.
const LANDMARK_SCALE_MULT: float = 2.0

## Gates stand three times larger than their authored size.
const GATE_SCALE: float = 3.0

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _terrain: TerrainGenerator

## Vegetation scatter tuning. Candidates are tried on a jittered grid `VEG_SPACING` world
## units apart (25× the original 7.0 spacing's candidate density — retuned down from the
## 100× experiment after GPU profiling, which still reads as thick growth without drowning
## the renderer); each spawns only where the terrain's painted vegetation mask says it may
## (probabilistically, so painted edges thin out naturally). Sizes vary across the whole
## growth-unit range (SceneAssetRegistry, 1–5 units = 50%–250% scale) to read as different
## ages — and the size tells the player the exact harvest yield.
## NOTE: changing VEG_SPACING reshuffles the deterministic scatter, so persisted build-mode
## deletions of scattered plants re-resolve to different plants (same accepted behavior as
## repainting the vegetation mask — see _regenerate_scatter).
const VEG_SPACING: float = 1.4          # * WORLD_SCALE — distance between scatter candidates
const VEG_JITTER: float = 0.45          # fraction of spacing each candidate is randomly nudged
const VEG_MASK_MIN: float = 0.05        # below this mask value a candidate is skipped outright
## Global spawn-probability multiplier on top of the painted mask value (mirrors
## PATH_NPC_DENSITY). A finer knob than VEG_SPACING: halving it halves the plant count
## without reshuffling candidate positions. Validate changes with Pause → Performance.
const VEG_DENSITY: float = 1.0

## Visual cull distances for scattered content, in world units. Beyond `*_VISIBILITY_RANGE`
## (plus a hysteresis margin so instances at the boundary don't flicker) the renderer skips
## an instance entirely. The pop is softened by the depth fog — DayNightCycle's day-phase
## fog_density keyframe is tuned so the cull boundary sits inside the fog haze; retune them
## together. The range is camera-to-instance distance, so growth rescales never need the
## culling reapplied. Path NPCs cull farther out than foliage: they're sparse and humanoid,
## so a nearer pop would be noticed.
const VEG_VISIBILITY_RANGE: float = 200.0
const NPC_VISIBILITY_RANGE: float = 300.0
const VEG_VISIBILITY_MARGIN: float = 20.0

## A dedicated RNG for vegetation, seeded independently of `_rng` so the deterministic
## vegetation layout never shifts when other (non-vegetation) placement counts change, and so
## a regeneration reproduces the exact same scatter for an unchanged mask.
var _veg_rng: RandomNumberGenerator = RandomNumberGenerator.new()
## The vegetation objects currently spawned, so a regeneration can clear them without
## disturbing the rest of the world. They are also direct children of this node (stamped with
## WORLD_OBJECT_ID_META) so the build-mode Delete / harvest tools treat them like any scenery.
var _veg_nodes: Array[Node3D] = []
## Cache of loaded vegetation PackedScenes, keyed by res:// path, so a regeneration doesn't
## reload the same scene repeatedly.
var _veg_scene_cache: Dictionary = {}

## RNG for the vegetation that sprouts DURING play (VegetationGrowth asks for fresh 1-unit
## plants twice per day/night cycle). Randomised, not seeded: runtime sprouts are ephemeral
## ambience — they are never persisted, so they don't need the deterministic layout the
## build-time scatter gets from _veg_rng.
var _runtime_veg_rng: RandomNumberGenerator = RandomNumberGenerator.new()

## Mushroom placement. Unlike vegetation (scattered en masse from the painted mask) mushrooms are
## placed ONE-per-zone like NPCs: one mushroom per cell, its species drawn from the cell's territory
## table (ZoneData.mushroom_spawn_tables). Its own RNG, seeded independently so the mushroom layout
## is deterministic across launches and never shifts when unrelated placement counts change.
const MUSHROOM_SEED: int = 6373
var _mushroom_rng: RandomNumberGenerator = RandomNumberGenerator.new()

## Path-NPC scatter tuning. Mirrors the vegetation scatter but feeds the terrain's painted PATH mask
## and a single global NPC table (NPCData.path_table) instead of the per-zone vegetation table. NPCs
## are people, not foliage, so they aren't size-varied and they spawn far more sparsely than
## vegetation (PATH_NPC_DENSITY), giving "a chance" of a villager rather than a wall of them. Unlike
## vegetation they are NOT excluded from path corridors — the painted path IS where they belong.
const PATH_NPC_SPACING: float = 7.0     # * WORLD_SCALE — distance between scatter candidates
const PATH_NPC_JITTER: float = 0.45     # fraction of spacing each candidate is randomly nudged
const PATH_MASK_MIN: float = 0.05       # below this mask value a candidate is skipped outright
const PATH_NPC_DENSITY: float = 0.35    # spawn probability scale, keeping painted paths sparsely peopled
const PATH_NPC_SEED: int = 7919         # fixed so the path-NPC scatter is deterministic across launches
## The generic villager scene every path NPC uses; they differ only by guild colour and barks (set
## from the path table before the node enters the tree, exactly like NPCSpawner's villagers).
const PATH_NPC_SCENE: PackedScene = preload("res://ff27/scenes/npc/npc.tscn")

## A dedicated RNG for the path NPCs, seeded independently of the others so their deterministic
## scatter never shifts when unrelated placement counts change and a regeneration reproduces the
## exact same villagers for an unchanged path mask.
var _path_rng: RandomNumberGenerator = RandomNumberGenerator.new()
## The path NPCs currently spawned, tracked so a regeneration can clear them without disturbing the
## rest of the world. Direct children of this node (stamped with WORLD_OBJECT_ID_META) so the
## build-mode Delete tool treats them like any scenery.
var _path_npc_nodes: Array[Node3D] = []


func _ready() -> void:
	# Joined so MapContext (and build mode's Delete tool) can resolve the active map's
	# world builder regardless of nesting. The terrain lookup stays a sibling resolve:
	# terrain and world builder travel together inside the map, so it survives the split.
	add_to_group("world_builder")
	_rng.seed = 42
	_runtime_veg_rng.randomize()
	_terrain = get_parent().get_node_or_null("TerrainGenerator")
	# The growth ticker lives BESIDE this node (a sibling under the map root), never as a
	# child — children carry positional build-order ids that an extra sibling would shift.
	var growth: VegetationGrowth = VegetationGrowth.new()
	growth.name = "VegetationGrowth"
	growth.world_builder = self
	get_parent().add_child.call_deferred(growth)
	call_deferred("_build_world")


func _build_world() -> void:
	await get_tree().physics_frame
	# The authored content below hardcodes festival coordinates and rosters, so only the
	# &"full" profile builds it. Mushrooms derive from the active MapDefinition, so the
	# &"scatter" profile keeps them — placed in the same build-order slot (before the
	# scatter tail) so each profile's world-object ids stay deterministic.
	if profile == &"full":
		_build_landmarks()
		_build_guild_offices()
		_build_gates()
		_build_props()
		_build_paths()
		_build_npcs()
		_build_mushrooms()
		_build_shopkeepers()
		_build_terminals()
	else:
		_build_mushrooms()
	# Vegetation and path NPCs are scattered last so their build-order ids occupy the tail of the
	# index range; a regeneration only reshuffles that tail (always rebuilt in this same order —
	# vegetation then path NPCs — see _regenerate_scatter), leaving every other object's id stable.
	_build_vegetation()
	_build_path_npcs()
	_stamp_world_objects()
	_world_built = true
	world_built.emit()


## Stamps every spawned object with its build-order index so the build-mode Delete tool
## has a stable handle to persist scenery removals. The index is deterministic: the world
## is generated from a fixed seed in a fixed order, so the Nth child is always the same
## logical object from one launch to the next.
func _stamp_world_objects() -> void:
	var children: Array[Node] = get_children()
	for i in range(children.size()):
		var child: Node = children[i]
		if child is Node3D:
			child.set_meta(WORLD_OBJECT_ID_META, i)


## True once the world has finished generating (see `world_built`).
func is_world_built() -> bool:
	return _world_built


func _get_terrain_height(world_pos: Vector3) -> float:
	# Sample the terrain's own deformed vertex grid rather than physics-raycasting for the
	# ground. Physics layer 1 holds the props and harvestables as well as the terrain, so a
	# downward ray could land on another object's collider — or, when re-anchoring a plant
	# after a growth rescale, on the plant's OWN collider, seating its bottom at its previous
	# top and ratcheting it upward pass after pass until it floated above the player's head.
	# The vertex-grid sample is the ground plane by definition (base elevation + sculpt
	# offsets, the exact data the rendered mesh is built from), so objects pin to it exactly.
	if _terrain:
		return _terrain.get_height_at(world_pos.x, world_pos.z)
	# Fallback (no terrain sibling): raycast the world. The ray must start ABOVE the tallest
	# terrain and end BELOW the lowest, or it begins underground on the elevated zones and
	# misses entirely — falling back to the caller's y and leaving objects floating
	# (buildings) or sunk (props).
	var space_state: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var ray_top: float = ZoneData.get_max_elevation() + 100.0
	var ray_bottom: float = -100.0
	var ray_origin: Vector3 = Vector3(world_pos.x, ray_top, world_pos.z)
	var ray_end: Vector3 = Vector3(world_pos.x, ray_bottom, world_pos.z)
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(ray_origin, ray_end)
	query.collision_mask = 1  # terrain layer
	var result: Dictionary = space_state.intersect_ray(query)
	if result:
		return result.position.y
	return world_pos.y  # fallback to original if ray misses


# ── Ground Anchoring ─────────────────────────────────────────────────────────────

## Drops any scene object so the bottom edge of its visual bounds rests exactly on
## the ground plane. This is the single chokepoint every placement routes through:
## it replaces the fragile assumption that an object's origin sits precisely at its
## base — the thing that left objects floating above (or sunk into) the terrain.
##
##   1. Find the bottom edge — the minimum Y of the merged AABB of every mesh under
##      the object, in the object's local space and scaled by the object's scale.
##   2. Find the ground plane coordinate at the object's X/Z via a downward ray.
##   3. Anchor the object so bottom_edge == ground by lifting its origin by the
##      bottom-edge offset.
##
## The object's scale (and any rotation) must be set before calling this.
func _anchor_to_ground(node: Node3D, world_pos: Vector3) -> void:
	var ground_y: float = _get_terrain_height(world_pos)
	# AABB is in the object's local space; node.scale.y converts the bottom edge
	# into world units. (Yaw-only rotation, used everywhere here, preserves Y.)
	var bottom_edge: float = _get_visual_bounds(node).position.y * node.scale.y
	# Assets stamped with a pin offset (portals) sink that far below their computed seat —
	# the same rule build mode's anchor applies, so both anchors agree.
	var pin: float = float(node.get_meta(SceneAssetRegistry.PIN_OFFSET_META, 0.0)) * node.scale.y
	node.position = Vector3(world_pos.x, ground_y - bottom_edge - pin, world_pos.z)


## Re-seats `node` on the terrain at its current XZ. Public for the VegetationGrowth
## ticker, whose rescaled plants change their visual bounds every growth pass.
func reanchor(node: Node3D) -> void:
	_anchor_to_ground(node, node.global_position)


## Merged AABB of all MeshInstance3D descendants, expressed in `root`'s local space
## (relative to root's origin, excluding root's own transform). Returns an empty
## AABB when the object has no meshes, which anchors it by its origin.
func _get_visual_bounds(root: Node3D) -> AABB:
	var bounds: AABB
	var have_bounds: bool = false
	for mesh: MeshInstance3D in _collect_meshes(root):
		if mesh.mesh == null:
			continue
		var mesh_aabb: AABB = _relative_transform(root, mesh) * mesh.get_aabb()
		if have_bounds:
			bounds = bounds.merge(mesh_aabb)
		else:
			bounds = mesh_aabb
			have_bounds = true
	return bounds


## Collects every MeshInstance3D at or below `node`.
func _collect_meshes(node: Node) -> Array[MeshInstance3D]:
	var meshes: Array[MeshInstance3D] = []
	if node is MeshInstance3D:
		meshes.append(node)
	for child: Node in node.get_children():
		meshes.append_array(_collect_meshes(child))
	return meshes


## Applies distance culling to every GeometryInstance3D at or below `root` — the
## MeshInstance3Ds and the billboard Label3Ds (prompt/message labels) alike. Past
## `range_end` (+ `margin` hysteresis) the renderer skips the instance entirely, which is
## what keeps a many-thousand-instance scatter affordable on the Compatibility renderer.
## Fade is left disabled: the dithered fade modes rely on standard-material dithering the
## props' custom toon ShaderMaterial doesn't implement, so the cull is a hard pop — hidden
## by the depth fog (see VEG_VISIBILITY_RANGE).
static func apply_distance_culling(root: Node3D, range_end: float, margin: float) -> void:
	if root is GeometryInstance3D:
		var geo: GeometryInstance3D = root
		geo.visibility_range_end = range_end
		geo.visibility_range_end_margin = margin
		geo.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	for child: Node in root.get_children():
		if child is Node3D:
			apply_distance_culling(child, range_end, margin)


## Transform mapping `descendant`'s local space into `root`'s local space, by
## accumulating every transform from the descendant up to (but not including) root.
func _relative_transform(root: Node3D, descendant: Node3D) -> Transform3D:
	var xform: Transform3D = Transform3D.IDENTITY
	var current: Node3D = descendant
	while current != null and current != root:
		xform = current.transform * xform
		current = current.get_parent() as Node3D
	return xform


# ── Landmarks ──────────────────────────────────────────────────────────────────

func _build_landmarks() -> void:
	# The Castle (Imperial Palace) and the Mages Tower (Mages Spire) are the two
	# hero landmarks — scaled twice as large as the other guild buildings.
	_place_building("res://ff27/scenes/buildings/imperial_palace.tscn", 2, Vector3(5.0, 0.0, 5.0), 0.0, LANDMARK_SCALE_MULT)
	_place_building("res://ff27/scenes/buildings/gourmet_hall.tscn", 5, Vector3(-5.0, 0.0, -3.0))
	_place_building("res://ff27/scenes/buildings/bards_amphitheater.tscn", 8, Vector3.ZERO)
	_place_building("res://ff27/scenes/buildings/trashfighter_outpost.tscn", 7, Vector3.ZERO)
	_place_building("res://ff27/scenes/buildings/mages_spire.tscn", 1, Vector3.ZERO, 0.0, LANDMARK_SCALE_MULT)


func _place_building(scene_path: String, cell_id: int, offset: Vector3, rot_y: float = 0.0, scale_mult: float = 1.0) -> void:
	var scene: PackedScene = load(scene_path)
	if not scene:
		push_warning("WorldBuilder: could not load " + scene_path)
		return
	var instance: Node3D = scene.instantiate()
	var center: Vector3 = ZoneData.get_cell_center(cell_id)
	# Cell-relative offsets scale with the world so objects keep their relative
	# placement as the ground plane expands (object size is left unchanged).
	var world_pos: Vector3 = center + offset * ZoneData.WORLD_SCALE
	instance.rotation.y = rot_y
	instance.scale = Vector3.ONE * BUILDING_SCALE * scale_mult
	_anchor_to_ground(instance, world_pos)
	instance.add_to_group(ProfilerGroups.BUILDINGS)
	add_child(instance)


# ── Guild Offices ──────────────────────────────────────────────────────────────

func _build_guild_offices() -> void:
	var office_scene: PackedScene = load("res://ff27/scenes/buildings/guild_office.tscn")
	if not office_scene:
		push_warning("WorldBuilder: could not load guild_office.tscn")
		return

	var guilds: Array = [
		ZoneData.Guild.IMPERIAL_LEGION,
		ZoneData.Guild.MAGES_GUILD,
		ZoneData.Guild.TRASHFIGHTERS,
		ZoneData.Guild.GOURMET_GUILD,
		ZoneData.Guild.BARDS_COLLEGE,
	]
	var guild_colors: Array[Color] = [
		Color(0.7, 0.15, 0.12),
		Color(0.2, 0.4, 0.9),
		Color(0.2, 0.6, 0.15),
		Color(0.9, 0.5, 0.1),
		Color(0.6, 0.2, 0.8),
	]
	var tints: Array[Color] = [
		Color(0.62, 0.55, 0.5),
		Color(0.55, 0.58, 0.62),
		Color(0.58, 0.6, 0.52),
		Color(0.63, 0.57, 0.48),
		Color(0.58, 0.52, 0.58),
	]

	# Place along the border between cells 2 and 5 (z ~ -80, x around 50-70).
	# Absolute coordinates and the inter-office spacing scale with the world.
	var base_x: float = 48.0 * ZoneData.WORLD_SCALE
	var base_z: float = -80.0 * ZoneData.WORLD_SCALE
	var office_spacing: float = 5.0 * ZoneData.WORLD_SCALE

	for i in range(guilds.size()):
		var office: Node3D = office_scene.instantiate()
		var office_xz: Vector3 = Vector3(base_x + float(i) * office_spacing, 0.0, base_z)
		office.scale = Vector3.ONE * BUILDING_SCALE
		_anchor_to_ground(office, office_xz)

		office.add_to_group(ProfilerGroups.BUILDINGS)
		add_child(office)

		# Tint the main room material
		var main_mesh: MeshInstance3D = office.get_node_or_null("MainRoom")
		if main_mesh:
			var mat: ShaderMaterial = _make_toon_material(tints[i])
			main_mesh.set_surface_override_material(0, mat)

		# Set emissive sign color per guild
		var sign_mesh: MeshInstance3D = office.get_node_or_null("Sign")
		if sign_mesh:
			var emat: ShaderMaterial = _make_emissive_material(guild_colors[i], 2.0, 0.0)
			sign_mesh.set_surface_override_material(0, emat)


# ── Gates ──────────────────────────────────────────────────────────────────────

func _build_gates() -> void:
	# Gate definitions: [from_cell, to_cell, required_visit, style]
	var gate_defs: Array = [
		[6, 3, -1, &"stone"],       # driveway — always open
		[3, 2, 3, &"stone"],        # parking to capitol
		[2, 5, 2, &"stone"],        # capitol inner
		[5, 8, 5, &"vine"],         # capitol to marsh
		[8, 9, 8, &"vine"],         # marsh deep
		[8, 7, 8, &"scrap"],        # marsh to highlands
		[7, 4, 7, &"scrap"],        # highlands inner
		[4, 1, 4, &"ice"],          # highlands to peak
		[1, 2, -1, &"stone"],       # peak return — always open
		[5, 4, 4, &"scrap", true],   # shortcut — requires Access Point hack
	]

	var gate_scene: PackedScene = load("res://ff27/scenes/gates/zone_gate.tscn")
	if not gate_scene:
		push_warning("WorldBuilder: could not load zone_gate.tscn")
		return

	for def: Array in gate_defs:
		var from_cell: int = def[0]
		var to_cell: int = def[1]
		var required_visit: int = def[2]
		var style: StringName = def[3]
		var hack_required: bool = def[4] if def.size() > 4 else false

		var gate: Node3D = gate_scene.instantiate()

		var pos_a: Vector3 = ZoneData.get_cell_center(from_cell)
		var pos_b: Vector3 = ZoneData.get_cell_center(to_cell)
		var midpoint: Vector3 = (pos_a + pos_b) / 2.0

		# Rotate gate perpendicular to the path
		var direction: Vector3 = (pos_b - pos_a).normalized()
		gate.rotation.y = atan2(direction.x, direction.z)

		# Gates stand three times larger than their authored size; anchor after
		# scaling so the enlarged posts still rest on the ground.
		gate.scale = Vector3.ONE * GATE_SCALE
		_anchor_to_ground(gate, midpoint)

		gate.from_cell = from_cell
		gate.to_cell = to_cell
		gate.required_cell_visited = required_visit
		gate.gate_style = style
		gate.gate_territory = ZoneData.cells()[to_cell].display_name
		gate.requires_hack = hack_required
		gate.save_id = "gate_%d_to_%d" % [from_cell, to_cell]

		gate.add_to_group(ProfilerGroups.BUILDINGS)
		add_child(gate)

		# Apply style-specific materials
		_apply_gate_style(gate, style)


func _apply_gate_style(gate: Node3D, style: StringName) -> void:
	var left_post: MeshInstance3D = gate.get_node_or_null("GateMesh/LeftPost")
	var right_post: MeshInstance3D = gate.get_node_or_null("GateMesh/RightPost")
	var barrier: MeshInstance3D = gate.get_node_or_null("GateMesh/Barrier")

	match style:
		&"vine":
			var post_mat: ShaderMaterial = _make_toon_material(Color(0.35, 0.3, 0.2))
			var barrier_mat: ShaderMaterial = _make_toon_material(Color(0.25, 0.4, 0.15))
			if left_post:
				left_post.set_surface_override_material(0, post_mat)
			if right_post:
				right_post.set_surface_override_material(0, post_mat)
			if barrier:
				barrier.set_surface_override_material(0, barrier_mat)
		&"scrap":
			var post_mat: ShaderMaterial = _make_toon_material(Color(0.4, 0.38, 0.3))
			var barrier_mat: ShaderMaterial = _make_toon_material(Color(0.45, 0.4, 0.32))
			if left_post:
				left_post.set_surface_override_material(0, post_mat)
			if right_post:
				right_post.set_surface_override_material(0, _make_toon_material(Color(0.42, 0.36, 0.28)))
			if barrier:
				barrier.set_surface_override_material(0, barrier_mat)
		&"ice":
			var post_mat: ShaderMaterial = _make_toon_material(Color(0.7, 0.8, 0.9))
			var barrier_mat: ShaderMaterial = _make_toon_material(Color(0.6, 0.75, 0.9))
			if left_post:
				left_post.set_surface_override_material(0, post_mat)
			if right_post:
				right_post.set_surface_override_material(0, post_mat)
			if barrier:
				barrier.set_surface_override_material(0, barrier_mat)
		# "stone" is default in the scene, no changes needed


# ── Props ──────────────────────────────────────────────────────────────────────

## Scatters the non-vegetation decor (barrels, benches, stalls, lanterns, signs) per cell.
## Trees, bushes and rocks are NOT placed here — they are vegetation now, scattered by
## _build_vegetation() wherever the painted vegetation mask allows.
func _build_props() -> void:
	# Prop placement per cell: [cell_id, barrels, benches, stalls, lanterns, signs]
	var cell_props: Array = [
		[1, 1, 0, 0, 2, 1],
		[2, 3, 4, 3, 4, 2],
		[3, 2, 1, 0, 2, 1],
		[4, 2, 0, 0, 1, 1],
		[5, 4, 3, 4, 5, 2],
		[6, 1, 1, 0, 2, 1],
		[7, 3, 1, 0, 2, 1],
		[8, 2, 2, 0, 3, 1],
		[9, 1, 0, 0, 1, 0],
	]

	var barrel_scene: PackedScene = preload("res://ff27/scenes/props/barrel.tscn")
	var bench_scene: PackedScene = preload("res://ff27/scenes/props/bench.tscn")
	var stall_scene: PackedScene = preload("res://ff27/scenes/props/market_stall.tscn")
	var lantern_scene: PackedScene = preload("res://ff27/scenes/props/lantern_post.tscn")
	var sign_scene: PackedScene = preload("res://ff27/scenes/props/sign_post.tscn")

	for def: Array in cell_props:
		var cell_id: int = def[0]
		var barrel_count: int = def[1]
		var bench_count: int = def[2]
		var stall_count: int = def[3]
		var lantern_count: int = def[4]
		var sign_count: int = def[5]

		# Barrels — near center
		if barrel_count > 0:
			var positions: Array[Vector3] = _scatter_positions(cell_id, barrel_count, 4.0, 10.0)
			for pos: Vector3 in positions:
				var barrel: Node3D = barrel_scene.instantiate()
				barrel.rotation.y = _rng.randf() * TAU
				barrel.scale = Vector3.ONE * 1.5
				_anchor_to_ground(barrel, pos)
				barrel.add_to_group(ProfilerGroups.PROPS)
				add_child(barrel)

		# Benches — near center
		if bench_count > 0:
			var positions: Array[Vector3] = _scatter_positions(cell_id, bench_count, 5.0, 12.0)
			for pos: Vector3 in positions:
				var bench: Node3D = bench_scene.instantiate()
				bench.rotation.y = _rng.randf() * TAU
				_anchor_to_ground(bench, pos)
				bench.add_to_group(ProfilerGroups.PROPS)
				add_child(bench)

		# Stalls — only in capitol cells
		if stall_count > 0:
			var positions: Array[Vector3] = _scatter_positions(cell_id, stall_count, 7.0, 14.0)
			for pos: Vector3 in positions:
				var stall_inst: Node3D = stall_scene.instantiate()
				stall_inst.rotation.y = _rng.randf() * TAU
				_anchor_to_ground(stall_inst, pos)
				stall_inst.add_to_group(ProfilerGroups.PROPS)
				add_child(stall_inst)

		# Lanterns — along paths and near buildings
		if lantern_count > 0:
			var positions: Array[Vector3] = _place_lanterns(cell_id, lantern_count)
			for pos: Vector3 in positions:
				var lantern: Node3D = lantern_scene.instantiate()
				_anchor_to_ground(lantern, pos)
				lantern.add_to_group(ProfilerGroups.PROPS)
				add_child(lantern)
				# Set lantern color to match zone guild
				_tint_lantern(lantern, cell_id)

		# Signs — scatter within cell like barrels/benches, not along paths like lanterns.
		# _scatter_positions zeroes Y before raycasting so the terrain height is always clean.
		if sign_count > 0:
			var positions: Array[Vector3] = _scatter_positions(cell_id, sign_count, 4.0, 14.0)
			for pos: Vector3 in positions:
				var sign_inst: Node3D = sign_scene.instantiate()
				_anchor_to_ground(sign_inst, pos)
				sign_inst.add_to_group(ProfilerGroups.PROPS)
				add_child(sign_inst)
				_tint_sign(sign_inst, cell_id)


# ── Vegetation ─────────────────────────────────────────────────────────────────
#
# Trees, bushes, berry bushes and rocks are not hand-placed per cell any more — they are
# scattered procedurally wherever the terrain's painted vegetation mask allows, with each
# spawn's species chosen from the owning zone's vegetation table (ZoneData.vegetation_tables).
# This makes biomes composable: paint the mask to say WHERE vegetation grows, and the zone
# decides WHAT grows there. Sizes vary per object so the growth reads as different ages.

## Scatters vegetation across the world wherever the terrain's vegetation mask is painted.
## Candidates are tried on a jittered grid; each survives only if the mask permits it (the
## mask value acts as a spawn probability, so painted edges thin out) and it isn't on a path.
## Deterministic for a given mask via the dedicated _veg_rng.
func _build_vegetation() -> void:
	_veg_nodes.clear()
	if _terrain == null:
		return
	var tables: Dictionary = ZoneData.vegetation_tables()
	var spacing: float = VEG_SPACING * ZoneData.WORLD_SCALE
	if spacing <= 0.0:
		return
	var world: float = TerrainGenerator.WORLD_SIZE
	var steps: int = int(world / spacing)
	_veg_rng.seed = 1337
	for ix in range(steps):
		for iz in range(steps):
			var jx: float = _veg_rng.randf_range(-1.0, 1.0) * spacing * VEG_JITTER
			var jz: float = _veg_rng.randf_range(-1.0, 1.0) * spacing * VEG_JITTER
			var cx: float = (float(ix) + 0.5) * spacing + jx
			var cz: float = -((float(iz) + 0.5) * spacing + jz)
			if cx < 0.0 or cx > world or cz > 0.0 or cz < -world:
				continue
			var mask: float = _terrain.sample_vegetation(cx, cz)
			if mask <= VEG_MASK_MIN:
				continue
			# Soft edges: a partially-painted vertex spawns probabilistically. VEG_DENSITY
			# scales the whole layer's spawn chance without moving candidate positions.
			if _veg_rng.randf() > mask * VEG_DENSITY:
				continue
			var pos: Vector3 = Vector3(cx, 0.0, cz)
			if _is_on_path_corridor(pos):
				continue
			# territory_at honours the Zone painter's repainted borders (falling back to
			# the cell grid), so the species follow the painted biome boundaries.
			var territory: int = ZoneData.territory_at(pos)
			if territory < 0:
				continue
			var table: Array = tables.get(territory, [])
			if table.is_empty():
				continue
			var asset_id: StringName = table[_veg_rng.randi() % table.size()]
			var units: int = _veg_rng.randi_range(
				SceneAssetRegistry.GROWTH_UNITS_MIN, SceneAssetRegistry.GROWTH_UNITS_MAX)
			_spawn_vegetation(asset_id, pos, units, _veg_rng)


## Sprouts up to `count` fresh 1-unit plants at random mask-permitted spots, called by
## VegetationGrowth twice per day/night cycle so harvested ground slowly re-greens. The
## sprouts are runtime ambience, not part of the deterministic build-time scatter: they use
## the randomised _runtime_veg_rng and are stamped with world-object id -1, which keeps them
## harvestable / deletable in build mode without ever persisting a (positional, and therefore
## meaningless next launch) deletion id. No-op before the initial world build finishes.
func spawn_new_vegetation(count: int) -> void:
	if _terrain == null or not _world_built or count <= 0:
		return
	var tables: Dictionary = ZoneData.vegetation_tables()
	if tables.is_empty():
		return
	var world: float = TerrainGenerator.WORLD_SIZE
	var sprouted: int = 0
	# Random candidates may land outside the mask; allow a bounded number of misses so a
	# sparsely-masked map never spins here.
	var attempts: int = count * 12
	while sprouted < count and attempts > 0:
		attempts -= 1
		var cx: float = _runtime_veg_rng.randf_range(0.0, world)
		var cz: float = -_runtime_veg_rng.randf_range(0.0, world)
		var mask: float = _terrain.sample_vegetation(cx, cz)
		if mask <= VEG_MASK_MIN or _runtime_veg_rng.randf() > mask * VEG_DENSITY:
			continue
		var pos: Vector3 = Vector3(cx, 0.0, cz)
		if _is_on_path_corridor(pos):
			continue
		var territory: int = ZoneData.territory_at(pos)
		if territory < 0:
			continue
		var table: Array = tables.get(territory, [])
		if table.is_empty():
			continue
		var asset_id: StringName = table[_runtime_veg_rng.randi() % table.size()]
		_spawn_vegetation(asset_id, pos, SceneAssetRegistry.GROWTH_UNITS_MIN, _runtime_veg_rng, true)
		sprouted += 1


## Instantiates one vegetation prop by catalogue id at `pos`, with a random yaw (from the
## caller's `rng`) and a size of `growth_units` whole growth units (1 unit = 50% scale … 5 =
## 250%), stamped with its harvest kind so the axe / pickaxe treat it like any scenery.
## Added as a direct child of this node and tracked in _veg_nodes so a regeneration can clear
## it. `ephemeral` marks a runtime sprout (see spawn_new_vegetation): it is stamped with
## world-object id -1 immediately, since it spawns after _stamp_world_objects already ran.
func _spawn_vegetation(asset_id: StringName, pos: Vector3, growth_units: int, rng: RandomNumberGenerator, ephemeral: bool = false) -> void:
	var entry: Dictionary = SceneAssetRegistry.get_entry(asset_id)
	if entry.is_empty() or not entry.has("scene"):
		push_warning("WorldBuilder: vegetation asset '%s' has no scene" % String(asset_id))
		return
	var scene: PackedScene = _veg_load(String(entry.scene))
	if scene == null:
		return
	var inst: Node3D = scene.instantiate() as Node3D
	if inst == null:
		return
	inst.rotation.y = rng.randf() * TAU
	var base_scale: float = float(entry.get("scale", 1.0))
	# The starting size doubles as the plant's age: VegetationGrowth advances it one unit at
	# a time toward GROWTH_UNITS_MAX, and the harvest yield IS the unit count.
	var growth_mult: float = SceneAssetRegistry.growth_mult_for(growth_units)
	var s: float = base_scale * growth_mult
	inst.scale = Vector3(s, s, s)
	inst.set_meta(SceneAssetRegistry.GROWTH_MULT_META, growth_mult)
	var harvest: StringName = StringName(entry.get("harvest", &""))
	if harvest != &"":
		inst.set_meta(SceneAssetRegistry.HARVEST_KIND_META, harvest)
	if ephemeral:
		inst.set_meta(WORLD_OBJECT_ID_META, -1)
	_anchor_to_ground(inst, pos)
	apply_distance_culling(inst, VEG_VISIBILITY_RANGE, VEG_VISIBILITY_MARGIN)
	inst.add_to_group(ProfilerGroups.VEGETATION)
	add_child(inst)
	_veg_nodes.append(inst)


## Loads (and caches) a vegetation PackedScene by res:// path.
func _veg_load(path: String) -> PackedScene:
	if _veg_scene_cache.has(path):
		return _veg_scene_cache[path]
	var scene: PackedScene = load(path) as PackedScene
	if scene == null:
		push_warning("WorldBuilder: could not load vegetation scene " + path)
		return null
	_veg_scene_cache[path] = scene
	return scene


# ── Mushrooms ────────────────────────────────────────────────────────────────────
#
# Mushrooms are placed ONE-per-zone, the same model NPCs use (see NPCSpawner): each cell gets a
# single mushroom dropped at a random in-zone spot, its species drawn from the owning territory's
# mushroom spawn table (ZoneData.mushroom_spawn_tables). This contrasts with vegetation, which
# scatters many copies from the painted mask. Mushrooms are placed with the other fixed-count
# objects (not the regenerated scatter tail), so their build-order ids stay stable and persisted
# deletions survive. A placed mushroom keeps its HarvestableMushroom script, so it's gatherable via
# [E] exactly like a WorldBuilder-scattered berry bush or flower.

## Drops one mushroom into each cell, choosing the species from the cell's territory table.
## Deterministic via the dedicated _mushroom_rng so the layout reproduces across launches.
func _build_mushrooms() -> void:
	var tables: Dictionary = ZoneData.mushroom_spawn_tables()
	if tables.is_empty():
		return
	_mushroom_rng.seed = MUSHROOM_SEED
	# Sorted cell order so the placement (and therefore build-order id) sequence is deterministic.
	var cell_ids: Array = ZoneData.cells().keys()
	cell_ids.sort()
	for cell_id: int in cell_ids:
		var territory: int = ZoneData.cells()[cell_id].territory
		var table: Array = tables.get(territory, [])
		if table.is_empty():
			continue
		var asset_id: StringName = table[_mushroom_rng.randi() % table.size()]
		_spawn_mushroom(asset_id, _pick_mushroom_position(cell_id))


## A random spot anywhere inside `cell_id`, avoiding path corridors. Mirrors NPCSpawner's
## placement: tries several candidates, falling back to the cell centre if every one lands on a
## path. Y is left at 0 — _anchor_to_ground seats the mushroom on the terrain.
func _pick_mushroom_position(cell_id: int) -> Vector3:
	var center: Vector3 = ZoneData.get_cell_center(cell_id)
	var half: float = 18.0 * ZoneData.WORLD_SCALE
	for _i in range(24):
		var dx: float = _mushroom_rng.randf_range(-half, half)
		var dz: float = _mushroom_rng.randf_range(-half, half)
		var candidate: Vector3 = Vector3(center.x + dx, 0.0, center.z + dz)
		if not _is_on_path_corridor(candidate):
			return candidate
	return Vector3(center.x, 0.0, center.z)


## Instantiates one mushroom prop by catalogue id at `pos`, with a random yaw, seated on the
## ground. The HarvestableMushroom script is kept (so it's gatherable via [E]); no harvest kind is
## stamped (mushrooms are gathered, not chopped). Added as a direct child so it's stamped, saved
## and deletable like any other world object.
func _spawn_mushroom(asset_id: StringName, pos: Vector3) -> void:
	var entry: Dictionary = SceneAssetRegistry.get_entry(asset_id)
	if entry.is_empty() or not entry.has("scene"):
		push_warning("WorldBuilder: mushroom asset '%s' has no scene" % String(asset_id))
		return
	var scene: PackedScene = _veg_load(String(entry.scene))
	if scene == null:
		return
	var inst: Node3D = scene.instantiate() as Node3D
	if inst == null:
		return
	inst.rotation.y = _mushroom_rng.randf() * TAU
	var base_scale: float = float(entry.get("scale", 1.0))
	# Mushrooms spawn at varied ages too, and keep growing like the scattered vegetation.
	var growth_mult: float = SceneAssetRegistry.growth_mult_for(_mushroom_rng.randi_range(
		SceneAssetRegistry.GROWTH_UNITS_MIN, SceneAssetRegistry.GROWTH_UNITS_MAX))
	var s: float = base_scale * growth_mult
	inst.scale = Vector3(s, s, s)
	inst.set_meta(SceneAssetRegistry.GROWTH_MULT_META, growth_mult)
	_anchor_to_ground(inst, pos)
	apply_distance_culling(inst, VEG_VISIBILITY_RANGE, VEG_VISIBILITY_MARGIN)
	inst.add_to_group(ProfilerGroups.VEGETATION)
	add_child(inst)


## Clears the current vegetation and re-scatters it from the terrain's (now edited) mask. Called by
## the build-mode Vegetation painter after a brush stroke so the change is reflected immediately.
## Delegates to _regenerate_scatter so the vegetation+path tail is always rebuilt together in a
## fixed order, keeping build-order ids stable. No-op until the initial world build has finished.
func regenerate_vegetation() -> void:
	_regenerate_scatter()


## Clears the current path NPCs and re-scatters them from the terrain's (now edited) PATH mask.
## Called by the build-mode Path painter after a brush stroke so the change is reflected
## immediately. Delegates to _regenerate_scatter (same fixed rebuild order as vegetation). No-op
## until the initial world build has finished.
func regenerate_path_npcs() -> void:
	_regenerate_scatter()


## Rebuilds BOTH scatter layers (vegetation, then path NPCs) at the tail of the build-order id
## range, then re-stamps the world's ids and re-announces completion. Both painters route here so
## the tail is always rebuilt in the same order regardless of which mask changed — that keeps every
## non-scatter object's id stable and makes each scatter layer's ids deterministic for a given mask
## (both layers are deterministic from their own seeds). The rebuild is cheap and only happens on a
## brush-stroke end in build mode, never during play.
func _regenerate_scatter() -> void:
	if not _world_built:
		return
	_free_scatter_nodes(_veg_nodes)
	_free_scatter_nodes(_path_npc_nodes)
	_build_vegetation()
	_build_path_npcs()
	_stamp_world_objects()
	world_built.emit()


## Frees and forgets every node in a scatter list (vegetation or path NPCs), so it can be rebuilt
## from a fresh, deterministic scatter. A node may already be detached (build mode parks deleted
## objects outside the tree for undo), so only remove it from its actual parent.
func _free_scatter_nodes(nodes: Array[Node3D]) -> void:
	for node: Node3D in nodes:
		if is_instance_valid(node):
			var parent: Node = node.get_parent()
			if parent:
				parent.remove_child(node)
			node.queue_free()
	nodes.clear()


# ── Path NPCs ──────────────────────────────────────────────────────────────────────
#
# "Printable paths": paint a path with the build-mode Path painter and villagers from the single
# global path table (NPCData.path_table) scatter onto it. This mirrors _build_vegetation — a
# jittered candidate grid gated by the terrain's painted mask — but feeds the PATH mask, draws each
# spawn's identity from one zone-agnostic table, and (unlike vegetation) keeps candidates that land
# on path corridors, because the painted path is exactly where these NPCs belong.

## Scatters path-table NPCs wherever the terrain's PATH mask is painted. Candidates are tried on a
## jittered grid; each survives only if the mask permits it (the mask value acts as a spawn
## probability, scaled down by PATH_NPC_DENSITY so painted paths stay sparsely peopled rather than
## crowded). Each spawn's identity is chosen uniformly from the global path table, so any guild's NPC
## may appear on any painted path regardless of the zone beneath it. Deterministic for a given mask
## via the dedicated _path_rng.
func _build_path_npcs() -> void:
	_path_npc_nodes.clear()
	if _terrain == null:
		return
	var table: Array = NPCData.path_table()
	if table.is_empty():
		return
	var spacing: float = PATH_NPC_SPACING * ZoneData.WORLD_SCALE
	if spacing <= 0.0:
		return
	var world: float = TerrainGenerator.WORLD_SIZE
	var steps: int = int(world / spacing)
	_path_rng.seed = PATH_NPC_SEED
	for ix in range(steps):
		for iz in range(steps):
			var jx: float = _path_rng.randf_range(-1.0, 1.0) * spacing * PATH_NPC_JITTER
			var jz: float = _path_rng.randf_range(-1.0, 1.0) * spacing * PATH_NPC_JITTER
			var cx: float = (float(ix) + 0.5) * spacing + jx
			var cz: float = -((float(iz) + 0.5) * spacing + jz)
			if cx < 0.0 or cx > world or cz > 0.0 or cz < -world:
				continue
			var mask: float = _terrain.sample_path(cx, cz)
			if mask <= PATH_MASK_MIN:
				continue
			# Soft edges + overall sparsity: spawn probability is the mask scaled by the density,
			# so partially-painted rims thin out and even fully-painted paths aren't wall-to-wall.
			if _path_rng.randf() > mask * PATH_NPC_DENSITY:
				continue
			var npc_def: Dictionary = table[_path_rng.randi() % table.size()]
			_spawn_path_npc(npc_def, Vector3(cx, 0.0, cz))


## Instantiates one path NPC from `npc_def` (a path-table entry: id / name / guild / barks) at `pos`,
## configures it into a real, talk-to-able villager (exactly like NPCSpawner — exported fields set
## before the node enters the tree so NPCInteractable._ready tints it to its guild) and faces it a
## random way. Added as a direct child of this node and tracked in _path_npc_nodes so a regeneration
## can clear it; stamped (with every other world object) so the Delete tool treats it like scenery.
func _spawn_path_npc(npc_def: Dictionary, pos: Vector3) -> void:
	var npc: Node3D = PATH_NPC_SCENE.instantiate() as Node3D
	if npc == null:
		return
	_anchor_to_ground(npc, pos)
	var mesh_root: Node3D = npc.get_node_or_null("MeshRoot")
	if mesh_root:
		mesh_root.rotation.y = _path_rng.randf() * TAU
	npc.npc_id = String(npc_def.get("id", ""))
	npc.npc_name = String(npc_def.get("name", ""))
	npc.guild = npc_def.get("guild", ZoneData.Guild.SHADOW_LEGION)
	npc.barks = PackedStringArray(npc_def.get("barks", []))
	npc.dialogue_tree_id = ""
	apply_distance_culling(npc, NPC_VISIBILITY_RANGE, VEG_VISIBILITY_MARGIN)
	npc.add_to_group(ProfilerGroups.NPCS)
	add_child(npc)
	_path_npc_nodes.append(npc)


func _scatter_positions(cell_id: int, count: int, min_dist: float, max_dist: float) -> Array[Vector3]:
	var center: Vector3 = ZoneData.get_cell_center(cell_id)
	var positions: Array[Vector3] = []
	var cell_data: Dictionary = ZoneData.cells()[cell_id]
	# Scale the scatter bounds and distance window with the world so props fill
	# the (now larger) cell at the same density-relative spread.
	var scale: float = ZoneData.WORLD_SCALE
	var half_cell: float = 18.0 * scale  # stay within cell bounds (cell_span/2 - margin)
	min_dist *= scale
	max_dist *= scale

	for i in range(count):
		var attempts: int = 0
		while attempts < 20:
			var dx: float = _rng.randf_range(-half_cell, half_cell)
			var dz: float = _rng.randf_range(-half_cell, half_cell)
			var dist: float = sqrt(dx * dx + dz * dz)

			if dist >= min_dist and dist <= max_dist:
				# Check not too close to path corridors
				var xz: Vector3 = Vector3(center.x + dx, 0.0, center.z + dz)
				if not _is_on_path_corridor(xz):
					positions.append(Vector3(xz.x, _get_terrain_height(xz), xz.z))
					break
			attempts += 1

		if positions.size() < i + 1:
			# Fallback: just place it at min_dist
			var angle: float = _rng.randf() * TAU
			var d: float = min_dist + 1.0
			var xz: Vector3 = Vector3(center.x + cos(angle) * d, 0.0, center.z + sin(angle) * d)
			positions.append(Vector3(xz.x, _get_terrain_height(xz), xz.z))

	return positions


func _place_lanterns(cell_id: int, count: int) -> Array[Vector3]:
	var center: Vector3 = ZoneData.get_cell_center(cell_id)
	var connections: Array = ZoneData.connections().get(cell_id, [])
	var positions: Array[Vector3] = []
	var scale: float = ZoneData.WORLD_SCALE

	# Place lanterns along paths to connected cells
	for i in range(count):
		if i < connections.size():
			var neighbor_center: Vector3 = ZoneData.get_cell_center(connections[i])
			var dir: Vector3 = (neighbor_center - center).normalized()
			# Place at ~30% along the path, offset to the side (distances scale with world)
			var path_pos: Vector3 = center + dir * (10.0 * scale)
			var side: Vector3 = Vector3(-dir.z, 0.0, dir.x) * (2.5 * scale)
			path_pos += side
			path_pos.y = _get_terrain_height(path_pos)
			positions.append(path_pos)
		else:
			# Extra lanterns near the building
			var angle: float = _rng.randf() * TAU
			var pos: Vector3 = center + Vector3(cos(angle) * 5.0 * scale, 0.0, sin(angle) * 5.0 * scale)
			pos.y = _get_terrain_height(pos)
			positions.append(pos)

	return positions


func _is_on_path_corridor(pos: Vector3) -> bool:
	# Check if position is within 4m of any path between connected cells
	for cell_id: int in ZoneData.connections().keys():
		var connections: Array = ZoneData.connections()[cell_id]
		var center_a: Vector3 = ZoneData.get_cell_center(cell_id)
		for neighbor: int in connections:
			if neighbor < cell_id:
				continue  # avoid checking both directions
			var center_b: Vector3 = ZoneData.get_cell_center(neighbor)
			var dist: float = _point_to_segment_dist_xz(pos, center_a, center_b)
			if dist < 4.0 * ZoneData.WORLD_SCALE:
				return true
	return false


func _point_to_segment_dist_xz(point: Vector3, seg_a: Vector3, seg_b: Vector3) -> float:
	var px: float = point.x - seg_a.x
	var pz: float = point.z - seg_a.z
	var dx: float = seg_b.x - seg_a.x
	var dz: float = seg_b.z - seg_a.z
	var len_sq: float = dx * dx + dz * dz
	if len_sq < 0.001:
		return sqrt(px * px + pz * pz)
	var t: float = clampf((px * dx + pz * dz) / len_sq, 0.0, 1.0)
	var proj_x: float = dx * t - px
	var proj_z: float = dz * t - pz
	return sqrt(proj_x * proj_x + proj_z * proj_z)


func _tint_lantern(lantern: Node3D, cell_id: int) -> void:
	var color: Color = _get_zone_guild_color(cell_id)
	var lamp: MeshInstance3D = lantern.get_node_or_null("Lantern")
	if lamp:
		var mat: ShaderMaterial = _make_emissive_material(color, 2.0, 0.5, 0.7)
		lamp.set_surface_override_material(0, mat)


func _tint_sign(sign_inst: Node3D, cell_id: int) -> void:
	var color: Color = _get_zone_guild_color(cell_id)
	var panel: MeshInstance3D = sign_inst.get_node_or_null("SignPanel")
	if panel:
		var mat: ShaderMaterial = _make_emissive_material(color, 1.5, 0.0)
		panel.set_surface_override_material(0, mat)


func _get_zone_guild_color(cell_id: int) -> Color:
	var cell: Dictionary = ZoneData.cells()[cell_id]
	var hq_guild = cell.get("guild_hq")
	if hq_guild != null and ZoneData.GUILD_COLORS.has(hq_guild):
		return ZoneData.GUILD_COLORS[hq_guild]
	# For cells without HQ, use territory color
	match cell.territory:
		ZoneData.Territory.PARKING_LOT:
			return Color(0.6, 0.6, 0.5)
		ZoneData.Territory.THE_CAPITOL:
			return Color(0.9, 0.5, 0.1)
		ZoneData.Territory.MURKWATER_MARSH:
			return Color(0.6, 0.2, 0.8)
		ZoneData.Territory.TRASHFIGHTER_HIGHLANDS:
			return Color(0.2, 0.6, 0.15)
		ZoneData.Territory.PINEFROST_MOUNTAIN:
			return Color(0.2, 0.4, 0.9)
	return Color.WHITE


# ── Paths ──────────────────────────────────────────────────────────────────────

func _build_paths() -> void:
	# Path definitions: [cell_a, cell_b, width, is_stone]
	# Widths are half of their original authored values per the overworld scale pass.
	var path_defs: Array = [
		[6, 3, 2.0, false],    # driveway
		[3, 2, 1.5, true],     # parking to capitol
		[2, 5, 1.5, true],     # capitol inner
		[2, 1, 1.5, true],     # capitol to peak
		[5, 8, 1.0, false],    # capitol to marsh
		[8, 9, 1.0, false],    # marsh deep
		[8, 7, 1.0, false],    # marsh to highlands
		[7, 4, 1.0, false],    # highlands inner
		[4, 1, 1.0, false],    # highlands to peak
		[5, 4, 0.75, false],   # shortcut trail
	]

	for def: Array in path_defs:
		var cell_a: int = def[0]
		var cell_b: int = def[1]
		var width: float = def[2]
		var is_stone: bool = def[3]
		_create_path_strip(cell_a, cell_b, width, is_stone)


func _create_path_strip(cell_a: int, cell_b: int, width: float, is_stone: bool) -> void:
	var pos_a: Vector3 = ZoneData.get_cell_center(cell_a)
	var pos_b: Vector3 = ZoneData.get_cell_center(cell_b)

	var color: Color = Color(0.5, 0.48, 0.45) if is_stone else Color(0.55, 0.45, 0.3)
	var mat: ShaderMaterial = _make_toon_material(color)

	# Path width scales with the world; segment count scales too so each segment
	# stays a constant real length and keeps following the (now longer) terrain.
	width *= ZoneData.WORLD_SCALE
	var segments: int = int(8.0 * ZoneData.WORLD_SCALE)
	var dir: Vector3 = pos_b - pos_a
	var length: float = dir.length()
	var seg_length: float = length / float(segments)
	var dir_norm: Vector3 = dir.normalized()

	for i in range(segments):
		var t0: float = float(i) / float(segments)
		var t1: float = float(i + 1) / float(segments)
		var p0: Vector3 = pos_a.lerp(pos_b, t0)
		var p1: Vector3 = pos_a.lerp(pos_b, t1)
		var mid: Vector3 = (p0 + p1) / 2.0
		mid.y = _get_terrain_height(mid) + 0.08  # slightly above terrain

		var mesh: BoxMesh = BoxMesh.new()
		mesh.size = Vector3(width, 0.05, seg_length + 0.1)

		var mesh_inst: MeshInstance3D = MeshInstance3D.new()
		mesh_inst.mesh = mesh
		mesh_inst.material_override = mat

		# Position at segment midpoint, rotate to face direction
		mesh_inst.position = mid
		mesh_inst.rotation.y = atan2(dir_norm.x, dir_norm.z)

		mesh_inst.add_to_group(ProfilerGroups.PROPS)
		add_child(mesh_inst)


# ── Material Helpers ───────────────────────────────────────────────────────────

func _make_toon_material(color: Color) -> ShaderMaterial:
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = TOON_SHADER
	mat.set_shader_parameter("albedo_color", color)
	mat.set_shader_parameter("shadow_threshold", 0.4)
	mat.set_shader_parameter("shadow_softness", 0.02)
	mat.set_shader_parameter("shadow_color", Color(0.6, 0.5, 0.7, 1.0))
	mat.set_shader_parameter("rim_power", 3.0)
	mat.set_shader_parameter("rim_intensity", 0.3)
	mat.set_shader_parameter("rim_color", Color(1.0, 1.0, 1.0, 1.0))
	mat.set_shader_parameter("use_vertex_color", false)
	return mat


func _make_emissive_material(color: Color, energy: float = 2.0, pulse_spd: float = 0.0, pulse_mn: float = 0.7) -> ShaderMaterial:
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = EMISSIVE_SHADER
	mat.set_shader_parameter("emission_color", color)
	mat.set_shader_parameter("emission_energy", energy)
	mat.set_shader_parameter("pulse_speed", pulse_spd)
	mat.set_shader_parameter("pulse_min", pulse_mn)
	return mat


# ── NPCs ──────────────────────────────────────────────────────────────────────

## NPCs are placed procedurally by the reusable NPCSpawner component rather than at hand-authored
## offsets: every villager is registered to its zone's spawn table (NPCData.spawn_tables) and the
## spawner drops a single copy of each at a random free spot anywhere inside that zone — mirroring
## the procedural vegetation / terrain-object scatter. Placement routes back through this builder's
## own ground anchoring and path-corridor test (passed as Callables), so NPCs seat on the terrain
## and dodge paths exactly like every other world object, and the spawner stays reusable across
## maps unchanged. Spawned NPCs are parented here, so they are stamped, deletable and saved like
## any other world object. The spawner itself never enters the tree, so it's freed once done.
func _build_npcs() -> void:
	var spawner: NPCSpawner = NPCSpawner.new()
	spawner.populate(self, _anchor_to_ground, _is_on_path_corridor)
	spawner.free()


# ── Shopkeepers ───────────────────────────────────────────────────────────────

func _build_shopkeepers() -> void:
	var shopkeeper_scene: PackedScene = preload("res://ff27/scenes/npc/shopkeeper.tscn")
	for shop_id: String in ShopData.SHOPS:
		var shop_def: Dictionary = ShopData.SHOPS[shop_id]
		var shopkeeper: Node3D = shopkeeper_scene.instantiate()

		var cell_center: Vector3 = ZoneData.get_cell_center(shop_def.cell)
		var world_pos: Vector3 = cell_center + shop_def.position_offset * ZoneData.WORLD_SCALE
		_anchor_to_ground(shopkeeper, world_pos)

		var to_center: Vector3 = (cell_center - world_pos)
		to_center.y = 0.0
		if to_center.length_squared() > 0.01:
			to_center = to_center.normalized()
			var mesh_root: Node3D = shopkeeper.get_node_or_null("MeshRoot")
			if mesh_root:
				mesh_root.rotation.y = atan2(to_center.x, to_center.z)

		shopkeeper.shop_id = shop_id
		shopkeeper.npc_id = shop_id
		shopkeeper.npc_name = shop_def.name
		shopkeeper.guild = shop_def.guild
		shopkeeper.barks = PackedStringArray(shop_def.barks)

		shopkeeper.add_to_group(ProfilerGroups.NPCS)
		add_child(shopkeeper)
		shopkeeper.add_to_group("saveable_npc")


# ── Terminals ─────────────────────────────────────────────────────────────────

func _build_terminals() -> void:
	_build_card_tables()
	_build_crafting_benches()
	_build_chests()
	_build_access_points()


func _build_card_tables() -> void:
	var scene: PackedScene = preload("res://ff27/scenes/terminals/card_table.tscn")
	# One card table near each guild HQ building
	var placements: Array = [
		{"cell": 2, "offset": Vector3(10, 0, 8), "guild": ZoneData.Guild.IMPERIAL_LEGION},
		{"cell": 5, "offset": Vector3(-9, 0, 6), "guild": ZoneData.Guild.GOURMET_GUILD},
		{"cell": 8, "offset": Vector3(8, 0, -6), "guild": ZoneData.Guild.BARDS_COLLEGE},
		{"cell": 7, "offset": Vector3(-7, 0, 7), "guild": ZoneData.Guild.TRASHFIGHTERS},
		{"cell": 1, "offset": Vector3(7, 0, 6), "guild": ZoneData.Guild.MAGES_GUILD},
	]
	for def: Dictionary in placements:
		var inst: Node3D = scene.instantiate()
		var center: Vector3 = ZoneData.get_cell_center(def.cell)
		var world_pos: Vector3 = center + def.offset * ZoneData.WORLD_SCALE
		_anchor_to_ground(inst, world_pos)
		inst.guild_affiliation = def.guild
		_apply_card_table_materials(inst, def.guild)
		inst.add_to_group(ProfilerGroups.BUILDINGS)
		add_child(inst)


func _apply_card_table_materials(table: Node3D, guild: ZoneData.Guild) -> void:
	var table_mesh: MeshInstance3D = table.get_node_or_null("MeshRoot/Table")
	if table_mesh:
		table_mesh.material_override = _make_toon_material(Color(0.35, 0.25, 0.15))
	var stool_l: MeshInstance3D = table.get_node_or_null("MeshRoot/StoolLeft")
	var stool_r: MeshInstance3D = table.get_node_or_null("MeshRoot/StoolRight")
	var stool_mat: ShaderMaterial = _make_toon_material(Color(0.4, 0.3, 0.2))
	if stool_l:
		stool_l.material_override = stool_mat
	if stool_r:
		stool_r.material_override = stool_mat
	var surface: MeshInstance3D = table.get_node_or_null("MeshRoot/PlaySurface")
	if surface:
		var guild_color: Color = ZoneData.GUILD_COLORS.get(guild, Color.WHITE)
		surface.material_override = _make_emissive_material(guild_color, 1.5, 0.3, 0.8)


func _build_crafting_benches() -> void:
	var scene: PackedScene = preload("res://ff27/scenes/terminals/crafting_bench.tscn")
	var placements: Array = [
		{"cell": 2, "offset": Vector3(-8, 0, 7)},
		{"cell": 5, "offset": Vector3(7, 0, -5)},
		{"cell": 7, "offset": Vector3(8, 0, 5)},
	]
	for def: Dictionary in placements:
		var inst: Node3D = scene.instantiate()
		var center: Vector3 = ZoneData.get_cell_center(def.cell)
		var world_pos: Vector3 = center + def.offset * ZoneData.WORLD_SCALE
		_anchor_to_ground(inst, world_pos)
		_apply_crafting_bench_materials(inst)
		inst.add_to_group(ProfilerGroups.BUILDINGS)
		add_child(inst)


func _apply_crafting_bench_materials(bench: Node3D) -> void:
	var bench_mesh: MeshInstance3D = bench.get_node_or_null("MeshRoot/Bench")
	if bench_mesh:
		bench_mesh.material_override = _make_toon_material(Color(0.5, 0.35, 0.2))
	var tools: MeshInstance3D = bench.get_node_or_null("MeshRoot/Tools")
	if tools:
		tools.material_override = _make_toon_material(Color(0.4, 0.4, 0.42))
	var indicator: MeshInstance3D = bench.get_node_or_null("MeshRoot/Indicator")
	if indicator:
		indicator.material_override = _make_emissive_material(Color(0.9, 0.6, 0.1), 2.0, 0.5, 0.7)


func _build_chests() -> void:
	var scene: PackedScene = preload("res://ff27/scenes/terminals/normal_chest.tscn")
	var chest_defs: Array = [
		{"cell": 2, "offset": Vector3(12, 0, -5), "loot": [{"item_id": "imperial_seal", "quantity": 1}, {"item_id": "gold_coin", "quantity": 5}]},
		{"cell": 3, "offset": Vector3(-5, 0, -8), "loot": [{"item_id": "old_map_fragment", "quantity": 1}]},
		{"cell": 5, "offset": Vector3(-10, 0, 8), "loot": [{"item_id": "recipe_mushroom_stew", "quantity": 1}, {"item_id": "dried_herbs", "quantity": 3}]},
		{"cell": 7, "offset": Vector3(3, 0, -7), "loot": [{"item_id": "scrap_metal", "quantity": 5}, {"item_id": "tinkers_toolkit", "quantity": 1}]},
		{"cell": 8, "offset": Vector3(-8, 0, 4), "loot": [{"item_id": "waterlogged_journal", "quantity": 1}, {"item_id": "datashard_fragment", "quantity": 1}]},
		{"cell": 9, "offset": Vector3(5, 0, -5), "loot": [{"item_id": "swamp_crystal", "quantity": 1}, {"item_id": "datashard_fragment", "quantity": 2}]},
		{"cell": 1, "offset": Vector3(-6, 0, 5), "loot": [{"item_id": "frost_shard", "quantity": 1}, {"item_id": "datashard_fragment", "quantity": 3}]},
		{"cell": 4, "offset": Vector3(-4, 0, 6), "loot": [{"item_id": "climbing_rope", "quantity": 1}, {"item_id": "scrap_metal", "quantity": 3}]},
	]
	for def: Dictionary in chest_defs:
		var inst: NormalChest = scene.instantiate() as NormalChest
		var center: Vector3 = ZoneData.get_cell_center(def.cell)
		var world_pos: Vector3 = center + def.offset * ZoneData.WORLD_SCALE
		inst.scale = Vector3.ONE * 1.5
		_anchor_to_ground(inst, world_pos)
		inst.loot_table.assign(def.loot)
		inst.save_id = "chest_cell%d" % def.cell
		_apply_chest_materials(inst, def.cell)
		inst.add_to_group(ProfilerGroups.BUILDINGS)
		add_child(inst)


func _apply_chest_materials(chest: Node3D, cell_id: int) -> void:
	var guild_color: Color = _get_zone_guild_color(cell_id)
	var body: MeshInstance3D = chest.get_node_or_null("MeshRoot/Body")
	if body:
		body.material_override = _make_toon_material(Color(0.45, 0.3, 0.15))
	var lid_node: Node3D = chest.get_node_or_null("MeshRoot/Lid")
	if lid_node:
		var lid_mesh: MeshInstance3D = lid_node.get_node_or_null("LidMesh")
		if lid_mesh:
			var lid_color: Color = Color(0.45, 0.3, 0.15).lerp(guild_color, 0.3)
			lid_mesh.material_override = _make_toon_material(lid_color)
	var lock: MeshInstance3D = chest.get_node_or_null("MeshRoot/EmissiveLock")
	if lock:
		lock.material_override = _make_emissive_material(guild_color, 2.0, 0.5, 0.7)


func _build_access_points() -> void:
	var scene: PackedScene = preload("res://ff27/scenes/terminals/access_point.tscn")
	var ap_defs: Array = [
		{
			"cell": 5, "offset": Vector3(10, 0, -8),
			"reward_type": "gate", "gate_from": 5, "gate_to": 4,
			"loot": []
		},
		{
			"cell": 9, "offset": Vector3(-6, 0, -6),
			"reward_type": "loot", "gate_from": -1, "gate_to": -1,
			"loot": [{"item_id": "encrypted_datashard_bundle", "quantity": 1}, {"item_id": "shadow_legion_cipher", "quantity": 1}]
		},
		{
			"cell": 4, "offset": Vector3(5, 0, -6),
			"reward_type": "loot", "gate_from": -1, "gate_to": -1,
			"loot": [{"item_id": "encrypted_datashard_bundle", "quantity": 1}, {"item_id": "trashfighter_schematics", "quantity": 1}]
		},
	]
	for def: Dictionary in ap_defs:
		var inst: AccessPoint = scene.instantiate() as AccessPoint
		var center: Vector3 = ZoneData.get_cell_center(def.cell)
		var world_pos: Vector3 = center + def.offset * ZoneData.WORLD_SCALE
		_anchor_to_ground(inst, world_pos)
		inst.reward_type = def.reward_type
		inst.gate_target_from = def.gate_from
		inst.gate_target_to = def.gate_to
		inst.loot_table.assign(def.loot)
		inst.save_id = "ap_cell%d" % def.cell
		_apply_access_point_materials(inst)
		inst.add_to_group(ProfilerGroups.BUILDINGS)
		add_child(inst)


func _apply_access_point_materials(ap: Node3D) -> void:
	var pillar: MeshInstance3D = ap.get_node_or_null("MeshRoot/Pillar")
	if pillar:
		pillar.material_override = _make_toon_material(Color(0.15, 0.15, 0.18))
	var antenna: MeshInstance3D = ap.get_node_or_null("MeshRoot/Antenna")
	if antenna:
		antenna.material_override = _make_toon_material(Color(0.3, 0.3, 0.35))
	# Progress bar materials
	var bg: MeshInstance3D = ap.get_node_or_null("ProgressBar/Background")
	if bg:
		bg.material_override = _make_toon_material(Color(0.2, 0.2, 0.2))
	var fill: MeshInstance3D = ap.get_node_or_null("ProgressBar/Fill")
	if fill:
		fill.material_override = _make_emissive_material(Color(0.1, 0.8, 0.2), 2.0)
