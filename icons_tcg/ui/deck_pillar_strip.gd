## DeckPillarStrip — the live "deck identity" readout pinned to the bottom of the deck panel: one
## compact cell per balance pillar (TCGDeckMetrics.PILLARS — ATK / SHD / SPD / HP / AURA on the top
## row, BURST / GUARD / TEMPO / SUSTAIN beneath), each showing the working deck's value and a small
## meter scaled against the shipped Exotic cohort's ceiling for that pillar, plus an ELEM cell that
## breaks the deck's element mix out as a stacked histogram. It updates on every add / remove /
## load / clear, so the player watches the deck's identity shift while building.
##
## The two-row split (TCGDeckMetrics.PILLAR_ROWS) is what lets this sit inside the narrow deck
## column: nine cells in one row would crush every label. Row one is the raw stat pools plus AURA
## (what the deck IS); row two is the tempo/tech pillars (how it PLAYS) plus ELEM (what it swings
## with) in the column that used to be an invisible padding spacer.
##
## Every cell prints its pillar label — the pillar colour is a supplementary identity mark, never
## the only channel (the stat hues are not fully CVD-separable; see TCGDeckMetrics). The ELEMENTS
## histogram is drawn to the same slim bar shape as a pillar meter and carries no text of its own,
## so colour is the only mark ON the bar; the tooltip is what names every element in full, with its
## share and body count, and it is the channel a colour-blind player reads.
## Hovering a cell explains the pillar and names the cohort ceiling the meter is scaled to.
class_name DeckPillarStrip
extends PanelContainer

## The strip was clicked. Hosts that can show a fuller breakdown (the starter-deck picker swaps its
## card preview for a verbose stats panel) connect this; hosts that cannot simply ignore it.
signal strip_clicked

## A pillar meter is scaled to (cohort ceiling × HEADROOM) so a deck matching the strongest shipped
## Exotic deck fills ~91% — leaving visible headroom for a deck that beats the cohort, instead of a
## meter that pins at full and stops reporting.
const HEADROOM: float = 1.1

## Layout key for the element-mix histogram. Deliberately NOT a TCGDeckMetrics pillar: it has no
## single scalar value and no cohort ceiling, so it would break pillar_values() / reference_ceilings()
## and every windrose spoke that indexes PILLARS. It is a layout-only key this strip understands,
## appended to the last PILLAR_ROWS row where the padding spacer used to sit.
const ELEMENTS_KEY: String = "elements"

## Widest a MINION PILLAR line gets before it wraps. A standard deck has one guild's three pillars;
## a DeckXL deck can field up to eighteen (six guilds x three), and eighteen cells on one line would
## be unreadable slivers. Five is what the deck column fits at the stat rows' cell width.
const MAX_PILLARS_PER_LINE: int = 5

## How many pillar slots the section shows when the deck leans on fewer, padded with the present
## guild's UNUSED pillars in Constants.MINION_PILLARS' canonical order (so the same pillar sits in
## the same column and two decks of a guild compare straight across).
##
## A blank slot is a real reading — "you are running none of this" — but it is only worth a slot
## while there is nothing better to show. A deck on three or more pillars, which in practice means
## any XL build past a mono-duo, drops every blank and spends the space on its actual pillars.
const MIN_PILLAR_SLOTS: int = 3

## The ELEMENTS histogram is the same slim band as a pillar meter — it carries no text, so it needs
## no more height than its neighbours, and the row of bars reads as one row.
const ELEMENT_BAR_HEIGHT: float = 5.0

## Multiplies every font size and bar height in the strip. Hosts that render the strip large — the
## starter-deck picker gives it a full column — raise this instead of restyling the cells, so the
## deck-builder version it was authored for stays exactly as it was at 1.0.
##
## Set it BEFORE the strip enters the tree: the cells are built in _ready() and read it once.
var ui_scale: float = 1.0

## The MINION PILLAR section: one or more lines of pillar cells, rebuilt from scratch on every
## update. How many cells it needs is a property of the DECK — one guild's three pillars, or up to
## eighteen across six guilds in an XL rainbow build — so it cannot be laid out in _ready().
var _pillar_section: VBoxContainer = null

## pillar key -> { value_label, meter, cell }, so an update can address cells by pillar regardless
## of which row they were laid out on.
var _cells: Dictionary = {}

## The ELEM cell's parts, kept separately because it carries a histogram rather than a meter.
var _element_hist: ElementHistogram = null
var _element_value: Label = null
var _element_cell: Control = null

