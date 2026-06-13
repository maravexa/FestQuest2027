## ChunkStateStore — scalable persistence of player interactions on the streamed infinite biome
## map (and any other chunked map).
##
## The infinite map regenerates every chunk deterministically on revisit, so harvested / destroyed
## scatter objects would normally reappear. This store records, per map and per chunk, the set of
## scatter ROWS the player removed — and ChunkManager skips those rows when it (re)builds the chunk.
##
## Scalability: only DELTAS are stored — a chunk the player never touched costs nothing, and a
## touched chunk costs one small int set. Memory and save size grow with the number of *interacted*
## objects, not with the (unbounded) world size. Keys:
##
##   _removed: map_id (String) -> chunk_key (String "cx,cz") -> { row_index (int): true }
##
## A row's index is its position in ChunkScatter.generate()'s deterministic output, so it is stable
## as long as the scatter generation for that seed/biome is unchanged (the same stability contract
## the finite map's positional world_object_id deletions rely on).
##
## Registered as an autoload so it survives map swaps and is reachable from the build controller's
## removal path and ChunkManager's build path. Serialised into the FF27 save by FF27SaveManager.
extends Node

## map_id -> chunk_key -> { row_index: true }. Nested dictionaries kept sparse (created on first
## removal in a chunk) so untouched maps/chunks occupy nothing.
var _removed: Dictionary = {}


## Chunk key from integer chunk coordinates — a compact string usable as a Dictionary key and
## JSON-serialisable.
static func _chunk_key(cx: int, cz: int) -> String:
	return "%d,%d" % [cx, cz]


## Records that scatter row `row_index` of chunk (cx, cz) on `map_id` was removed (harvested or
## destroyed). Idempotent.
func mark_removed(map_id: String, cx: int, cz: int, row_index: int) -> void:
	if map_id == "" or row_index < 0:
		return
	var map_chunks: Dictionary = _removed.get(map_id, {})
	var key: String = _chunk_key(cx, cz)
	var rows: Dictionary = map_chunks.get(key, {})
	rows[row_index] = true
	map_chunks[key] = rows
	_removed[map_id] = map_chunks


## Undoes a recorded removal (used when a build-mode delete/harvest is undone). Prunes empty
## chunk/map entries so an undone-everything chunk costs nothing again.
func unmark_removed(map_id: String, cx: int, cz: int, row_index: int) -> void:
	if not _removed.has(map_id):
		return
	var map_chunks: Dictionary = _removed[map_id]
	var key: String = _chunk_key(cx, cz)
	if not map_chunks.has(key):
		return
	var rows: Dictionary = map_chunks[key]
	rows.erase(row_index)
	if rows.is_empty():
		map_chunks.erase(key)
	else:
		map_chunks[key] = rows
	if map_chunks.is_empty():
		_removed.erase(map_id)
	else:
		_removed[map_id] = map_chunks


## The set of removed row indices for chunk (cx, cz) on `map_id`, as a Dictionary used as a fast
## membership set ({ row_index: true }). Returns an empty dictionary (shared read-only) when the
## chunk was never touched — the common case, so it allocates nothing.
func removed_rows(map_id: String, cx: int, cz: int) -> Dictionary:
	var map_chunks: Variant = _removed.get(map_id)
	if map_chunks == null:
		return {}
	return (map_chunks as Dictionary).get(_chunk_key(cx, cz), {})


## True when scatter row `row_index` of chunk (cx, cz) on `map_id` was removed.
func is_removed(map_id: String, cx: int, cz: int, row_index: int) -> bool:
	return removed_rows(map_id, cx, cz).has(row_index)


## Drops all recorded interactions (new game).
func clear() -> void:
	_removed.clear()


# ---------------------------------------------------------------------------
# Save / load (driven by FF27SaveManager)
# ---------------------------------------------------------------------------

## A plain, JSON-safe snapshot: map_id -> chunk_key -> [row_index, ...]. The membership sets are
## flattened to sorted arrays so the file is compact and stable across saves.
func serialize() -> Dictionary:
	var out: Dictionary = {}
	for map_id: String in _removed:
		var map_chunks: Dictionary = _removed[map_id]
		var out_chunks: Dictionary = {}
		for key: String in map_chunks:
			var rows: Array = (map_chunks[key] as Dictionary).keys()
			rows.sort()
			out_chunks[key] = rows
		out[map_id] = out_chunks
	return out


## Restores from a serialize() snapshot, rebuilding the membership sets. Tolerant of a missing /
## malformed file (leaves the store empty).
func deserialize(data: Variant) -> void:
	_removed.clear()
	if not (data is Dictionary):
		return
	for map_id: Variant in (data as Dictionary):
		var map_chunks_in: Variant = (data as Dictionary)[map_id]
		if not (map_chunks_in is Dictionary):
			continue
		var out_chunks: Dictionary = {}
		for key: Variant in (map_chunks_in as Dictionary):
			var rows_in: Variant = (map_chunks_in as Dictionary)[key]
			if not (rows_in is Array):
				continue
			var rows: Dictionary = {}
			for r: Variant in (rows_in as Array):
				rows[int(r)] = true
			if not rows.is_empty():
				out_chunks[str(key)] = rows
		if not out_chunks.is_empty():
			_removed[str(map_id)] = out_chunks
