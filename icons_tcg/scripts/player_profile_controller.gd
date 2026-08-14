## PlayerProfileController — the Player Profile screen, opened from the ProfileBar's profile
## row (username + picture). It is a wrap-around carousel (like the Campaign menu, but it
## scrolls endlessly with Q/E) carrying the same ProfileBar top bar and a Campaign-style Back
## button shared across all five tabs:
##
##   Profile      — the current profile picture at full resolution on the left, a grid of the
##                  player's unlocked cards to pick a new picture from on the right.
##   Stats        — the player's saved progress (doubloons, unlocked cards, Campaign wins).
##   Achievements — a scrolling list of achievement entries (icon + title + how to unlock it).
##   Gallery      — the concept-art gallery (ConceptArtGallery): a thumbnail grid over
##                  assets/concept_art/ with a full-size viewer. Read-only.
##   Jukebox      — the audio browser (JukeboxPanel): every registered music track and sound effect,
##                  auditionable, over a live visualiser. Read-only.
##   Settings     — Audio (the global mixer), Video (a disabled stub), About, Refresh, portable profile
##                  Export / Import (see shared/util/profile_archive.gd), and Delete Profile.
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

## The six tabs, left-to-right, paged with Q/E (wrapping at both ends). Index order is load-bearing:
## _build_page maps these positions to pages and ACHIEVEMENTS_TAB gates the progress readout.
const TABS: Array[String] = ["Profile", "Stats", "Achievements", "Gallery", "Jukebox", "Settings"]

## Horizontal travel of the slide when paging between tabs.
const TAB_SLIDE_OFFSET: float = 80.0
const TAB_SLIDE_DURATION: float = 0.18

## Gold used for the active tab label and the "Under Development" stub captions.
const HIGHLIGHT_GOLD: Color = Color("#FFD24A")

## Grid columns, cell size and cell gap for the profile-picture picker (twice the old picker's 80px).
const PICKER_COLUMNS: int = 5
const PICKER_CELL: int = 160
const PICKER_GAP: int = 10

## Zoom range the picture's framing control offers, matching the Card Editor's crop slider so the
## two speak the same numbers. 1.0 is the largest square that fits the source (the standard crop's
## baseline); 3.0 is a tight portrait crop.
const FRAMING_ZOOM_MIN: float = 1.0
const FRAMING_ZOOM_MAX: float = 3.0
const FRAMING_ZOOM_STEP: float = 0.05

## Height reserved for the framing block's source-art preview. The art fits inside this box at its
## own aspect (AspectRatioContainer, STRETCH_FIT), so the block stays a fixed slice of the left
## column and the square preview above it keeps the rest.
const FRAMING_SOURCE_HEIGHT: int = 170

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

## The full-resolution preview of the current profile picture on the Profile tab. Shows the same
## square crop the avatar renders — the picture's standard framing, or the player's override.
var _profile_pic_preview: TextureRect = null

## The Picture sub-page's two virtualised pickers: the player's unlocked cards, then the achievement
## photos. Both scroll inside _picker_scroll and build only the cells on screen — the picker used to
## build a cell (and load the art) for all 258 art-bearing cards on every open, which cost ~1 s of
## blocking loads and evicted the whole card-texture cache. See VirtualIconGrid.
var _picker_scroll: ScrollContainer = null
var _card_picker_grid: VirtualIconGrid = null
var _achievement_picker_grid: VirtualIconGrid = null

## Crop-framing controls under the picture preview: the ORIGINAL (uncropped) source art with a
## draggable focal overlay, a zoom slider, and a reset back to the picture's standard framing. The
## preview opens on the standard crop; these override it, per profile (ProfileMgr owns the state).
##
## The source art is loaded in full here precisely BECAUSE the rest of the UI shows a crop of it:
## re-framing means choosing a different window onto the whole image, so the whole image has to be
## on screen to choose from. It is one texture, fetched asynchronously, for the one selected picture.
var _framing_panel: PanelContainer = null
var _framing_source_frame: AspectRatioContainer = null
var _framing_source_rect: TextureRect = null
var _framing_overlay: FocusFramingOverlay = null
var _framing_zoom_slider: HSlider = null
var _framing_zoom_value: Label = null
var _framing_reset_button: Button = null
## The picture id the framing controls are currently seeded for, so a framing change (which re-emits
## profile_picture_changed for the SAME picture) refreshes the preview without yanking the slider
## out from under the drag that caused it.
var _framing_pic_id: StringName = &""
## Guards the controls from echoing a programmatic re-seed back into ProfileMgr as a player edit.
var _syncing_framing: bool = false

## The grid of selectable banner buttons on the Profile tab (a FlowContainer so the fixed-ratio
## banner buttons wrap onto further rows). Rebuilt on banner_changed so the selected banner's
## highlight tracks the active choice and newly unlocked banners appear.
var _banner_row: FlowContainer = null

