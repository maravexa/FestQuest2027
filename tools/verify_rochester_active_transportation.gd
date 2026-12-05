## Prove the real streamed geometry and phase contracts, not just the data import.
extends "res://tools/verify_festquest_rochester.gd"

const Ledger:=preload("res://ff27/data/rochester/rochester_active_transportation_records.gd")
const Ped:=preload("res://ff27/scripts/roads/rochester_pedestrian_signals.gd")
const Plan:=preload("res://ff27/scripts/roads/rochester_traffic_signals.gd")
const Bike:=preload("res://ff27/scripts/roads/rochester_bicycle_markings.gd")
const Native:= "FQ_ACTIVE_TRANSPORTATION_CAPTURE"


func _exercise()->void:
	var tree:=get_tree()
	var deadline:=Time.get_ticks_msec()+105000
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
			_check("actual Rochester game flow loads",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map:Node3D=MapContext.instance.active_map
	var net:Node=map._signal_network
	map.set_process(false)
	net.set_process(false)
	var verified:=0
	var inferred:=0
	var live_ids:Array[String]=[]
	var safe:=true
	for id:String in net.sites:
		var site:Dictionary=net.sites[id]
		for crossing:Dictionary in site.plan.crossings:
			var real:bool=crossing.has("city_fid")
			if real:
				verified+=1
				var k:="%s@%s"%[id,crossing.source_id]
				safe=safe and Ledger.CROSSWALKS.has(k) and int(Ledger.CROSSWALKS[k][0])==int(crossing.city_fid)
				if not live_ids.has(id):
					live_ids.append(id)
			else:
				inferred+=1
				safe=safe and crossing.provenance==Ped.PROVENANCE
			safe=safe and crossing.far_station_m<site.plan.stop_bar_m-0.35
	print("FQ_CIVIC walked_sites=",live_ids," verified_legs=",verified," inferred_legs=",inferred,
		" fitted_bike_sections=",net.bicycle.count," fitted_bike_route_metres=",net.bicycle.covered_m,
		" corridors=",net.bicycle.corridors.keys()," bike_features=",net.bicycle.features.size())
	_check("City existing-crosswalk evidence remains distinguishable from the sidewalk-based sample set",
		safe and verified>=6 and live_ids.size()>=3 and inferred>0)
	_check("named, real City bike corridors reach multiple city neighborhoods without copying GIS geometry",
		net.bicycle.count>=70 and net.bicycle.covered_m>2100 and net.bicycle.corridors.size()>=7 \
		and net.bicycle.features.size()<=Ledger.BIKE_FEATURES.size()
		and net.bicycle.corridors.has("West Main Street") and net.bicycle.corridors.has("University Avenue"))
	if live_ids.is_empty():
		tree.quit(1)
		return
	var id:=str(live_ids[0])
	for choice:String in ["124","77","166","167","357"]:
		if live_ids.has(choice):
			id=choice
			break
	var entry:Dictionary=net.sites[id]
	var tile:Vector2i=map._tile_for(Vector2(entry.center.x,entry.center.z))
	if not map._loaded.has(tile):
		await map._load_tile(tile)
	net.refresh(entry.center)
	var active:Dictionary=net.controllers.get(id,{})
	var marking:Node3D=map._loaded[tile].get_node_or_null("RochesterVerifiedSignalBars")
	var heads:Node3D=active.visual.get_node_or_null("PedestrianSignalHeads") if active.has("visual") else null
	_check("curbside pedestrian heads pair and aim across every fitted marked approach in three batches",
		heads!=null and heads.get_child_count()==3 and heads.get_meta("head_aims").size()==entry.plan.crossings.size()*2 \
		and heads.get_meta("head_aims").all(func(x:Dictionary)->bool: return x.face.dot(x.across)>0.995) \
		and marking!=null and int(marking.get_meta("crossings",0))>=entry.plan.crossings.size())
	if heads==null:
		tree.quit(1)
		return
	var control:Node=active.control
	var cross:Dictionary=entry.plan.crossings[0]
	var key:=StringName(cross.source_id)
	var phase_index:=0
	var enter_time:=0.0
	for i in range(control._phase_plan.size()):
		var phase:Dictionary=control._phase_plan[i]
		if phase.lamp=="green" and phase.axis!=control.approaches[str(key)].axis:
			phase_index=i
			break
		enter_time+=float(phase.duration)
	# Update the authoritative clock, not just the visual controller. The
	# actors and painted indicators now use separate instances of the plan.
	net._elapsed+=fposmod(enter_time-control._clock,control._cycle_duration)+0.2
	net.refresh(entry.center)
	var green:Dictionary=net.pedestrian_at(id,key)
	var displays:MultiMesh=heads.get_node("PedestrianDisplays").multimesh
	var can_read_gpu:=DisplayServer.get_name()!="headless"
	var first_custom:=displays.get_instance_custom_data(0).r if can_read_gpu else float(control._pedestrians._shown[0])*0.5
	print("FQ_CIVIC crossing sample county=",id," center=",entry.center," arm=",cross," walk=",green," displayed=",first_custom)
	var turning_yield:=false
	for approach:Dictionary in control.approaches.values():
		if int(approach.axis)!=int(control.approaches[str(key)].axis):
			for motion:StringName in [&"right",&"left"]:
				var movement:Dictionary=control.movement_at(StringName(approach.id),motion)
				turning_yield=turning_yield or (str(key) in movement.get("crossed_source_ids",[]) \
					and movement.get("yield_for_crossing",false) and movement.permission=="yield")
	_check("WALK presents a white display without permitting conflicting vehicle or turning entry",
		green.indication=="walk" and green.may_enter and is_equal_approx(first_custom,0.5) and turning_yield \
		and not control.movement_at(key).may_enter)
	net._elapsed+=7.45
	net.refresh(entry.center)
	var clearing:Dictionary=net.pedestrian_at(id,key)
	_check("flashing hand allows clearance for measured width and forbids new starts",
		clearing.indication=="clear" and not clearing.may_enter and clearing.may_clear \
		and clearing.clearance_s>=ceilf(float(cross.distance_m)/1.0668) \
		and clearing.seconds_to_clear>0 and (displays.get_instance_custom_data(0).r>0.9 if can_read_gpu else control._pedestrians._shown[0]==2))
	net._elapsed+=float(control._phase_plan[phase_index].duration)-float(control._elapsed_in_phase)+0.05
	net.refresh(entry.center)
	var stopped:Dictionary=net.pedestrian_at(id,key)
	_check("yellow/all-red phase and absent approaches cannot open a pedestrian crossing",
		stopped.indication=="dont_walk" and not stopped.may_enter and not stopped.may_clear \
		and (is_zero_approx(displays.get_instance_custom_data(0).r) if can_read_gpu else control._pedestrians._shown[0]==0) and not net.pedestrian_at(id,&"not-a-road").may_enter)
	var offset_time:float=control._clock
	var cycle_time:float=control._cycle_duration
	net._elapsed=fposmod(offset_time-float(entry.phase_offset),cycle_time)
	net.refresh(entry.center+Vector3(900,0,900))
	await tree.process_frame
	net._elapsed+=2.2
	net.refresh(entry.center)
	_check("walking indicators share the signal elapsed clock after visual tile eviction",net.controllers.has(id) \
		and is_equal_approx(float(net.controllers[id].control._clock),fposmod(offset_time+2.2,cycle_time)))
	var results:=await _bike_probes(tree,map,net)
	if OS.get_environment(Native)=="1":
		await _capture(shell,map,net,id,results,enter_time)
	tree.quit(int(_fail>0))


func _bike_probes(tree:SceneTree,map:Node3D,net:Node)->Dictionary:
	var picked:Dictionary={}
	var passed:=0
	var total:=0
	var emblems:=0
	var one_way:=false
	var paint_nodes:=true
	for key:String in net.bicycle.by_tile:
		for row:Dictionary in net.bicycle.by_tile[key].rows:
			emblems+=int(row.placed_symbols)
			var name:String=Ledger.BIKE_FEATURES[row.features[0]][0]
			if picked.has(name) or name not in ["University Avenue","South Avenue","West Main Street","Broadway","Andrews Street"]:
				continue
			var p:Vector3=row.probes[0].world
			var tile:Vector2i=map._tile_for(Vector2(p.x,p.z))
			if not map._loaded.has(tile):
				await map._load_tile(tile)
			var paint:Node3D=map._loaded[tile].get_node_or_null("RochesterVerifiedBicycleMarkings")
			paint_nodes=paint_nodes and paint!=null and paint.get_meta("stripe_layouts").size()>0
			if row.directions.size()==1:
				one_way=true
			picked[name]=p
			await tree.physics_frame
			for hit:Dictionary in row.probes:
				var point:Vector3=hit.world
				var ray:=PhysicsRayQueryParameters3D.create(point+Vector3.UP*0.21,point-Vector3.UP*0.35,1)
				var intersection:=map.get_world_3d().direct_space_state.intersect_ray(ray)
				passed+=int(not intersection.is_empty() and absf(float(intersection.position.y)-point.y)<0.065)
				total+=1
	print("FQ_CIVIC bike probes=",picked," deck_hits=",passed,"/",total," emblems=",emblems)
	_check("specific City bike corridors' two- and one-way paint lies on the actual drive surface",
		picked.size()>=4 and paint_nodes and one_way and total>5 and passed==total and emblems>12)
	return picked


func _capture(shell:Node,map:Node3D,net:Node,id:String,bike:Dictionary,enter_time:float)->void:
	# These are focused design views, not the off-camera player's location.
	var hud:=shell.get_node_or_null("OverworldHUD") as CanvasLayer
	if hud!=null:
		hud.hide()
	for node:Node in map.get_children():
		if node is CanvasLayer:
			(node as CanvasLayer).hide()
	var camera:=Camera3D.new()
	shell.add_child(camera)
	camera.fov=58.0
	camera.make_current()
	var clock:=shell.get_node("DayNightCycle") as DayNightCycle
	clock.set_time_paused(true)
	var entry:Dictionary=net.sites[id]
	var pedestrian:Dictionary=entry.plan.crossings[0]
	var a:Vector3=pedestrian.a
	var b:Vector3=pedestrian.b
	var away:Vector3=(a-b).normalized()
	away.y=0.0
	var sidestep:=Vector3(-away.z,0.0,away.x)*3.8
	camera.global_position=a+away*3.65+sidestep+Vector3.UP*2.4
	camera.look_at(a.lerp(b,0.70)+Vector3.UP*1.15)
	var control:Node=net.controllers[id].control
	control.advance(fposmod(enter_time-control._clock,control._cycle_duration)+0.35)
	clock.skip_to_phase(&"noon")
	await _frame(camera,"active-transport-walk-"+id)
	control.advance(7.52)
	clock.skip_to_phase(&"evening")
	await _frame(camera,"active-transport-clear-"+id)
	if bike.has("West Main Street"):
		var p:Vector3=bike["West Main Street"]
		camera.global_position=p+Vector3.UP*4.2+Vector3(4.0,0.0,1.9)
		camera.look_at(p-Vector3(14.0,0.2,0.0))
		clock.skip_to_phase(&"noon")
		await _frame(camera,"active-transport-bike-west-main")


func _frame(_camera:Camera3D,label:String)->void:
	for i in 12:
		await RenderingServer.frame_post_draw
	var dir:=OS.get_environment("FQ_CONTRACT_USER_ROOT")
	_check("native "+label,get_viewport().get_texture().get_image().save_png(dir.path_join(label+".png"))==OK)
