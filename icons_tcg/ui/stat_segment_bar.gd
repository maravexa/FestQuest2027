## StatSegmentBar — a stat drawn as N equal segments instead of a number.
##
## Used by the board card's SIMPLE display mode (see CardSlot) for HP and SHIELD. The point is that
## a player reads "four boxes, one about to go" without doing arithmetic, which the four coloured
## numbers of classic mode ask for on every square.
##
## `filled` segments are painted in the stat colour and the rest in a dim empty tone. Three things
## decide how many segments there are and how wide each one is:
##
##   total       — the stat's ceiling. `current` above it (an overheal, a OVERSHIELD_ON_DEATH overshield)
##                 grows the bar rather than overflowing it.
##   regen       — how many of the EMPTY segments come back at the creature's next upkeep. Each is
##                 marked with a small dash in the stat colour, so a glance answers "how much of
##                 this do I get back next turn" without arithmetic: which shield points recharge
##                 (STORM pips block one each — see TCGCardInstance.projected_shield) and how much
##                 HP the upkeep heals (TCGUpkeepResolver.project_upkeep_heal).
##   scale_total — how many segments this bar's FULL WIDTH represents. The HP and SHIELD bars of one
##                 card share it (see CardSlot), so a cell is the same physical width in both and a
##                 1-point shield over 5 HP draws as a fifth of the bar instead of as one fat box
##                 the same length as five thin ones. A bar with fewer segments than `scale_total`
##                 simply stops short of the right edge.
##
## `preview` is the hover-damage channel: the last `preview` FILLED segments — the ones an incoming
## hit would take, since damage comes off the top — pulse between the stat colour and white. That is
## the whole reason this is a drawn Control rather than a TextureProgressBar: the flash has to land
## on specific segments, not on a fraction of a bar.
class_name StatSegmentBar
extends Control

## Gap between segments, in unscaled px. Scaled by the owner through `px_scale`.
const GAP: float = 1.0
## Black outline drawn around EVERY segment, on all four sides — not just a gap between neighbours.
## A gap alone left the top and bottom edges of the bar running into the card's stat plate, so the
## cells read as one striped band rather than as discrete boxes you can count.
const BORDER_COLOR: Color = Color(0, 0, 0, 0.95)
const BORDER_WIDTH: float = 2.0
## The regeneration mark: a short horizontal dash — a minus sign — centred in an empty cell, in the
## stat colour. Width as a fraction of the cell, thickness in unscaled px.
##
## It was a coloured BORDER around the whole cell, which at board scale reads as a second kind of
## FILLED cell rather than as an annotation on an empty one — exactly the confusion the mark exists
## to avoid. A dash sits inside the cell and cannot be mistaken for its fill.
const REGEN_DASH_WIDTH_RATIO: float = 0.55
const REGEN_DASH_THICKNESS: float = 2.0
## Floor for the dash, so it survives a bar squeezed down to a few px per cell.
const REGEN_DASH_MIN_PX: float = 1.0
## Seconds for one full pulse cycle of the preview flash.
const FLASH_PERIOD: float = 0.7
## A segment narrower than this stops being legible as a box, so past this the bar degrades to a
## plain filled proportion (no internal gaps) rather than a grey smear.
const MIN_SEGMENT_PX: float = 2.0

var fill_color: Color = Color.WHITE
var empty_color: Color = Color(0.18, 0.18, 0.22, 0.9)
## Multiplier applied to GAP, so the bar's internal spacing tracks the slot's content scale.
var px_scale: float = 1.0

var _total: int = 0
var _filled: int = 0
var _preview: int = 0
## Empty segments that refill at the next upkeep, counted up from the fill line.
var _regen: int = 0
var _blocked: int = 0
var blocked_color: Color = Constants.ELEMENT_COLORS[Constants.ElementType.SANGUINE]
## Segments the bar's full width represents; 0 means "however many this bar has".
var _scale_total: int = 0
var _flash_t: float = 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(false)


## How many segments a bar with these values draws. Exposed so the owner of a pair of bars can
## size their shared cell width (see set_scale_total) from the same expression the bars use, rather
## than from a second copy of it that can drift.
##
## Clamped to at least 1 so a wiped stat still draws its empty track rather than vanishing (a
## creature at 0 shield should read as "no shield", not as "no shield bar").
static func segment_count(current: int, total: int) -> int:
	return maxi(1, maxi(current, total))


## Sets the bar's live values and, optionally, how many of the empty cells come back next upkeep.
## `regen` is clamped to the empty cells actually available — a projection larger than the hole it
## would fill marks the hole, not more.
func set_values(current: int, total: int, regen: int = 0, blocked: int = 0) -> void:
	var new_total: int = segment_count(current, total)
	var new_filled: int = clampi(current, 0, new_total)
	var new_blocked: int = clampi(blocked, 0, new_total - new_filled)
	var new_regen: int = clampi(regen, 0, new_total - new_filled - new_blocked)
	if new_total == _total and new_filled == _filled and new_regen == _regen and new_blocked == _blocked:
		return
	_total = new_total
	_filled = new_filled
	_regen = new_regen
	_blocked = new_blocked
	_preview = mini(_preview, _filled)
	queue_redraw()


