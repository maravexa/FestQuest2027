## Bounded kinematic background traffic. Vehicles own a persistent itinerary,
## model, driver and station; streamed map tiles own none of their state.
extends Node3D

const Router = preload("res://ff27/scripts/rochester/rochester_router.gd")
const Demand = preload("res://ff27/scripts/rochester/rochester_traffic_model.gd")
const Signals = preload("res://ff27/scripts/roads/rochester_signal_network.gd")
const MPH_TO_MPS := 0.44704
const STEP_S := 0.12
const MAX_ACTORS := 68
const DETAIL_M := 100.0
const DRAW_M := 520.0
const KEEP_M := 720.0
const RESEED_M := 1020.0
const MIN_GAP_M := 6.5
const CAR_HALF_M := 2.15
const STOP_BUFFER_M := 3.0
const BRAKING := 3.7
const PALETTES := [Color("#b84130"),Color("#375d85"),Color("#aaaeb1"),Color("#282e35"),
	Color("#b3a485"),Color("#50715f"),Color("#c5c8c5"),Color("#73537e")]
const CLOTH := [Color("#766189"),Color("#35655e"),Color("#474f79"),Color("#855b44")]
const SKIN := [Color("#dfaf88"),Color("#af7959"),Color("#864d36"),Color("#e4c2a3")]

var crossing_occupied: Callable
var _router: RefCounted
var _signals: Node
var _west: Node
var _limits: RefCounted
var _posted: RefCounted
var _loaded: Callable
var _clock: Callable
var _layout: Array[MultiMesh] = []
var _contact: Array[AnimatableBody3D] = []
var _contact_ids:=PackedInt32Array()
var _contacts_enabled:=true
var _actors: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()
var _budget := 0.0
var _spawn_budget := 1.0
var _previous_eye := Vector3.INF
var _interest := Vector3.INF
var _player_obstacle := Vector3.INF
var _serial := 0
var _first_tick_usec:=-1
var _positions: Dictionary = {}
var _reservations: Dictionary = {}


func configure(router: RefCounted, signals: Node, limits: RefCounted, loaded: Callable,
		posted: RefCounted = null, west: Node = null, clock: Callable = Callable()) -> void:
	_router=router
	_signals=signals
	_limits=limits
	_loaded=loaded
	_posted=posted
	_west=west
	_clock=clock
	_rng.seed=411271
	name="RochesterRoadTraffic"


## Called only while the Rochester world is active. Do not pay for build
## meshes, map-wide demand compilation or population during cold load.
func tick(delta: float, eye: Vector3, player_vehicle: Node3D = null) -> void:
	if _router==null or not eye.is_finite() or not is_finite(delta) or delta<0.0:
		return
	var begin_usec:=Time.get_ticks_usec() if _layout.is_empty() else -1
	if _layout.is_empty():
		_build_batches()
	var teleport:=not _previous_eye.is_finite() or eye.distance_to(_previous_eye)>RESEED_M
	_previous_eye=eye
	_interest=eye
	_player_obstacle=player_vehicle.global_position if is_instance_valid(player_vehicle) else eye
	if teleport:
		_actors.clear()
		_reservations.clear()
		_positions.clear()
		_spawn_budget=0.0
		_seed(eye,45.0,DRAW_M-40.0,24)
	_budget=minf(_budget+delta,STEP_S*3.0)
	while _budget>=STEP_S:
		_budget-=STEP_S
		_step(STEP_S)
	_spawn_budget+=delta
	if _spawn_budget>=0.30:
		_spawn_budget=0.0
		var demand:=_time()
		var hour:=demand.y/60.0
		var day_index:=posmod(int(demand.x),7)
		var commute:=0.0
		if day_index>=1 and day_index<=5:
			commute=maxf(exp(-pow((hour-8.0)/1.5,2)),exp(-pow((hour-17.0)/1.65,2)))
		var target:=44+roundi(24.0*commute)-int(hour<5.0 or hour>=23.0)*16
		if _actors.size()<target:
			# The next tile ring is warm before an actor reaches the visible
			# ring. Late-loaded tiles hide render only, never reset trip state.
			_seed(eye,DRAW_M+15.0,KEEP_M-40.0,2)
	_render(clampf(_budget/STEP_S,0.0,1.0),eye)
	if begin_usec>=0:
		_first_tick_usec=Time.get_ticks_usec()-begin_usec


