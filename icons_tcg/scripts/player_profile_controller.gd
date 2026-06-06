## PlayerProfileController — the Player Profile screen, opened from the ProfileBar's profile
## row (username + picture). It is a wrap-around triptych (like the Campaign menu, but it
## scrolls endlessly with Q/E) carrying the same ProfileBar top bar and a Campaign-style Back
## button shared across all three tabs:
##
##   Profile      — the current profile picture at full resolution on the left, a grid of the
##                  player's unlocked cards to pick a new picture from on the right.
##   Stats        — the player's saved progress (doubloons, unlocked cards, Campaign wins).
##   Achievements — a scrolling list of achievement entries (icon + title + how to unlock it).
##   Settings     — Audio / Video (disabled stubs) and a Delete Profile action.
##
## Opened as a full-screen overlay by ProfileBar; Back (or deleting the profile) emits
## back_requested and the host ProfileBar frees the overlay, returning to the previous screen.
class_name PlayerProfileController
extends PanelContainer

signal back_requested

## Reach ProfileMgr / StatsMgr through the scene tree rather than their global autoload
## identifiers. Both belong to the ProfileMgr autoload cluster whose cyclic dependency makes
## their compile-time global identifiers resolve non-deterministically as "Identifier not
## found" (see profile_manager.gd::_sibling for the full rationale). The /root/ lookups
## resolve at runtime — both are always registered by the time this screen is on display.
func _profile() -> Node:
	return get_node("/root/ProfileMgr")

func _stats() -> Node:
	return get_node("/root/StatsMgr")

func _achievements() -> Node:
	return get_node("/root/AchievementMgr")

## The four tabs, left-to-right, paged with Q/E (wrapping at both ends).
const TABS: Array[String] = ["Profile", "Stats", "Achievements", "Settings"]

## Horizontal travel of the slide when paging between tabs.
const TAB_SLIDE_OFFSET: float = 80.0
const TAB_SLIDE_DURATION: float = 0.18

## Red shared by the Back and Delete buttons (matches the Campaign menu's Back button).
const BACK_BUTTON_COLOR: Color = Color("#C0392B")

## Gold used for the active tab label and the "Under Development" stub captions.
const HIGHLIGHT_GOLD: Color = Color("#FFD24A")

## Grid columns and cell size for the profile-picture picker (twice the old picker's 80px).
const PICKER_COLUMNS: int = 5
const PICKER_CELL: int = 160

## Campaign rarity tiers shown in the Stats table and charts, in order, with the bright tier
## colours used on the bounty posters (bronze / silver / gold / purple).
const STAT_TIERS: Array[Dictionary] = [
	{"id": "common", "label": "Common", "color": Color("#CD7F32")},
	{"id": "odd", "label": "Odd", "color": Color("#AAB2BD")},
	{"id": "rare", "label": "Rare", "color": Color("#E8B923")},
	{"id": "exotic", "label": "Exotic", "color": Color("#8E44AD")},
]

## Index of the tab currently shown.
var _active_tab: int = 0

## The clip viewport that holds the tab pages and crops the slide-in.
var _tab_area: Control = null

## One page per entry in TABS, stacked in _tab_area; only the active page is visible.
var _tab_pages: Array[Control] = []

## The clickable tab headers, parallel to TABS, recoloured to mark the active one.
var _tab_buttons: Array[Button] = []

## True while a tab slide tween is running, to swallow further Q/E until it settles.
var _tab_sliding: bool = false

## The full-resolution preview of the current profile picture on the Profile tab.
var _profile_pic_preview: TextureRect = null

## The grid of selectable banner buttons on the Profile tab (a FlowContainer so the fixed-ratio
## banner buttons wrap onto further rows). Rebuilt on banner_changed so the selected banner's
## highlight tracks the active choice and newly unlocked banners appear.
var _banner_row: FlowContainer = null

## Colors sub-page widgets. The checkbox toggles the custom-color override; the two ColorPickerButtons
## (each with a built-in hex field in its popup) pick the player's Primary (fill) and Alt (accent)
## board colors; the hex labels mirror the current pick; the preview box redraws a mock of the player's
## board side; the status label says whether the override is live. _syncing_colors guards the controls
## from echoing ProfileMgr.board_colors_changed back into ProfileMgr while we sync them.
var _color_enable_check: CheckBox = null
var _primary_picker: ColorPickerButton = null
var _alt_picker: ColorPickerButton = null
var _primary_hex_label: Label = null
var _alt_hex_label: Label = null
var _color_preview_box: VBoxContainer = null
var _color_status_label: Label = null
var _syncing_colors: bool = false

## The Profile tab's bottom sub-tabs (Picture / Banners / Colors). The Profile page is split
## into these stacked sub-pages; only the active one shows.
const PROFILE_SUBTABS: Array[String] = ["Picture", "Banners", "Colors"]

## Index of the active Profile sub-tab.
var _profile_subtab: int = 0

## The three stacked Profile sub-pages, parallel to PROFILE_SUBTABS.
var _profile_subpages: Array[Control] = []

## The clickable Profile sub-tab headers, parallel to PROFILE_SUBTABS, recoloured to mark the active.
var _profile_subtab_buttons: Array[Button] = []

## The Profile sub-tab button row. It lives on the shared bottom bar (beside the Back button),
## anchored to the left, and is shown only while the Profile tab is active — mirroring how the
## achievement-progress readout shows only on the Achievements tab.
var _profile_subtab_bar: Control = null

## Far-left label on the shared bottom bar showing achievement completion. Only visible while
## the Achievements tab is active; refreshed by _refresh_tab_buttons on every tab change.
var _achievement_progress: Label = null

## Index of the Achievements tab within TABS (used to gate the progress label's visibility).
const ACHIEVEMENTS_TAB: int = 2

func _ready() -> void:
	MenuStyle.apply_black_background(self)
	_build_ui()
	_tab_area.resized.connect(_layout_tab_pages)
	_layout_tab_pages.call_deferred()
	# Deleting the profile (from Settings) closes this screen; the host ProfileBar then drops
	# back to its first-run prompt. Picking a new picture refreshes the full-res preview.
	_profile().profile_deleted.connect(func() -> void: back_requested.emit())
	_profile().profile_picture_changed.connect(_on_picture_changed)
	_profile().banner_changed.connect(_on_banner_changed)
	# Keep the Colors controls + preview in sync if the colors change elsewhere (e.g. a profile reload).
	_profile().board_colors_changed.connect(_on_board_colors_changed)

## Pages the tabs left (Q) / right (E), wrapping around at both ends for endless scrolling.
## Esc backs out of the profile exactly like its Back button, consuming the event so it does not
## bubble up to the CyberGIRL and step back a level underneath this overlay.
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("cybergirl_tab_left"):
		_change_tab(_wrap(_active_tab - 1), -1.0)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("cybergirl_tab_right"):
		_change_tab(_wrap(_active_tab + 1), 1.0)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_cancel"):
		back_requested.emit()
		get_viewport().set_input_as_handled()

## Wraps a tab index into [0, TABS.size()) so paging cycles endlessly.
func _wrap(index: int) -> int:
	var n: int = TABS.size()
	return ((index % n) + n) % n

# ---------------------------------------------------------------------------
# Layout
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	# Outer margins frame the screen; the top margin clears the ProfileBar overlay.
	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 48)
	margin.add_theme_constant_override("margin_right", 48)
	margin.add_theme_constant_override("margin_top", 150)
	margin.add_theme_constant_override("margin_bottom", 40)
	add_child(margin)

	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 20)
	margin.add_child(column)

	column.add_child(_build_header())

	# Tab pages live in a clipped viewport so a paged-in tab slides in from the side without
	# spilling over the header or back button. A plain Control (not a container) so each page
	# can be positioned/sized manually for the slide.
	_tab_area = Control.new()
	_tab_area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tab_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tab_area.clip_contents = true
	column.add_child(_tab_area)

	for i: int in TABS.size():
		var page: Control = _build_page(i)
		page.visible = (i == _active_tab)
		_tab_area.add_child(page)
		_tab_pages.append(page)

	# Bottom bar shared by every tab: a far-left cluster (the achievement-progress readout, shown
	# only on the Achievements tab, and the Profile sub-tab buttons, shown only on the Profile tab)
	# and the Campaign-style Back button far right.
	var bottom_bar: HBoxContainer = HBoxContainer.new()
	bottom_bar.add_theme_constant_override("separation", 16)
	column.add_child(bottom_bar)
	_achievement_progress = Label.new()
	_achievement_progress.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_achievement_progress.add_theme_font_size_override("font_size", 22)
	_achievement_progress.add_theme_color_override("font_color", HIGHLIGHT_GOLD)
	bottom_bar.add_child(_achievement_progress)
	# The Profile sub-tabs (Picture / Banners / Colors) sit on the bottom bar, anchored left beside
	# the Back button, exactly like the achievement-progress readout. Built here (not on the Profile
	# page) so they share the bottom bar; visibility is gated to the Profile tab by _refresh_tab_buttons.
	_profile_subtab_bar = _build_profile_subtab_bar()
	bottom_bar.add_child(_profile_subtab_bar)
	var pusher: Control = Control.new()
	pusher.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom_bar.add_child(pusher)
	bottom_bar.add_child(_make_back_button())

	# Identical top bar, but its profile row must NOT reopen this screen on top of itself.
	var bar: ProfileBar = ProfileBar.new()
	bar.navigation_enabled = false
	add_child(bar)

	# Sync the Profile sub-tab selection now that its buttons exist, then colour the top tab bar.
	_select_profile_subtab(_profile_subtab)
	_refresh_tab_buttons()

