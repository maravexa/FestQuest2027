## Worker-owned Rochester boot data. No scene nodes, meshes, physics or RenderingServer
## access here. The job is published once; runtime takes exclusive ownership afterward.
extends RefCounted

const RoadRouter := preload("res://ff27/scripts/rochester/rochester_router.gd")
const MapView := preload("res://ff27/scripts/rochester/rochester_map_view.gd")
const PostedLimits := preload("res://ff27/scripts/rochester/rochester_posted_limits.gd")
const SpeedPolicy := preload("res://ff27/scripts/rochester/rochester_speed_policy.gd")
const RoadDocumentStore := preload("res://ff27/scripts/roads/road_graph_document_store.gd")
const JunctionPatch := preload("res://ff27/scripts/roads/rochester_west_main_junction.gd")
const Topology := preload("res://ff27/scripts/roads/rochester_road_topology.gd")
const Junctions := preload("res://ff27/scripts/roads/rochester_network_junctions.gd")
const VerticalAlignment := preload("res://ff27/scripts/rochester/rochester_vertical_alignment.gd")
const TerrainGrade := preload("res://ff27/scripts/rochester/rochester_terrain_grade.gd")
const RoadSurfaceKit := preload("res://ff27/scripts/roads/rochester_surface_kit.gd")
const HighwayLanes := preload("res://ff27/scripts/roads/rochester_highway_lanes.gd")
const MotorwayFork := preload("res://ff27/scripts/roads/rochester_motorway_fork.gd")
const MotorwayForkSeat := preload("res://ff27/scripts/roads/rochester_motorway_fork_seat.gd")
const HighFalls := preload("res://ff27/scripts/rochester/rochester_high_falls.gd")
const Genesee := preload("res://ff27/scripts/rochester/rochester_genesee.gd")
const Waterfront := preload("res://ff27/scripts/rochester/rochester_waterfront.gd")
const SignalNetwork := preload("res://ff27/scripts/roads/rochester_signal_network.gd")
const Bicycle := preload("res://ff27/scripts/roads/rochester_bicycle_markings.gd")
const DotAudit := preload("res://ff27/scripts/roads/rochester_dot_audit.gd")
const RoadSections := preload("res://ff27/scripts/roads/rochester_road_sections.gd")
const Parcels := preload("res://ff27/scripts/rochester/rochester_corridor_parcels.gd")
const BuildingCoverage := preload("res://ff27/scripts/rochester/rochester_building_coverage.gd")
const MunicipalRoads := preload("res://ff27/scripts/rochester/rochester_municipal_network.gd")
const GIS_PATH := "res://ff27/data/rochester/rochester.gis.gz"
const MAX_GIS_BYTES := 15 * 1024 * 1024
const STEP := 16.0
const TILE := 256.0
const DX := 9216.0
const DZ := 6144.0
const GRID_WIDTH := 1153
const GRID_HEIGHT := 769

var error := ""
var warning := ""
var base_sha256 := ""
var heights: PackedByteArray
var roads: Dictionary
var north_tiles := 24
var road_core_store: RefCounted
var west_main_patch: Dictionary
var waterfront := Waterfront.new()
var genesee := Genesee.new()
var high_falls := HighFalls.new()
var grade := TerrainGrade.new()
var vertical_alignment := VerticalAlignment.new()
var topology := Topology.new()
var junctions := Junctions.new()
var stations: Dictionary
var road_router := RoadRouter.new()
var posted_limits := PostedLimits.new()
var speed_policy := SpeedPolicy.new()
var building_coverage := BuildingCoverage.new()
var cartography_cache: Dictionary
var corridor_lots: Dictionary
var bicycle: RefCounted
var signal_layouts: Variant = null
var _trace_started_us := 0
var _trace_steps := {}


