## PlayerProfileController — the Player Profile screen, opened from the ProfileBar's profile
## row (username + picture). It is a wrap-around triptych (like the Campaign menu, but it
## scrolls endlessly with Q/E) carrying the same ProfileBar top bar and a Campaign-style Back
## button shared across all three tabs:
##
##   Profile  — the current profile picture at full resolution on the left, a grid of the
##              player's unlocked cards to pick a new picture from on the right.
##   Stats    — the player's saved progress (doubloons, unlocked cards, Campaign wins).
##   Settings — Audio / Video (disabled stubs) and a Delete Profile action.
##
## Opened as a full-screen overlay by ProfileBar; Back (or deleting the profile) emits
## back_requested and the host ProfileBar frees the overlay, returning to the previous screen.
class_name PlayerProfileController
extends PanelContainer

signal back_requested

## The three tabs, left-to-right, paged with Q/E (wrapping at both ends).
const TABS: Array[String] = ["Profile", "Stats", "Settings"]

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

func _ready() -> void:
	MenuStyle.apply_black_background(self)
	_build_ui()
	_tab_area.resized.connect(_layout_tab_pages)
	_layout_tab_pages.call_deferred()
	# Deleting the profile (from Settings) closes this screen; the host ProfileBar then drops
	# back to its first-run prompt. Picking a new picture refreshes the full-res preview.
	ProfileMgr.profile_deleted.connect(func() -> void: back_requested.emit())
	ProfileMgr.profile_picture_changed.connect(_on_picture_changed)

## Pages the tabs left (Q) / right (E), wrapping around at both ends for endless scrolling.
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("cybergirl_tab_left"):
		_change_tab(_wrap(_active_tab - 1), -1.0)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("cybergirl_tab_right"):
		_change_tab(_wrap(_active_tab + 1), 1.0)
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

	# Back button: bottom-right of the screen, identical to the Campaign menu's.
	var bottom_bar: HBoxContainer = HBoxContainer.new()
	column.add_child(bottom_bar)
	var pusher: Control = Control.new()
	pusher.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom_bar.add_child(pusher)
	bottom_bar.add_child(_make_back_button())

	# Identical top bar, but its profile row must NOT reopen this screen on top of itself.
	var bar: ProfileBar = ProfileBar.new()
	bar.navigation_enabled = false
	add_child(bar)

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

## Recolours the tab headers so the active tab reads gold and the rest read dim grey.
func _refresh_tab_buttons() -> void:
	for i: int in _tab_buttons.size():
		var active: bool = (i == _active_tab)
		var color: Color = HIGHLIGHT_GOLD if active else Color(0.6, 0.6, 0.68)
		_tab_buttons[i].add_theme_color_override("font_color", color)
		_tab_buttons[i].add_theme_color_override("font_hover_color",
			HIGHLIGHT_GOLD if active else Color(0.85, 0.85, 0.9))
		_tab_buttons[i].add_theme_color_override("font_pressed_color", color)

## Builds the page for a tab index. Each page is a plain Control whose content fills it via
## anchors, so _layout_tab_pages can size/position it for the slide.
func _build_page(index: int) -> Control:
	match index:
		1:
			return _build_stats_page()
		2:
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

func _build_profile_page() -> Control:
	var page: Control = Control.new()
	var hbox: HBoxContainer = HBoxContainer.new()
	hbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	hbox.add_theme_constant_override("separation", 24)
	page.add_child(hbox)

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
	hint.text = "Choose a profile picture (unlocked cards only)"
	hint.add_theme_font_size_override("font_size", 22)
	hint.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	right.add_child(hint)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(scroll)

	var grid: GridContainer = GridContainer.new()
	grid.columns = PICKER_COLUMNS
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(grid)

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
		btn.icon = tex
		btn.expand_icon = true
		var cid: StringName = card.id
		btn.pressed.connect(func() -> void: ProfileMgr.set_profile_picture(cid))
		grid.add_child(btn)
		shown += 1

	if shown == 0:
		var empty: Label = Label.new()
		empty.text = "You haven't unlocked any cards with art yet."
		empty.add_theme_font_size_override("font_size", 20)
		empty.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
		grid.add_child(empty)

	return page