## Colors sub-page widgets. The checkbox toggles the custom-color override; the two ColorPickerButtons
## (each with a built-in hex field in its popup) pick the player's Primary (fill) and Alt (accent)
## board colors; the hex labels mirror the current pick; the preview is a REAL GameBoardController
## rendered in a SubViewport (see _build_match_preview); the status label says whether the override
## is live. _syncing_colors guards the controls from echoing ProfileMgr.board_colors_changed back
## into ProfileMgr while we sync them.
var _color_enable_check: CheckBox = null
var _primary_picker: ColorPickerButton = null
var _alt_picker: ColorPickerButton = null
var _primary_hex_label: Label = null
var _alt_hex_label: Label = null
var _color_status_label: Label = null
var _syncing_colors: bool = false

## The mini-match preview: the real match board component fed a synthetic display-only board
## state (the board_test.gd recipe — no TCGMatchManager engine runs). It renders inside a
## SubViewport at PREVIEW_RES and is shown downscaled through a TextureRect, because the board's
## slot-size floor (CardSlot.MIN_SLOT_PX × the 9-column back row) makes it uncollapsible below
## ~470 px — the theme editor's proven preview pattern.
var _preview_board: GameBoardController = null
var _preview_state: TCGBoardState = null
var _preview_viewport: SubViewport = null

## Design resolution the preview board renders at before being scaled to fit its pane.
const PREVIEW_RES: Vector2i = Vector2i(1280, 720)

## Guilds the preview board's two sides play: the player side wears these colors only while the
## custom override is OFF (deck-derived), which is exactly what the status label explains.
const PREVIEW_PLAYER_GUILD := Constants.GuildFaction.IMPERIAL_LEGION
const PREVIEW_OPP_GUILD := Constants.GuildFaction.SHADOW_LEGION

## Esc-to-back confirmation, driven manually from _unhandled_input (see its attach call).
var _back_prompt: BackPrompt = null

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

## The Settings tab's profile Export / Import file pickers. Built lazily on first use and kept
## (rather than rebuilt per press) so the dialog isn't collected mid-pick and reopens where the
## player last browsed to.
var _export_dialog: FileDialog = null
var _import_dialog: FileDialog = null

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
	# Esc / pad-B backs out behind a double-tap confirmation. Driven manually (not self-handled) so
	# _unhandled_input above can still offer the press to the active tab first.
	_back_prompt = BackPrompt.attach(self, "Leave your profile?",
		"Press Esc again to return to the menu.",
		func() -> void: back_requested.emit())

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
		# Consume first: confirming the prompt below can free this screen, after which
		# get_viewport() is null.
		get_viewport().set_input_as_handled()
		# Give the active tab first refusal: the Gallery tab's full-size viewer swallows this Esc so
		# it closes before the profile screen does. Every other tab declines and Esc backs out —
		# through the same double-tap prompt every other menu uses.
		if not _active_page_handles_back():
			_back_prompt.request()

## Offers Esc to the active tab page, for pages that open something of their own (today only the
## Gallery tab's image viewer). True means the page consumed it and this screen stays put.
func _active_page_handles_back() -> bool:
	if _active_tab < 0 or _active_tab >= _tab_pages.size():
		return false
	var page: Control = _tab_pages[_active_tab]
	return is_instance_valid(page) and page.has_method("handle_back") and page.handle_back()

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

## Builds the tab header: a centred row of the tab labels framed by "◄ Q" / "E ►"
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
			return ProfileStatsPanel.new()
		2:
			return ProfileAchievementsPanel.new()
		3:
			return ConceptArtGallery.new()
		4:
			return JukeboxPanel.new()
		5:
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
	preview_caption.text = "Live match preview"
	preview_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	preview_caption.add_theme_font_size_override("font_size", 20)
	preview_caption.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	right.add_child(preview_caption)

	right.add_child(_build_match_preview())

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

