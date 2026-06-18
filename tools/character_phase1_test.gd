## character_phase1_test.gd — headless unit tests for the Phase 1 morph pipeline.
##
## Covers: MorphComposer composition rules + order-independence, the CharacterDefinitionBridge cosmetics
## round-trip, and the CharacterDefinition v1→v2 skeletal migration. Pure logic (no scene), so it runs via:
##   godot --headless -s res://tools/character_phase1_test.gd
## Exit 0 = all pass, 1 = a failure (CI-gateable). Output routes through DebugLog ([CHARSTD]).
extends SceneTree

var _failures: int = 0


func _initialize() -> void:
	DebugLog.character("[CHARSTD] ───────── Character Phase 1 tests ─────────")
	_test_compose_neutral()
	_test_compose_order_independent()
	_test_master_sets_region_default()
	_test_granular_offset()
	_test_master_plus_granular_clamps()
	_test_comp_independent_of_gender()
	_test_face_passthrough()
	_test_bridge_roundtrip()
	_test_skeletal_migration()
	DebugLog.character("[CHARSTD] ───────── RESULT: %s (%d failures) ─────────" % [
		("PASS" if _failures == 0 else "FAIL"), _failures])
	quit(0 if _failures == 0 else 1)


# ── MorphComposer ─────────────────────────────────────────────────────────────────────────────────

func _test_compose_neutral() -> void:
	# Empty input (everything defaults to 0.5) → every blendshape weight is 0.
	var out: Dictionary = MorphComposer.compose({})
	var ok: bool = true
	for name: String in out:
		if not is_zero_approx(float(out[name])):
			ok = false
	_assert(ok, "compose(neutral) → all blendshape weights 0")


func _test_compose_order_independent() -> void:
	var a: Dictionary = {}
	a[&"body.gender"] = 0.8
	a[&"body.hips"] = 0.3
	a[&"body.weight"] = 0.6
	a[&"face.nose_length"] = 0.7
	# Same values, different insertion order.
	var b: Dictionary = {}
	b[&"face.nose_length"] = 0.7
	b[&"body.weight"] = 0.6
	b[&"body.gender"] = 0.8
	b[&"body.hips"] = 0.3
	_assert(_dict_approx_eq(MorphComposer.compose(a), MorphComposer.compose(b)),
		"compose is order-independent")


func _test_master_sets_region_default() -> void:
	# Full masc (gender=1) with neutral regions → each region takes its gender-bias default.
	var out: Dictionary = MorphComposer.compose({&"body.gender": 1.0})
	var ok: bool = (
		_approx(out.get("shoulder_width", 0.0), MorphComposer.GENDER_BIAS[&"body.shoulder_width"])
		and _approx(out.get("hips", 0.0), MorphComposer.GENDER_BIAS[&"body.hips"])
		and _approx(out.get("gender", 0.0), 1.0)
	)
	_assert(ok, "master gender sets region defaults + holistic gender weight")


func _test_granular_offset() -> void:
	# Gender neutral, shoulders maxed → shoulder weight is the pure granular offset (signed(1.0)=1.0).
	var out: Dictionary = MorphComposer.compose({&"body.shoulder_width": 1.0})
	_assert(_approx(out.get("shoulder_width", 0.0), 1.0), "granular offset with neutral gender")


func _test_master_plus_granular_clamps() -> void:
	# gender=1 (bias +0.6) + shoulders=1 (offset +1.0) = 1.6 → clamped to 1.0.
	var out: Dictionary = MorphComposer.compose({&"body.gender": 1.0, &"body.shoulder_width": 1.0})
	_assert(_approx(out.get("shoulder_width", 0.0), 1.0), "master+granular clamps to [-1,1]")


func _test_comp_independent_of_gender() -> void:
	# weight composes the same regardless of gender.
	var fem: Dictionary = MorphComposer.compose({&"body.gender": 0.0, &"body.weight": 0.75})
	var masc: Dictionary = MorphComposer.compose({&"body.gender": 1.0, &"body.weight": 0.75})
	var ok: bool = (
		_approx(fem.get("weight", -9.0), 0.5)
		and _approx(masc.get("weight", -9.0), 0.5)
	)
	_assert(ok, "comp channels (weight) are gender-independent")