## Builds the tab header: a centred row of the three tab labels framed by "◄ Q" / "E ►"
## paging hints. The hints are always shown because paging wraps around.
func _build_header() -> Control:
	var line: HBoxContainer = HBoxContainer.new()
	line.add_theme_constant_override("separation", 0)
	line.add_child(_make_hint("◄ Q", HORIZONTAL_ALIGNMENT_LEFT))

	var group: HBoxContainer = HBoxContainer.new()
	group.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	group.alignment = BoxContainer.ALIGNMENT_CENTER
	group.add_theme_constant_override("separation", 28)
	for i: int in TABS.size():
		var btn: Button = _make_tab_button(i)
		_tab_buttons.append(btn)
		group.add_child(btn)
	line.add_child(group)

	line.add_child(_make_hint("E ►", HORIZONTAL_ALIGNMENT_RIGHT))
	return line

## A fixed-width end slot holding a dim Q/E paging hint, aligned to its outer edge.
func _make_hint(text: String, align: HorizontalAlignment) -> Control:
	var slot: Control = Control.new()
	slot.custom_minimum_size = Vector2(120, 0)
	var hint: Label = Label.new()
	hint.text = text
	hint.set_anchors_preset(Control.PRESET_FULL_RECT)
	hint.horizontal_alignment = align
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 20)
	hint.add_theme_color_override("font_color", Color(0.55, 0.55, 0.62))
	slot.add_child(hint)
	return slot

## A flat, clickable tab header. Clicking jumps to that tab (sliding from the side it sits on
## relative to the current tab). Active/inactive colours are applied in _refresh_tab_buttons.
func _make_tab_button(index: int) -> Button:
	var btn: Button = Button.new()
	btn.text = TABS[index]
	btn.flat = true
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", 32)
	btn.add_theme_constant_override("outline_size", 3)
	btn.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	var idx: int = index
	btn.pressed.connect(func() -> void:
		var dir: float = 1.0 if idx > _active_tab else -1.0
		_change_tab(idx, dir)
	)
	return btn

## Recolours the tab headers so the active tab reads gold and the rest read dim grey, and keeps
## the bottom-bar achievement-progress readout in sync with the active tab.
func _refresh_tab_buttons() -> void:
	for i: int in _tab_buttons.size():
		var active: bool = (i == _active_tab)
		var color: Color = HIGHLIGHT_GOLD if active else Color(0.6, 0.6, 0.68)
		_tab_buttons[i].add_theme_color_override("font_color", color)
		_tab_buttons[i].add_theme_color_override("font_hover_color",
			HIGHLIGHT_GOLD if active else Color(0.85, 0.85, 0.9))
		_tab_buttons[i].add_theme_color_override("font_pressed_color", color)
	# The Profile sub-tab buttons live on the bottom bar; show them only while the Profile tab is up.
	if _profile_subtab_bar != null:
		_profile_subtab_bar.visible = (_active_tab == 0)
	_refresh_achievement_progress()

## Updates the far-left bottom-bar readout with the share of achievements unlocked, and shows it
## only while the Achievements tab is active. Reads "Progress: N% (Unlocked / Total)", where N is
## the percentage of the roster unlocked.
func _refresh_achievement_progress() -> void:
	if _achievement_progress == null:
		return
	_achievement_progress.visible = (_active_tab == ACHIEVEMENTS_TAB)
	if not _achievement_progress.visible:
		return
	var total: int = _achievements().get_total_count()
	var unlocked: int = _achievements().get_unlocked_count()
	var percent: int = int(round(float(unlocked) / float(total) * 100.0)) if total > 0 else 0
	_achievement_progress.text = "Progress: %d%% (%d / %d)" % [percent, unlocked, total]

## Builds the page for a tab index. Each page is a plain Control whose content fills it via
## anchors, so _layout_tab_pages can size/position it for the slide.
func _build_page(index: int) -> Control:
	match index:
		1:
			return _build_stats_page()
		2:
			return _build_achievements_page()
		3:
			return _build_settings_page()
		_:
			return _build_profile_page()

## Stretches every tab page to fill the clip viewport and parks the active page at the origin.
func _layout_tab_pages() -> void:
	if _tab_area == null:
		return
	for page: Control in _tab_pages:
		page.size = _tab_area.size
	if _active_tab >= 0 and _active_tab < _tab_pages.size():
		_tab_pages[_active_tab].position = Vector2.ZERO

## Pages to the tab at `target`, sliding in from the side given by `dir` (+1 from the right,
## -1 from the left) while the outgoing tab slides the opposite way.
func _change_tab(target: int, dir: float) -> void:
	if _tab_sliding or target == _active_tab:
		return
	var outgoing: Control = _tab_pages[_active_tab]
	var incoming: Control = _tab_pages[target]
	_active_tab = target
	_tab_sliding = true
	_refresh_tab_buttons()

	incoming.size = _tab_area.size
	incoming.position = Vector2(dir * TAB_SLIDE_OFFSET, 0.0)
	incoming.modulate.a = 0.0
	incoming.visible = true

	var tween: Tween = create_tween().set_parallel(true)
	tween.tween_property(incoming, "position:x", 0.0, TAB_SLIDE_DURATION) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(incoming, "modulate:a", 1.0, TAB_SLIDE_DURATION)
	tween.tween_property(outgoing, "position:x", -dir * TAB_SLIDE_OFFSET, TAB_SLIDE_DURATION) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(outgoing, "modulate:a", 0.0, TAB_SLIDE_DURATION)
	tween.chain().tween_callback(func() -> void:
		outgoing.visible = false
		outgoing.position = Vector2.ZERO
		outgoing.modulate.a = 1.0
		_tab_sliding = false
	)

# ---------------------------------------------------------------------------
# Profile tab — full-res picture (left) + picture picker grid (right)
# ---------------------------------------------------------------------------

## The Profile tab is split into three sub-tabs — Picture, Banners and Colors — each a stacked
## sub-page in a shared content area, paged by the sub-tab buttons that live on the shared bottom
## bar (built in _build_ui, not here).
func _build_profile_page() -> Control:
	var page: Control = Control.new()

	var column: VBoxContainer = VBoxContainer.new()
	column.set_anchors_preset(Control.PRESET_FULL_RECT)
	column.add_theme_constant_override("separation", 18)
	page.add_child(column)

	# Content area holds all three sub-pages stacked; only the active one is visible.
	var content: Control = Control.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(content)

	_profile_subpages.clear()
	_profile_subpages.append(_build_picture_subpage())
	_profile_subpages.append(_build_banner_section())
	_profile_subpages.append(_build_deck_color_subpage())
	for sub: Control in _profile_subpages:
		sub.set_anchors_preset(Control.PRESET_FULL_RECT)
		content.add_child(sub)

	return page

## Builds the Profile sub-tab buttons (Picture / Banners / Colors). They are styled like menu
## buttons — dark-grey fill, grey border, light-grey text — to read like the Back button beside
## them, with the active sub-tab lit gold. The row lives on the shared bottom bar, anchored left.
func _build_profile_subtab_bar() -> Control:
	var bar: HBoxContainer = HBoxContainer.new()
	bar.add_theme_constant_override("separation", 12)
	_profile_subtab_buttons.clear()
	for i: int in PROFILE_SUBTABS.size():
		var btn: Button = Button.new()
		btn.text = PROFILE_SUBTABS[i]
		btn.focus_mode = Control.FOCUS_NONE
		# Shared menu-button shape (grey fill + grey border), sized to match the Back button height.
		MenuStyle.style_menu_button(btn, 22, 150, 50)
		btn.clip_text = true
		btn.add_theme_constant_override("outline_size", 3)
		btn.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
		var idx: int = i
		btn.pressed.connect(func() -> void: _select_profile_subtab(idx))
		_profile_subtab_buttons.append(btn)
		bar.add_child(btn)
	return bar

## Shows the sub-page at `index` (hiding the rest) and recolours the sub-tab buttons so the active
## one reads gold and the rest light grey, matching the top tab bar.
func _select_profile_subtab(index: int) -> void:
	_profile_subtab = index
	for i: int in _profile_subpages.size():
		_profile_subpages[i].visible = (i == index)
	for i: int in _profile_subtab_buttons.size():
		var active: bool = (i == index)
		var color: Color = HIGHLIGHT_GOLD if active else Color(0.78, 0.78, 0.82)
		_profile_subtab_buttons[i].add_theme_color_override("font_color", color)
		_profile_subtab_buttons[i].add_theme_color_override("font_hover_color",
			HIGHLIGHT_GOLD if active else Color(0.92, 0.92, 0.96))
		_profile_subtab_buttons[i].add_theme_color_override("font_pressed_color", color)

