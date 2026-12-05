extends Node3D

const Bridge=preload("res://ff27/scripts/roads/rochester_bridge_framing.gd")
const Rails=preload("res://ff27/scripts/roads/rochester_bridge_edge_rails.gd")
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
	var rail_ids:Dictionary={}
	var rail_lanes_seen:Dictionary={}
	var seam_rail:Dictionary={}
	var rail_length:=0.0
	var steel_length:=0.0
	var steel_ids:Dictionary={}
	var steel_candidates:Array=[]
	var steel_walks:=0
	var steel_period_error:=0
	var style_mismatches:=0
	var steel_welds:=0
	var broad_piers:=0
	var sites_for_render:Array=[]
	var barrier_sample:Dictionary={}
	var stone_sample:Dictionary={}
	var rail_tiles:=0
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
		if not plan.edge_rails.is_empty():
			rail_tiles+=1
		for rail:Dictionary in plan.edge_rails:
			rail_length+=Vector3(rail.a).distance_to(rail.b)
			if not str(rail.id).is_empty():rail_ids[rail.id]=true
			if rail.wrapped_walk:rail_lanes_seen[rail.row[9]]=true
			if rail.steel:
				steel_length+=Vector3(rail.a).distance_to(rail.b)
				steel_ids[rail.id]=true
				if rail.wrapped_walk:steel_walks+=1
				if absf(float(rail.sta0)-float(rail.sta1))<.00001:steel_period_error+=1
				if steel_candidates.size()<14 and rail.id in ["1025841","1023021","1070881","1014820"] and Vector3(rail.a).distance_to(rail.b)>2.4:
					steel_candidates.append({"origin":origin,"plan":plan,"rail":rail})
			for q:Vector3 in [rail.a,rail.b]:
				var key:=Vector2i(roundi(q.x*500),roundi(q.z*500))
				var v:Array=seam_rail.get_or_add(key,[])
				v.append([tile,q.y,rail.steel,rail.id])
			if barrier_sample.is_empty() and rail.id=="1050060":
				barrier_sample={"origin":origin,"plan":plan,"rail":rail}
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
				if foot.size()>3 and Vector2(foot[3])!=Vector2.ZERO:
					broad_piers+=1
					var p:Vector2=foot[0]
					if sites_for_render.size()<8 and p.length_squared()<6500.0*6500.0:
						sites_for_render.append([support.id,support.evidence,p,float(foot[1]),support.top,foot[3],support.upstream,support.side])
					if stone_sample.is_empty():stone_sample={"origin":origin,"plan":plan,"foot":foot,"support":support}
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
	var welded_rail_ports:=0
	var max_rail_step:=0.0
	for overlap:Array in seam_rail.values():
		for i in overlap.size():
			for j in range(i+1,overlap.size()):
				if overlap[i][0]==overlap[j][0]:continue
				welded_rail_ports+=1
				max_rail_step=maxf(max_rail_step,absf(float(overlap[i][1])-float(overlap[j][1])))
				if overlap[i][3]==overlap[j][3]:
					if overlap[i][2]!=overlap[j][2]:style_mismatches+=1
					if overlap[i][2] and overlap[j][2]:steel_welds+=1
	print("BRIDGE_EDGE_BATCH bins=",rail_ids.size()," metres=",rail_length," tiles=",rail_tiles,
		" walks=",rail_lanes_seen.size()," heavy_footings=",broad_piers,
		" welded_rail_ports=",welded_rail_ports," max_step=",max_rail_step)
	print("BRIDGE_STEEL_BATCH bins=",steel_ids.keys()," edge_m=",steel_length," matched_steel_tile_ports=",steel_welds,
		" style_mismatches=",style_mismatches," station_errors=",steel_period_error)
	check(steel_ids.size()>=7 and steel_length>450.0 and steel_length<rail_length*.25 and steel_walks==0,
		"galvanized box rails replace concrete on a real subset and keep all pedestrian shelves concrete")
	check(steel_welds>=4 and steel_period_error==0 and style_mismatches==0,"steel guards retain phase and type across inventory sections")
	for sample:Dictionary in steel_candidates:
		var rr:Dictionary=sample.rail
		print("BRIDGE_STEEL_CAPTURE ",rr.id," road=",rr.row[7]," a=",rr.a," b=",rr.b," out=",rr.out_a)
	await _steel_collision_gate(steel_candidates)
	print("BRIDGE_HEAVY_CAPTURE ",sites_for_render)
	check(rail_ids.size()>=100 and rail_length>7500.0 and rail_tiles>100,
		"physical outside edge barriers across the mapped regional bridges")
	check(broad_piers>=18 and not stone_sample.is_empty(),"broad piers remain widespread with independently checked footprints")
	check(welded_rail_ports>=15 and max_rail_step<.02,"bridge rails share native tile-edge heights")
	if not barrier_sample.is_empty():
		var rroot:=Node3D.new()
		var o:Vector2=barrier_sample.origin
		rroot.position=Vector3(o.x,0,o.y);add_child(rroot)
		Frames.mount(rroot,o,barrier_sample.plan,Frames.material())
		await get_tree().physics_frame
		await get_tree().physics_frame
		var r:Dictionary=barrier_sample.rail
		var a:Vector3=Vector3(r.a).lerp(r.b,.5)+Vector3.UP*.68
		var n:Vector3=Vector3(r.out_a).lerp(r.out_b,.5)
		var hit:=get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(a-n*2.0,a+n*2.0))
		var part:Node=null
		if not hit.is_empty() and hit.collider.is_in_group("rochester_bridge_edge_barrier"):
			part=hit.collider.shape_owner_get_owner(hit.collider.shape_find_owner(hit.shape))
		check(is_instance_valid(part) and part.name=="DeckEdgeBarriers","native horizontal collision hits the North Street barrier, not road or lower deck")
		rroot.queue_free()
	else:
		check(false,"North Street receives usable edge rails")
	if not stone_sample.is_empty():
		var sroot:=Node3D.new()
		var o:Vector2=stone_sample.origin
		sroot.position=Vector3(o.x,0,o.y);add_child(sroot)
		Frames.mount(sroot,o,stone_sample.plan,Frames.material())
		await get_tree().physics_frame
		await get_tree().physics_frame
		var f:Array=stone_sample.foot
		var x:Vector2=f[0]
		var s:Dictionary=stone_sample.support
		var p:=Vector3(x.x,lerpf(float(f[1]),float(s.top),.48),x.y)
		var sid:=Vector3(s.side.x,0,s.side.y)
		var along:=Vector3(s.upstream.x,0,s.upstream.y)
		# Ray beyond the old cylindrical silhouette, stays inside the
		# real wide checked footprint of the narrower central shaft.
		p+=sid*minf(float(f[3].x)*.61,float(f[2])+.20)
		var hit:=get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p+along*2.0,p-along*2.0))
		var part:Node=null
		if not hit.is_empty() and hit.collider.is_in_group("rochester_structure_support"):
			part=hit.collider.shape_owner_get_owner(hit.collider.shape_find_owner(hit.shape))
		check(is_instance_valid(part) and part.name=="GroundedSupports","native ray finds the enlarged pier shaft with a separate collision shape")
		sroot.queue_free()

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
		check(root.get_child_count()==3 and root.has_node("RochesterBridgeCeiling/VisibleBridgeSoffit"),
			"one drawing batch and two separate static bodies for supports and soffit")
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


