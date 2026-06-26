## IslandStructures — builds the island map's stone fort and wooden dock port from low-poly
## primitives. There are no fort/dock prop assets in the catalogue, so these landmarks are
## assembled in code (like the dungeon's canyon walls) rather than placed through the build
## layout. Everything is seated on the generated surface via IslandMapGenerator.surface_height,
## so it sits on the island's terrain without a live terrain node.
##
## Kept deliberately cheap (a few dozen MeshInstance3Ds, primitives with explicit low
## tessellation, shared materials) to stay inside the Compatibility-renderer draw-call budget,
## and tagged ProfilerGroups.BUILDINGS so the Performance panel can attribute their cost.
class_name IslandStructures

## The rideable boat scene moored at the dock (one per Empire Icon ship).
const BOAT_SCENE: PackedScene = preload("res://ff27/scenes/npc/boat.tscn")


## Builds the fort (inland) and the dock port (on the docks-half shoreline) as children of `map`.
static func build(map: Node3D, seed_value: int, def: MapDefinition) -> void:
	var stone: StandardMaterial3D = _mat(Color(0.62, 0.6, 0.56))
	var stone_dark: StandardMaterial3D = _mat(Color(0.5, 0.48, 0.45))
	var roof: StandardMaterial3D = _mat(Color(0.45, 0.22, 0.2))
	var wood: StandardMaterial3D = _mat(Color(0.45, 0.32, 0.2))
	var wood_dark: StandardMaterial3D = _mat(Color(0.32, 0.22, 0.14))
	_build_fort(map, seed_value, def, stone, stone_dark, roof)
	_build_docks(map, seed_value, def, wood, wood_dark)


# ── Fort ──────────────────────────────────────────────────────────────────────────────

static func _build_fort(map: Node3D, seed_value: int, def: MapDefinition, stone: StandardMaterial3D, stone_dark: StandardMaterial3D, roof: StandardMaterial3D) -> void:
	var root: Node3D = Node3D.new()
	root.name = "Fort"
	map.add_child(root)

	var fp: Vector3 = IslandMapGenerator.fort_point(seed_value, def)
	var cx: float = fp.x
	var cz: float = fp.z
	var half: float = 22.0
	var thick: float = 2.5
	var wall_h: float = 9.0

	# Curtain walls (an axis-aligned square).
	_box(root, "WallN", Vector3(2.0 * half + thick, wall_h, thick), Vector3(cx, _seat_y(seed_value, def, cx, cz - half, wall_h, 2.0), cz - half), 0.0, stone)
	_box(root, "WallS", Vector3(2.0 * half + thick, wall_h, thick), Vector3(cx, _seat_y(seed_value, def, cx, cz + half, wall_h, 2.0), cz + half), 0.0, stone)
	_box(root, "WallE", Vector3(thick, wall_h, 2.0 * half + thick), Vector3(cx + half, _seat_y(seed_value, def, cx + half, cz, wall_h, 2.0), cz), 0.0, stone)
	_box(root, "WallW", Vector3(thick, wall_h, 2.0 * half + thick), Vector3(cx - half, _seat_y(seed_value, def, cx - half, cz, wall_h, 2.0), cz), 0.0, stone)

	# Corner towers with conical roofs.
	var tower_h: float = 14.0
	var roof_h: float = 5.0
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var tx: float = cx + corner.x * half
		var tz: float = cz + corner.y * half
		var ty: float = _seat_y(seed_value, def, tx, tz, tower_h, 2.0)
		_cyl(root, "Tower", 4.5, 4.5, tower_h, Vector3(tx, ty, tz), stone_dark)
		_cyl(root, "TowerRoof", 5.3, 0.1, roof_h, Vector3(tx, ty + tower_h * 0.5 + roof_h * 0.5, tz), roof)

	# Central keep with a roof.
	var keep_h: float = 16.0
	var ky: float = _seat_y(seed_value, def, cx, cz, keep_h, 2.0)
	_box(root, "Keep", Vector3(16.0, keep_h, 16.0), Vector3(cx, ky, cz), 0.0, stone)
	var keep_roof_h: float = 7.0
	_cyl(root, "KeepRoof", 11.5, 0.1, keep_roof_h, Vector3(cx, ky + keep_h * 0.5 + keep_roof_h * 0.5, cz), roof)

	# A taller gatehouse on the wall facing the island centre (the side the player approaches).
	var world_half: float = TerrainGenerator.WORLD_SIZE * 0.5
	var to_center: Vector2 = Vector2(world_half - cx, -world_half - cz)
	var gate_h: float = 13.0
	if absf(to_center.x) >= absf(to_center.y):
		var gx: float = cx + signf(to_center.x) * half
		_box(root, "Gatehouse", Vector3(thick + 2.0, gate_h, 12.0), Vector3(gx, _seat_y(seed_value, def, gx, cz, gate_h, 2.0), cz), 0.0, stone_dark)
	else:
		var gz: float = cz + signf(to_center.y) * half
		_box(root, "Gatehouse", Vector3(12.0, gate_h, thick + 2.0), Vector3(cx, _seat_y(seed_value, def, cx, gz, gate_h, 2.0), gz), 0.0, stone_dark)


