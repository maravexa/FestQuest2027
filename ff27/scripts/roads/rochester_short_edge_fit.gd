## Source-bound native road station correction. Publish only after every baseline
## fixture validates; authored cuts and changed sections retain the native mesh.
extends RefCounted

const PACK := "res://ff27/data/rochester/rochester-ordinary-edge-fit.json.gz"
const ROOT := "res://ff27/data/rochester/"
const INPUTS := [
	"rochester.gis.gz", "rochester-waterfront.gis.gz", "rochester-municipal-roads.json.gz",
	"rochester-airport-public-roads.json.gz", "rochester-dewitt-public-roads.json.gz",
	"rochester-commodore-public-roads.json.gz", "rochester-regional-public-roads.json.gz",
]
const MAX_PACK := 1024 * 1024
const MAX_RAW := 4 * 1024 * 1024
const MAX_ROWS := 4096
const MAX_STATIONS := 256
const FIXTURE_EPS := 0.0011
const MAX_MOVE_M := 0.451
const MAX_SMOOTH_MOVE_M := 2.001
const MAX_WIDTH_DELTA := 0.004
const MAX_ROW_ARRAY_M := 30000.0

var _fits: Dictionary = {}
var _ids: Dictionary = {}
var error := ""
var count := 0


func load_bound(roads: Dictionary, sample_native: Callable, protected_row: Callable) -> bool:
	var bytes := FileAccess.get_file_as_bytes(PACK)
	if bytes.is_empty() or bytes.size() > MAX_PACK:
		error = "missing or oversized fit pack"
		return false
	var raw := bytes.decompress_dynamic(MAX_RAW, FileAccess.COMPRESSION_GZIP)
	var doc: Variant = JSON.parse_string(raw.get_string_from_utf8())
	if not doc is Dictionary or not doc.get("source_sha256") is Dictionary:
		error = "malformed fit source manifest"
		return false
	for name: String in INPUTS:
		var digest := FileAccess.get_sha256(ROOT + name)
		if digest.length() != 64 or doc.source_sha256.get(name) != digest:
			error = "stale fit source: " + name
			return false
	return bind(doc, roads, sample_native, protected_row)


func bind(doc: Dictionary, roads: Dictionary, sample_native: Callable, protected_row: Callable) -> bool:
	error = "invalid or stale fit fixtures"
	var schema: Variant = doc.get("schema")
	if not _number(schema, 2) or (schema != 1 and schema != 2) or not doc.get("rows") is Array or doc.rows.is_empty() or doc.rows.size() > MAX_ROWS:
		return false
	var next: Dictionary = {}
	var ids: Dictionary = {}
	for entry: Variant in doc.rows:
		if not entry is Array or entry.size() != 3 or not entry[0] is Array or not _valid_row(entry[0]) \
				or not _number(entry[1], MAX_STATIONS) or entry[1] != int(entry[1]) or entry[1] < 2 \
				or not entry[2] is Array or entry[2].is_empty() or entry[2].size() > int(entry[1]):
			return false
		var key := _key(entry[0])
		error = "invalid fit station data for " + key
		if next.has(key):
			return false
		var seen: Dictionary = {}
		for change: Variant in entry[2]:
			if not change is Array or change.size() != 3 or not _number(change[0], int(entry[1]) - 1) \
					or change[0] < 0 or int(change[0]) != change[0] or seen.has(int(change[0])) \
					or not _valid_frame(change[1]) or not _valid_frame(change[2]):
				return false
			seen[int(change[0])] = true
			var old: Array = change[1]
			var new: Array = change[2]
			var center := _point(old, 2)
			var new_center := _point(new, 2)
			var left := _point(old, 0) - center
			var right := _point(old, 4) - center
			var new_left := _point(new, 0) - new_center
			var new_right := _point(new, 4) - new_center
			if left.dot(new_left) < 0.0 or right.dot(new_right) < 0.0:
				return false
			if schema == 1:
				if center.distance_to(new_center) > MAX_MOVE_M or absf(left.length() - new_left.length()) > MAX_WIDTH_DELTA \
						or absf(right.length() - new_right.length()) > MAX_WIDTH_DELTA:
					return false
			else:
				var row: Array = entry[0]
				var from := _point(row, 0)
				var to := _point(row, 2)
				var source := Geometry2D.get_closest_point_to_segment(new_center, from, to)
				if center.distance_to(new_center) > MAX_SMOOTH_MOVE_M or source.distance_to(new_center) > MAX_SMOOTH_MOVE_M \
						or not _width_allowed(left.length(), new_left.length(), float(row[6])) \
						or not _width_allowed(right.length(), new_right.length(), float(row[6])):
					return false
		next[key] = entry.slice(1)
		ids[str(entry[0][9])] = true
	var matched: Dictionary = {}
	for tile: String in roads:
		for row: Array in roads[tile]:
			if row.size() < 10 or not ids.has(str(row[9])):
				continue
			var key := _key(row)
			if not next.has(key):
				continue
			if matched.has(key):
				error = "duplicate fit source row " + key
				return false
			if protected_row.call(row, tile):
				error = "fit attempted to use a protected road " + key
				return false
			if not _matches(next[key], sample_native.call(row, {}, false)):
				error = "fit native station no longer matches " + key
				return false
			matched[key] = true
	if matched.size() != next.size():
		error = "missing fit source rows (%d of %d matched)" % [matched.size(), next.size()]
		return false
	next.make_read_only()
	ids.make_read_only()
	_fits = next
	_ids = ids
	count = next.size()
	error = ""
	return true


