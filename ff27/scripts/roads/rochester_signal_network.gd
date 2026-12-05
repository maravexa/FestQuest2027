## Official-location cohort for the reusable fixed-cycle controller.
## Only grade-zero compiled mouths are accepted. A divided site can have an
## additional physical exit, never an additional inbound permission or stop line.
## No junction topology is inferred; pass/fail is relative to production roads.
extends Node

const CivicRecords:=preload("res://ff27/data/rochester/rochester_active_transportation_records.gd")
const Bicycle:=preload("res://ff27/scripts/roads/rochester_bicycle_markings.gd")
const Pedestrian := preload("res://ff27/scripts/roads/rochester_pedestrian_signals.gd")
const Ramps := preload("res://ff27/scripts/roads/rochester_curb_ramps.gd")
const Sidewalks := preload("res://ff27/scripts/roads/rochester_sidewalk_corners.gd")
const SignalController := preload("res://ff27/scripts/roads/rochester_traffic_signals.gd")
const Catalog := preload("res://ff27/scripts/roads/rochester_signal_catalog.gd")
const Clearance := preload("res://ff27/scripts/roads/rochester_fixture_clearance.gd")
const Stops := preload("res://ff27/scripts/roads/rochester_stop_signs.gd")
const Markings := preload("res://ff27/scripts/roads/rochester_turn_markings.gd")
const Layout := preload("res://ff27/scripts/roads/rochester_surface_kit.gd")
const GIS := "res://ff27/data/rochester/rochester.gis.gz"
const STOP_M := Markings.WEST_MAIN_BAR_M
const MAX_VISUAL := 4
const DISTANCE_M := 235.0
const STEP_S := 0.15

var sites_by_tile: Dictionary = {}
# Exact source arm and endpoint, mapping to the source-negative and -positive
# curb center stations in painted approach coordinates (metres from the mouth).
var curb_crossings: Dictionary = {}
var sites: Dictionary = {}
var loaded: Dictionary = {}
var controllers: Dictionary = {}
var _routing_controls: Dictionary = {}
var _pending_stop_tiles: Dictionary={}
var _signals_by_source: Dictionary = {}
var _broken_masts: Dictionary = {}
var _elapsed := 0.0
var _refresh_time := STEP_S
var _paint: ShaderMaterial
var valid_catalog := false
var bicycle:=Bicycle.new()
var stop_signs:=Stops.new()
## Only production's streamed Rochester scene owns physical parcel geometry.
## A reusable plan/test controller can run without a scenery residency map.
var fixture_map:Node3D


