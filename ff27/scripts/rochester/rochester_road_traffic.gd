## Bounded kinematic background traffic. Vehicles own a persistent itinerary,
## model, driver and station; streamed map tiles own none of their state.
extends Node3D

const Router = preload("res://ff27/scripts/rochester/rochester_router.gd")
const Demand = preload("res://ff27/scripts/rochester/rochester_traffic_model.gd")
const Signals = preload("res://ff27/scripts/roads/rochester_signal_network.gd")
const MPH_TO_MPS := 0.44704
const STEP_S := 0.12
const VISUAL_PACK := "res://ff27/assets/vehicles/rochester_sedan/spectral_traffic_lods.scn"
const CIVILIAN_PACK := "res://ff27/assets/vehicles/rochester_sedan/civilian_traffic_lods.scn"
const DRIVER_VIEW := "res://ff27/scripts/rochester/rochester_character_view.gd"
const GROUPS := ["NearPaint","NearTrim","NearGlazing","NearLamps",
	"FarPaint","FarTrim","FarGlazing","FarLamps"]
const NEAR_ENTER_M := 72.0
const NEAR_EXIT_M := 91.0
const NEAR_MAX := 16
const DRIVER_SEAT := Vector3(-0.334,0.728,0.222)
const DRIVER_MAX_ABOVE_SEAT := 0.55
const CIVILIAN_SEAT := Vector3(-0.392,0.702,-0.410)
const CIVILIAN_MAX_ABOVE_SEAT := 0.630
const MAX_ACTORS := 68
const MAX_OBSERVED_ACTORS := 12
const MAX_CRASH_BODIES := 8
const PEDESTRIAN_HITBOX_LAYER := 1 << 10
const FALLING_FIXTURE_LAYER := 1 << 12
const ON_FOOT_PLAYER_HITBOX_LAYER := 1 << 13
const HUMAN_IMPACT_MASK := PEDESTRIAN_HITBOX_LAYER | ON_FOOT_PLAYER_HITBOX_LAYER

# Keep identity keyed to the pooled traffic contact, not to a particular mesh
# or tile. The player vehicle can send this same message to other actors later.
class TrafficContact extends AnimatableBody3D:
	var impact_handler: Callable

	func receive_rochester_vehicle_impact(point: Vector3, normal: Vector3,
			incoming: Vector3, motorcycle: bool) -> void:
		if impact_handler.is_valid():
			impact_handler.call(self, point, normal, incoming, motorcycle)


# Only cars that physically crash are promoted out of the traffic animator.
# All other cars retain cheap, rail-routed movement and instanced visuals.
class CrashedTrafficCar extends RigidBody3D:
	var impact_frame: Dictionary = {}

	func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
		for i in state.get_contact_count():
			var other: Object = state.get_contact_collider_object(i)
			if not is_instance_valid(other):
				continue
			var point := state.get_contact_local_position(i)
			var contact_impulse := state.get_contact_impulse(i)
			var severity := contact_impulse.length() / mass
			if severity < 1.1 or not is_finite(severity):
				continue
			var id := other.get_instance_id()
			var tick := Engine.get_physics_frames()
			if tick - int(impact_frame.get(id, -100)) < 30:
				continue
			impact_frame[id] = tick
			var incoming := -contact_impulse / mass
			if other.has_method("receive_rochester_impact"):
				other.call_deferred("receive_rochester_impact", point, incoming, severity)
			elif other.has_method("apply_rochester_vehicle_contact"):
				other.call_deferred("apply_rochester_vehicle_contact",
					state.get_contact_collider_shape(i), -incoming.normalized(), incoming, false)
			elif other.has_method("receive_rochester_vehicle_impact"):
				other.call_deferred("receive_rochester_vehicle_impact",
					point, -incoming.normalized(), incoming, false)
		if impact_frame.size() > 32:
			impact_frame.clear()
const DETAIL_M := 100.0
# Pilot-only fallback. Full cars and physical contacts remain resident-only.
const PROXY_MIN_M := 155.0
const PROXY_CAP := 12
const DRAW_M := 520.0
const KEEP_M := 720.0
const RESEED_M := 1020.0
const MIN_GAP_M := 6.5
const CAR_HALF_M := 2.15
const STOP_BUFFER_M := 3.0
const STOP_SIGN_HOLD_S := 0.85
const BRAKING := 3.7
const PALETTES := [Color("#b84130"),Color("#375d85"),Color("#aaaeb1"),Color("#282e35"),
	Color("#b3a485"),Color("#50715f"),Color("#c5c8c5"),Color("#73537e")]

