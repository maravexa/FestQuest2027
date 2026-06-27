## IslandStructures — builds the island map's stone fort and wooden dock port from low-poly
## primitives. There are no fort/dock prop assets in the catalogue, so these landmarks are
## assembled in code (like the dungeon's canyon walls) rather than placed through the build
## layout. Everything is seated on the generated surface via IslandOceanProvider.surface_height,
## so it sits on the streamed island terrain without querying a live terrain node.
##
## Kept deliberately cheap (a few dozen MeshInstance3Ds, primitives with explicit low
## tessellation, shared materials) to stay inside the Compatibility-renderer draw-call budget,
## and tagged ProfilerGroups.BUILDINGS so the Performance panel can attribute their cost.
class_name IslandStructures

## The rideable boat scene moored at the dock (one per Empire Icon ship).
const BOAT_SCENE: PackedScene = preload("res://ff27/scenes/npc/boat.tscn")

## Structure scale — matches the island footprint (the island is ~2× the first pass), so the fort,
## dock and ships stay proportionate to it.
const S: float = 2.0


## Builds the fort (inland) and the dock port (on the docks-arc shoreline) as children of `map`. The
## sea + seafloor are streamed by the ChunkManager, not built here.
static func build(map: Node3D, seed_value: int) -> void:
	var stone: StandardMaterial3D = _mat(Color(0.62, 0.6, 0.56))
	var stone_dark: StandardMaterial3D = _mat(Color(0.5, 0.48, 0.45))
	var roof: StandardMaterial3D = _mat(Color(0.45, 0.22, 0.2))
	var wood: StandardMaterial3D = _mat(Color(0.45, 0.32, 0.2))
	var wood_dark: StandardMaterial3D = _mat(Color(0.32, 0.22, 0.14))
	# No endless-ocean sheet here any more — the ChunkManager streams a real, infinite seafloor + sea.
	_build_fort(map, seed_value, stone, stone_dark, roof)
	_build_docks(map, seed_value, wood, wood_dark)


# ── Fort ──────────────────────────────────────────────────────────────────────────────

static func _build_fort(map: Node3D, seed_value: int, stone: StandardMaterial3D, stone_dark: StandardMaterial3D, roof: StandardMaterial3D) -> void:
	var root: Node3D = Node3D.new()
	root.name = "Fort"
	map.add_child(root)

	var fp: Vector3 = IslandOceanProvider.fort_point(seed_value)
	var cx: float = fp.x
	var cz: float = fp.z
	var half: float = 22.0 * S
	var thick: float = 2.5 * S
	var wall_h: float = 9.0 * S
	var sink: float = 2.0 * S   # how far each piece's base sinks into the surface (scaled to match)

	# Curtain walls (an axis-aligned square).
	_box(root, "WallN", Vector3(2.0 * half + thick, wall_h, thick), Vector3(cx, _seat_y(seed_value,cx, cz - half, wall_h, sink), cz - half), 0.0, stone)
	_box(root, "WallS", Vector3(2.0 * half + thick, wall_h, thick), Vector3(cx, _seat_y(seed_value,cx, cz + half, wall_h, sink), cz + half), 0.0, stone)
	_box(root, "WallE", Vector3(thick, wall_h, 2.0 * half + thick), Vector3(cx + half, _seat_y(seed_value,cx + half, cz, wall_h, sink), cz), 0.0, stone)
	_box(root, "WallW", Vector3(thick, wall_h, 2.0 * half + thick), Vector3(cx - half, _seat_y(seed_value,cx - half, cz, wall_h, sink), cz), 0.0, stone)

	# Corner towers with conical roofs.
	var tower_h: float = 14.0 * S
	var roof_h: float = 5.0 * S
	var tower_r: float = 4.5 * S
	var tower_roof_r: float = 5.3 * S
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var tx: float = cx + corner.x * half
		var tz: float = cz + corner.y * half
		var ty: float = _seat_y(seed_value,tx, tz, tower_h, sink)
		_cyl(root, "Tower", tower_r, tower_r, tower_h, Vector3(tx, ty, tz), stone_dark)
		_cyl(root, "TowerRoof", tower_roof_r, 0.1, roof_h, Vector3(tx, ty + tower_h * 0.5 + roof_h * 0.5, tz), roof)

	# Central keep with a roof.
	var keep_w: float = 16.0 * S
	var keep_h: float = 16.0 * S
	var ky: float = _seat_y(seed_value,cx, cz, keep_h, sink)
	_box(root, "Keep", Vector3(keep_w, keep_h, keep_w), Vector3(cx, ky, cz), 0.0, stone)
	var keep_roof_h: float = 7.0 * S
	_cyl(root, "KeepRoof", 11.5 * S, 0.1, keep_roof_h, Vector3(cx, ky + keep_h * 0.5 + keep_roof_h * 0.5, cz), roof)

	# A taller gatehouse on the wall facing the island centre (the side the player approaches).
	# The island centre (the volcano) is the world origin, so the gatehouse faces back toward it.
	var to_center: Vector2 = Vector2(-cx, -cz)
	var gate_h: float = 13.0 * S
	if absf(to_center.x) >= absf(to_center.y):
		var gx: float = cx + signf(to_center.x) * half
		_box(root, "Gatehouse", Vector3(thick + 2.0 * S, gate_h, 12.0 * S), Vector3(gx, _seat_y(seed_value,gx, cz, gate_h, sink), cz), 0.0, stone_dark)
	else:
		var gz: float = cz + signf(to_center.y) * half
		_box(root, "Gatehouse", Vector3(12.0 * S, gate_h, thick + 2.0 * S), Vector3(cx, _seat_y(seed_value,cx, gz, gate_h, sink), gz), 0.0, stone_dark)


