## Native, read-only corridor census. Compare *actual* paint metadata/physical
## width against source-bound RIS bands; do not treat auxiliary lanes/unknown
## evidence as fabricated mismatches. Output one triage record per station.
extends Node
const Boot=preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const Road=preload("res://ff27/scripts/roads/rochester_road_sections.gd")
const Lanes=preload("res://ff27/scripts/roads/rochester_highway_lanes.gd")
const Finish=preload("res://ff27/scripts/roads/rochester_surface_kit.gd")
const RouterPolicy=preload("res://ff27/scripts/rochester/rochester_speed_policy.gd")
const GradeReview=preload("res://ff27/scripts/rochester/rochester_deck_repairs.gd")
const Fork=preload("res://ff27/scripts/roads/rochester_motorway_fork.gd")
const SURFACE_WIDTH_REVIEW_M:=0.20

static func _flat(v:Vector3)->Vector2:
	return Vector2(v.x,v.z)

static func _xyz(v:Vector3)->Array:
	return [v.x,v.y,v.z]

static func _xyz_frame(frame:Dictionary)->Dictionary:
	return {"left":_xyz(frame.left),"mid":_xyz(frame.mid),"right":_xyz(frame.right)}

static func _add(target:Dictionary,key:String,value:float)->void:
	target[key]=float(target.get(key,0.0))+value

static func port_id(row:Array,start:bool)->String:
	var n:=0 if start else 2
	return "%d,%d,%d"%[roundi(float(row[n])*100.),roundi(float(row[n+1])*100.),roundi(float(row[4 if start else 5])*100.)]

static func row_id(row:Array)->String:
	return "%s:%s>%s"%[str(row[9]),port_id(row,true),port_id(row,false)]

