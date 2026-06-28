## ModularDungeonBuilder — builds a procedural dungeon from the Modular Dungeons GLB kit (Floor Tile /
## Wall Modular / props), replacing the old "canyon walls" height-carve. A deterministic tile grid of
## rooms + corridors becomes real 3D geometry: a floor tile per floor cell, a wall on every floor-cell
## edge that borders empty space, merged into a couple of draw calls via BuildingMeshMerger (one
## MeshInstance3D + a compound box collider) — Compatibility-renderer friendly. Then it dresses the
## rooms with torches, loot chests and clutter.
##
## ROBUST TO UNKNOWN GLB SIZES: each tile type is auto-fit to TILE by measuring its native AABB, so the
## grid lines up whatever scale the kit's pieces were exported at. The two things to eyeball once the
## GLBs are imported: TILE (room/corridor scale) and the wall's facing (dng_wall's model_yaw).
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

## Loot per chest.
const CHEST_CREDITS: int = 1200

const _DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
const CHEST_SCENE: PackedScene = preload("res://ff27/scenes/terminals/normal_chest.tscn")


## The cheap DATA plan (no nodes): rooms, the floor-cell set, and the world-space spawn + exit points.
## DungeonMap calls this in _enter_tree (for the spawn marker) before build_node().
static func plan(seed_value: int, index: int) -> Dictionary:
	var rng: RandomNumberGenerator = _rng(seed_value, index, 11)
	var rooms: Array[Rect2i] = _gen_rooms(rng)
	var floor: Dictionary = {}
	for room: Rect2i in rooms:
		for y in range(room.position.y, room.position.y + room.size.y):
			for x in range(room.position.x, room.position.x + room.size.x):
				floor[Vector2i(x, y)] = true
	for r in range(rooms.size() - 1):
		_carve_corridor(floor, rooms[r].get_center(), rooms[r + 1].get_center())
	return {
		"rooms": rooms,
		"floor": floor,
		"spawn": _cell_world(rooms[0].get_center()),
		"exit": _cell_world(rooms[rooms.size() - 1].get_center()),
	}


## Builds the dungeon geometry + dressing as one Node3D (added to the map by DungeonMap in _ready).
static func build_node(seed_value: int, index: int, plan_data: Dictionary) -> Node3D:
	var floor: Dictionary = plan_data["floor"]
	var rooms: Array[Rect2i] = plan_data["rooms"]
	var root: Node3D = Node3D.new()
	root.name = "ModularDungeon"

	# Auto-fit the floor + wall tiles to TILE by measuring their native AABB (works at any export scale).
	var floor_fit: Dictionary = _fit(&"dng_floor_tile")
	var wall_fit: Dictionary = _fit(&"dng_wall")

	# Floors + perimeter walls → one merged mesh + compound collider.
	var def: BuildingDefinition = BuildingDefinition.new()
	def.building_id = StringName("dungeon_%d_%d" % [seed_value, index])
	for cell: Vector2i in floor:
		def.pieces.append(_tile_piece(&"dng_floor_tile", _cell_world(cell), 0.0, floor_fit))
		for dir: Vector2i in _DIRS:
			if not floor.has(cell + dir):
				var edge: Vector3 = _cell_world(cell) + Vector3(float(dir.x), 0.0, float(dir.y)) * (TILE * 0.5)
				def.pieces.append(_tile_piece(&"dng_wall", edge, atan2(float(dir.x), float(dir.y)), wall_fit))
	var geo: Node3D = BuildingMeshMerger.instance(def)
	if geo != null:
		root.add_child(geo)

	_build_dressing(root, seed_value, index, rooms, floor)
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


## L-shaped 1-tile corridor (horizontal leg first) carved into the floor set between two centres.
static func _carve_corridor(floor: Dictionary, a: Vector2i, b: Vector2i) -> void:
	var x: int = a.x
	while x != b.x:
		floor[Vector2i(x, a.y)] = true
		x += signi(b.x - a.x)
	var y: int = a.y
	while y != b.y:
		floor[Vector2i(b.x, y)] = true
		y += signi(b.y - a.y)
	floor[b] = true


