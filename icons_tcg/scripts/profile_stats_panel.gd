## ProfileStatsPanel — the Stats tab of the Player Profile screen, extracted from
## PlayerProfileController. A self-building Control that renders the player's lifetime statistics
## as scrolling sections: a Stats summary beside WINS / LOSSES donut charts, a Creatures panel
## (slain + resurrected tables and donuts), Damage and Elements (by-element tables + donuts), and a
## full-width Special panel (specials played, gear by subclass, and self/enemy combat effects).
##
## Read-only: it reads StatsMgr (via the same /root/ lookup the host uses — resolved in _ready, once
## the panel is in the tree) plus the CurrencyMgr / CardCollectionMgr autoloads, and builds Controls.
## It owns no game state. Its one signal, replay_requested, is forwarded up from the Match History
## section that now LEADS the tab (see MatchHistoryPanel) — the host PlayerProfileController opens
## the fullscreen replay overlay. Constructed by PlayerProfileController._build_page and sized by
## its _layout_tab_pages like any other tab page.
class_name ProfileStatsPanel
extends Control

## Forwarded from the Match History section: the player wants to watch a recorded match.
signal replay_requested(entry_id: String)

## Campaign rarity tiers shown in the rarity donut, in order, with the bright tier colours used on
## the bounty posters (bronze / silver / gold / purple).
const STAT_TIERS: Array[Dictionary] = [
	{"id": "common", "label": "Common", "color": Color("#CD7F32")},
	{"id": "odd", "label": "Odd", "color": Color("#AAB2BD")},
	{"id": "rare", "label": "Rare", "color": Color("#E8B923")},
	{"id": "exotic", "label": "Exotic", "color": Color("#8E44AD")},
]

## Minimum height of the donut charts. Kept short so each charts column matches the height of the
## (shorter) stat panel beside it rather than towering over it.
const DONUT_MIN_HEIGHT: int = 130

## Gear subclasses surfaced (always, even at 0) in the Special section's Gear Equipped table.
const GEAR_SUBCLASSES: Array[String] = ["weapon", "shield", "armor", "amulet", "potion"]

## Gold used for panel titles (mirrors PlayerProfileController.HIGHLIGHT_GOLD).
const HIGHLIGHT_GOLD: Color = Color("#FFD24A")

## Reach StatsMgr through the scene tree rather than its global autoload identifier (its cyclic
## ProfileMgr-cluster dependency makes the compile-time global resolve non-deterministically). The
## /root/ lookup resolves at runtime — StatsMgr is always registered by the time this panel displays.
func _stats() -> Node:
	return get_node("/root/StatsMgr")

## Builds the scrolling Stats content into self once the panel is in the tree (so _stats() resolves).
func _ready() -> void:
	# The Stats tab carries several screenfuls, so it scrolls vertically. Horizontal scrolling is
	# disabled so the inner column is stretched to the tab width (no side spill).
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)

	var margin: MarginContainer = MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_bottom", 24)
	scroll.add_child(margin)

	var column: VBoxContainer = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 24)
	margin.add_child(column)

	# Match History leads the tab: it is the only section about matches you actually played rather
	# than lifetime totals, and the one with something to DO (Watch Replay). It buried itself at the
	# bottom behind five sections of aggregates. Paginated at MatchHistoryPanel.PAGE_SIZE so putting
	# it first cannot push the aggregates a screen down. The replay overlay is opened by the host
	# profile controller.
	var history: MatchHistoryPanel = MatchHistoryPanel.new()
	history.replay_requested.connect(func(entry_id: String) -> void: replay_requested.emit(entry_id))
	column.add_child(history)

	# Then the lifetime aggregates: Stats, Creatures, Damage, Elements — each a 3 : 2 split of a
	# stat panel (left 60%) beside its donut charts (right 40%) — and the full-width Special panel.
	column.add_child(_build_stats_section())
	column.add_child(_build_creatures_section())
	column.add_child(_build_damage_section())
	column.add_child(_build_elements_section())
	column.add_child(_build_special_panel())

## Wraps a left stat panel (60%) and a right charts column (40%) into the shared 3 : 2 split used
## by every section of the Stats tab.
func _build_section_split(left_panel: Control, right_charts: Control) -> Control:
	var split := BoxContainer.new()
	split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 24)

	left_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_panel.size_flags_stretch_ratio = 3.0
	split.add_child(left_panel)

	right_charts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_charts.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_charts.size_flags_stretch_ratio = 2.0
	split.add_child(right_charts)
	var fit := func() -> void: split.vertical = minf(split.size.x,get_viewport_rect().size.x) < 840 if is_inside_tree() else split.vertical
	split.resized.connect(fit);fit.call_deferred()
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
	grid.add_theme_constant_override("h_separation", 16)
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
	style.content_margin_left = 16
	style.content_margin_right = 16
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
		# ...all seasons: this is a lifetime record, not an unlock track. Each season keeps its own
		# tier counters now, so asking for the bare tier would silently report Season 25 alone.
		var count: int = _stats().get_campaign_wins_all_seasons(tier["id"]) if is_wins \
			else _stats().get_campaign_losses_all_seasons(tier["id"])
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
	cap.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cap.add_theme_font_size_override("font_size", 22)
	cap.add_theme_color_override("font_color", caption_color)
	box.add_child(cap)
	box.add_child(body)
	return box

