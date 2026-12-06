## Rochester driving proof: offline government-data terrain and streets with bounded near tiles.
extends OverworldMap

signal initial_content_ready
signal initial_spawn_known

const ShortFootwayAxes := preload("res://ff27/scripts/roads/rochester_short_footway_axes.gd")
const CurvedRoadBankClip := preload("res://ff27/scripts/roads/rochester_footway_bank_clip.gd")
const BootVisuals := preload("res://ff27/scripts/rochester/rochester_boot_visuals.gd")
const RoadAudit := preload("res://ff27/scripts/roads/road_geometry_auditor.gd")
const BootData := preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const CookedGround := preload("res://ff27/scripts/rochester/rochester_cooked_ground.gd")
const GroundStream := preload("res://ff27/scripts/rochester/rochester_ground_stream.gd")

const Navigation = preload("res://ff27/scripts/rochester/rochester_navigation.gd")
const RoadRouter = preload("res://ff27/scripts/rochester/rochester_router.gd")
const DevTravel = preload("res://ff27/scripts/rochester/rochester_dev_travel.gd")
const VehicleRadio = preload("res://ff27/scripts/rochester/rochester_vehicle_radio.gd")
const DriveReadout = preload("res://ff27/scripts/rochester/rochester_drive_readout.gd")
const PostedLimits = preload("res://ff27/scripts/rochester/rochester_posted_limits.gd")
const SpeedPolicy = preload("res://ff27/scripts/rochester/rochester_speed_policy.gd")
const Streetscape = preload("res://ff27/scripts/roads/rochester_streetscape.gd")
const RoadDocumentStore = preload("res://ff27/scripts/roads/road_graph_document_store.gd")
const JunctionPatch = preload("res://ff27/scripts/roads/rochester_west_main_junction.gd")
const TrafficSignals = preload("res://ff27/scripts/roads/rochester_traffic_signals.gd")
const TurnMarkings = preload("res://ff27/scripts/roads/rochester_turn_markings.gd")
const SignalNetwork := preload("res://ff27/scripts/roads/rochester_signal_network.gd")
const NetRoadTopology = preload("res://ff27/scripts/roads/rochester_road_topology.gd")
const NetRoadJunctions = preload("res://ff27/scripts/roads/rochester_network_junctions.gd")
const NetRoadBanks = preload("res://ff27/scripts/roads/rochester_shoulder_banks.gd")
const NetRoadSections = preload("res://ff27/scripts/roads/rochester_road_sections.gd")
const VerticalAlignment = preload("res://ff27/scripts/rochester/rochester_vertical_alignment.gd")
const TerrainGrade = preload("res://ff27/scripts/rochester/rochester_terrain_grade.gd")
const BuildingAccess = preload("res://ff27/scripts/rochester/rochester_building_access.gd")
const EnterableBuildings = preload("res://ff27/scripts/rochester/rochester_enterable_buildings.gd")
const BuildingPilot = preload("res://ff27/scripts/rochester/rochester_building_pilot.gd")
const PilotRiver = preload("res://ff27/scripts/rochester/rochester_pilot_river.gd")
const Massing = preload("res://ff27/scripts/rochester/rochester_massing.gd")
const WindowLightBus = preload("res://ff27/scripts/rochester/rochester_window_light_bus.gd")
const ParkVisualGround := preload("res://ff27/scripts/rochester/rochester_park_visual_ground.gd")
const FarTerrain = preload("res://ff27/scripts/rochester/rochester_far_terrain.gdshader")
const DistantRoadSkin = preload("res://ff27/scripts/rochester/rochester_distant_road_skin.gd")
const NearTerrain = preload("res://ff27/scripts/rochester/rochester_ground.gdshader")
const GrassColor = preload("res://ff27/assets/rochester_surfaces/leafy_grass.webp")
const DirtColor = preload("res://ff27/assets/rochester_surfaces/dirt.webp")
const ConcreteColor = preload("res://ff27/assets/rochester_surfaces/smooth_concrete_floor.webp")
const RoadSurfaceKit = preload("res://ff27/scripts/roads/rochester_surface_kit.gd")
const NoiseWalls = preload("res://ff27/scripts/roads/rochester_noise_walls.gd")
const HighwayDividers := preload("res://ff27/scripts/roads/rochester_highway_dividers.gd")
const BridgeFraming := preload("res://ff27/scripts/roads/rochester_bridge_framing.gd")
const CurbRamps := preload("res://ff27/scripts/roads/rochester_curb_ramps.gd")
const FixtureClearance := preload("res://ff27/scripts/roads/rochester_fixture_clearance.gd")
const NetworkWalks = preload("res://ff27/scripts/roads/rochester_sidewalk_ribbons.gd")
const WalkFinish = preload("res://ff27/scripts/roads/rochester_walk_surface.gdshader")
const Vehicle = preload("res://ff27/scripts/rochester/rochester_vehicle.gd")
const TimesSquare = preload("res://ff27/scripts/rochester/rochester_times_square.gd")
const RenderProfile := preload("res://ff27/scripts/rochester/rochester_render_profile.gd")
const BuildingCoverage := preload("res://ff27/scripts/rochester/rochester_building_coverage.gd")
const HighFalls := preload("res://ff27/scripts/rochester/rochester_high_falls.gd")
const Genesee := preload("res://ff27/scripts/rochester/rochester_genesee.gd")
const Waterfront := preload("res://ff27/scripts/rochester/rochester_waterfront.gd")
const TrafficModel := preload("res://ff27/scripts/rochester/rochester_traffic_model.gd")
const GIS_PATH := "res://ff27/data/rochester/rochester.gis.gz"
# Source segments verified as East Broad in New York State Streets. Leave
# road identity unchanged for navigation, posted limits and collision.
const EAST_BROAD_SOURCE_IDS := ["437631592","437631603","437631609","437631613"]
const MAX_GIS_BYTES := 15 * 1024 * 1024
const STEP := 16.0
const TILE := 256.0
const RING := 3
const RETAIN_RING := 4
const DX := 9216.0
const DZ := 6144.0
const GRID_WIDTH := 1153
const GRID_HEIGHT := 769
# West Main's west approach: foot on the south walk, rides in the eastbound lane.
const DOWNTOWN_SPAWN := Vector2(-109.7, -273.3)
const DOWNTOWN_SEDAN := Vector2(-111.4, -275.9)
const DOWNTOWN_MOTORCYCLE := Vector2(-118.5, -273.8)
const DOWNTOWN_HEADING := Vector2(55.37, -16.28)

# Authored game districts and approximate landmark locations, not copied municipal polygons.
const DISTRICTS := [
	[Vector2(444, -254), 590.0, "Central Business District"],
	[Vector2(-226, 417), 480.0, "Corn Hill"],
	[Vector2(905, -560), 610.0, "East End"],
	[Vector2(-175, -1040), 420.0, "High Falls"],
	[Vector2(1460, 1260), 790.0, "South Wedge"],
	[Vector2(-570, -1680), 880.0, "Brown Square"],
	[Vector2(722, -1280), 790.0, "Upper Falls"],
	[Vector2(1580, -995), 850.0, "Market District"],
	[Vector2(2450, -230), 780.0, "Neighborhood of the Arts"],
	[Vector2(-1550, -350), 860.0, "Susan B. Anthony District"],
	[Vector2(2470, 1510), 1060.0, "Swillburg"],
	[Vector2(1340, 2620), 1430.0, "Highland Park"],
]
const KrocLayout := preload("res://ff27/airports/kroc/layout.gd")
var _airport := preload("res://ff27/airports/kroc/world_airport.gd").new()

# Skyline coordinates are building centers, not road addresses. The same rows
# reserve infill sites and feed landmark rendering, navigation and landing checks.
const LANDMARKS := [
	[Vector2(667, -187), Vector3(32, 135, 32), "Innovation Square"],
	[Vector2(582.18, -199.36), Vector3(25, 122, 38), "Legacy Tower"],
	[Vector2(504.31, -398.77), Vector3(38, 119, 32), "The Metropolitan"],
	[Vector2(-533, -956), Vector3(32, 103, 36), "Kodak Tower"],
	[Vector2(36.77, -117.64), Vector3(34, 64, 24), "Gannett Building"],
	[TimesSquare.CENTER, TimesSquare.BASE, TimesSquare.TITLE],
]

@export var enable_west_main_junction_proof := true

var _road_core_store: RefCounted
var _road_base_sha256 := ""
var _west_main_patch: Dictionary = {}
var _west_main_streetscape: Dictionary = {}
var _tactile_material:ShaderMaterial
var _heights: PackedByteArray
var _roads: Dictionary
var _render_profile:=RenderProfile.new()
var _waterfront := Waterfront.new()
var _genesee := Genesee.new()
var _high_falls := HighFalls.new()
var _terrace_trail: RefCounted
var _signal_network: Node
var _noise_walls := NoiseWalls.new()
var _north_tiles := 24
var _traffic_model: RefCounted
var _loaded: Dictionary = {}
var _queue: Array[Vector2i] = []
# Build off-tree. A tile is visible and driveable only once every core part
# is installed together. A veiled boot uses the same budget as live streaming.
const STREAM_SLICE_US := 7000
var _stream_stage: Node3D
var _stream_tile := Vector2i(10000,10000)
var _stream_slice_start := 0
var _ground_cooker: RefCounted
var _ground_stream: RefCounted
var _ground_point := Vector2.ZERO
var _ground_heading := Vector2.ZERO
var _center := Vector2i(10000, 10000)
var _ready_tiles: bool = false
var _pace_initial_load := false
var _initially_published := false
var _initial_load_failed := false
var _initial_phase := ""
var _boot_data: RefCounted
var _boot_job_delivered := false
var _road_audit_data: Dictionary = {}
var _road_audit_pending := false
var _boot_visuals: RefCounted
var _travel_pending := false
var _ground_material: ShaderMaterial
var _distant_ground_material: ShaderMaterial
var _park_visual_ground := ParkVisualGround.new()
var _distant_road_job_sent := false
var _distant_roads_ribbons := 0
var _sidewalk_material: ShaderMaterial
var _curb_material: ShaderMaterial
var _road_topology := NetRoadTopology.new()
var _network_junctions := NetRoadJunctions.new()
var _road_stations := {}
var _dividers := HighwayDividers.new()
var _bridge_framing := BridgeFraming.new()
var _grade: RefCounted
var _vertical_alignment := VerticalAlignment.new()
var _ground_cover: Image
var _ground_cover_texture: ImageTexture
var _ground_cover_dirty := false
var _road_material: ShaderMaterial
var _edge_material: StandardMaterial3D
var _valid_landmarks: Array = []
var _enterable_buildings := EnterableBuildings.new()
var _building_pilot := BuildingPilot.new()
var _building_coverage := BuildingCoverage.new()
var _pilot_river := PilotRiver.new()
var _city_massing := Massing.new()
var _greenery := preload("res://ff27/scripts/rochester/rochester_greenery.gd").new()
var _rides: Array[CharacterBody3D] = []
var _occupied: CharacterBody3D
var _drive_prompt: Label
var _vehicle_radio := VehicleRadio.new()
const RoadTraffic = preload("res://ff27/scripts/rochester/rochester_road_traffic.gd")
const TowerCameras := preload("res://ff27/scripts/rochester/rochester_tower_cameras.gd")
var _tower_cameras := TowerCameras.new()
var _tower_center := TowerCameras.INVALID_TILE
var _street_traffic: Node3D
const Parking := preload("res://ff27/scripts/rochester/rochester_parking.gd")
var _parking := Parking.new()
var _parking_paint: StandardMaterial3D
const AmbientWalkers = preload("res://ff27/scripts/rochester/rochester_ambient_pedestrians.gd")
var _ambient_walkers: Node3D
var _drive_readout: PanelContainer
var _west_main_signals: Node
var _road_router := RoadRouter.new()
var _posted_limits := PostedLimits.new()
var _speed_policy := SpeedPolicy.new()
var _hud_tick: float = 0.0
var _navigation: CanvasLayer
var _current_street: String = ""


## The raw MapRouter/debug path remains synchronous. Player-facing map and
## save transitions opt into a budgeted boot before this node enters the tree.
func set_paced_initial_load() -> void:
	_pace_initial_load = true


func activate_ready_map() -> void:
	_initially_published = true


func initial_load_failed() -> bool:
	return _initial_load_failed


func _init() -> void:
	_airport.name = "KROCAirport"
	add_child(_airport)


func _ready() -> void:
	if _pace_initial_load:
		_initialize_map.call_deferred()
	else:
		_initialize_map()


func _accept_boot_data(result: Variant) -> void:
	_boot_data = result as RefCounted
	_boot_job_delivered = true


