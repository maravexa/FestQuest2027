extends Node3D

const Map = preload("res://ff27/scripts/rochester/rochester_map.gd")
const Lanes = preload("res://ff27/scripts/roads/rochester_highway_lanes.gd")
const Topology = preload("res://ff27/scripts/roads/rochester_road_topology.gd")
const Network = preload("res://ff27/scripts/roads/rochester_network_junctions.gd")
const Sections = preload("res://ff27/scripts/roads/rochester_road_sections.gd")
const Kit = preload("res://ff27/scripts/roads/rochester_surface_kit.gd")
var _failures:=0


func _ready() -> void:
	var map:=Map.new()
	var data:=FileAccess.get_file_as_bytes(Map.GIS_PATH)
	var gis:Dictionary=JSON.parse_string(data.decompress_dynamic(Map.MAX_GIS_BYTES,FileAccess.COMPRESSION_GZIP).get_string_from_utf8())
	map._heights=Marshalls.base64_to_raw(gis.heights)
	map._roads=gis.roads
	_check(map._waterfront.merge(FileAccess.get_sha256(Map.GIS_PATH),map._roads),"real merged base and city extension")
	var before:Dictionary={}
	for rows:Array in map._roads.values():
		for row:Array in rows:
			if row[7] in Lanes.ROUTES:
				before[_edge(row)] = [row[4],row[5],row[8],row[6]]
	var clock:=Time.get_ticks_usec()
	var overlay:=Lanes.apply(map._roads)
	print("ROCHESTER_HIGHWAY_LANES rows=",overlay.matched_rows," directional_m=%.1f"%overlay.centreline_m,
		" per_route=",overlay.routes," apply_ms=%.2f"%((Time.get_ticks_usec()-clock)/1000.0))
	_check(overlay.matched_rows>=1850 and overlay.centreline_m>=99_000.0
		and overlay.routes.get("I-490",0.0)>45_000.0 and overlay.routes.get("I-390",0.0)>19_000.0
		and overlay.routes.get("I-590",0.0)>13_000.0,"not a showcase: most primary interstates have official coverage")
	_check(Lanes.apply(map._roads).matched_rows==0,"second application preserves existing explicit profiles")
	var altered:=0
	var bad_direction:=0
	var grade_changes:=0
	var no_credit:=0
	for rows:Array in map._roads.values():
		for row:Array in rows:
			if row[7] not in Lanes.ROUTES:
				if Lanes.has(row):
					altered+=1
				continue
			var prior:Array=before.get(_edge(row),[])
			if prior.is_empty() or prior[0]!=row[4] or prior[1]!=row[5] or prior[2]!=row[8]:
				grade_changes+=1
			if not Lanes.has(row):
				continue
			var code:=Kit.paint_code(row)
			if signi(code)!=(1 if row[8]=="FT" else -1):
				bad_direction+=1
			if not Lanes.sample(row,.5).allow_credit:
				no_credit+=1
	print("ROCHESTER_HIGHWAY_GUARDS fallback_midpoints=",no_credit)
	_check(altered==0 and bad_direction==0 and grade_changes==0,"inventory cannot rewrite direction, grade, or other streets")

	map._grade=Map.TerrainGrade.new()
	map._grade.prepare_cut_transitions(map._roads)
	map._vertical_alignment.prepare(map._roads,map._imported_deck_height)
	var top:=Topology.new()
	top.build(map._roads)
	var network:=Network.new()
	network.build(map._roads,top,map._deck_height,Vector2.INF)
	var test_view:=Vector2(78.0,177.5)
	var east:=_closest(map._roads,test_view,"I-490","442396633")
	var west:=_closest(map._roads,Vector2(78.0,163.0),"I-490","442396623")
	_check(Lanes.has(east) and Lanes.has(west),"both separate I-490 Exchange tracks have RIS lane data")
	var east_mid:=Lanes.sample(east,.33)
	var west_mid:=Lanes.sample(west,.65)
	_check(east_mid.inventory_lanes==4 and west_mid.inventory_lanes==4,"real downtown I-490 has four lanes on each deck")
	_check(absf(east_mid.paint_span*.5-3.6576)<0.045 or absf(west_mid.paint_span*.5-3.6576)<0.045,
		"12-foot official travel width is retained outside tapered approaches")
	var eb:=Sections.sample(east,top,network,map._deck_height,Vector2(0.0,80.0),{})
	var wb:=Sections.sample(west,top,network,map._deck_height,Vector2(0.0,51.0),{})
	_build("EastLaneFixture",eb,Kit.paint_code(east))
	_build("WestLaneFixture",wb,Kit.paint_code(west))
	var northbound:=_find_count(map._roads,"I-390",3)
	var eastbelt:=_find_count(map._roads,"I-590",3)
	_check(not northbound.is_empty() and not eastbelt.is_empty(),"I-390 and I-590 both include inventory-backed three-lane pavement")

	# A real continuous source row across a tile seam must have equal
	# corresponding edge positions, not only equal centerline heights.
	var east_before:=_closest(map._roads,Vector2(253.0,204.4),"I-490","437632785")
	var east_after:=_closest(map._roads,Vector2(274.0,206.1),"I-490","437632785")
	var sections1:=Sections.sample(east_before,top,network,map._deck_height,Vector2(0.0,18.0),{})
	var sections2:=Sections.sample(east_after,top,network,map._deck_height,Vector2(18.0,43.0),{})
	var p:=Vector2(256.0,204.64)
	var s1:=_at(sections1,p)
	var s2:=_at(sections2,p)
	var err:=maxf(Vector3(s1.left).distance_to(s2.left),Vector3(s1.right).distance_to(s2.right))
	_check(err<.015,"both collision and visible widths weld at I-490's x=256 streaming seam (%.4f m)"%err)

	await get_tree().physics_frame
	await get_tree().physics_frame
	var probe_err:=0.0
	var expected_hits:=0
	for data_:Array in [[eb,&"EastLaneFixture"],[wb,&"WestLaneFixture"]]:
		var road:Array=data_[0]
		var center:=int(road.size()/2.0)
		var a:Dictionary=road[center-1]
		var b:Dictionary=road[center]
		var pivot:=Vector3(a.mid).lerp(b.mid,.5)
		var left:=Vector3(a.left).lerp(b.left,.5)
		var right:=Vector3(a.right).lerp(b.right,.5)
		# The new outer lanes are collidable well outside the former 5.1-m
		# half-width. Edge hits use the same emitted triangle mesh as the paint.
		for edge:Vector3 in [left,right]:
			var real:=pivot.lerp(edge,.78)
			if real.distance_to(pivot)<=5.25:
				continue
			var hit:=_hit(real)
			if not hit.is_empty() and hit.collider.name==data_[1]:
				expected_hits+=1
				probe_err=maxf(probe_err,absf(hit.position.y-real.y))
	_check(expected_hits>=3 and probe_err<.045,"wider outer lanes render and collide, with distinct I-490 courses (%d hits)"%expected_hits)
	map.free()
	get_tree().quit(1 if _failures else 0)


