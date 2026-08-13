## VisVectorscope — the studio phase scope: one sample plotted against another, X against Y.
##
## It has two modes and picks between them per frame, because which one is honest depends on the
## clip:
##
##   • STEREO — X = (L−R)/√2, Y = (L+R)/√2, the standard 45°-rotated vectorscope. Mono content
##     collapses to a vertical line, a wide mix opens into a cloud, and out-of-phase material leans
##     over. This is the real instrument, and it needs the stereo pairs the panel keeps alongside
##     the downmix.
##   • PHASE — X = sample[i], Y = sample[i−lag], the same sample against its own recent past. Used
##     when the material is mono (or near enough), where the stereo plot would be a dead vertical
##     line and this draws the signal's own orbit instead: a pure tone becomes an ellipse, a rich
##     one a knot.
##
## Falling back rather than showing the true-but-useless line is deliberate. A vertical stripe is
## the correct reading of a mono file and tells the player nothing; both of the game's music tracks
## may well be near-mono, and a visualisation that is blank on the actual content is a bad default.
extends JukeboxVisualizer

## Points plotted per frame. The window is decimated to this many.
const POINTS: int = 512

## Lag used by PHASE mode, as a fraction of the sample window. A quarter period of a bass note is
## roughly what turns a sine into an open ellipse rather than a diagonal line.
const PHASE_LAG_RATIO: float = 0.02

## Extent of the plot as a fraction of the half-height.
const SCALE_RATIO: float = 0.92

## Mean |L−R| below which the pairs are treated as mono and PHASE mode takes over.
const MONO_EPSILON: float = 0.0025

## How many pairs are sampled when measuring that width. The whole window is not needed to answer
## "is there any stereo here at all", and this runs every frame.
const WIDTH_PROBES: int = 64

const LINE_WIDTH: float = 1.5
const GRID_WIDTH: float = 1.0


func _draw() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var centre: Vector2 = size * 0.5
	var extent: float = minf(size.x, size.y) * 0.5 * SCALE_RATIO

	# The reference frame: a box and its diagonals, so the plot is read against something. In a
	# stereo scope the vertical is mono and the horizontal is pure side, which is only legible if
	# the axes are drawn.
	var grid: Color = Color(accent_dim.r, accent_dim.g, accent_dim.b, accent_dim.a * 0.6)
	draw_arc(centre, extent, 0.0, TAU, 72, grid, GRID_WIDTH, true)
	draw_line(centre - Vector2(0.0, extent), centre + Vector2(0.0, extent), grid, GRID_WIDTH, true)
	draw_line(centre - Vector2(extent, 0.0), centre + Vector2(extent, 0.0), grid, GRID_WIDTH, true)

	var use_stereo: bool = stereo.size() >= 2 and _stereo_width() > MONO_EPSILON
	if not use_stereo and samples.size() < 2:
		return

	var count: int = POINTS
	var trace := PackedVector2Array()
	trace.resize(count)
	if use_stereo:
		var lift: float = 1.0 / sqrt(2.0)
		for i: int in count:
			var src: int = int(float(i) / float(count - 1) * float(stereo.size() - 1))
			var pair: Vector2 = stereo[src]
			var left: float = clampf(pair.x, -1.0, 1.0)
			var right: float = clampf(pair.y, -1.0, 1.0)
			# Y is negated because canvas Y grows downward and a scope's mono axis points up.
			trace[i] = centre + Vector2((left - right) * lift, -(left + right) * lift) * extent
	else:
		var lag: int = maxi(1, int(float(samples.size()) * PHASE_LAG_RATIO))
		for i: int in count:
			var src: int = int(float(i) / float(count - 1) * float(samples.size() - 1 - lag)) + lag
			var value: float = clampf(samples[src], -1.0, 1.0)
			var lagged: float = clampf(samples[src - lag], -1.0, 1.0)
			trace[i] = centre + Vector2(value, -lagged) * extent

	draw_polyline(trace, accent, LINE_WIDTH, true)


## Mean absolute difference between the channels over a handful of probes — "how much stereo is
## there", cheaply. Zero for a mono downmix, small for a narrow mix, large for a wide one.
func _stereo_width() -> float:
	var total: float = 0.0
	var probes: int = mini(WIDTH_PROBES, stereo.size())
	for i: int in probes:
		var pair: Vector2 = stereo[int(float(i) / float(maxi(probes - 1, 1)) * float(stereo.size() - 1))]
		total += absf(pair.x - pair.y)
	return total / float(maxi(probes, 1))
