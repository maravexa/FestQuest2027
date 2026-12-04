## Reproducible comparison of imported and designed game grades over actual NYS rows.
## godot --headless --path . res://tools/audit_rochester_vertical_alignment.tscn
extends Node

const Rochester=preload("res://ff27/scripts/rochester/rochester_map.gd")
const Fit=preload("res://ff27/scripts/rochester/rochester_vertical_alignment.gd")
const Grade=preload("res://ff27/scripts/rochester/rochester_terrain_grade.gd")
const ANCHOR := Vector2(5310.01,1233.86)
const RADIUS_M := 110.0
const CHECK_ROUTES := [Fit.MAIN,"S-590",Fit.NORTH_RAMP,Fit.SOUTH_RAMP,Fit.CITY_MAIN,"West Main Street"]

func _ready()->void:
	var m:=Rochester.new()
	var data:Variant=JSON.parse_string(FileAccess.get_file_as_bytes(Rochester.GIS_PATH).decompress_dynamic(
		Rochester.MAX_GIS_BYTES,FileAccess.COMPRESSION_GZIP).get_string_from_utf8())
	if not data is Dictionary or not data.has("heights") or not data.has("roads"):
		printerr("Could not decode Rochester GIS source")
		m.free()
		get_tree().quit(1)
		return
	m._heights=Marshalls.base64_to_raw(data.heights)
	m._grade=Grade.new()
	m._grade.prepare_cut_transitions(data.roads)
	m._vertical_alignment.prepare(data.roads,m._imported_deck_height)
	var report := {}
	var crossing_rows: Array = []
	for tile_rows:Array in data.roads.values():
		for row:Array in tile_rows:
			var name:=str(row[7])
			var a:=Vector2(row[0],row[1])
			var b:=Vector2(row[2],row[3])
			if Rect2(Vector2(4930,970),Vector2(820,590)).intersects(Rect2(a.min(b),(b-a).abs()+Vector2.ONE),true):
				crossing_rows.append(row)
			if not CHECK_ROUTES.has(name):
				continue
			var length:=a.distance_to(b)
			var mid:=a.lerp(b,0.5)
			if length<1.0:
				continue
			if name in [Fit.MAIN,"S-590"] and mid.distance_to(ANCHOR)>RADIUS_M:
				continue
			if name=="West Main Street" and mid.distance_to(Vector2(-109,-275))>400.0:
				continue
			if name in [Fit.NORTH_RAMP,Fit.SOUTH_RAMP,Fit.CITY_MAIN] and not m._vertical_alignment.covers(mid,name):
				continue
			var key:=name+" "+str(row[8])
			var item:Dictionary=report.get_or_add(key,{"metres":0.0,"before_up":0.0,"before_down":0.0,
				"after_up":0.0,"after_down":0.0,"before_exceeds_12pct_m":0.0,"after_exceeds_12pct_m":0.0})
			var pieces:=maxi(1,ceili(length/2.0))
			for i in pieces:
				var t0:=float(i)/pieces
				var t1:=float(i+1)/pieces
				var p:=a.lerp(b,t0)
				var q:=a.lerp(b,t1)
				var p_level:=lerpf(row[4],row[5],t0)
				var q_level:=lerpf(row[4],row[5],t1)
				var step:=p.distance_to(q)
				var scale:float=(100.0/step)*(-1.0 if row[8]=="TF" else 1.0)
				var previous_grade:float=(m._imported_deck_height(q,q_level,name)-m._imported_deck_height(p,p_level,name))*scale
				var new_grade:float=(m._deck_height(q,q_level,name)-m._deck_height(p,p_level,name))*scale
				_record(item,previous_grade,new_grade,step)
	var before_separation:=m._imported_deck_height(ANCHOR,1.0,Fit.MAIN)-m._imported_deck_height(ANCHOR,0.0,"S-590")
	var after_separation:=m._deck_height(ANCHOR,1.0,Fit.MAIN)-m._deck_height(ANCHOR,0.0,"S-590")
	var bank_ties:=0.0
	for join: Array in [[Fit.NORTH_JOIN,Fit.NORTH_RAMP],[Fit.SOUTH_JOIN,Fit.SOUTH_RAMP],[Fit.WEST_JOIN,Fit.WINTON]]:
		bank_ties=maxf(bank_ties,absf(m._deck_height(join[0],0.0,Fit.MAIN)-m._deck_height(join[0],0.0,join[1])))
	var crossing_report := _crossings(crossing_rows,m)
	print("ROCHESTER_VERTICAL ",JSON.stringify({"main_report_radius_m":RADIUS_M,
		"before_deck_top_separation_m":before_separation,"after_deck_top_separation_m":after_separation,
		"max_port_gap_m":bank_ties,"corridors":report,"crossings":crossing_report}, "",true))
	var good:bool=m._vertical_alignment.enabled and m._vertical_alignment.city_enabled and bank_ties<0.00001 and after_separation>4.6 \
		and crossing_report.count>=7 and crossing_report.reversed==0 and crossing_report.lost_separation==0
	for key in ["I-490 FT","I-490 TF"]:
		good=good and report.has(key) and maxf(absf(report[key].after_up),absf(report[key].after_down))<6.0
	var town: Dictionary=report.get(Fit.CITY_MAIN+" ",{})
	good=good and not town.is_empty() and maxf(absf(town.after_up),absf(town.after_down))<7.0
	m.free()
	get_tree().quit(0 if good else 1)


