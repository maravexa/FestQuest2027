## Small Dev Build Mode panel for the first road authoring asset. It only reads
## or writes authoring documents. A Core edit applies at next map entry; private drafts never override gameplay.
extends VBoxContainer

const Codec = preload("res://ff27/scripts/roads/road_graph_document.gd")
const Binding = preload("res://ff27/scripts/roads/rochester_west_main_junction.gd")
const Store = preload("res://ff27/scripts/roads/road_graph_document_store.gd")
const Cook = preload("res://ff27/scripts/roads/world_road_cook.gd")
const Session = preload("res://ff27/scripts/roads/road_authoring_session.gd")
const PAINT_MODES := ["none", "center", "lane_lines", "edge_lines", "lane_and_edge_lines"]

var _source: Dictionary
var _graph: Dictionary
var _revision := ""
var _store: RefCounted
var _status: Label
var _title: Label
var _width: SpinBox
var _paint: OptionButton
var _speed: SpinBox
var _preview: RoadPreview
var _save: Button
var _draft_revision := ""
var _load_draft: Button
var _store_draft: Button
var _session: RefCounted
var _network_tools: VBoxContainer
var _preset: OptionButton
var _lanes_a: SpinBox
var _lanes_b: SpinBox
var _mode: OptionButton
var _pending: Array[Vector3] = []


func _ready() -> void:
	add_theme_constant_override("separation", 8)
	_title = _label("Roads", UITextStandard.Role.SECTION)
	_preview = RoadPreview.new()
	_preview.custom_minimum_size.y = 144.0
	add_child(_preview)
	_preview.gui_input.connect(_pick_plan)

	var fields := HBoxContainer.new()
	fields.add_theme_constant_override("separation", 8)
	add_child(fields)
	var width_label := Label.new()
	width_label.text = "Lane Width (m)"
	UITextStandard.attach(width_label, UITextStandard.Role.BODY)
	fields.add_child(width_label)
	_width = SpinBox.new()
	_width.custom_minimum_size.x = 90.0
	_width.min_value = 1.5
	_width.max_value = 8.0
	_width.step = 0.05
	_width.tooltip_text = "Per-lane width on the selected junction profile"
	UITextStandard.attach(_width.get_line_edit(), UITextStandard.Role.BODY)
	fields.add_child(_width)
	var paint_label := Label.new()
	paint_label.text = "Paint"
	UITextStandard.attach(paint_label, UITextStandard.Role.BODY)
	fields.add_child(paint_label)
	_paint = OptionButton.new()
	_paint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for text in ["None", "Center", "Lane Lines", "Edge Lines", "Lane + Edge"]:
		_paint.add_item(text)
	UITextStandard.attach(_paint, UITextStandard.Role.BODY)
	fields.add_child(_paint)

	var speeds := HBoxContainer.new()
	speeds.add_theme_constant_override("separation", 8)
	add_child(speeds)
	var speed_label := Label.new()
	speed_label.text = "Limit (MPH)"
	UITextStandard.attach(speed_label,UITextStandard.Role.BODY)
	speeds.add_child(speed_label)
	_speed = SpinBox.new()
	_speed.custom_minimum_size.x = 86.0
	_speed.min_value = 0.0
	_speed.max_value = 85.0
	_speed.step = 1.0
	_speed.tooltip_text = "0 inherits the road limit. A custom limit from 5 to 85 MPH applies to these junction approaches."
	UITextStandard.attach(_speed.get_line_edit(),UITextStandard.Role.BODY)
	speeds.add_child(_speed)
	var inherit := Label.new()
	inherit.text = "0 = Inherit"
	UITextStandard.attach(inherit,UITextStandard.Role.CAPTION)
	speeds.add_child(inherit)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	add_child(actions)
	_button(actions, "Reload Core", _reload)
	_button(actions, "Preview", _apply_preview)
	_save = _button(actions, "Save Roads to Core", _save_to_core)
	_save.tooltip_text = "Update the shared map on its next load. Current vehicles and colliders stay in place."
	var drafts := HBoxContainer.new()
	drafts.add_theme_constant_override("separation", 8)
	add_child(drafts)
	_load_draft = _button(drafts, "Load My Draft", _read_local)
	_store_draft = _button(drafts, "Save My Draft", _write_local)
	_build_network_tools()
	_status = _label("", UITextStandard.Role.BODY)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL


func has_source() -> bool:
	return not _source.is_empty()