## A tile counts only after its render mesh and collider have been published.
func _boot_activity(activity: String, completed: int = -1, total: int = -1) -> void:
	var veil := LoadingScreen.instance
	if _pace_initial_load and is_instance_valid(veil) and veil.is_active():
		veil.report_activity(activity, completed, total, "tiles ready")


const DATA_ACTIVITIES := {
	BootData.PrepPhase.SOURCES: "Reading Rochester survey and street data",
	BootData.PrepPhase.ALIGNMENT: "Fitting road and bridge elevations",
	BootData.PrepPhase.TERRAIN_AND_JUNCTIONS: "Building terrain and road junctions",
	BootData.PrepPhase.ROUTES: "Indexing the drivable road network",
	BootData.PrepPhase.CITY_INDEX: "Indexing buildings and preparing the city map",
	BootData.PrepPhase.NETWORK_JOIN: "Finishing road markings and signal plans",
	BootData.PrepPhase.LANDMARKS: "Checking parcels and landmarks",
}


func _initialize_map() -> void:
	# Forward+ compiles different pipelines when MSAA/indirect lighting is
	# enabled. Set the final shell environment before design-time meshes and
	# tile surfaces arrive, rather than reconfiguring a fully populated view.
	if _pace_initial_load and RenderingServer.get_current_rendering_method()=="forward_plus" \
			and VideoSettings.rochester_rendering()==2 and MapContext.instance!=null \
			and MapContext.instance.active_map==self:
		var shell:=get_tree().current_scene
		var boot_env:=shell.get_node_or_null("Environment/WorldEnvironment") as WorldEnvironment if shell!=null else null
		if boot_env!=null:
			_bind_render_profile_environment(boot_env.environment)
	var terrain_density := VideoSettings.terrain_density()
	var data := BootData.new()
	_initial_phase = "survey_and_network"
	_boot_activity(DATA_ACTIVITIES[BootData.PrepPhase.SOURCES])
	if _pace_initial_load:
		var proof_enabled := enable_west_main_junction_proof
		var core_store := _road_core_store
		var reference_bicycle := LoadingScreen.reference_boot_fixture()
		var reference_signals := LoadingScreen.reference_signal_fixture()
		var compute := func() -> RefCounted:
			return data.prepare(proof_enabled,core_store,terrain_density,LANDMARKS,false,reference_bicycle,reference_signals)
		JobSystem.submit_streaming(compute,_accept_boot_data,-1.0,true)
		var tree := get_tree()
		var last_phase := BootData.PrepPhase.SOURCES
		while not _boot_job_delivered:
			var phase := data.worker_phase()
			if phase != last_phase:
				last_phase = phase
				_boot_activity(DATA_ACTIVITIES[phase])
			await tree.process_frame
			if not is_inside_tree():
				return
	else:
		_boot_data = data.prepare(enable_west_main_junction_proof,_road_core_store,terrain_density,LANDMARKS)
	if _boot_data == null or not _boot_data.error.is_empty():
		push_error("Rochester: "+("map preparation was cancelled." if _boot_data == null else _boot_data.error))
		_initial_load_failed = true
		return
	if not _boot_data.warning.is_empty():
		push_warning("Rochester: "+_boot_data.warning)
	_heights = _boot_data.heights
	_roads = _boot_data.roads
	_road_base_sha256 = _boot_data.base_sha256
	_road_core_store = _boot_data.road_core_store
	_west_main_patch = _boot_data.west_main_patch
	_north_tiles = _boot_data.north_tiles
	_waterfront = _boot_data.waterfront
	_genesee = _boot_data.genesee
	_high_falls = _boot_data.high_falls
	_terrace_trail = _boot_data.terrace_trail
	_grade = _boot_data.grade
	_ground_cooker=CookedGround.new(_grade,_boot_data.cooked_ground)
	_ground_stream=GroundStream.new(_ground_cooker)
	_boot_data.cooked_ground={}
	_requeue(DOWNTOWN_SPAWN)
	if _pace_initial_load:
		_prefetch_ground()
	_vertical_alignment = _boot_data.vertical_alignment
	_road_topology = _boot_data.topology
	_network_junctions = _boot_data.junctions
	_road_stations = _boot_data.stations
	_road_router = _boot_data.road_router
	_posted_limits = _boot_data.posted_limits
	_speed_policy = _boot_data.speed_policy
	_building_coverage = _boot_data.building_coverage
	_valid_landmarks = _boot_data.landmark_sites.accepted
	for issue:Dictionary in _boot_data.landmark_sites.issues:
		push_warning(str(issue.detail))
	if _pace_initial_load:
		var renderer:=RenderingServer.get_current_rendering_method()
		# First tile draw compiles many unrelated material variants together
		# on Forward+ High, even though installing its colliders is cheap.
		var stagger_high_forward:=renderer=="forward_plus" and VideoSettings.rochester_rendering()==2
		if (renderer=="gl_compatibility" or stagger_high_forward) and DisplayServer.get_name()!="headless":
			_boot_visuals = BootVisuals.new()
		initial_spawn_known.emit()

	_initial_phase = "materials_and_sites"
	_boot_activity("Preparing road and terrain materials")
	_ground_material = ShaderMaterial.new()
	_ground_material.shader = NearTerrain
	_ground_material.set_shader_parameter("grass_color", GrassColor)
	_ground_material.set_shader_parameter("dirt_color", DirtColor)
	_ground_material.set_shader_parameter("terrain_quality",terrain_density)
	_ground_material.set_shader_parameter("rock_color", load("res://ff27/assets/rochester_surfaces/falls_siltstone_color.webp"))
	_sidewalk_material = ShaderMaterial.new()
	_sidewalk_material.shader = WalkFinish
	_sidewalk_material.set_shader_parameter("scan",ConcreteColor)
	_curb_material = _sidewalk_material.duplicate()
	_curb_material.set_shader_parameter("curb",true)
	_road_material = RoadSurfaceKit.asphalt()
	_edge_material = _material(Color(0.26, 0.28, 0.27))
	_parking_paint=_material(Color("#dad7cb"))
	_parking.name="RochesterParking"
	add_child(_parking)
	_parking.set_parcel(_boot_data.parking_parcel)
	if _pace_initial_load:
		await get_tree().process_frame
	_initial_phase = "traffic_signals"
	_boot_activity("Installing traffic signals and road markings")
	_signal_network=SignalNetwork.new()
	_signal_network.fixture_map=self
	add_child(_signal_network)
	_stream_slice_start = Time.get_ticks_usec()
	var tick := Callable(self,"_yield_if_budget") if _pace_initial_load else Callable()
	await _signal_network.configure(_network_junctions,_deck_height,_sample_production_sections,tick,_roads,
		{"tile_key":_key(JunctionPatch.TILE),"cuts":_west_main_patch.get("cuts",{})},
		_boot_data.bicycle,_boot_data.signal_layouts)
	if _pace_initial_load:
		await get_tree().process_frame
	_initial_phase = "building_sites"
	_boot_activity("Preparing building locations")
	_building_pilot.prepare(_roads, _west_main_patch.get("outline", PackedVector3Array()), _valid_landmarks, _grade.sample)
	if _pace_initial_load:
		await get_tree().process_frame
	_initial_phase = "site_templates"
	_boot_activity("Preparing building and streetscape models")
	_tower_cameras.name="RochesterTowerCameras"
	add_child(_tower_cameras)
	_tower_cameras.configure(_roads,elevation_at,func(tile:Vector2i)->bool:
		return not _in_bounds(tile) or _loaded.has(tile),_deck_height)
	_tower_cameras.view_changed.connect(_tower_view_changed)
	_pilot_river.setup(_vertical_alignment.pilot_manifest())
	if not _boot_data.corridor_lots.is_empty():
		_building_pilot.add_corridor_lots(_boot_data.corridor_lots)
		_boot_data.corridor_lots = {}
	_building_coverage.prepare_render_templates()
	if not _west_main_patch.is_empty():
		_west_main_signals=TrafficSignals.new()
		_west_main_signals.name="RochesterTrafficSignals"
		_west_main_signals.configure(_roads.get(_key(JunctionPatch.TILE),[]),_west_main_patch,_deck_height)
		add_child(_west_main_signals)
	if _pace_initial_load:
		await get_tree().process_frame
	_initial_phase = "distant_terrain"
	_boot_activity("Building the distant landscape")
	await _make_far_ground(_pace_initial_load)
	if _pace_initial_load:
		await get_tree().process_frame
	_initial_phase = "water"
	_boot_activity("Building the Genesee River and waterfront")
	await _genesee.mount(self,_pace_initial_load)
	if _pace_initial_load:
		await get_tree().process_frame
	_waterfront.mount(self,_genesee.material() if _genesee.ready else null,_genesee.ready)
	_make_landmarks()
	add_child(WindowLightBus.new())
	# Keep the 3x3 spawn neighborhood atomic and collision-ready before the
	# reveal, but do not build nine tiles on a single display frame.
	var spawn_tiles := mini(9, _queue.size())
	const SPAWN_ACTIVITY := "Building the downtown spawn area"
	_boot_activity(SPAWN_ACTIVITY, 0, spawn_tiles)
	for i in range(spawn_tiles):
		_initial_phase = "spawn_tiles_%d" % (i+1)
		if _pace_initial_load:
			_prefetch_ground()
		var tile: Vector2i = _queue.pop_front()
		await _load_tile(tile,_pace_initial_load)
		if not is_inside_tree():
			return
		if not _loaded.has(tile):
			_initial_load_failed = true
			return
		_sync_ground_cover()
		_boot_activity(SPAWN_ACTIVITY, i+1, spawn_tiles)
		if _pace_initial_load:
			await get_tree().process_frame
	_initial_phase = "sedan"
	_boot_activity("Preparing the sedan")
	_make_vehicle(DOWNTOWN_SEDAN, false)
	if _pace_initial_load:
		await get_tree().process_frame
	_initial_phase = "motorcycle"
	_boot_activity("Preparing the motorcycle")
	_make_vehicle(DOWNTOWN_MOTORCYCLE, true)
	if _pace_initial_load:
		await get_tree().process_frame
	_initial_phase = "navigation"
	_boot_activity("Preparing the map and HUD")
	var nav_trace:=OS.get_environment("FQ_LOADING_TRACE")=="1"
	var nav_step:=Time.get_ticks_usec() if nav_trace else 0
	_build_drive_hud()
	_navigation = Navigation.new()
	_navigation.name = "RochesterNavigation"
	add_child(_navigation)
	_navigation.prepare(_roads,DISTRICTS,DOWNTOWN_SPAWN,_drive_prompt,_boot_data.cartography_cache)
	_boot_data.cartography_cache = {}
	if nav_trace:
		var now:=Time.get_ticks_usec()
		print("FQ_LOADING navigation_ui_prepare_ms=",float(now-nav_step)*0.001)
		nav_step=now
	if _pace_initial_load:
		await get_tree().process_frame
	if nav_trace:
		var now:=Time.get_ticks_usec()
		print("FQ_LOADING navigation_present_wait_ms=",float(now-nav_step)*0.001)
		nav_step=now
	var nav_landmarks:=_valid_landmarks.duplicate()
	nav_landmarks.append([KrocLayout.entrance(),Vector3.ZERO,"KROC Observatory"])
	if _genesee.ready:
		nav_landmarks.append([Vector2(-816,-4030),Vector3.ZERO,"Genesee River"])
		nav_landmarks.append([Vector2(-10,-905),Vector3.ZERO,"High Falls"])
		nav_landmarks.append([Vector2(-204,-1085),Vector3.ZERO,"Pont de Rennes"])
		nav_landmarks.append([Vector2(-1130,-2670),Vector3.ZERO,"Middle Falls"])
		nav_landmarks.append([Vector2(-1105,-2968),Vector3.ZERO,"Lower Falls"])
	_navigation.set_landmarks(nav_landmarks)
	_navigation.set_high_falls_view(Vector2(-320,-954))
	var map_water:Array=[]
	var pedestrian_landmarks:Array=_waterfront.pier_lines.duplicate() if _waterfront.complete else []
	var west:Vector3=HighFalls.bridge_at(0.0)
	var east:Vector3=HighFalls.bridge_at(1.0)
	pedestrian_landmarks.append(PackedVector2Array([Vector2(west.x,west.z),Vector2(east.x,east.z)]))
	if _terrace_trail!=null and not _terrace_trail.sections.is_empty():
		pedestrian_landmarks.append(_terrace_trail.line())
	if _waterfront.complete:
		map_water.append_array(_waterfront.lake_outlines() if _genesee.ready else _waterfront.water)
	if _genesee.ready:
		map_water.append_array(_genesee.map_meshes())
	if not map_water.is_empty():
		_navigation.set_waterfront(map_water,_waterfront.places if _waterfront.complete else [],
			_waterfront.spot,Rect2(-DX,-_north_tiles*TILE,2.0*DX,_north_tiles*TILE+DZ),
			pedestrian_landmarks)
	_navigation.attach_gps_banner()
	if nav_trace:
		print("FQ_LOADING navigation_water_and_pins_ms=",float(Time.get_ticks_usec()-nav_step)*0.001)
	_boot_visuals = null
	_ready_tiles = true
	_initially_published = not _pace_initial_load
	_initial_phase = "ready"
	var map_context:=MapContext.instance
	if map_context!=null and not map_context.map_changed.is_connected(_on_render_environment_changed):
		map_context.map_changed.connect(_on_render_environment_changed)
	call_deferred("_bind_render_profile")
	initial_content_ready.emit()


