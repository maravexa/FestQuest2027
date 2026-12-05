## Offline street furniture; sparse visual cells and one shared shadowless light pool.
extends Node3D

const Breakaway := preload("res://ff27/scripts/roads/rochester_breakaway_props.gd")
const IntersectionLighting := preload("res://ff27/scripts/roads/rochester_intersection_lighting.gd")
const GroundSampler := preload("res://ff27/scripts/roads/rochester_shoulder_banks.gd")
const PavementAtlas := preload("res://ff27/scripts/roads/rochester_pavement_light_atlas.gd")
const FixtureMesh := preload("res://ff27/scripts/roads/rochester_roadside_mesh.gd")
const Civic := preload("res://ff27/scripts/roads/rochester_civic_roadside_data.gd")
const StreetBlades := preload("res://ff27/scripts/roads/rochester_street_blades.gd")
const PilotWalk := preload("res://ff27/scripts/roads/rochester_streetscape.gd")
const WATERFRONT_PACK := "res://ff27/data/rochester/rochester-waterfront.gis.gz"
const CURB_FIXTURES := "res://ff27/data/rochester/rochester-curb-fixtures.json"
const DETAIL_M := 85.0
const CITY_RANGE_M := 16.0
const CITY_ANGLE_DEG := 58.0
const CITY_ENERGY := 24.0

const BRIDGE_PATH := [
	Vector2(5185.21, 1189.05), Vector2(5243.26, 1209.82),
	Vector2(5310.01, 1233.86), Vector2(5321.70, 1238.06)
]
const WEST_MAIN_PATH := [
	Vector2(-143.43, -268.78), Vector2(-88.06, -285.06), Vector2(-61.94, -292.81)
]
const LAMP_SPACING_M := 23.0
const POLE_HEIGHT_M := 6.0
const OUTREACH_M := 3.45
const SPOT_RANGE_M := 7.7
const SPOT_ANGLE_DEG := 34.0
# Stronger pools without enlarging the cone or increasing the light budget.
const SPOT_ENERGY := 12.0
const LIGHT_BUDGET := 3
const LIGHT_DISTANCE_M := 96.0
const VISUAL_DISTANCE_M := 200.0
const CELL_M := 64.0
const REFRESH_SEC := 0.15
const DOWNTOWN_SIGN := Vector2(-95.8,-274.5)
const MAX_SIGN_LIGHTS := 12
const MAX_LIVE_SIGNS := 12
const CIVIC_SLICE_USEC := 4200
const FOOT_RAYS_PER_TICK := 14
const DAMAGE_ATLAS_DELAY_S := 4.0

var _civic_setup_ms := 0.0
var _civic_peak_slice_ms := 0.0
var _city_ready := false
var _intersection_report: Dictionary = {}
var _foot_jobs: Array[Dictionary]=[]
var _night_fill: Node
var _night_fill_preview := -1.0
var _cycle: DayNightCycle
var _night := false
var _elapsed := 0.0
var _spots: Array[SpotLight3D] = []
var _assignments: Array[int] = []
var _fixtures: Array[Dictionary] = []
var _fixture_cells: Dictionary = {}
var _cell_ids: Dictionary = {}
var _sign_cells: Dictionary = {}
var _live_signs: Dictionary = {}
var _broken_signs: Dictionary = {}
var _broken_lamps: Dictionary = {}
var _damage_atlas_wait := -1.0
var _mast_shape: CylinderShape3D
var _short_shape: CylinderShape3D
var _speed_post_shape: CylinderShape3D
var _outreach_shape: BoxShape3D
var _high: Array[ArrayMesh] = []
var _low: Array[ArrayMesh] = []
var _lamp_material: StandardMaterial3D


func _ready() -> void:
	# Child _ready runs before the streamed map parent is initialized.
	call_deferred("_start")


