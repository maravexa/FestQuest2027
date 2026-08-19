## CyberGirlModsPanel — the CyberGIRL "Mods" screen (Controls → Mods).
##
## A CyberGIRL-themed take on the mini-games' shared Mods screen (shared/ui/unified_mods.gd): a
## "MODS" heading above a scrollable list of mod toggles, recoloured with the active CyberGIRL color
## scheme instead of the mini-game menu styling. It lists every mod the device can find — the
## external content mods ModLoader scans from user://mods/ (none ship by default, so that list is
## empty until the player installs one) plus the always-present built-in DEV TOOLS mod.
##
## DEV TOOLS is the same consolidated toggle the mini-games expose: it flips all three shared
## developer tools at once through the DevTools autoload (the ">_" Dev Console button on every
## profile bar plus the Deck / Card editor buttons on the shared EditorNavBar) and shows an ON/OFF
## badge. Disabled by default — the dev surface only appears once a developer opts in here.
##
## Hosted by CyberGirlMenu as a detail scene: it sets `back_callback` (→ the Controls panel) and the
## panel calls it from its Back button / ESC.
class_name CyberGirlModsPanel
extends PanelContainer

## Theme context for this screen's text roles. CyberGIRL paints its own cyan palette through
## CyberDeckThemeMgr, so roles are attached with `keep_color`: the role supplies size + outline,
## the palette keeps supplying colour.
const CG_TEXT_CONTEXT: StringName = &"cybergirl"

## Set by CyberGirlMenu when shown as a detail; called to return to the Controls panel.
var back_callback: Callable

## Right-edge strip reserved on each row for its ON/OFF (or LOADED) badge.
const _BADGE_STRIP: int = 110

var _title_label: Label
var _subtitle_label: Label
var _scan_note: Label
var _mod_list: VBoxContainer
var _back_btn: Button

## One entry per rendered row, holding the nodes/styles needed to recolour on theme change plus the
## ON/OFF query for interactive rows. Keys: button, normal, hover, name_label, sub_label, indicator
## (Label), is_on (Callable), interactive (bool).
var _rows: Array[Dictionary] = []


