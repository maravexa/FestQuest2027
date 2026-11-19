## UnifiedMods — the shared Mods submenu used by every mini-game, a faithful copy of the Icons &
## Minions / IconsTD Mods screen: a "MODS" title above a scrollable button list carrying the single
## DEV TOOLS toggle, with the unified top bar overlaid.
##
## The DEV TOOLS toggle flips all three shared developer tools together via the global DevTools
## autoload — the ">_" Dev Console button on every top bar, plus the Deck/Card editor buttons on the
## shared EditorNavBar — and shows a coloured ON/OFF badge. This is how a mini-game enables the dev
## console + log, exactly like Icons & Minions.
##
## Code-instantiated (UnifiedMods.new()) and hosted as a child of a layer's main controller, which
## shows/hides its own menu and listens for back_requested.
class_name UnifiedMods
extends PanelContainer

signal back_requested

const TOGGLE_ON_COLOR: Color = Color("#5CE65C")
const TOGGLE_OFF_COLOR: Color = Color("#C0392B")
const TOGGLE_INDICATOR_MARGIN: int = 80
const TOGGLE_INDICATOR_PADDING: int = 24
const BUTTON_HEIGHT_RATIO: float = 0.115
const BUTTON_MIN_HEIGHT: int = 48
## CREATE takes the left half of the action row; EDIT and DELETE split the right half. Expressed as
## stretch ratios so the split holds at any width.
const CREATE_STRETCH: float = 2.0
const HALF_STRETCH: float = 1.0

var _dev_tools_indicator: Label = null
var _create_btn: Button = null
var _edit_btn: Button = null
var _delete_btn: Button = null
## The open modpack contents screen (EDIT), or null.
var _editor_instance: Control = null
var _mod_list: VBoxContainer = null
var _sized_buttons: Array[Button] = []

## Every [mod_id (String), indicator (Label)] pair for the content-pack rows, so _refresh_states
## can re-read each mod's live enabled state from ModLoader.
var _mod_indicators: Array[Array] = []

# Optional roster config forwarded to this screen's top bar so its SHOP / DECK buttons open the
# shared deck builder against the host mini-game's Icon roster. Set by the host before add_child().
var _editors_button: Button
var _profile_bar: ProfileBar

var _roster_get: Callable = Callable()
var _roster_set: Callable = Callable()
var _roster_limit: int = 4
var _roster_title: String = "ROSTER"
var roster_favorites: bool = false
var _roster_seasons: Array = [Constants.Season.S25]
var _roster_class_limits: Dictionary = {}
var _roster_eligibility: Callable = Callable()
var _roster_deck_library: Node = null
var _roster_configured: bool = false

## Which mini-game hosts this Mods screen — forwarded to its top bar so the Dev Console it opens
## filters cheats per game (see DevCheats). Set by the host before add_child(); defaults to I&M.
var game_context: int = DevCheats.Game.ICONS_MINIONS

## Stable id of the host mini-game (e.g. &"icons_td"). Set by the host before add_child(); used to
## list only the content packs targeting this game under the DEV TOOLS toggle.
var game_id: StringName = &""
var creation_parent: StringName = &"icons_and_minions"

## Configures the top bar (SHOP / DECK) for the host mini-game's roster. Call before add_child().
func configure_roster(get_cb: Callable, set_cb: Callable, limit: int, title: String, seasons: Array,
		class_limits: Dictionary = {}, eligibility: Callable = Callable(), deck_library: Node = null) -> void:
	_roster_get = get_cb
	_roster_set = set_cb
	_roster_limit = limit
	_roster_title = title
	_roster_seasons = seasons
	_roster_class_limits = class_limits.duplicate()
	_roster_eligibility = eligibility
	_roster_deck_library = deck_library
	_roster_configured = true


func _ready() -> void:
	# Full-rect for safety: hosts add this to a PanelContainer (which fits it) but a plain-Control
	# host would not, so anchor it to fill explicitly either way.
	set_anchors_preset(Control.PRESET_FULL_RECT)
	MenuStyle.apply_black_background(self)
	_build_ui()


