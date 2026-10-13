class_name CoinFlipOverlay
extends Control
## Input-blocking presentation of an already-resolved two-sided opening decision.
##
## The caller owns authority: this control never chooses a result or consumes RNG. Configure it
## before adding it to the tree, then await `finished`. `winner_text` and `face_textures` remain as
## compatibility fields for existing callers; new code should use configure() so semantic result
## identity is never inferred from display copy.

signal finished
signal completed(result_id: StringName, shown: bool)

const GOLD := Color("f2cc4d")
const INK := Color("17131f")
const SPIN_DURATION := 2.0
const RESULT_DURATION := 1.0
const FLIP_COUNT := 10
const FACE_ICON_PADDING := 24

var winner_text := "FIRST PLAYER GOES FIRST"
## Optional pair of face textures. Empty preserves the standard I / II fallback.
var face_textures: Array[Texture2D] = []
var result_index: int = 0
var result_id: StringName = &"face_0"
var heading_text := "COIN FLIP"
var face_labels: PackedStringArray = PackedStringArray(["I", "II"])
var face_accessible_names: PackedStringArray = PackedStringArray(["First side", "Second side"])
var spin_duration := SPIN_DURATION
var result_duration := RESULT_DURATION
var flip_count := FLIP_COUNT
var allow_skip := false
var reduced_motion := false
var palette: Dictionary = {}

var _coin: PanelContainer
var _face: Label
var _face_icon: TextureRect
var _result: Label
var _active_tween: Tween
var _presenting := false
var _settled := false


## Canonical TCG-family preset: absolute side 0 is Living and side 1 is Undead. Result copy remains
## caller-owned so a local seat can say YOU/OPPONENT without changing the face every peer sees.
static func tcg_opening_request(index: int, semantic_id: StringName, result_text: String) -> Dictionary:
	return {
		"result_index": clampi(index, 0, 1),
		"result_id": semantic_id,
		"result_text": result_text,
		"faces": [
			{"id": &"living", "label": "I",
				"texture": Constants.get_living_type_icon(Constants.LivingType.LIVING),
				"accessible_name": "Living"},
			{"id": &"undead", "label": "II",
				"texture": Constants.get_living_type_icon(Constants.LivingType.UNDEAD),
				"accessible_name": "Undead"},
		],
	}


## Validated, dictionary-based boundary suitable for first-party hosts and declarative examples.
## Faces are `{id, label, texture, accessible_name}`. Unknown keys are ignored for forward-compatible
## callers. Returns false without mutating the current request when the shape is invalid.
func configure(request: Dictionary) -> bool:
	var requested_faces: Variant = request.get("faces", [])
	if not requested_faces is Array or requested_faces.size() != 2:
		return false
	var requested_index := int(request.get("result_index", -1))
	if requested_index not in [0, 1]:
		return false
	var labels := PackedStringArray()
	var names := PackedStringArray()
	var textures: Array[Texture2D] = []
	for raw_face: Variant in requested_faces:
		if not raw_face is Dictionary:
			return false
		var face: Dictionary = raw_face
		labels.append(str(face.get("label", "")))
		names.append(str(face.get("accessible_name", face.get("label", ""))))
		var texture: Variant = face.get("texture")
		if texture != null and not texture is Texture2D:
			return false
		textures.append(texture as Texture2D)
	result_index = requested_index
	var resolved_face: Dictionary = requested_faces[result_index]
	result_id = StringName(str(request.get("result_id", resolved_face.get("id", "face_%d" % result_index))))
	winner_text = str(request.get("result_text", winner_text))
	heading_text = str(request.get("heading", heading_text))
	face_labels = labels
	face_accessible_names = names
	face_textures = textures
	spin_duration = maxf(0.0, float(request.get("spin_duration", SPIN_DURATION)))
	result_duration = maxf(0.0, float(request.get("result_duration", RESULT_DURATION)))
	flip_count = maxi(0, int(request.get("flip_count", FLIP_COUNT)))
	allow_skip = bool(request.get("allow_skip", false))
	reduced_motion = bool(request.get("reduced_motion", false))
	var requested_palette: Variant = request.get("palette", {})
	palette = requested_palette.duplicate(true) if requested_palette is Dictionary else {}
	return true


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	z_index = 200
	_build_ui()
	present.call_deferred()


func _exit_tree() -> void:
	if _presenting and not _settled:
		_complete(false, false)


func _input(event: InputEvent) -> void:
	if not _presenting:
		return
	if allow_skip and (event.is_action_pressed(&"ui_accept") or event.is_action_pressed(&"ui_cancel")):
		get_viewport().set_input_as_handled()
		_finish_immediately()
	elif event is InputEventKey or event is InputEventJoypadButton:
		# Pointer events are stopped by mouse_filter. Mark global key/pad input handled as a second
		# presentation-layer guard; authoritative hosts must still keep their action gate closed.
		get_viewport().set_input_as_handled()


func is_presenting() -> bool:
	return _presenting and not _settled


func present() -> void:
	if _presenting or _settled or not is_inside_tree():
		return
	_presenting = true
	_play()


func cancel() -> void:
	if _settled:
		return
	if _active_tween != null and _active_tween.is_valid():
		_active_tween.kill()
	_complete(false)