func _test_face_passthrough() -> void:
	var out: Dictionary = MorphComposer.compose({&"face.nose_length": 0.75})
	_assert(_approx(out.get("nose_length", 0.0), 0.5), "face channel passes through as direct signed weight")


# ── Bridge round-trip ─────────────────────────────────────────────────────────────────────────────

func _test_bridge_roundtrip() -> void:
	var cos: Dictionary = {
		"hair": &"long", "hair_color": 2, "skin": 1,
		"body_masc": 0.8, "body_shoulders": 0.65, "body_chest": 0.4, "body_hips": 0.55,
		"body_weight": 0.7, "body_muscle": 0.6, "body_height": 0.9, "body_limb": 0.35,
	}
	var def: CharacterDefinition = CharacterDefinitionBridge.from_cosmetics(&"rt", "Round Trip", cos)
	var back: Dictionary = CharacterDefinitionBridge.to_cosmetics(def)
	var expect: Dictionary = CosmeticsCatalog.normalize(cos)
	var ok: bool = true
	for key: String in CosmeticsCatalog.ALL_BODY_KEYS:
		if not _approx(float(back.get(key, -9.0)), float(expect.get(key, -8.0))):
			ok = false
			DebugLog.character("[CHARSTD]   bridge key '%s': %s vs %s" % [key, back.get(key), expect.get(key)])
	# Portrait invariant: def.skin must NOT carry body shape keys.
	for key: String in CosmeticsCatalog.ALL_BODY_KEYS:
		if def.skin.has(key):
			ok = false
			DebugLog.character("[CHARSTD]   skin leaked body key '%s'" % key)
	_assert(ok, "CharacterDefinitionBridge cosmetics round-trip is lossless + skin is shape-free")


# ── Migration ─────────────────────────────────────────────────────────────────────────────────────

func _test_skeletal_migration() -> void:
	# v1 (multipliers) → current. height 1.15 → uniform overall size; arm/leg 1.0 → neutral limbs. After the
	# v2→v3 split the uniform size lands in body_scale, the limb axis splits into body_arm/body_leg, and the
	# new VERTICAL-only body_height defaults neutral (absent).
	var v1: Dictionary = {"schema_version": 1, "skeletal": {"height": 1.15, "arm_length": 1.0, "leg_length": 1.0}}
	var migrated: Dictionary = CharacterDefinition.migrate(v1, 1)
	var skel: Dictionary = migrated.get("skeletal", {})
	var ok: bool = (
		int(migrated.get("schema_version", 0)) == CharacterDefinition.SCHEMA_VERSION
		and _approx(float(skel.get("body_scale", -9.0)), 1.0)
		and _approx(float(skel.get("body_arm", -9.0)), 0.5)
		and _approx(float(skel.get("body_leg", -9.0)), 0.5)
		and not skel.has("height")
		and not skel.has("body_limb")
	)
	_assert(ok, "CharacterDefinition v1→v3 skeletal migration (mult → normalized → split axes)")

	# A pure v2 def (already normalized) splits on load: uniform body_height → body_scale; body_limb → arm+leg.
	var v2: Dictionary = {"schema_version": 2, "skeletal": {"body_height": 0.8, "body_limb": 0.3}}
	var up: Dictionary = CharacterDefinition.migrate(v2, 2)
	var s2: Dictionary = up.get("skeletal", {})
	var ok2: bool = (
		_approx(float(s2.get("body_scale", -9.0)), 0.8)
		and _approx(float(s2.get("body_arm", -9.0)), 0.3)
		and _approx(float(s2.get("body_leg", -9.0)), 0.3)
		and not s2.has("body_height")
		and not s2.has("body_limb")
	)
	_assert(ok2, "CharacterDefinition v2→v3 skeletal split (body_height→scale, limb→arm+leg)")


# ── Harness ───────────────────────────────────────────────────────────────────────────────────────

func _assert(cond: bool, label: String) -> void:
	if cond:
		DebugLog.character("[CHARSTD]   PASS  %s" % label)
	else:
		_failures += 1
		DebugLog.character("[CHARSTD]   FAIL  %s" % label)


func _approx(a: float, b: float) -> bool:
	return absf(a - b) < 0.0001


func _dict_approx_eq(a: Dictionary, b: Dictionary) -> bool:
	if a.size() != b.size():
		return false
	for k: Variant in a:
		if not b.has(k) or not _approx(float(a[k]), float(b[k])):
			return false
	return true