## Shared safety envelope for player and NPCs. Distances are measured from
## vehicle center; unknown signal direction never grants a verified turn.
func constraints(position:Vector3,heading:Vector3,speed_mps:float,turn:StringName=&"through",
		source_approach_id:StringName=&"")->Dictionary:
	return _constraints(position,heading,speed_mps,turn,source_approach_id,-1)


func _constraints(position:Vector3,heading:Vector3,speed:float,turn:StringName,
		source:StringName,ignore:int)->Dictionary:
	var flat:=Vector3(heading.x,0.0,heading.z).normalized()
	if flat.is_zero_approx():
		return {"speed_mps":0.0,"signal_distance_m":INF,"lead_distance_m":INF,"signal":{}}
	var lead:=_lead(position,flat,ignore)
	var sig:Dictionary={}
	if is_instance_valid(_signals):
		sig=_signals.stop_ahead(position,flat,source,turn)
	if is_instance_valid(_west):
		var ids:Array=[str(source)] if not source.is_empty() else _west.approaches.keys()
		for id:String in ids:
			var cand:=Signals.traffic_stop_bar(_west,position,flat,StringName(id),turn)
			if float(cand.get("distance_m",INF))<float(sig.get("distance_m",INF)):
				sig=cand
				sig.county_id="west_main"
	var desired:=INF
	var lead_d:=float(lead.get("distance_m",INF))
	if is_finite(lead_d):
		var gap:=maxf(0.0,lead_d-(MIN_GAP_M+maxf(speed,0.0)*0.40))
		desired=minf(desired,sqrt(pow(float(lead.get("speed_mps",0.0)),2)+2.0*BRAKING*gap))
		if lead_d<MIN_GAP_M:
			desired=0.0
	var barrier:=INF
	if not sig.is_empty():
		var d:=float(sig.distance_m)
		var permission:=str(sig.permission)
		var yielder:=bool(sig.get("yield_for_crossing",false))
		if crossing_occupied.is_valid() and turn!=&"through":
			for crossed:String in sig.get("crossed_source_ids",PackedStringArray([str(sig.approach_id)])):
				yielder=yielder or bool(crossing_occupied.call(str(sig.county_id),StringName(crossed)))
		# A yellow only clears vehicles too close to stop comfortably;
		# a red always prevents entry while the bumper is behind the bar.
		var must_stop:=permission=="stop" or yielder
		if permission=="clear":
			must_stop=must_stop or speed*speed/(2.0*BRAKING)+STOP_BUFFER_M<d
		if permission=="yield" and not yielder:
			must_stop=_has_opposing(position,flat,d,ignore)
		if must_stop and d>CAR_HALF_M-0.28:
			barrier=maxf(0.0,d-STOP_BUFFER_M)
			desired=minf(desired,sqrt(2.0*BRAKING*barrier))
	return {"speed_mps":desired,"signal_distance_m":barrier,"lead_distance_m":lead_d,"signal":sig}


func _cell(p:Vector3)->Vector2i:
	return Vector2i(floori(p.x/20.0),floori(p.z/20.0))


func _lead(position:Vector3,heading:Vector3,ignore:int)->Dictionary:
	var cell:=_cell(position)
	var nearest:=65.0
	var lead_speed:=0.0
	var found:=false
	var right:=Vector3(-heading.z,0.0,heading.x)
	for x in range(-3,4):
		for z in range(-3,4):
			for actor:Dictionary in _positions.get(cell+Vector2i(x,z),[]):
				if int(actor.id)==ignore:
					continue
				var gap:=Vector3(actor.pose)-position
				var distance:=gap.dot(heading)
				if distance<=0.15 or distance>=nearest or absf(gap.y)>1.8 or absf(right.dot(gap))>1.55+0.012*distance:
					continue
				found=true
				nearest=distance
				var other:Vector3=actor.heading
				lead_speed=maxf(0.0,float(actor.speed)*other.dot(heading))
	if ignore>=0:
		var player_gap:=_player_obstacle-position
		var forward:=player_gap.dot(heading)
		if absf(player_gap.y)<1.6 and forward>0.0 and forward<nearest and absf(player_gap.dot(right))<1.75:
			found=true
			lead_speed=0.0
			nearest=forward
	return {"distance_m":nearest,"speed_mps":lead_speed} if found else {}


