## DebugHandAddMenu — sandbox popup that lets the player add any catalogue card straight
## to their hand. Reuses CardBrowserController for the card grid; picking a card emits
## card_to_hand_requested and closes the popup.
class_name DebugHandAddMenu
extends PanelContainer

signal card_to_hand_requested(card_def: CardDefinition)
signal closed

var _card_browser: CardBrowserController = null
var _vbox: VBoxContainer = null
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
	title.text = "Add Card to Hand"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 14)
	title.add_theme_color_override("font_color", Color(0.9, 0.72, 0.2))
	_vbox.add_child(title)

	# Close button. The card browser (~395 card nodes) is built lazily on first
	# open so a sandbox match doesn't pay that cost up front — see _ensure_browser.
	_close_btn = Button.new()
	_close_btn.text = "Close"
	_close_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	_close_btn.pressed.connect(func() -> void: closed.emit())
	_vbox.add_child(_close_btn)

## Builds the card browser the first time the menu is opened. Instantiating the
## full card grid is expensive, so it is deferred until actually needed. The browser's filter
## bar is lifted into a narrow left column (see SideFilterLayout.install).
func _ensure_browser() -> void:
	if _card_browser != null:
		return
	var browser_scene: PackedScene = preload("res://icons_tcg/ui/card_browser.tscn")
	_card_browser = browser_scene.instantiate()
	_card_browser.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card_browser.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_card_browser.card_selected.connect(_on_browser_card_selected)
	SideFilterLayout.install(_vbox, _card_browser, _close_btn)
	_card_browser.set_compact_mode(true)
	# A debug menu spawns cards outside the economy entirely, so it ignores the campaign season
	# unlocks that hide S26/S27 from the player-facing grids.
	_card_browser.set_show_locked_seasons(true)

func open() -> void:
	_ensure_browser()
	var vp_size: Vector2 = get_viewport_rect().size
	custom_minimum_size = Vector2(vp_size.x * 0.82, vp_size.y * 0.86)
	size = custom_minimum_size
	position = (vp_size - size) * 0.5
	visible = true

func _on_browser_card_selected(card_def: CardDefinition) -> void:
	card_to_hand_requested.emit(card_def)
	visible = false
