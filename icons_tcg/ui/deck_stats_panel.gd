## DeckStatsPanel — the Deck Builder's "Deck Stats" tab: the balance-audit deck metrics
## (docs/S25_EXOTIC_BALANCE_AUDIT.md §7, computed live by TCGDeckMetrics) charted for one deck,
## with an optional second deck overlaid everywhere for a head-to-head comparison. Deck A defaults
## to the working deck being built, so the tab is a live magnifier on the builder — every metric
## recomputes from current game data on every refresh (host calls refresh() when the working deck
## changes while this panel is visible).
##
## Reading order, most-important first:
##   1. Pillar profile — the nine-axis identity windrose + value table, then the same pillars as
##      bars (the windrose carries the deck's SHAPE, the bars let one pillar be read and ranked)
##   2. Headline KPIs — damage/phase, turns to deploy, median hit, resist retention, each a small
##      horizontal bar chart scaled against the shipped Exotic cohort
##   3. Composition — class / rarity / living-type share bars
##   4. Offense — attack damage by element as a donut per deck (+ melee share)
##   5. Tempo — spawn-cost curve
##   6. Keyword tech — the five bucket counts
##   7. Survivability — mean survival % per incoming element (melee)
##
## Deck sources: the live working deck, the player's saved decks (DeckMgr), and the shipped
## DeckDefinition .tres groups the host passes in (the Deck Editor's DECK_DIRS).
##
## Series colours are each deck's OWN GUILD colour, so a chart reads as "Mages Guild vs Imperial
## Legion" rather than as an arbitrary gold/cyan pair. Because two decks can share a faction (or
## wear near-identical guild colours), TCGDeckMetrics.deck_series_colors falls back down a chain —
## faction colour → that faction's ALT → the furthest fixed contrast colour — until the two clear a
## perceptual-distance floor. Every chart still pairs them with a legend, so colour is never the
## only identity channel.
class_name DeckStatsPanel
extends VBoxContainer

signal back_requested

## Fallbacks used before any deck is resolved (empty pickers) and for the header chips at build time.
const DECK_A_COLOR: Color = Color("#FFC23B")
const DECK_B_COLOR: Color = Color("#4FC3F7")
const TITLE_GOLD: Color = Color("#FFC23B")
const SOFT_LABEL: Color = Color(0.82, 0.82, 0.9)

## The resolved per-deck series colours for the current refresh (see TCGDeckMetrics).
var _color_a: Color = DECK_A_COLOR
var _color_b: Color = DECK_B_COLOR
## Header swatches, recoloured each refresh so the pickers advertise the series colours in use.
var _chip_a: ColorRect = null
var _chip_b: ColorRect = null

## Class-mix segment colours (Icons carry the deck, so they wear the gold).
const CLASS_COLORS: Dictionary = {
	"icons": Color("#FFC23B"), "minions": Color("#6FA8DC"),
	"gear": Color("#B58B5A"), "specials": Color("#AA44FF"),
}
const LIVING_COLORS: Dictionary = {
	"living": Color("#66BB44"), "undead": Color("#8A5FBF"), "mech": Color("#9AA7B8"),
}

## Shipped-deck directories to list in the pickers: Array of {"path": String, "label": String}.
## Set by the host before add_child() (the Deck Builder passes its DECK_DIRS).
var deck_dirs: Array = []

## Returns the live working deck's card-id Array. Set by the host; refresh() re-reads it, which is
## what makes the "Current Deck" source realtime.
var working_deck_provider: Callable = Callable()

## Label for the working-deck picker entry (the host sets which tab's deck feeds it).
var working_deck_label: String = "Current Deck (live)"

var _picker_a: OptionButton = null
var _picker_b: OptionButton = null
## Per picker item, parallel to its items: {"kind": "current"|"saved"|"file"|"", "ref": String}.
## Separators and placeholders carry kind "".
var _entries_a: Array[Dictionary] = []
var _entries_b: Array[Dictionary] = []
var _status_label: Label = null
var _content: VBoxContainer = null

func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 8)
	_build_header()

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(scroll)

	_content = VBoxContainer.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 16)
	scroll.add_child(_content)
	# Sources are NOT listed here: enumerating every shipped deck belongs to the moment the tab is
	# actually opened (the host calls refresh_sources() then), not to the builder's initial load.

# ---------------------------------------------------------------------------
# Header: Back + title + the two deck pickers
# ---------------------------------------------------------------------------

