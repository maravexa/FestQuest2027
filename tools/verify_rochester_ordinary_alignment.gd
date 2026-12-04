extends Node

const Map = preload("res://ff27/scripts/rochester/rochester_map.gd")
const Ordinary = preload("res://ff27/scripts/rochester/rochester_ordinary_alignment.gd")
const Source = preload("res://ff27/data/rochester/rochester_ordinary_alignment_records.gd")
var failures := 0


func _ready() -> void:
	var map := Map.new()
	var packed := FileAccess.get_file_as_bytes(Map.GIS_PATH)
	var data: Dictionary = JSON.parse_string(packed.decompress_dynamic(Map.MAX_GIS_BYTES,FileAccess.COMPRESSION_GZIP).get_string_from_utf8())
	map._heights=Marshalls.base64_to_raw(data.heights)
	map._roads=data.roads
	_check(map._waterfront.merge(FileAccess.get_sha256(Map.GIS_PATH),map._roads),"loads both production road packs")
	map._grade=Map.TerrainGrade.new()
	map._grade.prepare_cut_transitions(map._roads)
	var clock := Time.get_ticks_usec()
	map._vertical_alignment.prepare(map._roads,map._imported_deck_height)
	var elapsed := (Time.get_ticks_usec()-clock)/1000.0
	var ordinary := map._vertical_alignment.ordinary
	var north := 0
	var highways := 0
	var changed := 0
	var length := 0.0
	var max_delta := 0.0
	var max_gate := 0.0
	var max_early := 0.0
	var old_k := 0.0
	var new_k := 0.0
	for r: Array in ordinary.active:
		var route := str(r[0])
		var a := Vector2(r[4])
		var b := Vector2(r[5])
		var axis := a.direction_to(b)
		if a.y<-6144.0 and b.y<-6144.0:
			north+=1
		if route.begins_with("I-") or route.begins_with("S-") or route.begins_with("SH-"):
			highways+=1
		var lo := float(r[2])
		var hi := float(r[3])
		length+=hi-lo
		var last_old := 0.0
		var prev_old := 0.0
		var last_new := 0.0
		var prev_new := 0.0
		var a_k := 0.0
		var b_k := 0.0
		for t in range(-1,roundi(hi-lo)+2):
			var p := a+axis*(lo+float(t))
			var raw := float(map._imported_deck_height(p,0.0,route))
			var h := float(map._deck_height(p,0.0,route))
			max_delta=maxf(max_delta,absf(raw-h))
			if t>1:
				a_k=maxf(a_k,2.0*prev_old-last_old-raw)
				b_k=maxf(b_k,2.0*prev_new-last_new-h)
			last_old=prev_old
			prev_old=raw
			last_new=prev_new
			prev_new=h
		if b_k<a_k*0.8:
			changed+=1
		old_k=maxf(old_k,a_k)
		new_k=maxf(new_k,b_k)
		for p: Vector2 in [a,b,a+axis*(lo-2.0),a+axis*(hi+2.0)]:
			max_early=maxf(max_early,absf(map._deck_height(p,0.0,route)-map._imported_deck_height(p,0.0,route)))
		var mid := a+axis*((lo+hi)*0.5)
		max_gate=maxf(max_gate,absf(map._deck_height(mid,1.0,route)-map._imported_deck_height(mid,1.0,route)))
	print("ORDINARY_ROAD_FITS count=%d/%d north=%d numbered=%d length_m=%.1f max_delta_m=%.3f old_k=%.5f/m new_k=%.5f/m prepare_ms=%.2f"%
		[ordinary.active.size(),Source.WINDOWS.size(),north,highways,length,max_delta,old_k,new_k,elapsed])
	_check(ordinary.active.size()>=320 and north>=100 and highways>=100,"metropolitan ordinary coverage is active")
	_check(changed==ordinary.active.size() and max_delta<=.72 and new_k<=.0165,"each accepted fit materially reduces positive crest curvature and stays seated")
	_check(max_gate<.0001 and max_early<.0001,"unchanged grade-separated height, tile endpoints and junction ties")
	var selected: Array = Source.WINDOWS[0]
	var a0 := Vector2(selected[0],selected[1])
	var b0 := Vector2(selected[2],selected[3])
	var stride := a0.direction_to(b0)
	var middle := a0+stride*((float(selected[6])+float(selected[7]))*0.5)
	var cross_axis := Vector2(-stride.y,stride.x)*8.0
	var geom := [selected[0],selected[1],selected[2],selected[3],0,0,3.5,selected[4],"FT",selected[5]]
	var gate:=Ordinary.new()
	var none:=func(_a:Vector2,_b:Vector2,_r:String,_g0:float,_g1:float)->bool:return false
	var launch_tile:=_key(a0.lerp(b0,0.5))
	var groups:= {launch_tile:[geom]}
	var source_ground:=func(p: Vector2,_level:float,_route:String)->float:
		return map._imported_deck_height(p,0.0,_route)
	gate.prepare(groups,source_ground,none,[selected])
	_check(gate.active.size()==1,"isolated eligible GIS course activates")
	var cross_key := _key(middle)
	groups.get_or_add(cross_key,[]).append([
		middle.x-cross_axis.x,middle.y-cross_axis.y,middle.x+cross_axis.x,middle.y+cross_axis.y,
		1,1,4.2,"Other Bridge","FT","new-deck"])
	gate.prepare(groups,source_ground,none,[selected])
	_check(gate.active.is_empty(),"new lower/upper course blocks conditioning rather than fusing crossings")
	_verify_i490(map)
	map.free()
	get_tree().quit(failures)

