extends SceneTree
const Progress = preload("res://ff27/scripts/rochester/rochester_route_progress.gd")
var _fail:=0

func _initialize()->void:
	call_deferred("_run")

func _run()->void:
	var p:=Progress.new()
	p.assign({"points":PackedVector2Array([Vector2(0,0),Vector2(0,-100),Vector2(100,-100),Vector2(100,-160)]),
		"heights":PackedFloat32Array([100,100,100,100]),
		"road_names":PackedStringArray(["State Street","Allen Street","Church Street"])})
	_check("GPS distance follows every street leg rather than the diagonal",p.length_m==260.0)
	var start:=p.sample(Vector3(0,100,-60))
	_check("route prompt names the upcoming right-turn street",p.cue()=="Right onto Allen Street · 130 ft" and start.remaining==200.0)
	var next:=p.sample(Vector3(30,100,-100))
	var rest:=p.remaining_points()
	_check("route remaining advances and removes traveled pavement",next.remaining==130.0 and rest[0].is_equal_approx(Vector2(30,-100)) and rest.size()==3)
	_check("subsequent prompt advances to the next turn",p.cue()=="Left onto Church Street · 230 ft")
	var under:=p.sample(Vector3(65,94,-100))
	_check("a road six metres below is off-route even at the identical X/Z",under.off_route and under.remaining==130.0)
	var drift:=p.sample(Vector3(65,100,-172))
	_check("a lateral detour triggers reroute without losing saved station",drift.off_route and drift.remaining==130.0)
	var arrived:=p.sample(Vector3(100,100,-153))
	_check("arrival is based on along-road progress and proximity",arrived.arrived and arrived.remaining==7.0)
	p.assign({})
	_check("reset clears old route and cues",p.remaining_points().is_empty() and p.cue()=="Continue")
	quit(1 if _fail>0 else 0)

func _check(name:String,ok:bool)->void:
	print("FQ_GPS ", "PASS " if ok else "FAIL ",name)
	_fail+=int(not ok)