func _has_opposing(position:Vector3,heading:Vector3,stop_m:float,ignore:int)->bool:
	var center:=position+heading*(stop_m+9.0)
	var cell:=_cell(center)
	for x in range(-2,3):
		for z in range(-2,3):
			for actor:Dictionary in _positions.get(cell+Vector2i(x,z),[]):
				if int(actor.id)==ignore:
					continue
				var other:Vector3=actor.heading
				var approach:=center-Vector3(actor.pose)
				var time:=other.dot(approach)/maxf(0.9,float(actor.speed))
				if heading.dot(other)<-0.60 and absf(approach.y)<2.0 and time>=-0.5 and time<3.7 \
						and absf(approach.dot(Vector3(-other.z,0.0,other.x)))<5.0:
					return true
	return false


func _step(dt:float)->void:
	_index_actors()
	for key: int in _reservations.keys():
		_reservations[key].ttl=float(_reservations[key].ttl)-dt
		if float(_reservations[key].ttl)<=0.0:
			_reservations.erase(key)
	for actor:Dictionary in _actors:
		var position:Vector3=actor.pose
		var heading:Vector3=actor.heading
		var arc:Dictionary=actor.arc
		var next:Dictionary=actor.next
		var station:=float(actor.station)
		var remaining:=float(arc.length)-station
		var cap:=float(actor.cruise)
		var turn:=_turn(arc,next)
		var j_dist:=remaining
		var signal_arc:Dictionary=arc
		if not next.is_empty() and str(next.source_id)==str(arc.source_id) and remaining<14.0:
			# GIS fragments share source IDs; a stop bar or decision beyond
			# a fragment seam is still looked up by that same measured arm.
			turn=_turn(next,actor.after_next)
			j_dist+=float(next.length)
			signal_arc=next
		if not next.is_empty():
			var angle:=absf(Vector2(arc.heading).angle_to(Vector2(next.heading)))
			if angle>0.27:
				var turn_speed:=lerpf(9.0,4.4,clampf(angle/1.65,0.0,1.0))
				cap=minf(cap,sqrt(turn_speed*turn_speed+2.0*BRAKING*maxf(0.0,remaining-4.5)))
			cap=minf(cap,sqrt(pow(float(actor.next_cruise),2)+2.0*BRAKING*remaining))
		else:
			cap=minf(cap,sqrt(2.0*BRAKING*maxf(0.0,remaining-3.0)))
		var safe:=_constraints(position,heading,float(actor.speed),turn,StringName(signal_arc.source_id),int(actor.id))
		cap=minf(cap,float(safe.speed_mps))
		var hold:=minf(float(safe.signal_distance_m), maxf(0.0,float(safe.lead_distance_m)-MIN_GAP_M))
		if not next.is_empty() and (actor.branches>1 or turn!=&"through") and j_dist<9.0:
			var end_port:=int(signal_arc.port)
			var reserved:Dictionary=_reservations.get(end_port,{})
			if not reserved.is_empty() and int(reserved.id)!=int(actor.id):
				hold=minf(hold,maxf(j_dist-4.0,0.0))
				cap=minf(cap,sqrt(2.0*BRAKING*hold))
			elif cap>1.0 and j_dist<6.0:
				_reservations[end_port]={"id":actor.id,"ttl":1.7}
		var speed:=float(actor.speed)
		var target:=move_toward(speed,cap,(BRAKING*1.30 if cap<speed else 1.9)*dt)
		var distance:=minf(target*dt,hold)
		actor.prev=position
		actor.prev_heading=heading
		actor.speed=target if distance>=target*dt-0.0001 else minf(target,distance/dt)
		actor.station=station+distance
		actor.stall=float(actor.stall)+dt if float(actor.speed)<0.22 else 0.0
		for seam in 8:
			if float(actor.station)<float(actor.arc.length) or actor.next.is_empty():
				break
			actor.station=float(actor.station)-float(actor.arc.length)
			actor.cruise=actor.next_cruise
			actor.prior=actor.arc
			actor.arc=actor.next
			_choose_next(actor,actor.after_next)
		_place(actor)
	for i in range(_actors.size()-1,-1,-1):
		var actor:=_actors[i]
		var d:=_horizontal_distance(actor.pose,_interest)
		# Dead ends can turn around after stopping; never disappear in front
		# of a player inspecting a short public road terminal.
		if actor.next.is_empty() and float(actor.stall)>3.0:
			var reverse:Dictionary=_router.traffic_arc(int(actor.arc.id)^1)
			if not reverse.is_empty() and d>DETAIL_M:
				actor.station=float(reverse.length)-float(actor.station)
				actor.arc=reverse
				actor.prior={}
				_choose_next(actor,{})
		if d>KEEP_M or (d>DRAW_M and float(actor.stall)>13.0):
			_actors.remove_at(i)
	_index_actors()


