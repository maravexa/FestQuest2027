## Worker-owned Rochester boot data. No scene nodes, meshes, physics or RenderingServer
## access here. The job is published once; runtime takes exclusive ownership afterward.
extends RefCounted

const RoadRouter := preload("res://ff27/scripts/rochester/rochester_router.gd")
const MapView := preload("res://ff27/scripts/rochester/rochester_map_view.gd")
const PostedLimits := preload("res://ff27/scripts/rochester/rochester_posted_limits.gd")
const SpeedPolicy := preload("res://ff27/scripts/rochester/rochester_speed_policy.gd")
const RoadDocumentStore := preload("res://ff27/scripts/roads/road_graph_document_store.gd")
const JunctionPatch := preload("res://ff27/scripts/roads/rochester_west_main_junction.gd")
const Horizontal = preload("res://ff27/scripts/roads/road_horizontal_reference.gd")
const HORIZONTAL_PACK := "res://ff27/data/rochester/rochester-i490-horizontal-pilot.json.gz"
const Topology := preload("res://ff27/scripts/roads/rochester_road_topology.gd")
const OrdinaryEdgeFit := preload("res://ff27/scripts/roads/rochester_short_edge_fit.gd")
const Junctions := preload("res://ff27/scripts/roads/rochester_network_junctions.gd")
const VerticalAlignment := preload("res://ff27/scripts/rochester/rochester_vertical_alignment.gd")
const PavementEnvelope := preload("res://ff27/scripts/rochester/rochester_pavement_envelope.gd")
const TerraceTrail := preload("res://ff27/scripts/rochester/rochester_terrace_trail.gd")
const TerrainGrade := preload("res://ff27/scripts/rochester/rochester_terrain_grade.gd")
const CookedGround := preload("res://ff27/scripts/rochester/rochester_cooked_ground.gd")
const ParkingParcel := preload("res://ff27/scripts/rochester/rochester_parking_parcel.gd")
const RoadSurfaceKit := preload("res://ff27/scripts/roads/rochester_surface_kit.gd")
const HighwayLanes := preload("res://ff27/scripts/roads/rochester_highway_lanes.gd")
const MotorwayFork := preload("res://ff27/scripts/roads/rochester_motorway_fork.gd")
const Crossovers := preload("res://ff27/scripts/roads/rochester_restricted_crossovers.gd")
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
var terrace_trail := TerraceTrail.new()
var vertical_alignment := VerticalAlignment.new()
var topology: RefCounted
var junctions: RefCounted
var stations: Dictionary
var road_router := RoadRouter.new()
var posted_limits := PostedLimits.new()
var speed_policy := SpeedPolicy.new()
var building_coverage := BuildingCoverage.new()
var cartography_cache: Dictionary
var landmark_sites: Dictionary
var _site_cuts: Dictionary = {}
var _site_junctions: Dictionary = {}
var _editor_parcel_grids: Dictionary = {}
var corridor_lots: Dictionary
var bicycle: RefCounted
var signal_layouts: Variant = null
var cooked_ground: Dictionary = {}
var parking_parcel := ParkingParcel.new()
var network_parallel := false
var _trace_started_us := 0
var _trace_steps := {}


# This metadata is the only worker state the loader may read before delivery.
# The helper thread never writes it; parallel work is reflected at its join.
enum PrepPhase { SOURCES, ALIGNMENT, TERRAIN_AND_JUNCTIONS, ROUTES, CITY_INDEX, NETWORK_JOIN, LANDMARKS }
var _prep_phase: PrepPhase = PrepPhase.SOURCES
var _prep_phase_lock := Mutex.new()


func worker_phase() -> PrepPhase:
	_prep_phase_lock.lock()
	var phase := _prep_phase
	_prep_phase_lock.unlock()
	return phase


func _set_worker_phase(phase: PrepPhase) -> void:
	_prep_phase_lock.lock()
	_prep_phase = phase
	_prep_phase_lock.unlock()


var horizontal_reference := Horizontal.new()
var restricted_crossovers:Array[Dictionary]=[]