## Colors sub-page: pick a custom Primary (fill) + Alt (accent) color for the player's side of the
## board, with a live preview, plus a checkbox to enable the override. With the override off, the
## board keeps inheriting the active deck's guild colors (the previous behaviour). Each ColorPickerButton
## opens Godot's ColorPicker, whose hex field lets the player type an exact code.
func _build_deck_color_subpage() -> Control:
	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 8)
	margin.add_theme_constant_override("margin_right", 8)
	margin.add_theme_constant_override("margin_top", 4)

	var split: HBoxContainer = HBoxContainer.new()
	split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 36)
	margin.add_child(split)

	# Left: the controls column.
	var left: VBoxContainer = VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 18)
	split.add_child(left)

	var heading: Label = Label.new()
	heading.text = "Board Colors"
	heading.add_theme_font_size_override("font_size", 28)
	heading.add_theme_color_override("font_color", HIGHLIGHT_GOLD)
	left.add_child(heading)

	var desc: Label = Label.new()
	desc.text = "Pick the Primary (fill) and Alt (accent) colors for your side of the board in matches. With the override off, your side inherits the colors of the deck you're playing."
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.add_theme_font_size_override("font_size", 18)
	desc.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	left.add_child(desc)

	_color_enable_check = CheckBox.new()
	_color_enable_check.text = "Use my custom colors for my side of the board"
	_color_enable_check.add_theme_font_size_override("font_size", 20)
	_color_enable_check.toggled.connect(_on_color_override_toggled)
	left.add_child(_color_enable_check)

	_primary_picker = _make_color_picker_button(_profile().get_board_primary_color())
	_primary_picker.color_changed.connect(func(_c: Color) -> void: _on_color_picked())
	_primary_hex_label = _make_hex_label()
	left.add_child(_make_color_row("Primary", _primary_picker, _primary_hex_label))

	_alt_picker = _make_color_picker_button(_profile().get_board_alt_color())
	_alt_picker.color_changed.connect(func(_c: Color) -> void: _on_color_picked())
	_alt_hex_label = _make_hex_label()
	left.add_child(_make_color_row("Alt / Accent", _alt_picker, _alt_hex_label))

	_color_status_label = Label.new()
	_color_status_label.add_theme_font_size_override("font_size", 18)
	left.add_child(_color_status_label)

	var spacer: Control = Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(spacer)

	# Right: the live preview of the player's board side.
	var right: VBoxContainer = VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 10)
	split.add_child(right)

	var preview_caption: Label = Label.new()
	preview_caption.text = "Your side — preview"
	preview_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	preview_caption.add_theme_font_size_override("font_size", 20)
	preview_caption.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	right.add_child(preview_caption)

	_color_preview_box = VBoxContainer.new()
	_color_preview_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_color_preview_box.add_theme_constant_override("separation", 10)
	right.add_child(_color_preview_box)

	var preview_spacer: Control = Control.new()
	preview_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(preview_spacer)

	_refresh_color_controls()
	return margin

## A ColorPickerButton seeded with `initial`, alpha editing disabled (board colors are opaque), at a
## comfortable swatch size. Its popup ColorPicker carries the hex entry field for typed codes.
func _make_color_picker_button(initial: Color) -> ColorPickerButton:
	var btn: ColorPickerButton = ColorPickerButton.new()
	btn.custom_minimum_size = Vector2(130, 46)
	btn.edit_alpha = false
	btn.color = initial
	return btn

## A fixed-width label that mirrors a picker's current color as a "#rrggbb" code.
func _make_hex_label() -> Label:
	var lbl: Label = Label.new()
	lbl.add_theme_font_size_override("font_size", 18)
	lbl.add_theme_color_override("font_color", Color(0.82, 0.82, 0.9))
	lbl.custom_minimum_size = Vector2(96, 0)
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return lbl

## One color row: a fixed-width name label, the ColorPickerButton, and its mirrored hex label.
func _make_color_row(label_text: String, picker: ColorPickerButton, hex_label: Label) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	var name_lbl: Label = Label.new()
	name_lbl.text = label_text
	name_lbl.custom_minimum_size = Vector2(150, 0)
	name_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_lbl.add_theme_font_size_override("font_size", 20)
	name_lbl.add_theme_color_override("font_color", Color(0.85, 0.85, 0.92))
	row.add_child(name_lbl)
	row.add_child(picker)
	row.add_child(hex_label)
	return row

## Persists the override on/off toggle (ignored while syncing the controls programmatically).
func _on_color_override_toggled(pressed: bool) -> void:
	if _syncing_colors:
		return
	_profile().set_use_custom_board_colors(pressed)
	_refresh_color_controls()

## Persists the picked Primary/Alt colors (ignored while syncing the controls programmatically).
func _on_color_picked() -> void:
	if _syncing_colors:
		return
	_profile().set_board_colors(_primary_picker.color, _alt_picker.color)
	_refresh_color_controls()

## Re-syncs every Colors control + the preview from the saved profile state. Reentrancy-guarded so the
## programmatic value writes here never echo back through the controls' own change signals.
func _refresh_color_controls() -> void:
	if _primary_picker == null:
		return
	_syncing_colors = true
	var primary: Color = _profile().get_board_primary_color()
	var alt: Color = _profile().get_board_alt_color()
	var enabled: bool = _profile().use_custom_board_colors()
	_primary_picker.color = primary
	_alt_picker.color = alt
	_color_enable_check.set_pressed_no_signal(enabled)
	_primary_hex_label.text = "#" + primary.to_html(false)
	_alt_hex_label.text = "#" + alt.to_html(false)
	if enabled:
		_color_status_label.text = "✓ Active — used on your side of the board in every match"
		_color_status_label.add_theme_color_override("font_color", Color("#5FD37A"))
	else:
		_color_status_label.text = "Override off — your side uses the colors of your active deck"
		_color_status_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.68))
	_rebuild_color_preview(primary, alt)
	_syncing_colors = false

func _on_board_colors_changed(_primary: Color, _alt: Color, _enabled: bool) -> void:
	_refresh_color_controls()

## Rebuilds the board-side preview from the chosen Primary (fill) + Alt (accent) colors, painting the
## swatches exactly as game_board_controller paints the player side — slots (dark fill, Primary-tinted
## border), the deck/graveyard frames (Alt border) and the identity square (Primary fill behind an
## Alt outline, with a solid-Primary face and an Alt name) — so the preview matches the in-match look.
func _rebuild_color_preview(primary: Color, alt: Color) -> void:
	if _color_preview_box == null:
		return
	for child: Node in _color_preview_box.get_children():
		_color_preview_box.remove_child(child)
		child.queue_free()

	var frame: PanelContainer = PanelContainer.new()
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var frame_style: StyleBoxFlat = StyleBoxFlat.new()
	frame_style.bg_color = Color("#1A1A2E")  # matches GameBoardController.BOARD_BG
	frame_style.set_corner_radius_all(8)
	frame_style.set_content_margin_all(16)
	frame.add_theme_stylebox_override("panel", frame_style)
	_color_preview_box.add_child(frame)

	var row: HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8)
	frame.add_child(row)

	var sq: Vector2 = Vector2(64, 64)
	# Deck frame (Alt border, transparent fill).
	row.add_child(_preview_panel(_preview_border_style(alt, 0.6, 2), sq))
	# Three back-row slot swatches (dark fill, Primary-tinted border).
	for _i: int in 3:
		row.add_child(_preview_panel(_preview_slot_style(primary), sq))
	# Identity square (Primary fill behind an Alt outline).
	row.add_child(_preview_identity(primary, alt, Vector2(84, 64)))
	# Graveyard frame (Alt border, transparent fill).
	row.add_child(_preview_panel(_preview_border_style(alt, 0.6, 2), sq))

## A fixed-size PanelContainer carrying `style` — one preview swatch.
func _preview_panel(style: StyleBoxFlat, min_size: Vector2) -> PanelContainer:
	var p: PanelContainer = PanelContainer.new()
	p.custom_minimum_size = min_size
	p.add_theme_stylebox_override("panel", style)
	return p

## Slot swatch style: the board's resting slot look — a faint dark fill under a Primary-tinted border.
func _preview_slot_style(primary: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.133, 0.133, 0.133, 0.35)
	style.border_color = Color(primary.r, primary.g, primary.b, 0.3)
	style.set_border_width_all(2)
	style.set_corner_radius_all(2)
	return style

## Transparent-fill swatch framed by `color` at `alpha` — the deck/graveyard support-square look.
func _preview_border_style(color: Color, alpha: float, width: int) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0)
	style.border_color = Color(color.r, color.g, color.b, alpha)
	style.set_border_width_all(width)
	style.set_corner_radius_all(2)
	return style

## Identity-square swatch: Primary fill at 30% behind an Alt outline, a solid-Primary face panel and
## an Alt-tinted "YOU" name strip — mirroring IdentitySquare.setup()/apply_color_override.
func _preview_identity(primary: Color, alt: Color, min_size: Vector2) -> Control:
	var outer: PanelContainer = PanelContainer.new()
	outer.custom_minimum_size = min_size
	var outer_style: StyleBoxFlat = StyleBoxFlat.new()
	outer_style.bg_color = Color(primary.r, primary.g, primary.b, 0.3)
	outer_style.border_color = Color(alt.r, alt.g, alt.b, 0.6)
	outer_style.set_border_width_all(3)
	outer_style.set_corner_radius_all(3)
	outer_style.set_content_margin_all(4)
	outer.add_theme_stylebox_override("panel", outer_style)

	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 3)
	outer.add_child(col)

	var face: PanelContainer = PanelContainer.new()
	face.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var face_style: StyleBoxFlat = StyleBoxFlat.new()
	face_style.bg_color = primary
	face_style.set_corner_radius_all(2)
	face.add_theme_stylebox_override("panel", face_style)
	col.add_child(face)

	var name_lbl: Label = Label.new()
	name_lbl.text = "YOU"
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_lbl.add_theme_font_size_override("font_size", 14)
	name_lbl.add_theme_color_override("font_color", alt)
	col.add_child(name_lbl)
	return outer

