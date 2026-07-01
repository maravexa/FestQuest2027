## ModularDungeonBuilder — builds a procedural, MULTI-LEVEL dungeon from the Modular Dungeons GLB kit
## (Floor Tile / Wall Modular / props). A deterministic tile grid of rooms + corridors becomes real
## 3D geometry: floor tiles, stacked perimeter walls (1–3 cubes high), rise-1/run-2 ramps that join
## rooms sitting at different elevations (levels 0..MAX_LEVEL), a floor-tile ceiling, and free-standing
## cube obstacles — all merged into a couple of draw calls via BuildingMeshMerger (one MeshInstance3D +
## a compound box collider), Compatibility-renderer friendly. Then it dresses the rooms with torches
## (which now carry real OmniLights), loot chests, wall-mounted props and clutter.
##
## The dungeon is a self-contained INTERIOR: DayNightCycle detects dungeon maps and swaps the overworld
## sun/sky/fog/clouds for a dark static environment, so torches are the only meaningful light.
##
## VERTICAL MODULE: one "cube" of height is STEP = the wall piece's fitted height (so stacked walls tile
## flush and meet the ceiling). Levels are spaced STEP apart; a ramp rises STEP over a run of 2 cells.
##
## ROBUST TO UNKNOWN GLB SIZES: each tile type is auto-fit to TILE by measuring its native AABB, so the
## grid lines up whatever scale the kit's pieces were exported at. Things to eyeball once the GLBs are
## imported: TILE (room/corridor scale), STEP (set from the wall height), the wall's facing (model_yaw),
## and the ramp tilt SIGN (see _ramp_piece) / slope (RAMP_RUN_CELLS).
class_name ModularDungeonBuilder
extends RefCounted

## World size of one dungeon tile (floor tile + corridor width). TUNE to taste once the kit is imported.
const TILE: float = 5.0
## Tile-grid extent the rooms are placed within (so the whole dungeon spans ~GRID×TILE world units).
const GRID: int = 32
const MARGIN: int = 2
const MIN_ROOMS: int = 3
const MAX_ROOMS: int = 6
const ROOM_MIN: int = 4
const ROOM_MAX: int = 8

## Elevation: rooms sit at an integer level 0..MAX_LEVEL; floor Y = level * STEP. Consecutive (connected)
## rooms differ by at most one level so each level change is a single rise-1/run-2 ramp.
const MAX_LEVEL: int = 2
## Cells of horizontal run a ramp spans to climb one level (the "2" in rise-1/run-2). Raise to 3 if the
## tilted-tile slope proves too steep to walk in-engine.
const RAMP_RUN_CELLS: int = 2
## Ceiling height (in STEP cubes) of rooms / corridors — this is "walls 1, 2 or 3 high".
const ROOM_HEIGHT_MIN: int = 1
const ROOM_HEIGHT_MAX: int = 3
const CORRIDOR_HEIGHT: int = 2

## Free-standing cube obstacles ("cubes and tunnels"): per eligible room, this many blocks of a 1..3 ×
## 1..3 footprint and 1..3 cubes tall.
const CUBES_PER_ROOM_MAX: int = 2
const CUBE_FOOT_MAX: int = 3
const CUBE_HEIGHT_MAX: int = 3

## Lights: each room and each tunnel light-spot gets a torch+OmniLight with this probability, so ~33%
## stay dark. Hard cap on total lights (Compatibility budget — every OmniLight is per-pixel).
const LIGHT_CHANCE: float = 0.67
const MAX_LIGHTS: int = 24
## One tunnel light candidate every this-many corridor cells.
const TUNNEL_LIGHT_SPACING: int = 3
const LIGHT_COLOR: Color = Color(1.0, 0.72, 0.42)
const LIGHT_ENERGY: float = 2.2
const LIGHT_HEIGHT: float = 2.6   ## Flame height above the floor surface.

## Distance culling for the dressing props (per the scene-efficiency standard) — far props fade out
## inside the interior fog. Generous so nothing in a small room pops.
const CULL_RANGE: float = 60.0
const CULL_MARGIN: float = 10.0

## Loot per chest.
const CHEST_CREDITS: int = 1200

