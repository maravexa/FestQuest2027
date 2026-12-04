extends SceneTree
const Kit = preload("res://ff27/scripts/roads/rochester_surface_kit.gd")
const Walk = preload("res://ff27/scripts/roads/rochester_sidewalk_ribbons.gd")
var failed := 0

func check(pass_:bool,label:String) -> void:
	print("PASS " if pass_ else "FAIL ",label)
	failed += int(not pass_)

func _initialize() -> void:
	var r1 := [250,12,256,12,0,0,5.1,"I-490","FT","111"]
	var r2 := [288,12,256,12,0,0,5.1,"I-490","TF","112"]
	var over := [256,12,256,44,1,1,5.1,"I-490","TF","113"]
	var ca := Kit.stations_for({"east":[r1],"west":[r2,over]})
	var s1 := Kit.row_stations(ca,r1)
	var s2 := Kit.row_stations(ca,r2)
	check(is_equal_approx(s1.y,s2.y) and is_equal_approx(absf(s1.x-s2.x),38.0),"phase across digitization reversal, tile and source-ID boundary")
	check(abs(Kit.paint_code(r1))==21 and Kit.paint_code(r2)==-21,"two-lane, divided-direction freeway (white separator, yellow left/white right)")
	var edit := r1.duplicate();edit.append({"lanes_forward":3,"lanes_reverse":1,"paint_mode":"lane_and_edge_lines"})
	check(Kit.paint_code(edit)==95,"editor 3+1 profile preserves off-centre traffic split and requested lines")
	edit[10].paint_mode="none"
	check((Kit.paint_code(edit)&7)==0,"explicit no paint honored")
	var ramp:=r1.duplicate();ramp[7]="Exit 12";ramp[6]=3.5
	check(Kit.paint_code(ramp)==9,"single-lane ramp never adds a centre divider")
	var park := [2120,393,2170,393,0,0,4.2,"Park Avenue","","east"]
	check(Kit.eligible_walk(park),"actual Park/Oxford neighborhood falls inside the east-side walking envelope")
	var local: Array = [1,2,24,40,0,0,4.2,"Adams Street","","321"]
	var small: Array = [0,0,24,0,0,0,4.2,"Main Street","","123"]
	check(Kit.eligible_walk(local) and not Kit.eligible_walk(r1) and not Kit.eligible_walk(ramp),"urban-ground sidewalk rule excludes freeways and ramps")
	var dir := Vector2(0.6,0.8)
	var arm := {"point":Vector2(31,96),"dir":dir,"right":Vector2(-dir.y,dir.x),"length":42.0}
	var p:Vector2 = arm.point+dir*4.0+arm.right*2.0
	var q := Walk.local_uv(arm,Vector3(p.x,220,p.y))
	check(q.distance_to(Vector2(2,4))<0.0001,"concrete UV aligned with exact signed street frame rather than world axes")
	var secs := []
	for i in [0,12,24]:
		secs.append({"left":Vector3(i,10,4.2),"right":Vector3(i,10,-4.2),"width":4.2,"station":100.0+i})
	var batch := Walk.bake([{"row":small,"sections":secs,"opening_a":true}],Vector2.ZERO)
	check(not batch.is_empty() and batch.strips==4 and batch.walk.get_surface_count()==1,"sidewalks batched per tile with a junction clearance")
	var vertices:PackedVector3Array = batch.walk.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var hit := false
	for v in vertices:
		hit = hit or v.x<7.34
	check(not hit and batch.walk.get_aabb().size.z>12.0,"actual footway geometry trims to intersection margin and flanks the road")
	var pck := FileAccess.get_file_as_bytes("res://ff27/data/rochester/rochester.gis.gz").decompress_dynamic(15*1024*1024,FileAccess.COMPRESSION_GZIP)
	var data:Dictionary=JSON.parse_string(pck.get_string_from_utf8())
	var t:=Time.get_ticks_msec()
	var real:=Kit.stations_for(data.roads)
	var eligible:=0
	var outside:=0
	var fixture_stats:={}
	for tile:String in data.roads:
		for row:Array in data.roads[tile]:
			eligible+=int(Kit.eligible_walk(row))
			if Kit.eligible_walk(row) and tile!="-1,-2":outside+=1
			if str(row[7]).begins_with("I-"):
				for i in [0,2]:
					if not (is_zero_approx(fmod(absf(row[i]),256.0)) or is_zero_approx(fmod(absf(row[i+1]),256.0))):continue
					var key:="%s@%.2f,%.2f,%.2f"%[row[7],row[i],row[i+1],row[4+i/2]]
					if not fixture_stats.has(key):fixture_stats[key]=[]
					var v:=Kit.row_stations(real,row)
					fixture_stats[key].append(v.x if i==0 else v.y)
	var joined:=0
	var mismatch:=0
	for key:String in fixture_stats:
		var vals:Array=fixture_stats[key]
		if vals.size()==2:
			joined+=1
			mismatch+=int(absf(vals[0]-vals[1])>0.01)
	print("Pack: ",real.size()," rows; ",eligible," eligible city sidewalk rows; ",joined," freeway two-leg tile seam station checks; mismatches ",mismatch,"; scan ms ",Time.get_ticks_msec()-t)
	check(real.size()>18000 and outside>500 and joined>30 and mismatch==0,"actual GIS coverage: network-scale footprints and unbroken two-leg highway stripe phase")
	quit(1 if failed else 0)
