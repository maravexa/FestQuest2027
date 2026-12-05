## Pilot terrain chunk codec. The pack contains only CPU vertex frames; image,
## scene and physics resources are created exclusively by the map on the main thread.
extends RefCounted

const Grade := preload("res://ff27/scripts/rochester/rochester_terrain_grade.gd")
const Banks := preload("res://ff27/scripts/roads/rochester_shoulder_banks.gd")
const PACK := "res://ff27/data/rochester/rochester-cooked-ground-%d.bin.gz"
const TILE_M := 256
const MAGIC := 0x47435146 # FQCG
const SCHEMA := 1
const HEADER := 72
const MAX_PACK := 8*1024*1024
const MAX_TILES := 32
const CENTERS := [Vector2i(-1,-2), Vector2i(8,1), Vector2i(20,4)] # downtown, Park/Oxford, I-490 Light Pilot
const DATA_ROOT := "res://ff27/data/rochester/"
const ROCHESTER := "res://ff27/scripts/rochester/"
const ROADS := "res://ff27/scripts/roads/"
const DATA_INPUTS := [
	"rochester.gis.gz", "rochester-waterfront.gis.gz", "rochester-genesee.gis.gz", "rochester-municipal-roads.json.gz",
	"rochester-airport-public-roads.json.gz", "rochester-dewitt-public-roads.json.gz", "rochester-commodore-public-roads.json.gz",
	"rochester-network-alignment.json.gz", "rochester-regional-public-roads.json.gz", "rochester-regional-alignment.json.gz", "rochester-inventory-profiles.json.gz", "rochester-special-crossings.json.gz",
	"rochester-followup-crossings.json.gz", "rochester-dewitt-bridge.json.gz", "rochester-penfield-deck.json.gz",
	"rochester-south-broad-pilot.json", "rochester-terrain-detail.bin.gz",
	"rochester_bay_lane_records.gd", "rochester_bay_waterline.gd", "rochester_companion_carriageways.gd",
	"rochester_deck_repair_records.gd", "rochester_highway_lane_records.gd", "rochester_motorway_fork_sites.gd",
	"rochester_i490_clinton_fork.gd", "rochester_i490_exit21_merge.gd", "rochester_i490_corridor_forks.gd", "rochester-i490-horizontal-pilot.json.gz", "rochester_clinton_footbridge.gd",
	"rochester-ordinary-edge-fit.json.gz", "rochester_ordinary_alignment_records.gd", "rochester_turnaround_records.gd",
]
# The initial benchmark is deliberately restricted to editor/native source builds.
# A script-stripped export cannot attest these recipe inputs and uses worker fallback.
const GRADE_RECIPE := [
	"rochester_cooked_ground.gd", "rochester_load_data.gd", "rochester_terrain_grade.gd",
	"rochester_terrain_detail.gd", "rochester_pavement_envelope.gd", "rochester_vertical_alignment.gd",
	"rochester_park_path.gd", "rochester_terrace_trail.gd",
	"rochester_network_alignment.gd", "rochester_ordinary_alignment.gd", "rochester_deck_repairs.gd",
	"rochester_inventory_profiles.gd", "rochester_south_broad_pilot.gd", "rochester_monroe_cut.gd",
	"rochester_municipal_network.gd", "rochester_parking_parcel.gd", "rochester_genesee.gd", "rochester_waterfront.gd", "rochester_high_falls.gd",
]
const ROAD_RECIPE := [
	"rochester_west_main_junction.gd", "rochester_motorway_fork.gd", "rochester_motorway_fork_seat.gd",
	"rochester_motorway_fork_corridor.gd", "road_horizontal_reference.gd", "rochester_restricted_crossovers.gd",
	"rochester_shoulder_banks.gd", "rochester_highway_lanes.gd", "rochester_surface_kit.gd",
	"rochester_short_edge_fit.gd", "rochester_turnaround.gd", "rochester_road_topology.gd", "rochester_network_junctions.gd", "rochester_road_sections.gd",
	"road_graph_document.gd", "road_graph_document_store.gd", "road_graph_baker.gd",
]
var _grade: RefCounted
var _pack: Dictionary = {} # make read-only before workers can see it


func _init(grade: RefCounted = null, pack: Dictionary = {}) -> void:
	_grade=grade
	_pack=pack
	_pack.make_read_only()


static func pilot_tiles() -> Array[Vector2i]:
	var tiles: Array[Vector2i] = []
	for center: Vector2i in CENTERS:
		for z: int in range(-1,2):
			for x: int in range(-1,2):
				tiles.append(center+Vector2i(x,z))
	return tiles


static func source_key(tier: int, proof: bool, authored_revision: String) -> PackedByteArray:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(("rochester-ground:%d;%d;%s;%s;" %
		[SCHEMA,tier,str(proof),authored_revision]).to_utf8_buffer())
	h.update((str(Engine.get_version_info().get("hash",""))+";").to_utf8_buffer())
	var inputs := PackedStringArray([DATA_ROOT+("rochester-pavement-seat-%d.bin.gz"%tier)])
	for filename: String in DATA_INPUTS:
		inputs.append(DATA_ROOT+filename)
	for filename: String in GRADE_RECIPE:
		inputs.append(ROCHESTER+filename)
	for filename: String in ROAD_RECIPE:
		inputs.append(ROADS+filename)
	for path: String in inputs:
		var sha := FileAccess.get_sha256(path)
		if sha.length()!=64:
			return PackedByteArray()
		h.update((path+"="+sha+";").to_utf8_buffer())
	return h.finish()