func _edge(r:Array)->String:
	return "%s:%s:%s:%s:%s"%[r[9],r[0],r[1],r[2],r[3]]


func _closest(roads:Dictionary,p:Vector2,route:String,id:String)->Array:
	var best:=INF
	var out:=[]
	for rows:Array in roads.values():
		for row:Array in rows:
			if row[7]!=route or str(row[9])!=id:
				continue
			var a:=Vector2(row[0],row[1])
			var b:=Vector2(row[2],row[3])
			var d:=p.distance_squared_to(Geometry2D.get_closest_point_to_segment(p,a,b))
			if d<best:
				best=d
				out=row
	return out


func _find_count(roads:Dictionary,route:String,count:int)->Array:
	for rows:Array in roads.values():
		for row:Array in rows:
			if row[7]==route and Lanes.has(row) and Lanes.sample(row,.5).inventory_lanes==count:
				return row
	return []


func _at(sections:Array,p:Vector2)->Dictionary:
	var d:=INF
	var nearest:Dictionary={}
	for frame:Dictionary in sections:
		var at:=Vector3(frame.mid)
		var error:=p.distance_squared_to(Vector2(at.x,at.z))
		if error<d:
			d=error
			nearest=frame
	return nearest


func _build(label:String,parts:Array,style:float)->void:
	var top:=SurfaceTool.new()
	var face:=SurfaceTool.new()
	top.begin(Mesh.PRIMITIVE_TRIANGLES)
	face.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(1,parts.size()):
		Sections.emit_strip(top,face,parts[i-1],parts[i],Vector3.ZERO,style,.65)
	var mesh:=top.commit()
	var solid:=StaticBody3D.new()
	solid.name=label
	var collider:=CollisionShape3D.new()
	collider.shape=mesh.create_trimesh_shape()
	solid.add_child(collider)
	add_child(solid)
	var m:=mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV2] as PackedVector2Array
	var style_matches:=0
	for uv:Vector2 in m:
		var n:=(absi(roundi(uv.y))>>3)&7
		if n==4 and absf(uv.x-.68-7.3152)<.075:
			style_matches+=1
	_check(style_matches>0,label+" encodes four marked lanes and three separators in existing shader coordinates")


func _hit(at:Vector3)->Dictionary:
	var q:=PhysicsRayQueryParameters3D.create(at+Vector3.UP*2.0,at-Vector3.UP*2.0,1)
	return get_world_3d().direct_space_state.intersect_ray(q)


func _check(ok:bool,msg:String)->void:
	if ok:
		print("PASS ",msg)
	else:
		_failures+=1
		push_error("FAIL "+msg)
