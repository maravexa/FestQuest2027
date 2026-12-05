## Places simulated lamps at unlit, validated ground-level street junctions.
## It is a game-coverage policy, not a lights survey or photometric design.
extends RefCounted

const Sidewalks := preload("res://ff27/scripts/roads/rochester_sidewalk_corners.gd")
const RoadKit := preload("res://ff27/scripts/roads/rochester_surface_kit.gd")
# Supplemental City records queried by source ID on 2026-12-05.
# Fixed coordinates still undergo live lane/building/grade exclusion.
const CITY_REAR_CHECK := {
	Vector2i(-21422,-24854): [[26468,Vector2(-207.817,-262.223),"West Main Street"]],
	Vector2i(-2700,-30161): [[15892,Vector2(-31.423,-289.740),"West Main Street"],
		[15891,Vector2(-16.913,-293.369),"West Main Street"]],
	Vector2i(-14343,-26878): [[15878,Vector2(-135.679,-260.806),"West Main Street"],
		[15879,Vector2(-154.201,-277.286),"West Main Street"]],
	Vector2i(207760,37140): [[19731,Vector2(2069.393,375.938),"Park Avenue"]],
	Vector2i(215062,39296): [[9128,Vector2(2160.174,403.406),"Park Avenue"],
		[9125,Vector2(2162.836,385.787),"Oxford Street"]],
}
const COVER_M := 10.0 # At the meaningful core of a projected streetlight footprint.
const POLE_SETBACK_M := 0.45
const MIN_ROAD_CLEARANCE_M := 0.33
const SLICE_USEC := 2800


func build(map: Node3D, owner: Node3D, physical: RefCounted, first: int) -> Dictionary:
	var report := {"eligible":0,"covered":0,"added":0,"surveyed_extensions":0,"manual_review":0,"max_slice_ms":0.0,"setup_ms":0.0,"review_points":[]}
	var map_tree := map.get_tree()
	var slice_begin := Time.get_ticks_usec()
	# Sort the keys for reproducible fixture selection independent of source order.
	var keys: Array = map._network_junctions.by_tile.keys()
	keys.sort()
	for tile: String in keys:
		for patch: Dictionary in map._network_junctions.by_tile[tile]:
			if Time.get_ticks_usec()-slice_begin>=SLICE_USEC:
				_note_slice(report,slice_begin)
				await map_tree.process_frame
				if not is_instance_valid(map) or not is_instance_valid(owner) or not owner.is_inside_tree():
					return {}
				slice_begin=Time.get_ticks_usec()
			if not _eligible(patch):
				continue
			report.eligible+=1
			var at: Vector3=patch.center
			if _covered(at,owner):
				report.covered+=1
				continue
			var site := _find_position(map,patch,physical)
			var inferred := not site.is_empty()
			if not inferred:
				site=_surveyed_position(map,at,physical)
			if site.is_empty():
				report.manual_review+=1
				report.review_points.append([snappedf(at.x,0.01),snappedf(at.z,0.01)])
				continue
			var base: Vector3=site.base
			var out: Vector3=site.out
			var cell := Vector2i(floori(base.x/owner.CELL_M),floori(base.z/owner.CELL_M))
			var number: int=owner._fixtures.size()
			var fixture: Dictionary={"base":base,"head":base+Vector3.UP*owner.POLE_HEIGHT_M-out*owner.OUTREACH_M,
				"outward":out,"cell":cell,"street":site.street,"elevated":false,"level":0.0,
				"junction":at,"provenance":"game_intersection_fill" if inferred else "city_intersection_extension"}
			if not inferred:
				fixture.city_id=site.city_id
				fixture.waterfront=false
				fixture.support_verified=false # City point, simulated luminaire prototype.
				report.surveyed_extensions+=1
			owner._fixtures.append(fixture)
			var ids: Array=owner._cell_ids.get_or_add(cell,[])
			ids.append(number)
			report.added+=1
	_note_slice(report,slice_begin)
	report.fixture_start=first
	return report


static func _note_slice(report: Dictionary, started: int) -> void:
	var span:=float(Time.get_ticks_usec()-started)*0.001
	report.setup_ms+=span
	report.max_slice_ms=maxf(report.max_slice_ms,span)


static func _eligible(patch: Dictionary) -> bool:
	if int(patch.ports)<3 or patch.corners.is_empty():
		return false
	var names := {}
	for arc: Dictionary in patch.corners:
		var row: Array=arc.start_row
		var route:=str(row[7])
		if absf(float(row[4]))>0.10 or absf(float(row[5]))>0.10 or _excluded(route):
			return false
		names[route]=true
	return names.size()>1


static func _excluded(route: String) -> bool:
	return route.is_empty() or route.begins_with("I-") or route.begins_with("Exit") 		or route.begins_with("Ramp") or route.begins_with("to ") or route=="Unnamed"


static func _covered(at: Vector3, owner: Node3D) -> bool:
	var flat:=Vector2(at.x,at.z)
	var cell:=Vector2i((flat/owner.CELL_M).floor())
	for x in range(-1,2):
		for z in range(-1,2):
			for id: int in owner._cell_ids.get(cell+Vector2i(x,z),[]):
				var f: Dictionary=owner._fixtures[id]
				# Upper structure lights never satisfy a ground intersection.
				if f.elevated or absf(float(f.base.y)-at.y)>2.6:
					continue
				if flat.distance_squared_to(Vector2(f.head.x,f.head.z))<=COVER_M*COVER_M:
					return true
	return false


