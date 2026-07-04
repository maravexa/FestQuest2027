## FQApartmentMap — the FestQuest (FQ) meta layer's first map: a studio apartment high up
## inside a sci-fi megabuilding, at midnight, in the rain.
##
## The FQ layer is the game's highest layer — the cyberpunk "real world" whose resident plays
## the FF25/FF26 VR RPG (and the mini-games) from home. It reuses the FF27 overworld shell
## unchanged: this scene is an ordinary swappable OverworldMap (registered as &"fq_apartment"
## in MapRouter.map_scenes), so the persistent player, HUD, pause menu, DayNightCycle and the
## CyberGIRL-on-I all work here with zero extra wiring.
##
## Everything is built from primitives in _ready (the dungeon / island-structures pattern —
## no art assets):
##   • The room: floor / ceiling / three solid walls, each non-window wall carrying a CLOSED
##     decorative door (slab + frame + red "locked" indicator). All shell pieces get
##     StaticBody3D box colliders (layer 1) so the player can't leave.
##   • The bay window: the fourth wall opens onto a protruding glass bay (sill, corner posts,
##     mullions, alpha-transparent panes — collidable, so the player can lean in but not fall).
##   • Exactly two interior light sources: a warm ceiling lamp and a cool cyan floor lamp by
##     the window, both shadowless OmniLights (performance budget) with small emissive fixtures.
##   • The city outside: primitive-cube towers in ONE MultiMesh draw call, plus two more
##     MultiMeshes of emissive window quads (amber / cyan) — the whole vista costs 3 draw
##     calls, which is why it skips per-node distance culling (the depth fog swallows the far
##     rows anyway). Deterministic from a fixed seed.
##   • Rain: two static CPUParticles3D sheets outside the glass (CPU, not GPU, for the
##     Compatibility renderer — the WeatherSystem pattern), with generous visibility AABBs.
##
## Atmosphere: the map implements fog_override() (the island-map hook) to force a dense,
## cool-tinted uniform fog, and _ready jumps the shell's DayNightCycle to midnight. The cycle
## keeps running — dawn will eventually break over the megacity — it just starts at 00:00.
## The map id is deliberately NOT a dungeon id, so DayNightCycle's interior mode stays off and
## the sky/cycle stay live behind the glass.
class_name FQApartmentMap
extends OverworldMap

## Deterministic seed for the city layout (positions, heights, lit windows).
const CITY_SEED: int = 2077

## Room interior half-extents (metres) and shell dimensions. Floor top is local y = 0.
const HALF_W: float = 5.2      ## interior half-width along X
const HALF_D: float = 3.7      ## interior half-depth along Z (window wall at -Z)
const WALL_H: float = 3.2      ## interior wall height
const WALL_T: float = 0.3      ## shell thickness
const BAY_DEPTH: float = 0.9   ## how far the window bay protrudes beyond the -Z wall
const BAY_HALF_W: float = 4.4  ## half-width of the bay opening
const SILL_H: float = 0.9      ## solid sill under the glass
const GLASS_TOP: float = 2.9   ## glass runs SILL_H..GLASS_TOP; header above to WALL_H

## City vista bounds (map-local; the map root sits ~60 m up the megabuilding, so tower bases
## start well below the room and the tallest tops rise above it).
const CITY_BASE_Y: float = -70.0
const CITY_BUILDING_COUNT: int = 160
## Hard cap per emissive-window MultiMesh, so the vista can't creep past budget.
const CITY_WINDOW_CAP: int = 1400

