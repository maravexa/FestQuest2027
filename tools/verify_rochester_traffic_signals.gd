## Exercises the mounted West Main controller reached via actual game menus.
extends "res://tools/verify_festquest_rochester.gd"

const Catalog:=preload("res://ff27/scripts/roads/rochester_traffic_signals.gd")
const Traffic:=preload("res://ff27/scripts/rochester/rochester_road_traffic.gd")
const Junction:=preload("res://ff27/scripts/roads/rochester_west_main_junction.gd")
const MAIN:= [&"437631335",&"437631424"]
const FITZ:= [&"437631336",&"437631723"]


func _exercise()->void:
	var tree:=get_tree()
	var deadline:=Time.get_ticks_msec()+85000
	tree.current_scene=null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var shell:=tree.current_scene
	var router:=shell.get_node("MapRouter") as MapRouter
	while router.current_map_id!=&"fq_rochester" or router._transitioning:
		if Time.get_ticks_msec()>deadline:
			_check("real Rochester production entry",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map: Node3D=MapContext.instance.active_map
	var tile: Node3D=map._loaded[Junction.TILE]
	var kit: Node=map._west_main_signals
	var visuals:=tile.get_node_or_null("WestMainTrafficSignals") as Node3D
	if kit==null or visuals==null:
		_check("shipping path includes persistent signal control and streamed assemblies",false)
		tree.quit(1)
		return
	_check("four imported arms have eight physically aimed signal faces",kit.approaches.size()==4
		and visuals.get_meta("heads").size()==8 and visuals.get_meta("heads").all(func(head:Dictionary)->bool:
			return Vector2(head.face.x,head.face.z).dot(head.out)>0.999 and head.position.y-head.pole.y>5.4))
	_check("one body protects four shafts without filling air or traffic lanes",
		visuals.get_node("TrafficSignalMasts").get_child_count()==4 and visuals.find_children("*","Light3D",true,false).is_empty())
	_check("static/housing and lens phases have a bounded instance draw budget",visuals.get_child_count()<=14
		and visuals.find_children("Lens_*","MultiMeshInstance3D",true,false).size()==6)
	await tree.physics_frame
	var sample: Dictionary=visuals.get_meta("heads")[0]
	var shaft: Vector3=sample.pole+Vector3.UP*1.4
	var road_at: Vector3=sample.position-Vector3.UP*4.5
	_check("physics side rays hit a signal mast but pass below the head",_mast_ray(map,shaft) and not _mast_ray(map,road_at))
	kit.set_process(false)
	kit.advance(fposmod(Catalog.CYCLE_S-kit._clock,Catalog.CYCLE_S))
	var a: Dictionary=kit.movement_at(MAIN[0])
	var b: Dictionary=kit.movement_at(MAIN[1])
	var c: Dictionary=kit.movement_at(FITZ[0])
	_check("opposing West Main approaches proceed while both Fitzhugh arms stop",
		a.may_enter and b.may_enter and not c.may_enter and c.lamp=="red")
	_check("matching green permits right turn but opposing-through left only yields",
		kit.movement_at(MAIN[0],&"right").may_enter and kit.movement_at(MAIN[0],&"left").permission=="yield"
		and not kit.movement_at(MAIN[0],&"left").may_enter)
	_check("unknown side or unsupported movement never inherits permission",
		not kit.movement_at(&"not-mapped").may_enter and not kit.movement_at(MAIN[0],&"u-turn").may_enter)
	var endpoints:=true
	for id: String in kit.approaches:
		var m: Dictionary=kit.movement_at(StringName(id))
		var arm: Dictionary=kit.approaches[id]
		var p: Vector3=m.stop_from
		var q: Vector3=m.stop_to
		var pt:=Vector2(p.x,p.z)
		var qt:=Vector2(q.x,q.z)
		var road: Dictionary=map._street_match(Vector3(qt.x,q.y,qt.y))
		endpoints=endpoints and absf(pt.distance_to(arm.port)-4.72)<0.01 and qt.distance_to(pt)>2.7
		endpoints=endpoints and absf((qt-pt).dot(arm.direction))<0.01 and bool(road.get("on_road",false))
	_check("stop bars sit behind crosswalks at 4.72m, inside the incoming lane",endpoints)
	kit.advance(26.05)
	_check("yellow clears existing movement without admitting fresh traffic",
		kit.movement_at(MAIN[0]).permission=="clear" and kit.movement_at(MAIN[0]).may_clear
		and not kit.movement_at(MAIN[0]).may_enter and kit.movement_at(FITZ[0]).lamp=="red")
	kit.advance(3.0)
	_check("the first clearance interval is all-red",_both_axes_stop(kit))
	kit.advance(1.50)
	_check("Fitzhugh gets the next opposing green; West Main stays stopped",
		kit.movement_at(FITZ[0]).may_enter and kit.movement_at(FITZ[1]).may_enter
		and not kit.movement_at(MAIN[0]).may_enter)
	kit.advance(20.0)
	_check("Fitzhugh yellow holds West Main",kit.movement_at(FITZ[0]).lamp=="yellow"
		and not kit.movement_at(MAIN[0]).may_enter)
	kit.advance(3.0)
	_check("the second clearance interval is all-red",_both_axes_stop(kit))
	var invariant:=true
	for i in 220:
		kit.advance(0.25)
		invariant=invariant and not (kit.movement_at(MAIN[0]).may_enter and kit.movement_at(FITZ[0]).may_enter)
	_check("a full sampled cycle never gives crossing paths conflicting permission",invariant)

	# Remove the actual production scenery, let its persistent controller
	# reach the next phase, then stream a new set of fixtures without reset.
	kit.advance(1.50)
	var snapshot: Dictionary=kit.movement_at(MAIN[0])
	visuals.free()
	kit.advance(26.0)
	kit.mount_visuals(tile,Vector2(Junction.TILE)*256,func(p:Vector2)->float: return map.elevation_at(p.x,p.y))
	var replacement: Node3D=tile.get_node_or_null("WestMainTrafficSignals")
	var arrived: Dictionary=kit.movement_at(MAIN[0])
	_check("unloaded/recreated visuals inherit the advanced clock and lamp materials",
		replacement!=null and snapshot.phase!=arrived.phase and arrived.lamp=="yellow"
		and replacement.get_node("Lens_0_1").multimesh.mesh.material.emission_energy_multiplier>1.0)
	_test_layout_reuse(map)
	if OS.get_environment("FQ_SIGNAL_CAPTURE")=="1":
		await _render_signals(shell,kit,map)
	await _test_dark_masts(kit,replacement)
	tree.quit(int(_fail>0))


func _test_dark_masts(kit: Node,signal_visual: Node3D) -> void:
	await get_tree().physics_frame
	var body := signal_visual.get_node("TrafficSignalMasts")
	var moved_parts := 0
	_check("one broken mast does not erase the working junction clock",
		body.apply_rochester_vehicle_contact(0,Vector3.BACK,Vector3.FORWARD*25.0,false))
	await get_tree().physics_frame
	var present := get_tree().get_nodes_in_group("rochester_falling_fixture")
	if not present.is_empty():
		moved_parts=present.back().get_child_count()
	_check("a real mounted mast detaches its arms and dark lenses without turning the rest off",
		body.get_child(0).disabled and moved_parts>10 and kit.movement_at(MAIN[0]).lamp!="dark")
	for i in range(1,4):
		body.apply_rochester_vehicle_contact(i,Vector3.BACK,Vector3.FORWARD*25.0,false)
	await get_tree().physics_frame
	var dark: Dictionary=kit.movement_at(MAIN[0])
	kit.advance(36.0)
	_check("once all the real masts fall, no phase can grant traffic a green",
		dark.lamp=="dark" and not dark.may_enter and kit.movement_at(MAIN[0]).lamp=="dark"
		and kit.movement_at(FITZ[0]).permission=="stop")
	if dark.lamp!="dark":
		return
	var traffic := Traffic.new()
	add_child(traffic)
	traffic._west=kit
	var bar:Vector3=(dark.stop_from+dark.stop_to)*0.5
	var heading:Vector3=dark.heading
	var stopped_at := bar-heading*Traffic.STOP_BUFFER_M
	var stop_state:Dictionary={}
	var hold := traffic._constraints(stopped_at,heading,0.0,&"through",MAIN[0],-1,stop_state,0.05)
	for i in 8:
		traffic._constraints(stopped_at,heading,0.0,&"through",MAIN[0],-1,stop_state,0.18)
	var roll := traffic._constraints(stopped_at,heading,0.0,&"through",MAIN[0],-1,stop_state,0.10)
	var cross_heading := Vector3(heading.z,0,-heading.x)
	var x:Vector2=dark.junction_position
	var cross_pos := Vector3(x.x,stopped_at.y,x.y)-cross_heading*6.0
	traffic._positions[traffic._cell(cross_pos)]=[{"id":991,"pose":cross_pos,"heading":cross_heading,"speed":4.0}]
	var yield_ := traffic._constraints(stopped_at,heading,0.0,&"through",MAIN[0],-1,stop_state,0.10)
	_check("the production traffic rule stops at a dark intersection, waits for moving cross traffic, then clears on a gap",
		hold.speed_mps<0.20 and hold.signal.get("kind")=="dark_signal"
		and roll.speed_mps>0.45 and yield_.speed_mps<0.20)
	traffic.queue_free()


func _test_layout_reuse(map:Node3D)->void:
	var plan: Dictionary=Catalog.WEST_MAIN_PLAN.duplicate(true)
	plan.id="unmounted_reference"
	plan.phases=[
		{"axis":1,"lamp":"green","duration":12.0},
		{"axis":1,"lamp":"yellow","duration":4.0},
		{"axis":-1,"lamp":"red","duration":2.0},
		{"axis":0,"lamp":"green","duration":10.0},
		{"axis":0,"lamp":"yellow","duration":3.0},
		{"axis":-1,"lamp":"red","duration":2.0},
	]
	var controller:=Catalog.new()
	var rows: Array=map._roads[map._key(Junction.TILE)]
	controller.configure(rows,map._west_main_patch,map._deck_height,plan)
	var initial: Dictionary=controller.movement_at(FITZ[0])
	controller.advance(16.1)
	var red: bool=_both_axes_stop(controller)
	controller.advance(2.0)
	_check("unmounted nondefault plan supplies order, timings and ID to the same controller",
		initial.junction=="unmounted_reference" and initial.may_enter and initial.phase_remaining_s==12.0
		and red and controller.movement_at(MAIN[0]).may_enter and controller._cycle_duration==33.0)
	var no_clearance: Dictionary=plan.duplicate(true)
	no_clearance.phases.remove_at(2)
	var conflicting: Dictionary=plan.duplicate(true)
	conflicting.phases[2].axis=0
	var wrong_membership: Dictionary=plan.duplicate(true)
	wrong_membership.approach_axes[str(MAIN[0])]=1
	var wrong_pairing: Dictionary=plan.duplicate(true)
	wrong_pairing.approach_axes[str(MAIN[0])]=1
	wrong_pairing.approach_axes[str(FITZ[0])]=0
	_check("reject missing/invalid all-red and unbalanced approach grouping",
		not Catalog.validate_plan(no_clearance) and not Catalog.validate_plan(conflicting)
		and not Catalog.validate_plan(wrong_membership))
	controller.configure(rows,map._west_main_patch,map._deck_height,wrong_pairing)
	_check("even two balanced groups must point in opposing directions on real geometry",
		controller.approaches.is_empty() and controller.movement_at(MAIN[0]).permission=="unknown"
		and controller._lenses[0][0].material.emission_energy_multiplier>1.0
		and controller._lenses[0][2].material.emission_energy_multiplier==0.0)
	controller.free()


func _mast_ray(map:Node3D,p:Vector3)->bool:
	var line:=PhysicsRayQueryParameters3D.create(p-Vector3.RIGHT*0.65,p+Vector3.RIGHT*0.65,1)
	var hit:=map.get_world_3d().direct_space_state.intersect_ray(line)
	return not hit.is_empty() and hit.collider.is_in_group("rochester_signal_pole")


func _both_axes_stop(kit:Node)->bool:
	return (MAIN+FITZ).all(func(id:StringName)->bool:
		var m: Dictionary=kit.movement_at(id)
		return m.lamp=="red" and not m.may_enter and not m.may_clear)


func _render_signals(shell:Node,kit:Node,map:Node3D)->void:
	var camera:=Camera3D.new()
	shell.add_child(camera)
	camera.fov=49.0
	camera.make_current()
	var arm: Dictionary=kit.approaches[str(MAIN[0])]
	var stop: Vector3=arm.stop_from
	var driver:=Vector2(arm.direction)
	var lane:=Vector2(arm.right)*1.7
	var p:=Vector2(stop.x,stop.z)+driver*11.0+lane
	var floor_y:float=map.elevation_at(p.x,p.y)
	camera.global_position=Vector3(p.x,floor_y+2.1,p.y)
	camera.look_at(Vector3(Junction.CENTER.x,floor_y+2.8,Junction.CENTER.y))
	var clock: DayNightCycle=shell.get_node("DayNightCycle")
	clock.skip_to_phase(&"noon")
	clock.set_time_paused(true)
	kit.advance(fposmod(Catalog.CYCLE_S-kit._clock,Catalog.CYCLE_S))
	for v in ["green","yellow","red","night-red"]:
		if v=="yellow":
			kit.advance(26.5)
		if v=="red":
			kit.advance(3.0)
		if v=="night-red":
			clock.skip_to_phase(&"midnight")
		for j in 8:
			await RenderingServer.frame_post_draw
		var image:=get_viewport().get_texture().get_image()
		var path:=OS.get_environment("FQ_CONTRACT_USER_ROOT").path_join("signals-west-main-%s.png"%v)
		_check("render West Main "+v,image.save_png(path)==OK)