func _start() -> void:
	var map := get_parent()
	if not is_instance_valid(map) or not map.has_method("is_content_ready"):
		return
	if not map.is_content_ready():
		# The paced boot yields before the map is ready. A one-time await
		# preserves both that path and immediate/raw editor boots.
		if not map.has_signal(&"initial_content_ready"):
			return
		await Signal(map,&"initial_content_ready")
		if not is_instance_valid(map) or not is_inside_tree() or not map.is_content_ready():
			return
	_build_path(map, BRIDGE_PATH, 1.0, "I-490", 4.8)
	_build_path(map, WEST_MAIN_PATH, 0.0, "West Main Street", 6.5)
	_load_curb_fixtures(map)
	if not map._west_main_patch.is_empty():
		_add_name_site(map,[DOWNTOWN_SIGN.x,DOWNTOWN_SIGN.y,"W Main St",0.285,"S Fitzhugh St",0.285+PI/2],true,"WestMainFitzhughStreetSign")
	if _fixtures.is_empty():
		return
	_build_visuals()
	for i in LIGHT_BUDGET:
		var light := SpotLight3D.new()
		light.name = "RoadSpot%d" % i
		light.rotation_degrees.x = -90.0
		light.spot_range = SPOT_RANGE_M
		light.spot_angle = SPOT_ANGLE_DEG
		light.spot_attenuation = 1.20
		light.spot_angle_attenuation = 1.1
		light.light_energy = SPOT_ENERGY
		light.light_color = PavementAtlas.TINT
		light.shadow_enabled = false
		light.hide()
		add_child(light)
		_spots.append(light)
		_assignments.append(-1)
	_night_fill=PavementAtlas.new()
	_night_fill.name="RochesterPavementLightAtlas"
	add_child(_night_fill)
	_elapsed = REFRESH_SEC
	_link_clock()
	# Ship the authored arrival fixtures immediately. The larger real-data
	# mount pass uses short frame slices, then expands just the affected cells.
	var first_city:=_fixtures.size()
	var completed:bool=await _load_civic_detail(map)
	if not completed or not is_inside_tree() or not is_instance_valid(map):
		return
	var changed:=_index_fixtures(first_city)
	var first_junction:=_fixtures.size()
	var physical:=GroundSampler.new()
	physical.initialize(Vector2i(1000000,1000000),1,PackedVector3Array(),map._grade)
	_intersection_report=await IntersectionLighting.new().build(map,self,physical,first_junction)
	if not is_inside_tree() or not is_instance_valid(map):
		return
	for i in range(first_junction,_fixtures.size()):
		changed[_fixtures[i].cell]=true
	for cell:Vector2i in changed:
		if _fixture_cells.has(cell):
			var group:Node3D=_fixture_cells[cell]
			group.hide()
			(group.get_child(2) as StaticBody3D).collision_layer=0
			group.queue_free()
			_fixture_cells.erase(cell)
	_city_ready=true
	_rebuild_damage_atlas(false)
	_elapsed=REFRESH_SEC


func _build_path(map: Node3D, path: Array, level: float, street: String, offset: float) -> void:
	var traversed := 0.0
	# Offset the pattern so the production overpass lies in a light footprint.
	var station := 17.0
	for i in range(1, path.size()):
		var a: Vector2 = path[i - 1]
		var b: Vector2 = path[i]
		var length := a.distance_to(b)
		var across := (b - a).normalized().orthogonal()
		while station < traversed + length:
			var p := a.lerp(b, (station - traversed)/length)
			var deck_y: float = map._deck_height(p, level, street)
			var target := Vector3(p.x, deck_y, p.y)
			if map.street_at(target) == street:
				var outward := Vector3(across.x, 0, across.y)
				var base := target + outward*offset
				if level<0.1: base=PilotWalk.clear_fixture(map._west_main_streetscape,base)
				var head := base + Vector3.UP*POLE_HEIGHT_M - outward*OUTREACH_M
				var cell := Vector2i(floori(base.x/CELL_M), floori(base.z/CELL_M))
				_fixtures.append({"base": base, "head": head, "outward": outward, "cell": cell, "street": street, "elevated": level > 0.1, "level":level})
			station += LAMP_SPACING_M
		traversed += length


