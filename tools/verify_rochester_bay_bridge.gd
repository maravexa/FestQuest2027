## Runtime validation of the full bridge. Set FQ_ROAD_AUDIT_BAY=1 for
## independent native lane/clamp rays and the real scenery viewpoints.
extends Node

const Loader=preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const Bay=preload("res://ff27/scripts/roads/rochester_bay_bridge.gd")
const Framing=preload("res://ff27/scripts/roads/rochester_bridge_framing.gd")
const Lanes=preload("res://ff27/scripts/roads/rochester_highway_lanes.gd")
var failures:Array[String]=[]

func _ready()->void:
	var d:=Loader.new().prepare(true,null,2,[])
	check(d.error.is_empty(),"default map loads")
	check(d.vertical_alignment.companions.active.has("bay_north") and d.vertical_alignment.companions.active.has("bay_south"),
		"measured deck profiles remain active after adding width")
	var piers:=0
	var abutments:=0
	var rails:=0
	var panels:=0
	var materials:=0
	var lane_rows:=0
	var narrowest:=INF
	var band_widths:Dictionary={}
	for k:String in d.roads:
		var some:Array=d.roads[k].filter(func(r:Array)->bool:return Bay.source_needed(r))
		if some.is_empty(): continue
		var tile:=Vector2(k.get_slice(",",0).to_int(),k.get_slice(",",1).to_int())
		var sections:Dictionary={}
		for r:Array in some:
			var frames:Array=d._sample_sections(r,{},false)
			if frames.size()<2:continue
			sections[r]=frames
			if not Lanes.has(r):continue
			lane_rows+=1
			for f:Dictionary in frames:
				if not Bay.owns(r,Vector2(f.mid.x,f.mid.z)):continue
				var meta:Dictionary=f.get("lane_meta",{})
				if meta.has("inventory_lanes"):
					check(meta.inventory_lanes==3,"every span retains all three directional travel lanes")
				var span:=float(meta.get("paint_span",0.))
				narrowest=minf(narrowest,span*2./3.)
				band_widths[snappedf(span*2./3.,.01)]=true
		var plan:Dictionary=await Framing.plan_tile(tile*256.,sections,d.roads,d._sample_sections,
			func(p:Vector2)->float:return d._elevation(p.x,p.y),Callable(),func(_p:Vector2)->bool:return false)
		var bay_stats:Dictionary=plan.get("bay_bridge",{})
		if bay_stats.is_empty():continue
		piers+=int(bay_stats.pier_lines)
		abutments+=int(bay_stats.abutments)
		rails+=int(bay_stats.barrier_segments)
		panels+=int(bay_stats.members)
		for m:Array in plan.special_members:
			if m.size()>6 and m[6]: materials+=1
		check(plan.inventory_ids.has(Bay.BIN),"own tile only under the identified bridge")
	check(piers==10,"ten distinct, tile-owned pier lines; actual: "+str(piers))
	check(abutments>=1,"at least one authored seat block; ground catches tight end directly")
	check(rails>=220,"continuous two outer guards and shared median, segments: "+str(rails))
	check(panels>700 and materials>650,"real multi-span truss with distinct batched steel")
	check(lane_rows>=16 and narrowest>=3.60,
		"both three-lane surfaces with usable width and no thin dummy outer lanes; rows %d min %.3f"%[lane_rows,narrowest])
	for leg:Array in [
			[Vector3(6938.35,103.79,-6426.21),Vector2(6258.32,-6257.93),"448344620"],
			[Vector3(6263.05,98.535,-6245.41),Vector2(6938.84,-6412.88),"448344619"]]:
		var route:Dictionary=d.road_router.route(leg[0],leg[1])
		check(route.get("status")=="ok" and route.get("source_ids",PackedStringArray()).has(leg[2])
			and route.get("length_m",0.)>690. and route.get("length_m",0.)<720.,
			"one direct navigable leg per direction "+str(route.get("status")))
	print("BAY_BRIDGE piers=",piers," abutments=",abutments," rails=",rails," parts=",panels," steel=",materials,
		" lane_rows=",lane_rows," min_travel_m=",narrowest," widths=",band_widths.keys()," errors=",failures)
	get_tree().quit(0 if failures.is_empty() else 1)

func check(ok:bool,what:String)->void:
	if not ok: failures.append(what)
