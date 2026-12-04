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
			lowest_width=minf(lowest_width,width)
			if p.distance_to(CULVER_WB)<nearest_c:
				nearest_c=p.distance_to(CULVER_WB)
				culver={"record":row[9],"x":p.x,"z":p.y,"width_m":width,
					"lanes":sec.lane_meta.get("inventory_lanes",-1)}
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
			for offset:float in [-45.0,45.0]:
				var side:=p+norm*offset
				modeled.append(data.grade.sample(side)-mid.y)
				surveyed.append(_native(data,side)-field)
			monroe={"record":row[9],"x":p.x,"z":p.y,"crown_m":mid.y,
				"bare_earth_m":field,"modeled_bank_rise_m":modeled,"source_bank_rise_m":surveyed}
	if n==0 or fine_n==0 or nearest_m>6.0 or nearest_c>6.0 or monroe.is_empty() or culver.is_empty():
		push_error("Corridor, fine ground or a named cross-section anchor was not tested")
		get_tree().quit(2)
		return
	deck_errors.sort()
	print("I490_EXIT_SECTIONS ",JSON.stringify({"stations":n,"fine_stations":fine_n,
		"minimum_width_m":lowest_width,"median_crown_minus_ground_m":deck_errors[fine_n/2],
		"maximum_crown_minus_ground_m":highest,"monroe_underpass":monroe,"culver_merge":culver}))
	var pass_design:bool=culver.lanes>=3 and culver.width_m>=3.0*3.749 and absf(monroe.crown_m-monroe.bare_earth_m)<0.75
	for i:int in range(2):
		pass_design=pass_design and absf(monroe.modeled_bank_rise_m[i]-monroe.source_bank_rise_m[i])<1.0
	print("I490_DESIGN_GATE ", "PASS" if pass_design else "OPEN")
	get_tree().quit(1 if args.has("strict") and not pass_design else 0)

func _native(data:RefCounted,p:Vector2)->float:
	return data._elevation(p.x,p.y)+data.grade._terrain_detail.residual_at(p)