func _load_curb_fixtures(map: Node3D) -> void:
	var file := FileAccess.open(CURB_FIXTURES,FileAccess.READ)
	if file == null or file.get_length() > 200000:
		return
	var records: Variant = JSON.parse_string(file.get_as_text())
	if not records is Dictionary or records.get("format") != 1 or records.get("source_sha256") != FileAccess.get_sha256(map.GIS_PATH):
		return
	for row: Array in records.fixtures:
		var base := Vector3(row[0],0,row[1])
		base.y = map._grade.sample(Vector2(base.x,base.z))
		var outward := Vector3(row[2],0,row[3]).normalized()
		var head := base + Vector3.UP*POLE_HEIGHT_M - outward*OUTREACH_M
		var cell := Vector2i(floori(base.x/CELL_M),floori(base.z/CELL_M))
		_fixtures.append({"base":base,"head":head,"outward":outward,"cell":cell,"street":row[4],"elevated":false})

	var count := 0
	for row: Array in records.get("street_names",[]):
		# Preserve the existing pole network. Select only a sparse subset of
		# real named corners as extra combo fixtures; retain the others as posts.
		var p := Vector2(row[0],row[1])
		var nearby := _fixtures.any(func(f:Dictionary)->bool:
			return p.distance_squared_to(Vector2(f.base.x,f.base.z)) < 15.0*15.0)
		var use_light := count < MAX_SIGN_LIGHTS-1 and not nearby
		count += int(use_light)
		_add_name_site(map,row,use_light)


func _load_civic_detail(map:Node3D)->bool:
	if FileAccess.get_sha256(map.GIS_PATH)!=Civic.PACK_SHA256:
		return true
	var frame_tree:=get_tree()
	var slice_started:=Time.get_ticks_usec()
	var coast_matches:bool=map._waterfront.complete and FileAccess.get_sha256(WATERFRONT_PACK)==Civic.WATERFRONT_SHA256
	# Sample the same triangles as streamed ground, not the unsampled DEM.
	# With a sentinel tile the sampler computes each real tile's vertices
	# from the identical terrain-grade vertex API; no tile must be resident.
	var physical:=GroundSampler.new()
	physical.initialize(Vector2i(1000000,1000000),1,PackedVector3Array(),map._grade)
	for row: Array in Civic.CITY_LIGHTS:
		if Time.get_ticks_usec()-slice_started>CIVIC_SLICE_USEC:
			_note_civic_slice(slice_started)
			await frame_tree.process_frame
			if not is_inside_tree() or not is_instance_valid(map):
				return false
			slice_started=Time.get_ticks_usec()
		if not coast_matches and int(row[6])!=0:
			continue
		var p:=Vector2(row[0],row[1])
		if map._pilot_river.contains(p) or map._waterfront.open_lake(p):
			continue
		var outward:=Vector3(row[2],0,row[3]).normalized()
		var base:=Vector3(p.x,physical.sample(p),p.y)
		var cell:=Vector2i(floori(p.x/CELL_M),floori(p.y/CELL_M))
		_fixtures.append({"base":base,"head":base+Vector3.UP*POLE_HEIGHT_M-outward*OUTREACH_M,
			"outward":outward,"cell":cell,"street":row[4],"elevated":false,
			"city_id":row[5],"road_id":row[7],"waterfront":bool(row[6]),"support_verified":bool(row[8])})
	for row: Array in Civic.NAME_SIGNS:
		if Time.get_ticks_usec()-slice_started>CIVIC_SLICE_USEC:
			_note_civic_slice(slice_started)
			await frame_tree.process_frame
			if not is_inside_tree() or not is_instance_valid(map):
				return false
			slice_started=Time.get_ticks_usec()
		if not coast_matches and int(row[8])!=0:
			continue
		var p:=Vector2(row[0],row[1])
		if not map._pilot_river.contains(p) and not map._waterfront.open_lake(p):
			_add_name_site(map,row,false,"",physical.sample(p))
	for row: Array in Civic.POSTED_SIGNS:
		var p:=Vector2(row[0],row[1])
		var level: float=row[6]
		# A sign is supported by its matched inside shoulder, never the lower
		# riverbank or crossing roadway. Skip if the pinned MPH fact changed.
		if map._posted_limits.mph_for(row[5])!=int(row[3]):
			continue
		var base_y: float=map._deck_height(p,level,row[4])
		var cell:=Vector2i(floori(p.x/CELL_M),floori(p.y/CELL_M))
		var entries: Array=_sign_cells.get_or_add(cell,[])
		entries.append({"p":p,"base":Vector3(p.x,base_y,p.y),"row":row,
			"lamp_mount":false,"name":"PostedMph_%s"%row[5],"posted":true})
	_note_civic_slice(slice_started)
	return true


