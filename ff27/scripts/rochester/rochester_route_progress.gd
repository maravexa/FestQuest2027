## Monotonic progress along a routed polyline. Keeps grade in the match so a
## car underneath the next waypoint is not credited as driving on its bridge.
extends RefCounted

const OFF_ROUTE_M := 24.0
const OFF_ROUTE_HEIGHT_M := 3.4
const ARRIVAL_M := 12.0
const TIP_MIN_M := 8.0
const TIP_MIN_ANGLE := deg_to_rad(32.0)
const FEET_PER_METRE := 3.280839895
var points := PackedVector2Array()
var _heights := PackedFloat32Array()
var _names := PackedStringArray()
var _distances := PackedFloat32Array()
var _turns: Array[Dictionary] = []
var _leg := 0
var _travel_m := 0.0
var length_m := 0.0


func assign(result: Dictionary) -> void:
	points=result.get("points",PackedVector2Array())
	_heights=result.get("heights",PackedFloat32Array())
	_names=result.get("road_names",PackedStringArray())
	_distances.clear()
	_turns.clear()
	length_m=0.0
	_leg=0
	_travel_m=0.0
	if points.is_empty():
		return
	_distances.append(0.0)
	for i in range(1,points.size()):
		length_m+=points[i-1].distance_to(points[i])
		_distances.append(length_m)
	for i in range(1,points.size()-1):
		var before:=_look_offset(i,-1,TIP_MIN_M)
		var after:=_look_offset(i,1,TIP_MIN_M)
		var from:=before.direction_to(points[i])
		var to:=points[i].direction_to(after)
		if from==Vector2.ZERO or to==Vector2.ZERO:
			continue
		var angle:=from.angle_to(to)
		var incoming:=_names[i-1] if i-1<_names.size() else ""
		var outgoing:=_names[i] if i<_names.size() else ""
		# Road names often survive a normal curve; prefer signs at actual
		# route-name changes, but keep a sharp turn without a known name.
		if absf(angle)<TIP_MIN_ANGLE or (incoming==outgoing and not outgoing.is_empty() and absf(angle)<deg_to_rad(62.0)):
			continue
		var turn:="U-turn" if absf(angle)>deg_to_rad(146.0) else ("Right" if angle>0.0 else "Left")
		if not _turns.is_empty() and _distances[i]-float(_turns[-1].at)<18.0:
			continue
		_turns.append({"at":_distances[i],"turn":turn,"road":outgoing})


func _look_offset(i:int,step:int,distance:float)->Vector2:
	var j:=i
	while j+step>=0 and j+step<points.size():
		j+=step
		var t:=absf(_distances[j]-_distances[i])
		if t>=distance:
			var near:=j-step
			var prior:=absf(_distances[near]-_distances[i])
			return points[near].lerp(points[j],clampf((distance-prior)/maxf(0.001,t-prior),0.0,1.0))
	return points[j]


func sample(position:Vector3)->Dictionary:
	if points.is_empty():
		return {"off_route":true,"arrived":false,"remaining":0.0}
	var p:=Vector2(position.x,position.z)
	if points.size()==1:
		var miss:=p.distance_to(points[0])
		var dy:=_height_delta(position.y,0,0,0.0)
		return {"off_route":miss>OFF_ROUTE_M or dy>OFF_ROUTE_HEIGHT_M,
			"arrived":miss<=ARRIVAL_M and dy<=OFF_ROUTE_HEIGHT_M,"remaining":miss}
	var best:=INF
	var best_lateral:=INF
	var best_height:=INF
	var found_leg:=_leg
	var found_distance:=_travel_m
	for i in range(maxi(0,_leg-2),mini(points.size()-1,_leg+32)):
		var delta:=points[i+1]-points[i]
		var t:=clampf((p-points[i]).dot(delta)/maxf(0.000001,delta.length_squared()),0.0,1.0)
		var lateral:=p.distance_to(points[i]+delta*t)
		var dy:=_height_delta(position.y,i,i+1,t)
		var station:=lerpf(_distances[i],_distances[i+1],t)
		var penalty:=0.012*maxf(_travel_m-station,0.0)+0.065*maxf(station-_travel_m-38.0,0.0)
		var score:=lateral+dy*2.25+penalty
		if score<best:
			best=score
			best_lateral=lateral
			best_height=dy
			found_leg=i
			found_distance=station
	var off_route:=best_lateral>OFF_ROUTE_M or best_height>OFF_ROUTE_HEIGHT_M
	if not off_route:
		_travel_m=maxf(_travel_m,found_distance)
		_leg=maxi(_leg,found_leg)
	var remaining:=maxf(0.0,length_m-_travel_m)
	var arrived:=not off_route and remaining<=ARRIVAL_M and p.distance_to(points[-1])<=ARRIVAL_M
	return {"off_route":off_route,"arrived":arrived,"remaining":remaining,"traveled":_travel_m,"leg":_leg}


func _height_delta(y:float,a:int,b:int,t:float)->float:
	if _heights.size()!=points.size() or not is_finite(_heights[a]) or not is_finite(_heights[b]):
		return 0.0
	return absf(y-lerpf(_heights[a],_heights[b],t))


func remaining_points()->PackedVector2Array:
	if points.size()<2:
		return points
	var clipped:=PackedVector2Array()
	var part:=maxf(_distances[_leg+1]-_distances[_leg],0.001)
	var t:=clampf((_travel_m-_distances[_leg])/part,0.0,1.0)
	clipped.append(points[_leg].lerp(points[_leg+1],t))
	clipped.append_array(points.slice(_leg+1))
	return clipped


func cue()->String:
	for tip:Dictionary in _turns:
		var m:=float(tip.at)-_travel_m
		if m< -4.0:
			continue
		if m>650.0:
			break
		var road:=str(tip.road)
		var action:=str(tip.turn)
		if not road.is_empty() and road!="Connecting Road":
			action+=" onto "+road
		if m>=8.0:
			return "%s · %d ft"%[action,maxi(0,roundi(m*FEET_PER_METRE/10.0)*10)]
		return action
	return "Continue"
