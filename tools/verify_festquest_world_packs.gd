extends Node

const Store := preload("res://ff27/scripts/world_packs/world_pack_store.gd")
const Runtime := preload("res://ff27/scripts/world_packs/world_pack_runtime.gd")
const Cook := preload("res://ff27/scripts/roads/world_road_cook.gd")
const Presets := preload("res://ff27/scripts/roads/road_graph_presets.gd")
const MAP := "fq_world_pack_contract"
const BASE := "imported city bytes"
var _failed := 0
var _checked := 0


func _ready() -> void:
	var disposable := OS.get_environment("FQ_CONTRACT_USER_ROOT")
	if disposable.is_empty() or not OS.get_user_data_dir().begins_with(disposable + "/"):
		push_error("A disposable FQ_CONTRACT_USER_ROOT is required.")
		get_tree().quit(2)
		return
	_run.call_deferred()


func _run() -> void:
	var store := Store.new()
	var core := {
		"map_id": MAP, "format": 1, "nodes": {"west": _node(0, 0), "center": _node(180, 0), "east": _node(412, 0)},
		"profiles": {"local": Presets.profiles().painted_pavement},
		"segments": {"west_leg": _segment("west", "center"), "seam_leg": _segment("center", "east")},
	}
	var base := BASE.sha256_text()
	var seam := {"from": "center", "to": "east", "profile": "local", "points": [[310.0, 8.0, 0.0], [341.0, 8.0, 0.0], [362.0, 8.0, 9.0]]}
	var lots := {"segment": "seam_leg", "polygon": [[241, 8, -3.45], [241, 8, -27], [283, 8, -27], [283, 8, -3.45]], "access": [270, 8, -3.45]}
	var primary: Array = [
		_op("segments", "seam_leg", "replace", seam, Store.content_hash(core.segments.seam_leg)),
		_op("nodes", "south", "add", _node(180, 90)),
		_op("segments", "south_leg", "add", _segment("center", "south")),
		_op("parking", "seam_lot", "add", lots),
	]
	_write_pack("street_extension", primary, base)
	_write_pack("not_enabled", [_op("nodes", "outlier", "add", _node(100, 600))], base)
	var core_only := store.stage_configured(MAP, base, core)
	if not _check(core_only.ok and core_only.candidate.pack_ids.is_empty()
			and not core_only.candidate.graph.nodes.has("outlier"), "Installation does not activate any pack"):
		_finish()
		return
	_check(store.activate(core_only.candidate.revision), "Core revision explicitly activates")
	_write("user://world_packs/enabled.json", {"schema": 1, "maps": {MAP: ["street_extension"]}})
	var chosen := store.enabled_ids_for(MAP)
	_check(chosen.ok and chosen.pack_ids == ["street_extension"] and store.enabled_ids_for("other_map").pack_ids.is_empty(),
		"Game entry preflight discovers only the current map's explicit selection")
	var staged := store.stage_configured(MAP, base, core)
	if not _check(staged.ok, "Enabled pack stages a cross-boundary road replacement, T and connected lot"):
		if not staged.ok:
			print(staged.errors)
		_finish()
		return
	var staged_revision: String = staged.candidate.revision
	_check(staged.candidate.graph.segments.size() == 3 and staged.candidate.graph.segments.seam_leg.points[0][0] == 310.0
		and staged.candidate.parking.seam_lot.segment == "seam_leg"
		and store.active().revision == core_only.candidate.revision and not core.nodes.has("south"),
		"Detached candidate stages while active generation and imported data are unchanged")
	_check(not store.activate("other") and store.active().revision == core_only.candidate.revision,
		"An unknown or stale generation cannot be activated")
	staged.candidate.graph.nodes.south.position[0] = 755.0
	_check(store.activate(staged_revision) and store.active().graph.nodes.south.position[0] == 180.0,
		"Staged data cannot be mutated by the consumer before publication")
	_check(store.stage_configured(MAP, base, core).candidate.revision == staged_revision,
		"Independent restage of identical inputs produces the same checksum")
	_write_pack("street_extension", primary, "stale GIS source".sha256_text())
	var stale := store.stage_configured(MAP, base, core)
	_check(not stale.ok and stale.errors[0].pack_id == "street_extension"
		and not store.activate(staged_revision) and store.active().revision == staged_revision,
		"Stale base reports named pack and retains last-good generation")
	_write_pack("street_extension", primary, base)
	_write_pack("turn_change", [_op("segments", "seam_leg", "remove", null, Store.content_hash(seam))], base)
	var conflict := store.stage_enabled(MAP, base, core, ["street_extension", "turn_change"])
	_check(not conflict.ok and conflict.errors[0].subject == "segments/seam_leg"
		and store.active().revision == staged_revision, "Overlapping edit cannot silently win")
	var normalized_seam := seam.duplicate(true)
	normalized_seam.points[2][2] = 12
	_write_pack("turn_change", [
		_op("segments", "seam_leg", "replace", normalized_seam, Store.content_hash(seam), "street_extension"),
	], base)
	var resolved := store.stage_enabled(MAP, base, core, ["street_extension", "turn_change"])
	_check(resolved.ok and resolved.candidate.graph.segments.seam_leg.points[2][2] == 12.0,
		"Explicit successor and matching content hash allow a named replacement")
	_write_pack("turn_change", [
		_op("segments", "seam_leg", "remove", null, Store.content_hash(seam), "street_extension"),
	], base)
	var dangling := store.stage_enabled(MAP, base, core, ["street_extension", "turn_change"])
	_check(not dangling.ok and dangling.errors[0].subject == "parking/seam_lot",
		"A removed segment cannot leave dangling parking access in the candidate")
	_write_pack("street_extension", primary, base, 2)
	var incompatible := store.stage_configured(MAP, base, core)
	_check(not incompatible.ok and store.active().revision == staged_revision, "Unknown schema preserves active generation")
	_write("user://world_packs/enabled.json", {"schema": 1, "maps": {MAP: [123]}})
	_check(not store.enabled_ids_for(MAP).ok and not store.stage_configured(MAP, base, core).ok and store.active().revision == staged_revision,
		"Malformed selection cannot load any folders")
	_write("user://world_packs/enabled.json", {"schema": 1, "maps": {MAP: []}})
	var disabled := store.stage_configured(MAP, base, core)
	_check(disabled.ok and store.activate(disabled.candidate.revision)
		and store.active().revision == core_only.candidate.revision and store.active().parking.is_empty(),
		"Disabling the pack restores the unchanged Core graph")
	var embedded_core: Dictionary = resolved.candidate.graph.duplicate(true)
	embedded_core.parking = resolved.candidate.parking.duplicate(true)
	var embedded := store.stage_enabled(MAP, base, embedded_core, [])
	_check(embedded.ok and embedded.candidate.parking.seam_lot.segment == "seam_leg"
		and not embedded.candidate.graph.has("parking"),
		"Embedded Core parking joins the one canonical parking table before the cook")
	_runtime_checks(core, base, primary)
	_finish()