## Points the full-res preview at the current profile picture (blank when none is set).
func _refresh_pic_preview() -> void:
	if _profile_pic_preview == null:
		return
	var pic_id: StringName = ProfileMgr.get_profile_picture()
	_profile_pic_preview.texture = CardDatabase.get_card_texture(pic_id) if pic_id != &"" else null

func _on_picture_changed(_card_id: StringName) -> void:
	_refresh_pic_preview()

# ---------------------------------------------------------------------------
# Stats tab — the saved-progress summary, large and filling the screen
# ---------------------------------------------------------------------------

func _build_stats_page() -> Control:
	var page: Control = Control.new()
	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 40)
	margin.add_theme_constant_override("margin_right", 40)
	page.add_child(margin)

	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 16)
	margin.add_child(column)

	var title: Label = Label.new()
	MenuStyle.style_heading(title, "Player Stats", 48)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	column.add_child(title)

	# Two-column grid that stretches to fill the width (the value column expands), so the
	# table grows with the resolution rather than sitting in a fixed-width panel.
	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 60)
	grid.add_theme_constant_override("v_separation", 14)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_child(grid)

	_add_stat_row(grid, "Current Doubloons", str(CurrencyMgr.get_doubloons_raw()))
	_add_stat_row(grid, "Lifetime Doubloons", str(CurrencyMgr.get_lifetime_doubloons()))
	_add_stat_row(grid, "Unique Cards Unlocked", str(CardCollectionMgr.get_unique_card_count()))

	_add_stat_section(grid, "Campaign Wins")
	_add_stat_row(grid, "    Common", str(StatsMgr.get_campaign_wins("common")))
	_add_stat_row(grid, "    Odd", str(StatsMgr.get_campaign_wins("odd")))
	_add_stat_row(grid, "    Rare", str(StatsMgr.get_campaign_wins("rare")))
	_add_stat_row(grid, "    Exotic", str(StatsMgr.get_campaign_wins("exotic")))

	# Push the table to the top; the remaining space fills as the resolution grows.
	var spacer: Control = Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(spacer)

	return page

## Appends a label/value pair as one row of the stats table (text twice the old 16px size).
func _add_stat_row(grid: GridContainer, label_text: String, value_text: String) -> void:
	var name_lbl: Label = Label.new()
	name_lbl.text = label_text
	name_lbl.add_theme_font_size_override("font_size", 32)
	name_lbl.add_theme_color_override("font_color", Color(0.8, 0.8, 0.85))
	grid.add_child(name_lbl)

	var value_lbl: Label = Label.new()
	value_lbl.text = value_text
	value_lbl.add_theme_font_size_override("font_size", 32)
	value_lbl.add_theme_color_override("font_color", Color.WHITE)
	value_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(value_lbl)

## Appends a section header row (a highlighted label spanning the first column).
func _add_stat_section(grid: GridContainer, text: String) -> void:
	var header: Label = Label.new()
	header.text = text
	header.add_theme_font_size_override("font_size", 34)
	header.add_theme_color_override("font_color", HIGHLIGHT_GOLD)
	grid.add_child(header)
	grid.add_child(Control.new())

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

## Confirms (with a second prompt) and then permanently deletes the active profile.
func _confirm_delete_profile() -> void:
	var dialog: ConfirmationDialog = ConfirmationDialog.new()
	dialog.title = "Delete Profile"
	dialog.dialog_text = ("Permanently delete '%s'?\n\nThis erases your unlocked cards, "
		+ "custom decks, custom cards, and doubloons.\n"
		+ "This cannot be undone.") % ProfileMgr.get_username()
	dialog.ok_button_text = "Delete Forever"
	dialog.get_cancel_button().text = "Cancel"
	add_child(dialog)
	dialog.confirmed.connect(ProfileMgr.delete_active_profile)
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered()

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
