extends Node3D

const Router := preload("res://ff27/scripts/rochester/rochester_router.gd")
const Traffic := preload("res://ff27/scripts/rochester/rochester_road_traffic.gd")
const Policy := preload("res://ff27/scripts/rochester/rochester_speed_policy.gd")
const Demand := preload("res://ff27/scripts/rochester/rochester_traffic_model.gd")
const Signals := preload("res://ff27/scripts/roads/rochester_signal_network.gd")

class SignalFixture extends Node:
	var permission:="stop"
	func stop_ahead(position:Vector3,heading:Vector3,source:StringName,turn:StringName)->Dictionary:
		var remaining:=120.0-position.x
		if heading.x<0.85 or source!=&"lane" or remaining< -2.0 or remaining>80.0:
			return {}
		return {"distance_m":remaining,"permission":permission,"county_id":"fixture","approach_id":"lane",
			"yield_for_crossing":false}
	func movement_at(source:StringName,turn:StringName)->Dictionary:
		if source!=&"lane":
			return {}
		return {"stop_from":Vector3(120,4,0),"stop_to":Vector3(120,4,3.4),
			"heading":Vector3.RIGHT,"permission":"proceed"}

var _passes:=0
var _failed:=0


func _expect(ok:bool,description:String)->void:
	if not ok:
		_failed+=1
		push_error(description)
	else:
		_passes+=1


func _road(a:Vector2,b:Vector2,id:String,direction:String,grade:=0.0)->Array:
	return [a.x,a.y,b.x,b.y,grade,grade,4.1,"Fixture Road",direction,id]