func clear_source() -> void:
	_source = {}
	_graph = {}
	_revision = ""
	_draft_revision = ""
	_store = null
	_session = null
	_pending.clear()
	if is_instance_valid(_preview):
		_preview.configure_plan(Rect2(),[])
		_preview.show_bake({})
	if is_instance_valid(_network_tools):
		_network_tools.hide()


func open_source(source: Dictionary) -> void:
	clear_source()
	if source.is_empty():
		return
	_source = source.duplicate(true)
	_title.text = _source.label
	_network_tools.visible=_network()
	_preset.clear()
	if _network():
		for id: String in _source.graph.profiles:
			_preset.add_item(id.capitalize())
			_preset.set_item_metadata(_preset.item_count-1,id)
			if id==_source.profile_id:
				_preset.select(_preset.item_count-1)
		_preview.custom_minimum_size.y=290
		_preview.configure_plan(_source.bounds,[])
	else:
		_preview.custom_minimum_size.y=144
	_store = Store.new(_source.graph.map_id, _source.base_sha256, ProfileMgr.get_profile_dir() if ProfileMgr.has_profile() else "")
	_reload()


func _reload() -> void:
	if _store == null:
		return
	var read: Dictionary = _store.load_core()
	_revision = str(read.get("revision", ""))
	_graph = read.graph if read.ok and read.found else _source.graph.duplicate(true)
	if _network():
		_session=Session.new(_graph,_store)
		if read.ok and read.found:
			_session.load_saved()
		if not bool(_session.cooked.get("ok",false)):
			_status.text=_session.message
			_save.disabled=true
			return
	var draft: Dictionary = _store.load_draft()
	_draft_revision = str(draft.get("revision", ""))
	_load_draft.disabled = not draft.ok or not draft.found
	_store_draft.disabled = not draft.ok
	_save.disabled = not read.ok or not OS.has_feature("editor")
	if not _sync_controls():
		_save.disabled = true
		return
	_status.text = "Core · changes apply on next map load." if read.ok else str(read.message)
	if _network() and not str(_source.get("errors","")).is_empty():
		_status.text=str(_source.errors)+" Showing last safe roads."


func _sync_controls() -> bool:
	var profile: Dictionary = _graph.profiles.get(_selected_profile(), {})
	if profile.is_empty():
		_status.text = "The document has no editable profile for this junction."
		_preview.show_bake({})
		return false
	_width.value = float(profile.lane_width_m)
	_paint.selected = maxi(PAINT_MODES.find(profile.markings), 0)
	var speed: Variant = profile.get("speed_limit_mph")
	_speed.value = 0.0 if speed==null else float(speed)
	if _network():
		_lanes_a.value=float(profile.lanes_forward)
		_lanes_b.value=float(profile.lanes_reverse)
	return _apply_preview()


func _read_local() -> void:
	var read: Dictionary = _store.load_draft()
	if not read.ok or not read.found:
		_status.text = str(read.get("message", "No personal draft."))
		return
	if _network() and not _session.apply_graph(read.graph):
		_status.text=_session.message
		return
	_graph = read.graph
	_draft_revision = read.revision
	if _sync_controls():
		_status.text = "Your draft · gameplay and Core are unchanged."


func _write_local() -> void:
	if not _apply_preview():
		return
	var saved: Dictionary = _store.save_draft(_graph, _draft_revision)
	if not saved.ok:
		_status.text = saved.message
		return
	_draft_revision = saved.revision
	_load_draft.disabled = false
	_status.text = "Draft saved privately · gameplay and Core are unchanged."


func _apply_preview() -> bool:
	var id:=_selected_profile()
	if _store == null or not _graph.profiles.has(id):
		return false
	var candidate := _graph.duplicate(true)
	var profile: Dictionary = candidate.profiles[id]
	if _network():
		profile.lanes_forward=int(_lanes_a.value)
		profile.lanes_reverse=int(_lanes_b.value)
	profile.lane_width_m = _width.value
	profile.markings = PAINT_MODES[_paint.selected]
	if _speed.value == 0.0:
		profile.erase("speed_limit_mph")
		profile.erase("speed_source")
	elif _speed.value >= 5.0:
		profile["speed_limit_mph"] = int(_speed.value)
		profile["speed_source"] = "authored"
	else:
		_status.text = "Enter 0 to inherit the limit, or 5–85 MPH."
		return false
	var preview := Codec.encode(_source.graph.map_id, _source.base_sha256, candidate)
	if not preview.ok:
		_status.text = preview.message
		return false
	if _network():
		if not _session.apply_graph(preview.graph):
			_status.text=_session.message
			return false
		_graph = _session.graph
		_preview.show_bake(preview.baked,_session.cooked.recipe.get("parking_links",{}))
		_status.text=_plan_status()
		return true
	if not Binding.accepts_profile_edit(_source.graph, preview.graph):
		_status.text = "This road document changes imported topology; only width, markings and junction speed can be applied here."
		return false
	var cooked: Dictionary=Cook.compile(preview.graph,{"base_sha256":_source.base_sha256})
	if not Cook.verify_snapshot(cooked):
		_status.text=str(cooked.error)
		return false
	_graph = preview.graph
	_preview.show_bake(preview.baked)
	_status.text = "Preview only. Live roads do not change."
	return true