func _build_header() -> void:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 10)
	add_child(row)

	var back_btn := Button.new()
	back_btn.text = "◀ Back"
	MenuStyle.style_menu_button(back_btn, 15, 0, 36)
	MenuStyle.style_exit_button(back_btn)
	back_btn.pressed.connect(func() -> void: back_requested.emit())
	row.add_child(back_btn)

	var title := Label.new()
	title.text = "Deck Stats"
	title.add_theme_font_size_override("font_size", UITouch.font_px(28))
	title.add_theme_color_override("font_color", TITLE_GOLD)
	row.add_child(title)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	var caption_a: Control = _make_picker_caption("Deck", DECK_A_COLOR)
	_chip_a = caption_a.get_child(0) as ColorRect
	row.add_child(caption_a)
	_picker_a = ThemedDropdown.make(&"tcg_menu")
	_picker_a.custom_minimum_size = Vector2(240, 0)
	_picker_a.add_theme_font_size_override("font_size", UITouch.font_px(18))
	_picker_a.item_selected.connect(func(_i: int) -> void: refresh())
	row.add_child(_picker_a)

	var caption_b: Control = _make_picker_caption("Compare with", DECK_B_COLOR)
	_chip_b = caption_b.get_child(0) as ColorRect
	row.add_child(caption_b)
	_picker_b = ThemedDropdown.make(&"tcg_menu")
	_picker_b.custom_minimum_size = Vector2(240, 0)
	_picker_b.add_theme_font_size_override("font_size", UITouch.font_px(18))
	_picker_b.item_selected.connect(func(_i: int) -> void: refresh())
	row.add_child(_picker_b)

	_status_label = Label.new()
	_status_label.add_theme_font_size_override("font_size", UITouch.font_px(20))
	_status_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	add_child(_status_label)

func _make_picker_caption(text: String, accent: Color) -> Control:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 5)
	var chip := ColorRect.new()
	chip.color = accent
	chip.custom_minimum_size = Vector2(12, 12)
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.add_child(chip)
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", UITouch.font_px(18))
	label.add_theme_color_override("font_color", SOFT_LABEL)
	box.add_child(label)
	return box

## Rebuilds both pickers from the current sources (working deck, saved decks, shipped groups),
## preserving each picker's selection by identity where possible. Call when saved decks or shipped
## files may have changed; the host calls it on tab entry.
func refresh_sources() -> void:
	var keep_a: Dictionary = _selected_entry(_picker_a, _entries_a)
	var keep_b: Dictionary = _selected_entry(_picker_b, _entries_b)
	_fill_picker(_picker_a, _entries_a, false)
	_fill_picker(_picker_b, _entries_b, true)
	_select_entry(_picker_a, _entries_a, keep_a)
	_select_entry(_picker_b, _entries_b, keep_b)
	refresh()

func _fill_picker(picker: OptionButton, entries: Array[Dictionary], is_compare: bool) -> void:
	picker.clear()
	entries.clear()
	if is_compare:
		picker.add_item("None")
		entries.append({"kind": "", "ref": ""})
	if working_deck_provider.is_valid():
		picker.add_item(working_deck_label)
		entries.append({"kind": "current", "ref": ""})
	var saved: Array = DeckMgr.get_all_decks()
	if not saved.is_empty():
		picker.add_separator("Saved Decks")
		entries.append({"kind": "", "ref": ""})
		for deck: DeckDefinition in saved:
			picker.add_item("   %s" % deck.deck_name)
			entries.append({"kind": "saved", "ref": deck.deck_name})
	for dir_info: Dictionary in deck_dirs:
		var dir_path: String = dir_info["path"]
		var files: PackedStringArray = TCGDeckMetrics.list_deck_files(dir_path)
		if files.is_empty():
			continue
		picker.add_separator(String(dir_info["label"]))
		entries.append({"kind": "", "ref": ""})
		for fname: String in files:
			var full: String = dir_path + fname
			var deck: DeckDefinition = load(full) as DeckDefinition
			var dname: String = deck.deck_name if deck != null and not deck.deck_name.is_empty() else fname
			picker.add_item("   %s" % dname)
			entries.append({"kind": "file", "ref": full})
	if picker.item_count == 0:
		picker.add_item("No decks available")
		entries.append({"kind": "", "ref": ""})
	picker.select(0)

func _selected_entry(picker: OptionButton, entries: Array[Dictionary]) -> Dictionary:
	if picker == null or picker.selected < 0 or picker.selected >= entries.size():
		return {}
	return entries[picker.selected]

