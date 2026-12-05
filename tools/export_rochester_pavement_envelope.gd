## Developer bake: export the actual crowned, widened, trimmed, joined asphalt surfaces.
## Run via the private-profile bootstrap in tools/bake_rochester_pavement_envelope.sh.
extends Node
const Data=preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const Sections=preload("res://ff27/scripts/roads/rochester_road_sections.gd")
const Patch=preload("res://ff27/scripts/roads/rochester_west_main_junction.gd")
func _ready()->void:
	call_deferred("_run")
func _run()->void:
	var out:=FileAccess.open(OS.get_environment("FQ_PAVEMENT_EXPORT"),FileAccess.WRITE)
	if out==null:
		get_tree().quit(2)
		return
	var d:=Data.new()
	d.prepare(true,null,1,[])
	if not d.error.is_empty():
		push_error(d.error);get_tree().quit(2);return
	var densities:=FileAccess.open(OS.get_environment("FQ_PAVEMENT_EXPORT")+".grids",FileAccess.WRITE)
	for tier:int in 3:
		d.grade.configure_detail(tier,d.base_sha256,d.genesee.submerged_terrain)
		for z:int in range(-d.north_tiles-1,26):
			for x:int in range(-37,38):
				densities.store_line("%d %d %d %d"%[tier,x,z,d.grade.divisions_at(Vector2i(x,z))])
	densities.close()
	var cnt:=0
	for key:String in d.roads:
		var rows:Array=d.roads[key]
		var pilot:=key=="%d,%d"%[Patch.TILE.x,Patch.TILE.y]
		var cuts:Dictionary=d.west_main_patch.get("cuts",{}) if pilot else {}
		var verts:=PackedVector3Array()
		for i:int in rows.size():
			var row:Array=rows[i]
			# Negative topology levels are not necessarily tunnels in this pack;
			# asphalt is generated for those rows as well.
			var frames:Array=d._sample_sections(row,cuts.get(i,{}),false)
			for j:int in range(1,frames.size()):
				var a:=Sections.for_strip(frames[j-1],frames[j])
				var b:=Sections.for_strip(frames[j],frames[j-1])
				verts.append_array(PackedVector3Array([a.left,a.mid,b.left,a.mid,b.mid,b.left,a.mid,a.right,b.mid,a.right,b.right,b.mid]))
		for junction:Dictionary in d.junctions.by_tile.get(key,[]):
			verts.append_array(junction.faces)
		if pilot:
			verts.append_array(d.west_main_patch.get("faces",PackedVector3Array()))
		out.store_buffer(verts.to_byte_array())
		cnt+=verts.size()/3
	out.close()
	print("FQ_PAVEMENT_FACES ",cnt)
	get_tree().quit(0)
