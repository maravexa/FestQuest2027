## Reproduce native chunk caches or check current source vs cooked triangles.
## Requires an isolated Godot user profile. No project output without --bake DIR.
extends Node

const Cook := preload("res://ff27/scripts/rochester/rochester_cooked_ground.gd")
const GroundStream := preload("res://ff27/scripts/rochester/rochester_ground_stream.gd")
const Boot := preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const Map := preload("res://ff27/scripts/rochester/rochester_map.gd")
var failed := 0


func _ready() -> void:
	var user_root := OS.get_environment("FQ_CONTRACT_USER_ROOT")
	if user_root.is_empty() or not OS.get_user_data_dir().begins_with(user_root+"/"):
		push_error("Isolated FQ_CONTRACT_USER_ROOT is required.")
		get_tree().quit(2)
		return
	var args := OS.get_cmdline_user_args()
	var bake_to := args[1] if args.size()>=2 and args[0]=="--bake" else ""
	if not bake_to.is_empty() and not DirAccess.dir_exists_absolute(bake_to):
		get_tree().quit(2)
		return
	# Fast checks use a single requested tier; release evidence checks all three.
	var tiers := [args[2].to_int()] if args.size()>=3 and not bake_to.is_empty() else [0,1,2]
	if args.size()==2 and args[0]=="--tier":
		tiers=[args[1].to_int()]
	for tier: int in tiers:
		if not tier in [0,1,2]:
			get_tree().quit(2)
			return
		_check_tier(tier,bake_to)
		if failed!=0:
			break
		await get_tree().process_frame
	if failed==0 and bake_to.is_empty():
		await _check_scheduler()
	get_tree().quit(0 if failed==0 else 1)


func _check_tier(tier: int, bake_to: String) -> void:
	var boot := Boot.new()
	boot.prepare(true,null,tier,Map.LANDMARKS)
	if not _check(boot.error.is_empty(),"tier %d survey can be prepared: %s"%[tier,boot.error]):
		return
	var key := Cook.source_key(tier,true,str(boot.west_main_patch.get("applied_revision","")))
	if not _check(key.size()==32,"source/recipe key exists"):
		return
	if not bake_to.is_empty():
		var output := bake_to.path_join(Cook.PACK.get_file()%tier)
		var bytes := Cook.bake(tier,key,boot.grade)
		var f := FileAccess.open(output,FileAccess.WRITE)
		if not _check(f!=null and not bytes.is_empty(),"open bake %s"%output):
			return
		f.store_buffer(bytes)
		f.close()
		print("FQ_GROUND_BAKE tier=",tier," bytes=",bytes.size()," tiles=",Cook.pilot_tiles().size()," key=",key.hex_encode()," ",output)
		return
	var pack := Cook.read_pack(tier,key)
	if not _check(pack.size()==Cook.pilot_tiles().size(),"tier %d all benchmark belts baked"%tier):
		return
	var wrong := key.duplicate()
	wrong[0]=wrong[0]^1
	_check(Cook.read_pack(tier,wrong).is_empty(),"stale source key rejected")
	_check(Cook.source_key(tier,true,"mod revision")!=key,"Core edit changes terrain key")
	_check(Cook.source_key(tier,false,"")!=key,"no proof/default road-patch mode changes key")
	_check(Cook.read_pack(tier,key,"user://does-not-exist.bin.gz").is_empty(),"missing pack safely falls back")
	var compressed := FileAccess.get_file_as_bytes(Cook.PACK%tier)
	var raw := compressed.decompress_dynamic(Cook.MAX_PACK,FileAccess.COMPRESSION_GZIP)
	raw[raw.size()-20]=raw[raw.size()-20]^1
	_check(Cook.unpack(raw.compress(FileAccess.COMPRESSION_GZIP),tier,key).is_empty(),"tampered well-formed pack falls back")
	var bake := Cook.new(boot.grade,pack)
	var live := Cook.new(boot.grade)
	var stations := {}
	var totals := [0.0,0.0]
	var samples := 0
	for tile: Vector2i in Cook.pilot_tiles():
		var n: int = boot.grade.divisions_at(tile)
		var before : Dictionary = live.compute(tile,n)
		var after : Dictionary = bake.compute(tile,n)
		if not _check(live.compute(tile,n,func() -> bool: return false).is_empty(),"stale worker skip for %s"%tile):
			return
		if not _check(before.source=="live" and after.source=="baked","worker and bake source for %s"%tile):
			return
		for field: String in ["vertices","normals","colors","indices","faces"]:
			if not _check(before[field]==after[field],"%s exact %s parity"%[tile,field]):
				return
		# Independently check all collision triangles against the index pattern
		# used by the render triangles, not just packed vs regenerated values.
		var vertices: PackedVector3Array = after.vertices
		var indices: PackedInt32Array = after.indices
		var faces: Array = after.faces
		var slices := Cook.Grade.collider_slices(n)
		for j: int in range(slices.size()):
			var bounds: Rect2i = slices[j]
			var slice: PackedVector3Array = faces[j]
			var cursor:=0
			for z: int in range(bounds.position.y,bounds.end.y):
				for x: int in range(bounds.position.x,bounds.end.x):
					var offset: int = (z*n+x)*6
					for k: int in range(6):
						if slice[cursor]!=vertices[indices[offset+k]]:
							_check(false,"terrain collision face differs from mesh triangle")
							return
						cursor+=1
			samples+=cursor
		stations[tile]={"n":n,"vertices":vertices}
		totals[0]+=before.worker_ms
		totals[1]+=after.worker_ms
	var seams := 0
	var mixed := 0
	for tile: Vector2i in stations:
		for step:Vector2i in [Vector2i.RIGHT,Vector2i.DOWN]:
			if not stations.has(tile+step):
				continue
			var a: Dictionary = stations[tile]
			var b: Dictionary = stations[tile+step]
			var n: int = a.n
			var m: int = b.n
			var coarse: int = mini(n,m)
			var dense: int = maxi(n,m)
			var step_ratio := dense/coarse
			for at: int in range(dense+1):
				var val_a := _edge(a,n,step,true,at,dense)
				var val_b := _edge(b,m,step,false,at,dense)
				if not _check(absf(val_a-val_b)<0.000032,"seam %s direction %s sample %d/%d ratio %d"%[tile,step,at,dense,step_ratio]):
					return
				seams+=1
			if n!=m:
				mixed+=1
	print("FQ_GROUND_PARITY tier=",tier," tiles=",stations.size()," collision_vertices=",samples,
		" seam_samples=",seams," mixed_density_edges=",mixed," uncooked_cpu_ms=",totals[0]," baked_cpu_ms=",totals[1],
		" reduction_pct=",100.0*(1.0-totals[1]/maxf(1.0,totals[0])))


