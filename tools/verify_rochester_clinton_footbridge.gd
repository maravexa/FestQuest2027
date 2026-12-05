## Verifies the shipped boot pipeline, exact cross sections, observed span bounds and stale-source refusal.
extends Node
const Data=preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const Repairs=preload("res://ff27/scripts/rochester/rochester_deck_repairs.gd")
const Foot=Repairs.Footbridge
var failures:=0

func _ready()->void:
	var dat:=Data.new()
	dat.prepare(true,null,2,[])
	var fix:RefCounted=dat.vertical_alignment.repairs
	validate(fix.active.has(Foot.LABEL),"complete course bound",fix.rejected.get(Foot.LABEL,""))
	if not fix.active.has(Foot.LABEL):
		get_tree().quit(1);return
	var src:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://tools/data/rochester-clinton-footbridge-survey.json"))
	var upperr:=0.0
	for observation:Array in src.classification17:
		var s:float=observation[0]
		var g:=0.0
		for edge:Array in Foot.EDGES:
			if s>=edge[7]-.001 and s<=edge[8]+.001:
				g=lerpf(edge[4],edge[5],clampf(inverse_lerp(edge[7],edge[8],s),0.,1.))
				break
		upperr=maxf(upperr,absf(dat._deck_height(Vector2(observation[1],observation[2]),g,"Walkway")-float(observation[4])))
	validate(upperr<.04,"37 surveyed controls within four centimetres",upperr)
	var course:Array=dat.roads["2,1"].filter(func(r:Array)->bool:return r[7]=="Walkway" and Foot.EDGES.any(func(e:Array)->bool:return str(e[6])==str(r[9])))
	validate(course.size()==Foot.EDGES.size(),"26 exact source edges",course.size())
	var width_ok:=true
	var elevated:=0.0
	var seated:=0.0
	var inferred_seats:=0
	for r:Array in course:
		width_ok=width_ok and is_equal_approx(float(r[6]),Foot.HALF_WIDTH)
		inferred_seats+=dat.vertical_alignment.inventory_decks.approach_bands(r).size()
		for b:Vector2 in fix.surveyed_ground_bands(r):
			seated+=(b.y-b.x)*Vector2(r[0],r[1]).distance_to(Vector2(r[2],r[3]))
		for b:Vector2 in fix.surveyed_deck_bands(r):
			elevated+=(b.y-b.x)*Vector2(r[0],r[1]).distance_to(Vector2(r[2],r[3]))
	validate(width_ok,"3.109 m walkway envelope")
	validate(absf(elevated-159.535)<.02,"only measured length enables elevated structure",elevated)
	validate(inferred_seats==0 and absf(seated-35.059)<.02,"no inferred embankment under the overpass; only surveyed ground seats the apron",[inferred_seats,seated])
	var sample:=[["I-490",Vector2(741.38,449.47),160.475,152.408],["Exit 16 Interstate 490 Westbound to South Clinton Avenue",Vector2(766.28,413.64),162.715,157.171]]
	for test:Array in sample:
		var lower:=INF
		var upper:=INF
		var width:=INF
		for r:Array in dat.roads["2,1"]:
			if r[7]!="Walkway" and r[7]!=test[0]:continue
			if Vector2(r[0],r[1]).distance_to(test[1])>.025 and Vector2(r[2],r[3]).distance_to(test[1])>.025:continue
			for sec:Dictionary in dat._sample_sections(r,{},false):
				var p:Vector3=sec.mid
				if Vector2(p.x,p.z).distance_to(test[1])>.025:continue
				if r[7]=="Walkway":
					upper=minf(upper,p.y);width=minf(width,float(sec.width)*2.)
				else:lower=minf(lower,p.y)
		validate(absf(upper-float(test[2]))<.10 and absf(lower-float(test[3]))<.10 and absf(width-3.109)<.01,
			"independent top/road cross sections: "+str(test[0]),[upper,lower,width,upper-lower])
	for check:Array in [[Foot.EDGES[0],"S-15",true],[Foot.EDGES[-1],"Marshall Street",false]]:
		var e:Array=check[0];var p:=Vector2(e[0],e[1]) if check[2] else Vector2(e[2],e[3])
		var difference:=absf(dat._deck_height(p,0.,"Walkway")-dat._deck_height(p,0.,check[1]))
		validate(difference<.003,"level landing at "+str(check[1]),difference)
	# Deliberately change one width; every original width must survive and no height/band may activate.
	var stale:Array=course.duplicate(true)
	for r:Array in stale:r[6]=4.2
	stale[0][6]=2.0
	var altered:=Repairs.new()
	altered.prepare({"2,1":stale},dat._imported_height)
	validate(not altered.active.has(Foot.LABEL) and altered.surveyed_deck_bands(stale[1]).is_empty() and stale.slice(1).all(func(r:Array)->bool:return is_equal_approx(float(r[6]),4.2)),"custom width preserves the entire edited source")
	print("CLINTON_FOOTBRIDGE ","PASS" if failures==0 else "FAIL")
	get_tree().quit(0 if failures==0 else 1)

func validate(ok:bool,label:String,value:Variant=null)->void:
	if not ok:failures+=1
	print("PASS " if ok else "FAIL ",label," ",value if value!=null else "")
