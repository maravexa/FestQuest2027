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

## Placeholder icon shown on the left of every achievement row until per-achievement art exists.
const ACHIEVEMENT_ICON_PATH: String = "res://assets/icons/icon_sword_melee.png"

## Height of one achievement row: tall enough for the big title (top third) over the wrapped
## "how to unlock" description (bottom two thirds).
const ACHIEVEMENT_ROW_HEIGHT: int = 110

## The achievement roster, in display order. Each entry is the bold all-caps `title` shown on the
## top third of its row over the `description` of how to unlock it on the bottom two thirds.
const ACHIEVEMENTS: Array[Dictionary] = [
	{"title": "Oddball", "description": "Unlock Season 25 Odd Bounties in Campaign mode"},
	{"title": "Rare Bird", "description": "Unlock Season 25 Rare Bounties in Campaign mode"},
	{"title": "Born to the Purple", "description": "Unlock Season 25 Exotic Bounties in Campaign mode"},
	{"title": "Enter the Arena", "description": "Unlock Season 25 Tournament Bounties in Campaign mode"},
	{"title": "Grand Champion", "description": "Win a Season 25 Tournament Bounty in Campaign mode"},
	{"title": "First Blood", "description": "Win a campaign game in any difficulty"},
	{"title": "The 100", "description": "Win 100 Campaign games in any difficulty"},
	{"title": "Over 9000", "description": "Deal 9001 cumulative lifetime damage"},
	{"title": "Card Collector", "description": "Unlock every Season 25 card"},
	{"title": "Burnanator", "description": "Inflict 100 Burn pips"},
	{"title": "Frosty", "description": "Inflict 100 Freeze pips"},
	{"title": "Sparky", "description": "Inflict 100 Shock pips"},
	{"title": "Aqua Tofana", "description": "Inflict 100 Poison pips"},
	{"title": "Shredder", "description": "Inflict 100 Shred pips"},
	{"title": "Sabrina", "description": "Inflict 100 Hex pips"},
	{"title": "The Doctor", "description": "Heal 100 HP"},
	{"title": "Team Edward", "description": "Inflict 100 Sanguine pips"},
	{"title": "What a Stunner", "description": "Inflict 100 turns worth of stuns"},
	{"title": "You Can't Win 'Em All", "description": "Lose a campaign match"},
	{"title": "Commoner", "description": "Collect all Season 25 common cards"},
	{"title": "Odd One Out", "description": "Collect all Season 25 odd cards"},
	{"title": "I Like My Cards Rare", "description": "Collect all Season 25 rare cards"},
	{"title": "Collector Exotica", "description": "Collect all Season 25 Exotic cards"},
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

func _ready() -> void:
	MenuStyle.apply_black_background(self)
	_build_ui()
	_tab_area.resized.connect(_layout_tab_pages)
	_layout_tab_pages.call_deferred()
	# Deleting the profile (from Settings) closes this screen; the host ProfileBar then drops
	# back to its first-run prompt. Picking a new picture refreshes the full-res preview.
	_profile().profile_deleted.connect(func() -> void: back_requested.emit())
	_profile().profile_picture_changed.connect(_on_picture_changed)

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
		btn.pressed.connect(func() -> void: _profile().set_profile_picture(cid))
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
	var pic_id: StringName = _profile().get_profile_picture()
	_profile_pic_preview.texture = CardDatabase.get_card_texture(pic_id) if pic_id != &"" else null

func _on_picture_changed(_card_id: StringName) -> void:
	_refresh_pic_preview()

# ---------------------------------------------------------------------------
# Stats tab — a left "Stats" panel (60%) with the summary + campaign table, beside a right
# charts panel (40%) with a 2×2 grid of rarity/faction win/loss donut charts.
# ---------------------------------------------------------------------------

func _build_stats_page() -> Control:
	var page: Control = Control.new()

	# The Stats tab now carries more than one screenful, so it scrolls vertically. Horizontal
	# scrolling is disabled so the inner column is stretched to the tab width (no side spill).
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

	# Top row, unchanged: the summary + campaign table on the left (60%), the win/loss donut
	# charts on the right (40%), via a 3 : 2 stretch split.
	var split: HBoxContainer = HBoxContainer.new()
	split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 24)
	column.add_child(split)

	var left_panel: Control = _build_stats_summary_panel()
	left_panel.size_flags_stretch_ratio = 3.0
	split.add_child(left_panel)

	var right_panel: Control = _build_charts_panel()
	right_panel.size_flags_stretch_ratio = 2.0
	split.add_child(right_panel)

	# Detail breakdowns below the fold.
	column.add_child(_build_damage_panel())
	column.add_child(_build_creatures_panel())
	column.add_child(_build_elemental_effects_panel())

	return page

