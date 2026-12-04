## Shared north-up cartography for the Rochester minimap and map popup.
## A 2D CanvasItem only: both views use one preclassified tile cache and no 3D SubViewport.
extends Control

const Carto = preload("res://ff27/scripts/rochester/rochester_cartography.gd")
const MAP_SIZE := Vector2(18432, 12288)
const BG := Color(0.06, 0.105, 0.14)
const GRID := Color(0.24, 0.36, 0.40, 0.15)
const BORDER := Color(0.39, 0.69, 0.74)
const ROAD_INK := [Color("#304550"),Color("#62757e"),Color("#9caaa8"),Color("#dcc690"),Color("#f4b56c")]
const ROAD_WIDTH := [0.75,1.2,1.7,2.15,3.0]
const WATER_INK := Color("#193e55")
const WATER_LABEL := Color("#abd8ef")
const PIER_INK := Color("#82a7b7")
const PLACE_INK := Color("#ded0b7")
const ZONE := Color(0.38, 0.77, 0.79, 0.83)
const DRIVER := Color(0.44, 1.0, 1.0)
const WAYPOINT_COLOR := Color(0.91, 0.68, 1.00)
const PILOT_COLOR := Color(1.0, 0.82, 0.43)
const ROUTE_CASING := Color(0.035,0.08,0.10,0.97)
const ROUTE_INK := Color("#40ecd9")
const CLICK_DRAG_PX := 6.0

signal location_selected(point: Vector2)

var _tiles: Dictionary
var _districts: Array
var _small := false
var _center := Vector2.ZERO
var _world_bounds := Rect2(-MAP_SIZE*0.5,MAP_SIZE)
var _marker := Vector2.ZERO
var _heading := Vector2.UP
var _meters_per_pixel: float = 4.0
var _max_scale: float = 28.0
var _dragging := false
var _pan_button := MOUSE_BUTTON_NONE
var _press_at := Vector2.ZERO
var _press_center := Vector2.ZERO
var _moved := false
var _waypoint := Vector2.INF
var _waypoint_distance := ""
var _route := PackedVector2Array()
var _chrome_exclusions: Array = []
var _pilot := Vector2.INF
var _initial_zoom := true
var _viewport_road_count: int = 0
var _visible_labels: PackedStringArray = []
var _visible_road_by_rank := PackedInt32Array()
var _traffic := {}
var _traffic_visible := false
var _traffic_preview_count := 0
var _landmarks := []
var _water := []
var _piers := []
var _label_roads := {}
var _drawn_mode := -1


static func create_cache(road_tiles: Dictionary) -> Dictionary:
	# Format 1 keeps route shields when known, but the width bucket is not
	# functional class: all unshielded roads must not become "major".
	var totals := {}
	for rows: Array in road_tiles.values():
		for row: Array in rows:
			var title := str(row[7])
			if Carto.road_rank(title,0.0)==Carto.Road.LOCAL:
				var a := Vector2(float(row[0]),float(row[1]))
				var b := Vector2(float(row[2]),float(row[3]))
				totals[title] = float(totals.get(title,0.0))+a.distance_to(b)
	var cache := {}
	for key: String in road_tiles:
		var paths := []
		paths.resize(Carto.Road.size())
		for i in range(paths.size()):
			paths[i] = PackedVector2Array()
		var label_by_name := {}
		for row: Array in road_tiles[key]:
			var a := Vector2(float(row[0]),float(row[1]))
			var b := Vector2(float(row[2]),float(row[3]))
			var title := str(row[7])
			var rank := Carto.road_rank(title,float(totals.get(title,0.0)))
			paths[rank].append(a)
			paths[rank].append(b)
			var squared := a.distance_squared_to(b)
			if rank>Carto.Road.SERVICE and squared>=324.0:
				var old: Array = label_by_name.get(title,[])
				if old.is_empty() or squared>float(old[3]):
					label_by_name[title] = [(a+b)*0.5,title,rank,squared]
		var pieces := key.split(",",false)
		if pieces.size()==2:
			cache[Vector2i(int(pieces[0]),int(pieces[1]))] = [paths,label_by_name.values()]
	return cache


func configure(cache: Dictionary, districts: Array, small: bool) -> void:
	_tiles = cache
	_districts = districts
	_small = small
	mouse_filter = Control.MOUSE_FILTER_IGNORE if small else Control.MOUSE_FILTER_STOP
	clip_contents = true
	focus_mode = Control.FOCUS_NONE
	resized.connect(_on_resize)


