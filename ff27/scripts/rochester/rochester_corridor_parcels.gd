## Authored parcels for one corridor, bound to the same versioned roads that
## the production map streams. Never import assessment polygons or addresses.
extends RefCounted

const Buildings = preload("res://ff27/scripts/rochester/rochester_building_pilot.gd")
const RoadFinish = preload("res://ff27/scripts/roads/rochester_surface_kit.gd")
const Sections := preload("res://ff27/scripts/roads/rochester_road_sections.gd")
const Audit := preload("res://ff27/scripts/roads/road_geometry_auditor.gd")
const Walks = preload("res://ff27/scripts/roads/rochester_sidewalk_ribbons.gd")
const ID := "south-broad-v1"
const EPOCH := 1
const TILE := 256.0
const GRID := 24.0
const CELL := Rect2(335.0,-401.0,270.0,312.0)
# A no-building control at the South Avenue I-490 onramp: no freeway-frontage
# generation. This authored pilot does not replace the entire city generator.
const RAMP_CONTROL := Rect2(401.0,132.0,82.0,114.0)
const RAMP_CROSSING_CONTROL := Rect2(486.0,361.0,53.0,80.0)
const RIVER_RESERVE := Rect2(185.0,-223.0,155.0,63.0)
const BUILDABLE_MARGIN := 0.55
const TILE_EDGE_PAD := 1.5
const LOT_CAP := 24
const FRONTAGE_RESERVATION_SIDE_M := 2.6
const FRONTAGE_RESERVATION_BACK_M := 8.0
const RIVERFRONT_ZONE := &"south_broad_riverfront"
const MIDTOWN_ZONE := &"south_broad_midtown"
const RIVERFRONT_STYLES := [&"brick_office",&"stone_civic",&"storefront"]
const MIDTOWN_STYLES := [&"brick_office",&"stone_civic",&"glass_office",&"storefront"]
# Source way ID, side of baked local direction, location/design module, spacing.
# This is intentionally authored street wall, not municipal parcel subdivisions.
const FRONTAGES := [
	["437631564",-1,"south_north_w",24.0],["437631564",1,"south_north_e",22.0],
	["437631914",-1,"south_w",23.0],["437631914",1,"south_e",24.0],
	["437631563",-1,"broad_n",23.5],["800009975",1,"broad_s",21.5],
	["438237671",-1,"broad_e_n",24.0],["438237671",1,"broad_e_s",20.5],
]


static func compile(road_manifest: Dictionary, source_sha256: String, roads: Dictionary,
		sample_sections: Callable, junctions_by_tile: Dictionary, landmarks: Array,
		ground: Callable) -> Dictionary:
	var result := {"by_tile": {}, "accepted": [], "blocked": {}, "protected_pieces": 0, "reserve_rects": []}
	if road_manifest.get("id") != ID or int(road_manifest.get("geometry_epoch",0)) != EPOCH 			or source_sha256.length()!=64 or road_manifest.get("base_sha256") != source_sha256 			or not sample_sections.is_valid() or not ground.is_valid():
		return result
	var bindings := {}
	for path: Dictionary in road_manifest.get("paths",[]):
		for segment: Array in path.get("segments",[]):
			if segment.size()>=10:
				bindings[str(segment[7])] = true
	for id: Variant in road_manifest.get("frontage_bindings",[]):
		if id is String:
			bindings[id] = true
	if bindings.is_empty():
		return result
	var envelope := _envelope(roads,sample_sections,junctions_by_tile)
	if envelope.pieces <= 0:
		return result
	result.reserve_rects = [RAMP_CONTROL,RAMP_CROSSING_CONTROL,RIVER_RESERVE]
	for structure: Dictionary in road_manifest.get("structures",[]):
		var start: Array = structure.get("from",[])
		var end: Array = structure.get("to",[])
		var half: float = float(structure.get("half_width_m",0.0))
		if start.size()!=2 or end.size()!=2 or half<=0.0 or half>20.0:
			continue
		var a := Vector2(start[0],start[1])
		var b := Vector2(end[0],end[1])
		var normal := Vector2(-(b-a).y,(b-a).x).normalized()*(half+4.0)
		_add(envelope,PackedVector2Array([a+normal,b+normal,b-normal,a-normal]))
	result.protected_pieces = envelope.pieces
	for frontage: Array in FRONTAGES:
		var source_id: String = frontage[0]
		if not bindings.has(source_id):
			continue
		for track: Dictionary in envelope.tracks.get(source_id,[]):
			if not bool(track.at_grade):
				continue
			var reference: Array = track.sections
			var start_station: float = reference.front().station
			var end_station: float = reference.back().station
			var direction := 1.0 if end_station>=start_station else -1.0
			var spacing: float = frontage[3]
			var span := absf(end_station-start_station)
			if span+0.001<spacing*0.66:
				continue
			for j in range(maxi(1,floori(span/spacing))):
				var station := lerpf(start_station,end_station,(j+0.5)/maxf(1.0,floorf(span/spacing)))
				var id := StringName("south_broad_%s_%04d" % [frontage[2],roundi(station*10.0)])
				var section := _at_station(reference,station,direction)
				if section.is_empty():
					continue
				var placement := _place(id,section,int(frontage[1]),envelope.index,landmarks,ground,result.accepted)
				if not placement.ok:
					result.blocked[id]=placement.reason
					continue
				var lot: Array = placement.lot
				if not result.by_tile.has(placement.tile):
					result.by_tile[placement.tile] = []
				result.by_tile[placement.tile].append(lot)
				result.accepted.append(placement)
				if result.accepted.size()>=LOT_CAP:
					return result
	return result


