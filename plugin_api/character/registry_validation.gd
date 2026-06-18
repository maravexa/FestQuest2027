## CharacterRegistryValidation — the additive-only GUARD for the character registries.
##
## Diffs the live MorphRegistry / SlotRegistry against their checked-in snapshots and FAILS when a stable
## id was RENAMED, RENUMBERED, or REMOVED. Additions are allowed (that is the whole point of additive-only)
## and are reported as informational notes. This is the executable form of the Phase-0 hard invariant
## "morph/slot ids may be deprecated but never renamed or renumbered".
##
## Pure data + FileAccess (no scene tree), so it runs headless from tools/character_standard_check.gd.
class_name CharacterRegistryValidation

const MORPH_SNAPSHOT: String = "res://plugin_api/character/snapshots/morph_registry.snapshot.json"
const SLOT_SNAPSHOT: String = "res://plugin_api/character/snapshots/slot_registry.snapshot.json"


## Runs every registry check. Returns:
##   { "ok": bool, "errors": Array[String], "notes": Array[String] }
## `errors` are additive-only violations (a fail); `notes` are benign (new ids since the snapshot, etc.).
static func validate_registries() -> Dictionary:
	var errors: Array[String] = []
	var notes: Array[String] = []

	_check_morphs(errors, notes)
	_check_slots(errors, notes)

	return {"ok": errors.is_empty(), "errors": errors, "notes": notes}


## Convenience: runs validate_registries(), pushes each error as a warning, and returns the ok flag.
static func assert_valid() -> bool:
	var r: Dictionary = validate_registries()
	for e: String in r["errors"]:
		push_warning("CharacterRegistryValidation: " + e)
	return bool(r["ok"])


# ── Morph registry ────────────────────────────────────────────────────────────────────────────────

static func _check_morphs(errors: Array[String], notes: Array[String]) -> void:
	# Internal consistency: every live id is well-formed and unique.
	var seen: Dictionary = {}
	for id: StringName in MorphRegistry.ids():
		if not MorphRegistry.is_well_formed(id):
			errors.append("morph id '%s' is not namespaced (body.* / face.*)." % id)
		if seen.has(id):
			errors.append("morph id '%s' is duplicated in the registry." % id)
		seen[id] = true

	# Additive-only diff vs the snapshot.
	var snap: Dictionary = _load_json(MORPH_SNAPSHOT, errors)
	if snap.is_empty():
		return
	var channels: Array = snap.get("channels", [])
	var live_blend: Dictionary = {}  # id -> blend_shape, for the rename/renumber check.
	for id: StringName in MorphRegistry.ids():
		live_blend[String(id)] = MorphRegistry.blend_shape_name(id)
	for row: Variant in channels:
		var rec: Dictionary = row
		var sid: String = str(rec.get("id", ""))
		if not live_blend.has(sid):
			errors.append("morph channel '%s' was REMOVED or RENAMED (still in snapshot, gone from registry). Deprecate, don't delete." % sid)
			continue
		var snap_blend: String = str(rec.get("blend_shape", ""))
		if live_blend[sid] != snap_blend:
			errors.append("morph channel '%s' changed blend_shape '%s' -> '%s'. The blendshape binding is frozen." % [sid, snap_blend, live_blend[sid]])

	# New ids since the snapshot — allowed; report as notes.
	var snap_ids: Dictionary = {}
	for row: Variant in channels:
		snap_ids[str((row as Dictionary).get("id", ""))] = true
	for id: StringName in MorphRegistry.ids():
		if not snap_ids.has(String(id)):
			notes.append("new morph channel '%s' (added since snapshot — remember to append it to the snapshot)." % id)


# ── Slot registry ─────────────────────────────────────────────────────────────────────────────────

static func _check_slots(errors: Array[String], notes: Array[String]) -> void:
	# Internal consistency: unique ids and unique bits.
	var seen_id: Dictionary = {}
	var seen_bit: Dictionary = {}
	for e: Dictionary in SlotRegistry.ENTRIES:
		var sid: StringName = e["id"]
		var bit: int = int(e["bit"])
		if seen_id.has(sid):
			errors.append("slot id '%s' is duplicated." % sid)
		seen_id[sid] = true
		if seen_bit.has(bit):
			errors.append("slot bit %d is used by more than one slot ('%s' collides)." % [bit, sid])
		seen_bit[bit] = true

	# Additive-only diff vs the snapshot.
	var snap: Dictionary = _load_json(SLOT_SNAPSHOT, errors)
	if snap.is_empty():
		return
	var slots: Array = snap.get("slots", [])
	var live_bit: Dictionary = {}  # id -> bit
	for e: Dictionary in SlotRegistry.ENTRIES:
		live_bit[String(e["id"])] = int(e["bit"])
	for row: Variant in slots:
		var rec: Dictionary = row
		var sid2: String = str(rec.get("id", ""))
		if not live_bit.has(sid2):
			errors.append("slot '%s' was REMOVED or RENAMED (still in snapshot, gone from registry). Deprecate, don't delete." % sid2)
			continue
		var snap_bit: int = int(rec.get("bit", -1))
		if live_bit[sid2] != snap_bit:
			errors.append("slot '%s' was RENUMBERED (bit %d -> %d). Slot numbers are frozen." % [sid2, snap_bit, live_bit[sid2]])

	var snap_ids: Dictionary = {}
	for row: Variant in slots:
		snap_ids[str((row as Dictionary).get("id", ""))] = true
	for e: Dictionary in SlotRegistry.ENTRIES:
		if not snap_ids.has(String(e["id"])):
			notes.append("new slot '%s' (added since snapshot — remember to append it to the snapshot)." % e["id"])


# ── Snapshot regeneration (dev convenience; never called by validation) ─────────────────────────────

## Rewrites BOTH snapshot files to match the CURRENT registries. Run this ONLY when intentionally adding
## channels/slots, after confirming the change is purely additive — it is the deliberate "I accept this new
## baseline" step. Returns true on success. (Writes to res:// — editor/headless only.)
static func regenerate_snapshots() -> bool:
	var ok: bool = true

	var morph_rows: Array = []
	for id: StringName in MorphRegistry.ids():
		morph_rows.append({"id": String(id), "blend_shape": MorphRegistry.blend_shape_name(id)})
	ok = _write_json(MORPH_SNAPSHOT, {"version": 1, "channels": morph_rows}) and ok

	var slot_rows: Array = []
	for e: Dictionary in SlotRegistry.ENTRIES:
		slot_rows.append({"id": String(e["id"]), "bit": int(e["bit"])})
	ok = _write_json(SLOT_SNAPSHOT, {"version": 1, "slots": slot_rows}) and ok

	return ok


# ── IO helpers ──────────────────────────────────────────────────────────────────────────────────

static func _load_json(path: String, errors: Array[String]) -> Dictionary:
	if not FileAccess.file_exists(path):
		errors.append("snapshot '%s' is missing — cannot verify additive-only invariant." % path)
		return {}
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		errors.append("snapshot '%s' could not be opened." % path)
		return {}
	var text: String = f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		errors.append("snapshot '%s' is not valid JSON." % path)
		return {}
	return parsed as Dictionary


static func _write_json(path: String, data: Dictionary) -> bool:
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_warning("CharacterRegistryValidation: cannot write '%s'." % path)
		return false
	f.store_string(JSON.stringify(data, "\t"))
	f.close()
	return true
