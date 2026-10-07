class_name MatchAnimation
extends RefCounted
## Shared timing contract for combat bars, core matches and alternate-rules mods.
## Settings indices remain compatible with existing profiles: Instant / Fast / Slow.
const LEVELS: Array[String] = ["Instant", "Fast", "Slow"]
const STEP_SECONDS: Array[float] = [0.0, 0.5, 1.0]
const DURATION_SCALES: Array[float] = [0.0, 1.0, 2.0]

static func speed_index(game: StringName = &"tcg", key: StringName = &"animation_speed") -> int:
	return clampi(MiniGameSettings.video_index(game, key), 0, LEVELS.size() - 1)

static func step_delay(game: StringName = &"tcg", key: StringName = &"animation_speed") -> float:
	return STEP_SECONDS[speed_index(game, key)]

static func duration(base_seconds: float, game: StringName = &"tcg", key: StringName = &"animation_speed") -> float:
	return maxf(0.0, base_seconds) * DURATION_SCALES[speed_index(game, key)]
