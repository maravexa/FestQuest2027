## Map-bound authoring document codec. The raw import is immutable and supplied
## by the map, not inferred from whichever authored file happens to be loaded.
extends RefCounted

const Baker = preload("res://ff27/scripts/roads/road_graph_baker.gd")
const SCHEMA := 1
const MAX_BYTES := 2 * 1024 * 1024
const MAX_NODES := 1024
const MAX_SEGMENTS := 1024
const MAX_PROFILES := 128
const MAX_PARKING := 128
const GRAPH_KEYS := ["format", "map_id", "nodes", "profiles", "segments", "parking"]
const LOT_KEYS := ["segment", "polygon", "access"]
const NODE_KEYS := ["position", "grade"]
const PROFILE_KEYS := [
	"kind", "surface", "markings", "lanes_forward", "lanes_reverse", "lane_width_m",
	"shoulder_left_m", "shoulder_right_m", "speed_limit_mph", "speed_source"
]
const SEGMENT_KEYS := ["from", "to", "profile", "points"]
const DOCUMENT_KEYS := ["schema", "map_id", "base_sha256", "graph", "revision"]


## Produces detached JSON data plus validated geometry. The same canonical
## document bytes/revision are recovered after parsing a save back into memory.
static func encode(map_id: String, base_sha256: String, graph: Dictionary) -> Dictionary:
	if not valid_id(map_id) or not valid_sha256(base_sha256):
		return failure(ERR_INVALID_PARAMETER, "Invalid map or base revision.")
	if not _inspect_graph(graph, map_id):
		return failure(ERR_INVALID_DATA, "Invalid road graph shape, limits, or map ID.")
	var baked := Baker.bake(graph)
	if not baked.ok:
		return failure(ERR_INVALID_DATA, baked.error)
	var payload := {"schema": SCHEMA, "map_id": map_id, "base_sha256": base_sha256, "graph": graph}
	# JSON readers normalize numeric types. Normalize before hashing so int
	# literals from the editor and JSON numbers from storage hash the same way.
	var normalized: Dictionary = JSON.parse_string(JSON.stringify(payload, "", true, true))
	var revision := JSON.stringify(normalized, "", true, true).sha256_text()
	normalized.revision = revision
	var bytes := (JSON.stringify(normalized, "\t", true, true) + "\n").to_utf8_buffer()
	if bytes.size() > MAX_BYTES:
		return failure(ERR_OUT_OF_MEMORY, "Road graph exceeds the document size limit.")
	return {
		"ok": true, "found": true, "error": OK, "revision": revision, "graph": normalized.graph,
		"baked": baked, "bytes": bytes
	}


static func decode(map_id: String, base_sha256: String, bytes: PackedByteArray) -> Dictionary:
	if bytes.is_empty() or bytes.size() > MAX_BYTES:
		return failure(ERR_FILE_CORRUPT, "Road graph document size is invalid.")
	var parser := JSON.new()
	if parser.parse(bytes.get_string_from_utf8()) != OK or not parser.data is Dictionary:
		return failure(ERR_FILE_CORRUPT, "Road graph is not a JSON document.")
	var doc: Dictionary = parser.data
	if doc.size() != DOCUMENT_KEYS.size() or not _allows(doc, DOCUMENT_KEYS) or doc.get("schema") != SCHEMA:
		return failure(ERR_FILE_CORRUPT, "Unsupported road graph document schema.")
	if doc.get("map_id") != map_id or not doc.get("graph") is Dictionary or not valid_sha256(doc.get("revision")):
		return failure(ERR_FILE_CORRUPT, "Road graph belongs to another map or has invalid metadata.")
	if doc.get("base_sha256") != base_sha256:
		return failure(ERR_INVALID_DATA, "Road graph was authored against a different import revision.")
	var staged := encode(map_id, base_sha256, doc.graph)
	if not staged.ok:
		return staged
	if staged.revision != doc.revision:
		return failure(ERR_FILE_CORRUPT, "Road graph revision checksum does not match its contents.")
	return staged


static func failure(error: Error, message: String) -> Dictionary:
	return {"ok": false, "found": false, "error": error, "message": message, "revision": ""}


static func valid_id(value: Variant) -> bool:
	if not value is String or value.is_empty() or value.length() > 96:
		return false
	for ch in value:
		if not ch in "abcdefghijklmnopqrstuvwxyz0123456789_-":
			return false
	return true


static func valid_sha256(value: Variant) -> bool:
	if not value is String or value.length() != 64:
		return false
	for ch in value:
		if not ch in "0123456789abcdef":
			return false
	return true


static func _inspect_graph(graph: Dictionary, map_id: String) -> bool:
	if not _allows(graph, GRAPH_KEYS) or graph.get("map_id") != map_id:
		return false
	if not _number(graph.get("format")):
		return false
	for field in ["nodes", "profiles", "segments"]:
		if not graph.get(field) is Dictionary:
			return false
	if graph.nodes.size() > MAX_NODES or graph.profiles.size() > MAX_PROFILES or graph.segments.size() > MAX_SEGMENTS:
		return false
	for id: Variant in graph.nodes:
		var node: Variant = graph.nodes[id]
		if not _graph_id(id) or not node is Dictionary or not _allows(node, NODE_KEYS):
			return false
		if not _position(node.get("position")) or not _number(node.get("grade")):
			return false
	for id: Variant in graph.profiles:
		var profile: Variant = graph.profiles[id]
		if not _graph_id(id) or not profile is Dictionary or not _allows(profile, PROFILE_KEYS):
			return false
		for field: Variant in profile:
			if field in ["kind", "surface", "markings", "speed_source"]:
				if profile[field] == null and field == "speed_source":
					continue
				if not _graph_id(profile[field]):
					return false
			elif not (field == "speed_limit_mph" and profile[field] == null) and not _number(profile[field]):
				return false
	for id: Variant in graph.segments:
		var segment: Variant = graph.segments[id]
		if not _graph_id(id) or not segment is Dictionary or not _allows(segment, SEGMENT_KEYS):
			return false
		if not _graph_id(segment.get("from")) or not _graph_id(segment.get("to")) or not _graph_id(segment.get("profile")):
			return false
		var points: Variant = segment.get("points", [])
		if not points is Array or points.size() > Baker.MAX_CONTROL_POINTS:
			return false
		for pos: Variant in points:
			if not _position(pos):
				return false
	var parking: Variant = graph.get("parking", {})
	if not parking is Dictionary or parking.size()>MAX_PARKING:
		return false
	for id: Variant in parking:
		var lot: Variant=parking[id]
		if not valid_id(id) or not lot is Dictionary or lot.size()!=LOT_KEYS.size() or not _allows(lot,LOT_KEYS) \
				or not _graph_id(lot.get("segment")) or not graph.segments.has(lot.segment) or not _position(lot.get("access")) \
				or not lot.get("polygon") is Array or lot.polygon.size()<3 or lot.polygon.size()>32:
			return false
		for corner: Variant in lot.polygon:
			if not _position(corner):
				return false
	return true


static func _allows(doc: Dictionary, allowed: Array) -> bool:
	for key: Variant in doc:
		if not key is String or not key in allowed:
			return false
	return true


static func _graph_id(value: Variant) -> bool:
	if not value is String or value.is_empty() or value.length() > 96:
		return false
	for ch in value:
		if not ch in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-.":
			return false
	return true


static func _position(value: Variant) -> bool:
	return value is Array and value.size() == 3 and _number(value[0]) and _number(value[1]) and _number(value[2])


static func _number(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(float(value))