## Builds the mini-match preview pane: the REAL GameBoardController fed a synthetic display-only
## TCGBoardState, rendered inside a SubViewport at PREVIEW_RES and shown downscaled through a
## TextureRect that keeps its aspect. Because it is the actual match component, every color it
## paints — slots, support squares, identity square — is exactly what a live match shows, with no
## hand-maintained style copies to drift.
func _build_match_preview() -> Control:
	_preview_viewport = SubViewport.new()
	_preview_viewport.size = PREVIEW_RES
	_preview_viewport.transparent_bg = false
	# Re-renders only while the preview texture is actually on screen (this sub-tab visible).
	_preview_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	_preview_viewport.gui_disable_input = true

	# The board's in-match backdrop, so the downscaled shot reads as a real match.
	var board_bg: PanelContainer = PanelContainer.new()
	board_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg_style: StyleBoxFlat = StyleBoxFlat.new()
	bg_style.bg_color = GameBoardController.BOARD_BG
	bg_style.set_content_margin_all(12)
	board_bg.add_theme_stylebox_override("panel", bg_style)
	_preview_viewport.add_child(board_bg)

	_preview_board = GameBoardController.new()
	board_bg.add_child(_preview_board)
	_preview_state = _make_preview_board_state()

	var display: TextureRect = TextureRect.new()
	display.texture = _preview_viewport.get_texture()
	display.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	display.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	display.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	display.size_flags_vertical = Control.SIZE_EXPAND_FILL
	display.custom_minimum_size = Vector2(0, 280)
	# The SubViewport just needs to live in the tree; parenting it under its display keeps the
	# whole preview one subtree.
	display.add_child(_preview_viewport)
	return display

## Builds the small display-only board state the preview shows (the board_test.gd recipe — no
## engine). A few real minions per side plus a portal Icon each, some deck/hand/graveyard counts
## so the support squares have numbers, and a bit of HP damage so the identity squares read live.
func _make_preview_board_state() -> TCGBoardState:
	var state: TCGBoardState = TCGBoardState.new()

	var player_cards: Array[CardDefinition] = _preview_cards_for_guild(PREVIEW_PLAYER_GUILD)
	var opp_cards: Array[CardDefinition] = _preview_cards_for_guild(PREVIEW_OPP_GUILD)

	var slot: int = 0
	for def: CardDefinition in player_cards:
		var c: TCGCardInstance = TCGCardInstance.create_from_definition(def, true)
		c.creature_state = Constants.CreatureState.AWAKE
		c.turns_until_active = 0
		state.place_creature(c, Constants.BoardRow.FRONT, slot, true)
		slot += 2
	slot = 1
	for def: CardDefinition in opp_cards:
		var c: TCGCardInstance = TCGCardInstance.create_from_definition(def, false)
		c.creature_state = Constants.CreatureState.AWAKE
		c.turns_until_active = 0
		state.place_creature(c, Constants.BoardRow.FRONT, slot, false)
		slot += 2

	var player_icon: CardDefinition = _preview_icon_for_guild(PREVIEW_PLAYER_GUILD)
	if player_icon != null:
		var c: TCGCardInstance = TCGCardInstance.create_from_definition(player_icon, true)
		c.creature_state = Constants.CreatureState.PORTAL
		c.turns_until_active = 2
		state.place_creature(c, Constants.BoardRow.BACK, 0, true)
	var opp_icon: CardDefinition = _preview_icon_for_guild(PREVIEW_OPP_GUILD)
	if opp_icon != null:
		var c: TCGCardInstance = TCGCardInstance.create_from_definition(opp_icon, false)
		c.creature_state = Constants.CreatureState.PORTAL
		c.turns_until_active = 2
		state.place_creature(c, Constants.BoardRow.BACK, 1, false)

	# Deck / hand / graveyard counts so the support squares carry live numbers.
	for def: CardDefinition in player_cards:
		for _i: int in 4:
			state.player_deck.append(TCGCardInstance.create_from_definition(def, true))
		state.player_hand.append(TCGCardInstance.create_from_definition(def, true))
	for def: CardDefinition in opp_cards:
		for _i: int in 4:
			state.opponent_deck.append(TCGCardInstance.create_from_definition(def, false))
		state.opponent_hand.append(TCGCardInstance.create_from_definition(def, false))
	if not player_cards.is_empty():
		var dead: TCGCardInstance = TCGCardInstance.create_from_definition(player_cards[0], true)
		dead.current_hp = 0
		state.player_graveyard.append(dead)

	# Some HP damage so the identity squares show mid-match bars rather than pristine ones.
	state.player_hp = int(Constants.PLAYER_MAX_HP * 0.75)
	state.opponent_hp = int(Constants.PLAYER_MAX_HP * 0.5)
	return state

## Up to three S25 minions of `guild`, for the preview's front-row slots.
func _preview_cards_for_guild(guild: Constants.GuildFaction) -> Array[CardDefinition]:
	var out: Array[CardDefinition] = []
	for def: CardDefinition in CardDatabase.get_all_cards():
		if def.faction == guild and def.card_class == Constants.CardClass.MINION \
				and def.season == Constants.Season.S25:
			out.append(def)
			if out.size() >= 3:
				break
	return out

## The first S25 Icon of `guild`, for the preview's back-row portal slot (null if none).
func _preview_icon_for_guild(guild: Constants.GuildFaction) -> CardDefinition:
	for def: CardDefinition in CardDatabase.get_all_cards():
		if def.faction == guild and def.card_class == Constants.CardClass.ICON \
				and def.season == Constants.Season.S25:
			return def
	return null

