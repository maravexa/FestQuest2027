## PlayerProfileController — the Player Profile screen, opened from the ProfileBar's profile
## row (username + picture). It is a wrap-around carousel (like the Campaign menu, but it
## scrolls endlessly with Q/E) carrying the same ProfileBar top bar and a Campaign-style Back
## button shared across all six tabs:
##
##   Profile      — a fast banner + player-board landing page whose regions open the picture,
##                  banner text, banner and board editors on demand.
##   Stats        — the player's saved progress (doubloons, unlocked cards, Campaign wins).
##   Achievements — a scrolling list of achievement entries (icon + title + how to unlock it).
##   Gallery      — the concept-art gallery (ConceptArtGallery): a thumbnail grid over
##                  assets/concept_art/ with a full-size viewer. Read-only.
##   Jukebox      — the audio browser (JukeboxPanel): every registered music track and sound effect,
##                  auditionable, over a live visualiser. Read-only.
##   Settings     — Audio (the global mixer), Video (global + current-game settings), About, and the Profile
##                  Manager sub-menu (ProfileManagerScreen): switch/create/export/import/refresh/
##                  delete across every profile saved on this device.
##
## Opened as a full-screen overlay by ProfileBar; Back (or deleting the last profile) emits
## back_requested and the host ProfileBar frees the overlay, returning to the previous screen.
class_name PlayerProfileController
extends PanelContainer

signal back_requested
signal tutorial_requested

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

func _decks() -> Node:
	return get_node("/root/DeckMgr")

## The six tabs, left-to-right, paged with Q/E (wrapping at both ends). Index order is load-bearing:
## _build_page maps these positions to pages.
const TABS: Array[String] = ["Profile", "Stats", "Achievements", "Gallery", "Jukebox", "Settings"]

## Horizontal travel of the slide when paging between tabs.
const TAB_SLIDE_OFFSET: float = 80.0
const TAB_SLIDE_DURATION: float = 0.18

## Gold used for active tab labels and highlighted headings.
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

## The mini-game layer whose ProfileBar opened this screen (a DevCheats.Game). The profile itself is
## global, but the Settings tab's About overlay names the layer you are on, so the identity has to
## travel this far. ProfileBar sets it at instantiation; the default keeps a directly-instanced
## profile screen reading as the card game, as it always did.
var game_context: int = DevCheats.Game.ICONS_MINIONS

## Index of the tab currently shown.
var _active_tab: int = 0

## The clip viewport that holds the tab pages and crops the slide-in.
var _tab_area: Control = null

## One page per entry in TABS, stacked in _tab_area; only the active page is visible.
var _tab_pages: Array[Control] = []
var _tab_page_built: Array[bool] = []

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
## The picture page's Preview / Crop tabs. The crop controls used to sit UNDER the preview, so the
## page showed the same picture twice and neither half had room; they are two views of one thing, so
## they share one frame and a pair of tabs. 0 = Preview, 1 = Crop.
var _picture_tab: int = 0
var _picture_tab_buttons: Array[Button] = []
## Whether the current picture has croppable source art. When false the Crop tab is disabled and
## the page falls back to Preview — a card portrait with no separate source cannot be re-framed.
var _crop_available: bool = false
## The preview half of the tabbed view (the framing panel is the other half).
var _picture_preview_frame: PanelContainer = null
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

## The unlocked and locked banner grids in the banner popup. Both stay three columns wide; their
## tiles derive their height from the width the popup gives each column so the authored banner
## ratio survives every supported window size.
var _banner_row: VBoxContainer = null
var _banner_grids: Array[GridContainer] = []

## Board sub-page widgets. The toggle button controls the custom-color override; the two square
## ColorPickerButtons pick the player's Primary (fill) and Alt (accent)
## board colors; the hex labels mirror the current pick; and the popup temporarily reuses the exact
## player-side preview from the landing page. _syncing_colors guards the controls from echoing
## ProfileMgr.board_colors_changed back into ProfileMgr while we sync them.
var _color_enable_check: Button = null
var _primary_picker: ColorPickerButton = null
var _alt_picker: ColorPickerButton = null
var _color_status_label: Label = null
var _primary_color_field: ProfileColorField = null
var _alt_color_field: ProfileColorField = null
var _syncing_colors: bool = false

## Banner Text editor controls. The live sample and the actual ProfileBar share
## ProfileBannerTextFormatter; ProfileMgr owns/persists the style dictionary.
var _banner_text_preview: Label = null
var _banner_text_preview_panel: PanelContainer = null
var _banner_font_select: OptionButton = null
var _banner_weight_select: OptionButton = null
var _banner_font_color_field: ProfileColorField = null
var _banner_border_toggle: Button = null
var _banner_border_color_field: ProfileColorField = null
var _banner_border_thickness: SpinBox = null
var _syncing_banner_text: bool = false

var _board_background_buttons: Dictionary = {}

## Esc-to-back confirmation, driven manually from _unhandled_input (see its attach call).

## The picture page's two views, left tab to right tab.
const PICTURE_TABS: Array[String] = ["Preview", "Crop"]

## The Profile landing page is intentionally only a shell: one banner, one asynchronously-loaded
## avatar and a lightweight player-side board diagram. Every catalogue/editor lives in this modal
## and is constructed only after the player asks for it, keeping first open independent of the
## number of unlocked pictures.
var _profile_popup: PanelContainer = null
var _landing_page: Control = null
var _landing_banner_frame: AspectRatioContainer = null
var _landing_banner_panel: PanelContainer = null
var _landing_picture_button: Button = null
var _landing_picture: TextureRect = null
var _landing_name_button: Button = null
var _landing_name_label: Label = null
var _compact_profile_actions: ScrollContainer
var _compact_profile_name: Label
var _landing_banner_button: Button = null
var _landing_board_frame: AspectRatioContainer = null
var _landing_board_button: Button = null
var _landing_board_background: BoardBackground = null
var _landing_board_image: TextureRect = null
var _landing_board_surfaces: Array[PanelContainer] = []
var _landing_front_surfaces: Array[PanelContainer] = []
var _landing_back_surfaces: Array[PanelContainer] = []
var _landing_identity: IdentitySquare = null
var _landing_deck: DeckSquare = null
var _landing_graveyard: GraveyardSquare = null
## True while the board editor temporarily owns the landing page's exact player-side preview.
## Reusing the node keeps the launcher and editor previews structurally identical.
var _board_preview_in_popup: bool = false

## Nine equal positions across two equal rows, matching one side of GameBoardController exactly.
const PLAYER_SIDE_BOARD_RATIO: float = 9.0 / 2.0
const LANDING_SECTION_GAP: float = 20.0

## Picture-popup filters. The virtual grid still owns only the visible textures; these filters
## operate on cheap dictionaries and replace its item list without loading art.
var _all_picture_items: Array[Dictionary] = []
var _picture_filter_search: LineEdit = null
var _picture_filter_season: OptionButton = null
var _picture_filter_faction: OptionButton = null
var _picture_filter_element: OptionButton = null
var _picture_filter_type: OptionButton = null
var _picture_filter_count: Label = null

func _ready() -> void:
	MenuStyle.apply_black_background(self)
	_build_ui()
	_tab_area.resized.connect(_layout_tab_pages)
	_layout_tab_pages.call_deferred()
	# profile_deleted only fires when the LAST profile is gone (deleting one while others remain
	# hands play to another and emits profile_switched instead), so this closes the screen exactly
	# when there is no profile left to show; the host ProfileBar then drops back to its first-run
	# prompt. Picking a new picture refreshes the full-res preview.
	_profile().profile_deleted.connect(func() -> void: back_requested.emit())
	_profile().profile_picture_changed.connect(_on_picture_changed)
	_profile().banner_changed.connect(_on_banner_changed)
	# Keep the Board controls + preview in sync if the colors change elsewhere (e.g. a profile reload).
	_profile().board_colors_changed.connect(_on_board_colors_changed)
	_profile().board_background_changed.connect(_on_board_background_changed)
	_profile().banner_text_style_changed.connect(_on_banner_text_style_changed)
	_decks().active_deck_changed.connect(_on_active_deck_changed)

## Pages the tabs left (Q) / right (E), wrapping around at both ends for endless scrolling.
## Esc backs out of the profile exactly like its Back button, consuming the event so it does not
## bubble up to the CyberGIRL and step back a level underneath this overlay.
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and is_instance_valid(_profile_popup):
		get_viewport().set_input_as_handled()
		_close_profile_popup()
	elif is_instance_valid(_profile_popup):
		return
	elif event.is_action_pressed("cybergirl_tab_left"):
		_change_tab(_wrap(_active_tab - 1), -1.0)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("cybergirl_tab_right"):
		_change_tab(_wrap(_active_tab + 1), 1.0)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_cancel"):
		# Consume first: backing out can free this screen, after which get_viewport() is null.
		get_viewport().set_input_as_handled()
		# Give the active tab first refusal: the Gallery tab's full-size viewer swallows this Esc so
		# it closes before the profile screen does. Every other tab declines and Esc leaves.
		if not _active_page_handles_back():
			back_requested.emit()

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
	margin.add_theme_constant_override("margin_top", int(ProfileBar.BAR_BOTTOM + 16))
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
		# Only the visible page is constructed during open. Gallery/Jukebox/Board previews and stats
		# are data-backed; build each on first visit so the lightweight profile landing appears now.
		var page: Control = _build_page(i) if i == _active_tab else Control.new()
		page.visible = (i == _active_tab)
		_tab_area.add_child(page)
		_tab_pages.append(page)
		_tab_page_built.append(i == _active_tab)

	# There is no bottom bar any more. It used to carry Back plus two tab-specific clusters, and
	# cost ~110 px of canvas height on the four tabs where Back was its only content. Back is the
	# top bar's red ✕, and profile customization moved behind the landing page's direct controls.
	# The achievement-progress readout briefly rode in the top bar's right
	# slot on the way through; it now lives where it belongs — right-anchored on the Achievements
	# tab's own filter row, inside ProfileAchievementsPanel.

	# Identical top bar, but its profile row must NOT reopen this screen on top of itself.
	var bar: ProfileBar = ProfileBar.new()
	bar.navigation_enabled = false
	bar.exit_action = func() -> void: back_requested.emit()
	# This screen's own root handler owns Esc (it offers the press to the active tab first —
	# the Gallery viewer closes before the profile does).
	bar.escape_enabled = false
	add_child(bar)

	_refresh_tab_buttons()

