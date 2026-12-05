## Ordinary menus, Rochester production tiles, real E entry/exit, road physics
## and parking owner teardown/reload. The fixture only moves the player into
## range of an existing occupied bay; it does not fabricate a vehicle or stall.
extends "res://tools/verify_festquest_rochester.gd"

const PackedParking := preload("res://ff27/scripts/rochester/rochester_parking.gd")
const RoadSurface := preload("res://ff27/scripts/rochester/rochester_ride_surface.gd")
var _capture_enabled:=false


func _exercise() -> void:
	Engine.max_physics_steps_per_frame=1
	_capture_enabled=OS.get_environment("FQ_CAPTURE_PARKING")=="1" and DisplayServer.get_name()!="headless"
	var tree:=get_tree()
	var boot:=Time.get_ticks_msec()
	tree.current_scene=null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var shell:=tree.current_scene
	var router:=shell.get_node("MapRouter") as MapRouter
	while router.current_map_id!=&"fq_rochester" or router._transitioning or shell.get_node("OverworldController")._booting:
		if Time.get_ticks_msec()-boot>135000:
			_check("normal menu and loading veil reach Rochester",false)
			tree.quit(1)
			return
		await tree.process_frame
	var city:Node3D=MapContext.instance.active_map
	var player:CharacterBody3D=MapContext.instance.player
	var parking:Node3D=city.get_node_or_null("RochesterParking")
	_check("real map mounts the parking component",parking!=null)
	if not is_instance_valid(parking):
		tree.quit(1)
		return
	var p0:=player.global_position
	# Nearby immutable LOD assets load after the playable map, not under
	# the loading veil. Give them a bounded wall-time rather than forcing load.
	var deadline:=Time.get_ticks_msec()+10000
	while parking._batches.is_empty() and Time.get_ticks_msec()<deadline:
		await tree.process_frame
	var coverage:Dictionary=parking.snapshot()
	print("FQ_PARKING_LIVE ",coverage," pack=",parking.source.get("report",{}))
	_check("ordinary downtown chunks contain painted street and lot space, occupied and empty",
		int(coverage.street)>2 and int(coverage.lot)>8 and int(coverage.street_occupied)>0 and int(coverage.lot_occupied)>1
		and int(coverage.street_occupied)<int(coverage.street) and int(coverage.lot_occupied)<int(coverage.lot))
	if coverage.street_occupied==0 or coverage.lot_occupied==0:
		tree.quit(1)
		return
	var both_sides:=true
	for side:int in [-1,1]:
		var counts:=Vector2i.ZERO
		var rolls:Dictionary={}
		for i in 24:
			var id:="437632159@-21673,-13791,-18678,-3013/%d/1/7160/%d"%[side,i]
			var traits:=PackedParking.slot_traits(id)
			rolls[traits.x]=true
			if traits.x<PackedParking.OCCUPANCY_BYTES:counts.x+=1
			else:counts.y+=1
		print("FQ_PARKING_SEQUENTIAL_ROLLS side=",side," occupied/empty=",counts," distinct=",rolls.size())
		both_sides=both_sides and counts.x>4 and counts.y>4 and rolls.size()>18
	_check("stable pseudorandom occupancy decorrelates consecutive IDs and opposite lot sides",both_sides)
	var real_counts:={"1":Vector2i.ZERO,"-1":Vector2i.ZERO}
	for id:String in parking._slots:
		if not id.begins_with("437632159@"):
			continue
		var side:=id.get_slice("/",1)
		if bool(parking._slots[id].spawn):real_counts[side].x+=1
		else:real_counts[side].y+=1
	print("FQ_PARKING_DOWNTOWN_MIX ",real_counts)
	_check("both sides of the actual downtown lot contain occupied and empty stalls",
		real_counts["1"].x>0 and real_counts["1"].y>0 and real_counts["-1"].x>0 and real_counts["-1"].y>0)
	var anchor:Array=parking._slots.keys()
	var collisions:=0
	var no_missing_paint:=true
	for id:String in anchor:
		var slot:Dictionary=parking._slots[id]
		var p:Vector3=slot.position
		if not city.ready_for_motion(p):
			continue
		var q:=PhysicsRayQueryParameters3D.create(p+Vector3.UP*.6,p-Vector3.UP*.75,1)
		var hit:=city.get_world_3d().direct_space_state.intersect_ray(q)
		# The visual contact hull can be above the asphalt. A second ray
		# ignores it so road/terrain surface actually gets sampled.
		if not hit.is_empty() and hit.collider.is_in_group("rochester_parked_vehicle"):
			q.exclude=[hit.rid]
			hit=city.get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty() and hit.collider.is_in_group("rochester_parking_surface"):
			collisions+=1
		var tile:Node3D=instance_from_id(int(slot.owner))
		no_missing_paint=no_missing_paint and tile!=null and tile.has_node("RochesterParkingPaint")
	var group_total:=0
	for node:Node in tree.get_nodes_in_group("rochester_parking_surface"):
		if city.is_ancestor_of(node):group_total+=1
	_check("every nearby tile with bays has painted geometry plus separate real drivable asphalt",
		no_missing_paint and group_total>0 and collisions==anchor.size())
	print("FQ_PARKING_SURFACES ",collisions,"/",anchor.size()," tiles=",group_total)
	_check("parked asset LOD and collision counts stay within separate caps",
		not parking._batches.is_empty() and int(coverage.near_meshes)<=PackedParking.MAX_NEAR
		and int(coverage.far_meshes)<=PackedParking.MAX_FAR and int(coverage.collision_pool)<=PackedParking.MAX_CONTACT)

	_check("Spring Street benchmark parcel compiled as a separate grading recipe",parking.parcel!=null and parking.parcel.ready)
	if parking.parcel==null or not parking.parcel.ready:
		tree.quit(1)
		return
	_verify_parcel_sections(city,parking,player)
	if _capture_enabled:
		await _capture_overview(city,parking,p0,&"street")
		await _capture_parcel(city,parking)
		if OS.get_environment("FQ_PARKING_PHOTOS_ONLY")=="1":
			# Don't shut the rendering server down from frame_post_draw.
			await tree.process_frame
			await tree.process_frame
			tree.quit(0 if _fail==0 else 1)
			return
	var street:=await _enter_and_drive(city,parking,player,p0,&"street")
	if not street.is_empty():
		await _revisit(city,parking,player,street)
	var lot:=await _enter_and_drive(city,parking,player,p0,&"lot")
	if not lot.is_empty():
		await _revisit(city,parking,player,lot)
	await _drive_parcel_aisles(city,parking,player)
	tree.quit(0 if _fail==0 else 1)


