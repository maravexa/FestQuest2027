## MinionPillarBars — a deck's MINION PILLARS drawn as rows of rarity-coloured squares.
##
## Every S25 guild prints exactly three COMMON and three ODD minions, paired into three pillars
## (Constants.MINION_PILLARS). A deck's identity is which pillar it leans on, and that is a SHAPE
## question rather than an arithmetic one — a pillar-dominant deck shows one long bar and two stubs,
## a blended deck shows three of a length. Reading that off a card list takes a minute; reading it
## off this takes a glance.
##
## One square per card COPY, coloured by that card's rarity and ordered rarity-DESCENDING inside a
## pillar, so the scarcer bodies sit at the left edge of every bar. Each row is plated in ITS OWN
## guild's colour: a standard deck is one guild and one colour, while a DeckXL deck can draw its
## chassis from all six at once, and the plate is what says which guild a pillar came from.
##
## Two orderings, and the choice matters:
##   fixed_order = false — rows sorted by size, biggest pillar first, empty pillars dropped. Best
##                         when the question is "what is this deck?" and the answer should be the
##                         top row.
##   fixed_order = true  — rows in canonical order (guild by guild, densest guild first), with
##                         zero-copy pillars kept as an empty bar reading 0% so the same pillar is
##                         always on the same row. Best when decks are COMPARED. Blanks are kept
##                         only while the deck runs fewer than MIN_PILLAR_ROWS pillars — past that
##                         the real pillars take the rows instead (see _with_blanks_trimmed).
##
## Only MINIONS count. Icons, gear and specials are not part of a pillar — the pillars ARE the
## twenty-slot minion chassis.
class_name MinionPillarBars
extends VBoxContainer

const LABEL_COLOR: Color = Color(0.68, 0.68, 0.76)
const VALUE_COLOR: Color = Color.WHITE
const EMPTY_BAR_COLOR: Color = Color(1, 1, 1, 0.10)

## How many rows the fixed-order readout keeps blanks for. See _with_blanks_trimmed.
const MIN_PILLAR_ROWS: int = 3

## Side of one square, and the gap between squares. Scaled by `ui_scale`.
const SQUARE: float = 11.0
const SQUARE_GAP: float = 2.0
const LABEL_WIDTH: float = 96.0

## Multiplies every dimension and font size. Hosts that render large (the battle popup, the starter
## picker) raise this rather than restyling the widget.
var ui_scale: float = 1.0

## Rows in the guild's canonical pillar order including empty ones, rather than largest-first.
var fixed_order: bool = false

func _init() -> void:
	add_theme_constant_override("separation", 6)

## Rebuilds from a raw card-id list. Safe to call repeatedly — the previous rows are freed first.
func update_from_ids(card_ids: Array, card_db: Node) -> void:
	for child: Node in get_children():
		remove_child(child)
		child.queue_free()
	add_theme_constant_override("separation", int(6 * ui_scale))

	var counts: Dictionary = {}
	var faction_totals: Dictionary = {}
	var minion_total: int = 0
	for cid: Variant in card_ids:
		var def: CardDefinition = card_db.get_card(cid) if card_db != null else null
		if def == null or def.card_class != Constants.CardClass.MINION:
			continue
		var faction: int = int(def.faction)
		counts[cid] = int(counts.get(cid, 0)) + 1
		faction_totals[faction] = int(faction_totals.get(faction, 0)) + 1
		minion_total += 1

	if faction_totals.is_empty() or minion_total <= 0:
		var note := Label.new()
		note.text = "No pillar data for this deck."
		note.add_theme_font_size_override("font_size", int(13 * ui_scale))
		note.add_theme_color_override("font_color", LABEL_COLOR)
		add_child(note)
		return

	# Guild by guild, densest first (ties by enum order), canonical pillar order inside a guild.
	# A DeckXL deck can draw its chassis from every guild at once, so the guild a pillar belongs to
	# has to travel with the row — it is what the row's plate colour says.
	var factions: Array = faction_totals.keys()
	factions.sort_custom(func(a: Variant, b: Variant) -> bool:
		var ta: int = int(faction_totals[a])
		var tb: int = int(faction_totals[b])
		return int(a) < int(b) if ta == tb else ta > tb)

	var rows: Array[Dictionary] = []
	for faction: Variant in factions:
		var pillars: Dictionary = Constants.MINION_PILLARS.get(int(faction), {})
		for pillar_name: Variant in pillars:
			var groups: Array[Dictionary] = []
			var total: int = 0
			for cid: Variant in pillars[pillar_name]:
				var def: CardDefinition = card_db.get_card(cid) if card_db != null else null
				var n: int = int(counts.get(cid, 0))
				if def == null or n <= 0:
					continue
				total += n
				groups.append({"rarity": int(def.rarity), "count": n})
			# Rarity DESCENDING: EXOTIC, RARE, ODD, then COMMON.
			groups.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["rarity"] > b["rarity"])
			rows.append({"name": String(pillar_name), "faction": int(faction),
				"groups": groups, "total": total})

	if fixed_order:
		rows = _with_blanks_trimmed(rows)
	else:
		rows = rows.filter(func(row: Dictionary) -> bool: return int(row["total"]) > 0)
		rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["total"] > b["total"])

	for row_data: Dictionary in rows:
		add_child(_make_row(row_data, minion_total))

