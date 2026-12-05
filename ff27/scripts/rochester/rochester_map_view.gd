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
const MIN_MAP_SCALE := 0.72
const ZOOM_STEP := 1.3
const ZOOM_TAU_SEC := 0.052
const ZOOM_SETTLE_LOG := 0.002
const DRAW_TILE_MARGIN := 1
const AUDIT_REFRESH_SEC := 0.4
const AUDIT_WARNING_INK := Color("#ffb477")
const AUDIT_REVIEW_INK := Color("#e5baff")
const AUDIT_CASE := Color("#151017")
const AUDIT_LIST_SIZE := 4

signal location_selected(point: Vector2)
signal fast_travel_selected(site: Dictionary)

const TRAVEL_ICON_RADIUS := 12.0
const TRAVEL_HIT_RADIUS := 18.0
const TRAVEL_INK := Color("#a4f1ff")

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
var _pan_last_at := Vector2.ZERO
var _wheel_goal := 4.0
var _wheel_anchor := Vector2.ZERO
var _wheel_world := Vector2.ZERO
var _waypoint := Vector2.INF
var _waypoint_distance := ""
var _route := PackedVector2Array()
var _chrome_exclusions: Array = []
var _pilot := Vector2.INF
var _travel_sites: Array = []
var _travel_gate: Callable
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
var _road_batch_tiles := Rect2i()
var _road_batch_band := -1
var _road_batches := []
var _road_candidates := []
var _road_batch_rebuilds := 0
var _traffic_batch_tiles := Rect2i()
var _traffic_batch_band := -1
var _traffic_batches := []
var _traffic_batch_rebuilds := 0
var _audit_source: Node
var _audit_gate: Callable
var _audit_status := ""
var _audit_issues: Array = []
var _audit_selected: Dictionary = {}
var _audit_center := Vector2.INF
var _audit_size := Vector2.ZERO
var _audit_scale := 0.0
var _audit_panel: PanelContainer
var _audit_heading: Label
var _audit_subheading: Label
var _audit_detail: Label
var _audit_rows: Array[Button] = []
var _audit_page := 0
var _audit_pages: HBoxContainer
var _audit_page_label: Label
var _audit_previous: Button
var _audit_next: Button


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


func _ready() -> void:
	set_process(false)


func configure(cache: Dictionary, districts: Array, small: bool) -> void:
	_tiles = cache
	_districts = districts
	_small = small
	mouse_filter = Control.MOUSE_FILTER_IGNORE if small else Control.MOUSE_FILTER_STOP
	clip_contents = true
	focus_mode = Control.FOCUS_NONE
	resized.connect(_on_resize)


## One source shared by both views; no scan is requested by normal play.
func set_road_audit_source(source: Node, dev_gate: Callable) -> void:
	if is_instance_valid(_audit_source):
		return
	_audit_source = source
	_audit_gate = dev_gate
	_create_audit_panel()
	var refresh := Timer.new()
	refresh.name = "RoadAuditRefresh"
	refresh.wait_time = AUDIT_REFRESH_SEC
	refresh.autostart = true
	refresh.timeout.connect(_refresh_road_audit)
	add_child(refresh)
	visibility_changed.connect(_refresh_road_audit)


func _refresh_road_audit() -> void:
	if not is_visible_in_tree() or not is_instance_valid(_audit_source) \
			or not _audit_gate.is_valid() or not _audit_gate.call():
		_apply_audit_view("", [])
		return
	if not _audit_source.has_method("road_audit_issues_near") or not _audit_source.has_method("road_audit_status"):
		return
	# The published scan is immutable for this map session. A stationary
	# open map does not requery/re-sort the same city-scale lens each tick.
	if _audit_status == "ready" and _audit_source.call("road_audit_status") == "ready" \
			and _audit_center.distance_squared_to(_center) < 0.25 and _audit_size == size \
			and is_equal_approx(_audit_scale,_meters_per_pixel):
		return
	_audit_center = _center
	_audit_size = size
	_audit_scale = _meters_per_pixel
	# Overscan the whole rectangle with a circle; clip and order visible
	# results locally. A capped draw list keeps metro zoom from hiding roads.
	var radius := size.length() * _meters_per_pixel * 0.5 + 10.0
	var raw: Array = _audit_source.call("road_audit_issues_near",_center,radius,64 if _small else 320)
	var found := []
	for entry: Variant in raw:
		if not entry is Dictionary or not entry.get("position") is Vector2:
			continue
		if Rect2(Vector2.ZERO,size).has_point(_to_view(entry.position)):
			found.append(entry)
	found.sort_custom(func(a: Dictionary,b: Dictionary) -> bool:
		var aw: bool = a.get("severity") == "warning"
		var bw: bool = b.get("severity") == "warning"
		if aw != bw:
			return aw
		var da := _center.distance_squared_to(a.position)
		var db := _center.distance_squared_to(b.position)
		return str(a.get("id",a.position)) < str(b.get("id",b.position)) if da == db else da < db)
	_apply_audit_view(str(_audit_source.call("road_audit_status")), found)