## Sample the exact physical plane, including both sides of the former
## road/apron seam, at the two cross aisles and throughout the stalls.
func _verify_parcel_sections(city:Node3D,parking:Node3D,player:CharacterBody3D) -> void:
	var layout:RefCounted=parking.parcel
	var spaces:=0
	for s:Dictionary in parking._slots.values():
		if bool(s.get("parcel",false)):
			spaces+=1
	var zone:Node3D=city._loaded.get(Vector2i(-1,-1))
	_check("one geometric parcel preserves all 39 source stall identities and its raised median",
		spaces==39 and zone!=null and zone.has_node("SpringLotMedian/SpringLotMedianCollider"))
	var maximum:=0.0
	var probes:=0
	var wrong:=0
	var outside:=0
	var plot:Array[Vector2]=[]
	for s in range(26,105,2):
		var band:Vector2=layout.cut(float(s))
		if not band.is_finite():
			continue
		for j in 11:
			var v:=lerpf(band.x+.3,band.y-.3,float(j)/10.0)
			plot.append(Vector2(float(s),v))
	for s:float in [32.0,45.0,57.0,72.0,86.0,96.0,102.0]:
		for v:float in [-4.40,-4.26,-4.18,-4.04,0.0,4.04,4.18,4.26,4.4]:
			var band:Vector2=layout.cut(s)
			if band.is_finite() and v>band.x+.07 and v<band.y-.07:
				plot.append(Vector2(s,v))
	var island:=PackedVector2Array(layout.ISLAND)
	for local:Vector2 in plot:
		var point:Vector3=layout.place(local.x,local.y)
		probes+=1
		var hit:=_lot_surface(city,point,player)
		if hit.is_empty():
			wrong+=1
			continue
		var on_island:=Geometry2D.is_point_in_polygon(local,island)
		if on_island != hit.collider.is_in_group("rochester_parking_island"):
			wrong+=1
			continue
		var correction:=float(layout.ISLAND_RISE_M) if on_island else 0.0
		maximum=maxf(maximum,absf(float(hit.position.y)-point.y-correction))
		if not on_island and not hit.collider.is_in_group("rochester_road_surface"):
			outside+=1
	print("FQ_PARCEL_SEAMS ray_probes=",probes," bad=",wrong," non_pavement=",outside,
		" max_fit_m=",maximum," grade=",layout.longitudinal_slope," cross_fall=",layout.CROSS_FALL)
	_check("continuous swept pavement matches its designed grade and median across hundreds of probes",
		probes>390 and wrong==0 and outside==0 and maximum<.009)
	var s:Vector2=layout.WALK_ARRIVAL
	var p:Vector3=layout.place(s.x,s.y)
	var land:=_lot_surface(city,p,player)
	var clear:=false
	if not land.is_empty():
		var body:=CapsuleShape3D.new()
		body.radius=.36
		body.height=1.82
		var test:=PhysicsShapeQueryParameters3D.new()
		test.shape=body
		test.transform=Transform3D(Basis.IDENTITY,Vector3(land.position)+Vector3.UP*.94)
		test.exclude=[player.get_rid()]
		test.collision_mask=1|PackedParking.Vehicle.VEHICLE_CONTACT_LAYER
		clear=city.get_world_3d().direct_space_state.intersect_shape(test,1).is_empty()
	print("FQ_PARCEL_ARRIVAL ",layout.NAME," xz=",Vector2(p.x,p.z)," grade=",p.y," clear=",clear)
	_check("named on-foot arrival is on the open north cross-aisle with standing-capsule clearance",
		clear and land.collider.is_in_group("rochester_parking_surface"))


