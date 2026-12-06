## Citywide native pavement/footway intersection census.
## Parking extenders and authored pads have separate live checks. Measure
## exact baseline geometry, not whether a nearby road name or line crosses.
extends Node

const Data := preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const Walk := preload("res://ff27/scripts/roads/rochester_sidewalk_ribbons.gd")
const Kit := preload("res://ff27/scripts/roads/rochester_surface_kit.gd")
const Road := preload("res://ff27/scripts/roads/rochester_road_sections.gd")
const Signals := preload("res://ff27/scripts/roads/rochester_signal_network.gd")
const West := preload("res://ff27/scripts/roads/rochester_west_main_junction.gd")
const Axes := preload("res://ff27/scripts/roads/rochester_short_footway_axes.gd")
const Clear := preload("res://ff27/scripts/roads/rochester_footway_pavement_clearance.gd")


func _ready()->void:
	call_deferred("_run")


func _run()->void:
	var data:=Data.new()
	data.prepare(false,null,2,[])
	if not data.error.is_empty():
		push_error(data.error)
		get_tree().quit(2)
		return
	var signals:=Signals.new()
	add_child(signals)
	await signals.configure(data.junctions,data._deck_height,data._sample_sections,Callable(),
		data.roads,data.west_main_patch,data.bicycle,data.signal_layouts)
	var args:=OS.get_cmdline_user_args()
	var results:Array[Dictionary]=[]
	var axis_compare:=args.has("--short-axis-compare")
	var axis_results:Array[Dictionary]=[]
	var axis_cache:Dictionary={}
	var selected:=Array(args.slice(1)).filter(func(arg:String)->bool: return not arg.begins_with("--"))
	var all_tiles:=data.roads.keys()
	all_tiles.sort()
	var totals:Dictionary={"tiles":0,"walk_tiles":0,"affected_tiles":0,"clipped_walk_faces":0,
		"clipped_curb_faces":0,"clipped_walk_m2":0.0}
	var milliseconds:Array[float]=[]
	for key:String in all_tiles:
		if not selected.is_empty() and not selected.has(key):
			continue
		var xy:=key.split(",")
		var tile:=Vector2i(int(xy[0]),int(xy[1]))
		var origin:=Vector2(tile)*Data.TILE
		var shift:=Vector3(origin.x,0.0,origin.y)
		var rows:Array=data.roads[key]
		totals.tiles+=1
		if not rows.any(func(row:Array)->bool: return Kit.eligible_walk(row)):
			continue
		var patches:Array=data.junctions.by_tile.get(key,[]).duplicate()
		var custom:=data.west_main_patch if tile==West.TILE else {}
		if not custom.is_empty():
			patches.append({"faces":custom.faces})
		var cuts:Dictionary=custom.get("cuts",{})
		var st:=SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for patch:Dictionary in patches:
			for v:Vector3 in patch.faces:
				st.set_normal(Vector3.UP)
				st.set_uv(Vector2.ZERO)
				st.set_uv2(Vector2.ZERO)
				st.set_color(Color.WHITE)
				st.add_vertex(v-shift)
		var fascia:=SurfaceTool.new()
		fascia.begin(Mesh.PRIMITIVE_TRIANGLES)
		var runs:Array=[]
		var peers:Dictionary={}
		var trial_rows:Dictionary={}
		for i:int in rows.size():
			var row:Array=rows[i]
			var cut:Dictionary=cuts.get(i,{})
			var sections:Array=data._sample_sections(row,cut,false)
			if sections.size()<2:
				continue
			_add_strips(st,fascia,sections,shift)
			if not Kit.eligible_walk(row):
				continue
			var flags:=Walk.resolve_fitted_seams(row,sections,data.topology,data._sample_sections,peers) if cut.is_empty() else Vector2i.ZERO
			var junction:Dictionary=data.junctions.endpoints.get(row,{})
			runs.append({"row":row,"sections":sections,"west_main":not cut.is_empty(),
				"opening_a":sections[0].opening_a,"opening_b":sections[-1].opening_b,
				"ordinary_curb_through_a":flags.x>0,"ordinary_curb_through_b":flags.y>0,
				"corner_a":junction.get(true,{}).get("corners",{}),"corner_b":junction.get(false,{}).get("corners",{})})
			if axis_compare and custom.is_empty():
				var trial:=Axes.for_run(row,sections,data.topology,data._sample_sections,axis_cache,signals.curb_crossings)
				if not trial.is_empty():
					trial_rows[row]=trial
		if runs.is_empty() or (axis_compare and trial_rows.is_empty()):
			continue
		var result:Dictionary=await Walk.bake(runs,origin,patches,null,null,Callable(),signals.curb_crossings,data.roads)
		if result.is_empty():
			continue
		totals.walk_tiles+=1
		st.index()
		var asphalt:=st.commit()
		var t:=Time.get_ticks_usec()
		var clear:=Clear.new(asphalt)
		var walk_data:=clear.clip_mesh(result.walk)
		var curb_data:=clear.clip_mesh(result.curb)
		var ms:=float(Time.get_ticks_usec()-t)*0.001
		milliseconds.append(ms)
		if axis_compare:
			for run:Dictionary in runs:
				if trial_rows.has(run.row):
					run["short_axes"]=trial_rows[run.row]
			var candidate:Dictionary=await Walk.bake(runs,origin,patches,null,null,Callable(),signals.curb_crossings,data.roads)
			if candidate.is_empty():
				push_error("candidate lost the entire walk tile "+key)
				get_tree().quit(3)
				return
			var trial_walk:=clear.clip_mesh(candidate.walk)
			var trial_curb:=clear.clip_mesh(candidate.curb)
			axis_results.append({"tile":key,"edited_rows":trial_rows.size(),
				"walk_area_before":walk_data.removed_m2,"walk_area_after":trial_walk.removed_m2,
				"curb_area_before":curb_data.removed_m2,"curb_area_after":trial_curb.removed_m2})
		if walk_data.removed_m2+curb_data.removed_m2<0.01:
			continue
		totals.affected_tiles+=1
		totals.clipped_walk_faces+=walk_data.changed_faces
		totals.clipped_curb_faces+=curb_data.changed_faces
		totals.clipped_walk_m2+=walk_data.removed_m2
		results.append({"tile":key,"walk_m2":walk_data.removed_m2,"walk_faces":walk_data.changed_faces,
			"curb_m2":curb_data.removed_m2,"curb_faces":curb_data.changed_faces,"prototype_ms":ms})
	milliseconds.sort()
	if not milliseconds.is_empty():
		for p:float in [0.5,0.95,1.0]:
			totals["runtime_ms_p"+str(int(p*100))]=milliseconds[floori(p*(milliseconds.size()-1))]
	results.sort_custom(func(a:Dictionary,b:Dictionary)->bool: return a.walk_m2>b.walk_m2)
	if not args.is_empty():
		var file:=FileAccess.open(args[0],FileAccess.WRITE)
		if file==null:
			get_tree().quit(2)
			return
		file.store_string(JSON.stringify({"totals":totals,"district_tiles":results,"short_axis_compare":axis_results}))
	print("FQ_FOOTWAY_PAVEMENT_AUDIT ",JSON.stringify(totals))
	get_tree().quit(0 if totals.walk_tiles>0 else 1)


# Use the shipped strip emitter, including alternate fitted fork mouths.
static func _add_strips(st:SurfaceTool,fascia:SurfaceTool,sections:Array,shift:Vector3)->void:
	for i:int in range(1,sections.size()):
		var a:=Road.for_strip(sections[i-1],sections[i])
		var b:=Road.for_strip(sections[i],sections[i-1])
		Road.emit_strip(st,fascia,a,b,shift,0.0,0.38)
