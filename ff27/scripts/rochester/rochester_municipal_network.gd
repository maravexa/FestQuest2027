## Add public NYS street centerlines omitted by the original pilot before any
## road consumer indexes them. Neither GIS parent, existing row index, nor
## saved editor ID changes. Duplicate names are never used as identities.
extends RefCounted

const PATH := "res://ff27/data/rochester/rochester-municipal-roads.json.gz"
const AIRPORT := "res://ff27/data/rochester/rochester-airport-public-roads.json.gz"
const DEWITT := "res://ff27/data/rochester/rochester-dewitt-public-roads.json.gz"
const COMMODORE := "res://ff27/data/rochester/rochester-commodore-public-roads.json.gz"
const REGIONAL := "res://ff27/data/rochester/rochester-regional-public-roads.json.gz"
const NORTH := "res://ff27/data/rochester/rochester-waterfront.gis.gz"
const MAX_BYTES := 4*1024*1024

static func merge(roads: Dictionary, base_hash: String) -> bool:
	if not _merge_layer(roads,base_hash,PATH):
		return false
	# These official source links are outside the original city pilot's extent.
	return _merge_layer(roads,base_hash,AIRPORT) and _merge_layer(roads,base_hash,DEWITT) \
		and _merge_layer(roads,base_hash,COMMODORE) and _merge_layer(roads,base_hash,REGIONAL)

static func _merge_layer(roads:Dictionary,base_hash:String,layer_path:String)->bool:
	var packed:=FileAccess.get_file_as_bytes(layer_path)
	var raw:=packed.decompress_dynamic(MAX_BYTES,FileAccess.COMPRESSION_GZIP)
	var layer:Variant=JSON.parse_string(raw.get_string_from_utf8())
	if not layer is Dictionary or layer.get("version")!=1 or layer.get("crs")!=26918 or not layer.get("parents") is Dictionary or not layer.get("roads") is Dictionary or not layer.get("profiles") is Dictionary:
		return false
	if layer.parents.get("rochester.gis.gz")!=base_hash or layer.parents.get("rochester-waterfront.gis.gz")!=FileAccess.get_sha256(NORTH):
		return false
	if layer_path==REGIONAL:
		for frozen:String in [PATH,AIRPORT,DEWITT,COMMODORE]:
			if layer.parents.get(frozen.get_file())!=FileAccess.get_sha256(frozen):
				return false
	var n:=0
	var profiles:Dictionary={}
	for id:String in layer.profiles:
		var spec:Variant=layer.profiles[id]
		if not spec is Array or spec.size()!=4:
			return false
		profiles[id]={"nys_fcc":spec[0],"nys_jurisdiction":spec[1],"road_class":spec[2],"nys_paint_class":spec[3]}
	for k:String in layer.roads:
		var batch:Variant=layer.roads[k]
		if not batch is Array:
			return false
		for row:Variant in batch:
			if not row is Array or row.size()!=10 or not profiles.has(row[9]):
				return false
			# Per-row metadata may later be enriched by the lane inventory/editor.
			row.append(profiles[row[9]].duplicate())
			n+=1
	if n <= 0 or n != int(layer.get("new_rows",-1)):
		return false
	if not _retire_exact_rows(roads,layer.get("retired_rows",{})):
		return false
	for k:String in layer.roads:
		var rows:Array=roads.get_or_add(k,[])
		rows.append_array(layer.roads[k])
	return true


## Retire verified absent pavement by full source fingerprint only. Check the
## complete set before changing any tile; no proximity or name-based removal.
static func _retire_exact_rows(roads:Dictionary,candidates:Variant)->bool:
	if not candidates is Dictionary:
		return false
	var survivors:Dictionary={}
	for tile:String in candidates:
		var expected:Variant=candidates[tile]
		if not roads.has(tile) or not expected is Array or expected.is_empty():
			return false
		var keep:Array=roads[tile].duplicate()
		for signature:Variant in expected:
			if not signature is Array or signature.size()!=10:
				return false
			var matches:Array[int]=[]
			for i in keep.size():
				if keep[i].slice(0,10)==signature:
					matches.append(i)
			if matches.size()!=1:
				return false
			keep.remove_at(matches[0])
		survivors[tile]=keep
	for tile:String in survivors:
		roads[tile]=survivors[tile]
	return true