func _lot_surface(city:Node3D,p:Vector3,player:CharacterBody3D) -> Dictionary:
	var q:=PhysicsRayQueryParameters3D.create(p+Vector3.UP*1.2,p-Vector3.UP*.5,1,[player.get_rid()])
	var space:=city.get_world_3d().direct_space_state
	var hit:=space.intersect_ray(q)
	if not hit.is_empty() and hit.collider.is_in_group("rochester_parked_vehicle"):
		q.exclude.append(hit.rid)
		hit=space.intersect_ray(q)
	return hit


func _drive_parcel_aisles(city:Node3D,parking:Node3D,player:CharacterBody3D) -> void:
	var layout:RefCounted=parking.parcel
	var sedan:=city.get_node_or_null("Sedan") as CharacterBody3D
	if not is_instance_valid(sedan):
		_check("real sedan exists for the parcel driving gate",false)
		return
	for v:float in [0.0,-20.8]:
		var at:Vector3=layout.place(36.0,v)
		var h:=_lot_surface(city,at,player)
		if h.is_empty():
			_check("aisle start is physically supported %s"%v,false)
			continue
		sedan.reset_developer_motion()
		sedan.global_position=Vector3(h.position)+Vector3.UP*.19
		var along:Vector2=layout.axis
		sedan.rotation.y=atan2(-along.x,-along.y)
		player.global_position=sedan.global_position+Vector3.UP*.90
		player.velocity=Vector3.ZERO
		if not sedan.try_enter(player,false):
			_check("seated the production sedan for the aisle %s"%v,false)
			continue
		Input.action_press("move_forward")
		await _physics(185)
		Input.action_release("move_forward")
		var q:Vector2=layout.local(Vector2(sedan.global_position.x,sedan.global_position.z))
		print("FQ_PARCEL_DRIVE lateral=",v," station=",q.x," drift=",absf(q.y-v)," floor=",sedan.is_on_floor())
		_check("drives through the real graded aisle %s without seams, snag or loss of ground"%v,
			q.x>55.0 and q.x<103.0 and absf(q.y-v)<1.0 and sedan.is_on_floor())
		sedan.release_driver(false)