## Builds the tab header: a centred row of the tab labels framed by "◄ Q" / "E ►"
## paging hints. The hints are always shown because paging wraps around.
func _build_header() -> Control:
	var line: HBoxContainer = HBoxContainer.new()
	line.add_theme_constant_override("separation", 0)
	line.add_child(_make_hint("◄ Q", HORIZONTAL_ALIGNMENT_LEFT))

	# The six labels are wider than a phone. Keep their intrinsic tap widths and let only this
	# strip scroll; otherwise their combined minimum width widens every page beneath the header.
	var tab_scroll: ScrollContainer = ScrollContainer.new()
	tab_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	tab_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tab_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(tab_scroll)
	var group: HBoxContainer = HBoxContainer.new()
	group.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	group.alignment = BoxContainer.ALIGNMENT_CENTER
	group.add_theme_constant_override("separation", 16)
	for i: int in TABS.size():
		var btn: Button = _make_tab_button(i)
		_tab_buttons.append(btn)
		group.add_child(btn)
	tab_scroll.add_child(group)

	line.add_child(_make_hint("E ►", HORIZONTAL_ALIGNMENT_RIGHT))
	return line

## A fixed-width end slot holding a dim Q/E paging hint, aligned to its outer edge.
func _make_hint(text: String, align: HorizontalAlignment) -> Control:
	var slot: Control = Control.new()
	slot.custom_minimum_size = Vector2(48, 56)
	var hint: Label = Label.new()
	hint.text = text
	hint.set_anchors_preset(Control.PRESET_FULL_RECT)
	hint.horizontal_alignment = align
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", UITouch.font_px(20))
	hint.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	slot.add_child(hint)
	return slot

## A flat, clickable tab header. Clicking jumps to that tab (sliding from the side it sits on
## relative to the current tab). Active/inactive colours are applied in _refresh_tab_buttons.
func _make_tab_button(index: int) -> Button:
	var btn: Button = Button.new()
	btn.text = TABS[index]
	btn.flat = true
	btn.add_theme_font_size_override("font_size", 24)
	btn.add_theme_constant_override("outline_size", 3)
	btn.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	# Flat tab headers have only their glyphs as a hit area; on touch, floor the height so a
	# short word ("Stats") is as tappable as a long one (identity on desktop).
	btn.custom_minimum_size.y = maxf(56, UITouch.button_height(0))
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

## Builds the page for a tab index. Each page is a plain Control whose content fills it via
## anchors, so _layout_tab_pages can size/position it for the slide.
func _build_page(index: int) -> Control:
	match index:
		1:
			var stats_page: ProfileStatsPanel = ProfileStatsPanel.new()
			# Match History's WATCH REPLAY: the fullscreen playback overlay is hosted here, in the
			# same shape as the About / Help overlays below.
			stats_page.replay_requested.connect(_open_replay)
			return stats_page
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
	_ensure_tab_page(target)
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

func _ensure_tab_page(index: int) -> void:
	if _tab_page_built[index]:
		return
	var placeholder: Control = _tab_pages[index]
	var page: Control = _build_page(index)
	page.visible = false
	_tab_area.add_child(page)
	_tab_area.move_child(page, placeholder.get_index())
	_tab_pages[index] = page
	_tab_page_built[index] = true
	placeholder.queue_free()

# ---------------------------------------------------------------------------
# Profile tab — fast landing page + on-demand editors
# ---------------------------------------------------------------------------

## The landing page never enumerates cards, checks achievement art, or constructs a match board.
## Its three banner hit regions and board preview open those heavier editors on demand.
func _build_profile_page() -> Control:
	_landing_page = Control.new()
	_landing_page.clip_contents = true
	_landing_page.resized.connect(_layout_profile_landing)
	_landing_page.add_child(_build_profile_landing_banner())
	_landing_page.add_child(_build_profile_landing_board())
	_build_compact_profile_actions()
	_refresh_landing_banner()
	_refresh_landing_board()
	_layout_profile_landing.call_deferred()
	return _landing_page

func _build_profile_landing_banner() -> Control:
	_landing_banner_frame = AspectRatioContainer.new()
	_landing_banner_frame.ratio = BANNER_RATIO
	_landing_banner_frame.stretch_mode = AspectRatioContainer.STRETCH_FIT

	_landing_banner_panel = PanelContainer.new()
	_landing_banner_frame.add_child(_landing_banner_panel)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_landing_banner_panel.add_child(row)

	_landing_picture_button = Button.new()
	_landing_picture_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_landing_picture_button.size_flags_stretch_ratio = 1.0
	_landing_picture_button.tooltip_text = "Choose profile picture"
	_landing_picture_button.pressed.connect(func() -> void:
		_open_profile_popup("PROFILE PICTURE", _build_picture_subpage()))
	row.add_child(_landing_picture_button)
	_landing_picture = TextureRect.new()
	_landing_picture.set_anchors_preset(Control.PRESET_FULL_RECT)
	_landing_picture.offset_left = 8
	_landing_picture.offset_top = 8
	_landing_picture.offset_right = -8
	_landing_picture.offset_bottom = -8
	_landing_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_landing_picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_landing_picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_landing_picture_button.add_child(_landing_picture)

	_landing_name_button = Button.new()
	_landing_name_button.flat = true
	_landing_name_button.clip_text = true
	_landing_name_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_landing_name_button.size_flags_stretch_ratio = 2.8
	_landing_name_button.tooltip_text = "Customize banner text"
	_landing_name_button.pressed.connect(func() -> void:
		_open_profile_popup("BANNER TEXT", _build_banner_text_subpage()))
	_landing_name_button.mouse_entered.connect(func() -> void:
		if is_instance_valid(_landing_name_label):
			_landing_name_label.add_theme_color_override("font_color", HIGHLIGHT_GOLD))
	_landing_name_button.mouse_exited.connect(func() -> void:
		if is_instance_valid(_landing_name_label):
			_landing_name_label.add_theme_color_override("font_color",
				_profile().get_banner_text_style()["font_color"]))
	row.add_child(_landing_name_button)
	_landing_name_label = Label.new()
	_landing_name_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_landing_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_landing_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_landing_name_label.clip_text = true
	_landing_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_landing_name_button.add_child(_landing_name_label)

	_landing_banner_button = Button.new()
	_landing_banner_button.text = ""
	_landing_banner_button.flat = true
	_landing_banner_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_landing_banner_button.size_flags_stretch_ratio = 1.2
	_landing_banner_button.tooltip_text = "Choose profile banner"
	_landing_banner_button.pressed.connect(func() -> void:
		_open_profile_popup("PROFILE BANNER", _build_banner_section()))
	_landing_banner_button.mouse_entered.connect(func() -> void:
		_set_landing_banner_highlight(true))
	_landing_banner_button.mouse_exited.connect(func() -> void:
		_set_landing_banner_highlight(false))
	row.add_child(_landing_banner_button)
	_landing_banner_frame.resized.connect(_refresh_landing_name_size)
	return _landing_banner_frame

