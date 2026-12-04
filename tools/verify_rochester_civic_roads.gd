## Shipping entry with evidence-backed signal, lamp and speed-sign cohorts.
extends "res://tools/verify_festquest_rochester.gd"

const Civic:=preload("res://ff27/scripts/roads/rochester_civic_roadside_data.gd")
const Catalog:=preload("res://ff27/scripts/roads/rochester_signal_catalog.gd")
const Network:=preload("res://ff27/scripts/roads/rochester_signal_network.gd")
const Pedestrian:=preload("res://ff27/scripts/roads/rochester_pedestrian_signals.gd")


func _exercise()->void:
	var tree:=get_tree()
	var deadline:=Time.get_ticks_msec()+80000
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
			tree.quit(1)
			return
		await tree.process_frame
	var map:Node3D=MapContext.instance.active_map
	var net:Node=map._signal_network
	var poles:Node3D=map.get_node("RoadLightingPilot")
	while not poles._city_ready and Time.get_ticks_msec()<deadline:
		await tree.process_frame
	var unique_lamps: Array=poles._fixtures.filter(func(v:Dictionary)->bool:return v.has("city_id"))
	_check("City-attributed lamps extend well beyond the original corridor fixture pack",
		unique_lamps.size()>900 and poles._spots.size()==3)
	var road_names:Dictionary={}
	for row:Dictionary in unique_lamps:
		road_names[str(row.street)]=true
	_check("bounded fixed light pool covers many genuine city roads",road_names.size()>100)
	_check("only County-listed sites with 3–4 matching final grade-zero mouths are signalized",
		net.valid_catalog and net.sites.size()>=8 and net.sites.size()<=Catalog.SIGNALS.size()
		and net.sites.values().all(func(e:Dictionary)->bool:return e.stops.size() in [3,4]))
	print("FQ_CIVIC coverage signal=",net.sites.size()," city_lamps=",unique_lamps.size(),
		" added_name_signs=",Civic.NAME_SIGNS.size()," mapped_posted_signs=",Civic.POSTED_SIGNS.size())
	if net.sites.is_empty():
		tree.quit(1)
		return
	# Inspect the busiest covered neighborhoods, not the original West Main pilot.
	var tee_id:=""
	var tee_count:=0
	for id: String in net.sites:
		if net.sites[id].stops.size()==3:
			if tee_id.is_empty():
				tee_id=id
			tee_count+=1
	_check("official T junction candidates survive final mesh and strict movement fitting",tee_count>=3)
	print("FQ_CIVIC three_arm_supported=",tee_count," tee_sample=",tee_id)
	var control_id:String="124" if net.sites.has("124") else str(net.sites.keys()[0])
	var data:Dictionary=net.sites[control_id]
	var center:Vector3=data.center
	var tile: Vector2i=map._tile_for(Vector2(center.x,center.z))
	map.set_process(false)
	net.set_process(false)
	for x in range(-1,2):
		for z in range(-1,2):
			var id:=tile+Vector2i(x,z)
			if not map._loaded.has(id):
				await map._load_tile(id)
	net.refresh(center+Vector3.UP*1.9)
	var active:Dictionary=net.controllers.get(control_id,{})
	_check("at the actual surveyed junction the curbside mast and nonfloating stop bar stream together",
		active.has("visual") and is_instance_valid(active.get("visual"))
		and active.visual.get_parent().get_node_or_null("RochesterVerifiedSignalBars")!=null
		and str(active.visual.name)=="TrafficSignal_%s"%control_id
		and active.visual.get_node("TrafficSignalMasts").get_child_count()==data.stops.size())
	_check("network never creates more than four complete active mast assemblies",
		net.controllers.size()<=Network.MAX_VISUAL and net.controllers.values().all(
			func(e:Dictionary)->bool: return e.visual.find_children("*","Light3D",true,false).is_empty()))
	if active.has("control"):
		var approach:=StringName(data.stops.keys()[0])
		var move:Dictionary=net.movement_at(control_id,approach)
		_check("movement API exposes the same two crowned points as its rendered transverse paint",
			move.get("stop_from")==data.stops[str(approach)][0] and move.get("stop_to")==data.stops[str(approach)][1])
		var old:float=active.control._clock
		net.refresh(center+Vector3(1600,0,0))
		_check("far hardware is unmounted, without leaving global light objects",net.controllers.is_empty())
		await tree.process_frame
		net._elapsed+=3.0
		net.refresh(center)
		var now:Dictionary=net.controllers.get(control_id,{})
		_check("per-junction offset and elapsed time persist even after geometry is evicted",
			now.has("control") and is_equal_approx(now.control._clock,fposmod(old+3.0,now.control._cycle_duration)))
		if OS.get_environment("FQ_CIVIC_CAPTURE")=="1":
			await _capture(shell,map,net,control_id,poles)
	if not tee_id.is_empty():
		await _exercise_tee(shell,map,net,tee_id,poles)
	if not Civic.POSTED_SIGNS.is_empty():
		var record:Array=Civic.POSTED_SIGNS[0]
		var sign_at:=Vector2(record[0],record[1])
		var mark_y:float=map._deck_height(sign_at,float(record[6]),record[4])
		poles._refresh(Vector3(sign_at.x,mark_y,sign_at.y))
		var sign:Node3D=poles._live_signs.get(sign_at)
		_check("numeric sign stays associated with actual verified posted limit, not a game class",
			sign!=null and map._posted_limits.mph_for(str(record[5]))==int(record[3])
			and sign.find_children("*","Label3D",true,false).any(func(l:Label3D)->bool: return l.text==str(record[3])))
	tree.quit(int(_fail>0))


