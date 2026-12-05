## Captures the exact production sections in a disposable headless project
## session. Without an output argument, tests cache parity and stale rejection.
extends Node

const BootData := preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const Bike := preload("res://ff27/scripts/roads/rochester_bicycle_markings.gd")
const Map := preload("res://ff27/scripts/rochester/rochester_map.gd")

func _ready() -> void:
	var root := OS.get_environment("FQ_CONTRACT_USER_ROOT")
	if root.is_empty() or not OS.get_user_data_dir().begins_with(root+"/"):
		get_tree().quit(2)
		return
	var data:=BootData.new()
	data.prepare(true,null,VideoSettings.terrain_density(),Map.LANDMARKS,true)
	var baked: PackedByteArray=data.bicycle.bake_bytes()
	var args:=OS.get_cmdline_user_args()
	if data.error!="" or baked.is_empty() or data.bicycle.count<70:
		get_tree().quit(1)
		return
	if not args.is_empty():
		var out:=FileAccess.open(args[0],FileAccess.WRITE)
		if out==null:
			get_tree().quit(1)
			return
		out.store_buffer(baked)
		print("FQ_BIKE_BAKE WROTE ",baked.size()," bytes, ",data.bicycle.count," layouts across ",
			data.bicycle.rebuilt_tiles," tiles.")
		get_tree().quit()
		return
	var replay:=Bike.new()
	var sections:=func(row:Array,cut:Dictionary)->Array: return data._sample_sections(row,cut,false)
	var tile:Vector2i=BootData.JunctionPatch.TILE
	var patch:Dictionary={"tile_key":"%d,%d"%[tile.x,tile.y],"cuts":data.west_main_patch.get("cuts",{})}
	replay.prepare_static(data.roads,sections,patch)
	var same:bool=var_to_bytes(replay.by_tile)==var_to_bytes(data.bicycle.by_tile)
	var input:Array=[]
	var selected:=""
	var files:=Bike._read_bake()
	for key:String in files:
		input=Bike._tile_inputs(key,data.roads.get(key,[]),sections,patch)
		if not input.is_empty() and replay.by_tile.has(key):
			selected=key
			break
	var stale_refused:=false
	if not selected.is_empty():
		var frame:Dictionary=input[0][1][0]
		frame["mid"]=(frame.mid as Vector3)+Vector3.UP*0.1
		stale_refused=not Bike._accept_cached(files[selected],Bike._tile_digest(input))
	var rebuilt_ok:=false
	if not selected.is_empty():
		var changed_sections:=func(row:Array,cut:Dictionary)->Array:
			var old:Array=sections.call(row,cut)
			for frame:Dictionary in old:
				for part:String in ["left","right","mid"]:
					frame[part]=(frame[part] as Vector3)+Vector3.UP*0.1
			return old
		var fallback:=Bike.new()
		fallback.prepare_static({selected:data.roads[selected]},changed_sections,patch)
		var before:PackedVector3Array=replay.by_tile[selected].faces
		var after:PackedVector3Array=fallback.by_tile.get(selected,{}).get("faces",PackedVector3Array())
		rebuilt_ok=(fallback.baked_tiles==0 and fallback.rebuilt_tiles==1
			and before.size()==after.size() and not after.is_empty()
			and is_equal_approx(before[0].y+0.1,after[0].y))
	print("FQ_BIKE_BAKE exact production geometry=",same," cached=",replay.baked_tiles,
		" rebuilt=",replay.rebuilt_tiles," stale geometry refused=",stale_refused," changed tile rebuilt=",rebuilt_ok)
	var ok:bool=(same and replay.baked_tiles==data.bicycle.rebuilt_tiles and replay.rebuilt_tiles==0
		and stale_refused and rebuilt_ok)
	get_tree().quit(0 if ok else 1)
