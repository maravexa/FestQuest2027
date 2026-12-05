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

	var density_text := OS.get_environment("FQ_ROAD_AUDIT_DENSITY")
	var density := 0
	if not density_text.is_empty():
		if not density_text in ["0","1","2"]:
			push_error("FQ_ROAD_AUDIT_DENSITY must be 0, 1, or 2")
			get_tree().quit(2)
			return
		density = int(density_text)
	var data := LoadData.new().prepare(true,null,density,[])
	_check(data.error.is_empty(),"Rochester source and production sections load")
	_verify_parkway_underpass(data)
	if OS.get_environment("FQ_ROAD_GROUND_PASSAGES_ONLY")=="1":
		get_tree().quit(0 if failed==0 else 1)
		return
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
		"ms":result.scan_ms,"rows":result.rows_checked,"excluded":result.rows_excluded,
		"unsampled":result.rows_unmeasurable,"terrain_density":density}))
	_check(int(result.by_code.get("terrain_intrusion",0))==0,
		"selected terrain density keeps the complete paved envelope clear")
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


## The parkway is the road *under* the railroad, unlike the actual upper
## bridge repairs that flow through the separately graded deck layer.
func _verify_parkway_underpass(data:RefCounted)->void:
	var water:RefCounted=data.waterfront
	var site:=Vector2(-1925.84,-11977.46)
	_check(water.imported_deck_level(site,1.0,"P-947A")==0.0
		and water.imported_deck_level(site,1.0,"C-132")==1.0
		and water.imported_deck_level(Vector2(-2358.5,-12168.81),1.0,"P-947A")==1.0
		and water.imported_deck_level(Vector2(-2402.0,-11339.29),1.0,"C-132")==0.0
		and water.imported_deck_level(Vector2(-2402.0,-11339.29),1.0,"Fawn Hill Road")==1.0,
		"surveyed lower parkway suppresses false level height only at the bound crossing")
	var watched:Dictionary={"437607409":true,"437607558":true,"441651300":true,"441651298":true}
	var found:Dictionary={}
	var peak:=0.0
	var probes:=0
	var peak_point:=Vector2.ZERO
	for key:String in ["-8,-47","-8,-46","-7,-47","-7,-46"]:
		for row:Array in data.roads.get(key,[]):
			if not watched.has(str(row[9])):
				continue
			var frames:Array=data._sample_sections(row,{},false)
			if frames.size()<2:
				continue
			found[str(row[9])]=true
			for i:int in range(1,frames.size()):
				var a:Vector3=frames[i-1].mid
				var b:Vector3=frames[i].mid
				var run:=Vector2(a.x-b.x,a.z-b.z).length()
				if run>=1.0:
					var percent:=100.0*absf(a.y-b.y)/run
					if percent>peak:
						peak=percent
						peak_point=Vector2((a.x+b.x)*0.5,(a.z+b.z)*0.5)
					probes+=1
	print("FQ_PARKWAY_LOWER road_ids=",found.size()," checked_intervals=",probes," max_grade_pct=",peak," peak_xz=",peak_point)
	_check(found.size()==watched.size() and probes>=20 and peak<4.0,
		"both parkway carriageways have gradual final pavement beneath railroad")
	var local_rows:=0
	var local_peak:=0.0
	for row:Array in data.roads.get("-10,-45",[]):
		if str(row[9]) not in ["437607911","437607917"]:
			continue
		var frames:Array=data._sample_sections(row,{},false)
		if frames.size()<2:
			continue
		local_rows+=1
		for i:int in range(1,frames.size()):
			var a:Vector3=frames[i-1].mid
			var b:Vector3=frames[i].mid
			var run:=Vector2(a.x-b.x,a.z-b.z).length()
			if run>=1.0:
				local_peak=maxf(local_peak,100.0*absf(a.y-b.y)/run)
	print("FQ_FAWN_HILL road_rows=",local_rows," max_grade_pct=",local_peak)
	_check(local_rows==2 and local_peak<4.0,"Fawn Hill approach cannot inherit a false four-metre road rise")
	var has_spencer:=false
	var has_cliff:=false
	var has_gorge_road:=false
	for key:String in ["-4,-7","-3,-7"]:
		for row:Array in data.roads.get(key,[]):
			has_spencer=has_spencer or str(row[9])=="437627502"
			has_cliff=has_cliff or str(row[9]) in ["437627504","437627719"]
			has_gorge_road=has_gorge_road or str(row[9])=="800004270"
	_check(has_spencer and has_cliff and not has_gorge_road,
		"Spencer / Cliff stays connected but no made-up asphalt descends into the gorge")
	var hoffman_frames:=0
	var hoffman_peak:=0.0
	for row:Array in data.roads.get("15,-31",[]):
		if str(row[9])!="437612667":
			continue
		var sections:Array=data._sample_sections(row,{},false)
		for i:int in range(1,sections.size()):
			var a:Vector3=sections[i-1].mid
			var b:Vector3=sections[i].mid
			var run:=Vector2(a.x-b.x,a.z-b.z).length()
			if run>=1.0:
				hoffman_frames+=1
				hoffman_peak=maxf(hoffman_peak,100.0*absf(a.y-b.y)/run)
	print("FQ_HOFFMAN checked_intervals=",hoffman_frames," max_grade_pct=",hoffman_peak)
	_check(hoffman_frames>=2 and hoffman_peak<3.0
		and water.imported_deck_level(Vector2(3850,-7788),1.0,"Hoffman Road")==0.0,
		"Hoffman retains its paved connection and follows its real hillside without an invented bridge tier")
	var denise_britton_cases:=[
		["Denise Road",Vector2(-1673.04,-9959.06),["-7,-39"],["437609662","437609660"],Vector2(-1662.16,-9958.61)],
		["C-101",Vector2(-1488.83,-9333.81),["-6,-37","-7,-37"],["438832610","438832611"],Vector2(-1477.97,-9333.02)],
	]
	for spec:Array in denise_britton_cases:
		var seen:Dictionary={}
		var intervals:=0
		var worst:=0.0
		var approach_seen:=false
		for key:String in spec[2]:
			for row:Array in data.roads.get(key,[]):
				if row[7]!=spec[0] or str(row[9]) not in spec[3]:
					continue
				seen[str(row[9])]=true
				var sections:Array=data._sample_sections(row,{},false)
				for i:int in range(1,sections.size()):
					var a:Vector3=sections[i-1].mid
					var b:Vector3=sections[i].mid
					var at:=Vector2(a.x,a.z)
					var run:=at.distance_to(Vector2(b.x,b.z))
					approach_seen=approach_seen or at.distance_to(spec[4])<0.10
					if run>=1.0:
						intervals+=1
						worst=maxf(worst,100.0*absf(a.y-b.y)/run)
		print("FQ_GROUND_JUNCTION ",spec[0]," segments=",intervals," max_grade_pct=",worst)
		_check(seen.size()==2 and intervals>=4 and approach_seen and worst<10.0
			and water.imported_deck_level(spec[1],1.0,spec[0])==0.0,
			"%s keeps its connected at-grade intersection without an invented bridge tier"%spec[0])
	var west_ave_capped:=false
	var clarkson_access:=false
	var clarkson_through_foliage:=false
	for key:String in ["-4,-11","-5,-11","-5,-10"]:
		for row:Array in data.roads.get(key,[]):
			if str(row[9])=="437624850":
				west_ave_capped=west_ave_capped or (absf(float(row[2])+1002.70)<.02 and is_equal_approx(row[6],3.0))
			if str(row[9])=="437625354":
				clarkson_access=clarkson_access or absf(float(row[3])+2604.08)<.02
				clarkson_through_foliage=clarkson_through_foliage or float(row[1])>-2559.9
	_check(west_ave_capped and clarkson_access and not clarkson_through_foliage,
		"West Avenue A and Clarkson preserve verified access without past-pavement hillsides")
	var westwood_stubs:=0
	var has_rudman:=false
	var westwood_fake_middle:=false
	for row:Array in data.roads.get("22,-26",[]):
		if str(row[9])=="443591482":
			westwood_stubs+=1
			westwood_fake_middle=westwood_fake_middle or is_equal_approx(row[0],5704.22)
		if str(row[9]) in ["437615498","437615623"]:
			has_rudman=true
	_check(westwood_stubs==2 and has_rudman and not westwood_fake_middle,
		"Westwood leaves the Rudman tie and does not pave the unsupported ravine")


func _f(x:float,y:float,z:float,bank_y:float=0.0) -> Dictionary:
	return {"mid":Vector3(x,y,z),"left":Vector3(x,y,z+4),"right":Vector3(x,y+bank_y,z-4)}


func _codes(xs: Array) -> Array:
	return xs.map(func(i: Dictionary) -> String: return i.code)


func _check(ok: bool, description: String) -> void:
	print("PASS " if ok else "FAIL ",description)
	if not ok:
		failed+=1
