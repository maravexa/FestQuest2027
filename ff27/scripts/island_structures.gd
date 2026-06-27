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

## Structure scale. The island terrain is now 5× taller (IslandMapGenerator.VSCALE), the ships are
## 5× larger, so the fort and dock scale to match and keep the island coherent at the new size.
const S: float = 5.0


## Builds the endless sea, the fort (inland), the dock port (on the docks-half shoreline) and the
## walkways linking the dock to the fort and the hills, all as children of `map`.
static func build(map: Node3D, seed_value: int, def: MapDefinition) -> void:
	var stone: StandardMaterial3D = _mat(Color(0.62, 0.6, 0.56))
	var stone_dark: StandardMaterial3D = _mat(Color(0.5, 0.48, 0.45))
	var roof: StandardMaterial3D = _mat(Color(0.45, 0.22, 0.2))
	var wood: StandardMaterial3D = _mat(Color(0.45, 0.32, 0.2))
	var wood_dark: StandardMaterial3D = _mat(Color(0.32, 0.22, 0.14))
	var path: StandardMaterial3D = _mat(Color(0.7, 0.62, 0.45))   # pale stone / packed-sand road
	_build_endless_ocean(map)
	_build_fort(map, seed_value, def, stone, stone_dark, roof)
	_build_docks(map, seed_value, def, wood, wood_dark)
	_build_connections(map, seed_value, def, path)


# ── Fort ──────────────────────────────────────────────────────────────────────────────

static func _build_fort(map: Node3D, seed_value: int, def: MapDefinition, stone: StandardMaterial3D, stone_dark: StandardMaterial3D, roof: StandardMaterial3D) -> void:
	var root: Node3D = Node3D.new()
	root.name = "Fort"
	map.add_child(root)

	var fp: Vector3 = IslandMapGenerator.fort_point(seed_value, def)
	var cx: float = fp.x
	var cz: float = fp.z
	var half: float = 22.0 * S
	var thick: float = 2.5 * S
	var wall_h: float = 9.0 * S
	var sink: float = 2.0 * S   # how far each piece's base sinks into the surface (scaled to match)

	# Curtain walls (an axis-aligned square).
	_box(root, "WallN", Vector3(2.0 * half + thick, wall_h, thick), Vector3(cx, _seat_y(seed_value, def, cx, cz - half, wall_h, sink), cz - half), 0.0, stone)
	_box(root, "WallS", Vector3(2.0 * half + thick, wall_h, thick), Vector3(cx, _seat_y(seed_value, def, cx, cz + half, wall_h, sink), cz + half), 0.0, stone)
	_box(root, "WallE", Vector3(thick, wall_h, 2.0 * half + thick), Vector3(cx + half, _seat_y(seed_value, def, cx + half, cz, wall_h, sink), cz), 0.0, stone)
	_box(root, "WallW", Vector3(thick, wall_h, 2.0 * half + thick), Vector3(cx - half, _seat_y(seed_value, def, cx - half, cz, wall_h, sink), cz), 0.0, stone)

	# Corner towers with conical roofs.
	var tower_h: float = 14.0 * S
	var roof_h: float = 5.0 * S
	var tower_r: float = 4.5 * S
	var tower_roof_r: float = 5.3 * S
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var tx: float = cx + corner.x * half
		var tz: float = cz + corner.y * half
		var ty: float = _seat_y(seed_value, def, tx, tz, tower_h, sink)
		_cyl(root, "Tower", tower_r, tower_r, tower_h, Vector3(tx, ty, tz), stone_dark)
		_cyl(root, "TowerRoof", tower_roof_r, 0.1, roof_h, Vector3(tx, ty + tower_h * 0.5 + roof_h * 0.5, tz), roof)

	# Central keep with a roof.
	var keep_w: float = 16.0 * S
	var keep_h: float = 16.0 * S
	var ky: float = _seat_y(seed_value, def, cx, cz, keep_h, sink)
	_box(root, "Keep", Vector3(keep_w, keep_h, keep_w), Vector3(cx, ky, cz), 0.0, stone)
	var keep_roof_h: float = 7.0 * S
	_cyl(root, "KeepRoof", 11.5 * S, 0.1, keep_roof_h, Vector3(cx, ky + keep_h * 0.5 + keep_roof_h * 0.5, cz), roof)

	# A taller gatehouse on the wall facing the island centre (the side the player approaches).
	var world_half: float = TerrainGenerator.WORLD_SIZE * 0.5
	var to_center: Vector2 = Vector2(world_half - cx, -world_half - cz)
	var gate_h: float = 13.0 * S
	if absf(to_center.x) >= absf(to_center.y):
		var gx: float = cx + signf(to_center.x) * half
		_box(root, "Gatehouse", Vector3(thick + 2.0 * S, gate_h, 12.0 * S), Vector3(gx, _seat_y(seed_value, def, gx, cz, gate_h, sink), cz), 0.0, stone_dark)
	else:
		var gz: float = cz + signf(to_center.y) * half
		_box(root, "Gatehouse", Vector3(12.0 * S, gate_h, thick + 2.0 * S), Vector3(cx, _seat_y(seed_value, def, cx, gz, gate_h, sink), gz), 0.0, stone_dark)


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

	var deck_len: float = 64.0 * S
	var deck_w: float = 13.0 * S
	var thick: float = 1.2 * S
	# Sit the deck just above the shore ground (so it meets the beach, not buried in it) while
	# staying well clear of the sea so the pier reads as raised over the water.
	var deck_y: float = maxf(IslandMapGenerator.SEA_LEVEL + 2.2 * S, shore.y + 0.4 * S)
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
			var seabed: float = IslandMapGenerator.surface_height(seed_value, def, pp.x, pp.y)
			var top: float = deck_y - thick
			var bottom: float = seabed - 1.0 * S
			_cyl(root, "Post", 0.6 * S, 0.6 * S, maxf(top - bottom, 1.0), Vector3(pp.x, (top + bottom) * 0.5, pp.y), wood_dark)

	# Mooring posts at the seaward end.
	var endp: Vector2 = start + dir * (deck_len - 2.0 * S)
	for mside: float in [-1.0, 1.0]:
		var mp: Vector2 = endp + perp * (mside * (deck_w * 0.5 + 0.5 * S))
		var sb: float = IslandMapGenerator.surface_height(seed_value, def, mp.x, mp.y) - 1.0 * S
		var mtop: float = deck_y + 1.6 * S
		_cyl(root, "Mooring", 0.7 * S, 0.7 * S, maxf(mtop - sb, 1.0), Vector3(mp.x, (mtop + sb) * 0.5, mp.y), wood_dark)

	# The five procedural pirate-ship archetypes (sloop → galleon), each 5× scale, moored over the water
	# along the seaward half of the pier (alternating sides). Each is a ShipBlueprint built by
	# ShipAssembler (hull GLB + procedural masts / sails / flags / cannons), so the dock shows the full
	# range the Ship Builder authors. The player walks out and boards the nearest with [E].
	var ships: Array[StringName] = [
		&"ship_sloop_default", &"ship_schooner_default", &"ship_brigantine_default",
		&"ship_frigate_default", &"ship_galleon_default"]
	for i: int in range(ships.size()):
		var along: float = (28.0 + float(i) * 8.0) * S
		var side: float = -1.0 if i % 2 == 0 else 1.0
		_moor_ship(map, ships[i], start + dir * along, perp, deck_w, side, yaw)