func _steel_collision_gate(samples:Array)->void:
	if samples.is_empty():
		check(false,"a real highway steel guardrail is physically testable")
		return
	var r:Dictionary=samples[0].rail
	var root:=Node3D.new()
	var origin:Vector2=samples[0].origin
	root.position=Vector3(origin.x,0.0,origin.y)
	add_child(root)
	var stats:=Frames.mount(root,origin,samples[0].plan,Frames.material())
	var batch:MeshInstance3D=root.get_node("RochesterProceduralBridgeFraming")
	var has_shell:bool=not samples[0].plan.beams.is_empty()
	check(root.get_child_count()==(3 if has_shell else 2) and batch.mesh.get_surface_count()==2 and int(stats.steel_posts)>0,
		"steel has one material surface in the bridge batch and no per-piece nodes")
	await get_tree().physics_frame
	await get_tree().physics_frame
	var sta0:=float(r.sta0)
	var sta1:=float(r.sta1)
	var noon:=(floorf(minf(sta0,sta1)/Rails.POST_STEP)+1.5)*Rails.POST_STEP
	if noon>maxf(sta0,sta1):noon-=Rails.POST_STEP
	var t:=clampf((noon-sta0)/(sta1-sta0),.08,.92)
	var pivot:Vector3=Vector3(r.a).lerp(r.b,t)
	var outward:Vector3=Vector3(r.out_a).lerp(r.out_b,t).normalized()
	var tube_hits:=0
	for y:float in Rails.RAIL_LEVELS:
		var p:=pivot+Vector3.UP*y
		var hit:=get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p-outward,p+outward))
		if not hit.is_empty() and hit.collider.is_in_group("rochester_bridge_edge_barrier"):
			var part:Node=hit.collider.shape_owner_get_owner(hit.collider.shape_find_owner(hit.shape))
			if part.name=="SteelDeckEdgeRails":tube_hits+=1
	check(tube_hits==Rails.RAIL_LEVELS.size(),"physical rays hit the four steel tubes along a native deck")
	var gap:=pivot+Vector3.UP*.445
	var open:=get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(gap-outward,gap+outward))
	check(open.is_empty(),"a ray between the tubes passes through the visible steel gaps")
	root.queue_free()
	await get_tree().physics_frame
	await get_tree().physics_frame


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