## Picture sub-page: the current profile picture as its focus-point square crop (left) beside a grid of
## the player's unlocked cards — also shown as square crops — to pick a new picture from (right).
func _build_picture_subpage() -> Control:
	var hbox: HBoxContainer = HBoxContainer.new()
	hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hbox.add_theme_constant_override("separation", 24)

	# Left: the current profile picture at full resolution, framed.
	var frame: PanelContainer = PanelContainer.new()
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.size_flags_stretch_ratio = 1.0
	var frame_style: StyleBoxFlat = StyleBoxFlat.new()
	frame_style.bg_color = Color(0.08, 0.08, 0.12)
	frame_style.border_color = Color(0.4, 0.4, 0.5, 0.9)
	frame_style.set_border_width_all(3)
	frame_style.set_corner_radius_all(8)
	frame_style.content_margin_left = 12
	frame_style.content_margin_right = 12
	frame_style.content_margin_top = 12
	frame_style.content_margin_bottom = 12
	frame.add_theme_stylebox_override("panel", frame_style)
	hbox.add_child(frame)

	_profile_pic_preview = TextureRect.new()
	_profile_pic_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_profile_pic_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_profile_pic_preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_profile_pic_preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.add_child(_profile_pic_preview)
	_refresh_pic_preview()

	# Right: the picker grid (only unlocked cards), cells twice the old picker's size.
	var right: VBoxContainer = VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 1.0
	right.add_theme_constant_override("separation", 12)
	hbox.add_child(right)

	var hint: Label = Label.new()
	hint.text = "Choose a profile picture (unlocked cards + earned achievements)"
	hint.add_theme_font_size_override("font_size", 22)
	hint.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	right.add_child(hint)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(scroll)

	# Both picker sections (cards, then achievement photos) stack inside the scroll.
	var picker_col: VBoxContainer = VBoxContainer.new()
	picker_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picker_col.add_theme_constant_override("separation", 12)
	scroll.add_child(picker_col)

	var grid: GridContainer = GridContainer.new()
	grid.columns = PICKER_COLUMNS
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picker_col.add_child(grid)

	var shown: int = 0
	for card: CardDefinition in CardDatabase.get_all_cards():
		if not CardCollectionMgr.has_card(card.id):
			continue
		var tex: Texture2D = CardDatabase.get_card_texture(card.id)
		if tex == null:
			continue
		var btn: Button = Button.new()
		btn.custom_minimum_size = Vector2(PICKER_CELL, PICKER_CELL)
		btn.tooltip_text = card.card_name
		# Show the authored focus-point square crop (identity = centered square when art_focus is null),
		# matching how the picture renders elsewhere, rather than the full landscape card art.
		btn.icon = ArtFocus.make_atlas(tex, card.art_focus)
		btn.expand_icon = true
		var cid: StringName = card.id
		btn.pressed.connect(func() -> void: _profile().set_profile_picture(cid))
		grid.add_child(btn)
		shown += 1

	if shown == 0:
		var empty: Label = Label.new()
		empty.text = "You haven't unlocked any cards with art yet."
		empty.add_theme_font_size_override("font_size", 20)
		empty.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
		grid.add_child(empty)

	_build_achievement_picker_section(picker_col)

	return hbox

## Appends the achievement-photo picker to the picker column: a subheading over a grid of every
## achievement that has a bespoke photo. Earned photos are selectable as the profile picture;
## locked ones read dimmed (and unlock as the achievement is earned). No-op when no achievement
## carries a photo.
func _build_achievement_picker_section(picker_col: VBoxContainer) -> void:
	# Re-evaluate so anything earned this session is offered immediately.
	_achievements().check_all()
	var entries: Array[Dictionary] = []
	for entry: Dictionary in _achievements().get_roster():
		if _achievements().get_icon_texture(entry["id"]) != null:
			entries.append(entry)
	if entries.is_empty():
		return

	var heading: Label = Label.new()
	heading.text = "Achievements"
	heading.add_theme_font_size_override("font_size", 22)
	heading.add_theme_color_override("font_color", HIGHLIGHT_GOLD)
	picker_col.add_child(heading)

	var grid: GridContainer = GridContainer.new()
	grid.columns = PICKER_COLUMNS
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picker_col.add_child(grid)

	for entry: Dictionary in entries:
		grid.add_child(_build_achievement_picker_cell(entry))

## One achievement-photo picker cell. Unlocked: full-colour, clickable, selects the photo as the
## profile picture. Locked: dimmed with a lock badge and disabled, showing how to earn it.
func _build_achievement_picker_cell(entry: Dictionary) -> Button:
	var id: StringName = entry["id"]
	var unlocked: bool = _achievements().is_unlocked(id)
	var btn: Button = Button.new()
	btn.custom_minimum_size = Vector2(PICKER_CELL, PICKER_CELL)
	btn.icon = _achievements().get_icon_texture(id)
	btn.expand_icon = true
	btn.focus_mode = Control.FOCUS_NONE
	if unlocked:
		btn.tooltip_text = entry["title"]
		var pic_id: StringName = _profile().achievement_picture_id(id)
		btn.pressed.connect(func() -> void: _profile().set_profile_picture(pic_id))
	else:
		# Locked: greyed out, not selectable, with a lock glyph over the dimmed photo.
		btn.disabled = true
		btn.tooltip_text = "Locked — %s" % str(entry["description"])
		btn.modulate = Color(0.4, 0.4, 0.45)
		var lock: Label = Label.new()
		lock.text = "🔒"
		lock.set_anchors_preset(Control.PRESET_CENTER)
		lock.add_theme_font_size_override("font_size", 48)
		lock.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(lock)
	return btn

## Points the preview at the current profile picture's focus-point square crop (blank when none is set),
## so the large preview matches the cropped square the picker grid and the rest of the game render.
func _refresh_pic_preview() -> void:
	if _profile_pic_preview == null:
		return
	var pic_id: StringName = _profile().get_profile_picture()
	if pic_id == &"":
		_profile_pic_preview.texture = null
		return
	# Resolve through ProfileMgr so both card pictures and achievement-photo pictures render.
	var source: Texture2D = _profile().get_picture_source_texture(pic_id)
	if source == null:
		_profile_pic_preview.texture = null
		return
	_profile_pic_preview.texture = ArtFocus.make_atlas(source, _profile().get_picture_focus(pic_id))

func _on_picture_changed(_card_id: StringName) -> void:
	_refresh_pic_preview()

# ---------------------------------------------------------------------------
# Profile tab — banner selector (above the picture preview + picker)
# ---------------------------------------------------------------------------

## Height of each banner button in the selector grid; its width matches the ProfileBar banner's
## 5.14:1 aspect ratio so the swatches read as the actual banner shape.
const BANNER_BUTTON_HEIGHT: int = 64
const BANNER_RATIO: float = 5.14

## Builds the banner selector: a title above a wrapping grid of one fixed-ratio swatch per UNLOCKED
## banner, each painted like its Campaign bounty / faction (tinted fill + thick coloured border).
## Locked banners are hidden entirely; the selected banner reads lit with a brighter fill + border.
func _build_banner_section() -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)

	var hint: Label = Label.new()
	hint.text = "Profile Banner"
	hint.add_theme_font_size_override("font_size", 22)
	hint.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	box.add_child(hint)

	_banner_row = FlowContainer.new()
	_banner_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_banner_row.add_theme_constant_override("h_separation", 12)
	_banner_row.add_theme_constant_override("v_separation", 12)
	box.add_child(_banner_row)
	_refresh_banner_row()
	return box

## Rebuilds the banner swatches so the selected highlight stays current and any newly unlocked
## banners appear. Locked banners are skipped entirely (only unlocked banners are shown).
func _refresh_banner_row() -> void:
	if _banner_row == null:
		return
	for child: Node in _banner_row.get_children():
		_banner_row.remove_child(child)
		child.queue_free()
	for banner: Dictionary in _profile().get_banners():
		if not _profile().is_banner_unlocked(banner["id"]):
			continue
		_banner_row.add_child(_build_banner_button(banner))

## One banner swatch: a textless 5.14:1 button painted with the banner's colours (tinted fill + thick
## coloured border). The selected banner reads brighter (lit fill + lightened border); clicking any
## other selects it. Only called for unlocked banners.
func _build_banner_button(banner: Dictionary) -> Button:
	var id: StringName = banner["id"]
	var color: Color = banner["color"]
	var selected: bool = _profile().get_banner() == id

	var btn: Button = Button.new()
	# Textless swatch at the ProfileBar banner's aspect ratio — colours alone read the banner.
	btn.custom_minimum_size = Vector2(roundf(BANNER_BUTTON_HEIGHT * BANNER_RATIO), BANNER_BUTTON_HEIGHT)
	btn.focus_mode = Control.FOCUS_NONE

	# Fill keeps the banner's rarity tint ("color"); the frame uses the "border" override when present
	# (gold for the premium Exotic/Tournament banners), otherwise the same colour as the fill.
	var frame: Color = banner.get("border", color)
	var fill: Color = color.darkened(0.55) if selected else color.darkened(0.7)
	var border: Color = frame.lightened(0.3) if selected else frame
	for state: String in ["normal", "pressed", "focus"]:
		btn.add_theme_stylebox_override(state, MenuStyle.banner_stylebox(fill, border))
	btn.add_theme_stylebox_override("hover", MenuStyle.banner_stylebox(color.darkened(0.55), frame.lightened(0.1)))
	btn.tooltip_text = "Current banner" if selected else "Use this banner"
	var bid: StringName = id
	btn.pressed.connect(func() -> void: _profile().set_banner(bid))
	return btn

