extends Node
const Codec = preload("res://icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gd")
const Identity = preload("res://shared/persistence/recovery_build_identity.gd")
const Compatibility = preload("res://icons_tcg/scripts/persistence/tcg_recovery_compatibility.gd")
const BASELINE := "ca2aa9bceadd1863f7bb3f7fbb810b01bb47d37bd6152c28aedb23cd3199335c"
var failures := 0
func check(label: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1
func policy(record: Dictionary) -> Dictionary:
	return {"record": record, "checksum": JSON.stringify(record, "", true, true).sha256_text()}
func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		AudioMgr.request_quit(2); return
	run.call_deferred()
func run() -> void:
	var installed := Identity.source_identity(Codec.RULES_SOURCES)
	var equivalent := "11f74632f4ef22b4f5a29d7e287df6df260577a98de0e1d03bb1a055216737b5"
	check("balance rules keep a distinct save identity", installed != BASELINE and Compatibility.current(installed) == equivalent and Codec.rules_identity() == equivalent)
	var record := {"version": 1, "bindings": [{"implementation": "1".repeat(64), "compatible_rules": "2".repeat(64)}]}
	var data := policy(record)
	var before := JSON.stringify(data, "", true, true)
	check("exact implementation resolves one alias", Compatibility.resolve("1".repeat(64), data) == "2".repeat(64))
	check("unknown or changed implementation cannot inherit alias", Compatibility.resolve("3".repeat(64), data) == "3".repeat(64))
	check("policy input remains unchanged", JSON.stringify(data, "", true, true) == before)
	for malformed: Variant in [null, {}, {"record": record}, {"record": record, "checksum": "0".repeat(64)}]:
		check("damaged policy fails closed", Compatibility.resolve("1".repeat(64), malformed).is_empty())
	for invalid: Variant in ["", "F".repeat(64), "1".repeat(63), null, 1]:
		var bad := record.duplicate(true)
		bad.bindings[0].compatible_rules = invalid
		check("invalid digest grammar fails closed", Compatibility.resolve("1".repeat(64), policy(bad)).is_empty())
	var bad := record.duplicate(true)
	bad.version = 2
	check("future policy fails closed", Compatibility.resolve("1".repeat(64), policy(bad)).is_empty())
	bad = record.duplicate(true); bad.bindings.append(bad.bindings[0].duplicate())
	check("duplicate implementation fails closed", Compatibility.resolve("1".repeat(64), policy(bad)).is_empty())
	bad = record.duplicate(true); bad.bindings[0].compatible_rules = "1".repeat(64)
	check("self mapping fails closed", Compatibility.resolve("1".repeat(64), policy(bad)).is_empty())
	var factory := preload("res://tools/verify_tcg_match_checkpoint.gd").new()
	var manager: TCGMatchManager = factory.fixture(); factory.free()
	var snapshot: Dictionary = Codec.new().snapshot(manager).state
	check("new snapshots retain current balance identity", snapshot.rules_identity == equivalent)
	snapshot.rules_identity = BASELINE
	check("unapproved identity is still rejected", not Codec.new().restore(snapshot).ok)
	manager.free()
	print("TCG RECOVERY COMPATIBILITY: " + ("PASS" if failures == 0 else "FAIL"))
	AudioMgr.request_quit(0 if failures == 0 else 1)