## Instances one rideable Boat built from a ShipBlueprint, moored beside the pier at `base` (world XZ),
## offset across the pier by `side`, floating at the sea surface and facing `yaw`. configure_blueprint()
## runs before add_child so the boat assembles its rigged hull (and knows its draft for seating).
static func _moor_ship(map: Node3D, blueprint_id: StringName, base: Vector2, perp: Vector2, deck_w: float, side: float, yaw: float) -> void:
	var boat: Boat = BOAT_SCENE.instantiate() as Boat
	if boat == null:
		return
	boat.configure_blueprint(blueprint_id, S)
	var hull: ShipHull = _hull_for(blueprint_id)
	var clearance: float = (deck_w * 0.5) + (hull.hull_length * S * 0.15 if hull != null else 1.0 * S)
	var at: Vector2 = base + perp * (side * clearance)
	map.add_child(boat)
	boat.global_position = Vector3(at.x, IslandMapGenerator.SEA_LEVEL - boat.draft, at.y)
	boat.rotation.y = yaw


## The hull archetype behind a blueprint, for the mooring clearance maths (null when unresolvable).
static func _hull_for(blueprint_id: StringName) -> ShipHull:
	var bp: ShipBlueprint = ShipRegistry.get_blueprint(blueprint_id)
	return ShipRegistry.get_hull(bp.hull_id) if bp != null else null


# ── Connecting walkways (dock → fort, dock → hills) ─────────────────────────────────────
#
# The dock should always lead somewhere: a packed-sand road runs from the dock landing inland to
# the fort, and a second to the hills, so whichever way the seed rotated the quadrants the player
# can always walk from the pier to both. The roads are laid as overlapping slabs each seated on the
# (generated) surface, so they hug the now-5×-taller terrain up and over the relief between them.

