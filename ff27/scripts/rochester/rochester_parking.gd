## Session-owned parking identities. Tiles own paint only; occupied bays
## use the existing car mesh LODs, and promote to the existing drivable car.
extends Node3D

const Geometry := preload("res://ff27/scripts/rochester/rochester_parking_geometry.gd")
const Vehicle := preload("res://ff27/scripts/rochester/rochester_vehicle.gd")
const Traffic := preload("res://ff27/scripts/rochester/rochester_road_traffic.gd")
const LIFT := 0.19
const OCCUPANCY_BYTES := 159 # 159/256 ≈ 62% before site and LOD limits.
const MAX_NEAR := 12
const MAX_FAR := 46
const MAX_CONTACT := 14
const MAX_DRIVABLE := 6
const DRAW_RADIUS := 190.0
const HOLD_DRIVABLE_RADIUS := 122.0
const UPDATE_S := .18

var source: Dictionary
var parcel: RefCounted
var _world: Node3D
var _surfaces: Dictionary={}
var _slots: Dictionary={}
var _claimed: Dictionary={}
var _rides: Dictionary={}
var _batches:Array[MultiMesh]=[]
var _request_sent:=false
var _budget:=0.0
var _pool:Array[StaticBody3D]=[]
var _contact_ids:Array[String]=[]
var _footprint:=CapsuleShape3D.new()


func _ready() -> void:
	source=Geometry.source()
	_world=get_parent() as Node3D
	_footprint.radius=.64
	_footprint.height=4.02


func set_parcel(layout:RefCounted) -> void:
	parcel=layout


func begin_tile() -> RefCounted:
	return Geometry.new(source,parcel)


func reserves_parcel(center:Vector2,extent:Vector2) -> bool:
	if parcel==null or not parcel.ready:
		return false
	var bounds:=Rect2(center-extent,extent*2.0)
	if not bounds.intersects(parcel.bounds):
		return false
	var rectangle:=PackedVector2Array([bounds.position,Vector2(bounds.end.x,bounds.position.y),
		bounds.end,Vector2(bounds.position.x,bounds.end.y)])
	return not Geometry2D.intersect_polygons(rectangle,parcel.outline).is_empty()


func register_tile(owner:Node3D,data:Array[Dictionary]) -> void:
	if data.is_empty():
		return
	var owner_id:=owner.get_instance_id()
	var includes_parcel:=false
	for slot:Dictionary in data:
		includes_parcel=includes_parcel or bool(slot.get("parcel",false))
		# A stable row + side + station key prevents a reloaded tile or
		# replacement LOD from receiving a new occupancy roll.
		var id:String=slot.id
		var old:Dictionary=_slots.get(id,{})
		if not old.is_empty() and int(old.owner)==owner_id:
			continue
		slot.owner=owner_id
		var traits:=slot_traits(id)
		slot.paint=Traffic.PALETTES[traits.y%Traffic.PALETTES.size()]
		slot.spawn=traits.x<OCCUPANCY_BYTES
		_slots[id]=slot
		var p:Vector3=slot.position
		var cell:=_plant_bucket(Vector2(p.x,p.z))
		if not _surfaces.has(cell):
			_surfaces[cell]=[]
		var items:Array=_surfaces[cell]
		if not items.has(id):
			items.append(id)
	var ids:=PackedStringArray()
	for entry:Dictionary in data:
		ids.append(entry.id)
	owner.tree_exiting.connect(_drop_tile.bind(owner_id,ids),CONNECT_ONE_SHOT)
	if includes_parcel and parcel!=null:
		parcel.mount_island(owner)
	_budget=0.0


func _drop_tile(owner_id:int,ids:PackedStringArray) -> void:
	for id:String in ids:
		var slot:Dictionary=_slots.get(id,{})
		if slot.is_empty() or int(slot.owner)!=owner_id:
			continue
		var p:Vector3=slot.position
		var key:=_plant_bucket(Vector2(p.x,p.z))
		if _surfaces.has(key):
			_surfaces[key].erase(id)
			if _surfaces[key].is_empty():_surfaces.erase(key)
		_slots.erase(id)
		_release_contact(id)
	_budget=0.0


static func _plant_bucket(p:Vector2) -> Vector2i:
	return Vector2i(floori(p.x/8.0),floori(p.y/8.0))


func reserves_plant(p:Vector2) -> bool:
	if parcel!=null and parcel.reserves(p,1.2):
		return true
	var cell:=_plant_bucket(p)
	for dx in [-1,0,1]:
		for dz in [-1,0,1]:
			var key:=cell+Vector2i(dx,dz)
			for id:String in _surfaces.get(key,[]):
				var point:Vector3=_slots[id].position
				if Vector2(point.x,point.z).distance_squared_to(p)<17.0:
					return true
	return false


