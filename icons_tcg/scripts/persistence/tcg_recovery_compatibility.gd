extends RefCounted
## Exact installed-implementation aliases for independently verified equivalent TCG saves.
## This product policy never comes from a saved game. Actual build provenance stays unchanged.
const POLICY = preload("res://icons_tcg/data/recovery_compatibility.tres")

static func current(implementation: String) -> String:
	return resolve(implementation, POLICY.get_meta("policy", {}))

static func resolve(implementation: String, policy: Variant) -> String:
	if not _sha(implementation) or not policy is Dictionary or policy.size() != 2 or not policy.get("record") is Dictionary or not _sha(policy.get("checksum")): return ""
	var record: Dictionary = policy.record
	if record.size() != 2 or not record.get("version") is int or record.version != 1 or not record.get("bindings") is Array or record.bindings.is_empty() or record.bindings.size() > 16: return ""
	if JSON.stringify(record, "", true, true).sha256_text() != policy.checksum: return ""
	var seen := {}
	var compatible := implementation
	for binding: Variant in record.bindings:
		if not binding is Dictionary or binding.size() != 2 or not _sha(binding.get("implementation")) or not _sha(binding.get("compatible_rules")): return ""
		if seen.has(binding.implementation) or binding.implementation == binding.compatible_rules: return ""
		seen[binding.implementation] = true
		if binding.implementation == implementation: compatible = binding.compatible_rules
	return compatible

static func _sha(value: Variant) -> bool:
	if not value is String or value.length() != 64: return false
	for ch: String in value:
		if not "0123456789abcdef".contains(ch): return false
	return true