var _pending_ids: Array = []
var _pending_update := false

func _ready() -> void:
	visibility_changed.connect(_flush_visible_update)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.1, 0.14, 0.6)
	style.border_color = Color(0.3, 0.3, 0.4, 0.6)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_left = 6.0
	style.content_margin_right = 6.0
	style.content_margin_top = 5.0
	style.content_margin_bottom = 5.0
	add_theme_stylebox_override("panel", style)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 5)
	add_child(column)

	# Every cell is one column of the widest row, so the two rows line up. An HBoxContainer shares
	# its width among the children it actually has, which would otherwise stretch the shorter row's
	# four cells to 25% each against the top row's five at 20% — the columns would not align.
	# Short rows are padded with invisible spacers that take a slot without drawing anything.
	var layout: Array = _layout_rows()
	var columns: int = 0
	for row_keys: Array in layout:
		columns = maxi(columns, row_keys.size())

	for row_keys: Array in layout:
		var row := HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_theme_constant_override("separation", 8)
		var placed: int = 0
		for key: String in row_keys:
			if key == ELEMENTS_KEY:
				row.add_child(_make_elements_cell())
				placed += 1
				continue
			var pillar: Dictionary = _pillar_by_key(key)
			if not pillar.is_empty():
				row.add_child(_make_cell(pillar))
				placed += 1
		# Padded against cells actually placed, not the key count, so an unknown key can never
		# knock the remaining columns out of alignment.
		for _i: int in range(columns - placed):
			var spacer := Control.new()
			spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
			row.add_child(spacer)
		column.add_child(row)

	_pillar_section = VBoxContainer.new()
	_pillar_section.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pillar_section.add_theme_constant_override("separation", 4)
	column.add_child(_pillar_section)
	# Blank slots up front, so a strip that is shown before it has seen a deck reads as a strip
	# rather than as a missing widget.
	_update_minion_pillars([])
	_flush_visible_update()

## The strip's cell grid: TCGDeckMetrics.PILLAR_ROWS with ELEMENTS_KEY appended to the last row.
## Copied rather than mutated in place — PILLAR_ROWS is a shared const, and appending to the live
## array would grow it again on every strip built (the deck builder builds two).
func _layout_rows() -> Array:
	var rows: Array = []
	for row_keys: Array in TCGDeckMetrics.PILLAR_ROWS:
		rows.append(row_keys.duplicate())
	if rows.is_empty():
		return [[ELEMENTS_KEY]]
	(rows[rows.size() - 1] as Array).append(ELEMENTS_KEY)
	return rows

## The plate behind ONE pillar cell, filled in its guild's primary colour — which is what tells a
## multi-guild XL deck's pillars apart at a glance, and the only channel that says where a pillar
## came from. Constants.GUILD_COLORS are card-background fills, dark by design, so the plate reads
## as a tint under white text rather than as a slab; the accent colour edges it so two adjacent
## guilds never blur into one block. A pillar with no guild (an empty deck's placeholder) keeps the
## neutral grey the section used to carry.
func _pillar_cell_style(faction: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Constants.GUILD_COLORS.get(faction, Color(0.2, 0.2, 0.26))
	var edge: Color = Constants.GUILD_ALT_COLORS.get(faction, Color(0.5, 0.5, 0.6))
	edge.a = 0.45
	style.border_color = edge
	style.set_border_width_all(1)
	style.set_corner_radius_all(3)
	style.content_margin_left = 5
	style.content_margin_right = 5
	style.content_margin_top = 3
	style.content_margin_bottom = 3
	return style

func _pillar_by_key(key: String) -> Dictionary:
	for pillar: Dictionary in TCGDeckMetrics.PILLARS:
		if String(pillar["key"]) == key:
			return pillar
	return {}

## One pillar cell: "LABEL  value" over a slim meter in the pillar colour.
func _make_cell(pillar: Dictionary) -> Control:
	var cell := VBoxContainer.new()
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cell.add_theme_constant_override("separation", 2)
	cell.mouse_filter = Control.MOUSE_FILTER_STOP
	cell.tooltip_text = String(pillar["tip"])

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 4)
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var name_label := Label.new()
	name_label.text = String(pillar["label"])
	name_label.add_theme_font_size_override("font_size", UITouch.font_px(int(12 * ui_scale)))
	name_label.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Clipped for the same reason as the ELEMENTS cell's label: a long label (SUSTAIN, TEMPO) must
	# never widen its cell past its neighbours' and break the two rows' column alignment.
	name_label.clip_text = true
	header.add_child(name_label)

	var value_label := Label.new()
	value_label.text = "0"
	value_label.add_theme_font_size_override("font_size", UITouch.font_px(int(13 * ui_scale)))
	value_label.add_theme_color_override("font_color", Color.WHITE)
	value_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(value_label)

	cell.add_child(header)

	var meter := PillarMeter.new()
	meter.color = pillar["color"]
	meter.custom_minimum_size = Vector2(0, 5 * ui_scale * 2.0)
	meter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cell.add_child(meter)

	_cells[String(pillar["key"])] = {"value_label": value_label, "meter": meter, "cell": cell}
	return cell

