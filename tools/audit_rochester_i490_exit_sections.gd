## Actual road cross sections, not merely the input GIS centerline.
## Optional last parameter "strict" enforces local design targets; see audit doc.
extends Node

const Data = preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const MONROE_WB := Vector2(2129.23,1238.80)
const CULVER_WB := Vector2(3331.43,1126.34)

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size()<1 or not FileAccess.file_exists(args[0]):
		push_error("Supply westbound rows from audit_rochester_i490_exit_scale.py --west-rows FILE")
		get_tree().quit(2)
		return
	var selected: Variant = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	if not selected is Array or selected.is_empty():
		get_tree().quit(2)
		return
	var data := Data.new()
	data.prepare(false,null,2,[])
	var n:=0
	var fine_n:=0
	var highest:= -INF
	var lowest_width:=INF
	var nearest_m:=INF
	var nearest_c:=INF
	var monroe:Dictionary={}
	var culver:Dictionary={}
	var deck_errors:Array[float]=[]
	var merge_counts: Dictionary = {}
	var culver_window := [0, 0]
	for raw:Array in selected:
		var a:=Vector2(raw[0],raw[1]);var b:=Vector2(raw[2],raw[3])
		var tile:=Vector2i(((a+b)*0.5/256.0).floor())
		var row:Array=[]
		for other:Array in data.roads.get("%d,%d"%[tile.x,tile.y],[]):
			if other[9]==raw[9] and Vector2(other[0],other[1]).distance_to(a)<0.01 and Vector2(other[2],other[3]).distance_to(b)<0.01:
				row=other
				break
		if row.is_empty():
			push_error("Missing source row: "+str(raw[9]))
			get_tree().quit(2)
			return
		var bearing:=a.direction_to(b)
		var norm:=Vector2(-bearing.y,bearing.x)
		for sec:Dictionary in data._sample_sections(row,{},false):
			var mid:Vector3=sec.mid
			var p:=Vector2(mid.x,mid.z)
			var width:float=sec.left.distance_to(sec.right)
			n+=1
			var lane: Dictionary = sec.lane_meta
			var count := int(lane.get("inventory_lanes", -1))
			if row[9] == "442396988" and p.x >= 3330.0 and p.x <= 3350.0:
				culver_window[0] += 1
				if count == 3 and bool(lane.get("merge_aux", false)) and width >= 3.0 * 3.749:
					culver_window[1] += 1
			var site := str(lane.get("merge_site", ""))
			if not site.is_empty():
				merge_counts[site] = int(merge_counts.get(site, 0)) + 1
			lowest_width=minf(lowest_width,width)
			if p.distance_to(CULVER_WB)<nearest_c:
				nearest_c=p.distance_to(CULVER_WB)
				culver={"record":row[9],"x":p.x,"z":p.y,"width_m":width,
					"lanes":count,"through_paint_width_m":float(lane.get("paint_span",0.0))*2.0,
					"auxiliary_marking":bool(lane.get("merge_aux",false))}
			if p.x<=1600.0 or not is_zero_approx(float(sec.level)):
				continue
			fine_n+=1
			var field:=_native(data,p)
			deck_errors.append(mid.y-field)
			highest=maxf(highest,mid.y-field)
			if p.distance_to(MONROE_WB)>=nearest_m:
				continue
			nearest_m=p.distance_to(MONROE_WB)
			var modeled:Array=[]
			var surveyed:Array=[]
			var bank_crossings: Array[String] = []
			for offset:float in [-45.0,45.0]:
				var side:=p+norm*offset
				modeled.append(data.grade.sample(side)-mid.y)
				surveyed.append(_native(data,side)-field)
				bank_crossings.append(_bank_pavement(data, side))
			monroe={"record":row[9],"x":p.x,"z":p.y,"crown_m":mid.y,
				"bare_earth_m":field,"modeled_bank_rise_m":modeled,"source_bank_rise_m":surveyed, "bank_crossings":bank_crossings}
	if n==0 or fine_n==0 or nearest_m>6.0 or nearest_c>6.0 or monroe.is_empty() or culver.is_empty():
		push_error("Corridor, fine ground or a named cross-section anchor was not tested")
		get_tree().quit(2)
		return
	deck_errors.sort()
	print("I490_EXIT_SECTIONS ",JSON.stringify({"stations":n,"fine_stations":fine_n,
		"minimum_width_m":lowest_width,"median_crown_minus_ground_m":deck_errors[fine_n/2],
		"maximum_crown_minus_ground_m":highest,"monroe_underpass":monroe,"culver_merge":culver,
		"culver_window_total_and_joined":culver_window,"westbound_authored_section_count":merge_counts}))
	var run_start := Vector2(3460.00, 1114.07)
	var run_end := Vector2(974.99, 768.00)
	var start_y: float = data._deck_height(run_start, 0.0, "I-490")
	var end_y: float = data._deck_height(run_end, 0.0, "I-490")
	var gps: Dictionary = data.road_router.route(Vector3(run_start.x, start_y, run_start.y), run_end, end_y)
	var roads: PackedStringArray = gps.get("road_names", PackedStringArray())
	# Start before the Culver split and end just past the Clinton split to
	# avoid an ambiguous snap exactly where expressway and exit share a port.
	var control_length := 2659.61 + run_start.distance_to(Vector2(3410.22, 1119.33)) \
		+ run_end.distance_to(Vector2(986.25, 788.80))
	var gps_distance: float = gps.get("length_m", 0.0)
	var gps_ok: bool = gps.get("status") == "ok" and roads.size() > 30 \
		and roads.count("I-490") == roads.size() and absf(gps_distance - control_length) <= 1.0
	print("I490_CORRIDOR_GPS ", JSON.stringify({"metres":gps_distance,"control_metres":control_length,"matched":gps_ok}))
	var pass_design: bool = culver.lanes == 3 and culver.auxiliary_marking and culver.width_m >= 3.0 * 3.749 \
		and absf(culver.through_paint_width_m - 3.0 * 3.749) < 0.03 and culver_window[0] >= 3 \
		and culver_window[0] == culver_window[1] and absf(monroe.crown_m - monroe.bare_earth_m) < 0.75
	var clean_banks := 0
	for i: int in range(2):
		var crossing: String = monroe.bank_crossings[i]
		if crossing.is_empty():
			clean_banks += 1
			pass_design = pass_design and absf(monroe.modeled_bank_rise_m[i] - monroe.source_bank_rise_m[i]) < 1.0
		else:
			# The old south control is inside Field Street pavement. Keep it in
			# the report, but test that named road with its own deck/collision probe.
			pass_design = pass_design and crossing == "Field Street"
	pass_design = pass_design and clean_banks >= 1 and gps_ok
	print("I490_DESIGN_GATE ", "PASS" if pass_design else "OPEN")
	get_tree().quit(1 if args.has("strict") and not pass_design else 0)

func _native(data:RefCounted,p:Vector2)->float:
	return data._elevation(p.x,p.y)+data.grade._terrain_detail.residual_at(p)


func _bank_pavement(data: RefCounted, p: Vector2) -> String:
	var center := Vector2i((p / 256.0).floor())
	var closest := INF
	var name := ""
	for y in range(center.y - 1, center.y + 2):
		for x in range(center.x - 1, center.x + 2):
			for row: Array in data.roads.get("%d,%d" % [x, y], []):
				if not is_zero_approx(float(row[4])) or not is_zero_approx(float(row[5])):
					continue
				var a := Vector2(row[0], row[1])
				var b := Vector2(row[2], row[3])
				var d := p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))
				if d <= float(row[6]) and d < closest:
					closest = d
					name = str(row[7])
	return name