func _apply_audit_view(status: String, issues: Array) -> void:
	if status == _audit_status and issues == _audit_issues:
		return
	_audit_status = status
	_audit_issues = issues
	_audit_page = mini(_audit_page,_audit_page_count()-1)
	if status.is_empty() or not issues.has(_audit_selected):
		_audit_selected = {}
	_update_audit_panel()
	queue_redraw()


func _create_audit_panel() -> void:
	_audit_panel = PanelContainer.new()
	_audit_panel.name = "DevRoadAudit"
	_audit_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE if _small else Control.MOUSE_FILTER_STOP
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#15202bf2")
	style.border_color = AUDIT_WARNING_INK
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_left = 8.0
	style.content_margin_right = 8.0
	style.content_margin_top = 4.0
	style.content_margin_bottom = 4.0
	_audit_panel.add_theme_stylebox_override("panel",style)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation",3)
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_audit_panel.add_child(body)
	_audit_heading = _audit_label(UITextStandard.Role.CAPTION if _small else UITextStandard.Role.HEADER)
	_audit_heading.add_theme_color_override("font_color",AUDIT_WARNING_INK)
	body.add_child(_audit_heading)
	if not _small:
		_audit_subheading = _audit_label(UITextStandard.Role.CAPTION)
		body.add_child(_audit_subheading)
		for i in range(AUDIT_LIST_SIZE):
			var button := Button.new()
			button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			button.clip_text = true
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			button.custom_minimum_size = Vector2(0,36)
			UITextStandard.attach(button,UITextStandard.Role.BODY)
			button.pressed.connect(_select_audit_index.bind(i))
			_audit_rows.append(button)
			body.add_child(button)
		_audit_pages = HBoxContainer.new()
		_audit_pages.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_audit_previous = _audit_page_button("Prev",-1)
		_audit_next = _audit_page_button("Next",1)
		_audit_page_label = _audit_label(UITextStandard.Role.CAPTION)
		_audit_page_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_audit_page_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_audit_page_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_audit_pages.add_child(_audit_previous)
		_audit_pages.add_child(_audit_page_label)
		_audit_pages.add_child(_audit_next)
		body.add_child(_audit_pages)
		_audit_detail = _audit_label(UITextStandard.Role.BODY)
		_audit_detail.clip_text = true
		_audit_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_audit_detail.max_lines_visible = 5
		body.add_child(_audit_detail)
	add_child(_audit_panel)
	_audit_panel.hide()
	_audit_panel.minimum_size_changed.connect(_layout_audit_panel.call_deferred)


func _audit_label(role: int) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.attach(label,role)
	return label


func _audit_page_button(label: String,delta: int) -> Button:
	var button := Button.new()
	button.text = label
	button.custom_minimum_size = Vector2(52.0,34.0)
	UITextStandard.attach(button,UITextStandard.Role.CAPTION)
	button.pressed.connect(_change_audit_page.bind(delta))
	return button


func _audit_page_count() -> int:
	return maxi(1,ceili(float(_audit_issues.size())/AUDIT_LIST_SIZE))