## Empty pillars earn a row only while there is nothing better to show. A deck leaning on three or
## more pillars — any DeckXL build past a mono-duo — drops every blank and shows just the pillars it
## runs, rather than padding a multi-guild deck out to eighteen rows of mostly nothing.
func _with_blanks_trimmed(rows: Array[Dictionary]) -> Array[Dictionary]:
	var used: Array[int] = []
	for i: int in range(rows.size()):
		if int(rows[i]["total"]) > 0:
			used.append(i)
	var out: Array[Dictionary] = []
	if used.size() >= MIN_PILLAR_ROWS:
		for i: int in used:
			out.append(rows[i])
		return out
	# Every pillar in play is kept FIRST and the blanks only pad what is left over, so a two-guild
	# deck cannot spend all three slots on the first guild's blanks and push the second guild's real
	# pillar into a fourth row. Canonical order is restored afterwards so padding never reshuffles.
	var chosen: Dictionary = {}
	for i: int in used:
		chosen[i] = true
	for i: int in range(rows.size()):
		if chosen.size() >= MIN_PILLAR_ROWS:
			break
		chosen[i] = true
	var indices: Array = chosen.keys()
	indices.sort()
	for i: Variant in indices:
		out.append(rows[int(i)])
	return out

func _make_row(row_data: Dictionary, minion_total: int) -> Control:
	# Each row sits on its own guild's colour, so a multi-guild deck's rows say where every pillar
	# came from. Constants.GUILD_COLORS are card-background fills (dark by design), so the plate
	# reads as a tint under the row's white text rather than as a slab.
	var plate := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Constants.GUILD_COLORS.get(int(row_data.get("faction", -1)), Color(0.2, 0.2, 0.26))
	style.set_corner_radius_all(int(3 * ui_scale))
	style.content_margin_left = 5 * ui_scale
	style.content_margin_right = 5 * ui_scale
	style.content_margin_top = 3 * ui_scale
	style.content_margin_bottom = 3 * ui_scale
	plate.add_theme_stylebox_override("panel", style)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", int(10 * ui_scale))
	plate.add_child(row)

	var label := Label.new()
	label.text = String(row_data["name"])
	label.add_theme_font_size_override("font_size", int(14 * ui_scale))
	label.add_theme_color_override("font_color", VALUE_COLOR)
	label.custom_minimum_size = Vector2(LABEL_WIDTH * ui_scale, 0)
	row.add_child(label)

	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", int(SQUARE_GAP * ui_scale))
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var drawn: int = 0
	for group: Dictionary in row_data["groups"]:
		var colour: Color = Constants.RARITY_COLORS.get(group["rarity"], Color.GRAY)
		for _i: int in range(int(group["count"])):
			bar.add_child(_make_square(colour))
			drawn += 1
	# A zero-copy pillar still gets a visible track in fixed order, so the row reads as "none of
	# this" rather than as a missing widget.
	if drawn == 0 and fixed_order:
		bar.add_child(_make_square(EMPTY_BAR_COLOR))
	row.add_child(bar)

	var pct: float = 100.0 * float(row_data["total"]) / float(maxi(minion_total, 1))
	var value := Label.new()
	value.text = "%d%%" % int(round(pct))
	value.add_theme_font_size_override("font_size", int(13 * ui_scale))
	value.add_theme_color_override("font_color", LABEL_COLOR)
	value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value)
	return plate

func _make_square(colour: Color) -> Control:
	var sq := PanelContainer.new()
	sq.custom_minimum_size = Vector2(SQUARE * ui_scale, SQUARE * ui_scale)
	var style := StyleBoxFlat.new()
	style.bg_color = colour
	style.set_corner_radius_all(int(2 * ui_scale))
	sq.add_theme_stylebox_override("panel", style)
	return sq