func _record(record: Dictionary, before: float, after: float, distance: float) -> void:
	record.metres+=distance
	record.before_up=maxf(record.before_up,before)
	record.before_down=minf(record.before_down,before)
	record.after_up=maxf(record.after_up,after)
	record.after_down=minf(record.after_down,after)
	record.before_exceeds_12pct_m+=distance if absf(before)>12.0 else 0.0
	record.after_exceeds_12pct_m+=distance if absf(after)>12.0 else 0.0


func _crossings(rows: Array, map: Node3D) -> Dictionary:
	var seen := {}
	var count:=0
	var reversed:=0
	var lost:=0
	var minimum:=INF
	var first_fail: Array=[]
	for i in rows.size():
		var a: Array=rows[i]
		var pa:=Vector2(a[0],a[1])
		var qa:=Vector2(a[2],a[3])
		for j in range(i+1,rows.size()):
			var b: Array=rows[j]
			if a[7]==b[7]:
				continue
			var pb:=Vector2(b[0],b[1])
			var qb:=Vector2(b[2],b[3])
			var xy: Variant=Geometry2D.segment_intersects_segment(pa,qa,pb,qb)
			if not xy is Vector2 or (not map._vertical_alignment.covers(xy,a[7])
					and not map._vertical_alignment.covers(xy,b[7])):
				continue
			var ua:=clampf(pa.distance_to(xy)/pa.distance_to(qa),0.0,1.0)
			var ub:=clampf(pb.distance_to(xy)/pb.distance_to(qb),0.0,1.0)
			var ga:=lerpf(a[4],a[5],ua)
			var gb:=lerpf(b[4],b[5],ub)
			if absf(ga-gb)<0.6:
				continue # not a grade-separated source key
			var key:=[Vector2i(roundi(xy.x*10.0),roundi(xy.y*10.0)),a[7],b[7]]
			if seen.has(key):
				continue
			seen[key]=true
			var before:float=signf(ga-gb)*(map._imported_deck_height(xy,ga,a[7])-map._imported_deck_height(xy,gb,b[7]))
			var after:float=signf(ga-gb)*(map._deck_height(xy,ga,a[7])-map._deck_height(xy,gb,b[7]))
			minimum=minf(minimum,after)
			count+=1
			reversed+=int(after<=0.0)
			lost+=int(after<3.4 and before>=3.4)
			if after<=0.0 or (after<3.4 and before>=3.4):
				first_fail.append([xy,a[7],b[7],before,after])
	return {"count":count,"reversed":reversed,"lost_separation":lost,"min_top_gap_m":minimum,"first_fail":first_fail}