## A cheap but structurally faithful player-side board. It has the production two-row geometry:
## nine front slots above [Timer, GY, Icon, Icon, Player, Icon, Icon, Deck, Flash]. The identity,
## deck and graveyard are the real lightweight controls; only match state and card slots are omitted.
func _build_profile_landing_board() -> Control:
	_landing_board_surfaces.clear()
	_landing_front_surfaces.clear()
	_landing_back_surfaces.clear()
	_landing_board_frame = AspectRatioContainer.new()
	_landing_board_frame.ratio = PLAYER_SIDE_BOARD_RATIO
	_landing_board_frame.stretch_mode = AspectRatioContainer.STRETCH_FIT
	_landing_board_frame.resized.connect(_sync_popup_board_preview_height)

	_landing_board_button = Button.new()
	_landing_board_button.text = ""
	_landing_board_button.tooltip_text = "Customize board colors"
	_landing_board_button.pressed.connect(func() -> void:
		_open_profile_popup("BOARD COLORS", _build_deck_color_subpage()))
	_landing_board_frame.add_child(_landing_board_button)
	_landing_board_button.clip_contents = true

	_landing_board_background = BoardBackground.new()
	_landing_board_background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_landing_board_background.apply_cyber_theme()
	# BoardBackground normally sits behind a full match root. Here it is content inside a Button, so
	# lift it above the button's opaque rest style while keeping it below the image and board cells.
	_landing_board_background.ready.connect(
		func() -> void: _landing_board_background.z_index = 0, CONNECT_ONE_SHOT)
	_landing_board_button.add_child(_landing_board_background)

	_landing_board_image = TextureRect.new()
	_landing_board_image.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_landing_board_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_landing_board_image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_landing_board_image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_landing_board_button.add_child(_landing_board_image)

	var column: VBoxContainer = VBoxContainer.new()
	column.set_anchors_preset(Control.PRESET_FULL_RECT)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 2)
	_landing_board_button.add_child(column)

	var front: HBoxContainer = _landing_board_row()
	column.add_child(front)
	for _slot_index: int in Constants.FRONT_ROW_SIZE:
		var slot: PanelContainer = _landing_board_surface(&"front")
		_landing_front_surfaces.append(slot)
		front.add_child(slot)

	var back: HBoxContainer = _landing_board_row()
	column.add_child(back)
	back.add_child(_landing_board_surface(&"timer"))
	_landing_graveyard = GraveyardSquare.new()
	_landing_graveyard.setup(true)
	_landing_board_expand_square(_landing_graveyard)
	_landing_graveyard.ready.connect(func() -> void:
		_landing_graveyard.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var empty: Array[TCGCardInstance] = []
		_landing_graveyard.update_display(empty)
		_refresh_landing_board())
	back.add_child(_landing_board_component_cell(_landing_graveyard))
	for i: int in Constants.BACK_ROW_SIZE:
		var slot: PanelContainer = _landing_board_surface(&"back")
		_landing_back_surfaces.append(slot)
		back.add_child(slot)
		if i == (Constants.BACK_ROW_SIZE >> 1) - 1:
			_landing_identity = IdentitySquare.new()
			_landing_board_expand_square(_landing_identity)
			_landing_identity.ready.connect(func() -> void:
				_landing_identity.mouse_filter = Control.MOUSE_FILTER_IGNORE
				_refresh_landing_board())
			back.add_child(_landing_board_component_cell(_landing_identity))
	_landing_deck = DeckSquare.new()
	_landing_deck.setup(true)
	_landing_board_expand_square(_landing_deck)
	_landing_deck.ready.connect(func() -> void:
		_landing_deck.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_refresh_landing_board())
	back.add_child(_landing_board_component_cell(_landing_deck))
	back.add_child(_landing_board_surface(&"flash"))
	return _landing_board_frame

func _landing_board_row() -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.size_flags_stretch_ratio = 1.0
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 2)
	return row

func _landing_board_surface(kind: StringName) -> PanelContainer:
	var surface: PanelContainer = PanelContainer.new()
	surface.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	surface.size_flags_vertical = Control.SIZE_EXPAND_FILL
	surface.size_flags_stretch_ratio = 1.0
	surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
	surface.set_meta(&"preview_kind", kind)
	_landing_board_surfaces.append(surface)
	return surface

func _landing_board_expand_square(control: Control) -> void:
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	control.size_flags_vertical = Control.SIZE_EXPAND_FILL
	control.size_flags_stretch_ratio = 1.0

## Production support controls carry readable-text minimums. A zero-minimum wrapper owns the preview
## cell geometry so those internals scale/clip inside one square instead of widening the whole row.
func _landing_board_component_cell(component: Control) -> Control:
	var cell: Control = Control.new()
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cell.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cell.size_flags_stretch_ratio = 1.0
	cell.clip_contents = true
	cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cell.add_child(component)
	component.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return cell

## Both previews keep their authored ratios. When their full-width heights do not fit, they scale
## down together and center horizontally; they never stretch, overlap or escape the landing page.
func _layout_profile_landing() -> void:
	if not is_instance_valid(_landing_page) or not is_instance_valid(_landing_banner_frame) \
			or not is_instance_valid(_landing_board_frame):
		return
	var compact := _landing_page.size.x < 700
	if _compact_profile_actions != null:
		_compact_profile_actions.visible = compact
		_landing_banner_frame.visible = not compact
		if not _board_preview_in_popup: _landing_board_frame.visible = not compact
		_compact_profile_name.text = _profile().get_username()
		if compact: return
	var available: Vector2 = _landing_page.size
	var reciprocal_height: float = 1.0 / BANNER_RATIO + 1.0 / PLAYER_SIDE_BOARD_RATIO
	var height_limited_width: float = maxf(0.0, available.y - LANDING_SECTION_GAP) / reciprocal_height
	var fitted_width: float = minf(available.x, height_limited_width)
	var banner_height: float = fitted_width / BANNER_RATIO
	var board_height: float = fitted_width / PLAYER_SIDE_BOARD_RATIO
	var x: float = (available.x - fitted_width) * 0.5
	_landing_banner_frame.position = Vector2(x, 0.0)
	_landing_banner_frame.size = Vector2(fitted_width, banner_height)
	if _board_preview_in_popup:
		return
	_landing_board_frame.position = Vector2(x, banner_height + LANDING_SECTION_GAP)
	_landing_board_frame.size = Vector2(fitted_width, board_height)

func _refresh_landing_banner() -> void:
	if not is_instance_valid(_landing_banner_panel):
		return
	var banner_id: StringName = _profile().get_banner()
	var fill: Color = Color("#CD7F32")
	for banner: Dictionary in _profile().get_banners():
		if banner["id"] == banner_id:
			fill = banner["color"]
			break
	_landing_banner_panel.add_theme_stylebox_override("panel",
		MenuStyle.banner_stylebox(fill.darkened(0.7), _profile().get_banner_border(banner_id)))
	_landing_name_label.text = _profile().get_username()
	ProfileBannerTextFormatter.apply_to(_landing_name_label, _profile().get_banner_text_style())
	_refresh_landing_name_size()
	var rest: StyleBoxFlat = _landing_picture_style(_profile().get_banner_border(banner_id))
	_landing_picture_button.add_theme_stylebox_override("normal", rest)
	_landing_picture_button.add_theme_stylebox_override("focus", rest)
	_landing_picture_button.add_theme_stylebox_override("pressed", _landing_picture_style(HIGHLIGHT_GOLD))
	_landing_picture_button.add_theme_stylebox_override("hover", _landing_picture_style(HIGHLIGHT_GOLD))
	_refresh_landing_picture()

func _refresh_landing_name_size() -> void:
	if not is_instance_valid(_landing_name_label) or not is_instance_valid(_landing_banner_frame):
		return
	# Roughly one third of the authored banner height, bounded for both phone and desktop layouts.
	_landing_name_label.add_theme_font_size_override("font_size",
		clampi(roundi(_landing_banner_frame.size.y * 0.32), 24, 104))

func _set_landing_banner_highlight(highlighted: bool) -> void:
	if not is_instance_valid(_landing_banner_panel):
		return
	var banner_id: StringName = _profile().get_banner()
	var fill := Color("#CD7F32")
	for banner: Dictionary in _profile().get_banners():
		if banner["id"] == banner_id:
			fill = banner["color"]
			break
	var border: Color = HIGHLIGHT_GOLD if highlighted else _profile().get_banner_border(banner_id)
	var base: Color = fill.darkened(0.58 if highlighted else 0.7)
	_landing_banner_panel.add_theme_stylebox_override("panel", MenuStyle.banner_stylebox(base, border))

func _landing_picture_style(border: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.03, 0.03, 0.05, 0.9)
	style.border_color = border
	style.set_border_width_all(4)
	style.set_corner_radius_all(8)
	return style

func _refresh_landing_picture() -> void:
	if not is_instance_valid(_landing_picture):
		return
	var pic_id: StringName = _profile().get_profile_picture()
	if pic_id == &"":
		_landing_picture.texture = null
		if is_instance_valid(_landing_identity) and _landing_identity.is_node_ready():
			_landing_identity.set_profile_texture(null)
		return
	_profile().get_picture_source_texture_async(pic_id, func(source: Texture2D) -> void:
		if is_instance_valid(_landing_picture) and _profile().get_profile_picture() == pic_id:
			var focus: ArtFocus = _profile().get_picture_focus(pic_id)
			_landing_picture.texture = null if source == null else ArtFocus.make_atlas(source, focus)
			if is_instance_valid(_landing_identity) and _landing_identity.is_node_ready():
				_landing_identity.set_profile_texture(source, focus))

