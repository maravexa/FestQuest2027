## Test the minimap and expanded map audit interaction in a disposable scene.
extends Node

const View = preload("res://ff27/scripts/rochester/rochester_map_view.gd")


class AuditSource extends Node:
	var dev := false
	var status := "scanning"
	var queries := 0
	var issues := [
		{"position":Vector2(200,35),"severity":"warning","road":"Example Ramp","code":"steep_grade","detail":"9.5% over a 20 m window."},
		{"position":Vector2(-220,45),"severity":"review","road":"Example Highway","code":"bank_unknown","detail":"Road bank was not measured.","basis":"Design speed assumed for screening."},
		{"position":Vector2(13000,0),"severity":"review","road":"Off Map","code":"outside","detail":"Outside the displayed area."},
	]

	func can_dev_fast_travel() -> bool:
		return dev

	func road_audit_status() -> String:
		return status

	func road_audit_issues_near(_point: Vector2, _radius: float, _max_count: int) -> Array:
		queries += 1
		return issues if status == "ready" else []


var _fail := 0
var _destinations := []


func _ready() -> void:
	var source := AuditSource.new()
	add_child(source)
	var mini := _view(source,true,Vector2(246,184))
	var large := _view(source,false,Vector2(1024,600))
	large.location_selected.connect(func(point: Vector2) -> void: _destinations.append(point))
	mini.set_marker(Vector2(6,5),Vector2.UP)
	large.set_marker(Vector2(6,5),Vector2.UP)
	large.set_chrome_exclusions([Rect2(20,20,300,74),Rect2(800,20,190,48)])
	_refresh(mini,large)
	_check("normal mode neither queries nor displays findings",
		source.queries == 0 and not mini._audit_panel.visible and not large._audit_panel.visible)
	source.dev = true
	_refresh(mini,large)
	_check("stationary Dev entry shows scan pending, not a false zero",
		mini._audit_heading.text == "AUDIT …" and large._audit_subheading.text.begins_with("Scanning"))
	source.status = "ready"
	# Check the actual timers rather than forcing a refresh through movement.
	await get_tree().create_timer(View.AUDIT_REFRESH_SEC + 0.10).timeout
	_check("both stationary views update automatically; offscreen findings are culled",
		mini._audit_issues.size() == 2 and large._audit_issues.size() == 2 and mini._audit_heading.text == "AUDIT 2")
	var still_queries := source.queries
	_refresh(mini,large)
	_check("a stationary ready map does not requery the same issue lens",source.queries==still_queries)
	large.center_on(Vector2(250,0))
	large._refresh_road_audit()
	_check("panning a ready map queries the new lens",source.queries==still_queries+1)
	large.center_on(Vector2.ZERO)
	large._refresh_road_audit()
	_check("HUD stays noninteractive and route gesture owner remains the large map",
		mini.mouse_filter == Control.MOUSE_FILTER_IGNORE and mini._audit_panel.mouse_filter == Control.MOUSE_FILTER_IGNORE)
	_check("severity uses distinct visual colors",View._audit_color(source.issues[0]) != View._audit_color(source.issues[1]))
	_check("expanded list fits below map chrome at landscape floor",
		large._audit_panel.position.y > 94.0 and large._audit_panel.size.x < 345.0
		and Rect2(Vector2.ZERO,large.size).encloses(large._audit_panel.get_rect()))
	_check("expanded list buttons are keyboard focusable and show both finding classes",
		large._audit_rows[0].focus_mode == Control.FOCUS_ALL and large._audit_rows[0].text.contains("Warning")
		and large._audit_rows[1].text.contains("Review"))
	_click(large,large._to_view(source.issues[0].position))
	_check("marker click inspects detail without changing the waypoint",
		large._audit_detail.visible and large._audit_detail.text.contains("9.5%") and _destinations.is_empty())
	large._audit_rows[1].pressed.emit()
	_check("list button inspects a finding and preserves the evidence caveat",
		large._audit_detail.text.contains("Road bank was not measured.")
		and large._audit_detail.text.contains("Design speed assumed for screening.")
		and large._audit_subheading.text.contains("Not certification"))
	_click(large,large._to_view(Vector2(0,-500)))
	_check("ordinary click still sends the original waypoint signal",_destinations.size()==1)
	for i in range(5):
		source.issues.append({"position":Vector2(50+i*15,10),"severity":"review","road":"Review %d"%i,"code":"test","detail":"Test geometry"})
	large.center_on(Vector2(10,0))
	large._refresh_road_audit()
	_check("warnings appear before closer reviews and a long viewport list paginates",
		large._audit_rows[0].text.contains("Warning") and large._audit_pages.visible
		and large._audit_next.focus_mode==Control.FOCUS_ALL)
	large._audit_next.pressed.emit()
	_check("Next reveals more items and stays on the selected page after the next refresh",
		large._audit_page == 1 and large._audit_rows[0].visible)
	large._refresh_road_audit()
	_check("stationary refresh preserves the current page",large._audit_page == 1)
	large._audit_rows[0].pressed.emit()
	_check("paged list resolves the correct issue",large._audit_selected == large._audit_issues[4])
	large._audit_previous.pressed.emit()
	_check("Prev returns to the first page",large._audit_page == 0 and large._audit_rows[0].text.contains("Warning"))
	mini.hide()
	var started := source.queries
	mini._refresh_road_audit()
	_check("hidden minimap does not query",source.queries==started)
	source.dev = false
	_refresh(mini,large)
	_check("leaving Dev mode clears details and prevents marker interception",
		not mini._audit_panel.visible and not large._audit_panel.visible and large._audit_selected.is_empty())
	_click(large,large._to_view(source.issues[0].position))
	_check("ordinary mode retains waypoint input over old finding position",_destinations.size()==2)
	get_tree().quit(1 if _fail else 0)


func _view(source: AuditSource, small: bool, dimensions: Vector2) -> Control:
	var view := View.new()
	view.configure({},[],small)
	view.size = dimensions
	add_child(view)
	view.set_road_audit_source(source,source.can_dev_fast_travel)
	return view


func _refresh(mini: Control, large: Control) -> void:
	mini._refresh_road_audit()
	large._refresh_road_audit()


func _click(view: Control, point: Vector2) -> void:
	for down: bool in [true,false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.position = point
		click.pressed = down
		view._gui_input(click)


func _check(label: String, good: bool) -> void:
	print("PASS " if good else "FAIL ",label)
	if not good:
		_fail += 1
