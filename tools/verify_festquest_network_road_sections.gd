extends SceneTree
const T=preload("res://ff27/scripts/roads/rochester_road_topology.gd")
const N=preload("res://ff27/scripts/roads/rochester_network_junctions.gd")
const S=preload("res://ff27/scripts/roads/rochester_road_sections.gd")
var fail:=0

func h(p:Vector2,g:float,_name:String)->float:
	return 100.0+g*4.0+p.y*0.015

func check(b:bool,label:String)->void:
	print("PASS " if b else "FAIL ",label)
	if not b:fail+=1

func _initialize()->void:
	var net:=T.new()
	var j:=N.new()
	var rows:Dictionary=JSON.parse_string(FileAccess.get_file_as_bytes("res://ff27/data/rochester/rochester.gis.gz").decompress_dynamic(15*1024*1024,FileAccess.COMPRESSION_GZIP).get_string_from_utf8()).roads
	var t:=Time.get_ticks_msec()
	net.build(rows)
	j.build(rows,net,h,Vector2(-88.06,-285.06))
	print("NETWORK_STATS ",j.stats," ms=",Time.get_ticks_msec()-t)
	check(j.stats.created>1000 and j.stats.multirow_arms>30,"network coverage uses short source chains beyond hero tile")
	var park:=false
	for list:Array in j.by_tile.values():
		for p:Dictionary in list:
			if Vector2(p.center.x,p.center.z).distance_to(Vector2(2150.62,392.96))<1.0:
				park=true
	check(park,"Park × Oxford is a real unified intersection")
	var sk:=0
	var seen:=0
	for tile:String in rows:
		for r:Array in rows[tile]:
			if seen%211!=0:
				seen+=1
				continue
			seen+=1
			var x:=S.sample(r,net,j,h,Vector2(0,50),{})
			for sec:Dictionary in x:
				var base:Vector3=(sec.left+sec.right)*0.5
				var rise:float=sec.mid.y-base.y
				if rise < -0.0003 or rise > sec.width*0.0202: sk+=1
	check(sk==0,"bank height remains between zero and normal crown on sampled source edges")
	quit(1 if fail>0 else 0)

