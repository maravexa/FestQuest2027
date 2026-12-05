## Player guidance consumes GPS geometry and the same street traffic policy as
## ambient vehicles. It supplies inputs/targets; the existing vehicle owns physics.
extends RefCounted

const MAX_SNAP_M := 10.0
const MPH_TO_MPS := 0.44704
const AHEAD_M := 50.0
var active := false
var status := ""
var _points := PackedVector2Array()
var _heights := PackedFloat32Array()
var _offsets := PackedFloat32Array()
var _limits := PackedInt32Array()
var _ids := PackedStringArray()
var _i := 0
var _signal_turn: StringName=&"through"

func begin(route: Dictionary, vehicle_pos: Vector3, facing: Vector3) -> bool:
	active=false
	status="Set a road waypoint"
	match route.get("status","no_waypoint"):
		"ok": pass
		"off_road_start":
			status="Start from a mapped road"
			return false
		"no_waypoint": return false
		_:
			status="No drivable GPS route"
			return false
	_points=route.get("points",PackedVector2Array())
	_heights=route.get("heights",PackedFloat32Array())
	_offsets=route.get("lane_offsets_m",PackedFloat32Array())
	_limits=route.get("speed_limits_mph",PackedInt32Array())
	_ids=route.get("source_ids",PackedStringArray())
	_i=0
	_signal_turn=&"through"
	if _points.size()<2 or _points[0].distance_to(Vector2(vehicle_pos.x,vehicle_pos.z))>MAX_SNAP_M:
		status="Start from a mapped road"
		return false
	if _heights.size()==_points.size() and absf(vehicle_pos.y-_heights[0])>4.0:
		status="Start on the route’s road deck"
		return false
	if Vector2(facing.x,facing.z).dot(_points[0].direction_to(_points[1]))<0.15:
		status="Face the route direction first"
		return false
	active=true
	status="Autopilot"
	return true

func has_route_limits() -> bool:
	return _limits.size()==_points.size()-1


func cancel(reason: String = "") -> void:
	active=false
	status=reason
	_signal_turn=&"through"

func turn() -> StringName:
	return _signal_turn if active else &"through"

func command(pos: Vector3, facing: Vector3, velocity_mps: float, limit_mph: int, resolver: Callable) -> Dictionary:
	if not active:
		return {}
	var at:=Vector2(pos.x,pos.z)
	var nearest:=INF
	var chosen:=_i
	var foot:=at
	for i in range(_i,mini(_i+18,_points.size()-1)):
		var candidate:=Geometry2D.get_closest_point_to_segment(at,_points[i],_points[i+1])
		var error:=candidate.distance_squared_to(at)
		if _heights.size()==_points.size():
			var t:=clampf(candidate.distance_to(_points[i])/maxf(0.01,_points[i].distance_to(_points[i+1])),0,1)
			var y:=lerpf(_heights[i],_heights[i+1],t)
			error+=pow(maxf(0,absf(y-pos.y)-1.0)*2.0,2)
		if error<nearest:
			chosen=i
			nearest=error
			foot=candidate
	_i=chosen
	if nearest>MAX_SNAP_M*MAX_SNAP_M:
		cancel("Autopilot off: left route")
		return {}
	var v:=maxf(velocity_mps,0.0)
	var lookahead:=clampf(5.5+0.63*v,5.5,22.0)
	var walked := 0.0
	var target:=_points[-1]
	var selected_heading:=_points[_i].direction_to(_points[_i+1])
	var next_at:=foot
	var end_dist:=INF
	var turn_angle:=0.0
	var turn_dist:=INF
	var previous:=selected_heading
	var bend:=0.0
	if has_route_limits():
		limit_mph=_limits[_i]
	var route_limit:=float(limit_mph)*MPH_TO_MPS
	for i in range(_i,_points.size()-1):
		var next:=_points[i+1]
		var length:=next_at.distance_to(next)
		var axis:=_points[i].direction_to(next)
		if i>_i:
			if has_route_limits() and _limits[i]>0:
				# Enter a lower signed speed zone at its speed, not one HUD tick after it.
				var lower:=float(_limits[i])*MPH_TO_MPS
				route_limit=minf(route_limit,sqrt(lower*lower+2.0*2.5*maxf(0.0,walked-1.0)))
			var angular:=previous.angle_to(axis)
			bend=maxf(bend,absf(angular)/(1.0+walked/25.0))
			if turn_dist==INF and absf(angular)>=deg_to_rad(21.0):
				turn_angle=angular
				turn_dist=walked
		if walked<=lookahead and walked+length>=lookahead and length>0.0001:
			target=next_at.lerp(next,(lookahead-walked)/length)
			var lane:=float(_offsets[i]) if i<_offsets.size() else 0.0
			target+=Vector2(-axis.y,axis.x)*lane
		walked+=length
		if i==_points.size()-2:
			end_dist=walked
		if walked>AHEAD_M:
			break
		previous=axis
		next_at=next
	var finishing:=end_dist<2.6
	if finishing and v<0.37:
		cancel("Autopilot: arrived")
		return {"target_speed_mps":0.0,"steer":0.0}
	_signal_turn=(&"right" if turn_angle>0.0 else &"left") if turn_dist<clampf(2.3*v,14.0,45.0) else &"through"
	var requested := route_limit
	var source := StringName(_ids[_i]) if _i<_ids.size() else &""
	var road_control: Dictionary=resolver.call(pos,facing,v,_signal_turn,source) if resolver.is_valid() else {}
	requested=minf(requested,float(road_control.get("speed_mps",INF)))
	if end_dist!=INF:
		requested=minf(requested,sqrt(2.0*2.0*maxf(0.0,end_dist-1.4)))
	if finishing:
		requested=0.0
	if bend>0.12:
		requested=minf(requested,lerpf(14.0,4.0,clampf(bend/1.25,0,1)))
	var to:=target-at
	if to.length_squared()<0.1:
		to=selected_heading
	var forward:=Vector2(facing.x,facing.z).normalized()
	var yaw:=forward.angle_to(to.normalized())
	var steer:=clampf(yaw*(2.3+v*0.055),-1.0,1.0)
	var signal_distance:=float(road_control.get("signal_distance_m",INF))
	var lead_distance:=float(road_control.get("lead_distance_m",INF))
	if signal_distance<INF:
		status="Autopilot: stop sign" if road_control.get("signal",{}).get("kind","")=="stop_sign" else "Autopilot: signal"
	elif lead_distance<16.0:
		status="Autopilot: following traffic"
	elif limit_mph<=0:
		status="Autopilot: no road limit"
	else:
		status="Autopilot"
	return {"target_speed_mps":maxf(0,requested),"steer":steer,"braking":v>requested+0.4}