func _on_banner_changed(_banner_id: StringName) -> void:
	_refresh_banner_row()

# ---------------------------------------------------------------------------
# Stats tab — a left "Stats" panel (60%) with the summary + campaign table, beside a right
# charts panel (40%) with a 2×2 grid of rarity/faction win/loss donut charts.
# ---------------------------------------------------------------------------

## Minimum height of the donut charts on the Stats tab. Kept short so each charts column matches
## the height of the (now shorter) stat panel beside it rather than towering over it.
const DONUT_MIN_HEIGHT: int = 130

## Gear subclasses surfaced (always, even at 0) in the Special section's Gear Equipped table.
const GEAR_SUBCLASSES: Array[String] = ["weapon", "shield", "armor", "amulet", "potion"]

func _build_stats_page() -> Control:
	var page: Control = Control.new()

	# The Stats tab carries several screenfuls, so it scrolls vertically. Horizontal scrolling is
	# disabled so the inner column is stretched to the tab width (no side spill).
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page.add_child(scroll)

	var margin: MarginContainer = MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 40)
	margin.add_theme_constant_override("margin_right", 40)
	margin.add_theme_constant_override("margin_bottom", 24)
	scroll.add_child(margin)

	var column: VBoxContainer = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 24)
	margin.add_child(column)

	# Section order: Stats, Creatures, Damage, Elements — each a 3 : 2 split of a stat panel (left
	# 60%) beside its donut charts (right 40%) — then the new full-width Special panel.
	column.add_child(_build_stats_section())
	column.add_child(_build_creatures_section())
	column.add_child(_build_damage_section())
	column.add_child(_build_elements_section())
	column.add_child(_build_special_panel())

	return page

## Wraps a left stat panel (60%) and a right charts column (40%) into the shared 3 : 2 split used
## by every section of the Stats tab.
func _build_section_split(left_panel: Control, right_charts: Control) -> Control:
	var split: HBoxContainer = HBoxContainer.new()
	split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 24)

	left_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_panel.size_flags_stretch_ratio = 3.0
	split.add_child(left_panel)

	right_charts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_charts.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_charts.size_flags_stretch_ratio = 2.0
	split.add_child(right_charts)
	return split

## Stats section: the summary panel beside the WINS / LOSSES donut charts.
func _build_stats_section() -> Control:
	return _build_section_split(_build_stats_summary_panel(), _build_charts_panel())

## Creatures section: the slain + resurrected tables beside two rows of donuts (Slain, Resurrected).
func _build_creatures_section() -> Control:
	var win_color: Color = Constants.GUILD_FILL_COLORS[Constants.GuildFaction.TRASHFIGHTERS]
	var loss_color: Color = Constants.GUILD_FILL_COLORS[Constants.GuildFaction.IMPERIAL_LEGION]

	var built: Dictionary = _build_titled_panel("Creatures")
	var content: VBoxContainer = built["content"]
	content.add_child(_make_subheading("Slain"))
	content.add_child(_build_slain_table())
	content.add_child(HSeparator.new())
	content.add_child(_make_subheading("Resurrected"))
	content.add_child(_build_resurrected_table())

	var charts: Control = _build_donut_charts([
		[
			{"title": "Enemy", "total": _stats().get_total_enemy_slain(),
				"segments": _rarity_segments(_stats().get_enemy_slain_by_rarity()), "accent": win_color},
			{"title": "Ally", "total": _stats().get_total_ally_slain(),
				"segments": _rarity_segments(_stats().get_ally_slain_by_rarity()), "accent": loss_color},
		],
		[
			{"title": "Enemy", "total": _stats().get_total_enemy_resurrected(),
				"segments": _rarity_segments(_stats().get_enemy_resurrected_by_rarity()), "accent": win_color},
			{"title": "Ally", "total": _stats().get_total_ally_resurrected(),
				"segments": _rarity_segments(_stats().get_ally_resurrected_by_rarity()), "accent": loss_color},
		],
	])
	return _build_section_split(built["panel"], charts)

## Damage section: damage dealt vs taken by element, beside Dealt / Taken donuts.
func _build_damage_section() -> Control:
	var win_color: Color = Constants.GUILD_FILL_COLORS[Constants.GuildFaction.TRASHFIGHTERS]
	var loss_color: Color = Constants.GUILD_FILL_COLORS[Constants.GuildFaction.IMPERIAL_LEGION]

	var built: Dictionary = _build_titled_panel("Damage")
	built["content"].add_child(_build_element_table(
		"Dealt", "Taken",
		_stats().get_damage_dealt_by_element(), _stats().get_damage_taken_by_element(),
		_stats().get_total_damage_dealt(), _stats().get_total_damage_taken()))

	var charts: Control = _build_donut_charts([[
		{"title": "Dealt", "total": _stats().get_total_damage_dealt(),
			"segments": _element_segments(_stats().get_damage_dealt_by_element()), "accent": win_color},
		{"title": "Taken", "total": _stats().get_total_damage_taken(),
			"segments": _element_segments(_stats().get_damage_taken_by_element()), "accent": loss_color},
	]])
	return _build_section_split(built["panel"], charts)

## Elements section: elemental effects inflicted vs taken by element, beside Inflicted / Taken donuts.
func _build_elements_section() -> Control:
	var win_color: Color = Constants.GUILD_FILL_COLORS[Constants.GuildFaction.TRASHFIGHTERS]
	var loss_color: Color = Constants.GUILD_FILL_COLORS[Constants.GuildFaction.IMPERIAL_LEGION]

	var built: Dictionary = _build_titled_panel("Elements")
	built["content"].add_child(_build_element_table(
		"Inflicted", "Taken",
		_stats().get_elements_inflicted(), _stats().get_elements_taken(),
		_stats().get_total_elements_inflicted(), _stats().get_total_elements_taken()))

	var charts: Control = _build_donut_charts([[
		{"title": "Inflicted", "total": _stats().get_total_elements_inflicted(),
			"segments": _element_segments(_stats().get_elements_inflicted()), "accent": win_color},
		{"title": "Taken", "total": _stats().get_total_elements_taken(),
			"segments": _element_segments(_stats().get_elements_taken()), "accent": loss_color},
	]])
	return _build_section_split(built["panel"], charts)

## Builds the left "Stats" panel: the summary rows, ending with the total lifetime damage resisted.
## The campaign wins/losses by rarity now live solely in the WINS / LOSSES donut charts beside it.
func _build_stats_summary_panel() -> Control:
	var built: Dictionary = _build_titled_panel("Stats")
	var panel: PanelContainer = built["panel"]
	var content: VBoxContainer = built["content"]

	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 60)
	grid.add_theme_constant_override("v_separation", 12)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(grid)

	_add_stat_row(grid, "Current Doubloons", str(CurrencyMgr.get_doubloons_raw()))
	_add_stat_row(grid, "Lifetime Doubloons", str(CurrencyMgr.get_lifetime_doubloons()))
	_add_stat_row(grid, "Unique Cards Unlocked", str(CardCollectionMgr.get_unique_card_count()))
	_add_stat_row(grid, "Total Matches Played", str(_stats().get_total_matches_played()))
	_add_stat_row(grid, "Longest Win Streak", str(_stats().get_longest_win_streak()))
	_add_stat_row(grid, "Tournaments Won", str(_stats().get_tournaments_won()))
	_add_stat_row(grid, "Creatures Slain", str(_stats().get_total_creatures_slain()))
	_add_stat_row(grid, "Creatures Resurrected", str(_stats().get_total_resurrected()))
	_add_stat_row(grid, "Damage Dealt", str(_stats().get_total_damage_dealt()))
	_add_stat_row(grid, "Damage Taken", str(_stats().get_total_damage_taken()))
	_add_stat_row(grid, "Total Healing", str(_stats().get_total_healing()))
	# Total lifetime damage resisted sits at the bottom of the stats list.
	_add_stat_row(grid, "Damage Resisted", str(_stats().get_total_damage_resisted()))

	return panel

## Builds the right charts column: two stacked bordered panels — a green "WINS" panel above a
## red "LOSSES" panel. Each holds a Rarity donut and a Faction donut with colour-matched titles.
func _build_charts_panel() -> Control:
	var col: VBoxContainer = VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 24)

	# Reuse the same green/red the campaign table already uses for win/loss totals so the whole
	# Stats screen reads consistently (Trashfighters green = wins, Imperial Legion red = losses).
	var win_color: Color = Constants.GUILD_FILL_COLORS[Constants.GuildFaction.TRASHFIGHTERS]
	var loss_color: Color = Constants.GUILD_FILL_COLORS[Constants.GuildFaction.IMPERIAL_LEGION]

	col.add_child(_build_winloss_panel("WINS", win_color, true))
	col.add_child(_build_winloss_panel("LOSSES", loss_color, false))
	return col