## Advertise one explicitly supported editor asset. Saved authoring data is
## never read from a private draft by the live road/collider path.
func has_road_graph_authoring() -> bool:
	return not _west_main_patch.is_empty()


func road_graph_authoring_source() -> Dictionary:
	if not has_road_graph_authoring():
		return {}
	return {
		"graph": _west_main_patch.authoring_seed.duplicate(true),
		"base_sha256": _road_base_sha256,
		"label": "West Main × Fitzhugh",
		"profile_id": "matching_legacy"
	}


## Optional Build Mode capability. Other maps retain their own rules. Road,
## sidewalk, junction and landmark checks use the same parcel index as
## fixed skyline authoring, on the *rendered* transformed prop footprint.
func static_placement_blocker(bounds:AABB,pose:Transform3D)->String:
	if _boot_data==null or _boot_data.landmark_sites.is_empty():
		return "Rochester parcel grid is still loading"
	var corners:=PackedVector2Array()
	var low:=INF
	var high:=-INF
	for i in range(8):
		var p:Vector3=pose*bounds.get_endpoint(i)
		corners.append(Vector2(p.x,p.z))
		low=minf(low,p.y)
		high=maxf(high,p.y)
	var poly:=Geometry2D.convex_hull(corners)
	if poly.size()<4:
		return "" # no solid footprint, e.g. a marker
	poly.resize(poly.size()-1)
	return _boot_data.authored_placement_blocker(poly,low,high)


func is_content_ready() -> bool:
	return _ready_tiles


func get_default_spawn() -> Transform3D:
	var p := DOWNTOWN_SPAWN
	# Leave the player root unrotated (the camera rig owns look yaw), and
	# start above either the walk surface or the legacy terrain fallback.
	return Transform3D(Basis.IDENTITY, Vector3(p.x, elevation_at(p.x, p.y) + 2.15, p.y))


func get_default_camera_yaw() -> float:
	return atan2(-DOWNTOWN_HEADING.x, -DOWNTOWN_HEADING.y)


func fog_override() -> Dictionary:
	return {"tint": Color(0.82, 0.88, 1.0), "density": 0.45}


func district_at(pos: Vector3) -> String:
	var p := Vector2(pos.x, pos.z)
	if _airport.reserves(p) or _airport.at_door(pos):
		return "KROC · Rochester Airport"
	if _waterfront.complete and p.distance_squared_to(Waterfront.PORT)<1100.0*1100.0:
		return "Charlotte Waterfront"
	var lookup := "Downtown Rochester" if p.length() < 2000.0 else "Greater Rochester"
	var closest := INF
	for row: Array in DISTRICTS:
		var d: float = p.distance_to(row[0])
		if d < float(row[1]) and d < closest:
			lookup = row[2]
			closest = d
	return lookup


func route_at(pos: Vector3) -> String:
	var p := Vector2(pos.x, pos.z)
	var tile := _tile_for(p)
	var best := 14.0
	var name := ""
	for ax in range(-1, 2):
		for az in range(-1, 2):
			for row: Array in _roads.get(_key(tile + Vector2i(ax, az)), []):
				var a := Vector2(float(row[0]), float(row[1]))
				var b := Vector2(float(row[2]), float(row[3]))
				var d := p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))
				if d < best:
					best = d
					name = str(row[7])
	return name


## Deck-aware proximity for UI only. route_at() is a geometric lookup used by
## the routing fixtures, not the appropriate answer at overpasses.
func street_at(feet: Vector3, previous: String = "") -> String:
	return str(_street_match(feet,previous).get("name",""))


func _street_match(feet: Vector3, previous: String = "") -> Dictionary:
	var p := Vector2(feet.x,feet.z)
	var tile := _tile_for(p)
	var least := INF
	var best := {}
	var driving_candidates: Array[Vector3] = []
	for a in range(-1,2):
		for b in range(-1,2):
			for row: Array in _roads.get(_key(tile+Vector2i(a,b)),[]):
				var name := str(row[7])
				var start := Vector2(float(row[0]),float(row[1]))
				var end := Vector2(float(row[2]),float(row[3]))
				var closest := Geometry2D.get_closest_point_to_segment(p,start,end)
				var offset := closest.distance_to(p)
				var same := not previous.is_empty() and name == previous
				if offset > float(row[6]) + (4.8 if same else 2.5):
					continue
				var t := start.distance_to(closest)/maxf(start.distance_to(end),0.01)
				var elevation_error := absf(feet.y-_deck_height(closest,lerpf(float(row[4]),float(row[5]),t),name))
				if elevation_error > 1.65:
					continue
				var score := offset + elevation_error*3.0 - (1.8 if same else 0.0)
				var on_road := offset <= JunctionPatch.half_width_at(row,t)+0.25 and elevation_error <= 1.25
				var source_id := str(row[9]) if row.size() > 9 else ""
				var posted := _posted_limits.mph_for(source_id) if on_road else 0
				var limit := _speed_policy.for_row(row,posted) if on_road else {"mph":0,"source":"","class":""}
				if on_road:
					driving_candidates.append(Vector3(score,int(limit.mph),posted))
				if score < least:
					least = score
					best = {"name": name if name != "Connecting Road" else "",
						"source_id":source_id,"on_road":on_road,"posted_mph":posted,
						"speed_mph":limit.mph,"speed_source":limit.source,"road_class":limit["class"]}
	# Don't pick a cap between competing corridors/decks when their rules differ.
	# Equal gameplay speeds remain usable, even if posted evidence is ambiguous.
	for candidate in driving_candidates:
		if candidate.x > least+0.85:
			continue
		if int(candidate.z) != int(best.get("posted_mph",0)):
			best.posted_mph=0
			if best.get("speed_source","")=="posted":
				best.speed_source="default"
		if int(candidate.y) != int(best.get("speed_mph",0)):
			best.speed_mph=0
			best.speed_source="ambiguous"
	return best


func open_rochester_map() -> bool:
	if _travel_pending or viewing_rochester_cameras() or not is_instance_valid(_navigation) or not is_content_ready():
		return false
	var player: CharacterBody3D = MapContext.instance.player
	if not is_instance_valid(player) or (not is_driving() and not player.is_input_enabled()):
		return false
	_update_drive_hud(player)
	var opened: bool = _navigation.open_map()
	if opened:
		_drive_readout.hide()
	return opened


func has_rochester_cameras() -> bool:
	return is_instance_valid(_tower_cameras) and _tower_cameras.available()


func can_open_rochester_cameras() -> bool:
	var ctx := MapContext.instance
	return has_rochester_cameras() and is_content_ready() and not _travel_pending and not is_driving() \
		and not _airport.observing() and ctx!=null and is_instance_valid(ctx.player) \
		and ctx.player.is_input_enabled() and ctx.player.is_on_floor()


func open_rochester_cameras() -> bool:
	if not can_open_rochester_cameras():
		return false
	return _tower_cameras.open(MapContext.instance.player)


func viewing_rochester_cameras() -> bool:
	return is_instance_valid(_tower_cameras) and _tower_cameras.viewing()


func valid_rochester_map_target(point: Vector2) -> bool:
	return is_finite(point.x) and is_finite(point.y) and absf(point.x) < DX-0.75 and point.y < DZ-0.75 and point.y > -_north_tiles*TILE+0.75 and not _waterfront.open_lake(point)


func player_autopilot_route(origin: Vector3) -> Dictionary:
	if not is_instance_valid(_navigation) or _navigation.is_map_open():
		return {"status":"no_waypoint"}
	if not _navigation.waypoint_position().is_finite():
		return {"status":"no_waypoint"}
	if not _street_match(origin-Vector3.UP*0.18).get("on_road",false):
		return {"status":"off_road_start"}
	var result: Dictionary=_navigation.drive_route_from(origin)
	var segments: PackedInt32Array=result.get("route_segments",PackedInt32Array())
	if segments.is_empty():
		return result
	var limits:=PackedInt32Array()
	var cache:Dictionary={}
	for id in segments:
		if not cache.has(id):
			var row: Array=_road_router.route_segment_row(id)
			cache[id]=int(_speed_policy.for_row(row,_posted_limits.mph_for(str(row[9]))).mph) if row.size()>9 else 0
		limits.append(int(cache[id]))
	result["speed_limits_mph"]=limits
	return result


func autopilot_waypoint_changed() -> void:
	if is_instance_valid(_occupied):
		_occupied.cancel_autopilot("Autopilot off: waypoint changed")


func player_autopilot_constraints(origin: Vector3, heading: Vector3, speed_mps: float,
		turn: StringName, source_id: StringName) -> Dictionary:
	if not is_instance_valid(_street_traffic):
		return {"speed_mps":0.0}
	return _street_traffic.constraints(origin,heading,speed_mps,turn,source_id)


func player_autopilot_limit(origin: Vector3) -> int:
	return int(_street_match(origin).get("speed_mph",0))


func route_to_waypoint(origin:Vector3,destination:Vector2,upper_deck:bool=false)->Dictionary:
	if not valid_rochester_map_target(destination):
		return {"status":"off_network"}
	var wanted_y:=_deck_height(destination,1.0,"I-490") if upper_deck else INF
	return _road_router.route(origin,destination,wanted_y)


func rochester_traffic_snapshot() -> Dictionary:
	var cycle := get_tree().get_first_node_in_group("day_night") as DayNightCycle
	if cycle == null:
		return {}
	var civil := cycle.rochester_local_datetime()
	if civil.is_empty():
		return {}
	if _traffic_model == null:
		_traffic_model=TrafficModel.new()
		_traffic_model.build(_roads)
	var clock := int(Time.get_unix_time_from_datetime_dict(civil))
	var epoch := 1817078400 # 2027-08-01 00:00 civil, represented without UTC offset
	var day := floori(float(clock-epoch)/86400.0)
	var minute := float(civil.hour)*60.0+float(civil.minute)+float(civil.second)/60.0
	var snapshot: Dictionary = _traffic_model.snapshot(day,minute).duplicate()
	var weekday: String = ["Sun","Mon","Tue","Wed","Thu","Fri","Sat"][posmod(day,7)]
	snapshot["local_stamp"] = "%s %d:%02d %s" % [weekday,(int(civil.hour)+11)%12+1,civil.minute,
		"PM" if int(civil.hour)>=12 else "AM"]
	return snapshot


## WaterSurface adapter: same channel and elevation used by drawing and
## ground generation. There is no separate Rochester player swim state machine.
func water_still_level_at(x:float,z:float)->float:
	var xz:=Vector2(x,z)
	if _waterfront.open_lake(xz):
		return Waterfront.LEVEL
	if _genesee.wet(xz):
		return _genesee.pool_elevation(xz)
	return WaterSurface.NO_WATER


func water_bed_level_at(x:float,z:float)->float:
	var xz:=Vector2(x,z)
	return _genesee.submerged_terrain(xz,_grade.sample(xz))


func can_dev_fast_travel() -> bool:
	var ctx := MapContext.instance
	if ctx == null or ctx.active_map != self or not is_content_ready():
		return false
	var controller := ctx.get_parent().get_node_or_null("BuildModeController") as BuildModeController
	return is_instance_valid(controller) and controller.allows_dev_world_tools()


## Dev-only by the same gate as other world tools. The first visible map
## starts the read-only audit; no rendering or physics work happens on its job.
func road_audit_issues_near(point: Vector2,radius: float,max_count: int=32) -> Array:
	if not can_dev_fast_travel() or _boot_data==null:
		return []
	if _road_audit_data.is_empty() and not _road_audit_pending:
		var data := _boot_data
		_road_audit_pending=true
		JobSystem.submit_streaming(func() -> Dictionary: return data.audit_road_geometry(),
			_road_audit_finished,1.0e12,true)
	return RoadAudit.nearby(_road_audit_data,point,radius,clampi(max_count,1,1000))


func road_audit_status() -> String:
	if not can_dev_fast_travel() or _boot_data==null:
		return "unavailable"
	return "scanning" if _road_audit_data.is_empty() else "ready"