func _save_to_core() -> void:
	if not _apply_preview():
		return
	if _network():
		if not _session.save_core():
			_status.text=_session.message
			return
		_revision=_session.revision
		_status.text="Core saved · applies on next map load. Use MAPS → Reload Road Lab."
		return
	var saved: Dictionary = _store.save_core(_graph, _revision)
	if not saved.ok:
		_status.text = saved.message
		return
	_revision = saved.revision
	_status.text = "Core saved · applies on next map load." if saved.changed else "No Core asset changes to save."


func _build_network_tools() -> void:
	_network_tools=VBoxContainer.new()
	add_child(_network_tools)
	var styles:=HBoxContainer.new()
	_network_tools.add_child(styles)
	_preset=OptionButton.new()
	_preset.custom_minimum_size.x=150
	styles.add_child(_preset)
	_preset.item_selected.connect(func(_i: int) -> void:
		if _network():
			_sync_controls())
	_lanes_a=_lane_spin(styles,"Fwd lanes")
	_lanes_b=_lane_spin(styles,"Rev lanes")
	var actions:=HBoxContainer.new()
	_network_tools.add_child(actions)
	_mode=OptionButton.new()
	for caption: String in ["Draw Road","Snap T","Add Parking"]:
		_mode.add_item(caption)
	actions.add_child(_mode)
	_mode.item_selected.connect(func(_i: int) -> void: _clear_plan())
	_button(actions,"Apply",_apply_plan)
	_button(actions,"Clear",_clear_plan)
	_button(actions,"Undo",_history_step.bind(true))
	_button(actions,"Redo",_history_step.bind(false))
	_network_tools.hide()


func _lane_spin(parent: Container, caption: String) -> SpinBox:
	var label:=Label.new()
	label.text=caption
	UITextStandard.attach(label,UITextStandard.Role.CAPTION)
	parent.add_child(label)
	var spin:=SpinBox.new()
	spin.min_value=0
	spin.max_value=8
	spin.step=1
	spin.custom_minimum_size.x=62
	parent.add_child(spin)
	return spin


func _network() -> bool:
	return bool(_source.get("editable_network",false))


func _selected_profile() -> String:
	if _network() and _preset.selected>=0:
		return str(_preset.get_item_metadata(_preset.selected))
	return str(_source.get("profile_id",""))


func _pick_plan(event: InputEvent) -> void:
	if not _network() or not event is InputEventMouseButton or not event.pressed:
		return
	if event.button_index==MOUSE_BUTTON_RIGHT:
		if not _pending.is_empty():
			_pending.pop_back()
	elif event.button_index==MOUSE_BUTTON_LEFT:
		var picked: Vector2=_preview.plan_point(event.position)
		if not picked.is_finite():
			return
		var limit:=24 if _mode.selected==0 else (2 if _mode.selected==1 else 1)
		if _pending.size()>=limit:
			_status.text="Apply or clear the current selection."
			return
		_pending.append(Vector3(picked.x,float(_source.height),picked.y))
	else:
		return
	_preview.configure_plan(_source.bounds,_pending)
	_status.text=_plan_status()
	_preview.accept_event()