func apply(row: Array, sections: Array) -> void:
	if row.size() < 10 or not _ids.has(str(row[9])):
		return
	var entry: Array = _fits.get(_key(row), [])
	# Recheck matched rows once per generated ribbon. A mod may reproduce an
	# identity but replace its neighboring topology; do not apply stale frames.
	if entry.is_empty() or not _matches(entry, sections):
		return
	for change: Array in entry[1]:
		var frame: Dictionary = sections[int(change[0])]
		var fit: Array = change[2]
		frame.left = Vector3(fit[0], frame.left.y, fit[1])
		frame.mid = Vector3(fit[2], frame.mid.y, fit[3])
		frame.right = Vector3(fit[4], frame.right.y, fit[5])


static func _matches(entry: Array, sections: Array) -> bool:
	if sections.size() != int(entry[0]):
		return false
	for change: Array in entry[1]:
		var i_station := int(change[0])
		var s: Dictionary = sections[i_station]
		# Joined street mouths are explicit polygon vertices; the fit cannot
		# move either end independently of its owning junction polygon.
		if (i_station == 0 and s.get("trimmed_a", false)) \
				or (i_station == sections.size() - 1 and s.get("trimmed_b", false)):
			return false
		var original: Array = change[1]
		for i: int in 3:
			var p: Vector3 = s[["left", "mid", "right"][i]]
			if absf(p.x - float(original[i * 2])) > FIXTURE_EPS or absf(p.z - float(original[i * 2 + 1])) > FIXTURE_EPS:
				return false
	return true


## A fitting pass may remove only overextended miters down to the class
## half-width. Below-class native taper widths remain
## unchanged, and this path cannot manufacture any extra paved width.
static func _width_allowed(before: float, after: float, source: float) -> bool:
	return source > 0.0 and before > 0.0 and after > 0.0 \
		and after >= minf(before, source) - MAX_WIDTH_DELTA \
		and after <= before + MAX_WIDTH_DELTA


static func _key(row: Array) -> String:
	return JSON.stringify(row.slice(0, 10))


static func _point(frame: Array, i: int) -> Vector2:
	return Vector2(float(frame[i]), float(frame[i + 1]))


static func _valid_row(row: Array) -> bool:
	if row.size() != 10:
		return false
	for i: int in 7:
		if not _number(row[i], MAX_ROW_ARRAY_M):
			return false
	for i: int in range(7, 10):
		if not row[i] is String:
			return false
	return not str(row[9]).is_empty()


static func _valid_frame(frame: Variant) -> bool:
	if not frame is Array or frame.size() != 6:
		return false
	for coord: Variant in frame:
		if not _number(coord, MAX_ROW_ARRAY_M):
			return false
	return true


static func _number(value: Variant, limit: float) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and absf(float(value)) <= limit
