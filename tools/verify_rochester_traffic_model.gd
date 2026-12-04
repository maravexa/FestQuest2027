extends SceneTree

const Traffic = preload("res://ff27/scripts/rochester/rochester_traffic_model.gd")
const GIS := "res://ff27/data/rochester/rochester.gis.gz"
var _failed := 0


func _initialize() -> void:
	_synthetic()
	_real_pack()
	quit(1 if _failed else 0)


func _synthetic() -> void:
	# Near the eastern interchange: FT goes away from downtown (positive x).
	var a := Vector2(5360,1230)
	var b := Vector2(5460,1230)
	var c := Vector2(5360,1260)
	var d := Vector2(5460,1260)
	var author := {"kind":"collector","lanes_forward":1,"lanes_reverse":1}
	var roads := {"tile":[_row(a,b,"I-490","FT"),_row(c,d,"I-490","TF"),
		_row(a,b,"Administrative parking street","",{"kind":"local"}),
		_row(a,b,"Privately modeled unknown street",""),
		_row(Vector2(-500,0),Vector2(-350,0),"Synthetic collector","",author),
		_row(Vector2(5300,1265),Vector2(5380,1280),"Closed synthetic ramp","",{
			"kind":"ramp","lanes_forward":0,"lanes_reverse":0})]}
	var model := Traffic.new()
	_check(model.build(roads)==3,"class-based coverage; transfers/unknown/offline roads omitted")
	var am := model.snapshot(1,8*60)
	var same := model.snapshot(1,8*60+14)
	_check(am.revision==same.revision and is_same(am.segments,same.segments),"snapshot cached in 15 game-minute bucket")
	_check(am.segments[0][2]<am.segments[1][2],"AM inbound exceeds outbound (GIS TF vs FT)")
	var pm := model.snapshot(1,17*60)
	_check(pm.revision>am.revision and pm.segments[0][2]>pm.segments[1][2],"PM commute direction flips")
	_check(pm.segments[0][2]==Traffic.Band.JAM and pm.segments[2][2]<Traffic.Band.JAM,
		"freeway merge hits simulated jam; collector does not")
	_check(am.segments[0][2]<am.segments[1][2],"old snapshot remains unchanged")
	var overnight := model.snapshot(1,2*60)
	_check(overnight.segments[0][2]==Traffic.Band.FREE and overnight.segments[1][2]==Traffic.Band.FREE,
		"quiet weekday overnight")
	var weekend := model.snapshot(0,17*60)
	_check(weekend.segments[0][2]<Traffic.Band.JAM and weekend.segments[0][2]==weekend.segments[1][2],
		"Sunday day-zero has no commute bias")
	var saturday := model.snapshot(6,8*60)
	_check(saturday.segments[0][2]==Traffic.Band.FREE and saturday.segments[1][2]==Traffic.Band.FREE,
		"Saturday is no weekday morning commute")
	_check(model.snapshot(6,Traffic.MINUTES_PER_DAY+17*60).segments==weekend.segments,
		"over-midnight local minute carries into Sunday")
	_check(not model.snapshot(1,17.0).segments.is_empty(),"late warp rebuilds valid historical bucket")
	_check(model.build({})==0 and model.snapshot(1,8*60).segments.is_empty(),"empty build drops stale coverage")


func _real_pack() -> void:
	var raw := FileAccess.get_file_as_bytes(GIS)
	var packed: Variant = JSON.parse_string(raw.decompress_dynamic(20_000_000,FileAccess.COMPRESSION_GZIP).get_string_from_utf8())
	if not packed is Dictionary or not packed.has("roads"):
		_check(false,"valid production pack")
		return
	var model := Traffic.new()
	var started := Time.get_ticks_usec()
	var count := model.build(packed.roads)
	var build_ms := (Time.get_ticks_usec()-started)/1000.0
	var shades := {}
	for time in [120.0,480.0,720.0,1020.0]:
		started=Time.get_ticks_usec()
		var view := model.snapshot(1,time)
		var sample_ms := (Time.get_ticks_usec()-started)/1000.0
		var bands := [0,0,0]
		var valid := true
		for row: Array in view.segments:
			if row.size()!=5 or not row[0] is Vector2 or not row[1] is Vector2 \
					or not row[2] in [0,1,2] or not row[3] in [1,2,3,4] \
					or not row[4] is int or row[4]<0 or row[4]>8 or floori(float(row[4])/3.0)!=row[2]:
				valid=false
				break
			bands[row[2]]+=1
			shades[row[4]]=true
		print("ROCHESTER_TRAFFIC minute=",time," fragments=",count," bands=",bands,
			" sample_ms=%.3f build_ms=%.3f" % [sample_ms,build_ms])
		_check(valid and view.segments.size()==count,"display contract and coverage at %d" % time)
		if time==120.0:
			_check(bands[0]==count,"real pack quiet overnight")
		if time==480.0 or time==1020.0:
			_check(bands[0]>=count*0.25 and bands[1]>0 and bands[2]>0 and bands[2]<count*0.12,
				"simulated peak %d leaves clear routes and limited jam pockets" % time)
	_check(count>1500 and count<18500,"real network coverage excludes some lower classes")
	_check(shades.size()>=7 and shades.has(0) and shades.has(7),"real game traffic uses most of the green-to-red ramp")


static func _row(a: Vector2, b: Vector2, name: String, direction: String, profile: Dictionary = {}) -> Array:
	return [a.x,a.y,b.x,b.y,0.0,0.0,4.0,name,direction,name,profile]


func _check(ok: bool, label: String) -> void:
	if ok:
		print("PASS ",label)
	else:
		_failed+=1
		push_error("FAIL "+label)