## Builds the left "Stats" panel: the summary rows, the total matches played, and the campaign
## wins/losses table by rarity.
func _build_stats_summary_panel() -> Control:
	var built: Dictionary = _build_titled_panel("Stats")
	var panel: PanelContainer = built["panel"]
	var content: VBoxContainer = built["content"]

	# Summary rows, ending with the total matches played sitting just above the table.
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

	# Push the win/loss table to the bottom of the panel.
	var spacer: Control = Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(spacer)

	# Horizontal border between the summary stats above and the win/loss table below.
	content.add_child(HSeparator.new())

	content.add_child(_build_campaign_table())
	return panel

## Builds the campaign wins/losses table: a (blank) | Win N | Loss N title line over one row per
## rarity tier (the rarity name and its win/loss counts all in that tier's colour). The title
## line carries the grand totals — "Win N" in dark green, "Loss N" in dark red.
func _build_campaign_table() -> Control:
	var grid: GridContainer = GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 40)
	grid.add_theme_constant_override("v_separation", 10)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	# Title line: blank rarity column, then the grand totals coloured like their charts factions —
	# wins in Trashfighters green, losses in Imperial Legion red.
	var win_color: Color = Constants.GUILD_FILL_COLORS[Constants.GuildFaction.TRASHFIGHTERS]
	var loss_color: Color = Constants.GUILD_FILL_COLORS[Constants.GuildFaction.IMPERIAL_LEGION]
	_add_table_cell(grid, "", Color(0.7, 0.7, 0.78), HORIZONTAL_ALIGNMENT_LEFT, 26)
	_add_table_cell(grid, "Win %d" % _stats().get_total_campaign_wins(), win_color, HORIZONTAL_ALIGNMENT_RIGHT, 26)
	_add_table_cell(grid, "Loss %d" % _stats().get_total_campaign_losses(), loss_color, HORIZONTAL_ALIGNMENT_RIGHT, 26)

	for tier: Dictionary in STAT_TIERS:
		var tier_id: String = tier["id"]
		var tier_color: Color = tier["color"]
		_add_table_cell(grid, tier["label"], tier_color, HORIZONTAL_ALIGNMENT_LEFT, 30)
		_add_table_cell(grid, str(_stats().get_campaign_wins(tier_id)), tier_color, HORIZONTAL_ALIGNMENT_RIGHT, 30)
		_add_table_cell(grid, str(_stats().get_campaign_losses(tier_id)), tier_color, HORIZONTAL_ALIGNMENT_RIGHT, 30)

	return grid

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

	var header: Label = Label.new()
	header.text = title
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header.add_theme_font_size_override("font_size", 32)
	header.add_theme_color_override("font_color", accent)
	content.add_child(header)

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
	donut.custom_minimum_size = Vector2(0, 180)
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
	donut.custom_minimum_size = Vector2(0, 180)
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
# Detail breakdown panels (damage / creatures / elemental effects)
# ---------------------------------------------------------------------------

## Damage dealt vs taken, broken out by element, with a Total row. Each element row is tinted
## with that element's colour.
func _build_damage_panel() -> Control:
	var built: Dictionary = _build_titled_panel("Damage by Element")
	var content: VBoxContainer = built["content"]
	content.add_child(_build_element_table(
		"Dealt", "Taken",
		_stats().get_damage_dealt_by_element(), _stats().get_damage_taken_by_element(),
		_stats().get_total_damage_dealt(), _stats().get_total_damage_taken()))
	return built["panel"]

## Elemental effects inflicted on enemies vs taken from enemies, broken out by element. The row
## (element name and both counts) is tinted with the element's colour, per the design.
func _build_elemental_effects_panel() -> Control:
	var built: Dictionary = _build_titled_panel("Elemental Effects")
	var content: VBoxContainer = built["content"]
	content.add_child(_build_element_table(
		"Inflicted", "Taken",
		_stats().get_elements_inflicted(), _stats().get_elements_taken(),
		_stats().get_total_elements_inflicted(), _stats().get_total_elements_taken()))
	return built["panel"]