func _road_audit_finished(result: Variant) -> void:
	_road_audit_pending=false
	if result is Dictionary:
		_road_audit_data=result


## Only the Rochester map dialog calls this. An explicit per-click destination
## is rechecked after the bounded collider staging and before changing actors.
func fast_travel_dev_on_foot(point: Vector2, upper_deck: bool) -> String:
	if _travel_pending or not can_dev_fast_travel() or not _navigation.is_map_open():
		return "Fast travel requires active Dev Build Mode and the Rochester map."
	if not valid_rochester_map_target(point) or (upper_deck and point != Navigation.LIGHT_PILOT):
		return "Select a location inside the Rochester map."
	var player: CharacterBody3D = MapContext.instance.player
	if not is_instance_valid(player):
		return "No active player."
	var ride := _occupied
	if is_instance_valid(ride) and ride.is_access_transition():
		return "Finish entering or leaving your vehicle before fast traveling."
	if is_instance_valid(ride) and (not ride.is_on_floor() or ride.speed_kmh() > 9):
		return "Land and stop your vehicle before fast traveling on foot."
	if not is_instance_valid(ride) and not player.is_input_enabled():
		return "Close the active gameplay overlay first."
	var old_input: bool = player.is_input_enabled()
	var old_motion := player.velocity
	var player_processing := player.is_physics_processing()
	var ride_processing := is_instance_valid(ride) and ride.is_physics_processing()
	player.set_input_enabled(false)
	player.set_physics_process(false)
	if is_instance_valid(ride):
		ride.set_physics_process(false)
	_travel_pending = true
	_navigation.close_map()
	var veil := LoadingScreen.instance
	var use_veil := is_instance_valid(veil) and not veil.is_active()
	var tree := get_tree()
	if use_veil:
		await veil.fade_in("Preparing the fast-travel destination")
		if not is_inside_tree():
			return "Fast travel was interrupted."
		# Give an existing warm stream stage time to finish or cancel before
		# taking ownership of the same single staged tile.
		while is_instance_valid(_stream_stage):
			await tree.process_frame
			if not is_inside_tree():
				return "Fast travel was interrupted."
	var added: Array[Vector2i] = []
	var targets: Array[Vector2i] = []
	var destination_cell := _tile_for(point)
	for x in range(-1,2):
		for z in range(-1,2):
			var id := destination_cell+Vector2i(x,z)
			if _in_bounds(id):
				targets.append(id)
	targets.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return GroundStream.sort_key(a,destination_cell,point,Vector2.ZERO)<GroundStream.sort_key(b,destination_cell,point,Vector2.ZERO))
	var missing: Array[Vector2i] = []
	for id: Vector2i in targets:
		if not _loaded.has(id):
			missing.append(id)
	if use_veil:
		_ground_stream.set_interest(missing)
		_ground_stream.fill(missing,_grade.divisions_at,destination_cell,point,Vector2.ZERO)
	# Keep the original neighborhood until the destination is proven.
	var ready := 0
	for id in targets:
		if _loaded.has(id):
			ready += 1
	const TRAVEL_ACTIVITY := "Loading the destination area"
	if use_veil:
		veil.report_activity(TRAVEL_ACTIVITY, ready, targets.size(), "tiles ready")
	for id in targets:
		if _loaded.has(id):
			continue
		if use_veil:
			_ground_stream.fill(missing,_grade.divisions_at,destination_cell,point,Vector2.ZERO)
		await _load_tile(id, use_veil, use_veil)
		missing.erase(id)
		if not is_inside_tree():
			return "Fast travel was interrupted."
		if _loaded.has(id):
			added.append(id)
			ready += 1
		if use_veil:
			veil.report_activity(TRAVEL_ACTIVITY, ready, targets.size(), "tiles ready")
			await tree.process_frame
			if not is_inside_tree():
				return "Fast travel was interrupted."
	_sync_ground_cover()
	if use_veil:
		veil.report_activity("Checking for a safe landing")
	await tree.physics_frame
	await tree.physics_frame

	var destination := Vector3.INF
	if ready == targets.size() and can_dev_fast_travel() and is_instance_valid(player):
		destination = DevTravel.resolve(self,player,point,upper_deck)
	if destination == Vector3.INF:
		for id in added:
			if _loaded.has(id):
				_loaded[id].queue_free()
				_loaded.erase(id)
				_ground_cover.set_pixel(id.x+36,id.y+_north_tiles,Color.BLACK)
		_ground_cover_dirty = not added.is_empty()
		_sync_ground_cover()
		if use_veil:
			veil.report_activity("Returning to your original location")
			await veil.fade_out()
		if is_instance_valid(player):
			player.set_input_enabled(old_input)
			player.set_physics_process(player_processing)
			player.velocity = old_motion
		if is_instance_valid(ride):
			ride.set_physics_process(ride_processing)
		_ground_point=Vector2.INF
		_travel_pending = false
		return "No safe landing surface there. Try a nearby location."
	if is_instance_valid(ride):
		ride.release_driver(false)
		# The shared dismount restores input; travel still owns it until reveal.
		player.set_input_enabled(false)
		_occupied = null
	# Clear on-foot flight and snap out of any camera/physics interpolation from
	# the old position. B stays enabled, so the tester can start flying again.
	player.set_build_mode_active(false)
	player.set_build_mode_active(true)
	player.global_position = destination
	player.velocity = Vector3.ZERO
	player.reset_physics_interpolation()
	for id in added:
		_queue.erase(id)
	_requeue(Vector2(destination.x,destination.z))
	_sync_ground_cover()
	_update_drive_hud(player)
	if use_veil:
		veil.report_activity("Preparing the first view")
		await tree.process_frame
		await veil.fade_out()
	if is_instance_valid(player):
		player.set_input_enabled(true)
		player.set_physics_process(player_processing)
	_ground_point=Vector2.INF
	_travel_pending = false
	return ""


func park_path_landing_hint(point: Vector2) -> float:
	if _terrace_trail!=null and point.distance_squared_to(_terrace_trail.ARRIVAL)<6.0:
		return _terrace_trail.height_hint(point)
	return INF


func dev_landing_visual_clear(point: Vector2, radius: float) -> bool:
	# Keep the visual reservations authoritative as well as the physics
	# floor/shape queries, including landmark shells without colliders.
	for row: Array in _valid_landmarks:
		var extent := Vector2(row[1].x,row[1].z)*0.5+Vector2.ONE*radius
		if Rect2(row[0]-extent,extent*2.0).has_point(point):
			return false
	var tile := _tile_for(point)
	for x in range(-1,2):
		for z in range(-1,2):
			var cell: Node3D = _loaded.get(tile+Vector2i(x,z))
			if not is_instance_valid(cell):
				continue
			for site:Dictionary in cell.get_meta(&"rochester_building_plans",[]):
				var size:Vector3=site.size
				var offset:Vector2=(point-Vector2(site.center)).rotated(float(site.yaw))
				if absf(offset.x)<=size.x*0.5+radius and absf(offset.y)<=size.z*0.5+radius:
					return false
			var child := cell.get_node_or_null("RochesterLegacyCityBlocks") as GeometryInstance3D
			if child == null:
				continue
			for local: Transform3D in child.get_meta("authored_blocks", []):
				var pos: Vector3 = child.to_global(local.origin)
				var form_basis := child.global_transform.basis*local.basis
				var size := form_basis.get_scale().abs()
				var relative := form_basis.orthonormalized().inverse()*Vector3(point.x-pos.x,0.0,point.y-pos.z)
				if absf(relative.x)<=size.x*0.5+radius and absf(relative.z)<=size.z*0.5+radius:
					return false
	return true


func elevation_at(x: float, z: float) -> float:
	return BootData.dem_height(_heights,_waterfront,x,z)


func ready_for_motion(pos: Vector3) -> bool:
	return _loaded.has(_tile_for(Vector2(pos.x, pos.z)))


func _tile_for(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / TILE), floori(p.y / TILE))


func _key(tile: Vector2i) -> String:
	return "%d,%d" % [tile.x, tile.y]


func _in_bounds(tile: Vector2i) -> bool:
	return tile.x >= -36 and tile.x < 36 and tile.y >= -_north_tiles and tile.y < 24


func _street_traffic_clock() -> Dictionary:
	var cycle:=get_tree().get_first_node_in_group("day_night") as DayNightCycle
	return cycle.rochester_local_datetime() if is_instance_valid(cycle) else {}


func _process(delta: float) -> void:
	if not _initially_published or _travel_pending:
		return
	_genesee.update_material(delta,get_viewport().get_camera_3d(),get_tree().get_first_node_in_group("day_night") as DayNightCycle)
	var ctx := MapContext.instance
	if ctx == null or not is_instance_valid(ctx.player):
		return
	var player_pos := ctx.player.global_position
	_airport.tick(player_pos)
	if not _distant_road_job_sent:
		_prepare_distant_road_skin()
	if not is_instance_valid(_street_traffic):
		_street_traffic=RoadTraffic.new()
		_street_traffic.name="RochesterRoadTraffic"
		add_child(_street_traffic)
		_street_traffic.configure(_road_router,_signal_network,_speed_policy,ready_for_motion,
			_posted_limits,_west_main_signals,_street_traffic_clock,_traffic_visual_support)
		_ensure_walkers()
		_street_traffic.crossing_occupied=_ambient_walkers.occupied
	_street_traffic.tick(delta,player_pos,_occupied if is_instance_valid(_occupied) else null,
		_tower_cameras.traffic_anchor())
	_parking.tick(delta,player_pos)
	if is_instance_valid(_ambient_walkers):
		_ambient_walkers.tick(delta,player_pos)
	var mover: CharacterBody3D = _occupied if is_instance_valid(_occupied) else ctx.player
	_requeue(Vector2(player_pos.x,player_pos.z),Vector2(mover.velocity.x,mover.velocity.z))
	_prefetch_ground()
	if not _queue.is_empty() and not is_instance_valid(_stream_stage):
		var tile: Vector2i = _queue.pop_front()
		_load_tile(tile,_has_warm_neighborhood())
	_sync_ground_cover()
	var foliage_camera:=get_viewport().get_camera_3d()
	_greenery.tick_near(delta,foliage_camera.global_position if is_instance_valid(foliage_camera) else player_pos,_loaded,self)
	_hud_tick += delta
	if _hud_tick >= 0.16:
		_hud_tick = 0.0
		_update_drive_hud(ctx.player)


func _unhandled_input(event: InputEvent) -> void:
	if not _initially_published or _travel_pending or viewing_rochester_cameras():
		return
	if is_driving() and event.is_action_pressed(&"rochester_vehicle_radio", false, true):
		if not _navigation.is_map_open() and not GameplayInputGuard.blocked(self):
			_vehicle_radio.cycle()
			_drive_readout.update_radio(_vehicle_radio.display())
			get_viewport().set_input_as_handled()
		return
	if is_driving() and event is InputEventMouseButton and event.pressed:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			_occupied.adjust_drive_zoom(-1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1)
			get_viewport().set_input_as_handled()
			return
	if not event.is_action_pressed("interact") or _navigation.is_map_open():
		return
	var ctx := MapContext.instance
	if ctx == null or not is_instance_valid(ctx.player):
		return
	if not is_driving() and not _navigation.is_map_open() and _airport.interact(ctx.player):
		get_viewport().set_input_as_handled()
		return
	if not is_driving() and not GameplayInputGuard.blocked(self):
		var feet:=ctx.player.global_position
		feet.y=ctx.player.world_feet_y()
		var door:=EnterableBuildings.nearest(_loaded,feet)
		if not door.is_empty():
			EnterableBuildings.toggle(door,feet)
			get_viewport().set_input_as_handled()
			return
	if is_instance_valid(_occupied):
		_occupied.try_exit(true)
		get_viewport().set_input_as_handled()
		return
	var eye:=ctx.player.global_position
	var ride := _nearest_vehicle(eye)
	var bay := _parking.near_candidate(eye)
	if not bay.is_empty() and (ride==null or float(bay.distance_sq)<eye.distance_squared_to(ride.global_position)):
		ride=_parking.try_enter(bay.id,ctx.player)
	elif ride!=null and not ride.try_enter(ctx.player,true):
		ride=null
	if is_instance_valid(ride):
		_occupied = ride
		var released := _on_ride_released.bind(ride)
		if not ride.driver_released.is_connected(released):
			ride.driver_released.connect(released)
		_update_drive_hud(ctx.player)
		get_viewport().set_input_as_handled()


func _on_ride_released(ride: CharacterBody3D) -> void:
	if _occupied != ride:
		return
	_vehicle_radio.stop()
	_occupied = null
	var ctx := MapContext.instance
	if ctx != null and is_instance_valid(ctx.player):
		_update_drive_hud(ctx.player)