# ── Dock port ─────────────────────────────────────────────────────────────────────────

static func _build_docks(map: Node3D, seed_value: int, wood: StandardMaterial3D, wood_dark: StandardMaterial3D) -> void:
	var root: Node3D = Node3D.new()
	root.name = "Docks"
	map.add_child(root)

	var shore: Vector3 = IslandOceanProvider.docks_point(seed_value)
	var dir3: Vector3 = IslandOceanProvider.docks_outward(seed_value)
	var dir: Vector2 = Vector2(dir3.x, dir3.z)              # outward over the water (XZ)
	var perp: Vector2 = Vector2(-dir.y, dir.x)              # across the pier
	var yaw: float = atan2(dir.x, dir.y)                    # aligns a box's local +Z with `dir`

	var deck_len: float = 64.0 * S
	var deck_w: float = 13.0 * S
	# A THIN walkable deck (1/5 the old slab) — a low platform the player can step/jump onto, not a
	# tall ledge. Length and width are unchanged.
	var thick: float = 1.2 * S / 5.0
	# Sit the deck just above the shore ground and only a little over the sea, so the player can step
	# onto it from the beach or jump up from the water (the old +2.2·S raise put it out of reach).
	var deck_y: float = maxf(IslandOceanProvider.SEA_LEVEL + 0.9 * S, shore.y + 0.3 * S)
	var start: Vector2 = Vector2(shore.x, shore.z) - dir * 8.0 * S   # begin a little inland
	var deck_center: Vector2 = start + dir * (deck_len * 0.5)

	_box(root, "Deck", Vector3(deck_w, thick, deck_len), Vector3(deck_center.x, deck_y - thick * 0.5, deck_center.y), yaw, wood, true)
	for side: float in [-1.0, 1.0]:
		var rail_c: Vector2 = deck_center + perp * (side * (deck_w * 0.5 - 0.4 * S))
		_box(root, "Rail", Vector3(0.5 * S, 1.0 * S, deck_len), Vector3(rail_c.x, deck_y + 0.5 * S, rail_c.y), yaw, wood_dark)

	# Support posts down to the seabed.
	var pairs: int = 5
	for k in range(pairs):
		var along: float = 6.0 * S + float(k) * ((deck_len - 8.0 * S) / float(pairs - 1))
		for pside: float in [-1.0, 1.0]:
			var pp: Vector2 = start + dir * along + perp * (pside * (deck_w * 0.5 - 1.0 * S))
			var seabed: float = IslandOceanProvider.surface_height(seed_value, pp.x, pp.y)
			var top: float = deck_y - thick
			var bottom: float = seabed - 1.0 * S
			_cyl(root, "Post", 0.6 * S, 0.6 * S, maxf(top - bottom, 1.0), Vector3(pp.x, (top + bottom) * 0.5, pp.y), wood_dark)

	# Mooring posts at the seaward end.
	var endp: Vector2 = start + dir * (deck_len - 2.0 * S)
	for mside: float in [-1.0, 1.0]:
		var mp: Vector2 = endp + perp * (mside * (deck_w * 0.5 + 0.5 * S))
		var sb: float = IslandOceanProvider.surface_height(seed_value, mp.x, mp.y) - 1.0 * S
		var mtop: float = deck_y + 1.6 * S
		_cyl(root, "Mooring", 0.7 * S, 0.7 * S, maxf(mtop - sb, 1.0), Vector3(mp.x, (mtop + sb) * 0.5, mp.y), wood_dark)

	# The player's OWNED fleet (bought + customised at the Shipyard), at island scale (S), moored over
	# the water along the seaward half of the pier (alternating sides). The pier is empty until the
	# first hull is purchased; the player walks out and boards a ship with [E]. New purchases are
	# moored live by IslandMap (ship_purchased → moor_ship_at_dock), so they appear without a reload.
	var fleet: Array[ShipBlueprint] = ShipyardManager.owned_ships()
	for i: int in range(fleet.size()):
		moor_ship_at_dock(map, seed_value, fleet[i].id, i)


## The pier's mooring frame (deterministic from the seed): the start point, outward/across directions
## and deck width that place a ship in its pier slot. Recomputed both at build time and when a ship is
## bought mid-session, so a live mooring lands in the exact slot the rebuild would use.
static func _dock_mooring_frame(seed_value: int) -> Dictionary:
	var shore: Vector3 = IslandOceanProvider.docks_point(seed_value)
	var dir3: Vector3 = IslandOceanProvider.docks_outward(seed_value)
	var dir: Vector2 = Vector2(dir3.x, dir3.z)
	return {
		"start": Vector2(shore.x, shore.z) - dir * 8.0 * S,
		"dir": dir,
		"perp": Vector2(-dir.y, dir.x),
		"deck_w": 13.0 * S,
		"yaw": atan2(dir.x, dir.y),
	}