## A 3-column table — Element | left count | right count — with one row per element that has any
## value (tinted with the element colour) and a white Total row. Shared by the damage and
## elemental-effects panels.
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

	var element_names: Array = Constants.ElementType.keys()
	for element: int in Constants.ElementType.values():
		var left_val: int = int(left_data.get(element, 0))
		var right_val: int = int(right_data.get(element, 0))
		if left_val == 0 and right_val == 0:
			continue
		var color: Color = _readable_on_dark(Constants.ELEMENT_COLORS.get(element, Color.WHITE))
		_add_table_cell(grid, str(element_names[element]).capitalize(), color, HORIZONTAL_ALIGNMENT_LEFT, 24)
		_add_table_cell(grid, str(left_val), color, HORIZONTAL_ALIGNMENT_RIGHT, 24)
		_add_table_cell(grid, str(right_val), color, HORIZONTAL_ALIGNMENT_RIGHT, 24)

	_add_table_cell(grid, "Total", Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, 24)
	_add_table_cell(grid, str(left_total), Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT, 24)
	_add_table_cell(grid, str(right_total), Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT, 24)
	return grid

## Creatures slain (the player's kills vs losses, by rarity and class) and creatures the player
## has resurrected (by class).
func _build_creatures_panel() -> Control:
	var built: Dictionary = _build_titled_panel("Creatures")
	var content: VBoxContainer = built["content"]

	content.add_child(_make_subheading("Slain"))
	content.add_child(_build_slain_table())
	content.add_child(HSeparator.new())
	content.add_child(_make_subheading("Resurrected"))
	content.add_child(_build_resurrected_table())
	return built["panel"]

## A 3-column table — category | Enemy | Ally — listing creatures slain by rarity (tinted with
## the rarity colour) then by class (Icon / Minion), with a white Total row. "Enemy" is the
## player's kills; "Ally" is the player's losses.
func _build_slain_table() -> Control:
	var grid: GridContainer = GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 40)
	grid.add_theme_constant_override("v_separation", 8)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var header_color: Color = Color(0.7, 0.7, 0.78)
	_add_table_cell(grid, "", header_color, HORIZONTAL_ALIGNMENT_LEFT, 22)
	_add_table_cell(grid, "Enemy", header_color, HORIZONTAL_ALIGNMENT_RIGHT, 22)
	_add_table_cell(grid, "Ally", header_color, HORIZONTAL_ALIGNMENT_RIGHT, 22)

	var enemy_rarity: Dictionary = _stats().get_enemy_slain_by_rarity()
	var ally_rarity: Dictionary = _stats().get_ally_slain_by_rarity()
	var rarity_names: Array = Constants.Rarity.keys()
	for rarity: int in Constants.Rarity.values():
		var color: Color = _readable_on_dark(Constants.RARITY_COLORS.get(rarity, Color.WHITE))
		_add_table_cell(grid, str(rarity_names[rarity]).capitalize(), color, HORIZONTAL_ALIGNMENT_LEFT, 24)
		_add_table_cell(grid, str(int(enemy_rarity.get(rarity, 0))), color, HORIZONTAL_ALIGNMENT_RIGHT, 24)
		_add_table_cell(grid, str(int(ally_rarity.get(rarity, 0))), color, HORIZONTAL_ALIGNMENT_RIGHT, 24)

	var enemy_class: Dictionary = _stats().get_enemy_slain_by_class()
	var ally_class: Dictionary = _stats().get_ally_slain_by_class()
	for cls: int in [Constants.CardClass.ICON, Constants.CardClass.MINION]:
		var label: String = "Icon" if cls == Constants.CardClass.ICON else "Minion"
		var color: Color = Color(0.82, 0.82, 0.9)
		_add_table_cell(grid, label, color, HORIZONTAL_ALIGNMENT_LEFT, 24)
		_add_table_cell(grid, str(int(enemy_class.get(cls, 0))), color, HORIZONTAL_ALIGNMENT_RIGHT, 24)
		_add_table_cell(grid, str(int(ally_class.get(cls, 0))), color, HORIZONTAL_ALIGNMENT_RIGHT, 24)

	_add_table_cell(grid, "Total", Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, 24)
	_add_table_cell(grid, str(_stats().get_total_enemy_slain()), Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT, 24)
	_add_table_cell(grid, str(_stats().get_total_ally_slain()), Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT, 24)
	return grid

