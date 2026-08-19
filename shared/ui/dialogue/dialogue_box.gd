## DialogueBox — the reusable dialogue component.
##
## A self-contained, drop-in panel that renders one DialogueLine: an optional portrait (2D texture
## OR a live 3D object), a speaker-name row, and a BBCode (rich-text) body with an optional
## typewriter reveal. It is intentionally context-agnostic — cutscenes, NPC chatter, tutorials and
## the like all instance it the same way:
##
##     var box := DialogueBox.new()
##     add_child(box)
##     box.show_line(my_line)
##     await box.reveal_finished        # (optional) wait for the typewriter
##
## Styling is exposed through @export knobs so a host can match its own look without a full theme
## dependency; the defaults are a neutral cinematic dark bar suited to cutscenes.
class_name DialogueBox
extends PanelContainer

## Emitted when the typewriter finishes (or immediately, deferred, for instant lines). A host that
## gates "advance" on a fully-revealed line listens to this.
signal reveal_finished

@export_group("Style")
@export var panel_color: Color = Color(0.04, 0.04, 0.06, 0.9)
@export var border_color: Color = Color(0.8, 0.6, 0.0, 0.85)
@export var text_color: Color = Color(0.93, 0.93, 0.96, 1.0)
@export var body_font_size: int = 22
@export var name_font_size: int = 24
## Square edge length of the portrait frame, in px.
@export var portrait_size: int = 150

var _row: HBoxContainer
var _portrait_frame: PanelContainer
var _portrait_2d: TextureRect
var _portrait_3d: DialoguePortrait3D = null
var _portrait_placeholder: Label
var _text_col: VBoxContainer
var _name_label: Label
var _body: RichTextLabel
var _advance_hint: Label

# Typewriter state.
var _revealing: bool = false
var _reveal_accum: float = 0.0
var _reveal_speed: float = 45.0
var _total_chars: int = 0


func _ready() -> void:
	_build()
	set_process(false)


func _build() -> void:
	var panel := StyleBoxFlat.new()
	panel.bg_color = panel_color
	panel.border_color = border_color
	panel.set_border_width_all(2)
	panel.set_corner_radius_all(10)
	panel.content_margin_left = 18
	panel.content_margin_right = 18
	panel.content_margin_top = 14
	panel.content_margin_bottom = 14
	add_theme_stylebox_override("panel", panel)

	_row = HBoxContainer.new()
	_row.add_theme_constant_override("separation", 16)
	add_child(_row)

	_portrait_frame = PanelContainer.new()
	_portrait_frame.custom_minimum_size = Vector2(portrait_size, portrait_size)
	_portrait_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_portrait_frame.clip_contents = true
	var pframe := StyleBoxFlat.new()
	pframe.bg_color = Color(0.0, 0.0, 0.0, 0.35)
	pframe.border_color = Color(border_color.r, border_color.g, border_color.b, 0.6)
	pframe.set_border_width_all(2)
	pframe.set_corner_radius_all(8)
	_portrait_frame.add_theme_stylebox_override("panel", pframe)
	_row.add_child(_portrait_frame)

	_portrait_2d = TextureRect.new()
	_portrait_2d.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait_2d.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_portrait_2d.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_portrait_frame.add_child(_portrait_2d)

	_portrait_placeholder = Label.new()
	_portrait_placeholder.text = "?"
	_portrait_placeholder.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_portrait_placeholder.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_portrait_placeholder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_portrait_placeholder.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	_portrait_placeholder.add_theme_font_size_override("font_size", 48)
	_portrait_frame.add_child(_portrait_placeholder)

	_text_col = VBoxContainer.new()
	_text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_text_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_text_col.add_theme_constant_override("separation", 6)
	_row.add_child(_text_col)

	_name_label = Label.new()
	_name_label.add_theme_font_size_override("font_size", name_font_size)
	_name_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	_name_label.add_theme_constant_override("outline_size", 3)
	_name_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_text_col.add_child(_name_label)

	_body = RichTextLabel.new()
	_body.bbcode_enabled = true
	_body.fit_content = false
	_body.scroll_active = false
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_theme_font_size_override("normal_font_size", body_font_size)
	_body.add_theme_color_override("default_color", text_color)
	_text_col.add_child(_body)

	_advance_hint = Label.new()
	_advance_hint.text = "▶"
	_advance_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_advance_hint.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	_advance_hint.add_theme_font_size_override("font_size", 20)
	_advance_hint.visible = false
	_text_col.add_child(_advance_hint)