## Palette.
const COL_FLOOR: Color = Color(0.16, 0.15, 0.17)
const COL_WALL: Color = Color(0.21, 0.21, 0.25)
const COL_CEILING: Color = Color(0.13, 0.13, 0.16)
const COL_TRIM: Color = Color(0.09, 0.09, 0.12)
const COL_DOOR: Color = Color(0.30, 0.31, 0.36)
const COL_FURNITURE: Color = Color(0.24, 0.25, 0.30)
const COL_BEDDING: Color = Color(0.35, 0.38, 0.46)
const COL_GLASS: Color = Color(0.55, 0.75, 0.90, 0.10)
const COL_LAMP_WARM: Color = Color(1.0, 0.85, 0.6)
const COL_LAMP_COOL: Color = Color(0.4, 0.9, 1.0)
const COL_WINDOW_AMBER: Color = Color(1.0, 0.72, 0.35)
const COL_WINDOW_CYAN: Color = Color(0.45, 0.9, 1.0)
const COL_INDICATOR_RED: Color = Color(1.0, 0.25, 0.2)


func _ready() -> void:
	_build_room_shell()
	_build_bay_window()
	_build_doors()
	_build_lights()
	_build_furniture()
	_build_city()
	_build_rain()

	# The FQ apartment opens at midnight: jump the persistent shell's day/night cycle to 00:00.
	# The cycle keeps running from there (the map wants the cycle, just started at midnight).
	var cycle: DayNightCycle = get_tree().get_first_node_in_group("day_night") as DayNightCycle
	if cycle:
		cycle.skip_to_phase(&"midnight")


## Uniform-fog override (the DayNightCycle hook the island map introduced): a dense, cool
## megacity haze in every direction, instead of the festival's per-territory zone fog. The
## density multiplier scales the current phase's fog_density (night 0.004 → ~0.010), thick
## enough that the far tower rows melt away and the rain reads against the murk.
func fog_override() -> Dictionary:
	return {"tint": Color(0.7, 0.85, 1.0), "density": 2.6}


# ── Room shell ────────────────────────────────────────────────────────────────────────

func _build_room_shell() -> void:
	var shell: Node3D = Node3D.new()
	shell.name = "RoomShell"
	add_child(shell)

	var floor_mat: StandardMaterial3D = _mat(COL_FLOOR)
	var wall_mat: StandardMaterial3D = _mat(COL_WALL)
	var ceil_mat: StandardMaterial3D = _mat(COL_CEILING)

	var outer_w: float = (HALF_W + WALL_T) * 2.0   # 11.0
	var outer_d: float = (HALF_D + WALL_T) * 2.0   # 8.0

	# Floor + the bay's floor extension (both walkable).
	_box(shell, "Floor", Vector3(outer_w + 0.6, WALL_T, outer_d + 0.6),
			Vector3(0.0, -WALL_T * 0.5, 0.0), floor_mat, true)
	_box(shell, "BayFloor", Vector3(BAY_HALF_W * 2.0, WALL_T, BAY_DEPTH),
			Vector3(0.0, -WALL_T * 0.5, -(HALF_D + BAY_DEPTH * 0.5)), floor_mat, true)

	# Ceiling + the bay's header slab (GLASS_TOP..WALL_H over the bay).
	_box(shell, "Ceiling", Vector3(outer_w + 0.6, WALL_T, outer_d + 0.6),
			Vector3(0.0, WALL_H + WALL_T * 0.5, 0.0), ceil_mat, true)
	_box(shell, "BayHeader", Vector3(BAY_HALF_W * 2.0, WALL_H - GLASS_TOP, BAY_DEPTH + WALL_T),
			Vector3(0.0, (WALL_H + GLASS_TOP) * 0.5, -(HALF_D + BAY_DEPTH * 0.5)), wall_mat, true)

	# South wall (+Z, behind the player at spawn) — solid, full width.
	_box(shell, "WallSouth", Vector3(outer_w, WALL_H, WALL_T),
			Vector3(0.0, WALL_H * 0.5, HALF_D + WALL_T * 0.5), wall_mat, true)
	# East / west walls (±X) — solid, between floor and ceiling.
	_box(shell, "WallEast", Vector3(WALL_T, WALL_H, outer_d),
			Vector3(HALF_W + WALL_T * 0.5, WALL_H * 0.5, 0.0), wall_mat, true)
	_box(shell, "WallWest", Vector3(WALL_T, WALL_H, outer_d),
			Vector3(-(HALF_W + WALL_T * 0.5), WALL_H * 0.5, 0.0), wall_mat, true)
	# Window wall (-Z): only the two solid piers either side of the bay opening.
	var pier_w: float = (HALF_W + WALL_T) - BAY_HALF_W
	var pier_x: float = BAY_HALF_W + pier_w * 0.5
	_box(shell, "WindowPierEast", Vector3(pier_w, WALL_H, WALL_T),
			Vector3(pier_x, WALL_H * 0.5, -(HALF_D + WALL_T * 0.5)), wall_mat, true)
	_box(shell, "WindowPierWest", Vector3(pier_w, WALL_H, WALL_T),
			Vector3(-pier_x, WALL_H * 0.5, -(HALF_D + WALL_T * 0.5)), wall_mat, true)