func prepare(proof_enabled: bool, supplied_store: RefCounted, terrain_density: int,
		landmarks: Array, record_bicycle_bake := false, reference_bicycle := false, reference_signals := false, force_serial := false) -> RefCounted:
	var boot_started_us:=Time.get_ticks_usec()
	if OS.get_environment("FQ_LOADING_TRACE")=="1":
		_trace_started_us=boot_started_us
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
	restricted_crossovers=Crossovers.extract(roads,base_sha256)
	HighwayLanes.apply(roads)
	MotorwayFork.apply(roads)
	_load_horizontal_reference()
	genesee.load_pack(high_falls.crest_z_at)
	_trace_step("unpack_and_sources")

	_set_worker_phase(PrepPhase.ALIGNMENT)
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
	# Source rows, survey profiles and cut protection are now immutable.
	# The helper owns road-mesh topology, marking tables and the seat index;
	# this job owns terrain guards/buckets, route and unrelated lookup tables.
	# Only post-join parcel generation may read both result sets.
	_set_worker_phase(PrepPhase.TERRAIN_AND_JUNCTIONS)
	var network_job:=Thread.new()
	var assemble:=_compile_network.bind(reference_bicycle,reference_signals,record_bicycle_bake)
	network_parallel = (not force_serial and not _reference_serial_fixture()
		and not OS.has_feature("web") and OS.get_processor_count()>=4
		and network_job.start(assemble)==OK)
	var result:Variant
	if not network_parallel:
		result=assemble.call()
		if _trace_started_us!=0:
			_trace_started_us=Time.get_ticks_usec()
	grade.configure_detail(terrain_density,base_sha256,genesee.submerged_terrain)
	var envelope:=PavementEnvelope.new()
	if envelope.load_tier(clampi(terrain_density,0,2),base_sha256):
		grade.pavement_envelope=envelope
	else:
		push_warning("Rochester: pavement ground clearance pack unavailable for this map/tier; Dev audit remains active.")
	grade.build(roads,_elevation,_deck_height,true,vertical_alignment)
	if terrace_trail.configure():
		grade.terrace_trail=terrace_trail
	_trace_step("terrain_grade")
	_set_worker_phase(PrepPhase.ROUTES)
	var route_ok:bool=road_router.build(roads,_deck_height,20.0,horizontal_reference)
	_trace_step("route")
	_set_worker_phase(PrepPhase.CITY_INDEX)
	if route_ok:
		building_coverage.prepare(roads,false) # render templates stay on the scene thread
		_trace_step("building_coverage")
		cartography_cache = MapView.create_cache(roads)
		_trace_step("cartography")
	_set_worker_phase(PrepPhase.NETWORK_JOIN)
	if network_parallel:
		result=network_job.wait_to_finish()
	_trace_step("network_join_wait")
	if not route_ok:
		error="Rochester road graph exceeded routing limits or had no valid edges."
		return self
	if not result is Dictionary or not result.has("topology") or not result.has("junctions"):
		error="Rochester could not compile its road topology."
		return self
	topology=result.topology
	junctions=result.junctions
	stations=result.stations
	terrace_trail.fit_bridge_approach(roads,_sample_sections)
	grade.motorway_fork_seat=result.seat
	if grade.pavement_envelope!=null and not str(west_main_patch.get("applied_revision","")).is_empty():
		_extend_authored_clearance()
	if parking_parcel.prepare(roads,_sample_sections):
		grade.parking_parcel=parking_parcel
		grade.begin_patch()
	if not _reference_uncooked_ground():
		var source_key := CookedGround.source_key(terrain_density,proof_enabled,str(west_main_patch.get("applied_revision","")))
		cooked_ground=CookedGround.read_pack(terrain_density,source_key)
	_trace_step("ground_pack")
	bicycle=result.bicycle
	signal_layouts=result.signal_layouts
	# Fixed skyline authoring must pass the same civic/parcel envelopes as
	# procedural lots before navigation, massing or collisions see it.
	_set_worker_phase(PrepPhase.LANDMARKS)
	_site_cuts.clear()
	_editor_parcel_grids.clear()
	_site_junctions=junctions.by_tile.duplicate()
	if not west_main_patch.is_empty():
		var west:=JunctionPatch.TILE
		var key:="%d,%d"%[west.x,west.y]
		var west_rows:Array=roads.get(key,[])
		for idx:int in west_main_patch.get("cuts",{}):
			if idx>=0 and idx<west_rows.size():
				_site_cuts[west_rows[idx]]=west_main_patch.cuts[idx]
		var patches:Array=_site_junctions.get(key,[]).duplicate()
		patches.append(west_main_patch)
		_site_junctions[key]=patches
	landmark_sites=Parcels.compile_fixed_sites(landmarks,roads,_site_sections,_site_junctions,grade.sample,_site_wet)
	var manifest: Dictionary = vertical_alignment.pilot_manifest()
	if not manifest.is_empty():
		corridor_lots = Parcels.compile(manifest,base_sha256,roads,_sample_sections,
			junctions.by_tile,landmark_sites.accepted,grade.sample)
	_trace_step("parcels")
	if _trace_started_us!=0:
		_trace_steps.merge(result.timing)
		print("FQ_LOADING data_prepare_ms ",_trace_steps," data_wall_ms=",float(Time.get_ticks_usec()-boot_started_us)*0.001,
			" network_build=", "parallel" if network_parallel else "serial",
			" bicycle_baked_tiles=",bicycle.baked_tiles if bicycle!=null else 0,
			" bicycle_rebuilt_tiles=",bicycle.rebuilt_tiles if bicycle!=null else 0)
	return self


