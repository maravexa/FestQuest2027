## DeckSquare — displays remaining deck count.
class_name DeckSquare
extends PanelContainer

signal deck_clicked(is_player: bool)

var _is_player: bool = true
var _deck_label: Label = null
var _count_label: Label = null
var _style: StyleBoxFlat = null

func _ready() -> void:
	_build_ui()
	mouse_filter = Control.MOUSE_FILTER_STOP
	gui_input.connect(_on_gui_input)

func _build_ui() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL

	_style = StyleBoxFlat.new()
	_style.bg_color = Color(0, 0, 0, 0)
	_style.set_border_width_all(0)
	_style.set_corner_radius_all(3)
	_style.set_content_margin_all(3)
	add_theme_stylebox_override("panel", _style)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 0)
	add_child(vbox)

	# "DECK" label — 20% height
	_deck_label = Label.new()
	_deck_label.text = "DECK"
	_deck_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_deck_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_deck_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_deck_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_deck_label.size_flags_stretch_ratio = 1.0  # 20% (1/5)
	# 12, not 9: `keep_height` pins the logical canvas at 1080 tall, so any shorter window scales
	# every glyph by height/1080 — 9 became 6.4 physical px on the 1366x768 panels this ships to.
	# 12 is the floor that survives that downscale (8.5 px); keep both status labels compact.
	_deck_label.add_theme_font_size_override("font_size", UITouch.font_px(12))
	_deck_label.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	vbox.add_child(_deck_label)

	# Count number — 60% height
	_count_label = Label.new()
	_count_label.text = "0"
	_count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_count_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_count_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_count_label.size_flags_stretch_ratio = 3.0  # 60% (3/5)
	_count_label.add_theme_font_size_override("font_size", 36)
	_count_label.add_theme_color_override("font_color", Color.WHITE)
	vbox.add_child(_count_label)

	# Bottom spacer — 20% height
	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.size_flags_stretch_ratio = 1.0  # 20% (1/5)
	vbox.add_child(spacer)

func set_guild_border(color: Color, width: int) -> void:
	_style.border_color = color
	_style.set_border_width_all(width)

func setup(p_is_player: bool) -> void:
	_is_player = p_is_player

func update_count(remaining: int) -> void:
	if remaining <= 0:
		_count_label.text = "EMPTY"
		_count_label.add_theme_font_size_override("font_size", 22)
		_count_label.add_theme_color_override("font_color", Color("#CC2222"))
	else:
		_count_label.text = str(remaining)
		_count_label.add_theme_font_size_override("font_size", 36)
		_count_label.add_theme_color_override("font_color", Color.WHITE)


func update_revealed_card(card: TCGCardInstance) -> void:
	var known: bool = card != null and card.definition != null
	_deck_label.text = "SEEN" if known else "DECK"
	tooltip_text = "Revealed top card: %s\nOpen deck details to inspect it." % card.definition.card_name \
		if known else ""

func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			deck_clicked.emit(_is_player)
