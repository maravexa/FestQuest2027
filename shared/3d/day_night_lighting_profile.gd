## Shared phase data. Callers may supply a local profile without changing the overworld contract.
class_name DayNightLightingProfile
extends Resource

const DEFAULT_PHASES: Array[Dictionary] = [
	{  # NIGHT: 0.0 – 0.2 (and wraps from 0.85 – 1.0)
		"name": "night",
		"time_center": 0.0,
		"sun_color": Color(0.4, 0.5, 0.8),
		"sun_energy": 0.16,
		"fog_color": Color(0.1, 0.1, 0.2),
		"fog_density": 0.004,
		"sky_top": Color(0.03, 0.03, 0.09),
		"sky_horizon": Color(0.06, 0.06, 0.13),
		"ambient_color": Color(0.16, 0.16, 0.28),
		"ambient_energy": 0.11,
		"glow_intensity": 0.6,
		"exposure": 0.55,
	},
	{  # DAWN / SUNRISE: 0.2 – 0.35 — a sunny YELLOW → ORANGE → BLUE gradient. Warm yellow at the horizon,
		# an orange haze band (fog_color doubles as the mid horizon band the sky shader draws), and clear
		# blue overhead. Cinematic: the same warm-to-blue ramp flows into the fog for a bright sunrise.
		"name": "dawn",
		"time_center": 0.25,
		"sun_color": Color(1.0, 0.82, 0.5),
		"sun_energy": 0.6,
		"fog_color": Color(0.98, 0.6, 0.3),
		"fog_density": 0.0032,
		"sky_top": Color(0.28, 0.55, 0.92),
		"sky_horizon": Color(1.0, 0.82, 0.35),
		"ambient_color": Color(0.66, 0.56, 0.46),
		"ambient_energy": 0.3,
		"glow_intensity": 0.4,
		"exposure": 0.82,
	},
	{  # DAY: 0.35 – 0.65
		"name": "day",
		"time_center": 0.5,
		"sun_color": Color(1.0, 0.95, 0.8),
		"sun_energy": 1.0,
		"fog_color": Color(0.75, 0.7, 0.6),
		# Floor tuned against WorldBuilder.VEG_VISIBILITY_RANGE: the scattered vegetation
		# pops out of rendering at that distance, and this density keeps the cull boundary
		# inside the day haze so the pop reads as fog, not vanishing plants. Retune together.
		"fog_density": 0.0025,
		"sky_top": Color(0.3, 0.5, 0.9),
		"sky_horizon": Color(0.7, 0.75, 0.8),
		"ambient_color": Color(0.7, 0.7, 0.75),
		"ambient_energy": 0.4,
		"glow_intensity": 0.4,
		"exposure": 1.0,
	},
	{  # DUSK / SUNSET: 0.65 – 0.85 — a dreamy ORANGE-RED → ORANGE → PINK gradient. Orangish-red at the
		# horizon, a warm orange haze band (fog_color = the mid horizon band), and soft dreamy pink
		# overhead. Cinematic: the warm sunset ramp bleeds into the fog for a hazy, dreamy dusk.
		"name": "dusk",
		"time_center": 0.75,
		"sun_color": Color(1.0, 0.42, 0.24),
		"sun_energy": 0.5,
		"fog_color": Color(0.95, 0.5, 0.38),
		"fog_density": 0.0034,
		"sky_top": Color(0.72, 0.4, 0.6),
		"sky_horizon": Color(0.92, 0.32, 0.2),
		"ambient_color": Color(0.56, 0.36, 0.42),
		"ambient_energy": 0.25,
		"glow_intensity": 0.5,
		"exposure": 0.8,
	},
]

## Legacy orbit is retained unless a scene explicitly aligns dawn/noon/dusk.
@export var orbit_offset: float = PI * 0.25

@export var phases: Array[Dictionary] = DEFAULT_PHASES.duplicate(true)

func sample(time: float) -> Dictionary:
	var nearest: Array[Dictionary] = []
	for phase: Dictionary in phases:
		var distance := absf(fposmod(time, 1.0) - float(phase.time_center))
		nearest.append({"phase": phase, "distance": minf(distance, 1.0 - distance)})
	nearest.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.distance < b.distance)
	if nearest.size() < 2: return {}
	var first: Dictionary = nearest[0].phase
	var second: Dictionary = nearest[1].phase
	var total: float = nearest[0].distance + nearest[1].distance
	var blend: float = nearest[0].distance / total if total > 0.001 else 0.0
	var result: Dictionary = {}
	for key: String in first:
		if key == "name" or key == "time_center": continue
		if first[key] is Color: result[key] = (first[key] as Color).lerp(second[key], blend)
		elif first[key] is float: result[key] = lerpf(first[key], second[key], blend)
	return result
