## VisWaveform — the Jukebox's default visualisation: the classic oscilloscope trace.
##
## Draws the captured PCM window as one polyline across the stage, mirrored faintly below the centre
## line so silence still reads as a shape rather than an empty box. It uses `samples` only — no
## spectrum maths — which is why it is the default: it is the least there is to get wrong, and what
## it shows is literally the signal.
extends JukeboxVisualizer

## Horizontal resolution: the sample window is decimated to this many points before drawing. Higher
## looks finer and costs a longer polyline; ~480 is one point per pixel-ish at stage width.
const POINTS: int = 480

## Vertical extent of the trace as a fraction of the stage height (0.9 = fills 90%, leaving margin).
const AMPLITUDE: float = 0.9

## Trace thickness, and the thinner mirrored ghost beneath it.
const LINE_WIDTH: float = 2.0
const GHOST_WIDTH: float = 1.0


func _draw() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var mid: float = size.y * 0.5

	# The zero line is always drawn, so an idle jukebox looks switched on rather than broken.
	draw_line(Vector2(0.0, mid), Vector2(size.x, mid), accent_dim, 1.0, true)
	if samples.size() < 2:
		return

	var count: int = mini(POINTS, samples.size())
	var trace := PackedVector2Array()
	var ghost := PackedVector2Array()
	trace.resize(count)
	ghost.resize(count)
	var half: float = mid * AMPLITUDE
	for i: int in count:
		# Decimate by index rather than averaging: an oscilloscope trace wants the actual sample
		# shape, and averaging a window would flatten exactly the detail this view exists to show.
		var src: int = int(float(i) / float(maxi(count - 1, 1)) * float(samples.size() - 1))
		var value: float = clampf(samples[src], -1.0, 1.0)
		var x: float = float(i) / float(maxi(count - 1, 1)) * size.x
		trace[i] = Vector2(x, mid - value * half)
		ghost[i] = Vector2(x, mid + value * half * 0.45)

	draw_polyline(ghost, Color(accent.r, accent.g, accent.b, 0.28), GHOST_WIDTH, true)
	draw_polyline(trace, accent, LINE_WIDTH, true)
