## JukeboxVisualizer — the base class every Jukebox visualisation extends, and the seam custom
## (modded) visualisations plug into.
##
## The contract is deliberately narrow: a visualiser is a Control that gets fed audio analysis once
## per frame and draws. It never touches the AudioServer, never knows what is playing, and never
## owns playback — JukeboxPanel installs the analysis effects on the Master bus, reads them, and
## pushes the results here. That means a modded visualiser is a script with a `_draw()` and nothing
## else to get right, and a broken one can only draw badly; it cannot break audio.
##
## Four feeds arrive every frame:
##   • `bands`   — normalised 0..1 energy per frequency band, low → high (spectrum analyser)
##   • `samples` — recent mono PCM samples in roughly -1..1 (waveform capture)
##   • `stereo`  — the same window as L/R pairs, for anything that needs the stereo image
##   • `flux` / `beat` — onset strength and the "a hit landed this frame" flag
## All four are supplied whether or not a given visualiser uses them, so a visualiser can switch
## between or combine them without the panel needing to know.
##
## ANIMATION: `push_analysis` is called from the panel's `_process`, so `get_process_delta_time()`
## inside it (or inside `_draw`) is the correct frame delta — a visualiser with motion of its own
## needs no clock beyond that, and must not assume 60 Hz. Integrate motion in `push_analysis`
## (which is guaranteed once per frame) rather than in `_draw` (which is not).
##
## COLOUR: draw with `accent` and `accent_dim`, or with `palette_at(t)` for anything in between.
## Those are repainted by the panel's palette system — including mid-crossfade — so a visualiser
## that hard-codes a colour is the only one on the tab that ignores the player's palette.
##
## To add one: extend this, override `_draw()`, and register it with
## `JukeboxPanel.register_visualizer(id, display_name, script_path)`.
class_name JukeboxVisualizer
extends Control

## Normalised per-band energy, low frequency → high. Length is whatever the panel is configured for
## (JukeboxPanel.BAND_COUNT); never assume a fixed size — read `bands.size()`.
var bands: PackedFloat32Array = PackedFloat32Array()

## Recent mono PCM samples, oldest → newest, nominally -1..1 (a hot mix can exceed it; clamp when
## drawing). Empty when the capture effect has produced nothing yet.
var samples: PackedFloat32Array = PackedFloat32Array()

## The same window as stereo pairs (x = left, y = right), oldest → newest. Parallel to `samples`,
## which is their downmix. Empty under the same conditions.
var stereo: PackedVector2Array = PackedVector2Array()

## Loudest band this frame, 0..1 — a cheap "is anything playing" / overall-level signal.
var peak: float = 0.0

## Onset strength this frame, 0..1: how much energy ROSE across the spectrum since the last frame.
## Unlike `peak` it ignores sustained loudness, so it tracks hits rather than level.
var flux: float = 0.0

## True on the frame an onset crossed the panel's adaptive threshold — the "a drum hit landed" flag.
## It is a single frame long: latch it if the effect it drives outlives the frame.
var beat: bool = false

## The palette the host bar is painted in, so a visualiser matches the screen it sits on rather than
## hard-coding a colour. Set by the panel before the first frame, and again on every frame of a
## palette crossfade. `accent` is the bright end, `accent_dim` the dim end (and semi-transparent).
var accent: Color = MenuStyle.COIN_GOLD
var accent_dim: Color = Color(0.35, 0.28, 0.10, 1.0)

## When true, `palette_at()` walks the HUE WHEEL between the two colours instead of mixing them in
## RGB. Set by the panel for the Rainbow palette, and false for every other one: a straight RGB mix
## between two hues passes through grey (red → green goes via olive), which is right for two shades
## of a guild colour and is exactly what a rainbow must not do.
var palette_wheel: bool = false


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true


## Called by JukeboxPanel once per frame with fresh analysis. Subclasses normally do NOT override
## this — override `_draw()` instead — but may, to run their own smoothing or animation state.
func push_analysis(new_bands: PackedFloat32Array, new_samples: PackedFloat32Array, new_peak: float) -> void:
	bands = new_bands
	samples = new_samples
	peak = new_peak
	queue_redraw()


## A point on the palette gradient: 0 = the dim end, 1 = the bright end. The one-liner every
## visualiser was about to write, kept here so they all ramp identically — and the one place the
## Rainbow palette's hue-wheel ramp has to be implemented, rather than in each visualiser.
func palette_at(t: float) -> Color:
	var mix: float = clampf(t, 0.0, 1.0)
	if not palette_wheel:
		return accent_dim.lerp(accent, mix)
	# Shortest way around the wheel. The panel keeps the Rainbow palette's two hues under half a
	# turn apart precisely so "shortest" is the arc it means, with no ambiguous 180° case.
	var step: float = fposmod(accent.h - accent_dim.h + 0.5, 1.0) - 0.5
	return Color.from_hsv(
		fposmod(accent_dim.h + step * mix, 1.0),
		lerpf(accent_dim.s, accent.s, mix),
		lerpf(accent_dim.v, accent.v, mix),
		lerpf(accent_dim.a, accent.a, mix))


## Mean energy over a slice of the spectrum, given as fractions of the whole (0.0–1.0 = everything,
## 0.0–0.15 = the bass end). Saves every visualiser hand-rolling the same index arithmetic, and
## keeps them honest about `bands` having no fixed length.
func band_energy(from_ratio: float = 0.0, to_ratio: float = 1.0) -> float:
	var count: int = bands.size()
	if count <= 0:
		return 0.0
	var first: int = clampi(int(from_ratio * float(count)), 0, count - 1)
	var last: int = clampi(int(ceil(to_ratio * float(count))), first + 1, count)
	var total: float = 0.0
	for i: int in range(first, last):
		total += bands[i]
	return total / float(last - first)
