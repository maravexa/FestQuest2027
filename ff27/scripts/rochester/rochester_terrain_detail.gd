## Bounded 3DEP bare-earth refinement against one exact shipped 16 m grid.
## No HTTP / tile IO during play. Missing or stale pack safely leaves the base.
extends RefCounted

const PATH := "res://ff27/data/rochester/rochester-terrain-detail.bin.gz"
const MAGIC := 0x44545146 # "FQTD", little endian
const GRID_M := 2
const TILE_M := 256
const EDGE_M := 48.0
const SAMPLE_M := 0.05
const MAX_PACK_BYTES := 16*1024*1024
const MAX_REGIONS := 8
const MAX_FOCUS := 40
const RANK_BALANCED := 1
const RANK_HIGH := 2
const RANK_HIGH_ONLY := 3

var _raw: PackedByteArray
var _regions: Array[Rect2i] = []
var _samples: PackedInt32Array
var _priority: Dictionary = {}
var _coverage: Dictionary = {}
var quality := 0


func load_pack(tier: int, base_hash: String, path: String = PATH) -> bool:
	_raw.clear()
	_regions.clear()
	_samples.clear()
	_priority.clear()
	_coverage.clear()
	quality=0
	if tier<=0:
		return true
	var packed := FileAccess.get_file_as_bytes(path)
	if packed.is_empty() or packed.size()>MAX_PACK_BYTES:
		return false
	var record := packed.decompress_dynamic(MAX_PACK_BYTES,FileAccess.COMPRESSION_GZIP)
	if record.size()<40 or record.decode_u32(0)!=MAGIC or record.slice(8,40).hex_encode()!=base_hash:
		return false
	var count := record.decode_u16(4)
	var focus := record.decode_u16(6)
	if count<1 or count>MAX_REGIONS or focus>MAX_FOCUS:
		return false
	var offset := 40
	var regions: Array[Rect2i] = []
	var samples := PackedInt32Array()
	var coverage: Dictionary = {}
	var priority: Dictionary = {}
	for i: int in range(count):
		if offset+12>record.size():
			return false
		var origin := Vector2i(record.decode_s32(offset),record.decode_s32(offset+4))
		var size := Vector2i(record.decode_u16(offset+8),record.decode_u16(offset+10))
		var span := (size-Vector2i.ONE)*GRID_M
		offset+=12
		if size.x<129 or size.y<129 or size.x>2049 or size.y>2049 or offset+size.x*size.y*2>record.size():
			return false
		if origin.x%TILE_M!=0 or origin.y%TILE_M!=0 or span.x%TILE_M!=0 or span.y%TILE_M!=0:
			return false
		var tiles := Rect2i(origin/TILE_M,span/TILE_M)
		for z: int in range(tiles.position.y,tiles.end.y):
			for x: int in range(tiles.position.x,tiles.end.x):
				var tile := Vector2i(x,z)
				if coverage.has(tile):
					return false
				coverage[tile]=i
		regions.append(Rect2i(origin,span))
		samples.append(offset)
		offset+=size.x*size.y*2
	if record.size()!=offset+focus*5:
		return false
	for i: int in range(focus):
		var tile := Vector2i(record.decode_s16(offset),record.decode_s16(offset+2))
		var rank := record[offset+4]
		if not coverage.has(tile) or priority.has(tile) or not rank in [RANK_BALANCED,RANK_HIGH,RANK_HIGH_ONLY]:
			return false
		priority[tile]=rank
		offset+=5
	_raw=record
	_regions=regions
	_samples=samples
	_coverage=coverage
	_priority=priority
	quality=clampi(tier,1,2)
	return true


func covers(tile: Vector2i) -> bool:
	return _coverage.has(tile)


func density_at(tile: Vector2i) -> int:
	var rank: int = _priority.get(tile,0)
	if quality==2 and rank in [RANK_HIGH,RANK_HIGH_ONLY]:
		return 128
	if rank in [RANK_BALANCED,RANK_HIGH]:
		return 64
	return 32 if _coverage.has(tile) else 0


func normal_weight(point: Vector2) -> float:
	var tile := Vector2i(floori(point.x/TILE_M),floori(point.y/TILE_M))
	var index: int = _coverage.get(tile,-1)
	if index<0:
		return 0.0
	var region := _regions[index]
	var local := point-Vector2(region.position)
	var inland := minf(minf(local.x,local.y),minf(region.size.x-local.x,region.size.y-local.y))
	return smoothstep(0.0,24.0,inland)


func residual_at(point: Vector2) -> float:
	var tile := Vector2i(floori(point.x/TILE_M),floori(point.y/TILE_M))
	var index: int = _coverage.get(tile,-1)
	if index<0:
		return 0.0
	var region := _regions[index]
	var local := point-Vector2(region.position)
	var inland := minf(minf(local.x,local.y),minf(region.size.x-local.x,region.size.y-local.y))
	if inland<=0.0:
		return 0.0
	var sample := local/GRID_M
	var ix := floori(sample.x)
	var iz := floori(sample.y)
	var pitch := region.size.x/GRID_M+1
	var start := _samples[index]+(iz*pitch+ix)*2
	var x := sample.x-ix
	var z := sample.y-iz
	var weight := smoothstep(0.0,EDGE_M,inland)*SAMPLE_M
	if x==0.0 and z==0.0:
		return _raw.decode_s16(start)*weight
	var a := lerpf(_raw.decode_s16(start),_raw.decode_s16(start+2),x)
	start+=pitch*2
	var b := lerpf(_raw.decode_s16(start),_raw.decode_s16(start+2),x)
	return lerpf(a,b,z)*weight