const _DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
const CHEST_SCENE: PackedScene = preload("res://ff27/scenes/terminals/normal_chest.tscn")


## The cheap DATA plan (no nodes): rooms + their levels/heights, the per-cell floor-level map, the ramp
## cells, and the world-space spawn + exit points. DungeonMap calls this in _enter_tree (for the spawn
## marker) before build_node(). Stays node-free, so STEP/floor thickness (which need a GLB sample) are
## resolved later in build_node — the spawn room is forced to level 0, so spawn Y needs no STEP.
static func plan(seed_value: int, index: int) -> Dictionary:
	var rng: RandomNumberGenerator = _rng(seed_value, index, 11)
	var rooms: Array[Rect2i] = _gen_rooms(rng)
	# Room elevations: a bounded random walk so connected rooms differ by ≤1 level. Spawn room = 0.
	var room_levels: Array[int] = []
	room_levels.resize(rooms.size())
	room_levels[0] = 0
	for r in range(1, rooms.size()):
		var delta: int = rng.randi_range(-1, 1)
		room_levels[r] = clampi(room_levels[r - 1] + delta, 0, MAX_LEVEL)
	# Room ceiling heights (the "1/2/3 high" walls).
	var room_heights: Array[int] = []
	room_heights.resize(rooms.size())
	for r in range(rooms.size()):
		room_heights[r] = rng.randi_range(ROOM_HEIGHT_MIN, ROOM_HEIGHT_MAX)

	# Per-cell maps: flat floor cells → level, plus ramp cells → {dir, base, phase}.
	var floor: Dictionary = {}
	var height: Dictionary = {}   # cell → ceiling height in STEP cubes
	for ri in range(rooms.size()):
		var room: Rect2i = rooms[ri]
		for y in range(room.position.y, room.position.y + room.size.y):
			for x in range(room.position.x, room.position.x + room.size.x):
				var cell: Vector2i = Vector2i(x, y)
				floor[cell] = room_levels[ri]
				height[cell] = room_heights[ri]
	var ramps: Dictionary = {}
	for r in range(rooms.size() - 1):
		_carve_corridor(floor, height, ramps, rooms[r], rooms[r + 1], room_levels[r], room_levels[r + 1])

	return {
		"rooms": rooms,
		"room_levels": room_levels,
		"room_heights": room_heights,
		"floor": floor,
		"height": height,
		"ramps": ramps,
		# Spawn room is level 0; DungeonMap adds its own GROUND_CLEARANCE.
		"spawn": _cell_world(rooms[0].get_center()),
		"exit": _cell_world(rooms[rooms.size() - 1].get_center())
			+ Vector3(0.0, float(room_levels[rooms.size() - 1]) * TILE, 0.0),
	}


## Builds the dungeon geometry + dressing as one Node3D (added to the map by DungeonMap in _ready).
static func build_node(seed_value: int, index: int, plan_data: Dictionary) -> Node3D:
	var floor: Dictionary = plan_data["floor"]
	var height: Dictionary = plan_data["height"]
	var ramps: Dictionary = plan_data["ramps"]
	var rooms: Array[Rect2i] = plan_data["rooms"]
	var room_levels: Array[int] = plan_data["room_levels"]
	var root: Node3D = Node3D.new()
	root.name = "ModularDungeon"

	# Auto-fit the floor + wall tiles to TILE by measuring their native AABB (works at any export scale).
	var floor_fit: Dictionary = _fit(&"dng_floor_tile")
	var wall_fit: Dictionary = _fit(&"dng_wall")
	# Vertical module = the fitted wall height, so stacked walls tile flush and meet the ceiling. Falls
	# back to TILE when the GLBs aren't imported yet (dry-run / first launch before the import pass).
	var step: float = float(wall_fit["height"])
	if step < 0.01:
		step = TILE
	var floor_thick: float = float(floor_fit["height"])
	var ctx: Dictionary = {
		"step": step, "floor_thick": floor_thick, "floor_fit": floor_fit, "wall_fit": wall_fit,
	}

	var def: BuildingDefinition = BuildingDefinition.new()
	def.building_id = StringName("dungeon_%d_%d" % [seed_value, index])

	# 1) Flat floor tiles + perimeter/retaining walls + ceiling, per walkable cell.
	for cell: Vector2i in floor:
		var level: int = floor[cell]
		var ceil_h: int = height[cell]
		var base_y: float = float(level) * step
		var surface_y: float = base_y + floor_thick
		def.pieces.append(_tile_piece(&"dng_floor_tile", _cell_world(cell) + Vector3(0, base_y, 0), 0.0, floor_fit))
		# Ceiling: a plain floor tile capping the walls (per design — "ceiling = floor tiles").
		var ceil_y: float = surface_y + float(ceil_h) * step
		def.pieces.append(_tile_piece(&"dng_floor_tile", _cell_world(cell) + Vector3(0, ceil_y, 0), 0.0, floor_fit))
		# Walls on every edge that is not an open walkable connection.
		for dir: Vector2i in _DIRS:
			if _edge_open(cell, dir, floor, ramps):
				continue
			_wall_stack(def, cell, dir, surface_y, ceil_h, ctx)

	# 2) Ramps (tilted floor tiles) + their channelling side walls.
	for cell: Vector2i in ramps:
		_ramp_piece(def, cell, ramps[cell], ctx)

	# 3) Free-standing cube obstacles inside the rooms.
	_build_cubes(def, seed_value, index, rooms, room_levels, floor, ctx)

	var geo: Node3D = BuildingMeshMerger.instance(def)
	if geo != null:
		root.add_child(geo)

	_build_dressing(root, seed_value, index, plan_data, ctx)
	return root


