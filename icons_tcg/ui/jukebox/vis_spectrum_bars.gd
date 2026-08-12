## VisSpectrumBars — the Jukebox's frequency-bar visualisation.
##
## One bar per band, low frequency on the left, each with a falling peak cap. It uses `bands` only.
##
## The bars are smoothed on the way down but not on the way up: a transient (a kick, a card-play
## click) should hit its full height on the frame it happens, while the decay is what makes the
## display readable rather than strobing. That asymmetry is the whole trick — a symmetric filter
## either eats the transients or leaves the bars jittering.
extends JukeboxVisualizer

## Per-frame decay applied to a bar that is falling (fraction of the remaining height kept). Tuned
## against a 60 Hz frame; the fall is deliberately slower than the rise.
const FALL: float = 0.82

## Per-frame decay of the peak cap — much slower than the bar, so the caps hang and read as a
## recent-maximum line rather than a second copy of the bars.
const CAP_FALL: float = 0.965

## Gap between bars, in pixels, and the cap's thickness.
const BAR_GAP: float = 3.0
const CAP_HEIGHT: float = 3.0

## Smoothed bar heights and hanging peak caps, both 0..1 and parallel to `bands`.
var _heights: PackedFloat32Array = PackedFloat32Array()
var _caps: PackedFloat32Array = PackedFloat32Array()


func push_analysis(new_bands: PackedFloat32Array, new_samples: PackedFloat32Array, new_peak: float) -> void:
	# Resize the smoothing state with the feed, so a panel that changes BAND_COUNT can't desync it.
	if _heights.size() != new_bands.size():
		_heights.resize(new_bands.size())
		_caps.resize(new_bands.size())
		_heights.fill(0.0)
		_caps.fill(0.0)
	for i: int in new_bands.size():
		# Rise instantly, fall smoothly.
		_heights[i] = maxf(new_bands[i], _heights[i] * FALL)
		_caps[i] = maxf(_heights[i], _caps[i] * CAP_FALL)
	super.push_analysis(new_bands, new_samples, new_peak)


func _draw() -> void:
	var count: int = _heights.size()
	if count <= 0 or size.x <= 0.0 or size.y <= 0.0:
		return
	var slot: float = size.x / float(count)
	var bar_width: float = maxf(1.0, slot - BAR_GAP)
	# Leave headroom at the top so a bar at full scale doesn't touch the frame edge.
	var usable: float = size.y * 0.94

	for i: int in count:
		var x: float = i * slot + (slot - bar_width) * 0.5
		var height: float = _heights[i] * usable
		if height >= 1.0:
			# Tint from dim at the bass end to the full accent at the treble end, so the sweep of
			# the spectrum is legible even in a still frame.
			var tint: Color = accent_dim.lerp(accent, float(i) / float(maxi(count - 1, 1)))
			draw_rect(Rect2(x, size.y - height, bar_width, height), tint)
		var cap: float = _caps[i] * usable
		if cap >= 1.0:
			draw_rect(Rect2(x, size.y - cap - CAP_HEIGHT, bar_width, CAP_HEIGHT), accent)
