## Bounded spatial index for Rochester at-grade terrain shaping.
## This conditions the same USGS terrain for drawing and ground collision.
## It is not survey data and does not alter the measured height array.
extends RefCounted
const NetFit = preload("res://ff27/scripts/rochester/rochester_network_alignment.gd")
const Kit = preload("res://ff27/scripts/roads/rochester_surface_kit.gd")
const MonroeCut = preload("res://ff27/scripts/rochester/rochester_monroe_cut.gd")
const TerrainDetail = preload("res://ff27/scripts/rochester/rochester_terrain_detail.gd")
# The cut tapers at the city boundary; it does not move authored bridge decks.
const CITY_CUT_M := 0.48
const CUT_SEAT_CLEARANCE_M := 0.14

const CELL := 16.0
const TILE := 256.0
const SHOULDER_FULL := 8.0
const SHOULDER_FEATHER := 18.0
const ROAD_CLEARANCE := 0.24
const FITTED_ROAD_CLEARANCE := 0.46
# Local embankment follows only fitted at-grade geometry. Unlike surveyed
# bridge profiles this never creates a fill between different topology levels.
const GRADED_FILL_TRIGGER := 0.14
const GRADED_FILL_CAP := 2.4
const GRADED_FILL_SHOULDER := 10.0

var _buckets: Dictionary = {}
var _cut_protection: Dictionary = {}
const PROTECTION_RADIUS := 18.0
const GEOMETRY_SAMPLE_M := 2.0
const NORMAL_SAMPLE_M := 8
const DETAIL_NORMAL_M := 4
const DETAIL_GUARD_M := 12.0
const DETAIL_RELEASE_M := 30.0
const PLAYTEST_DETAIL := [Vector2(-108,-275),Vector2(2100,370)]
const DETAIL_RADIUS_M := 290.0
var _fine_tiles: Dictionary = {}
var _terrain_detail := TerrainDetail.new()
var _detail_protection: Dictionary = {}
var _surface_finalizer: Callable
var pavement_envelope: RefCounted
var motorway_fork_seat: RefCounted
var parking_parcel: RefCounted
var terrace_trail: RefCounted
var _height_cache: Dictionary = {}
var _normal_cache: Dictionary = {}
var _relief := FastNoiseLite.new()
var _deck_height: Callable
var _elevation: Callable
var _use_rochester_reference := false


static func street_cut(p: Vector2, level: float, route: String) -> float:
	if _protected_route(route):
		return 0.0
	return _unprotected_cut(p)*(1.0-smoothstep(0.0,0.45,absf(level)))


static func _unprotected_cut(p: Vector2) -> float:
	var core := 1.0-smoothstep(1520.0,1950.0,p.length())
	var east := smoothstep(1180.0,1450.0,p.x)*(1.0-smoothstep(3350.0,3820.0,p.x))
	east *= smoothstep(-1250.0,-900.0,p.y)*(1.0-smoothstep(1400.0,1750.0,p.y))
	return CITY_CUT_M*maxf(core,east)


static func _protected_route(route: String) -> bool:
	return Kit.is_numbered_route(route) or route.begins_with("Exit") or route.begins_with("Ramp") or route.begins_with("to ")


func prepare_cut_transitions(roads: Dictionary) -> void:
	# When a protected route and a cut street use the same source port,
	# they must agree on one height. Taper an approach into the original
	# ground alignment instead of rejecting that entire junction.
	var seen := {}
	for rows: Array in roads.values():
		for row: Array in rows:
			if not _protected_route(str(row[7])):
				continue
			for index: int in [0,2]:
				if absf(float(row[4+int(index==2)]))>0.10:
					continue
				var point := Vector2(row[index],row[index+1])
				if street_cut(point,0.0,"")<0.001 or seen.has(point):
					continue
				seen[point] = true
				var lo := _cell(point-Vector2.ONE*PROTECTION_RADIUS)
				var hi := _cell(point+Vector2.ONE*PROTECTION_RADIUS)
				for x in range(lo.x,hi.x+1):
					for z in range(lo.y,hi.y+1):
						_cut_protection.get_or_add(Vector2i(x,z),[]).append(point)