# ── Layout ───────────────────────────────────────────────────────────────────────

## Non-overlapping rooms (1-tile gap) placed in the grid; corridors connect them in sequence.
static func _gen_rooms(rng: RandomNumberGenerator) -> Array[Rect2i]:
	var count: int = rng.randi_range(MIN_ROOMS, MAX_ROOMS)
	var rooms: Array[Rect2i] = []
	var attempts: int = 0
	while rooms.size() < count and attempts < 60:
		attempts += 1
		var w: int = rng.randi_range(ROOM_MIN, ROOM_MAX)
		var h: int = rng.randi_range(ROOM_MIN, ROOM_MAX)
		var x: int = rng.randi_range(MARGIN, GRID - MARGIN - w)
		var y: int = rng.randi_range(MARGIN, GRID - MARGIN - h)
		var rect: Rect2i = Rect2i(x, y, w, h)
		var clash: bool = false
		for o: Rect2i in rooms:
			if rect.grow(1).intersects(o):
				clash = true
				break
		if not clash:
			rooms.append(rect)
	if rooms.is_empty():
		rooms.append(Rect2i(GRID / 2 - 3, GRID / 2 - 3, 6, 6))
	return rooms


## L-shaped 1-tile corridor (horizontal leg first) between two rooms' centres. Flat cells run at room A's
## level; if the two rooms differ in level, the RAMP_RUN_CELLS cells just outside room B become a ramp
## that climbs/descends one level into B. Writes flat cells into `floor`/`height` and ramp cells into
## `ramps` (cell → {dir, base, phase}).
static func _carve_corridor(floor: Dictionary, height: Dictionary, ramps: Dictionary,
		room_a: Rect2i, room_b: Rect2i, level_a: int, level_b: int) -> void:
	var a: Vector2i = room_a.get_center()
	var b: Vector2i = room_b.get_center()
	# Ordered list of corridor cells outside both rooms (the path that needs floor/walls).
	var path: Array[Vector2i] = []
	var x: int = a.x
	while x != b.x:
		var c: Vector2i = Vector2i(x, a.y)
		if not room_a.has_point(c) and not room_b.has_point(c):
			path.append(c)
		x += signi(b.x - a.x)
	var y: int = a.y
	while y != b.y:
		var c2: Vector2i = Vector2i(b.x, y)
		if not room_a.has_point(c2) and not room_b.has_point(c2):
			path.append(c2)
		y += signi(b.y - a.y)

	# Default: whole corridor flat at room A's level.
	for c3: Vector2i in path:
		if not floor.has(c3):
			floor[c3] = level_a
			height[c3] = CORRIDOR_HEIGHT

	if level_a == level_b or path.is_empty():
		return
	# Turn the last `run` path cells (those nearest room B) into a ramp climbing one level into B. `run`
	# is the ideal RAMP_RUN_CELLS, shortened if the corridor is too short — better a steeper-but-CONNECTED
	# ramp than a wall that seals off room B. `base` is the LOWER of the two levels; phase 0 = low half.
	var run: int = mini(RAMP_RUN_CELLS, path.size())
	var ascending: bool = level_b > level_a
	var base_level: int = mini(level_a, level_b)
	for i in range(run):
		var cell: Vector2i = path[path.size() - run + i]
		# Direction of travel toward B at this cell.
		var nxt: Vector2i = b if i == run - 1 else path[path.size() - run + i + 1]
		var dir: Vector2i = (nxt - cell).sign()
		if dir == Vector2i.ZERO:
			dir = (b - cell).sign()
		# Phase along the climb (0..run-1) measured from the LOW end of the ramp.
		var phase: int = i if ascending else (run - 1 - i)
		floor.erase(cell)   # ramp cells are not flat floor
		height.erase(cell)
		# `dir` is stored pointing UP the ramp (toward higher level) so geometry tilts consistently.
		ramps[cell] = {"dir": dir if ascending else -dir, "base": base_level, "phase": phase, "run": run}