## Re-runs the preview board's setup so it re-reads the just-saved custom colors from ProfileMgr —
## the same read path a real match takes at battle start — and repaints every slot, support square
## and identity square. The color arguments are unused: the board reads persisted state directly,
## which is what makes the preview honest.
func _rebuild_color_preview(_primary: Color, _alt: Color) -> void:
	if _preview_board == null or not is_instance_valid(_preview_board):
		return
	if not _preview_board.is_node_ready():
		# The build-time refresh runs before the subpage is added to the tree, i.e. before the
		# board's _ready has built its rows — apply once it enters the tree instead.
		_preview_board.ready.connect(
			func() -> void: _preview_board.setup(_preview_state, PREVIEW_PLAYER_GUILD, PREVIEW_OPP_GUILD),
			CONNECT_ONE_SHOT)
		return
	_preview_board.setup(_preview_state, PREVIEW_PLAYER_GUILD, PREVIEW_OPP_GUILD)

## Picture sub-page: the current profile picture and its crop-framing controls (left) beside the
## pickers to choose a new one from (right) — the player's unlocked cards, then the achievement
## photos they have earned, every cell shown as the same square crop the avatar renders.
##
## Both pickers are VIRTUALISED (VirtualIconGrid): the grids hold ~30 recycled tiles between them
## rather than one per entry, and each tile's art is fetched through CardDatabase's threaded loader
## when it scrolls in and released when it scrolls out. Building a cell per entry meant a
## synchronous image load per owned card — measured at ~1.05 s on a fully unlocked profile, paid
## again on every open because the walk was three times the size of the texture cache and evicted
## its own head (and everything else the game had warm) as it went.
func _build_picture_subpage() -> Control:
	var hbox: HBoxContainer = HBoxContainer.new()
	hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hbox.add_theme_constant_override("separation", 24)

	# Left: the picture as it will actually appear, over the controls that re-frame it.
	var left: VBoxContainer = VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.0
	left.add_theme_constant_override("separation", 12)
	hbox.add_child(left)

	var frame: PanelContainer = PanelContainer.new()
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.add_theme_stylebox_override("panel", _picture_frame_style())
	left.add_child(frame)

	_profile_pic_preview = TextureRect.new()
	_profile_pic_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_profile_pic_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_profile_pic_preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_profile_pic_preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.add_child(_profile_pic_preview)

	left.add_child(_build_framing_controls())

	# Right: the pickers.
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

	_picker_scroll = ScrollContainer.new()
	_picker_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_picker_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(_picker_scroll)

	# Both picker sections (cards, then achievement photos) stack inside the one scroll, so a single
	# scrollbar runs the whole picker and each grid works out its own visible window from where the
	# viewport currently sits over it.
	var picker_col: VBoxContainer = VBoxContainer.new()
	picker_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picker_col.add_theme_constant_override("separation", 12)
	_picker_scroll.add_child(picker_col)

	_build_card_picker_section(picker_col)
	_build_achievement_picker_section(picker_col)

	_refresh_pic_preview()
	_seed_framing_controls()
	return hbox

## The bordered chrome shared by the picture preview and the framing block.
func _picture_frame_style() -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.08, 0.12)
	style.border_color = Color(0.4, 0.4, 0.5, 0.9)
	style.set_border_width_all(3)
	style.set_corner_radius_all(8)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	return style

## The card picker: one cell per owned card that HAS art, framed by that card's authored focus.
##
## Which cards have art is settled by CardDatabase.has_card_art() — a path probe, not a load — so
## building the list touches no images at all. The cells that end up on screen ask for their art
## individually as they bind.
func _build_card_picker_section(picker_col: VBoxContainer) -> void:
	var items: Array[Dictionary] = []
	for card: CardDefinition in CardDatabase.get_all_cards():
		if not CardCollectionMgr.has_card(card.id):
			continue
		if not CardDatabase.has_card_art(card.id):
			continue
		items.append({
			"pic_id": card.id,
			"focus": card.art_focus,
			"tooltip": card.card_name,
		})

	if items.is_empty():
		var empty: Label = Label.new()
		empty.text = "You haven't unlocked any cards with art yet."
		empty.add_theme_font_size_override("font_size", 20)
		empty.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
		picker_col.add_child(empty)
		return

	_card_picker_grid = _make_picker_grid(_provide_card_art)
	picker_col.add_child(_card_picker_grid)
	_card_picker_grid.attach_to_scroll(_picker_scroll)
	_card_picker_grid.set_items(items)

