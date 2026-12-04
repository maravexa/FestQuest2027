extends Node
const Auditor := preload("res://ff27/scripts/roads/road_geometry_auditor.gd")
const Adapter := preload("res://ff27/scripts/roads/rochester_dot_audit.gd")
const LoadData := preload("res://ff27/scripts/rochester/rochester_load_data.gd")

var failed := 0


func _ready() -> void:
	var profile: Dictionary = Adapter.FREEWAY
	var straight := [_f(0,100,0),_f(10,100.1,0),_f(20,100.2,0),_f(30,100.3,0)]
	_check(Auditor.inspect(straight,"Test","s",profile).is_empty(),"level/smooth road does not warn")
	var peak := [_f(0,100,0),_f(5,100.3,0),_f(10,101,0),_f(15,100.3,0),_f(20,100,0)]
	var findings := Auditor.inspect(peak,"Test","p",profile)
	var codes := _codes(findings)
	_check(codes.has("grade") and codes.has("crest"),"exceptional uphill grade and sharp crest are independent findings")
	var sag := [_f(0,100,0),_f(10,99,0),_f(20,100,0)]
	_check(_codes(Auditor.inspect(sag,"Test","v",profile)).has("sag"),"sag sign is not a crest")
	var level := Auditor.inspect_through(Vector3(-10,1,0),_f(0,1,0),Vector3(9,1,5),"Test","r",profile)
	var banked := Auditor.inspect_through(Vector3(-10,1,0),_f(0,1,0,.32),Vector3(9,1,5),"Test","b",profile)
	var reverse := Auditor.inspect_through(Vector3(9,1,5),
		{"mid":Vector3(0,1,0),"left":Vector3(0,1.32,-4),"right":Vector3(0,1,4)},Vector3(-10,1,0),"Test","br",profile)
	_check(_codes(level).has("curve_radius") and _codes(level).has("bank"),"tight freeway kink and absent net bank are separate")
	_check(_codes(banked).has("curve_radius") and not _codes(banked).has("bank")
		and not _codes(reverse).has("bank"),"correct outside-high bank does not hide a tight radius, valid in both directions")
	_check(Auditor.inspect_through(Vector3(-10,1,0),_f(0,1,0),Vector3(9,1,5),"Local","l",
		Adapter._profile("local")).is_empty(),"no freeway bank requirement applied to a local road")
	var crossing := [{"route":"Main","direction":Vector2.LEFT},{"route":"Main","direction":Vector2.RIGHT},
		{"route":"Other","direction":Vector2(1,.3)}]
	var square := crossing.duplicate(true)
	square[2].direction=Vector2.UP
	square[1].route="Main South"
	_check(_codes(Auditor.inspect_intersection(crossing,Vector2.ONE,"skew",Adapter.JUNCTION_PROFILE)).has("junction_skew")
		and Auditor.inspect_intersection(square,Vector2.ONE,"square",Adapter.JUNCTION_PROFILE).is_empty(),
		"warn for a skewed at-grade crossing, not an ordinary right angle")
	var shallow_arc := Auditor.inspect_through(Vector3(-9,1,0),_f(0,1,0),Vector3(9,1,.29),"Test","gentle",profile)
	_check(_codes(shallow_arc).has("curve_radius"),"a two-degree freeway curve is still measurable against the design-speed radius")
	var indexed := Auditor.index(level+level+findings)
	var around := Auditor.nearby(indexed,Vector2.ZERO,14,99)
	_check(indexed.count>=around.size() and around.size()<level.size()*2+findings.size()
		and Auditor.nearby(indexed,Vector2(3000,3000),14,99).is_empty(),"map index deduplicates and bounds results")

	var dense := []
	for i in range(180):
		dense.append({"id":str(i),"road":"Cluster","code":"grade","severity":"warning",
			"position":Vector2(float(i%15)*33.0,float(i/15)*33.0),"rank":1.0})
	dense.append({"id":"far","road":"Remote","code":"grade","severity":"warning",
		"position":Vector2(1800,500),"rank":1.0})
	var overview := Auditor.nearby(Auditor.index(dense),Vector2.ZERO,2500,128)
	_check(overview.size()==128 and overview.any(func(f): return f.id=="far"),
		"city-scale view reserves room for outlying findings under marker cap")

	var data := LoadData.new().prepare(true,null,0,[])
	_check(data.error.is_empty(),"Rochester source and production sections load")
	var city_rows: Array = data.roads.get("-1,-2",[])
	var verified := 0
	for road: Array in city_rows.slice(0,28):
		var rendered: Array = data._sample_sections(road)
		var measured: Array = data._sample_sections(road,{},false)
		if rendered.size()!=measured.size():
			break
		for i in rendered.size():
			if rendered[i].mid==measured[i].mid and rendered[i].left==measured[i].left 					and rendered[i].right==measured[i].right:
				verified+=1
	_check(verified>30,"audit sampler skips lighting math and preserves paved geometry")
	var fit=data.vertical_alignment.network_fit
	print("FQ_NETWORK_FIT rows=",fit.count," prepare_ms=",fit.prepare_ms)
	_check(fit.count>10000 and fit.correction(Vector2(-5626.42,-794.46),"I-490",1)==0,
		"bounded network fit present; cannot change a separately graded bridge")
	var result: Dictionary = data.audit_road_geometry()
	print("FQ_ROAD_DOT ",JSON.stringify({"total":result.count,"by_code":result.by_code,
		"ms":result.scan_ms,"rows":result.rows_checked,"excluded":result.rows_excluded,"unsampled":result.rows_unmeasurable}))
	_check(result.rows_checked>10000 and result.count>100 and result.by_code.has("grade") and result.by_code.has("curve_radius"),
		"full map scan finds real Rochester slopes and bends")
	var output:=OS.get_environment("FQ_ROAD_ISSUES_JSON")
	if output!="":
		var register: Array=[]
		for bin_: Array in result.bins.values():
			for issue: Dictionary in bin_:
				var row:=issue.duplicate()
				var pos:Vector2=row.position
				row.erase("position")
				row["xz_metres"]=[snappedf(pos.x,.01),snappedf(pos.y,.01)]
				register.append(row)
		register.sort_custom(func(a,b): return str(a.id)<str(b.id))
		var file:=FileAccess.open(output,FileAccess.WRITE)
		_check(file!=null,"open full findings register")
		if file:
			file.store_string(JSON.stringify(register))
			file.close()
	var fords := Auditor.nearby(result,Vector2(-224.95,1178.96),50,99)
	_check(fords.filter(func(f):return f.road=="Ford Street" and f.code=="grade").is_empty(),
		"fixed Ford bridge is not reported as a steep grade")
	var west := Auditor.nearby(result,Vector2(-109.7,-273.3),300,100)
	_check(not west.is_empty(),"Dev minimap can display real results near the default start")
	for id_:String in ["437631007","437630987","437630001","437630216","437630218","437630572","515877642","442397888","474714082"]:
		var failed_grades:Array=[]
		for bucket:Array in result.bins.values():
			for f:Dictionary in bucket:
				if str(f.source_id)==id_ and f.code=="grade":
					failed_grades.append(f)
		_check(failed_grades.is_empty(),"verified crossing grade gone on "+id_)
	var along := Auditor.nearby(result,Vector2(-5600,-660),320,100)
	for f: Dictionary in along.filter(func(q):return q.code=="grade" and q.road=="I-490").slice(0,3):
		print("FQ_DOT_GATES ",f.position," [",f.source_id,"] ",f.detail)
	for f: Dictionary in west.slice(0,3):
		print("FQ_DOT_EXAMPLE ",f.road," @ ",f.position," ",f.detail)
	get_tree().quit(0 if failed==0 else 1)


func _f(x:float,y:float,z:float,bank_y:float=0.0) -> Dictionary:
	return {"mid":Vector3(x,y,z),"left":Vector3(x,y,z+4),"right":Vector3(x,y+bank_y,z-4)}


func _codes(xs: Array) -> Array:
	return xs.map(func(i: Dictionary) -> String: return i.code)


func _check(ok: bool, description: String) -> void:
	print("PASS " if ok else "FAIL ",description)
	if not ok:
		failed+=1