func is_driving() -> bool:
	return is_instance_valid(_occupied)


func prepare_for_map_exit() -> void:
	_vehicle_radio.stop()
	if viewing_rochester_cameras():
		_tower_cameras.close(false)
	_airport.leave_observatory()
	if is_instance_valid(_navigation):
		_navigation.close_map()
	if is_instance_valid(_occupied):
		_occupied.release_driver(false)
		_occupied = null


func _nearest_vehicle(pos: Vector3) -> CharacterBody3D:
	var nearest: CharacterBody3D
	var threshold := 4.0
	for ride in _rides:
		var d := pos.distance_to(ride.global_position)
		if d < threshold:
			threshold = d
			nearest = ride
	return nearest


func _build_drive_hud() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 3
	add_child(layer)
	_drive_prompt = Label.new()
	_drive_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_drive_prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.attach(_drive_prompt, UITextStandard.Role.BODY, {"outlined": true})
	layer.add_child(_drive_prompt)
	_drive_readout = DriveReadout.new()
	layer.add_child(_drive_readout)


func _tower_view_changed(active:bool)->void:
	if is_instance_valid(_navigation):
		_navigation.set_camera_view(active)
	if active:
		_drive_readout.hide()
		_drive_prompt.hide()
		return
	var context:=MapContext.instance
	if context!=null and is_instance_valid(context.player):
		_update_drive_hud(context.player)


func _update_drive_hud(player: CharacterBody3D) -> void:
	if viewing_rochester_cameras():
		return
	var feet := player.global_position
	feet.y = player.world_feet_y()
	var camera := get_viewport().get_camera_3d()
	var facing := -camera.global_basis.z if is_instance_valid(camera) else Vector3.FORWARD
	var driving := is_instance_valid(_occupied)
	if driving:
		feet = _occupied.global_position
		feet.y -= 0.18
		facing = -_occupied.global_basis.z
	var road := _street_match(feet,_current_street)
	_current_street = str(road.get("name",""))
	var map_closed: bool = not (is_instance_valid(_navigation) and _navigation.is_map_open())
	if driving:
		var submerged:bool=_occupied.has_method("engine_submerged") and bool(_occupied.call("engine_submerged"))
		_drive_prompt.text = "E  ·  Dismount to Swim" if submerged else ""
		_drive_readout.visible = map_closed
		var on_road := bool(road.get("on_road",false))
		var effective_mph := int(road.get("speed_mph",0))
		_occupied.set_cruise_road_limit(on_road,effective_mph)
		var ride_name:="Sedan" if _occupied.has_meta("rochester_parking_id") else str(_occupied.name)
		_drive_readout.update_speed(_occupied.road_speed_mph(),ride_name,on_road,effective_mph,str(road.get("speed_source","")))
		_drive_readout.update_cruise(_occupied.cruise_cap_status())
		_drive_readout.update_autopilot(_occupied.autopilot_status())
		_drive_readout.update_radio(_vehicle_radio.display())
		_drive_readout.set_developer_controls(can_dev_fast_travel(),_occupied.has_cockpit_view())
	else:
		_drive_readout.visible = map_closed and player.is_on_foot_speed_available() and not player.favorites_open()
		if _drive_readout.visible:
			_drive_readout.update_on_foot(player.on_foot_speed_mps(),player.on_foot_gait_name())
		var eye:=player.global_position
		var ride := _nearest_vehicle(eye)
		var bay := _parking.near_candidate(eye)
		if not bay.is_empty() and (ride==null or float(bay.distance_sq)<eye.distance_squared_to(ride.global_position)):
			_drive_prompt.text="E  ·  Drive Sedan"
		else:
			_drive_prompt.text = "E  ·  Drive %s" % ride.name if ride != null else ""
		var door:=EnterableBuildings.nearest(_loaded,feet) if map_closed and player.is_on_foot_speed_available() else {}
		if not door.is_empty():
			var action:="Close" if door.open else "Open"
			_drive_prompt.text="E  ·  %s %s" % [action,EnterableBuildings.TITLES[door.type]]
		if _airport.observing():
			_drive_prompt.text = "E  ·  Leave observatory"
		elif _airport.at_door(player.global_position):
			_drive_prompt.text = "E  ·  Enter airfield observatory"
	if is_instance_valid(_navigation):
		_navigation.update_navigation(feet,Vector2(facing.x,facing.z),district_at(feet),_street_display(road),
			not player.favorites_open())


func _street_display(info: Dictionary) -> String:
	var route := str(info.get("name",""))
	if route=="S-31" and str(info.get("source_id","")) in EAST_BROAD_SOURCE_IDS:
		return "East Broad Street · NY 31"
	return route


func _requeue(p: Vector2, velocity := Vector2.ZERO) -> void:
	var center := _tile_for(p)
	var new_tower_center:=_tower_cameras.camera_tile() if viewing_rochester_cameras() else TowerCameras.INVALID_TILE
	var heading := velocity.normalized() if velocity.length_squared()>GroundStream.MOTION_M_S*GroundStream.MOTION_M_S else Vector2.ZERO
	if center==_center and new_tower_center==_tower_center and heading.distance_squared_to(_ground_heading)<0.12 and p.distance_squared_to(_ground_point)<48.0*48.0:
		return
	_center=center
	_tower_center=new_tower_center
	_ground_point=p
	_ground_heading=heading
	_queue.clear()
	for old: Vector2i in _loaded.keys():
		var delta := old - _center
		if maxi(absi(delta.x), absi(delta.y)) > RETAIN_RING and not _tower_retains(old):
			_loaded[old].queue_free()
			_loaded.erase(old)
			_ground_cover.set_pixel(old.x+36,old.y+_north_tiles,Color.BLACK)
			_ground_cover_dirty = true
	for x in range(-RING, RING + 1):
		for z in range(-RING, RING + 1):
			var id := _center + Vector2i(x, z)
			if _in_bounds(id) and not _loaded.has(id) and id!=_stream_tile:
				_queue.append(id)
	if _in_bounds(_tower_center):
		for x in range(-TowerCameras.DETAILED_RING,TowerCameras.DETAILED_RING+1):
			for z in range(-TowerCameras.DETAILED_RING,TowerCameras.DETAILED_RING+1):
				var id:=_tower_center+Vector2i(x,z)
				if _in_bounds(id) and not _loaded.has(id) and id!=_stream_tile and not _queue.has(id):
					_queue.append(id)
	_queue.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		var lhs := _tile_interest_rank(a,p,velocity)
		var rhs := _tile_interest_rank(b,p,velocity)
		return a.x<b.x if lhs==rhs and a.x!=b.x else (a.y<b.y if lhs==rhs else lhs<rhs))
	var interested: Array[Vector2i] = _queue.duplicate()
	if is_instance_valid(_stream_stage) and not _loaded.has(_stream_tile) and \
			((_stream_tile-_center).abs().length_squared()<=2*RETAIN_RING*RETAIN_RING or _tower_retains(_stream_tile)):
		interested.append(_stream_tile)
	_ground_stream.set_interest(interested)


func _tower_retains(tile:Vector2i)->bool:
	var d:Vector2i=(tile-_tower_center).abs()
	return maxi(d.x,d.y)<=TowerCameras.DETAILED_RING


func _tile_interest_rank(tile:Vector2i,p:Vector2,velocity:Vector2)->float:
	# Keep the player and their safety ring ahead of any camera. Reserve at
	# most nine extra tile slots; ordinary scenery outside the feed is last.
	var key:=GroundStream.sort_key(tile,_center,p,velocity)
	if _tower_retains(tile):
		var d:=Vector2(tile-_tower_center)
		return minf(key,15000000.0+d.length_squared()*TILE*TILE)
	return key


func _prefetch_ground() -> void:
	_ground_stream.fill(_queue,_grade.divisions_at,_center,_ground_point,_ground_heading)


func _has_warm_neighborhood() -> bool:
	# A real fast-travel builds its safety ring under the existing loading
	# veil. Keep dev teleports/re-entry safe when the center is not resident.
	return _loaded.has(_center) and not _travel_pending


func _on_render_environment_changed()->void:
	# Let the shared clock bind/reset the environment before applying its
	# Rochester-specific profile; late callbacks must not alter a VR map.
	call_deferred("_bind_render_profile")


func _bind_render_profile()->void:
	if not is_inside_tree() or MapContext.instance==null or MapContext.instance.active_map!=self:
		return
	var cycle:=get_tree().get_first_node_in_group("day_night") as DayNightCycle
	if cycle==null or cycle.world_env==null:
		return
	_bind_render_profile_environment(cycle.world_env.environment)


func _bind_render_profile_environment(env:Environment)->void:
	if not _render_profile.bind(env,get_viewport()):
		return
	if not VideoSettings.changed.is_connected(_on_render_profile_change):
		VideoSettings.changed.connect(_on_render_profile_change)
	_on_render_profile_change(&"")


func _on_render_profile_change(key:StringName)->void:
	if key in [&"",&"rochester_rendering"]:
		_render_profile.apply(VideoSettings.rochester_rendering())


func _exit_tree() -> void:
	_vehicle_radio.stop()
	if _ground_stream!=null:
		_ground_stream.set_interest([] as Array[Vector2i])
	_render_profile.restore()
	var map_context:=MapContext.instance
	if map_context!=null and map_context.map_changed.is_connected(_on_render_environment_changed):
		map_context.map_changed.disconnect(_on_render_environment_changed)
	if is_instance_valid(_stream_stage) and not _stream_stage.is_inside_tree():
		_stream_stage.free()
	_stream_stage = null
	super._exit_tree()


func _allow_stream_publish(tile: Vector2i, travel_build: bool = false) -> bool:
	if travel_build:
		return _travel_pending and not _loaded.has(tile)
	var d := (tile-_center).abs()
	return not _travel_pending and not _loaded.has(tile) and (maxi(d.x,d.y)<=RETAIN_RING or _tower_retains(tile))


func _yield_if_budget() -> void:
	var tree := get_tree()
	if tree and Time.get_ticks_usec()-_stream_slice_start > STREAM_SLICE_US:
		await tree.process_frame
		_stream_slice_start = Time.get_ticks_usec()


func _finish_stream_stage(tile: Vector2i, root: Node3D) -> void:
	_stream_stage = null
	_stream_tile = Vector2i(10000,10000)
	if is_instance_valid(root):
		root.free()
	var d := (tile-_center).abs()
	if is_inside_tree() and not _loaded.has(tile) and (maxi(d.x,d.y)<=RING or _tower_retains(tile)) and not _queue.has(tile):
		# A travel can supersede the single staged tile. Rebuild interests when
		# ordinary streaming resumes, instead of leaving it in a stale queue.
		_ground_point=Vector2.INF