func near_candidate(eye:Vector3) -> Dictionary:
	var nearest:Dictionary={}
	var threshold:=4.0*4.0
	for id:String in _rides:
		var ride:CharacterBody3D=_rides.get(id)
		if not is_instance_valid(ride) or is_instance_valid(ride.driver):
			continue
		var d:=eye.distance_squared_to(ride.global_position)
		if d<threshold:
			threshold=d
			nearest={"id":id,"distance_sq":d,"ride":ride}
	# Exact 4m query through the existing 8m slot index rather than
	# scanning every resident lot on each HUD refresh.
	var cell:=_plant_bucket(Vector2(eye.x,eye.z))
	for dx:int in [-1,0,1]:
		for dz:int in [-1,0,1]:
			for id:String in _surfaces.get(cell+Vector2i(dx,dz),[]):
				var slot:Dictionary=_slots[id]
				if not bool(slot.spawn) or _claimed.has(id):
					continue
				var d:=eye.distance_squared_to(slot.position)
				if d<threshold:
					threshold=d
					nearest={"id":id,"distance_sq":d}
	for id:String in _claimed:
		if _rides.has(id):
			continue
		var slot:Dictionary=_claimed[id]
		var p:Vector3=slot.position
		var d:=eye.distance_squared_to(p)
		if d<threshold and _world.ready_for_motion(p):
			threshold=d
			nearest={"id":id,"distance_sq":d}
	return nearest


func try_enter(id:String,player:CharacterBody3D) -> CharacterBody3D:
	if _rides.has(id):
		var found:CharacterBody3D=_rides[id]
		return found if is_instance_valid(found) and found.try_enter(player,true) else null
	if _rides.size()>=MAX_DRIVABLE and not _vacate_one(player.global_position,false):
		return null
	var slot:Dictionary=_claimed.get(id,_slots.get(id,{}))
	if slot.is_empty() or (not _claimed.has(id) and not bool(slot.spawn)) 			or player.global_position.distance_squared_to(slot.position)>=16.0:
		return null
	_release_contact(id)
	var ride:=Vehicle.new()
	ride.name="Sedan-%05d"%posmod(id.hash(),100_000)
	ride.world_map=_world
	ride.parking_paint=slot.paint
	ride.position=slot.position
	ride.rotation.y=float(slot.yaw)
	ride.set_meta("rochester_parking_id",id)
	_world.add_child(ride)
	if not ride.try_enter(player,true):
		# A blocked door doesn't consume the parked identity.
		ride.collision_layer=0
		ride.queue_free()
		_budget=0.0
		return null
	_rides[id]=ride
	_claimed[id]={"position":slot.position,"yaw":slot.yaw,"paint":slot.paint}
	_budget=0.0
	_render(player.global_position)
	return ride


func tick(delta:float,eye:Vector3) -> void:
	_budget-=delta
	if _budget>0.0:
		return
	_budget=UPDATE_S
	_vacate_one(eye,true)
	_render(eye)


func _vacate_one(eye:Vector3,beyond_draw:bool) -> bool:
	var far:=HOLD_DRIVABLE_RADIUS if beyond_draw else 17.0
	var chosen:=""
	for id:String in _rides:
		var ride:CharacterBody3D=_rides[id]
		if not is_instance_valid(ride) or is_instance_valid(ride.driver) 				or ride.rochester_chassis_velocity().length_squared()>0.15:
			continue
		var d:=eye.distance_to(ride.global_position)
		if d>far:
			far=d
			chosen=id
	if chosen.is_empty():
		return false
	var ride:CharacterBody3D=_rides[chosen]
	var old:Dictionary=_claimed[chosen]
	old.position=ride.global_position
	old.yaw=ride.rotation.y
	_rides.erase(chosen)
	ride.collision_layer=0
	ride.queue_free()
	return true


func _render(eye:Vector3) -> void:
	var visible:Array[Dictionary]=[]
	for id:String in _slots:
		var slot:Dictionary=_slots[id]
		if not _claimed.has(id) and bool(slot.spawn):
			_collect(slot,id,eye,visible)
	for id:String in _claimed:
		if not _rides.has(id):
			var slot:Dictionary=_claimed[id]
			if _world.ready_for_motion(slot.position):
				_collect(slot,id,eye,visible)
	if not visible.is_empty() or _request_sent:
		_load_visuals()
	if _batches.is_empty():
		return
	visible.sort_custom(func(a:Dictionary,b:Dictionary)->bool:
		return float(a.distance)<float(b.distance) if a.distance!=b.distance else str(a.id)<str(b.id))
	var counts:=[0,0]
	var contact:Dictionary={}
	for car:Dictionary in visible:
		var near:bool=float(car.distance)<61.0*61.0 and counts[0]<MAX_NEAR
		var lod:=0 if near else 1
		if counts[lod]>=(MAX_NEAR if near else MAX_FAR):
			continue
		var basis:=Basis(Vector3.UP,float(car.slot.yaw))
		var pose:=Transform3D(basis,Vector3(car.slot.position)-Vector3.UP*LIFT)
		for i in 4:
			var mesh:=_batches[lod*4+i]
			mesh.set_instance_transform(counts[lod],pose)
			mesh.set_instance_color(counts[lod],car.slot.paint if i==0 else Color.WHITE)
			if i==3:
				mesh.set_instance_custom_data(counts[lod],Color(0,0,0,0))
		counts[lod]+=1
		var pos:Vector3=car.slot.position
		if float(car.distance)<43.0*43.0 and absf(eye.y-pos.y)<5.0 and contact.size()<MAX_CONTACT:
			contact[car.id]=Transform3D(basis,pos)
	for lod in 2:
		for i in 4:
			_batches[lod*4+i].visible_instance_count=counts[lod]
	_sync_collision(contact,eye)


