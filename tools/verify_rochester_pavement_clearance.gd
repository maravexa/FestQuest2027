## Regression for actual lower I-490 pavement at North Street and the Gates asset gallery,
## on the exact grade grid used by graphics and physics, independent of road-center hints.
extends Node
const Data=preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const Audit=preload("res://ff27/scripts/roads/road_geometry_auditor.gd")
const Sections=preload("res://ff27/scripts/roads/rochester_road_sections.gd")
const Envelope=preload("res://ff27/scripts/rochester/rochester_pavement_envelope.gd")
var errors:=0
func _ready()->void:call_deferred("_run")
func _check(ok:bool,s:String)->void:
	print("PASS " if ok else "FAIL ",s)
	if not ok:errors+=1
func _run()->void:
	var fixture:=[{"left":Vector3(0,10,-4),"mid":Vector3(0,10.12,0),"right":Vector3(0,10,4)}]
	var faults:=Audit.inspect_terrain(fixture,"Test","1",func(p:Vector2)->float:return 10.65 if p.y>3.5 else 9.0)
	_check(faults.size()==1 and faults[0].code=="terrain_intrusion" and faults[0].position==Vector2(0,4),"DEV auditor locates edge intrusion invisible at center")
	_check(Audit.inspect_terrain(fixture,"Test","1",func(_p:Vector2)->float:return 9.8).is_empty(),"clear deck does not raise marker")
	var authored:=Envelope.new()
	authored.add_authored_face(Vector3(254,90,0),Vector3(258,90,4),Vector3(254,90,8),func(t:Vector2i)->int:return 64 if t.x<1 else 16)
	_check(authored.cap_grid(Vector2i(128,0),105.0)<90 and authored.cap_grid(Vector2i(128,8),105.0)<90,"custom road edit cuts through a mixed-density seam")
	_check(authored.cap_grid(Vector2i(250,20),110)==110,"authored edit leaves distant terrain unchanged")
	var tier:=clampi(int(OS.get_environment("FQ_CLEAR_TIER")),0,2)
	var d:=Data.new().prepare(true,null,tier,[])
	_check(d.error.is_empty() and d.grade.pavement_envelope!=null,"production cut pack loaded")
	var before:RefCounted=d.grade.independent_sampler()
	before.pavement_envelope=null
	var after:RefCounted=d.grade.independent_sampler()
	var old:=0
	var sites:=[["North Street / Inner Loop",Vector2(881,-1018),105.0],["Gates I-390 / rail",Vector2(-4415,1469),100.0],
		["Park Avenue / Oxford",Vector2(2150.62,392.96),108.0],
		["Oxford south tile edge",Vector2(2103.65,512),38.0],
		["Oxford north tile edge",Vector2(2206.60,256),38.0]]
	for site:Array in sites:
		var worst_after:=-INF;var worst_before:=-INF;var old_count:=0;var new_count:=0;var count:=0;var worst_pos:=Vector2.ZERO
		var worst_after_pos:=Vector2.ZERO
		var center:Vector2=site[1];var radius:float=site[2]
		for rows:Array in d.roads.values():
			for r:Array in rows:
				if center.distance_to(Geometry2D.get_closest_point_to_segment(center,Vector2(r[0],r[1]),Vector2(r[2],r[3])))>radius+20.0:continue
				var f:Array=d._sample_sections(r,{},false)
				for k:int in range(1,f.size()):
					var a:=Sections.for_strip(f[k-1],f[k])
					var b:=Sections.for_strip(f[k],f[k-1])
					var v:=PackedVector3Array([a.left,a.mid,b.left,a.mid,b.mid,b.left,a.mid,a.right,b.mid,a.right,b.right,b.mid])
					for j:int in range(0,v.size(),3):
						# Barycentric grid includes both shoulders, the crown, interiors and corners.
						for x:int in range(6):
							for z:int in range(6-x):
								var point:=v[j]+(v[j+1]-v[j])*x*.2+(v[j+2]-v[j])*z*.2
								var p:=Vector2(point.x,point.z)
								if p.distance_to(center)>radius:continue
								var pre:=float(before.triangle_height(p))-point.y
								var post:=float(after.triangle_height(p))-point.y
								if pre>worst_before:worst_before=pre;worst_pos=p
								if post>worst_after:worst_after=post;worst_after_pos=p
								old_count+=int(pre>.005);new_count+=int(post>.005);count+=1
		print("CLEARANCE tier=",tier," ",site[0]," samples=",count," before_intrusions=",old_count," worst_before_m=",worst_before," at=",worst_pos,
			" after_intrusions=",new_count," worst_after_m=",worst_after," at=",worst_after_pos)
		_check(count>500 and new_count==0 and worst_after<-.045,"actual final terrain below full road surface: "+str(site[0]))
		old+=old_count
	var seam_gap:=0.0
	var intervals:=0
	var candidates:=[Vector2i(13,5),Vector2i(2,-4),Vector2i(-17,5),Vector2i(0,-4),Vector2i(-1,-3),Vector2i(6,1),Vector2i(6,2),
		Vector2i(7,0),Vector2i(8,0),Vector2i(7,1),Vector2i(8,1),Vector2i(7,2),Vector2i(8,2)]
	for tile:Vector2i in candidates:
		for dir:Vector2i in [Vector2i.DOWN,Vector2i.RIGHT]:
			var neighbor:=tile+dir
			var n1:=int(after.divisions_at(tile));var n2:=int(after.divisions_at(neighbor));var n:=maxi(n1,n2)
			for i:int in range(n+1):
				var one:=_edge(after,tile,n1,float(i*n1)/n,dir,true)
				var two:=_edge(after,neighbor,n2,float(i*n2)/n,dir,false)
				seam_gap=maxf(seam_gap,absf(one-two));intervals+=1
	print("CLEARANCE_SEAMS tier=",tier," samples=",intervals," max_gap_m=",seam_gap)
	_check(intervals>100 and seam_gap<.0001,"neighboring rendered/collided terrain edges meet across varying resolutions")
	_check(old>0,"fixture actually reproduces baseline terrain intrusion")
	get_tree().quit(0 if errors==0 else 1)


func _edge(g:RefCounted,tile:Vector2i,n:int,u:float,dir:Vector2i,outer:bool)->float:
	var i:=mini(floori(u),n-1);var xx:=n if outer else 0
	if dir.x==1:return lerpf(g.sample_vertex(tile,xx,i,n),g.sample_vertex(tile,xx,i+1,n),u-i)
	return lerpf(g.sample_vertex(tile,i,xx,n),g.sample_vertex(tile,i+1,xx,n),u-i)