func set_marker(pos: Vector2, heading: Vector2) -> void:
	if pos.is_equal_approx(_marker) and heading.is_equal_approx(_heading):
		return
	_marker = pos
	_heading = heading.normalized() if heading.length_squared() > 0.001 else Vector2.UP
	if _small:
		_center = pos
	if visible:
		queue_redraw()


func center_on_player() -> void:
	center_on(_marker)


func center_on(point: Vector2) -> void:
	_center = point
	_clamp_center()
	queue_redraw()


func focus_on(point: Vector2, span: float) -> void:
	if _small:
		return
	_meters_per_pixel = clampf(span/maxf(1.0,maxf(size.x,size.y*1.25)),0.72,_max_scale)
	center_on(point)


func set_waypoint(point: Vector2, distance: String) -> void:
	if point == _waypoint and distance == _waypoint_distance:
		return
	_waypoint = point
	_waypoint_distance = distance
	queue_redraw()


func set_route(points: PackedVector2Array) -> void:
	if points == _route:
		return
	_route = points
	queue_redraw()


func set_chrome_exclusions(rects: Array) -> void:
	if _small or _chrome_exclusions == rects:
		return
	_chrome_exclusions = rects.duplicate()
	queue_redraw()


func set_world_bounds(bounds: Rect2) -> void:
	if bounds.has_area() and bounds.is_finite() and bounds!=_world_bounds:
		_world_bounds = bounds
		_traffic.clear()
		_on_resize()


func set_landmarks(landmarks: Array) -> void:
	_landmarks = landmarks
	if not _small:
		queue_redraw()


static func prepare_water(polygons: Array) -> Array:
	var cached := []
	for points: Variant in polygons:
		if not points is PackedVector2Array or points.size()<3:
			continue
		var indices := Geometry2D.triangulate_polygon(points)
		if indices.is_empty():
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = points
		arrays[Mesh.ARRAY_INDEX] = indices
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		var low: Vector2 = points[0]
		var high := low
		for point: Vector2 in points:
			low = low.min(point)
			high = high.max(point)
		cached.append([mesh,Rect2(low,high-low)])
	return cached


func set_water(cache: Array, piers: Array = []) -> void:
	_water = cache
	_piers = piers
	queue_redraw()


func set_traffic_visible(active: bool) -> void:
	if _small or _traffic_visible==active:
		return
	_traffic_visible = active
	queue_redraw()


func set_traffic_rows(rows: Array) -> void:
	if _small:
		return
	_traffic = Carto.refresh_traffic(_traffic,rows,_world_bounds)
	queue_redraw()


func set_pilot(point: Vector2) -> void:
	_pilot = point
	queue_redraw()


func reset_gesture() -> void:
	_dragging = false
	_pan_button = MOUSE_BUTTON_NONE
	_moved = false
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND


func zoom_at(steps: float, anchor: Vector2) -> void:
	if _small:
		return
	var relative := anchor - size*0.5
	var world := _center + relative*_meters_per_pixel
	_meters_per_pixel = clampf(_meters_per_pixel * pow(1.3, steps), 0.72, _max_scale)
	_center = world - relative*_meters_per_pixel
	_clamp_center()
	queue_redraw()


func _on_resize() -> void:
	if _small:
		_meters_per_pixel = 660.0 / maxf(1.0, minf(size.x, size.y))
		return
	_max_scale = maxf(_world_bounds.size.x/maxf(1.0, size.x-26.0), _world_bounds.size.y/maxf(1.0, size.y-26.0))
	if _initial_zoom:
		_meters_per_pixel = minf(7.0, _max_scale)
		_initial_zoom = size.x < 180 or size.y < 100
	else:
		_meters_per_pixel = minf(_meters_per_pixel, _max_scale)
	_clamp_center()
	queue_redraw()


func _clamp_center() -> void:
	var middle := _world_bounds.get_center()
	var limit := (_world_bounds.size*0.5-size*0.5*_meters_per_pixel).max(Vector2.ZERO)
	_center = _center.clamp(middle-limit,middle+limit)