func cut_at(p: Vector2,level: float,route: String) -> float:
	return _protect_cut(p,street_cut(p,level,route))


func _protect_cut(p: Vector2, cut: float) -> float:
	if cut<0.001:
		return 0.0
	var here := _cell(p)
	if not _cut_protection.has(here):
		return cut
	var min_dist := PROTECTION_RADIUS*PROTECTION_RADIUS
	for point: Vector2 in _cut_protection[here]:
		min_dist=minf(min_dist,p.distance_squared_to(point))
	return cut*smoothstep(0.0,PROTECTION_RADIUS*PROTECTION_RADIUS,min_dist)


func configure_detail(tier: int, base_hash: String, surface_finalizer: Callable = Callable(),
		file: String = TerrainDetail.PATH) -> bool:
	_surface_finalizer=surface_finalizer
	return _terrain_detail.load_pack(tier,base_hash,file)


func build(roads: Dictionary, heights: Callable, deck: Callable, use_rochester_reference: bool = false, alignment: RefCounted = null) -> void:
	_elevation = heights
	_deck_height = deck
	_use_rochester_reference = use_rochester_reference
	_relief.seed = 42765
	_relief.frequency = 0.061
	_relief.fractal_octaves = 2
	for key: String in roads:
		var parts := key.split(",",false,1)
		var tile := Vector2i(int(parts[0]),int(parts[1]))
		var downtown := (Vector2(tile)*TILE + Vector2(128,128)).distance_squared_to(Vector2(350,-350)) <= 2400.0*2400.0
		for row: Array in roads[key]:
			var route := str(row[7])
			if downtown or route.begins_with("I-") or route.begins_with("S-"):
				_fine_tiles[tile] = true
			var a := Vector2(float(row[0]),float(row[1]))
			var b := Vector2(float(row[2]),float(row[3]))
			if a.distance_squared_to(b) < 0.01:
				continue
			var width := float(row[6])
			var monroe: bool = alignment!=null and alignment.monroe_cut.matches_segment(a,b,route,row[4],row[5])
			# Include elevated decks and all route types in the protection index.
			# The fine survey may be newer than frozen engineered deck heights.
			if _terrain_detail.quality>0:
				_add_detail_guard(a,b,width,monroe)
			var fitted: bool = monroe or (alignment!=null and alignment.intersects_segment(a,b,route,row[4],row[5]))
			var ordinary: bool = alignment!=null and alignment.ordinary.matches_segment(a,b,route,row[4],row[5])
			var fitted_curve:PackedInt32Array=alignment.network_fit.row_curve(a,b,route,row[4],row[5]) if alignment!=null else PackedInt32Array()
			if not fitted and maxf(absf(float(row[4])),absf(float(row[5]))) > 0.001:
				continue
			var marker := a.lerp(b,0.5)
			# The upper profile never depresses ground below a bridge simply
			# because a topology tag changed. A fitted *cut* may seat the land
			# near a formerly elevated row that now approaches the true slope.
			var marker_level := lerpf(float(row[4]),float(row[5]),0.5)
			if not fitted and fitted_curve.is_empty() and float(deck.call(marker,marker_level,route))-float(heights.call(marker.x,marker.y)) > 0.60:
				continue
			var radius := width+SHOULDER_FEATHER
			# When the standard at-grade sampler is in use, the height callback is
			# exactly DEM + .25 - cut, except I-490's separately modeled bridge.
			# Resolve route identity once when reading the GIS, not per projection.
			var hint := [a,b,width,route,Kit.eligible_walk(row),radius*radius,
				not _protected_route(route),route=="I-490" or fitted or ordinary,
				width*width,(width+10.0)*(width+10.0),float(row[4]),float(row[5]),fitted,fitted_curve,1.0/a.distance_squared_to(b),monroe,
				(alignment.repairs.surveyed_ground_bands(row)+alignment.inventory_decks.approach_bands(row)) if alignment!=null else []]
			var start := _cell(a.min(b)-Vector2.ONE*radius)
			var end := _cell(a.max(b)+Vector2.ONE*radius)
			for x in range(start.x,end.x+1):
				for z in range(start.y,end.y+1):
					var bucket_key := Vector2i(x,z)
					if not _buckets.has(bucket_key):
						_buckets[bucket_key] = []
					_buckets[bucket_key].append(hint)


