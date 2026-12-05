## Actual player-facing crowned pavement, including both driven wheel tracks;
## engineering QA of a model, not certification of a real road/bridge.
extends Node
const Loader = preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const Controls = preload("res://ff27/data/rochester/rochester_companion_carriageways.gd")
var failures: Array[String] = []

func check(ok:bool, reason:String)->void:
	if not ok: failures.append(reason)

func _ready()->void:
	var d=Loader.new().prepare(true,null,0,[])
	var att=d.vertical_alignment.companions
	check(d.error.is_empty() and att.active.size()==8 and att.rejected.is_empty(),"exact route binding: "+str(att.rejected))
	var origin:Dictionary={}
	for profile:Array in Controls.PATHS:
		for edge:Array in profile[4]:
			var a:=Vector2(edge[0],edge[1]);var b:=Vector2(edge[2],edge[3])
			origin[[a,b,profile[1]]]=profile[0];origin[[b,a,profile[1]]]=profile[0]
	var results:Dictionary={};var named_deck_peak:=0.;var bay_deck_peak:=0.;var count:=0
	for tile:Array in d.roads.values():
		for row:Array in tile:
			var a:=Vector2(row[0],row[1]);var b:=Vector2(row[2],row[3]);var route:String=row[7]
			var label:String=origin.get([a,b,route],"")
			if label.is_empty():continue
			var metrics:Array=results.get_or_add(label,[0.,0.,0.,0]);count+=1
			var frames:Array=d._sample_sections(row,{},false)
			check(frames.size()>=2,"missing road sections: "+str(row[9]))
			for i:int in range(1,frames.size()):
				var f:Dictionary=frames[i-1];var g:Dictionary=frames[i]
				for side:int in range(3):
					var p:Vector3=f.mid;var q:Vector3=g.mid
					if side>0:
						var wing:String=["","left","right"][side]
						p=p.lerp(f[wing],.60);q=q.lerp(g[wing],.60)
					var ds:=Vector2(q.x-p.x,q.z-p.z).length()
					if ds<.025:continue
					var track_grade:=100.*absf(p.y-q.y)/ds
					metrics[side]=maxf(metrics[side],track_grade)
					if str(row[9]) in ["437638717","437630431","437630229","437630564","437638821"]:
						named_deck_peak=maxf(named_deck_peak,track_grade)
					if str(row[9]) in ["448344616","448344617","448344619","448344620"]:
						bay_deck_peak=maxf(bay_deck_peak,track_grade)
				metrics[3]+=1
	# A 3.53 m merge nose restores the crown across the shoulder. Check
	# it too, but not against the stricter bridge-and-approach limit.
	check(named_deck_peak<3.0,"worst bridge or approach wheel grade: "+str(named_deck_peak))
	check(bay_deck_peak<1.15,"Irondequoit Bay wheel-track deck grade: "+str(bay_deck_peak))
	for key:String in results:
		for i in range(3):
			check(results[key][i]<(6.0 if key in ["allen_entry","allen_exit","allen_exit_tail"] else 5.),"%s track %s grade %.2f%%"%[key,i,results[key][i]])
	check(count*2==origin.size(),"missing shipped street rows")
	# Independent withheld 2018 class-2 stations; none are interpolation knots.
	for point:Array in [
			[7034.22,2704.90,118.12,"I-490"],[6997.67,2682.66,118.03,"I-490"],
			[7011.50,2701.98,117.84,"I-490"],[6038.43,-357.91,127.96,"S-590"],
			[6051.31,-299.20,128.09,"S-590"]]:
		var p:=Vector2(point[0],point[1]);var found:=false
		for profile:Array in Controls.PATHS:
			if profile[1]!=point[3]:continue
			for edge:Array in profile[4]:
				var a:=Vector2(edge[0],edge[1]);var b:=Vector2(edge[2],edge[3]);var s:=b-a
				var u:float=clampf((p-a).dot(s)/s.length_squared(),0.,1.)
				if (a+s*u).distance_to(p)>.03:continue
				found=true
				check(absf(d._deck_height(p,lerpf(edge[4],edge[5],u),point[3])-point[2])<.12,"withheld 3DEP station "+str(p))
		check(found,"withheld station not on exact carriageway "+str(p))
	# The exit is one continuous ramp even though NYS changes its name.
	var ramp_join:=Vector2(6997.04,2738.16)
	var ra:float=d._deck_height(ramp_join,1.,"Exit 23 Interstate 490 Eastbound to Linden Avenue")
	var rb:float=d._deck_height(ramp_join,1.,"Exit 23 Interstate 490 Eastbound to Linden")
	check(absf(ra-rb)<.005 and absf(ra-119.86)<.04,"Linden split-alias ramp continuity")
	# Selected USGS class-2 and class-17 observations excluded from
	# the fitted controls, including the real tier-zero bridge landing.
	for fixture:Array in [
			[Vector2(6197.80,-6242.85),.690,98.10],
			[Vector2(6696.68,-6366.49),1.,101.88],
			[Vector2(6938.35,-6426.21),1.,103.79],
			[Vector2(7039.46,-6451.69),.732,106.04],
			[Vector2(6300.98,-6254.87),0.,98.835],
			[Vector2(6699.02,-6353.23),1.,101.85],
			[Vector2(6938.84,-6412.88),1.,103.76],
			[Vector2(7039.61,-6437.27),.855,105.89],
			[Vector2(7326.19,-6508.24),.375,115.61]]:
		check(absf(d._deck_height(fixture[0],fixture[1],"S-104")-fixture[2])<.25,
			"withheld Irondequoit Bay station "+str(fixture))
	var west_bay:=Vector2(6323.92,-6260.62)
	check(d._deck_height(west_bay,0.,"S-104")-d._elevation(west_bay.x,west_bay.y)>18.0,
		"tier-zero bridge deck is quite distinct from bay water and earthwork")
	var bay_split:=Vector2(7280.21,-6511.80)
	check(absf(d._deck_height(bay_split,0.,"S-104")-d._deck_height(bay_split,0.,"Ramp"))<.02,
		"Webster ramp fork preserves its shared pavement height")
	var deck_check:Array=[]
	for xz:Vector2 in [Vector2(6044.79,-328.23),Vector2(6027.57,-328.22)]:
		var top:float=d._deck_height(xz,1.,"S-590");var bottom:float=d._deck_height(xz,0.,"S-286")
		check(top-bottom>4.5 and top-bottom<6.5,"Browncroft separated upper/lower roads "+str(xz))
		deck_check.append(snappedf(top-bottom,.001))
	# Exit23 ramps stay attached at both shared, zero-tier merge noses.
	for fixture:Array in [[Vector2(6841.75,2515.38),"Exit 23 Interstate 490 Eastbound to Linden Avenue"],
			[Vector2(6909.51,2563.),"Linden Avenue to Interstate 490 Westbound"]]:
		check(absf(d._deck_height(fixture[0],0.,"I-490")-d._deck_height(fixture[0],0.,fixture[1]))<.02,"ramp nose shifted: "+fixture[1])
	print("COMPANION_CARRIAGEWAYS rows=",count," max_mid_left_right_pc_and_frames=",results," bridge-track peak %=",named_deck_peak," Bay deck-track peak %=",bay_deck_peak," Browncroft surface gaps m=",deck_check," errors=",failures)
	get_tree().quit(0 if failures.is_empty() else 1)
