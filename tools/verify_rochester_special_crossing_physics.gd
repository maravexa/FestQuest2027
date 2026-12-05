## Main Menu -> Enter the Overworld -> Start Game, followed by contact probes
## on actual streamed collision. No terrain interpolation or mock collider.
extends "res://tools/verify_festquest_rochester.gd"
func _exercise()->void:
	var tree:=get_tree();tree.current_scene=null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn");await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld");await tree.scene_changed
	_press(tree.current_scene,"Start Game");await tree.scene_changed
	var shell:=tree.current_scene;var router:=shell.get_node("MapRouter") as MapRouter
	var deadline:=Time.get_ticks_msec()+150000
	while router.current_map_id!=&"fq_rochester" or router._transitioning or shell.get_node("OverworldController")._booting:
		if Time.get_ticks_msec()>deadline:tree.quit(1);return
		await tree.process_frame
	var map:Node3D=MapContext.instance.active_map;var player:=MapContext.instance.player
	player.set_physics_process(false)
	var prof:Dictionary=JSON.parse_string(FileAccess.get_file_as_bytes("res://ff27/data/rochester/rochester-special-crossings.json.gz").decompress_dynamic(256*1024,FileAccess.COMPRESSION_GZIP).get_string_from_utf8())
	for group:Array in prof.profiles:
		var checks:Array=[];var tiles:Dictionary={}
		for edge:Array in group[2]:
			var r:Array=edge[0];var a:=Vector2(r[0],r[1]);var b:=Vector2(r[2],r[3])
			var count:=maxi(1,ceili(a.distance_to(b)/13.0))
			for i in count:
				var t:float=(i+.5)/count;var xy:=a.lerp(b,t)
				var y:float=map._deck_height(xy,lerpf(r[4],r[5],t),r[6])
				checks.append(Vector3(xy.x,y,xy.y));tiles[map._tile_for(xy)]=true
		var center:Vector3=checks[checks.size()/2];player.global_position=center+Vector3.UP*2.
		deadline=Time.get_ticks_msec()+85000
		while (not map.ready_for_motion(player.global_position) or tiles.keys().any(func(c):return not map._loaded.has(c))) and Time.get_ticks_msec()<deadline:
			await tree.process_frame
		for j in 4:await tree.physics_frame
		var members:=0
		for tile:Vector2i in map._loaded:
			var cell:Node3D=map._loaded[tile]
			var stats:Dictionary=cell.get_meta("bridge_framing",{})
			if stats.get("special_ids",{}).has(group[0]):
				members+=int(stats.special_members)
				_check("batched visual and solid bridge shell "+str(group[0]),
					cell.has_node("RochesterProceduralBridgeFraming") and cell.has_node("RochesterProceduralBridgeSupports/GroundedSupports"))
		print("FQ_SPECIAL_FRAME ",group[0]," members=",members)
		_check("nonempty special family "+str(group[0]),members>=25)
		var good:=0;var err:=0.
		for pos:Vector3 in checks:
			var q:=PhysicsRayQueryParameters3D.create(pos+Vector3.UP*.6,pos-Vector3.UP*.6,1,[player.get_rid()])
			var hit:=map.get_world_3d().direct_space_state.intersect_ray(q)
			if not hit.is_empty() and str(hit.collider.name)=="RochesterRoadCollider":
				err=maxf(err,absf(hit.position.y-pos.y))
				if absf(hit.position.y-pos.y)<.35:good+=1
			else:print("FQ_SPECIAL_MISS ",group[0]," ",pos," ",hit.get("collider","no hit"))
		print("FQ_SPECIAL_REAL ",group[0]," hits=",good,"/",checks.size()," max_surface_delta_m=",err)
		_check("enforcing road contact on "+str(group[0]),good==checks.size())
	tree.quit(0 if _fail==0 else 1)