## The ELEMENTS cell: "ELEMENTS  n" (n = how many distinct elements the deck attacks with) over a
## stacked histogram of those elements' shares. Built to the same header and bar shape as a pillar
## cell so the two line up; only the bar's fill differs — segmented in the element palette rather
## than a single pillar hue, because a share breakdown has no single value a meter could carry.
func _make_elements_cell() -> Control:
	var cell := VBoxContainer.new()
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cell.add_theme_constant_override("separation", 2)
	cell.mouse_filter = Control.MOUSE_FILTER_STOP

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 4)
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var name_label := Label.new()
	name_label.text = "ELEMENTS"
	name_label.add_theme_font_size_override("font_size", UITouch.font_px(int(12 * ui_scale)))
	name_label.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# The longest label in the strip by some margin. Clipped so its text can never widen this cell
	# past its neighbours' — the columns must stay aligned even in a narrow deck panel.
	name_label.clip_text = true
	header.add_child(name_label)

	_element_value = Label.new()
	_element_value.text = "0"
	_element_value.add_theme_font_size_override("font_size", UITouch.font_px(int(13 * ui_scale)))
	_element_value.add_theme_color_override("font_color", Color.WHITE)
	_element_value.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(_element_value)

	cell.add_child(header)

	_element_hist = ElementHistogram.new()
	_element_hist.custom_minimum_size = Vector2(0, ELEMENT_BAR_HEIGHT * ui_scale * 2.0)
	_element_hist.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_element_hist.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cell.add_child(_element_hist)

	_element_cell = cell
	_set_element_tooltip([])
	return cell

## One MINION PILLAR cell: "<Pillar>  n%" over a bar FILLED to that pillar's share of the deck's
## minions, the fill itself split by RARITY in rarity colours, all sitting on its guild's plate.
##
## Three readings in one mark, which is the point: the PLATE says which guild the pillar belongs to,
## the bar's LENGTH says how much of the chassis this pillar is, and its COLOUR says what that
## chassis is made of — a pillar that is ten commons reads as one long bronze bar, a pillar that is
## four odds reads as a short grey one. Built to the same header + bar shape as a stat cell and the
## ELEMENTS cell so every line of the strip lines up.
func _make_minion_pillar_cell(entry: Dictionary, total: int) -> Control:
	var faction: int = int(entry["faction"])
	var count: int = int(entry["count"])

	var plate := PanelContainer.new()
	plate.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Equal stretch AND equal minimum: a long pillar name must not buy its cell more width than its
	# neighbours get, or the lines stop reading as one grid.
	plate.size_flags_stretch_ratio = 1.0
	plate.custom_minimum_size = Vector2(1, 0)
	plate.mouse_filter = Control.MOUSE_FILTER_STOP
	plate.add_theme_stylebox_override("panel", _pillar_cell_style(faction))

	var cell := VBoxContainer.new()
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cell.add_theme_constant_override("separation", 2)
	cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.add_child(cell)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 4)
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var name_label := Label.new()
	name_label.text = String(entry["name"])
	name_label.add_theme_font_size_override("font_size", UITouch.font_px(int(12 * ui_scale)))
	name_label.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_label.clip_text = true
	header.add_child(name_label)

	var pct: int = int(round(100.0 * float(count) / float(maxi(total, 1))))
	var value_label := Label.new()
	value_label.text = "%d%%" % pct
	value_label.add_theme_font_size_override("font_size", UITouch.font_px(int(13 * ui_scale)))
	# A pillar the deck does not run states its zero in the muted colour rather than in white, so a
	# line of blanks never competes with the pillars that carry the deck.
	value_label.add_theme_color_override("font_color",
		Color.WHITE if count > 0 else UITextStandard.COLOR_MUTED)
	value_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(value_label)
	cell.add_child(header)

	var hist := ElementHistogram.new()
	# fills_bar OFF: this bar is a PARTIAL fill (the pillar's share), not a full-width breakdown
	# like ELEMENTS, so the last segment must not stretch to the right edge.
	hist.fills_bar = false
	hist.custom_minimum_size = Vector2(0, ELEMENT_BAR_HEIGHT * ui_scale * 2.0)
	hist.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hist.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hist.set_segments(entry.get("segments", []))
	cell.add_child(hist)

	plate.tooltip_text = _pillar_tooltip(entry, total, pct)
	return plate