func _refresh_landing_board() -> void:
	if not is_instance_valid(_landing_board_button):
		return
	var enabled: bool = _profile().use_custom_board_colors()
	var guild: Constants.GuildFaction = _active_deck_guild()
	var primary: Color = _profile().get_board_primary_color() if enabled \
		else Constants.GUILD_FILL_COLORS.get(guild, Color.GRAY)
	var alt: Color = _profile().get_board_alt_color() if enabled \
		else Constants.GUILD_ALT_COLORS.get(guild, primary)
	var neutral := Color(0.02, 0.02, 0.06, 1.0)
	_landing_board_button.add_theme_stylebox_override("normal", _landing_board_style(neutral, alt))
	_landing_board_button.add_theme_stylebox_override("focus", _landing_board_style(neutral, alt))
	_landing_board_button.add_theme_stylebox_override("hover", _landing_board_style(neutral.lightened(0.05), HIGHLIGHT_GOLD))
	_landing_board_button.add_theme_stylebox_override("pressed", _landing_board_style(neutral.darkened(0.02), HIGHLIGHT_GOLD))
	if is_instance_valid(_landing_board_image):
		_refresh_landing_board_image()
	for surface: PanelContainer in _landing_board_surfaces:
		if not is_instance_valid(surface):
			continue
		var style: StyleBoxFlat = StyleBoxFlat.new()
		var kind: StringName = surface.get_meta(&"preview_kind", &"")
		if kind == &"timer" or kind == &"flash":
			style.bg_color = Color.TRANSPARENT
			style.border_color = Color.TRANSPARENT
		else:
			style.bg_color = Color(0.133, 0.133, 0.133, 0.35)
			style.border_color = Color(primary.r, primary.g, primary.b, 0.3)
			style.set_border_width_all(2)
			style.set_corner_radius_all(2)
		surface.add_theme_stylebox_override("panel", style)
	if is_instance_valid(_landing_graveyard) and _landing_graveyard.is_node_ready():
		_landing_graveyard.add_theme_stylebox_override("panel", _landing_support_style(alt))
	if is_instance_valid(_landing_deck) and _landing_deck.is_node_ready():
		_landing_deck.set_guild_border(Color(alt.r, alt.g, alt.b, 0.6), 2)
		var deck: DeckDefinition = _decks().get_active_deck()
		_landing_deck.update_count(deck.card_ids.size() if deck != null else 0)
	if is_instance_valid(_landing_identity) and _landing_identity.is_node_ready():
		_landing_identity.setup(guild, Constants.PLAYER_MAX_HP, true)
		_landing_identity.set_bottom_label(_profile().get_username())
		_landing_identity.set_outer_border(alt, 3)
		if enabled:
			_landing_identity.apply_color_override(primary, alt)
		_refresh_landing_picture()

## The selected half-board image is the only landing-page asset larger than the avatar. Keep it off
## the first visible frame: the neutral procedural surface appears immediately while this resolves.
func _refresh_landing_board_image() -> void:
	if not is_instance_valid(_landing_board_image):
		return
	var selected: StringName = _profile().get_board_background()
	var path: String = _profile().get_board_background_texture_path(selected)
	_landing_board_image.texture = null
	if path.is_empty():
		return
	var texture: Texture2D
	if ResourceLoader.has_cached(path):
		texture = load(path) as Texture2D
	else:
		texture = await ThreadedLoads.load_async(get_tree(), path, "Texture2D") as Texture2D
	if is_instance_valid(_landing_board_image) and _profile().get_board_background() == selected:
		_landing_board_image.texture = texture

func _landing_support_style(accent: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color.TRANSPARENT
	style.border_color = Color(accent.r, accent.g, accent.b, 0.6)
	style.set_border_width_all(2)
	style.set_corner_radius_all(2)
	return style

func _landing_board_style(fill: Color, border: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(4)
	style.set_corner_radius_all(10)
	return style

## Full-screen modal host shared by all four customization editors. Its body is supplied already
## constructed so no editor work happens until the click that calls this method.
func _open_profile_popup(title: String, content: Control) -> void:
	if is_instance_valid(_profile_popup):
		return
	_profile_popup = PanelContainer.new()
	_profile_popup.set_anchors_preset(Control.PRESET_FULL_RECT)
	_profile_popup.z_index = 300
	_profile_popup.mouse_filter = Control.MOUSE_FILTER_STOP
	_profile_popup.add_theme_stylebox_override("panel", _picture_frame_style())
	add_child(_profile_popup)
	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 32)
	margin.add_theme_constant_override("margin_right", 32)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 24)
	_profile_popup.add_child(margin)
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 16)
	margin.add_child(column)
	var header: HBoxContainer = HBoxContainer.new()
	column.add_child(header)
	var heading: Label = Label.new()
	heading.text = title
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITextStandard.attach(heading, UITextStandard.Role.DISPLAY,
		{"base_size": 34, "color": HIGHLIGHT_GOLD})
	header.add_child(heading)
	var close: Button = Button.new()
	close.text = "CLOSE"
	MenuStyle.style_menu_button(close, 20, 140, 52)
	close.pressed.connect(_close_profile_popup)
	header.add_child(close)
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(content)

func _close_profile_popup() -> void:
	if not is_instance_valid(_profile_popup):
		return
	_restore_landing_board_preview()
	_profile_popup.queue_free()
	_profile_popup = null
	_picker_scroll = null
	_card_picker_grid = null
	_achievement_picker_grid = null
	_profile_pic_preview = null
	_primary_picker = null
	_alt_picker = null
	_primary_color_field = null
	_alt_color_field = null
	_color_enable_check = null
	_color_status_label = null
	_board_background_buttons.clear()
	_banner_row = null
	_banner_grids.clear()
	_banner_text_preview = null
	_banner_text_preview_panel = null
	_banner_font_select = null
	_banner_weight_select = null
	_banner_font_color_field = null
	_banner_border_toggle = null
	_banner_border_color_field = null
	_banner_border_thickness = null
	_framing_panel = null
	_picture_preview_frame = null
	_framing_source_frame = null
	_framing_source_rect = null
	_framing_overlay = null
	_framing_zoom_slider = null
	_framing_zoom_value = null
	_framing_reset_button = null
	_framing_pic_id = &""
	_picture_filter_search = null
	_picture_filter_season = null
	_picture_filter_faction = null
	_picture_filter_element = null
	_picture_filter_type = null
	_picture_filter_count = null
	_all_picture_items.clear()

## Shows one of the picture page's two views and lights its tab. Selecting Crop while no croppable
## source exists is refused — the tab is disabled in that state, but the guard keeps the fallback
## honest if it is ever driven from code.
func _select_picture_tab(index: int) -> void:
	if index == 1 and not _crop_available:
		index = 0
	_picture_tab = index
	if _picture_preview_frame != null:
		_picture_preview_frame.visible = (index == 0)
	if _framing_panel != null:
		_framing_panel.visible = (index == 1)
	for i: int in _picture_tab_buttons.size():
		var active: bool = (i == index)
		var color: Color = HIGHLIGHT_GOLD if active else Color(0.78, 0.78, 0.82)
		_picture_tab_buttons[i].add_theme_color_override("font_color", color)
		_picture_tab_buttons[i].add_theme_color_override("font_hover_color",
			HIGHLIGHT_GOLD if active else Color(0.92, 0.92, 0.96))
		_picture_tab_buttons[i].add_theme_color_override("font_pressed_color", color)

## Enables or disables the Crop tab, falling back to Preview when the current picture cannot be
## re-framed. Called as each picture's source art resolves (or fails to).
func _set_crop_available(available: bool) -> void:
	_crop_available = available
	if _picture_tab_buttons.size() > 1:
		_picture_tab_buttons[1].disabled = not available
		_picture_tab_buttons[1].tooltip_text = "" if available \
			else "This picture has no separate source art to re-frame."
	if not available and _picture_tab == 1:
		_select_picture_tab(0)
	else:
		_select_picture_tab(_picture_tab)

## Board sub-page: the landing page's exact player-side preview spans the pane. Its compact bottom
## bar toggles the override and edits two square swatches; while disabled those swatches show the
## equipped deck's inherited faction palette rather than stale custom values.
func _build_deck_color_subpage() -> Control:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var margin: MarginContainer = MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 8)
	margin.add_theme_constant_override("margin_right", 8)
	margin.add_theme_constant_override("margin_top", 4)
	scroll.add_child(margin)

	var column: VBoxContainer = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 10)
	margin.add_child(column)

	# The editor borrows the exact bottom-half preview that launched it. In popup ownership the
	# AspectRatioContainer lets its width control its height, filling the available horizontal span
	# while retaining the production 9:2 player-side geometry.
	_landing_board_frame.reparent(column)
	_board_preview_in_popup = true
	_landing_board_frame.stretch_mode = AspectRatioContainer.STRETCH_WIDTH_CONTROLS_HEIGHT
	_landing_board_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_landing_board_frame.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_sync_popup_board_preview_height.call_deferred()
	column.add_child(_build_board_background_picker())

	var bottom: HFlowContainer = HFlowContainer.new()
	bottom.add_theme_constant_override("separation", 18)
	bottom.custom_minimum_size.y = 72
	column.add_child(bottom)

	_color_enable_check = Button.new()
	_color_enable_check.toggle_mode = true
	MenuStyle.style_menu_button(_color_enable_check, 18, 130, 54)
	_color_enable_check.toggled.connect(_on_color_override_toggled)
	bottom.add_child(_color_enable_check)

	_primary_color_field = ProfileColorField.new()
	_primary_color_field.setup("Primary", _profile().get_board_primary_color())
	_primary_color_field.color_changed.connect(func(_c: Color) -> void: _on_color_picked())
	bottom.add_child(_primary_color_field)
	_primary_picker = _primary_color_field.picker

	_alt_color_field = ProfileColorField.new()
	_alt_color_field.setup("Alt", _profile().get_board_alt_color())
	_alt_color_field.color_changed.connect(func(_c: Color) -> void: _on_color_picked())
	bottom.add_child(_alt_color_field)
	_alt_picker = _alt_color_field.picker

	_color_status_label = Label.new()
	_color_status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_color_status_label.add_theme_font_size_override("font_size", UITouch.font_px(16))
	bottom.add_child(_color_status_label)

	_refresh_color_controls()
	return scroll