func _horizontal_distance(a:Vector3,b:Vector3)->float:
	return Vector2(a.x-b.x,a.z-b.z).length()


func _index_actors()->void:
	_positions.clear()
	for actor:Dictionary in _actors:
		var items:Array=_positions.get_or_add(_cell(actor.pose),[])
		items.append(actor)


func _turn(a:Dictionary,b:Dictionary)->StringName:
	if b.is_empty() or str(a.source_id)==str(b.source_id):
		return &"through"
	var angle:=Vector2(a.heading).angle_to(Vector2(b.heading))
	return &"right" if angle>0.47 else (&"left" if angle< -0.47 else &"through")


func _choose_next(actor:Dictionary,fixed:Dictionary)->void:
	var arc:Dictionary=actor.arc
	var options:PackedInt32Array=_router.traffic_successors(int(arc.id))
	actor.next=fixed if not fixed.is_empty() else _outgoing(arc,int(actor.id)+roundi(float(actor.station)))
	actor.branches=options.size()
	actor.after_next=_outgoing(actor.next,int(actor.id)+1) if not actor.next.is_empty() else {}
	actor.next_cruise=_cruise(actor.next,float(actor.pace)) if not actor.next.is_empty() else 0.0


func _outgoing(arc:Dictionary,salt:int)->Dictionary:
	var best:Dictionary={}
	var best_weight:=-INF
	var heading:Vector2=arc.heading
	for id:int in _router.traffic_successors(int(arc.id)):
		var candidate:Dictionary=_router.traffic_arc(id)
		var direction:Vector2=candidate.heading
		var alignment:=heading.dot(direction)
		if alignment< -0.35 or not _traffic_road(candidate):
			continue
		if is_instance_valid(_signals) and _signals.has_method("allows_turn_at") \
				and not _signals.allows_turn_at(arc.b,StringName(arc.source_id),_turn(arc,candidate)):
			continue
		var noise:=float(posmod(hash(Vector2i(id,salt)),1009))/1008.0
		var weight:=alignment*0.94+noise*1.27+float(candidate.name==arc.name)*0.38
		if weight>best_weight:
			best_weight=weight
			best=candidate
	return best


func _cruise(arc:Dictionary,pace:float)->float:
	var posted:=int(_posted.mph_for(arc.source_id)) if _posted!=null else 0
	var mph:=int(_limits.for_row(arc.row,posted).mph) if _limits!=null else 22
	return maxf(3.6,float(mph)*MPH_TO_MPS*pace)


func _traffic_road(arc:Dictionary)->bool:
	var road:=str(arc.name).to_lower()
	return not road.is_empty() and not road.begins_with("path") and not road.contains("trail") \
		and not road.contains("walkway") and not road.contains("footpath") and float(arc.row[6])>=2.55


func _time()->Vector2:
	if _clock.is_valid():
		var civil:Dictionary=_clock.call()
		if not civil.is_empty():
			var epoch:=1817078400
			var unix:=int(Time.get_unix_time_from_datetime_dict(civil))
			return Vector2(floori(float(unix-epoch)/86400.0),float(civil.hour)*60.0+float(civil.minute))
	return Vector2(0,12*60)