var crossing_occupied: Callable
var _router: RefCounted
var _signals: Node
var _west: Node
var _limits: RefCounted
var _posted: RefCounted
var _loaded: Callable
var _visual_support:Callable
var _proxy_batches:Dictionary={}
var _proxy_seen:Dictionary={}
var _proxy_triangles:=0
var _clock: Callable
var _layout: Array[MultiMesh] = []
var _request_made:=false
var _request_failed:=false
var _driver_factory:Script
var _driver_checked:=false
var _driver_scale:=1.0
var _civilian_driver_scale:=1.0
var _driver_batch:=-1
var _civilian_base:=-1
var _civilian_done:=false
var _civilian_install_usec:=-1
var _near_ids:Dictionary={}
var _triangles:Array[int]=[]
var _visual_first_usec:=-1
var _contact: Array[AnimatableBody3D] = []
var _contact_ids:=PackedInt32Array()
var _contacts_enabled:=true
var _crash_bodies: Dictionary = {}
var _actors: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()
var _budget := 0.0
var _spawn_budget := 1.0
var _previous_eye := Vector3.INF
var _interest := Vector3.INF
var _observation := Vector3.INF
var _observation_budget := 0.0
var _player_obstacle := Vector3.INF
var _serial := 0
var _first_tick_usec:=-1
var _positions: Dictionary = {}
var _reservations: Dictionary = {}
var _player_regulatory_stop: Dictionary = {}
var _last_player_control_frame := -100


func configure(router: RefCounted, signals: Node, limits: RefCounted, loaded: Callable,
		posted: RefCounted = null, west: Node = null, clock: Callable = Callable(), visual_support: Callable=Callable()) -> void:
	_router=router
	_signals=signals
	_limits=limits
	_loaded=loaded
	_visual_support=visual_support
	_posted=posted
	_west=west
	_clock=clock
	_rng.seed=411271
	name="RochesterRoadTraffic"


## Called only while the Rochester world is active. Do not pay for build
## meshes, map-wide demand compilation or population during cold load.
func tick(delta: float, eye: Vector3, player_vehicle: Node3D = null, observation := Vector3.INF) -> void:
	if _router==null or not eye.is_finite() or not is_finite(delta) or delta<0.0:
		return
	var begin_usec:=Time.get_ticks_usec() if _first_tick_usec<0 else -1
	if _layout.is_empty():
		_refresh_visuals()
	else:
		if not _civilian_done:
			_refresh_civilian()
		if _driver_batch<0 and not _near_ids.is_empty():
			_mount_driver_batch()
	var teleport:=not _previous_eye.is_finite() or eye.distance_to(_previous_eye)>RESEED_M
	_previous_eye=eye
	_interest=eye
	# An observation camera changes render interest, never the player's
	# continuity anchor or the teleport/vehicle contact tests.
	var opened:bool=observation.is_finite() and (not _observation.is_finite() or observation.distance_squared_to(_observation)>12.0*12.0)
	_observation=observation
	_player_obstacle=player_vehicle.global_position if is_instance_valid(player_vehicle) else eye
	if teleport:
		for body: RigidBody3D in _crash_bodies.values():
			body.queue_free()
		_crash_bodies.clear()
		_actors.clear()
		_reservations.clear()
		_player_regulatory_stop.clear()
		_positions.clear()
		_near_ids.clear()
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
		if _actors_within(eye,KEEP_M)<target:
			# The next tile ring is warm before an actor reaches the visible
			# ring. Late-loaded tiles hide render only, never reset trip state.
			_seed(eye,DRAW_M+15.0,KEEP_M-40.0,2)
	if _observation.is_finite():
		_observation_budget+=delta
		if opened or _observation_budget>=0.45:
			_observation_budget=0.0
			var missing:=MAX_OBSERVED_ACTORS-_actors_within(_observation,DRAW_M)
			if missing>0 and opened:
				_seed(_observation,17.0,160.0,mini(missing,6),true)
				missing=MAX_OBSERVED_ACTORS-_actors_within(_observation,DRAW_M)
			if missing>0:
				_seed(_observation,28.0,DRAW_M-28.0,mini(missing,4 if opened else 2),true)
	if not _layout.is_empty():
		_render(clampf(_budget/STEP_S,0.0,1.0),_observation if _observation.is_finite() else eye)
	if begin_usec>=0:
		_first_tick_usec=Time.get_ticks_usec()-begin_usec