## Appends the achievement-photo picker to the picker column: a subheading over a grid of every
## achievement that has a bespoke photo. Earned photos are selectable as the profile picture;
## locked ones read dimmed behind a padlock (and unlock as the achievement is earned). No-op when no
## achievement carries a photo.
func _build_achievement_picker_section(picker_col: VBoxContainer) -> void:
	# Re-evaluate so anything earned this session is offered immediately.
	_achievements().check_all()
	var items: Array[Dictionary] = []
	for entry: Dictionary in _achievements().get_roster():
		var id: StringName = entry["id"]
		# has_icon() probes for the file; the photo itself is loaded per visible tile.
		if not _achievements().has_icon(id):
			continue
		var unlocked: bool = _achievements().is_unlocked(id)
		items.append({
			"achievement_id": id,
			"pic_id": _profile().achievement_picture_id(id) if unlocked else &"",
			"tooltip": str(entry["title"]) if unlocked else "Locked — %s" % str(entry["description"]),
			"disabled": not unlocked,
			"dim": not unlocked,
			"lock": not unlocked,
		})
	if items.is_empty():
		return

	var heading: Label = Label.new()
	heading.text = "Achievements"
	heading.add_theme_font_size_override("font_size", 22)
	heading.add_theme_color_override("font_color", HIGHLIGHT_GOLD)
	picker_col.add_child(heading)

	_achievement_picker_grid = _make_picker_grid(_provide_achievement_art)
	picker_col.add_child(_achievement_picker_grid)
	_achievement_picker_grid.attach_to_scroll(_picker_scroll)
	_achievement_picker_grid.set_items(items)

## A picker grid wired to this screen's cell geometry and selection handler. Both sections share the
## geometry so the two grids read as one continuous picker.
func _make_picker_grid(provider: Callable) -> VirtualIconGrid:
	var grid: VirtualIconGrid = VirtualIconGrid.new()
	grid.cell_size = PICKER_CELL
	grid.columns = PICKER_COLUMNS
	grid.gap = PICKER_GAP
	grid.art_provider = provider
	grid.item_pressed.connect(_on_picker_item_pressed)
	return grid

## Card-cell art: the card's own square crop, loaded off the main thread. Cells show the authored
## focus-point crop (identity = centred square when art_focus is null) rather than the full
## landscape art, so a cell previews exactly what picking it produces.
func _provide_card_art(item: Dictionary, apply: Callable) -> void:
	var focus: ArtFocus = item.get("focus") as ArtFocus
	CardDatabase.get_card_texture_async(item["pic_id"], func(texture: Texture2D) -> void:
		apply.call(null if texture == null else ArtFocus.make_atlas(texture, focus)))

## Achievement-cell art. Badges are small lossless PNGs held in the engine's own resource cache, so
## they resolve inline; they still pass through make_atlas with the identity crop, which is how the
## avatar frames them, so a non-square badge previews as the square the profile will actually wear.
func _provide_achievement_art(item: Dictionary, apply: Callable) -> void:
	var texture: Texture2D = _achievements().get_icon_texture(item["achievement_id"])
	apply.call(null if texture == null else ArtFocus.make_atlas(texture, null))

## A picked cell becomes the profile picture. Locked achievement cells are disabled and never get
## here, so a bound-but-unearned photo can't be selected by a stray click during recycling.
func _on_picker_item_pressed(item: Dictionary) -> void:
	var pic_id: StringName = item.get("pic_id", &"")
	if pic_id != &"":
		_profile().set_profile_picture(pic_id)

# ---------------------------------------------------------------------------
# Profile tab — crop framing for the chosen picture
# ---------------------------------------------------------------------------