func _change_audit_page(delta: int) -> void:
	_audit_page = clampi(_audit_page+delta,0,_audit_page_count()-1)
	_update_audit_panel()
	# A controller can immediately page back when it reaches either end.
	if not _audit_next.disabled and _audit_previous.has_focus() and _audit_previous.disabled:
		_audit_next.grab_focus()
	elif not _audit_previous.disabled and _audit_next.has_focus() and _audit_next.disabled:
		_audit_previous.grab_focus()


func _update_audit_panel() -> void:
	if not is_instance_valid(_audit_panel):
		return
	_audit_panel.visible = not _audit_status.is_empty()
	if _audit_status.is_empty():
		return
	if _small:
		match _audit_status:
			"ready":
				_audit_heading.text = "AUDIT %d" % _audit_issues.size()
			"scanning":
				_audit_heading.text = "AUDIT …"
			_:
				_audit_heading.text = "AUDIT N/A"
		_layout_audit_panel()
		return
	_audit_heading.text = "Road audit"
	match _audit_status:
		"ready":
			_audit_subheading.text = "Screening only · No nearby flags" if _audit_issues.is_empty() else \
				"%d shown · Not certification" % _audit_issues.size()
		"scanning":
			_audit_subheading.text = "Scanning road geometry…"
		_:
			_audit_subheading.text = "Audit data unavailable"
	var page_count := _audit_page_count()
	_audit_pages.visible = page_count > 1
	_audit_page_label.text = "%d / %d" % [_audit_page+1,page_count]
	_audit_previous.disabled = _audit_page == 0
	_audit_next.disabled = _audit_page == page_count-1
	for i in range(_audit_rows.size()):
		var button := _audit_rows[i]
		var issue_index := _audit_page*AUDIT_LIST_SIZE+i
		button.visible = issue_index < _audit_issues.size()
		if not button.visible:
			continue
		var issue: Dictionary = _audit_issues[issue_index]
		button.text = "%s · %s · %s" % [_audit_kind(issue), _audit_check_name(issue), _audit_road(issue)]
		button.tooltip_text = _audit_detail_text(issue)
		button.add_theme_color_override("font_color",_audit_color(issue))
	_audit_detail.visible = not _audit_selected.is_empty()
	if _audit_detail.visible:
		_audit_detail.text = _audit_detail_text(_audit_selected)
		_audit_detail.tooltip_text = _audit_detail.text
	_layout_audit_panel()


func _layout_audit_panel() -> void:
	if not is_instance_valid(_audit_panel) or not _audit_panel.visible:
		return
	if _small:
		_audit_panel.reset_size()
		_audit_panel.position = Vector2(size.x-_audit_panel.size.x-6.0,6.0)
		return
	var inset := clampf(size.x*0.021,10.0,24.0)
	var top := inset
	for exclusion: Rect2 in _chrome_exclusions:
		if exclusion.position.x<=inset+2.0 and exclusion.position.y<=inset+2.0:
			top = maxf(top,exclusion.end.y+6.0)
	_audit_panel.position = Vector2(inset,top)
	_audit_panel.size = Vector2(minf(340.0,maxf(215.0,size.x*0.31)),0.0)


func _select_audit_index(index: int) -> void:
	var row := _audit_page*AUDIT_LIST_SIZE+index
	if row < _audit_issues.size():
		_select_audit_issue(_audit_issues[row])


func _select_audit_issue(issue: Dictionary) -> void:
	_audit_selected = issue
	var index := _audit_issues.find(issue)
	if index >= 0:
		_audit_page = floori(float(index)/AUDIT_LIST_SIZE)
	_update_audit_panel()
	queue_redraw()


func _select_audit_at(at: Vector2) -> bool:
	if _audit_status!="ready" or not _audit_gate.is_valid() or not _audit_gate.call():
		return false
	var closest := {}
	var distance := 11.0*11.0
	for issue: Dictionary in _audit_visible_markers(Rect2(Vector2.ZERO,size)):
		var d := at.distance_squared_to(_audit_marker_at(issue))
		if d < distance:
			closest = issue
			distance = d
	if closest.is_empty():
		return false
	_select_audit_issue(closest)
	return true


func _paint_road_audit(bounds: Rect2) -> void:
	if _audit_status!="ready":
		return
	for issue: Dictionary in _audit_visible_markers(bounds):
		_paint_audit_marker(_audit_marker_at(issue),issue)