func _select_entry(picker: OptionButton, entries: Array[Dictionary], target: Dictionary) -> void:
	if target.is_empty() or String(target.get("kind", "")).is_empty():
		return
	for i: int in range(entries.size()):
		if entries[i].get("kind") == target.get("kind") and entries[i].get("ref") == target.get("ref"):
			picker.select(i)
			return

# ---------------------------------------------------------------------------
# Analysis
# ---------------------------------------------------------------------------

## Resolves a picker entry into an analysis row (+ display name), or {} for None / separators.
func _analyze_entry(entry: Dictionary) -> Dictionary:
	match String(entry.get("kind", "")):
		"current":
			if not working_deck_provider.is_valid():
				return {}
			var row: Dictionary = TCGDeckMetrics.analyze_ids(working_deck_provider.call(), CardDatabase)
			row["deck_name"] = working_deck_label
			return row
		"saved":
			var deck: DeckDefinition = DeckMgr.get_deck(StringName(String(entry["ref"])))
			return {} if deck == null else TCGDeckMetrics.analyze_deck("", deck, CardDatabase)
		"file":
			var res: DeckDefinition = load(String(entry["ref"])) as DeckDefinition
			return {} if res == null else TCGDeckMetrics.analyze_deck("", res, CardDatabase)
	return {}

## Recomputes everything from the current picker selections and rebuilds the charts.
func refresh() -> void:
	if _content == null:
		return
	var row_a: Dictionary = _analyze_entry(_selected_entry(_picker_a, _entries_a))
	var row_b: Dictionary = _analyze_entry(_selected_entry(_picker_b, _entries_b))
	for child: Node in _content.get_children():
		child.queue_free()
	if row_a.is_empty():
		_status_label.text = "Pick a deck to analyze."
		return
	_resolve_series_colors(row_a, row_b)
	_status_label.text = _legality_line(row_a, row_b)
	_build_pillar_section(row_a, row_b)
	_build_kpi_section(row_a, row_b)
	_build_composition_section(row_a, row_b)
	_build_offense_section(row_a, row_b)
	_build_tempo_section(row_a, row_b)
	_build_keyword_section(row_a, row_b)
	_build_survival_section(row_a, row_b)

## Each deck wears its dominant guild's colour; if the two land too close to tell apart (commonly
## when both decks are the same faction), deck B steps down the fallback chain. Also repaints the
## header chips so the pickers show which colour each deck is wearing this refresh.
func _resolve_series_colors(row_a: Dictionary, row_b: Dictionary) -> void:
	var faction_a: int = int(row_a.get("faction", -1))
	if row_b.is_empty():
		_color_a = TCGDeckMetrics.faction_series_color(faction_a)
		_color_b = DECK_B_COLOR
	else:
		var pair: Array[Color] = TCGDeckMetrics.deck_series_colors(
			faction_a, int(row_b.get("faction", -1)))
		_color_a = pair[0]
		_color_b = pair[1]
	if _chip_a != null:
		_chip_a.color = _color_a
	if _chip_b != null:
		_chip_b.color = _color_b

func _legality_line(row_a: Dictionary, row_b: Dictionary) -> String:
	var line: String = _one_legality(row_a)
	if not row_b.is_empty():
		line += "      vs      " + _one_legality(row_b)
	return line

func _one_legality(row: Dictionary) -> String:
	var legality: Dictionary = row.get("legality", {})
	var errors: int = (legality.get("errors", []) as Array).size() \
		+ (legality.get("builder_errors", []) as Array).size()
	var verdict: String = "legal" if bool(legality.get("valid", false)) else "%d issue%s" % [
		errors, "" if errors == 1 else "s"]
	return "%s — %d cards (%d unique) · %s" % [String(row.get("deck_name", "Deck")),
		int(row.get("card_count", 0)), int(row.get("unique_cards", 0)), verdict]

# ---------------------------------------------------------------------------
# Sections
# ---------------------------------------------------------------------------

