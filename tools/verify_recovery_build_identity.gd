extends Node
const Identity = preload("res://shared/persistence/recovery_build_identity.gd")
var checks := 0
var failures := 0
func check(ok: bool, label: String) -> void:
	checks += 1
	print(("ok " if ok else "FAIL ") + label)
	if not ok: failures += 1
func _ready() -> void:
	var source := "res://rules.gd"
	var hash_a := "a".repeat(64)
	var hash_b := "b".repeat(64)
	var record := {"schema": 1, "sources": {source: hash_a}, "native": {}}
	var envelope := {"record": record, "checksum": Identity.checksum(record)}
	var valid := Identity.validate(JSON.parse_string(JSON.stringify(envelope)))
	check(not valid.is_empty(), "checksummed JSON manifest validates")
	check(Identity.resolve_sources([source], {}, valid).get(source) == hash_a, "stripped source resolves packaged provenance")
	check(Identity.resolve_sources([source], {source: hash_a}, valid).get(source) == hash_a, "readable source agrees with package")
	check(Identity.resolve_sources([source], {source: hash_b}, valid).is_empty(), "changed readable source cannot hide behind manifest")
	check(Identity.resolve_sources([source, "res://missing.gd"], {}, valid).is_empty(), "missing required dependency fails closed")
	var damaged := envelope.duplicate(true)
	damaged.record.sources[source] = hash_b
	check(Identity.validate(damaged).is_empty(), "tampered manifest checksum rejected")
	damaged.checksum = Identity.checksum(damaged.record)
	damaged.record.schema = 9
	damaged.checksum = Identity.checksum(damaged.record)
	check(Identity.validate(damaged).is_empty(), "unsupported schema rejected even with valid checksum")
	damaged = envelope.duplicate(true)
	damaged.record.sources["res://../outside.gd"] = hash_a
	damaged.checksum = Identity.checksum(damaged.record)
	check(Identity.validate(damaged).is_empty(), "traversal dependency rejected")
	damaged = envelope.duplicate(true)
	damaged.record.native["unexpected.so"] = {"sha256": hash_a, "rules_revision": "1"}
	damaged.checksum = Identity.checksum(damaged.record)
	check(Identity.validate(damaged).is_empty(), "unknown native target rejected")
	var actual := preload("res://addons/iconic_elements_export/recovery_manifest_sources.gd").augment(Identity.build_manifest(["iconic_elements_native.linux.x86_64.so"]))
	check(not actual.is_empty() and not Identity.validate(actual).is_empty(), "actual source and verified native artifact generate valid manifest")
	check(not Identity.source_identity([Identity.SELF_PATH]).is_empty(), "development hashes actual helper source")
	check(Identity.packaged_manifest().is_empty(), "development runtime never trusts generated fallback")
	var fixture := OS.get_environment("RECOVERY_BUILD_MANIFEST_FIXTURE")
	if not fixture.is_empty():
		var other := Identity.validate(JSON.parse_string(FileAccess.get_file_as_string(fixture)))
		if not other.is_empty() and Identity.checksum(other) != actual.checksum:
			for path in actual.record.sources:
				if actual.record.sources[path] != other.sources.get(path): print("CHANGED INPUT ", path)
		check(not other.is_empty() and Identity.checksum(other) == actual.checksum, "Python staging and Godot exporter produce identical provenance")
	print("RECOVERY BUILD IDENTITY: %d checks; %d failures" % [checks, failures])
	get_tree().quit(0 if failures == 0 else 1)