func configure(net: RefCounted,deck_at: Callable,sample_sections: Callable,
		yield_for_boot: Callable = Callable(), roads_by_tile:Dictionary={},custom_patch:Dictionary={},
		prepared_bicycle: RefCounted = null, prepared_layouts: Variant = null) -> void:
	stop_signs.configure(deck_at)
	sites_by_tile.clear()
	curb_crossings.clear()
	sites.clear()
	for state: Dictionary in _routing_controls.values():
		state.control.queue_free()
	_routing_controls.clear()
	_signals_by_source.clear()
	_broken_masts.clear()
	_pending_stop_tiles.clear()
	valid_catalog=FileAccess.get_sha256(GIS)==Catalog.PACK_SHA256
	set_process(valid_catalog)
	if not valid_catalog:
		return
	var candidates: Array=_candidate_inputs(net) if prepared_layouts==null else prepared_layouts
	for item: Dictionary in candidates:
		var key:String=item.tile
		var center:Vector3=item.center
		var match_:Dictionary=item.record
		if yield_for_boot.is_valid():
			await yield_for_boot.call()
		var result:Dictionary=item.layout if item.has("layout") else _candidate(
			match_,item.patch,Vector2(center.x,center.z),sample_sections,net)
		if result.is_empty():
			continue
		var id: String=match_.county_id
		var ctl:=SignalController.new()
		ctl.configure(result.rows,result.cuts,deck_at,result.plan,false)
		if ctl.approaches.size()!=match_.axes.size():
			ctl.free()
			continue
		ctl.track_mast_damage(_broken_masts.get_or_add(id,{}))
		# Keep the validated phase authority independently of its streamed
		# lamps. Far vehicles otherwise drive through a red just beyond LOD.
		add_child(ctl)
		ctl.set_process(false)
		ctl.advance(_elapsed+float(result.phase_offset))
		_routing_controls[id]={"control":ctl,"synced":_elapsed}
		for source: String in result.stops:
			ctl.approaches[source].stop_from=result.stops[source][0]
			ctl.approaches[source].stop_to=result.stops[source][1]
			var ids: Array=_signals_by_source.get_or_add(source,[])
			ids.append(id)
		result.tile=key
		result.center=center
		result.deck_at=deck_at
		var list: Array=sites_by_tile.get_or_add(key,[])
		list.append(id)
		sites[id]=result
		# Paint stops before a compiled zebra. Store the setback on the
		# exact production port; no global suppression or geometry change.
		for crossing:Dictionary in result.plan.crossings:
			for i:int in result.cuts.cuts:
				var cut:Dictionary=result.cuts.cuts[i]
				if cut.source_id!=crossing.source_id:
					continue
				var row:Array=result.rows[i]
				var row_crossings:Dictionary=curb_crossings.get_or_add(row,{})
				row_crossings[bool(cut.from_center)]=crossing.centers
				var ends:Dictionary=net.endpoints.get(row,{})
				var port:Dictionary=ends.get(bool(cut.from_center),{})
				if not port.is_empty():
					port.active_transportation_paint_buffer_m=float(crossing.far_station_m)+0.36
				break
	if prepared_bicycle!=null:
		bicycle=prepared_bicycle
	else:
		await bicycle.prepare(roads_by_tile,sample_sections,yield_for_boot,custom_patch)


## This is a pure compilation of surveyed ports and paint. BootData calls it
## on its exclusive worker; controller validation, nodes and paint buffers
## are still installed by configure on the scene thread.
static func prepare_layouts(net:RefCounted,sample_sections:Callable,source_sha:String) -> Array[Dictionary]:
	var output:Array[Dictionary]=[]
	if source_sha!=Catalog.PACK_SHA256:
		return output
	for item:Dictionary in _candidate_inputs(net):
		var center:Vector3=item.center
		var layout:=_candidate(item.record,item.patch,Vector2(center.x,center.z),sample_sections,net)
		if not layout.is_empty():
			output.append({"tile":item.tile,"center":center,"record":item.record,"layout":layout})
	return output


static func _candidate_inputs(net:RefCounted) -> Array[Dictionary]:
	var expected:Dictionary={}
	for record:Dictionary in Catalog.SIGNALS:
		expected[_point_id(Vector2(record.world[0],record.world[1]))]=record
	var matches:Array[Dictionary]=[]
	for key:String in net.by_tile:
		for patch:Dictionary in net.by_tile[key]:
			var center:Vector3=patch.center
			var record:Dictionary=expected.get(_point_id(Vector2(center.x,center.z)),{})
			if not record.is_empty() and int(patch.ports)==record.axes.size()+record.get("exit_only",{}).size():
				matches.append({"tile":key,"center":center,"record":record,"patch":patch})
	return matches


static func _flow(row:Array,at_a:bool)->String:
	match str(row[8]):
		"FT": return "out" if at_a else "in"
		"TF": return "in" if at_a else "out"
		"": return "both"
	return "unknown"


