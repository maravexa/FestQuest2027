extends RefCounted
## Stored indices remain compatible, while Elements uses its requested three-speed cadence.
const STEP_SECONDS: Array[float] = [0.7, 0.25, 0.025]
const DURATION_SCALES: Array[float] = [1.4, 0.7, 0.25]
# Readability is independent of combat speed; each total exceeds twice code23.
const FLASH_HOLD: Array[float] = [4.0, 2.8, 1.4]
const FLASH_FADE: Array[float] = [2.0, 1.4, 0.7]
const HANDOFF: Array[float] = [1.4, 1.0, 0.65]
static func flash_hold() -> float: return FLASH_HOLD[MatchAnimation.speed_index()]
static func flash_fade() -> float: return FLASH_FADE[MatchAnimation.speed_index()]
static func handoff_delay() -> float: return HANDOFF[MatchAnimation.speed_index()]

const HAND_EDGE := 190.0
const HAND_STEP := 38.0
## Flash arrows have a two-second internal lifetime. Scaling their input to two
## thirds keeps their complete tail one third shorter than other beat effects.
const TRACER_DURATION_SCALE := 2.0 / 3.0

static func step_delay() -> float:
	return STEP_SECONDS[MatchAnimation.speed_index()]

static func duration(base_seconds: float = 1.0) -> float:
	return maxf(0.0, base_seconds) * DURATION_SCALES[MatchAnimation.speed_index()]

static func tracer_duration() -> float:
	return duration(TRACER_DURATION_SCALE)
