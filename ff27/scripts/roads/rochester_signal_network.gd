## Official-location cohort for the reusable fixed-cycle controller.
## Only grade-zero three- or four-port compiled mouths are accepted. No new junction
## topology is inferred; pass/fail is relative to the final production roads.
extends Node

const SignalController := preload("res://ff27/scripts/roads/rochester_traffic_signals.gd")
const Catalog := preload("res://ff27/scripts/roads/rochester_signal_catalog.gd")
const Markings := preload("res://ff27/scripts/roads/rochester_turn_markings.gd")
const Layout := preload("res://ff27/scripts/roads/rochester_surface_kit.gd")
const GIS := "res://ff27/data/rochester/rochester.gis.gz"
const STOP_M := Markings.WEST_MAIN_BAR_M
const MAX_VISUAL := 4
const DISTANCE_M := 235.0
const STEP_S := 0.15

var sites_by_tile: Dictionary = {}
var sites: Dictionary = {}
var loaded: Dictionary = {}
var controllers: Dictionary = {}
var _elapsed := 0.0
var _refresh_time := STEP_S
var _paint: ShaderMaterial
var valid_catalog := false


func configure(net: RefCounted,deck_at: Callable,sample_sections: Callable,
		yield_for_boot: Callable = Callable()) -> void:
	sites_by_tile.clear()
	sites.clear()
	valid_catalog=FileAccess.get_sha256(GIS)==Catalog.PACK_SHA256
	set_process(valid_catalog)
	if not valid_catalog:
		return
	var expected: Dictionary={}
	for record: Dictionary in Catalog.SIGNALS:
		var p:=Vector2(record.world[0],record.world[1])
		expected[_point_id(p)]=record
	for key: String in net.by_tile:
		for patch: Dictionary in net.by_tile[key]:
			var center: Vector3=patch.center
			var p:=Vector2(center.x,center.z)
			var match_: Dictionary=expected.get(_point_id(p),{})
			if match_.is_empty() or int(patch.ports)!=match_.axes.size():
				continue
			if yield_for_boot.is_valid():
				await yield_for_boot.call()
			var result:=_candidate(match_,patch,p,sample_sections)
			if result.is_empty():
				continue
			var id: String=match_.county_id
			var ctl:=SignalController.new()
			ctl.configure(result.rows,result.cuts,deck_at,result.plan,false)
			if ctl.approaches.size()!=match_.axes.size():
				ctl.free()
				continue
			ctl.free()
			result.tile=key
			result.center=center
			result.deck_at=deck_at
			var list: Array=sites_by_tile.get_or_add(key,[])
			list.append(id)
			sites[id]=result


func _candidate(record: Dictionary,patch: Dictionary,center: Vector2,sample_sections: Callable)->Dictionary:
	var corners: Array=patch.corners
	var rows: Array=[]
	var cuts: Dictionary={}
	var draw:=PackedVector3Array()
	var stops: Dictionary={}
	for i in corners.size():
		var after: Dictionary=corners[i]
		var before: Dictionary=corners[posmod(i-1,corners.size())]
		var row: Array=after.start_row
		if (row!=before.end_row or not record.axes.has(str(row[9]))
				or absf(float(row[4]))>0.001 or absf(float(row[5]))>0.001
				or stops.has(str(row[9])) or not str(row[8]).is_empty()):
			return {}
		var right:Vector3=after.edge[0]
		var left:Vector3=before.edge[-1]
		var middle:=(right+left)*0.5
		var out:=Vector2(after.start_out.y,-after.start_out.x)
		var at_a:=Vector2(row[0],row[1]).direction_to(Vector2(row[2],row[3])).dot(out)>0.0
		var sections: Array=sample_sections.call(row,{})
		if sections.size()<2:
			return {}
		var arm: Dictionary=Markings._approach(sections,at_a)
		if float(arm.length)<STOP_M+0.4:
			return {}
		var frame: Dictionary=Markings._frame_at(arm,STOP_M)
		var lanes: Array=Layout.inbound_lane_spans(row,at_a,float(frame.width))
		# Actual lane paint follows crown/grade facets, just like the local pilot.
		# A touching cul-de-sac/driveway or ambiguous road never gets an overlay.
		if lanes.is_empty() or lanes.size()>2:
			return {}
		for lane: int in lanes.size():
			var span: Vector2=lanes[lane]
			var lo:=span.x if lane>0 else lerpf(span.x,span.y,0.045)
			var hi:=span.y if lane+1<lanes.size() else lerpf(span.y,span.x,0.045)
			var half:=Markings.BAR_DEPTH_M*0.5
			var box:=PackedVector2Array([Vector2(lo,STOP_M-half),Vector2(hi,STOP_M-half),
				Vector2(hi,STOP_M+half),Vector2(lo,STOP_M+half)])
			if not Markings._stamp(draw,arm,box):
				return {}
		var hi_lane: Vector2=lanes[-1]
		var lo_lane: Vector2=lanes[0]
		stops[str(row[9])]=[Markings._point_at(arm,Vector2(lo_lane.x,STOP_M)),
			Markings._point_at(arm,Vector2(hi_lane.y,STOP_M))]
		cuts[i]={"source_id":str(row[9]),"from_center":at_a,"point":Vector2(middle.x,middle.z),"left":left,"right":right}
		rows.append(row)
	var phases: Array=SignalController.PHASES.duplicate(true)
	if cuts.size()==3:
		var counts:=[0,0]
		for axis: int in record.axes.values():
			counts[axis]+=1
		for axis in 2:
			phases[axis*3].duration=31.0 if counts[axis]==2 else 15.0
	# Stagger neighboring signals deterministically; phase durations are authored,
	# not inferred from any agency system configuration.
	var plan:={"id":"mc_%s"%record.county_id,"center":center,"stop_bar_m":STOP_M,
		"visual_name":"TrafficSignal_%s"%record.county_id,"approach_axes":record.axes,"phases":phases}
	return {"rows":rows,"cuts":{"cuts":cuts},"plan":plan,"faces":draw,"stops":stops,
		"phase_offset":fposmod(float(int(record.county_id)*13),SignalController.CYCLE_S),
		"streets":record.streets}