func _gui_input(event: InputEvent) -> void:
	if _small:
		return
	if event is InputEventMouseButton:
		if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			zoom_at(-1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0, event.position)
			accept_event()
		elif event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_MIDDLE]:
			if event.pressed and not _dragging:
				_dragging = true
				_pan_button = event.button_index
				_press_at = event.position
				_press_center = _center
				_moved = false
				mouse_default_cursor_shape = Control.CURSOR_DRAG
			elif not event.pressed and _dragging and event.button_index == _pan_button:
				var select := not _moved and _pan_button == MOUSE_BUTTON_LEFT \
					and _press_at.distance_to(event.position) <= CLICK_DRAG_PX \
					and Rect2(Vector2.ZERO, size).has_point(event.position)
				reset_gesture()
				if select:
					location_selected.emit(_center+(event.position-size*0.5)*_meters_per_pixel)
			accept_event()
	elif event is InputEventMouseMotion and _dragging:
		var delta: Vector2 = event.position - _press_at
		if _moved or delta.length_squared() > CLICK_DRAG_PX * CLICK_DRAG_PX:
			_moved = true
			_center = _press_center - delta * _meters_per_pixel
			_clamp_center()
			queue_redraw()
		accept_event()


func _to_view(world: Vector2) -> Vector2:
	return (world-_center)/_meters_per_pixel + size*0.5


func _draw() -> void:
	if size.x < 10 or size.y < 10:
		return
	draw_rect(Rect2(Vector2.ZERO,size), BG)
	if _small:
		draw_rect(Rect2(Vector2.ONE,size-Vector2(2,2)), BORDER, false, 1)
	var bounds := Rect2(Vector2(3,3), size-Vector2(6,6)) if _small else Rect2(Vector2.ZERO,size)
	var world_a := _center-size*0.5*_meters_per_pixel
	var world_b := _center+size*0.5*_meters_per_pixel
	var world_bounds := Rect2(world_a,world_b-world_a)
	var band := Carto.zoom_band(_meters_per_pixel,size)
	_drawn_mode = band
	# Preserve a subtle reference grid at detailed scales only. It must not
	# look like actual minor streets in the zoomed-out map.
	if band==Carto.Zoom.DETAIL and not _small:
		for i in range(ceili(world_a.x/200.0),floori(world_b.x/200.0)+1):
			var x := _to_view(Vector2(i*200.0,0)).x
			draw_line(Vector2(x,0),Vector2(x,size.y),GRID)
		for i in range(ceili(world_a.y/200.0),floori(world_b.y/200.0)+1):
			var y := _to_view(Vector2(0,i*200.0)).y
			draw_line(Vector2(0,y),Vector2(size.x,y),GRID)
	_paint_water(world_bounds,band)
	var candidates := _paint_roads(world_bounds,band)
	_paint_traffic(world_bounds,band)
	if not _small:
		_paint_labels(bounds,candidates,band)
	_paint_route()
	_paint_waypoint()
	var mark := _to_view(_marker).clamp(Vector2(14,14),size-Vector2(14,14))
	var side := _heading.orthogonal()
	draw_circle(mark,10,Color(0.03,0.07,0.08,0.95))
	draw_colored_polygon(PackedVector2Array([mark+_heading*10.0, mark-_heading*6.0+side*6.0, mark-_heading*3.0, mark-_heading*6.0-side*6.0]), DRIVER)
	var font := get_theme_default_font()
	if _small:
		draw_string(font,Vector2(10,21),"N",HORIZONTAL_ALIGNMENT_LEFT,-1,15,ZONE)
		var label := "M  ·  MAP"
		if _waypoint!=Vector2.INF:
			label = "M  ·  WAYPOINT" if _waypoint_distance.is_empty() else "M  ·  %s" % _waypoint_distance
		var width := font.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x + 12.0
		draw_rect(Rect2(5,size.y-28,width,22),Color(0.047,0.081,0.10,0.96))
		draw_string(font,Vector2(11,size.y-11),label,HORIZONTAL_ALIGNMENT_LEFT,-1,13,
			Color(0.79,0.93,0.94) if _waypoint == Vector2.INF else WAYPOINT_COLOR)


func _paint_water(world_bounds: Rect2, band: int) -> void:
	var transform := Transform2D(0.0,Vector2.ONE/_meters_per_pixel,0.0,_to_view(Vector2.ZERO))
	for entry: Array in _water:
		if world_bounds.intersects(entry[1]):
			draw_mesh(entry[0],null,transform,WATER_INK)
	if band==Carto.Zoom.METRO and not _small:
		return
	for line: Variant in _piers:
		if not line is PackedVector2Array or line.size()<2:
			continue
		var points := PackedVector2Array()
		for i in range(line.size()-1):
			if Carto.segment_in_rect(line[i],line[i+1],world_bounds):
				points.append(_to_view(line[i]))
				points.append(_to_view(line[i+1]))
		if not points.is_empty():
			draw_multiline(points,PIER_INK,2.0 if band==Carto.Zoom.DETAIL else 1.0,true)