## Shared safety envelope for player and NPCs. Distances are measured from
## vehicle center; unknown signal direction never grants a verified turn.
func constraints(position:Vector3,heading:Vector3,speed_mps:float,turn:StringName=&"through",
		source_approach_id:StringName=&"")->Dictionary:
	var frame:=Engine.get_physics_frames()
	if frame-_last_player_control_frame>3:
		_player_regulatory_stop.clear()
	var elapsed:=maxi(0,frame-_last_player_control_frame)*get_physics_process_delta_time()
	_last_player_control_frame=frame
	return _constraints(position,heading,speed_mps,turn,source_approach_id,-1,
		_player_regulatory_stop,elapsed)


func _constraints(position:Vector3,heading:Vector3,speed:float,turn:StringName,
		source:StringName,ignore:int,stop_state:Dictionary={},dt:float=0.0)->Dictionary:
	var flat:=Vector3(heading.x,0.0,heading.z).normalized()
	if flat.is_zero_approx():
		return {"speed_mps":0.0,"signal_distance_m":INF,"lead_distance_m":INF,"signal":{}}
	var lead:=_lead(position,flat,ignore)
	var sig:Dictionary={}
	var sign:Dictionary={}
	if is_instance_valid(_signals):
		sig=_signals.stop_ahead(position,flat,source,turn)
		sign=_signals.stop_sign_ahead(position,flat,source) if _signals.has_method("stop_sign_ahead") else {}
	if is_instance_valid(_west):
		var ids:Array=[str(source)] if not source.is_empty() else _west.approaches.keys()
		for id:String in ids:
			var cand:=Signals.traffic_stop_bar(_west,position,flat,StringName(id),turn)
			if float(cand.get("distance_m",INF))<float(sig.get("distance_m",INF)):
				sig=cand
				sig.county_id="west_main"
	if sig.get("kind")=="dark_signal":
		# All masts lost: the live phase may keep ticking but cannot grant
		# traffic entry. Reuse the full-stop and crossing-clearance path.
		if float(sig.distance_m)<float(sign.get("distance_m",INF)):
			sign={"key":"dark/%s/%s"%[sig.county_id,sig.approach_id],"kind":"dark_signal",
				"junction":sig.junction_position,"distance_m":sig.distance_m,
				"county_id":sig.county_id,"crossed_source_ids":sig.crossed_source_ids}
		sig={}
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
	# Signals claim their intersection. A stop on an earlier street can
	# still hold a vehicle before the next, separate signal.
	var regulatory_d:=float(sign.get("distance_m",INF))
	if regulatory_d>=float(sig.get("distance_m",INF)) or regulatory_d<0.0:
		stop_state.clear()
	else:
		var waiting:=_stop_dwell(stop_state,sign,speed,dt)
		var crossing:=Vector2(sign.junction)
		var crossing_has_walkers := false
		if sign.get("kind")=="dark_signal" and crossing_occupied.is_valid():
			for crossed: String in sign.crossed_source_ids:
				if bool(crossing_occupied.call(str(sign.county_id),StringName(crossed))):
					crossing_has_walkers = true
					break
		if waiting or crossing_has_walkers or _moving_cross_traffic(position,flat,crossing,ignore):
			var clearance:=regulatory_d-STOP_BUFFER_M
			barrier=minf(barrier,clearance if clearance>0.005 else 0.0)
			desired=minf(desired,sqrt(2.0*BRAKING*barrier))
			sig=sign.duplicate()
			sig["permission"]="stop"
			sig["kind"]=sign.get("kind","stop_sign")
	return {"speed_mps":desired,"signal_distance_m":barrier,"lead_distance_m":lead_d,"signal":sig}


## The same complete-stop gate is used for both the player route and NPCs.
## Hold state belongs to the driver, not the sign or streamed tile.
static func _stop_dwell(state:Dictionary,sign:Dictionary,speed:float,dt:float)->bool:
	if state.get("key","")!=sign.key:
		state["key"]=sign.key
		state["elapsed"]=0.0
		state["released"]=false
	if bool(state.released):
		return false
	var distance:=float(sign.distance_m)
	if distance<=STOP_BUFFER_M+0.95 and distance>=STOP_BUFFER_M-1.55 and speed<=0.35:
		state.elapsed=float(state.elapsed)+clampf(dt,0.0,0.2)
	else:
		state.elapsed=0.0
	if float(state.elapsed)>=STOP_SIGN_HOLD_S:
		state.released=true
	return not bool(state.released)


