## Read-only seam audit, using the same ribbon emission as the shipped map.
## Does not claim unsurveyed sidewalk coverage or assign pedestrian crossings.
extends Node

const LoadData := preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const Walks := preload("res://ff27/scripts/roads/rochester_sidewalk_ribbons.gd")
const Kit := preload("res://ff27/scripts/roads/rochester_surface_kit.gd")
const Axes := preload("res://ff27/scripts/roads/rochester_short_footway_axes.gd")
const Signals := preload("res://ff27/scripts/roads/rochester_signal_network.gd")
const West := preload("res://ff27/scripts/roads/rochester_west_main_junction.gd")


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var d := LoadData.new()
	d.prepare(false,null,2,[])
	if not d.error.is_empty() or d.topology==null:
		push_error(d.error)
		get_tree().quit(2)
		return
	var signals:=Signals.new()
	add_child(signals)
	await signals.configure(d.junctions,d._deck_height,d._sample_sections,Callable(),d.roads,d.west_main_patch,d.bicycle,d.signal_layouts)
	var peer:Dictionary
	var axes:Dictionary
	var fit_short_axes:=not OS.get_cmdline_user_args().has("--without-short-axis")
	var precut:Dictionary
	var emitted:Dictionary
	var memo:Dictionary
	var tile_keys:=d.roads.keys()
	tile_keys.sort()
	var tiles:=0
	var eligible:=0
	var reopened:=0
	for tile:String in tile_keys:
		var xy:=tile.split(",")
		var origin:=Vector2(int(xy[0]),int(xy[1]))*LoadData.TILE
		var runs:Array
		var rows:Array=d.roads[tile]
		var west:Dictionary=d.west_main_patch.get("cuts",{}) if tile=="%d,%d"%[West.TILE.x,West.TILE.y] else {}
		for i in rows.size():
			var r:Array=rows[i]
			if not Kit.eligible_walk(r):
				continue
			eligible+=1
			if west.has(i):
				precut[r]=true
				continue
			var s:Array=d._sample_sections(r,{},false)
			if s.size()<2:
				precut[r]=true
				continue
			var flags:=Walks.resolve_fitted_seams(r,s,d.topology,d._sample_sections,peer)
			var j:Dictionary=d.junctions.endpoints.get(r,{})
			var run:Dictionary={"row":r,"sections":s,
				"opening_a":s[0].opening_a,"opening_b":s[-1].opening_b,
				"ordinary_curb_through_a":flags.x>0,"ordinary_curb_through_b":flags.y>0,
				"corner_a":j.get(true,{}).get("corners",{}),"corner_b":j.get(false,{}).get("corners",{})}
			for start:bool in [true,false]:
				var port:Dictionary=d.topology.port(r,start)
				if port.degree!=2 or signals.curb_crossings.get(r,{}).has(start):
					continue
				var idx:=0 if start else -1
				var f:Dictionary=s[idx]
				var flag:bool=(flags.x>0 if start else flags.y>0)
				reopened+=int(flag)
				# Retain the actual production frame, not a nearby street
				# segment chosen by geometry proximity.
				memo.get_or_add(r,{})[start]=[port,f,flag,tile]
			if fit_short_axes and west.is_empty():
				run["short_axes"]=Axes.for_run(r,s,d.topology,d._sample_sections,axes,signals.curb_crossings)
			runs.append(run)
		if runs.is_empty():
			continue
		tiles+=1
		# Run emission. Do not assemble terrain, spawn scenery, or open the game.
		await Walks.bake(runs,origin,[],null,null,Callable(),signals.curb_crossings,d.roads,emitted)

	var out:Dictionary={"tiles":tiles,"eligible_rows":eligible,"reopened_arc_endpoints":reopened,
		"base_native_walk_pairs":0,"same_source_pairs":0,"both_sides_joined":0,"joined_one_side_or_clearance":0,
		"protected_or_missing":0,"unbound_pairs":0,"mismatched":[],"baseline_setback_skipped_pairs":0,
		"cross_tile_pairs":0,"cross_tile_joined":0,"rejected_offset_slices":0}
	var seen:Dictionary
	for r:Array in emitted:
		out.rejected_offset_slices+=int(emitted[r].rejected_slices)
	for r:Array in memo:
		for start:bool in memo[r]:
			var me:Array=memo[r][start]
			var port:Dictionary=me[0]
			var other:Dictionary
			for leg:Dictionary in port.legs:
				if leg.row!=r:
					other=leg
			if other.is_empty():
				continue
			var leg:Array=other.row
			var lstart:bool=other.start
			if not Kit.eligible_walk(leg) or not seen.get(r,{}).get(start,true):
				continue
			seen.get_or_add(leg,{})[lstart]=false
			if not memo.get(leg,{}).has(lstart):
				out.protected_or_missing+=1
				continue
			var him:Array=memo[leg][lstart]
			var same_src:bool=str(r[9])==str(leg[9])
			out.base_native_walk_pairs+=1
			out.same_source_pairs+=int(same_src)
			out.cross_tile_pairs+=int(port.tile_seam)
			if not same_src and port.kind!="through":
				out.unbound_pairs+=1
				continue
			var f:Dictionary=me[1]
			var g:Dictionary=him[1]
			var blocked:bool=f.get("trimmed_a" if start else "trimmed_b",false) or g.get("trimmed_a" if lstart else "trimmed_b",false)
			if blocked:
				out.protected_or_missing+=1
				continue
			var raw_pairs:Array=[[f.left,g.right if lstart==start else g.left],[f.right,g.left if lstart==start else g.right]]
			if not Walks._fitted_weld(raw_pairs[0].slice(0,1)+raw_pairs[1].slice(0,1),
					raw_pairs[0].slice(1,2)+raw_pairs[1].slice(1,2)):
				out.unbound_pairs+=1
				continue
			var p:Dictionary=emitted.get(r,{}).get("ends",{}).get(start,{})
			var q:Dictionary=emitted.get(leg,{}).get("ends",{}).get(lstart,{})
			var disagreement:Array=[]
			var joined:=0
			var compact:=0
			var miss:=0
			for side:int in [1,-1]:
				var mate:int=-side if start==lstart else side
				var a:Array=p.get(side,[])
				var b:Array=q.get(mate,[])
				if a.size()!=2 or b.size()!=2:
					disagreement.append([side,a.size()==2,b.size()==2,null])
					miss+=1
					continue
				if a[0].distance_to(a[1])<.25 and b[0].distance_to(b[1])<.25:
					compact+=1
				elif maxf(a[0].distance_to(b[0]),a[1].distance_to(b[1]))<=.04:
					joined+=1
				else:
					disagreement.append([side,true,true,maxf(a[0].distance_to(b[0]),a[1].distance_to(b[1])),
						a[0].distance_to(a[1]),b[0].distance_to(b[1])])
					miss+=1
			if joined==2:
				out.both_sides_joined+=1
				out.cross_tile_joined+=int(port.tile_seam)
			elif joined+compact==2:
				out.joined_one_side_or_clearance+=1
			else:
				out.baseline_setback_skipped_pairs+=int(port.kind=="ambiguous" and same_src and not (me[2] and him[2]))
				out.mismatched.append({"road":str(r[7]),"id":str(r[9]),"peer":str(leg[9]),
					"x":port.point.x,"z":port.point.y,"sides_missing":miss,"cross_tile":port.tile_seam,
					"port_kind":port.kind,"flags":[me[2],him[2]],"tile":me[3],"sides":disagreement,
					"facing":[start,lstart],"tile_b":him[3],
					"clearance":[emitted.get(r,{}).get("clearance",{}),emitted.get(leg,{}).get("clearance",{})],
					"rejected":[emitted.get(r,{}).get("rejected_slices",0),emitted.get(leg,{}).get("rejected_slices",0)],
					"native_lengths":[emitted.get(r,{}).get("length",0.),emitted.get(leg,{}).get("length",0.)]})
	out.mismatched.sort_custom(func(a:Dictionary,b:Dictionary)->bool:
		return str([a.road,a.x,a.z])<str([b.road,b.x,b.z]))
	var args:=OS.get_cmdline_user_args()
	if not args.is_empty() and not args[0].begins_with("--"):
		var dst:=FileAccess.open(args[0],FileAccess.WRITE)
		if dst==null:
			get_tree().quit(2)
			return
		dst.store_string(JSON.stringify(out))
		dst.close()
	var failures:int=out.mismatched.size()
	out.erase("mismatched")
	print("FQ_SIDEWALK_NETWORK ",JSON.stringify(out)," mismatched=",failures)
	get_tree().quit(0 if eligible>0 and tiles>0 and out.base_native_walk_pairs>0 and (not args.has("--require-clean") or failures==0) else 1)