func _exercise_tee(shell:Node,map:Node3D,net:Node,county_id:String,poles:Node3D)->void:
	var entry:Dictionary=net.sites[county_id]
	var center:Vector3=entry.center
	var tile:Vector2i=map._tile_for(Vector2(center.x,center.z))
	for offset in [Vector2i.ZERO,Vector2i(-1,0),Vector2i(1,0),Vector2i(0,-1),Vector2i(0,1)]:
		if not map._loaded.has(tile+offset):
			await map._load_tile(tile+offset)
	net.refresh(center)
	var active:Dictionary=net.controllers.get(county_id,{})
	if not active.has("control"):
		_check("T intersection physical data is active",false)
		return
	var ctrl:Node=active.control
	var stem:Dictionary={}
	var main:Dictionary={}
	for arm:Dictionary in ctrl.approaches.values():
		if str(arm.opposite).is_empty():
			stem=arm
		else:
			main=arm
	if stem.is_empty() or main.is_empty():
		_check("T gives distinct lone-stem and through-road movements",false)
		return
	var bad:Dictionary=ctrl.movement_at(StringName(stem.id),&"through")
	_check("T forbids straight-ahead movement into the missing leg; both real stem turns remain legal",
		bad.permission=="unknown" and not bad.may_enter and stem.legal.size()==2
		and main.legal.size()==2 and main.legal.has(&"through"))
	ctrl.advance(fposmod(ctrl._cycle_duration-ctrl._clock,ctrl._cycle_duration)+float(ctrl._phase_plan[0].duration)+float(ctrl._phase_plan[1].duration)+0.12)
	_check("T all-red holds both approaches between green phases",
		ctrl.movement_at(StringName(main.id),&"through").permission=="stop"
		and ctrl.movement_at(StringName(stem.id),&"left").permission=="stop")
	ctrl.advance(2.0)
	var required_stem:=15.0
	for crossing:Dictionary in ctrl._pedestrians.crossings.values():
		if int(crossing.axis)==int(stem.axis):
			required_stem=maxf(required_stem,Pedestrian.WALK_S+float(crossing.clearance_s)+Pedestrian.LAST_BUFFER_S)
	_check("T longer green serves the paired road; the short side has exactly enough for fitted walking clearance",
		is_equal_approx(float(ctrl._phase_plan[int(main.axis)*3].duration),31.0)
		and is_equal_approx(float(ctrl._phase_plan[int(stem.axis)*3].duration),required_stem))
	if OS.get_environment("FQ_CIVIC_CAPTURE")=="1":
		await _capture(shell,map,net,county_id,poles,stem)


