extends SceneTree

const Router = preload("res://ff27/scripts/rochester/rochester_router.gd")
const GIS := "res://ff27/data/rochester/rochester.gis.gz"
var _failed := 0


func _initialize() -> void:
	_verify_synthetic()
	_verify_real()
	quit(1 if _failed else 0)


func _verify_synthetic() -> void:
	var roads := {
		"a":[_row(0,0,100,0,0,0,"FT"),_row(100,0,200,0,0,0,"FT")],
		"b":[_row(200,0,300,0,0,0,"FT"),_row(300,0,300,100,0,0,"FT"),
			_row(300,100,0,100,0,0,"FT"),_row(0,100,0,0,0,0,"FT")],
		"bridge":[_row(100,-100,100,0,1,1),_row(100,0,100,100,1,1)],
		"island":[_row(400,-100,400,100,0,0)],
		"reverse":[_row(-200,-100,-100,-100,0,0,"TF")],
		"edited":[_row(-300,-100,-220,-100,0,0,"FT",{"lanes_forward":0,"lanes_reverse":1})],
	}
	var gps := Router.new()
	_check(gps.build(roads,func(_p:Vector2,level:float,_name:String)->float:return 5.0*level),
		"synthetic graph built")
	var straight := gps.route(Vector3(20,0,0),Vector2(80,0))
	_check(straight.status=="ok" and is_equal_approx(straight.length_m,60.0)
		and straight.points==PackedVector2Array([Vector2(20,0),Vector2(80,0)]),"same one-way fragment forward")
	var reversed := gps.route(Vector3(80,0,0),Vector2(20,0))
	_check(reversed.status=="ok" and is_equal_approx(reversed.length_m,740.0)
		and Vector2(300,100) in reversed.points,"same one-way fragment returns legal loop, not reverse")
	var seams := gps.route(Vector3(130,0,0),Vector2(270,4))
	_check(seams.status=="ok" and is_equal_approx(seams.length_m,140.0)
		and Vector2(200,0) in seams.points and seams.end_snap==Vector2(270,0),"cross-tile route and destination snap")
	var exact := gps.route(Vector3(100,0,0),Vector2(190,0))
	_check(exact.status=="ok" and is_equal_approx(exact.length_m,90.0),"exact GO at welded endpoint")
	var upper := gps.route(Vector3(100,5,0),Vector2(100,-70),5.0)
	_check(upper.status=="ok" and is_equal_approx(upper.length_m,70.0),"3D stack chooses upper start deck")
	var multi := gps.route(Vector3(100,0,0),Vector2(100,0),5.0)
	_check(multi.status=="no_route" and multi.points.is_empty(),"identical XY on different decks never connects")
	var bridge := gps.route(Vector3(100,5,-30),Vector2(100,60),5.0)
	_check(bridge.status=="ok" and is_equal_approx(bridge.length_m,90.0),"same-grade bridge welds across segmentation")
	_check(bridge.heights==PackedFloat32Array([5.0,5.0,5.0])
		and bridge.road_names==PackedStringArray(["Synthetic","Synthetic"]),
		"deck heights and leg names align across actual and virtual arcs")
	var separate := gps.route(Vector3(40,0,0),Vector2(400,0))
	_check(separate.status=="no_route" and separate.points.is_empty(),"island does not get fake line")
	_check(gps.route(Vector3(20,0,0),Vector2(1000,1000)).status=="off_network","bounded goal snap")
	_check(gps.route(Vector3(980,0,980),Vector2(100,0)).status=="off_network","bounded origin snap")
	_check(gps.route(Vector3(-120,0,-100),Vector2(-175,-100)).status=="ok","TF allowed")
	_check(gps.route(Vector3(-175,0,-100),Vector2(-120,-100)).status=="no_route","TF forbidden")
	_check(gps.route(Vector3(-245,0,-100),Vector2(-290,-100)).status=="ok","authored lane direction overrides FT")
	_check(gps.route(Vector3(-290,0,-100),Vector2(-245,-100)).status=="no_route","no contra-flow on authored road")
	_check(gps.route(Vector3(20,0,0),Vector2(20,0)).length_m==0.0,"same projected point is zero distance")
	_check(gps.route(Vector3(130,0,0),Vector2(270,4)).points==seams.points,
		"query temporary arcs don't leak or alter repeated path")
	_check(not gps.build({}) and gps.route(Vector3.ZERO,Vector2.ZERO).status=="no_network",
		"empty rebuild drops old topology cleanly")


func _verify_real() -> void:
	var raw := FileAccess.get_file_as_bytes(GIS)
	var decoded: Variant = JSON.parse_string(raw.decompress_dynamic(20_000_000,FileAccess.COMPRESSION_GZIP).get_string_from_utf8())
	if not decoded is Dictionary or not decoded.has("roads"):
		_check(false,"offline Rochester pack valid")
		return
	var gps := Router.new()
	var clock := Time.get_ticks_usec()
	_check(gps.build(decoded.roads),"offline Rochester graph builds")
	var build_ms := (Time.get_ticks_usec()-clock)/1000.0
	var spawn := Vector3(-109.7,157.0,-273.3)
	var downtown := Vector2(390.21,-246.9)
	var park := Vector2(2150.62,392.96)
	# No elevation hint here: this test exercises authentic loaded topology.
	# The synthetic overlap test exercises the supplied stream's deck callback.
	for target in [downtown,park]:
		clock = Time.get_ticks_usec()
		var path := gps.route(spawn,target)
		var elapsed := (Time.get_ticks_usec()-clock)/1000.0
		print("ROCHESTER_ROUTE ",str(target)," status=",path.status," path points=",path.points.size(),
			" m=%.1f query_ms=%.2f build_ms=%.2f" % [path.length_m,elapsed,build_ms])
		_check(path.status=="ok" and path.points.size()>4,"real route follows connected Rochester road geometry: %s" % target)
		_check(path.length_m>=Vector2(spawn.x,spawn.z).distance_to(target)-45.0,
			"real network distance credible: %s" % target)
		_check(path.heights.size()==path.points.size() and path.road_names.size()==path.points.size()-1,
			"real route carries aligned heights and street names")


static func _row(xa: float, za: float, xb: float, zb: float,
		la: int, lb: int, one_way: String = "", override: Dictionary = {}) -> Array:
	return [xa,za,xb,zb,la,lb,4.0,"Synthetic",one_way,str([xa,za,xb,zb]),override]


func _check(ok: bool, label: String) -> void:
	if not ok:
		_failed+=1
		push_error("FAIL "+label)
	else:
		print("PASS ",label)
