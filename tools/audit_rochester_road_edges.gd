## Audit native near-road cross sections, including protected fork/taper recipes.
## Backward edge projection is a warning, not necessarily an inverted triangle.
## Reproduce emit_strip triangle winding in the ground plane before classifying.
extends Node
const Data = preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const Sections = preload("res://ff27/scripts/roads/rochester_road_sections.gd")
const Fork = preload("res://ff27/scripts/roads/rochester_motorway_fork.gd")
const Patch = preload("res://ff27/scripts/roads/rochester_west_main_junction.gd")
static func flat(v: Vector3) -> Vector2:
	return Vector2(v.x,v.z)
func _ready() -> void:
	var d := Data.new()
	d.prepare(false,null,2,[])
	if not d.error.is_empty():
		push_error(d.error); get_tree().quit(2); return
	# Isolated audit instance only; allow the compiler to regenerate raw fit inputs.
	if OS.get_cmdline_user_args().has("--uncorrected-ordinary") and "ordinary_edge_fit" in d.topology:
		d.topology.set("ordinary_edge_fit",null)
	var out := {"rows":0,"strips":0,"folded":[],"authored_strips":0,"south_strips":0,"inverted":[],"backward_only":0,"south_inverted":0,"authored_inverted":0,"width_steps":[],"authored_width_steps":0}
	for key: String in d.roads:
		var rows: Array = d.roads[key]
		var cuts: Dictionary = d.west_main_patch.get("cuts",{}) if key=="%d,%d"%[Patch.TILE.x,Patch.TILE.y] else {}
		for ri in rows.size():
			var row: Array = rows[ri]
			var spec := Fork.get_spec(row)
			var site := str(spec.get("site",{}).get("id",""))
			var f := d._sample_sections(row,cuts.get(ri,{}),false)
			out.rows+=1
			for i in range(1,f.size()):
				var a:=Sections.for_strip(f[i-1],f[i])
				var b:=Sections.for_strip(f[i],f[i-1])
				var centre:=flat(b.mid)-flat(a.mid)
				var len_m:=centre.length()
				if len_m<0.001: continue
				var forward:=centre/len_m
				var back_l:=(flat(b.left)-flat(a.left)).dot(forward)
				var back_r:=(flat(b.right)-flat(a.right)).dot(forward)
				var back:=minf(back_l,back_r)
				out.strips+=1
				out.authored_strips+=int(not site.is_empty())
				out.south_strips+=int(site=="clinton_south_eb")
				var al:=flat(a.left); var am:=flat(a.mid); var ar:=flat(a.right)
				var bl:=flat(b.left); var bm:=flat(b.mid); var br:=flat(b.right)
				# Old left/mid/right to new left/mid/right: actual winding [0,1,2,1,3,2].
				var area := minf(minf((am-al).cross(bl-al),(bm-am).cross(bl-am)),
					minf((ar-am).cross(bm-am),(br-ar).cross(bm-ar)))*0.5
				# Geometrically positive triangles can still grow a multi-metre
				# shoulder over a millimetre interval. Flag (do not automatically
				# "correct") jumps in width normal to the local chord. Different
				# adjacent fork-mouth profiles at the *same* station are legal.
				var step:=maxf(absf(forward.cross((bl-bm)-(al-am))),absf(forward.cross((br-bm)-(ar-am))))
				var abrupt:=len_m<.5 and step>maxf(.75,1.25*len_m)
				if back<-.025 or area<-.0025 or abrupt:
					var record:Dictionary={"back_m":snappedf(maxf(0.,-back),.001),"length":snappedf(len_m,.001),"site":site,
						"road":str(row[7]),"id":str(row[9]),"tile":key,"x":a.mid.x,"z":a.mid.z,
						"left":back_l,"right":back_r,"start":[row[0],row[1]],"end":[row[2],row[3]],"sample":i,"negative_area_m2":maxf(0.,-area)}
					if abrupt:
						record["lateral_step_m"]=step
						out.width_steps.append(record)
						out.authored_width_steps+=int(not site.is_empty())
					if back<-.025: out.folded.append(record)
					if area<-.0025:
						out.inverted.append(record)
						out.authored_inverted+=int(not site.is_empty())
						out.south_inverted+=int(site=="clinton_south_eb")
					elif back<-.025: out.backward_only+=1
	var flds: Array = out.folded
	flds.sort_custom(func(a:Dictionary,b:Dictionary)->bool:return a.back_m>b.back_m)
	var count:=flds.size()
	var args:=OS.get_cmdline_user_args()
	if args.size()>0 and not args[0].begins_with("--"):
		var file:=FileAccess.open(args[0],FileAccess.WRITE)
		if file==null: get_tree().quit(2); return
		file.store_string(JSON.stringify(out)); file.close()
	print("ROAD_EDGE_AUDIT rows=",out.rows," strips=",out.strips," authored=",out.authored_strips,
		" south=",out.south_strips," backward=",count," backward_only=",out.backward_only," inverted=",out.inverted.size()," south_inverted=",out.south_inverted," width_steps=",out.width_steps.size()," authored_width_steps=",out.authored_width_steps," worst=",flds.slice(0,3))
	var ok:bool=out.rows>0 and out.south_strips>0 and out.authored_inverted==0
	if args.has("--require-clean"):
		ok=ok and out.inverted.is_empty()
	get_tree().quit(0 if ok else 1)
