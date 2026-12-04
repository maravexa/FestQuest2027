extends SceneTree
const T=preload("res://ff27/scripts/roads/rochester_road_topology.gd")
const N=preload("res://ff27/scripts/roads/rochester_network_junctions.gd")
const S=preload("res://ff27/scripts/roads/rochester_road_sections.gd")
const Grade=preload("res://ff27/scripts/rochester/rochester_terrain_grade.gd")
const Banks=preload("res://ff27/scripts/roads/rochester_shoulder_banks.gd")
class FlatTerrain extends RefCounted:
	func divisions_at(_tile:Vector2i)->int:return 16
	func shading_normal(_p:Vector2)->Vector3:return Vector3.UP
	func sample_vertex(_tile:Vector2i,_x:int,_z:int,_div:int)->float:return 93.0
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
	var joined := 0
	var drifting := 0
	for row: Array in j.endpoints.keys():
		var markers: Dictionary = j.endpoints[row]
		for start: bool in markers:
			var mark: Dictionary = markers[start]
			if not mark.has("mouth_left"):
				continue
			var span := S.sample(row,net,j,h,Vector2(0,50),{})
			if span.is_empty():
				continue
			var edge: Dictionary = span[0] if start else span[-1]
			var expected: Vector3 = (mark.mouth_left+mark.mouth_right)*0.5
			drifting += int(edge.left != mark.mouth_left or edge.right != mark.mouth_right or edge.mid != expected)
			joined += 1
	check(joined > 2900 and drifting == 0,
		"both halves share exact original vertices on %d generic mouths (%d mismatches)" %[joined,drifting])
	var oxford: Array[Dictionary] = []
	for r: Array in rows["8,1"]:
		if str(r[9]) != "437633141":
			continue
		var at_a := Vector2(r[0],r[1]).distance_to(Vector2(2154.86,385.55))<0.01
		var at_b := Vector2(r[2],r[3]).distance_to(Vector2(2154.86,385.55))<0.01
		if at_a or at_b:
			var road := S.sample(r,net,j,h,Vector2(0,50),{})
			if not road.is_empty():
				oxford.append(road[0] if at_a else road[-1])
	check(oxford.size()==2 and oxford[0].mid.distance_to(oxford[1].mid)<0.00001
		and oxford[0].left.distance_to(oxford[1].left)<0.00001
		and oxford[0].right.distance_to(oxford[1].right)<0.00001,
		"short Oxford approach restores crown exactly at the real through-seam before its junction")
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
	_test_fill_and_soffit()
	_test_grade_fast_path(rows)
	quit(1 if fail>0 else 0)

func _test_fill_and_soffit()->void:
	var g:=PackedVector3Array()
	for z in 17:
		for x in 17:
			g.append(Vector3(x*16.0,90.0+0.05*x+0.125*z,z*16.0))
	var bank:=Banks.new()
	bank.initialize(Vector2i.ZERO,16,g,FlatTerrain.new())
	var test_xy:=Vector2(52.8,110.4)
	check(absf(bank.sample(test_xy)-(90.0+0.05*3.3+0.125*6.9))<0.00005,
		"fill toes sample the actual triangle interpolation, not DEM or fixed-height skirts")
	var edge:=bank.edge_section(Vector3(254.0,96.0,82.0),Vector3(250.0,96.0,82.0))
	check(edge[1].x>256.0 and edge[1].y>92.95 and edge[1].y<92.98,
		"embankment crosses a tile boundary and penetrates the neighboring terrain mesh")
	var top:=SurfaceTool.new()
	var walls:=SurfaceTool.new()
	top.begin(Mesh.PRIMITIVE_TRIANGLES)
	walls.begin(Mesh.PRIMITIVE_TRIANGLES)
	var a:={"left":Vector3(0,20,4),"right":Vector3(0,20,-4),"mid":Vector3(0,20.08,0),"station":0.0,"width":4.0}
	var b:={"left":Vector3(13,21,7),"right":Vector3(15,21,-1),"mid":Vector3(14,21.08,3),"station":14.0,"width":4.0}
	S.emit_strip(top,walls,a,b,Vector3.ZERO,13,0.65)
	var faces:PackedVector3Array=walls.commit().get_faces()
	var per_shoe := PackedInt32Array([0,0,0,0])
	var shoes := PackedVector3Array()
	for station:Dictionary in [a,b]:
		for side in ["left","right"]:
			var direction:Vector3=station[side]-station.mid
			direction.y=0
			shoes.append(station[side]+direction.normalized()*0.14-Vector3.UP*0.65)
	for i in 4:
		for v in faces:
			if v.distance_squared_to(shoes[i])<0.00000005:
				per_shoe[i]+=1
	check(faces.size()==18 and per_shoe[0]>=2 and per_shoe[1]>=2 and per_shoe[2]>=2 and per_shoe[3]>=2,
		"all four beveled fascia shoes belong to both wall and soffit on a curving bridge")



func _demo_elevation(x: float, z: float) -> float:
	return 113.0+sin(x/30.0)*0.14+cos(z/55.0)*0.25


func _demo_deck(p: Vector2, level: float, route: String, grade: RefCounted) -> float:
	var height := _demo_elevation(p.x,p.y)+0.25-float(grade.cut_at(p,level,route))
	if route=="I-490" and p.x>110 and p.x<470 and p.y>70 and p.y<400:
		height=lerpf(height,maxf(height,155.0),smoothstep(110.0,180.0,p.x)*(1.0-smoothstep(405.0,470.0,p.x)))
	return height+clampf(level,0.0,3.0)*4.0


func _test_grade_fast_path(rows: Dictionary) -> void:
	var legacy:=Grade.new()
	var fast:=Grade.new()
	for g in [legacy,fast]:
		g.prepare_cut_transitions(rows)
		g.build(rows,_demo_elevation,_demo_deck.bind(g),g==fast)
	var mismatches := 0
	for tile: Vector2i in [Vector2i(-1,-2),Vector2i(8,1),Vector2i(1,0),Vector2i(20,4)]:
		var div := fast.divisions_at(tile)
		for g in [legacy,fast]:
			g.begin_patch()
		for z in range(div+1):
			for x in range(div+1):
				mismatches+=int(fast.vertex_frame(tile,x,z,div)!=legacy.vertex_frame(tile,x,z,div))
	check(mismatches==0,"standalone terrain fast path matches legacy callback, including protected roads, bridge and mixed detail")
