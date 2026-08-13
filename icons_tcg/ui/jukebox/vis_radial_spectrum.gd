## VisRadialSpectrum — Spectrum Bars bent into a circle.
##
## The same `bands` feed as the flat bars, drawn as spokes radiating from a ring, bass at the top
## and treble sweeping down both sides. The spectrum is MIRRORED across the vertical axis rather
## than wrapped the whole way round: a full wrap puts the two ends of the spectrum next to each
## other, and the seam where 16 kHz meets 30 Hz is the one place the display lies about continuity.
##
## The ring rotates slowly, which is what stops a symmetric figure from reading as a still image.
extends JukeboxVisualizer

## Per-frame decay of a falling spoke, matching the flat bars so the two read as the same instrument.
const FALL: float = 0.82

## The hole in the middle and the outer reach, both as a fraction of the half-height.
const INNER_RATIO: float = 0.30
const OUTER_RATIO: float = 0.96

## Radians per second of drift. Slow enough to be felt rather than watched.
const SPIN: float = 0.12

## Spoke thickness in pixels, and the thickness of the idle ring the spokes stand on.
const SPOKE_WIDTH: float = 5.0
const RING_WIDTH: float = 1.5

var _heights: PackedFloat32Array = PackedFloat32Array()
var _rotation: float = 0.0


func push_analysis(new_bands: PackedFloat32Array, new_samples: PackedFloat32Array, new_peak: float) -> void:
	if _heights.size() != new_bands.size():
		_heights.resize(new_bands.size())
		_heights.fill(0.0)
	for i: int in new_bands.size():
		# Rise instantly, fall smoothly — a transient must reach full height on its own frame.
		_heights[i] = maxf(new_bands[i], _heights[i] * FALL)
	# push_analysis is the once-per-frame call, so it is where motion is integrated; _draw is not
	# guaranteed to run (and must never advance state, or a skipped redraw would slow the spin).
	_rotation = fposmod(_rotation + SPIN * get_process_delta_time(), TAU)
	super.push_analysis(new_bands, new_samples, new_peak)


func _draw() -> void:
	var count: int = _heights.size()
	if count <= 0 or size.x <= 0.0 or size.y <= 0.0:
		return
	var centre: Vector2 = size * 0.5
	var half: float = minf(size.x, size.y) * 0.5
	var inner: float = half * INNER_RATIO
	var reach: float = half * OUTER_RATIO - inner

	# Drawn before the spokes so an idle jukebox is a lit ring rather than an empty box.
	draw_arc(centre, inner, 0.0, TAU, 96, accent_dim, RING_WIDTH, true)

	for i: int in count:
		var height: float = _heights[i] * reach
		if height < 1.0:
			continue
		var tint: Color = palette_at(float(i) / float(maxi(count - 1, 1)))
		# Sweep from straight up, clockwise on one side and anticlockwise on the other.
		var sweep: float = PI * float(i + 1) / float(count + 1)
		for direction: int in [-1, 1]:
			var angle: float = -PI * 0.5 + float(direction) * sweep + _rotation
			var unit: Vector2 = Vector2(cos(angle), sin(angle))
			draw_line(centre + unit * inner, centre + unit * (inner + height), tint,
				SPOKE_WIDTH, true)