## A divided approach can need its stop bar just past the short source
## segment that owns the mouth. Extend along its actual sampled triangles,
## never estimated centerline geometry and never across another junction.
static func _source_arm(net:RefCounted,first:Array,at_a:bool,first_sections:Array,
		sample_sections:Callable,min_length:float)->Dictionary:
	var oriented: Array=first_sections.duplicate()
	if not at_a:
		oriented.reverse()
	var row:Array=first
	for _step in range(8):
		var arm:=Markings._approach(oriented,true)
		arm.reversed=not at_a
		if float(arm.length)>=min_length:
			return arm
		var port:Dictionary=net._net.port(row,not at_a)
		if port.kind!="through":
			return {}
		var next:Dictionary={}
		for leg:Dictionary in port.legs:
			if leg.row==row:
				continue
			if not next.is_empty():
				return {}
			next=leg
		if next.is_empty() or bool(next.start)!=at_a or str(next.id)!=str(first[9]) or next.row[8]!=first[8] \
				or next.row[4]!=0.0 or next.row[5]!=0.0:
			return {}
		row=next.row
		var successor:Array=sample_sections.call(row,{})
		if successor.size()<2:
			return {}
		if not at_a:
			successor.reverse()
		for key:String in ["mid","left","right"]:
			if Vector3(oriented[-1][key]).distance_to(Vector3(successor[0][key]))>0.012:
				return {}
		oriented.append_array(successor.slice(1))
	return {}


static func _candidate(record: Dictionary,patch: Dictionary,center: Vector2,sample_sections: Callable,net:RefCounted)->Dictionary:
	var corners: Array=patch.corners
	var expected_exits:Dictionary=record.get("exit_only",{})
	var exits:Dictionary={}
	var split:=not expected_exits.is_empty()
	if split and (expected_exits.size()!=1 or record.axes.size()!=4):
		return {}
	var rows: Array=[]
	var cuts: Dictionary={}
	var draw:=PackedVector3Array()
	var stops: Dictionary={}
	var crossings: Array[Dictionary]=[]
	var matched_walks: Array[bool]=[]
	for arc: Dictionary in corners:
		matched_walks.append(Layout.eligible_walk(arc.start_row) and Layout.eligible_walk(arc.end_row) \
			and not Sidewalks.sections(arc).is_empty())
	for i in corners.size():
		var after: Dictionary=corners[i]
		var before: Dictionary=corners[posmod(i-1,corners.size())]
		var row: Array=after.start_row
		var source:=str(row[9])
		if (row!=before.end_row or absf(float(row[4]))>0.001 or absf(float(row[5]))>0.001
				or stops.has(source) or exits.has(source)):
			return {}
		var right:Vector3=after.edge[0]
		var left:Vector3=before.edge[-1]
		var middle:=(right+left)*0.5
		var out:=Vector2(after.start_out.y,-after.start_out.x)
		var at_a:=Vector2(row[0],row[1]).direction_to(Vector2(row[2],row[3])).dot(out)>0.0
		var flow:=_flow(row,at_a)
		if expected_exits.has(source):
			if flow!="out" or not record.axes.has(str(expected_exits[source])):
				return {}
			exits[source]={"pair":str(expected_exits[source]),"port":Vector2(middle.x,middle.z),
				"direction":out,"width":right.distance_to(left)*0.5}
			continue
		if not record.axes.has(source) or (flow!="both" and (not split or flow!="in" or source not in expected_exits.values())):
			return {}
		var sections: Array=sample_sections.call(row,{})
		if sections.size()<2:
			return {}
		var first_arm:Dictionary=Markings._approach(sections,at_a)
		var arm:Dictionary=first_arm
		if split and float(arm.length)<STOP_M+0.4:
			arm=_source_arm(net,row,at_a,sections,sample_sections,STOP_M+0.4)
		if arm.is_empty() or float(arm.length)<STOP_M+0.4:
			return {}
		var frame: Dictionary=Markings._frame_at(arm,STOP_M)
		var lanes: Array=Layout.inbound_lane_spans(row,at_a,float(frame.width))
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
		var cut:Dictionary={"source_id":source,"from_center":at_a,"point":Vector2(middle.x,middle.z),"left":left,"right":right}
		if split:
			cut.aim=frame.out
			cut.sampled_length=arm.length
			cut.signal_stop=stops[source]
		cuts[rows.size()]=cut
		rows.append(row)
		# A split crossing to a median needs its own paired path and clearance.
		# Do not draw a half crossing onto an unverified island. For the ordinary
		# legs keep paint/ramp binding on the exact mouth row, not its successor.
		if flow=="both" and float(first_arm.length)>=Pedestrian.END_M+0.1 \
				and matched_walks[i] and matched_walks[posmod(i-1,corners.size())]:
			var evidence:Array=CivicRecords.CROSSWALKS.get("%s@%s"%[record.county_id,row[9]],[])
			var crossing:=Pedestrian.stamp(draw,arm,str(row[9]),"city_existing_crosswalk_location" if not evidence.is_empty() else Pedestrian.PROVENANCE)
			if not crossing.is_empty() and not evidence.is_empty():
				crossing.city_fid=int(evidence[0])
			if not crossing.is_empty():
				crossings.append(crossing)
	if split:
		if exits.size()!=expected_exits.size():
			return {}
		for exit:Dictionary in exits.values():
			var paired:Dictionary={}
			var opposite:Dictionary={}
			var pair_axis:int=record.axes[exit.pair]
			for cut:Dictionary in cuts.values():
				if cut.source_id==exit.pair:
					paired=cut
				elif record.axes[cut.source_id]==pair_axis:
					opposite=cut
			if paired.is_empty() or opposite.is_empty() or Vector2(exit.direction).dot(paired.aim)<0.70 \
					or Vector2(exit.direction).dot(opposite.aim)>-0.80:
				return {}
			opposite.receiving={"port":exit.port,"direction":exit.direction,"width":exit.width}
	var phases: Array=SignalController.PHASES.duplicate(true)
	if cuts.size()==3:
		var counts:=[0,0]
		for axis: int in record.axes.values():
			counts[axis]+=1
		for axis in 2:
			phases[axis*3].duration=31.0 if counts[axis]==2 else 15.0
	for crossing: Dictionary in crossings:
		var serving_axis:=1-int(record.axes[crossing.source_id])
		for phase: Dictionary in phases:
			if phase.lamp=="green" and phase.axis==serving_axis:
				var needed:float=Pedestrian.WALK_S+ceilf(float(crossing.distance_m)/Pedestrian.CLEAR_SPEED)+Pedestrian.LAST_BUFFER_S
				phase.duration=maxf(float(phase.duration),needed)
	# Stagger neighboring signals deterministically; phase durations are authored,
	# not inferred from any agency system configuration.
	var plan:={"id":"mc_%s"%record.county_id,"center":center,"stop_bar_m":STOP_M,
		"visual_name":"TrafficSignal_%s"%record.county_id,"approach_axes":record.axes,"phases":phases,"crossings":crossings}
	return {"rows":rows,"cuts":{"cuts":cuts},"plan":plan,"faces":draw,"stops":stops,
		"phase_offset":fposmod(float(int(record.county_id)*13),SignalController.CYCLE_S),
		"streets":record.streets}