static func _surveyed_position(map:Node3D, center:Vector3, physical:RefCounted)->Dictionary:
	var target:=Vector2(center.x,center.z)
	var sites: Array=CITY_REAR_CHECK.get(Vector2i((target*100.0).round()),[])
	if sites.is_empty():
		return {}
	var roads := _nearby_rows(map,target)
	var footprints := _nearby_buildings(map,target)
	for row:Array in sites:
		var p:Vector2=row[1]
		# Retain authentic setback. The lens's projected spread can reach an
		# adjacent crossing from up to 12 m; do not move a recorded pole inward.
		var out:=target.direction_to(p)
		if target.distance_to(p-out*3.45)>12.0 or map._bridge_wet(p) or not _clearances(p,roads,footprints):
			continue
		var ground:float=physical.sample(p)
		if not is_finite(ground) or absf(ground-center.y)>1.9:
			continue
		return {"base":Vector3(p.x,ground,p.y),"out":Vector3(out.x,0,out.y),"street":row[2],"city_id":int(row[0])}
	return {}


static func _find_position(map: Node3D, patch: Dictionary, physical: RefCounted) -> Dictionary:
	var center: Vector3=patch.center
	var flat:=Vector2(center.x,center.z)
	var rows := _nearby_rows(map,flat)
	var footprints := _nearby_buildings(map,flat)
	var best := {}
	var best_score := INF
	for arc: Dictionary in patch.corners:
		var place_on_walk:=RoadKit.eligible_walk(arc.start_row) and RoadKit.eligible_walk(arc.end_row)
		var sections: Array=Sidewalks.sections(arc) if place_on_walk else []
		var path: PackedVector3Array=arc.edge
		# Test the centre of a curb return before its ends (crosswalk approaches).
		# In the suburbs use the same compiled edge but an unpaved verge setback.
		for portion: float in [0.50,0.32,0.68,0.16,0.84]:
			var i:=clampi(roundi((path.size()-1)*portion),0,path.size()-1)
			var edge: Vector3=path[i]
			var rim: Vector3=sections[i].outer if not sections.is_empty() else edge
			var out:=Vector2(rim.x-edge.x,rim.z-edge.z).normalized()
			if out==Vector2.ZERO:
				out=flat.direction_to(Vector2(edge.x,edge.z))
			if out==Vector2.ZERO:
				continue
			for move: float in [0.0,0.6,1.2]:
				var candidate:=Vector2(rim.x,rim.z)+out*((POLE_SETBACK_M if not sections.is_empty() else 1.15)+move)
				var inward:=flat.direction_to(candidate)
				var head:=candidate-inward*3.45
				var head_d2:=head.distance_squared_to(flat)
				var score:=head_d2+move*3.0+absf(portion-0.5)*10.0
				if score>=best_score or head_d2>COVER_M*COVER_M or map._bridge_wet(candidate) 						or map._reserve_rochester_landmark(candidate,Vector2.ONE*0.3) 						or not _clearances(candidate,rows,footprints):
					continue
				var y: float=physical.sample(candidate)
				if not is_finite(y) or absf(y-center.y)>1.9:
					continue
				# The lamp is aimed across the junction, not along the footway.
				best_score=score
				best={"base":Vector3(candidate.x,y,candidate.y),"out":Vector3(inward.x,0,inward.y),
					"street":str(arc.start_row[7])}
	return best


static func _nearby_rows(map: Node3D, p: Vector2) -> Array:
	var rows := []
	var search := Rect2(p-Vector2.ONE*30.0,Vector2.ONE*60.0)
	var lo: Vector2i=map._tile_for(search.position)
	var hi: Vector2i=map._tile_for(search.end)
	for x in range(lo.x,hi.x+1):
		for z in range(lo.y,hi.y+1):
			for row: Array in map._roads.get("%d,%d"%[x,z],[]):
				if absf(float(row[4]))>0.10 and absf(float(row[5]))>0.10:
					continue
				var a:=Vector2(row[0],row[1])
				var b:=Vector2(row[2],row[3])
				var r:=float(row[6])+MIN_ROAD_CLEARANCE_M
				if Rect2(a.min(b),(b-a).abs()).grow(r).intersects(search):
					rows.append([a,b,r*r])
	return rows


static func _nearby_buildings(map: Node3D,p: Vector2) -> Array:
	var footprints := []
	var lo: Vector2i=map._tile_for(p-Vector2.ONE*53.0)
	var hi: Vector2i=map._tile_for(p+Vector2.ONE*53.0)
	for x in range(lo.x,hi.x+1):
		for z in range(lo.y,hi.y+1):
			for row: Array in map._building_coverage.rows_in(Vector2i(x,z)):
				if row.size()!=8:
					continue
				var c:=Vector2(row[0],row[1])
				if c.distance_squared_to(p)<53.0*53.0:
					footprints.append([c,Vector2(row[2],row[3])*0.5+Vector2.ONE*0.6,float(row[4])])
	return footprints


static func _clearances(p: Vector2,rows: Array,footprints: Array) -> bool:
	for r: Array in rows:
		if p.distance_squared_to(Geometry2D.get_closest_point_to_segment(p,r[0],r[1]))<float(r[2]):
			return false
	for b: Array in footprints:
		var center: Vector2=b[0]
		var offset := (p-center).rotated(float(b[2])).abs()
		var half: Vector2=b[1]
		if offset.x<half.x and offset.y<half.y:
			return false
	return true
