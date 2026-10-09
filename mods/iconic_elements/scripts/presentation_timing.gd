extends RefCounted
## Iconic Elements shares the TCG animation preference and its exact timing contract.
const HAND_EDGE := 190.0
const HAND_STEP := 38.0
## Flash arrows have a two-second internal lifetime. Scaling their input to two
## thirds keeps their complete tail one third shorter than other beat effects.
const TRACER_DURATION_SCALE := 2.0 / 3.0

static func step_delay() -> float:
	return MatchAnimation.step_delay()

static func duration(base_seconds: float = 1.0) -> float:
	return MatchAnimation.duration(base_seconds)

static func tracer_duration() -> float:
	return duration(TRACER_DURATION_SCALE)