func _restore_landing_board_preview() -> void:
	if not _board_preview_in_popup or not is_instance_valid(_landing_board_frame) \
			or not is_instance_valid(_landing_page):
		return
	_landing_board_frame.reparent(_landing_page)
	_landing_board_frame.stretch_mode = AspectRatioContainer.STRETCH_FIT
	_landing_board_frame.size_flags_horizontal = Control.SIZE_FILL
	_landing_board_frame.size_flags_vertical = Control.SIZE_FILL
	_landing_board_frame.custom_minimum_size = Vector2.ZERO
	_board_preview_in_popup = false
	_layout_profile_landing.call_deferred()

func _sync_popup_board_preview_height() -> void:
	if not _board_preview_in_popup or not is_instance_valid(_landing_board_frame):
		return
	var target_height: float = _landing_board_frame.size.x / PLAYER_SIDE_BOARD_RATIO
	if not is_equal_approx(_landing_board_frame.custom_minimum_size.y, target_height):
		_landing_board_frame.custom_minimum_size.y = target_height

func _build_board_background_picker() -> Control:
	var row := HFlowContainer.new()
	row.custom_minimum_size.y = 76
	row.add_theme_constant_override("separation", 12)
	_board_background_buttons.clear()
	var selection_group := ButtonGroup.new()
	for entry: Dictionary in _profile().get_board_backgrounds():
		var id: StringName = entry["id"]
		var unlocked: bool = _profile().is_board_background_unlocked(id)
		var button := Button.new()
		button.toggle_mode = true
		button.button_group = selection_group
		button.custom_minimum_size = Vector2(190, 68)
		button.text = str(entry["label"])
		button.tooltip_text = str(entry["label"]) if unlocked else "%s — unlock by reaching its season" % entry["label"]
		button.disabled = not unlocked
		button.expand_icon = true
		button.icon = _profile().get_board_background_texture(id)
		button.pressed.connect(func() -> void: _profile().set_board_background(id))
		row.add_child(button)
		_board_background_buttons[id] = button
	_refresh_board_background_controls()
	return row

func _refresh_board_background_controls() -> void:
	var selected: StringName = _profile().get_board_background()
	for id: StringName in _board_background_buttons:
		var button: Button = _board_background_buttons[id]
		button.set_pressed_no_signal(id == selected)
	# The shared landing/editor preview clears immediately for Theme Default and resolves authored
	# images in place, so every background selection is visible without closing the popup.
	_refresh_landing_board_image()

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

## Re-syncs every Board control + the preview from the saved profile state. Reentrancy-guarded so the
## programmatic value writes here never echo back through the controls' own change signals.
func _refresh_color_controls() -> void:
	if not is_instance_valid(_primary_picker):
		return
	_syncing_colors = true
	var enabled: bool = _profile().use_custom_board_colors()
	var primary: Color = _profile().get_board_primary_color() if enabled \
		else Constants.GUILD_FILL_COLORS.get(_active_deck_guild(), Color.GRAY)
	var alt: Color = _profile().get_board_alt_color() if enabled \
		else Constants.GUILD_ALT_COLORS.get(_active_deck_guild(), primary)
	_primary_color_field.set_color(primary)
	_alt_color_field.set_color(alt)
	_primary_color_field.set_editable(enabled)
	_alt_color_field.set_editable(enabled)
	_color_enable_check.set_pressed_no_signal(enabled)
	_color_enable_check.text = "DISABLE" if enabled else "ENABLE"
	if enabled:
		_color_status_label.text = "Custom board colors active"
		_color_status_label.add_theme_color_override("font_color", Color("#5FD37A"))
	else:
		_color_status_label.text = "Inherited from equipped deck"
		_color_status_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.68))
	_refresh_landing_board()
	_syncing_colors = false

func _on_board_colors_changed(_primary: Color, _alt: Color, _enabled: bool) -> void:
	_refresh_landing_board()
	_refresh_color_controls()

func _on_board_background_changed(_background_id: StringName) -> void:
	_refresh_landing_board()
	_refresh_board_background_controls()

func _on_active_deck_changed(_deck_name: StringName) -> void:
	_refresh_landing_board()
	_refresh_color_controls()

func _active_deck_guild() -> Constants.GuildFaction:
	var deck: DeckDefinition = _decks().get_active_deck()
	if deck == null:
		return Constants.GuildFaction.IMPERIAL_LEGION
	var counts: Dictionary = {}
	for card_id: StringName in deck.card_ids:
		var card: CardDefinition = CardDatabase.get_card(card_id)
		if card != null:
			counts[card.faction] = int(counts.get(card.faction, 0)) + 1
	var best: Constants.GuildFaction = Constants.GuildFaction.IMPERIAL_LEGION
	var best_count: int = -1
	for guild: int in counts:
		if int(counts[guild]) > best_count:
			best = guild as Constants.GuildFaction
			best_count = int(counts[guild])
	return best

# ---------------------------------------------------------------------------
# Profile tab — banner name text
# ---------------------------------------------------------------------------

func _build_banner_text_subpage() -> Control:
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var margin: MarginContainer = MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 8)

	scroll.add_child(margin)

	var column: VBoxContainer = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 18)
	margin.add_child(column)

	_banner_text_preview_panel = PanelContainer.new()
	_banner_text_preview_panel.custom_minimum_size.y = 180
	_banner_text_preview_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_child(_banner_text_preview_panel)
	_banner_text_preview = Label.new()
	_banner_text_preview.text = _profile().get_username()
	_banner_text_preview.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_text_preview.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_banner_text_preview.clip_text = true
	UITextStandard.attach(_banner_text_preview, UITextStandard.Role.DISPLAY,
		{"base_size": 60, "color": UITextStandard.COLOR_PRIMARY})
	_banner_text_preview_panel.add_child(_banner_text_preview)

	var fields: GridContainer = GridContainer.new()
	fields.name = "BannerTextFields"
	fields.columns = 2
	fields.add_theme_constant_override("h_separation", 20)
	fields.add_theme_constant_override("v_separation", 14)
	fields.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_child(fields)

	fields.add_child(_banner_text_field_label("Font"))
	_banner_font_select = ThemedDropdown.make(&"tcg_menu")
	_banner_font_select.manage_font_size = false
	_banner_font_select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_banner_font_select.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_banner_font_select.custom_minimum_size.y = UITouch.button_height(48)
	UITextStandard.attach(_banner_font_select, UITextStandard.Role.BODY, {"base_size": 18})
	for option: Dictionary in ProfileBannerTextFormatter.FONT_OPTIONS:
		_banner_font_select.add_item(str(option["label"]))
	_banner_font_select.item_selected.connect(_on_banner_font_selected)
	fields.add_child(_banner_font_select)

	fields.add_child(_banner_text_field_label("Font Weight"))
	_banner_weight_select = ThemedDropdown.make(&"tcg_menu")
	_banner_weight_select.manage_font_size = false
	_banner_weight_select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_banner_weight_select.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_banner_weight_select.custom_minimum_size.y = UITouch.button_height(48)
	UITextStandard.attach(_banner_weight_select, UITextStandard.Role.BODY, {"base_size": 18})
	for option: Dictionary in ProfileBannerTextFormatter.WEIGHT_OPTIONS:
		_banner_weight_select.add_item(str(option["label"]))
	_banner_weight_select.item_selected.connect(_on_banner_weight_selected)
	fields.add_child(_banner_weight_select)

	fields.add_child(_banner_text_field_label("Font Color"))
	_banner_font_color_field = ProfileColorField.new()
	_banner_font_color_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_banner_font_color_field.setup("", Color.WHITE)
	_banner_font_color_field.color_changed.connect(_on_banner_font_color_changed)
	fields.add_child(_banner_font_color_field)

	fields.add_child(_banner_text_field_label("Font Border (Optional)"))
	_banner_border_toggle = Button.new()
	_banner_border_toggle.toggle_mode = true
	MenuStyle.style_menu_button(_banner_border_toggle, 18, 0, 48)
	_banner_border_toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITextStandard.attach(_banner_border_toggle, UITextStandard.Role.BODY,
		{"base_size": 18, "keep_color": true})
	_banner_border_toggle.toggled.connect(_on_banner_border_toggled)
	fields.add_child(_banner_border_toggle)

	fields.add_child(_banner_text_field_label("Border Color (Optional)"))
	_banner_border_color_field = ProfileColorField.new()
	_banner_border_color_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_banner_border_color_field.setup("", Color.BLACK)
	_banner_border_color_field.color_changed.connect(_on_banner_border_color_changed)
	fields.add_child(_banner_border_color_field)

	fields.add_child(_banner_text_field_label("Border Thickness (Optional)"))
	_banner_border_thickness = SpinBox.new()
	_banner_border_thickness.min_value = 0
	_banner_border_thickness.max_value = 32
	_banner_border_thickness.step = 1
	_banner_border_thickness.custom_minimum_size = Vector2(0, UITouch.button_height(48))
	_banner_border_thickness.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITextStandard.attach(_banner_border_thickness.get_line_edit(), UITextStandard.Role.BODY,
		{"base_size": 18})
	_banner_border_thickness.value_changed.connect(_on_banner_border_thickness_changed)
	fields.add_child(_banner_border_thickness)

	var spacer: Control = Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(spacer)
	_refresh_banner_text_controls()
	return scroll