func mount_tile(root:Node3D,tile:Vector2i,origin:Vector2,sampler:Callable)->void:
	if not is_instance_valid(fixture_map) or stop_signs.tile_guard_ready(tile,
			func(base:Vector3)->bool: return Clearance.ready(fixture_map,base,root)):
		_mount_stop_tile(root,tile,origin,sampler)
	else:
		_pending_stop_tiles[tile]={"root":weakref(root),"origin":origin,
			"sample":sampler,"sampler_owner":sampler.get_object()}
	var key:="%d,%d"%[tile.x,tile.y]
	var in_tile: Array=sites_by_tile.get(key,[])
	if _paint==null:
		_paint=ShaderMaterial.new()
		_paint.shader=Markings.Finish
		_paint.set_shader_parameter("aggregate",Layout.Aggregate)
	bicycle.mount(root,key,origin,_paint)
	if in_tile.is_empty():
		return
	var st:=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var shift:=Vector3(origin.x,0.0,origin.y)
	var crossings:=0
	for id: String in in_tile:
		var entry: Dictionary=sites[id]
		var faces: PackedVector3Array=entry.faces
		crossings+=entry.plan.crossings.size()
		for i in range(0,faces.size(),3):
			var normal:=-(faces[i+1]-faces[i]).cross(faces[i+2]-faces[i]).normalized()
			for point: Vector3 in [faces[i],faces[i+1],faces[i+2]]:
				st.set_normal(normal)
				st.add_vertex(point-shift)
		# Callable alone is not an owning reference to the tile's RefCounted
		# shore sampler. Keep it alive exactly as long as its loaded tile.
		loaded[id]={"root":weakref(root),"origin":origin,"sample":sampler,
			"sampler_owner":sampler.get_object()}
	st.index()
	var strips:=MeshInstance3D.new()
	strips.name="RochesterVerifiedSignalBars"
	strips.mesh=st.commit()
	strips.material_override=_paint
	strips.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	strips.set_meta("count",in_tile.size())
	strips.set_meta("crossings",crossings)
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