func _seed(eye:Vector3,min_m:float,max_m:float,count:int)->void:
	var choices:PackedInt32Array=_router.traffic_arcs_near(Vector2(eye.x,eye.z),min_m,max_m)
	if choices.is_empty():
		return
	var now:=_time()
	var added:=0
	for attempt in mini(144,count*10):
		var arc:Dictionary=_router.traffic_arc(choices[_rng.randi_range(0,choices.size()-1)])
		if float(arc.length)<9.0 or not _traffic_road(arc) or _actors.size()>=MAX_ACTORS:
			continue
		var pressure:=Demand.activity_for(arc.row,int(now.x),now.y)
		if _rng.randf()>clampf(pressure*1.65,0.35,1.0):
			continue
		var station:=float(arc.length)*_rng.randf_range(0.25,0.75)
		var pose:Vector3=_router.traffic_pose(arc,station,0)
		var radius:=_horizontal_distance(pose,eye)
		if radius<min_m or radius>max_m or _overlaps(pose):
			continue
		var pace:=_rng.randf_range(0.80,0.99)
		var speed:=_cruise(arc,pace)
		var h:Vector2=arc.heading
		var p:=Vector3(h.x,0.0,h.y)
		_serial+=1
		var actor:Dictionary={"id":_serial,"arc":arc,"station":station,"lane":0,"prior":{},
			"pace":pace,"cruise":speed,"speed":speed*0.58,"stall":0.0,"pose":pose,"prev":pose,
			"heading":p,"prev_heading":p,"paint":_rng.randi_range(0,PALETTES.size()-1),
			"driver_tone":_rng.randi_range(0,SKIN.size()-1),"driver_top":_rng.randi_range(0,CLOTH.size()-1),
			"shape_variant":_rng.randi_range(0,2)}
		_choose_next(actor,{})
		_actors.append(actor)
		added+=1
		if added>=count:
			break
	_index_actors()


func _overlaps(p:Vector3)->bool:
	for actor:Dictionary in _actors:
		if p.distance_squared_to(actor.pose)<17.0*17.0:
			return true
	return false


func _place(actor:Dictionary)->void:
	var a:Dictionary=actor.arc
	var b:Dictionary=actor.next
	var station:=float(actor.station)
	var point:Vector3=_router.traffic_pose(a,station,int(actor.lane))
	var raw:Vector2=a.heading
	var direction:=Vector3(raw.x,0.0,raw.y)
	var prior:Dictionary=actor.prior
	var remaining:=float(a.length)-station
	# Blend both ends of the weld using the same shared midpoint. The
	# point and heading are continuous across a tile or road-ID boundary.
	if station<4.3 and not prior.is_empty():
		var old:Vector3=_router.traffic_pose(prior,float(prior.length),int(actor.lane))
		var own:Vector3=_router.traffic_pose(a,0.0,int(actor.lane))
		var t:=0.5*(1.0-smoothstep(0.0,4.3,station))
		point+=(old-own)*t
		var prior_h:Vector2=prior.heading
		direction=direction.lerp(Vector3(prior_h.x,0,prior_h.y),t).normalized()
	elif remaining<4.3 and not b.is_empty():
		var end:Vector3=_router.traffic_pose(a,float(a.length),int(actor.lane))
		var start:Vector3=_router.traffic_pose(b,0.0,int(actor.lane))
		var t:=0.5*(1.0-smoothstep(0.0,4.3,remaining))
		point+=(start-end)*t
		var next_h:Vector2=b.heading
		direction=direction.lerp(Vector3(next_h.x,0,next_h.y),t).normalized()
	var movement:=point-Vector3(actor.prev)
	var dist:=Vector2(movement.x,movement.z).length()
	if dist>0.08:
		direction.y=clampf(movement.y/dist,-0.22,0.22)
	else:
		direction.y=Vector3(actor.heading).y
	actor.pose=point
	actor.heading=direction.normalized()