# ── Geometry ───────────────────────────────────────────────────────────────────────

## True when the edge of `cell` toward `dir` is an OPEN walkable connection (no wall): same-level flat
## neighbour, or a ramp neighbour whose run axis is along this edge.
static func _edge_open(cell: Vector2i, dir: Vector2i, floor: Dictionary, ramps: Dictionary) -> bool:
	var n: Vector2i = cell + dir
	if floor.has(n):
		return floor.has(cell) and floor[n] == floor[cell]
	if ramps.has(n):
		var rdir: Vector2i = ramps[n]["dir"]
		return dir == rdir or dir == -rdir
	return false


## A floor/wall piece placement at world `at` (its base seated at at.y), facing `yaw`, scaled to TILE.
static func _tile_piece(asset_id: StringName, at: Vector3, yaw: float, fit: Dictionary) -> BuildPlacement:
	var p: BuildPlacement = BuildPlacement.new()
	p.asset_id = asset_id
	p.position = at + Vector3(0.0, float(fit["seat"]), 0.0)
	p.rotation = Vector3(0.0, yaw, 0.0)
	p.scale_mult = float(fit["scale"])
	return p


## Stacks `count` wall pieces on the edge of `cell` toward `dir`, from floor surface `surface_y` upward
## (one piece per STEP), so the wall rises to meet the ceiling.
static func _wall_stack(def: BuildingDefinition, cell: Vector2i, dir: Vector2i,
		surface_y: float, count: int, ctx: Dictionary) -> void:
	var wall_fit: Dictionary = ctx["wall_fit"]
	var step: float = ctx["step"]
	var edge_xz: Vector3 = _cell_world(cell) + Vector3(float(dir.x), 0.0, float(dir.y)) * (TILE * 0.5)
	var yaw: float = atan2(float(dir.x), float(dir.y))
	for i in range(count):
		def.pieces.append(_tile_piece(&"dng_wall", edge_xz + Vector3(0, surface_y + float(i) * step, 0), yaw, wall_fit))