## Shows a line: speaker, portrait and body. Starts the typewriter unless the line's
## chars_per_second is <= 0 (then the line is shown whole and reveal_finished fires next frame).
func show_line(line: DialogueLine) -> void:
	if line == null:
		clear()
		return

	# Speaker name row (hidden for pure narration).
	if line.speaker_name.strip_edges() == "":
		_name_label.visible = false
	else:
		_name_label.visible = true
		_name_label.text = line.speaker_name
		_name_label.add_theme_color_override("font_color", line.speaker_color)

	_apply_portrait(line)

	# Body text + reveal.
	_body.text = line.text
	_total_chars = _body.get_total_character_count()
	_advance_hint.visible = false
	if line.chars_per_second <= 0.0 or _total_chars <= 0:
		_body.visible_characters = -1
		_revealing = false
		set_process(false)
		_advance_hint.visible = true
		reveal_finished.emit.call_deferred()
	else:
		_body.visible_characters = 0
		_reveal_accum = 0.0
		_reveal_speed = line.chars_per_second
		_revealing = true
		set_process(true)


## True while the typewriter is still revealing characters.
func is_revealing() -> bool:
	return _revealing


## Completes the typewriter immediately (the standard "click reveals the rest of the line" feel).
func skip_reveal() -> void:
	if not _revealing:
		return
	_body.visible_characters = -1
	_revealing = false
	set_process(false)
	_advance_hint.visible = true
	reveal_finished.emit()


## Resets the box to empty.
func clear() -> void:
	_revealing = false
	set_process(false)
	_name_label.visible = false
	_body.text = ""
	_advance_hint.visible = false
	_portrait_2d.texture = null
	_portrait_2d.visible = false
	_portrait_placeholder.visible = false
	_portrait_frame.visible = false
	if _portrait_3d != null:
		_portrait_3d.set_rendering_enabled(false)


func _apply_portrait(line: DialogueLine) -> void:
	# Side ordering: portrait first (LEFT) or last (RIGHT) within the row.
	_row.move_child(_portrait_frame, 0 if line.portrait_side == DialogueLine.PortraitSide.LEFT else _row.get_child_count() - 1)

	match line.portrait_kind:
		DialogueLine.PortraitKind.TEXTURE_2D:
			_portrait_frame.visible = true
			_portrait_2d.visible = true
			_portrait_2d.texture = line.portrait_texture
			_portrait_placeholder.visible = line.portrait_texture == null
			if _portrait_3d != null:
				_portrait_3d.set_rendering_enabled(false)
		DialogueLine.PortraitKind.MODEL_3D:
			_portrait_frame.visible = true
			_portrait_2d.visible = false
			_portrait_2d.texture = null
			_ensure_portrait_3d()
			_portrait_3d.set_rendering_enabled(true)
			var ok: bool = _portrait_3d.set_model(line.portrait_model_path)
			_portrait_placeholder.visible = not ok
			if not ok:
				_portrait_3d.set_rendering_enabled(false)
		_:
			_portrait_frame.visible = false
			_portrait_2d.visible = false
			_portrait_placeholder.visible = false
			if _portrait_3d != null:
				_portrait_3d.set_rendering_enabled(false)


## Lazily creates the 3D portrait the first time a MODEL_3D line is shown — so a box that only ever
## renders 2D / no portrait never spins up a SubViewport.
func _ensure_portrait_3d() -> void:
	if _portrait_3d != null:
		return
	_portrait_3d = DialoguePortrait3D.new()
	_portrait_3d.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_portrait_frame.add_child(_portrait_3d)
	# Keep it behind the placeholder so the "?" can show on load failure.
	_portrait_frame.move_child(_portrait_3d, 0)


func _process(delta: float) -> void:
	if not _revealing:
		return
	_reveal_accum += delta * _reveal_speed
	var shown: int = int(_reveal_accum)
	if shown >= _total_chars:
		_body.visible_characters = -1
		_revealing = false
		set_process(false)
		_advance_hint.visible = true
		reveal_finished.emit()
	else:
		_body.visible_characters = shown