## A 2-column table of creatures the player has resurrected: Icons, Minions, then a white Total.
func _build_resurrected_table() -> Control:
	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 40)
	grid.add_theme_constant_override("v_separation", 8)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var by_class: Dictionary = _stats().get_resurrected_by_class()
	var muted: Color = Color(0.82, 0.82, 0.9)
	_add_table_cell(grid, "Icons", muted, HORIZONTAL_ALIGNMENT_LEFT, 24)
	_add_table_cell(grid, str(int(by_class.get(Constants.CardClass.ICON, 0))), muted, HORIZONTAL_ALIGNMENT_RIGHT, 24)
	_add_table_cell(grid, "Minions", muted, HORIZONTAL_ALIGNMENT_LEFT, 24)
	_add_table_cell(grid, str(int(by_class.get(Constants.CardClass.MINION, 0))), muted, HORIZONTAL_ALIGNMENT_RIGHT, 24)
	_add_table_cell(grid, "Total", Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, 24)
	_add_table_cell(grid, str(_stats().get_total_resurrected()), Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT, 24)
	return grid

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
# Achievements tab — a scrolling list of achievement rows, each a button with the placeholder
# icon on the left, a bold all-caps title on the top third, and how to unlock it below.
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

	for entry: Dictionary in ACHIEVEMENTS:
		column.add_child(_make_achievement_button(entry["title"], entry["description"]))

	return page

## One achievement row: a full-width menu-styled button carrying the placeholder icon on the left
## and a two-line text column on the right — the bold, all-caps title across the top third over the
## smaller unlock description across the bottom two thirds. The overlaid content is mouse-transparent
## so the whole row reads (and hovers) as a single button.
func _make_achievement_button(title: String, description: String) -> Button:
	var btn: Button = Button.new()
	MenuStyle.style_menu_button(btn, 22, 0, ACHIEVEMENT_ROW_HEIGHT)
	# style_menu_button shrink-centres the button; the rows fill the column width instead.
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(0, ACHIEVEMENT_ROW_HEIGHT)
	btn.focus_mode = Control.FOCUS_NONE

	# Inset the content inside the button's border, then lay out icon + text left-to-right.
	var pad: MarginContainer = MarginContainer.new()
	pad.set_anchors_preset(Control.PRESET_FULL_RECT)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_theme_constant_override("margin_left", 16)
	pad.add_theme_constant_override("margin_right", 16)
	pad.add_theme_constant_override("margin_top", 10)
	pad.add_theme_constant_override("margin_bottom", 10)
	btn.add_child(pad)

	var row: HBoxContainer = HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 18)
	pad.add_child(row)

	# Square placeholder icon, kept as a fixed-width column on the left.
	var icon: TextureRect = TextureRect.new()
	icon.texture = load(ACHIEVEMENT_ICON_PATH)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(ACHIEVEMENT_ROW_HEIGHT - 20, 0)
	icon.size_flags_vertical = Control.SIZE_EXPAND_FILL
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(icon)

	# Title (top third) over description (bottom two thirds), split by stretch ratio.
	var text_col: VBoxContainer = VBoxContainer.new()
	text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	text_col.add_theme_constant_override("separation", 2)
	text_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(text_col)

	var title_lbl: Label = Label.new()
	title_lbl.text = title.to_upper()
	title_lbl.add_theme_font_size_override("font_size", 30)
	title_lbl.add_theme_color_override("font_color", HIGHLIGHT_GOLD)
	# A thick text outline fakes a bold weight over the engine's regular font.
	title_lbl.add_theme_constant_override("outline_size", 4)
	title_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	title_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	title_lbl.size_flags_stretch_ratio = 1.0
	title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_col.add_child(title_lbl)

	var desc_lbl: Label = Label.new()
	desc_lbl.text = description
	desc_lbl.add_theme_font_size_override("font_size", 20)
	desc_lbl.add_theme_color_override("font_color", Color(0.8, 0.8, 0.85))
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	desc_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	desc_lbl.size_flags_stretch_ratio = 2.0
	desc_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_col.add_child(desc_lbl)

	return btn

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
		+ "This cannot be undone.") % _profile().get_username()
	dialog.ok_button_text = "Delete Forever"
	dialog.get_cancel_button().text = "Cancel"
	add_child(dialog)
	dialog.confirmed.connect(_profile().delete_active_profile)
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
