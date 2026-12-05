## Runtime validation of the full bridge. Set FQ_ROAD_AUDIT_BAY=1 for
## independent native lane/clamp rays and the real scenery viewpoints.
extends Node

const Loader=preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const Bay=preload("res://ff27/scripts/roads/rochester_bay_bridge.gd")
const Framing=preload("res://ff27/scripts/roads/rochester_bridge_framing.gd")
const Banks=preload("res://ff27/scripts/roads/rochester_shoulder_banks.gd")
const RoadSections=preload("res://ff27/scripts/roads/rochester_road_sections.gd")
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
	_verify_west_bank(d)
	print("BAY_BRIDGE piers=",piers," abutments=",abutments," rails=",rails," parts=",panels," steel=",materials,
		" lane_rows=",lane_rows," min_travel_m=",narrowest," widths=",band_widths.keys()," errors=",failures)
	get_tree().quit(0 if failures.is_empty() else 1)

func check(ok:bool,what:String)->void:
	if not ok: failures.append(what)

## Replay the visually identified triangle through the native 62-degree
## oblique camera and real baked High terrain. The whole old bank would hit
## both pixel rays; the same emitted strip solution with the new classification
## must retain the dry fill, but cannot hit either ray under the real deck.
func _verify_west_bank(d:RefCounted)->void:
	var before:Array=[]
	var after:Array=[]
	var dry_fill:=0
	var removed:=0
	var deck_stations:=0
	var ground:Callable=d.grade.triangle_height
	for tile: String in ["24,-25","24,-26"]:
		for r:Array in d.roads.get(tile,[]):
			if not Bay.source_needed(r) or str(r[9]) not in ["437616319","437616196"]:continue
			var frames:Array=d._sample_sections(r,{},false)
			for i:int in range(1,frames.size()):
				var a:Dictionary=RoadSections.for_strip(frames[i-1],frames[i])
				var b:Dictionary=RoadSections.for_strip(frames[i],frames[i-1])
				var center:=Vector3(a.mid).lerp(b.mid,.5)
				if absf(center.x-6263.05)<10.:deck_stations+=1
				if maxf(a.level,b.level)>.10:continue
				var drop:=Framing.replaces_shoulder_bank(r,center,ground)
				if drop:removed+=1
				elif center.x<6263.05:dry_fill+=1
				for side:String in ["left","right"]:
					var v:Vector3=a[side]
					var w:Vector3=b[side]
					var p:=Banks.fitted_edge(v,Vector2(v.x-a.mid.x,v.z-a.mid.z),ground)
					var q:=Banks.fitted_edge(w,Vector2(w.x-b.mid.x,w.z-b.mid.z),ground)
					var tri:=[ [p[0],q[0],p[1]], [p[1],q[0],q[1]] ]
					before.append_array(tri)
					if not drop:after.append_array(tri)
	var eye:=Vector3(6765.,178.,-6085.)
	var f:=eye.direction_to(Vector3(6610.,100.,-6340.))
	var right:=f.cross(Vector3.UP).normalized()
	var up:=right.cross(f)
	var diagonal:=tan(deg_to_rad(31.))
	for px:Vector2 in [Vector2(287,514),Vector2(303,520)]:
		var ray:=(f+diagonal*(right*(2.*px.x/1920.-1.)*(1920./1080.)+up*(1.-2.*px.y/1080.))).normalized()
		check(_hits_bank(before,eye,ray) and not _hits_bank(after,eye,ray),
			"verified shoulder sliver removed on the original screenshot pixel "+str(px))
	check(dry_fill>10 and removed>8 and deck_stations>=3,
		"dry fill remains and paved cross-sections span the measured handoff")
	print("BAY_BANK removed=",removed," preserved_fill=",dry_fill," boundary_sections=",deck_stations)

func _hits_bank(tris:Array,eye:Vector3,ray:Vector3)->bool:
	for t:Array in tris:
		if Geometry3D.ray_intersects_triangle(eye,ray,t[0],t[1],t[2])!=null:return true
	return false
