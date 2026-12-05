## Actual production road graph, surfaced geometry and physical contacts.
extends "res://tools/verify_festquest_rochester.gd"

const LAYER := "res://ff27/data/rochester/rochester-commodore-public-roads.json.gz"
const BRIDGE_ROAD := "C-269"
const RETIRED := "481561441"
const TERMINAL := Vector2(7557.35,1300.97)
const START := Vector2(5895.0,1859.47)
const PORTS := [
	[Vector2(5918.11,1884.62), "S-96"],
	[Vector2(6099.24,1879.21), "Exit 22 Interstate 490 Eastbound to Penfield Road Eastbound"],
	[Vector2(6148.37,1877.81), "Exit 22 Interstate 490 Eastbound to Penfield Road Westbound"],
	[Vector2(6263.21,1881.29), "Penfield Road to Interstate 490 Westbound"],
	[Vector2(7693.77,1479.70), "Clebourne Drive"],
]
const CROSSINGS := [[Vector2(6196.60,1879.27), 133.555247, "437636897"], [Vector2(6225.47,1880.15), 134.247084, "437636900"]]


func _exercise() -> void:
	var tree := get_tree()
	tree.current_scene = null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var shell := tree.current_scene
	var router := shell.get_node("MapRouter") as MapRouter
	var deadline := Time.get_ticks_msec()+85000
	while router.current_map_id!=FestQuestMapLayer.ROCHESTER or router._transitioning:
		if Time.get_ticks_msec()>deadline:
			_check("production Rochester opens",false)
			tree.quit(1);return
		await tree.process_frame
	var map: OverworldMap = MapContext.instance.active_map
	var player := MapContext.instance.player
	player.set_input_enabled(false)
	player.set_physics_process(false)
	var spec:Dictionary=JSON.parse_string(FileAccess.get_file_as_bytes(LAYER).decompress_dynamic(65536,FileAccess.COMPRESSION_GZIP).get_string_from_utf8())
	var roads:Dictionary=map.get("_roads")
	var added:=0
	var false_loop:=0
	var terminal_degree:=0
	var peak:=0.
	var verified_join_step:=0.
	var sections_checked:=0
	for rows:Array in roads.values():
		for row:Array in rows:
			var id:=str(row[9])
			if id==RETIRED:false_loop+=1
			if not spec.profiles.has(id):continue
			added+=1
			if id=="481561442":
				var port:Dictionary=map._road_topology.port(row,false)
				if port.point==TERMINAL:terminal_degree=port.degree
			var sections:Array=map._sample_production_sections(row)
			for i in range(1,sections.size()):
				var p:Vector3=sections[i-1].mid
				var q:Vector3=sections[i].mid
				var length:=Vector2(p.x-q.x,p.z-q.z).length()
				if length<=.15:continue
				sections_checked+=1
				peak=maxf(peak,100.*absf(p.y-q.y)/length)
	for i in PORTS.size():
		var item:Array=PORTS[i]
		var route:="Clebourne Drive" if i==4 else BRIDGE_ROAD
		var xy:Vector2=item[0]
		var other_y:float=map._deck_height(xy,0.,item[1])
		var new_y:float=map._deck_height(xy,0.,route)
		if i==4:
			var hit:Vector2=Vector2(7693.77,1479.70)
			_check("Clebourne continuation preserves the existing cap",absf(map._deck_height(hit,0.,route)-123.084059)<.003)
		else:
			verified_join_step=maxf(verified_join_step,absf(other_y-new_y))
	_check("stale loop was replaced by an exact, driveable terminal only",false_loop==0 and added==64 and terminal_degree==1)
	print("FQ_COMMODORE sections=",sections_checked," max_rendered_grade_pct=",peak," max_anchor_step_m=",verified_join_step)
	_check("live profiles have no severe grade or road tie steps",sections_checked>400 and peak<12. and verified_join_step<.003)
	_check("Penfield profile is active",map._vertical_alignment.inventory_decks.active.has("1048519"))

	var src_y:float=map._deck_height(START,0.,"S-96")
	var dst:=Vector2(7557.03,1310.)
	var dst_y:float=map._deck_height(dst,0.,"Commodore Parkway")
	var forward:Dictionary=map._road_router.route(Vector3(START.x,src_y,START.y),dst,dst_y)
	var reverse:Dictionary=map._road_router.route(Vector3(dst.x,dst_y,dst.y),START,src_y)
	for path:Dictionary in [forward,reverse]:
		var ids:Array=Array(path.get("source_ids",[]))
		print("FQ_COMMODORE route status=",path.get("status")," m=",path.get("length_m")," source_ids=",ids)
		_check("real NY-96 ramps and neighborhood route through the upper Penfield bridge in both directions",
			path.get("status")=="ok" and ["437636934","437636897","437636899","443371301","481561442"].all(func(id):return ids.has(id)) 			and not Array(path.get("road_names",[])).has("I-490"))

	var separated:=true
	for cross:Array in CROSSINGS:
		var xy:Vector2=cross[0]
		var low:float=map._deck_height(xy,0.,"I-490")
		var high:float=map._deck_height(xy,1.,BRIDGE_ROAD)
		var row:Array=[]
		for r:Array in roads["24,7"]:
			if r[9]==cross[2] and Vector2(r[0],r[1])==xy:
				row=r;break
		var ports:Array=[] if row.is_empty() else map._road_topology.port(row,true).legs
		separated=separated and high-low>5.2 and absf(low-float(cross[1]))<.003 			and ports.size()==2 and ports.all(func(leg):return leg.route==BRIDGE_ROAD)
		print("FQ_COMMODORE decks ",xy," upper=",high," lower=",low," tier_peers=",ports.size())
	_check("both I-490 carriageways retain their previous exact height and no new same-XY connection",separated)

	# Production tile builder with terrain, junctions, colliders and bridge
	# frames. Keep normal streaming from replacing this hand-picked set.
	map._travel_pending=true
	for cell:Vector2i in [Vector2i(23,7),Vector2i(24,7),Vector2i(25,7),Vector2i(29,5)]:
		if not map._loaded.has(cell):
			await map._load_tile(cell)
	for i in 4:await tree.physics_frame
	var bridge_tile:Node3D=map._loaded[Vector2i(24,7)]
	var stats:Dictionary=bridge_tile.get_meta("bridge_framing",{})
	print("FQ_COMMODORE framing ",stats)
	_check("production Penfield deck has fitted framing and pier collision",
		int(stats.get("bin_count",0))>=1 and bridge_tile.has_node("RochesterProceduralBridgeFraming") 			and bridge_tile.has_node("RochesterProceduralBridgeSupports/GroundedSupports"))
	var measured:=0
	var hits:=0
	for sample:Array in [
		[Vector2(6171.,1878.50),.25,BRIDGE_ROAD],[Vector2(6188.,1879.01),.75,BRIDGE_ROAD],
		[Vector2(6208.,1879.62),1.,BRIDGE_ROAD],[Vector2(6220.,1879.98),1.,BRIDGE_ROAD],
		[Vector2(6234.,1880.42),.56,BRIDGE_ROAD],[Vector2(6571.0,1871.71),0.,BRIDGE_ROAD],
		[Vector2(6196.60,1879.27),0.,"I-490"],[Vector2(6225.47,1880.15),0.,"I-490"],
		[Vector2(7557.0,1311.),0.,"Commodore Parkway"],
	]:
		var p:Vector2=sample[0]
		var y:float=map._deck_height(p,sample[1],sample[2])
		var here:=Vector3(p.x,y,p.y)
		var hit:=_ray(map,here,player.get_rid())
		measured+=1
		if not hit.is_empty() and str(hit.collider.name)=="RochesterRoadCollider" and absf(hit.position.y-y)<.32:hits+=1
		else:print("FQ_COMMODORE miss ",sample," predicted=",y," observed=",hit)
	print("FQ_COMMODORE contact ",hits,"/",measured)
	_check("production colliders carry both highways, the railroad-underpassing road, and Commodore's true approach",hits==measured)
	var old_xy:=Vector2(7562.22,1270.22)
	var old_ground_y:float=map.elevation_at(old_xy.x,old_xy.y)
	_check("former loop is terrain, not leftover asphalt collision",_retired_surface_absent(_ray(map,Vector3(old_xy.x,old_ground_y,old_xy.y),player.get_rid())))
	tree.quit(0 if _fail==0 else 1)

func _retired_surface_absent(hit:Dictionary)->bool:
	return hit.is_empty() or str(hit.collider.name)!="RochesterRoadCollider"


func _ray(map:Node3D,point:Vector3,skip:RID)->Dictionary:
	var query:=PhysicsRayQueryParameters3D.create(point+Vector3.UP*.52,point-Vector3.UP*.62,1,[skip])
	return map.get_world_3d().direct_space_state.intersect_ray(query)
