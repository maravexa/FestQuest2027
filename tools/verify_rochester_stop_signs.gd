## Production sign placement after the normal menu entry, plus the same
## controller the real waypoint autopilot and ambient vehicles use.
extends "res://tools/verify_festquest_rochester.gd"

const Controls:=preload("res://ff27/scripts/rochester/rochester_road_traffic.gd")
const Stops:=preload("res://ff27/scripts/roads/rochester_stop_signs.gd")
const Data:=preload("res://ff27/data/rochester/rochester_stop_records.gd")
const DOWNTOWN_NODE:="14208062649"


func _exercise()->void:
	var tree:=get_tree()
	tree.current_scene=null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var shell:=tree.current_scene
	var router:=shell.get_node("MapRouter") as MapRouter
	var deadline:=Time.get_ticks_msec()+100000
	while router.current_map_id!=&"fq_rochester" or router._transitioning or shell.get_node("OverworldController")._booting:
		if Time.get_ticks_msec()>deadline:
			_check("normal menus enter Rochester",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map:=MapContext.instance.active_map
	var signs:Stops=map._signal_network.stop_signs
	var row:Array=[]
	var pole_count:=0
	for list:Array in signs.by_tile.values():
		pole_count+=list.size()
		for datum:Array in list:
			if datum[10]==DOWNTOWN_NODE and datum[9]=="Irving Place":
				row=datum
	_check("production register covers at least 700 directed approaches, including downtown Irving Place",
		pole_count>=700 and signs.by_tile.size()>95 and row.size()==14)
	_check("every ordinary and all-way prototype uses one surface with hand-sized sign geometry",
		Stops.prototype(false).get_surface_count()==1 and Stops.prototype(true).get_surface_count()==1
		and absf(Stops.prototype(false).get_aabb().size.x-Stops.SIGN_WIDTH_M)<0.001)
	if row.is_empty():
		tree.quit(1)
		return
	var point:=Vector2(row[0],row[1])
	var post:=Vector2(row[2],row[3])
	var head:=Vector2(row[4],row[5]).normalized()
	var right:=Vector2(-head.y,head.x)
	var lane:=point+right*1.7
	var y:float=map._deck_height(point,0.0,str(row[9]))
	var heading:=Vector3(head.x,0,head.y)
	var test_position:=Vector3(lane.x,y+0.38,lane.y)
	var source:=StringName(row[8])
	var test_state:Dictionary=signs.approach(test_position-heading*14.0,heading,source)
	_check("stop reports the recorded source, correct approach and approx. 14 m distance",
		test_state.get("stop_record","")==DOWNTOWN_NODE and absf(test_state.get("distance_m",INF)-14.0)<0.04)
	_check("opposite direction, wrong road ID and flyover cannot inherit the STOP",
		signs.approach(test_position-heading*14.0,-heading,source).is_empty()
		and signs.approach(test_position-heading*14.0,heading,&"unrelated_id").is_empty()
		and signs.approach(test_position-heading*14.0+Vector3.UP*7.0,heading,source).is_empty())

	# Use the runtime service with a new traffic instance so the cadence of
	# random NPCs cannot make the stop-then-release assertion nondeterministic.
	var controls:=Controls.new()
	map.add_child(controls)
	controls._signals=map._signal_network
	var state:Dictionary={}
	var braking:Dictionary=controls._constraints(test_position-heading*14.0,heading,13.0,&"through",source,-1,state,0.1)
	_check("shared controls request braking for the signed approach, not the earlier graphical mesh",
		braking.signal.get("kind","")=="stop_sign" and braking.speed_mps<13.0 and braking.speed_mps>0.0)
	var at_bar:=test_position-heading*3.0
	for i in 12:
		controls._constraints(at_bar,heading,0.6,&"through",source,18,state,0.1)
	_check("slow rolling does not satisfy the complete-stop gate",not bool(state.get("released",false)))
	for i in 8:
		controls._constraints(at_bar,heading,0.0,&"through",source,18,state,0.1)
	_check("0.8 seconds at rest is still held",not bool(state.get("released",false)))
	var cleared:=controls._constraints(at_bar,heading,0.0,&"through",source,18,state,0.1)
	_check("releases same approach after a complete stop when the intersection is clear",
		bool(state.get("released",false)) and not is_finite(cleared.speed_mps))
	var cross:=Vector3(float(row[6]),y+0.38,float(row[7]))
	var side:=Vector3(right.x,0.0,right.y)
	var conflict:=cross-side*10.0
	controls._positions[controls._cell(conflict)]=[{"id":45,"pose":conflict,"heading":side,"speed":8.0}]
	var waiting:=controls._constraints(at_bar,heading,0.0,&"through",source,18,state,0.1)
	_check("moving cross traffic holds the released car until safe",
		waiting.signal.get("kind","")=="stop_sign" and waiting.speed_mps==0.0)

	var tile:Vector2i=map._tile_for(post)
	while not map._loaded.has(tile) and Time.get_ticks_msec()<deadline:
		await tree.process_frame
	var cell:Node3D=map._loaded.get(tile)
	var fixture:MultiMeshInstance3D=cell.get_node_or_null("RochesterStopSigns") if is_instance_valid(cell) else null
	_check("a real loaded Rochester tile mounts the stop-sign prototype", is_instance_valid(fixture))
	if is_instance_valid(fixture):
		var face_y:float=NAN
		var render_post:=post
		var face_count:=0
		var expected_key:="%s:%s"%[row[10],row[8]]
		var baked_forms:Array=fixture.get_meta(&"source_forms",[])
		for placed:Dictionary in baked_forms:
			if placed.key==expected_key:
				var local:Transform3D=placed.form
				var at:Vector3=fixture.to_global(local.origin)
				render_post=Vector2(at.x,at.z)
				break
		# Headless RenderingServer is a dummy and cannot read back MultiMesh
		# transforms. Check placement math there; the native fixture reads RID.
		if DisplayServer.get_name()=="headless":
			var calculated:=Stops.placement(row,Vector2.ZERO,y)
			face_count=int(calculated.basis.z.dot(-heading)>0.98 and fixture.multimesh.instance_count>0)
			face_y=calculated.origin.y+Stops.SIGN_BOTTOM_M+Stops.SIGN_WIDTH_M*0.5
		else:
			for i in fixture.multimesh.instance_count:
				var form:=fixture.global_transform*fixture.multimesh.get_instance_transform(i)
				if Vector2(form.origin.x,form.origin.z).distance_to(render_post)<0.07:
					face_count+=int(form.basis.z.dot(-heading)>0.98)
					face_y=form.origin.y+Stops.SIGN_BOTTOM_M+Stops.SIGN_WIDTH_M*0.5
		_check("mapped sign is on the driver's right, physically oriented towards the incoming lane",
			face_count==1 and (render_post-point).dot(right)>float(row[12]) and is_finite(face_y))
		if DisplayServer.get_name()!="headless" and is_finite(face_y):
			var camera:=Camera3D.new()
			map.add_child(camera)
			var view:=lane-head*9.5
			camera.global_position=Vector3(view.x,y+1.53,view.y)
			camera.fov=52.0
			camera.look_at(Vector3(render_post.x,face_y-0.25,render_post.y),Vector3.UP)
			camera.make_current()
			tree.paused=true
			for sample in 4:
				await RenderingServer.frame_post_draw
			var out:=OS.get_environment("FQ_CONTRACT_USER_ROOT")
			var image:=camera.get_viewport().get_texture().get_image()
			_check("native driver-lane screenshot written",image.save_png(out+"/irving-place-stop-sign.png")==OK)
			var report:=FileAccess.open(out+"/result.json",FileAccess.WRITE)
			if report!=null:
				report.store_string(JSON.stringify({"mounted":pole_count,"stop_id":DOWNTOWN_NODE,
					"node":face_count,"x":post.x,"z":post.y,"failed":_fail}))
	tree.quit(0 if _fail==0 else 1)