static func _envelope(roads: Dictionary, sample_sections: Callable, junctions: Dictionary,
		zone:Rect2=Rect2(), include_frontages:=true) -> Dictionary:
	if not zone.has_area():
		zone=CELL.grow(82.0)
	var built := {"index": {}, "tracks": {}, "pieces": 0}
	for tx in range(floori(zone.position.x/TILE), ceili(zone.end.x/TILE)):
		for ty in range(floori(zone.position.y/TILE), ceili(zone.end.y/TILE)):
			var key := "%d,%d" % [tx,ty]
			for row: Array in roads.get(key,[]):
				var src_a := Vector2(row[0],row[1])
				var src_b := Vector2(row[2],row[3])
				if not zone.intersects(Rect2(src_a.min(src_b),(src_a-src_b).abs()).grow(18.0),true):
					continue
				var sections: Array = sample_sections.call(row)
				if sections.size()<2:
					# Degenerate or trimmed roads still own their street reserve.
					var width := float(row[6])+2.5
					var offset := Vector2(src_b.y-src_a.y,src_a.x-src_b.x).normalized()*width
					_add(built,PackedVector2Array([src_a+offset,src_b+offset,src_b-offset,src_a-offset]))
					continue
				for j in range(1,sections.size()):
					var a:=Sections.for_strip(sections[j-1],sections[j])
					var b:=Sections.for_strip(sections[j],sections[j-1])
					var walk := Walks.WALK_WIDTH if RoadFinish.eligible_walk(row) else 0.0
					# Project the real mitered road/walk sections conservatively.
					# The existing ribbon cuts back sidewalks near openings; using
					# their full width here can reject lots but never invite overlap.
					var ext := walk+0.73
					var poly := Geometry2D.convex_hull(PackedVector2Array([
						_edge(a,1,ext),_edge(b,1,ext),_edge(b,-1,ext),_edge(a,-1,ext)
					]))
					if poly.size()>3:
						poly.resize(poly.size()-1) # convex_hull repeats its first vertex
						var lo:=minf(minf(a.left.y,a.right.y),minf(b.left.y,b.right.y))
						var hi:=maxf(maxf(a.left.y,a.right.y),maxf(b.left.y,b.right.y))
						_add(built,poly,str(row[7]),str(row[9]),lo-0.45,hi+4.8)
				var id := str(row[9])
				if include_frontages and FRONTAGES.any(func(item: Array) -> bool: return item[0]==id):
					if not built.tracks.has(id):
						built.tracks[id]=[]
					built.tracks[id].append({"sections":sections,"at_grade":absf(row[4])<0.1 and absf(row[5])<0.1})
			for patch: Dictionary in junctions.get(key,[]):
				var faces: PackedVector3Array = patch.get("faces",PackedVector3Array())
				if faces.size()<3:
					continue
				var points := PackedVector2Array()
				var low:=INF
				var high:=-INF
				for v in faces:
					low=minf(low,v.y)
					high=maxf(high,v.y)
					points.append(Vector2(v.x,v.z))
					# Corner apron may wrap outside its asphalt convex hull.
					for direction: Vector2 in [Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN]:
						points.append(Vector2(v.x,v.z)+direction*(Walks.WALK_WIDTH+0.85))
				var hull := Geometry2D.convex_hull(points)
				hull.resize(hull.size()-1)
				_add(built,hull,"junction and sidewalk",key,low-0.45,high+4.8)
	return built


static func _edge(section: Dictionary, side: int, add_metres: float) -> Vector2:
	var outer: Vector3 = section.left if side>0 else section.right
	var inner: Vector3 = section.right if side>0 else section.left
	var scale := add_metres*0.5/maxf(float(section.width),0.1)
	return Vector2(outer.x,outer.z)+Vector2(outer.x-inner.x,outer.z-inner.z)*scale