func _audit_visible_markers(bounds: Rect2) -> Array:
	var occupied := {}
	var markers := []
	for severity: String in ["warning","review"]:
		for issue: Dictionary in _audit_issues:
			if markers.size() >= (28 if _small else 140):
				return markers
			if issue.get("severity","review")!=severity:
				continue
			var at := _audit_marker_at(issue)
			if not _audit_marker_visible(at,bounds):
				continue
			var cell := Vector2i((at/(10.0 if _small else 14.0)).floor())
			if occupied.has(cell) and issue != _audit_selected:
				continue
			occupied[cell] = true
			markers.append(issue)
	return markers


func _audit_marker_at(issue: Dictionary) -> Vector2:
	var at := _to_view(issue.position)
	# A finding directly under the driver still appears offset a short way
	# on the HUD; it keeps its true location on the interactive map.
	if _small and at.distance_squared_to(size*0.5)<120.0:
		at += Vector2(10,-10)
	return at


func _audit_marker_visible(at: Vector2, bounds: Rect2) -> bool:
	if not bounds.grow(-7.0).has_point(at):
		return false
	for exclusion: Rect2 in _chrome_exclusions:
		if exclusion.grow(7.0).has_point(at):
			return false
	return not is_instance_valid(_audit_panel) or not _audit_panel.visible \
		or not _audit_panel.get_rect().grow(6.0).has_point(at)


func _paint_audit_marker(at: Vector2, issue: Dictionary) -> void:
	var scale_ := 0.76 if _small else 1.0
	if issue == _audit_selected:
		draw_arc(at,11.0,0,TAU,24,Color.WHITE,2.0,true)
	draw_circle(at,8.0*scale_,AUDIT_CASE,true,-1,true)
	var shape: PackedVector2Array
	if issue.get("severity")=="warning":
		shape = PackedVector2Array([at+Vector2(0,-6)*scale_,at+Vector2(6,5)*scale_,at+Vector2(-6,5)*scale_])
	else:
		shape = PackedVector2Array([at+Vector2(0,-6)*scale_,at+Vector2(5,0)*scale_,
			at+Vector2(0,6)*scale_,at+Vector2(-5,0)*scale_])
	draw_colored_polygon(shape,_audit_color(issue))


static func _audit_color(issue: Dictionary) -> Color:
	return AUDIT_WARNING_INK if issue.get("severity")=="warning" else AUDIT_REVIEW_INK


static func _audit_kind(issue: Dictionary) -> String:
	return "Warning" if issue.get("severity")=="warning" else "Review"


static func _audit_check_name(issue: Dictionary) -> String:
	return str(issue.get("code","Geometry")).replace("_"," ").capitalize()


static func _audit_road(issue: Dictionary) -> String:
	var road := str(issue.get("road",""))
	return road if not road.is_empty() else "Unnamed road"


static func _audit_detail_text(issue: Dictionary) -> String:
	var message := "%s · %s · %s\n%s" % [_audit_road(issue),
		_audit_kind(issue),_audit_check_name(issue),
		str(issue.get("detail",""))]
	var basis := str(issue.get("basis",""))
	if not basis.is_empty() and basis not in message:
		message += "\nBasis: %s" % basis
	return message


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
	_cancel_zoom()
	_center = point
	_clamp_center()
	queue_redraw()


func focus_on(point: Vector2, span: float) -> void:
	if _small:
		return
	_meters_per_pixel = clampf(span/maxf(1.0,maxf(size.x,size.y*1.25)),MIN_MAP_SCALE,_max_scale)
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
	_layout_audit_panel()
	queue_redraw()


func set_world_bounds(bounds: Rect2) -> void:
	if bounds.has_area() and bounds.is_finite() and bounds!=_world_bounds:
		_world_bounds = bounds
		_traffic.clear()
		_traffic_batch_band = -1
		_on_resize()


func set_landmarks(landmarks: Array) -> void:
	_landmarks = landmarks
	if not _small:
		queue_redraw()