func _moving_cross_traffic(position:Vector3,heading:Vector3,site:Vector2,ignore:int)->bool:
	var center:=Vector3(site.x,position.y,site.y)
	var cell:=_cell(center)
	for x in range(-2,3):
		for z in range(-2,3):
			for actor:Dictionary in _positions.get(cell+Vector2i(x,z),[]):
				if int(actor.id)==ignore:
					continue
				var gap:=center-Vector3(actor.pose)
				if absf(gap.y)>2.0:
					continue
				var other:Vector3=actor.heading
				var speed:=float(actor.speed)
				var axial:=other.dot(gap)
				if absf(heading.dot(other))<0.72 and speed>1.0 and axial>-5.0 and axial/speed<2.65 \
						and absf(gap.dot(Vector3(-other.z,0.0,other.x)))<6.0:
					return true
	return false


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
		var crash: RigidBody3D = _crash_bodies.get(int(actor.id))
		if is_instance_valid(crash):
			actor.prev = actor.pose
			actor.pose = crash.global_position
			actor.prev_heading = actor.heading
			actor.heading = -crash.global_basis.z
			actor.speed = crash.linear_velocity.length()
			actor.paint_brake = 1.0
			continue
		var hold_after_contact := float(actor.get("crash_hold", 0.0))
		if hold_after_contact > 0.0:
			actor.crash_hold = maxf(0.0, hold_after_contact - dt)
			actor.prev = actor.pose
			actor.speed = 0.0
			actor.paint_brake = 1.0
			continue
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
		var sign_state:Dictionary=actor.get_or_add("regulatory_stop",{})
		var safe:=_constraints(position,heading,float(actor.speed),turn,
			StringName(signal_arc.source_id),int(actor.id),sign_state,dt)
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
		actor.paint_brake=clampf((speed-target)/maxf(0.01,dt)/BRAKING,0.0,1.0)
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
		if _observation.is_finite():
			d=minf(d,_horizontal_distance(actor.pose,_observation))
		# Dead ends can turn around after stopping; never disappear in front
		# of a player inspecting a short public road terminal.
		if not _crash_bodies.has(int(actor.id)) and actor.next.is_empty() and float(actor.stall)>3.0:
			var reverse:Dictionary=_router.traffic_arc(int(actor.arc.id)^1)
			if not reverse.is_empty() and d>DETAIL_M:
				actor.station=float(reverse.length)-float(actor.station)
				actor.arc=reverse
				actor.prior={}
				_choose_next(actor,{})
		if d>KEEP_M or (d>DRAW_M and float(actor.stall)>13.0):
			var body: RigidBody3D = _crash_bodies.get(int(actor.id))
			if is_instance_valid(body):
				body.queue_free()
				_crash_bodies.erase(int(actor.id))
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


func _actors_within(eye:Vector3,radius:float)->int:
	var count:=0
	for actor:Dictionary in _actors:
		if _horizontal_distance(actor.pose,eye)<=radius:
			count+=1
	return count


func _seed(eye:Vector3,min_m:float,max_m:float,count:int,observed:=false)->void:
	var capacity:=MAX_ACTORS+(MAX_OBSERVED_ACTORS if observed or _observation.is_finite() else 0)
	var choices:PackedInt32Array=_router.traffic_arcs_near(Vector2(eye.x,eye.z),min_m,max_m)
	if choices.is_empty():
		return
	var now:=_time()
	var added:=0
	for attempt in mini(144,count*10):
		var arc:Dictionary=_router.traffic_arc(choices[_rng.randi_range(0,choices.size()-1)])
		if float(arc.length)<9.0 or not _traffic_road(arc) or _actors.size()>=capacity:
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
		var h:Vector2=_router.traffic_heading(arc,station)
		var p:=Vector3(h.x,0.0,h.y)
		_serial+=1
		var actor:Dictionary={"id":_serial,"arc":arc,"station":station,"lane":0,"prior":{},
			"pace":pace,"cruise":speed,"speed":speed*0.58,"stall":0.0,"pose":pose,"prev":pose,
			"heading":p,"prev_heading":p,"paint":_rng.randi_range(0,PALETTES.size()-1),
			"driver_profile":_rng.randi_range(0,3)}
		_rng.randi_range(0,3)
		_rng.randi_range(0,2)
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
	var raw:Vector2=_router.traffic_heading(a,station)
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
		var prior_h:Vector2=_router.traffic_heading(prior,float(prior.length))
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