func _build_ui() -> void:
	var gold: Color = palette.get("accent", GOLD)
	var ink: Color = palette.get("coin_ink", INK)
	var banner := PanelContainer.new()
	banner.name = "CoinFlipBanner"
	banner.anchor_top = 1.0 / 3.0
	banner.anchor_right = 1.0
	banner.anchor_bottom = 2.0 / 3.0
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var banner_style := StyleBoxFlat.new()
	banner_style.bg_color = palette.get("banner", Color(0.015, 0.015, 0.025, 0.84))
	banner_style.border_color = palette.get("border", Color(gold, 0.72))
	banner_style.border_width_top = 2
	banner_style.border_width_bottom = 2
	banner.add_theme_stylebox_override("panel", banner_style)
	add_child(banner)

	var centre := CenterContainer.new()
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.add_child(centre)
	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 20)
	centre.add_child(column)
	var heading := Label.new()
	heading.name = "Heading"
	heading.text = heading_text
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.add_theme_font_size_override("font_size", 42)
	heading.add_theme_color_override("font_color", palette.get("heading", Color.WHITE))
	column.add_child(heading)

	var coin_holder := CenterContainer.new()
	coin_holder.custom_minimum_size = Vector2(180, 180)
	column.add_child(coin_holder)
	_coin = PanelContainer.new()
	_coin.name = "Coin"
	_coin.custom_minimum_size = Vector2(160, 160)
	var coin_style := StyleBoxFlat.new()
	coin_style.bg_color = palette.get("coin", gold)
	coin_style.border_color = palette.get("coin_border", Color.WHITE)
	coin_style.set_border_width_all(5)
	coin_style.set_corner_radius_all(80)
	_coin.add_theme_stylebox_override("panel", coin_style)
	coin_holder.add_child(_coin)
	_face = Label.new()
	_face.name = "FaceLabel"
	_face.text = "?"
	_face.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_face.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_face.add_theme_font_size_override("font_size", 70)
	_face.add_theme_color_override("font_color", ink)
	_coin.add_child(_face)
	var face_icon_margin := MarginContainer.new()
	face_icon_margin.add_theme_constant_override("margin_left", FACE_ICON_PADDING)
	face_icon_margin.add_theme_constant_override("margin_top", FACE_ICON_PADDING)
	face_icon_margin.add_theme_constant_override("margin_right", FACE_ICON_PADDING)
	face_icon_margin.add_theme_constant_override("margin_bottom", FACE_ICON_PADDING)
	face_icon_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_coin.add_child(face_icon_margin)
	_face_icon = TextureRect.new()
	_face_icon.name = "FaceTexture"
	_face_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_face_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_face_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_face_icon.visible = false
	face_icon_margin.add_child(_face_icon)

	_result = Label.new()
	_result.name = "Result"
	_result.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result.add_theme_font_size_override("font_size", 32)
	_result.add_theme_color_override("font_color", palette.get("result", gold))
	column.add_child(_result)


func _play() -> void:
	if not is_inside_tree() or _settled:
		return
	_coin.pivot_offset = _coin.size * 0.5
	var spins := 0 if reduced_motion else flip_count
	var visible_face := (result_index + spins) % 2
	_set_face(visible_face)
	if spins > 0 and spin_duration > 0.0:
		for _index in spins:
			if _settled:
				return
			visible_face = 1 - visible_face
			_active_tween = create_tween()
			var half_flip := spin_duration / float(spins * 2)
			_active_tween.tween_property(_coin, "scale:x", 0.08, half_flip)
			_active_tween.tween_callback(_set_face.bind(visible_face))
			_active_tween.tween_property(_coin, "scale:x", 1.0, half_flip)
			await _active_tween.finished
	_set_face(result_index)
	_result.text = winner_text
	if result_duration > 0.0:
		_active_tween = create_tween()
		if not reduced_motion and result_duration >= 0.28:
			_active_tween.tween_property(_coin, "scale", Vector2(1.12, 1.12), 0.12)
			_active_tween.tween_property(_coin, "scale", Vector2.ONE, 0.16)
			_active_tween.tween_interval(result_duration - 0.28)
		else:
			_active_tween.tween_interval(result_duration)
		await _active_tween.finished
	_complete(true)


func _finish_immediately() -> void:
	if _active_tween != null and _active_tween.is_valid():
		_active_tween.kill()
	_set_face(result_index)
	_result.text = winner_text
	_complete(true)


func _complete(shown: bool, free_after: bool = true) -> void:
	if _settled:
		return
	_settled = true
	_presenting = false
	completed.emit(result_id, shown)
	finished.emit()
	if free_after and is_inside_tree():
		queue_free()


func _set_face(index: int) -> void:
	index = clampi(index, 0, 1)
	var uses_icons := face_textures.size() >= 2 and face_textures[index] != null
	_face.visible = not uses_icons
	_face_icon.visible = uses_icons
	var accessible := face_accessible_names[index] if face_accessible_names.size() > index else ""
	_coin.tooltip_text = accessible
	_coin.accessibility_name = accessible
	if uses_icons:
		_face_icon.texture = face_textures[index]
	else:
		_face.text = face_labels[index] if face_labels.size() > index else ("I" if index == 0 else "II")