## A pillar cell's hover text: which guild it belongs to, what share of the minion chassis it is,
## and every card making it up. The plate colour is the only on-screen mark for the guild, so the
## guild is NAMED here — colour is never the sole channel.
func _pillar_tooltip(entry: Dictionary, total: int, pct: int) -> String:
	var faction: int = int(entry["faction"])
	if faction < 0:
		return "Minion pillars — no minions in this deck yet."
	var guild_keys: Array = Constants.GuildFaction.keys()
	var guild: String = ""
	if faction < guild_keys.size():
		guild = " (%s)" % String(guild_keys[faction]).to_lower().capitalize()
	var breakdown: Array = entry.get("breakdown", [])
	return "%s pillar%s — %d of %d minions (%d%%)\n%s" % [
		String(entry["name"]), guild, int(entry["count"]), total, pct,
		"\n".join(breakdown) if not breakdown.is_empty() else "none in this deck"]

## Rebuilds the MINION PILLAR section from a card list.
##
## Multi-guild by construction: the old readout took the guild off the FIRST minion it found and
## showed that guild's three pillars, which silently mis-described any DeckXL deck built across
## factions (a duo deck reported half its chassis; a rainbow deck reported a sixth of it). Pillars
## are now gathered per guild — densest guild first, canonical pillar order inside a guild — and
## each cell carries its own guild's plate. A single-guild deck comes out exactly as it did: three
## cells, one colour.
func _update_minion_pillars(card_ids: Array) -> void:
	if _pillar_section == null:
		return
	for child: Node in _pillar_section.get_children():
		_pillar_section.remove_child(child)
		child.queue_free()

	var counts: Dictionary = {}
	var faction_totals: Dictionary = {}
	var total: int = 0
	for cid: Variant in card_ids:
		var def: CardDefinition = CardDatabase.get_card(cid)
		if def == null or def.card_class != Constants.CardClass.MINION:
			continue
		var faction: int = int(def.faction)
		counts[cid] = int(counts.get(cid, 0)) + 1
		faction_totals[faction] = int(faction_totals.get(faction, 0)) + 1
		total += 1

	var display: Array[Dictionary] = _pillars_to_show(_pillar_entries(counts, faction_totals, total))
	var columns: int = mini(maxi(display.size(), 1), MAX_PILLARS_PER_LINE)
	var line: HBoxContainer = null
	for i: int in range(display.size()):
		if i % MAX_PILLARS_PER_LINE == 0:
			line = HBoxContainer.new()
			line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			line.add_theme_constant_override("separation", 4)
			_pillar_section.add_child(line)
		line.add_child(_make_minion_pillar_cell(display[i], total))
	# A part-filled last line is padded out to a full one, so its cells keep the same width as the
	# lines above instead of stretching to fill the row.
	var trailing: int = display.size() % MAX_PILLARS_PER_LINE
	if line != null and trailing > 0:
		for _i: int in range(columns - trailing):
			var spacer := Control.new()
			spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			spacer.custom_minimum_size = Vector2(1, 0)
			spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
			line.add_child(spacer)

## Every pillar of every guild the deck fields minions from, guild by guild (the guild contributing
## the most minions first, ties by enum order) and in canonical pillar order inside each guild.
## Zero-copy pillars are included — _pillars_to_show decides whether any of them earn a slot.
func _pillar_entries(counts: Dictionary, faction_totals: Dictionary, total: int) -> Array[Dictionary]:
	var factions: Array = faction_totals.keys()
	factions.sort_custom(func(a: Variant, b: Variant) -> bool:
		var ta: int = int(faction_totals[a])
		var tb: int = int(faction_totals[b])
		return int(a) < int(b) if ta == tb else ta > tb)
	var out: Array[Dictionary] = []
	for faction: Variant in factions:
		var pillars: Dictionary = Constants.MINION_PILLARS.get(int(faction), {})
		for pillar_name: Variant in pillars:
			out.append(_pillar_entry(int(faction), String(pillar_name), pillars[pillar_name],
				counts, total))
	return out