# ── Bay window ────────────────────────────────────────────────────────────────────────

func _build_bay_window() -> void:
	var bay: Node3D = Node3D.new()
	bay.name = "BayWindow"
	add_child(bay)

	var sill_mat: StandardMaterial3D = _mat(COL_TRIM)
	var glass_mat: StandardMaterial3D = _mat(COL_GLASS)
	glass_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	var front_z: float = -(HALF_D + BAY_DEPTH)      # outer face plane of the bay
	var side_x: float = BAY_HALF_W                  # bay side plane
	var glass_h: float = GLASS_TOP - SILL_H
	var glass_y: float = SILL_H + glass_h * 0.5

	# Solid sill band around the bay perimeter (0..SILL_H).
	_box(bay, "SillFront", Vector3(BAY_HALF_W * 2.0, SILL_H, 0.15),
			Vector3(0.0, SILL_H * 0.5, front_z + 0.075), sill_mat, true)
	_box(bay, "SillEast", Vector3(0.15, SILL_H, BAY_DEPTH),
			Vector3(side_x - 0.075, SILL_H * 0.5, -(HALF_D + BAY_DEPTH * 0.5)), sill_mat, true)
	_box(bay, "SillWest", Vector3(0.15, SILL_H, BAY_DEPTH),
			Vector3(-(side_x - 0.075), SILL_H * 0.5, -(HALF_D + BAY_DEPTH * 0.5)), sill_mat, true)

	# Glass panes (collidable so the player can lean into the bay but never fall out).
	_box(bay, "GlassFront", Vector3(BAY_HALF_W * 2.0 - 0.1, glass_h, 0.06),
			Vector3(0.0, glass_y, front_z + 0.06), glass_mat, true)
	_box(bay, "GlassEast", Vector3(0.06, glass_h, BAY_DEPTH - 0.1),
			Vector3(side_x - 0.06, glass_y, -(HALF_D + BAY_DEPTH * 0.5)), glass_mat, true)
	_box(bay, "GlassWest", Vector3(0.06, glass_h, BAY_DEPTH - 0.1),
			Vector3(-(side_x - 0.06), glass_y, -(HALF_D + BAY_DEPTH * 0.5)), glass_mat, true)

	# Corner posts + three mullions splitting the front glass into four tall panes.
	var frame_mat: StandardMaterial3D = _mat(COL_TRIM)
	_box(bay, "CornerPostEast", Vector3(0.12, glass_h, 0.12),
			Vector3(side_x - 0.06, glass_y, front_z + 0.06), frame_mat)
	_box(bay, "CornerPostWest", Vector3(0.12, glass_h, 0.12),
			Vector3(-(side_x - 0.06), glass_y, front_z + 0.06), frame_mat)
	for i: int in range(3):
		var mx: float = (float(i) - 1.0) * (BAY_HALF_W * 0.5)
		_box(bay, "Mullion%d" % i, Vector3(0.08, glass_h, 0.1),
				Vector3(mx, glass_y, front_z + 0.06), frame_mat)


