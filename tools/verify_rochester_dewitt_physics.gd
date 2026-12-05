## Native Start Menu -> Overworld -> streamed Dewitt Road,
## then test upper and lower physical pavement at their shared XY.
extends "res://tools/verify_festquest_rochester.gd"

const BED := "res://ff27/data/rochester/rochester-dewitt-bridge.json.gz"
const BIN := "1052080"
const CENTER := Vector2(7556.23,-6551.71)
const LOWER_PORTS := [Vector2(7559.05,-6559.07),Vector2(7552.88,-6543.25)]

func _exercise()->void:
	var tree:=get_tree();tree.current_scene=null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn");await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld");await tree.scene_changed
	_press(tree.current_scene,"Start Game");await tree.scene_changed
	var shell:=tree.current_scene;var router:=shell.get_node("MapRouter") as MapRouter
	var deadline:=Time.get_ticks_msec()+160000
	while router.current_map_id!=&"fq_rochester" or router._transitioning or shell.get_node("OverworldController")._booting:
		if Time.get_ticks_msec()>deadline:tree.quit(1);return
		await tree.process_frame
	var map:Node3D=MapContext.instance.active_map;var player:=MapContext.instance.player
	player.set_physics_process(false)
	player.global_position=Vector3(CENTER.x,126.,CENTER.y)
	var doc:Dictionary=JSON.parse_string(FileAccess.get_file_as_bytes(BED).decompress_dynamic(262144,FileAccess.COMPRESSION_GZIP).get_string_from_utf8())
	var top:Array=[]
	var tiles:Dictionary={}
	for entry:Array in doc.profiles[0][2]:
		var row:Array=entry[0];var a:=Vector2(row[0],row[1]);var b:=Vector2(row[2],row[3]);var count:=maxi(1,ceili(a.distance_to(b)/8.))
		for i in count:
			var t:float=(i+.5)/count;var p:=a.lerp(b,t)
			var y:float=map._deck_height(p,lerpf(row[4],row[5],t),"Dewitt Road")
			top.append(Vector3(p.x,y,p.y));tiles[map._tile_for(p)]=true
	var bottom:Array=[]
	for p:Vector2 in LOWER_PORTS:
		var y:float=map._deck_height(p,0.,"S-104")
		var hi:float=map._deck_height(p,1.,"Dewitt Road")
		# Surface-to-surface; steel beam thickness is separately bounded.
		_check("independent lower crossing and upper span",hi-y>6.56)
		top.append(Vector3(p.x,hi,p.y));bottom.append(Vector3(p.x,y,p.y))
		var t0:Vector2=p+Vector2(7.4,.05);var t1:Vector2=p+Vector2(-7.4,.03)
		bottom.append(Vector3(t0.x,map._deck_height(t0,0.,"S-104"),t0.y))
		bottom.append(Vector3(t1.x,map._deck_height(t1,0.,"S-104"),t1.y))
	deadline=Time.get_ticks_msec()+85000
	while (not map.ready_for_motion(player.global_position) or tiles.keys().any(func(c):return not map._loaded.has(c))) and Time.get_ticks_msec()<deadline:
		await tree.process_frame
	for j in 4:await tree.physics_frame
	var tile:Node3D=map._loaded.get(map._tile_for(CENTER))
	var stats:Dictionary=tile.get_meta("bridge_framing",{}) if is_instance_valid(tile) else {}
	_check("collidable framing/rails exist on the shared tile",is_instance_valid(tile) 		and tile.has_node("RochesterProceduralBridgeFraming") and tile.has_node("RochesterProceduralBridgeSupports/SteelDeckEdgeRails") 		and float(stats.get("steel_barrier_m",0.))>=38.)
	var good_top:=_contacts(map,player,top)
	var good_lower:=_contacts(map,player,bottom)
	print("FQ_DEWITT_CONTACTS upper=",good_top,"/",top.size()," lower=",good_lower,"/",bottom.size()," frame=",stats)
	_check("native Dewitt deck and approaches resolve to road collision",good_top==top.size())
	_check("both NY-104 carriageways are driveable underneath",good_lower==bottom.size())
	if OS.get_environment("FQ_DEWITT_CAPTURE")=="1":
		await _capture()
	tree.quit(0 if _fail==0 else 1)

func _contacts(map:Node3D,player:CharacterBody3D,positions:Array)->int:
	var good:=0
	for p:Vector3 in positions:
		var q:=PhysicsRayQueryParameters3D.create(p+Vector3.UP*.65,p-Vector3.UP*.6,1,[player.get_rid()])
		var h:=map.get_world_3d().direct_space_state.intersect_ray(q)
		if not h.is_empty() and str(h.collider.name)=="RochesterRoadCollider" and absf(h.position.y-p.y)<.31:
			good+=1
		else:print("FQ_DEWITT_MISS ",p," ",h.get("collider","no hit")," y ",h.get("position",Vector3.INF))
	return good

func _capture()->void:
	var view:=get_viewport();var camera:=Camera3D.new();add_child(camera)
	var spot:=Vector3(CENTER.x,121.0,CENTER.y)
	camera.global_position=spot+Vector3(59.,36.,35.);camera.look_at(spot,Vector3.UP);camera.current=true
	await _save_view(view,"dewitt-ny104.png")
	camera.global_position=Vector3(7603.,118.95,-6557.8)
	camera.look_at(Vector3(7556.,119.9,-6555.),Vector3.UP)
	await _save_view(view,"dewitt-ny104-underpass.png")
	camera.queue_free()

func _save_view(view:Viewport,filename:String)->void:
	for k in 20:await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image:=view.get_texture().get_image()
	if image:image.save_png(OS.get_environment("FQ_CONTRACT_USER_ROOT")+"/"+filename)