static func prepare_water(polygons: Array) -> Array:
	var cached := []
	for item: Variant in polygons:
		var points: PackedVector2Array
		var indices := PackedInt32Array()
		if item is PackedVector2Array and item.size()>=3:
			points = item
			indices = Geometry2D.triangulate_polygon(points)
			if indices.is_empty():
				continue
		elif item is Dictionary and item.get("triangles") is PackedVector2Array:
			points = item.triangles
			# River groups already contain triangulated water-only faces;
			# never retriangulate them into a polygon that fills islands.
			if points.size()<3 or points.size()%3!=0:
				continue
		else:
			continue
		var low: Vector2 = points[0]
		var high := low
		var valid := true
		for point: Vector2 in points:
			if not point.is_finite():
				valid = false
				break
			low = low.min(point)
			high = high.max(point)
		if not valid:
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = points
		if not indices.is_empty():
			arrays[Mesh.ARRAY_INDEX] = indices
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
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
	_traffic_batch_band = -1
	queue_redraw()


func set_pilot(point: Vector2) -> void:
	_pilot = point
	queue_redraw()


## The same catalog and visibility gate drive drawing and pointer input.
func set_fast_travel_sites(sites: Array, gate: Callable) -> void:
	_travel_sites=sites.duplicate(true)
	_travel_gate=gate
	queue_redraw()


func _travel_icons() -> Array:
	var shown: Array = []
	if _small or not _travel_gate.is_valid() or not bool(_travel_gate.call()):
		return shown
	var bounds:=Rect2(Vector2.ONE*TRAVEL_HIT_RADIUS,size-Vector2.ONE*TRAVEL_HIT_RADIUS*2.0)
	for site: Dictionary in _travel_sites:
		var at:=_to_view(site.point)
		var covered:=not bounds.has_point(at)
		for chrome: Rect2 in _chrome_exclusions:
			covered=covered or chrome.grow(TRAVEL_ICON_RADIUS).has_point(at)
		if covered:
			continue
		# On wide zooms avoid overlapping icons. Zoom reveals the nearby
		# sites, and the existing keyboard-accessible Playtest list stays.
		for prior: Dictionary in shown:
			covered=covered or Vector2(prior.at).distance_to(at)<TRAVEL_HIT_RADIUS*1.5
		if not covered:
			shown.append({"at":at,"site":site})
	return shown


func _travel_at(view_point: Vector2) -> Dictionary:
	var nearest:=TRAVEL_HIT_RADIUS*TRAVEL_HIT_RADIUS
	var selected:Dictionary={}
	for marker:Dictionary in _travel_icons():
		var d:=Vector2(marker.at).distance_squared_to(view_point)
		if d<=nearest:
			nearest=d
			selected=marker.site
	return selected


func _get_tooltip(at_position: Vector2) -> String:
	var site:=_travel_at(at_position)
	return "Fast travel · %s"%site.label if not site.is_empty() else ""


func _paint_fast_travel() -> void:
	for marker:Dictionary in _travel_icons():
		var at:Vector2=marker.at
		draw_circle(at,TRAVEL_ICON_RADIUS,BG)
		draw_arc(at,TRAVEL_ICON_RADIUS-1.0,0,TAU,28,TRAVEL_INK,2.0,true)
		# Drawn vector at screen scale: readable at every map zoom or font.
		draw_colored_polygon(PackedVector2Array([at+Vector2(1,-8),at+Vector2(-5,1),
			at+Vector2(-1,1),at+Vector2(-2,8),at+Vector2(6,-2),at+Vector2(1,-2)]),TRAVEL_INK)


func reset_gesture() -> void:
	_cancel_zoom()
	_dragging = false
	_pan_button = MOUSE_BUTTON_NONE
	_moved = false
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND


func zoom_at(steps: float, anchor: Vector2) -> void:
	# Buttons and named teleports should not wait on a stale wheel gesture.
	if _small:
		return
	_cancel_zoom()
	_present_zoom(clampf(_meters_per_pixel*pow(ZOOM_STEP,steps),MIN_MAP_SCALE,_max_scale),
		_to_world(anchor),anchor)