func _build_ui() -> void:
	var frame: MarginContainer = MarginContainer.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.add_theme_constant_override("margin_left", 48)
	frame.add_theme_constant_override("margin_right", 48)
	frame.add_theme_constant_override("margin_top", int(ProfileBar.BAR_BOTTOM + 16))
	frame.add_theme_constant_override("margin_bottom", 48)
	add_child(frame)

	var row: HBoxContainer = HBoxContainer.new()
	frame.add_child(row)

	var left_spacer: Control = Control.new()
	left_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_spacer.size_flags_stretch_ratio = 1.0
	row.add_child(left_spacer)

	var column: VBoxContainer = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.size_flags_stretch_ratio = 3.0
	column.add_theme_constant_override("separation", 24)
	row.add_child(column)

	var right_spacer: Control = Control.new()
	right_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_spacer.size_flags_stretch_ratio = 1.0
	row.add_child(right_spacer)

	var title: Label = Label.new()
	# Orange, matching the MODS button that opened this screen and every other route into mod
	# content (MenuStyle.MOD_ORANGE — see docs/modding/mod_json_schema.md).
	MenuStyle.style_heading(title, "MODS", 108, MenuStyle.MOD_ORANGE)
	column.add_child(title)

	var utility := HBoxContainer.new()
	utility.add_theme_constant_override("separation", 16)
	column.add_child(utility)
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	column.add_child(scroll)

	_mod_list = VBoxContainer.new()
	_mod_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mod_list.add_theme_constant_override("separation", 24)
	scroll.add_child(_mod_list)

	var dev: Array = _make_toggle_button("DEV TOOLS")
	var dev_btn: Button = dev[0]
	_dev_tools_indicator = dev[1]
	dev_btn.pressed.connect(func() -> void: DevTools.toggle_dev_tools_enabled())
	dev_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dev_btn.custom_minimum_size.x = 240
	utility.add_child(dev_btn)
	_editors_button = MenuActionButton.make("EDITORS", _open_editors, {"accent": MenuStyle.DEV_TOOL_GREEN, "font_size": 28, "min_height": BUTTON_MIN_HEIGHT})
	utility.add_child(_editors_button)

	# Content packs targeting this mini-game, listed under DEV TOOLS as live ON/OFF toggles
	# (the bundled example pack + any user-installed mods for this game).
	var mod_buttons: Array[Button] = _build_mod_rows()

	_sized_buttons = [dev_btn, _editors_button]
	_sized_buttons.append_array(mod_buttons)
	resized.connect(_apply_button_heights)
	_apply_button_heights.call_deferred()

	# Two FIXED actions beneath the scrolled list — they must stay reachable no matter how many
	# packs are installed, which is exactly what the list scrolling underneath them buys.
	column.add_child(_build_action_row())

	MenuStyle.normalize_button_fonts(_sized_buttons, 120, 16, 0.85)
	dev_btn.resized.connect(func() -> void: _sync_indicator_font(dev_btn, _dev_tools_indicator))
	_sync_indicator_font.call_deferred(dev_btn, _dev_tools_indicator)

	DevTools.button_visible_changed.connect(func(_v: bool) -> void: _refresh_states())
	DevTools.deck_editor_enabled_changed.connect(func(_v: bool) -> void: _refresh_states())
	DevTools.card_editor_enabled_changed.connect(func(_v: bool) -> void: _refresh_states())
	ModLoader.mod_enabled_changed.connect(func(_id: StringName, _on: bool) -> void: _refresh_states())
	# Creating or deleting a pack changes the LIST, not just a row's state, so it rebuilds.
	ModLoader.mod_list_changed.connect(_rebuild_mod_rows)
	_refresh_states()

	var bar := ProfileBar.new()
	_profile_bar = bar
	if _roster_configured:
		bar.configure_roster(_roster_get, _roster_set, _roster_limit, _roster_title, _roster_seasons,
			_roster_class_limits, _roster_eligibility, _roster_deck_library)
	bar.roster_favorites = roster_favorites
	bar.game_context = game_context
	# The bar's red ✕ is this screen's back control (the full-width bottom BACK it replaced was
	# the last of the list buttons) — see ExitButton.
	# With the contents screen open, back closes THAT first — otherwise inspecting a pack and
	# pressing ✕ would drop the player out of Mods entirely.
	bar.exit_action = func() -> void:
		if _editor_instance != null:
			_close_editor()
		else:
			back_requested.emit()
	add_child(bar)