func _collect(slot:Dictionary,id:String,eye:Vector3,out:Array[Dictionary]) -> void:
	var d:=eye.distance_squared_to(slot.position)
	if d<=DRAW_RADIUS*DRAW_RADIUS:
		out.append({"id":id,"slot":slot,"distance":d})


func _load_visuals() -> void:
	if not _batches.is_empty():
		return
	var path:String=Traffic.VISUAL_PACK
	var pack:PackedScene
	if ResourceLoader.has_cached(path):
		pack=load(path) as PackedScene
	else:
		if not _request_sent:
			_request_sent=true
			ResourceLoader.load_threaded_request(path,"PackedScene")
			return
		if ResourceLoader.load_threaded_get_status(path)!=ResourceLoader.THREAD_LOAD_LOADED:
			return
		pack=ResourceLoader.load_threaded_get(path) as PackedScene
	if pack==null:
		return
	var scene:=pack.instantiate()
	var meshes:Array[Mesh]=[]
	for label:String in Traffic.GROUPS:
		var part:=scene.get_node_or_null(NodePath(label)) as MeshInstance3D
		if part==null or part.mesh==null:
			scene.free()
			return
		meshes.append(part.mesh)
	scene.free()
	for i in meshes.size():
		var m:=MultiMesh.new()
		m.transform_format=MultiMesh.TRANSFORM_3D
		m.use_colors=true
		m.use_custom_data=i%4==3
		m.mesh=meshes[i]
		m.instance_count=MAX_NEAR if i<4 else MAX_FAR
		m.visible_instance_count=0
		# Visibility is already distance-budgeted. As with road traffic,
		# a moved/reused whole batch must not cull against its old bounds.
		m.custom_aabb=AABB(Vector3(-13500,-200,-16000),Vector3(27000,1500,30000))
		var inst:=MultiMeshInstance3D.new()
		inst.name="Parked"+Traffic.GROUPS[i]
		inst.multimesh=m
		inst.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_ON if i<2 			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(inst)
		_batches.append(m)


func _make_contact() -> StaticBody3D:
	var body:=StaticBody3D.new()
	body.name="ParkingContact"
	body.collision_layer=0
	body.collision_mask=0
	body.add_to_group("rochester_parked_vehicle")
	var shape:=CollisionShape3D.new()
	shape.shape=_footprint
	shape.rotation.x=PI/2.0
	shape.position.y=_footprint.radius-.18
	body.add_child(shape)
	add_child(body)
	return body


func _sync_collision(forms:Dictionary,eye:Vector3) -> void:
	var free:=PackedInt32Array()
	for i in _pool.size():
		var id:=_contact_ids[i]
		if not id.is_empty() and forms.has(id):
			forms.erase(id)
		elif not id.is_empty():
			_pool[i].collision_layer=0
			_contact_ids[i]=""
		else:
			free.append(i)
	for id:String in forms:
		var form:Transform3D=forms[id]
		# No collider may pop in over the on-foot capsule or driven ride.
		if eye.distance_squared_to(form.origin)<2.0*2.0:
			continue
		var i:=-1
		if not free.is_empty():
			i=free[-1]
			free.remove_at(free.size()-1)
		elif _pool.size()<MAX_CONTACT:
			i=_pool.size()
			_pool.append(_make_contact())
			_contact_ids.append("")
		if i<0:
			return
		_pool[i].global_transform=form
		_pool[i].collision_layer=1|Vehicle.VEHICLE_CONTACT_LAYER
		_contact_ids[i]=id


func _release_contact(id:String) -> void:
	var i:=_contact_ids.find(id)
	if i>=0:
		_pool[i].collision_layer=0
		_contact_ids[i]=""


## Neighboring bay ordinals share all but one character. An avalanche
## avoids runs of sequential roll values, while separate bytes give paint
## and occupancy independent draws from the same stable identity.
static func slot_traits(id:String) -> Vector2i:
	var digest:=("parking:v1:"+id).sha256_buffer()
	return Vector2i(digest[0],digest[1])


func snapshot() -> Dictionary:
	var counts := {"street":0,"lot":0,"street_occupied":0,"lot_occupied":0}
	for id:String in _slots:
		var s:Dictionary=_slots[id]
		counts[str(s.kind)]+=1
		if bool(s.spawn) and not _claimed.has(id):
			counts[str(s.kind)+"_occupied"]+=1
	counts["claimed"]=_claimed.size()
	counts["drivable"]=_rides.size()
	counts["collision_pool"]=_pool.size()
	counts["near_meshes"]=_batches[0].visible_instance_count if not _batches.is_empty() else 0
	counts["far_meshes"]=_batches[4].visible_instance_count if not _batches.is_empty() else 0
	return counts