func _capture_parcel(city:Node3D,parking:Node3D) -> void:
	var layout:RefCounted=parking.parcel
	var previous:=get_viewport().get_camera_3d()
	var camera:=Camera3D.new()
	city.add_child(camera)
	var center:Vector3=layout.place(63.0,-13.0)
	camera.projection=Camera3D.PROJECTION_ORTHOGONAL
	camera.size=115
	camera.global_position=center+Vector3.UP*100.0
	camera.look_at(center,Vector3.FORWARD)
	camera.make_current()
	city.set_process(false)
	parking.tick(.25,center)
	for i in 3:
		await RenderingServer.frame_post_draw
	var folder:=OS.get_environment("FQ_CONTRACT_USER_ROOT")
	get_viewport().get_texture().get_image().save_png(folder+"/spring-lot-plan.png")
	camera.projection=Camera3D.PROJECTION_PERSPECTIVE
	camera.fov=49.0
	var approach:Vector3=layout.place(34.0,-20.8)
	camera.global_position=approach+Vector3.UP*2.6
	camera.look_at(layout.place(64.0,-20.8)+Vector3.UP*.60)
	for i in 3:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(folder+"/spring-lot-approach.png")
	city.set_process(true)
	camera.queue_free()
	if is_instance_valid(previous):
		previous.make_current()


func _enter_and_drive(city:Node3D,parking:Node3D,player:CharacterBody3D,focus:Vector3,kind:StringName) -> Dictionary:
	var chosen:Array[Dictionary]=[]
	for s:Dictionary in parking._slots.values():
		if s.kind==kind and bool(s.spawn) and not parking._claimed.has(s.id):
			chosen.append(s)
	chosen.sort_custom(func(a:Dictionary,b:Dictionary)->bool:
		return focus.distance_squared_to(a.position)<focus.distance_squared_to(b.position))
	var ride:CharacterBody3D
	var origin:Vector3
	var used:Dictionary={}
	for s:Dictionary in chosen.slice(0,12):
		origin=s.position
		var basis:=Basis(Vector3.UP,float(s.yaw))
		var beside:=origin-basis.x*1.35
		var hit:=RoadSurface.below(player,beside,.46,1.1,true)
		if hit.is_empty():
			continue
		player.global_position=Vector3(beside.x,float(hit.position.y)+.935,beside.z)
		player.velocity=Vector3.ZERO
		player.reset_physics_interpolation()
		await _physics(4)
		var local:Dictionary=parking.near_candidate(player.global_position)
		if local.get("id","")!=s.id or player.is_on_floor()==false:
			continue
		_interact()
		await _physics(4)
		if city.is_driving():
			ride=city._occupied
			used=s.duplicate()
			break
	if not is_instance_valid(ride):
		_check("%s parked car accepts real E via the driver's approach"%kind,false)
		return {}
	print("FQ_PARKING_ENTRY ",kind," id=",used.id," at=",origin," door=",ride._access.active)
	_check("%s parked car accepts E, uses the same cockpit/animated door and owns one identity"%kind,
		ride==parking._rides.get(used.id) and ride.driver==player and ride.has_cockpit_view()
		and ride._access.active and ride.get_meta("rochester_parking_id")==used.id
		and parking._contact_ids.find(used.id)<0)
	await _physics(84)
	Input.action_press("move_backward" if kind==&"lot" else "move_forward")
	await _physics(70)
	Input.action_release("move_backward" if kind==&"lot" else "move_forward")
	var travelled:=origin.distance_to(ride.global_position)
	print("FQ_PARKING_DRIVE ",kind," moved=",travelled," speed=",ride.road_speed_mph())
	_check("%s borrowed car really moves under standard driving input"%kind,
		ride.driver==player and travelled>2.35 and absf(ride.road_speed_mph())>2.0)
	# Reset only after proving live acceleration, to exercise safe path
	# ownership on an already-supported flat parking bay near downtown.
	ride.reset_developer_motion()
	ride.global_position=origin
	ride.rotation.y=float(used.yaw)
	await _physics(9)
	_interact()
	await _physics(100)
	_check("%s releases the original player through E and keeps the same car registered"%kind,
		not city.is_driving() and player.is_input_enabled() and ride.driver==null
		and parking._rides.get(used.id)==ride and parking._claimed.has(used.id))
	return used


