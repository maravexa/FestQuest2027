## GearFit — the per-item grip-fit override layer for bone-mounted (held / worn-rigid) equipment.
##
## EquipmentData ships every core gear piece with a NORMALISED grip convention (long axis +Y, grip at
## the origin), so its default model_pos / model_rot are zero and the piece "just stands up" in the hand.
## That convention can't be hit by every asset — a modded weapon may be modelled diagonally, off-origin,
## or facing the wrong way — and even core gear sometimes wants a small per-pose nudge. GearFit is that
## escape hatch: a per-item { pos, rot, height } override, dialled in live by the Character Creator's
## "Adjust Fit" tool and persisted to user:// so it survives restarts and ships with a mod.
##
## Resolution: get_fit(item_id) returns the EquipmentData defaults with any saved override layered on top
## (override wins per-field). PlayerAvatar._build_equipment_model reads through here, so an override takes
## effect the next time the piece is (re)built — which the creator forces by re-applying the loadout.
##
## Pure data + a JSON file; no scene deps. Overrides are keyed by item_id (String), matching EquipmentData.
class_name GearFit

## Where the per-item overrides persist (one shared file; small, human-diffable JSON for modders).
const OVERRIDE_PATH: String = "user://gear_fit_overrides.json"

## item_id(String) → { "pos": Vector3, "rot": Vector3, "height": float }. Loaded lazily on first access.
static var _overrides: Dictionary = {}
static var _loaded: bool = false


## The effective fit for `item_id`: EquipmentData's model_pos / model_rot / model_height (the normalised
## defaults) with any saved override layered on top. Always returns a full { pos, rot, height } dict, so
## callers don't branch on presence. height 0.0 means "no explicit height" (the GLB keeps native scale or
## uses model_size — only model_height is overridable here, as size-fit pieces like the amulet aren't held).
static func get_fit(item_id: String) -> Dictionary:
	var data: Dictionary = EquipmentData.entry_for(item_id)
	# Default rotation: a hand-mounted piece that doesn't set its own model_rot inherits the held-gear
	# baseline tilt — the right hand gets the extra -15° Y grip twist, the left (shields) does not.
	# Everything else (e.g. a neck amulet) defaults to no rotation.
	var default_rot: Vector3 = Vector3.ZERO
	if not data.has("model_rot"):
		var attach: StringName = data.get("attach", &"")
		if attach == &"RightHand":
			default_rot = EquipmentData.HELD_DEFAULT_ROT_RIGHT
		elif attach == &"LeftHand":
			default_rot = EquipmentData.HELD_DEFAULT_ROT_LEFT
	var fit: Dictionary = {
		"pos": data.get("model_pos", Vector3.ZERO) as Vector3,
		"rot": data.get("model_rot", default_rot) as Vector3,
		"height": float(data.get("model_height", 0.0)),
		"scale": float(data.get("model_scale", 1.0)),
	}
	_ensure_loaded()
	var ov: Variant = _overrides.get(item_id)
	if ov is Dictionary:
		if ov.has("pos"):
			fit["pos"] = ov["pos"] as Vector3
		if ov.has("rot"):
			fit["rot"] = ov["rot"] as Vector3
		if ov.has("height"):
			fit["height"] = float(ov["height"])
		if ov.has("scale"):
			fit["scale"] = float(ov["scale"])
	return fit


## True when `item_id` has a saved override (so the creator can show a "modified" marker / enable Reset).
static func has_override(item_id: String) -> bool:
	_ensure_loaded()
	return _overrides.has(item_id)


## Saves a full override for `item_id` and persists. Pass the values the "Adjust Fit" sliders currently hold.
static func set_fit(item_id: String, pos: Vector3, rot: Vector3, height: float, scale: float) -> void:
	_ensure_loaded()
	_overrides[item_id] = {"pos": pos, "rot": rot, "height": height, "scale": scale}
	_save()


## Drops `item_id`'s override (reverting it to the EquipmentData default) and persists. No-op when absent.
static func clear_fit(item_id: String) -> void:
	_ensure_loaded()
	if _overrides.erase(item_id):
		_save()


## ---- persistence -------------------------------------------------------------------------------

## Reads the override file once per session. Missing / malformed file → empty (defaults everywhere).
static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	_overrides = {}
	if not FileAccess.file_exists(OVERRIDE_PATH):
		return
	var f: FileAccess = FileAccess.open(OVERRIDE_PATH, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		return
	for id: Variant in parsed:
		var e: Variant = parsed[id]
		if not (e is Dictionary):
			continue
		var entry: Dictionary = {}
		if e.has("pos"):
			entry["pos"] = _to_vec3(e["pos"])
		if e.has("rot"):
			entry["rot"] = _to_vec3(e["rot"])
		if e.has("height"):
			entry["height"] = float(e["height"])
		if e.has("scale"):
			entry["scale"] = float(e["scale"])
		if not entry.is_empty():
			_overrides[str(id)] = entry


## Writes the overrides back as JSON ({ id: { pos:[x,y,z], rot:[x,y,z], height:f } }), arrays so it's
## portable / mod-editable. Best-effort: a write failure just leaves the in-memory overrides live.
static func _save() -> void:
	var out: Dictionary = {}
	for id: Variant in _overrides:
		var e: Dictionary = _overrides[id]
		var rec: Dictionary = {}
		if e.has("pos"):
			rec["pos"] = _from_vec3(e["pos"])
		if e.has("rot"):
			rec["rot"] = _from_vec3(e["rot"])
		if e.has("height"):
			rec["height"] = float(e["height"])
		if e.has("scale"):
			rec["scale"] = float(e["scale"])
		out[str(id)] = rec
	var f: FileAccess = FileAccess.open(OVERRIDE_PATH, FileAccess.WRITE)
	if f == null:
		push_warning("GearFit: could not open '%s' for write." % OVERRIDE_PATH)
		return
	f.store_string(JSON.stringify(out, "\t"))
	f.close()


static func _to_vec3(v: Variant) -> Vector3:
	if v is Array and v.size() >= 3:
		return Vector3(float(v[0]), float(v[1]), float(v[2]))
	return Vector3.ZERO


static func _from_vec3(v: Vector3) -> Array:
	return [v.x, v.y, v.z]