func _banner_text_field_label(text: String) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.custom_minimum_size = Vector2(260, UITouch.button_height(48))
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	UITextStandard.attach(label, UITextStandard.Role.BODY,
		{"base_size": 18, "color": UITextStandard.COLOR_SECONDARY})
	return label

func _on_banner_font_selected(index: int) -> void:
	if _syncing_banner_text:
		return
	var style: Dictionary = _profile().get_banner_text_style()
	style["font"] = ProfileBannerTextFormatter.FONT_OPTIONS[index]["id"]
	_profile().set_banner_text_style(style)

func _on_banner_weight_selected(index: int) -> void:
	if _syncing_banner_text:
		return
	var style: Dictionary = _profile().get_banner_text_style()
	style["font_weight"] = ProfileBannerTextFormatter.WEIGHT_OPTIONS[index]["value"]
	_profile().set_banner_text_style(style)

func _on_banner_font_color_changed(color: Color) -> void:
	if _syncing_banner_text:
		return
	var style: Dictionary = _profile().get_banner_text_style()
	style["font_color"] = color
	_profile().set_banner_text_style(style)

func _on_banner_border_toggled(enabled: bool) -> void:
	if _syncing_banner_text:
		return
	var style: Dictionary = _profile().get_banner_text_style()
	style["font_border_enabled"] = enabled
	_profile().set_banner_text_style(style)

func _on_banner_border_color_changed(color: Color) -> void:
	if _syncing_banner_text:
		return
	var style: Dictionary = _profile().get_banner_text_style()
	style["font_border_color"] = color
	_profile().set_banner_text_style(style)

func _on_banner_border_thickness_changed(value: float) -> void:
	if _syncing_banner_text:
		return
	var style: Dictionary = _profile().get_banner_text_style()
	style["font_border_thickness"] = int(value)
	_profile().set_banner_text_style(style)

func _on_banner_text_style_changed(_style: Dictionary) -> void:
	_refresh_landing_banner()
	_refresh_banner_row()
	_refresh_banner_text_controls()

func _refresh_banner_text_controls() -> void:
	if not is_instance_valid(_banner_text_preview):
		return
	_syncing_banner_text = true
	var style: Dictionary = _profile().get_banner_text_style()
	_banner_text_preview.text = _profile().get_username()
	ProfileBannerTextFormatter.apply_to(_banner_text_preview, style)
	for i: int in ProfileBannerTextFormatter.FONT_OPTIONS.size():
		if ProfileBannerTextFormatter.FONT_OPTIONS[i]["id"] == style["font"]:
			_banner_font_select.select(i)
			break
	var weight: float = float(style["font_weight"])
	var nearest_weight: int = 0
	var nearest_distance: float = INF
	for i: int in ProfileBannerTextFormatter.WEIGHT_OPTIONS.size():
		var distance: float = absf(float(ProfileBannerTextFormatter.WEIGHT_OPTIONS[i]["value"]) - weight)
		if distance < nearest_distance:
			nearest_weight = i
			nearest_distance = distance
	_banner_weight_select.select(nearest_weight)
	_banner_font_color_field.set_color(style["font_color"])
	var border_enabled: bool = bool(style["font_border_enabled"])
	_banner_border_toggle.set_pressed_no_signal(border_enabled)
	_banner_border_toggle.text = "DISABLE BORDER" if border_enabled else "ENABLE BORDER"
	_banner_border_color_field.set_color(style["font_border_color"])
	_banner_border_color_field.set_editable(border_enabled, "Enable the font border to edit its color.")
	_banner_border_thickness.set_value_no_signal(int(style["font_border_thickness"]))
	_banner_border_thickness.editable = border_enabled
	_refresh_banner_text_preview_panel()
	_syncing_banner_text = false

func _refresh_banner_text_preview_panel() -> void:
	if not is_instance_valid(_banner_text_preview_panel):
		return
	var banner_id: StringName = _profile().get_banner()
	var fill: Color = Color("#CD7F32")
	for banner: Dictionary in _profile().get_banners():
		if banner["id"] == banner_id:
			fill = banner["color"]
			break
	fill = fill.darkened(0.7)
	var border: Color = _profile().get_banner_border(banner_id)
	_banner_text_preview_panel.add_theme_stylebox_override("panel", MenuStyle.banner_stylebox(fill, border))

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
	var hbox: BoxContainer = BoxContainer.new()
	hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hbox.add_theme_constant_override("separation", 24)
	hbox.resized.connect(func() -> void: hbox.vertical = hbox.size.x < 900.0)

	# Left: the picture as it will actually appear, over the controls that re-frame it.
	var left: VBoxContainer = VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.0
	left.add_theme_constant_override("separation", 12)
	hbox.add_child(left)

	# Preview | Crop tabs over one shared frame.
	var tab_row: HBoxContainer = HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 8)
	left.add_child(tab_row)
	_picture_tab_buttons.clear()
	for i: int in PICTURE_TABS.size():
		var tab_btn: Button = Button.new()
		tab_btn.text = PICTURE_TABS[i]
		MenuStyle.style_menu_button(tab_btn, 20, 0, 44)
		tab_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab_btn.clip_text = true
		var idx: int = i
		tab_btn.pressed.connect(func() -> void: _select_picture_tab(idx))
		_picture_tab_buttons.append(tab_btn)
		tab_row.add_child(tab_btn)

	# Both views live full-rect in one host; the active tab decides which is visible.
	var view_host: Control = Control.new()
	view_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	view_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(view_host)

	_picture_preview_frame = PanelContainer.new()
	_picture_preview_frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	_picture_preview_frame.add_theme_stylebox_override("panel", _picture_frame_style())
	view_host.add_child(_picture_preview_frame)

	_profile_pic_preview = TextureRect.new()
	_profile_pic_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_profile_pic_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_profile_pic_preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_profile_pic_preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_picture_preview_frame.add_child(_profile_pic_preview)

	var framing: Control = _build_framing_controls()
	framing.set_anchors_preset(Control.PRESET_FULL_RECT)
	view_host.add_child(framing)

	_select_picture_tab(0)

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
	right.add_child(_build_picture_filters())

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
	_all_picture_items.clear()
	for card: CardDefinition in CardDatabase.get_all_cards():
		if not CardCollectionMgr.has_card(card.id):
			continue
		if not CardDatabase.has_card_art(card.id):
			continue
		_all_picture_items.append({
			"pic_id": card.id,
			"focus": card.art_focus,
			"tooltip": card.card_name,
			"search": card.card_name.to_lower(),
			"season": int(card.season),
			"faction": int(card.faction),
			"element": _picture_card_element(card),
			"type": int(card.card_class),
			"filterable": true,
		})
	for external: Dictionary in _profile().get_external_picture_entries():
		var item: Dictionary = external.duplicate()
		item["search"] = str(item.get("tooltip", item.get("pic_id", ""))).to_lower()
		item["filterable"] = false
		_all_picture_items.append(item)

	if _all_picture_items.is_empty():
		var empty: Label = Label.new()
		empty.text = "You haven't unlocked any cards with art yet."
		empty.add_theme_font_size_override("font_size", UITouch.font_px(20))
		empty.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
		picker_col.add_child(empty)
		return

	_card_picker_grid = _make_picker_grid(_provide_card_art)
	picker_col.add_child(_card_picker_grid)
	_card_picker_grid.attach_to_scroll(_picker_scroll)
	_apply_picture_filters()

func _build_picture_filters() -> Control:
	var filters: GridContainer = GridContainer.new()
	filters.columns = 5
	filters.add_theme_constant_override("h_separation", 10)
	filters.add_theme_constant_override("v_separation", 8)
	filters.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	filters.resized.connect(func() -> void:
		filters.columns = 1 if filters.size.x < 560.0 else (2 if filters.size.x < 1000.0 else 5))

	_picture_filter_search = LineEdit.new()
	_picture_filter_search.placeholder_text = "Search pictures"
	_picture_filter_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_picture_filter_search.text_changed.connect(func(_text: String) -> void: _apply_picture_filters())
	filters.add_child(_picture_filter_search)

	_picture_filter_season = _make_picture_filter_dropdown("All seasons")
	for season: int in Constants.Season.values():
		_add_picture_filter_option(_picture_filter_season,
			"Mod" if season == Constants.Season.MOD else "S%d" % (25 + season), season)
	filters.add_child(_picture_filter_season)

	_picture_filter_faction = _make_picture_filter_dropdown("All factions")
	for faction: int in Constants.GUILD_LOAD_ORDER:
		_add_picture_filter_option(_picture_filter_faction,
			str(Constants.GUILD_DISPLAY_NAMES.get(faction, Constants.GuildFaction.keys()[faction])), faction)
		_picture_filter_faction.set_item_icon(_picture_filter_faction.get_item_count() - 1,
			preload("res://icons_tcg/scripts/faction_theme.gd").texture(faction))
	filters.add_child(_picture_filter_faction)

	_picture_filter_element = _make_picture_filter_dropdown("All elements")
	for element: int in Constants.ElementType.values():
		if element != Constants.ElementType.NONE:
			_add_picture_filter_option(_picture_filter_element,
				str(Constants.ElementType.keys()[element]).capitalize(), element)
	filters.add_child(_picture_filter_element)

	_picture_filter_type = _make_picture_filter_dropdown("All types")
	for type: int in Constants.CardClass.values():
		_add_picture_filter_option(_picture_filter_type,
			str(Constants.CardClass.keys()[type]).capitalize(), type)
	filters.add_child(_picture_filter_type)

	_picture_filter_count = Label.new()
	_picture_filter_count.text = ""
	_picture_filter_count.add_theme_font_size_override("font_size", UITouch.font_px(16))
	_picture_filter_count.add_theme_color_override("font_color", Color(0.65, 0.65, 0.72))
	filters.add_child(_picture_filter_count)
	return filters