## Builds the framing block under the picture preview: the whole source image with a draggable focal
## overlay, a zoom slider, and a reset.
##
## The picture opens on its STANDARD framing — a card's authored art_focus, the centred square for
## an achievement photo — which is what every other screen draws it with. These controls let the
## player override that for their own profile; the override is stored per profile by ProfileMgr and
## followed everywhere the avatar appears (the top bar, the match identity squares).
##
## Reuses the Card Editor's FocusFramingOverlay and its 1.0–3.0 zoom range, so "focal zoom" means
## the same thing and reads the same way in both places.
func _build_framing_controls() -> Control:
	_framing_panel = PanelContainer.new()
	_framing_panel.add_theme_stylebox_override("panel", _picture_frame_style())
	_framing_panel.visible = false

	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	_framing_panel.add_child(column)

	var heading: Label = Label.new()
	heading.text = "Crop Framing"
	heading.add_theme_font_size_override("font_size", 22)
	heading.add_theme_color_override("font_color", HIGHLIGHT_GOLD)
	column.add_child(heading)

	var hint: Label = Label.new()
	hint.text = "Drag the picture to move the focal point, then zoom in."
	hint.add_theme_font_size_override("font_size", 16)
	hint.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	column.add_child(hint)

	# The full source art, fitted to a fixed-height box at its own aspect. The overlay draws the crop
	# box the avatar samples over the top of it, so what is dimmed is what gets cut off.
	_framing_source_frame = AspectRatioContainer.new()
	_framing_source_frame.ratio = 1.0  # replaced with the source's aspect once the art lands
	_framing_source_frame.stretch_mode = AspectRatioContainer.STRETCH_FIT
	_framing_source_frame.custom_minimum_size = Vector2(0, FRAMING_SOURCE_HEIGHT)
	_framing_source_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_child(_framing_source_frame)

	_framing_source_rect = TextureRect.new()
	_framing_source_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_framing_source_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_framing_source_rect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_framing_source_rect.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_framing_source_frame.add_child(_framing_source_rect)

	_framing_overlay = FocusFramingOverlay.new()
	_framing_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_framing_overlay.focus_changed.connect(_on_framing_point_changed)
	_framing_source_rect.add_child(_framing_overlay)

	var zoom_row: HBoxContainer = HBoxContainer.new()
	zoom_row.add_theme_constant_override("separation", 10)
	column.add_child(zoom_row)

	var zoom_label: Label = Label.new()
	zoom_label.text = "Zoom"
	zoom_label.add_theme_font_size_override("font_size", 18)
	zoom_label.add_theme_color_override("font_color", Color.WHITE)
	zoom_row.add_child(zoom_label)

	_framing_zoom_slider = HSlider.new()
	_framing_zoom_slider.min_value = FRAMING_ZOOM_MIN
	_framing_zoom_slider.max_value = FRAMING_ZOOM_MAX
	_framing_zoom_slider.step = FRAMING_ZOOM_STEP
	_framing_zoom_slider.value = FRAMING_ZOOM_MIN
	_framing_zoom_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_framing_zoom_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_framing_zoom_slider.value_changed.connect(_on_framing_zoom_changed)
	zoom_row.add_child(_framing_zoom_slider)

	_framing_zoom_value = Label.new()
	_framing_zoom_value.text = "1.00"
	_framing_zoom_value.custom_minimum_size = Vector2(52, 0)
	_framing_zoom_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_framing_zoom_value.add_theme_font_size_override("font_size", 18)
	_framing_zoom_value.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	zoom_row.add_child(_framing_zoom_value)

	# Reset is disabled while the picture still wears its standard framing, so the button doubles as
	# the readout for "have I changed anything".
	_framing_reset_button = Button.new()
	_framing_reset_button.text = "Reset to standard framing"
	MenuStyle.style_menu_button(_framing_reset_button, 18, 260, 44)
	_framing_reset_button.pressed.connect(_on_framing_reset)
	column.add_child(_framing_reset_button)

	return _framing_panel

## Points the framing controls at the current picture and seeds them from its EFFECTIVE framing (the
## player's override if they have one, else the standard crop). The source art is fetched
## asynchronously — it is the one full-resolution image this screen needs, and it is needed because
## re-framing is choosing a window onto the whole picture.
func _seed_framing_controls() -> void:
	if _framing_panel == null:
		return
	var pic_id: StringName = _profile().get_profile_picture()
	_framing_pic_id = pic_id
	if pic_id == &"":
		_framing_panel.visible = false
		return
	_profile().get_picture_source_texture_async(pic_id, func(source: Texture2D) -> void:
		# The screen may have been closed, or another picture picked, while this loaded.
		if not is_instance_valid(_framing_panel) or _framing_pic_id != pic_id:
			return
		_framing_panel.visible = source != null
		if source == null:
			return
		var sw: float = float(source.get_width())
		var sh: float = float(source.get_height())
		_framing_source_frame.ratio = (sw / sh) if sh > 0.0 else 1.0
		_framing_source_rect.texture = source
		_sync_framing_widgets(Vector2(sw, sh)))

## Pushes the current framing into the slider and the overlay without letting either report the
## change back as a player edit.
func _sync_framing_widgets(source_size: Vector2) -> void:
	var focus: ArtFocus = ArtFocus.copy_of(_profile().get_picture_focus(_framing_pic_id))
	_syncing_framing = true
	_framing_zoom_slider.set_value_no_signal(clampf(focus.zoom, FRAMING_ZOOM_MIN, FRAMING_ZOOM_MAX))
	_framing_zoom_value.text = "%.2f" % focus.zoom
	_framing_overlay.set_framing(source_size, focus.focal_point, focus.zoom)
	_syncing_framing = false
	_framing_reset_button.disabled = not _profile().has_picture_focus_override()

## The framing the controls are currently editing, as a detached copy safe to mutate.
func _staged_framing() -> ArtFocus:
	return ArtFocus.copy_of(_profile().get_picture_focus(_framing_pic_id))

