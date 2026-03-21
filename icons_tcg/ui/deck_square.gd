## DeckSquare — displays remaining deck count.
class_name DeckSquare
extends PanelContainer

signal deck_clicked(is_player: bool)

var _is_player: bool = true
var _deck_label: Label = null
var _count_label: Label = null

func _ready() -> void:
	_build_ui()
	mouse_filter = Control.MOUSE_FILTER_STOP
	gui_input.connect(_on_gui_input)

func _build_ui() -> void:
	custom_minimum_size = Vector2(50, 90)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color("#1A1A2E")
	style.set_border_width_all(1)
	style.border_color = Color("#444466")
	style.set_corner_radius_all(3)
	style.set_content_margin_all(3)
	add_theme_stylebox_override("panel", style)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(vbox)

	_deck_label = Label.new()
	_deck_label.text = "DECK"
	_deck_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_deck_label.add_theme_font_size_override("font_size", 9)
	_deck_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.7))
	vbox.add_child(_deck_label)

	_count_label = Label.new()
	_count_label.text = "0"
	_count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_count_label.add_theme_font_size_override("font_size", 18)
	_count_label.add_theme_color_override("font_color", Color.WHITE)
	vbox.add_child(_count_label)

func setup(p_is_player: bool) -> void:
	_is_player = p_is_player

func update_count(remaining: int) -> void:
	if remaining <= 0:
		_count_label.text = "EMPTY"
		_count_label.add_theme_font_size_override("font_size", 11)
		_count_label.add_theme_color_override("font_color", Color("#CC2222"))
	else:
		_count_label.text = str(remaining)
		_count_label.add_theme_font_size_override("font_size", 18)
		_count_label.add_theme_color_override("font_color", Color.WHITE)

func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			deck_clicked.emit(_is_player)
