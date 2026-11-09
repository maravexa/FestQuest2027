extends RefCounted
## Portable data only. No resource loading, executable hooks or card registration occurs here.
const Customization = preload("res://mods/iconic_elements/scripts/card_customization.gd")
const FORMAT := "iconic_elements.customizations"
const VERSION := 1
const RULESET := "iconic_elements_original"
const MAX_BYTES := 1024 * 1024
const MAX_CARDS := 478

static func encode(changes: Dictionary, originals: Dictionary, revision: String) -> Dictionary:
	var entries: Array = []
	var ids := changes.keys()
	for id: Variant in ids:
		if not id is String: return _fail("Card identities must be strings.")
	ids.sort()
	for id: Variant in ids:
		entries.append({"id": id, "changes": changes[id]})
	var value := {"format": FORMAT, "version": VERSION, "ruleset": RULESET,
		"catalog_revision": revision, "cards": entries}
	var checked := validate(value, originals, revision)
	if int(checked.error) != OK: return checked
	var text := JSON.stringify(value, "\t")
	if text.to_utf8_buffer().size() > MAX_BYTES: return _fail("Overlay exceeds the 1 MiB limit.")
	return {"error": OK, "text": text, "cards": checked.cards}

static func parse(text: String, originals: Dictionary, revision: String) -> Dictionary:
	if text.to_utf8_buffer().size() > MAX_BYTES: return _fail("Overlay exceeds the 1 MiB limit.")
	var parser := JSON.new()
	if parser.parse(text) != OK: return _fail("Overlay is not valid JSON; nothing was imported.")
	return validate(parser.data, originals, revision)

static func validate(value: Variant, originals: Dictionary, revision: String) -> Dictionary:
	if not value is Dictionary: return _fail("Overlay must be a JSON object.")
	for key: Variant in value:
		if key not in ["format", "version", "ruleset", "catalog_revision", "cards"]:
			return _fail("Unsupported overlay field: " + str(key))
	if value.get("format") != FORMAT or not (value.get("version") is int or value.get("version") is float) or value.get("version") != VERSION:
		return _fail("Unsupported overlay format or version; keep the original file unchanged.", ERR_UNAVAILABLE)
	if value.get("ruleset") != RULESET or value.get("catalog_revision") != revision:
		return _fail("This overlay targets a different ruleset or catalogue revision.", ERR_UNAVAILABLE)
	if not value.get("cards") is Array or value.cards.size() > MAX_CARDS:
		return _fail("Overlay cards must be a bounded list.")
	var result: Dictionary = {}
	for entry: Variant in value.cards:
		if not entry is Dictionary or entry.size() != 2 or not entry.has("id") or not entry.has("changes"):
			return _fail("Each card entry must contain only id and changes.")
		var id: Variant = entry.id
		if not id is String or not originals.has(id): return _fail("Unknown Original card identity: " + str(id))
		if result.has(id): return _fail("Duplicate card identity: " + id)
		if not _safe_changes(entry.changes) or not Customization.valid(entry.changes):
			return _fail("Unsupported or invalid customization for " + id)
		result[id] = entry.changes.duplicate(true)
		for field: String in result[id]:
			if Customization.RANGES.has(field): result[id][field] = int(result[id][field])
	return {"error": OK, "cards": result, "message": ""}

static func _safe_changes(value: Variant, depth: int = 0) -> bool:
	if depth > 8: return false
	if value is Dictionary:
		for key: Variant in value:
			if not key is String or key.length() > 64 or not _safe_changes(value[key], depth + 1): return false
		if value.has("art_focus"):
			var focus: Variant = value.art_focus
			if not focus is Dictionary: return false
			for key: String in focus:
				if key not in ["focal_point", "zoom"]: return false
			if not focus.get("focal_point") is Array or focus.focal_point.size() != 2: return false
			for coordinate: Variant in focus.focal_point:
				if not (coordinate is int or coordinate is float): return false
			if focus.has("zoom") and not (focus.zoom is int or focus.zoom is float): return false
		return true
	if value is Array:
		if value.size() > 32: return false
		for item: Variant in value:
			if not _safe_changes(item, depth + 1): return false
		return true
	if value is bool: return true
	if value is String: return value.length() <= 64
	if value is int or value is float: return is_finite(float(value))
	return false

static func _fail(message: String, code: Error = ERR_INVALID_DATA) -> Dictionary:
	return {"error": code, "message": message, "cards": {}}
