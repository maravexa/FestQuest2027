## VegetationDiffStore — sparse persistence of player-modified DORMANT-BUFFER plants (Phase 4d). The
## buffered tier (VegetationMultiMeshPool) regenerates deterministically from the saved veg seed on load,
## so a felled / harvested buffered plant would otherwise respawn pristine. This store records, per map,
## the set of MODIFIED instances — and WorldBuilder's buffer spawn path skips a candidate that matches
## one, so the felled tree never reappears standing. (Persistence = "this instance is gone/changed"; the
## visual reconstruction of felled debris is a deferred follow-up, not this store's job.)
##
## Buffered-layers ONLY. Legacy node plants keep their existing persistence (world_object_id deletions +
## ChunkStateStore rows); this store stays EMPTY while VegetationBufferConfig is empty (the shipped
## default), so it only ever adds an empty "vegetation_diff" section to the save.
##
## Re-identification across regen: a position-quantised key (world X/Z rounded to QUANTUM, + species_id)
## rather than a spawn index. Deterministic regen reproduces the same world position, so the rounded key
## re-matches even if the succession ALGORITHM is later tweaked (an index would shift with it). The key is
## X/Z-only on purpose: a plant's Y can drift between record and regen (a promoted prop self-anchors / the
## growth re-seat nudges it), while X/Z is fixed at spawn — and the world has exactly one ground height per
## X/Z, so dropping Y removes the only drift risk without ever colliding two distinct plants. Robust to
## sub-cm float drift; same-species plants collide only if co-located to within QUANTUM (overlap the sim
## already prevents).
##
## Static state (session-global, survives map swaps) so it needs no autoload registration — the manager
## records into it via the 4c instance_modified hook and FF27SaveManager serialises it. Mirrors
## ChunkStateStore's map-keyed serialize() shape: map_id -> { key: kind }.
class_name VegetationDiffStore
extends RefCounted

## Quantisation step (world units) for the position key — 0.01 = 1 cm. Two plants must be within this to
## collide; deterministic regen reproduces positions exactly, so the rounded key always re-matches.
const QUANTUM: float = 0.01

## map_id (String) -> { key (String): kind (String) }. Sparse: an untouched map costs nothing.
static var _modified: Dictionary = {}


## Position-quantised (X/Z only — see the class note), species-tagged key. Stable across deterministic
## regen; JSON-safe.
static func make_key(species_id: StringName, world_pos: Vector3) -> String:
	return "%s@%d,%d" % [String(species_id), roundi(world_pos.x / QUANTUM), roundi(world_pos.z / QUANTUM)]


## Records that the buffered instance of `species_id` at `world_pos` on `map_id` was modified (felled /
## harvested / consumed). Idempotent. Empty map_id is dropped (nothing to key against — e.g. tests).
static func record_modified(map_id: String, species_id: StringName, world_pos: Vector3, kind: StringName) -> void:
	if map_id == "":
		return
	var keys: Dictionary = _modified.get(map_id, {})
	keys[make_key(species_id, world_pos)] = String(kind)
	_modified[map_id] = keys


## True when the buffered instance of `species_id` at `world_pos` on `map_id` was modified — the spawn
## path's suppression check (skip the pristine respawn). O(1).
static func is_modified(map_id: String, species_id: StringName, world_pos: Vector3) -> bool:
	var keys: Variant = _modified.get(map_id)
	if keys == null:
		return false
	return (keys as Dictionary).has(make_key(species_id, world_pos))


## Drops all recorded modifications (new game).
static func clear() -> void:
	_modified.clear()


## JSON-safe snapshot: map_id -> { key: kind }. Mirrors ChunkStateStore.serialize()'s map-keyed shape.
static func serialize() -> Dictionary:
	var out: Dictionary = {}
	for map_id: String in _modified:
		out[map_id] = (_modified[map_id] as Dictionary).duplicate()
	return out


## Restores from a serialize() snapshot. Tolerant of a missing / malformed section (leaves it empty).
static func deserialize(data: Variant) -> void:
	_modified.clear()
	if not (data is Dictionary):
		return
	for map_id: Variant in (data as Dictionary):
		var keys_in: Variant = (data as Dictionary)[map_id]
		if not (keys_in is Dictionary):
			continue
		var keys: Dictionary = {}
		for k: Variant in (keys_in as Dictionary):
			keys[str(k)] = str((keys_in as Dictionary)[k])
		if not keys.is_empty():
			_modified[str(map_id)] = keys
