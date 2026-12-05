extends Node3D

const Bridge=preload("res://ff27/scripts/roads/rochester_bridge_framing.gd")
const Frames=preload("res://ff27/scripts/roads/rochester_bridge_frame_mesh.gd")
const Inventory=preload("res://ff27/data/rochester/rochester_bridge_frame_records.gd")
const LoadData=preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const Banks=preload("res://ff27/scripts/roads/rochester_shoulder_banks.gd")
var failed:=0


func _ready()->void:
	await _synthetic_guards()
	var data:=LoadData.new().prepare(false,null,0,[])
	var decoded:=Banks.new()
	# Lazy exact same-diagonal terrain triangles, like the production
	# tile sampler, without unneeded mesh instantiation on 256m cells.
	decoded.initialize(Vector2i(100000,100000),16,PackedVector3Array(),data.grade)
	var ground:=Callable(decoded,"sample")
	var water:=func(p:Vector2)->bool:return data.genesee.wet(p) or data.waterfront.open_lake(p)
	var road_frames:=func(row:Array,_cut:Dictionary)->Array:return data._sample_sections(row)
	var bespoke:=func(p:Vector2,row:Array)->bool:return data.vertical_alignment.corridor.structural_at(p,row)
	var covered:Dictionary={}
	var families:Dictionary={}
	var denial:Dictionary={}
	var duration:=PackedInt64Array()
	var support_total:=0
	var piers:=0
	var abutments:=0
	var footings:=0
	var supported_tiles:=0
	var wrong:=0
	var bad_foundation:=0
	var north_street_wings:Array=[]
	var wing_sample:Dictionary={}
	var observed_clearance_min:=INF
	var total:Dictionary={}
	var joints:Dictionary={}
	var reuse_sample:Dictionary={}
	var marked:Dictionary={}
	for tile:String in data.roads:
		var loc:=tile.split(",")
		var origin:=Vector2(float(loc[0]),float(loc[1]))*256.0
		var active:Dictionary={}
		for row:Array in data.roads[tile]:
			if Bridge.needs_sections(row) or not data.vertical_alignment.repairs.surveyed_deck_bands(row).is_empty():
				var f:Array=data._sample_sections(row)
				if f.size()>1:active[row]=f
		if active.is_empty():
			continue
		var start:=Time.get_ticks_usec()
		var plan:=await Bridge.plan_tile(origin,active,data.roads,road_frames,ground,bespoke,water,Callable(),data.vertical_alignment.repairs.surveyed_deck_bands,data.junctions.by_tile.get(tile,[]))
		duration.append(Time.get_ticks_usec()-start)
		if plan.beams.is_empty():
			continue
		for bin_:String in plan.inventory_ids:
			covered[bin_]=true
		for key:String in plan.denied:
			denial[key]=int(denial.get(key,0))+int(plan.denied[key])
		for b:Dictionary in plan.beams:
			var center:=_xz(Vector3(b.a.mid).lerp(b.b.mid,.5))
			var m:=Vector3(b.a.mid).distance_to(b.b.mid)
			total[b.evidence]=float(total.get(b.evidence,0))+m
			families[b.family]=int(families.get(b.family,0))+1
			if Bridge._reserved(b.row,center) or bool(bespoke.call(center,b.row)):
				wrong+=1
			if is_finite(b.lower_y):
				var under:=float(b.worst)-float(b.depth)-float(b.lower_y)
				observed_clearance_min=minf(observed_clearance_min,under)
				if under<Bridge.CLEARANCE-.00001:wrong+=1
			for frame:Dictionary in [b.a,b.b]:
				var p:=_xz(frame.mid)
				var key:=Vector2i(roundi(p.x*100.0),roundi(p.y*100.0))
				if absf(p.x/256.0-roundf(p.x/256.0))>.00001 and absf(p.y/256.0-roundf(p.y/256.0))>.00001:
					continue
				var trace:Array=joints.get_or_add(key,[])
				trace.append([tile,frame.mid.y,b.row[7],b.worst,b.depth])
		for support:Dictionary in plan.supports:
			support_total+=1
			if support.id=="1050060" and support.evidence=="junction_wing":
				north_street_wings.append(support)
				wing_sample={"origin":origin,"plan":plan,"support":support}
				print("JUNCTION_BRIDGE_WING ",support)
			if support.abut: abutments+=1
			else: piers+=1
			for foot:Array in support.feet:
				footings+=1
				var p:Vector2=foot[0]
				if bool(water.call(p)) or float(foot[1])>=float(ground.call(p)) or float(support.top)<=float(foot[1]):
					bad_foundation+=1
			var q:Vector2=support.p
			if reuse_sample.is_empty() and not support.abut and not support.feet.is_empty():
				reuse_sample={"tile":tile,"origin":origin,"plan":plan,"support":support}
			if marked.size()<14 and absf(q.x)<2900 and absf(q.y)<3600 and not marked.has(tile):
				marked[tile]=true
				print("BRIDGE_CAPTURE ",support.id," ",support.evidence," p=",q," top=",support.top,
					" feet=",support.feet," side=",support.side," axis=",support.upstream," abut=",support.abut)
		if not plan.supports.is_empty():supported_tiles+=1
	duration.sort()
	var welds:=0; var worst_delta:=0.0
	for at:Array in joints.values():
		for i in at.size():
			for j in range(i+1,at.size()):
				if at[i][0]==at[j][0] or at[i][2]!=at[j][2] or absf(float(at[i][1])-float(at[j][1]))>1.4:
					continue
				welds+=1
				worst_delta=maxf(worst_delta,absf(float(at[i][1])-float(at[j][1])))
	print("BRIDGE_SURVEY official_source=",Inventory.SOURCE_RECORDS," bound=",Inventory.STRUCTURES.size()," actually_framed=",covered.size(),
		" linear_m=",total," bays_by_family=",families," supports=",support_total," piers=",piers," abutments=",abutments," feet=",footings," supported_tiles=",supported_tiles,
		" seam_count=",welds," seam_top_max_delta=",worst_delta," min_lower_clearance=",observed_clearance_min,
		" rejection_counts=",denial," plan_ms_p50=",duration[int(duration.size()*.5)]*.001,
		" plan_ms_p95=",duration[int(duration.size()*.95)]*.001)
	check(covered.size()>=30 and float(total.get("inventory",0))>=1_000.0,
		"inventory-backed support framing across live network, not example geometry")
	check(float(total.get("lidar_deck",0))>200.0, "surveyed class-17 deck framing exists without inventing new piers")
	check(families.size()==3 and float(total.get("grade_crossing",0))>=60.0,
		"three structure families plus separately identified grade/crossing fallback")
	check(support_total>=25 and piers>=10 and abutments>=10 and supported_tiles>=20 and bad_foundation==0,"grounded bearings survive whole-network water and terrain checks")
	check(north_street_wings.size()==2 and Vector2(north_street_wings[0].p).distance_to(north_street_wings[1].p)>4.5,
		"both guarded bridge bank wings under actual Cumberland asphalt, not a transverse wall or median pier")
	if not wing_sample.is_empty():
		var wroot:=Node3D.new()
		var o:Vector2=wing_sample.origin
		wroot.position=Vector3(o.x,0,o.y)
		add_child(wroot)
		Frames.mount(wroot,o,wing_sample.plan,Frames.material())
		await get_tree().physics_frame
		await get_tree().physics_frame
		for wing:Dictionary in north_street_wings:
			var foot:Array=wing.feet[0]
			var pp:Vector2=foot[0]
			var height:=lerpf(float(foot[1]),float(wing.top),.5)
			var front:Vector2=wing.upstream
			var eye:=Vector3(pp.x,height,pp.y)
			var v:=Vector3(front.x,0.0,front.y)
			var hit:=get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(eye+v*1.1,eye-v*.9))
			check(not hit.is_empty() and hit.collider.is_in_group("rochester_structure_support")
				and not hit.collider.is_in_group("rochester_road_surface"),
				"native ray hits grounded abutment %s without a second road collider"%str(pp))
		wroot.queue_free()
	check(wrong==0 and observed_clearance_min>=Bridge.CLEARANCE-.00001,
		"accepted lower-road envelope and bespoke exclusions preserved")
	check(welds>=9 and worst_delta<.016,"cross-tile asphalt attachment height agrees")
	if not reuse_sample.is_empty():
		var root:=Node3D.new()
		var o:Vector2=reuse_sample.origin
		root.position=Vector3(o.x,0,o.y)
		Frames.mount(root,o,reuse_sample.plan,Frames.material())
		add_child(root)
		check(root.get_child_count()==2,"one drawing batch and one support collider")
		await get_tree().physics_frame
		await get_tree().physics_frame
		var support:Dictionary=reuse_sample.support
		var q:Vector2=support.feet[0][0]
		var h:float=lerpf(support.feet[0][1],support.top,.5)
		var dir:Vector2=support.side
		var start:=Vector3(q.x,h,q.y)-Vector3(dir.x,0,dir.y)*2.0
		var end:=Vector3(q.x,h,q.y)+Vector3(dir.x,0,dir.y)*2.0
		var hit:=get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(start,end))
		check(not hit.is_empty() and hit.collider.is_in_group("rochester_structure_support")
			and not hit.collider.is_in_group("rochester_road_surface"),"grounded support collides without adding a second road collider")
	else:
		check(false,"no physically testable bearing")
	get_tree().quit(1 if failed else 0)