func wheel_zoom_at(direction: float, factor: float, anchor: Vector2) -> void:
	if _small or not anchor.is_finite() or not is_finite(direction):
		return
	var amount := clampf(factor,0.0,4.0) if is_finite(factor) and factor>0.0 else 1.0
	var start := _wheel_goal if is_processing() else _meters_per_pixel
	var wanted := clampf(start*pow(ZOOM_STEP,signf(direction)*amount),MIN_MAP_SCALE,_max_scale)
	if is_equal_approx(wanted,_meters_per_pixel):
		_cancel_zoom()
		return
	# Drawn transform, not the pending target: moving the pointer between
	# wheel events never snaps the map to an unseen camera position.
	_wheel_world = _to_world(anchor)
	_wheel_anchor = anchor
	_wheel_goal = wanted
	if _dragging:
		_moved = true
	set_process(true)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		_cancel_zoom()
		return
	var now := log(_meters_per_pixel)
	var goal := log(_wheel_goal)
	var next := lerpf(now,goal,1.0-exp(-delta/ZOOM_TAU_SEC))
	var settled := absf(goal-next)<ZOOM_SETTLE_LOG
	_present_zoom(_wheel_goal if settled else exp(next),_wheel_world,_wheel_anchor)
	if settled:
		_cancel_zoom()


func _present_zoom(scale: float, world: Vector2, anchor: Vector2) -> void:
	_meters_per_pixel = scale
	_center = world-(anchor-size*0.5)*scale
	_clamp_center()
	if _dragging:
		# A real mouse drag always grabs the currently visible frame.
		_press_at = _pan_last_at
		_press_center = _center
	queue_redraw()


func _cancel_zoom() -> void:
	set_process(false)


func _on_resize() -> void:
	_layout_audit_panel()
	if _small:
		_meters_per_pixel = 660.0 / maxf(1.0, minf(size.x, size.y))
		return
	_cancel_zoom()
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
			wheel_zoom_at(-1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0,event.factor,event.position)
			accept_event()
		elif event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_MIDDLE]:
			if event.pressed and not _dragging:
				_cancel_zoom()
				_dragging = true
				_pan_button = event.button_index
				_press_at = event.position
				_pan_last_at = event.position
				_press_center = _center
				_moved = false
				mouse_default_cursor_shape = Control.CURSOR_DRAG
			elif not event.pressed and _dragging and event.button_index == _pan_button:
				var select := not _moved and _pan_button == MOUSE_BUTTON_LEFT \
					and _press_at.distance_to(event.position) <= CLICK_DRAG_PX \
					and Rect2(Vector2.ZERO, size).has_point(event.position)
				reset_gesture()
				if select:
					var site:=_travel_at(event.position)
					if not site.is_empty():
						fast_travel_selected.emit(site)
					elif not _select_audit_at(event.position):
						location_selected.emit(_to_world(event.position))
			accept_event()
	elif event is InputEventMouseMotion and _dragging:
		_cancel_zoom()
		_pan_last_at = event.position
		var delta: Vector2 = event.position - _press_at
		if _moved or delta.length_squared() > CLICK_DRAG_PX * CLICK_DRAG_PX:
			_moved = true
			_center = _press_center - delta * _meters_per_pixel
			_clamp_center()
			queue_redraw()
		accept_event()


func _to_view(world: Vector2) -> Vector2:
	return (world-_center)/_meters_per_pixel + size*0.5


func _to_world(point: Vector2) -> Vector2:
	return _center+(point-size*0.5)*_meters_per_pixel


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
	_paint_airfield(world_bounds)
	var candidates := _paint_roads(world_bounds,band)
	_paint_traffic(world_bounds,band)
	if not _small:
		_paint_labels(bounds,candidates,band)
	_paint_route()
	_paint_waypoint()
	_paint_road_audit(bounds)
	_paint_fast_travel()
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
	else:
		var credit:="Stop locations: © OpenStreetMap contributors"
		var width:=font.get_string_size(credit,HORIZONTAL_ALIGNMENT_LEFT,-1,12).x+12.0
		draw_rect(Rect2(size.x-width-6.0,size.y-23.0,width,18.0),BG)
		draw_string(font,Vector2(size.x-width,size.y-10.0),credit,
			HORIZONTAL_ALIGNMENT_LEFT,-1,12,Color(0.79,0.88,0.88))