func _guard(root:Node3D,sampler:Callable)->Callable:
	if not is_instance_valid(fixture_map):
		return Callable()
	return func(base:Vector3,out:Vector2,rad:float)->Vector3:
		return Clearance.fit(fixture_map,base,out,rad,sampler,root)


func _mount_stop_tile(root:Node3D,tile:Vector2i,origin:Vector2,sampler:Callable)->void:
	stop_signs.mount_tile(root,tile,origin,sampler,_guard(root,sampler))


func _foot_stamp(base:Vector3)->String:
	return Clearance.neighborhood_stamp(fixture_map,base,23.0) if is_instance_valid(fixture_map) else ""


func _refresh_stop_tiles()->void:
	var mounted:=0
	for tile:Vector2i in _pending_stop_tiles.keys():
		var job:Dictionary=_pending_stop_tiles[tile]
		var root:Node3D=job.root.get_ref()
		if not is_instance_valid(root) or root.is_queued_for_deletion():
			_pending_stop_tiles.erase(tile)
			continue
		if mounted>=2 or not root.is_inside_tree() or not stop_signs.tile_guard_ready(tile,
				func(base:Vector3)->bool: return Clearance.ready(fixture_map,base,root)):
			continue
		_mount_stop_tile(root,tile,job.origin,job.sample)
		_pending_stop_tiles.erase(tile)
		mounted+=1


func refresh(eye:Vector3)->void:
	_refresh_stop_tiles()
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
	var retiring:Dictionary={}
	for i in mini(MAX_VISUAL,by_distance.size()):
		desired[by_distance[i].id]=true
	for id: String in controllers.keys():
		var instance: Dictionary=controllers[id]
		if not desired.has(id) or not is_instance_valid(instance.visual) or not is_instance_valid(instance.control) \
				or instance.get("foot_stamp","")!=_foot_stamp(sites[id].center):
			if is_instance_valid(instance.visual):
				instance.visual.hide()
				instance.visual.queue_free()
			if is_instance_valid(instance.control):
				instance.control.queue_free()
			controllers.erase(id)
			retiring[id]=true # Allow the old visual name to leave the tree before reuse.
		else:
			instance.control.advance(_elapsed-float(instance.synced))
			instance.synced=_elapsed
	for id: String in desired:
		if not controllers.has(id) and not retiring.has(id):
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
	control.track_mast_damage(_broken_masts.get_or_add(id,{}))
	control.mount_visuals(root_node,container.origin,container.sample,
		func(base:Vector3)->Vector3: return _clear_vehicle_mast(base,state.plan.crossings,root_node,container.sample),
		_guard(root_node,container.sample))
	controllers[id]={"control":control,"visual":root_node.get_node_or_null(state.plan.visual_name),
		"synced":_elapsed,"foot_stamp":_foot_stamp(state.center)}


func _clear_vehicle_mast(base:Vector3,crossings:Array,root_node:Node3D,sampler:Callable)->Vector3:
	var original:=Vector2(base.x,base.z)
	var clear:=Ramps.clear_mast_location(crossings,original,Sidewalks.BEVEL_M,Sidewalks.WIDTH_M)
	if clear.is_equal_approx(original):
		return base
	var place:=Vector3(clear.x,float(sampler.call(clear)),clear.y)
	# Recover the finished sidewalk, not the bare terrain beneath it.
	var ray:=PhysicsRayQueryParameters3D.create(place+Vector3.UP*.65,place-Vector3.UP*.3,1)
	var hit:=root_node.get_world_3d().direct_space_state.intersect_ray(ray)
	if not hit.is_empty() and hit.collider.is_in_group("rochester_sidewalk_surface"):
		place.y=hit.position.y
	return place


