## Audits the real source points against the bundled road widths and batching.
extends SceneTree

const Planting := preload("res://ff27/scripts/rochester/rochester_oxford_planting.gd")
const Greenery := preload("res://ff27/scripts/rochester/rochester_greenery.gd")
const GIS_PATH := "res://ff27/data/rochester/rochester.gis.gz"

func _initialize() -> void:
	call_deferred("_verify")

func _verify() -> void:
	var raw: PackedByteArray = FileAccess.get_file_as_bytes(GIS_PATH).decompress_dynamic(15 * 1024 * 1024, FileAccess.COMPRESSION_GZIP)
	var world: Dictionary = JSON.parse_string(raw.get_string_from_utf8())
	var roads: Dictionary = world.roads
	var green := Greenery.new()
	var count := 0
	var mapped := 0
	var near_park := 0
	var min_clearance := INF
	var fail := 0
	var floor_sample := func(_p: Vector2) -> float: return 155.0
	for tile: Vector2i in Planting.BY_TILE:
		count += Planting.BY_TILE[tile].size()
		var ground := Node3D.new()
		ground.position = Vector3(tile.x * 256.0, 0, tile.y * 256.0)
		root.add_child(ground)
		green.mount_tile(ground, tile, roads, floor_sample)
		var group := ground.get_node_or_null("RochesterGreenery")
		if group == null:
			fail += 1
			continue
		var rows: Array = group.get_meta("placements")
		var card := group.get_node_or_null("RochesterTreeImpostors") as MultiMeshInstance3D
		if card == null or card.multimesh == null:
			fail += 1
		for entry: Dictionary in rows:
			if not entry.get("oxford_inventory", false):
				continue
			mapped += 1
			min_clearance = minf(min_clearance, entry.clearance_m)
			if entry.position.distance_to(Vector2(2150.62, 392.96)) < 100.0:
				near_park += 1
			if entry.y != 155.0 or entry.clearance_m < 0.65 or entry.clearance_m > 6.0:
				fail += 1
		ground.queue_free()
	if count != 85 or mapped < 65 or mapped >= count or near_park < 10:
		fail += 1
	print("OXFORD_PLANTING source=%d accepted=%d near_park=%d trunk_clearance_min_m=%.3f failures=%d" %
		[count, mapped, near_park, min_clearance, fail])
	quit(0 if fail == 0 else 1)