## Moors owned ship `blueprint_id` at pier slot `index` (its deterministic position). Public so the
## live ship-purchase hook can add a newly-bought ship without rebuilding the whole dock.
static func moor_ship_at_dock(map: Node3D, seed_value: int, blueprint_id: StringName, index: int) -> void:
	var f: Dictionary = _dock_mooring_frame(seed_value)
	# Start toward the deeper, seaward end of the pier (the depth check below pushes out further if the
	# slot still grounds), so a moored ship always floats in water it can actually sail out of.
	var along: float = (36.0 + float(index) * 8.0) * S
	var side: float = -1.0 if index % 2 == 0 else 1.0
	_moor_ship(map, seed_value, blueprint_id, f["start"] + f["dir"] * along, f["dir"], f["perp"], f["deck_w"], side, f["yaw"])


## Instances one rideable Boat built from a ShipBlueprint, moored beside the pier at `base` (world XZ),
## offset across the pier by `side` and stepped seaward (`dir`) until the seabed clears the hull, facing
## `yaw`. configure_blueprint() runs before add_child so the boat assembles its rigged hull (and knows
## its draft for seating + the depth check).
static func _moor_ship(map: Node3D, seed_value: int, blueprint_id: StringName, base: Vector2, dir: Vector2, perp: Vector2, deck_w: float, side: float, yaw: float) -> void:
	var boat: Boat = BOAT_SCENE.instantiate() as Boat
	if boat == null:
		return
	boat.configure_blueprint(blueprint_id, S)
	var hull: ShipHull = _hull_for(blueprint_id)
	var clearance: float = (deck_w * 0.5) + (hull.hull_length * S * 0.15 if hull != null else 1.0 * S)
	var at: Vector2 = base + perp * (side * clearance)
	# Don't moor a ship in water too shallow to float/sail (it would ground and the player couldn't move
	# it). Step it out to sea until the depth clears the hull's draft plus a sailing margin.
	var need: float = boat.draft + 2.0 * S
	for _i in range(24):
		if IslandOceanProvider.SEA_LEVEL - IslandOceanProvider.surface_height(seed_value, at.x, at.y) >= need:
			break
		at += dir * (6.0 * S)
	map.add_child(boat)
	boat.global_position = Vector3(at.x, IslandOceanProvider.SEA_LEVEL - boat.draft, at.y)
	boat.rotation.y = yaw


## The hull archetype behind a blueprint, for the mooring clearance maths (null when unresolvable).
static func _hull_for(blueprint_id: StringName) -> ShipHull:
	var bp: ShipBlueprint = ShipRegistry.get_blueprint(blueprint_id)
	return ShipRegistry.get_hull(bp.hull_id) if bp != null else null



# ── Primitive builders ────────────────────────────────────────────────────────────────

static func _mat(color: Color) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = 0.0
	m.roughness = 1.0
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	return m


## A box mesh. When `solid`, it's wrapped in a StaticBody3D (collision layer 1, like the terrain) with
## a matching box collider so the player can walk on it — used for the pier deck so the player can
## walk out to the moored boats. The fort pieces stay visual-only (you can walk through them, as
## before) to keep this change scoped to the boats.
static func _box(parent: Node3D, p_name: String, size: Vector3, pos: Vector3, yaw: float, mat: Material, solid: bool = false) -> void:
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = size
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.add_to_group(ProfilerGroups.BUILDINGS)
	if not solid:
		mi.name = p_name
		mi.position = pos
		mi.rotation.y = yaw
		parent.add_child(mi)
		return
	var body: StaticBody3D = StaticBody3D.new()
	body.name = p_name
	body.position = pos
	body.rotation.y = yaw
	parent.add_child(body)
	mi.name = "Mesh"
	body.add_child(mi)
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)


## A cylinder (or a cone when top_r ≈ 0), visual-only. radial_segments stays low per the
## scene-efficiency budget (the default 64 would blow the triangle count).
static func _cyl(parent: Node3D, p_name: String, bottom_r: float, top_r: float, height: float, pos: Vector3, mat: Material) -> void:
	var mesh: CylinderMesh = CylinderMesh.new()
	mesh.bottom_radius = bottom_r
	mesh.top_radius = top_r
	mesh.height = height
	mesh.radial_segments = 8
	mesh.rings = 1
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = p_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.add_to_group(ProfilerGroups.BUILDINGS)
	parent.add_child(mi)


## The world Y a piece of the given height should sit at so its base rests on (and sinks `sink`
## into) the generated surface at world (wx, wz).
static func _seat_y(seed_value: int, wx: float, wz: float, height: float, sink: float) -> float:
	return IslandOceanProvider.surface_height(seed_value, wx, wz) + height * 0.5 - sink