static func _at_station(sections: Array, station: float, direction: float) -> Dictionary:
	for i in range(1,sections.size()):
		var a: Dictionary = sections[i-1]
		var b: Dictionary = sections[i]
		if (station-float(a.station))*direction < -0.0001 or (float(b.station)-station)*direction < -0.0001:
			continue
		var mid_a := _xz(a.mid)
		var mid_b := _xz(b.mid)
		if mid_a.distance_squared_to(mid_b)<0.002:
			continue
		var t := clampf(inverse_lerp(float(a.station),float(b.station),station),0.0,1.0)
		return {"mid":mid_a.lerp(mid_b,t),"travel":mid_a.direction_to(mid_b),
			"plus":_edge(a,1,Walks.WALK_WIDTH).lerp(_edge(b,1,Walks.WALK_WIDTH),t),
			"minus":_edge(a,-1,Walks.WALK_WIDTH).lerp(_edge(b,-1,Walks.WALK_WIDTH),t)}
	return {}


static func _place(id: StringName, section: Dictionary, side: int, index: Dictionary,
		landmarks: Array, ground: Callable, prior: Array) -> Dictionary:
	var key := str(id).hash()
	var curb: Vector2 = section.plus if side>0 else section.minus
	var road: Vector2 = section.mid
	# Two authored visual zones, informed by municipal CCD point labels only.
	# This split is not and must never be presented as the legal GIS boundary.
	var riverfront := curb.x < 414.0
	var palette: Array = RIVERFRONT_STYLES if riverfront else MIDTOWN_STYLES
	var zone := RIVERFRONT_ZONE if riverfront else MIDTOWN_ZONE
	var style: StringName = palette[posmod(key,palette.size())]
	var width := 12.5 + float(posmod(key,17))*0.37
	var depth := 12.0 + float(posmod(key,19))*0.51
	var height := (7.3 if style==&"storefront" else (11.0 if riverfront else 16.3))
	height += float(posmod(key,22))*(0.26 if riverfront else 0.53)
	var outward := (curb-road).normalized()
	var direction: Vector2 = section.travel
	# Face the real road even when the index contains a reversed carriageway.
	var yaw := -direction.angle()
	if (Basis(Vector3.UP,yaw)*Vector3.FORWARD).dot(Vector3(-outward.x,0.0,-outward.y)) < 0.0:
		yaw += PI
	var center := curb + outward*(depth/2.0+float(posmod(key,13))*0.1+1.9)
	var tile := Vector2i(floori(center.x/TILE),floori(center.y/TILE))
	var size := Vector3(width,height,depth)
	var footprint := Buildings.corners(center,Vector2(width,depth)+Vector2.ONE*(Buildings.FACADE_PAD_M+BUILDABLE_MARGIN)*2.0,yaw)
	var bounds := _bounds(footprint)
	if not CELL.encloses(bounds):
		return {"ok":false,"reason":"outside authored corridor"}
	if not Rect2(Vector2(tile)*TILE,Vector2.ONE*TILE).grow(-TILE_EDGE_PAD).encloses(bounds):
		return {"ok":false,"reason":"tile boundary"}
	if RIVER_RESERVE.intersects(bounds,true) or RAMP_CONTROL.intersects(bounds,true) \
			or RAMP_CROSSING_CONTROL.intersects(bounds,true):
		return {"ok":false,"reason":"crossing or ramp reserve"}
	if Buildings.reserved_for_landmark(bounds.get_center(),bounds.size*0.5,landmarks):
		return {"ok":false,"reason":"landmark reserve"}
	if intersects_index(footprint,index):
		return {"ok":false,"reason":"cooked asphalt/curb/sidewalk"}
	for item: Dictionary in prior:
		if item.bounds.intersects(bounds,true) and not Geometry2D.intersect_polygons(footprint,item.footprint).is_empty():
			return {"ok":false,"reason":"other accepted lot"}
	var ymin := INF
	var ymax := -INF
	for p in footprint:
		var y := float(ground.call(p))
		if not is_finite(y):
			return {"ok":false,"reason":"invalid grade"}
		ymin = minf(ymin,y)
		ymax = maxf(ymax,y)
	if ymax-ymin>2.5:
		return {"ok":false,"reason":"foundation slope"}
	# Keep the adjacent façade line and the immediate service/rear strip
	# intentional, but leave unoccupied blocks outside this lot untouched.
	var block := Buildings.corners(center+outward*FRONTAGE_RESERVATION_BACK_M*0.5,
		Vector2(width+FRONTAGE_RESERVATION_SIDE_M*2.0,depth+FRONTAGE_RESERVATION_BACK_M),yaw)
	return {"ok":true,"tile":tile,"lot":[id,center,size,yaw,style,zone],
		"bounds":bounds,"footprint":footprint,"reservation":block,"curb":curb,"road":road}


