## Uses the assembled world through production entry. Optional GPU screenshot
## profile exercises near foliage, looking away, and a pacing drive-scale route.
extends "res://tools/verify_festquest_rochester.gd"

const Greenery := preload("res://ff27/scripts/rochester/rochester_greenery.gd")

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
	var trees := spots.filter(func(row:Dictionary)->bool:return Greenery.TREES.has(row.kind))
	var cards := spots.filter(func(row:Dictionary)->bool:return Greenery.CARD_STYLES.has(row.kind))
	var terra := group.get_node_or_null("RochesterTreeImpostors") as MultiMeshInstance3D
	_check("up to nine foliage card styles use one bounded draw per populated tile",
		is_instance_valid(terra) and terra.multimesh.instance_count == cards.size() and spots.size()<=36)
	_check("four shrub and flowering groundcover options share the same per-tile prop cap",
		spots.size()-trees.size()<=9 and spots.all(func(row:Dictionary)->bool:
			return Greenery.CARD_STYLES.has(row.kind) or Greenery.MODELS.has(row.kind)))
	_check("each tree or shrub card costs two triangles with no shadow pass",
		is_instance_valid(terra) and terra.multimesh.mesh.get_faces().size()==6
		and terra.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	var packaged:=true
	for name in ["oak","pine","species"]:
		var tex:Texture2D=load("res://ff27/assets/rochester_greenery/roc-"+name+"-atlas.webp")
		var expected := Vector2i(768,2688) if name=="species" else Vector2i(1536,768)
		packaged=packaged and is_instance_valid(tex) and Vector2i(tex.get_size())==expected
	_check("three imported atlases contain the original and seven new source sets",packaged)
	var palette: Dictionary={}
	var palette_test := Greenery.new()
	for x in range(-3,4):
		for z in range(-3,4):
			var sample: Array=palette_test._place(Vector2i(x,z),{},[],func(_p:Vector2)->float:return 150.0)
			var repeat: Array=palette_test._place(Vector2i(x,z),{},[],func(_p:Vector2)->float:return 150.0)
			packaged=packaged and sample==repeat and sample.size()<=Greenery.LIMIT
			for detail: Dictionary in sample:
				palette[detail.kind]=true
	_check("49 deterministic tile seeds exercise all seven tree and four bush/flower kinds",
		packaged and palette.size()==11)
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
