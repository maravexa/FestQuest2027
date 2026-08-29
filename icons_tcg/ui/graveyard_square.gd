## GraveyardSquare — displays graveyard count and last destroyed creature.
class_name GraveyardSquare
extends PanelContainer

signal graveyard_clicked(is_player: bool)

var _is_player: bool = true
var _header_label: Label = null
var _last_card_label: Label = null

func _ready() -> void:
	_build_ui()
	mouse_filter = Control.MOUSE_FILTER_STOP
	gui_input.connect(_on_gui_input)

func _build_ui() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL

	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0)
	style.set_border_width_all(0)
	style.set_corner_radius_all(3)
	style.set_content_margin_all(3)
	add_theme_stylebox_override("panel", style)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 0)
	add_child(vbox)

	# Header — 20% height
	_header_label = Label.new()
	_header_label.text = "GY (0)"
	_header_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_header_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_header_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_header_label.size_flags_stretch_ratio = 1.0  # 20% (1/5)
	# 12, not 9: `keep_height` pins the logical canvas at 1080 tall, so any shorter window scales
	# every glyph by height/1080 — 9 became 6.4 physical px on the 1366x768 panels this ships to.
	# 12 is the floor that survives that downscale (8.5 px); "GY (0)" is short enough to grow.
	_header_label.add_theme_font_size_override("font_size", UITouch.font_px(12))
	_header_label.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	vbox.add_child(_header_label)

	# Last card area — 80% height
	_last_card_label = Label.new()
	_last_card_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_last_card_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_last_card_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_last_card_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_last_card_label.size_flags_stretch_ratio = 4.0  # 80% (4/5)
	# See the header label above for why 9 was unreadable below 1080p. This one wraps and ellipsises,
	# so the extra 3 px costs a card name a little more trimming rather than legibility.
	_last_card_label.add_theme_font_size_override("font_size", UITouch.font_px(12))
	_last_card_label.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	_last_card_label.clip_text = true
	_last_card_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_last_card_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	vbox.add_child(_last_card_label)

func setup(p_is_player: bool) -> void:
	_is_player = p_is_player

func update_display(graveyard: Array[TCGCardInstance]) -> void:
	_header_label.text = "GY (%d)" % graveyard.size()
	if graveyard.is_empty():
		_last_card_label.text = "---"
		_last_card_label.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	else:
		var last: TCGCardInstance = graveyard.back()
		_last_card_label.text = "%s\n♥%d ⚔%d" % [
			last.definition.card_name,
			last.max_hp,
			last.current_attack
		]
		_last_card_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))

func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			graveyard_clicked.emit(_is_player)
