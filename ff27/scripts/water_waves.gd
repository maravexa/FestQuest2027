## WaterWaves — the pure CPU wave function for OCEAN-mode water. It is the EXACT mirror of the vertex
## displacement in res://ff27/shaders/ocean.gdshader, so the surface the player and boats float on (the
## swim/boat queries sample this) lines up with the surface drawn on screen. Keep the two in sync: any
## change to the four wave terms or the rogue term here must be made identically in the shader, and the
## direction/length/amplitude/speed tables below are the shader's hard-coded per-wave constants.
##
## Vertical-only displacement (we keep the mesh's XZ fixed and only push Y) — cheaper than a full
## horizontal Gerstner curl and plenty for the toon look, and it makes the CPU query a handful of sin().
class_name WaterWaves
extends RefCounted

const TAU_: float = 6.283185307179586

## The four summed swell components (already-normalised directions — DO NOT normalise again; the shader
## uses these same literals so CPU and GPU agree to the digit). Tuned LONG and calm: every component is
## AT LEAST 1.1× the base wavelength (no short fast chop that would jitter a boat or read as choppy),
## and amplitude is weighted hard onto the long primary rollers (the two shortest are barely felt).
const DIRS: Array[Vector2] = [
	Vector2(1.0, 0.0),
	Vector2(0.6, 0.8),
	Vector2(-0.8137, 0.5812),
	Vector2(0.2060, -0.9786),
]
const LEN_MULT: Array[float] = [1.0, 1.7, 1.4, 1.1]
const AMP_MULT: Array[float] = [1.0, 0.5, 0.35, 0.15]
const SPD_MULT: Array[float] = [1.0, 0.7, 0.85, 1.0]

## Spatial frequency + time rate of the rogue swell's carrier wave (matches the shader's rogue term).
## Broad + slow so a rogue reads as one big rolling swell, not a ripple.
const ROGUE_WAVE_K: float = 0.03
const ROGUE_TIME_RATE: float = 1.2


## The vertical surface offset (world units) at (x, z) for the active OCEAN config at clock `time`,
## given the local water-column `depth` (used to scale the swell down toward shore). `rogue` is the
## current rogue swell or null: {center: Vector2, amp: float, radius: float}. Returns 0 for a flat lake.
static func surface_offset(config: WaterConfig, x: float, z: float, time: float, depth: float,
		rogue: Dictionary) -> float:
	if config == null or not config.is_ocean():
		return 0.0
	# Depth factor (0 in the shallows → 1 in the deeps): scales amplitude UP, wavelength LONGER and the
	# clock SLOWER with depth, so deep water rolls as big, slow, long swells instead of fast chop. Must
	# match ocean.gdshader's vertex() exactly.
	var df: float = config.amp_scale_for_depth(depth)
	var len_factor: float = lerpf(1.0, config.deep_wave_length_mult, df)
	var spd_factor: float = lerpf(1.0, config.deep_wave_speed_mult, df)
	var t: float = time * config.wave_speed * spd_factor
	var amp: float = config.wave_amplitude * df
	var h: float = 0.0
	if amp > 0.0001:
		for i in range(4):
			var dir: Vector2 = DIRS[i]
			var k: float = TAU_ / (config.wave_length * LEN_MULT[i] * len_factor)
			var phase: float = dir.x * x + dir.y * z
			h += amp * AMP_MULT[i] * sin(phase * k + t * SPD_MULT[i])
	if not rogue.is_empty():
		var center: Vector2 = rogue["center"]
		var r_amp: float = rogue["amp"]
		if r_amp > 0.0001:
			var radius: float = rogue["radius"]
			var rd: float = Vector2(x, z).distance_to(center)
			var g: float = exp(-(rd * rd) / (2.0 * radius * radius))
			h += r_amp * g * sin(rd * ROGUE_WAVE_K - t * ROGUE_TIME_RATE)
	return h
