## VisPulseRings — a ring is born on every onset and expands until it leaves the stage.
##
## The calmest of the beat-driven visualisations and the cheapest: state is a handful of radii, and
## a frame costs one arc per live ring. It is also the clearest read of the panel's onset detector —
## if the beats are landing in the wrong places, this is the visualiser that shows it.
##
## Rings expand at a CONSTANT speed and fade over a fixed lifetime, so their spacing on screen is a
## direct picture of the tempo: evenly spaced rings mean an even beat.
extends JukeboxVisualizer

## Hard cap on live rings. At the detector's ~500 BPM ceiling and RING_LIFE seconds each, this can
## only be reached by pathological material, but a visualiser must not grow an unbounded array.
const MAX_RINGS: int = 16

## Seconds a ring takes to fade out, and how far it travels per second as a fraction of the
## half-height (so the figure looks the same on any stage size).
const RING_LIFE: float = 1.6
const RING_SPEED: float = 0.62

## Line width at birth; a ring thins as it grows, which reads as it receding.
const RING_WIDTH: float = 4.0

## The pulsing dot at the centre: its resting size and how far `peak` pushes it, both as fractions
## of the half-height.
const CORE_BASE: float = 0.045
const CORE_SWING: float = 0.055


## Live rings as {age, strength}: age in seconds, strength the flux that spawned it (which sets its
## brightness, so a hard hit reads as a hard hit).
var _rings: Array[Dictionary] = []


func push_analysis(new_bands: PackedFloat32Array, new_samples: PackedFloat32Array, new_peak: float) -> void:
	var delta: float = get_process_delta_time()
	var survivors: Array[Dictionary] = []
	for ring: Dictionary in _rings:
		var age: float = float(ring["age"]) + delta
		if age < RING_LIFE:
			survivors.append({"age": age, "strength": ring["strength"]})
	_rings = survivors

	if beat and _rings.size() < MAX_RINGS:
		_rings.append({"age": 0.0, "strength": maxf(flux, 0.35)})
	super.push_analysis(new_bands, new_samples, new_peak)


func _draw() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var centre: Vector2 = size * 0.5
	var half: float = minf(size.x, size.y) * 0.5

	for ring: Dictionary in _rings:
		var age: float = float(ring["age"])
		var t: float = age / RING_LIFE
		var radius: float = half * RING_SPEED * age
		if radius < 1.0:
			continue
		var colour: Color = palette_at(1.0 - t)
		# Squared falloff: a linear fade leaves a ring visible almost to the edge, which stacks into
		# a permanent halo rather than a pulse.
		colour.a *= (1.0 - t) * (1.0 - t) * float(ring["strength"])
		draw_arc(centre, radius, 0.0, TAU, 72, colour, maxf(RING_WIDTH * (1.0 - t), 1.0), true)

	draw_circle(centre, half * (CORE_BASE + CORE_SWING * peak), accent)