## A two-tile (RAMP_RUN_CELLS) ramp segment: a floor tile tilted along the run, plus side walls that
## channel the player up it. `data` = {dir (points uphill), base (lower level), phase (0..run-1)}.
## TILT SIGN is the in-engine tuning spot — flip the sign if a ramp slopes the wrong way.
static func _ramp_piece(def: BuildingDefinition, cell: Vector2i, data: Dictionary, ctx: Dictionary) -> void:
	var floor_fit: Dictionary = ctx["floor_fit"]
	var step: float = ctx["step"]
	var dir: Vector2i = data["dir"]
	var base: int = data["base"]
	var phase: int = data["phase"]
	var run: int = data["run"]
	var slope: float = atan2(step, float(run) * TILE)
	# Centre height: climb one level over `run` cells, sampled at this cell's mid-point.
	var frac: float = (float(phase) + 0.5) / float(run)
	var y: float = float(base) * step + frac * step
	var tilt: Vector3 = Vector3.ZERO
	if dir.x != 0:
		tilt.z = -slope * signf(float(dir.x))
	else:
		tilt.x = slope * signf(float(dir.y))
	var p: BuildPlacement = BuildPlacement.new()
	p.asset_id = &"dng_floor_tile"
	p.position = _cell_world(cell) + Vector3(0.0, y + float(floor_fit["seat"]), 0.0)
	p.rotation = tilt
	p.scale_mult = float(floor_fit["scale"])
	def.pieces.append(p)
	# Side walls along the two edges perpendicular to the run, from the ramp's lower level up.
	var perp: Vector2i = Vector2i(dir.y, dir.x)   # perpendicular to run
	var surface_y: float = float(base) * step + ctx["floor_thick"]
	_wall_stack(def, cell, perp, surface_y, CORRIDOR_HEIGHT, ctx)
	_wall_stack(def, cell, -perp, surface_y, CORRIDOR_HEIGHT, ctx)


## Free-standing solid cube blocks in the larger rooms (hollow boxes of stacked walls + a floor-tile cap,
## reading as solid cubes from outside). The spawn room is left clear.
static func _build_cubes(def: BuildingDefinition, seed_value: int, index: int, rooms: Array[Rect2i],
		room_levels: Array[int], floor: Dictionary, ctx: Dictionary) -> void:
	var rng: RandomNumberGenerator = _rng(seed_value, index, 13)
	var step: float = ctx["step"]
	for ri in range(1, rooms.size()):
		var room: Rect2i = rooms[ri]
		if room.size.x < 4 or room.size.y < 4:
			continue
		var level: int = room_levels[ri]
		var surface_y: float = float(level) * step + ctx["floor_thick"]
		for _c in range(rng.randi_range(0, CUBES_PER_ROOM_MAX)):
			var fw: int = rng.randi_range(1, mini(CUBE_FOOT_MAX, room.size.x - 2))
			var fd: int = rng.randi_range(1, mini(CUBE_FOOT_MAX, room.size.y - 2))
			var fh: int = rng.randi_range(1, CUBE_HEIGHT_MAX)
			# Anchor inside the room, away from the centre (the chest) and the perimeter.
			var ox: int = rng.randi_range(room.position.x + 1, room.position.x + room.size.x - 1 - fw)
			var oy: int = rng.randi_range(room.position.y + 1, room.position.y + room.size.y - 1 - fd)
			var foot: Dictionary = {}
			for dx in range(fw):
				for dy in range(fd):
					foot[Vector2i(ox + dx, oy + dy)] = true
			if foot.has(room.get_center()):
				continue   # never wall a cube around the room-centre chest
			for fcell: Vector2i in foot:
				for dir: Vector2i in _DIRS:
					if not foot.has(fcell + dir):
						_wall_stack(def, fcell, dir, surface_y, fh, ctx)
				def.pieces.append(_tile_piece(&"dng_floor_tile",
					_cell_world(fcell) + Vector3(0, surface_y + float(fh) * step, 0), 0.0, ctx["floor_fit"]))


# ── Dressing ───────────────────────────────────────────────────────────────────────