static func _reference_uncooked_ground() -> bool:
	var root:=OS.get_environment("FQ_CONTRACT_USER_ROOT")
	return (not root.is_empty() and OS.get_user_data_dir().begins_with(root+"/")
		and OS.get_environment("FQ_ROCHESTER_REFERENCE_UNCOOKED")=="1")


static func _reference_serial_fixture() -> bool:
	var root:=OS.get_environment("FQ_CONTRACT_USER_ROOT")
	return (not root.is_empty() and OS.get_user_data_dir().begins_with(root+"/")
		and OS.get_environment("FQ_LOADING_REFERENCE_NETWORK_SERIAL")=="1")


## One joined helper, no SceneTree/RID access or shared writes. RoadSections
## uses only frozen DEM, profile and cut data in _deck_height. The terrain job
## concurrently builds caches that cut_at and elevation never touch.
func _compile_network(reference_bicycle:bool,reference_signals:bool,record_bicycle_bake:bool)->Dictionary:
	var timing:Dictionary={}
	var t:=Time.get_ticks_usec()
	var topo:=Topology.new()
	var cuts:=Junctions.new()
	topo.build(roads)
	cuts.build(roads,topo,_deck_height,JunctionPatch.CENTER if not west_main_patch.is_empty() else Vector2.INF)
	var station_index:=RoadSurfaceKit.stations_for(roads)
	timing.topology_and_stations=float(Time.get_ticks_usec()-t)*0.001
	var sections := func(row:Array,cut:Dictionary={},shading:bool=true)->Array:
		return RoadSections.sample(row,topo,cuts,_deck_height,RoadSurfaceKit.row_stations(station_index,row),cut,shading,horizontal_reference.row_spec(row))
	var fit := OrdinaryEdgeFit.new()
	var civic_tile := "%d,%d" % [JunctionPatch.TILE.x, JunctionPatch.TILE.y]
	var civic_rows: Array = roads.get(civic_tile, [])
	var civic_cuts: Dictionary = west_main_patch.get("cuts", {})
	var protected: Dictionary = {}
	for index: int in civic_cuts:
		if index >= 0 and index < civic_rows.size():
			protected[JSON.stringify(civic_rows[index].slice(0, 10))] = true
	var reserved := func(row: Array, tile: String) -> bool:
		return not MotorwayFork.get_spec(row).is_empty() or not horizontal_reference.row_spec(row).is_empty() \
			or (tile == civic_tile and protected.has(JSON.stringify(row.slice(0, 10))))
	if fit.load_bound(roads, sections, reserved):
		topo.ordinary_edge_fit = fit
		print("FQ_ORDINARY_EDGE_FIT rows=", fit.count)
	else:
		print("FQ_ORDINARY_EDGE_FIT native fallback: ", fit.error)
	Crossovers.compile(restricted_crossovers,cuts.by_tile,sections)
	t=Time.get_ticks_usec()
	var seat:=MotorwayForkSeat.new()
	seat.build(roads,sections)
	timing.motorway_fork_seat=float(Time.get_ticks_usec()-t)*0.001
	var paint_sections:=func(row:Array,cut:Dictionary)->Array:
		return sections.call(row,cut,false)
	var bake:RefCounted
	var layouts:Variant
	if not reference_bicycle:
		t=Time.get_ticks_usec()
		bake=Bicycle.new()
		bake.prepare_static(roads,paint_sections,{
			"tile_key":"%d,%d"%[JunctionPatch.TILE.x,JunctionPatch.TILE.y],
			"cuts":west_main_patch.get("cuts",{})},record_bicycle_bake)
		timing.bicycle=float(Time.get_ticks_usec()-t)*0.001
	if not reference_signals:
		t=Time.get_ticks_usec()
		layouts=SignalNetwork.prepare_layouts(cuts,paint_sections,base_sha256)
		timing.signal_layouts=float(Time.get_ticks_usec()-t)*0.001
	return {"topology":topo,"junctions":cuts,"stations":station_index,"seat":seat,
		"bicycle":bake,"signal_layouts":layouts,"timing":timing}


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
	var separate:=grade.independent_sampler()
	return DotAudit.scan(roads,sections,topology,separate.triangle_height,separate.begin_patch,landmark_sites.get("issues",[]))