func _add_detail_guard(a: Vector2, b: Vector2, width: float, measured_cut := false) -> void:
	# Rebound bank detail sooner only where the lower pavement and survey
	# agree. NY-31, ramps and all other pavement retain their broad guards.
	var radius := width+DETAIL_RELEASE_M
	var lower := a.min(b)-Vector2.ONE*radius
	var upper := a.max(b)+Vector2.ONE*radius
	var tile_start := Vector2i((lower/TILE).floor())
	var tile_end := Vector2i((upper/TILE).floor())
	var relevant := false
	for z: int in range(tile_start.y,tile_end.y+1):
		for x: int in range(tile_start.x,tile_end.x+1):
			if _terrain_detail.covers(Vector2i(x,z)):
				relevant=true
				break
		if relevant:
			break
	if not relevant:
		return
	var guard := [a,b,pow(width+DETAIL_GUARD_M,2.0),radius*radius]
	if measured_cut:
		guard.append_array([pow(width+3.0,2.0),pow(width+16.0,2.0)])
	var start := _cell(lower)
	var end := _cell(upper)
	for x: int in range(start.x,end.x+1):
		for z: int in range(start.y,end.y+1):
			var key := Vector2i(x,z)
			_detail_protection.get_or_add(key,[]).append(guard)


func _survey_refinement(p: Vector2) -> float:
	if _terrain_detail.quality==0:
		return 0.0
	var residual := _terrain_detail.residual_at(p)
	if residual==0.0:
		return 0.0
	var multiplier := 1.0
	for guard: Array in _detail_protection.get(_cell(p),[]):
		var distance := p.distance_squared_to(Geometry2D.get_closest_point_to_segment(p,guard[0],guard[1]))
		var guarded := float(guard[2])
		var released := float(guard[3])
		if guard.size()>4:
			var w := MonroeCut.weight_at(p.x)
			guarded=lerpf(guarded,guard[4],w)
			released=lerpf(released,guard[5],w)
		if distance <= guarded:
			return 0.0
		if distance < released:
			multiplier=minf(multiplier,smoothstep(guarded,released,distance))
	return residual*multiplier


func is_fine(tile: Vector2i) -> bool:
	return _fine_tiles.has(tile)


func divisions_at(tile: Vector2i) -> int:
	var center := (Vector2(tile)+Vector2(0.5,0.5))*TILE
	var base := 32 if is_fine(tile) else 16
	for place: Vector2 in PLAYTEST_DETAIL:
		if center.distance_squared_to(place) < DETAIL_RADIUS_M*DETAIL_RADIUS_M:
			base=64
			break
	return maxi(base,_terrain_detail.density_at(tile))


func begin_patch() -> void:
	_height_cache.clear()
	_normal_cache.clear()


