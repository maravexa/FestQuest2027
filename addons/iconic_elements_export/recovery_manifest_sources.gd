@tool
extends RefCounted
## Build-time consumer provenance. Do not edit the shared runtime identity merely
## to register another game: its self-hash belongs to existing retained saves.
const Identity = preload("res://shared/persistence/recovery_build_identity.gd")
const EMPIRE_CODEC := "res://empire_icon/scripts/persistence/ei_world_codec.gd"

static func augment(envelope: Dictionary) -> Dictionary:
	if Identity.validate(envelope).is_empty(): return {}
	if not FileAccess.file_exists(EMPIRE_CODEC): return envelope
	var pattern := RegEx.new()
	pattern.compile("const RULES_SOURCES := (\\[[^\\n]*\\])")
	var found := pattern.search(FileAccess.get_file_as_string(EMPIRE_CODEC))
	if found == null: return {}
	var paths: Variant = JSON.parse_string(found.get_string(1))
	if not paths is Array or paths.is_empty(): return {}
	var output := envelope.duplicate(true)
	for path: Variant in paths:
		if not path is String or not path.begins_with("res://") or not path.ends_with(".gd") or ".." in path or "\\" in path or not FileAccess.file_exists(path): return {}
		output.record.sources[path] = FileAccess.get_sha256(path)
	output.checksum = Identity.checksum(output.record)
	return output if not Identity.validate(output).is_empty() else {}