func _make_picture_filter_dropdown(all_label: String) -> OptionButton:
	var dropdown: OptionButton = ThemedDropdown.make(&"tcg_menu")
	dropdown.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dropdown.custom_minimum_size.y = UITouch.button_height(44)
	dropdown.add_item(all_label)
	dropdown.set_item_metadata(0, -1)
	dropdown.item_selected.connect(func(_index: int) -> void: _apply_picture_filters())
	return dropdown

func _add_picture_filter_option(dropdown: OptionButton, label: String, value: int) -> void:
	dropdown.add_item(label)
	dropdown.set_item_metadata(dropdown.item_count - 1, value)

func _picture_filter_value(dropdown: OptionButton) -> int:
	if not is_instance_valid(dropdown) or dropdown.selected < 0:
		return -1
	return int(dropdown.get_item_metadata(dropdown.selected))

func _picture_card_element(card: CardDefinition) -> int:
	var ability: CardAbility = null
	match card.card_class:
		Constants.CardClass.GEAR:
			ability = card.get_gear_ability()
		Constants.CardClass.SPECIAL:
			ability = card.get_special_ability()
		_:
			ability = card.attack_ability
	return int(ability.element) if ability != null else int(Constants.ElementType.PHYSICAL)

func _apply_picture_filters() -> void:
	if not is_instance_valid(_card_picker_grid):
		return
	var search: String = _picture_filter_search.text.strip_edges().to_lower() \
		if is_instance_valid(_picture_filter_search) else ""
	var season: int = _picture_filter_value(_picture_filter_season)
	var faction: int = _picture_filter_value(_picture_filter_faction)
	var element: int = _picture_filter_value(_picture_filter_element)
	var type: int = _picture_filter_value(_picture_filter_type)
	var filtered: Array[Dictionary] = []
	for item: Dictionary in _all_picture_items:
		if search != "" and not str(item.get("search", "")).contains(search):
			continue
		if season >= 0 and int(item.get("season", -2)) != season:
			continue
		if faction >= 0 and int(item.get("faction", -2)) != faction:
			continue
		if element >= 0 and int(item.get("element", -2)) != element:
			continue
		if type >= 0 and int(item.get("type", -2)) != type:
			continue
		filtered.append(item)
	_card_picker_grid.set_items(filtered)
	if is_instance_valid(_picture_filter_count):
		_picture_filter_count.text = "%d pictures" % filtered.size()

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
	_profile().get_picture_source_texture_async(item["pic_id"], func(texture: Texture2D) -> void:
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
	# Visibility belongs to the tab selection now (see _select_picture_tab), not to this builder.
	_framing_panel.visible = false

	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	_framing_panel.add_child(column)

	var hint: Label = Label.new()
	hint.text = "Drag the picture to move the focal point, then zoom in."
	hint.add_theme_font_size_override("font_size", UITouch.font_px(16))
	hint.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	column.add_child(hint)

	# The full source art, fitted to a fixed-height box at its own aspect. The overlay draws the crop
	# box the avatar samples over the top of it, so what is dimmed is what gets cut off.
	_framing_source_frame = AspectRatioContainer.new()
	_framing_source_frame.ratio = 1.0  # replaced with the source's aspect once the art lands
	_framing_source_frame.stretch_mode = AspectRatioContainer.STRETCH_FIT
	_framing_source_frame.custom_minimum_size = Vector2(0, FRAMING_SOURCE_HEIGHT)
	_framing_source_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# The Crop view owns the whole picture frame now (it is a tab, not a strip under the preview),
	# so the source art takes the height instead of being pinned to FRAMING_SOURCE_HEIGHT — that
	# constant is the floor now, not the size.
	_framing_source_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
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
	_framing_overlay.zoom_changed.connect(func(value: float) -> void: _framing_zoom_slider.value = value)
	_framing_source_rect.add_child(_framing_overlay)

	var zoom_row: HBoxContainer = HBoxContainer.new()
	zoom_row.add_theme_constant_override("separation", 10)
	column.add_child(zoom_row)

	var zoom_label: Label = Label.new()
	zoom_label.text = "Zoom"
	zoom_label.add_theme_font_size_override("font_size", UITouch.font_px(18))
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
	_framing_zoom_value.add_theme_font_size_override("font_size", UITouch.font_px(18))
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
	if not is_instance_valid(_framing_panel):
		return
	var pic_id: StringName = _profile().get_profile_picture()
	_framing_pic_id = pic_id
	if pic_id == &"":
		_set_crop_available(false)
		return
	_profile().get_picture_source_texture_async(pic_id, func(source: Texture2D) -> void:
		# The screen may have been closed, or another picture picked, while this loaded.
		if not is_instance_valid(_framing_panel) or _framing_pic_id != pic_id:
			return
		_set_crop_available(source != null)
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
	if not is_instance_valid(_profile_pic_preview):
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
	_refresh_landing_picture()
	_refresh_banner_row()
	_refresh_pic_preview()
	if card_id != _framing_pic_id:
		_seed_framing_controls()

# ---------------------------------------------------------------------------
# Profile tab — banner selector (above the picture preview + picker)
# ---------------------------------------------------------------------------

const BANNER_RATIO: float = 5.14
const BANNER_GRID_COLUMNS: int = 3
const BANNER_GRID_GAP: int = 12

## Builds the banner selector as two responsive three-column grids. Unlocked choices come first;
## locked choices remain visible underneath in a disabled grey treatment so the roster and names
## are discoverable before they are earned.
func _build_banner_section() -> Control:
	# The profile can be opened directly by several hosts. Register enabled mod cosmetics at the
	# point the roster is requested so the twelve Elements choices are present even before visiting
	# the mod's own collection screen.
	TCGModContext.ensure_elements_profile_cosmetics()
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_banner_row = VBoxContainer.new()
	_banner_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_banner_row.add_theme_constant_override("separation", 12)
	scroll.add_child(_banner_row)
	_refresh_banner_row()
	return scroll

## Rebuilds both groups so selection, typography, avatar and unlock state are always live.
func _refresh_banner_row() -> void:
	if not is_instance_valid(_banner_row):
		return
	for child: Node in _banner_row.get_children():
		_banner_row.remove_child(child)
		child.queue_free()
	_banner_grids.clear()
	var unlocked: Array[Dictionary] = []
	var locked: Array[Dictionary] = []
	for banner: Dictionary in _profile().get_banners():
		if _profile().is_banner_unlocked(banner["id"]):
			unlocked.append(banner)
		else:
			locked.append(banner)
	_add_banner_group("UNLOCKED", unlocked, false)
	if not locked.is_empty():
		_add_banner_group("LOCKED", locked, true)

func _add_banner_group(title: String, banners: Array[Dictionary], locked: bool) -> void:
	var heading := Label.new()
	heading.text = title
	UITextStandard.attach(heading, UITextStandard.Role.SECTION,
		{"base_size": 20, "color": UITextStandard.COLOR_SECONDARY})
	_banner_row.add_child(heading)
	var grid := GridContainer.new()
	grid.columns = BANNER_GRID_COLUMNS
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", BANNER_GRID_GAP)
	grid.add_theme_constant_override("v_separation", BANNER_GRID_GAP)
	grid.resized.connect(_layout_banner_grid.bind(grid))
	_banner_row.add_child(grid)
	_banner_grids.append(grid)
	for banner: Dictionary in banners:
		grid.add_child(_build_banner_button(banner, locked))
	# Complete the last logical row so a group with only one or two entries still reserves three
	# equal columns instead of stretching those previews wider than the banner aspect.
	var remainder: int = banners.size() % BANNER_GRID_COLUMNS
	if remainder != 0:
		for _i: int in BANNER_GRID_COLUMNS - remainder:
			var spacer := Control.new()
			spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
			grid.add_child(spacer)
	_layout_banner_grid.call_deferred(grid)

func _layout_banner_grid(grid: GridContainer) -> void:
	if not is_instance_valid(grid) or grid.size.x <= 0.0:
		return
	var tile_width: float = maxf(1.0,
		(grid.size.x - BANNER_GRID_GAP * float(BANNER_GRID_COLUMNS - 1)) / BANNER_GRID_COLUMNS)
	var tile_height: float = tile_width / BANNER_RATIO
	for child: Node in grid.get_children():
		if not child is Button:
			continue
		var button := child as Button
		button.custom_minimum_size = Vector2(0.0, tile_height)
		var locked: bool = bool(button.get_meta(&"locked_banner", false))
		var label: Label = button.get_meta(&"banner_label") as Label
		var style: Dictionary = _profile().get_banner_text_style().duplicate(true)
		# Font family, weight, colour and border all match the live profile banner. Pixel dimensions
		# scale with the responsive tile instead of swallowing a small three-column preview.
		style["font_border_thickness"] = roundi(float(style.get("font_border_thickness", 12)) \
			* clampf(tile_height / 76.0, 0.25, 1.0))
		if locked:
			style["font_color"] = Color(0.55, 0.55, 0.58)
		ProfileBannerTextFormatter.apply_to(label, style)
		label.add_theme_font_size_override("font_size", clampi(roundi(tile_height * 0.34), 10, 56))
		var avatar_frame: PanelContainer = button.get_meta(&"avatar_frame") as PanelContainer
		avatar_frame.custom_minimum_size.x = maxf(1.0, tile_height - 16.0)

## One live banner preview: current profile picture on the left and this banner's actual name in the
## player's saved banner typography. Locked previews retain the same structure but are disabled and
## greyed out.
func _build_banner_button(banner: Dictionary, locked: bool) -> Button:
	var id: StringName = banner["id"]
	var color: Color = banner["color"]
	var selected: bool = _profile().get_banner() == id

	var btn: Button = Button.new()
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.text = ""
	btn.disabled = locked
	btn.set_meta(&"banner_id", id)
	btn.set_meta(&"locked_banner", locked)

	# Fill keeps the banner's rarity tint ("color"); the frame uses the "border" override when present
	# (gold for the premium Exotic/Tournament banners), otherwise the same colour as the fill.
	var frame: Color = banner.get("border", color)
	var disabled_fill := Color(0.13, 0.13, 0.15)
	var disabled_border := Color(0.31, 0.31, 0.34)
	var fill: Color = disabled_fill if locked else (color.darkened(0.55) if selected else color.darkened(0.7))
	var border: Color = disabled_border if locked else (frame.lightened(0.3) if selected else frame)
	for state: String in ["normal", "pressed", "focus"]:
		btn.add_theme_stylebox_override(state, MenuStyle.banner_stylebox(fill, border))
	btn.add_theme_stylebox_override("hover", MenuStyle.banner_stylebox(color.darkened(0.55), frame.lightened(0.1)))
	btn.add_theme_stylebox_override("disabled", MenuStyle.banner_stylebox(disabled_fill, disabled_border))
	btn.tooltip_text = ("Locked — %s" % str(banner["label"])) if locked \
		else ("Current banner" if selected else "Use %s" % str(banner["label"]))

	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 8.0
	row.offset_top = 8.0
	row.offset_right = -8.0
	row.offset_bottom = -8.0
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 8)
	btn.add_child(row)
	var avatar_frame := PanelContainer.new()
	avatar_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	avatar_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	avatar_frame.add_theme_stylebox_override("panel",
		_landing_picture_style(disabled_border if locked else frame))
	row.add_child(avatar_frame)
	btn.set_meta(&"avatar_frame", avatar_frame)
	var avatar := TextureRect.new()
	avatar.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	avatar.stretch_mode = TextureRect.STRETCH_SCALE
	avatar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	avatar.modulate = Color(0.45, 0.45, 0.45) if locked else Color.WHITE
	avatar_frame.add_child(avatar)
	var label := Label.new()
	label.text = str(banner["label"])
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(label)
	btn.set_meta(&"banner_label", label)
	var pic_id: StringName = _profile().get_profile_picture()
	if pic_id != &"":
		_profile().get_picture_source_texture_async(pic_id, func(source: Texture2D) -> void:
			if is_instance_valid(avatar) and _profile().get_profile_picture() == pic_id:
				avatar.texture = null if source == null else ArtFocus.make_atlas(
					source, _profile().get_picture_focus(pic_id)))
	var bid: StringName = id
	if not locked:
		btn.pressed.connect(func() -> void: _profile().set_banner(bid))
	return btn

func _on_banner_changed(_banner_id: StringName) -> void:
	_refresh_landing_banner()
	_refresh_banner_row()
	_refresh_banner_text_preview_panel()

# ---------------------------------------------------------------------------
# Settings tab — Audio / Video / About / Help / Profile Manager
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

	# Video: opens the same live global/per-game settings panel used by the pause menu.
	var video_btn: Button = _make_setting_button("VIDEO")
	video_btn.pressed.connect(_open_video_settings)
	column.add_child(video_btn)

	# About: opens the About overlay (build details + credits) on top of this screen.
	var about_btn: Button = _make_setting_button("ABOUT")
	about_btn.pressed.connect(_open_about)
	column.add_child(about_btn)

	# Help: the whole Icons 101 hint script as a browsable reader, so the rules are reachable
	# without replaying the lesson that happens to explain them.
	var help_btn: Button = _make_setting_button("HELP")
	help_btn.pressed.connect(_open_help)
	column.add_child(help_btn)

	# Profile Manager: the sub-menu owning every WHOLE-PROFILE action — switch between the profiles
	# saved on this device, create one, export/import a portable copy, refresh from disk, delete.
	# These used to be four loose buttons here (Refresh / Export / Import / Delete), which only made
	# sense while a single profile existed; with several they all need a subject, so they moved to a
	# screen that shows the roster and acts on the profile selected in it.
	var manager_btn: Button = _make_setting_button("PROFILE MANAGER")
	manager_btn.pressed.connect(_open_profile_manager)
	column.add_child(manager_btn)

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

## Opens the global audio mixer as a modal over this screen. It frees itself on Close/Esc.
func _open_audio_settings() -> void:
	AudioSettingsPopup.open_over(self)

func _open_video_settings() -> void:
	var popup: MiniGameSettingsPopup = MiniGameSettingsPopup.new()
	add_child(popup)
	popup.open(_settings_game_id(), &"video")

func _settings_game_id() -> StringName:
	match game_context:
		DevCheats.Game.ICONS_TD: return &"td"
		DevCheats.Game.EMPIRE_ICON: return &"empire"
		DevCheats.Game.ICON_ARENA: return &"arena"
		DevCheats.Game.ICON_BRAWL: return &"brawl"
		_: return &"tcg"

## Opens the About overlay (build details + credits) as a full-screen panel on top of this screen.
## Its Back button / Escape emit back_requested, which frees the overlay and returns to Settings.
func _open_about() -> void:
	var about: AboutScreen = AboutScreen.new()
	# Set before add_child — AboutScreen builds its Build Details panel in _ready.
	about.game_context = game_context
	about.back_requested.connect(about.queue_free)
	add_child(about)

## Opens the fullscreen replay playback of one recorded match (Stats tab → Match History → WATCH
## REPLAY) on top of this screen. Same shape as _open_about: leaving the replay (the battle bar's
## ✕ → Leave, or Escape) emits back_requested, which frees the overlay and returns to the Stats tab.
func _open_replay(entry_id: String) -> void:
	var replay: ReplayPlaybackScreen = ReplayPlaybackScreen.new()
	replay.entry_id = entry_id
	replay.back_requested.connect(replay.queue_free)
	add_child(replay)

## Opens the Help reader (every tutorial hint, in order) as a full-screen panel on top of this
## screen. Same shape as _open_about: its BACK button / Escape emit back_requested, which frees the
## overlay and returns to Settings.
func _open_help() -> void:
	var help: HelpMenu = HelpMenu.new()
	help.back_requested.connect(help.queue_free)
	add_child(help)

## Opens the Profile Manager sub-menu as a full-screen panel on top of this screen. Its Back button
## / Escape emit back_requested, which frees the overlay and returns to Settings; anything it does
## that changes the ACTIVE profile (switch, import, create, deleting the one being played) comes back
## as active_profile_changed so the data-driven tabs are rebuilt for the new profile.
func _open_profile_manager() -> void:
	var manager := ProfileManagerScreen.new()
	manager.back_requested.connect(manager.queue_free)
	manager.active_profile_changed.connect(_rebuild_data_tabs)
	manager.tutorial_requested.connect(func() -> void: tutorial_requested.emit())
	add_child(manager)

## Rebuilds the data-driven tab pages (Profile landing + Stats) in place so a refresh — or a switch
## to a different profile — reflects the freshly loaded collection / doubloons at once. The
## Achievements tab refreshes via its own progress readout, the Gallery tab reads a folder rather
## than profile data, and the Settings tab holds no saved data, so none of the three is rebuilt —
## which also keeps the Profile Manager button alive across the rebuild.
func _rebuild_data_tabs() -> void:
	for index: int in [0, 1]:
		if index >= _tab_pages.size():
			continue
		# An unvisited lazy page holds no stale data; leave its placeholder alone and let first visit
		# build it from the newly active profile.
		if not _tab_page_built[index]:
			continue
		var old_page: Control = _tab_pages[index]
		var new_page: Control = _build_page(index)
		new_page.visible = (index == _active_tab)
		_tab_area.add_child(new_page)
		_tab_area.move_child(new_page, old_page.get_index())
		_tab_pages[index] = new_page
		old_page.queue_free()
	_layout_tab_pages()

func _build_compact_profile_actions() -> void:
	_compact_profile_actions = ScrollContainer.new()
	_compact_profile_actions.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_compact_profile_actions.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_compact_profile_actions.follow_focus = true
	_landing_page.add_child(_compact_profile_actions)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation",16)
	_compact_profile_actions.add_child(column)
	var kit = preload("res://shared/ui/design/kit.gd")
	_compact_profile_name = kit.label(_profile().get_username(),"heading")
	column.add_child(_compact_profile_name)
	for item in [["Profile picture",_landing_picture_button],["Banner text",_landing_name_button],["Banner colors",_landing_banner_button],["Board appearance",_landing_board_button]]:
		var source: Button = item[1]
		column.add_child(kit.button(item[0],func() -> void: source.pressed.emit()))
