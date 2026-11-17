extends RefCounted
## Authored Iconic Elements cadence in 21 Hz frames; independent of reward policy/audio.
const RATE := 21.0
const MANUAL := [25, 38, 64, 79]
const ALL := [19, 26, 46, 57]
const FINAL_PAUSE := 3.0 / RATE
static func profile() -> Dictionary:
	return {"manual": MANUAL.duplicate(), "all": ALL.duplicate()}
