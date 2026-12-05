## Exact support at the upper North Street/Cumberland approach (BIN 1050060).
extends Node3D
const Loader=preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const Framing=preload("res://ff27/scripts/roads/rochester_bridge_framing.gd")
const MeshKit=preload("res://ff27/scripts/roads/rochester_bridge_frame_mesh.gd")
var failed:=false

func _ready()->void:call_deferred("_run")

func _run()->void:
	var tier:=clampi(int(OS.get_environment("FQ_CLEAR_TIER")),0,2)
	var d:=Loader.new().prepare(true,null,tier,[])
	if d.grade.pavement_envelope==null:
		push_error("The clearance pack must be loaded for a fair test")
		get_tree().quit(1)
		return
	var origin:=Vector2(768,-1280)
	var tile:="3,-5"
	var active:Dictionary={}
	var ground:=Callable(d.grade,"triangle_height")
	var sample:=func(row:Array,_cut:Dictionary)->Array:return d._sample_sections(row,{},false)
	for r:Array in d.roads[tile]:
		var measured:Array=d.vertical_alignment.repairs.surveyed_deck_bands(r)
		if not Framing.needs_sections(r) and measured.is_empty():continue
		var frames:Array=sample.call(r,{})
		if frames.size()>1:active[r]=frames
	var junctions:Array=d.junctions.by_tile[tile]
	var plan:=await Framing.plan_tile(origin,active,d.roads,sample,ground,
		d.vertical_alignment.corridor.structural_at,func(q:Vector2)->bool:return d.genesee.wet(q) or d.waterfront.open_lake(q),
		Callable(),d.vertical_alignment.repairs.surveyed_deck_bands,junctions)
	var seats:Array=plan.retaining_wings
	_check(seats.size()>25,"continuous masonry footprint fitted to the observed outside corner")
	if failed:
		get_tree().quit(1)
		return
	var lifted:=0.0
	var length:=0.0
	var under:=0.0
	for i:int in seats.size():
		var s:Array=seats[i]
		var f:Vector3=s[0];var r:Vector3=s[1]
		for p:Vector3 in [f,f.lerp(r,.5),r]:
			var g:float=ground.call(Vector2(p.x,p.z))
			under=maxf(under,float(s[2])-g)
			lifted=maxf(lifted,p.y-g)
		if i>0:length+=f.distance_to(seats[i-1][0])
	_check(length>=13.0 and length<15.0 and lifted>4.0 and under<=.001,"covers the exposed gap, with every footing below rendered ground")
	# Use the same conservative checker for a negative case: adding an
	# unknown lower route along the proposed footprint must refuse the wall.
	var index:=Framing._blockers(origin,active,d.roads)
	var p0:Vector3=seats[7][0];var p1:Vector3=seats[9][0]
	var obstruction:=[p0.x,p0.z,p1.x,p1.z,0.0,0.0,3.5,"Unknown Underpass","","guard_fixture"]
	index[Framing._cell(Vector2(p0.x,p0.z))].append([obstruction,Vector2(p0.x,p0.z),Vector2(p1.x,p1.z)])
	_check(Framing._north_bank_wing(junctions,index,sample,{},ground,Callable()).is_empty(),"uncertain separate lower road blocks the wall, even where a bearing is planned")
	var carrier:=Node3D.new()
	carrier.position=Vector3(origin.x,0,origin.y)
	add_child(carrier)
	# Mount only the new object, yet use the real shared rendering and collider.
	var wall_plan:={"retaining_wings":seats,"supports":[],"beams":[],"inventory_ids":{},"evidence":{},"denied":{}}
	MeshKit.mount(carrier,origin,wall_plan,MeshKit.material())
	await get_tree().physics_frame
	await get_tree().physics_frame
	var x:Array=seats[8]
	var front:Vector3=x[0]
	var normal:Vector3=(front-Vector3(x[1])).normalized()
	var mid:=front-Vector3.UP*.29
	var hit:=get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(mid+normal,mid-normal))
	_check(not hit.is_empty() and hit.collider.is_in_group("rochester_structure_support"),"same visual concrete wing presents a grounded collision")
	var upper_hits:=0
	for seat:Array in seats:
		var top:Vector3=Vector3(seat[0]).lerp(seat[1],.5)+Vector3.UP*.10
		var h:=get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(top+Vector3.UP,top-Vector3.UP*.075))
		if not h.is_empty():upper_hits+=1
	_check(upper_hits==0,"no new obstruction or raised riding surface on the upper junction")
	var scan:=0
	var hits:=0
	for key:String in ["3,-4","3,-5"]:
		for row:Array in d.roads[key]:
			if str(row[7])!="I-490" and not str(row[7]).begins_with("P-"):continue
			for frame:Dictionary in sample.call(row,{}):
				var c:Vector3=frame.mid
				if Vector2(c.x,c.z).distance_to(Vector2(890,-1029))>48:continue
				for side:Vector3 in [frame.left,c,frame.right]:
					var h:=get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(side+Vector3.UP*4.80,side-Vector3.UP*.025))
					scan+=1
					if not h.is_empty():hits+=1
	_check(scan>=20 and hits==0,"no supports in sampled lower lane, shoulder or ramp clearance")
	print("NORTH_RETAINING_WING tier=",tier," metres=",length," highest_gap=",lifted," road_clear_rays=",scan," hits=",hits)
	get_tree().quit(int(failed))

func _check(ok:bool,message:String)->void:
	print("PASS " if ok else "FAIL ",message)
	failed=failed or not ok