## 1. The identity windrose over the nine pillars, beside a per-pillar value table. Spokes are
## scaled to the Exotic cohort ceilings (shared axis meaning with the builder's pillar strip),
## stretched where a deck exceeds them so nothing clips.
func _build_pillar_section(row_a: Dictionary, row_b: Dictionary) -> void:
	var values_a: Array[float] = TCGDeckMetrics.pillar_values(row_a)
	var values_b: Array[float] = []
	if not row_b.is_empty():
		values_b = TCGDeckMetrics.pillar_values(row_b)
	var ceilings: Array[float] = TCGDeckMetrics.reference_ceilings(CardDatabase)

	var axes: Array = []
	var axis_max: Array = []
	for i: int in range(TCGDeckMetrics.PILLARS.size()):
		axes.append(String(TCGDeckMetrics.PILLARS[i]["label"]))
		var m: float = ceilings[i] if i < ceilings.size() else 1.0
		m = maxf(m, values_a[i])
		if i < values_b.size():
			m = maxf(m, values_b[i])
		axis_max.append(m)

	var series: Array = [{"label": String(row_a.get("deck_name", "Deck A")),
		"color": _color_a, "values": values_a}]
	if not values_b.is_empty():
		series.append({"label": String(row_b.get("deck_name", "Deck B")),
			"color": _color_b, "values": values_b})

	var split := HBoxContainer.new()
	split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 18)

	var rose := WindroseChart.new()
	rose.set_axes_series(axes, series, {"axis_max": axis_max})
	rose.custom_minimum_size = Vector2(0, 300)
	rose.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rose.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var legend := ChartLegend.new()
	legend.set_items(series, {"vertical": false, "font_size": UITouch.font_px(18)})
	legend.custom_minimum_size = Vector2(0, 24)
	split.add_child(_chart_section("Deck Identity (pillars, scaled to the shipped Exotic decks)",
		rose, legend))

	split.add_child(_pillar_table(values_a, values_b))
	_content.add_child(split)

	# The same nine pillars as bars. The windrose shows the deck's SHAPE at a glance; bars let you
	# read and rank an individual pillar (and compare two decks pillar-by-pillar) far more precisely
	# than a polygon's radius does. Plotted as a % of the shipped-Exotic ceiling because the raw
	# pillars are on wildly different scales — HP totals in the hundreds beside a TEMPO of ~1.7 —
	# and a single shared axis is the only honest way to put them in one chart.
	var pct_series: Array = [_pillar_percent_series(row_a, values_a, ceilings, _color_a)]
	if not values_b.is_empty():
		pct_series.append(_pillar_percent_series(row_b, values_b, ceilings, _color_b))
	# Ceiling floored at 100% so the cohort line is a stable reference, but raised by any deck that
	# beats it — otherwise an over-cohort bar would draw past the top of the plot.
	var pct_ceiling: float = 100.0
	for s: Dictionary in pct_series:
		for v: float in (s["values"] as Array):
			pct_ceiling = maxf(pct_ceiling, v)
	var pillar_bars := BarChart.new()
	pillar_bars.set_grouped(axes, pct_series, {"value_suffix": "%", "max_value": pct_ceiling})
	pillar_bars.custom_minimum_size = Vector2(0, 200)
	pillar_bars.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_child(_chart_section(
		"Pillar Strength (% of the strongest shipped Exotic deck — over 100% beats the cohort)",
		pillar_bars, _deck_legend(pct_series) if pct_series.size() > 1 else null))

## One deck's pillars expressed as a percentage of the shipped-Exotic cohort ceiling, so all nine
## share one axis. Values above 100% mean this deck out-does every tuned Exotic deck on that pillar.
func _pillar_percent_series(row: Dictionary, values: Array[float], ceilings: Array[float],
		color: Color) -> Dictionary:
	var pct: Array = []
	for i: int in range(values.size()):
		var ceiling: float = ceilings[i] if i < ceilings.size() else 1.0
		pct.append(100.0 * values[i] / maxf(ceiling, 0.0001))
	return {"label": String(row.get("deck_name", "Deck")), "color": color, "values": pct}

## The per-pillar value table beside the windrose: swatch + label + name, then the A (and B)
## values right-aligned in their series colours' company — values themselves stay in white ink.
func _pillar_table(values_a: Array[float], values_b: Array[float]) -> Control:
	var table := VBoxContainer.new()
	table.custom_minimum_size = Vector2(280, 0)
	table.add_theme_constant_override("separation", 5)
	table.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var comparing: bool = not values_b.is_empty()
	for i: int in range(TCGDeckMetrics.PILLARS.size()):
		var pillar: Dictionary = TCGDeckMetrics.PILLARS[i]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		row.mouse_filter = Control.MOUSE_FILTER_STOP
		row.tooltip_text = String(pillar["tip"])

		var chip := ColorRect.new()
		chip.color = pillar["color"]
		chip.custom_minimum_size = Vector2(12, 12)
		chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(chip)

		var name_label := Label.new()
		name_label.text = "%s · %s" % [String(pillar["label"]), String(pillar["name"])]
		name_label.add_theme_font_size_override("font_size", UITouch.font_px(17))
		name_label.add_theme_color_override("font_color", SOFT_LABEL)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_label)

		row.add_child(_table_value(TCGDeckMetrics.format_pillar_value(pillar, values_a[i]),
			_color_a if comparing else Color.WHITE))
		if comparing:
			row.add_child(_table_value(TCGDeckMetrics.format_pillar_value(pillar, values_b[i]),
				_color_b))
		table.add_child(row)
	return table