func _apply_plan() -> void:
	if not _apply_preview():
		return
	var mode:=_mode.selected
	var accepted:=false
	if mode==0 and _pending.size()>=2:
		var a:=_plan_node(_pending.front())
		var b:=_plan_node(_pending.back(),a)
		accepted=_session.draw(_new_id(_session.graph.segments,"road"),_selected_profile(),a,
			_pending.front(),b,_pending.back(),_pending.slice(1,_pending.size()-1))
	elif mode==1 and _pending.size()==2:
		var nearest:=_clip_pick(_pending[0],false)
		if nearest.is_empty():
			_status.text="Click at the middle of an existing road to snap a T."
			return
		var road_id:=_new_id(_session.graph.segments,"t_branch")
		var point_id:=_new_id(_session.graph.nodes,"t_joint")
		accepted=_session.snap_t(nearest.road,road_id+"_through",point_id,_pending[0],road_id,
			_plan_node(_pending[1],point_id),_pending[1],_selected_profile())
	elif mode==2 and _pending.size()==1:
		accepted=_place_plan_lot(_pending[0])
	else:
		_status.text=_plan_status()
		return
	if not accepted:
		_status.text=_session.message if not _session.message.is_empty() else "Pick an unobstructed curb at least 6 m from a corner."
		return
	_pending.clear()
	_refresh_plan()


func _history_step(reverse: bool) -> void:
	if _session==null:
		return
	if reverse:
		_session.undo()
	else:
		_session.redo()
	_pending.clear()
	_graph=_session.graph
	_sync_controls()
	_refresh_plan()


func _refresh_plan() -> void:
	_graph=_session.graph
	var coded:=Codec.encode(_source.graph.map_id,_source.base_sha256,_graph)
	_preview.show_bake(coded.baked,_session.cooked.recipe.parking_links)
	_preview.configure_plan(_source.bounds,_pending)
	_status.text=_plan_status()


func _clear_plan() -> void:
	_pending.clear()
	if _network():
		_preview.configure_plan(_source.bounds,_pending)
		_status.text=_plan_status()


func _plan_status() -> String:
	var prompts:=["Click both ends and any bend points, then Apply. Right-click undoes a point.",
		"Click the road to split, then the branch endpoint. Apply snaps the T.",
		"Click a straight road edge. Apply fits a 6 m wide parking apron."]
	return "%s  [%d selected]" % [prompts[_mode.selected],_pending.size()]


func _plan_node(p: Vector3, other := "") -> String:
	var best:=Session.SNAP_M
	var id:=""
	for node_id: String in _session.graph.nodes:
		var n: Dictionary=_session.graph.nodes[node_id]
		var d:=p.distance_to(Vector3(n.position[0],n.position[1],n.position[2]))
		if d<best and int(n.grade)==0 and node_id!=other:
			best=d
			id=node_id
	return id if not id.is_empty() else _new_id(_session.graph.nodes,"n",other)


static func _new_id(table: Dictionary, prefix: String, other := "") -> String:
	var index:=table.size()+1
	var id:="%s_%d" % [prefix,index]
	while table.has(id) or id==other:
		index+=1
		id="%s_%d" % [prefix,index]
	return id


func _clip_pick(p: Vector3, edge: bool) -> Dictionary:
	var document:=Codec.encode(_source.graph.map_id,_source.base_sha256,_session.graph)
	var result: Dictionary={}
	if not document.ok:
		return result
	var best:=4.0 if edge else 3.0
	for id: String in document.baked.segments:
		var segment: Dictionary=document.baked.segments[id]
		var paths: Array=[segment.left,segment.right] if edge else [segment.centerline]
		for line: PackedVector3Array in paths:
			for i: int in range(1,line.size()):
				var candidate:=Geometry3D.get_closest_point_to_segment(p,line[i-1],line[i])
				var dist:=candidate.distance_to(p)
				if dist<best:
					best=dist
					result={"road":id,"p":candidate,"a":line[i-1],"b":line[i],
						"inside":(segment.centerline[i-1]+segment.centerline[i])*.5}
	return result


func _place_plan_lot(p: Vector3) -> bool:
	var hit:=_clip_pick(p,true)
	if hit.is_empty() or hit.p.distance_to(hit.a)<3.3 or hit.p.distance_to(hit.b)<3.3:
		return false
	var along: Vector3=(hit.b-hit.a).normalized()
	var outside:=Vector3(-along.z,0.0,along.x).normalized()
	if outside.dot(hit.p-hit.inside)<0.0:
		outside=-outside
	var a: Vector3=hit.p-along*3.0
	var b: Vector3=hit.p+along*3.0
	var corners: Array[Vector3]=[a,b,b+outside*7.0,a+outside*7.0]
	return _session.place_parking(_new_id(_session.graph.get("parking",{}),"bay"),hit.road,hit.p,corners)


func _label(text: String, role: int) -> Label:
	var label := Label.new()
	label.text = text
	UITextStandard.attach(label, role)
	add_child(label)
	return label


