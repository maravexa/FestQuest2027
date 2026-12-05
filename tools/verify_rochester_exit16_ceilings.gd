## Native physics contract for the exact inventory-backed bridges over Exit 16.
## Enters from the real menu and asks the real sedan/motorcycle hull to sweep.
extends "res://tools/verify_festquest_rochester.gd"

const CROSSINGS := [
	{"street":"Alexander Street","bin":"1048760","at":Vector2(943.24,747.89),"span_axis":Vector2(.876,-.482),"min_samples":25},
	{"street":"Averill Avenue","bin":"1048770","at":Vector2(1016.40,882.12),"span_axis":Vector2(.890,-.456),"min_samples":18},
]
# Two independent apertures of the same structure: lower mainline and ramp.
# Fixed class-17 centres anchor the expected absolute height in this fixture.
const WALKWAY_CROSSINGS := [
	{"street":"Walkway","label":"BIN 1077500 over I-490","bin":"1077500","at":Vector2(741.38,449.47),
		"span_axis":Vector2(.918,-.398),"survey_y":160.475,"stretch":Vector2i(-6,8),"lateral":[-.58,0.0,.58],"min_samples":12},
	{"street":"Walkway","label":"BIN 1077500 over the exit ramp","bin":"1077500","at":Vector2(766.28,413.64),
		"span_axis":Vector2(-.103,-.995),"survey_y":162.715,"stretch":Vector2i(-6,6),"lateral":[-.58,0.0,.58],"min_samples":12},
]
const ROAD := &"rochester_road_surface"
const CEILING := &"rochester_bridge_ceiling"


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
	var deadline := Time.get_ticks_msec()+130000
	while router.current_map_id!=&"fq_rochester" or router._transitioning or shell.get_node("OverworldController")._booting:
		if Time.get_ticks_msec()>deadline:
			_check("actual menu reaches the Rochester streaming map",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map:Node3D=MapContext.instance.active_map
	var player:CharacterBody3D=MapContext.instance.player
	# Isolate road contact from pedestrians while the real, streamed geometry
	# and both parked production vehicle hulls remain unchanged.
	player.set_physics_process(false)
	var world:=map.get_world_3d().direct_space_state
	var own:Array[RID]=[player.get_rid()]
	for cross:Dictionary in CROSSINGS+WALKWAY_CROSSINGS:
		var center:Vector2=cross.at
		var elevation:float=float(cross.get("survey_y",map._deck_height(center,1.0,cross.street)))
		player.global_position=Vector3(center.x,elevation+1.1,center.y)
		var road_span:Vector2=Vector2(cross.span_axis).normalized()
		var normal:=Vector2(-road_span.y,road_span.x)
		var street:String=cross.street
		var label:String=String(cross.get("label",street))
		var stretch:Vector2i=cross.get("stretch",Vector2i(-16,23))
		var lateral_steps:Array=cross.get("lateral",[-2.4,0.0,2.4])
		# Averill crosses the 1024 m X seam; readiness of the player's
		# cell alone does not prove both independently published halves.
		var sought:Dictionary={}
		for at:int in range(stretch.x-1,stretch.y+1):
			for side:float in lateral_steps:
				var q:=center+road_span*float(at)+normal*side
				sought[map._tile_for(q)]=true
		deadline=Time.get_ticks_msec()+55000
		while not sought.keys().all(func(c:Vector2i)->bool:return map._loaded.has(c)) and Time.get_ticks_msec()<deadline:
			await tree.process_frame
		await tree.physics_frame
		await tree.physics_frame
		if not sought.keys().all(func(c:Vector2i)->bool:return map._loaded.has(c)):
			_check("all overlapping bridge tiles streamed at "+label,false)
			continue
		var decks:=0
		var ceilings:=0
		var false_floor:=0
		var misses:=PackedStringArray()
		var sample:Dictionary={}
		var sample_score:=-INF
		var max_lower:=-INF
		var min_clearance:=INF
		for section in range(stretch.x,stretch.y):
			for lateral:float in lateral_steps:
				var p:=center+float(section)*road_span+lateral*normal
				var up_y:float=float(cross.get("survey_y",map._deck_height(p,1.0,street)))
				var upper:=_ray(world,p,up_y+.70,up_y-.55,own)
				var lower:=_ray(world,p,up_y-2.0,up_y-9.2,own)
				if not _group(upper,ROAD) or not _group(lower,ROAD):
					continue
				var floor_y:float=lower.position.y
				var top_y:float=upper.position.y
				if top_y-floor_y<4.9:
					continue # closely stacked joins are not evidence of a bridge aperture.
				decks+=1
				var roof:=_ray(world,p,floor_y+.65,top_y-.012,own)
				if not _group(roof,CEILING) or Vector3(roof.get("normal",Vector3.ZERO)).y>-.75:
					misses.append(str(p))
					continue
				ceilings+=1
				var clearance:float=roof.position.y-floor_y
				min_clearance=minf(min_clearance,clearance)
				max_lower=maxf(max_lower,floor_y)
				var floor_from_above:=_ray(world,p,top_y-.04,floor_y-.30,own)
				if not _group(floor_from_above,ROAD) or absf(floor_y-float(floor_from_above.position.y))>.015:
					false_floor+=1
				var score:float=clearance-absf(lateral)*.48-absf(float(section)-6.0)*.035
				if score>sample_score:
					sample_score=score
					sample={"at":p,"floor":floor_y,"roof":roof.position.y,"top":top_y}
		print("FQ_EXIT16_SOLID ",cross.bin," ",label,": two-level samples=",decks," ceilings=",ceilings,
			" false_floors=",false_floor," min_clearance=",min_clearance," max_lower=",max_lower,
			" misses=",misses," sweep_control=",sample)
		_check(label+" retains both roads (upper street and lower highway)",decks>=int(cross.min_samples))
		_check(label+" blocks entry from below across the sampled bridge travel envelope",
			ceilings==decks and ceilings>0 and min_clearance>=4.80)
		_check(label+" soffit never becomes an extra driveable floor",false_floor==0)
		if sample.is_empty():
			continue
		for name_:String in ["Sedan","Motorcycle"]:
			var vehicle:=map.get_node(name_) as CharacterBody3D
			var p:Vector2=sample.at
			var basis_:Basis=Basis.looking_at(Vector3(normal.x,0,normal.y))
			var from:=Vector3(p.x,float(sample.floor)+.38,p.y)
			var motion:=Vector3.UP*8.0+Vector3(normal.x,0,normal.y)*.38
			# Same body, mask and engine sweep as normal motion, with a large
			# upward interval to exercise tunneling rather than just a ray.
			var hit:=KinematicCollision3D.new()
			var blocked:=vehicle.test_move(Transform3D(basis_,from),motion,hit)
			var contact:=hit.get_collider() as Node if blocked else null
			var reached:=from.y+hit.get_travel().y
			_check("%s %s swept hull does not tunnel above the roof (stop %.3fm)"%[label,name_,reached],
				contact!=null and contact.is_in_group(CEILING) and reached<float(sample.roof)-.13 and hit.get_normal().y<-.75)
			var flat_hit:=KinematicCollision3D.new()
			var obstructed:=vehicle.test_move(Transform3D(basis_,from),Vector3(normal.x,0,normal.y)*2.0,flat_hit)
			var flat_contact:=flat_hit.get_collider() as Node if obstructed else null
			_check("%s %s can still move along the lower deck"%[label,name_],
				not obstructed or (flat_contact!=null and not flat_contact.is_in_group(CEILING)))
			if vehicle.has_method("_road_recovery_probe"):
				var tire_offset:=Vector3.UP*.19
				var lower_pose:=Transform3D(basis_,Vector3(p.x,float(sample.floor),p.y)+tire_offset)
				var upper_pose:=Transform3D(basis_,Vector3(p.x,float(sample.top),p.y)+tire_offset)
				_check("%s %s does not treat a properly seated lower deck as buried"%[label,name_],
					vehicle.call("_road_recovery_probe",lower_pose)==0 and vehicle.call("_road_recovery_probe",upper_pose)==0)
	tree.quit(0 if _fail==0 else 1)


func _ray(world:PhysicsDirectSpaceState3D,p:Vector2,from_y:float,to_y:float,exclude:Array[RID])->Dictionary:
	var params:=PhysicsRayQueryParameters3D.create(Vector3(p.x,from_y,p.y),Vector3(p.x,to_y,p.y),1,exclude)
	params.hit_back_faces=false
	return world.intersect_ray(params)


func _group(hit:Dictionary,key:StringName)->bool:
	var node:=hit.get("collider") as Node
	return node!=null and node.is_in_group(key)