func _verify_i490(map: Node3D) -> void:
	# Same roadway and location as the historical false-crest screen.
	var a := Vector2(20.20,162.76)
	var b := Vector2(99.26,182.91)
	var metres := a.distance_to(b)
	var max_old := 0.0
	var max_new := 0.0
	var shallowest := INF
	var steepest := -INF
	for i in range(48,74):
		var t := float(i)/metres
		var dt := 1.0/metres
		var p := a.lerp(b,t)
		var previous := a.lerp(b,t-dt)
		var next := a.lerp(b,t+dt)
		var h0 := float(map._deck_height(previous,(t-dt)*0.65,"I-490"))
		var h1 := float(map._deck_height(p,t*0.65,"I-490"))
		var h2 := float(map._deck_height(next,(t+dt)*0.65,"I-490"))
		max_new=maxf(max_new,2.0*h1-h0-h2)
		shallowest=minf(shallowest,h2-h1)
		steepest=maxf(steepest,h2-h1)
		max_old=maxf(max_old,2.0*map._imported_deck_height(p,t*0.65,"I-490")
			-map._imported_deck_height(previous,(t-dt)*0.65,"I-490")
			-map._imported_deck_height(next,(t+dt)*0.65,"I-490"))
	var north := Vector2(144.50,175.53)
	var south := Vector2(142.63,191.04)
	var north_gap := float(map._deck_height(north,1.0,"I-490")-map._deck_height(north,0.0,"S-383"))
	var south_gap := float(map._deck_height(south,1.0,"I-490")-map._deck_height(south,0.0,"S-383"))
	print("I490_EXCHANGE false_crest_old=%.5f/m fit=%.5f/m, sustained_grade %.2f%%..%.2f%%, grade-separated lower gaps %.2fm %.2fm"%
		[max_old,max_new,shallowest*100.0,steepest*100.0,north_gap,south_gap])
	_check(max_old>.028 and max_new<.0020 and shallowest>.026 and steepest<.045,
		"downtown I-490 geometry climbs continuously at its measured rate instead of launching")
	_check(absf(map._deck_height(south,1.0,"I-490")-161.94)<.015
		and absf(map._deck_height(north,1.0,"I-490")-161.52)<.015
		and north_gap-.65>5.35 and south_gap-.65>5.35,
		"two verified upper decks stay independent of Exchange Boulevard")
	var branch:=Vector2(315.74,196.55)
	var main:= float(map._deck_height(branch,1.0,"I-490"))
	var fork:= float(map._deck_height(branch,1.0,"Monroe Avenue to Interstate 490 Westbound"))
	_check(absf(main-161.90)<.015 and absf(fork-main)<.001, "Monroe branch shares the exact three-dimensional merge")
	var east:=Vector2(360.46,213.84)
	_check(absf(map._deck_height(east,1.0,"I-490")-map._deck_height(east,1.0,"SH-940T"))<.001,
		"unowned frontage tie outside surveyed fit retains its existing height")
	_check(absf(map._deck_height(Vector2(-1053.98,-549.64),1.0,"I-490")-161.97)<.015
		and absf(map._deck_height(Vector2(-1078.78,-527.07),1.0,"I-490")-160.83)<.015,
		"Brown Street keeps both separate measured decks across the false terrain crest")


func _key(p: Vector2) -> String:
	return "%d,%d"%[floori(p.x/256),floori(p.y/256)]


func _check(ok: bool, message: String) -> void:
	if ok:
		print("PASS ",message)
	else:
		failures+=1
		push_error("FAIL "+message)
