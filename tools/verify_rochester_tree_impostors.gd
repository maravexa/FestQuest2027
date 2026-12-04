## Uses the assembled world through production entry. Optional GPU screenshot
## profile exercises near foliage, looking away, and a pacing drive-scale route.
extends "res://tools/verify_festquest_rochester.gd"

func _exercise() -> void:
	var tree := get_tree()
	var at := Time.get_ticks_msec()
	tree.current_scene = null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var shell := tree.current_scene
	var router: MapRouter = shell.get_node("MapRouter")
	while router.current_map_id != &"fq_rochester" or router._transitioning:
		if Time.get_ticks_msec()-at > 80000:
			_check("production Rochester opens",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map: Node3D = MapContext.instance.active_map
	var group: Node3D = map._loaded[Vector2i(-1,-2)].get_node_or_null("RochesterGreenery")
	if group==null:
		_check("production arrival has vegetation",false)
		tree.quit(1)
		return
	var spots: Array = group.get_meta("placements",[])
	var trees := spots.filter(func(row:Dictionary)->bool:return row.kind in ["oak","pine"])
	var terra := group.get_node_or_null("RochesterTreeImpostors") as MultiMeshInstance3D
	_check("two species use one bounded tree draw per populated tile",
		is_instance_valid(terra) and terra.multimesh.instance_count == trees.size() and spots.size()<=36)
	_check("grass-height detailed props are capped and no longer switch to flat-color toy models",
		spots.size()-trees.size()<=9 and spots.all(func(row:Dictionary)->bool:return row.kind in ["oak","pine","hedge","flowers"]))
	_check("each tree costs two triangles, with no geometry fallback and no shadow pass",
		is_instance_valid(terra) and terra.multimesh.mesh.get_faces().size()==6
		and terra.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	var packaged:=true
	for name in ["oak","pine"]:
		var tex:Texture2D=load("res://ff27/assets/rochester_greenery/roc-"+name+"-atlas.webp")
		packaged=packaged and is_instance_valid(tex) and tex.get_width()==1536 and tex.get_height()==768
	_check("both directional source atlases are imported and share eight signed views",packaged)
	if OS.get_environment("FQ_TREE_CAPTURE")=="1":
		await _capture(tree,shell,trees)
	tree.quit(int(_fail>0))


func _capture(tree:SceneTree,shell:Node,trees:Array)->void:
	var clock:DayNightCycle=shell.get_node("DayNightCycle")
	clock.set_time_paused(true)
	clock.skip_to_phase(&"noon")
	clock.set_fog_enabled(false)
	var source:Dictionary=trees[0]
	var nearby:=trees.filter(func(entry:Dictionary)->bool:return entry.get("arrival",false) and entry.kind=="oak")
	if not nearby.is_empty():
		source=nearby[0]
	var origin:=Vector3(source.position.x,source.y,source.position.y)
	var cam:=Camera3D.new()
	shell.add_child(cam)
	cam.fov=60.0
	cam.make_current()
	for range_m: float in [13.0,43.0,78.0]:
		cam.global_position=origin + Vector3(0.84,0,0.54)*range_m+Vector3.UP*2.8
		cam.look_at(origin+Vector3.UP*4.0)
		for i in 8:
			await RenderingServer.frame_post_draw
		var path := OS.get_environment("FQ_CONTRACT_USER_ROOT").path_join("foliage-%dm.png"%range_m)
		var img := get_viewport().get_texture().get_image()
		_check("render foliage at %d m"%range_m,img.save_png(path)==OK)
	# Fixed paths are for comparative profiling, not a claim about human or
	# Android drive performance. Movement here changes actual camera position.
	var stamps: Array[float]=[]
	for i in 110:
		var t := i/30.0
		var start := Time.get_ticks_usec()
		cam.global_position=origin+Vector3(0.84,0,0.54)*(109.0-t*29.0)+Vector3.UP*2.65
		cam.look_at(origin+Vector3.UP*3.0)
		await RenderingServer.frame_post_draw
		if i>9:
			stamps.append((Time.get_ticks_usec()-start)/1000.0)
	stamps.sort()
	print("FQ_GREENERY_CAMERA 29m/s path 100 frames p50=",stamps[50],"ms p95=",stamps[95],"ms")
	await tree.process_frame
