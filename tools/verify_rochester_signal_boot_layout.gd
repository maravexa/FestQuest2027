## Compares legacy live signal paint/phase plans with the worker-ready inputs.
extends Node

const BootData := preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const Network := preload("res://ff27/scripts/roads/rochester_signal_network.gd")
const Map := preload("res://ff27/scripts/rochester/rochester_map.gd")
const Catalog := preload("res://ff27/scripts/roads/rochester_signal_catalog.gd")
const OXFORD := [&"437633141",&"800010250"]
const PARK := [&"437633142",&"437633255"]
const EXIT := &"437633682"
var _failures:int=0

func _ready() -> void:
	var root:=OS.get_environment("FQ_CONTRACT_USER_ROOT")
	if root.is_empty() or not OS.get_user_data_dir().begins_with(root+"/"):
		get_tree().quit(2)
		return
	var data:=BootData.new()
	data.prepare(true,null,VideoSettings.terrain_density(),Map.LANDMARKS)
	if not data.error.is_empty():
		get_tree().quit(1)
		return
	var live_sections:=func(row:Array,cut:Dictionary)->Array: return data._sample_sections(row,cut,true)
	var legacy:=Network.new()
	add_child(legacy)
	await legacy.configure(data.junctions,data._deck_height,live_sections,Callable(),{}, {},data.bicycle)
	var packed:=Network.new()
	add_child(packed)
	await packed.configure(data.junctions,data._deck_height,live_sections,Callable(),{}, {},data.bicycle,data.signal_layouts)
	var bad_source:=Network.prepare_layouts(data.junctions,live_sections,"invalid")
	var exact:bool=var_to_bytes(_snapshot(legacy))==var_to_bytes(_snapshot(packed))
	var checks:=Network._candidate_inputs(data.junctions)
	print("FQ_SIGNALS_BOOT parity=",exact," active_sites=",packed.sites.size()," bad source rejected=",bad_source.is_empty())
	_check("boot and worker layouts are identical",exact and packed.sites.size()>=25 and bad_source.is_empty())
	var patched_ids:=PackedStringArray()
	for item:Dictionary in checks:
		patched_ids.append(str(item.record.county_id))
		if item.record.county_id=="380":
			var bad:Dictionary=item.record.duplicate(true)
			bad.exit_only={str(EXIT):str(PARK[0])}
			_check("reject a source with the exit paired to the wrong road",
				Network._candidate(bad,item.patch,Vector2(item.center.x,item.center.z),live_sections,data.junctions).is_empty())
			bad.exit_only={str(OXFORD[1]):str(EXIT)}
			_check("reject the reversed one-way classification",
				Network._candidate(bad,item.patch,Vector2(item.center.x,item.center.z),live_sections,data.junctions).is_empty())
	var valid_ids:=PackedStringArray(packed.sites.keys())
	valid_ids.sort()
	var physical_failures:=PackedStringArray()
	for id:String in patched_ids:
		if id not in valid_ids:
			physical_failures.append(id)
	var topology_failures:=PackedStringArray()
	for record:Dictionary in Catalog.SIGNALS:
		if str(record.county_id) not in patched_ids:
			topology_failures.append(str(record.county_id))
	physical_failures.sort()
	topology_failures.sort()
	print("FQ_SIGNALS_COVERAGE ",JSON.stringify({"counts":Catalog.COUNTS,"active":valid_ids,
		"no_exact_paved_patch":topology_failures,"could_not_fit_control":physical_failures}))
	await _check_oxford(data,packed)
	get_tree().quit(int(_failures>0))