func _note_civic_slice(started:int)->void:
	var span:=float(Time.get_ticks_usec()-started)/1000.0
	_civic_setup_ms+=span
	_civic_peak_slice_ms=maxf(_civic_peak_slice_ms,span)


func _add_name_site(map: Node3D,row: Array,on_lamp: bool,node_name: String = "",physical_y:float=NAN) -> void:
	var p := Vector2(row[0],row[1])
	var cell := Vector2i(floori(p.x/CELL_M),floori(p.y/CELL_M))
	var out := Vector3(sin(row[3]),0,cos(row[3]))
	if node_name != "":
		# The authored corner is on the north sidewalk; light points inward.
		out = -out
	var ground:float=physical_y if is_finite(physical_y) else map._grade.sample(p)
	var base := Vector3(p.x,ground+(0.01 if is_finite(physical_y) else 0.10),p.y)
	if on_lamp:
		base=PilotWalk.clear_fixture(map._west_main_streetscape,base)
		p=Vector2(base.x,base.z)
		cell=Vector2i(floori(p.x/CELL_M),floori(p.y/CELL_M))
	var entries: Array = _sign_cells.get_or_add(cell,[])
	entries.append({"p":p,"base":base,"row":row,"lamp_mount":on_lamp,"name":node_name})
	if on_lamp:
		entries.back()["fixture_id"] = _fixtures.size()
		_fixtures.append({"base":base,"head":base+Vector3.UP*POLE_HEIGHT_M-out*OUTREACH_M,
			"outward":out,"cell":cell,"street":"Street-name junction","elevated":false,"name_mount":true})


func _update_name_signs(origin: Vector2i, pos: Vector2) -> void:
	var choices: Array[Dictionary]=[]
	for x in range(-2,3):
		for z in range(-2,3):
			var cell := origin+Vector2i(x,z)
			for entry: Dictionary in _sign_cells.get(cell,[]):
				if _broken_signs.has(str(entry.p)) or _broken_lamps.has(str(entry.get("fixture_id",-1))):
					continue
				var p: Vector2 = entry.p
				var active:=_live_signs.has(p)
				# Visibility hysteresis and a hard radius and instance cap.
				var distance:=p.distance_squared_to(pos)
				if distance>(105.0*105.0 if active else 92.0*92.0):
					continue
				var priority:=0 if bool(entry.get("posted",false)) or str(entry.name)!="" else 1
				choices.append({"entry":entry,"d":distance*(0.85 if active else 1.0),"priority":priority})
	choices.sort_custom(func(a:Dictionary,b:Dictionary)->bool:
		if a.priority!=b.priority:
			return a.priority<b.priority
		if not is_equal_approx(a.d,b.d):
			return a.d<b.d
		return a.entry.p<b.entry.p)
	var keep := {}
	for i in mini(MAX_LIVE_SIGNS,choices.size()):
		var entry:Dictionary=choices[i].entry
		var p:Vector2=entry.p
		keep[p]=true
		if _live_signs.has(p):
			continue
		var row: Array=entry.row
		var mounting:bool=entry.lamp_mount
		var posted:bool=entry.get("posted",false)
		var signpost:Node3D
		if posted:
			signpost=StreetBlades.make_speed_post(int(row[3]),float(row[2]))
		else:
			signpost=StreetBlades.make_post([[row[2],4.02,row[3],-1.0],[row[4],3.57,row[5],-1.0]],mounting)
			if row.size()>=9:
				signpost.set_meta("city_name_ids",[int(row[6]),int(row[7])])
				signpost.set_meta("mount_provenance",&"modeled_at_real_junction")
		if entry.name!="":
			signpost.name=entry.name
		signpost.set_meta("lamp_mount",mounting)
		signpost.position=entry.base
		add_child(signpost)
		_live_signs[p]=signpost
		if not mounting:
			var body := _pole_body()
			var visuals := signpost.get_children()
			signpost.add_child(body)
			var pole := _attach_collider(body,Vector3.ZERO,_speed_post_shape if posted else _short_shape)
			var fixture := body.own_fixture(pole,Transform3D.IDENTITY,_broken_signs,str(p),Breakaway.SIGN)
			for piece: Node3D in visuals:
				Breakaway.register_detached(fixture,piece)
			if not posted and row.size()>=9:
				_foot_jobs.append({"sign":signpost,"entry":entry,"body":body,"tries":22})
	for p: Vector2 in _live_signs.keys():
		if not keep.has(p):
			_live_signs[p].hide()
			_live_signs[p].queue_free()
			_live_signs.erase(p)