func movement_at(county_id:String,source_approach_id:StringName,turn:StringName=&"through")->Dictionary:
	if not controllers.has(county_id):
		return {"permission":"unknown","may_enter":false}
	var item: Dictionary=controllers[county_id]
	if not is_instance_valid(item.control):
		return {"permission":"unknown","may_enter":false}
	return item.control.movement_at(source_approach_id,turn)


func pedestrian_at(county_id:String,crossed_source_id:StringName)->Dictionary:
	var ctl:=_routing_control(county_id)
	if ctl==null:
		return {"indication":"unknown","may_enter":false,"may_clear":false}
	return ctl.pedestrian_at(crossed_source_id)


func _routing_control(county_id:String)->Node:
	var state:Dictionary=_routing_controls.get(county_id,{})
	if state.is_empty() or not is_instance_valid(state.control):
		return null
	var ctl:Node=state.control
	ctl.advance(_elapsed-float(state.synced))
	state.synced=_elapsed
	return ctl


## A separate directed stop-sign query; registration does not require a loaded mesh.
func stop_sign_ahead(position:Vector3,heading:Vector3,source:StringName)->Dictionary:
	return stop_signs.approach(position,heading,source)


## Signal stop-bar query uses height and heading against the real approach.
func stop_ahead(position:Vector3,heading:Vector3,source:StringName,turn:StringName)->Dictionary:
	var ids:Array=_signals_by_source.get(str(source),[]) if not source.is_empty() else sites.keys()
	var best:Dictionary={}
	var nearest:=80.0
	for id: String in ids:
		if position.distance_squared_to(sites[id].center)>90.0*90.0:
			continue
		var ctl:=_routing_control(id)
		if ctl==null:
			continue
		var approaches:Array=[str(source)] if not source.is_empty() else ctl.approaches.keys()
		for approach:String in approaches:
			var result:=traffic_stop_bar(ctl,position,heading,StringName(approach),turn)
			var d:=float(result.get("distance_m",INF))
			if d<nearest:
				nearest=d
				best=result
				best.county_id=id
	return best


## A source ID can span several GIS fragments. Match the exact destination
## junction before using its annotated permitted turns.
func allows_turn_at(point:Vector2,source:StringName,turn:StringName)->bool:
	for id:String in _signals_by_source.get(str(source),[]):
		var center:Vector3=sites[id].center
		if point.distance_squared_to(Vector2(center.x,center.z))>7.0*7.0:
			continue
		var arm:Dictionary=_routing_controls[id].control.approaches.get(str(source),{})
		if not arm.is_empty():
			return turn in arm.legal
	return true


static func traffic_stop_bar(ctl:Node,position:Vector3,heading:Vector3,source:StringName,turn:StringName)->Dictionary:
	if not is_instance_valid(ctl):
		return {}
	var state:Dictionary=ctl.movement_at(source,turn)
	if not state.has("stop_from"):
		return {}
	var front:Vector3=state.heading
	if front.dot(heading)<0.80:
		return {}
	var bar:Vector3=(Vector3(state.stop_from)+Vector3(state.stop_to))*0.5
	var diff:=bar-position
	var travel:=front.dot(diff)
	var lateral:=absf(diff.dot(Vector3(-front.z,0.0,front.x)))
	var half_span:=Vector3(state.stop_from).distance_to(Vector3(state.stop_to))*0.5
	if travel < -1.8 or travel > 80.0 or absf(diff.y)>2.8 or lateral>half_span+1.25:
		return {}
	state.distance_m=travel
	return state


static func _point_id(p:Vector2)->Vector2i:
	return Vector2i(roundi(p.x*100.0),roundi(p.y*100.0))