## One win/loss charts panel: an accent-coloured border + centred title (WINS / LOSSES) over a
## Rarity donut and a Faction donut, their captions tinted to match. is_wins selects the win vs
## loss data fed to both donuts.
func _build_winloss_panel(title: String, accent: Color, is_wins: bool) -> Control:
	var panel: PanelContainer = PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.08, 0.12)
	style.border_color = accent
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.content_margin_left = 20
	style.content_margin_right = 20
	style.content_margin_top = 16
	style.content_margin_bottom = 16
	panel.add_theme_stylebox_override("panel", style)

	var content: VBoxContainer = VBoxContainer.new()
	content.add_theme_constant_override("separation", 12)
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_child(content)

	# Title carries the grand total to its right (e.g. "WINS   12").
	var total: int = _stats().get_total_campaign_wins() if is_wins else _stats().get_total_campaign_losses()
	content.add_child(_build_panel_title_row(title, total, accent, 32))

	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 18)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(grid)

	var faction_data: Dictionary = _stats().get_wins_by_faction() if is_wins else _stats().get_losses_by_faction()
	grid.add_child(_build_chart_section("Rarity", _build_rarity_donut(is_wins), accent))
	grid.add_child(_build_chart_section("Faction", _build_faction_donut(faction_data), accent))

	return panel

## A donut of campaign wins (or losses) broken down by rarity tier — one segment per tier
## (Common / Odd / Rare / Exotic) in its tier colour. No total is folded into the ring.
func _build_rarity_donut(is_wins: bool) -> Control:
	var donut: DonutChart = DonutChart.new()
	donut.custom_minimum_size = Vector2(0, DONUT_MIN_HEIGHT)
	donut.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	donut.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var segments: Array = []
	for tier: Dictionary in STAT_TIERS:
		var count: int = _stats().get_campaign_wins(tier["id"]) if is_wins else _stats().get_campaign_losses(tier["id"])
		segments.append({"value": float(count), "color": tier["color"]})

	donut.set_segments(segments, "", Color.WHITE)
	return donut

## A donut of campaign wins (or losses) broken down by enemy faction — one segment per faction
## with a recorded result, tinted with that faction's primary colour.
func _build_faction_donut(data: Dictionary) -> Control:
	var donut: DonutChart = DonutChart.new()
	donut.custom_minimum_size = Vector2(0, DONUT_MIN_HEIGHT)
	donut.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	donut.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var segments: Array = []
	for f: int in _campaign_factions(data):
		var count: int = int(data.get(f, 0))
		if count <= 0:
			continue
		var color: Color = Constants.GUILD_FILL_COLORS.get(f, Color(0.5, 0.5, 0.5))
		segments.append({"value": float(count), "color": color})

	donut.set_segments(segments, "", Color.WHITE)
	return donut

## The factions considered for the faction donuts: every S25 (campaign) guild, plus any other
## faction that actually appears in the data (so recorded results are never silently dropped).
func _campaign_factions(data: Dictionary) -> Array[int]:
	var factions: Array[int] = []
	for f: Variant in Constants.GUILD_SEASON_MAP.keys():
		if Constants.GUILD_SEASON_MAP[f] == Constants.Season.S25:
			factions.append(int(f))
	for f: Variant in data.keys():
		if int(f) not in factions:
			factions.append(int(f))
	return factions

## A captioned chart section: a centred title above the chart body. caption_color tints the
## title (defaults to the neutral light grey used elsewhere).
func _build_chart_section(title: String, body: Control, caption_color: Color = Color(0.82, 0.82, 0.9)) -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 6)
	var cap: Label = Label.new()
	cap.text = title
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cap.add_theme_font_size_override("font_size", 22)
	cap.add_theme_color_override("font_color", caption_color)
	box.add_child(cap)
	box.add_child(body)
	return box

# ---------------------------------------------------------------------------
# Donut chart helpers (shared by every section's right 40% charts column)
# ---------------------------------------------------------------------------

## A right-hand charts column made of donut rows. Each entry in `rows` is an Array of donut specs
## ({"title", "total", "segments", "accent"}); every row becomes a horizontal pair of titled
## donuts (Creatures uses two rows — Slain then Resurrected; Damage/Elements use one).
func _build_donut_charts(rows: Array) -> Control:
	var col: VBoxContainer = VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 18)
	for row_specs: Array in rows:
		var row: HBoxContainer = HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.size_flags_vertical = Control.SIZE_EXPAND_FILL
		row.add_theme_constant_override("separation", 24)
		for spec: Dictionary in row_specs:
			row.add_child(_build_donut_panel(spec["title"], spec["total"], spec["segments"], spec["accent"]))
		col.add_child(row)
	return col

## A single-donut panel matching the WINS / LOSSES panels: an accent-bordered card holding one
## donut under a count-bearing title. The title is wrapped in a matching accent-coloured border so
## win charts read green-bordered and loss charts red-bordered.
func _build_donut_panel(title: String, total: int, segments: Array, accent: Color) -> Control:
	var panel: PanelContainer = PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.08, 0.12)
	style.border_color = accent
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.content_margin_left = 20
	style.content_margin_right = 20
	style.content_margin_top = 16
	style.content_margin_bottom = 16
	panel.add_theme_stylebox_override("panel", style)

	var content: VBoxContainer = VBoxContainer.new()
	content.add_theme_constant_override("separation", 12)
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_child(content)

	content.add_child(_build_bordered_title(title, total, accent))

	var donut: DonutChart = DonutChart.new()
	donut.custom_minimum_size = Vector2(0, DONUT_MIN_HEIGHT)
	donut.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	donut.size_flags_vertical = Control.SIZE_EXPAND_FILL
	donut.set_segments(segments, "", Color.WHITE)
	content.add_child(donut)
	return panel

## A panel-title row (label + total, both tinted `accent`) wrapped in a slim accent-coloured border,
## so green (win) titles get a green border and red (loss) titles a red border.
func _build_bordered_title(text: String, total: int, accent: Color) -> Control:
	var frame: PanelContainer = PanelContainer.new()
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0)
	style.border_color = accent
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	frame.add_theme_stylebox_override("panel", style)
	frame.add_child(_build_panel_title_row(text, total, accent, 32))
	return frame

## A title row carrying its grand total to the right of the label, both tinted with `accent`.
func _build_panel_title_row(text: String, total: int, accent: Color, font_size: int) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var name_lbl: Label = Label.new()
	name_lbl.text = text
	name_lbl.add_theme_font_size_override("font_size", font_size)
	name_lbl.add_theme_color_override("font_color", accent)
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_lbl)
	var count_lbl: Label = Label.new()
	count_lbl.text = str(total)
	count_lbl.add_theme_font_size_override("font_size", font_size)
	count_lbl.add_theme_color_override("font_color", accent)
	count_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(count_lbl)
	return row

## One donut segment per ElementType, in element order, tinted with that element's colour. Zero
## values draw nothing (the donut shows an empty ring), so a fresh profile still renders cleanly.
func _element_segments(data: Dictionary) -> Array:
	var segments: Array = []
	for element: int in Constants.ElementType.values():
		segments.append({
			"value": float(int(data.get(element, 0))),
			"color": _readable_on_dark(Constants.ELEMENT_COLORS.get(element, Color.WHITE)),
		})
	return segments

## One donut segment per Rarity tier, in rarity order, tinted with that tier's colour.
func _rarity_segments(data: Dictionary) -> Array:
	var segments: Array = []
	for rarity: int in Constants.Rarity.values():
		segments.append({
			"value": float(int(data.get(rarity, 0))),
			"color": _readable_on_dark(Constants.RARITY_COLORS.get(rarity, Color.WHITE)),
		})
	return segments

# ---------------------------------------------------------------------------
# Detail breakdown tables (damage / elements / creatures)
# ---------------------------------------------------------------------------

## A 3-column table — Element | left count | right count — with one row per element type (always,
## even at 0, tinted with the element colour) and a white Total row. Shared by the Damage and
## Elements sections.
func _build_element_table(left_header: String, right_header: String, left_data: Dictionary, right_data: Dictionary, left_total: int, right_total: int) -> Control:
	var grid: GridContainer = GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 40)
	grid.add_theme_constant_override("v_separation", 8)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var header_color: Color = Color(0.7, 0.7, 0.78)
	_add_table_cell(grid, "Element", header_color, HORIZONTAL_ALIGNMENT_LEFT, 22)
	_add_table_cell(grid, left_header, header_color, HORIZONTAL_ALIGNMENT_RIGHT, 22)
	_add_table_cell(grid, right_header, header_color, HORIZONTAL_ALIGNMENT_RIGHT, 22)

	# Every element is listed even when both counts are 0, so the table is fully populated from
	# the very first match (a fresh profile no longer shows a half-empty list).
	var element_names: Array = Constants.ElementType.keys()
	for element: int in Constants.ElementType.values():
		var color: Color = _readable_on_dark(Constants.ELEMENT_COLORS.get(element, Color.WHITE))
		_add_table_cell(grid, str(element_names[element]).capitalize(), color, HORIZONTAL_ALIGNMENT_LEFT, 24)
		_add_table_cell(grid, str(int(left_data.get(element, 0))), color, HORIZONTAL_ALIGNMENT_RIGHT, 24)
		_add_table_cell(grid, str(int(right_data.get(element, 0))), color, HORIZONTAL_ALIGNMENT_RIGHT, 24)

	_add_table_cell(grid, "Total", Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, 24)
	_add_table_cell(grid, str(left_total), Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT, 24)
	_add_table_cell(grid, str(right_total), Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT, 24)
	return grid

