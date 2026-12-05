extends Node
const Pilot := preload("res://ff27/scripts/rochester/rochester_vehicle_autopilot.gd")
const Walker := preload("res://ff27/scripts/rochester/rochester_ambient_pedestrians.gd")
var bad:=0

class SignalsFixture extends Node:
	var walk:=false
	var loaded: Dictionary={"one":true}
	var sites:Dictionary={"one":{"center":Vector3.ZERO,"plan":{"crossings":[{"source_id":"A","a":Vector3(-3,0,0),"b":Vector3(3,0,0),"distance_m":6.0}]}}}
	func pedestrian_at(_site: String,_approach: StringName) -> Dictionary:
		return {"may_enter":walk,"may_clear":walk}

func _ready() -> void:
	var p:=Pilot.new()
	var no_roads:=p.begin({},Vector3.ZERO,Vector3.FORWARD)
	check("no waypoint, no takeover",not no_roads and not p.active)
	var route: Dictionary={"status":"ok","points":PackedVector2Array([Vector2.ZERO,Vector2(0,-30),Vector2(30,-30)]),
		"heights":PackedFloat32Array([0,0,0]),"lane_offsets_m":PackedFloat32Array([1.75,1.75]),
		"source_ids":PackedStringArray(["one","two"])}
	check("wrong-way takeover blocked",not p.begin(route,Vector3.ZERO,Vector3.BACK))
	check("wrong deck takeover blocked",not p.begin(route,Vector3.UP*6,Vector3.FORWARD))
	check("aligned same deck accepted",p.begin(route,Vector3.ZERO,Vector3.FORWARD))
	var limit:=p.command(Vector3.ZERO,Vector3.FORWARD,0,25,Callable())
	check("steers to lane at start, never over 25 MPH",float(limit.target_speed_mps)<=25.0*0.44704 and float(limit.steer)>0.1)
	var seen: Array[StringName]=[]
	var red:=func(_pos:Vector3,_heading:Vector3,_speed:float,turn:StringName,source:StringName)->Dictionary:
		seen.assign([turn,source])
		return {"speed_mps":0.0,"signal_distance_m":1.0}
	var stopped:=p.command(Vector3(0,0,-18),Vector3.FORWARD,6,25,red)
	check("right-turn signal and approach id delivered",p.turn()==&"right" and seen==[&"right",&"one"])
	check("requests service braking at a stop line",stopped.target_speed_mps==0 and stopped.braking)
	var traffic:=func(_pos:Vector3,_heading:Vector3,_speed:float,_turn:StringName,_source:StringName)->Dictionary:
		return {"speed_mps":2.0,"lead_distance_m":8.0}
	check("matches a slower leader",p.command(Vector3(0,0,-18),Vector3.FORWARD,6,25,traffic).target_speed_mps==2)
	var decreasing:=route.duplicate()
	decreasing.speed_limits_mph=PackedInt32Array([40,10])
	p.begin(decreasing,Vector3.ZERO,Vector3.FORWARD)
	var reduces:=p.command(Vector3(0,0,-26),Vector3.FORWARD,10,0,Callable())
	check("brakes in advance of a lower speed limit",reduces.target_speed_mps<7.0 and reduces.braking)
	p.cancel("manual")
	check("manual override clears turn indication",not p.active and p.turn()==&"through")
	p.begin(route,Vector3.ZERO,Vector3.FORWARD)
	p.command(Vector3(200,0,0),Vector3.FORWARD,6,25,Callable())
	check("leaving route cancels autopilot",not p.active)
	var s:=SignalsFixture.new()
	add_child(s)
	var w:=Walker.new()
	add_child(w)
	w.configure(s)
	for i in 35: w.tick(0.1,Vector3.ZERO)
	check("pedestrians wait on corner while crossing prohibited",not w.occupied("one",&"A"))
	s.walk=true
	for i in 8: w.tick(0.1,Vector3.ZERO)
	check("pedestrians enter crossing on WALK",w.occupied("one",&"A"))
	s.walk=false
	for i in 18: w.tick(0.1,Vector3.ZERO)
	check("already-committed walker keeps crossing with permission closed",w.occupied("one",&"A"))
	for i in 40: w.tick(0.1,Vector3.ZERO)
	check("crosswalk clears before another entry",not w.occupied("one",&"A"))
	get_tree().quit(0 if bad==0 else 1)

func check(label: String,result: bool) -> void:
	print(("PASS " if result else "FAIL ")+label)
	if not result:
		bad+=1