func _on_framing_zoom_changed(value: float) -> void:
	if _syncing_framing:
		return
	var focus: ArtFocus = _staged_framing()
	focus.zoom = value
	_framing_zoom_value.text = "%.2f" % value
	_framing_overlay.set_framing(_framing_overlay.source_size, focus.focal_point, value)
	_profile().set_picture_focus_override(focus)
	_framing_reset_button.disabled = not _profile().has_picture_focus_override()

func _on_framing_point_changed(focal_point: Vector2) -> void:
	if _syncing_framing:
		return
	var focus: ArtFocus = _staged_framing()
	focus.focal_point = focal_point
	_profile().set_picture_focus_override(focus)
	_framing_reset_button.disabled = not _profile().has_picture_focus_override()

## Drops the override and puts the controls back on the picture's standard framing. The overlay and
## slider are re-seeded here rather than from the picture-changed signal, which deliberately does not
## re-seed for the picture already being framed (see _on_picture_changed).
func _on_framing_reset() -> void:
	_profile().clear_picture_focus_override()
	_sync_framing_widgets(_framing_overlay.source_size)

## Points the preview at the current profile picture's square crop (blank when none is set), so the
## large preview matches the crop the picker cells and the rest of the game render. Loaded through
## ProfileMgr's threaded getter so opening the tab never blocks on the image.
func _refresh_pic_preview() -> void:
	if _profile_pic_preview == null:
		return
	var pic_id: StringName = _profile().get_profile_picture()
	if pic_id == &"":
		_profile_pic_preview.texture = null
		return
	# Resolve through ProfileMgr so both card pictures and achievement-photo pictures render.
	_profile().get_picture_source_texture_async(pic_id, func(source: Texture2D) -> void:
		if not is_instance_valid(_profile_pic_preview):
			return
		# A newer pick may have landed first; don't paint a stale picture over it.
		if _profile().get_profile_picture() != pic_id:
			return
		_profile_pic_preview.texture = null if source == null \
			else ArtFocus.make_atlas(source, _profile().get_picture_focus(pic_id)))

## The picture — or its framing — changed. The preview always repaints; the framing controls are
## only re-seeded when a DIFFERENT picture was picked, because a framing change re-emits this signal
## for the same picture and re-seeding mid-drag would fight the control the player is holding.
func _on_picture_changed(card_id: StringName) -> void:
	_refresh_pic_preview()
	if card_id != _framing_pic_id:
		_seed_framing_controls()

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

	# Audio: opens the shared mixer (master / music / sound effects). The levels are global, not
	# per-profile — deleting or importing a profile leaves them alone.
	var audio_btn: Button = _make_setting_button("AUDIO")
	audio_btn.pressed.connect(_open_audio_settings)
	column.add_child(audio_btn)

	# Video: still a greyed-out stub with a gold "Under Development" caption.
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

	# Export / Import Profile: write the whole profile to a portable file the player picks a path
	# for, and restore one from the same file — the move-my-save-to-another-device pair. Both sit
	# between Refresh and Delete: they are profile-data actions like Refresh, but Import overwrites,
	# so they belong on the destructive side of it and above the irreversible Delete.
	var export_btn: Button = _make_setting_button("EXPORT PROFILE")
	export_btn.pressed.connect(_on_export_profile.bind(export_btn))
	column.add_child(export_btn)

	var import_btn: Button = _make_setting_button("IMPORT PROFILE")
	import_btn.pressed.connect(_on_import_profile.bind(import_btn))
	column.add_child(import_btn)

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

## Opens the global audio mixer as a modal over this screen. It frees itself on Close/Esc.
func _open_audio_settings() -> void:
	AudioSettingsPopup.open_over(self)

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
	_flash_button(button, "PROFILE RELOADED" if ok else "NO PROFILE TO RELOAD", "REFRESH PROFILE", 1.2)

## Briefly replaces a Settings button's label with a status line, then restores it. The button is
## disabled for the beat so the action cannot be re-fired while its result is still on screen.
## The player may back out mid-beat, so the button is re-checked before it is touched again.
func _flash_button(button: Button, message: String, restore_text: String, seconds: float = 2.4) -> void:
	if not is_instance_valid(button):
		return
	button.text = message
	button.disabled = true
	await get_tree().create_timer(seconds).timeout
	if is_instance_valid(button):
		button.text = restore_text
		button.disabled = false

# ---------------------------------------------------------------------------
# Export / Import Profile — portable save transfer (shared/util/profile_archive.gd)
# ---------------------------------------------------------------------------

