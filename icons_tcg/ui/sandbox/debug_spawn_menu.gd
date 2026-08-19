## DebugSpawnMenu — sandbox popup for spawning any creature (Icon / Minion) directly into a
## chosen board slot. Reuses CardBrowserController for the card grid, restricted to creatures;
## picking one emits creature_spawn_requested with the targeted slot/row/side and closes.
class_name DebugSpawnMenu
extends PanelContainer

signal creature_spawn_requested(card_def: CardDefinition, slot: int, is_front: bool, is_player: bool)
signal closed

var _target_slot: int = -1
var _target_is_front: bool = true
var _target_is_player: bool = true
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

	# Title
	var title := Label.new()
	title.text = "Debug Spawn Menu"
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
## full card grid is expensive, so it is deferred until actually needed. The source is
## restricted to creatures (Icons + Minions) — board slots can't hold Gear or Specials.
## The browser's filter bar is lifted into a narrow left column (see SideFilterLayout.install).
func _ensure_browser() -> void:
	if _card_browser != null:
		return
	var browser_scene: PackedScene = preload("res://icons_tcg/ui/card_browser.tscn")
	_card_browser = browser_scene.instantiate()
	# Seed BEFORE entering the tree so the pool builds from just the creatures.
	_card_browser.set_card_source(_creature_card_defs())
	_card_browser.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card_browser.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_card_browser.card_selected.connect(_on_browser_card_selected)
	SideFilterLayout.install(_vbox, _card_browser, _close_btn)
	_card_browser.set_compact_mode(true)

## Every Icon / Minion in the catalogue — the only card classes a board slot can hold.
func _creature_card_defs() -> Array:
	var out: Array[CardDefinition] = []
	for c: CardDefinition in CardDatabase.get_all_cards():
		if c.card_class == Constants.CardClass.ICON or c.card_class == Constants.CardClass.MINION:
			out.append(c)
	return out

func open_for_slot(slot_index: int, is_front_row: bool, is_player: bool) -> void:
	_ensure_browser()
	_target_slot = slot_index
	_target_is_front = is_front_row
	_target_is_player = is_player

	# Large centered popup (most of the screen, but not all) — room for the left filter column
	# plus a wide card grid.
	var vp_size: Vector2 = get_viewport_rect().size
	custom_minimum_size = Vector2(vp_size.x * 0.82, vp_size.y * 0.86)
	size = custom_minimum_size
	position = (vp_size - size) * 0.5

	visible = true

func _on_browser_card_selected(card_def: CardDefinition) -> void:
	creature_spawn_requested.emit(card_def, _target_slot, _target_is_front, _target_is_player)
	visible = false