# ── Closed doors (decorative) ─────────────────────────────────────────────────────────

func _build_doors() -> void:
	var doors: Node3D = Node3D.new()
	doors.name = "Doors"
	add_child(doors)
	# One closed door per non-window wall: south (the flat's entrance), east, west.
	# rot_y 0 = a door on the south (+Z) wall; ±90° turns it onto the side walls.
	_build_door(doors, "DoorSouth", Vector3(2.0, 0.0, HALF_D), 0.0)
	_build_door(doors, "DoorEast", Vector3(HALF_W, 0.0, -1.5), PI * 0.5)
	_build_door(doors, "DoorWest", Vector3(-HALF_W, 0.0, 1.0), -PI * 0.5)


## A closed door assembly flush on a wall's interior face: slab, side jambs, lintel, and a
## small red "locked" indicator above. `origin` is the wall face point at floor level;
## `rot_y` orients the assembly so its slab lies against that wall.
func _build_door(parent: Node3D, door_name: String, origin: Vector3, rot_y: float) -> void:
	var door: Node3D = Node3D.new()
	door.name = door_name
	door.position = origin
	door.rotation.y = rot_y
	parent.add_child(door)

	var slab_mat: StandardMaterial3D = _mat(COL_DOOR)
	var frame_mat: StandardMaterial3D = _mat(COL_TRIM)
	# Local frame: the wall face is at local z = 0, interior toward -Z.
	_box(door, "Slab", Vector3(1.1, 2.2, 0.08), Vector3(0.0, 1.1, -0.05), slab_mat)
	_box(door, "JambEast", Vector3(0.1, 2.3, 0.12), Vector3(0.6, 1.15, -0.07), frame_mat)
	_box(door, "JambWest", Vector3(0.1, 2.3, 0.12), Vector3(-0.6, 1.15, -0.07), frame_mat)
	_box(door, "Lintel", Vector3(1.3, 0.1, 0.12), Vector3(0.0, 2.35, -0.07), frame_mat)
	_box(door, "Indicator", Vector3(0.25, 0.06, 0.05), Vector3(0.0, 2.48, -0.06),
			_emissive_mat(COL_INDICATOR_RED, 1.6))


# ── Interior lights (exactly two sources) ─────────────────────────────────────────────

func _build_lights() -> void:
	var lights: Node3D = Node3D.new()
	lights.name = "InteriorLights"
	lights.add_to_group(ProfilerGroups.LIGHTS)
	add_child(lights)

	# 1) Warm ceiling lamp, room centre. Shadowless per the performance budget.
	var ceiling_lamp: OmniLight3D = OmniLight3D.new()
	ceiling_lamp.name = "CeilingLamp"
	ceiling_lamp.position = Vector3(0.0, 2.75, 0.0)
	ceiling_lamp.light_color = COL_LAMP_WARM
	ceiling_lamp.light_energy = 1.1
	ceiling_lamp.omni_range = 9.0
	ceiling_lamp.shadow_enabled = false
	lights.add_child(ceiling_lamp)
	var fixture: CylinderMesh = CylinderMesh.new()
	fixture.top_radius = 0.35
	fixture.bottom_radius = 0.35
	fixture.height = 0.08
	fixture.radial_segments = 10
	var fixture_mi: MeshInstance3D = MeshInstance3D.new()
	fixture_mi.name = "CeilingFixture"
	fixture_mi.mesh = fixture
	fixture_mi.material_override = _emissive_mat(COL_LAMP_WARM, 1.4)
	fixture_mi.position = Vector3(0.0, WALL_H - 0.05, 0.0)
	lights.add_child(fixture_mi)

	# 2) Cool cyan floor lamp in the window-side corner.
	var floor_lamp: OmniLight3D = OmniLight3D.new()
	floor_lamp.name = "FloorLamp"
	floor_lamp.position = Vector3(-4.6, 1.45, -3.0)
	floor_lamp.light_color = COL_LAMP_COOL
	floor_lamp.light_energy = 0.7
	floor_lamp.omni_range = 5.5
	floor_lamp.shadow_enabled = false
	lights.add_child(floor_lamp)
	var pole: CylinderMesh = CylinderMesh.new()
	pole.top_radius = 0.03
	pole.bottom_radius = 0.05
	pole.height = 1.3
	pole.radial_segments = 8
	var pole_mi: MeshInstance3D = MeshInstance3D.new()
	pole_mi.name = "FloorLampPole"
	pole_mi.mesh = pole
	pole_mi.material_override = _mat(COL_TRIM)
	pole_mi.position = Vector3(-4.6, 0.65, -3.0)
	lights.add_child(pole_mi)
	var head: SphereMesh = SphereMesh.new()
	head.radius = 0.1
	head.height = 0.2
	head.radial_segments = 8
	head.rings = 4
	var head_mi: MeshInstance3D = MeshInstance3D.new()
	head_mi.name = "FloorLampHead"
	head_mi.mesh = head
	head_mi.material_override = _emissive_mat(COL_LAMP_COOL, 1.8)
	head_mi.position = Vector3(-4.6, 1.38, -3.0)
	lights.add_child(head_mi)