## How many segments this bar's full width represents. Set it to the larger segment count of the
## HP/SHIELD pair so one segment is the same width in both bars; 0 (the default) means the bar
## spreads its own segments across the whole width, as a lone bar should.
func set_scale_total(count: int) -> void:
	var want: int = maxi(0, count)
	if want == _scale_total:
		return
	_scale_total = want
	queue_redraw()


## How many of the filled segments an incoming hit would remove. 0 clears the flash.
func set_preview(amount: int) -> void:
	var want: int = clampi(amount, 0, _filled)
	if want == _preview:
		return
	_preview = want
	_flash_t = 0.0
	set_process(_preview > 0)
	queue_redraw()


func _process(delta: float) -> void:
	_flash_t += delta
	queue_redraw()


func _draw() -> void:
	if _total <= 0 or size.x <= 0.0 or size.y <= 0.0:
		return
	var gap: float = GAP * px_scale
	# Cells are laid out against the SHARED denominator, so the bar covers `_total / span` of its
	# width and the leftover is simply not drawn. That leftover is the whole readout: a 1-point
	# shield beside 5 HP is a short bar, not a full-width one with one enormous cell.
	var span: int = maxi(_scale_total, _total)
	var seg_w: float = (size.x - gap * float(span - 1)) / float(span)
	var used_w: float = float(_total) * (seg_w + gap) - gap
	if seg_w < MIN_SEGMENT_PX:
		# Below the legibility floor the gaps eat the bar; drop them and draw two solid runs instead.
		var frac: float = float(_filled) / float(_total)
		var whole := Rect2(Vector2.ZERO, Vector2(size.x * float(_total) / float(span), size.y))
		draw_rect(whole, empty_color, true)
		if frac > 0.0:
			draw_rect(Rect2(Vector2.ZERO, Vector2(whole.size.x * frac, size.y)), fill_color, true)
		if _blocked > 0:
			var blocked_w: float = whole.size.x * float(_blocked) / float(_total)
			_draw_regen_dash(Rect2(Vector2(whole.size.x - blocked_w, 0), Vector2(blocked_w, size.y)), blocked_color)
		var edge: float = BORDER_WIDTH * px_scale
		draw_rect(whole.grow(-edge * 0.5), BORDER_COLOR, false, edge)
		return

	# The flashing segments are the LAST filled ones — damage comes off the top of the bar.
	var flash_from: int = _filled - _preview
	var pulse: float = 0.0
	if _preview > 0:
		pulse = 0.5 + 0.5 * sin(_flash_t * TAU / FLASH_PERIOD)
	var border: float = BORDER_WIDTH * px_scale
	for i: int in range(_total):
		var x: float = float(i) * (seg_w + gap)
		var col: Color
		if i >= _filled:
			col = empty_color
		elif i >= flash_from:
			# About to be lost: pulse toward white so it reads against any stat hue.
			col = fill_color.lerp(Color.WHITE, pulse)
		else:
			col = fill_color
		var cell := Rect2(Vector2(x, 0.0), Vector2(seg_w, size.y))
		draw_rect(cell, col, true)
		# Inset by half the stroke so the outline sits INSIDE the cell: drawn on the boundary it
		# would spill into the neighbour and swallow the one-pixel gap between them.
		draw_rect(cell.grow(-border * 0.5), BORDER_COLOR, false, border)
		# An empty cell that comes back next upkeep carries a dash in the stat's own colour — green
		# on the HP bar, blue on the SHIELD bar.
		if i >= _total - _blocked:
			_draw_regen_dash(cell, blocked_color)
		elif i >= _filled and i < _filled + _regen:
			_draw_regen_dash(cell, fill_color)
	# One black edge around the whole used run, so a bar that stops short of the right edge still
	# reads as a bar rather than as cells trailing off into the plate behind it.
	if used_w < size.x - gap:
		draw_rect(Rect2(Vector2.ZERO, Vector2(used_w, size.y)).grow(-border * 0.5),
			BORDER_COLOR, false, border)


## The regeneration mark inside one empty cell: a centred horizontal dash in the stat colour.
func _draw_regen_dash(cell: Rect2, color: Color) -> void:
	var thickness: float = maxf(REGEN_DASH_THICKNESS * px_scale, REGEN_DASH_MIN_PX)
	var dash_w: float = maxf(cell.size.x * REGEN_DASH_WIDTH_RATIO, REGEN_DASH_MIN_PX)
	var dash := Rect2(
		cell.position + Vector2((cell.size.x - dash_w) * 0.5, (cell.size.y - thickness) * 0.5),
		Vector2(dash_w, thickness))
	draw_rect(dash, color, true)
