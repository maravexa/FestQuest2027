## An optional, hash-pinned offline map layer. Unknown is explicit and never filled by
## street classification, statutory defaults or the NYS Streets travel-speed field.
extends RefCounted

const PATH := "res://ff27/data/rochester/rochester-posted-limits.json"
const SOURCE := "https://gis.dot.ny.gov/hostingny/rest/services/Roadways/RoadwayDataViewer/MapServer/2"
const MAX_BYTES := 128*1024
var _mph_by_street: Dictionary = {}


func load_for_pack(packed: PackedByteArray) -> void:
	_mph_by_street.clear()
	if not FileAccess.file_exists(PATH):
		return
	var file := FileAccess.open(PATH,FileAccess.READ)
	if file == null or file.get_length() > MAX_BYTES:
		return
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(packed)
	var data: Variant = JSON.parse_string(file.get_as_text())
	read_catalog(data,digest.finish().hex_encode())


func read_catalog(data: Variant, expected_hash: String) -> void:
	_mph_by_street.clear()
	if not data is Dictionary or data.get("schema") != 1 or expected_hash.length() != 64 \
			or data.get("road_pack_sha256") != expected_hash:
		return
	var source: Variant = data.get("source")
	var events: Variant = data.get("events")
	var mapping: Variant = data.get("event_by_street_id")
	if not source is Dictionary or source.get("kind") != "posted" or source.get("url") != SOURCE \
			or source.get("field") != "Posted_Speed_Limit_MPH" or not events is Dictionary or not mapping is Dictionary:
		return
	for street: String in mapping:
		if not street.is_valid_int() or not mapping[street] is String:
			continue
		var event: Variant = events.get(mapping[street])
		if not event is Dictionary or not event.get("route_id") is String:
			continue
		var posted: Variant = event.get("mph")
		if not (posted is float or posted is int):
			continue
		var mph: float = float(posted)
		if is_finite(mph) and mph == floorf(mph) and mph >= 5.0 and mph <= 85.0:
			_mph_by_street[street] = int(mph)


func mph_for(street_id: String) -> int:
	return int(_mph_by_street.get(street_id,0))