## One pillar's readout: its copies, its rarity-split bar segments (rarity descending, matching
## every other pillar readout in the game) and the card list its tooltip names.
func _pillar_entry(faction: int, pillar_name: String, pillar_cards: Variant,
		counts: Dictionary, total: int) -> Dictionary:
	var segments: Array[Dictionary] = []
	var breakdown: Array[String] = []
	var pillar_total: int = 0
	for cid: Variant in pillar_cards:
		var def: CardDefinition = CardDatabase.get_card(cid)
		var n: int = int(counts.get(cid, 0))
		if def == null or n <= 0:
			continue
		pillar_total += n
		segments.append({
			"share": float(n) / float(maxi(total, 1)),
			"color": Constants.RARITY_COLORS.get(def.rarity, Color.GRAY),
		})
		breakdown.append("%s x%d (%s)" % [
			def.card_name, n, Constants.Rarity.keys()[def.rarity].capitalize()])
	segments.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["share"]) > float(b["share"]))
	return {
		"faction": faction, "name": pillar_name, "count": pillar_total,
		"segments": segments, "breakdown": breakdown,
	}

## Which pillars get a cell. Three or more pillars in play means the deck IS its pillar spread, so
## every blank is dropped and only the pillars it actually runs are shown. Below that — a mono deck,
## or a two-pillar duo — the blanks are kept up to MIN_PILLAR_SLOTS and the slots are shown in
## canonical order, which is what lets two decks of a guild be compared column by column.
func _pillars_to_show(entries: Array[Dictionary]) -> Array[Dictionary]:
	if entries.is_empty():
		var blanks: Array[Dictionary] = []
		for _i: int in range(MIN_PILLAR_SLOTS):
			blanks.append({"faction": -1, "name": "—", "count": 0,
				"segments": [], "breakdown": []})
		return blanks

	var used: Array[int] = []
	for i: int in range(entries.size()):
		if int(entries[i]["count"]) > 0:
			used.append(i)

	var out: Array[Dictionary] = []
	if used.size() >= MIN_PILLAR_SLOTS:
		for i: int in used:
			out.append(entries[i])
		return out

	# Keep every pillar in play, then pad with unused ones, then restore canonical order so the
	# padding never reshuffles the columns.
	var chosen: Dictionary = {}
	for i: int in used:
		chosen[i] = true
	for i: int in range(entries.size()):
		if chosen.size() >= MIN_PILLAR_SLOTS:
			break
		chosen[i] = true
	var indices: Array = chosen.keys()
	indices.sort()
	for i: Variant in indices:
		out.append(entries[int(i)])
	return out

## Writes the ELEMENTS cell's hover text: every element named in full with its share and body count.
## The bar itself is unlabelled, so this is the only place the colours are spelled out.
func _set_element_tooltip(mix: Array) -> void:
	if _element_cell == null:
		return
	var lines: Array[String] = ["ELEMENTS",
		"Share of the deck's creatures attacking with each element."]
	if mix.is_empty():
		lines.append("No creatures in the deck yet.")
	for entry: Dictionary in mix:
		lines.append("%s %d%%  (%d)" % [String(entry["label"]),
			int(round(float(entry["share"]) * 100.0)), int(entry["count"])])
	_element_cell.tooltip_text = "\n".join(lines)

## Recomputes every pillar from the working deck's (duplicate-bearing) card-id list. Cheap enough
## to run on every deck edit — one pass over ≤ 40 cards.
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed \
			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		strip_clicked.emit()

func update_from_ids(card_ids: Array) -> void:
	_pending_ids = card_ids.duplicate()
	_pending_update = true
	_flush_visible_update()

func _flush_visible_update() -> void:
	if not _pending_update or not is_visible_in_tree() or _pillar_section == null: return
	_pending_update = false
	_render_ids(_pending_ids)

