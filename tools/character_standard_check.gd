## character_standard_check.gd — headless CLI validation of the frozen character standard (Phase 0).
##
## Runs the two acceptance checks that don't need a rendered scene:
##   • validate_registries()  — MorphRegistry / SlotRegistry are additive-only vs their snapshots.
##   • validate_bonemap()     — every SkeletonProfileHumanoid bone has a concrete MakeHuman source.
## Plus a frozen-constant cross-check (PROFILE_BONES vs the live SkeletonProfileHumanoid, when an engine is
## present) and the body-shape compat-shim round-trip (legacy sliders → morphs → sliders, lossless).
##
## Run:  godot --headless -s res://tools/character_standard_check.gd
## Exit: 0 when everything passes, 1 otherwise (so CI can gate on it). Output goes through DebugLog so it
## lands on stdout without tripping the no-bare-print() rule.
extends SceneTree


func _initialize() -> void:
	var ok: bool = true
	DebugLog.character("[CHARSTD] ───────── Character Standard Check (Phase 0) ─────────")
	DebugLog.character("[CHARSTD] skeleton=%s  body=%s" % [CharacterStandard.SKELETON_VERSION, CharacterStandard.BODY_VERSION])

	ok = _check_profile_constant() and ok
	ok = _check_registries() and ok
	ok = _check_bonemap() and ok
	ok = _check_compat_roundtrip() and ok

	DebugLog.character("[CHARSTD] ───────── RESULT: %s ─────────" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)


## Cross-checks the frozen PROFILE_BONES constant against the live engine profile (catches an engine
## upgrade that changes the humanoid profile out from under the constant).
func _check_profile_constant() -> bool:
	var live: Array[StringName] = CharacterStandard.profile_bone_names()
	if live.is_empty():
		DebugLog.character("[CHARSTD] profile cross-check: no live SkeletonProfileHumanoid available (skipped).")
		return true
	if live.size() != CharacterStandard.PROFILE_BONES.size():
		DebugLog.character("[CHARSTD] FAIL profile size: constant=%d live=%d" % [CharacterStandard.PROFILE_BONES.size(), live.size()])
		return false
	for i: int in range(live.size()):
		if live[i] != CharacterStandard.PROFILE_BONES[i]:
			DebugLog.character("[CHARSTD] FAIL profile bone %d: constant='%s' live='%s'" % [i, CharacterStandard.PROFILE_BONES[i], live[i]])
			return false
	DebugLog.character("[CHARSTD] profile cross-check OK (%d bones match the live profile)." % live.size())
	return true


func _check_registries() -> bool:
	var r: Dictionary = CharacterRegistryValidation.validate_registries()
	for note: String in r["notes"]:
		DebugLog.character("[CHARSTD] registry note: " + note)
	for err: String in r["errors"]:
		DebugLog.character("[CHARSTD] registry ERROR: " + err)
	DebugLog.character("[CHARSTD] registries: %s (%d morph ids, %d slot ids)" % [
		("OK" if r["ok"] else "FAIL"), MorphRegistry.ids().size(), SlotRegistry.ids().size()])
	return bool(r["ok"])


func _check_bonemap() -> bool:
	var bm: CharacterBoneMap = CharacterBoneMap.for_body_v1()
	var r: Dictionary = bm.validate_bonemap()  # no live rig in headless — validates static completeness.
	for err: String in r["errors"]:
		DebugLog.character("[CHARSTD] bonemap ERROR: " + err)
	DebugLog.character("[CHARSTD] bonemap: %s (%d profile bones, %d non-clean mappings to report)" % [
		("OK" if r["ok"] else "FAIL"), CharacterStandard.PROFILE_BONES.size(), (r["unclean"] as Array).size()])
	for u: Dictionary in r["unclean"]:
		DebugLog.character("[CHARSTD]   %-22s %-10s %s" % [u["bone"], u["kind"], u["note"]])
	return bool(r["ok"])


## The acceptance round-trip: legacy slider values → morph weights → back to slider values, lossless.
func _check_compat_roundtrip() -> bool:
	var ok: bool = true
	var cases: Array[float] = [0.0, 0.25, 0.5, 0.75, 1.0]
	for s: float in cases:
		var cos: Dictionary = {"body_shoulders": s, "body_chest": s, "body_hips": s}
		var weights: Dictionary = BodyShapeCompat.to_morph_weights(cos)
		var back: Dictionary = BodyShapeCompat.to_cosmetics(weights)
		for key: String in ["body_shoulders", "body_chest", "body_hips"]:
			if not is_equal_approx(float(back[key]), s):
				DebugLog.character("[CHARSTD] FAIL compat round-trip %s: %f -> %f" % [key, s, back[key]])
				ok = false
	DebugLog.character("[CHARSTD] compat shim round-trip: %s" % ("OK" if ok else "FAIL"))
	return ok
