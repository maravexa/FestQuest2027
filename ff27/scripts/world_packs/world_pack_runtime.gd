## Bridge from the opt-in data store to the production road cook. A map can
## prepare off-thread on its own instance, then publish only after scene cells
## can accept this generation. This class does not own scene threads or nodes.
extends RefCounted

const PackStore := preload("res://ff27/scripts/world_packs/world_pack_store.gd")
const RoadCook := preload("res://ff27/scripts/roads/world_road_cook.gd")

var _store: RefCounted
var _pending := {}
var _active := {}


func _init(root := PackStore.DIR) -> void:
	_store = PackStore.new(root)


## `core_only` is the explicit cold-boot fallback, not a replacement policy
## for a live last-good world. Callers own when and where to use it.
func prepare(map_id: String, base_sha256: String, core_graph: Dictionary, core_only := false) -> Dictionary:
	_pending = {}
	var staged: Dictionary = _store.stage_enabled(map_id, base_sha256, core_graph, []) if core_only \
		else _store.stage_configured(map_id, base_sha256, core_graph)
	if not staged.ok:
		return staged
	var candidate: Dictionary = staged.candidate
	var cooked := RoadCook.compile(candidate.graph, {
		"base_sha256": base_sha256, "source_revision": candidate.revision,
		"previous": _active, "parking": candidate.parking,
	})
	if not RoadCook.verify_snapshot(cooked):
		return {"ok": false, "errors": [{
			"pack_ids": candidate.pack_ids, "subject": "road cook",
			"message": cooked.error if not cooked.ok else "Cooked road generation failed integrity verification.",
		}]}
	_pending = cooked
	return {"ok": true, "errors": [], "revision": cooked.manifest.revision,
		"pack_ids": candidate.pack_ids.duplicate(), "snapshot": cooked.duplicate(true)}


func publish(revision: String) -> bool:
	if _pending.is_empty() or _pending.manifest.revision != revision or not RoadCook.verify_snapshot(_pending):
		return false
	if not _store.activate(_pending.manifest.source_revision):
		return false
	_active = _pending
	_pending = {}
	return true


func active() -> Dictionary:
	return _active.duplicate(true)