func _load_tile(tile: Vector2i, paced: bool = false, travel_build: bool = false) -> void:
	var sample_perf := OS.get_environment("FQ_ROCHESTER_TILE_TIMES")=="1"
	var t0 := Time.get_ticks_usec() if sample_perf else 0
	var root := Node3D.new()
	if paced:
		_stream_stage = root
		_stream_tile = tile
		_stream_slice_start = Time.get_ticks_usec()
	var origin := Vector2(tile) * TILE
	root.position = Vector3(origin.x, 0.0, origin.y)
	root.name = "RochesterTile_%d_%d" % [tile.x, tile.y]
	var divisions: int = _grade.divisions_at(tile)
	var payload: Dictionary = {}
	if paced:
		var tree := get_tree()
		while not _ground_stream.has_ready(tile):
			if not _allow_stream_publish(tile,travel_build):
				_finish_stream_stage(tile,root)
				return
			_ground_stream.request(tile,divisions,0.0,true)
			await tree.process_frame
			if not is_instance_valid(root):
				return
		payload=_ground_stream.take(tile)
	else:
		payload=_ground_cooker.compute(tile,divisions)
		_ground_stream.take(tile)
	var ground_grid := await _make_near_ground(root,divisions,payload,paced)
	if not is_instance_valid(root):
		return
	# Drop large CPU normals/faces once Godot owns mesh + collision data.
	var ground_source := str(payload.source)
	var ground_worker_ms := float(payload.worker_ms)
	payload.clear()
	var t1 := Time.get_ticks_usec() if sample_perf else 0
	var rows: Array = _roads.get(_key(tile), [])
	var ground_sampler := NetRoadBanks.new()
	ground_sampler.initialize(tile,divisions,ground_grid,_grade)
	await _make_roads(root,rows,origin,_west_main_patch if tile==JunctionPatch.TILE else {},ground_sampler,paced)
	if not is_instance_valid(root):
		return
	_vertical_alignment.corridor.mount_structures(root,tile,ground_sampler.sample,_roads)
	_vertical_alignment.repairs.mount_structures(root,tile,ground_sampler.sample,_roads)
	if paced:
		await _yield_if_budget()
		# _exit_tree has already discarded the stage on a map change. Do
		# not pass its freed node into the strongly typed cancellation hook.
		if not is_instance_valid(root):
			return
		if not _allow_stream_publish(tile,travel_build):
			_finish_stream_stage(tile,root)
			return
	if tile == JunctionPatch.TILE and not _west_main_patch.is_empty():
		if _west_main_streetscape.is_empty():
			_west_main_streetscape=Streetscape.bake(rows,_west_main_patch,_deck_height,ground_sampler.sample,_sample_production_sections)
		if not _west_main_streetscape.is_empty():
			_make_streetscape(root,origin)
		if is_instance_valid(_west_main_signals):
			_west_main_signals.mount_visuals(root,origin,ground_sampler.sample,
				func(base:Vector3)->Vector3: return Streetscape.clear_fixture(_west_main_streetscape,base),
				func(base:Vector3,out:Vector2,rad:float)->Vector3: return FixtureClearance.fit(self,base,out,rad,ground_sampler.sample,root))
	_signal_network.mount_tile(root,tile,origin,ground_sampler.sample)
	_noise_walls.mount_tile(root,tile,origin,ground_sampler.sample)
	var t2 := Time.get_ticks_usec() if sample_perf else 0
	_tower_cameras.mount_tile(root,tile,ground_sampler.sample)
	_high_falls.mount_tile(root,tile,ground_sampler.sample)
	if _terrace_trail!=null:
		_terrace_trail.mount_tile(root,tile,_high_falls,ground_sampler.sample)
	if not _genesee.ready:
		_pilot_river.mount_tile(root,tile)
	var building_slice:=_yield_if_budget if paced else Callable()
	var accepted_walks:=BuildingAccess.sidewalk_index(root.get_meta(&"rochester_building_walks",[]))
	if root.has_meta(&"rochester_building_walks"):
		root.remove_meta(&"rochester_building_walks")
	var sidewalk:=func(at:Vector2,road_direction:Vector2)->Vector3:
		return BuildingAccess.cooked_sidewalk(at,road_direction,accepted_walks)
	var cooked_roads:={}
	var frontage_slots:Array=root.get_meta("parking_slots",[])
	var roadside:=func(at:Vector2,row:Array)->Dictionary:
		if not cooked_roads.has(row):
			cooked_roads[row]=_sample_production_sections(row)
		var access:=BuildingAccess.roadside_apron(at,cooked_roads[row])
		if not access.is_empty() and BuildingAccess.residential_road(row):
			# The optional driveway must connect to a locally emitted street
			# and leave any stable public parking berth intact.
			access.driveway_clear=FixtureClearance.hits([root],access.road,0.055,true) and \
				BuildingAccess.driveway_parking_clear(access.edge,access.outward,frontage_slots)
		return access
	var covered:bool=await _building_coverage.mount_tile(root,tile,ground_sampler.sample,_building_pilot.reserved_for_generated,
		_reserve_rochester_landmark,_rochester_building_water,_block_building_entry_access,building_slice,sidewalk,roadside)
	if not is_instance_valid(root):
		return
	if not covered:
		_make_city_blocks(root,tile,origin)
	await _building_pilot.mount_tile(root,tile,_roads,ground_sampler.sample,_block_building_entry_access,building_slice,sidewalk,roadside)
	if not is_instance_valid(root):
		return
	BuildingAccess.fit_staged_banks(root)
	await _enterable_buildings.mount_tile(root,tile,building_slice)
	if not is_instance_valid(root):
		return
	await _building_coverage.mount_residential_fences(root,tile,ground_sampler.sample,_rochester_building_water,building_slice)
	if not is_instance_valid(root):
		return
	var t3 := Time.get_ticks_usec() if sample_perf else 0
	if paced:
		await _yield_if_budget()
		# _exit_tree has already discarded the stage on a map change. Do
		# not pass its freed node into the strongly typed cancellation hook.
		if not is_instance_valid(root):
			return
		if not _allow_stream_publish(tile,travel_build):
			_finish_stream_stage(tile,root)
			return
	var parking_slots:Array[Dictionary]=root.get_meta("parking_slots",[] as Array[Dictionary])
	var bake_scatter := func() -> void:
		_greenery.mount_tile(root,tile,_roads,func(p: Vector2) -> float:
			if _airport.reserves(p) or _genesee.wet(p) or _pilot_river.contains(p) or _waterfront.open_lake(p) or _parking.reserves_plant(p) \
				or (_terrace_trail!=null and _terrace_trail.reserves(p)):
				return -INF
			for slot:Dictionary in parking_slots:
				var pos:Vector3=slot.position
				if p.distance_squared_to(Vector2(pos.x,pos.z))<17.0:
					return -INF
			return ground_sampler.sample(p),_valid_landmarks)
	# Building, pavement, street furniture and footway colliders are still
	# required. Vegetation is draw-only and cannot gate warm driving readiness.
	var deferred_scatter := paced and _initially_published and not travel_build
	if not deferred_scatter:
		bake_scatter.call()
	var t4 := Time.get_ticks_usec() if sample_perf else 0
	var visual_batches: Dictionary = _boot_visuals.collect(root) if _boot_visuals!=null else {}
	root.set_meta(&"rochester_ground_source",ground_source)
	var t_before_attach := Time.get_ticks_usec() if sample_perf else 0
	add_child(root)
	if sample_perf:
		print("FQ_ROCHESTER_TILE_PUBLISH ",tile," ",_initial_phase,
			" group_count=",visual_batches.size()," stage_cpu_ms=",(t_before_attach-t4)*.001,
			" node_attach_cpu_ms=",(Time.get_ticks_usec()-t_before_attach)*.001)
	if not visual_batches.is_empty():
		await _boot_visuals.present(visual_batches,get_tree(),root)
		if not is_instance_valid(root) or not root.is_inside_tree():
			return
	if sample_perf:
		print("FQ_ROCHESTER_TILE ",tile," div=",divisions," paced=",paced," ground_source=",ground_source,
			" ground_worker_ms=",ground_worker_ms," ground_wall_ms=",(t1-t0)*0.001,
			" road=",(t2-t1)*0.001," buildings=",(t3-t2)*0.001,
			" plants=",(t4-t3)*0.001," attach=",(Time.get_ticks_usec()-t4)*0.001)
	_loaded[tile] = root
	_parking.register_tile(root,parking_slots)
	_ground_cover.set_pixel(tile.x+36,tile.y+_north_tiles,Color.WHITE)
	_ground_cover_dirty = true
	if deferred_scatter:
		# Give the renderer and physics a real core-only frame before display-only
		# scatter. The one stage slot keeps heavy finalization bounded.
		await get_tree().process_frame
		if not is_instance_valid(root) or root.is_queued_for_deletion() or not is_inside_tree():
			if is_inside_tree():
				_stream_stage=null
				_stream_tile=Vector2i(10000,10000)
			return
		bake_scatter.call()
	if paced:
		_stream_stage=null
		_stream_tile=Vector2i(10000,10000)


func _terrain_color(y: float, p: Vector2) -> Color:
	return NetRoadBanks.ground_tint(y,p)


func _make_near_ground(root: Node3D, divisions: int, payload: Dictionary, paced: bool) -> PackedVector3Array:
	var v: PackedVector3Array = payload.vertices
	var c: PackedColorArray = payload.colors
	var pitch := divisions+1
	_add_mesh(root,_array_mesh(v,payload.normals,c,payload.indices),_ground_material,false).name="RochesterGround"
	var body := StaticBody3D.new()
	root.add_child(body)
	body.add_to_group("rochester_ground_surface")
	for faces: PackedVector3Array in payload.faces:
		if paced:
			await _yield_if_budget()
			if not is_instance_valid(root):
				return PackedVector3Array()
		var shape := CollisionShape3D.new()
		var terrain := ConcavePolygonShape3D.new()
		terrain.backface_collision=true
		terrain.set_faces(faces)
		shape.shape=terrain
		body.add_child(shape)
	# A render-only skirt closes the far LOD edge. Internal streamed tile
	# borders share vertex heights; the skirt is never used for collision.
	var skirts := SurfaceTool.new()
	skirts.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(divisions):
		_terrain_skirt(skirts,v[i],v[i+1],c[i],Vector3.FORWARD)
		_terrain_skirt(skirts,v[divisions*pitch+i],v[divisions*pitch+i+1],c[divisions*pitch+i],Vector3.BACK)
		_terrain_skirt(skirts,v[i*pitch],v[(i+1)*pitch],c[i*pitch],Vector3.LEFT)
		_terrain_skirt(skirts,v[i*pitch+divisions],v[(i+1)*pitch+divisions],c[i*pitch+divisions],Vector3.RIGHT)
	_add_mesh(root,skirts.commit(),_ground_material,false).name = "RochesterTerrainSkirt"
	return v


func _terrain_skirt(s: SurfaceTool, a: Vector3, b: Vector3, color: Color, normal: Vector3) -> void:
	s.set_color(color)
	_side_quad(s,a,b,a-Vector3.UP*14.0,b-Vector3.UP*14.0,normal)


func _make_far_ground(paced := false) -> void:
	_ground_cover = Image.create_empty(72,_north_tiles+24,false,Image.FORMAT_R8)
	_ground_cover.fill(Color.BLACK)
	_ground_cover_texture = ImageTexture.create_from_image(_ground_cover)
	var mat := ShaderMaterial.new()
	mat.shader = FarTerrain
	_distant_ground_material=mat
	mat.set_shader_parameter("occupied_tiles",_ground_cover_texture)
	mat.set_shader_parameter("tile_rows",float(_north_tiles+24))
	mat.set_shader_parameter("tile_north",float(_north_tiles))
	var root := Node3D.new()
	root.name = "RochesterDistantTerrain"
	root.position = Vector3(-DX, 0, -_north_tiles*TILE)
	add_child(root)
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var pitch := 145
	var last_row := (_north_tiles+24)*2
	var start_usec := Time.get_ticks_usec()
	for z in range(last_row+1):
		if paced and Time.get_ticks_usec()-start_usec > STREAM_SLICE_US:
			await get_tree().process_frame
			start_usec = Time.get_ticks_usec()
		for x in range(pitch):
			var p := Vector2(x,z)*128.0
			var wp := p-Vector2(DX,_north_tiles*TILE)
			var y := _genesee.submerged_terrain(wp,elevation_at(wp.x,wp.y))
			v.append(Vector3(p.x,y-6.0,p.y))
			n.append(Vector3.UP)
			colors.append(_terrain_color(y,wp))
			if x < 144 and z < last_row:
				var i := z*pitch+x
				indices.append_array(PackedInt32Array([i,i+1,i+pitch,i+1,i+pitch+1,i+pitch]))
	if paced:
		await get_tree().process_frame
	_park_visual_ground.prepare(_grade.sample,_park_far_dem)
	_park_visual_ground.append_into(v,n,colors,indices,Vector2(-DX,-_north_tiles*TILE),_terrain_color)
	_add_mesh(root,_array_mesh(v,n,colors,indices),mat,false)


func _park_far_dem(p:Vector2)->float:
	# Sample the very same 128 m triangles and -6 m offset at the pilot
	# boundary, so the new visual handoff cannot cut a wall into the horizon.
	var ix:=Vector2i((p/128.0).floor())
	var q:=Vector2(ix)*128.0
	var f:Vector2=(p-q)/128.0
	var a:=_genesee.submerged_terrain(q,elevation_at(q.x,q.y))-6.0
	var b:=_genesee.submerged_terrain(q+Vector2(128,0),elevation_at(q.x+128,q.y))-6.0
	var c:=_genesee.submerged_terrain(q+Vector2(0,128),elevation_at(q.x,q.y+128))-6.0
	var d:=_genesee.submerged_terrain(q+Vector2(128,128),elevation_at(q.x+128,q.y+128))-6.0
	return a+(b-a)*f.x+(c-a)*f.y if f.x+f.y<=1.0 else d+(c-d)*(1.0-f.x)+(b-d)*(1.0-f.y)


func _traffic_visual_support(at:Vector3,arc:Dictionary)->bool:
	# No albedo, lifted deck, or road-ready collision = no full car. A
	# validated at-grade distant surface alone may display the two cheap
	# visual instances. Simulation and hazard ownership never use this.
	return _distant_roads_ribbons>0 and _park_visual_ground.supports(at,arc)


func _prepare_distant_road_skin() -> void:
	_distant_road_job_sent=true
	var roads_snapshot: Dictionary=_roads # Final map geometry is immutable for this map instance.
	var north:=_north_tiles
	JobSystem.submit_streaming(func() -> Dictionary: return DistantRoadSkin.bake(roads_snapshot,north),
		_on_distant_road_skin,1.0e8)