# ── Furniture ─────────────────────────────────────────────────────────────────────────

func _build_furniture() -> void:
	var furniture: Node3D = Node3D.new()
	furniture.name = "Furniture"
	add_child(furniture)

	var frame_mat: StandardMaterial3D = _mat(COL_FURNITURE)
	var bedding_mat: StandardMaterial3D = _mat(COL_BEDDING)

	# Bed in the back-west corner (base is collidable; the player can hop onto it).
	_box(furniture, "BedBase", Vector3(2.1, 0.35, 1.5), Vector3(-4.0, 0.175, 2.7), frame_mat, true)
	_box(furniture, "Mattress", Vector3(2.0, 0.18, 1.4), Vector3(-4.0, 0.44, 2.7), bedding_mat)
	_box(furniture, "Pillow", Vector3(0.45, 0.12, 1.2), Vector3(-4.75, 0.59, 2.7), bedding_mat)

	# Desk against the east wall, with a glowing monitor and a chair.
	_box(furniture, "DeskTop", Vector3(0.7, 0.06, 1.6), Vector3(4.8, 0.78, 1.2), frame_mat, true)
	_box(furniture, "DeskLegNorth", Vector3(0.7, 0.75, 0.06), Vector3(4.8, 0.375, 0.45), frame_mat)
	_box(furniture, "DeskLegSouth", Vector3(0.7, 0.75, 0.06), Vector3(4.8, 0.375, 1.95), frame_mat)
	_box(furniture, "Monitor", Vector3(0.05, 0.35, 0.6), Vector3(5.05, 1.0, 1.2),
			_emissive_mat(Color(0.5, 0.8, 1.0), 1.2))
	_box(furniture, "ChairSeat", Vector3(0.5, 0.07, 0.5), Vector3(4.15, 0.45, 1.2), frame_mat)
	_box(furniture, "ChairPost", Vector3(0.08, 0.45, 0.08), Vector3(4.15, 0.21, 1.2), frame_mat)
	_box(furniture, "ChairBack", Vector3(0.07, 0.55, 0.5), Vector3(3.93, 0.8, 1.2), frame_mat)

	# Kitchenette counter along the south wall, west of the entrance door.
	_box(furniture, "Counter", Vector3(2.4, 0.9, 0.6), Vector3(-1.2, 0.45, 3.35), frame_mat, true)
	_box(furniture, "CounterTop", Vector3(2.5, 0.06, 0.65), Vector3(-1.2, 0.93, 3.35), _mat(COL_TRIM))

	# A dormant wall screen on the west wall (dim blue standby glow, purely decorative).
	_box(furniture, "WallScreen", Vector3(0.06, 1.0, 1.8), Vector3(-5.16, 1.8, -1.0),
			_emissive_mat(Color(0.15, 0.25, 0.4), 0.8))