## The Slain table: creatures slain by rarity then class, Enemy (the player's kills) vs Ally (the
## player's losses), with a white Total row.
func _build_slain_table() -> Control:
	return _build_creature_table(
		_stats().get_enemy_slain_by_rarity(), _stats().get_ally_slain_by_rarity(),
		_stats().get_enemy_slain_by_class(), _stats().get_ally_slain_by_class(),
		_stats().get_total_enemy_slain(), _stats().get_total_ally_slain())

## The Resurrected table: identical layout to Slain (rarity then class, Enemy vs Ally, white
## Total), so resurrections read the same way as kills/losses. Enemy = the opponent's raises;
## Ally = the player's own raises.
func _build_resurrected_table() -> Control:
	return _build_creature_table(
		_stats().get_enemy_resurrected_by_rarity(), _stats().get_ally_resurrected_by_rarity(),
		_stats().get_enemy_resurrected_by_class(), _stats().get_ally_resurrected_by_class(),
		_stats().get_total_enemy_resurrected(), _stats().get_total_ally_resurrected())

## A 3-column table — category | Enemy | Ally — listing creatures by rarity (tinted with the
## rarity colour) then by class (Icon / Minion), with a white Total row. Shared by the Slain and
## Resurrected tables so they stay in lockstep.
func _build_creature_table(enemy_rarity: Dictionary, ally_rarity: Dictionary, enemy_class: Dictionary, ally_class: Dictionary, total_enemy: int, total_ally: int) -> Control:
	var grid: GridContainer = GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 40)
	grid.add_theme_constant_override("v_separation", 8)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var header_color: Color = Color(0.7, 0.7, 0.78)
	_add_table_cell(grid, "", header_color, HORIZONTAL_ALIGNMENT_LEFT, 22)
	_add_table_cell(grid, "Enemy", header_color, HORIZONTAL_ALIGNMENT_RIGHT, 22)
	_add_table_cell(grid, "Ally", header_color, HORIZONTAL_ALIGNMENT_RIGHT, 22)

	var rarity_names: Array = Constants.Rarity.keys()
	for rarity: int in Constants.Rarity.values():
		var color: Color = _readable_on_dark(Constants.RARITY_COLORS.get(rarity, Color.WHITE))
		_add_table_cell(grid, str(rarity_names[rarity]).capitalize(), color, HORIZONTAL_ALIGNMENT_LEFT, 24)
		_add_table_cell(grid, str(int(enemy_rarity.get(rarity, 0))), color, HORIZONTAL_ALIGNMENT_RIGHT, 24)
		_add_table_cell(grid, str(int(ally_rarity.get(rarity, 0))), color, HORIZONTAL_ALIGNMENT_RIGHT, 24)

	for cls: int in [Constants.CardClass.ICON, Constants.CardClass.MINION]:
		var label: String = "Icon" if cls == Constants.CardClass.ICON else "Minion"
		var color: Color = Color(0.82, 0.82, 0.9)
		_add_table_cell(grid, label, color, HORIZONTAL_ALIGNMENT_LEFT, 24)
		_add_table_cell(grid, str(int(enemy_class.get(cls, 0))), color, HORIZONTAL_ALIGNMENT_RIGHT, 24)
		_add_table_cell(grid, str(int(ally_class.get(cls, 0))), color, HORIZONTAL_ALIGNMENT_RIGHT, 24)

	_add_table_cell(grid, "Total", Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, 24)
	_add_table_cell(grid, str(total_enemy), Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT, 24)
	_add_table_cell(grid, str(total_ally), Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT, 24)
	return grid

# ---------------------------------------------------------------------------
# Special section — specials played, gear equipped by subclass, and the
# self/enemy dodges / stuns / steals tallies.
# ---------------------------------------------------------------------------

## The full-width Special panel at the bottom of the Stats tab.
func _build_special_panel() -> Control:
	var built: Dictionary = _build_titled_panel("Special")
	var content: VBoxContainer = built["content"]

	# Specials played sits on its own row above the gear breakdown.
	var top_grid: GridContainer = GridContainer.new()
	top_grid.columns = 2
	top_grid.add_theme_constant_override("h_separation", 60)
	top_grid.add_theme_constant_override("v_separation", 12)
	top_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(top_grid)
	_add_stat_row(top_grid, "Specials Played", str(_stats().get_specials_played()))

	content.add_child(HSeparator.new())
	content.add_child(_make_subheading("Gear Equipped"))
	content.add_child(_build_gear_table())

	content.add_child(HSeparator.new())
	content.add_child(_make_subheading("Combat Effects"))
	content.add_child(_build_self_enemy_table())
	return built["panel"]

## A 2-column table of gear equipped by subclass (always listing every subclass, even at 0), with
## a white Total row.
func _build_gear_table() -> Control:
	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 60)
	grid.add_theme_constant_override("v_separation", 8)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var data: Dictionary = _stats().get_gear_equipped_by_subclass()
	var muted: Color = Color(0.82, 0.82, 0.9)
	for sub: String in GEAR_SUBCLASSES:
		_add_table_cell(grid, sub.capitalize(), muted, HORIZONTAL_ALIGNMENT_LEFT, 24)
		_add_table_cell(grid, str(int(data.get(sub, 0))), muted, HORIZONTAL_ALIGNMENT_RIGHT, 24)
	_add_table_cell(grid, "Total", Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, 24)
	_add_table_cell(grid, str(_stats().get_total_gear_equipped()), Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT, 24)
	return grid

## A 3-column table — category | Self | Enemies — for Dodges, Stuns (in turns), and Steals.
func _build_self_enemy_table() -> Control:
	var grid: GridContainer = GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 40)
	grid.add_theme_constant_override("v_separation", 8)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var header_color: Color = Color(0.7, 0.7, 0.78)
	_add_table_cell(grid, "", header_color, HORIZONTAL_ALIGNMENT_LEFT, 22)
	_add_table_cell(grid, "Self", header_color, HORIZONTAL_ALIGNMENT_RIGHT, 22)
	_add_table_cell(grid, "Enemies", header_color, HORIZONTAL_ALIGNMENT_RIGHT, 22)

	var muted: Color = Color(0.82, 0.82, 0.9)
	_add_self_enemy_row(grid, "Dodges", _stats().get_dodges_self(), _stats().get_dodges_enemy(), muted)
	_add_self_enemy_row(grid, "Stuns (turns)", _stats().get_stuns_self(), _stats().get_stuns_enemy(), muted)
	_add_self_enemy_row(grid, "Steals", _stats().get_steals_self(), _stats().get_steals_enemy(), muted)
	return grid

## Appends one category row of the self/enemy table.
func _add_self_enemy_row(grid: GridContainer, label: String, self_val: int, enemy_val: int, color: Color) -> void:
	_add_table_cell(grid, label, color, HORIZONTAL_ALIGNMENT_LEFT, 24)
	_add_table_cell(grid, str(self_val), color, HORIZONTAL_ALIGNMENT_RIGHT, 24)
	_add_table_cell(grid, str(enemy_val), color, HORIZONTAL_ALIGNMENT_RIGHT, 24)

## A left-aligned sub-section heading used inside the detail panels.
func _make_subheading(text: String) -> Label:
	var lbl: Label = Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 26)
	lbl.add_theme_color_override("font_color", Color(0.85, 0.85, 0.92))
	return lbl

## Lightens very dark element/rarity colours (e.g. Poison's near-black) so coloured text stays
## legible on the dark panel background.
func _readable_on_dark(c: Color) -> Color:
	if c.get_luminance() < 0.25:
		return c.lightened(0.5)
	return c

## Builds a bordered panel with a gold title, returning {"panel": PanelContainer, "content":
## VBoxContainer} so callers can append into the content column below the title.
func _build_titled_panel(title_text: String) -> Dictionary:
	var panel: PanelContainer = PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.08, 0.12)
	style.border_color = Color(0.4, 0.4, 0.5, 0.9)
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.content_margin_left = 20
	style.content_margin_right = 20
	style.content_margin_top = 16
	style.content_margin_bottom = 16
	panel.add_theme_stylebox_override("panel", style)

	var content: VBoxContainer = VBoxContainer.new()
	content.add_theme_constant_override("separation", 14)
	panel.add_child(content)

	var header: Label = Label.new()
	header.text = title_text
	header.add_theme_font_size_override("font_size", 36)
	header.add_theme_color_override("font_color", HIGHLIGHT_GOLD)
	content.add_child(header)

	return {"panel": panel, "content": content}

## Appends a label/value pair as one row of the summary grid.
func _add_stat_row(grid: GridContainer, label_text: String, value_text: String) -> void:
	var name_lbl: Label = Label.new()
	name_lbl.text = label_text
	name_lbl.add_theme_font_size_override("font_size", 30)
	name_lbl.add_theme_color_override("font_color", Color(0.8, 0.8, 0.85))
	grid.add_child(name_lbl)

	var value_lbl: Label = Label.new()
	value_lbl.text = value_text
	value_lbl.add_theme_font_size_override("font_size", 30)
	value_lbl.add_theme_color_override("font_color", Color.WHITE)
	value_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(value_lbl)