func _on_distant_road_skin(result:Variant) -> void:
	if not is_inside_tree() or not is_instance_valid(_distant_ground_material) \
			or not result is Dictionary or result.is_empty():
		return
	var pixels:PackedByteArray=result.pixels
	if pixels.size()!=int(result.width)*int(result.height):
		return
	var image:=Image.create_from_data(int(result.width),int(result.height),false,Image.FORMAT_R8,pixels)
	_distant_ground_material.set_shader_parameter("distant_road_albedo",ImageTexture.create_from_image(image))
	_distant_ground_material.set_shader_parameter("distant_roads_ready",true)
	_distant_roads_ribbons=int(result.ribbons)


func _sync_ground_cover() -> void:
	if _ground_cover_dirty:
		_ground_cover_texture.update(_ground_cover)
		_ground_cover_dirty = false


func _sample_production_sections(row: Array, cut: Dictionary = {}) -> Array:
	return NetRoadSections.sample(row,_road_topology,_network_junctions,_deck_height,
		RoadSurfaceKit.row_stations(_road_stations,row),cut,true,_boot_data.horizontal_reference.row_spec(row))


# Shoulder earthworks are generated independently for neighbouring roads.
# Their XZ overlaps must not bury a fitted freeway or ramp's physical deck. Keep tile-build inputs local so Core edits are live.
func _curved_road_bank_keepouts(tile:Vector2i)->Array[Dictionary]:
	var masks:Array[Dictionary]=[]
	var relevant := Rect2(Vector2(tile)*TILE,Vector2.ONE*TILE).grow(12.0)
	for z:int in range(tile.y-1,tile.y+2):
		for x:int in range(tile.x-1,tile.x+2):
			var key:=_key(Vector2i(x,z))
			for row:Array in _roads.get(key,[]):
				# The protected taper and a fitted centerline are separate owners.
				# Clip banks against both, including the ramp's receiving carriageway.
				if _boot_data.horizontal_reference.row_spec(row).is_empty() and NetRoadSections.MotorwayFork.get_spec(row).is_empty():
					continue
				var frames:Array=_boot_data._sample_sections(row,{},false)
				for i:int in range(1,frames.size()):
					var first:=NetRoadSections.for_strip(frames[i-1],frames[i])
					var last:=NetRoadSections.for_strip(frames[i],frames[i-1])
					if maxf(first.level,last.level)<=0.10:
						var mask:=CurvedRoadBankClip.pavement_strip(first,last)
						if relevant.intersects(mask.bounds):
							masks.append(mask)
	return masks


func _make_roads(root: Node3D, rows: Array, origin: Vector2, patch: Dictionary, bank_sampler: RefCounted, paced: bool) -> void:
	var shift := Vector3(origin.x,0,origin.y)
	var asphalt := SurfaceTool.new()
	var fascia := SurfaceTool.new()
	asphalt.begin(Mesh.PRIMITIVE_TRIANGLES)
	fascia.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count := 0
	var cuts: Dictionary = patch.get("cuts", {})
	var patches: Array = _network_junctions.by_tile.get(_key(_tile_for(origin+Vector2.ONE)),[]).duplicate()
	if not patch.is_empty():
		root.set_meta("road_junction", JunctionPatch.ID)
		var outline: PackedVector3Array = patch.outline
		var lips := PackedVector3Array()
		for i in range(1,outline.size(),2):
			lips.append(outline[i])
			lips.append(outline[(i+1)%outline.size()])
		patches.append({"faces":patch.faces,"fascia":lips})
	for node: Dictionary in patches:
		if paced:
			await _yield_if_budget()
			if not is_instance_valid(root):
				return
		var faces: PackedVector3Array = node.faces
		for i in range(0,faces.size(),3):
			var a := faces[i]
			var b := faces[i+1]
			var c := faces[i+2]
			var normal := -(b-a).cross(c-a).normalized()
			for v: Vector3 in [a,b,c]:
				var at := Vector2(v.x,v.z)
				var city_base := _deck_height(at,0.0,"")
				asphalt.set_normal(NetRoadSections.street_shading_normal(at,0.0,"",_deck_height)
					if TerrainGrade.street_cut(at,0.0,"")>0.10 and absf(v.y-city_base)<0.85 else normal)
				asphalt.set_uv(at)
				asphalt.set_color(Color.WHITE)
				asphalt.set_uv2(Vector2.ZERO) # junction owns asphalt; no through lane paint
				asphalt.add_vertex(v-shift)
		var lips: PackedVector3Array = node.fascia
		for i in range(0,lips.size(),2):
			var a := lips[i]-shift
			var b := lips[i+1]-shift
			var outward := Vector3(b.z-a.z,0.0,a.x-b.x).normalized()
			var bottom := outward*0.45-Vector3.UP*0.38
			NetRoadSections._wall(fascia,a,b,a+bottom,b+bottom,outward)
		count+=1
	var banks := SurfaceTool.new()
	banks.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bank_keepouts:=_curved_road_bank_keepouts(_tile_for(origin+Vector2.ONE))
	var bank_emits := false
	var edge_runs: Array = []
	var curb_peer_frames: Dictionary = {}
	var short_footway_cache: Dictionary = {}
	var divider_sections: Dictionary = {}
	var bridge_sections: Dictionary = {}
	var parking:=_parking.begin_tile()
	for row_index in rows.size():
		if paced:
			await _yield_if_budget()
			if not is_instance_valid(root):
				return
		var row: Array = rows[row_index]
		var cut: Dictionary = cuts.get(row_index,{})
		var sections := _sample_production_sections(row,cut)
		if sections.size()<2:
			continue
		if HighwayDividers.needs_sections(row):
			divider_sections[row]=sections
		var measured_bands:Array=_vertical_alignment.repairs.surveyed_deck_bands(row)
		if BridgeFraming.needs_sections(row) or not measured_bands.is_empty():
			bridge_sections[row]=sections
		TurnMarkings.limit_stripes(row,sections,_road_topology)
		# Parking is fitted outside the unchanged travel cross-section.
		# Only the walk/bank edge moves; route, stripe and bridge consumers
		# continue to receive the approved through road.
		var parking_edge:Array=[]
		if cut.is_empty() and measured_bands.is_empty():
			parking_edge=parking.extend(row,sections,origin,bank_sampler.sample,_parking_site_blocked,_bridge_wet)
		var lot_pad:=str(row[7])=="Parking Lot" and not parking_edge.is_empty()
		var paint := RoadSurfaceKit.paint_code(row)
		var previous_fill: Array=[]
		var ribbon_walk:=RoadSurfaceKit.eligible_walk(row) and cut.is_empty() and not lot_pad
		var ribbon_banks:Array[bool]=[]
		for k in range(1,sections.size()):
			var old: Dictionary=NetRoadSections.for_strip(sections[k-1],sections[k])
			var fresh: Dictionary=NetRoadSections.for_strip(sections[k],sections[k-1])
			var raised := maxf(old.level,fresh.level)>0.1
			if not measured_bands.is_empty() and not raised:
				var a:=Vector2(row[0],row[1])
				var d:=Vector2(row[2],row[3])-a
				var mid:Vector3=old.mid.lerp(fresh.mid,.5)
				raised=_vertical_alignment.repairs.on_surveyed_deck(measured_bands,(Vector2(mid.x,mid.z)-a).dot(d)/d.length_squared())
			if not raised and str(row[7]) in _vertical_alignment.corridor.NAMES:
				var center: Vector3=old.mid.lerp(fresh.mid,0.5)
				raised=_vertical_alignment.corridor.structural_at(Vector2(center.x,center.z),row)
			if not raised and str(row[7])=="I-490":
				var mid: Vector3=fresh.mid
				raised=mid.y-elevation_at(mid.x,mid.z)>0.9
			NetRoadSections.emit_strip(asphalt,fascia,old,fresh,shift,paint,0.65 if raised else 0.38)
			var allow_bank:=not raised
			if allow_bank and row[7]=="S-104":
				allow_bank=not BridgeFraming.replaces_shoulder_bank(row,old.mid.lerp(fresh.mid,.5),bank_sampler.sample)
			if ribbon_walk:
				ribbon_banks.append(allow_bank)
			if not allow_bank or ribbon_walk or lot_pad:
				previous_fill.clear()
			else:
				# A fork mouth has a narrow *and* a wide section at the
				# same station. Never reuse the bank of the other half.
				if previous_fill.is_empty() or sections[k-1].has("fork_before_mouth"):
					previous_fill=[bank_sampler.edge_section(old.left,old.mid),bank_sampler.edge_section(old.right,old.mid)]
				var next_fill := [bank_sampler.edge_section(fresh.left,fresh.mid),bank_sampler.edge_section(fresh.right,fresh.mid)]
				for side_index in 2:
					bank_sampler.emit(banks,previous_fill[side_index],next_fill[side_index],shift)
				bank_emits=true
				previous_fill=next_fill
			count+=1
		if lot_pad:
			for i in range(1,parking_edge.size()):
				var a:Dictionary=parking_edge[i-1]
				var b:Dictionary=parking_edge[i]
				for rim in ["left","right"]:
					bank_sampler.emit(banks,bank_sampler.edge_section(a[rim],a.mid),
						bank_sampler.edge_section(b[rim],b.mid),shift)
			bank_emits=true
		if RoadSurfaceKit.eligible_walk(row) and not lot_pad:
			var walk_sections:=sections if parking_edge.is_empty() else parking_edge
			var linked_curbs:=NetworkWalks.resolve_fitted_seams(row,sections,_road_topology,_boot_data._sample_sections,curb_peer_frames) if parking_edge.is_empty() and cut.is_empty() else Vector2i.ZERO
			var junction_cuts: Dictionary=_network_junctions.endpoints.get(row,{})
			edge_runs.append({"row":row,"sections":walk_sections,"west_main":not cut.is_empty(),
				"opening_a":sections[0].opening_a,"opening_b":sections[-1].opening_b,
				"ordinary_curb_through_a":linked_curbs.x>0,"ordinary_curb_through_b":linked_curbs.y>0,
				"trimmed_a":sections[0].trimmed_a,"trimmed_b":sections[-1].trimmed_b,
				"banks":ribbon_banks if parking_edge.is_empty() else [],
				"corner_a":junction_cuts.get(true,{}).get("corners",{}),"corner_b":junction_cuts.get(false,{}).get("corners",{})})
			if parking_edge.is_empty() and cut.is_empty():
				edge_runs[-1]["short_axes"]=ShortFootwayAxes.for_run(row,sections,_road_topology,
					_boot_data._sample_sections,short_footway_cache,_signal_network.curb_crossings)
	if count==0:
		return
	asphalt.index()
	var pavement := _add_mesh(root,asphalt.commit(),_road_material,true,true)
	pavement.name="RochesterRoadDeck"
	pavement.set_meta("junctions",patches.size())
	TurnMarkings.mount(root,rows,cuts,_sample_production_sections,_road_topology)
	var bays:Dictionary=parking.finish()
	if not bays.is_empty():
		_add_mesh(root,bays.surface,_road_material,true,true).name="RochesterParkingApron"
		(root.get_child(-1) as StaticBody3D).add_to_group("rochester_parking_surface")
		_add_mesh(root,bays.paint,_parking_paint,false).name="RochesterParkingPaint"
		root.set_meta("parking_slots",bays.slots)
	if paced:
		await _yield_if_budget()
		if not is_instance_valid(root):
			return
	# Every emitted road or junction owns at least one exterior fascia.
	fascia.index()
	_add_mesh(root,fascia.commit(),_edge_material,false).name="RochesterDeckEdges"
	var tick := Callable(self,"_yield_if_budget") if paced else Callable()
	if not divider_sections.is_empty():
		var divider_info:=await _dividers.mount_tile(root,origin,divider_sections,_roads,_sample_production_sections,tick)
		if not is_instance_valid(root):
			return
		if not divider_info.is_empty():
			root.set_meta("highway_dividers",divider_info)
	if not bridge_sections.is_empty():
		var bridge_info:=await _bridge_framing.mount_tile(root,origin,bridge_sections,_roads,
			_sample_production_sections,bank_sampler.sample,_vertical_alignment.corridor.structural_at,_bridge_wet,tick,_vertical_alignment.repairs.surveyed_deck_bands,patches)
		if not is_instance_valid(root):
			return
		if not bridge_info.is_empty():
			root.set_meta("bridge_framing",bridge_info)
	if not edge_runs.is_empty() or not patches.is_empty():
		var added_walks := await _make_network_walks(root,edge_runs,origin,patches,banks,bank_sampler,paced)
		bank_emits = added_walks or bank_emits
	if bank_emits:
		if paced:
			await _yield_if_budget()
		if not is_instance_valid(root):
			return
		banks.index()
		var grade_join:=CurvedRoadBankClip.clear_compiled_pavement(banks.commit(),shift,bank_keepouts)
		if grade_join==null or grade_join.get_surface_count()==0:
			return
		_add_mesh(root,grade_join,_ground_material,true,false,true).name="RochesterGradeJoin"
		var bank_body := root.get_child(-1) as StaticBody3D
		bank_body.name="RochesterGradeTransition"