func prepare(proof_enabled: bool, supplied_store: RefCounted, terrain_density: int,
		landmarks: Array, record_bicycle_bake := false, reference_bicycle := false, reference_signals := false) -> RefCounted:
	if OS.get_environment("FQ_LOADING_TRACE")=="1":
		_trace_started_us=Time.get_ticks_usec()
	var packed := FileAccess.get_file_as_bytes(GIS_PATH)
	var raw := packed.decompress_dynamic(MAX_GIS_BYTES, FileAccess.COMPRESSION_GZIP)
	var data: Variant = JSON.parse_string(raw.get_string_from_utf8())
	if not data is Dictionary or int(data.get("format", 0)) != 1 or int(data.get("epsg", 0)) != 26918:
		error = "bundled USGS/NYS data pack missing or invalid."
		return self
	heights = Marshalls.base64_to_raw(data.heights)
	if heights.size() != GRID_WIDTH * GRID_HEIGHT * 2:
		error = "elevation grid dimensions do not match the map."
		return self
	roads = data.roads
	posted_limits.load_for_pack(packed)
	base_sha256 = FileAccess.get_sha256(GIS_PATH)
	speed_policy.load_for_pack(base_sha256)
	if waterfront.merge(base_sha256,roads):
		north_tiles=int(Waterfront.NORTH/TILE)
	if not waterfront.complete or not MunicipalRoads.merge(roads,base_sha256):
		error="Municipal street network is missing or does not match its GIS sources."
		return self
	# Pont de Rennes is a walkable bridge. Filter its frozen source car rows
	# before live lane/grade/route indexing, without changing the data source hash.
	for tile_key: String in roads:
		var road_rows: Array=roads[tile_key]
		roads[tile_key]=road_rows.filter(func(row: Array)->bool: return not high_falls.replaces_road(row))
	HighwayLanes.apply(roads)
	MotorwayFork.apply(roads)
	genesee.load_pack(high_falls.crest_z_at)
	_trace_step("unpack_and_sources")

	grade.prepare_cut_transitions(roads)
	vertical_alignment.prepare(roads,_imported_height)
	_trace_step("vertical_alignment")
	if proof_enabled:
		road_core_store = supplied_store if supplied_store != null else RoadDocumentStore.new("fq_rochester",base_sha256)
		var document: Dictionary = road_core_store.load_core()
		if not document.ok:
			warning = "using imported roads. "+str(document.message)
		var tile: Vector2i = JunctionPatch.TILE
		west_main_patch = JunctionPatch.prepare(roads.get("%d,%d" % [tile.x,tile.y],[]),_deck_height,document)
	topology.build(roads)
	junctions.build(roads,topology,_deck_height,JunctionPatch.CENTER if not west_main_patch.is_empty() else Vector2.INF)
	stations = RoadSurfaceKit.stations_for(roads)
	_trace_step("topology_and_stations")
	grade.configure_detail(terrain_density,base_sha256,genesee.submerged_terrain)
	grade.motorway_fork_seat=MotorwayForkSeat.new()
	grade.motorway_fork_seat.build(roads,_sample_sections)
	grade.build(roads,_elevation,_deck_height,true,vertical_alignment)
	_trace_step("terrain_grade")
	var manifest: Dictionary = vertical_alignment.pilot_manifest()
	if not manifest.is_empty():
		corridor_lots = Parcels.compile(manifest,base_sha256,roads,_sample_sections,
			junctions.by_tile,landmarks,grade.sample)
	if not road_router.build(roads,_deck_height,20.0):
		error="Rochester road graph exceeded routing limits or had no valid edges."
		return self
	_trace_step("parcels_and_route")
	building_coverage.prepare(roads,false) # render templates are created only on the scene thread
	_trace_step("building_coverage")
	cartography_cache = MapView.create_cache(roads)
	_trace_step("cartography")
	# The reference benchmark leaves bicycle work to the old paced scene
	# fallback. Normal runs consume the worker's validated result.
	if not reference_bicycle:
		# Mesh-free and independent of signal paint clearance: bicycle geometry
		# uses the same surveyed cross sections, but no lighting normals.
		bicycle = Bicycle.new()
		var bike_sections := func(row: Array, cut: Dictionary) -> Array:
			return _sample_sections(row,cut,false)
		bicycle.prepare_static(roads,bike_sections,{
			"tile_key":"%d,%d"%[JunctionPatch.TILE.x,JunctionPatch.TILE.y],
			"cuts":west_main_patch.get("cuts",{})},record_bicycle_bake)
		_trace_step("bicycle")
	if not reference_signals:
		var signal_sections := func(row:Array,cut:Dictionary)->Array:
			return _sample_sections(row,cut,false)
		signal_layouts=SignalNetwork.prepare_layouts(junctions,signal_sections,base_sha256)
		_trace_step("signal_layouts")
	if _trace_started_us!=0:
		print("FQ_LOADING data_prepare_ms ",_trace_steps,
			" bicycle_baked_tiles=",bicycle.baked_tiles if bicycle!=null else 0,
			" bicycle_rebuilt_tiles=",bicycle.rebuilt_tiles if bicycle!=null else 0)
	return self


