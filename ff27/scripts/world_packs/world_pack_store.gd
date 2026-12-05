## Declarative Overworld packs. Separate from ModLoader: no resource-pack
## mount, hook compilation, or write access to Core/player data.
extends RefCounted

const RoadDocument := preload("res://ff27/scripts/roads/road_graph_document.gd")
const DIR := "user://world_packs"
const MANIFEST := "world_pack.json"
const SCHEMA := 1
const MAX_PACKS := 16
const MAX_OPERATIONS := 256
const MAX_MANIFEST_BYTES := 256 * 1024
const MAX_SELECTION_BYTES := 16 * 1024
const MAX_PARKING := 128
const TABLES := ["nodes", "profiles", "segments", "parking"]
const HEADER := ["schema", "pack_id", "map_id", "base_sha256", "operations"]
const OP_FIELDS := ["table", "id", "op", "value", "expected", "supersedes"]

var _root: String
var _pending := {}
var _active := {}


func _init(root := DIR) -> void:
	_root = root


## Optional per-installation map order at user://world_packs/enabled.json.
## Absence means no mods. Installation alone activates nothing. This is a
## selection preflight, not proof that the selected pack compiles for the map.
func enabled_ids_for(map_id: String) -> Dictionary:
	if not RoadDocument.valid_id(map_id):
		return _error("", map_id, "Invalid map identity.")
	var path := _root.path_join("enabled.json")
	if not FileAccess.file_exists(path):
		return {"ok": true, "pack_ids": [], "errors": []}
	var root_dir := DirAccess.open(_root)
	if root_dir == null or root_dir.is_link("enabled.json"):
		return _error("", "enabled.json", "Enabled selection must be a regular file.")
	var selected: Dictionary = _read_dictionary(path, MAX_SELECTION_BYTES)
	if not selected.ok:
		return _error("", "enabled.json", selected.message)
	var data: Dictionary = selected.data
	if not _has_only(data, ["schema", "maps"]) or data.get("schema") != SCHEMA \
			or not data.get("maps") is Dictionary or data.maps.size() > 64:
		return _error("", "enabled.json", "Unsupported world-pack selection schema.")
	var ordered: Variant = data.maps.get(map_id, [])
	if not ordered is Array or ordered.size() > MAX_PACKS:
		return _error("", map_id, "Enabled pack order must be a bounded array.")
	var seen := {}
	for id: Variant in ordered:
		if not RoadDocument.valid_id(id) or seen.has(id):
			return _error("", map_id, "Invalid or duplicate enabled pack ID.")
		seen[id] = true
	return {"ok": true, "pack_ids": ordered, "errors": []}


func stage_configured(map_id: String, base_sha256: String, core_graph: Dictionary, core_parking := {}) -> Dictionary:
	var selected := enabled_ids_for(map_id)
	if not selected.ok:
		_pending = {}
		return selected
	return stage_enabled(map_id, base_sha256, core_graph, selected.pack_ids, core_parking)


## No live changes. The consumer cooks and validates the returned graph and
## parking, then activates this revision at its safe scene-publication boundary.
func stage_enabled(map_id: String, base_sha256: String, core_graph: Dictionary,
		ordered_pack_ids: Array, core_parking := {}) -> Dictionary:
	_pending = {}
	if not RoadDocument.valid_id(map_id) or not RoadDocument.valid_sha256(base_sha256):
		return _error("", map_id, "Invalid map or source hash.")
	if ordered_pack_ids.size() > MAX_PACKS:
		return _error("", map_id, "Too many enabled packs.")
	var embedded: Variant = core_graph.get("parking", {})
	if not embedded is Dictionary or not core_parking.is_empty() and not embedded.is_empty():
		return _error("", "parking", "Core parking must have exactly one source table.")
	var parking: Dictionary = (embedded if core_parking.is_empty() else core_parking).duplicate(true)
	var source := core_graph.duplicate()
	source.erase("parking")
	var valid := _validate_features(map_id, base_sha256, source, parking, "")
	if not valid.ok:
		return valid
	var graph: Dictionary = valid.graph
	var tables := {"nodes": graph.nodes, "profiles": graph.profiles, "segments": graph.segments, "parking": parking}
	var owners := {}
	var seen := {}
	var current_pack := ""
	for pack_id: Variant in ordered_pack_ids:
		if not RoadDocument.valid_id(pack_id) or seen.has(pack_id):
			return _error("", map_id, "Invalid or duplicate enabled pack ID.")
		current_pack = pack_id
		seen[pack_id] = true
		var folder := _root.path_join(pack_id)
		var root_dir := DirAccess.open(_root)
		if root_dir == null or root_dir.is_link(pack_id):
			return _error(pack_id, MANIFEST, "Enabled pack folder missing or not a regular directory.")
		var pack_dir := DirAccess.open(folder)
		if pack_dir == null or pack_dir.is_link(MANIFEST):
			return _error(pack_id, MANIFEST, "Manifest must be a regular file in the pack folder.")
		var loaded := _read_dictionary(folder.path_join(MANIFEST), MAX_MANIFEST_BYTES)
		if not loaded.ok:
			return _error(pack_id, MANIFEST, loaded.message)
		var doc: Dictionary = loaded.data
		if not _has_only(doc, HEADER) or doc.size() != HEADER.size() or doc.get("schema") != SCHEMA:
			return _error(pack_id, MANIFEST, "Unsupported world-pack manifest schema.")
		if doc.pack_id != pack_id or doc.map_id != map_id:
			return _error(pack_id, MANIFEST, "Manifest identity does not match its folder or selected map.")
		if doc.base_sha256 != base_sha256:
			return _error(pack_id, MANIFEST, "Pack targets a different map-source revision; rebase before enabling.")
		if not doc.operations is Array or doc.operations.is_empty() or doc.operations.size() > MAX_OPERATIONS:
			return _error(pack_id, MANIFEST, "Missing or excessive patch operations.")
		var touched := {}
		for operation: Variant in doc.operations:
			var applied := _apply(operation, pack_id, tables, owners, touched)
			if not applied.ok:
				return applied
		# Diagnose a bad producer with its actual pack ID, not merely the last
		# enabled pack. A pack's published dependency order is explicit.
		valid = _validate_features(map_id, base_sha256, graph, parking, current_pack)
		if not valid.ok:
			return valid
	var candidate := {
		"map_id": map_id, "base_sha256": base_sha256, "graph": valid.graph,
		"parking": parking, "pack_ids": ordered_pack_ids.duplicate(),
	}
	candidate.revision = content_hash(candidate)
	_pending = candidate
	return {"ok": true, "errors": [], "candidate": candidate.duplicate(true)}


