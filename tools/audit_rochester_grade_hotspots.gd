## Network-wide screening (not a road survey). Samples actual configured
## road heights, not map texture, over each original GIS fragment.
extends Node

const Map = preload("res://ff27/scripts/rochester/rochester_map.gd")
const STEP_M := 2.0
const REVIEW_GRADE := 0.12
const TOP_N := 16


func _ready() -> void:
	var scene := Map.new()
	var packed := FileAccess.get_file_as_bytes(Map.GIS_PATH)
	var decoded: Variant = JSON.parse_string(packed.decompress_dynamic(Map.MAX_GIS_BYTES,FileAccess.COMPRESSION_GZIP).get_string_from_utf8())
	if not decoded is Dictionary or not decoded.has("heights") or not decoded.has("roads"):
		scene.free()
		get_tree().quit(1)
		return
	scene._heights = Marshalls.base64_to_raw(decoded.heights)
	scene._grade = Map.TerrainGrade.new()
	scene._grade.prepare_cut_transitions(decoded.roads)
	scene._vertical_alignment.prepare(decoded.roads,scene._imported_deck_height)
	var profiles := {}
	var rows := 0
	var named_rows := 0
	for roads: Array in decoded.roads.values():
		for row: Array in roads:
			rows+=1
			var name := str(row[7]).strip_edges()
			if name.is_empty():
				continue
			var a := Vector2(float(row[0]),float(row[1]))
			var b := Vector2(float(row[2]),float(row[3]))
			var metres := a.distance_to(b)
			if metres<1.0:
				continue
			named_rows+=1
			var n := maxi(1,ceili(metres/STEP_M))
			var step := metres/n
			var stats: Dictionary = profiles.get_or_add(name,{"name":name,"length_m":0.0,"over_12pct_m":0.0,"max_abs_pct":0.0})
			stats.length_m+=metres
			var old: float = scene._deck_height(a,float(row[4]),name)
			for i in range(1,n+1):
				var t := float(i)/n
				var p := a.lerp(b,t)
				var y: float = scene._deck_height(p,lerpf(float(row[4]),float(row[5]),t),name)
				var slope := absf(y-old)/step
				if slope>REVIEW_GRADE:
					stats.over_12pct_m+=step
				if slope*100.0>float(stats.max_abs_pct):
					stats.max_abs_pct=slope*100.0
					stats.worst_map_xz=[snappedf(p.x,0.1),snappedf(p.y,0.1)]
					stats.nys_id=str(row[9])
				old=y
	var top: Array = profiles.values()
	top.sort_custom(func(a: Dictionary,b: Dictionary) -> bool: return a.over_12pct_m>b.over_12pct_m)
	print("ROCHESTER_HOTSPOTS ",JSON.stringify({"source_rows":rows,"named_rows_sampled":named_rows,"sample_m":STEP_M,
		"warning":"centerlines and DEM; review steepness, do not automatically flatten real terrain or assume clearance",
		"hotspots":top.slice(0,TOP_N)}))
	scene.free()
	get_tree().quit(0 if named_rows>10000 else 1)
