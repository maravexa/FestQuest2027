## Driveable geometry, not just map pins: visit the reported S-31 segment via
## the normal game entry, audit every skyline shell's loaded pavement sections
## and junction faces, and probe both directions at the former obstruction.
extends "res://tools/verify_festquest_rochester.gd"

const Parcels := preload("res://ff27/scripts/rochester/rochester_corridor_parcels.gd")
const Audit := preload("res://ff27/scripts/roads/road_geometry_auditor.gd")
const Buildings := preload("res://ff27/scripts/rochester/rochester_building_pilot.gd")
const Sections := preload("res://ff27/scripts/roads/rochester_road_sections.gd")
const Times := preload("res://ff27/scripts/rochester/rochester_times_square.gd")
const WestMain := preload("res://ff27/scripts/roads/rochester_west_main_junction.gd")
const SITE := Vector2(442.0,-208.0)
const CLEARANCE := 4.8 # simulated vehicles, not a civil certification

func _exercise() -> void:
	var tree := get_tree()
	tree.current_scene = null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var router := tree.current_scene.get_node("MapRouter") as MapRouter
	var deadline := Time.get_ticks_msec()+150000
	while router.current_map_id != &"fq_rochester" or router._transitioning:
		if Time.get_ticks_msec()>deadline:
			_check("production Rochester loaded",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map:Node3D=MapContext.instance.active_map
	var player:CharacterBody3D=MapContext.instance.player
	player.set_physics_process(false)
	player.global_position=Vector3(SITE.x,map.elevation_at(SITE.x,SITE.y)+2.0,SITE.y)
	while not map.ready_for_motion(player.global_position):
		if Time.get_ticks_msec()>deadline:
			_check("S-31 tiles loaded for physics probes",false)
			tree.quit(1)
			return
		await tree.process_frame
	await tree.physics_frame
	await tree.physics_frame
	_check("all six hand-placed sites pass production civic grid: "+str(map._boot_data.landmark_sites.issues),
		map._valid_landmarks.size()==6 and map._boot_data.landmark_sites.issues.is_empty())
	var poisoned:Array=map.LANDMARKS.duplicate()
	poisoned.append([SITE,Vector3(25,122,38),"Fixture — mispositioned tower"])
	poisoned.append([map.LANDMARKS[1][0],Vector3(8,6,8),"Fixture — duplicate footprint"])
	var gate:=Parcels.compile_fixed_sites(poisoned,map._roads,map._sample_production_sections,
		map._network_junctions.by_tile,map._grade.sample,map._genesee.overlaps)
	var near:=Audit.nearby(Audit.index(gate.issues),SITE,2.0,5)
	_check("bad authoring stays unmounted, visible by name + source street in DEV index; valid sites retain exact transforms",
		gate.accepted==map._valid_landmarks and gate.issues.size()==2 and near.size()==1 and near[0].road=="Fixture — mispositioned tower"
		and "S-31" in near[0].detail and near[0].code=="landmark_conflict" and "Legacy Tower" in gate.issues[1].detail)
	var volume:={"index":{},"pieces":0}
	var square:=Buildings.corners(Vector2.ZERO,Vector2(10,10),0.0)
	Parcels._add(volume,square,"deep tunnel","fixture",100.0,105.0)
	_check("a separate underground route does not veto above-ground building and the same road does veto at grade",
		Parcels.first_conflict(square,volume.index,110,120).is_empty() and not Parcels.first_conflict(square,volume.index,103,125).is_empty())
	var editor:Node=tree.current_scene.get_node("BuildModeController")
	var id:int=editor._asset_index_by_id(&"bld_wall_stone")
	var wall:Node3D=editor._instantiate_asset(id,1.0)
	editor._spawn_root.add_child(wall)
	wall.set_meta(editor.ASSET_ID_META,&"bld_wall_stone")
	wall.global_position=Vector3(SITE.x,map._deck_height(SITE,0.0,"S-31"),SITE.y)
	var warning:String=editor._blocked_static_save()
	_check("old invalid saved placement blocks next Save to Core before serialization, leaves source alone", "S-31" in warning and "bld_wall_stone" in warning)
	_check("click placement cannot put a static building piece in either S-31 lane",
		not editor._commit_static_placement(wall,id) and wall.get_parent()==null)
	var free_spot:=Vector2(570,-175)
	var saved:Node3D=editor._instantiate_asset(id,1.0)
	editor._spawn_root.add_child(saved)
	saved.rotation.y=.53
	saved.global_position=Vector3(free_spot.x,map.elevation_at(free_spot.x,free_spot.y),free_spot.y)
	var allowed:String=editor._map_placement_blocker(saved,id)
	_check("a safe static prop on the opposite side of NY-31 is still editable: "+allowed,allowed.is_empty())
	saved.free()
	var total:=0
	for row:Array in map.LANDMARKS:
		var label:String=row[2]
		var center:Vector2=row[0]
		var size:Vector3=row[1]
		var obj:=map.get_node_or_null("TimesSquareLandmark" if label==Times.TITLE else label) as Node3D
		if not obj:
			_check(label+" survived production parcel gate",false)
			continue
		var physical:=obj.get_node_or_null("LandmarkCollision") as StaticBody3D
		_check(label+" retains a solid named skyline building",physical!=null)
		if not physical:
			continue
		# For hand-authored Times Square the upper tiers step inward. All
		# others' real mesh bounds (including trim) must agree with the body.
		if obj is MeshInstance3D:
			var actual:AABB=obj.get_aabb()
			var box:BoxShape3D=(physical.get_child(0) as CollisionShape3D).shape
			_check(label+" visual extent and physical extent coincide",
				actual.size.is_equal_approx(box.size) and actual.get_center().is_equal_approx((physical.get_child(0) as CollisionShape3D).position))
			size=actual.size
		var bottom:float=map.elevation_at(center.x,center.y)
		var audit:=_test_polygon(map,center,size,bottom)
		_check("%s: %d nearby cooked road strips and %d junction faces; %d intrude %s" %
			[label,audit.strips,audit.patches,audit.hits.size(),str(audit.hits)],audit.strips>0 and audit.hits.is_empty())
		total+=int(audit.strips)
	# Negative control: former authored transform must fail against *both*
	# S-31 carriageways here. An empty index cannot pass this test.
	var former:=_test_polygon(map,SITE,Vector3(25,122,38),map.elevation_at(SITE.x,SITE.y))
	_check("negative control reconstructs old S-31 obstruction in each direction",
		former.hits.has("S-31:437631563") and former.hits.has("S-31:800009975"))
	var space:=map.get_world_3d().direct_space_state
	var shape:=SphereShape3D.new()
	shape.radius=0.35
	var probe:=PhysicsShapeQueryParameters3D.new()
	probe.shape=shape
	probe.collision_mask=1
	var samples:=0
	var bad:=0
	var road_hits:=0
	for pair:Array in [[Vector2(429.0,-206.03),Vector2(456.0,-211.72)],[Vector2(429.0,-194.89),Vector2(456.0,-201.0)]]:
		var vec:Vector2=pair[0].direction_to(pair[1])
		var right:=Vector2(-vec.y,vec.x)
		for i in range(17):
			for offset:float in [-2.4,0.0,2.4]:
				var p:Vector2=pair[0].lerp(pair[1],i/16.0)+right*offset
				var y:float=map._deck_height(p,0.0,"S-31")
				var surface:=Vector3(p.x,y,p.y)
				var floor_hit:=space.intersect_ray(PhysicsRayQueryParameters3D.create(surface+Vector3.UP*0.7,surface-Vector3.UP*0.45,1))
				if not floor_hit.is_empty() and str(floor_hit.collider.name)=="RochesterRoadCollider":
					road_hits+=1
				else:
					print("FQ_SKYLINE_RAY xz=",p," deck_y=",y," hit=",floor_hit.get("collider","none")," hit_point=",floor_hit.get("position","none"))
				for h:float in [0.8,2.4,4.2]:
					probe.transform=Transform3D(Basis.IDENTITY,surface+Vector3.UP*h)
					for item:Dictionary in space.intersect_shape(probe):
						if item.collider.is_in_group("rochester_building_surface") or item.collider.is_in_group("rochester_legacy_building_surface") \
						or item.collider.is_in_group("rochester_enterable_building_surface"):
							bad+=1
					samples+=1
	_check("%d vehicle-envelope probes, %d building intrusions; %d/102 pavement rays" % [samples,bad,road_hits],
		samples==306 and bad==0 and road_hits==102)
	_check_route_footprints(map)
	print("FQ_SKYLINE_CLEARANCE strips=",total," old_overlap=",former.hits)
	tree.quit(0 if _fail==0 else 1)


# Citywide negative gate, including lots never simultaneously resident: the
# footprint feed is a superset (real streaming may further discard lots by
# slope/water/reservations). Check corrected road strips for each S-31 row
# against this feed and the independently authored frontage. Candidate hits
# rejected by the *production* road envelope are not runtime obstructions.
func _check_route_footprints(map:Node3D)->void:
	var tiles:={}
	var rows:=0
	var strips:=0
	var pair_tests:=0
	var candidates:=0
	var rendered_conflicts:={}
	var vetoed:={}
	for key:String in map._roads:
		var roads:Array=map._roads[key]
		for road_index in roads.size():
			var row:Array=roads[road_index]
			if row[7]!="S-31":
				continue
			rows+=1
			var center:=Vector2((float(row[0])+float(row[2]))*0.5,(float(row[1])+float(row[3]))*0.5)
			var tile:Vector2i=map._tile_for(center)
			var near:=[]
			for dx in [-1,0,1]:
				for dz in [-1,0,1]:
					var t:=tile+Vector2i(dx,dz)
					if not tiles.has(t):
						var items:=[]
						for parcel:Array in map._building_coverage.rows_in(t):
							var pos:=Vector2(parcel[0],parcel[1])
							var size:=Vector2(parcel[2],parcel[3])
							var poly:=Buildings.corners(pos,size,parcel[4])
							items.append([poly,Buildings._bounds(poly),pos,size,float(parcel[4]),true])
						for lot:Array in map._building_pilot.lots_in(t):
							var extent:=Vector2(lot[2].x,lot[2].z)+Vector2.ONE*(2.0*Buildings.FACADE_PAD_M)
							var poly:=Buildings.corners(lot[1],extent,lot[3])
							items.append([poly,Buildings._bounds(poly),lot[1],extent,lot[3],false])
						candidates+=items.size()
						tiles[t]=items
					near.append_array(tiles[t])
			var cuts:Dictionary=map._west_main_patch.get("cuts",{}) if key==map._key(WestMain.TILE) else {}
			var stations:Array=map._sample_production_sections(row,cuts.get(road_index,{}))
			for i in range(1,stations.size()):
				var a:=Sections.for_strip(stations[i-1],stations[i])
				var b:=Sections.for_strip(stations[i],stations[i-1])
				var road_poly:=PackedVector2Array([Vector2(a.left.x,a.left.z),Vector2(b.left.x,b.left.z),Vector2(b.right.x,b.right.z),Vector2(a.right.x,a.right.z)])
				var bounds:=Buildings._bounds(road_poly)
				strips+=1
				for item:Array in near:
					if not bounds.intersects(item[1],true):
						continue
					pair_tests+=1
					if Geometry2D.intersect_polygons(item[0],road_poly).is_empty():
						continue
					if item[5]:
						var pad:Vector2=item[3]+Vector2.ONE*map._building_coverage.PROTECT_HULL*2.0
						var hull:=Buildings.corners(item[2],pad,item[4])
						var rect:=Buildings._bounds(hull)
						if map._building_coverage._blocked_by_live_road(hull,rect) or map._building_pilot.reserved_for_generated(item[2],rect.size*0.5) or map._reserve_rochester_landmark(item[2],rect.size*0.5) or map._rochester_building_water(hull):
							vetoed[item[2]]=true
							continue
					rendered_conflicts[item[2]]=row[9]
	_check("all %d S-31 source segments (%d cooked strips, %d candidate buildings, %d narrow-phase pairs, %d filtered, unresolved %s)" % [rows,strips,candidates,pair_tests,vetoed.size(),str(rendered_conflicts)],
		rows>=490 and strips>=rows and candidates>=1000 and rendered_conflicts.is_empty())


func _test_polygon(map:Node3D,center:Vector2,size:Vector3,bottom:float)->Dictionary:
	var footprint:=Buildings.corners(center,Vector2(size.x,size.z),0.0)
	var owner:Vector2i=map._tile_for(center)
	var ab:=Rect2(center-Vector2(size.x,size.z)*0.5,Vector2(size.x,size.z)).grow(20)
	var result:={"strips":0,"patches":0,"hits":{}}
	for dx in [-1,0,1]:
		for dz in [-1,0,1]:
			var key:String=map._key(owner+Vector2i(dx,dz))
			var roads:Array=map._roads.get(key,[])
			for i in roads.size():
				var row:Array=roads[i]
				var a:=Vector2(row[0],row[1])
				var b:=Vector2(row[2],row[3])
				if not ab.intersects(Rect2(a.min(b),(a-b).abs()).grow(float(row[6])+20.0),true):
					continue
				var cuts:Dictionary=map._west_main_patch.get("cuts",{}) if key==map._key(WestMain.TILE) else {}
				var stations:Array=map._sample_production_sections(row,cuts.get(i,{}))
				for j in range(1,stations.size()):
					var start:=Sections.for_strip(stations[j-1],stations[j])
					var end:=Sections.for_strip(stations[j],stations[j-1])
					result.strips+=1
					if _intrudes([start.left,end.left,end.right,start.right],footprint,bottom,bottom+size.y):
						result.hits["%s:%s"%[row[7],row[9]]]=true
			var patches:Array=map._network_junctions.by_tile.get(key,[]).duplicate()
			if key==map._key(WestMain.TILE) and not map._west_main_patch.is_empty():
				patches.append(map._west_main_patch)
			for patch:Dictionary in patches:
				var faces:PackedVector3Array=patch.faces
				for j in range(0,faces.size(),3):
					if _intrudes([faces[j],faces[j+1],faces[j+2]],footprint,bottom,bottom+size.y):
						result.hits["junction:"+key]=true
					result.patches+=1
	return result


func _intrudes(face:Array,footprint:PackedVector2Array,low:float,high:float)->bool:
	var lo:=INF
	var hi:=-INF
	var poly:=PackedVector2Array()
	for v:Vector3 in face:
		lo=minf(lo,v.y)
		hi=maxf(hi,v.y)
		poly.append(Vector2(v.x,v.z))
	# A footprint over a deep tunnel is not a building in a travel lane.
	return hi+CLEARANCE>low and lo<high and not Geometry2D.intersect_polygons(poly,footprint).is_empty()