## Loot chests + torch lights + wall props + clutter (spawn room kept clear of obstacles). Light enough
## to leave as individual nodes; the heavy floor/wall/ceiling geometry is already merged.
static func _build_dressing(root: Node3D, seed_value: int, index: int, plan_data: Dictionary, ctx: Dictionary) -> void:
	var rng: RandomNumberGenerator = _rng(seed_value, index, 12)
	var rooms: Array[Rect2i] = plan_data["rooms"]
	var room_levels: Array[int] = plan_data["room_levels"]
	var floor: Dictionary = plan_data["floor"]
	var step: float = ctx["step"]
	var floor_thick: float = ctx["floor_thick"]
	var decor: Array[StringName] = [&"dng_barrel", &"dng_crate", &"dng_skull", &"dng_statue", &"dng_coins"]
	var wall_props: Array[StringName] = [&"dng_banner", &"dng_cobweb", &"dng_skull", &"dng_sword_mount"]
	var lights: int = 0

	for ri in range(rooms.size()):
		var room: Rect2i = rooms[ri]
		var surface_y: float = float(room_levels[ri]) * step + floor_thick
		var center: Vector3 = _cell_world(room.get_center()) + Vector3(0, surface_y, 0)

		# A torch + light against a wall in ~2/3 of rooms (the rest stay dark).
		if rng.randf() < LIGHT_CHANCE and lights < MAX_LIGHTS:
			var wall_cell: Vector2i = _room_edge_cell(room, floor, rng)
			_place_torch_light(root, _cell_world(wall_cell) + Vector3(0, surface_y, 0), rng.randf() * TAU)
			lights += 1

		# Wall-mounted props scattered on a few of the room's perimeter walls.
		_scatter_wall_props(root, room, floor, wall_props, surface_y, step, rng)

		if ri == 0:
			continue   # keep the spawn room clear of obstacles
		# A loot chest (real, interactable + saved), seated ON the floor surface (no longer sunk).
		var chest: NormalChest = CHEST_SCENE.instantiate() as NormalChest
		if chest != null:
			chest.save_id = "dungeon_%d_%d_chest_%d" % [seed_value, index, ri]
			chest.credits_reward = CHEST_CREDITS
			root.add_child(chest)
			chest.position = center
			WorldBuilder.apply_distance_culling(chest, CULL_RANGE, CULL_MARGIN)
		# A piece of clutter off to the side, on the floor.
		_place(root, decor[rng.randi() % decor.size()],
			center + Vector3(TILE * 0.6, 0.0, TILE * 0.6), rng.randf() * TAU)

	# Tunnel lights: walk the corridor cells (those outside every room) and light ~2/3 of the spots.
	_light_tunnels(root, plan_data, ctx, rng, lights)


## Places torch lights along corridor cells, one candidate every TUNNEL_LIGHT_SPACING cells, ~2/3 lit.
static func _light_tunnels(root: Node3D, plan_data: Dictionary, ctx: Dictionary,
		rng: RandomNumberGenerator, lights: int) -> void:
	var floor: Dictionary = plan_data["floor"]
	var rooms: Array[Rect2i] = plan_data["rooms"]
	var step: float = ctx["step"]
	var floor_thick: float = ctx["floor_thick"]
	var corridor: Array[Vector2i] = []
	for cell: Vector2i in floor:
		var in_room: bool = false
		for room: Rect2i in rooms:
			if room.has_point(cell):
				in_room = true
				break
		if not in_room:
			corridor.append(cell)
	corridor.sort()
	for i in range(corridor.size()):
		if i % TUNNEL_LIGHT_SPACING != 0:
			continue
		if lights >= MAX_LIGHTS:
			push_warning("ModularDungeon: hit MAX_LIGHTS (%d); %d tunnel spots left dark." % [MAX_LIGHTS, corridor.size() - i])
			return
		if rng.randf() >= LIGHT_CHANCE:
			continue
		var surface_y: float = float(floor[corridor[i]]) * step + floor_thick
		_place_torch_light(root, _cell_world(corridor[i]) + Vector3(0, surface_y, 0), rng.randf() * TAU)
		lights += 1


## A floor cell of `room` that borders empty space (so a torch sits against a wall), or the centre.
static func _room_edge_cell(room: Rect2i, floor: Dictionary, rng: RandomNumberGenerator) -> Vector2i:
	for _a in range(8):
		var cx: int = rng.randi_range(room.position.x, room.position.x + room.size.x - 1)
		var cy: int = rng.randi_range(room.position.y, room.position.y + room.size.y - 1)
		var cell: Vector2i = Vector2i(cx, cy)
		for dir: Vector2i in _DIRS:
			if not floor.has(cell + dir):
				return cell
	return room.get_center()


