## Public Dewitt Street/Bay approach routing, deck profile and lower-road
## separation through the exact production road graph, with no scene test mocks.
extends Node

const Load := preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const FRAME := preload("res://ff27/scripts/roads/rochester_bridge_framing.gd")
const PROFILE := "res://ff27/data/rochester/rochester-dewitt-bridge.json.gz"
const ROAD_LAYER := "res://ff27/data/rochester/rochester-dewitt-public-roads.json.gz"
const NORTH_XY := Vector2(7559.05,-6559.07)
const SOUTH_XY := Vector2(7552.88,-6543.25)
const BIN := "1052080"
const INCOMING := "437615225"
const OUTGOING := "437615227"
const DEWITT_CENTER := "442394290"

func _ready() -> void:
	call_deferred("_verify")

func _verify()->void:
	var world:=Load.new().prepare(false,null,2,[])
	if not world.error.is_empty():
		push_error(world.error);get_tree().quit(1);return
	var main:Dictionary=JSON.parse_string(FileAccess.get_file_as_bytes(ROAD_LAYER).decompress_dynamic(262144,FileAccess.COMPRESSION_GZIP).get_string_from_utf8())
	var prof:Dictionary=JSON.parse_string(FileAccess.get_file_as_bytes(PROFILE).decompress_dynamic(262144,FileAccess.COMPRESSION_GZIP).get_string_from_utf8())
	var aim:Dictionary={}
	for e:Array in prof.profiles[0][2]:aim[e[0]]=true
	var reached:Dictionary={}
	var anchors:Dictionary={}
	var end_y:Dictionary={}
	var peak:=0.;var max_step:=0.;var distinct_main:=0;var fit_rows:=0
	for tile:Array in world.roads.values():
		for row:Array in tile:
			if row.size()<10:continue
			if main.profiles.has(str(row[9])):
				distinct_main+=1;reached[str(row[9])]=true
			if row[9] in [INCOMING,OUTGOING,"437616038","437615372","442394285"]:
				anchors.get_or_add(row[9],[]).append(row)
			if not aim.has(row.slice(0,6)+[row[7],row[9]]):continue
			fit_rows+=1
			for j:int in [0,1]:
				var p:=Vector2(row[j*2],row[j*2+1]);var level:float=row[4+j]
				end_y[[p,level]]=world._deck_height(p,level,row[7])
			var sections:Array=world._sample_sections(row,{},false)
			for k in range(1,sections.size()):
				var a:Vector3=sections[k-1].mid;var b:Vector3=sections[k].mid
				var s:=Vector2(a.x-b.x,a.z-b.z).length()
				if s>.2:peak=maxf(peak,100.*absf(a.y-b.y)/s)
	for tile:Array in world.roads.values():
		for row:Array in tile:
			if row.size()<10:continue
			for j:int in [0,1]:
				var p:=Vector2(row[j*2],row[j*2+1]);var level:float=row[4+j]
				var key:=[p,level]
				if end_y.has(key):
					max_step=maxf(max_step,absf(world._deck_height(p,level,row[7])-float(end_y[key])))
	var up_w:float=world._deck_height(NORTH_XY,1.0,"Dewitt Road")
	var up_e:float=world._deck_height(SOUTH_XY,1.0,"Dewitt Road")
	var low_w:float=world._deck_height(NORTH_XY,0.0,"S-104")
	var low_e:float=world._deck_height(SOUTH_XY,0.0,"S-104")
	var enter:=_sample(world,anchors[INCOMING],Vector2(8190.,-6570.6))
	var leave:=_sample(world,anchors[OUTGOING],Vector2(8112.,-6607.))
	var local:=_sample(world,anchors["437616038"],Vector2(7037.0,-6317.7))
	var wb_east:=_sample(world,anchors["442394285"],Vector2(7602.,-6559.))
	var wb_west:=_sample(world,anchors["437615372"],Vector2(7510.,-6557.))
	var arrive:Dictionary=world.road_router.route(enter,Vector2(local.x,local.z),local.y)
	var depart:Dictionary=world.road_router.route(local,Vector2(leave.x,leave.z),leave.y)
	var highway:Dictionary=world.road_router.route(wb_east,Vector2(wb_west.x,wb_west.z),wb_west.y)
	var arrive_ids:Array=Array(arrive.get("source_ids",[]));var depart_ids:Array=Array(depart.get("source_ids",[]))
	var top_route_ok:bool=arrive.get("status")=="ok" and depart.get("status")=="ok" 		and [INCOMING,DEWITT_CENTER,"437615079","442394394"].all(func(id):return arrive_ids.has(id)) 		and [OUTGOING,DEWITT_CENTER,"437615079","442394348"].all(func(id):return depart_ids.has(id))
	var bottom_route_ok:bool=highway.get("status")=="ok" and Array(highway.get("road_names",[])).all(func(n):return n=="S-104")
	var rows:Array=world.roads.get("29,-26",[])
	var frame_inputs:Dictionary={}
	for row:Array in rows:
		if row[7]=="Dewitt Road" and FRAME.needs_sections(row):
			frame_inputs[row]=world._sample_sections(row,{},false)
	var plan:=await FRAME.plan_tile(Vector2(7424.,-6656.),frame_inputs,world.roads,
		func(r:Array,cut:Dictionary)->Array:return world._sample_sections(r,cut,false),
		func(p:Vector2)->float:return world.grade.sample(p),Callable(),
		func(_p:Vector2)->bool:return false,Callable(),
		func(r:Array)->Array:return world.vertical_alignment.inventory_decks.approach_bands(r))
	var beams:Array=plan.beams.filter(func(b:Dictionary)->bool:return b.id==BIN)
	var rails:Array=plan.edge_rails.filter(func(e:Dictionary)->bool:return e.id==BIN)
	var bearings:Array=plan.supports.filter(func(b:Dictionary)->bool:return b.id==BIN)
	var structs:bool=plan.inventory_ids.has(BIN) and beams.size()>8 and rails.size()>8
	print("FQ_DEWITT_FRAME beams=",beams.size()," rails=",rails.size()," bearings=",bearings.size())
	print("FQ_DEWITT source_ids=",reached.size()," rows=",distinct_main," fitted_rows=",fit_rows," grade_pct=",peak," seam_m=",max_step,
		" upper/lower WB ",Vector2(up_w,low_w)," upper/lower EB ",Vector2(up_e,low_e),
		" mapped route metres ",Vector2(arrive.get("length_m",0.),depart.get("length_m",0.)),
		" verified_routes=",Vector2i(int(top_route_ok),int(bottom_route_ok)))
	if not top_route_ok:print("FQ_DEWITT_ROUTE_IDS ",arrive.get("status")," ",arrive_ids," / ",depart.get("status")," ",depart_ids)
	var ok:bool=distinct_main==main.new_rows and reached.size()==16 and fit_rows==aim.size() and structs and peak<3.1 and max_step<.025		and absf(up_w-123.5)<.09 and absf(up_e-123.58)<.09 		and absf(low_w-116.88875)<.025 and absf(low_e-116.60226)<.025 		and up_w-low_w>6.55 and up_e-low_e>6.85 and top_route_ok and bottom_route_ok
	get_tree().quit(0 if ok else 1)

func _sample(world:RefCounted,rows:Array,xy:Vector2)->Vector3:
	var best:=INF;var exact:=Vector3.ZERO
	for row:Array in rows:
		var a:=Vector2(row[0],row[1]);var b:=Vector2(row[2],row[3]);var p:=Geometry2D.get_closest_point_to_segment(xy,a,b)
		if p.distance_to(xy)>=best:continue
		best=p.distance_to(xy);var y:float=world._deck_height(p,lerpf(row[4],row[5],a.distance_to(p)/a.distance_to(b)),row[7])
		exact=Vector3(p.x,y,p.y)
	return exact