func _ensure_walkers() -> void:
	if not is_instance_valid(_ambient_walkers):
		_ambient_walkers=AmbientWalkers.new()
		_ambient_walkers.name="RochesterAmbientPedestrians"
		add_child(_ambient_walkers)
		_ambient_walkers.configure(_signal_network)


func _make_network_walks(root: Node3D, runs: Array, origin: Vector2, patches: Array,
		banks: SurfaceTool, sampler: RefCounted, paced: bool) -> bool:
	var tick := Callable(self,"_yield_if_budget") if paced else Callable()
	var result: Dictionary = await NetworkWalks.bake(runs,origin,patches,banks,sampler,tick,_signal_network.curb_crossings,_roads)
	if result.is_empty() or not is_instance_valid(root):
		return false
	if result.get("bank_only",false):
		return true
	_ensure_walkers()
	var walk_paths:Array=result.get("walk_paths",[])
	root.set_meta(&"rochester_building_walks",result.get("frontage_paths",walk_paths))
	_ambient_walkers.register_walks(root,walk_paths)
	_add_mesh(root,result.walk,_sidewalk_material,true).name = "RochesterNetworkSidewalk"
	var walk_body := root.get_child(-1) as StaticBody3D
	walk_body.name = "RochesterNetworkSidewalkCollider"
	walk_body.add_to_group("rochester_sidewalk_surface")
	var walk_shape := (walk_body.get_child(0) as CollisionShape3D).shape as ConcavePolygonShape3D
	walk_shape.backface_collision = false
	if paced:
		await _yield_if_budget()
	if not is_instance_valid(root):
		return false
	_add_mesh(root,result.curb,_curb_material,true,false,true).name = "RochesterNetworkCurb"
	var curb_body := root.get_child(-1) as StaticBody3D
	curb_body.name = "RochesterNetworkCurbCollider"
	curb_body.add_to_group("rochester_sidewalk_surface")
	if result.has("tactile"):
		if _tactile_material==null:
			_tactile_material=CurbRamps.material()
		var warnings:=_add_mesh(root,result.tactile,_tactile_material,false)
		warnings.name="RochesterDetectableWarnings"
		warnings.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return true


func _make_streetscape(root: Node3D, origin: Vector2) -> void:
	var shift := Vector3(origin.x,0,origin.y)
	var contacts := PackedVector3Array()
	for part in [
		["walks","RochesterSidewalk",_sidewalk_material,true],
		["curbs","RochesterCurbs",_curb_material,false],
		["shoulders","RochesterSidewalkGradeJoin",_ground_material,true],
		["crossings","RochesterCrosswalks",_material(Color(0.88,0.87,0.77)),false]
	]:
		var faces: PackedVector3Array = _west_main_streetscape[part[0]]
		if faces.is_empty():
			continue
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		for k in range(0,faces.size(),3):
			var arm := NetworkWalks.approach_for(_west_main_streetscape.arms,(faces[k]+faces[k+1]+faces[k+2])/3.0)
			for i in range(k,k+3):
				var vertex := faces[i]
				if part[0]=="shoulders":
					tool.set_normal(_grade.shading_normal(Vector2(vertex.x,vertex.z)))
				tool.set_uv(NetworkWalks.local_uv(arm,vertex))
				if part[0]=="shoulders":
					tool.set_color(_terrain_color(vertex.y,Vector2(vertex.x,vertex.z)))
				tool.add_vertex(vertex-shift)
				if part[3]:
					contacts.append(vertex-shift)
		if part[0]!="shoulders":
			tool.generate_normals()
		tool.index()
		_add_mesh(root,tool.commit(),part[2],false).name = part[1]
	var pads:Array=_west_main_streetscape.get("tactile",[])
	if not pads.is_empty():
		var tactile:=SurfaceTool.new()
		tactile.begin(Mesh.PRIMITIVE_TRIANGLES)
		for pad:Dictionary in pads:
			var q:PackedVector3Array=pad.quad
			NetworkWalks._quad(tactile,q[0]-shift,q[1]-shift,q[2]-shift,q[3]-shift,pad.from,pad.to,0.0,CurbRamps.PAD_DEPTH_M,Vector3.UP)
		tactile.index()
		if _tactile_material==null:
			_tactile_material=CurbRamps.material()
		var warnings:=_add_mesh(root,tactile.commit(),_tactile_material,false)
		warnings.name="RochesterWestMainDetectableWarnings"
		warnings.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for vertex: Vector3 in _west_main_streetscape.get("curb_grades",PackedVector3Array()):
		contacts.append(vertex-shift)
	if not contacts.is_empty():
		var body := StaticBody3D.new()
		body.name = "RochesterSidewalkCollider"
		body.add_to_group("rochester_ground_surface")
		body.add_to_group("rochester_sidewalk_surface")
		var shape := CollisionShape3D.new()
		var top := ConcavePolygonShape3D.new()
		top.set_faces(contacts)
		shape.shape = top
		body.add_child(shape)
		root.add_child(body)


func _deck_height(p: Vector2, level: float, route: String) -> float:
	return _vertical_alignment.height(p,route,_imported_deck_height(p,level,route),level)


func _imported_deck_height(p: Vector2, level: float, route: String) -> float:
	return BootData.imported_height(_heights,_waterfront,_grade,p,level,route)


func _side_quad(s: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3) -> void:
	s.set_normal(normal)
	for point: Vector3 in [a,b,c,c,b,d]:
		s.add_vertex(point)


func _array_mesh(v: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray, ix: PackedInt32Array) -> ArrayMesh:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = ix
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return result


func _add_mesh(root: Node3D, mesh: ArrayMesh, material: Material, collide: bool,
		is_road: bool = false, one_sided: bool = false) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(instance)
	if collide:
		var body := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		var terrain_shape := mesh.create_trimesh_shape()
		# Treat deck ribbons as top surfaces: an overlapping merge ramp cannot
		# catch a vehicle from underneath on the through carriageway.
		terrain_shape.backface_collision = not (is_road or one_sided)
		shape.shape = terrain_shape
		body.add_child(shape)
		root.add_child(body)
		if is_road:
			body.name = "RochesterRoadCollider"
			body.add_to_group("rochester_road_surface")
		else:
			body.add_to_group("rochester_ground_surface")
	return instance


func _reserve_rochester_landmark(center:Vector2,extent:Vector2)->bool:
	return _parking.reserves_parcel(center,extent) or _airport.reserves(center,extent) or center.distance_to(DOWNTOWN_SPAWN)<42.0 or BuildingPilot.reserved_for_pilot(center,extent) \
		or BuildingPilot.reserved_for_landmark(center,extent,_valid_landmarks) \
		or _high_falls.reserves(center,extent) \
		or (_terrace_trail!=null and _terrace_trail.reserves(center,extent))


func _parking_site_blocked(p:Vector2,extent:Vector2)->bool:
	return _airport.reserves(p,extent) or BuildingPilot.reserved_for_pilot(p,extent) \
		or BuildingPilot.reserved_for_landmark(p,extent,_valid_landmarks) or _high_falls.reserves(p,extent)


func _bridge_wet(p:Vector2)->bool:
	return _genesee.wet(p) or _waterfront.open_lake(p) or (not _genesee.ready and _pilot_river.contains(p))


func _block_building_entry_access(strip:PackedVector2Array,own:Vector2,road:Array)->bool:
	var bounds:=BuildingPilot._bounds(strip)
	return _rochester_building_water(strip) or _airport.reserves(bounds.get_center(),bounds.size*0.5) \
		or BuildingPilot.reserved_for_landmark(bounds.get_center(),bounds.size*0.5,_valid_landmarks) \
		or _building_pilot.blocks_building_access(strip,own) or _building_coverage.blocks_building_access(strip,own,road)


func _rochester_building_water(footprint:PackedVector2Array)->bool:
	if _pilot_river.overlaps(footprint) or _genesee.overlaps(footprint):
		return true
	for point:Vector2 in footprint:
		if _waterfront.open_lake(point):
			return true
	return false


func _make_city_blocks(root: Node3D, id: Vector2i, origin: Vector2) -> void:
	if (origin + Vector2(128,128)).distance_to(Vector2(350,-350)) > 1500.0:
		return
	var transforms: Array[Transform3D] = []
	var placed: Array[Rect2] = []
	# Candidates are inset 16 m, but a neighbor road (+ its shoulders) may
	# still reach a corner. Index nearby rows once per tile, not per candidate.
	var nearby: Array = []
	for x in range(-1,2):
		for z in range(-1,2):
			for row: Array in _roads.get(_key(id + Vector2i(x,z)), []):
				var a := Vector2(float(row[0]), float(row[1]))
				var b := Vector2(float(row[2]), float(row[3]))
				var radius := float(row[6]) + BuildingPilot.WALK_AND_BUFFER_M
				nearby.append([a, b, radius, Rect2(a.min(b),(b-a).abs()).grow(radius)])
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(id)
	for i in range(36):
		var p := Vector2(rng.randf_range(16,240), rng.randf_range(16,240))
		var world := p + origin
		var h := rng.randf_range(6, 31)
		var size := Vector3(rng.randf_range(8,21), h, rng.randf_range(8,21))
		var extent := Vector2(size.x, size.z) * 0.5
		var bounds := Rect2(world-extent,extent*2.0)
		if world.distance_to(DOWNTOWN_SPAWN) < 42.0:
			continue
		if _building_pilot.reserved_for_generated(world,extent) or _reserve_rochester_landmark(world,extent):
			continue
		if placed.any(func(other: Rect2) -> bool: return bounds.intersects(other,true)):
			continue
		var corners := BuildingPilot.corners(world, extent*2.0, 0.0)
		if _rochester_building_water(corners):
			continue
		var blocked := false
		for row: Array in nearby:
			if bounds.intersects(row[3],true) and BuildingPilot.overlaps_capsule(corners,row[0],row[1],row[2]):
				blocked = true
				break
		if blocked:
			continue
		placed.append(bounds)
		var high := elevation_at(world.x,world.y)
		var low := high
		for corner: Vector2 in corners:
			var y := elevation_at(corner.x,corner.y)
			high = maxf(high,y)
			low = minf(low,y)
		low -= 0.6
		size.y = high+h-low
		transforms.append(Transform3D(Basis.IDENTITY.scaled(size), Vector3(p.x,low+size.y*0.5,p.y)))
	if transforms.is_empty():
		return
	var mi := _city_massing.mount(transforms,id) as MeshInstance3D
	mi.add_to_group(ProfilerGroups.BUILDINGS)
	VideoSettings.apply_object_shadows_to(mi)
	var body := StaticBody3D.new()
	body.name = "RochesterLegacyBuildingCollider"
	body.collision_layer = 1
	body.collision_mask = 0
	body.add_to_group("rochester_legacy_building_surface")
	for i in transforms.size():
		var form := transforms[i]
		var shape := BoxShape3D.new()
		shape.size = form.basis.get_scale()
		var proxy := CollisionShape3D.new()
		proxy.position = form.origin
		proxy.shape = shape
		body.add_child(proxy)
	root.add_child(mi)
	root.add_child(body)


func _make_landmarks() -> void:
	for row: Array in _valid_landmarks:
		if row[2] == TimesSquare.TITLE:
			var center := TimesSquare.CENTER
			add_child(TimesSquare.build(elevation_at(center.x, center.y)))
			continue
		var p: Vector2 = row[0]
		var size: Vector3 = row[1]
		var center := Vector3(p.x,elevation_at(p.x,p.y)+size.y/2,p.y)
		var mi := Massing.landmark(size,center,StringName(row[2]))
		mi.add_to_group("rochester_window_landmark")
		mi.add_to_group(ProfilerGroups.BUILDINGS)
		VideoSettings.apply_object_shadows_to(mi)
		add_child(mi)


func _material(color: Color, vertex_color: bool = false) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.vertex_color_use_as_albedo = vertex_color
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 1.0
	return mat


func _make_vehicle(p: Vector2, motorcycle: bool) -> void:
	var ride := Vehicle.new()
	ride.world_map = self
	ride.motorcycle = motorcycle
	ride.name = "Motorcycle" if motorcycle else "Sedan"
	ride.position = Vector3(p.x, _deck_height(p, 0.0, "West Main Street") + 0.5, p.y)
	ride.rotation.y = get_default_camera_yaw()
	add_child(ride)
	_rides.append(ride)
