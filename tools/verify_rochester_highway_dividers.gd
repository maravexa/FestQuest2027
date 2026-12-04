extends Node3D

const Dividers = preload("res://ff27/scripts/roads/rochester_highway_dividers.gd")
const Shape = preload("res://ff27/scripts/roads/rochester_highway_divider_mesh.gd")
const LoadData = preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const Lanes = preload("res://ff27/scripts/roads/rochester_highway_lanes.gd")
const RoadRecords = preload("res://ff27/data/rochester/rochester_highway_divider_records.gd")
var _failures := 0


func _ready()->void:
	var loader := LoadData.new().prepare(false,null,0,[])
	check(loader.error.is_empty(),"load live production roads and elevations")
	var elapsed:=PackedInt64Array()
	var per_route:Dictionary={}
	var per_type:Dictionary={}
	var eligible:=0
	var exchange_knots:=[84.5,86.72,88.32,89.91,91.7]
	var exchange_placed:Dictionary={}
	var termini:=0
	var sample:Dictionary={}
	var port_index:Dictionary={}
	var proof_tiles:Dictionary={}
	var bad_bands:=0
	var bad_shoulders:=0
	var bad_terminal_seams:=0
	var bad_grade:=0
	var owner_count:=0
	var sample_fn := func(row:Array,_cut:Dictionary)->Array: return loader._sample_sections(row)
	for tile:String in loader.roads:
		var parts:=tile.split(",")
		var origin:=Vector2(float(parts[0]),float(parts[1]))*256.0
		var active:Dictionary={}
		for row:Array in loader.roads[tile]:
			if not Dividers.needs_sections(row):
				continue
			owner_count+=1
			var frames:Array=loader._sample_sections(row)
			if frames.size()>1:
				active[row]=frames
		if active.is_empty():
			continue
		eligible+=1
		var mark:=Time.get_ticks_usec()
		var runs:=await Dividers.plan_tile(origin,active,loader.roads,sample_fn)
		elapsed.append(Time.get_ticks_usec()-mark)
		for run:Dictionary in runs:
			var row:Array=run.row
			var kind:=int(run.kind)
			var distance:=0.0
			var frames:Array=run.frames
			for i in range(1,frames.size()):
				var a:Dictionary=frames[i-1]
				var b:Dictionary=frames[i]
				distance+=Vector3(a.p).distance_to(b.p)
				var nominal:=Vector3(a.p).lerp(b.p,.5)
				var t:float=(float(a.t)+float(b.t))*.5
				var fact:=Dividers._fact(row,Dividers._band_at(row,t))
				if fact.is_empty() or int(fact[2])!=kind:
					# Offset sideways near a very small source bend can move a
					# reconstructed center station across the catalog cutoff.
					var p0:=Dividers._fact(row,Dividers._band_at(row,maxf(0.0,t-.015)))
					var p1:=Dividers._fact(row,Dividers._band_at(row,minf(1.0,t+.015)))
					if (p0.is_empty() or int(p0[2])!=kind) and (p1.is_empty() or int(p1[2])!=kind):
						bad_bands+=1
				var edge:=Dividers._frame(active[row],row,t)
				if not edge.is_empty():
					var fitted_half:=Shape.half_width(kind)*lerpf(float(a.get("profile_scale",1.0)),float(b.get("profile_scale",1.0)),.5)
					if fitted_half>float(edge.shoulder)-0.085:
						bad_shoulders+=1
					if absf(float(nominal.y)-float(edge.inside.y)+Dividers.BASE_BELOW_DECK)>0.50:
						bad_grade+=1
				if row[7]=="I-490" and str(row[9])=="442396633" and nominal.z>150.0 and nominal.z<192.0:
					var lo:=minf(a.p.x,b.p.x)
					var hi:=maxf(a.p.x,b.p.x)
					for target:float in exchange_knots:
						if target>=lo and target<=hi:
							exchange_placed[target]=true
				if Vector3(a.p).distance_to(b.p)>2.0 and not sample.has(kind):
					sample[kind]=[a,b,origin,stringify_row(row)]
					proof_tiles[tile]=[origin,runs]
			per_route[row[7]]=float(per_route.get(row[7],0))+distance
			per_type[kind]=float(per_type.get(kind,0))+distance
			for head in [true,false]:
				var f:Dictionary=frames[0] if head else frames[-1]
				var terminal:bool=run.start_terminal if head else run.end_terminal
				if terminal:
					termini+=1
					print("DIVIDER_TERMINAL kind=",kind," xzy=",f.p," normal=",f.n," row=",stringify_row(row))
				# Render-foot position is offset sideways from the tile boundary.
				# Road source stations are tracked by GIS endpoint for strict seam pairs.
				var p:=Vector2(row[0],row[1]) if head else Vector2(row[2],row[3])
				if minf(absf(p.x/256.0-roundf(p.x/256.0)),absf(p.y/256.0-roundf(p.y/256.0)))>0.00001:
					continue
				if Vector2(f.p.x,f.p.z).distance_to(p)>float(row[6])+1.0:
					continue
				var port:=Vector3i(roundi(p.x*100.0),roundi(p.y*100.0),roundi(float(row[4 if head else 5])*100.0))
				var data:Array=port_index.get_or_add(port,[])
				data.append([f.p,f.n,tile,kind,terminal,row[7],row[8]])
	elapsed.sort()
	var worst_gap:=0.0
	var seams:=0
	for ends:Array in port_index.values():
		for i in ends.size():
			for j in range(i+1,ends.size()):
				var a:Array=ends[i]
				var b:Array=ends[j]
				if a[2]==b[2] or a[3]!=b[3] or a[5]!=b[5]:
					continue
				if Vector3(a[0]).distance_to(b[0])>1.0:
					continue # Near-but-unpaired end of an explicitly withheld segment.
				seams+=1
				worst_gap=maxf(worst_gap,Vector3(a[0]).distance_to(b[0]))
				if a[4] or b[4]:
					bad_terminal_seams+=1
	print("DIVIDER_SURVEY ids=",RoadRecords.FACTS.size()," owner_rows=",owner_count," examined_tiles=",eligible,
		" route_m=",per_route," type_m=",per_type," terminals=",termini," seams=",seams," max_gap_m=",worst_gap,
		" plan_ms_p50=",elapsed[int(elapsed.size()*.5)]/1000.0 if not elapsed.is_empty() else -1,
		" plan_ms_p95=",elapsed[int(elapsed.size()*.95)]/1000.0 if not elapsed.is_empty() else -1)
	check(RoadRecords.FACTS.size()==554 and per_route.size()==5 and per_type.size()==3,
		"all five routes represented; three distinct evidence classifications")
	check(float(per_route.get("I-490",0.0))>9000 and float(per_type.get(6,0.0))>500,
		"verified coverage extends well beyond the downtown example, including semi-rigid steel")
	check(bad_bands==0,"no placed geometry in explicitly unprotected/unknown bands (%d)"%bad_bands)
	check(bad_grade==0 and bad_shoulders==0,"bases follow existing deck, not terrain or travel lane (%d,%d)"%[bad_grade,bad_shoulders])
	check(seams>=30 and worst_gap<0.03 and bad_terminal_seams==0,
		"cross-tile road cuts preserve exact continuum and never add false hardware")
	check(termini>0,"square endcaps at known positive-to-unprotected inventory transitions")
	check(exchange_placed.size()==exchange_knots.size(),
		"narrow generic divider fits the measured Exchange pinch without fake ends (%d/%d)"%[exchange_placed.size(),exchange_knots.size()])
	check(is_equal_approx(Shape.SOLID_RIGID[2].x*2.0,-0.2032) and
		is_equal_approx(Shape.half_width(7)*2.0,0.6096) and
		is_equal_approx(Shape.CONCRETE_TOP-Dividers.BASE_BELOW_DECK,1.0668),
		"42-inch exposed concrete, 24-inch rigid toe, 8-inch nominal top")
	var finish:=Shape.material()
	check(finish.get_shader_parameter("clean_scan") != finish.get_shader_parameter("worn_scan") and
		float(finish.get_shader_parameter("wear_override"))<0.0,"two shared scans and automatic wear by default")
	var concrete_vertices:=0
	var steel_vertices:=0
	var max_texture_height:=0.0
	var max_station:=0.0
	for tile:String in proof_tiles:
		var origin:Vector2=proof_tiles[tile][0]
		var root:=Node3D.new()
		root.position=Vector3(origin.x,0,origin.y)
		var info:=Shape.mount(root,origin,proof_tiles[tile][1],finish)
		add_child(root)
		print("DIVIDER_TILE ",tile," stats=",info)
		check(root.get_child_count()==2 and root.get_child(1) is StaticBody3D,"one visual mesh and one collision body per tile")
		var visual:MeshInstance3D=root.get_child(0)
		check(visual.mesh.get_surface_count()==1 and visual.material_override==finish,
			"concrete, steel and reflectors still share one draw batch")
		var arrays:=visual.mesh.surface_get_arrays(0)
		var codes:PackedVector2Array=arrays[Mesh.ARRAY_TEX_UV2]
		var uvs:PackedVector2Array=arrays[Mesh.ARRAY_TEX_UV]
		for i:int in codes.size():
			if codes[i].x>0.5:
				concrete_vertices+=1
				max_texture_height=maxf(max_texture_height,codes[i].y)
				max_station=maxf(max_station,absf(uvs[i].x))
			else:
				steel_vertices+=1
	check(concrete_vertices>0 and steel_vertices>0 and is_equal_approx(max_texture_height,Shape.CONCRETE_TOP)
		and max_station>20.0,"only concrete receives metric grain and face-height coordinates")
	await get_tree().physics_frame
	await get_tree().physics_frame
	for kind:int in sample:
		var a:Dictionary=sample[kind][0]
		var b:Dictionary=sample[kind][1]
		var p:=Vector3(a.p).lerp(b.p,.5)+Vector3.UP*.72
		var n:=Vector3(a.n).lerp(b.n,.5).normalized()
		var hit:=get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p-n*.5,p+n*.5))
		check(not hit.is_empty() and hit.collider.is_in_group("rochester_highway_divider") and
			not hit.collider.is_in_group("rochester_road_surface"),"type %d has a live non-pavement collision: %s"%[kind,sample[kind][3]])
		if kind!=6:
			var base:=Vector3(a.p).lerp(b.p,.5)
			var top_probe:=PhysicsRayQueryParameters3D.create(base+Vector3.UP*2.0,base+Vector3.UP*.95)
			var top_hit:=get_world_3d().direct_space_state.intersect_ray(top_probe)
			check(not top_hit.is_empty() and top_hit.collider.is_in_group("rochester_highway_divider") and
				absf(top_hit.position.y-base.y-Shape.CONCRETE_TOP)<.02,
				"live concrete collision reaches the full modeled barrier height (kind %d)"%kind)
		print("DIVIDER_CAPTURE_CANDIDATE kind=",kind," subject=",p," normal=",n," row=",sample[kind][3])
	get_tree().quit(1 if _failures else 0)


func stringify_row(row:Array)->String:
	return "%s:%s %s→%s grade %.2f/%.2f" % [row[7],row[9],Vector2(row[0],row[1]),Vector2(row[2],row[3]),row[4],row[5]]


func check(ok:bool,title:String)->void:
	print(("PASS " if ok else "FAIL ")+title)
	if not ok: _failures+=1
