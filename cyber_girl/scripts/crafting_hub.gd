## CyberGirlCraftingHub — the CyberGIRL "Crafting" detail screen.
##
## A single tabbed surface that hosts the overworld production menus inside the CyberGIRL device:
## Crafting + Cooking (the shared StationMenu, in its two modes) and Scripting (the ScriptForgeMenu).
## These are the very same menus reached from the in-world stations and the Build-Mode Systems tab —
## reused directly through their embedded mode (no duplicated UI), so there is one source of truth
## per system and both entry points stay in sync.
##
## Hosted by CyberGirlMenu as a detail scene: it sets `back_callback` (→ the Inventory panel) and the
## hub calls it from its Back button / ESC.
class_name CyberGirlCraftingHub
extends PanelContainer

## Theme context for this screen's text roles. CyberGIRL paints its own cyan palette through
## CyberDeckThemeMgr, so roles are attached with `keep_color`: the role supplies size + outline,
## the palette keeps supplying colour.
const CG_TEXT_CONTEXT: StringName = &"cybergirl"

## Set by CyberGirlMenu when shown as a detail; called to return to the Inventory panel.
var back_callback: Callable

## Tab definitions, in display order: id + label.
const _TABS: Array[Dictionary] = [
	{"id": "craft", "label": "Crafting"},
	{"id": "cook", "label": "Cooking"},
	{"id": "script", "label": "Scripting"},
]

var _current_tab: String = "craft"
## The Script Forge keeps its in-progress build across tab switches, so it is opened once lazily.
var _forge_opened: bool = false

var _title_label: Label
var _tab_buttons: Array[Button] = []
var _back_btn: Button
var _content: Control

var _craft_menu: StationMenu
var _cook_menu: StationMenu
var _forge_menu: ScriptForgeMenu


func _ready() -> void:
	# The CyberGIRL pauses the game tree while open, so keep the hub processing/interactive.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	_build_menus()
	CyberDeckThemeMgr.theme_changed.connect(_apply_theme)
	_apply_theme()
	_select_tab("craft")


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_handle_back()
		get_viewport().set_input_as_handled()


# ---------------------------------------------------------------------------
# UI construction
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	MenuStyle.apply_black_background(self)
	set_anchors_preset(Control.PRESET_FULL_RECT)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 32)
	margin.add_theme_constant_override("margin_right", 32)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_bottom", 20)
	add_child(margin)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	margin.add_child(col)

	# Header row: title (left) + Back button (right).
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	col.add_child(header)

	_title_label = Label.new()
	_title_label.text = "CRAFTING"
	UITextStandard.attach(_title_label, UITextStandard.Role.DISPLAY, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(_title_label)

	_back_btn = Button.new()
	_back_btn.text = "Back"
	MenuStyle.style_menu_button(_back_btn, 18, 160, 44)
	_back_btn.focus_mode = Control.FOCUS_NONE
	_back_btn.pressed.connect(_handle_back)
	header.add_child(_back_btn)

	# Tab bar.
	var tab_bar := HBoxContainer.new()
	tab_bar.add_theme_constant_override("separation", 8)
	col.add_child(tab_bar)
	_tab_buttons.clear()
	for tab: Dictionary in _TABS:
		var btn := Button.new()
		btn.text = String(tab["label"])
		btn.focus_mode = Control.FOCUS_NONE
		MenuStyle.style_menu_button(btn, 16, 180, 40)
		var tab_id: String = String(tab["id"])
		btn.pressed.connect(func() -> void: _select_tab(tab_id))
		tab_bar.add_child(btn)
		_tab_buttons.append(btn)

	col.add_child(HSeparator.new())

	# Content holder — a plain Control (not a Container) so each embedded menu fills it via its
	# own full-rect anchors. clip_contents keeps a menu from spilling past the device screen.
	_content = Control.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.clip_contents = true
	col.add_child(_content)


## Instantiates the three reused overworld menus and switches each into embedded mode (catcher and
## Close button hidden, panel filling the host, ui_cancel left to this hub). All start hidden.
func _build_menus() -> void:
	_craft_menu = StationMenu.new()
	_cook_menu = StationMenu.new()
	_forge_menu = ScriptForgeMenu.new()
	for menu: Control in [_craft_menu, _cook_menu, _forge_menu]:
		menu.set_anchors_preset(Control.PRESET_FULL_RECT)
		_content.add_child(menu)
		menu.call("set_embedded", true)
		menu.visible = false


# ---------------------------------------------------------------------------
# Tabs
# ---------------------------------------------------------------------------

func _select_tab(tab_id: String) -> void:
	_current_tab = tab_id
	_craft_menu.visible = tab_id == "craft"
	_cook_menu.visible = tab_id == "cook"
	_forge_menu.visible = tab_id == "script"

	# Re-open the station menus on every show so their ingredient checklists reflect any inventory
	# changes made on the other tab. The forge owns its own state (snippet counts, in-progress build)
	# and refreshes via ScriptForge.snippets_changed, so it is opened just once.
	match tab_id:
		"craft":
			_craft_menu.open("craft")
		"cook":
			_cook_menu.open("cook")
		"script":
			if not _forge_opened:
				_forge_menu.open()
				_forge_opened = true
	_update_tab_styles()


func _update_tab_styles() -> void:
	for i in _tab_buttons.size():
		var btn: Button = _tab_buttons[i]
		var active: bool = String(_TABS[i]["id"]) == _current_tab
		var color: Color = CyberDeckThemeMgr.get_color(&"primary") if active else CyberDeckThemeMgr.get_color(&"dim")
		btn.add_theme_color_override("font_color", color)
		btn.add_theme_color_override("font_hover_color", CyberDeckThemeMgr.get_color(&"primary"))


# ---------------------------------------------------------------------------
# Theme
# ---------------------------------------------------------------------------

func _apply_theme() -> void:
	if _title_label:
		_title_label.add_theme_color_override("font_color", CyberDeckThemeMgr.get_color(&"primary"))
		var heading_font: Font = CyberDeckThemeMgr.get_font(&"heading")
		if heading_font:
			_title_label.add_theme_font_override("font", heading_font)
		else:
			_title_label.remove_theme_font_override("font")
	_update_tab_styles()


# ---------------------------------------------------------------------------
# Navigation
# ---------------------------------------------------------------------------

func _handle_back() -> void:
	if back_callback.is_valid():
		back_callback.call()
	else:
		GameLayerMgr.pop_layer()
