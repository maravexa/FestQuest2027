extends Node
const Load = preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const Ribbon = preload("res://ff27/scripts/roads/rochester_sidewalk_ribbons.gd")
const Space = preload("res://ff27/scripts/roads/rochester_footway_space.gd")
const Kit = preload("res://ff27/scripts/roads/rochester_surface_kit.gd")
var failed:=0
func check(label:String,ok:bool)->void:
	print("FQ_FOOTWAY ", "PASS " if ok else "FAIL ", label)
	failed+=int(not ok)

func _ready()->void:
	var d:=Load.new().prepare(true,null,0,[])
	check("real road network loaded",d.error.is_empty())
	var cross_test:=0
	var total:=0
	var affected:=0
	var fixed:=0
	var outside:=0
	var seam_hits:=0
	var reversed:=0
	var rejected:=0
	var rejected_reversals:=0
	var full:=OS.get_environment("FQ_FOOTWAY_FULL_AUDIT")=="1"
	var tiles:Array=d.roads.keys() if full else ["0,-1","1,-1","2,-1","1,-2","2,-2"]
	for tile in tiles:
		var coords:=str(tile).split(",")
		var origin:=Vector2(float(coords[0]),float(coords[1]))*256.0
		var h:=Space.neighborhood(d.roads,origin)
		for row:Array in d.roads[tile]:
			if not Kit.eligible_walk(row):continue
			var frames:Array=d._sample_sections(row,{},false)
			if frames.size()<2:continue
			var peers:=Space.peers(row,h)
			for i in range(1,frames.size()):
				var a:Dictionary=frames[i-1];var b:Dictionary=frames[i]
				for side:int in [-1,1]:
					var sections:Array=[]
					for t:float in [0.,1.]:
						var q:=Ribbon._section(a,b,t,side,Vector3.ZERO)
						var out:=Ribbon._out(a,b,t,side)
						var pt:=Vector2(q[0].x,q[0].z)
						var budget:=Space.budget(pt,out,peers)
						var fitted:=Space.fit(q,budget)
						sections.append(fitted)
						var new_span:=Vector2(fitted[2].x-q[0].x,fitted[2].z-q[0].z).length()
						total+=1
						if new_span>budget+.001:failed+=1
						if row[9]=="437631563" and pt.x>433.0 and pt.x<475.0:
							if side==1:
								affected+=1
								if new_span<=.201 and fitted[2].y-fitted[0].y<=.09:fixed+=1
							elif new_span>1.84:outside+=1
						if tile in ["1,-1","2,-1"] and absf(pt.x-512.)<8. and not peers.is_empty():
							var adjacent:=Space.peers(row,Space.neighborhood(d.roads,Vector2(512.,-256.) if origin.x<512 else Vector2(256.,-256.)))
							var other:=Space.budget(pt,out,adjacent)
							if not (other==budget or absf(other-budget)<.001):failed+=1
							seam_hits+=1
					var l:Array[Vector3]=sections[0];var r:Array[Vector3]=sections[1]
					var admitted:=Ribbon.accepts_section(l,r,side)
					rejected+=int(not admitted)
					var A:=Vector2(l[1].x,l[1].z);var B:=Vector2(l[2].x,l[2].z);var C:=Vector2(r[2].x,r[2].z);var D:=Vector2(r[1].x,r[1].z)
					var ci:=Ribbon._diagonal(l[1],l[2],r[2],r[1],side)
					var face_test:=maxf((C-B).cross(D-B)*side,(D-B).cross(A-B)*side) if ci==1 else maxf((B-A).cross(C-A)*side,(C-A).cross(D-A)*side)
					if face_test>.00001:
						if admitted:reversed+=1
						else:rejected_reversals+=1
					cross_test+=1
	print("FQ_FOOTWAY station bounds=",total," quad orientations=",cross_test," emitted reversals=",reversed," rejected=",rejected," rejected walk reversals=",rejected_reversals," s31Median=",affected," slim=",fixed," exterior=",outside," tileHaloChecks=",seam_hits)
	check("all identified S-31 median stations become low curb only; the opposite pedestrian sidewalk remains intact",affected>=6 and fixed==affected and outside>=6)
	check("multiple real adjoining tile positions use identical budgets without loaded neighbors",seam_hits>=2)
	check("no reversed faces among accepted street strips",reversed==0 and (not full or rejected_reversals>0))
	var start:Array[Vector3]=[Vector3(0,0,0),Vector3(0,.145,.38),Vector3(0,.157,1.85)]
	var bend:Array[Vector3]=[Vector3(4,0,1),Vector3(3.9,.145,1.38),Vector3(3.6,.157,2.85)]
	var waist:Array[Vector3]=[Vector3(4,0,0),Vector3(4,.145,.38),Vector3(4,.157,-.50)]
	check("an ordinary curved sidewalk stays connected",Ribbon.accepts_section(start,bend,1))
	check("a strip with the backside flipped across the curb is rejected",not Ribbon.accepts_section(start,waist,1))
	check("concave near-curb polygon uses the alternate diagonal without moving its edge",
		Ribbon._diagonal(Vector3.ZERO,Vector3(0,0,2),Vector3(2,0,2),Vector3(.1,0,1),1)==1)
	check("self-intersecting strip is not admitted by either diagonal",
		Ribbon._diagonal(Vector3.ZERO,Vector3(0,0,2),Vector3(2,0,0),Vector3(2,0,2),1)<0)
	check("short approach reaches full width at the next seam without moving setback",
		Ribbon._taper(8.,8.,7.35,0.)==1. and Ribbon._taper(7.35,8.,7.35,0.)==0.)
	check("mirrored approach gets identical seam width and keeps its protected mouth",
		Ribbon._taper(0.,8.,0.,7.35)==1. and Ribbon._taper(.65,8.,0.,7.35)<.0001)
	# A same-direction one-way pair, a crossing at a different grade and a
	# right-angle intersection must not masquerade as a facing median.
	var road:Array=[0,0,100,0,0,0,4.2,"local","FT","fixture"]
	var parallel:Array=[0,11,100,11,0,0,4.2,"unnamed","TF","other"]
	var same:=parallel.duplicate();same[8]="FT"
	var bridge:=parallel.duplicate();bridge[4]=1.;bridge[5]=1.
	var orth:Array=[50,0,50,100,0,0,4.2,"orth","TF","other2"]
	var data:Dictionary={"0,0":[road,parallel,same,bridge,orth]}
	var near:=Space.peers(road,Space.neighborhood(data,Vector2.ZERO))
	check("the peer classifier retains only the opposed at-grade parallel row",near.size()==1)
	check("room is reserved only on the median side",Space.budget(Vector2(50,-4.2),Vector2(0,-8.4),near)==INF)
	var tight_road:Array=[0,6,100,6,0,0,4.2,"tight","TF","other3"]
	var no_room:=Space.peers(road,[tight_road])
	check("overlapping carriageways cannot grow a sliver of raised walk into the other lane",
		Space.budget(Vector2(50,4.2),Vector2(0,8.4),no_room)==0)
	get_tree().quit(1 if failed else 0)