func sample(p: Vector2) -> float:
	var source := float(_elevation.call(p.x,p.y))
	var result := source
	var fill := source
	var fill_influence := 0.0
	var pavement_limit := INF
	var detail := 1.0
	for hint: Array in _buckets.get(_cell(p),[]):
		var closest := Geometry2D.get_closest_point_to_segment(p,hint[0],hint[1])
		var distance_squared := p.distance_squared_to(closest)
		if distance_squared >= float(hint[5]):
			continue
		if detail>0.0:
			detail=minf(detail,smoothstep(hint[8],hint[9],distance_squared))
		var width := float(hint[2])
		var cut := _protect_cut(closest,_unprotected_cut(closest)) if hint[6] else 0.0
		var is_street: bool = hint[4] and cut>0.10
		var distance := sqrt(distance_squared)
		if is_street and distance>=width+12.0:
			continue
		var deck: float
		var fit_delta := 0.0
		var ground_seat:=false
		if not (hint[16] as Array).is_empty():
			var station:float=(closest-Vector2(hint[0])).dot(Vector2(hint[1])-Vector2(hint[0]))*float(hint[14])
			for band:Vector2 in hint[16]:
				if station>=band.x and station<=band.y:
					ground_seat=true
					break
		var curve:PackedInt32Array=hint[13]
		if _use_rochester_reference and not hint[12] and (not hint[7] or not curve.is_empty()):
			var raw := source if distance_squared==0.0 else float(_elevation.call(closest.x,closest.y))
			if not curve.is_empty():
				fit_delta=NetFit.at_station(curve,(closest-Vector2(hint[0])).dot(Vector2(hint[1])-Vector2(hint[0]))*float(hint[14]))
			deck=raw+0.25-cut+fit_delta
		else:
			var level := 0.0
			if hint[12]:
				var a: Vector2=hint[0]
				var b: Vector2=hint[1]
				level=lerpf(hint[10],hint[11],clampf(a.distance_to(closest)/a.distance_to(b),0.0,1.0))
			deck=float(_deck_height.call(closest,level,hint[3]))
			var rise:=deck-float(_elevation.call(closest.x,closest.y))
			if ground_seat:
				fit_delta=rise # either surveyed ground or a non-deck BIN approach
			elif rise>0.60:
				continue
		var extent := 1.0-smoothstep(width+SHOULDER_FULL,width+SHOULDER_FEATHER,distance)
		var clearance := FITTED_ROAD_CLEARANCE if hint[12] and not ground_seat else ROAD_CLEARANCE
		if hint[15]:
			# Bank toes meet the pavement seat, then rise over a shorter cut
			# shoulder. Do not flatten 8 m of the hillside past the edge.
			var w := MonroeCut.weight_at(closest.x)
			extent=1.0-smoothstep(width+lerpf(SHOULDER_FULL,1.5,w),width+lerpf(SHOULDER_FEATHER,14.0,w),distance)
			clearance=ROAD_CLEARANCE
		if is_street:
			extent=1.0-smoothstep(width+5.0,width+12.0,distance)
			clearance=lerpf(ROAD_CLEARANCE,CUT_SEAT_CLEARANCE_M,smoothstep(width,width+3.0,distance))
		var underside:=deck-clearance
		var bounded_cut := maxf(source-4.5,minf(source,underside))
		result = minf(result,lerpf(source,bounded_cut,extent))
		# A neighboring same-level road retains its own low clearance even
		# if an embankment is feathered into its footprint. No filling on a
		# surveyed deck; its height is still independent of this ground mesh.
		if float(hint[10])==0.0 and float(hint[11])==0.0 and distance<=width+2.0:
			pavement_limit=minf(pavement_limit,underside)
		if fit_delta>GRADED_FILL_TRIGGER and distance<width+GRADED_FILL_SHOULDER:
			var lateral:=1.0-smoothstep(width+2.0,width+GRADED_FILL_SHOULDER,distance)
			var longitudinal:=smoothstep(GRADED_FILL_TRIGGER,0.30,fit_delta)
			var wanted:=clampf(underside,source,source+GRADED_FILL_CAP)
			var influence:=lateral*longitudinal
			if wanted>source:
				fill=maxf(fill,lerpf(source,wanted,influence))
				fill_influence=maxf(fill_influence,influence)
	if fill>source:
		# Cut feathers from a parallel road must not excavate the other
		# carriageway's center. Their crop under the actual lower pavement
		# still wins where two real footprints overlap.
		result=minf(lerpf(result,fill,fill_influence),pavement_limit)
	# Survey grid stays unchanged. Subtle game-authored relief on unpaved land
	# is suppressed around road cuts, so it cannot poke through driving surfaces.
	var ground := result+_survey_refinement(p)+_relief.get_noise_2d(p.x,p.y)*0.21*detail
	if motorway_fork_seat!=null:
		ground=motorway_fork_seat.cap(p,ground)
	if parking_parcel!=null:
		ground=parking_parcel.seat_ground(p,ground)
	return terrace_trail.seat(p,ground) if terrace_trail!=null else ground


# The 2/4/8/16 m geometry taps one world lattice. Cache for one cell only.
# Apply water before stitching: neighboring terraces meet at the exact final
# heights, including where a curved shoreline crosses a mixed-density edge.
func _sample_grid(grid: Vector2i) -> float:
	if not _height_cache.has(grid):
		var point := Vector2(grid)*GEOMETRY_SAMPLE_M
		var height := sample(point)
		height=float(_surface_finalizer.call(point,height)) if _surface_finalizer.is_valid() else height
		_height_cache[grid]=pavement_envelope.cap_grid(grid,height) if pavement_envelope!=null else height
	return _height_cache[grid]