func _table_value(text: String, accent: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.custom_minimum_size = Vector2(52, 0)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	label.add_theme_font_size_override("font_size", UITouch.font_px(17))
	label.add_theme_color_override("font_color", accent)
	return label

## 2. Headline KPI tiles, each a small horizontal bar chart rather than a bare number. One bar per
## deck makes "which is bigger, and by how much" a length comparison instead of arithmetic — and
## every bar is scaled against the shipped Exotic cohort's ceiling for that metric, so even a
## single deck's bar says something ("two-thirds of the strongest tuned deck") instead of always
## running full width.
func _build_kpi_section(row_a: Dictionary, row_b: Dictionary) -> void:
	var tiles := HBoxContainer.new()
	tiles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tiles.add_theme_constant_override("separation", 12)
	var kpis: Array = [
		{"caption": "Damage / Phase", "path": "stats_all.damage_per_phase", "fmt": "int",
			"sub": "if every body swings unblocked"},
		{"caption": "Turns to Deploy", "path": "tempo.turns_to_deploy", "fmt": "1f",
			"sub": "at %d spawn points per turn" % Constants.SPAWN_POINTS_PER_TURN},
		{"caption": "Median Hit", "path": "hit_size.median", "fmt": "int",
			"sub": "typical attack-stance swing"},
		{"caption": "Resist Retention", "path": "hit_size.two_resist_retention", "fmt": "pct",
			"sub": "damage kept vs two 50% resists"},
	]
	for kpi: Dictionary in kpis:
		tiles.add_child(_make_kpi_tile(kpi, row_a, row_b))
	_content.add_child(tiles)

func _fmt_kpi(v: float, fmt: String) -> String:
	match fmt:
		"1f":
			return "%.1f" % v
		"pct":
			return "%d%%" % int(round(v * 100.0))
	return str(int(round(v)))

## A bordered KPI tile: caption, a horizontal bar per deck (value printed at each bar's tip), and
## the metric's one-line explanation. Percentage metrics are charted on a fixed 0–100 scale; the
## rest against the cohort ceiling, raised if a deck exceeds it so no bar overruns its track.
func _make_kpi_tile(kpi: Dictionary, row_a: Dictionary, row_b: Dictionary) -> Control:
	var path: String = String(kpi["path"])
	var fmt: String = String(kpi["fmt"])
	var is_pct: bool = fmt == "pct"

	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.08, 0.12, 0.9)
	style.border_color = Color(0.3, 0.3, 0.4, 0.8)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", style)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 5)
	panel.add_child(vbox)

	var cap := Label.new()
	cap.text = String(kpi["caption"])
	cap.add_theme_font_size_override("font_size", UITouch.font_px(18))
	cap.add_theme_color_override("font_color", SOFT_LABEL)
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(cap)

	# Percent metrics chart as whole percentages so the printed value matches the bar's scale.
	var scale: float = 100.0 if is_pct else 1.0
	var entries: Array = [{
		"label": _short_deck_name(row_a),
		"value": TCGDeckMetrics.dig(row_a, path) * scale,
		"color": _color_a,
	}]
	if not row_b.is_empty():
		entries.append({
			"label": _short_deck_name(row_b),
			"value": TCGDeckMetrics.dig(row_b, path) * scale,
			"color": _color_b,
		})
	var ceiling: float = 100.0 if is_pct \
		else TCGDeckMetrics.reference_ceiling_for(path, CardDatabase)
	for entry: Dictionary in entries:
		ceiling = maxf(ceiling, float(entry["value"]))

	var bars := HBarChart.new()
	bars.set_data(entries, {
		"max_value": ceiling,
		"value_suffix": "%" if is_pct else "",
		"label_width": 74.0,
		"bar_thickness": 14.0,
	})
	bars.custom_minimum_size = Vector2(0, 22.0 * float(entries.size()) + 6.0)
	bars.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_child(bars)

	var sub_label := Label.new()
	sub_label.text = String(kpi["sub"])
	sub_label.add_theme_font_size_override("font_size", UITouch.font_px(20))
	sub_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.68))
	sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(sub_label)
	return panel