# ── Geometry ───────────────────────────────────────────────────────────────────────

## A floor/wall piece placement at world `at` (its base seated at at.y), facing `yaw`, scaled to TILE.
static func _tile_piece(asset_id: StringName, at: Vector3, yaw: float, fit: Dictionary) -> BuildPlacement:
	var p: BuildPlacement = BuildPlacement.new()
	p.asset_id = asset_id
	p.position = at + Vector3(0.0, float(fit["seat"]), 0.0)
	p.rotation = Vector3(0.0, yaw, 0.0)
	p.scale_mult = float(fit["scale"])
	return p


## Measures a tile asset's native AABB and returns the uniform scale that fits it to TILE plus the Y
## offset that seats its base at y = 0. Falls back to identity when the GLB isn't imported yet (its
## placeholder has no mesh) — the dungeon then reads at native scale until the import pass runs.
static func _fit(asset_id: StringName) -> Dictionary:
	var sample: Node3D = SceneAssetRegistry.instantiate_dressed(asset_id, 1.0)
	if sample == null:
		return {"scale": 1.0, "seat": 0.0}
	var aabb: AABB = ModelMeshBuilder.merged_aabb(sample)
	sample.free()
	var width: float = maxf(aabb.size.x, aabb.size.z)
	if width < 0.01:
		return {"scale": 1.0, "seat": 0.0}   # not imported yet
	var scale: float = TILE / width
	return {"scale": scale, "seat": -aabb.position.y * scale}


# ── Dressing ───────────────────────────────────────────────────────────────────────

## Loot chests + torches + clutter in the rooms (spawn room kept clear). Light enough to leave as
## individual nodes; the heavy floor/wall geometry is already merged.
static func _build_dressing(root: Node3D, seed_value: int, index: int, rooms: Array[Rect2i], floor: Dictionary) -> void:
	var rng: RandomNumberGenerator = _rng(seed_value, index, 12)
	var decor: Array[StringName] = [&"dng_barrel", &"dng_crate", &"dng_skull", &"dng_statue", &"dng_coins"]
	for ri in range(rooms.size()):
		var room: Rect2i = rooms[ri]
		var center: Vector3 = _cell_world(room.get_center())
		# Torches against a couple of the room's wall cells.
		for _t in range(2):
			var wall_cell: Vector2i = _room_edge_cell(room, floor, rng)
			_place(root, &"dng_torch", _cell_world(wall_cell), rng.randf() * TAU)
		if ri == 0:
			continue   # keep the spawn room clear of obstacles
		# A loot chest (real, interactable + saved) in the room centre.
		var chest: NormalChest = CHEST_SCENE.instantiate() as NormalChest
		if chest != null:
			chest.save_id = "dungeon_%d_%d_chest_%d" % [seed_value, index, ri]
			chest.credits_reward = CHEST_CREDITS
			root.add_child(chest)
			chest.position = center
		# A piece of clutter off to the side.
		_place(root, decor[rng.randi() % decor.size()], center + Vector3(TILE * 0.6, 0.0, TILE * 0.6), rng.randf() * TAU)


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


## Instantiates + dresses a decorative GLB prop at world `at`, facing `yaw`, parented to `root`.
static func _place(root: Node3D, asset_id: StringName, at: Vector3, yaw: float) -> void:
	var inst: Node3D = SceneAssetRegistry.instantiate_dressed(asset_id, 1.0)
	if inst == null:
		return
	root.add_child(inst)
	inst.position = at
	inst.rotation.y = yaw


# ── Helpers ────────────────────────────────────────────────────────────────────────

## Tile (grid) coords → world, centred on the origin so the dungeon sits in the middle of the map.
static func _cell_world(cell: Vector2i) -> Vector3:
	return Vector3((float(cell.x) - GRID * 0.5) * TILE, 0.0, (float(cell.y) - GRID * 0.5) * TILE)


static func _rng(seed_value: int, index: int, salt: int) -> RandomNumberGenerator:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value * 1000003 + index * 9176 + salt
	return rng