func _normal_grid(grid: Vector2i, step_m: int) -> Vector3:
	var key := Vector3i(grid.x,grid.y,step_m)
	if not _normal_cache.has(key):
		var stride := int(step_m/GEOMETRY_SAMPLE_M)
		var p := grid*stride
		var dx := _sample_grid(p+Vector2i.RIGHT*stride)-_sample_grid(p+Vector2i.LEFT*stride)
		var dz := _sample_grid(p+Vector2i.DOWN*stride)-_sample_grid(p+Vector2i.UP*stride)
		_normal_cache[key]=Vector3(-dx,step_m*2.0,-dz).normalized()
	return _normal_cache[key]


func shading_normal(p: Vector2) -> Vector3:
	var weight := _terrain_detail.normal_weight(p) if _terrain_detail.quality>0 else 0.0
	if weight>0.999:
		return _shading_normal_at(p/DETAIL_NORMAL_M,DETAIL_NORMAL_M)
	var broad := _shading_normal_at(p/NORMAL_SAMPLE_M,NORMAL_SAMPLE_M)
	if weight<=0.0:
		return broad
	return broad.lerp(_shading_normal_at(p/DETAIL_NORMAL_M,DETAIL_NORMAL_M),weight)


func _shading_normal_at(u: Vector2, step_m: int) -> Vector3:
	var g := Vector2i(floori(u.x),floori(u.y))
	var w := u-Vector2(g)
	var a := _normal_grid(g,step_m)
	if w.length_squared() < 0.000001:
		return a
	var b := _normal_grid(g+Vector2i.RIGHT,step_m)
	var c := _normal_grid(g+Vector2i.DOWN,step_m)
	if w.x+w.y <= 1.0:
		return a*(1.0-w.x-w.y)+b*w.x+c*w.y
	return _normal_grid(g+Vector2i(1,1),step_m)*(w.x+w.y-1.0)+b*(1.0-w.y)+c*(1.0-w.x)


# At a heterogeneous boundary, constrain the fine profile to the coarse
# geometric edge. Normals interpolate that same coarse varying, not a second
# smooth curve on the fine side (which would light a continuous mesh as a crack).
func _edge_span(tile: Vector2i, ix: int, iz: int, divisions: int) -> Vector2i:
	if ix==0 or ix==divisions:
		var neighbor := divisions_at(tile+(Vector2i.LEFT if ix==0 else Vector2i.RIGHT))
		if neighbor < divisions:
			var ratio := divisions/neighbor
			var r := iz%ratio
			if r != 0:
				return Vector2i(0,ratio)
	if iz==0 or iz==divisions:
		var neighbor := divisions_at(tile+(Vector2i.UP if iz==0 else Vector2i.DOWN))
		if neighbor < divisions:
			var ratio := divisions/neighbor
			var r := ix%ratio
			if r != 0:
				return Vector2i(ratio,0)
	return Vector2i.ZERO


func vertex_frame(tile: Vector2i, ix: int, iz: int, divisions: int) -> Vector4:
	var stride := int(TILE/GEOMETRY_SAMPLE_M)/divisions
	var p := tile*int(TILE/GEOMETRY_SAMPLE_M)+Vector2i(ix,iz)*stride
	var seam := _edge_span(tile,ix,iz,divisions)
	if seam == Vector2i.ZERO:
		var n := shading_normal(Vector2(p)*GEOMETRY_SAMPLE_M)
		return Vector4(n.x,n.y,n.z,_sample_grid(p))
	var r := ix%seam.x if seam.x>0 else iz%seam.y
	var ratio := seam.x if seam.x>0 else seam.y
	var direction := Vector2i.RIGHT if seam.x>0 else Vector2i.DOWN
	var lo := p-direction*stride*r
	var hi := lo+seam*stride
	var t := float(r)/ratio
	var n := shading_normal(Vector2(lo)*GEOMETRY_SAMPLE_M).lerp(shading_normal(Vector2(hi)*GEOMETRY_SAMPLE_M),t)
	return Vector4(n.x,n.y,n.z,lerpf(_sample_grid(lo),_sample_grid(hi),t))