## A deck name trimmed to fit a bar chart's label gutter — the shipped decks all carry a tier
## prefix ("EXOTIC - Showstoppers") that is identical across a comparison and so carries no
## information in the label.
func _short_deck_name(row: Dictionary) -> String:
	var name: String = String(row.get("deck_name", "Deck"))
	var dash: int = name.find(" - ")
	if dash >= 0:
		name = name.substr(dash + 3)
	return name if name.length() <= 13 else name.substr(0, 12) + "…"

## 3. Composition: class mix / rarity mix / living types as 100%-share bars (one per deck).
func _build_composition_section(row_a: Dictionary, row_b: Dictionary) -> void:
	var grid := HBoxContainer.new()
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("separation", 18)
	grid.add_child(_share_block("Card Classes", row_a, row_b, _class_entries))
	grid.add_child(_share_block("Rarity Mix", row_a, row_b, _rarity_entries))
	grid.add_child(_share_block("Living Types", row_a, row_b, _living_entries))
	_content.add_child(grid)

func _class_entries(row: Dictionary) -> Array:
	var comp: Dictionary = row.get("composition", {}) as Dictionary
	return [
		{"label": "Icons", "value": float(comp.get("icons", 0)), "color": CLASS_COLORS["icons"]},
		{"label": "Minions", "value": float(comp.get("minions", 0)), "color": CLASS_COLORS["minions"]},
		{"label": "Gear", "value": float(comp.get("gear", 0)), "color": CLASS_COLORS["gear"]},
		{"label": "Specials", "value": float(comp.get("specials", 0)), "color": CLASS_COLORS["specials"]},
	]

func _rarity_entries(row: Dictionary) -> Array:
	var mix: Dictionary = row.get("rarity_mix", {}) as Dictionary
	return [
		{"label": "Common", "value": float(mix.get("common", 0)), "color": Constants.RARITY_COLORS[Constants.Rarity.COMMON]},
		{"label": "Odd", "value": float(mix.get("odd", 0)), "color": Constants.RARITY_COLORS[Constants.Rarity.ODD]},
		{"label": "Rare", "value": float(mix.get("rare", 0)), "color": Constants.RARITY_COLORS[Constants.Rarity.RARE]},
		{"label": "Exotic", "value": float(mix.get("exotic", 0)), "color": Constants.RARITY_COLORS[Constants.Rarity.EXOTIC]},
	]

func _living_entries(row: Dictionary) -> Array:
	var vec: Dictionary = row.get("living_vector", {})
	return [
		{"label": "Living", "value": float(vec.get("living", 0)), "color": LIVING_COLORS["living"]},
		{"label": "Undead", "value": float(vec.get("undead", 0)), "color": LIVING_COLORS["undead"]},
		{"label": "Mech", "value": float(vec.get("mech", 0)), "color": LIVING_COLORS["mech"]},
	]

## A captioned share-bar block: one SegmentBar per deck (A then B, tagged with the deck chip when
## comparing) plus one legend covering both — same categories, same colours.
func _share_block(title: String, row_a: Dictionary, row_b: Dictionary, entries_fn: Callable) -> Control:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 6)

	var cap := Label.new()
	cap.text = title
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cap.add_theme_font_size_override("font_size", UITouch.font_px(20))
	cap.add_theme_color_override("font_color", SOFT_LABEL)
	box.add_child(cap)

	var entries_a: Array = entries_fn.call(row_a)
	box.add_child(_share_bar(entries_a, row_b.is_empty(), _color_a))
	if not row_b.is_empty():
		box.add_child(_share_bar(entries_fn.call(row_b), false, _color_b))

	var legend := ChartLegend.new()
	legend.set_items(entries_a, {
		"vertical": false, "font_size": UITouch.font_px(16), "swatch": 12, "show_values": false})
	legend.custom_minimum_size = Vector2(0, 20)
	box.add_child(legend)
	return box