func activate(revision: String) -> bool:
	if _pending.is_empty() or _pending.revision != revision:
		return false
	_active = _pending
	_pending = {}
	return true


func active() -> Dictionary:
	return _active.duplicate(true)


## Same digest for JSON-decoded numbers and editor integer values. Exposed for
## pack exporters/rebase tools to compute the expected target revision.
static func content_hash(value: Variant) -> String:
	var canonical: Variant = JSON.parse_string(JSON.stringify(value, "", true, true))
	return JSON.stringify(canonical, "", true, true).sha256_text()


static func _apply(operation: Variant, pack_id: String, tables: Dictionary, owners: Dictionary,
		touched: Dictionary) -> Dictionary:
	if not operation is Dictionary or not _has_only(operation, OP_FIELDS):
		return _error(pack_id, "operations", "Invalid patch operation.")
	var table: Variant = operation.get("table")
	var id: Variant = operation.get("id")
	var op: Variant = operation.get("op")
	if not table in TABLES or not _feature_id(id) or not op in ["add", "replace", "remove"]:
		return _error(pack_id, "operations", "Invalid operation, table, or feature ID.")
	var feature: String = "%s/%s" % [table, id]
	if touched.has(feature):
		return _error(pack_id, feature, "A pack may edit a feature only once.")
	var rows: Dictionary = tables[table]
	var owner: String = owners.get(feature, "")
	var supersedes: Variant = operation.get("supersedes", "")
	if not supersedes is String or supersedes != owner:
		return _error(pack_id, feature, "Overlapping edit requires an explicit supersedes owner: '%s'." % owner)
	if op == "add":
		if rows.has(id) or operation.has("expected") or not operation.get("value") is Dictionary:
			return _error(pack_id, feature, "Add needs a unique ID and a feature object.")
	else:
		if not rows.has(id) or not RoadDocument.valid_sha256(operation.get("expected")) 				or operation.expected != content_hash(rows[id]):
			return _error(pack_id, feature, "Target missing or changed; rebase this edit.")
		if (op == "replace" and not operation.get("value") is Dictionary) 				or (op == "remove" and operation.has("value")):
			return _error(pack_id, feature, "Only replace supplies a feature object.")
	if op == "remove":
		rows.erase(id)
	else:
		rows[id] = operation.value
	owners[feature] = pack_id
	touched[feature] = true
	return {"ok": true}


static func _validate_features(map_id: String, base_sha256: String, graph: Dictionary,
		parking: Dictionary, pack_id: String) -> Dictionary:
	var roads := RoadDocument.encode(map_id, base_sha256, graph)
	if not roads.ok:
		return _error(pack_id, "roads", roads.message)
	if parking.size() > MAX_PARKING:
		return _error(pack_id, "parking", "Too many parking features.")
	for id: Variant in parking:
		var lot: Variant = parking[id]
		if not RoadDocument.valid_id(id) or not lot is Dictionary or not _has_only(lot, ["segment", "polygon", "access"]) 				or lot.size() != 3 or not _feature_id(lot.segment) or not graph.segments.has(lot.segment) 				or not lot.polygon is Array or lot.polygon.size() < 3 or lot.polygon.size() > 32 				or not _coordinate(lot.access):
			return _error(pack_id, "parking/" + str(id), "Invalid lot or missing road connection.")
		for point: Variant in lot.polygon:
			if not _coordinate(point):
				return _error(pack_id, "parking/" + str(id), "Invalid parking boundary coordinate.")
	return {"ok": true, "graph": roads.graph}


static func _feature_id(value: Variant) -> bool:
	if not value is String or value.is_empty() or value.length() > 96 or not value[0].is_valid_identifier() 			and not value[0] in "0123456789":
		return false
	for ch in value:
		if not ch in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-.":
			return false
	return true


static func _coordinate(value: Variant) -> bool:
	if not value is Array or value.size() != 3:
		return false
	for component: Variant in value:
		if not (component is float or component is int) or not is_finite(float(component)) 				or absf(float(component)) > 10_000_000.0:
			return false
	return true


static func _has_only(data: Dictionary, keys: Array) -> bool:
	for key: Variant in data:
		if not key in keys:
			return false
	return true


static func _read_dictionary(path: String, limit: int) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"ok": false, "message": "Cannot open JSON."}
	var size := file.get_length()
	if size <= 0 or size > limit:
		return {"ok": false, "message": "Invalid JSON size."}
	var raw := file.get_buffer(size)
	var parse := JSON.new()
	if raw.size() != size or parse.parse(raw.get_string_from_utf8()) != OK or not parse.data is Dictionary:
		return {"ok": false, "message": "Malformed JSON object."}
	return {"ok": true, "data": parse.data}


static func _error(pack_id: String, subject: String, message: String) -> Dictionary:
	return {"ok": false, "errors": [{"pack_id": pack_id, "subject": subject, "message": message}]}