# ── Dock port ─────────────────────────────────────────────────────────────────────────

static func _build_docks(map: Node3D, seed_value: int, def: MapDefinition, wood: StandardMaterial3D, wood_dark: StandardMaterial3D) -> void:
	var root: Node3D = Node3D.new()
	root.name = "Docks"
	map.add_child(root)

	var shore: Vector3 = IslandMapGenerator.docks_point(seed_value, def)
	var dir3: Vector3 = IslandMapGenerator.docks_outward(seed_value)
	var dir: Vector2 = Vector2(dir3.x, dir3.z)              # outward over the water (XZ)
	var perp: Vector2 = Vector2(-dir.y, dir.x)              # across the pier
	var yaw: float = atan2(dir.x, dir.y)                    # aligns a box's local +Z with `dir`

	var deck_len: float = 64.0
	var deck_w: float = 13.0
	var thick: float = 1.2
	# Sit the deck just above the shore ground (so it meets the beach, not buried in it) while
	# staying well clear of the sea so the pier reads as raised over the water.
	var deck_y: float = maxf(IslandMapGenerator.SEA_LEVEL + 2.2, shore.y + 0.4)
	var start: Vector2 = Vector2(shore.x, shore.z) - dir * 8.0   # begin a little inland
	var deck_center: Vector2 = start + dir * (deck_len * 0.5)

	_box(root, "Deck", Vector3(deck_w, thick, deck_len), Vector3(deck_center.x, deck_y - thick * 0.5, deck_center.y), yaw, wood, true)
	for side: float in [-1.0, 1.0]:
		var rail_c: Vector2 = deck_center + perp * (side * (deck_w * 0.5 - 0.4))
		_box(root, "Rail", Vector3(0.5, 1.0, deck_len), Vector3(rail_c.x, deck_y + 0.5, rail_c.y), yaw, wood_dark)

	# Support posts down to the seabed.
	var pairs: int = 5
	for k in range(pairs):
		var along: float = 6.0 + float(k) * ((deck_len - 8.0) / float(pairs - 1))
		for pside: float in [-1.0, 1.0]:
			var pp: Vector2 = start + dir * along + perp * (pside * (deck_w * 0.5 - 1.0))
			var seabed: float = IslandMapGenerator.surface_height(seed_value, def, pp.x, pp.y)
			var top: float = deck_y - thick
			var bottom: float = seabed - 1.0
			_cyl(root, "Post", 0.6, 0.6, maxf(top - bottom, 1.0), Vector3(pp.x, (top + bottom) * 0.5, pp.y), wood_dark)

	# Mooring posts at the seaward end.
	var endp: Vector2 = start + dir * (deck_len - 2.0)
	for mside: float in [-1.0, 1.0]:
		var mp: Vector2 = endp + perp * (mside * (deck_w * 0.5 + 0.5))
		var sb: float = IslandMapGenerator.surface_height(seed_value, def, mp.x, mp.y) - 1.0
		var mtop: float = deck_y + 1.6
		_cyl(root, "Mooring", 0.7, 0.7, maxf(mtop - sb, 1.0), Vector3(mp.x, (mtop + sb) * 0.5, mp.y), wood_dark)

	# Three rideable boats moored over the water beside the seaward half of the pier — the three
	# Empire Icon ships. Each boat's inner edge sits at the pier edge so the player can walk out and
	# step aboard, then sail to the islets (board with [E]).
	_moor_boat(map, "res://empire_icon/assets/Light Boat.glb", 6.0, 0.7, 0.25, "Skiff",
			start + dir * 38.0 - perp * (deck_w * 0.5 + 6.0 * 0.15), yaw)
	_moor_boat(map, "res://empire_icon/assets/Transport Ship.glb", 9.0, 1.0, 0.35, "Transport",
			start + dir * 50.0 + perp * (deck_w * 0.5 + 9.0 * 0.15), yaw)
	_moor_boat(map, "res://empire_icon/assets/War Ship.glb", 13.0, 1.3, 0.45, "Warship",
			start + dir * 60.0 - perp * (deck_w * 0.5 + 13.0 * 0.15), yaw)


## Instances one rideable Boat (an Empire Icon ship) moored at world XZ `at`, floating at the sea
## surface and facing `yaw`. configure() runs before add_child so the boat builds the right hull.
static func _moor_boat(map: Node3D, model: String, length: float, deck_h: float, draft: float, boat_name: String, at: Vector2, yaw: float) -> void:
	var boat: Boat = BOAT_SCENE.instantiate() as Boat
	if boat == null:
		return
	boat.configure(model, length, deck_h, draft, boat_name)
	map.add_child(boat)
	boat.global_position = Vector3(at.x, IslandMapGenerator.SEA_LEVEL - draft, at.y)
	boat.rotation.y = yaw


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
static func _seat_y(seed_value: int, def: MapDefinition, wx: float, wz: float, height: float, sink: float) -> float:
	return IslandMapGenerator.surface_height(seed_value, def, wx, wz) + height * 0.5 - sink