func _refresh_visuals()->void:
	if _request_failed:
		return
	if not _request_made:
		_request_made=true
		_civilian_done=ResourceLoader.load_threaded_request(CIVILIAN_PACK,"PackedScene")!=OK
		if ResourceLoader.load_threaded_request(VISUAL_PACK,"PackedScene")!=OK:
			_request_failed=true
			push_error("Rochester ambient traffic geometry could not be requested")
		return
	var status:=ResourceLoader.load_threaded_get_status(VISUAL_PACK)
	if status==ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		return
	if status!=ResourceLoader.THREAD_LOAD_LOADED:
		_request_failed=true
		push_error("Rochester ambient traffic geometry is unavailable")
		return
	var begin_usec:=Time.get_ticks_usec()
	var pack:=ResourceLoader.load_threaded_get(VISUAL_PACK) as PackedScene
	if pack==null or not _mount_visual_pack(pack):
		_request_failed=true
		push_error("Rochester ambient traffic geometry has an incomplete LOD pack")
		return
	_build_contacts()
	_visual_first_usec=Time.get_ticks_usec()-begin_usec


func _refresh_civilian()->void:
	var status:=ResourceLoader.load_threaded_get_status(CIVILIAN_PACK)
	if status==ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		return
	_civilian_done=true
	if status!=ResourceLoader.THREAD_LOAD_LOADED:
		return
	var begin_usec:=Time.get_ticks_usec()
	var pack:=ResourceLoader.load_threaded_get(CIVILIAN_PACK) as PackedScene
	var base:=_layout.size()
	if pack!=null and _mount_visual_pack(pack,"Civilian"):
		_civilian_base=base
		_civilian_install_usec=Time.get_ticks_usec()-begin_usec


func _is_civilian(id:int)->bool:
	# No separate draw randomization: identity persists across views and tiles.
	return posmod(id,10)<7


func _mount_visual_pack(pack:PackedScene,prefix:String="")->bool:
	# Instantiated once outside the tree to unwrap immutable baked meshes.
	# Nothing is duplicated, loaded, decimated, or attached per vehicle.
	var template:=pack.instantiate()
	var meshes:Array[Mesh]=[]
	for label:String in GROUPS:
		var part:=template.get_node_or_null(NodePath(label)) as MeshInstance3D
		if part==null or part.mesh==null or part.mesh.get_surface_count()!=1:
			template.free()
			return false
		meshes.append(part.mesh)
	template.free()
	for i in GROUPS.size():
		_batch(prefix+GROUPS[i],meshes[i],NEAR_MAX if i<4 else MAX_ACTORS+MAX_OBSERVED_ACTORS)
	return true


func _mount_driver_batch()->void:
	# Keep character assets lazy until someone can actually see a driver.
	if not _driver_checked:
		_driver_checked=true
		if ResourceLoader.exists(DRIVER_VIEW,"GDScript"):
			_driver_factory=load(DRIVER_VIEW) as Script
	if _driver_factory==null:
		return
	var mesh:Mesh=_driver_factory.call("driver_mesh")
	if mesh!=null:
		# The seated source can have a taller character preset than this
		# coupe roof clearance; fit the complete silhouette, not its head alone.
		var above_seat:=mesh.get_aabb().end.y
		_driver_scale=minf(1.0,DRIVER_MAX_ABOVE_SEAT/maxf(0.01,above_seat))
		_civilian_driver_scale=minf(1.0,CIVILIAN_MAX_ABOVE_SEAT/maxf(0.01,above_seat))
		_driver_batch=_layout.size()
		_batch("NearDrivers",mesh,NEAR_MAX)