func _synthetic_guards()->void:
	var upper:=[20.0,10.0,130.0,10.0,1.0,1.0,6.0,"Upper test","","fake-u"]
	var lower:=[70.0,-20.0,70.0,33.0,0.0,0.0,5.2,"Lower test","","fake-l"]
	var active:Dictionary={upper:_fake(upper,7.5)}
	var roads:Dictionary={"0,0":[upper,lower]}
	var make:=func(row:Array,_cut:Dictionary)->Array:return _fake(row,7.5 if row==upper else 0.0)
	var flat:=func(_p:Vector2)->float:return -.20
	var never:=func(_p:Vector2,_r:Array)->bool:return false
	var pond:=func(_p:Vector2)->bool:return true
	var dry:=func(_p:Vector2)->bool:return false
	var plan:=await Bridge.plan_tile(Vector2.ZERO,active,roads,make,flat,never,dry)
	var water:=await Bridge.plan_tile(Vector2.ZERO,active,roads,make,flat,never,pond)
	check(not plan.beams.is_empty() and not plan.supports.is_empty(),"grade fallback has placed framing and a safe crossing-side pier")
	var moved:Dictionary={upper:_fake(upper,7.5,-17.0)}
	var blocked:=await Bridge.plan_tile(Vector2.ZERO,moved,roads,make,flat,never,dry)
	check(not blocked.beams.is_empty() and blocked.supports.is_empty(),
		"shift a bearing into the live lower road: support withheld, overhead framing remains")
	check(not water.beams.is_empty() and water.supports.is_empty(),"wet footprint stops all synthetic piers, not the overhead deck")
	var only:=await Bridge.plan_tile(Vector2.ZERO,active,{"0,0":[upper]},make,flat,never,dry)
	check(only.beams.is_empty() and only.supports.is_empty(),"raised NYS level alone doesn't invent a bridge")
	var survey:=func(_r:Array)->Array:return [Vector2(0,1)]
	var known:=await Bridge.plan_tile(Vector2.ZERO,active,{"0,0":[upper]},make,flat,never,dry,Callable(),survey)
	check(not known.beams.is_empty() and known.supports.is_empty(),"measured deck without bearing survey gets girders but no invented rail/water piers")
	var lowered:Dictionary={upper:_fake(upper,4.4)}
	var low:=await Bridge.plan_tile(Vector2.ZERO,lowered,roads,make,flat,never,dry)
	check(low.beams.is_empty() and low.supports.is_empty(),"insufficient physical vertical clearance withholds framing")


func _fake(r:Array,y:float,phase:float=-7.7)->Array:
	var a:=Vector2(r[0],r[1])
	var b:=Vector2(r[2],r[3])
	var d:=a.direction_to(b)
	var n:=Vector2(d.y,-d.x)*float(r[6])
	var out:Array=[]
	var length:=a.distance_to(b)
	var steps:=ceili(length/4.0)
	for i in steps+1:
		var u:=float(i)/steps
		var p:=a.lerp(b,u)
		out.append({"mid":Vector3(p.x,y,p.y),"left":Vector3(p.x+n.x,y,p.y+n.y),
			"right":Vector3(p.x-n.x,y,p.y-n.y),"level":float(r[4]),"station":u*length+phase})
	return out


func _xz(v:Vector3)->Vector2:return Vector2(v.x,v.z)


func check(ok:bool,label:String)->void:
	print(("PASS " if ok else "FAIL ")+label)
	if not ok:failed+=1
