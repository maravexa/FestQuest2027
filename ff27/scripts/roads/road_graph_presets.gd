## Starter authoring templates in local meters. Geometry is illustrative, not surveyed.
## No limits are inferred from surface or road class; an editor can set an authored limit.
extends RefCounted


static func profiles() -> Dictionary:
	return {
		"dirt": _make("local", "dirt", "none", 1, 0, 3.2, 0.30),
		"gravel": _make("local", "gravel", "none", 1, 1, 2.8, 0.35),
		"unpainted_pavement": _make("local", "asphalt", "none", 1, 1, 3.0, 0.30),
		"painted_pavement": _make("local", "asphalt", "lane_lines", 1, 1, 3.05, 0.40),
		"collector": _make("collector", "asphalt", "lane_lines", 1, 1, 3.35, 0.60),
		"highway_carriageway": _make("highway", "asphalt", "lane_lines", 3, 0, 3.65, 1.50),
		"exit_ramp": _make("ramp", "asphalt", "none", 1, 0, 3.65, 1.0)
	}


static func _make(kind: String, surface: String, markings: String, forward: int, reverse: int, width: float, shoulder: float) -> Dictionary:
	return {
		"kind": kind, "surface": surface, "markings": markings, "lanes_forward": forward, "lanes_reverse": reverse,
		"lane_width_m": width, "shoulder_left_m": shoulder, "shoulder_right_m": shoulder,
		"speed_limit_mph": null, "speed_source": null
	}