func _site_sections(row:Array)->Array:
	return _sample_sections(row,_site_cuts.get(row,{}),false)


func _site_wet(poly:PackedVector2Array)->bool:
	if genesee.overlaps(poly):
		return true
	for p in poly:
		if waterfront.open_lake(p):
			return true
	return false


## On-demand editor check. Rebuilding these lazily avoids baking a second
## whole-city parcel index at startup. A big prop can span several tiles.
func authored_placement_blocker(poly:PackedVector2Array,low:float,high:float)->String:
	var bounds:=Parcels._bounds(poly)
	var start:=Vector2i((bounds.position/TILE).floor())
	var finish:=Vector2i((bounds.end/TILE).floor())
	for x in range(start.x,finish.x+1):
		for z in range(start.y,finish.y+1):
			var tile:=Vector2i(x,z)
			if not _editor_parcel_grids.has(tile):
				if _editor_parcel_grids.size()>=12:
					_editor_parcel_grids.erase(_editor_parcel_grids.keys()[0])
				_editor_parcel_grids[tile]=Parcels._envelope(roads,_site_sections,_site_junctions,
					Rect2(Vector2(tile)*TILE,Vector2.ONE*TILE).grow(64.0),false).index
			var veto:=Parcels.site_conflict(poly,low,high,_editor_parcel_grids[tile],landmark_sites.occupied,_site_wet)
			if not veto.is_empty():
				return str(veto.label)
	return ""



func _load_horizontal_reference() -> void:
	horizontal_reference=Horizontal.new()
	if not FileAccess.file_exists(HORIZONTAL_PACK):
		return
	var packed:=FileAccess.get_file_as_bytes(HORIZONTAL_PACK)
	if packed.is_empty() or packed.size()>4*1024*1024:
		return
	var bytes:=packed.decompress_dynamic(24*1024*1024,FileAccess.COMPRESSION_GZIP)
	var doc:Variant=JSON.parse_string(bytes.get_string_from_utf8())
	if not doc is Dictionary or doc.get("source_pack_sha256")!={"rochester.gis.gz":base_sha256}:
		return
	if horizontal_reference.replace(doc,roads):
		print("FQ_HORIZONTAL_PILOT bound=",horizontal_reference.count)


func _sample_sections(row: Array, cut: Dictionary={}, with_shading: bool=true) -> Array:
	return RoadSections.sample(row,topology,junctions,_deck_height,RoadSurfaceKit.row_stations(stations,row),cut,with_shading,horizontal_reference.row_spec(row))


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
	var surface: float = north.imported_road_surface(p,route) if north.complete and p.y < -DZ else dem_height(samples,north,p.x,p.y)
	var h := surface + 0.25 - float(terrain.cut_at(p,level,route))
	if route == "I-490" and p.x > 110 and p.x < 470 and p.y > 70 and p.y < 400:
		# Authored bridge-deck approximation through the river, not survey.
		h = lerpf(h,maxf(h,155.0),smoothstep(110.0,180.0,p.x)*(1.0-smoothstep(405.0,470.0,p.x)))
	return h + clampf(north.imported_deck_level(p,level,route) if north.complete else level,0.0,3.0)*4.0

## The imported city uses baked clearance. Only changed Core arms and their
## owned intersection need any triangle processing at startup.
func _extend_authored_clearance()->void:
	var tile:Vector2i=JunctionPatch.TILE
	var rows:Array=roads.get("%d,%d"%[tile.x,tile.y],[])
	var faces:PackedVector3Array=west_main_patch.faces.duplicate()
	for i:int in west_main_patch.cuts:
		var f:=_sample_sections(rows[i],west_main_patch.cuts[i],false)
		for k:int in range(1,f.size()):
			var a:=RoadSections.for_strip(f[k-1],f[k]);var b:=RoadSections.for_strip(f[k],f[k-1])
			faces.append_array(PackedVector3Array([a.left,a.mid,b.left,a.mid,b.mid,b.left,a.mid,a.right,b.mid,a.right,b.right,b.mid]))
	for k:int in range(0,faces.size(),3):
		grade.pavement_envelope.add_authored_face(faces[k],faces[k+1],faces[k+2],grade.divisions_at)