func _revisit(city:Node3D,parking:Node3D,player:CharacterBody3D,used:Dictionary) -> void:
	if city.is_driving():
		city._occupied.release_driver(false)
	# Move the issued car and convert it back to the cheap representation.
	# Reload the original real tile and prove the origin does not get a clone.
	var ride:CharacterBody3D=parking._rides.get(used.id)
	if not is_instance_valid(ride):
		_check("same issued vehicle is eligible for virtualizing",false)
		return
	var leave:Vector3=ride.global_position+Vector3.RIGHT*8
	ride.global_position=leave
	parking._vacate_one(leave+Vector3.RIGHT*300,true)
	var old_owner:Node3D=instance_from_id(int(used.owner))
	var tile=Vector2i(10000,10000)
	for key:Vector2i in city._loaded:
		if city._loaded[key]==old_owner:
			tile=key
			break
	_check("original parking tile still has serialized ownership",tile.x<10000)
	if tile.x==10000:
		return
	city.set_process(false)
	city._loaded.erase(tile)
	old_owner.queue_free()
	await _physics(2)
	_check("tile unload removes original slots but keeps claimed identity",not parking._slots.has(used.id) and parking._claimed.has(used.id))
	await city._load_tile(tile)
	await _physics(4)
	city.set_process(true)
	var loaded:Dictionary=parking._slots.get(used.id,{})
	var candidate:Dictionary=parking.near_candidate(leave+Vector3.UP*.5)
	_check("stream-in restores the same painted ID and occupied seed, but never clones a taken car",
		not loaded.is_empty() and bool(loaded.spawn)==bool(used.spawn) and loaded.position.is_equal_approx(used.position)
		and parking._claimed.has(used.id) and (not parking._rides.has(used.id))
		and candidate.get("id","")==used.id and (parking._claimed[used.id].position as Vector3).distance_to(used.position)>5.0)
	print("FQ_PARKING_REVISIT ",used.kind," original=",used.position," moved=",parking._claimed[used.id].position)
	player.global_position=leave+Vector3.UP*1.3


func _capture_overview(city:Node3D,parking:Node3D,eye:Vector3,kind:StringName) -> void:
	var chosen:Dictionary={}
	var d:=INF
	for s:Dictionary in parking._slots.values():
		if not bool(s.spawn) or s.kind!=kind:
			continue
		var at:Vector3=s.position
		if at.distance_squared_to(eye)<d:
			chosen=s
			d=at.distance_squared_to(eye)
	if chosen.is_empty():
		return
	var previous:=get_viewport().get_camera_3d()
	var camera:=Camera3D.new()
	city.add_child(camera)
	var at:Vector3=chosen.position
	var basis:=Basis(Vector3.UP,float(chosen.yaw))
	camera.global_position=at+Vector3.UP*(10.1 if kind==&"street" else 21.0)-basis.z*7.0-basis.x*8.3
	camera.look_at(at+Vector3.UP*.12)
	camera.make_current()
	# Keep the QA camera's location as the observer long enough for
	# renderer uploads; the on-foot player remains back at the spawn.
	city.set_process(false)
	parking.tick(.25,at)
	for i in 3:
		await RenderingServer.frame_post_draw
	print("FQ_PARKING_CAPTURE ",kind," ",parking.snapshot())
	get_viewport().get_texture().get_image().save_png(OS.get_environment("FQ_CONTRACT_USER_ROOT")+"/parking-"+String(kind)+".png")
	city.set_process(true)
	camera.queue_free()
	if is_instance_valid(previous):
		previous.make_current()


func _interact() -> void:
	var evt:=InputEventAction.new()
	evt.action=&"interact"
	evt.pressed=true
	Input.parse_input_event(evt)
	var up:=evt.duplicate() as InputEventAction
	up.pressed=false
	Input.parse_input_event(up)


func _physics(n:int) -> void:
	for i in n:
		await get_tree().physics_frame
		await get_tree().process_frame