func _ready() -> void:
	# The CyberGIRL pauses the game tree while open, so keep this panel processing/interactive.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	_populate()
	CyberDeckThemeMgr.theme_changed.connect(_apply_theme)
	# Any of the three dev-tool flags flipping (here or elsewhere) refreshes the ON/OFF badge.
	DevTools.button_visible_changed.connect(func(_v: bool) -> void: _refresh_states())
	DevTools.deck_editor_enabled_changed.connect(func(_v: bool) -> void: _refresh_states())
	DevTools.card_editor_enabled_changed.connect(func(_v: bool) -> void: _refresh_states())
	# A content mod flipping (here or on another Mods screen) refreshes its ON/OFF badge too.
	ModLoader.mod_enabled_changed.connect(func(_id: StringName, _on: bool) -> void: _refresh_states())
	_apply_theme()
	_refresh_states()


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

	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 40)
	margin.add_theme_constant_override("margin_right", 40)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 24)
	add_child(margin)

	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	margin.add_child(col)

	_title_label = Label.new()
	_title_label.text = "MODS"
	UITextStandard.attach(_title_label, UITextStandard.Role.DISPLAY, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	col.add_child(_title_label)

	_subtitle_label = Label.new()
	_subtitle_label.text = "Installed modifications"
	UITextStandard.attach(_subtitle_label, UITextStandard.Role.SUBTITLE, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	col.add_child(_subtitle_label)

	col.add_child(HSeparator.new())

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)

	_mod_list = VBoxContainer.new()
	_mod_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mod_list.add_theme_constant_override("separation", 12)
	scroll.add_child(_mod_list)

	_scan_note = Label.new()
	UITextStandard.attach(_scan_note, UITextStandard.Role.BODY,
		{"keep_color": true, "context": CG_TEXT_CONTEXT})
	col.add_child(_scan_note)

	var footer: HBoxContainer = HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_END
	col.add_child(footer)

	_back_btn = Button.new()
	_back_btn.text = "Back"
	MenuStyle.style_menu_button(_back_btn, 22, 200, 52)
	_back_btn.pressed.connect(_handle_back)
	footer.add_child(_back_btn)


func _populate() -> void:
	_rows.clear()
	for child: Node in _mod_list.get_children():
		child.free()

	# External content mods ModLoader scanned from user://mods/ (skip the per-profile custom-cards
	# pseudo-mod, which isn't a player-facing "mod"). None ship by default, so this is empty until
	# the player installs one — the list then shows only the built-in DEV TOOLS row below.
	# Each row is a live toggle: pressing it flips the whole pack on/off through ModLoader,
	# exactly like the Dev Tools row below.
	var external: Array = _scan_external_mods()
	for mod: Dictionary in external:
		var mod_id: String = str(mod.get("mod_id", ""))
		var label: String = str(mod.get("name", mod.get("mod_id", "Mod")))
		var sub: String = "by %s  •  v%s" % [str(mod.get("author", "Unknown")), str(mod.get("version", "?"))]
		_add_row(label, sub,
			func() -> bool: return ModLoader.is_mod_enabled(mod_id),
			func() -> void: ModLoader.set_mod_enabled(mod_id, not ModLoader.is_mod_enabled(mod_id)))

	# Built-in developer-tools mod — always present, default OFF, toggleable on. Mirrors the
	# mini-games' DEV TOOLS toggle, flipping all three shared dev tools together via DevTools.
	_add_row("Dev Tools", "Dev console, deck & card editors",
		func() -> bool: return DevTools.is_dev_tools_enabled(),
		func() -> void: DevTools.toggle_dev_tools_enabled())

	var n: int = external.size()
	_scan_note.text = "Scanned user://mods/ — %d external mod%s found." % [n, "" if n == 1 else "s"]


## Returns the player-facing external mods ModLoader loaded from user://mods/ (the custom-cards
## pseudo-mod is filtered out). Empty by default.
func _scan_external_mods() -> Array:
	var out: Array = []
	for mod: Dictionary in ModLoader.get_loaded_mods():
		if str(mod.get("mod_id", "")) == ModLoader.CUSTOM_MOD_ID:
			continue
		out.append(mod)
	return out


## Adds one mod row. When `on_toggle` is valid the row is an interactive toggle showing an ON/OFF
## badge driven by `is_on`; otherwise it's a read-only "LOADED" info row (an installed content mod).
func _add_row(title: String, subtitle: String, is_on: Callable, on_toggle: Callable) -> void:
	var interactive: bool = on_toggle.is_valid()

	var btn: Button = Button.new()
	btn.focus_mode = Control.FOCUS_NONE
	btn.text = ""
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(0, 76)

	# Styleboxes are stored so _apply_theme can recolour them when the scheme changes.
	var normal: StyleBoxFlat = StyleBoxFlat.new()
	normal.set_corner_radius_all(8)
	normal.set_border_width_all(1)
	var hover: StyleBoxFlat = normal.duplicate()
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", hover)
	btn.add_theme_stylebox_override("focus", normal)
	btn.add_theme_stylebox_override("disabled", normal)

	# Title + subtitle stacked, vertically centred on the left (a Button is not a Container, so the
	# anchored child keeps its layout). Leaves room on the right for the badge.
	var text_box: VBoxContainer = VBoxContainer.new()
	text_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	text_box.offset_left = 20
	text_box.offset_right = -_BADGE_STRIP
	text_box.alignment = BoxContainer.ALIGNMENT_CENTER
	text_box.add_theme_constant_override("separation", 2)
	btn.add_child(text_box)

	var name_label: Label = Label.new()
	name_label.text = title
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.attach(name_label, UITextStandard.Role.TITLE, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	text_box.add_child(name_label)

	var sub_label: Label = Label.new()
	sub_label.text = subtitle
	sub_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.attach(sub_label, UITextStandard.Role.BODY, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	text_box.add_child(sub_label)

	var indicator: Label = Label.new()
	indicator.mouse_filter = Control.MOUSE_FILTER_IGNORE
	indicator.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	indicator.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	indicator.anchor_left = 1.0
	indicator.anchor_right = 1.0
	indicator.anchor_top = 0.0
	indicator.anchor_bottom = 1.0
	indicator.offset_left = -_BADGE_STRIP
	indicator.offset_right = -12
	UITextStandard.attach(indicator, UITextStandard.Role.SUBTITLE, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	btn.add_child(indicator)

	if interactive:
		# Flip the mod, then refresh immediately (DevTools also fans its *_changed signals back here).
		btn.pressed.connect(func() -> void:
			on_toggle.call()
			_refresh_states())
	else:
		btn.disabled = true
		indicator.text = "LOADED"

	_mod_list.add_child(btn)
	_rows.append({
		"button": btn, "normal": normal, "hover": hover,
		"name_label": name_label, "sub_label": sub_label,
		"indicator": indicator, "is_on": is_on, "interactive": interactive,
	})


# ---------------------------------------------------------------------------
# State / theme
# ---------------------------------------------------------------------------

## Updates each interactive row's ON/OFF badge text + colour from its current state.
func _refresh_states() -> void:
	for row: Dictionary in _rows:
		if not bool(row.get("interactive", false)):
			continue
		var is_on_cb: Callable = row.get("is_on")
		if not is_on_cb.is_valid():
			continue
		var on: bool = bool(is_on_cb.call())
		var indicator: Label = row.get("indicator")
		indicator.text = "ON" if on else "OFF"
		indicator.add_theme_color_override("font_color",
			CyberDeckThemeMgr.get_color(&"primary") if on else CyberDeckThemeMgr.get_color(&"dim"))


func _apply_theme() -> void:
	if _title_label:
		_title_label.add_theme_color_override("font_color", CyberDeckThemeMgr.get_color(&"primary"))
		var heading_font: Font = CyberDeckThemeMgr.get_font(&"heading")
		if heading_font:
			_title_label.add_theme_font_override("font", heading_font)
		else:
			_title_label.remove_theme_font_override("font")
	if _subtitle_label:
		_subtitle_label.add_theme_color_override("font_color", CyberDeckThemeMgr.get_color(&"dim"))
	if _scan_note:
		_scan_note.add_theme_color_override("font_color", CyberDeckThemeMgr.get_color(&"dim"))

	for row: Dictionary in _rows:
		var normal: StyleBoxFlat = row.get("normal")
		if normal:
			normal.bg_color = CyberDeckThemeMgr.get_color(&"bg_cell")
			normal.border_color = CyberDeckThemeMgr.get_color(&"border_normal")
		var hover: StyleBoxFlat = row.get("hover")
		if hover:
			hover.bg_color = CyberDeckThemeMgr.get_color(&"bg_hover")
			hover.border_color = CyberDeckThemeMgr.get_color(&"border_normal")
		var name_label: Label = row.get("name_label")
		if name_label:
			name_label.add_theme_color_override("font_color", CyberDeckThemeMgr.get_color(&"primary"))
		var sub_label: Label = row.get("sub_label")
		if sub_label:
			sub_label.add_theme_color_override("font_color", CyberDeckThemeMgr.get_color(&"dim"))
		# Read-only "LOADED" badges are dimmed; ON/OFF badges are recoloured by _refresh_states.
		if not bool(row.get("interactive", false)):
			var indicator: Label = row.get("indicator")
			if indicator:
				indicator.add_theme_color_override("font_color", CyberDeckThemeMgr.get_color(&"dim"))

	_refresh_states()


# ---------------------------------------------------------------------------
# Navigation
# ---------------------------------------------------------------------------

func _handle_back() -> void:
	if back_callback.is_valid():
		back_callback.call()
	else:
		GameLayerMgr.pop_layer()