func _build_contacts()->void:
	var shape:=BoxShape3D.new()
	shape.size=Vector3(1.72,1.1,4.13)
	for i in 18:
		var hazard:=TrafficContact.new()
		hazard.impact_handler = _on_traffic_contact
		hazard.name="TrafficContact_%d"%i
		hazard.sync_to_physics=false
		hazard.collision_layer=0
		hazard.collision_mask=0
		add_child(hazard)
		var collider:=CollisionShape3D.new()
		collider.position.y=0.62
		collider.shape=shape
		hazard.add_child(collider)
		var pedestrian_overlap := Area3D.new()
		pedestrian_overlap.collision_layer = 0
		pedestrian_overlap.collision_mask = 0
		pedestrian_overlap.monitorable = false
		var overlap_hull := CollisionShape3D.new()
		overlap_hull.position = collider.position
		overlap_hull.shape = shape
		pedestrian_overlap.add_child(overlap_hull)
		hazard.add_child(pedestrian_overlap)
		pedestrian_overlap.body_entered.connect(_on_traffic_pedestrian_overlap.bind(hazard))
		_contact.append(hazard)
		_contact_ids.append(-1)


func _on_traffic_pedestrian_overlap(pedestrian: Node3D, contact: AnimatableBody3D) -> void:
	var slot := _contact.find(contact)
	if slot < 0 or not pedestrian.has_method("receive_rochester_impact"):
		return
	var id := int(_contact_ids[slot])
	for actor: Dictionary in _actors:
		if int(actor.id) != id:
			continue
		var speed := float(actor.speed)
		if speed < 2.7:
			return
		var forward := Vector3(actor.heading).normalized()
		# Tests the moving front/corner rather than an NPC walking into a
		# slow/stationary car's rear while waiting at a crossing.
		if (pedestrian.global_position - contact.global_position).dot(forward) > -0.45:
			pedestrian.call_deferred("receive_rochester_impact",
				pedestrian.global_position + Vector3.UP * 0.5, forward * speed, speed)
		return


func _on_traffic_contact(contact: AnimatableBody3D, point: Vector3, normal: Vector3,
		incoming: Vector3, motorcycle: bool) -> void:
	var slot := _contact.find(contact)
	if slot < 0 or not incoming.is_finite() or not normal.is_finite():
		return
	var id := int(_contact_ids[slot])
	var closing := maxf(0.0, -normal.dot(incoming))
	if id < 0 or closing < 2.0 or _crash_bodies.has(id):
		return
	for actor: Dictionary in _actors:
		if int(actor.id) != id:
			continue
		# Full pool still gains a stopped car on its real route; it doesn't
		# displace an existing physical collision or disappear under the camera.
		if _crash_bodies.size() >= MAX_CRASH_BODIES:
			actor.crash_hold = 1.8
			actor.speed = 0.0
			return
		var body := CrashedTrafficCar.new()
		body.name = "CrashedTraffic_%d" % id
		body.mass = 10.0
		body.collision_layer = 1
		body.collision_mask = 1 | HUMAN_IMPACT_MASK | FALLING_FIXTURE_LAYER
		body.continuous_cd = true
		body.contact_monitor = true
		body.max_contacts_reported = 6
		body.linear_damp = 1.15
		body.angular_damp = 2.0
		var material := PhysicsMaterial.new()
		material.bounce = 0.30
		material.friction = 0.62
		body.physics_material_override = material
		var collider := contact.get_child(0) as CollisionShape3D
		var hull := CollisionShape3D.new()
		hull.position = collider.position
		hull.shape = collider.shape
		body.add_child(hull)
		var old_pose := contact.global_transform
		contact.collision_layer = 0
		(contact.get_child(1) as Area3D).collision_mask = 0
		_contact_ids[slot] = -1
		add_child(body)
		body.global_transform = old_pose
		_crash_bodies[id] = body
		var carried := Vector3(actor.heading) * float(actor.speed)
		body.linear_velocity = carried * 0.62 - normal * minf(12.0, closing * (0.11 if motorcycle else 0.48))
		if point.is_finite():
			var lever := (point - (old_pose.origin + Vector3.UP * hull.position.y)).limit_length(2.0)
			body.angular_velocity = lever.cross(-normal).limit_length(2.0) * minf(2.0, closing * 0.09)
		return