## Scatters a few wall-mounted props (banners, cobwebs, sword mounts) on the room's perimeter walls.
static func _scatter_wall_props(root: Node3D, room: Rect2i, floor: Dictionary,
		props: Array[StringName], surface_y: float, step: float, rng: RandomNumberGenerator) -> void:
	for y in range(room.position.y, room.position.y + room.size.y):
		for x in range(room.position.x, room.position.x + room.size.x):
			var cell: Vector2i = Vector2i(x, y)
			for dir: Vector2i in _DIRS:
				if floor.has(cell + dir):
					continue   # not a perimeter wall
				if rng.randf() > 0.12:
					continue   # most walls stay bare
				var face: Vector3 = _cell_world(cell) + Vector3(float(dir.x), 0.0, float(dir.y)) * (TILE * 0.45)
				face.y = surface_y + step * 0.55
				var inst: Node3D = SceneAssetRegistry.instantiate_dressed(props[rng.randi() % props.size()], 1.0)
				if inst == null:
					continue
				root.add_child(inst)
				inst.position = face
				inst.rotation.y = atan2(float(dir.x), float(dir.y))
				WorldBuilder.apply_distance_culling(inst, CULL_RANGE, CULL_MARGIN)


## A torch carrying a warm OmniLight, parented to `root`.
static func _place_torch_light(root: Node3D, at: Vector3, yaw: float) -> void:
	var torch: Node3D = SceneAssetRegistry.instantiate_dressed(&"dng_torch", 1.0)
	if torch == null:
		torch = Node3D.new()   # still emit light even if the prop GLB isn't imported yet
	root.add_child(torch)
	torch.position = at
	torch.rotation.y = yaw
	torch.add_to_group(ProfilerGroups.PROPS)
	# Cull the torch model in the distance (the light has its own distance fade below).
	WorldBuilder.apply_distance_culling(torch, CULL_RANGE, CULL_MARGIN)
	var light: OmniLight3D = OmniLight3D.new()
	light.light_color = LIGHT_COLOR
	light.light_energy = LIGHT_ENERGY
	light.omni_range = TILE * 2.2
	light.omni_attenuation = 1.5
	light.shadow_enabled = false   # Compatibility budget — no per-light shadows.
	light.add_to_group(ProfilerGroups.LIGHTS)
	# Cull distant lights so a big dungeon doesn't pay for off-screen omnis.
	light.distance_fade_enabled = true
	light.distance_fade_begin = TILE * 8.0
	light.distance_fade_length = TILE * 2.0
	light.position = Vector3(0.0, LIGHT_HEIGHT, 0.0)
	torch.add_child(light)


## Instantiates + dresses a decorative GLB prop at world `at`, facing `yaw`, parented to `root`.
static func _place(root: Node3D, asset_id: StringName, at: Vector3, yaw: float) -> void:
	var inst: Node3D = SceneAssetRegistry.instantiate_dressed(asset_id, 1.0)
	if inst == null:
		return
	root.add_child(inst)
	inst.position = at
	inst.rotation.y = yaw
	WorldBuilder.apply_distance_culling(inst, CULL_RANGE, CULL_MARGIN)


# ── Helpers ────────────────────────────────────────────────────────────────────────

## Measures a tile asset's native AABB and returns the uniform scale that fits it to TILE plus the Y
## offset that seats its base at y = 0, and its fitted height (size.y * scale). Falls back to identity
## when the GLB isn't imported yet (its placeholder has no mesh) — the dungeon then reads at native
## scale until the import pass runs.
static func _fit(asset_id: StringName) -> Dictionary:
	var sample: Node3D = SceneAssetRegistry.instantiate_dressed(asset_id, 1.0)
	if sample == null:
		return {"scale": 1.0, "seat": 0.0, "height": 0.0}
	var aabb: AABB = ModelMeshBuilder.merged_aabb(sample)
	sample.free()
	var width: float = maxf(aabb.size.x, aabb.size.z)
	if width < 0.01:
		return {"scale": 1.0, "seat": 0.0, "height": 0.0}   # not imported yet
	var scale: float = TILE / width
	return {"scale": scale, "seat": -aabb.position.y * scale, "height": aabb.size.y * scale}


## Tile (grid) coords → world, centred on the origin so the dungeon sits in the middle of the map.
static func _cell_world(cell: Vector2i) -> Vector3:
	return Vector3((float(cell.x) - GRID * 0.5) * TILE, 0.0, (float(cell.y) - GRID * 0.5) * TILE)


static func _rng(seed_value: int, index: int, salt: int) -> RandomNumberGenerator:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value * 1000003 + index * 9176 + salt
	return rng