## A right-hand charts column made of donut rows. Each entry in `rows` is an Array of donut specs
## ({"title", "total", "segments", "accent"}); every row becomes a horizontal pair of titled
## donuts (Creatures uses two rows — Slain then Resurrected; Damage/Elements use one).
func _build_donut_charts(rows: Array) -> Control:
	var col: VBoxContainer = VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 18)
	for row_specs: Array in rows:
		var row := BoxContainer.new()
		var fit := func() -> void: row.vertical = minf(row.size.x,get_viewport_rect().size.x) < 700 if is_inside_tree() else row.vertical
		row.resized.connect(fit);fit.call_deferred()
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
	style.content_margin_left = 16
	style.content_margin_right = 16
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
	name_lbl.add_theme_font_size_override("font_size", 24)
	name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_lbl.add_theme_color_override("font_color", accent)
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_lbl)
	var count_lbl: Label = Label.new()
	count_lbl.text = str(total)
	count_lbl.add_theme_font_size_override("font_size", 24)
	count_lbl.add_theme_color_override("font_color", accent)
	count_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(count_lbl)
	return row

## One donut segment per ElementType, in element order, tinted with that element's colour. Zero
## values draw nothing (the donut shows an empty ring), so a fresh profile still renders cleanly.
func _element_segments(data: Dictionary) -> Array:
	var segments: Array = []
	for element: int in Constants.ElementType.values():
		if element == Constants.ElementType.NONE:
			continue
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
		if element == Constants.ElementType.NONE:
			continue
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

## The full-width Special panel at the bottom of the Stats tab.
func _build_special_panel() -> Control:
	var built: Dictionary = _build_titled_panel("Special")
	var content: VBoxContainer = built["content"]

	# Specials played sits on its own row above the gear breakdown.
	var top_grid: GridContainer = GridContainer.new()
	top_grid.columns = 2
	top_grid.add_theme_constant_override("h_separation", 16)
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
	grid.add_theme_constant_override("h_separation", 16)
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

## A 3-column table — category | Self | Enemies — for Dodges, Stuns (in turns), Steals and Gear
## wrecked. The last two are the pair worth reading together: what you took vs. what you broke.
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
	_add_self_enemy_row(grid, "Gear wrecked", _stats().get_gear_destroyed_self(),
		_stats().get_gear_destroyed_enemy(), muted)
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
	lbl.add_theme_font_size_override("font_size", 24)
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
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
	style.content_margin_left = 16
	style.content_margin_right = 16
	style.content_margin_top = 16
	style.content_margin_bottom = 16
	panel.add_theme_stylebox_override("panel", style)

	var content: VBoxContainer = VBoxContainer.new()
	content.add_theme_constant_override("separation", 14)
	panel.add_child(content)

	var header: Label = Label.new()
	header.text = title_text
	header.add_theme_font_size_override("font_size", 24)
	header.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	header.add_theme_color_override("font_color", HIGHLIGHT_GOLD)
	content.add_child(header)

	return {"panel": panel, "content": content}

## Appends a label/value pair as one row of the summary grid.
func _add_stat_row(grid: GridContainer, label_text: String, value_text: String) -> void:
	var name_lbl: Label = Label.new()
	name_lbl.text = label_text
	name_lbl.add_theme_font_size_override("font_size", 18)
	name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.add_theme_color_override("font_color", Color(0.8, 0.8, 0.85))
	grid.add_child(name_lbl)

	var value_lbl: Label = Label.new()
	value_lbl.text = value_text
	value_lbl.add_theme_font_size_override("font_size", 18)
	value_lbl.add_theme_color_override("font_color", Color.WHITE)
	value_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_lbl.size_flags_horizontal = Control.SIZE_SHRINK_END
	grid.add_child(value_lbl)

## Appends one table cell label, coloured and aligned. Right-aligned cells expand to push their
## number to the column's right edge.
func _add_table_cell(grid: GridContainer, text: String, color: Color, align: HorizontalAlignment, font_size: int) -> void:
	var label: Label = Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", mini(18,font_size))
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_color_override("font_color", color)
	label.horizontal_alignment = align
	if align == HORIZONTAL_ALIGNMENT_RIGHT:
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(label)