func _build_batches()->void:
	# Total fixed draw submissions; no instantiated per-actor Model/Player
	# scene, skeleton, NavAgent or camera. Procedural drivers are deliberate
	# traffic LOD silhouettes with stable skin/clothing/seat identity.
	_batch("Body",_shell(0.90,2.10,0.67,1.90,-0.29,0.30,0.10),MAX_ACTORS)
	_batch("Glazing",_shell(0.81,1.16,0.70,0.76,-0.38,0.36,0.15),MAX_ACTORS)
	_batch("Roof",_shell(0.72,0.78,0.67,0.73,-0.045,0.045,0.11),MAX_ACTORS)
	var wheel:=CylinderMesh.new()
	wheel.top_radius=0.335
	wheel.bottom_radius=0.335
	wheel.height=0.23
	wheel.radial_segments=10
	_batch("Wheels",wheel,MAX_ACTORS*4)
	var head:=SphereMesh.new()
	head.radius=0.125
	head.height=0.25
	head.radial_segments=8
	head.rings=4
	_batch("Heads",head,MAX_ACTORS)
	_box_batch("DriverShirts",Vector3(0.35,0.27,0.24),MAX_ACTORS)
	_box_batch("LampFaces",Vector3(0.29,0.095,0.035),MAX_ACTORS*4)
	var shape:=BoxShape3D.new()
	shape.size=Vector3(1.72,1.1,4.13)
	for i in 18:
		var hazard:=AnimatableBody3D.new()
		hazard.name="TrafficContact_%d"%i
		hazard.sync_to_physics=false
		hazard.collision_layer=0
		hazard.collision_mask=0
		add_child(hazard)
		var collider:=CollisionShape3D.new()
		collider.position.y=0.62
		collider.shape=shape
		hazard.add_child(collider)
		_contact.append(hazard)
		_contact_ids.append(-1)


func _box_batch(label:String,dim:Vector3,count:int)->void:
	var mesh:=BoxMesh.new()
	mesh.size=dim
	_batch(label,mesh,count)


## Chamfered beltline and sloped windshield silhouettes. Seven shared
## geometries total; no private asset/license dependency or per-car meshes.
func _shell(w0:float,l0:float,w1:float,l1:float,lo:float,hi:float,cut:float)->ArrayMesh:
	var start:=[Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),Vector2(-1,1)]
	var bottom:=PackedVector3Array()
	var top:=PackedVector3Array()
	for i in 4:
		var corner:Vector2=start[i]
		var prev:Vector2=start[posmod(i-1,4)]
		var next:Vector2=start[(i+1)%4]
		for direction:Vector2 in [(prev-corner).normalized(),(next-corner).normalized()]:
			bottom.append(Vector3(corner.x*w0+direction.x*cut,lo,corner.y*l0+direction.y*cut))
			top.append(Vector3(corner.x*w1+direction.x*cut,hi,corner.y*l1+direction.y*cut))
	var st:=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in bottom.size():
		var j:=(i+1)%bottom.size()
		st.add_vertex(bottom[i])
		st.add_vertex(top[j])
		st.add_vertex(top[i])
		st.add_vertex(bottom[i])
		st.add_vertex(bottom[j])
		st.add_vertex(top[j])
		st.add_vertex(Vector3(0,hi,0))
		st.add_vertex(top[i])
		st.add_vertex(top[j])
		st.add_vertex(Vector3(0,lo,0))
		st.add_vertex(bottom[j])
		st.add_vertex(bottom[i])
	st.generate_normals()
	st.index()
	return st.commit()


func _batch(label:String,mesh:Mesh,count:int)->void:
	var material:=StandardMaterial3D.new()
	material.vertex_color_use_as_albedo=true
	material.roughness=0.73 if label!="Glazing" else 0.24
	if label=="Glazing":
		material.albedo_color=Color(1,1,1,0.36)
		material.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
	# Always visible as distant head/tail faces without spawning point lights.
	if label=="LampFaces":
		material.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	if mesh is PrimitiveMesh:
		mesh.material=material
	else:
		mesh.surface_set_material(0,material)
	var mm:=MultiMesh.new()
	mm.transform_format=MultiMesh.TRANSFORM_3D
	mm.use_colors=true
	mm.mesh=mesh
	mm.instance_count=count
	mm.visible_instance_count=0
	mm.custom_aabb=AABB(Vector3(-13500,-200,-16000),Vector3(27000,1500,30000))
	var instance:=MultiMeshInstance3D.new()
	instance.name=label
	instance.multimesh=mm
	instance.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)
	_layout.append(mm)