func _capture(shell:Node,map:Node3D,net:Node,county_id:String,poles:Node3D,requested_arm:Dictionary={})->void:
	var data:Dictionary=net.sites[county_id]
	var instance:Dictionary=net.controllers[county_id]
	var arm:Dictionary=requested_arm if not requested_arm.is_empty() else instance.control.approaches.values()[0]
	var stop:Vector3=arm.stop_to.lerp(arm.stop_from,0.5)
	var far:=Vector2(stop.x,stop.z)+Vector2(arm.direction)*15.0
	var eye:=Vector3(far.x,map.elevation_at(far.x,far.y)+2.0,far.y)
	var aim:Vector3=data.center+Vector3.UP*3.05
	var camera:=Camera3D.new()
	shell.add_child(camera)
	camera.global_position=eye
	camera.look_at(aim)
	camera.fov=52.0
	camera.make_current()
	var clock:DayNightCycle=shell.get_node("DayNightCycle")
	clock.set_time_paused(true)
	poles.set_process(false)
	for phase in ["noon","midnight"]:
		clock.skip_to_phase(StringName(phase))
		poles._refresh(eye)
		for i in 10:
			await RenderingServer.frame_post_draw
		var path:=OS.get_environment("FQ_CONTRACT_USER_ROOT").path_join("civic-%s-%s.png"%[county_id,phase])
		_check("capture official signal location at "+phase,get_viewport().get_texture().get_image().save_png(path)==OK)
	if requested_arm.is_empty():
		await _capture_lamp(map,poles,camera,clock,eye)
	camera.queue_free()


func _capture_lamp(map:Node3D,poles:Node3D,camera:Camera3D,clock:DayNightCycle,previous_eye:Vector3)->void:
	var closest:Dictionary={}
	var distance:=INF
	for lamp:Dictionary in poles._fixtures:
		if lamp.has("city_id") and previous_eye.distance_squared_to(lamp.head)<distance:
			closest=lamp
			distance=previous_eye.distance_squared_to(lamp.head)
	if closest.is_empty():
		return
	var base:Vector3=closest.base
	var above:Vector3=closest.head
	var across:Vector3=closest.outward
	var tangent:=across.cross(Vector3.UP)
	var from:=base-across*4.0+tangent*10.0
	camera.global_position=Vector3(from.x,map.elevation_at(from.x,from.z)+1.75,from.z)
	camera.look_at(base-across*3.0+Vector3.UP*3.0)
	clock.skip_to_phase(&"midnight")
	poles._refresh(camera.global_position)
	for i in 10:
		await RenderingServer.frame_post_draw
	var actually_lit:bool=poles._spots.any(func(l:SpotLight3D)->bool:
		return l.visible and l.position.distance_squared_to(above)<0.01)
	_check("nearest City fixture is driven by the existing three-spot pool at midnight",actually_lit)
	var path:=OS.get_environment("FQ_CONTRACT_USER_ROOT")
	var lit:=get_viewport().get_texture().get_image()
	_check("capture confirmed City lamp throw with its nearby road furniture",
		lit.save_png(path.path_join("civic-lamp-%s-night.png"%closest.city_id))==OK)
	poles._disable_spots()
	for i in 5:
		await RenderingServer.frame_post_draw
	var dark:=get_viewport().get_texture().get_image()
	var differences:=0
	for x in range(0,lit.get_width(),4):
		for y in range(lit.get_height()/2,lit.get_height(),4):
			if lit.get_pixel(x,y).get_luminance()-dark.get_pixel(x,y).get_luminance()>0.036:
				differences+=1
	print("FQ_CIVIC direct_light_changed_sampled_ground_pixels=",differences)
	_check("fixture illumination changes pavement pixels, not only the emissive lens",differences>100)
	dark.save_png(path.path_join("civic-lamp-%s-no-pool.png"%closest.city_id))