func _runtime_checks(core: Dictionary, base: String, operations: Array) -> void:
	_write_pack("street_extension", operations, base)
	_write("user://world_packs/enabled.json", {"schema": 1, "maps": {MAP: ["street_extension"]}})
	var runtime := Runtime.new()
	var staged := runtime.prepare(MAP, base, core)
	if not _check(staged.ok and staged.pack_ids == ["street_extension"],
			"Configured world pack compiles into a verified runtime road snapshot with selected IDs"):
		if not staged.ok:
			print(staged.errors)
		return
	var saved_revision: String = staged.revision
	var recipe: Dictionary = staged.snapshot.recipe
	_check(recipe.junction_turns.size() == 6 and recipe.parking_links.size() == 1 and recipe.lanes.size() == 6,
		"T routing and parking access come from the same verified source revision")
	_check(staged.snapshot.chunks.has("0,0") and staged.snapshot.chunks.has("1,0")
		and not Cook.faces_for(staged.snapshot.chunks["1,0"].body, "pavement").is_empty(),
		"Cross-seam candidate produces real road triangles in both streamed chunks")
	staged.snapshot.chunks["1,0"].body.clear()
	_check(runtime.active().is_empty() and runtime.publish(saved_revision)
		and Cook.verify_snapshot(runtime.active()) and not runtime.active().chunks["1,0"].body.is_empty(),
		"Publication verifies and promotes its private snapshot, not a mutated consumer copy")
	var forged := operations.duplicate(true)
	forged[-1].value.access[2] = -15.0
	_write_pack("street_extension", forged, base)
	var rejected := runtime.prepare(MAP, base, core)
	_check(not rejected.ok and runtime.active().manifest.revision == saved_revision and not runtime.publish(saved_revision),
		"A semantic lot cook failure cannot replace published road, collision or route data")
	var clean := runtime.prepare(MAP, base, core, true)
	_check(clean.ok and clean.pack_ids.is_empty() and runtime.publish(clean.revision) and runtime.active().recipe.parking_links.is_empty(),
		"A Core fallback cooks without changing files or world pack selection")


func _node(x: float, z: float) -> Dictionary:
	return {"position": [x, 8.0, z], "grade": 0}


func _segment(start: String, end: String) -> Dictionary:
	return {"from": start, "to": end, "profile": "local"}


func _op(table: String, id: String, op: String, value: Variant, expected := "", supersedes := "") -> Dictionary:
	var record := {"table": table, "id": id, "op": op}
	if value != null:
		record.value = value
	if not expected.is_empty():
		record.expected = expected
	if not supersedes.is_empty():
		record.supersedes = supersedes
	return record


func _write_pack(id: String, operations: Array, base: String, version := 1) -> void:
	_write("user://world_packs/%s/world_pack.json" % id, {
		"schema": version, "pack_id": id, "map_id": MAP, "base_sha256": base, "operations": operations,
	})


func _write(path: String, data: Dictionary) -> void:
	var made := DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	if made != OK:
		_check(false, "Fixture directory could not be created: " + path)
		return
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		_check(false, "Fixture file could not be written: " + path)
		return
	var bytes := JSON.stringify(data).to_utf8_buffer()
	file.store_buffer(bytes)
	file.flush()
	var written := file.get_error()
	file.close()
	if written != OK or FileAccess.get_file_as_bytes(path) != bytes:
		_check(false, "Fixture bytes failed readback: " + path)


func _check(condition: bool, name: String) -> bool:
	_checked += 1
	if condition:
		print("PASS: " + name)
	else:
		_failed += 1
		push_error("FAIL: " + name)
	return condition


func _finish() -> void:
	print("World pack contract: %d / %d passed" % [_checked - _failed, _checked])
	get_tree().quit(1 if _failed else 0)
