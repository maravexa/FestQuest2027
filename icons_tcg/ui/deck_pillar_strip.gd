## DeckPillarStrip — the live "deck identity" readout pinned to the bottom of the deck panel: one
## compact cell per balance pillar (TCGDeckMetrics.PILLARS — ATK / SHD / SPD / HP / AURA on the top
## row, BURST / GUARD / TEMPO / SUST beneath), each showing the working deck's value and a small
## meter scaled against the shipped Exotic cohort's ceiling for that pillar. It updates on every
## add / remove / load / clear, so the player watches the deck's identity shift while building.
##
## The two-row split (TCGDeckMetrics.PILLAR_ROWS) is what lets this sit inside the narrow deck
## column: nine cells in one row would crush every label. Row one is the raw stat pools plus AURA
## (what the deck IS); row two is the tempo/tech pillars (how it PLAYS).
##
## Every cell prints its pillar label — the pillar colour is a supplementary identity mark, never
## the only channel (the stat hues are not fully CVD-separable; see TCGDeckMetrics).
## Hovering a cell explains the pillar and names the cohort ceiling the meter is scaled to.
class_name DeckPillarStrip
extends PanelContainer

## A pillar meter is scaled to (cohort ceiling × HEADROOM) so a deck matching the strongest shipped
## Exotic deck fills ~91% — leaving visible headroom for a deck that beats the cohort, instead of a
## meter that pins at full and stops reporting.
const HEADROOM: float = 1.1

## pillar key -> { value_label, meter, cell }, so an update can address cells by pillar regardless
## of which row they were laid out on.
var _cells: Dictionary = {}

func _ready() -> void:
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
	var columns: int = 0
	for row_keys: Array in TCGDeckMetrics.PILLAR_ROWS:
		columns = maxi(columns, row_keys.size())

	for row_keys: Array in TCGDeckMetrics.PILLAR_ROWS:
		var row := HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_theme_constant_override("separation", 8)
		var placed: int = 0
		for key: String in row_keys:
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
	name_label.add_theme_font_size_override("font_size", 10)
	name_label.add_theme_color_override("font_color", Color(0.62, 0.62, 0.7))
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(name_label)

	var value_label := Label.new()
	value_label.text = "0"
	value_label.add_theme_font_size_override("font_size", 13)
	value_label.add_theme_color_override("font_color", Color.WHITE)
	value_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(value_label)

	cell.add_child(header)

	var meter := PillarMeter.new()
	meter.color = pillar["color"]
	meter.custom_minimum_size = Vector2(0, 5)
	meter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cell.add_child(meter)

	_cells[String(pillar["key"])] = {"value_label": value_label, "meter": meter, "cell": cell}
	return cell

## Recomputes every pillar from the working deck's (duplicate-bearing) card-id list. Cheap enough
## to run on every deck edit — one pass over ≤ 40 cards.
func update_from_ids(card_ids: Array) -> void:
	var analysis: Dictionary = TCGDeckMetrics.analyze_ids(card_ids, CardDatabase)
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
