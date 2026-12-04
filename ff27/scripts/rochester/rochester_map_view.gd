## Shared north-up cartography for the Rochester minimap and map popup.
## A 2D CanvasItem only: both views use one preclassified tile cache and no 3D SubViewport.
extends Control

const TILE := 256.0
const MAP_SIZE := Vector2(18432, 12288)
const BG := Color(0.06, 0.105, 0.14)
const GRID := Color(0.24, 0.36, 0.40, 0.30)
const BORDER := Color(0.39, 0.69, 0.74)
const LOCAL := Color(0.38, 0.48, 0.52)
const MAIN := Color(0.78, 0.72, 0.55)
const HIGHWAY := Color(0.98, 0.66, 0.32)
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


static func create_cache(road_tiles: Dictionary) -> Dictionary:
	var cache := {}
	for key: String in road_tiles:
		var local := PackedVector2Array()
		var main := PackedVector2Array()
		var highway := PackedVector2Array()
		var labels := []
		for row: Array in road_tiles[key]:
			var a := Vector2(float(row[0]),float(row[1]))
			var b := Vector2(float(row[2]),float(row[3]))
			var title := str(row[7])
			var style := 2 if title.begins_with("I-") else (1 if float(row[6]) >= 4.0 else 0)
			match style:
				2: highway.append_array(PackedVector2Array([a,b]))
				1: main.append_array(PackedVector2Array([a,b]))
				_: local.append_array(PackedVector2Array([a,b]))
			if a.distance_squared_to(b) >= 30.0 * 30.0 and not title.is_empty() and title != "Connecting Road":
				labels.append([(a+b)*0.5, title, style])
		cache[key] = [local,main,highway,labels]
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
	_meters_per_pixel = clampf(_meters_per_pixel * pow(1.3, steps), 1.0, _max_scale)
	_center = world - relative*_meters_per_pixel
	_clamp_center()
	queue_redraw()


func _on_resize() -> void:
	if _small:
		_meters_per_pixel = 660.0 / maxf(1.0, minf(size.x, size.y))
		return
	_max_scale = maxf(MAP_SIZE.x/maxf(1.0, size.x-26.0), MAP_SIZE.y/maxf(1.0, size.y-26.0))
	if _initial_zoom:
		_meters_per_pixel = minf(7.0, _max_scale)
		_initial_zoom = size.x < 180 or size.y < 100
	else:
		_meters_per_pixel = minf(_meters_per_pixel, _max_scale)
	_clamp_center()
	queue_redraw()


func _clamp_center() -> void:
	var limit := (MAP_SIZE*0.5 - size*0.5*_meters_per_pixel).max(Vector2.ZERO)
	_center = _center.clamp(-limit,limit)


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
	var step := 200.0 if _meters_per_pixel < 4.5 else 1000.0
	for i in range(ceili(world_a.x/step),floori(world_b.x/step)+1):
		var x := _to_view(Vector2(i*step,0)).x
		draw_line(Vector2(x,3), Vector2(x,size.y-3), GRID)
	for i in range(ceili(world_a.y/step),floori(world_b.y/step)+1):
		var y := _to_view(Vector2(0,i*step)).y
		draw_line(Vector2(3,y), Vector2(size.x-3,y), GRID)
	if not _small:
		for district: Array in _districts:
			var pos := _to_view(district[0])
			var radius: float = float(district[1])/_meters_per_pixel
			if Rect2(pos-Vector2.ONE*radius,Vector2.ONE*radius*2).intersects(bounds):
				draw_circle(pos, radius, Color(0.20,0.52,0.53,0.14))
				draw_arc(pos, radius, 0, TAU, 32, Color(0.30,0.58,0.59,0.50), 1.0, true)

	var local := PackedVector2Array()
	var main := PackedVector2Array()
	var highway := PackedVector2Array()
	var candidates := []
	_viewport_road_count = 0
	for x in range(maxi(-36,floori(world_a.x/TILE)), mini(35,floori(world_b.x/TILE))+1):
		for z in range(maxi(-24,floori(world_a.y/TILE)), mini(23,floori(world_b.y/TILE))+1):
			var bucket: Array = _tiles.get("%d,%d" % [x,z], [])
			if bucket.is_empty():
				continue
			if _meters_per_pixel <= 10:
				for pt: Vector2 in bucket[0]:
					local.append(_to_view(pt))
			for pt: Vector2 in bucket[1]:
				main.append(_to_view(pt))
			for pt: Vector2 in bucket[2]:
				highway.append(_to_view(pt))
			if not _small:
				for entry: Array in bucket[3]:
					if _meters_per_pixel <= 6.5 or int(entry[2]) >= 2:
						candidates.append(entry)
	var lines := [local,main,highway]
	for i in range(3):
		var paths: PackedVector2Array = lines[i]
		_viewport_road_count += paths.size()/2
		if not paths.is_empty():
			draw_multiline(paths,[LOCAL,MAIN,HIGHWAY][i], [1.0,1.5,2.45][i], true)
	_paint_route()
	if not _small:
		_paint_labels(bounds,candidates)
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


func _paint_labels(bounds: Rect2, candidates: Array) -> void:
	var font := get_theme_default_font()
	var taken: Array[Rect2] = []
	for exclusion: Rect2 in _chrome_exclusions:
		taken.append(exclusion.grow(5.0))
	_visible_labels.clear()
	for district: Array in _districts:
		_label_if_clear(font, str(district[2]), _to_view(district[0]), bounds, taken, 14, ZONE)
	# Major route names cover more than one tile; label each only once per view.
	candidates.sort_custom(func(a: Array,b: Array) -> bool:
		if a[2] != b[2]:
			return a[2] > b[2]
		return _center.distance_squared_to(a[0]) < _center.distance_squared_to(b[0]))
	for entry: Array in candidates:
		if taken.size() >= 26:
			break
		_label_if_clear(font,str(entry[1]),_to_view(entry[0]),bounds,taken,12,
			Color(0.99,0.78,0.51) if int(entry[2]) == 2 else Color(0.89,0.92,0.94))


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