func _paint_roads(world_bounds: Rect2, band: int) -> Array:
	var lines := []
	lines.resize(Carto.Road.size())
	for i in range(lines.size()):
		lines[i] = PackedVector2Array()
	var candidates := []
	var low := Carto.lowest_road(band,_small)
	var low_label := Carto.lowest_label(band)
	var rect := Carto.tile_bounds(world_bounds)
	_viewport_road_count = 0
	_visible_road_by_rank.resize(Carto.Road.size())
	_visible_road_by_rank.fill(0)
	for x in range(rect.position.x,rect.end.x):
		for z in range(rect.position.y,rect.end.y):
			var bucket: Array = _tiles.get(Vector2i(x,z),[])
			if bucket.is_empty():
				continue
			for rank in range(low,Carto.Road.size()):
				var path: PackedVector2Array = bucket[0][rank]
				for i in range(0,path.size(),2):
					if Carto.segment_in_rect(path[i],path[i+1],world_bounds):
						lines[rank].append(_to_view(path[i]))
						lines[rank].append(_to_view(path[i+1]))
			if not _small:
				for entry: Array in bucket[1]:
					if int(entry[2])>=low_label and world_bounds.has_point(entry[0]):
						candidates.append(entry)
	for rank in range(low,Carto.Road.size()):
		var points: PackedVector2Array = lines[rank]
		_visible_road_by_rank[rank] = points.size()/2
		_viewport_road_count += _visible_road_by_rank[rank]
		if not points.is_empty():
			draw_multiline(points,ROAD_INK[rank],ROAD_WIDTH[rank],true)
	return candidates


func _paint_traffic(world_bounds: Rect2, band: int) -> void:
	_traffic_preview_count = 0
	if not _traffic_visible or _traffic.is_empty():
		return
	var lines := []
	for tone in Carto.TRAFFIC_INK:
		lines.append(PackedVector2Array())
	var seen := {}
	var rect := Carto.tile_bounds(world_bounds)
	var tiles: Dictionary = _traffic.tiles
	var rows: Array = _traffic.rows
	for x in range(rect.position.x,rect.end.x):
		for z in range(rect.position.y,rect.end.y):
			for id: int in tiles.get(Vector2i(x,z),[]):
				if seen.has(id):
					continue
				seen[id] = true
				var row: Array = rows[id]
				if Carto.traffic_in_band(row,band) and Carto.segment_in_rect(row[0],row[1],world_bounds):
					var tone := Carto.traffic_intensity(row)
					lines[tone].append(_to_view(row[0]))
					lines[tone].append(_to_view(row[1]))
					_traffic_preview_count += 1
	for tone in range(Carto.TRAFFIC_INK.size()):
		if not lines[tone].is_empty():
			draw_multiline(lines[tone],Carto.TRAFFIC_INK[tone],lerpf(2.2,4.1,float(tone)/8.0),true)


func _paint_route() -> void:
	if _route.size()<2:
		return
	var points := PackedVector2Array()
	points.resize(_route.size())
	for i in range(_route.size()):
		points[i] = _to_view(_route[i])
	# The CanvasItem clips at the map bounds. No line between disconnected
	# points is fabricated when the route engine returns no usable route.
	draw_polyline(points,ROUTE_CASING,6.0 if _small else 8.0,true)
	draw_polyline(points,ROUTE_INK,3.0 if _small else 4.0,true)


func _paint_waypoint() -> void:
	var safe := Rect2(Vector2(16, 16), size-Vector2(32, 49 if _small else 32))
	if not _small and _pilot != Vector2.INF:
		var pin := _to_view(_pilot)
		if safe.has_point(pin):
			draw_circle(pin, 7.0, BG)
			draw_arc(pin, 6.0, 0, TAU, 20, PILOT_COLOR, 2.0, true)
	if _waypoint == Vector2.INF:
		return
	var mark := _to_view(_marker)
	var point := _to_view(_waypoint)
	if safe.has_point(mark):
		var edge := _bearing_edge(mark,point,safe)
		if not safe.has_point(point):
			if _small:
				var dir := mark.direction_to(edge)
				var side := dir.orthogonal()
				draw_colored_polygon(PackedVector2Array([
					edge+dir*6.0, edge-dir*8.0+side*6.0, edge-dir*8.0-side*6.0
				]), WAYPOINT_COLOR)
			return
	if safe.has_point(point):
		draw_circle(point,8.0,BG)
		draw_colored_polygon(PackedVector2Array([point+Vector2.UP*7.0,point+Vector2.RIGHT*7.0,
			point+Vector2.DOWN*7.0,point+Vector2.LEFT*7.0]), WAYPOINT_COLOR)


