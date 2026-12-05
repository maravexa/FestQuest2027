## Dump the effective road graph into a disposable QA directory, without rendering.
extends Node

const BootData := preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const Map := preload("res://ff27/scripts/rochester/rochester_map.gd")

func _ready() -> void:
	var scratch := OS.get_environment("FQ_CONTRACT_USER_ROOT")
	if not scratch.is_absolute_path() or not OS.get_user_data_dir().begins_with(scratch + "/"):
		push_error("The road audit requires a disposable XDG profile.")
		get_tree().quit(2)
		return
	var boot := BootData.new()
	# High uses the effective commissioned road source, alignment and
	# fit checks. No scene is mounted and no terrain/renderer output changes.
	boot.prepare(true, null, 2, Map.LANDMARKS)
	if not boot.error.is_empty():
		push_error(boot.error)
		get_tree().quit(1)
		return
	var sites: Array = []
	for bucket: Array in boot.junctions.by_tile.values():
		for candidate: Dictionary in bucket:
			var center: Vector3 = candidate.center
			sites.append([center.x, center.z])
	var output := FileAccess.open(scratch + "/roads-effective.json", FileAccess.WRITE)
	if output == null:
		push_error("Could not write the effective-roads audit.")
		get_tree().quit(1)
		return
	output.store_string(JSON.stringify({"epsg": 26918, "roads": boot.roads,
		"junction_geometry_joined": sites, "junction_geometry_stats":boot.junctions.stats}))
	output.close()
	print("FQ_EFFECTIVE_ROADS ", JSON.stringify(boot.junctions.stats))
	get_tree().quit()
