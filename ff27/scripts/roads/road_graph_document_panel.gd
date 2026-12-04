## Small Dev Build Mode panel for the first road authoring asset. It only reads
## or writes authoring documents. A Core edit applies at next map entry; private drafts never override gameplay.
extends VBoxContainer

const Codec = preload("res://ff27/scripts/roads/road_graph_document.gd")
const Binding = preload("res://ff27/scripts/roads/rochester_west_main_junction.gd")
const Store = preload("res://ff27/scripts/roads/road_graph_document_store.gd")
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


func _ready() -> void:
	add_theme_constant_override("separation", 8)
	_title = _label("Roads", UITextStandard.Role.SECTION)
	_preview = RoadPreview.new()
	_preview.custom_minimum_size.y = 144.0
	add_child(_preview)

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
	if is_instance_valid(_preview):
		_preview.show_bake({})


func open_source(source: Dictionary) -> void:
	clear_source()
	if source.is_empty():
		return
	_source = source.duplicate(true)
	_title.text = _source.label
	_store = Store.new(_source.graph.map_id, _source.base_sha256, ProfileMgr.get_profile_dir() if ProfileMgr.has_profile() else "")
	_reload()


func _reload() -> void:
	if _store == null:
		return
	var read: Dictionary = _store.load_core()
	_revision = str(read.get("revision", ""))
	_graph = read.graph if read.ok and read.found else _source.graph.duplicate(true)
	var draft: Dictionary = _store.load_draft()
	_draft_revision = str(draft.get("revision", ""))
	_load_draft.disabled = not draft.ok or not draft.found
	_store_draft.disabled = not draft.ok
	_save.disabled = not read.ok or not OS.has_feature("editor")
	if not _sync_controls():
		_save.disabled = true
		return
	_status.text = "Core · changes apply on next map load." if read.ok else str(read.message)


func _sync_controls() -> bool:
	var profile: Dictionary = _graph.profiles.get(_source.profile_id, {})
	if profile.is_empty():
		_status.text = "The document has no editable profile for this junction."
		_preview.show_bake({})
		return false
	_width.value = float(profile.lane_width_m)
	_paint.selected = maxi(PAINT_MODES.find(profile.markings), 0)
	var speed: Variant = profile.get("speed_limit_mph")
	_speed.value = 0.0 if speed==null else float(speed)
	return _apply_preview()


func _read_local() -> void:
	var read: Dictionary = _store.load_draft()
	if not read.ok or not read.found:
		_status.text = str(read.get("message", "No personal draft."))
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
	if _store == null or not _graph.profiles.has(_source.profile_id):
		return false
	var candidate := _graph.duplicate(true)
	var profile: Dictionary = candidate.profiles[_source.profile_id]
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
	if not Binding.accepts_profile_edit(_source.graph, preview.graph):
		_status.text = "This road document changes imported topology; only width, markings and junction speed can be applied here."
		return false
	_graph = preview.graph
	_preview.show_bake(preview.baked)
	_status.text = "Preview only. Live roads do not change."
	return true


func _save_to_core() -> void:
	if not _apply_preview():
		return
	var saved: Dictionary = _store.save_core(_graph, _revision)
	if not saved.ok:
		_status.text = saved.message
		return
	_revision = saved.revision
	_status.text = "Core saved · applies on next map load." if saved.changed else "No Core asset changes to save."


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

	func _ready() -> void:
		clip_contents = true
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		resized.connect(queue_redraw)

	func show_bake(baked: Dictionary) -> void:
		_baked = baked
		queue_redraw()

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color("#121926"))
		if _baked.is_empty():
			return
		var bounds := Rect2()
		var has_bounds := false
		for edge: Dictionary in _baked.segments.values():
			for p: Vector3 in edge.faces:
				var flat := Vector2(p.x, p.z)
				bounds = bounds.expand(flat) if has_bounds else Rect2(flat, Vector2.ZERO)
				has_bounds = true
		if not has_bounds or bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
			return
		var scale := minf((size.x - 28.0) / bounds.size.x, (size.y - 28.0) / bounds.size.y)
		var origin := size * 0.5 - bounds.get_center() * scale
		for edge: Dictionary in _baked.segments.values():
			_faces(edge.faces, origin, scale)
		for junction: Dictionary in _baked.junctions.values():
			_faces(junction.faces, origin, scale)
		for edge: Dictionary in _baked.segments.values():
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

	func _faces(faces: PackedVector3Array, origin: Vector2, scale: float) -> void:
		for i in range(0, faces.size(), 3):
			var triangle := PackedVector2Array()
			for j in range(3):
				var p := faces[i + j]
				triangle.append(origin + Vector2(p.x, p.z) * scale)
			draw_colored_polygon(triangle, Color("#638092"))
