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

## Hull length (ShipHull.hull_length) at/above which a ship is "big" — it rides at anchor in the MIDDLE of
## the cove instead of mooring at the pier (brigantine 22 / frigate 30 / galleon 39; small = lifeboat /
## sloop / schooner ≤ 13). Crimson Cove only.
const BIG_HULL_LENGTH: float = 20.0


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

	# Curtain walls (an axis-aligned square). Each long wall is seated by the LOWEST ground along its span
	# (not just its centre) so on the steep fort hillside it beds DOWN into the slope (embedded) rather
	# than floating its downhill end.
	_box(root, "WallN", Vector3(2.0 * half + thick, wall_h, thick), Vector3(cx, _seat_y_span(seed_value, Vector2(cx - half, cz - half), Vector2(cx + half, cz - half), wall_h, sink), cz - half), 0.0, stone)
	_box(root, "WallS", Vector3(2.0 * half + thick, wall_h, thick), Vector3(cx, _seat_y_span(seed_value, Vector2(cx - half, cz + half), Vector2(cx + half, cz + half), wall_h, sink), cz + half), 0.0, stone)
	_box(root, "WallE", Vector3(thick, wall_h, 2.0 * half + thick), Vector3(cx + half, _seat_y_span(seed_value, Vector2(cx + half, cz - half), Vector2(cx + half, cz + half), wall_h, sink), cz), 0.0, stone)
	_box(root, "WallW", Vector3(thick, wall_h, 2.0 * half + thick), Vector3(cx - half, _seat_y_span(seed_value, Vector2(cx - half, cz - half), Vector2(cx - half, cz + half), wall_h, sink), cz), 0.0, stone)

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
	# One pier per dock the template declares (Circle: one shore dock; Crimson Cove: two cove docks, on
	# the North hills shore and the South fort shore). The moored boats are NOT built here — they're the
	# expensive part (each instantiates a rigged hull), so IslandMap spreads them over frames AFTER the
	# loading veil lifts via initial_mooring_steps().
	for anchor: Dictionary in IslandOceanProvider.dock_anchors(seed_value):
		_build_one_pier(root, seed_value, anchor, wood, wood_dark)


## The island's initial mooring as a list of zero-arg placement Callables — one per boat — so the caller
## can spread the (rigged-hull) instantiation across frames rather than landing every Boat on one frame:
##   • the player's OWNED fleet (bought at the Shipyard), at island scale (S), moored across the docks
##     round-robin — empty until the first hull is purchased (new purchases are moored live by IslandMap:
##     ship_purchased → moor_ship_at_dock, so they appear without a reload), then
##   • one of every hull ARCHETYPE in the cove beside the pier, so the cove by the deck is populated even
##     before the player buys a fleet.
static func initial_mooring_steps(map: Node3D, seed_value: int) -> Array[Callable]:
	var steps: Array[Callable] = []
	var fleet: Array[ShipBlueprint] = ShipyardManager.owned_ships()
	for i: int in range(fleet.size()):
		var fid: StringName = fleet[i].id
		var fidx: int = i
		steps.append(func() -> void: IslandStructures.moor_ship_at_dock(map, seed_value, fid, fidx))
	var anchors: Array[Dictionary] = IslandOceanProvider.dock_anchors(seed_value)
	if not anchors.is_empty():
		var f: Dictionary = _anchor_frame(anchors[0])
		var seen: Dictionary = {}
		var i: int = 0          # small-ship pier slot
		var big: int = 0        # big-ship cove-anchor slot
		for bp: ShipBlueprint in ShipRegistry.all_blueprints():
			if seen.has(bp.hull_id):
				continue   # one Boat per archetype
			seen[bp.hull_id] = true
			var bid: StringName = bp.id
			var hull: ShipHull = ShipRegistry.get_hull(bp.hull_id)
			# Big hulls (brigantine/frigate/galleon, length >= 20) ride at anchor in the MIDDLE of the cove;
			# small ones (lifeboat/sloop/schooner) moor along the pier. Cove-anchoring is crimson-only.
			if IslandOceanProvider.is_crimson() and hull != null and hull.hull_length >= BIG_HULL_LENGTH:
				var bslot: int = big
				steps.append(func() -> void: IslandStructures._anchor_ship_in_cove(map, seed_value, bid, bslot))
				big += 1
			else:
				@warning_ignore("integer_division")
				var along: float = (20.0 + float(i / 2) * 16.0) * S
				var side: float = -1.0 if i % 2 == 0 else 1.0
				steps.append(func() -> void: IslandStructures._moor_ship(map, seed_value, bid, f["start"] + f["dir"] * along, f["dir"], f["perp"], f["deck_w"], side, f["yaw"]))
				i += 1
	return steps