static func intersects_index(poly: PackedVector2Array, index: Dictionary) -> bool:
	return not first_conflict(poly,index).is_empty()


# Both generated corridor parcels and authored skyline sites use the same
# grid and polygon intersection. At-grade parcels conservatively own x/z;
# a named building can legitimately stand above a sufficiently deep tunnel.
static func first_conflict(poly:PackedVector2Array,index:Dictionary,low:float=-INF,high:float=INF)->Array:
	var bounds:=_bounds(poly)
	for key in _cells(bounds):
		for row:Array in index.get(key,[]):
			if high<=row[4] or low>=row[5] or not bounds.intersects(row[0],true):
				continue
			if not Geometry2D.intersect_polygons(poly,row[1]).is_empty():
				return row
	return []


static func _add(output: Dictionary,poly:PackedVector2Array,label:="protected infrastructure",
		source:="",low:float=-INF,high:float=INF) -> void:
	if poly.size()<3:
		return
	var bounds := _bounds(poly)
	var value := [bounds,poly,label,source,low,high]
	for key in _cells(bounds):
		if not output.index.has(key):
			output.index[key] = []
		output.index[key].append(value)
	output.pieces+=1


static func _cells(rect: Rect2) -> Array[Vector2i]:
	var out: Array[Vector2i]=[]
	for x in range(floori(rect.position.x/GRID),floori(rect.end.x/GRID)+1):
		for y in range(floori(rect.position.y/GRID),floori(rect.end.y/GRID)+1):
			out.append(Vector2i(x,y))
	return out


static func _bounds(poly: PackedVector2Array) -> Rect2:
	var bounds := Rect2(poly[0],Vector2.ZERO)
	for p in poly:
		bounds = bounds.expand(p)
	return bounds


static func _xz(v: Vector3) -> Vector2:
	return Vector2(v.x,v.z)


## Compile authored, fixed-position sites *before* procedural parcels and
## rendering. Never "snap" a civic landmark across a road or silently mutate
## its authoring definition. Rejected sites remain in the source and DEV map.
static func compile_fixed_sites(sites:Array,roads:Dictionary,sample:Callable,junctions:Dictionary,
		ground:Callable,wet:Callable=Callable())->Dictionary:
	var accepted:=[]
	var findings:=[]
	var registry:={"index":{},"pieces":0}
	for site:Array in sites:
		var center:Vector2=site[0]
		var size:Vector3=site[1]
		var label:String=str(site[2])
		var poly:=Buildings.corners(center,Vector2(size.x,size.z),0.0)
		var bottom:float=ground.call(center)
		var top:=bottom+size.y
		var area:=_bounds(poly)
		# Include neighboring source tiles whose wide geometry reaches this
		# plot. Only a limited number of nearby rows need full cooked sections.
		var grid:=_envelope(roads,sample,junctions,area.grow(64.0),false)
		var veto:=site_conflict(poly,bottom,top,grid.index,registry.index,wet)
		if not veto.is_empty():
			var conflict:String=veto.label
			var source:String=veto.source
			var message:="Hand-placed %s intersects %s%s; not mounted or reserved. Correct its authored site."%[
				label,conflict," ("+source+")" if not source.is_empty() else ""]
			findings.append(Audit._issue("landmark_conflict","warning",center,label,source,1.0,0.0,"",message,100.0,
				{"id":"shared-city-parcel-grid","basis":"Game civic right-of-way / plot occupancy, not legal zoning."}))
			continue
		accepted.append(site)
		_add(registry,poly,label,"landmark",bottom,top)
	return {"accepted":accepted,"issues":findings,"occupied":registry.index}


static func site_conflict(poly:PackedVector2Array,low:float,high:float,road_grid:Dictionary,
		occupied:Dictionary,wet:Callable)->Dictionary:
	var hit:=first_conflict(poly,road_grid,low,high)
	if hit.is_empty():
		hit=first_conflict(poly,occupied,low,high)
	if not hit.is_empty():
		return {"label":hit[2],"source":hit[3]}
	var area:=_bounds(poly)
	if RAMP_CONTROL.intersects(area) or RAMP_CROSSING_CONTROL.intersects(area):
		return {"label":"reserved ramp crossing","source":""}
	if RIVER_RESERVE.intersects(area) or (wet.is_valid() and wet.call(poly)):
		return {"label":"water / river reserve","source":""}
	return {}
