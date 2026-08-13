## VisCircularWave — the oscilloscope trace wrapped into a closed ring.
##
## Waveform's sibling: same `samples` feed, same "what it shows is literally the signal" honesty, but
## the trace is a closed loop whose radius breathes with the sample values. A ring has no ends, so
## there is no start-of-window edge for the eye to catch on, and the shape reads as an object rather
## than a graph.
##
## The window is closed by AVERAGING the first and last samples into a shared point. Joining them
## raw leaves a visible kink wherever the window happens to cut the waveform, which on a sustained
## tone is a notch that sits still and looks like a rendering fault.
extends JukeboxVisualizer

## Points around the ring. The window is decimated to this many before drawing.
const POINTS: int = 256

## Base radius as a fraction of the half-height, and how far a full-scale sample pushes it.
const BASE_RATIO: float = 0.58
const SWING_RATIO: float = 0.34

## The ghost ring inside, drawn from the same trace at a smaller scale — depth for free.
const GHOST_SCALE: float = 0.55

const LINE_WIDTH: float = 2.0
const GHOST_WIDTH: float = 1.0


func _draw() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var centre: Vector2 = size * 0.5
	var half: float = minf(size.x, size.y) * 0.5
	var base: float = half * BASE_RATIO
	var swing: float = half * SWING_RATIO

	if samples.size() < 2:
		# Idle: the ring at rest, so the tab looks switched on rather than broken.
		draw_arc(centre, base, 0.0, TAU, 96, accent_dim, LINE_WIDTH, true)
		return

	var trace := PackedVector2Array()
	var ghost := PackedVector2Array()
	trace.resize(POINTS + 1)
	ghost.resize(POINTS + 1)
	var first: float = clampf(samples[0], -1.0, 1.0)
	var last: float = clampf(samples[samples.size() - 1], -1.0, 1.0)
	var seam: float = (first + last) * 0.5

	for i: int in POINTS:
		var t: float = float(i) / float(POINTS)
		# Decimate by index rather than averaging, for the same reason the flat waveform does: the
		# actual sample shape is the point, and a windowed average would flatten it.
		var src: int = int(t * float(samples.size() - 1))
		var value: float = seam if i == 0 else clampf(samples[src], -1.0, 1.0)
		var angle: float = -PI * 0.5 + t * TAU
		var unit: Vector2 = Vector2(cos(angle), sin(angle))
		var radius: float = base + value * swing
		trace[i] = centre + unit * radius
		ghost[i] = centre + unit * (radius * GHOST_SCALE)
	# Close the loop onto the shared seam point.
	trace[POINTS] = trace[0]
	ghost[POINTS] = ghost[0]

	draw_polyline(ghost, Color(accent.r, accent.g, accent.b, 0.28), GHOST_WIDTH, true)
	draw_polyline(trace, accent, LINE_WIDTH, true)