func sample_vertex(tile: Vector2i, ix: int, iz: int, divisions: int) -> float:
	var stride := int(TILE/GEOMETRY_SAMPLE_M)/divisions
	var p := tile*int(TILE/GEOMETRY_SAMPLE_M)+Vector2i(ix,iz)*stride
	var seam := _edge_span(tile,ix,iz,divisions)
	if seam == Vector2i.ZERO:
		return _sample_grid(p)
	var r := ix%seam.x if seam.x>0 else iz%seam.y
	var ratio := seam.x if seam.x>0 else seam.y
	var direction := Vector2i.RIGHT if seam.x>0 else Vector2i.DOWN
	var lo := p-direction*stride*r
	return lerpf(_sample_grid(lo),_sample_grid(lo+seam*stride),float(r)/ratio)


# Concave exact same faces as the visual mesh, but no one-off 33k-face
# collision bake. Yield between slices; a resident tile publishes atomically
# only after every shape exists. One body owns all its non-overlapping slices.
static func collider_slices(divisions: int) -> Array[Rect2i]:
	var chunks: Array[Rect2i] = []
	for z: int in range(0,divisions,32):
		for x: int in range(0,divisions,32):
			chunks.append(Rect2i(x,z,mini(32,divisions-x),mini(32,divisions-z)))
	return chunks


static func collider_faces(vertices: PackedVector3Array, divisions: int, chunk: Rect2i) -> PackedVector3Array:
	var pitch := divisions+1
	var faces := PackedVector3Array()
	faces.resize(chunk.size.x*chunk.size.y*6)
	var j := 0
	for z: int in range(chunk.position.y,chunk.end.y):
		var row := z*pitch
		for x: int in range(chunk.position.x,chunk.end.x):
			var i := row+x
			faces[j]=vertices[i]
			faces[j+1]=vertices[i+1]
			faces[j+2]=vertices[i+pitch]
			faces[j+3]=vertices[i+1]
			faces[j+4]=vertices[i+pitch+1]
			faces[j+5]=vertices[i+pitch]
			j+=6
	return faces


static func make_collider_slice(vertices: PackedVector3Array, divisions: int, chunk: Rect2i) -> ConcavePolygonShape3D:
	var result := ConcavePolygonShape3D.new()
	result.backface_collision=true
	result.set_faces(collider_faces(vertices,divisions,chunk))
	return result


func _cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x/CELL),floori(p.y/CELL))


## A Dev audit runs on a worker. All imported maps/geometry are immutable
## after boot; only the render thread owns the live height and normal caches.
func independent_sampler() -> RefCounted:
	var copy:RefCounted=get_script().new()
	for field:String in ["_buckets","_cut_protection","_fine_tiles","_terrain_detail","_detail_protection",
			"_surface_finalizer","motorway_fork_seat","parking_parcel","terrace_trail","pavement_envelope","_relief","_deck_height","_elevation","_use_rochester_reference"]:
		copy.set(field,get(field))
	return copy


## Height interpolated on the *rendered/collided* terrain triangle, including
## seam welding, water carving and terrain tier. Not a fresh DEM point sample.
func triangle_height(p:Vector2)->float:
	var tile:=Vector2i(floori(p.x/TILE),floori(p.y/TILE))
	var div:=divisions_at(tile)
	var g:Vector2=(p-Vector2(tile)*TILE)*(div/TILE)
	var x:=clampi(floori(g.x),0,div-1)
	var z:=clampi(floori(g.y),0,div-1)
	var dx:=g.x-x
	var dz:=g.y-z
	var b:=sample_vertex(tile,x+1,z,div)
	var c:=sample_vertex(tile,x,z+1,div)
	if dx+dz<=1.0:
		return sample_vertex(tile,x,z,div)*(1-dx-dz)+b*dx+c*dz
	return sample_vertex(tile,x+1,z+1,div)*(dx+dz-1)+b*(1-dz)+c*(1-dx)