## The fixed bottom mod actions: CREATE on the left half, EDIT then DELETE splitting the
## right half. They live OUTSIDE the ScrollContainer deliberately — with many packs installed the
## list scrolls, and the three actions that manage the list must not scroll away with it.
##
## All three join _sized_buttons for the same height as the mod rows above.
## MenuActionButton keeps its responsive text role; legacy full-menu font fitting
## deliberately excludes those semantic actions (ADR 0165).
func _build_action_row() -> Control:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 16)

	_create_btn = _make_action_button("CREATE", CREATE_STRETCH, _on_create_pressed)
	row.add_child(_create_btn)

	_edit_btn = _make_action_button("EDIT", HALF_STRETCH, _on_edit_pressed)
	row.add_child(_edit_btn)

	_delete_btn = _make_action_button("DELETE", HALF_STRETCH, _on_delete_pressed)
	row.add_child(_delete_btn)

	return row


## One action button. Size flags are set AFTER MenuStyle, which writes size_flags_horizontal itself —
## setting them first is silently overwritten and leaves the button at its text width.
func _make_action_button(text: String, stretch: float, on_pressed: Callable) -> Button:
	var btn := MenuActionButton.make(text, on_pressed, {"intent":MenuActionButton.Intent.MOD,"font_size":20,"min_height":BUTTON_MIN_HEIGHT})
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.size_flags_stretch_ratio = stretch
	_sized_buttons.append(btn)
	return btn



## Rebuilds just the pack rows, leaving the DEV TOOLS toggle at the top of the list in place.
func _rebuild_mod_rows() -> void:
	if _mod_list == null:
		return
	for child: Node in _mod_list.get_children():
		if child.has_meta("mod_feedback"):
			_mod_list.remove_child(child)
			child.queue_free()
	for entry: Array in _mod_indicators:
		var indicator: Label = entry[1]
		if is_instance_valid(indicator):
			var btn: Node = indicator.get_parent()
			if btn != null and is_instance_valid(btn):
				_sized_buttons.erase(btn)
				_mod_list.remove_child(btn)
				btn.queue_free()
	_mod_indicators.clear()
	var fresh: Array[Button] = _build_mod_rows()
	_sized_buttons.append_array(fresh)
	MenuStyle.normalize_button_fonts(_sized_buttons, 120, 16, 0.85)
	_apply_button_heights()
	_refresh_states()


## "Create New Modpack" — asks for a name, slugifies it into a mod_id, and writes an empty pack to
## user://mods/. The validator runs ModLoader's own slug + collision rules live, so an illegal or
## taken name is reported while typing rather than on submit.
func _on_create_pressed() -> void:
	var prompt := StyledPromptDialog.new()
	prompt.setup("New Modpack", "Name your modpack. Content you save can then be filed under it.",
		"Create", "My Modpack")
	prompt.validator = func(text: String) -> String:
		if text == "":
			return "Enter a name."
		var slug: String = ModLoader.slugify_mod_id(text)
		if slug == "":
			return "That name has no letters or numbers in it."
		if ModLoader.mod_id_taken(slug):
			return "A modpack called '%s' already exists." % slug
		return ""
	prompt.submitted.connect(func(text: String) -> void:
		var created: String = ModLoader.create_modpack(text, creation_parent if game_id == &"icons_mini" else game_id, "minigame" if game_id == &"icons_mini" else ("overworld" if game_id == &"overworld" else "tuning"))
		if created == "":
			push_warning("UnifiedMods: could not create modpack '%s'" % text)
		prompt.queue_free())
	prompt.canceled.connect(func() -> void: prompt.queue_free())
	add_child(prompt)
	prompt.popup()


## "Edit" — pick a pack, then open its contents (ModpackEditor). Read-only inspection today: it
## opens the folder up section by section, with the pack's own cards in a real card grid.
func _on_edit_pressed() -> void:
	var picker := ModpackPicker.new()
	picker.scope = game_id
	picker.include_profile_pack = false
	picker.setup("Edit Which Modpack?")
	picker.chosen.connect(func(mod_id: String, dir: String) -> void:
		picker.queue_free()
		_open_editor(mod_id, dir))
	picker.canceled.connect(func() -> void: picker.queue_free())
	add_child(picker)
	picker.popup()


func _open_editor(mod_id: String, dir: String) -> void:
	if _editor_instance != null:
		return
	var editor := ModpackEditor.new()
	editor.setup(mod_id, dir, _pack_display_name(mod_id))
	editor.closed.connect(_close_editor)
	_editor_instance = editor
	add_child(editor)