func _paint_airfield(bounds: Rect2) -> void:
	const Airport = preload("res://ff27/airports/kroc/layout.gd")
	for strip: Array in Airport.RUNWAYS:
		var a: Vector2 = Airport.WORLD_ORIGIN+Airport.ENDS[strip[0]]
		var b: Vector2 = Airport.WORLD_ORIGIN+Airport.ENDS[strip[1]]
		if Carto.segment_in_rect(a,b,bounds):
			draw_line(_to_view(a),_to_view(b),Color("#697f89"),maxf(1.3,float(strip[2])/_meters_per_pixel),true)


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


func _draw_batches_need_update(target: Rect2i, cached: Rect2i) -> bool:
	# Overscan a tile around each viewport. Tiny wheel/pan updates reuse the
	# geometry, but large zoom-in jumps don't retain a stale metropolitan set.
	return not cached.encloses(target) or cached.get_area()>target.grow(DRAW_TILE_MARGIN).get_area()*2


func _world_batch_transform() -> void:
	draw_set_transform(_to_view(Vector2.ZERO),0.0,Vector2.ONE/_meters_per_pixel)


func _paint_roads(world_bounds: Rect2, band: int) -> Array:
	var target := Carto.tile_bounds(world_bounds)
	if _road_batch_band!=band or _draw_batches_need_update(target,_road_batch_tiles):
		_rebuild_road_batches(target.grow(DRAW_TILE_MARGIN),band)
	var low := Carto.lowest_road(band,_small)
	# Move world-coordinate batches with a single transform. Keep road line
	# widths measured in pixels, independent of that world-scale transform.
	_world_batch_transform()
	for rank in range(low,Carto.Road.size()):
		var points: PackedVector2Array = _road_batches[rank]
		if not points.is_empty():
			draw_multiline(points,ROAD_INK[rank],ROAD_WIDTH[rank]*_meters_per_pixel,true)
	draw_set_transform(Vector2.ZERO)
	return _road_candidates


func _rebuild_road_batches(rect: Rect2i, band: int) -> void:
	_road_batch_band = band
	_road_batch_tiles = rect
	_road_batch_rebuilds += 1
	_road_batches.clear()
	for rank in range(Carto.Road.size()):
		_road_batches.append(PackedVector2Array())
	_road_candidates.clear()
	var low := Carto.lowest_road(band,_small)
	var lowest_label := Carto.lowest_label(band)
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
				_road_batches[rank].append_array(path)
				_visible_road_by_rank[rank] += path.size()/2
				_viewport_road_count += path.size()/2
			if not _small:
				for entry: Array in bucket[1]:
					if int(entry[2])>=lowest_label:
						_road_candidates.append(entry)
	# Nearby labels are tried first within a rank, but position/overlap and
	# legibility are still checked in screen space during a camera gesture.
	var lens := _center
	_road_candidates.sort_custom(func(a: Array,b: Array) -> bool:
		if a[2] != b[2]:
			return a[2] > b[2]
		var pa: float = lens.distance_squared_to(a[0])
		var pb: float = lens.distance_squared_to(b[0])
		return str(a[1])<str(b[1]) if is_equal_approx(pa,pb) else pa<pb)


func _paint_traffic(world_bounds: Rect2, band: int) -> void:
	_traffic_preview_count = 0
	if not _traffic_visible or _traffic.is_empty():
		return
	var target := Carto.tile_bounds(world_bounds)
	if _traffic_batch_band!=band or _draw_batches_need_update(target,_traffic_batch_tiles):
		_rebuild_traffic_batches(target.grow(DRAW_TILE_MARGIN),band)
	_world_batch_transform()
	for tone in range(Carto.TRAFFIC_INK.size()):
		var points: PackedVector2Array = _traffic_batches[tone]
		if not points.is_empty():
			draw_multiline(points,Carto.TRAFFIC_INK[tone],lerpf(2.2,4.1,float(tone)/8.0)*_meters_per_pixel,true)
			_traffic_preview_count += points.size()/2
	draw_set_transform(Vector2.ZERO)