static func _build_connections(map: Node3D, seed_value: int, def: MapDefinition, mat: StandardMaterial3D) -> void:
	var landing: Vector3 = IslandMapGenerator.docks_point(seed_value, def)
	var from2: Vector2 = Vector2(landing.x, landing.z)
	var fort: Vector3 = IslandMapGenerator.fort_point(seed_value, def)
	var hills: Vector3 = IslandMapGenerator.hills_point(seed_value, def)
	_build_path(map, seed_value, def, from2, Vector2(fort.x, fort.z), mat, "PathToFort")
	_build_path(map, seed_value, def, from2, Vector2(hills.x, hills.z), mat, "PathToHills")


## Lays a road of overlapping slabs from `from2` to `to2` (world XZ), each seated on the surface so
## the path follows the terrain. Visual only — the terrain underneath is already walkable.
static func _build_path(map: Node3D, seed_value: int, def: MapDefinition, from2: Vector2, to2: Vector2, mat: StandardMaterial3D, p_name: String) -> void:
	var span: Vector2 = to2 - from2
	var dist: float = span.length()
	if dist < 1.0:
		return
	var root: Node3D = Node3D.new()
	root.name = p_name
	map.add_child(root)
	var dir: Vector2 = span / dist
	var yaw: float = atan2(dir.x, dir.y)   # aligns a slab's local +Z with the path direction
	var path_w: float = 16.0               # horizontal (world XZ) — unscaled, like the island radii
	var thick: float = 1.0 * S
	var spacing: float = 18.0
	var slab_len: float = 22.0             # > spacing so neighbouring slabs overlap into a road
	var count: int = int(dist / spacing)
	for i in range(count + 1):
		var d: float = minf(float(i) * spacing, dist)
		var p: Vector2 = from2 + dir * d
		var y: float = IslandMapGenerator.surface_height(seed_value, def, p.x, p.y)
		# Don't pave the seabed: skip any slab that would sit below the waterline (e.g. where a
		# road grazes the lagoon) — the road simply breaks at the water rather than sinking.
		if y < IslandMapGenerator.SEA_LEVEL:
			continue
		_box(root, "Slab", Vector3(path_w, thick, slab_len), Vector3(p.x, y, p.y), yaw, mat)


# ── Endless ocean ───────────────────────────────────────────────────────────────────────
#
# WorldBuilder._build_water only floods the finite WORLD_SIZE box (and that keeps the turquoise
# lagoon). To make the sea endless — so sailing off the island never runs out of water — a flat
# sea-level sheet frames that box out to the horizon. Four strips ring the world with no overlap of
# the inner water, so there is no z-fighting and the lagoon stays untouched; the tropical fog hides
# the far edge. One mesh, two-sided + unshaded via the shared WaterSurface material → one draw call.

static func _build_endless_ocean(map: Node3D) -> void:
	var w: float = TerrainGenerator.WORLD_SIZE
	var ext: float = 50000.0
	var y: float = IslandMapGenerator.SEA_LEVEL
	var color: Color = BiomeData.water_color(ZoneData.Territory.OCEAN)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_ocean_quad(st, color, y, -ext, w + ext, 0.0, ext)         # north  (z > 0)
	_ocean_quad(st, color, y, -ext, w + ext, -w - ext, -w)     # south  (z < -w)
	_ocean_quad(st, color, y, -ext, 0.0, -w, 0.0)              # west   (x < 0)
	_ocean_quad(st, color, y, w, w + ext, -w, 0.0)             # east   (x > w)
	var mesh: ArrayMesh = st.commit()
	mesh.surface_set_material(0, WaterSurface.material())
	var mi := MeshInstance3D.new()
	mi.name = "EndlessOcean"
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.add_to_group(ProfilerGroups.TERRAIN)
	map.add_child(mi)


## Appends one flat sea-level rectangle [x0,x1] × [z0,z1] (two triangles) to `st`.
static func _ocean_quad(st: SurfaceTool, color: Color, y: float, x0: float, x1: float, z0: float, z1: float) -> void:
	var a := Vector3(x0, y, z0)
	var b := Vector3(x1, y, z0)
	var c := Vector3(x0, y, z1)
	var d := Vector3(x1, y, z1)
	for v: Vector3 in [a, b, d, a, d, c]:
		st.set_color(color)
		st.set_normal(Vector3.UP)
		st.add_vertex(v)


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