func _build_visuals() -> void:
	_lamp_material = StandardMaterial3D.new()
	_lamp_material.albedo_color = Color(0.88, 0.86, 0.75)
	_lamp_material.emission = Color(1.0, 0.85, 0.60)
	_lamp_material.emission_energy_multiplier = 2.3
	_high = FixtureMesh.prototype(POLE_HEIGHT_M,OUTREACH_M,false,_lamp_material)
	_low = FixtureMesh.prototype(POLE_HEIGHT_M,OUTREACH_M,true,_lamp_material)
	_mast_shape = _pole_shape(0.14,4.9)
	_short_shape = _pole_shape(0.06,3.42)
	_speed_post_shape = _pole_shape(0.047,2.45)
	_outreach_shape = BoxShape3D.new()
	_outreach_shape.size = Vector3(0.22,0.30,OUTREACH_M)
	_index_fixtures(0)


func _index_fixtures(start:int)->Dictionary:
	var changed:Dictionary={}
	for i in range(start,_fixtures.size()):
		var cell:Vector2i=_fixtures[i].cell
		var ids:Array=_cell_ids.get_or_add(cell,[])
		ids.append(i)
		changed[cell]=true
	return changed


func _mount_cell(cell: Vector2i, detail: bool) -> Node3D:
	var group := Node3D.new()
	var center := Vector3(cell.x*CELL_M,0,cell.y*CELL_M)
	group.name = "Fixtures_%d_%d" % [cell.x,cell.y]
	group.position = center
	group.set_meta("detail",detail)
	add_child(group)
	_fixture_cells[cell] = group
	for surface in 2:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _high[surface] if detail else _low[surface]
		mm.instance_count = _cell_ids[cell].size()
		for i in mm.instance_count:
			var item: Dictionary = _fixtures[_cell_ids[cell][i]]
			# Basis.looking_at maps -Z into the street, +Z to back of curb.
			var orientation := Basis.looking_at(-Vector3(item.outward))
			mm.set_instance_transform(i,Transform3D(orientation,Vector3(item.base)-center))
		var batch := MultiMeshInstance3D.new()
		batch.multimesh = mm
		batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		group.add_child(batch)
	var collision := _pole_body()
	group.add_child(collision)
	var ids:Array=_cell_ids[cell]
	for i in ids.size():
		var id:int=ids[i]
		var p:Vector3=_fixtures[id].base-center
		var item: Dictionary = _fixtures[id]
		var pole := _attach_collider(collision,p,_mast_shape)
		var form := Transform3D(Basis.looking_at(-Vector3(item.outward)),p)
		var fixture := collision.own_fixture(pole,form,_broken_lamps,str(id),Breakaway.LIGHT,_on_lamp_break.bind(id))
		fixture.fall_shapes.append({"shape":_outreach_shape,
			"form":Transform3D(Basis.IDENTITY,Vector3(0.0,POLE_HEIGHT_M-0.42,-OUTREACH_M*0.5))})
		for j in 2:
			Breakaway.register_batched(fixture,group.get_child(j),i,form,j==1)
		if not pole.disabled and (_fixtures[id].has("city_id") or _fixtures[id].has("junction")):
			_foot_jobs.append({"id":id,"idx":i,"cell":group,"body":collision,"tries":22})
	return group