func _close_editor() -> void:
	if _editor_instance != null:
		_editor_instance.queue_free()
		_editor_instance = null


## The pack's display name for the editor's title. Falls back to the id for the profile pack (which
## is not in the writable list) and for anything not currently loaded.
func _pack_display_name(mod_id: String) -> String:
	if mod_id == ModLoader.CUSTOM_MOD_ID:
		return "My Custom Content"
	for mod: Dictionary in ModLoader.get_loaded_mods():
		if str(mod.get("mod_id", "")) == mod_id:
			return str(mod.get("name", mod_id))
	return mod_id


## "Delete Modpack" — pick a user pack, confirm, remove it from disk. Bundled res:// packs and the
## profile's own custom-content pack are never offered (ModLoader refuses both anyway).
func _on_delete_pressed() -> void:
	var packs: Array[Dictionary] = ModLoader.get_writable_modpacks(game_id)
	if packs.is_empty():
		var none := StyledConfirmDialog.new()
		none.setup("No Modpacks", "There are no user modpacks to delete. Bundled packs cannot be removed.", "OK", "")
		none.confirmed.connect(func() -> void: none.queue_free())
		none.canceled.connect(func() -> void: none.queue_free())
		add_child(none)
		none.popup()
		return
	var picker := ModpackPicker.new()
	picker.scope = game_id
	picker.include_profile_pack = false
	picker.setup("Delete Which Modpack?")
	picker.chosen.connect(func(mod_id: String, _dir: String) -> void:
		picker.queue_free()
		_confirm_delete(mod_id))
	picker.canceled.connect(func() -> void: picker.queue_free())
	add_child(picker)
	picker.popup()


## Second gate on a destructive, irreversible action: deleting a pack removes its folder from disk.
func _confirm_delete(mod_id: String) -> void:
	if mod_id == ModLoader.CUSTOM_MOD_ID:
		var refuse := StyledConfirmDialog.new()
		refuse.setup("Cannot Delete", "'My Custom Content' is your profile's own pack and cannot be deleted here.", "OK", "")
		refuse.confirmed.connect(func() -> void: refuse.queue_free())
		refuse.canceled.connect(func() -> void: refuse.queue_free())
		add_child(refuse)
		refuse.popup()
		return
	var dialog := StyledConfirmDialog.new()
	dialog.setup("Delete Modpack?",
		"'%s' and everything saved in it will be removed from disk. This cannot be undone." % mod_id,
		"Delete", "Keep")
	dialog.confirmed.connect(func() -> void:
		ModLoader.delete_modpack(mod_id)
		dialog.queue_free())
	dialog.canceled.connect(func() -> void: dialog.queue_free())
	add_child(dialog)
	dialog.popup()


## Builds one live ON/OFF toggle row per content pack targeting this screen's mini-game, added to
## the mod list under the DEV TOOLS toggle. Pressing a row flips the whole pack on/off through
## ModLoader (content is unregistered/re-registered immediately — no restart). Returns the row
## buttons so they share the responsive sizing.
func _build_mod_rows() -> Array[Button]:
	var out: Array[Button] = []
	for mod: Dictionary in ModLoader.get_mods_for_game(game_id):
		var mod_id: String = str(mod.get("mod_id", ""))
		var row: Array = _make_toggle_button(str(mod.get("name", mod.get("mod_id", "Mod"))))
		var btn: Button = row[0]
		var indicator: Label = row[1]
		btn.pressed.connect(func() -> void:
			ModLoader.set_mod_enabled(mod_id, not ModLoader.is_mod_enabled(mod_id)))
		_mod_list.add_child(btn)
		btn.resized.connect(func() -> void: _sync_indicator_font(btn, indicator))
		_sync_indicator_font.call_deferred(btn, indicator)
		_mod_indicators.append([mod_id, indicator])
		var issues: Array = mod.get("content_errors", []).duplicate()
		if not str(mod.get("dependency_error", "")).is_empty(): issues.append(str(mod.dependency_error))
		if not issues.is_empty():
			btn.tooltip_text = "\n".join(issues)
			var feedback := Label.new()
			feedback.set_meta("mod_feedback",true)
			feedback.text = "\n".join(issues.slice(0, 8))
			feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			feedback.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			feedback.add_theme_font_size_override("font_size", 20)
			feedback.add_theme_color_override("font_color", Color(1.0, 0.62, 0.28))
			_mod_list.add_child(feedback)
		out.append(btn)
	return out