func _check_oxford(data:RefCounted,net:Node)->void:
	var site:Dictionary=net.sites.get("380",{})
	var control:Node=net._routing_control("380")
	_check("Oxford has one validated controller on the shipped five-mouth road patch",
		control!=null and not site.is_empty() and site.center.distance_to(Vector3(2150.62,site.center.y,392.96))<0.02)
	if control==null or site.is_empty():
		return
	_check("four actual inbound IDs use exactly four stop lines; the fifth mouth is exit-only",
		control.approaches.size()==4 and site.stops.size()==4 and (OXFORD+PARK).all(
		func(id:StringName)->bool:return control.approaches.has(str(id)) and site.stops.has(str(id)))
		and control.movement_at(EXIT).permission=="unknown"
		and not net._signals_by_source.has(str(EXIT)))
	var allowed:=true
	var denied:=true
	for id:StringName in OXFORD+PARK:
		var movement:Dictionary=control.movement_at(id)
		var midpoint:Vector3=(movement.stop_from+movement.stop_to)*0.5
		var input:Vector3=midpoint-movement.heading*6.0
		var next:Dictionary=net.stop_ahead(input,movement.heading,id,&"through")
		allowed=allowed and next.get("county_id","")=="380" and absf(float(next.get("distance_m",INF))-6.0)<0.02
		denied=denied and net.stop_ahead(input,-movement.heading,id,&"through").is_empty()
	_check("production stop queries detect each painted inbound bar and reject reversed travel",allowed and denied)
	var conflict:=false
	var all_red:=false
	for _step in range(240):
		control.advance(0.25)
		var v0:Dictionary=control.movement_at(OXFORD[0])
		var v1:Dictionary=control.movement_at(PARK[0])
		conflict=conflict or (v0.may_enter and v1.may_enter)
		all_red=all_red or (v0.lamp=="red" and v1.lamp=="red")
	_check("a full phase cycle never allows crossing traffic and includes all-red clearance",not conflict and all_red)
	var tile:=Node3D.new()
	add_child(tile)
	var origin:=Vector2(2048.0,256.0)
	var sample:=func(p:Vector2)->float:return data._elevation(p.x,p.y)
	net.mount_tile(tile,Vector2i(8,1),origin,sample)
	net.refresh(site.center)
	var visual:Node3D=tile.get_node_or_null("TrafficSignal_380")
	_check("the normal tile path mounts four masts and eight aimed faces without an outbound head",
		visual!=null and visual.get_node("TrafficSignalMasts").get_child_count()==4 and visual.get_meta("heads").size()==8
		and visual.get_meta("heads").all(func(h:Dictionary)->bool:
			return h.id!=str(EXIT) and Vector2(h.face.x,h.face.z).dot(h.out)>0.999))
	var north:Dictionary=control.approaches[str(OXFORD[0])]
	_check("southbound receiving geometry uses the actual separate Oxford exit and not its inbound pair",
		north.has("receiving") and Vector2(north.receiving.port).distance_to(control.approaches[str(OXFORD[1])].port)>5.0)
	if visual!=null:
		var masts_clear:=true
		for head:Dictionary in visual.get_meta("heads"):
			var pole:Vector3=head.pole
			masts_clear=masts_clear and not _on_oxford_pavement(data,Vector2(pole.x,pole.z))
		_check("signal mast feet are outside the exact paved Oxford approaches and junction",masts_clear)
		await get_tree().physics_frame
		tile.queue_free()


func _on_oxford_pavement(data:RefCounted,point:Vector2)->bool:
	for row:Array in data.roads["8,1"]:
		var a:=Vector2(row[0],row[1])
		var b:=Vector2(row[2],row[3])
		if Geometry2D.get_closest_point_to_segment(point,a,b).distance_to(point)>12.0:
			continue
		var sections:Array=data._sample_sections(row,{},false)
		for i in range(1,sections.size()):
			var first:Dictionary=sections[i-1]
			var last:Dictionary=sections[i]
			var polygon:=PackedVector2Array()
			for v:Vector3 in [first.left,last.left,last.right,first.right]:
				polygon.append(Vector2(v.x,v.z))
			if Geometry2D.is_point_in_polygon(point,polygon):
				return true
	for patch:Dictionary in data.junctions.by_tile["8,1"]:
		if point.distance_to(Vector2(patch.center.x,patch.center.z))>30.0:
			continue
		for i in range(0,patch.faces.size(),3):
			var tri:=PackedVector2Array()
			for j in range(i,i+3):
				tri.append(Vector2(patch.faces[j].x,patch.faces[j].z))
			if Geometry2D.is_point_in_polygon(point,tri):
				return true
	return false


func _check(label:String,good:bool)->void:
	print("FQ_SIGNALS ", "PASS " if good else "FAIL ", label)
	if not good:
		_failures+=1

func _snapshot(net:Node) -> Dictionary:
	var clean:Dictionary={}
	for key:String in net.sites:
		var site:Dictionary=net.sites[key].duplicate()
		site.erase("deck_at")
		site.approaches=net._routing_controls[key].control.approaches
		clean[key]=site
	return clean