func _physics_process(_delta:float)->void:
	if _foot_jobs.is_empty():
		return
	var map:=get_parent()
	if not is_instance_valid(map):
		_foot_jobs.clear()
		return
	var space:=get_world_3d().direct_space_state
	for _index in mini(_foot_jobs.size(),FOOT_RAYS_PER_TICK):
		var job:Dictionary=_foot_jobs.pop_front()
		# Jobs survive a visual cell being retired or rebuilt. Validate the
		# raw Variant before projecting the previously freed Object's type.
		if not is_instance_valid(job.get("body")):
			continue
		var body:Breakaway=job.body
		var source:Dictionary
		var at:Vector3
		if not body.is_inside_tree() or body.collision_layer==0:
			continue
		if job.has("sign"):
			if not is_instance_valid(job.sign) or not job.sign.visible:
				continue
			source=job.entry
		else:
			if not is_instance_valid(job.cell) or not job.cell.visible:
				continue
			if _broken_lamps.has(str(job.id)):
				continue
			source=_fixtures[job.id]
		at=source.base
		var tile:Vector2i=map._tile_for(Vector2(at.x,at.z))
		var fit_ready:bool=map._loaded.has(tile)
		if not fit_ready:
			_retry_foot(job)
			continue
		var ray:=PhysicsRayQueryParameters3D.create(at+Vector3.UP*0.78,at-Vector3.UP*0.68,1,[body.get_rid()])
		var hit:=space.intersect_ray(ray)
		if hit.is_empty():
			_retry_foot(job)
			continue
		var support:Node=hit.collider
		if not (support.is_in_group("rochester_ground_surface") or support.is_in_group("rochester_sidewalk_surface")):
			continue
		var fit_y:float=hit.position.y
		var lift:=fit_y-at.y
		if absf(lift)<=0.006:
			continue
		source.base=Vector3(at.x,fit_y,at.z)
		if job.has("sign"):
			job.sign.position.y=fit_y
			continue
		var local_y:float=fit_y-float(job.cell.position.y)
		var idx:int=job.idx
		var flag:CollisionShape3D=body.get_child(idx)
		flag.position.y=local_y+0.5*_mast_shape.height
		var center:Vector3=job.cell.position
		var basis:=Basis.looking_at(-Vector3(source.outward))
		body.update_fixture_transform(flag,Transform3D(basis,Vector3(source.base)-center))
		var head:Vector3=source.head
		head.y+=lift
		source.head=head
		var real_slot:=_assignments.find(job.id)
		if real_slot>=0:
			_spots[real_slot].position=head


func _retry_foot(job:Dictionary)->void:
	job.tries=int(job.tries)-1
	if job.tries>0:
		_foot_jobs.append(job)


func _pole_shape(radius: float,height: float) -> CylinderShape3D:
	var shape := CylinderShape3D.new()
	shape.radius=radius
	shape.height=height
	return shape


func _pole_body() -> Breakaway:
	var body := Breakaway.new()
	body.name = "StreetPoleCollision"
	body.collision_layer = 1
	body.collision_mask = 0
	body.add_to_group("rochester_street_pole")
	return body


func _attach_collider(body: StaticBody3D,base: Vector3,shape: CylinderShape3D) -> CollisionShape3D:
	var p:=CollisionShape3D.new()
	p.shape=shape
	p.position=base+Vector3.UP*(0.5*shape.height)
	body.add_child(p)
	return p


func _on_lamp_break(id: int) -> void:
	var spot := _assignments.find(id)
	if spot >= 0:
		_assignments[spot] = -1
		_spots[spot].hide()
	_elapsed = REFRESH_SEC
	if _damage_atlas_wait<0.0:
		_damage_atlas_wait=DAMAGE_ATLAS_DELAY_S


func _rebuild_damage_atlas(keep_previous: bool) -> void:
	_damage_atlas_wait=-1.0
	var map := get_parent()
	if not _city_ready or not is_instance_valid(map) or not is_instance_valid(_night_fill):
		return
	if _broken_lamps.is_empty():
		_night_fill.prepare(_fixtures,map,keep_previous)
		return
	var intact: Array[Dictionary] = []
	for i in _fixtures.size():
		if not _broken_lamps.has(str(i)):
			intact.append(_fixtures[i])
	_night_fill.prepare(intact,map,keep_previous)


func _link_clock() -> void:
	if is_instance_valid(_cycle):
		return
	_cycle = get_tree().get_first_node_in_group("day_night") as DayNightCycle
	if not is_instance_valid(_cycle):
		return
	_cycle.phase_changed.connect(_on_phase)
	_on_phase(_cycle._get_phase_name())


func _on_phase(phase: String) -> void:
	_night = phase == "night"
	_lamp_material.emission_enabled = _night
	if not _night:
		_disable_spots()
	_update_pavement()
	_elapsed = REFRESH_SEC


