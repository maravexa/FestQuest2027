## Uses the shipped road loader and collision-section producer. Measure the
## three corrected crossings and their exact unmodified ports, not the DEM.
extends Node

const Load := preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const PATH := "res://ff27/data/rochester/rochester-followup-crossings.json.gz"
const AIRPORT_CENTER := Vector2(-4955.64,2298.25)
const AIRPORT_EAST := Vector2(-4655.0,2306.54)
const AIRPORT_SOUTH := Vector2(-4916.0,2434.53)
const LOWER_WEST := Vector2(-5071.0,2296.3)
const LOWER_EAST := Vector2(-4906.0,2300.48)

func _ready()->void:
	call_deferred("_check_profiles")

func _check_profiles()->void:
	var world=Load.new().prepare(false,null,2,[])
	if not world.error.is_empty():
		push_error(world.error);get_tree().quit(1);return
	var packed:=FileAccess.get_file_as_bytes(PATH)
	var prof:Dictionary=JSON.parse_string(packed.decompress_dynamic(256*1024,FileAccess.COMPRESSION_GZIP).get_string_from_utf8())
	var port_y:Dictionary={}
	var matched_route_ids:Dictionary={}
	var count:=0;var max_seam:=0.0
	var peak:Dictionary={}
	var wanted:Dictionary={}
	for group:Array in prof.profiles:
		peak[group[0]]=0.0
		for e:Array in group[2]:
			wanted[e[0]]=group[0]
	for tile:Array in world.roads.values():
		for row:Array in tile:
			if row.size()<10:continue
			var a:=Vector2(row[0],row[1]);var b:=Vector2(row[2],row[3]);var route:String=row[7]
			var rowkey:=row.slice(0,6)+[route,row[9]]
			var id:String=wanted.get(rowkey,"")
			if id.is_empty():continue
			count+=1;matched_route_ids[str(row[9])]=true
			for j:int in [0,1]:
				var p:=a if j==0 else b;var level:float=row[4+j];var key:=[p,level]
				var y:float=world._deck_height(p,level,route)
				if port_y.has(key):max_seam=maxf(max_seam,absf(y-(port_y[key] as float)))
				port_y[key]=y
			var sections:Array=world._sample_sections(row,{},false)
			for i in range(1,sections.size()):
				var ab:Vector3=sections[i-1].mid;var bb:Vector3=sections[i].mid
				var run:=Vector2(ab.x-bb.x,ab.z-bb.z).length()
				if run>.25:peak[id]=maxf(peak[id],100.*absf(ab.y-bb.y)/run)
	for tile:Array in world.roads.values():
		for row:Array in tile:
			if row.size()<10:continue
			for j:int in [0,1]:
				var p:=Vector2(row[j*2],row[j*2+1]);var level:float=row[4+j];var key:=[p,level]
				if port_y.has(key):max_seam=maxf(max_seam,absf(world._deck_height(p,level,row[7])-float(port_y[key])))
	var y_top:float=world._deck_height(AIRPORT_CENTER,1.0,"East Entrance Road")
	var y_low:float=world._deck_height(AIRPORT_CENTER,0.0,"S-204")
	var airport_sources:=["437638595","437638494","437638551","442397607"]
	var upper:Dictionary=world.road_router.route(Vector3(AIRPORT_EAST.x,170.,AIRPORT_EAST.y),AIRPORT_SOUTH,172.)
	var lower:Dictionary=world.road_router.route(Vector3(LOWER_WEST.x,166.,LOWER_WEST.y),LOWER_EAST,167.)
	var upper_names:Array=Array(upper.get("road_names",[]));var lower_names:Array=Array(lower.get("road_names",[]))
	var api_ok_ids:=airport_sources.all(func(v):return matched_route_ids.has(v))
	# Must not connect at the upper/lower XY, even though both carriageways
	# are routes and happen to occupy the exact same NYS street geometry point.
	var tiers:Dictionary={}
	for key:Array in port_y:
		if AIRPORT_CENTER.is_equal_approx(key[0]):tiers[key[1]]=port_y[key]
	var registered:Dictionary=world.vertical_alignment.inventory_decks.active
	var expected_ids:=["2211250","4443340","3368180","3368180:brooks"]
	var y_court:float=world._deck_height(Vector2(370.84,-71.44),.85,"Court Street")
	var y_chili:float=world._deck_height(Vector2(-4367.83,1267.19),1.,"S-33A")
	print("FQ_FOLLOWUP rows=",count," peak_pct=",peak," max_tie_m=",max_seam,
		" airport Y upper/lower=",Vector2(y_top,y_low)," airport shared XY tier endpoints=",tiers,
		" Court/Chili surface=",Vector2(y_court,y_chili)," routes=",upper_names," / ",lower_names)
	var ok:bool=count==wanted.size() and expected_ids.all(func(v):return registered.has(v)) and api_ok_ids 		and peak["2211250"]<4.1 and peak["4443340"]<4.5 and peak["3368180"]<6.0 and peak["3368180:brooks"]<7.2 		and max_seam<.08 and absf(y_top-172.37)<.15 and y_low>164.0 and y_top-y_low>7.1 		and absf(y_court-159.28)<.18 and absf(y_chili-164.30)<.18 and tiers.size()==2
	var traversed:Array=Array(upper.get("source_ids",[]))
	var route_valid:bool=upper.get("status","")=="ok" and lower.get("status","")=="ok" \
		and airport_sources.all(func(v):return traversed.has(v)) and lower_names.all(func(n):return n=="S-204")
	if not route_valid:print("FQ_FOLLOWUP_ROUTE_FAILURE ",upper.get("error","")," / ",lower.get("error",""))
	get_tree().quit(0 if ok and route_valid else 1)