func _visual_batch(label:String,mesh:Mesh,count:int)->MultiMesh:
	var mm:=MultiMesh.new()
	mm.transform_format=MultiMesh.TRANSFORM_3D
	mm.use_colors=true
	mm.use_custom_data=label.ends_with("Lamps")
	mm.mesh=mesh
	mm.instance_count=count
	mm.visible_instance_count=0
	mm.custom_aabb=AABB(Vector3(-13500,-200,-16000),Vector3(27000,1500,30000))
	var instance:=MultiMeshInstance3D.new()
	instance.name=label
	instance.multimesh=mm
	instance.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_ON if label.ends_with("NearPaint") or label.ends_with("NearTrim") \
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)
	return mm


func _batch(label:String,mesh:Mesh,count:int)->void:
	_layout.append(_visual_batch(label,mesh,count))
	var total:=0
	if mesh is ArrayMesh:
		for index in mesh.get_surface_count():
			total+=mesh.surface_get_array_index_len(index)/3
	_triangles.append(total)


func _render(t:float,eye:Vector3)->void:
	var count:Array=[]
	count.resize(_layout.size())
	count.fill(0)
	var contact_forms:Dictionary={}
	var visible:Array[Dictionary]=[]
	var near:Array[Dictionary]=[]
	var proxies:Array[Dictionary]=[]
	for actor:Dictionary in _actors:
		var civilian:=_is_civilian(int(actor.id))
		if civilian and not _civilian_done:
			continue # Do not flicker from a visible sports car to a sedan.
		var crash: RigidBody3D = _crash_bodies.get(int(actor.id))
		var physical := is_instance_valid(crash)
		var at:=crash.global_position if physical else Vector3(actor.prev).lerp(Vector3(actor.pose),t)+Vector3.UP*0.035
		var dist:=_horizontal_distance(at,eye)
		var player_dist:=_horizontal_distance(at,_interest)
		var contact:=_contacts_enabled and not physical and player_dist<DETAIL_M+16.0
		if dist>DRAW_M and not contact:
			continue
		var resident:=not _loaded.is_valid() or bool(_loaded.call(at))
		var f:=Vector3(actor.prev_heading).lerp(Vector3(actor.heading),t).normalized()
		var basis:=crash.global_basis if physical else Basis.looking_at(f,Vector3.UP)
		if contact and resident:
			contact_forms[int(actor.id)]={"transform":Transform3D(basis,at),"distance":player_dist}
		if dist>DRAW_M or (not resident and (physical or dist<PROXY_MIN_M or not _visual_support.is_valid()
				or not bool(_visual_support.call(at,actor.arc)))):
			continue
		var entry:Dictionary={"at":at,"basis":basis,"actor":actor,"dist":dist,"id":actor.id,
			"civilian":civilian and _civilian_base>=0}
		if not resident:
			# Use exactly the same ID, mesh family, paint, heading and lamp
			# state as the resident branch. No collider, trim, or driver.
			proxies.append(entry)
			continue
		visible.append(entry)
		var was_near:=_near_ids.has(int(actor.id))
		if dist<(NEAR_EXIT_M if was_near else NEAR_ENTER_M):
			entry.quality=dist*(0.78 if was_near else 1.0)
			near.append(entry)
	near.sort_custom(func(a:Dictionary,b:Dictionary)->bool:
		return float(a.quality)<float(b.quality) if a.quality!=b.quality else int(a.id)<int(b.id))
	_near_ids.clear()
	for i in mini(NEAR_MAX,near.size()):
		_near_ids[int(near[i].id)]=true
	for entry:Dictionary in visible:
		var at:Vector3=entry.at
		var basis:Basis=entry.basis
		var actor:Dictionary=entry.actor
		var near_view:=_near_ids.has(int(entry.id))
		var civilian:=bool(entry.civilian)
		var base:=(_civilian_base if civilian else 0)+(0 if near_view else 4)
		_draw(base,count,basis,at,PALETTES[int(actor.paint)])
		_draw(base+1,count,basis,at,Color.WHITE)
		_draw(base+2,count,basis,at,Color.WHITE)
		var lamp:int=count[base+3]
		_draw(base+3,count,basis,at,Color.WHITE)
		var braking:=float(actor.speed)<1.0 or float(actor.get("paint_brake",0.0))>0.2
		_layout[base+3].set_instance_custom_data(lamp,Color(1.0 if braking else 0.0,0.0,0.0,1.0))
		if near_view and _driver_batch>=0:
			var seat:=CIVILIAN_SEAT if civilian else DRIVER_SEAT
			var driver_scale:=_civilian_driver_scale if civilian else _driver_scale
			_draw(_driver_batch,count,basis.scaled_local(Vector3.ONE*driver_scale),at+basis*seat,Color.WHITE)
	for i in _layout.size():
		_layout[i].visible_instance_count=count[i]
	_sync_contacts(contact_forms)
	_render_proxies(proxies)