func _render_ids(card_ids: Array) -> void:
	var analysis: Dictionary = TCGDeckMetrics.analyze_ids(card_ids, CardDatabase)
	_update_minion_pillars(card_ids)
	var values: Array[float] = TCGDeckMetrics.pillar_values(analysis)
	var ceilings: Array[float] = TCGDeckMetrics.reference_ceilings(CardDatabase)
	for i: int in range(TCGDeckMetrics.PILLARS.size()):
		var pillar: Dictionary = TCGDeckMetrics.PILLARS[i]
		var cell: Dictionary = _cells.get(String(pillar["key"]), {})
		if cell.is_empty():
			continue
		var value: float = values[i] if i < values.size() else 0.0
		var cohort: float = ceilings[i] if i < ceilings.size() else 1.0
		(cell["value_label"] as Label).text = TCGDeckMetrics.format_pillar_value(pillar, value)
		(cell["meter"] as PillarMeter).set_fraction(clampf(value / (cohort * HEADROOM), 0.0, 1.0))
		(cell["cell"] as Control).tooltip_text = "%s — %s\n%s\nStrongest shipped Exotic deck: %s" % [
			String(pillar["label"]), String(pillar["name"]), String(pillar["tip"]),
			TCGDeckMetrics.format_pillar_value(pillar, cohort)]

	# The element mix is a composition, not a magnitude — it is shown as shares of the deck's own
	# creature package and so is never scaled against the Exotic cohort.
	var mix: Array[Dictionary] = TCGDeckMetrics.element_mix(analysis)
	if _element_hist != null:
		_element_hist.set_segments(mix)
	if _element_value != null:
		_element_value.text = str(mix.size())
	_set_element_tooltip(mix)

## A slim meter: the unfilled track is a faint step of the SAME colour as the fill, so the pillar's
## hue reads across the whole bar (the meter convention — never a grey track under a coloured fill).
class PillarMeter:
	extends Control

	var color: Color = Color.WHITE
	var _fraction: float = 0.0

	func _ready() -> void:
		resized.connect(queue_redraw)

	func set_fraction(fraction: float) -> void:
		_fraction = clampf(fraction, 0.0, 1.0)
		queue_redraw()

	func _draw() -> void:
		var track: Color = color
		track.a = 0.18
		draw_rect(Rect2(Vector2.ZERO, size), track, true)
		if _fraction > 0.0:
			draw_rect(Rect2(0.0, 0.0, size.x * _fraction, size.y), color, true)


## A 100%-wide stacked histogram of the deck's element mix: one segment per element, widths
## proportional to share, painted in Constants.ELEMENT_COLORS. Drawn as a plain slim bar like
## PillarMeter — no frame, no text — so the ELEMENTS cell sits in the row as just another bar.
##
## The one addition a pillar meter has no need for is a hairline separator on every internal
## boundary, so two adjacent segments are always told apart even when neither reads against the
## other — POISON is literally black, and SHRED sits near it.
class ElementHistogram:
	extends Control

	const SEPARATOR_COLOR: Color = Color(1.0, 1.0, 1.0, 0.28)

	## TCGDeckMetrics.element_mix() entries, already sorted widest-first.
	var _segments: Array[Dictionary] = []

	## When true (the ELEMENTS cell) the segments are a breakdown of the WHOLE bar, so the last one
	## is stretched to the right edge to absorb rounding. When false (a minion-pillar cell) the
	## segments are a PARTIAL fill and the remainder must stay visible as empty track.
	var fills_bar: bool = true

	func _ready() -> void:
		resized.connect(queue_redraw)

	func set_segments(segments: Array) -> void:
		_segments.assign(segments)
		queue_redraw()

	func _draw() -> void:
		var full: Rect2 = Rect2(Vector2.ZERO, size)
		if _segments.is_empty():
			# Empty deck: an unfilled track, drawn like a pillar meter's so the row still reads as
			# a row of bars rather than a hole.
			draw_rect(full, Color(0.55, 0.55, 0.62, 0.18), true)
			return

		if not fills_bar:
			# Partial fill: draw the empty track first so the unfilled remainder reads as "not this
			# pillar" rather than as background.
			draw_rect(full, Color(0.55, 0.55, 0.62, 0.18), true)

		var x: float = 0.0
		for i: int in range(_segments.size()):
			var entry: Dictionary = _segments[i]
			# The last segment absorbs the accumulated rounding so a full-width bar always ends
			# exactly at the edge — a 1px gap there would read as a missing element. A partial fill
			# gets no such stretch; its length IS the datum.
			var end_x: float = x + size.x * float(entry["share"])
			if fills_bar and i == _segments.size() - 1:
				end_x = size.x
			var width: float = maxf(0.0, end_x - x)
			if width <= 0.0:
				continue
			draw_rect(Rect2(x, 0.0, width, size.y), entry["color"] as Color, true)
			if i > 0:
				draw_line(Vector2(x, 0.0), Vector2(x, size.y), SEPARATOR_COLOR, 1.0)
			x = end_x