func _process(delta: float) -> void:
	if _fixtures.is_empty():
		return
	if _damage_atlas_wait>=0.0:
		_damage_atlas_wait-=delta
		if _damage_atlas_wait<=0.0:
			_rebuild_damage_atlas(true)
	_elapsed += delta
	if _elapsed < REFRESH_SEC:
		return
	_elapsed = 0.0
	_link_clock()
	var camera := get_viewport().get_camera_3d()
	if not is_instance_valid(camera):
		_disable_spots()
		return
	_refresh(camera.global_position)
	_update_pavement()


func _refresh(world_observer: Vector3) -> void:
	var observer := to_local(world_observer)
	var pos2 := Vector2(observer.x,observer.z)
	var origin := Vector2i(floori(pos2.x/CELL_M),floori(pos2.y/CELL_M))
	_update_name_signs(origin,pos2)
	var active := {}
	var candidates: Array[Dictionary] = []
	# Query a bounded local neighborhood. Never scan all resident/city fixtures.
	var radius := ceili(VISUAL_DISTANCE_M/CELL_M)+1
	for x in range(-radius,radius+1):
		for z in range(-radius,radius+1):
			var cell := origin+Vector2i(x,z)
			if not _cell_ids.has(cell):
				continue
			var dist := (Vector2(cell)*CELL_M+Vector2.ONE*CELL_M*0.5).distance_to(pos2)
			if dist > VISUAL_DISTANCE_M:
				continue
			var group: Node3D = _fixture_cells.get(cell)
			var detail := dist < DETAIL_M
			if group == null:
				group = _mount_cell(cell,detail)
			elif detail != bool(group.get_meta("detail")) and absf(dist-DETAIL_M) > 8.0:
				group.set_meta("detail",detail)
				for surface in 2:
					group.get_child(surface).multimesh.mesh = _high[surface] if detail else _low[surface]
			active[cell] = true
			if _night:
				for i: int in _cell_ids[cell]:
					if _broken_lamps.has(str(i)):
						continue
					var d := observer.distance_squared_to(_fixtures[i].head)
					if d <= LIGHT_DISTANCE_M*LIGHT_DISTANCE_M:
						candidates.append({"id":i,"d":d*0.90 if _assignments.has(i) else d})
	for cell: Vector2i in _fixture_cells.keys():
		if not active.has(cell):
			_fixture_cells[cell].hide()
			_fixture_cells[cell].queue_free()
			_fixture_cells.erase(cell)
	if not _night:
		return
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.d < b.d if not is_equal_approx(a.d, b.d) else a.id < b.id)
	var desired: Array[int] = []
	for i in mini(candidates.size(), LIGHT_BUDGET):
		desired.append(candidates[i].id)
	for i in _assignments.size():
		if not desired.has(_assignments[i]):
			_assignments[i] = -1
			_spots[i].hide()
	for id in desired:
		if _assignments.has(id):
			continue
		var slot := _assignments.find(-1)
		_assignments[slot] = id
		var bridge: bool = _fixtures[id].elevated
		_spots[slot].spot_range = SPOT_RANGE_M if bridge else CITY_RANGE_M
		_spots[slot].spot_angle = SPOT_ANGLE_DEG if bridge else CITY_ANGLE_DEG
		_spots[slot].light_energy = SPOT_ENERGY if bridge else CITY_ENERGY
		_spots[slot].position = _fixtures[id].head
		_spots[slot].show()


func _update_pavement() -> void:
	if not is_instance_valid(_night_fill):
		return
	var blend:=0.0
	if is_instance_valid(_cycle):
		var sun:=_cycle.rochester_solar_elevation()
		blend=(1.0-smoothstep(-7.0,-0.6,sun)) if is_finite(sun) else float(_night)
	# Getter supplied by the graphics policy; same field on every quality
	# level, only the far fade distance differs.
	var quality:=int(VideoSettings.call("rochester_rendering")) if VideoSettings.has_method("rochester_rendering") else 1
	var reach:float=[300.0,420.0,620.0][clampi(quality,0,2)]
	_night_fill.update_state(_night_fill_preview if _night_fill_preview>=0.0 else blend,
		reach,_assignments,_fixtures)


func _disable_spots() -> void:
	for i in _spots.size():
		_spots[i].hide()
		_assignments[i] = -1