static func _bearing_edge(from: Vector2, to: Vector2, bounds: Rect2) -> Vector2:
	var step := to-from
	var scale := 1.0
	if absf(step.x) > 0.0001:
		var x := bounds.end.x if step.x > 0.0 else bounds.position.x
		scale = minf(scale,(x-from.x)/step.x)
	if absf(step.y) > 0.0001:
		var y := bounds.end.y if step.y > 0.0 else bounds.position.y
		scale = minf(scale,(y-from.y)/step.y)
	return from+step*scale


func _paint_labels(bounds: Rect2, candidates: Array, band: int) -> void:
	var font := get_theme_default_font()
	var taken: Array[Rect2] = []
	for exclusion: Rect2 in _chrome_exclusions:
		taken.append(exclusion.grow(5.0))
	var reserved := taken.size()
	var capacity: int = [35,26,18,9][band]
	capacity = mini(capacity,maxi(6,roundi(bounds.get_area()/18000.0)))
	_visible_labels.clear()
	_label_roads.clear()
	# Lake Ontario is regional context, not a street-level POI. Its
	# geographic anchor is supplied by the optional waterfront pack.
	for feature: Array in _landmarks:
		if str(feature[2]) != "Lake Ontario":
			continue
		var anchor := _to_view(feature[0])
		for offset in [Vector2.ZERO,Vector2(0,24),Vector2(-58,20)]:
			_label_if_clear(font,"Lake Ontario",anchor+offset,bounds,taken,18,WATER_LABEL)
			if _visible_labels.has("Lake Ontario"):
				break
		break
	if band<=Carto.Zoom.CITY:
		for district: Array in _districts:
			if (taken.size()-reserved)>=capacity/2:
				break
			_label_if_clear(font,str(district[2]),_to_view(district[0]),bounds,taken,14,ZONE)
	if band==Carto.Zoom.DETAIL:
		for landmark: Array in _landmarks:
			if str(landmark[2])=="Lake Ontario":
				continue
			var point := _to_view(landmark[0])
			if (taken.size()-reserved)>=capacity-8:
				break
			var count := taken.size()
			_label_if_clear(font,str(landmark[2]),point+Vector2(0,-6),bounds,taken,12,PLACE_INK)
			if taken.size()>count:
				draw_circle(point,2.75,PLACE_INK)
	# One label per name; rank first, then stable distance/name tie-break.
	var lens := _center
	candidates.sort_custom(func(a: Array,b: Array) -> bool:
		if a[2] != b[2]:
			return a[2] > b[2]
		var pa: float = lens.distance_squared_to(a[0])
		var pb: float = lens.distance_squared_to(b[0])
		return str(a[1])<str(b[1]) if is_equal_approx(pa,pb) else pa<pb)
	for entry: Array in candidates:
		if taken.size()-reserved>=capacity:
			break
		var count := taken.size()
		var rank := int(entry[2])
		var ink: Color = Color("#9baeba") if rank==Carto.Road.LOCAL else ROAD_INK[rank].lightened(0.35)
		_label_if_clear(font,str(entry[1]),_to_view(entry[0]),bounds,taken,12 if rank<=Carto.Road.CONNECTOR else 14,ink)
		if taken.size()>count:
			_label_roads[entry[1]] = rank


func _label_if_clear(font: Font, title: String, pt: Vector2, bounds: Rect2, taken: Array[Rect2], text_size: int, color: Color) -> void:
	if _visible_labels.has(title) or not bounds.has_point(pt):
		return
	var width := font.get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,text_size).x
	var box := Rect2(pt-Vector2(width*0.5+5,text_size+2),Vector2(width+10,text_size+8))
	if not bounds.encloses(box):
		return
	for other in taken:
		if other.intersects(box):
			return
	var baseline := pt-Vector2(width*0.5,0)
	draw_string_outline(font,baseline,title,HORIZONTAL_ALIGNMENT_LEFT,-1,text_size,3,BG)
	draw_string(font,baseline,title,HORIZONTAL_ALIGNMENT_LEFT,-1,text_size,color)
	taken.append(box)
	_visible_labels.append(title)
