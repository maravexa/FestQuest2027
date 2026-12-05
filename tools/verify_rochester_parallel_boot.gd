## Compares the two scheduling paths with the same production pack and settings.
extends Node

const BootData := preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const Map := preload("res://ff27/scripts/rochester/rochester_map.gd")
const ROAD_INPUTS := [
	"res://ff27/data/rochester/rochester.gis.gz",
	"res://ff27/data/rochester/rochester-waterfront.gis.gz",
	"res://ff27/data/rochester/rochester-municipal-roads.json.gz",
	"res://ff27/data/rochester/rochester-terrain-detail.bin.gz",
	"res://ff27/data/rochester/rochester-inventory-profiles.json.gz",
	"res://ff27/data/rochester/rochester-bicycle-paint.bin.gz",
	"res://ff27/data/rochester/rochester-building-coverage.json.gz",
]

func _ready() -> void:
	var root:=OS.get_environment("FQ_CONTRACT_USER_ROOT")
	if root.is_empty() or not OS.get_user_data_dir().begins_with(root+"/"):
		get_tree().quit(2)
		return
	var files:=_source_hashes()
	var started:=Time.get_ticks_usec()
	var serial:=BootData.new()
	serial.prepare(true,null,VideoSettings.terrain_density(),Map.LANDMARKS,false,false,false,true)
	var serial_ms:=float(Time.get_ticks_usec()-started)*0.001
	if not serial.error.is_empty():
		push_error(serial.error)
		get_tree().quit(1)
		return
	var serial_hashes:=_snapshot(serial)
	serial=null
	started=Time.get_ticks_usec()
	var parallel:=BootData.new()
	parallel.prepare(true,null,VideoSettings.terrain_density(),Map.LANDMARKS)
	var parallel_ms:=float(Time.get_ticks_usec()-started)*0.001
	if not parallel.error.is_empty() or not parallel.network_parallel or files!=_source_hashes():
		push_error("Expected a parallel run of the same immutable road assets: "+parallel.error)
		get_tree().quit(1)
		return
	var parallel_hashes:=_snapshot(parallel)
	var bad:=PackedStringArray()
	for key:String in serial_hashes:
		if serial_hashes[key]!=parallel_hashes.get(key):
			bad.append(key)
	print("FQ_PARALLEL_BOOT parity=",bad.is_empty()," exact_stores=",serial_hashes.size(),
		" compared_road_segments=",parallel.road_router._segments.size()," unmatched=",bad,
		" serial_ms=",serial_ms," parallel_ms=",parallel_ms)
	get_tree().quit(0 if bad.is_empty() else 1)


func _snapshot(data:RefCounted)->Dictionary:
	var hash:=HashingContext.new()
	var grades:=PackedFloat64Array()
	for z:float in [-1000.0,-256.0,-32.0,102.0,560.0,1089.0,1260.0,2400.0,-6200.0]:
		for x:float in [-5200.0,-1216.0,-110.0,0.0,2160.09,3320.0,5590.0]:
			grades.append(float(data.grade.sample(Vector2(x,z))))
	var parts:= {
		"topology":data.topology._ports,"cuts":data.junctions.endpoints,
		"junctions":data.junctions.by_tile,"stationing":data.stations,
		"terrain":data.grade._buckets,"terrain_detail":data.grade._detail_protection,
		"terrain_samples":grades,"fork_seats":data.grade.motorway_fork_seat._cells,
		"route_segments":data.road_router._segments,"route_arcs":data.road_router._arcs,
		"footprints":data.building_coverage._road_index,"cartography":data.cartography_cache,
		"bicycle":data.bicycle.by_tile,"signals":data.signal_layouts,"frontage":data.corridor_lots,
	}
	var digests:Dictionary={}
	for key:String in parts:
		hash.start(HashingContext.HASH_SHA256)
		hash.update(var_to_bytes(parts[key]))
		digests[key]=hash.finish()
	return digests


func _source_hashes()->PackedStringArray:
	var hashes:=PackedStringArray()
	for path:String in ROAD_INPUTS:
		hashes.append(FileAccess.get_sha256(path) if FileAccess.file_exists(path) else "")
	return hashes