func _share_bar(entries: Array, solo: bool, deck_accent: Color) -> Control:
	var bar := SegmentBar.new()
	bar.set_data(entries, {})
	bar.custom_minimum_size = Vector2(0, 44)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if solo:
		return bar
	# Comparing: tag each bar with its deck's colour chip on the left.
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 6)
	var chip := ColorRect.new()
	chip.color = deck_accent
	chip.custom_minimum_size = Vector2(8, 0)
	chip.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_child(chip)
	row.add_child(bar)
	return row

## 4. Offense: attack-stance damage split by element as a donut (hover a ring segment for its exact
## damage), plus the melee share readout. Comparing two decks gives two donuts side by side rather
## than one overlaid chart — a ring cannot carry two series, and small multiples let each deck's
## element split be read on its own before the two are compared.
func _build_offense_section(row_a: Dictionary, row_b: Dictionary) -> void:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 6)

	var cap := Label.new()
	cap.text = "Attack Damage by Element"
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cap.add_theme_font_size_override("font_size", UITouch.font_px(20))
	cap.add_theme_color_override("font_color", SOFT_LABEL)
	box.add_child(cap)

	var entries_a: Array = _element_damage_entries(row_a)
	var donuts := HBoxContainer.new()
	donuts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	donuts.add_theme_constant_override("separation", 18)
	donuts.add_child(_element_donut(row_a, entries_a, _color_a, row_b.is_empty()))
	var legend_source: Array = entries_a
	if not row_b.is_empty():
		var entries_b: Array = _element_damage_entries(row_b)
		donuts.add_child(_element_donut(row_b, entries_b, _color_b, false))
		legend_source = _merge_legend_entries(entries_a, entries_b)
	box.add_child(donuts)

	var legend := ChartLegend.new()
	legend.set_items(legend_source, {"vertical": false, "font_size": UITouch.font_px(16), "swatch": 12, "show_values": false})
	legend.custom_minimum_size = Vector2(0, 20)
	box.add_child(legend)

	var melee := Label.new()
	melee.text = _melee_share_line(row_a, row_b)
	melee.add_theme_font_size_override("font_size", UITouch.font_px(20))
	melee.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	melee.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(melee)
	_content.add_child(box)

## One deck's element donut: total damage in the hole, and (when comparing) the deck's name above
## it in that deck's series colour so the two rings are never told apart by their slices alone.
func _element_donut(row: Dictionary, entries: Array, accent: Color, solo: bool) -> Control:
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 4)

	if not solo:
		var name_label := Label.new()
		name_label.text = _short_deck_name(row)
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_label.add_theme_font_size_override("font_size", UITouch.font_px(17))
		name_label.add_theme_color_override("font_color", accent)
		column.add_child(name_label)

	var donut := DonutChart.new()
	donut.set_data(entries, {
		"center_text": str(int(round(TCGDeckMetrics.dig(row, "offense_profile.total_damage")))),
		"center_color": Color.WHITE,
	})
	donut.custom_minimum_size = Vector2(0, 220)
	donut.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	donut.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(donut)
	return column

func _element_damage_entries(row: Dictionary) -> Array:
	var by_element: Dictionary = (row.get("offense_profile", {}) as Dictionary).get("damage_by_element", {})
	var out: Array = []
	for key: String in by_element:
		var elem: int = int(key)
		out.append({
			"label": Constants.ElementType.keys()[elem].capitalize(),
			"value": float(by_element[key]),
			"color": Constants.ELEMENT_COLORS.get(elem, Color.GRAY),
			"element": elem,
		})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["element"]) < int(b["element"]))
	return out

## One legend covering both decks' element bars: the union of elements, in enum order.
func _merge_legend_entries(entries_a: Array, entries_b: Array) -> Array:
	var seen: Dictionary = {}
	var out: Array = []
	for e: Dictionary in entries_a + entries_b:
		if not seen.has(e["label"]):
			seen[e["label"]] = true
			out.append(e)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["element"]) < int(b["element"]))
	return out

func _melee_share_line(row_a: Dictionary, row_b: Dictionary) -> String:
	var line: String = "Melee damage share: %d%%" % int(round(
		TCGDeckMetrics.dig(row_a, "offense_profile.melee_damage_share") * 100.0))
	if not row_b.is_empty():
		line += "  vs  %d%%" % int(round(
			TCGDeckMetrics.dig(row_b, "offense_profile.melee_damage_share") * 100.0))
	return line