func _rebuild_traffic_batches(rect: Rect2i, band: int) -> void:
	_traffic_batch_band = band
	_traffic_batch_tiles = rect
	_traffic_batch_rebuilds += 1
	_traffic_batches.clear()
	for _tone in Carto.TRAFFIC_INK:
		_traffic_batches.append(PackedVector2Array())
	var seen := {}
	var tiles: Dictionary = _traffic.tiles
	var rows: Array = _traffic.rows
	for x in range(rect.position.x,rect.end.x):
		for z in range(rect.position.y,rect.end.y):
			for id: int in tiles.get(Vector2i(x,z),[]):
				if seen.has(id):
					continue
				seen[id] = true
				var row: Array = rows[id]
				if Carto.traffic_in_band(row,band):
					var tone := Carto.traffic_intensity(row)
					_traffic_batches[tone].append(row[0])
					_traffic_batches[tone].append(row[1])


func _paint_route() -> void:
	if _route.size()<2:
		return
	# The CanvasItem clips at the map bounds. No line between disconnected
	# points is fabricated when the route engine returns no usable route.
	_world_batch_transform()
	draw_polyline(_route,ROUTE_CASING,(6.0 if _small else 8.0)*_meters_per_pixel,true)
	draw_polyline(_route,ROUTE_INK,(3.0 if _small else 4.0)*_meters_per_pixel,true)
	draw_set_transform(Vector2.ZERO)


func _paint_waypoint() -> void:
	var safe := Rect2(Vector2(16, 16), size-Vector2(32, 49 if _small else 32))
	if not _small and _pilot != Vector2.INF and (not _travel_gate.is_valid() or not _travel_gate.call()):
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
	# Water bodies deserve context above city labels. Both geographic
	# anchors come from supplied map data, never inferred from a road name.
	for feature: Array in _landmarks:
		var name := str(feature[2])
		var label_size := 18 if name=="Lake Ontario" else 15
		if name!="Lake Ontario" and (name!="Genesee River" or band==Carto.Zoom.METRO):
			continue
		var anchor := _to_view(feature[0])
		for offset in [Vector2.ZERO,Vector2(0,24),Vector2(-58,20)]:
			_label_if_clear(font,name,anchor+offset,bounds,taken,label_size,WATER_LABEL)
			if _visible_labels.has(name):
				break
	# Give the actual High Falls feature priority over the similarly named
	# game district when both would appear in the detailed lens.
	if band==Carto.Zoom.DETAIL:
		for feature: Array in _landmarks:
			var name := str(feature[2])
			if name=="High Falls" or name=="Pont de Rennes":
				_paint_place_label(feature,bounds,taken,font,WATER_LABEL)
	if band<=Carto.Zoom.CITY:
		for district: Array in _districts:
			if (taken.size()-reserved)>=capacity/2:
				break
			_label_if_clear(font,str(district[2]),_to_view(district[0]),bounds,taken,14,ZONE)
	if band==Carto.Zoom.DETAIL:
		for landmark: Array in _landmarks:
			if str(landmark[2]) in ["Lake Ontario","Genesee River","High Falls","Pont de Rennes"]:
				continue
			if (taken.size()-reserved)>=capacity-8:
				break
			_paint_place_label(landmark,bounds,taken,font,PLACE_INK)
	for entry: Array in candidates:
		if taken.size()-reserved>=capacity:
			break
		var count := taken.size()
		var rank := int(entry[2])
		var ink: Color = Color("#9baeba") if rank==Carto.Road.LOCAL else ROAD_INK[rank].lightened(0.35)
		_label_if_clear(font,str(entry[1]),_to_view(entry[0]),bounds,taken,12 if rank<=Carto.Road.CONNECTOR else 14,ink)
		if taken.size()>count:
			_label_roads[entry[1]] = rank


func _paint_place_label(landmark: Array, bounds: Rect2, taken: Array[Rect2], font: Font, ink: Color) -> void:
	var point := _to_view(landmark[0])
	var count := taken.size()
	_label_if_clear(font,str(landmark[2]),point+Vector2(0,-6),bounds,taken,12,ink)
	if taken.size()>count:
		draw_circle(point,2.75,ink)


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
