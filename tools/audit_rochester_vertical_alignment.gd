## Read-only diagnostic for the actual runtime longitudinal reference, not measured road geometry.
## godot --headless --path . res://tools/audit_rochester_vertical_alignment.tscn
extends Node

const Rochester=preload("res://ff27/scripts/rochester/rochester_map.gd")
const ANCHOR := Vector2(5310.01,1233.86)
const RADIUS_M := 110.0

func _ready()->void:
	var m:=Rochester.new()
	var rows:Variant=JSON.parse_string(FileAccess.get_file_as_bytes(Rochester.GIS_PATH).decompress_dynamic(
		Rochester.MAX_GIS_BYTES,FileAccess.COMPRESSION_GZIP).get_string_from_utf8())
	if not rows is Dictionary or not rows.has("heights") or not rows.has("roads"):
		printerr("Could not decode Rochester GIS source")
		m.free()
		get_tree().quit(1)
		return
	m._heights=Marshalls.base64_to_raw(rows.heights)
	var report := {}
	for tile_rows:Array in rows.roads.values():
		for row:Array in tile_rows:
			var name:=str(row[7])
			if name not in ["I-490","S-590"]:
				continue
			var a:=Vector2(row[0],row[1])
			var b:=Vector2(row[2],row[3])
			var len:=a.distance_to(b)
			if len<1.0 or a.lerp(b,0.5).distance_to(ANCHOR)>RADIUS_M:
				continue
			var lo:=m._deck_height(a,row[4],name)
			var hi:=m._deck_height(b,row[5],name)
			var percent:float=(hi-lo)*100.0/len
			# The source geometry is stored A→B; report ascent in the permitted travel direction.
			if row[8]=="TF":
				percent=-percent
			var k:=name+" "+str(row[8])
			var item:Dictionary=report.get_or_add(k,{"rows":0,"metres":0.0,
				"steepest_ascent_pct":-INF,"steepest_descent_pct":INF,"metres_over_12pct":0.0})
			item.rows+=1
			item.metres+=len
			if absf(percent)>12.0:
				item.metres_over_12pct+=len
			if percent>item.steepest_ascent_pct:
				item.steepest_ascent_pct=percent
				item.ascent_source_id=row[9]
			if percent<item.steepest_descent_pct:
				item.steepest_descent_pct=percent
				item.descent_source_id=row[9]
	var center_clearance:=m._deck_height(ANCHOR,1.0,"I-490")-m._deck_height(ANCHOR,0.0,"S-590")
	print("ROCHESTER_VERTICAL ",JSON.stringify({"anchor_xz":[ANCHOR.x,ANCHOR.y],"radius_m":RADIUS_M,
		"reference_deck_top_separation_m":center_clearance,"corridors":report,
		"interpretation":"Endpoint-average slopes of the game's DEM plus topological offset; not physical surveys. 12% is a QA flag, not a design limit. Does not infer a fix or assert soffit headroom."},"",true))
	m.free()
	get_tree().quit(0 if report.size()>=4 else 1)

