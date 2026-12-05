extends SceneTree
const Kit = preload("res://ff27/scripts/roads/rochester_surface_kit.gd")
const Sections = preload("res://ff27/scripts/roads/rochester_road_sections.gd")
const Walk = preload("res://ff27/scripts/roads/rochester_sidewalk_ribbons.gd")
var failed := 0

func check(pass_:bool,label:String) -> void:
	print("PASS " if pass_ else "FAIL ",label)
	failed += int(not pass_)

func _initialize() -> void:
	var arterial_tf := [-321.38,-768.0,-412.31,-865.16,0,0,4.2,"State Street","TF","437658359"]
	var local_one_way := [2130,389,2140,403,0,0,4.2,"Oxford Street","FT","437634094"]
	check(Kit.paint_code(arterial_tf)==-20,"city one-way arterial uses directional white dashes rather than a yellow divider")
	check((absi(Kit.paint_code(local_one_way))&7)==0,"single-lane one-way neighborhood street has no lane separator")
	var ordinary := Sections._paint_buffer(false,true,false,{"degree":3},4.2)
	var accepted := Sections._paint_buffer(false,true,true,{"degree":4},4.2)
	var zebra := Sections._paint_buffer(true,true,true,{"degree":4},4.2)
	check(is_equal_approx(ordinary,5.2) and is_equal_approx(accepted,0.55) and is_equal_approx(zebra,3.7)
		and Sections._paint_clearance(0,ordinary)<0.4625
		and Sections._paint_clearance(5.3,ordinary)>0.4625
		and Sections._paint_buffer(false,true,false,{"degree":2},4.2)==0.0,
		"junction paint stops at distinct physical fallback, accepted-mouth and crossing distances; degree-two seams remain unaffected")
	var r1 := [250,12,256,12,0,0,5.1,"I-490","FT","437630201"]
	var r2 := [288,12,256,12,0,0,5.1,"I-490","TF","442396137"]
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
	var ramp:=r1.duplicate();ramp[7]="Exit 12";ramp[6]=3.5;ramp[9]="437632307"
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
	var batch := await Walk.bake([{"row":small,"sections":secs,"opening_a":true}],Vector2.ZERO)
	check(not batch.is_empty() and batch.strips==6 and batch.walk.get_surface_count()==1,"sidewalk and taper segments batched per tile with a junction clearance")
	var vertices:PackedVector3Array = batch.walk.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var hit := false
	for v in vertices:
		hit = hit or v.x<7.34
	check(not hit and batch.walk.get_aabb().size.z>12.0,"actual footway geometry trims to intersection margin and flanks the road")
	var first := 100.0
	var first_height := -INF
	for v in vertices:
		first=minf(first,v.x)
	for v in vertices:
		if absf(v.x-first)<0.001:
			first_height=maxf(first_height,v.y)
	check(absf(first_height-10.0)<0.001 and batch.walk.get_aabb().end.y>10.15,
		"unresolved corner sidewalk closes at pavement height instead of an exposed 145 mm end")
	var frames:Array=[]
	for i in [248,256,264]:
		var base:=Vector3(i,10.0+(i-248)*.018,6.0)
		frames.append({"left":base+Vector3(0,0,4.2),"right":base-Vector3(0,0,4.2),"width":4.2,"station":float(i)})
	var left_row:Array=[248,6,256,6,0,0,4.2,"Main Street","","123"]
	var right_row:Array=[256,6,264,6,0,0,4.2,"Main Street","","123"]
	var left_walk:Dictionary=await Walk.bake([{"row":left_row,"sections":frames.slice(0,2)}],Vector2.ZERO)
	var right_walk:Dictionary=await Walk.bake([{"row":right_row,"sections":frames.slice(1,3)}],Vector2(256,0))
	var joint_size:=0
	var joint_matches:=0
	var left_positions:PackedVector3Array=left_walk.walk.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var right_positions:PackedVector3Array=right_walk.walk.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for v:Vector3 in left_positions:
		if absf(v.x-256.0)>0.001:
			continue
		joint_size+=1
		for w:Vector3 in right_positions:
			if v.distance_to(w+Vector3(256,0,0))<0.001:
				joint_matches+=1
				break
	check(joint_size==4 and joint_matches==4,"streamed sidewalk weld: both sides retain all four world vertices across a 256 m tile boundary")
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
	var corpus:= {"arterial_rows":0,"arterial_lines":0,"local_rows":0,"local_lines":0,"excluded":0,"painted_excluded":0,
		"oxford":false,"park":false,"west_main":false,"service_excluded":false}
	for rows:Array in data.roads.values():
		for row:Array in rows:
			var category:=Kit.street_class(row)
			var code:=absi(Kit.paint_code(row))
			var marked:bool=(code&7)>0
			var name:String=row[7]
			if category==0:
				corpus.excluded+=1
				corpus.painted_excluded+=int(marked)
			if category==1 and not Kit.is_numbered_route(name):
				corpus.arterial_rows+=1
				corpus.arterial_lines+=int(marked)
			if category==2:
				corpus.local_rows+=1
				corpus.local_lines+=int(marked)
			corpus.oxford=corpus.oxford or (name=="Oxford Street" and marked and (code&512)!=0)
			corpus.park=corpus.park or (name=="Park Avenue" and marked and (code&512)==0)
			corpus.west_main=corpus.west_main or (name=="West Main Street" and marked and (code&512)==0)
			corpus.service_excluded=corpus.service_excluded or (name=="Service Road" and not marked)
	print("NY_STREETS_PAINT ",JSON.stringify(corpus))
	check(corpus.oxford and corpus.park and corpus.west_main and corpus.service_excluded,
		"real West Main/Park arterials and Oxford neighborhood get distinct paint; service roads stay unpainted")
	check(corpus.arterial_rows>500 and corpus.arterial_lines>corpus.arterial_rows*0.96
		and corpus.local_lines>2500 and corpus.excluded>3000 and corpus.painted_excluded==0,
		"network-wide city road classification covers arterials and eligible neighborhood streets, and excludes all classified private/service/non-road segments")
	var forbidden: Array = [0,0,40,0,0,0,4.2,"West Main Street","","0000000"]
	check((absi(Kit.paint_code(forbidden))&7)==0,"unknown source remains unmarked even when name looks arterial")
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