func _edge(record: Dictionary,n:int,step:Vector2i,positive:bool,at:int,dense:int) -> float:
	var verts: PackedVector3Array = record.vertices
	var stride := n+1 if step.x!=0 else 1
	var start := (n if step.x!=0 else n*(n+1)) if positive else 0
	var frac := float(at)*n/dense
	var base := floori(frac)
	var end := mini(n,base+1)
	return lerpf(verts[start+base*stride].y,verts[start+end*stride].y,frac-base)


class FixtureCook:
	extends RefCounted
	func compute(tile:Vector2i,n:int,wanted:=Callable())->Dictionary:
		return {"tile":tile,"n":n} if wanted.call() else {}


func _check_scheduler() -> void:
	var at:=Vector2(-10,10)
	var center:=Vector2i(-1,0)
	var east:=center+Vector2i.RIGHT
	var west:=center+Vector2i.LEFT
	_check(GroundStream.sort_key(east,center,at,Vector2.RIGHT)<GroundStream.sort_key(west,center,at,Vector2.RIGHT),
		"eastbound prefetch orders eastern tile first")
	_check(GroundStream.sort_key(west,center,at,Vector2.LEFT)<GroundStream.sort_key(east,center,at,Vector2.LEFT),
		"reversal reorders western tile first")
	_check(GroundStream.sort_key(center,center,at,Vector2.RIGHT)==0.0,"current tile hard priority")
	var stream:=GroundStream.new(FixtureCook.new())
	var queue:Array[Vector2i]=[]
	for i:int in range(15):
		queue.append(Vector2i(i,0))
	stream.set_interest(queue)
	stream.fill(queue,func(_id:Vector2i)->int: return 16,center,at,Vector2.RIGHT)
	_check(stream.outstanding()==GroundStream.MAX_INFLIGHT,"eight payloads hard cap")
	var deadline := Time.get_ticks_msec()+3000
	while not stream.has_ready(queue[0]) and Time.get_ticks_msec()<deadline:
		await get_tree().process_frame
	_check(stream.has_ready(queue[0]),"capacity populated by shared JobSystem")
	var urgent:Vector2i=queue.back()
	_check(stream.request(urgent,32,0.0,true),"new urgent tile can displace speculative full cache")
	var only: Array[Vector2i] = [urgent]
	stream.set_interest(only)
	while not stream.has_ready(urgent) and Time.get_ticks_msec()<deadline:
		await get_tree().process_frame
	_check(not stream.has_ready(queue[0]) and stream.take(urgent).get("n")==32,"stale payload rejected after interest change")


func _check(ok: bool, label: String) -> bool:
	if not ok:
		failed+=1
		push_error("FQ_GROUND_FAIL "+label)
	return ok