# ── The city outside ──────────────────────────────────────────────────────────────────

## Primitive-cube megacity: one MultiMesh of tower boxes (per-instance colour) + two
## MultiMeshes of emissive window quads (amber / cyan). Three draw calls for the entire
## vista, so it deliberately skips per-node distance culling — the fog override hides the
## far rows instead. Deterministic from CITY_SEED.
func _build_city() -> void:
	var city: Node3D = Node3D.new()
	city.name = "City"
	city.add_to_group(ProfilerGroups.BUILDINGS)
	add_child(city)

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = CITY_SEED

	var building_xforms: Array[Transform3D] = []
	var building_colors: Array[Color] = []
	var amber_xforms: Array[Transform3D] = []
	var cyan_xforms: Array[Transform3D] = []

	for _i: int in range(CITY_BUILDING_COUNT):
		var bx: float = rng.randf_range(-260.0, 260.0)
		var bz: float = rng.randf_range(-320.0, -22.0)
		# Keep the nearest band clear directly in front of the glass so the view has depth.
		if absf(bx) < 14.0 and bz > -45.0:
			bz -= 40.0
		var w: float = rng.randf_range(8.0, 22.0)
		var d: float = rng.randf_range(8.0, 22.0)
		var h: float = rng.randf_range(40.0, 160.0)
		var center: Vector3 = Vector3(bx, CITY_BASE_Y + h * 0.5, bz)
		building_xforms.append(Transform3D(Basis.IDENTITY.scaled(Vector3(w, h, d)), center))
		var shade: float = rng.randf_range(0.0, 1.0)
		building_colors.append(Color(0.08, 0.09, 0.13).lerp(Color(0.16, 0.18, 0.24), shade))
		_scatter_building_windows(rng, bx, bz, w, d, h, amber_xforms, cyan_xforms)

	var box: BoxMesh = BoxMesh.new()
	box.size = Vector3.ONE
	var tower_mat: StandardMaterial3D = _mat(Color(1, 1, 1))
	tower_mat.vertex_color_use_as_albedo = true
	_add_multimesh(city, "Towers", box, tower_mat, building_xforms, building_colors)

	var pane: QuadMesh = QuadMesh.new()
	pane.size = Vector2(1.4, 1.8)
	var no_colors: Array[Color] = []
	_add_multimesh(city, "WindowsAmber", pane, _emissive_mat(COL_WINDOW_AMBER, 2.2), amber_xforms, no_colors)
	_add_multimesh(city, "WindowsCyan", pane, _emissive_mat(COL_WINDOW_CYAN, 2.2), cyan_xforms, no_colors)


## Scatters lit-window quads over one tower's near (+Z, facing the apartment) face. Roughly
## a third of the grid cells are lit; lit cells are amber with an occasional cyan one. Both
## output arrays respect CITY_WINDOW_CAP.
func _scatter_building_windows(rng: RandomNumberGenerator, bx: float, bz: float,
		w: float, d: float, h: float,
		amber_xforms: Array[Transform3D], cyan_xforms: Array[Transform3D]) -> void:
	var face_z: float = bz + d * 0.5 + 0.05
	var cols: int = maxi(1, int(w / 4.0))
	var rows: int = maxi(2, int(h / 6.0))
	for r: int in range(rows):
		for c: int in range(cols):
			if rng.randf() > 0.32:
				continue
			var wx: float = bx + (float(c) - float(cols - 1) * 0.5) * (w / float(cols))
			var wy: float = CITY_BASE_Y + 3.0 + (float(r) + 0.5) * (h - 6.0) / float(rows)
			var xform: Transform3D = Transform3D(Basis.IDENTITY, Vector3(wx, wy, face_z))
			if rng.randf() < 0.18:
				if cyan_xforms.size() < CITY_WINDOW_CAP:
					cyan_xforms.append(xform)
			elif amber_xforms.size() < CITY_WINDOW_CAP:
				amber_xforms.append(xform)