static func read_pack(tier: int, key: PackedByteArray, path: String = "") -> Dictionary:
	if key.size()!=32:
		return {}
	var f := FileAccess.open(PACK%tier if path.is_empty() else path,FileAccess.READ)
	if f==null or f.get_length()>MAX_PACK:
		return {}
	return unpack(f.get_buffer(f.get_length()),tier,key)


static func _sha(bytes: PackedByteArray) -> PackedByteArray:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes)
	return ctx.finish()


static func unpack(compressed: PackedByteArray, tier: int, key: PackedByteArray) -> Dictionary:
	if key.size()!=32 or compressed.is_empty() or compressed.size()>MAX_PACK:
		return {}
	var bytes := compressed.decompress_dynamic(MAX_PACK,FileAccess.COMPRESSION_GZIP)
	if bytes.size()<=HEADER or bytes.decode_u32(0)!=MAGIC or bytes.decode_u16(4)!=SCHEMA or bytes[6]!=tier:
		return {}
	var count := bytes[7]
	if count<=0 or count>MAX_TILES or bytes.slice(8,40)!=key or bytes.slice(40,72)!=_sha(bytes.slice(HEADER)):
		return {}
	var allowed := pilot_tiles()
	var cells := {}
	var offset := HEADER
	for _i: int in range(count):
		if offset+6>bytes.size():
			return {}
		var tile := Vector2i(bytes.decode_s16(offset),bytes.decode_s16(offset+2))
		var n := bytes.decode_u16(offset+4)
		offset+=6
		if not n in [16,32,64,128] or cells.has(tile) or not tile in allowed:
			return {}
		var end := offset+16*(n+1)*(n+1)
		if end>bytes.size():
			return {}
		cells[tile]=bytes.slice(offset,end)
		offset=end
	return cells if offset==bytes.size() else {}


static func bake(tier: int, key: PackedByteArray, grade: RefCounted) -> PackedByteArray:
	if key.size()!=32:
		return PackedByteArray()
	var bytes := PackedByteArray()
	bytes.resize(HEADER)
	bytes.encode_u32(0,MAGIC)
	bytes.encode_u16(4,SCHEMA)
	bytes[6]=tier
	var tiles := pilot_tiles()
	bytes[7]=tiles.size()
	var body := PackedByteArray()
	for tile: Vector2i in tiles:
		var start := body.size()
		body.resize(start+6)
		var n: int = grade.divisions_at(tile)
		body.encode_s16(start,tile.x)
		body.encode_s16(start+2,tile.y)
		body.encode_u16(start+4,n)
		body.append_array(_live_frames(grade,tile,n).to_byte_array())
	var hash_ := _sha(body)
	for i: int in range(32):
		bytes[8+i]=key[i]
		bytes[40+i]=hash_[i]
	bytes.append_array(body)
	return bytes.compress(FileAccess.COMPRESSION_GZIP)


static func _live_frames(sampler: RefCounted, tile: Vector2i, n: int, wanted := Callable()) -> PackedFloat32Array:
	var values := PackedFloat32Array()
	values.resize(4*(n+1)*(n+1))
	sampler.begin_patch()
	var i := 0
	for z: int in range(n+1):
		if z%8==0 and wanted.is_valid() and not wanted.call():
			return PackedFloat32Array()
		for x: int in range(n+1):
			var f: Vector4 = sampler.vertex_frame(tile,x,z,n)
			values[i]=f.x
			values[i+1]=f.y
			values[i+2]=f.z
			values[i+3]=f.w
			i+=4
	return values


## Called on the streaming worker. Independent height/normal memoization means
## it never mutates the live grade used by routing, shoulders, or Dev audit.
func compute(tile: Vector2i, n: int, wanted := Callable()) -> Dictionary:
	if wanted.is_valid() and not wanted.call():
		return {}
	var start := Time.get_ticks_usec()
	var raw: PackedByteArray = _pack.get(tile,PackedByteArray())
	var frames := raw.to_float32_array()
	var baked := frames.size()==4*(n+1)*(n+1)
	if baked:
		for val: float in frames:
			if not is_finite(val):
				baked=false
				break
	if not baked:
		frames=_live_frames(_grade.independent_sampler(),tile,n,wanted)
		if frames.is_empty():
			return {}
	var payload := _assemble(tile,n,frames)
	payload["source"]="baked" if baked else "live"
	payload["worker_ms"]=float(Time.get_ticks_usec()-start)*.001
	return payload


static func _assemble(tile: Vector2i, n: int, frames: PackedFloat32Array) -> Dictionary:
	var pitch := n+1
	var spacing := float(TILE_M)/n
	var origin := Vector2(tile*TILE_M)
	var v := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	v.resize(pitch*pitch)
	normals.resize(v.size())
	colors.resize(v.size())
	indices.resize(n*n*6)
	for z: int in range(pitch):
		for x: int in range(pitch):
			var p := Vector2(x,z)*spacing
			var i := z*pitch+x
			var h := frames[i*4+3]
			v[i]=Vector3(p.x,h,p.y)
			normals[i]=Vector3(frames[i*4],frames[i*4+1],frames[i*4+2])
			colors[i]=Banks.ground_tint(h,origin+p)
			if x<n and z<n:
				var j := (z*n+x)*6
				indices[j]=i
				indices[j+1]=i+1
				indices[j+2]=i+pitch
				indices[j+3]=i+1
				indices[j+4]=i+pitch+1
				indices[j+5]=i+pitch
	var faces: Array[PackedVector3Array] = []
	for bounds: Rect2i in Grade.collider_slices(n):
		faces.append(Grade.collider_faces(v,n,bounds))
	return {"vertices":v,"normals":normals,"colors":colors,"indices":indices,"faces":faces}