## EXPORT PROFILE: asks for a destination on the real filesystem, then writes the whole active
## profile there as one portable file.
func _on_export_profile(button: Button) -> void:
	if not _profile().has_profile():
		_flash_button(button, "NO PROFILE TO EXPORT", "EXPORT PROFILE")
		return
	if _export_dialog == null:
		_export_dialog = _make_file_dialog(FileDialog.FILE_MODE_SAVE_FILE, "Export Profile")
	_export_dialog.current_file = ProfileArchive.default_filename(_profile().get_username())
	_reconnect(_export_dialog.file_selected, _on_export_path_chosen.bind(button))
	_export_dialog.popup_centered()


func _on_export_path_chosen(path: String, button: Button) -> void:
	var result: Dictionary = ProfileArchive.export_archive(path)
	if not bool(result.get("ok", false)):
		push_warning("Profile export failed: %s" % result.get("message", ""))
	_flash_button(button, str(result.get("message", "")).to_upper(), "EXPORT PROFILE")


## IMPORT PROFILE: picks an exported file, reads its manifest, and — only after the player confirms
## what it is about to overwrite — restores it and switches to it.
func _on_import_profile(button: Button) -> void:
	if _import_dialog == null:
		_import_dialog = _make_file_dialog(FileDialog.FILE_MODE_OPEN_FILE, "Import Profile")
	_reconnect(_import_dialog.file_selected, _on_import_path_chosen.bind(button))
	_import_dialog.popup_centered()


func _on_import_path_chosen(path: String, button: Button) -> void:
	# Validate BEFORE prompting, so a wrong file is reported as such rather than asked about.
	var manifest: Dictionary = ProfileArchive.read_manifest(path)
	if not bool(manifest.get("ok", false)):
		_flash_button(button, str(manifest.get("message", "")).to_upper(), "IMPORT PROFILE")
		return

	var username: String = str(manifest["username"])
	# Restoring lands the profile under ITS OWN username, so what gets overwritten is the local
	# profile of that name — which may or may not be the one currently open. Say which it is.
	var overwrites: bool = DirAccess.dir_exists_absolute(_profile().profile_dir_for(username))
	var body: String = "Restore the profile '%s'?" % username
	if str(manifest.get("exported_at", "")) != "":
		body += "\nSaved %s (build %s)." % [manifest["exported_at"], manifest.get("build_version", "unknown")]
	body += "\n\n"
	if overwrites:
		body += ("This REPLACES your local profile '%s' — its cards, decks, doubloons and progress "
			+ "are overwritten and cannot be recovered.") % username
	else:
		body += "This adds '%s' to this device." % username
	body += "\n\nThe game will switch to it."

	var dialog := StyledConfirmDialog.new()
	dialog.setup("Import Profile", body, "Restore" if overwrites else "Import", "Cancel")
	add_child(dialog)
	dialog.confirmed.connect(_do_import.bind(path, button))
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup()


func _do_import(path: String, button: Button) -> void:
	var result: Dictionary = ProfileArchive.import_archive(path)
	if bool(result.get("ok", false)):
		# The restored files are already loaded into every manager; rebuild the data-bearing tabs so
		# the picture picker and Stats show the restored profile rather than the replaced one.
		_rebuild_data_tabs()
	else:
		push_warning("Profile import failed: %s" % result.get("message", ""))
	_flash_button(button, str(result.get("message", "")).to_upper(), "IMPORT PROFILE")


## A filesystem file picker in the given mode, filtered to profile archives.
func _make_file_dialog(mode: FileDialog.FileMode, title: String) -> FileDialog:
	var dialog := FileDialog.new()
	dialog.file_mode = mode
	# ACCESS_FILESYSTEM, not ACCESS_USERDATA: the whole point is putting the backup somewhere the
	# player can reach it from another device (a USB stick, a synced folder).
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.filters = PackedStringArray([ProfileArchive.FILE_FILTER])
	dialog.title = title
	dialog.size = Vector2i(720, 520)
	add_child(dialog)
	return dialog


## Rebinds a one-shot dialog signal, dropping any handler left from a previous press (each press
## binds a fresh button reference, so stale connections would fire against a freed button).
func _reconnect(sig: Signal, callable: Callable) -> void:
	for c: Dictionary in sig.get_connections():
		sig.disconnect(c["callable"])
	sig.connect(callable)

## Rebuilds the data-driven tab pages (Profile picker + Stats) in place so Refresh Profile reflects
## the freshly reloaded collection / doubloons at once. The Achievements tab refreshes via its own
## progress readout, the Gallery tab reads a folder rather than profile data, and the Settings tab
## holds no saved data, so none of the three is rebuilt — which also keeps the Refresh button (on
## the Settings page) alive across the rebuild.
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
	MenuStyle.style_exit_button(back_btn)
	back_btn.pressed.connect(func() -> void: back_requested.emit())
	return back_btn