func _render(t:float,eye:Vector3)->void:
	var count:=[0,0,0,0,0,0,0]
	var contact_forms:Dictionary={}
	for actor:Dictionary in _actors:
		var at:=Vector3(actor.prev).lerp(Vector3(actor.pose),t)+Vector3.UP*0.035
		var dist:=_horizontal_distance(at,eye)
		if dist>DRAW_M or (_loaded.is_valid() and not bool(_loaded.call(at))):
			continue
		var f:=Vector3(actor.prev_heading).lerp(Vector3(actor.heading),t).normalized()
		var basis:=Basis.looking_at(f,Vector3.UP)
		var paint:Color=PALETTES[int(actor.paint)]
		var variant:=int(actor.shape_variant)
		var height:=float(variant)*0.10
		_draw(0,count,basis.scaled_local(Vector3(1.0,1.0+height,1.0+height*0.14)),at+Vector3.UP*(0.61+height*0.28),paint)
		_draw(1,count,basis.scaled_local(Vector3(0.96,0.80+height,1.0)),at+basis*Vector3(0,1.08+height*0.65,0.16),Color("#243649") if dist<DETAIL_M else Color("#263d54"))
		_draw(2,count,basis,at+basis*Vector3(0,1.36+height,0.17),paint.darkened(0.08))
		for x:float in [-0.78,0.78]:
			for z:float in [-1.32,1.22]:
				_draw(3,count,basis*Basis(Vector3.FORWARD,PI*0.5),at+basis*Vector3(x,0.34,z),Color("#222323"))
			_draw(6,count,basis,at+basis*Vector3(x*0.83,0.69,-2.11),Color("#d7e9fb"))
			_draw(6,count,basis,at+basis*Vector3(x*0.83,0.68,2.11),Color("#ff4a32") if actor.speed<1.0 else Color("#8e241a"))
		if dist<DETAIL_M:
			_draw(4,count,basis,at+basis*Vector3(-0.37,1.15+height*0.45,-0.29),SKIN[int(actor.driver_tone)])
			_draw(5,count,basis,at+basis*Vector3(-0.37,0.99+height*0.40,-0.23),CLOTH[int(actor.driver_top)])
		if _contacts_enabled and dist<DETAIL_M+16.0:
			contact_forms[int(actor.id)]={"transform":Transform3D(basis,at),"distance":dist}
	for i in _layout.size():
		_layout[i].visible_instance_count=count[i]
	_sync_contacts(contact_forms)


func _sync_contacts(forms:Dictionary)->void:
	# Preserve slot-to-vehicle identity until the vehicle leaves range.
	# Reassignment must never produce a teleport impulse from a different car.
	var open:=PackedInt32Array()
	for i in _contact.size():
		var id:=_contact_ids[i]
		if id>=0 and forms.has(id):
			_contact[i].transform=forms[id].transform
			forms.erase(id)
			continue
		if id>=0:
			_contact[i].set_deferred("collision_layer",0)
			_contact_ids[i]=-1
			continue # Wait one render interval before recycling the old shape.
		open.append(i)
	if open.is_empty():
		return
	var nearest:Array=forms.keys()
	nearest.sort_custom(func(a:int,b:int)->bool:return float(forms[a].distance)<float(forms[b].distance))
	for id:int in nearest:
		var d:=float(forms[id].distance)
		if d<8.0 or d>DETAIL_M or open.is_empty():
			continue # A newcomer cannot materialize contact inside the driver.
		var slot:=open[-1]
		open.remove_at(open.size()-1)
		_contact_ids[slot]=id
		_contact[slot].transform=forms[id].transform
		_contact[slot].set_deferred("collision_layer",1)


## Geometry-only/physics benchmark harnesses can isolate the road surface
## without changing normal-campaign traffic or non-collision lane policy.
func set_vehicle_contacts_enabled(value:bool)->void:
	_contacts_enabled=value


func _draw(i:int,count:Array,basis:Basis,position:Vector3,color:Color)->void:
	_layout[i].set_instance_transform(count[i],Transform3D(basis,position))
	_layout[i].set_instance_color(count[i],color)
	count[i]+=1


func debug_snapshot()->Dictionary:
	var ids:=PackedInt32Array()
	for actor:Dictionary in _actors:
		ids.append(int(actor.id))
	return {"actors":ids,"batches":_layout.size(),"first_tick_usec":_first_tick_usec,
		"visible":_layout[0].visible_instance_count if not _layout.is_empty() else 0}