func _ready()->void:
	var boot:=Boot.new()
	boot.prepare(false,null,2,[])
	if not boot.error.is_empty():
		push_error(boot.error)
		get_tree().quit(2)
		return
	var args:=OS.get_cmdline_user_args()
	var branch_ids:Dictionary={}
	var subset_i:=args.find("--branch-ids")
	if subset_i>=0:
		if subset_i+1>=args.size():get_tree().quit(2);return
		var subset:Variant=JSON.parse_string(FileAccess.get_file_as_string(args[subset_i+1]))
		if not subset is Array or subset.is_empty():get_tree().quit(2);return
		for id:String in subset:
			branch_ids[id]=true
	var grade_review: RefCounted
	var review_i := args.find("--grade-review")
	var section_height := boot._deck_height
	if review_i>=0:
		if subset_i<0 or review_i+1>=args.size():get_tree().quit(2);return
		var review:Variant=JSON.parse_string(FileAccess.get_file_as_string(args[review_i+1]))
		if not review is Dictionary or review.get("schema")!="fq-i490-grade-preview-1" \
				or review.get("default_authority")!=false or review.get("pack_sha256")!=boot.base_sha256:
			push_error("Refusing mismatched I-490 grade review")
			get_tree().quit(2)
			return
		var courses:Array=review.get("profiles",[])
		if courses.size()!=2:
			get_tree().quit(2)
			return
		grade_review=GradeReview.new()
		grade_review.prepare(boot.roads,func(p:Vector2,t:float,route:String)->float: return boot._deck_height(p,t,route),courses)
		if grade_review.active.size()!=courses.size():
			push_error("Unbound exact grade preview: %s" % grade_review.rejected)
			get_tree().quit(2)
			return
		section_height=func(p:Vector2,t:float,route:String)->float:
			var y:float=grade_review.height_at(p,route,t)
			return y if is_finite(y) else boot._deck_height(p,t,route)
	var xyz:=args.has("--xyz")
	var surface_points:Array=[]
	var points_i:=args.find("--surface-points")
	if points_i>=0:
		if points_i+1>=args.size():get_tree().quit(2);return
		var request:Variant=JSON.parse_string(FileAccess.get_file_as_string(args[points_i+1]))
		if not request is Array or request.size()>16000:get_tree().quit(2);return
		for point:Variant in request:
			if not point is Array or point.size()!=2 or not (point[0] is float or point[0] is int) or not (point[1] is float or point[1] is int):
				get_tree().quit(2)
				return
			var p:=Vector2(point[0],point[1])
			surface_points.append({"xz":point,"terrain_y":boot.grade.triangle_height(p),"dem_y":boot._elevation(p.x,p.y)})
	var graph:FileAccess
	var graph_i:=args.find("--network")
	if graph_i>=0:
		if graph_i+1>=args.size():get_tree().quit(2);return
		graph=FileAccess.open(args[graph_i+1],FileAccess.WRITE)
		if graph==null:get_tree().quit(2);return
	var inventory_export:FileAccess
	var inventory_i:=args.find("--inventory")
	if inventory_i>=0:
		if inventory_i+1>=args.size():get_tree().quit(2);return
		inventory_export=FileAccess.open(args[inventory_i+1],FileAccess.WRITE)
		if inventory_export==null:get_tree().quit(2);return
	var encoded:Dictionary={"source_rows":0,"source_m":0.0,"ris_m":0.0,"strips":0,"rendered_m":0.0,
		"status_m":{},"status_strips":{},"source_lane_m":{},"source_width_m":{},"native_through_lane_m":{},
		"max_offset_m":0.0,"flag_m":{},"flag_strips":{},"all_records":[]}
	for tile:String in boot.roads:
		for row:Array in boot.roads[tile]:
			if inventory_export!=null and str(row[7])=="I-490":
				var exact_bands:Array=row[10][Lanes.TABLE_FIELD] if Lanes.has(row) else []
				var spec:=Fork.get_spec(row)
				inventory_export.store_line(JSON.stringify({
					"row":row_id(row),"a":port_id(row,true),"b":port_id(row,false),"flow":str(row[8]),
					"fork":str(spec.get("site",{}).get("id","")),"bands":exact_bands}))
			if graph!=null:
				var f:=Fork.get_spec(row)
				var e:Dictionary={"id":row_id(row),"source":str(row[9]),"a":port_id(row,true),"b":port_id(row,false),
					"flow":str(row[8]),"road":str(row[7]),"class":RouterPolicy.road_class(row),"tile":tile,
					"fork":str(f.get("site",{}).get("id","")),"fork_role":str(f.get("role",""))}
				graph.store_line(JSON.stringify(e))
			if (not branch_ids.has(row_id(row))) if subset_i>=0 else (str(row[7])!="I-490"):continue
			encoded.source_rows+=1
			var start:=Vector2(row[0],row[1])
			var leg:=Vector2(row[2],row[3])-start
			var native_m:=leg.length()
			encoded.source_m+=native_m
			var bands:Array=row[10][Lanes.TABLE_FIELD] if Lanes.has(row) else []
			for source:Array in bands:
				var metres:=native_m*(float(source[1])-float(source[0]))
				_add(encoded.source_lane_m,str(int(source[2])),metres)
				_add(encoded.source_width_m,str(snappedf(float(source[3]),.0001)),metres)
				encoded.ris_m+=metres
			var frames:Array=boot._sample_sections(row,{},false)
			if grade_review!=null:
				frames=Road.sample(row,boot.topology,boot.junctions,section_height,
					Finish.row_stations(boot.stations,row),{},false,boot.horizontal_reference.row_spec(row))
			for k in range(1,frames.size()):
				var a:=Road.for_strip(frames[k-1],frames[k])
				var b:=Road.for_strip(frames[k],frames[k-1])
				var aa:=_flat(a.mid); var bb:=_flat(b.mid)
				var p:=aa.lerp(bb,.5)
				var metres:=aa.distance_to(bb)
				if metres<.001:continue
				var meta:Dictionary=a.lane_meta
				var later:Dictionary=b.lane_meta
				var na:=float(meta.get("inventory_station",(aa-start).dot(leg)/leg.length_squared()))
				var nb:=float(later.get("inventory_station",(bb-start).dot(leg)/leg.length_squared()))
				var location:=clampf((na+nb)*.5,0.,1.)
				var fact:=Lanes._band(bands,location)
				var code:=int(meta.get("strip_code",Finish.paint_code(row)))
				var through:=(absi(code)>>3)&7
				var reverse:=(absi(code)&511)>>6
				var flags:=absi(code)&7
				var aux:=int(meta.get("merge_aux_count",0))
				var paint:float=float(meta.get("paint_span",float(a.width)-.65))+float(later.get("paint_span",float(b.width)-.65))
				var width:=paint/float(through+reverse) if through+reverse>0 else 0.
				var geom_lateral:Vector2=aa.direction_to(bb).orthogonal()
				var deck_perp_width:float=(absf((_flat(a.left)-_flat(a.right)).dot(geom_lateral))+absf((_flat(b.left)-_flat(b.right)).dot(geom_lateral)))*.5
				var asphalt:=(_flat(a.right).distance_to(_flat(a.left))+_flat(b.right).distance_to(_flat(b.left)))*.5
				var which:=str(meta.get("merge_site",""))
				var group:="unsupported"
				var src_count:=-1; var src_width:=0.; var ris_id:=-1; var src_asphalt:=0.
				var issues:Array[String]=[]
				if not fact.is_empty():
					src_count=int(fact[2]); src_width=float(fact[3]); ris_id=int(fact[7])
					src_asphalt=src_count*src_width+float(fact[4])+float(fact[5])
					if which.is_empty():
						if int(meta.get("inventory_lanes",-1))!=src_count:issues.append("metadata_count")
						if through+reverse!=src_count:issues.append("encoded_count")
						if src_count>1 and (flags&4)==0:issues.append("no_lane_divider_code")
						if (flags&1)==0:issues.append("no_edge_line_code")
						if absf(width-src_width)>SURFACE_WIDTH_REVIEW_M:issues.append("painted_lane_width")
						if absf(deck_perp_width-src_asphalt)>.5:issues.append("total_paved_width")
					if not which.is_empty():issues.append("fork_evidence_review")
					if not which.is_empty():
						group="fork_reconcile_auxiliary"
					elif through!=src_count:
						group="lane_count_review"
					elif absf(width-src_width)>SURFACE_WIDTH_REVIEW_M:
						group="width_review"
					else:
						group="source_matches_paint"
				if fact.is_empty():issues.append("missing_registered_RIS")
				for issue:String in issues:
					_add(encoded.flag_m,issue,metres)
					_add(encoded.flag_strips,issue,1.)
				_add(encoded.status_m,group,metres)
				_add(encoded.status_strips,group,1.)
				_add(encoded.native_through_lane_m,str(through),metres)
				encoded.strips+=1; encoded.rendered_m+=metres
				var cross_offset:=p.distance_to(start+leg*location)
				encoded.max_offset_m=maxf(encoded.max_offset_m,cross_offset)
				encoded.all_records.append({"source_row":row_id(row),"from_fraction":na,"to_fraction":nb,"source":str(row[9]),"tile":tile,"source_flow":str(row[8]),"x":p.x,"z":p.y,
					"interval_m":metres,"ris_oid":ris_id,"source_lanes":src_count,"source_lane_width_m":src_width,"station_fraction":location,
					"native_through_lanes":through,"native_reverse_lanes":reverse,"native_lane_width_m":width,"native_aux_configured":aux,
					"native_aux_joined":bool(meta.get("merge_aux",false)),"native_cross_section_length_m":asphalt,"native_perpendicular_paved_width_m":deck_perp_width,
					"source_total_paved_width_m":src_asphalt,"native_inventory_lanes":int(meta.get("inventory_lanes",-1)),
					"frame_start_xz":[aa.x,aa.y],"frame_end_xz":[bb.x,bb.y],
					"native_positive_shift_m":(float(meta.get("paint_shift",0.))+float(later.get("paint_shift",0.)))*.5*signi(code),
					"native_painted_travel_span_m":paint,"source_painted_travel_span_m":src_count*src_width,
					"native_strip_code":code,"native_vertex_paint_code":int(meta.get("paint_code",Finish.paint_code(row))),
					"source_record_quality_flags":int(fact[8]) if not fact.is_empty() else 0,
					"native_lane_mark_flag":(flags&4)!=0,"native_edge_mark_flag":(flags&1)!=0,
					"native_clearance_a":float(a.get("paint_clearance",1.)),"native_clearance_b":float(b.get("paint_clearance",1.)),
					"flags":issues,
					"offset_from_source_chord_m":cross_offset,"fork":which,"status":group})
				if xyz:
					var record:Dictionary=encoded.all_records.back()
					record["frame_start_xyz"]=_xyz_frame(a)
					record["frame_end_xyz"]=_xyz_frame(b)
	if points_i>=0:
		encoded["surface_points"]=surface_points
	# This is a lane-evidence gate, not an attestation of aerial agreement.
	var collected:bool=encoded.source_rows>0 and encoded.strips>0 and (encoded.ris_m>0. or subset_i>=0)
	encoded["lane_evidence_clear"]=collected and encoded.flag_strips.is_empty()
	if graph!=null:graph.close()
	if inventory_export!=null:inventory_export.close()
	if not args.is_empty() and not args[0].begins_with("--"):
		var dst:=FileAccess.open(args[0],FileAccess.WRITE)
		if dst==null: get_tree().quit(2);return
		dst.store_string(JSON.stringify(encoded))
		dst.close()
	encoded.erase("all_records")
	encoded.erase("surface_points")
	print("FQ_I490_LANE_TRUTH ",JSON.stringify(encoded))
	get_tree().quit(0 if collected and (not args.has("--require-clear") or encoded.lane_evidence_clear) else 1)