func _button(row: Container, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.custom_minimum_size.y = 38.0
	UITextStandard.attach(button, UITextStandard.Role.BODY)
	button.pressed.connect(action)
	row.add_child(button)
	return button


class RoadPreview extends Control:
	var _baked: Dictionary
	var _lots: Dictionary = {}
	var _plan_bounds := Rect2()
	var _picks: Array[Vector3] = []

	func _ready() -> void:
		clip_contents = true
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		resized.connect(queue_redraw)

	func show_bake(baked: Dictionary, parking: Dictionary = {}) -> void:
		_baked = baked
		_lots = parking
		queue_redraw()


	func configure_plan(bounds: Rect2, picks: Array[Vector3]) -> void:
		_plan_bounds=bounds
		_picks.assign(picks)
		mouse_filter=Control.MOUSE_FILTER_STOP if bounds.has_area() else Control.MOUSE_FILTER_IGNORE
		queue_redraw()


	func plan_point(panel_point: Vector2) -> Vector2:
		if not _plan_bounds.has_area():
			return Vector2.INF
		var scale:=_fit(_plan_bounds)
		var world: Vector2=(panel_point-_origin(_plan_bounds,scale))/scale
		return world if _plan_bounds.has_point(world) else Vector2.INF


	func _fit(bounds: Rect2) -> float:
		return maxf(.001,minf((size.x-28.0)/bounds.size.x,(size.y-28.0)/bounds.size.y))


	func _origin(bounds: Rect2, scale: float) -> Vector2:
		return size*.5-bounds.get_center()*scale

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color("#121926"))
		var bounds:=_plan_bounds
		var has_bounds:=bounds.has_area()
		if not has_bounds:
			for edge: Dictionary in _baked.get("segments",{}).values():
				for p: Vector3 in edge.faces:
					var flat := Vector2(p.x, p.z)
					bounds = bounds.expand(flat) if has_bounds else Rect2(flat, Vector2.ZERO)
					has_bounds = true
		if not has_bounds or not bounds.has_area():
			return
		var scale:=_fit(bounds)
		var origin:=_origin(bounds,scale)
		if _plan_bounds.has_area():
			draw_rect(Rect2(origin+bounds.position*scale,bounds.size*scale),Color("#25343b"))
			draw_line(origin+Vector2(-256.0,bounds.position.y)*scale,
				origin+Vector2(-256.0,bounds.end.y)*scale,Color("#546672"),1.0)
		for edge: Dictionary in _baked.get("segments",{}).values():
			_faces(edge.faces, origin, scale)
		for junction: Dictionary in _baked.get("junctions",{}).values():
			_faces(junction.faces, origin, scale)
		for edge: Dictionary in _baked.get("segments",{}).values():
			var profile: Dictionary = _baked.profiles[edge.profile_id]
			for i in range(profile.mark_offsets_m.size()):
				var across: float = (profile.mark_offsets_m[i] + profile.left_m) / (profile.left_m + profile.right_m)
				var kind: String = profile.mark_kinds[i]
				for j in range(1, edge.left.size()):
					var from: Vector3 = edge.left[j - 1].lerp(edge.right[j - 1], across)
					var to: Vector3 = edge.left[j].lerp(edge.right[j], across)
					var a := origin + Vector2(from.x, from.z) * scale
					var b := origin + Vector2(to.x, to.z) * scale
					if kind == "lane":
						draw_dashed_line(a, b, Color.WHITE, 1.4, 5.0, false)
					else:
						draw_line(a, b, Color("#ffdf7f") if kind == "center" else Color.WHITE, 1.3, true)

		for lot: Dictionary in _lots.values():
			var polygon:=PackedVector2Array()
			for p: Array in lot.polygon_mm:
				polygon.append(origin+Vector2(p[0],p[2])*.001*scale)
			draw_colored_polygon(polygon,Color("#587c8b"))
		var previous:=Vector2.INF
		for p: Vector3 in _picks:
			var point:=origin+Vector2(p.x,p.z)*scale
			if previous.is_finite():
				draw_line(previous,point,Color.CYAN,2.0,true)
			draw_circle(point,3.0,Color.CYAN)
			previous=point

	func _faces(faces: PackedVector3Array, origin: Vector2, scale: float) -> void:
		for i in range(0, faces.size(), 3):
			var triangle := PackedVector2Array()
			for j in range(3):
				var p := faces[i + j]
				triangle.append(origin + Vector2(p.x, p.z) * scale)
			draw_colored_polygon(triangle, Color("#638092"))
