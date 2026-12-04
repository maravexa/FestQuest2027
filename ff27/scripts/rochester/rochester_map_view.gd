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

var _tiles: Dictionary
var _districts: Array
var _small := false
var _center := Vector2.ZERO
var _marker := Vector2.ZERO
var _heading := Vector2.UP
var _meters_per_pixel: float = 4.0
var _max_scale: float = 28.0
var _dragging := false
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
	_center = _marker
	_clamp_center()
	queue_redraw()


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
			_dragging = event.pressed
			mouse_default_cursor_shape = Control.CURSOR_DRAG if _dragging else Control.CURSOR_POINTING_HAND
			accept_event()
	elif event is InputEventMouseMotion and _dragging:
		_center -= event.relative*_meters_per_pixel
		_clamp_center()
		queue_redraw()
		accept_event()


func _to_view(world: Vector2) -> Vector2:
	return (world-_center)/_meters_per_pixel + size*0.5


func _draw() -> void:
	if size.x < 10 or size.y < 10:
		return
	draw_rect(Rect2(Vector2.ZERO,size), BG)
	draw_rect(Rect2(Vector2.ONE,size-Vector2(2,2)), BORDER, false, 1)
	var bounds := Rect2(Vector2(3,3), size-Vector2(6,6))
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
	if not _small:
		_paint_labels(bounds,candidates)
	var mark := _to_view(_marker).clamp(Vector2(14,14),size-Vector2(14,14))
	var side := _heading.orthogonal()
	draw_circle(mark,10,Color(0.03,0.07,0.08,0.95))
	draw_colored_polygon(PackedVector2Array([mark+_heading*10.0, mark-_heading*6.0+side*6.0, mark-_heading*3.0, mark-_heading*6.0-side*6.0]), DRIVER)
	var font := get_theme_default_font()
	draw_string(font,Vector2(10,21),"N",HORIZONTAL_ALIGNMENT_LEFT,-1,15,ZONE)
	if _small:
		draw_rect(Rect2(5,size.y-28,124,22),Color(0.047,0.081,0.10,0.88))
		draw_string(font,Vector2(11,size.y-11),"M  ·  MAP",HORIZONTAL_ALIGNMENT_LEFT,-1,13,Color(0.79,0.93,0.94))


func _paint_labels(bounds: Rect2, candidates: Array) -> void:
	var font := get_theme_default_font()
	var taken: Array[Rect2] = []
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
