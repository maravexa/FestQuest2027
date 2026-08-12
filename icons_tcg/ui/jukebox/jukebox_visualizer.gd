## JukeboxVisualizer — the base class every Jukebox visualisation extends, and the seam custom
## (modded) visualisations plug into.
##
## The contract is deliberately narrow: a visualiser is a Control that gets fed audio analysis once
## per frame and draws. It never touches the AudioServer, never knows what is playing, and never
## owns playback — JukeboxPanel installs the analysis effects on the Master bus, reads them, and
## pushes the results here. That means a modded visualiser is a script with a `_draw()` and nothing
## else to get right, and a broken one can only draw badly; it cannot break audio.
##
## Two feeds arrive every frame:
##   • `bands`   — normalised 0..1 energy per frequency band, low → high (spectrum analyser)
##   • `samples` — recent mono PCM samples in roughly -1..1 (waveform capture)
## Both are supplied whether or not a given visualiser uses them, so a visualiser can switch between
## or combine them without the panel needing to know.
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

## Loudest band this frame, 0..1 — a cheap "is anything playing" / overall-level signal.
var peak: float = 0.0

## The palette the host bar is painted in, so a visualiser matches the screen it sits on rather than
## hard-coding a colour. Set by the panel before the first frame.
var accent: Color = MenuStyle.COIN_GOLD
var accent_dim: Color = Color(0.35, 0.28, 0.10, 1.0)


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