## 5. Tempo: the spawn-cost curve — how many bodies sit at each spawn cost (1 / 2 / 3).
func _build_tempo_section(row_a: Dictionary, row_b: Dictionary) -> void:
	var cats: Array = ["1 pt", "2 pts", "3 pts (Icon)"]
	var series: Array = [_cost_series(row_a, _color_a)]
	if not row_b.is_empty():
		series.append(_cost_series(row_b, _color_b))
	var bar := BarChart.new()
	bar.set_grouped(cats, series, {})
	bar.custom_minimum_size = Vector2(0, 170)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_child(_chart_section("Spawn-Cost Curve (bodies per cost)", bar,
		_deck_legend(series) if series.size() > 1 else null))

func _cost_series(row: Dictionary, color: Color) -> Dictionary:
	var hist: Dictionary = (row.get("tempo", {}) as Dictionary).get("cost_histogram", {})
	return {"label": String(row.get("deck_name", "Deck")), "color": color, "values": [
		float(hist.get("1", 0)), float(hist.get("2", 0)), float(hist.get("3", 0))]}

## 6. Keyword tech: the five audit buckets as counts.
func _build_keyword_section(row_a: Dictionary, row_b: Dictionary) -> void:
	var cats: Array = ["Offense", "Defense", "Auras", "Sustain", "HP Scalers"]
	var paths: Array = ["keyword_tech_totals.offensive", "keyword_tech_totals.defensive",
		"keyword_tech_totals.auras", "keyword_tech_totals.sustain", "keyword_tech_totals.hp_scalers"]
	var series: Array = [_bucket_series(row_a, paths, _color_a)]
	if not row_b.is_empty():
		series.append(_bucket_series(row_b, paths, _color_b))
	var bar := BarChart.new()
	bar.set_grouped(cats, series, {})
	bar.custom_minimum_size = Vector2(0, 170)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_child(_chart_section("Keyword Tech (cards carrying each bucket)", bar,
		_deck_legend(series) if series.size() > 1 else null))

func _bucket_series(row: Dictionary, paths: Array, color: Color) -> Dictionary:
	var values: Array = []
	for path: String in paths:
		values.append(TCGDeckMetrics.dig(row, path))
	return {"label": String(row.get("deck_name", "Deck")), "color": color, "values": values}

## 7. Survivability: mean % of an incoming melee hit that survives the deck's average body, per
## element. 100% = no mitigation; 0% = immune; >100% = amplified (HEAL into Undead bodies).
func _build_survival_section(row_a: Dictionary, row_b: Dictionary) -> void:
	var axes: Array = []
	for elem: int in TCGDeckMetrics.ALL_ELEMENTS:
		axes.append(Constants.ElementType.keys()[elem].capitalize())
	var series: Array = [_survival_series(row_a, _color_a)]
	if not row_b.is_empty():
		series.append(_survival_series(row_b, _color_b))
	var axis_max: Array = []
	for i: int in range(axes.size()):
		var m: float = 100.0
		for s: Dictionary in series:
			m = maxf(m, float((s["values"] as Array)[i]))
		axis_max.append(m)
	var rose := WindroseChart.new()
	rose.set_axes_series(axes, series, {"axis_max": axis_max})
	rose.custom_minimum_size = Vector2(0, 300)
	rose.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_child(_chart_section(
		"Incoming Damage Survival by Element (melee, % of hit that lands — smaller shape = tougher)",
		rose, _deck_legend(series) if series.size() > 1 else null))

func _survival_series(row: Dictionary, color: Color) -> Dictionary:
	var melee: Dictionary = (row.get("defense_profile", {}) as Dictionary).get("survival_vs_melee", {})
	var values: Array = []
	for elem: int in TCGDeckMetrics.ALL_ELEMENTS:
		values.append(float(melee.get(str(elem), 0.0)) * 100.0)
	return {"label": String(row.get("deck_name", "Deck")), "color": color, "values": values}

# ---------------------------------------------------------------------------
# Small shared builders
# ---------------------------------------------------------------------------

func _chart_section(title: String, body: Control, legend: Control) -> Control:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 6)
	var cap := Label.new()
	cap.text = title
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cap.add_theme_font_size_override("font_size", UITouch.font_px(20))
	cap.add_theme_color_override("font_color", SOFT_LABEL)
	box.add_child(cap)
	box.add_child(body)
	if legend != null:
		box.add_child(legend)
	return box

func _deck_legend(series: Array) -> Control:
	var legend := ChartLegend.new()
	legend.set_items(series, {"vertical": false, "font_size": UITouch.font_px(17)})
	legend.custom_minimum_size = Vector2(0, 22)
	return legend