func _open_editors() -> void:
	if not DevTools.is_dev_tools_enabled() or not is_instance_valid(_profile_bar): return
	_profile_bar.open_editors()

func _refresh_states() -> void:
	if is_instance_valid(_editors_button):
		if _editors_button.has_focus() and not DevTools.is_dev_tools_enabled():
			_editors_button.find_prev_valid_focus().grab_focus()
		_editors_button.visible = DevTools.is_dev_tools_enabled()
	_apply_indicator(_dev_tools_indicator, DevTools.is_dev_tools_enabled())
	for pair: Array in _mod_indicators:
		_apply_indicator(pair[1] as Label, ModLoader.is_mod_enabled(str(pair[0])))


func _apply_button_heights() -> void:
	if size.y <= 0.0:
		return
	var h: int = maxi(BUTTON_MIN_HEIGHT, int(round(size.y * BUTTON_HEIGHT_RATIO)))
	for b: Button in _sized_buttons:
		if is_instance_valid(b) and b.custom_minimum_size.y != float(h):
			if b is MenuActionButton:
				b.minimum_height = h
				b._queue_layout()
			else: b.custom_minimum_size.y = h


func _apply_indicator(indicator: Label, on: bool) -> void:
	if indicator == null:
		return
	indicator.text = "ON" if on else "OFF"
	indicator.add_theme_color_override("font_color", TOGGLE_ON_COLOR if on else TOGGLE_OFF_COLOR)


func _make_button(text: String) -> Button:
	var btn: Button = Button.new()
	btn.text = text
	MenuStyle.style_menu_button(btn)
	btn.size_flags_horizontal = Control.SIZE_FILL
	btn.size_flags_vertical = Control.SIZE_FILL
	btn.custom_minimum_size = Vector2.ZERO
	btn.clip_text = true
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	return btn


func _make_toggle_button(text: String) -> Array:
	var btn: Button = Button.new()
	btn.text = text
	MenuStyle.style_menu_button(btn)
	btn.size_flags_horizontal = Control.SIZE_FILL
	btn.size_flags_vertical = Control.SIZE_FILL
	btn.custom_minimum_size = Vector2.ZERO
	btn.clip_text = true
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT

	for state: String in ["normal", "hover", "pressed", "focus"]:
		var sb: StyleBoxFlat = btn.get_theme_stylebox(state) as StyleBoxFlat
		if sb != null:
			sb.content_margin_right = TOGGLE_INDICATOR_MARGIN

	var indicator: Label = Label.new()
	indicator.anchor_left = 1.0
	indicator.anchor_right = 1.0
	indicator.anchor_top = 0.0
	indicator.anchor_bottom = 1.0
	indicator.offset_left = -(TOGGLE_INDICATOR_MARGIN - 6)
	indicator.offset_right = -12
	indicator.offset_top = 0
	indicator.offset_bottom = 0
	indicator.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	indicator.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	indicator.clip_text = true
	indicator.add_theme_constant_override("outline_size", 4)
	indicator.add_theme_color_override("font_outline_color", Color.BLACK)
	indicator.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(indicator)

	return [btn, indicator]


func _sync_indicator_font(button: Button, indicator: Label) -> void:
	if not is_instance_valid(button) or not is_instance_valid(indicator):
		return
	var fs: int = button.get_theme_font_size("font_size")
	if fs <= 0:
		return
	if indicator.get_theme_font_size("font_size") != fs:
		indicator.add_theme_font_size_override("font_size", fs)

	var font: Font = indicator.get_theme_font("font")
	if font == null:
		return
	var badge_w: float = maxf(
		font.get_string_size("ON", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x,
		font.get_string_size("OFF", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
	var strip: int = maxi(TOGGLE_INDICATOR_MARGIN, int(ceil(badge_w)) + TOGGLE_INDICATOR_PADDING)

	for state: String in ["normal", "hover", "pressed", "focus"]:
		var sb: StyleBoxFlat = button.get_theme_stylebox(state) as StyleBoxFlat
		if sb != null and sb.content_margin_right != float(strip):
			sb.content_margin_right = strip

	indicator.offset_left = -(strip - 6)
	indicator.offset_right = -12