func _ready()->void:
	var router:=Router.new()
	var rows:Array=[]
	for z:int in range(-6,8):
		for x:int in range(-8,9):
			rows.append(_road(Vector2(x*64,z*64),Vector2((x+1)*64,z*64),"grid","FT"))
		rows.append(_road(Vector2(0,z*64),Vector2(0,(z+1)*64),"connector",""))
	rows.append(_road(Vector2(0,-6),Vector2(150,-6),"overpass","FT",1.0))
	rows.append(_road(Vector2(0,0),Vector2(150,0),"bad level connection","FT",1.0))
	_expect(router.build({"0,0":rows},func(p:Vector2,grade:float,road:String)->float:
		return 4.0+7.0*grade,8.0),"router build")
	var ids:=router.traffic_arcs_near(Vector2.ZERO,25.0,200.0)
	_expect(ids.size()>28,"traffic finds nearby segments via the route index")
	var arc:Dictionary=router.traffic_arc(ids[0])
	_expect(router.traffic_arc(int(arc.id)^1).is_empty(),"forward-only graph does not emit opposing lane")
	var arc_pose:=router.traffic_pose(arc,float(arc.length)*0.5)
	_expect(is_equal_approx(arc_pose.y,4.0),"lane uses live road-deck height callback")
	var route:=router.route(Vector3(0,4,0),Vector2(384,0),4.0)
	_expect(route.status=="ok" and route.source_ids.size()==route.points.size()-1 and route.lane_offsets_m.size()==route.source_ids.size() and route.route_segments.size()==route.source_ids.size(),"GPS source/lane alignment matches every route leg")
	var local_two_way:=_road(Vector2.ZERO,Vector2(100,0),"local","")
	_expect(Router._lane_offset(local_two_way,true,0.5,0)>1.0 and Router._lane_offset(local_two_way,false,0.5,0)>1.0,
		"both orientations drive right of their travel direction on a two-way road")
	_expect(str(router.route_segment_row(route.route_segments[0])[9])==route.source_ids[0],"GPS speed projection reads shared source row")
	# No XZ coincidence can connect to a different grade.
	for u:int in ids:
		var current:=router.traffic_arc(u)
		for v:int in router.traffic_successors(u):
			var successor:=router.traffic_arc(v)
			_expect(is_equal_approx(current.grade_to,successor.grade_from),"directional port must preserve grade")
	var signal_node:=SignalFixture.new()
	add_child(signal_node)
	var control:=Traffic.new()
	add_child(control)
	var loaded:=false
	control.configure(router,signal_node,Policy.new(),func(p:Vector3)->bool:return loaded)
	var arm:=Signals.traffic_stop_bar(signal_node,Vector3(100,4,1.7),Vector3.RIGHT,&"lane",&"through")
	_expect(is_equal_approx(float(arm.distance_m),20.0),"detect physical stop bar")
	_expect(Signals.traffic_stop_bar(signal_node,Vector3(100,11,1.7),Vector3.RIGHT,&"lane",&"through").is_empty(),"no signal on another deck")
	_expect(Signals.traffic_stop_bar(signal_node,Vector3(100,4,1.7),Vector3.LEFT,&"lane",&"through").is_empty(),"no red in opposite direction")
	var brake:=control.constraints(Vector3(115,4,1.7),Vector3.RIGHT,9.0,&"through",&"lane")
	_expect(float(brake.speed_mps)<5.0,"red phase brakes to stop")
	signal_node.permission="clear"
	_expect(is_inf(float(control.constraints(Vector3(114,4,1.7),Vector3.RIGHT,15.0,&"through",&"lane").speed_mps)),"yellow clears committed fast approach")
	_expect(is_finite(float(control.constraints(Vector3(100,4,1.7),Vector3.RIGHT,7.0,&"through",&"lane").speed_mps)),"yellow stops when braking room exists")
	signal_node.permission="proceed"
	control.crossing_occupied=func(id:String,source:StringName)->bool:return id=="fixture" and source==&"lane"
	_expect(is_finite(float(control.constraints(Vector3(112,4,1.7),Vector3.RIGHT,7.0,&"right",&"lane").speed_mps)),"active crossing blocks turn on green")
	var seed_eye:=Vector3(-100,4,60)
	control.tick(0.0,seed_eye)
	var start:=control.debug_snapshot()
	_expect(start.actors.size()>=12 and start.actors.size()<=24 and start.batches==7,"bounded seeded population and draw batches: "+str(start))
	_expect(start.visible==0,"unloaded tile never draws a floating vehicle")
	control._sync_contacts({701:{"transform":Transform3D(Basis.IDENTITY,Vector3(14,4,0)),"distance":14.0},
		702:{"transform":Transform3D(Basis.IDENTITY,Vector3(5,4,0)),"distance":5.0}})
	var stable_slot:=control._contact_ids.find(701)
	_expect(stable_slot>=0 and not control._contact_ids.has(702),"contacts cannot appear inside the player")
	control._sync_contacts({701:{"transform":Transform3D(Basis.IDENTITY,Vector3(15,4,0)),"distance":15.0}})
	_expect(control._contact_ids.find(701)==stable_slot,"vehicle keeps contact shape while moving")
	control._sync_contacts({703:{"transform":Transform3D(Basis.IDENTITY,Vector3(31,4,0)),"distance":31.0}})
	_expect(control._contact_ids[stable_slot]==-1 and control._contact_ids.has(703),"retired collider does not jump onto a new car")
	var seen:=PackedInt32Array()
	for actor:Dictionary in control._actors:
		seen.append(int(actor.id))
	var original_position:Vector3=control._actors[0].pose
	for i in 100:
		control.tick(0.12,seed_eye+Vector3(float(i)*0.65,0.0,0.0))
	var again:=control.debug_snapshot()
	_expect(again.actors.has(seen[0]),"actor identity retained while streaming around the observer")
	_expect(original_position.distance_to(control._actors[0].pose)>4.0,"actor actually drives its route")
	_expect(again.actors.size()<=Traffic.MAX_ACTORS,"longer drive remains bounded")
	var check:Dictionary=control._actors[0]
	var heading:Vector3=check.heading
	var behind:=Vector3(check.pose)-heading*7.4
	var lead:=control.constraints(behind,heading,14.0)
	_expect(float(lead.lead_distance_m)<8.0 and float(lead.speed_mps)<14.0,"player constraints detect and pace a lead car")
	control.tick(0.12,Vector3(3600,4,2100))
	_expect(not control.debug_snapshot().actors.has(seen[0]),"teleport reseeds rather than carrying stale cars across the map")
	var y:=Demand.activity_for(rows[0],1,480)
	_expect(is_finite(y) and y>=0.0,"ambient demand reads the same overlay formula")
	print("Rochester road traffic: %d passed, %d failed"%[_passes,_failed])
	get_tree().quit(1 if _failed else 0)