func _render_proxies(entries:Array[Dictionary])->void:
	_proxy_seen.clear()
	_proxy_triangles=0
	var counts:={}
	entries.sort_custom(func(a:Dictionary,b:Dictionary)->bool:
		return a.dist<b.dist if a.dist!=b.dist else int(a.id)<int(b.id))
	for i in mini(PROXY_CAP,entries.size()):
		var entry:Dictionary=entries[i]
		var civilian:bool=entry.civilian
		var family:=&"civilian" if civilian else &"spectral"
		var base:=(_civilian_base if civilian else 0)+4
		var pack:Dictionary=_proxy_batches.get(family,{})
		if pack.is_empty():
			# Immutable meshes already loaded into the resident far tier.
			# Lazy allocation avoids creating any pilot batches during boot.
			var prefix:="ParkProxyCivilian" if civilian else "ParkProxySpectral"
			pack={"paint":_visual_batch(prefix+"Paint",_layout[base].mesh,PROXY_CAP),
				"lamps":_visual_batch(prefix+"Lamps",_layout[base+3].mesh,PROXY_CAP),
				"triangles":_triangles[base]+_triangles[base+3]}
			_proxy_batches[family]=pack
		var index:=int(counts.get(family,0))
		counts[family]=index+1
		var actor:Dictionary=entry.actor
		var pose:=Transform3D(entry.basis,entry.at)
		var paint_index:=int(actor.paint)
		var paint:MultiMesh=pack.paint
		var lamps:MultiMesh=pack.lamps
		paint.set_instance_transform(index,pose)
		paint.set_instance_color(index,PALETTES[paint_index])
		lamps.set_instance_transform(index,pose)
		lamps.set_instance_color(index,Color.WHITE)
		var braking:=float(actor.speed)<1.0 or float(actor.get("paint_brake",0.0))>0.2
		lamps.set_instance_custom_data(index,Color(1.0 if braking else 0.0,0.0,0.0,1.0))
		_proxy_triangles+=int(pack.triangles)
		_proxy_seen[int(entry.id)]={"pose":pose,"paint":paint_index,"family":family,"braking":braking}
	for family:StringName in _proxy_batches:
		var pack:Dictionary=_proxy_batches[family]
		pack.paint.visible_instance_count=int(counts.get(family,0))
		pack.lamps.visible_instance_count=int(counts.get(family,0))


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
			_contact[i].get_child(1).set_deferred("collision_mask",0)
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
		_contact[slot].get_child(1).set_deferred("collision_mask",HUMAN_IMPACT_MASK)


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
	var near_count: int=_layout[0].visible_instance_count if not _layout.is_empty() else 0
	var far_count: int=_layout[4].visible_instance_count if not _layout.is_empty() else 0
	var driver_count: int=_layout[_driver_batch].visible_instance_count if _driver_batch>=0 else 0
	var near_civ: int=_layout[_civilian_base].visible_instance_count if _civilian_base>=0 else 0
	var far_civ: int=_layout[_civilian_base+4].visible_instance_count if _civilian_base>=0 else 0
	var drawn:=0
	for i in _layout.size():
		drawn+=_triangles[i]*_layout[i].visible_instance_count
	return {"actors":ids,"batches":_layout.size(),"first_tick_usec":_first_tick_usec,
		"visual_install_usec":_visual_first_usec,"visual_failed":_request_failed,
		"civilian_install_usec":_civilian_install_usec,"civilian_ready":_civilian_base>=0,
		"visible":near_count+far_count+near_civ+far_civ,"near":near_count+near_civ,"far":far_count+far_civ,
		"drivers":driver_count,"near_civilian":near_civ,"far_civilian":far_civ,
		"near_spectral":near_count,"far_spectral":far_count,
		"visible_triangles":drawn,"triangles_by_mesh":_triangles.duplicate(),
		"observer_actors":_actors_within(_observation,DRAW_M) if _observation.is_finite() else 0,
		"park_proxy_ids":_proxy_seen.duplicate(true),"park_proxy_triangles":_proxy_triangles,
		"park_proxy_batches":_proxy_batches.size()*2}
