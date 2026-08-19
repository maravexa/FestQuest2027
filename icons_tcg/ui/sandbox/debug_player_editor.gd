## DebugPlayerEditor — edits the player's identity square: display name, profile-picture card art,
## and current / max HP. The picture is applied live the moment a card is clicked
## (profile_picture_chosen); name + HP are applied together on Apply (player_edited). A card
## browser supplies the profile-picture art, the same card-id-as-avatar model the rest of the
## game uses.
class_name DebugPlayerEditor
extends PanelContainer

signal player_edited(new_name: String, current_hp: int, max_hp: int)
signal profile_picture_chosen(card_def: CardDefinition)
signal closed

var _card_browser: CardBrowserController = null
var _vbox: VBoxContainer = null
var _name_input: LineEdit = null
var _hp_input: SpinBox = null
var _max_hp_input: SpinBox = null
var _apply_btn: Button = null
var _close_btn: Button = null

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	_apply_debug_style()
	_build_layout()

func _apply_debug_style() -> void:
	MenuStyle.apply_popup_panel(self)

func _build_layout() -> void:
	set_anchors_preset(Control.PRESET_CENTER)

	_vbox = VBoxContainer.new()
	_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_vbox.add_theme_constant_override("separation", 6)
	add_child(_vbox)

	var title := Label.new()
	title.text = "Edit Player Square"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 14)
	title.add_theme_color_override("font_color", Color(0.9, 0.72, 0.2))
	_vbox.add_child(title)

	# Name + HP fields in a 2-column grid.
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 4)
	_vbox.add_child(grid)

	var name_lbl := Label.new()
	name_lbl.text = "Name:"
	name_lbl.add_theme_font_size_override("font_size", 12)
	name_lbl.add_theme_color_override("font_color", Color.WHITE)
	grid.add_child(name_lbl)

	_name_input = LineEdit.new()
	_name_input.custom_minimum_size = Vector2(180, 0)
	grid.add_child(_name_input)

	_hp_input = _add_stat_row(grid, "Current HP:")
	_max_hp_input = _add_stat_row(grid, "Max HP:")

	var hint := Label.new()
	hint.text = "Click a card below to use its art as the profile picture:"
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Color(0.75, 0.75, 0.8))
	_vbox.add_child(hint)

	# Apply / Close button row (kept last; the browser is inserted above it on first open).
	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 10)
	_vbox.add_child(btn_row)

	_apply_btn = Button.new()
	_apply_btn.text = "Apply"
	_apply_btn.pressed.connect(_on_apply_pressed)
	btn_row.add_child(_apply_btn)

	_close_btn = Button.new()
	_close_btn.text = "Close"
	_close_btn.pressed.connect(func() -> void: closed.emit())
	btn_row.add_child(_close_btn)

func _add_stat_row(grid: GridContainer, label_text: String) -> SpinBox:
	var lbl := Label.new()
	lbl.text = label_text
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", Color.WHITE)
	grid.add_child(lbl)

	var spin := SpinBox.new()
	spin.min_value = 0
	spin.max_value = 9999
	spin.step = 1
	spin.custom_minimum_size = Vector2(70, 0)
	spin.add_theme_font_size_override("font_size", 12)
	grid.add_child(spin)
	return spin

## Builds the card browser (full catalogue) the first time the editor is opened — its art is
## the source for the profile picture. Deferred so an ordinary match never pays the cost. The
## browser's filter bar is lifted into a narrow left column (see SideFilterLayout.install).
func _ensure_browser() -> void:
	if _card_browser != null:
		return
	var browser_scene: PackedScene = preload("res://icons_tcg/ui/card_browser.tscn")
	_card_browser = browser_scene.instantiate()
	_card_browser.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card_browser.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_card_browser.card_selected.connect(_on_browser_card_selected)
	# Keep the button row last; the content row (filters + grid) slots in just above it.
	SideFilterLayout.install(_vbox, _card_browser, _close_btn.get_parent())
	_card_browser.set_compact_mode(true)
	# A debug editor rewrites board state outside the economy entirely, so it ignores the campaign
	# season unlocks that hide S26/S27 from the player-facing grids.
	_card_browser.set_show_locked_seasons(true)

func open_for_player(current_name: String, current_hp: int, max_hp: int) -> void:
	_ensure_browser()
	_name_input.text = current_name
	_max_hp_input.value = max_hp
	_hp_input.value = current_hp

	var vp_size: Vector2 = get_viewport_rect().size
	custom_minimum_size = Vector2(vp_size.x * 0.82, vp_size.y * 0.86)
	size = custom_minimum_size
	position = (vp_size - size) * 0.5
	visible = true

func _on_apply_pressed() -> void:
	player_edited.emit(_name_input.text, int(_hp_input.value), int(_max_hp_input.value))

func _on_browser_card_selected(card_def: CardDefinition) -> void:
	profile_picture_chosen.emit(card_def)