func _trace_step(stage: String) -> void:
	if _trace_started_us==0:
		return
	var now:=Time.get_ticks_usec()
	_trace_steps[stage]=float(now-_trace_started_us)*0.001
	_trace_started_us=now


## Runs on a worker after the first Dev-map query, not during normal startup.
## Use the same sections as runtime, including the persisted West Main mouth cuts.
func audit_road_geometry() -> Dictionary:
	var authored_cuts: Dictionary = {}
	var tile: Vector2i = JunctionPatch.TILE
	var rows: Array = roads.get("%d,%d" % [tile.x,tile.y],[])
	var cuts: Dictionary = west_main_patch.get("cuts",{})
	for row_i: int in cuts:
		if row_i>=0 and row_i<rows.size():
			authored_cuts[rows[row_i]]=cuts[row_i]
	var sections := func(row: Array) -> Array:
		return _sample_sections(row,authored_cuts.get(row,{}),false)
	return DotAudit.scan(roads,sections,topology)


func _sample_sections(row: Array, cut: Dictionary={}, with_shading: bool=true) -> Array:
	return RoadSections.sample(row,topology,junctions,_deck_height,RoadSurfaceKit.row_stations(stations,row),cut,with_shading)


func _elevation(x: float, z: float) -> float:
	return dem_height(heights,waterfront,x,z)


func _imported_height(p: Vector2, level: float, route: String) -> float:
	return imported_height(heights,waterfront,grade,p,level,route)


func _deck_height(p: Vector2, level: float, route: String) -> float:
	return vertical_alignment.height(p,route,_imported_height(p,level,route),level)


static func dem_height(samples: PackedByteArray, north: RefCounted, x: float, z: float) -> float:
	if north.complete and z < -DZ:
		return north.elevation_at(x,z)
	if samples.is_empty():
		return 0.0
	var gx := clampf((x + DX) / STEP, 0.0, GRID_WIDTH - 1.001)
	var gz := clampf((z + DZ) / STEP, 0.0, GRID_HEIGHT - 1.001)
	var ix := floori(gx)
	var iz := floori(gz)
	var i := (iz * GRID_WIDTH + ix) * 2
	var a := lerpf(samples.decode_s16(i),samples.decode_s16(i+2),gx-ix)
	var j := i + GRID_WIDTH * 2
	var b := lerpf(samples.decode_s16(j),samples.decode_s16(j+2),gx-ix)
	return lerpf(a,b,gz-iz)*0.1


static func imported_height(samples: PackedByteArray, north: RefCounted, terrain: RefCounted,
		p: Vector2, level: float, route: String) -> float:
	var surface: float = north.elevation_at(p.x,p.y,true) if north.complete and p.y < -DZ else dem_height(samples,north,p.x,p.y)
	var h := surface + 0.25 - float(terrain.cut_at(p,level,route))
	if route == "I-490" and p.x > 110 and p.x < 470 and p.y > 70 and p.y < 400:
		# Authored bridge-deck approximation through the river, not survey.
		h = lerpf(h,maxf(h,155.0),smoothstep(110.0,180.0,p.x)*(1.0-smoothstep(405.0,470.0,p.x)))
	return h + clampf(level,0.0,3.0)*4.0