## Builds one pier (deck + rails + posts + mooring posts) at dock `anchor` ({pos, outward}).
static func _build_one_pier(root: Node3D, seed_value: int, anchor: Dictionary, wood: StandardMaterial3D, wood_dark: StandardMaterial3D) -> void:
	var f: Dictionary = _anchor_frame(anchor)
	var start: Vector2 = f["start"]
	var dir: Vector2 = f["dir"]
	var perp: Vector2 = f["perp"]
	var yaw: float = f["yaw"]
	var deck_w: float = f["deck_w"]
	var deck_y: float = f["deck_y"]
	var deck_len: float = 64.0 * S
	# A THIN walkable deck (1/5 the old slab) the player can step onto; length and width unchanged.
	var thick: float = 1.2 * S / 5.0
	var deck_center: Vector2 = start + dir * (deck_len * 0.5)
	# Just the deck PLANE + piers — no railings (removed per the dock design).
	_box(root, "Deck", Vector3(deck_w, thick, deck_len), Vector3(deck_center.x, deck_y - thick * 0.5, deck_center.y), yaw, wood, true)
	# T crossbar across the seaward end (the top of the T). The box is rotated by yaw, so its local X
	# runs ACROSS the pier (perp) and its local Z runs along it.
	var cross_span: float = 48.0 * S
	var cross_depth: float = deck_w
	var cross_center: Vector2 = start + dir * (deck_len - cross_depth * 0.5)
	_box(root, "DeckCross", Vector3(cross_span, thick, cross_depth), Vector3(cross_center.x, deck_y - thick * 0.5, cross_center.y), yaw, wood, true)
	# Posts under the crossbar ends.
	var cend: Vector2 = start + dir * deck_len
	for cs: float in [-1.0, 1.0]:
		var cpp: Vector2 = cend + perp * (cs * (cross_span * 0.5 - 1.0 * S))
		var csb: float = IslandOceanProvider.surface_height(seed_value, cpp.x, cpp.y)
		var ctop: float = deck_y - thick
		var cbot: float = csb - 1.0 * S
		_cyl(root, "Post", 0.6 * S, 0.6 * S, maxf(ctop - cbot, 1.0), Vector3(cpp.x, (ctop + cbot) * 0.5, cpp.y), wood_dark)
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


## The pier frame for a dock anchor ({pos, outward}): the (slightly inland) start, the outward/across
## directions, the deck width, and the deck height. Shared by the pier builder and the live mooring.
static func _anchor_frame(anchor: Dictionary) -> Dictionary:
	var pos: Vector3 = anchor["pos"]
	var out3: Vector3 = anchor["outward"]
	var dir: Vector2 = Vector2(out3.x, out3.z)
	return {
		# Only a short inland anchor — the West cove dock sits at the foot of the steep fort hillside, so a
		# long inland reach would just bury the deck in the slope.
		"start": Vector2(pos.x, pos.z) - dir * 4.0 * S,
		"dir": dir,
		"perp": Vector2(-dir.y, dir.x),
		"yaw": atan2(dir.x, dir.y),
		"deck_w": 13.0 * S,
		# Sit the deck just above the water line (NOT following the high hillside shore), so the moored
		# boats — which float at the water line — stay reachable from the deck.
		"deck_y": IslandOceanProvider.SEA_LEVEL + 0.9 * S,
	}


## Moors owned ship `blueprint_id` at fleet slot `index`, distributed across the template's docks
## (round-robin) at each dock's own seaward slots. Public so the live ship-purchase hook can add a
## newly-bought ship without rebuilding the whole dock.
static func moor_ship_at_dock(map: Node3D, seed_value: int, blueprint_id: StringName, index: int) -> void:
	# Big hulls ride at anchor in the cove centre (crimson); small ones moor along the pier.
	var big_hull: ShipHull = _hull_for(blueprint_id)
	if IslandOceanProvider.is_crimson() and big_hull != null and big_hull.hull_length >= BIG_HULL_LENGTH:
		_anchor_ship_in_cove(map, seed_value, blueprint_id, index)
		return
	var anchors: Array[Dictionary] = IslandOceanProvider.dock_anchors(seed_value)
	if anchors.is_empty():
		return
	var f: Dictionary = _anchor_frame(anchors[index % anchors.size()])
	@warning_ignore("integer_division")
	var slot: int = index / anchors.size()
	# Start toward the deeper, seaward end of the pier (the depth check in _moor_ship pushes further out
	# if the slot still grounds), so a moored ship always floats in water it can actually sail out of.
	var along: float = (36.0 + float(slot) * 8.0) * S
	var side: float = -1.0 if slot % 2 == 0 else 1.0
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


## Anchors a big ship in the MIDDLE of the cove (crimson) — deep flat water, so no seaward-stepping is
## needed. Ships ring the cove centre by `slot` so they don't overlap; the bow faces the centre.
static func _anchor_ship_in_cove(map: Node3D, seed_value: int, blueprint_id: StringName, slot: int) -> void:
	var boat: Boat = BOAT_SCENE.instantiate() as Boat
	if boat == null:
		return
	boat.configure_blueprint(blueprint_id, S)
	var center: Vector3 = IslandOceanProvider.cove_center(seed_value)
	var ang: float = float(slot) * (TAU / 5.0)
	var r: float = 30.0 * S
	var at: Vector2 = Vector2(center.x + cos(ang) * r, center.z + sin(ang) * r)
	map.add_child(boat)
	boat.global_position = Vector3(at.x, IslandOceanProvider.SEA_LEVEL - boat.draft, at.y)
	boat.rotation.y = atan2(center.x - at.x, center.z - at.y)   # bow toward the cove centre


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


## Like _seat_y, but for a long piece spanning world points `a`…`b`: seats on the LOWEST ground sampled
## along the span (ends + midpoint), so a wall across a slope beds into the hill instead of floating its
## downhill end.
static func _seat_y_span(seed_value: int, a: Vector2, b: Vector2, height: float, sink: float) -> float:
	var mid: Vector2 = (a + b) * 0.5
	var lo: float = IslandOceanProvider.surface_height(seed_value, a.x, a.y)
	lo = minf(lo, IslandOceanProvider.surface_height(seed_value, mid.x, mid.y))
	lo = minf(lo, IslandOceanProvider.surface_height(seed_value, b.x, b.y))
	return lo + height * 0.5 - sink