## Appends one table cell label, coloured and aligned. Right-aligned cells expand to push their
## number to the column's right edge.
func _add_table_cell(grid: GridContainer, text: String, color: Color, align: HorizontalAlignment, font_size: int) -> void:
	var label: Label = Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.horizontal_alignment = align
	if align == HORIZONTAL_ALIGNMENT_RIGHT:
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(label)

# ---------------------------------------------------------------------------
# Achievements tab — a scrolling list of achievement rows (built by the shared AchievementButton),
# each carrying the placeholder icon on the left, a bold all-caps title on the top third, and how
# to unlock it below. Unlocked rows read gold (title + border); locked rows read white-on-grey.
# ---------------------------------------------------------------------------

func _build_achievements_page() -> Control:
	var page: Control = Control.new()

	# The roster runs past one screenful, so it scrolls vertically. Horizontal scrolling is
	# disabled so the rows stretch to the tab width (matching the Stats tab).
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page.add_child(scroll)

	var margin: MarginContainer = MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 40)
	margin.add_theme_constant_override("margin_right", 40)
	margin.add_theme_constant_override("margin_bottom", 24)
	scroll.add_child(margin)

	var column: VBoxContainer = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 14)
	margin.add_child(column)

	# Re-check unlocks on open so anything newly earned this session reads as unlocked, then
	# render each roster entry with its locked/unlocked styling (gold title + gold border once
	# unlocked, white title + grey border while still locked).
	_achievements().check_all()
	for entry: Dictionary in _achievements().get_roster():
		var unlocked: bool = _achievements().is_unlocked(entry["id"])
		# Show the achievement's bespoke photo where one exists (null keeps the placeholder sword).
		var icon: Texture2D = _achievements().get_icon_texture(entry["id"])
		column.add_child(AchievementButton.build(entry["title"], entry["description"], unlocked, \
			AchievementButton.ROW_HEIGHT, icon))

	return page

# ---------------------------------------------------------------------------
# Settings tab — Audio / Video stubs + Delete Profile
# ---------------------------------------------------------------------------

func _build_settings_page() -> Control:
	var page: Control = Control.new()
	# Centre the button column in the middle 60% of the width (1 : 3 : 1), matching the menus.
	var row: HBoxContainer = HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	page.add_child(row)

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

	# Audio / Video: greyed-out stubs with a gold "Under Development" caption.
	var audio_btn: Button = _make_setting_button("AUDIO")
	MenuStyle.style_disabled_button(audio_btn)
	audio_btn.disabled = true
	_add_under_development(audio_btn)
	column.add_child(audio_btn)

	var video_btn: Button = _make_setting_button("VIDEO")
	MenuStyle.style_disabled_button(video_btn)
	video_btn.disabled = true
	_add_under_development(video_btn)
	column.add_child(video_btn)

	# About: opens the About overlay (build details + credits) on top of this screen.
	var about_btn: Button = _make_setting_button("ABOUT")
	about_btn.pressed.connect(_open_about)
	column.add_child(about_btn)

	# Refresh Profile: re-pulls every saved file from disk (doubloons, unlocked cards, decks,
	# stats, achievements) in case a manager's startup load desynced. Sits between About/credits
	# and the destructive Delete Profile action.
	var refresh_btn: Button = _make_setting_button("REFRESH PROFILE")
	refresh_btn.pressed.connect(_on_refresh_profile.bind(refresh_btn))
	column.add_child(refresh_btn)

	# Delete Profile: a red button with thick black text and a confirmation prompt.
	var delete_btn: Button = _make_setting_button("DELETE PROFILE")
	MenuStyle.style_exit_button(delete_btn)
	for state: String in ["font_color", "font_hover_color", "font_pressed_color"]:
		delete_btn.add_theme_color_override(state, Color.BLACK)
	delete_btn.add_theme_constant_override("outline_size", 4)
	delete_btn.add_theme_color_override("font_outline_color", Color.BLACK)
	delete_btn.pressed.connect(_confirm_delete_profile)
	column.add_child(delete_btn)

	# Keep the buttons stacked at the top; the rest of the column is empty space.
	var spacer: Control = Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(spacer)

	return page

## A full-width settings button sharing the menu-button shape at a fixed height.
func _make_setting_button(text: String) -> Button:
	var btn: Button = Button.new()
	btn.text = text
	MenuStyle.style_menu_button(btn, 30, 0, 80)
	btn.size_flags_horizontal = Control.SIZE_FILL
	btn.custom_minimum_size = Vector2(0, 80)
	btn.clip_text = true
	return btn

## Overlays a gold "Under Development" caption at the lower-left of a stub button.
func _add_under_development(button: Button) -> void:
	var subtitle: Label = Label.new()
	subtitle.text = "Under Development"
	subtitle.add_theme_font_size_override("font_size", 20)
	subtitle.add_theme_color_override("font_color", HIGHLIGHT_GOLD)
	subtitle.add_theme_constant_override("outline_size", 3)
	subtitle.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	subtitle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	subtitle.set_anchors_preset(Control.PRESET_FULL_RECT)
	subtitle.offset_left = 20
	subtitle.offset_bottom = -6
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	subtitle.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	button.add_child(subtitle)

## Opens the About overlay (build details + credits) as a full-screen panel on top of this screen.
## Its Back button / Escape emit back_requested, which frees the overlay and returns to Settings.
func _open_about() -> void:
	var about: AboutScreen = AboutScreen.new()
	about.back_requested.connect(about.queue_free)
	add_child(about)

## Re-reads all saved data for the active profile from disk, then rebuilds the data-driven tabs so
## the refreshed doubloons / unlocked cards / stats show immediately. Gives the player a manual
## recovery if a load ever desynced. Confirms inline on the button itself (no modal needed); the
## button text reverts after a short beat. `button` is bound at connect time.
func _on_refresh_profile(button: Button) -> void:
	var ok: bool = _profile().reload_all_profile_data()
	# Profile picture / banner re-sync via ProfileMgr's emitted signals (already connected in _ready);
	# the data-bearing Profile picker + Stats pages are rebuilt below to reflect the reloaded values.
	_rebuild_data_tabs()
	button.text = "PROFILE RELOADED" if ok else "NO PROFILE TO RELOAD"
	button.disabled = true
	await get_tree().create_timer(1.2).timeout
	# The player may have backed out during the beat; only touch the button if it still exists.
	if is_instance_valid(button):
		button.text = "REFRESH PROFILE"
		button.disabled = false

## Rebuilds the data-driven tab pages (Profile picker + Stats) in place so Refresh Profile reflects
## the freshly reloaded collection / doubloons at once. The Achievements tab refreshes via its own
## progress readout and the Settings tab holds no saved data, so neither is rebuilt — which also
## keeps the Refresh button (on the Settings page) alive across the rebuild.
func _rebuild_data_tabs() -> void:
	for index: int in [0, 1]:
		if index >= _tab_pages.size():
			continue
		var old_page: Control = _tab_pages[index]
		var new_page: Control = _build_page(index)
		new_page.visible = (index == _active_tab)
		_tab_area.add_child(new_page)
		_tab_area.move_child(new_page, old_page.get_index())
		_tab_pages[index] = new_page
		old_page.queue_free()
	# The Profile page was rebuilt, so re-apply the active sub-tab visibility on its fresh sub-pages.
	_select_profile_subtab(_profile_subtab)
	_layout_tab_pages()

## Confirms (with a second prompt) and then permanently deletes the active profile.
func _confirm_delete_profile() -> void:
	var dialog := StyledConfirmDialog.new()
	dialog.setup("Delete Profile",
		("Permanently delete '%s'?\n\nThis erases your unlocked cards, custom decks, custom cards, "
		+ "and doubloons.\nThis cannot be undone.") % _profile().get_username(),
		"Delete Forever", "Cancel")
	add_child(dialog)
	dialog.confirmed.connect(_profile().delete_active_profile)
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup()

# ---------------------------------------------------------------------------
# Back button (identical to the Campaign menu's)
# ---------------------------------------------------------------------------

func _make_back_button() -> Button:
	var back_btn: Button = Button.new()
	back_btn.text = "Back"
	MenuStyle.style_menu_button(back_btn, 22, 220, 50)
	_apply_back_button_red(back_btn)
	back_btn.pressed.connect(func() -> void: back_requested.emit())
	return back_btn

## Styles the Back button with red text and a red border, keeping the shared menu-button
## shape/hover behaviour underneath (copied from the Campaign menu).
func _apply_back_button_red(button: Button) -> void:
	for state: String in ["normal", "hover", "pressed", "focus"]:
		var style: StyleBoxFlat = (button.get_theme_stylebox(state) as StyleBoxFlat).duplicate() as StyleBoxFlat
		style.border_color = BACK_BUTTON_COLOR.lightened(0.25) if state == "hover" else BACK_BUTTON_COLOR
		button.add_theme_stylebox_override(state, style)
	button.add_theme_color_override("font_color", BACK_BUTTON_COLOR.lightened(0.2))
	button.add_theme_color_override("font_hover_color", BACK_BUTTON_COLOR.lightened(0.4))
	button.add_theme_color_override("font_pressed_color", BACK_BUTTON_COLOR)