func mount_tile(root:Node3D,tile:Vector2i,origin:Vector2,sampler:Callable)->void:
	var key:="%d,%d"%[tile.x,tile.y]
	var in_tile: Array=sites_by_tile.get(key,[])
	if in_tile.is_empty():
		return
	var st:=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var shift:=Vector3(origin.x,0.0,origin.y)
	for id: String in in_tile:
		var entry: Dictionary=sites[id]
		var faces: PackedVector3Array=entry.faces
		for i in range(0,faces.size(),3):
			var normal:=-(faces[i+1]-faces[i]).cross(faces[i+2]-faces[i]).normalized()
			for point: Vector3 in [faces[i],faces[i+1],faces[i+2]]:
				st.set_normal(normal)
				st.add_vertex(point-shift)
		# Callable alone is not an owning reference to the tile's RefCounted
		# shore sampler. Keep it alive exactly as long as its loaded tile.
		loaded[id]={"root":weakref(root),"origin":origin,"sample":sampler,
			"sampler_owner":sampler.get_object()}
	if _paint==null:
		_paint=ShaderMaterial.new()
		_paint.shader=Markings.Finish
		_paint.set_shader_parameter("aggregate",Layout.Aggregate)
	st.index()
	var strips:=MeshInstance3D.new()
	strips.name="RochesterVerifiedSignalBars"
	strips.mesh=st.commit()
	strips.material_override=_paint
	strips.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	strips.set_meta("count",in_tile.size())
	root.add_child(strips)
	_refresh_time=STEP_S


func _process(delta:float)->void:
	_elapsed+=delta
	_refresh_time+=delta
	if _refresh_time<STEP_S:
		return
	_refresh_time=0.0
	var camera:=get_viewport().get_camera_3d()
	if is_instance_valid(camera):
		refresh(camera.global_position)


func refresh(eye:Vector3)->void:
	var by_distance: Array=[]
	for id: String in loaded.keys():
		var root_node: Node3D=loaded[id].root.get_ref() as Node3D
		if not is_instance_valid(root_node):
			loaded.erase(id)
			continue
		if not root_node.is_inside_tree():
			continue
		var d:=eye.distance_squared_to(sites[id].center)
		if d<=DISTANCE_M*DISTANCE_M:
			by_distance.append({"id":id,"d":d*(0.82 if controllers.has(id) else 1.0)})
	by_distance.sort_custom(func(a:Dictionary,b:Dictionary)->bool:
		return a.d<b.d if a.d!=b.d else a.id<b.id)
	var desired: Dictionary={}
	for i in mini(MAX_VISUAL,by_distance.size()):
		desired[by_distance[i].id]=true
	for id: String in controllers.keys():
		var instance: Dictionary=controllers[id]
		if not desired.has(id) or not is_instance_valid(instance.visual) or not is_instance_valid(instance.control):
			if is_instance_valid(instance.visual):
				instance.visual.hide()
				instance.visual.queue_free()
			if is_instance_valid(instance.control):
				instance.control.queue_free()
			controllers.erase(id)
		else:
			instance.control.advance(_elapsed-float(instance.synced))
			instance.synced=_elapsed
	for id: String in desired:
		if not controllers.has(id):
			_spawn(id)


func _spawn(id:String)->void:
	var state: Dictionary=sites[id]
	var container: Dictionary=loaded[id]
	var root_node: Node3D=container.root.get_ref() as Node3D
	if not is_instance_valid(root_node) or not (container.sample as Callable).is_valid():
		return
	var control:=SignalController.new()
	control.configure(state.rows,state.cuts,state.deck_at,state.plan)
	root_node.add_child(control)
	control.set_process(false)
	control.advance(_elapsed+float(state.phase_offset))
	for key: String in state.stops:
		control.approaches[key].stop_from=state.stops[key][0]
		control.approaches[key].stop_to=state.stops[key][1]
	control.mount_visuals(root_node,container.origin,container.sample)
	controllers[id]={"control":control,"visual":root_node.get_node_or_null(state.plan.visual_name),"synced":_elapsed}


func movement_at(county_id:String,source_approach_id:StringName,turn:StringName=&"through")->Dictionary:
	if not controllers.has(county_id):
		return {"permission":"unknown","may_enter":false}
	var item: Dictionary=controllers[county_id]
	if not is_instance_valid(item.control):
		return {"permission":"unknown","may_enter":false}
	return item.control.movement_at(source_approach_id,turn)


func _point_id(p:Vector2)->Vector2i:
	return Vector2i(roundi(p.x*100.0),roundi(p.y*100.0))