## Builds one MultiMeshInstance3D from parallel transform / colour arrays (colours optional).
func _add_multimesh(parent: Node3D, mm_name: String, mesh: Mesh, material: Material,
		xforms: Array[Transform3D], colors: Array[Color]) -> void:
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = not colors.is_empty()
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i: int in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i])
		if mm.use_colors:
			mm.set_instance_color(i, colors[i])
	var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
	mmi.name = mm_name
	mmi.multimesh = mm
	mmi.material_override = material
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mmi)


# ── Rain ──────────────────────────────────────────────────────────────────────────────

## Two static rain sheets outside the glass: a near curtain framing the bay view and a wide
## far sheet over the city. CPUParticles3D (not GPU) per the Compatibility-renderer rule;
## explicit visibility AABBs because — unlike the shell WeatherSystem — these emitters don't
## follow the player, so the default tight AABB would cull the falling streaks.
func _build_rain() -> void:
	var rain: Node3D = Node3D.new()
	rain.name = "Rain"
	rain.add_to_group(ProfilerGroups.PARTICLES)
	add_child(rain)
	rain.add_child(_make_rain_sheet("RainNear", Vector3(0.0, 12.0, -14.0),
			Vector3(26.0, 0.5, 9.0), 420))
	rain.add_child(_make_rain_sheet("RainFar", Vector3(0.0, 25.0, -60.0),
			Vector3(80.0, 0.5, 35.0), 500))


func _make_rain_sheet(sheet_name: String, pos: Vector3, box_half: Vector3, count: int) -> CPUParticles3D:
	var pa: CPUParticles3D = CPUParticles3D.new()
	pa.name = sheet_name
	pa.position = pos
	pa.emitting = true
	pa.amount = count
	pa.lifetime = 1.6
	pa.local_coords = false
	pa.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	pa.emission_box_extents = box_half
	pa.direction = Vector3(0.0, -1.0, 0.0)
	pa.spread = 2.0
	pa.gravity = Vector3(0.0, -28.0, 0.0)
	pa.initial_velocity_min = 14.0
	pa.initial_velocity_max = 18.0
	# Streaks fall ~60 m over their lifetime; the AABB must contain the full fall column or
	# the whole sheet vanishes whenever the emitter origin leaves the frustum.
	pa.visibility_aabb = AABB(
			Vector3(-box_half.x - 4.0, -70.0, -box_half.z - 4.0),
			Vector3(box_half.x * 2.0 + 8.0, 78.0, box_half.z * 2.0 + 8.0))
	var streak: BoxMesh = BoxMesh.new()
	streak.size = Vector3(0.03, 0.5, 0.03)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.6, 0.7, 0.85, 0.5)
	mat.disable_fog = true
	streak.material = mat
	pa.mesh = streak
	pa.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return pa


# ── Primitive helpers (the IslandStructures pattern) ─────────────────────────────────

func _mat(color: Color) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = 0.0
	m.roughness = 1.0
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	return m


func _emissive_mat(color: Color, energy: float) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = Color(0.02, 0.02, 0.03)
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	return m


## A box mesh; when `solid`, wrapped in a StaticBody3D (default collision layer 1, like the
## terrain) with a matching collider so the player can stand on / be stopped by it.
func _box(parent: Node3D, box_name: String, size: Vector3, pos: Vector3,
		material: Material, solid: bool = false) -> void:
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = size
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if not solid:
		mi.name = box_name
		mi.position = pos
		parent.add_child(mi)
		return
	var body: StaticBody3D = StaticBody3D.new()
	body.name = box_name
	body.position = pos
	parent.add_child(body)
	mi.name = "Mesh"
	body.add_child(mi)
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
