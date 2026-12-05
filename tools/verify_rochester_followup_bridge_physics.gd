## Public crossings from game entry: stream the road and both airport tiers,
## confirm physical contacts and preserve their grade versus decorative framing.
extends "res://tools/verify_festquest_rochester.gd"

const PROFILE := "res://ff27/data/rochester/rochester-followup-crossings.json.gz"
const OVERLAP := Vector2(-4955.64,2298.25)
const VIEWS := {
	"2211250": [Vector3(302,157,-58),Vector3(40,28,108)],
	"4443340": [Vector3(-4369,164,1268),Vector3(23,15,48)],
	"3368180": [Vector3(-4956,170,2298),Vector3(41,19,52)],
}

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
	var doc:Dictionary=JSON.parse_string(FileAccess.get_file_as_bytes(PROFILE).decompress_dynamic(256*1024,FileAccess.COMPRESSION_GZIP).get_string_from_utf8())
	for group:Array in doc.profiles:
		var hits:Array=[]
		var tiles:Dictionary={}
		var bid:String=group[0]
		for edge:Array in group[2]:
			var r:Array=edge[0];var a:=Vector2(r[0],r[1]);var b:=Vector2(r[2],r[3])
			var count:=maxi(1,ceili(a.distance_to(b)/12.0))
			for i in count:
				var t:float=(i+.5)/count;var xy:=a.lerp(b,t)
				var y:float=map._deck_height(xy,lerpf(r[4],r[5],t),r[6])
				hits.append(Vector3(xy.x,y,xy.y));tiles[map._tile_for(xy)]=true
		if str(bid).begins_with("3368180"):
			var occupied_y:float=map._deck_height(OVERLAP,0.0,"S-204") if bid.contains(":") else map._deck_height(OVERLAP,1.0,"East Entrance Road")
			hits.append(Vector3(OVERLAP.x,occupied_y,OVERLAP.y))
		var access:Vector3=hits[hits.size()/2]
		player.global_position=access+Vector3.UP*2.
		deadline=Time.get_ticks_msec()+80000
		while (not map.ready_for_motion(player.global_position) or tiles.keys().any(func(c):return not map._loaded.has(c))) and Time.get_ticks_msec()<deadline:
			await tree.process_frame
		for k in 4:await tree.physics_frame
		var members:=0;var frame_tiles:=0
		for tile:Vector2i in map._loaded:
			var cell:Node3D=map._loaded[tile]
			var stats:Dictionary=cell.get_meta("bridge_framing",{})
			if not stats.get("special_ids",{}).has(bid):continue
			frame_tiles+=1;members+=int(stats.special_members)
			_check("batched mesh and physical framing "+bid,
				cell.has_node("RochesterProceduralBridgeFraming") and cell.has_node("RochesterProceduralBridgeSupports/GroundedSupports"))
		if not bid.contains(":"):_check("active model of "+bid,members>=20)
		var good:=0;var err:=0.
		for pos:Vector3 in hits:
			var q:=PhysicsRayQueryParameters3D.create(pos+Vector3.UP*.64,pos-Vector3.UP*.61,1,[player.get_rid()])
			var hit:=map.get_world_3d().direct_space_state.intersect_ray(q)
			if not hit.is_empty() and str(hit.collider.name)=="RochesterRoadCollider":
				err=maxf(err,absf(hit.position.y-pos.y))
				if absf(hit.position.y-pos.y)<.28:good+=1
			else:print("FQ_FOLLOWUP_MISS ",bid," ",pos," ",hit.get("collider","no hit"))
		print("FQ_FOLLOWUP_PHYSICS ",bid," frame_tiles=",frame_tiles," members=",members," roads=",good,"/",hits.size()," max_hit_difference_m=",err)
		_check("real collision across "+bid,good==hits.size())
		if VIEWS.has(bid) and OS.get_environment("FQ_FOLLOWUP_CAPTURE")=="1":
			await _capture_bridge(VIEWS[bid],bid)
	tree.quit(0 if _fail==0 else 1)

func _capture_bridge(view:Array,bid:String)->void:
	var viewport:=get_viewport();var camera:=Camera3D.new()
	add_child(camera)
	camera.global_position=Vector3(view[0])+Vector3(view[1])
	camera.look_at(view[0],Vector3.UP);camera.current=true
	for j:int in 10:await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img:=viewport.get_texture().get_image()
	var out:=OS.get_environment("FQ_CONTRACT_USER_ROOT")
	if img and not out.is_empty():img.save_png(out+"/bridge-"+bid+".png")
	camera.queue_free()
