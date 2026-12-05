## Fixed simulated clock and simple grade-zero junction geometry. A validated per-site plan
## selects axes by source segment ID, never by mutable street label.
## Never interpreted as Rochester's actual legal signal timing.
extends Node

const Breakaway := preload("res://ff27/scripts/roads/rochester_breakaway_props.gd")
const Junction := preload("res://ff27/scripts/roads/rochester_west_main_junction.gd")
const Pedestrian := preload("res://ff27/scripts/roads/rochester_pedestrian_signals.gd")
const Markings := preload("res://ff27/scripts/roads/rochester_turn_markings.gd")
const STOP_BAR_M := Markings.WEST_MAIN_BAR_M # One source with the rendered stop-bar paint.
const PHASES := [
	{"axis":0,"lamp":"green","duration":26.0},
	{"axis":0,"lamp":"yellow","duration":3.0},
	{"axis":-1,"lamp":"red","duration":1.5},
	{"axis":1,"lamp":"green","duration":20.0},
	{"axis":1,"lamp":"yellow","duration":3.0},
	{"axis":-1,"lamp":"red","duration":1.5},
]
const CYCLE_S := 55.0
const WEST_MAIN_PLAN := {"id":Junction.ID,"center":Junction.CENTER,"visual_name":"WestMainTrafficSignals",
	"stop_bar_m":STOP_BAR_M,"phases":PHASES,
	"approach_axes":{"437631335":0,"437631424":0,"437631336":1,"437631723":1}}
const COLORS := [Color(0.84,0.023,0.015),Color(1.0,0.55,0.028),Color(0.019,0.70,0.17)]
const ACTIVE_LEVELS := [1.35,1.25,1.08]
const VIEW_M := 245.0

var approaches: Dictionary = {}
var _clock := 0.0
var _phase_plan: Array = []
var _cycle_duration := 0.0
var _layout: Dictionary = {}
var _pedestrians:=Pedestrian.new()
var _index := 0
var _elapsed_in_phase := 0.0
var _lenses: Array = []
var _broken_masts: Dictionary = {}
static var _mesh_library: Dictionary = {}


func configure(rows: Array, patch: Dictionary, deck_at: Callable, plan: Dictionary = WEST_MAIN_PLAN, prepare_lenses: bool = true) -> void:
	_invalidate()
	_broken_masts.clear()
	if not validate_plan(plan):
		return
	_layout=plan.duplicate(true)
	var cuts: Dictionary = patch.get("cuts",{})
	if cuts.size()!=_layout.approach_axes.size():
		_invalidate()
		return
	for key: Variant in cuts:
		if not key is int or key < 0 or key >= rows.size() or not rows[key] is Array or rows[key].size()<10 \
				or not cuts[key] is Dictionary:
			_invalidate()
			return
		var index:= int(key)
		var cut: Dictionary = cuts[index]
		var id := str(cut.source_id)
		if not _layout.approach_axes.has(id) or approaches.has(id):
			_invalidate()
			return
		var row: Array=rows[index]
		var end := Vector2(row[2],row[3]) if cut.from_center else Vector2(row[0],row[1])
		var port: Vector2 = cut.point
		# Divided mouths may own a very short initial source fragment. The
		# network validates direction and distance on the following pavement.
		var axis: Vector2 = cut.get("aim",port.direction_to(end))
		var remaining:float=float(cut.get("sampled_length",port.distance_to(end)))
		var right := Vector2(axis.y,-axis.x) # approaching the intersection
		var width_m: float = minf((cut.left as Vector3).distance_to(cut.right)*0.5,float(row[6]))
		var offset: float = _layout.stop_bar_m
		if not axis.is_finite() or not axis.is_normalized() or not is_finite(remaining) or remaining<offset+0.10:
			_invalidate()
			return
		var line_center := port+axis*offset
		var lane_edge := line_center+right*maxf(0.7,width_m-0.70)
		var route: String = row[7]
		approaches[id]={"id":id,"axis":int(_layout.approach_axes[id]),"direction":axis,
			"right":right,"port":port,"width":width_m,"route":route,
			"stop_from":_xyz(line_center,float(deck_at.call(line_center,0.0,route))),
			"stop_to":_xyz(lane_edge,float(deck_at.call(lane_edge,0.0,route)))}
		if cut.has("signal_stop"):
			var matched:Array=cut.signal_stop
			if matched.size()!=2 or not Vector3(matched[0]).is_finite() or not Vector3(matched[1]).is_finite():
				_invalidate()
				return
			approaches[id].stop_from=matched[0]
			approaches[id].stop_to=matched[1]
		if cut.has("receiving"):
			var receiving:Dictionary=cut.receiving
			if not Vector2(receiving.port).is_finite() or not Vector2(receiving.direction).is_normalized() \
					or not _valid_duration(receiving.width,1.0,20.0):
				_invalidate()
				return
			approaches[id].receiving=receiving
	var is_tee:=approaches.size()==3
	for item: Dictionary in approaches.values():
		var best: Dictionary={}
		var legal: Array[StringName]=[]
		var opposing_count:=0
		var lowest:=0.0
		for other: Dictionary in approaches.values():
			var dot: float=item.direction.dot(other.direction)
			if other.id==item.id:
				continue
			if other.axis==item.axis:
				opposing_count+=1
				if dot<lowest:
					lowest=dot
					best=other
					if not legal.has(&"through"):
						legal.append(&"through")
			elif is_tee:
				if absf(dot)>0.64:
					_invalidate()
					return
				var side:=&"right" if item.right.dot(other.direction)>0.0 else &"left"
				if legal.has(side):
					_invalidate()
					return
				legal.append(side)
		if (not is_tee or opposing_count>0) and lowest > -0.86:
			_invalidate()
			return
		item["opposite"]=best.get("id","")
		item["legal"]=legal if is_tee else [&"through",&"left",&"right"]
	_pedestrians.configure(_layout.get("crossings",[]),approaches)
	_pedestrians.track_damage(_broken_masts)
	_phase_plan=_layout.phases
	_cycle_duration=0.0
	for part: Dictionary in _phase_plan:
		_cycle_duration+=float(part.duration)
	_clock=0.0
	_index=0
	_elapsed_in_phase=0.0
	_refresh_pedestrians()
	if prepare_lenses:
		_prepare_materials()
		_refresh_lenses()
	set_process(true)


## Limit the initial library to a safe two-axis cycle: each opposing set
## gets one green/yellow/neutral triplet, in either order, with all-red before
## the other set can enter. Support additional phase types only with their
## own conflict/clearance model; don't accept an unchecked custom schedule.
static func validate_plan(plan: Dictionary) -> bool:
	var ids: Variant = plan.get("approach_axes")
	var phases: Variant = plan.get("phases")
	var center: Variant = plan.get("center")
	var offset: Variant = plan.get("stop_bar_m")
	var id: Variant = plan.get("id")
	if (not id is String or id.is_empty() or not center is Vector2 or not center.is_finite()
			or not _valid_duration(offset,3.3,15.0) or not ids is Dictionary or ids.size() not in [3,4]
			or not phases is Array or phases.size()!=6):
		return false
	var counts := [0,0]
	for key: Variant in ids:
		var axis: Variant = ids[key]
		if not key is String or key.is_empty() or not axis is int or axis not in [0,1]:
			return false
		counts[axis]+=1
	if counts not in [[2,2],[2,1],[1,2]]:
		return false
	var seen: Array[int] = []
	for i in [0,3]:
		var go: Variant=phases[i]
		var warn: Variant=phases[i+1]
		var clear: Variant=phases[i+2]
		if not go is Dictionary or not warn is Dictionary or not clear is Dictionary:
			return false
		var axis: Variant = go.get("axis")
		if not axis is int or axis not in [0,1] or seen.has(axis):
			return false
		if (go.get("lamp")!="green" or warn.get("lamp")!="yellow" or clear.get("lamp")!="red"
				or warn.get("axis")!=axis or clear.get("axis")!=-1):
			return false
		if (not _valid_duration(go.get("duration"),4.0,180.0)
				or not _valid_duration(warn.get("duration"),2.0,7.0)
				or not _valid_duration(clear.get("duration"),0.75,10.0)):
			return false
		seen.append(axis)
	return seen.size()==2


static func _valid_duration(value: Variant, minimum: float, maximum: float) -> bool:
	return ((value is int or value is float) and is_finite(float(value))
			and float(value)>=minimum and float(value)<=maximum)


func _invalidate() -> void:
	set_process(false)
	approaches.clear()
	_pedestrians.configure([],approaches)
	_layout={}
	_phase_plan=[]
	_cycle_duration=0.0
	_refresh_lenses()


func _process(dt: float)->void:
	advance(dt)


## Simulated game time. The persistent controller is not parented to the
## tile or driven by draw/visibility; map pause naturally stops _process.
func advance(seconds: float)->void:
	if approaches.is_empty() or not is_finite(seconds) or seconds<0:
		return
	_clock=fposmod(_clock+seconds,_cycle_duration)
	_elapsed_in_phase=_clock
	var next:=0
	while next<_phase_plan.size()-1 and _elapsed_in_phase>=float(_phase_plan[next].duration):
		_elapsed_in_phase-=float(_phase_plan[next].duration)
		next+=1
	if next!=_index:
		_index=next
		_refresh_lenses()
	_refresh_pedestrians()


func pedestrian_at(crossed_source_id:StringName)->Dictionary:
	var phase:Dictionary=_phase_plan[_index] if not _phase_plan.is_empty() and not _all_masts_dark() else {}
	return _pedestrians.state(str(crossed_source_id),phase,_elapsed_in_phase)


func _refresh_pedestrians()->void:
	var phase:Dictionary=_phase_plan[_index] if not _phase_plan.is_empty() and not _all_masts_dark() else {}
	_pedestrians.refresh(phase,_elapsed_in_phase)


func _turn_crossings(arm:Dictionary,turn:StringName)->PackedStringArray:
	var result:=PackedStringArray()
	if turn==&"through" or _pedestrians.crossings.is_empty():
		return result
	var requested:=1.0 if turn==&"right" else -1.0
	for path:Dictionary in approaches.values():
		if path.axis!=arm.axis and (arm.right as Vector2).dot(path.direction)*requested>0.35 \
				and _pedestrians.crossings.has(str(path.id)):
			result.append(str(path.id))
	return result

func track_mast_damage(history: Dictionary) -> void:
	_broken_masts = history
	_pedestrians.track_damage(history)


func _all_masts_dark() -> bool:
	if approaches.is_empty() or _broken_masts.size()<approaches.size():
		return false
	for id: String in approaches:
		if not _broken_masts.has(id):
			return false
	return true


func movement_at(approach_id: StringName, turn: StringName = &"through")->Dictionary:
	var arm: Dictionary=approaches.get(str(approach_id),{})
	if arm.is_empty() or turn not in arm.legal:
		return {"permission":"unknown","may_enter":false}
	if _all_masts_dark():
		return {"junction":_layout.id,"junction_position":_layout.center,"approach_id":approach_id,
			"lamp":"dark","kind":"dark_signal","permission":"stop","may_enter":false,"may_clear":false,
			"stop_from":arm.stop_from,"stop_to":arm.stop_to,"heading":_xyz(-arm.direction,0.0),
			"crossed_source_ids":PackedStringArray(_pedestrians.crossings.keys())}
	var phase: Dictionary=_phase_plan[_index]
	var same: bool=phase.axis==arm.axis
	var lamp: String=phase.lamp if same else "red"
	var permission: String="stop"
	var crossed_ids:=_turn_crossings(arm,turn)
	var crossing_active:=false
	for id:String in crossed_ids:
		if pedestrian_at(StringName(id)).may_clear:
			crossing_active=true
			break
	if lamp=="green":
		permission="yield" if (turn==&"left" and not str(arm.opposite).is_empty()) or crossing_active else "proceed"
	elif lamp=="yellow":
		permission="clear"
	return {"junction":_layout.id,"approach_id":approach_id,"lamp":lamp,"permission":permission,
		"may_enter":permission=="proceed", "may_clear":permission in ["proceed","yield","clear"],
		"stop_from":arm.stop_from,"stop_to":arm.stop_to,"heading":_xyz(-arm.direction,0.0),
		"crossed_source_ids":crossed_ids,"yield_for_crossing":crossing_active,"phase":_index,"phase_remaining_s":float(phase.duration)-_elapsed_in_phase}


func mount_visuals(root:Node3D,origin:Vector2,sample_ground:Callable,
		mast_clearance:Callable=Callable(),fixture_guard:Callable=Callable())->void:
	if approaches.size()<3:
		return
	var visual:=Node3D.new()
	visual.name=str(_layout.get("visual_name","RochesterSignalAssembly"))
	# Instance and range centers are near the real junction, not a distant
	# 256 m tile corner. World stop-line/aim data is unchanged.
	var local_origin: Vector2=_layout.center
	visual.position=_xyz(local_origin-origin,0.0)
	root.add_child(visual)
	_prepare_meshes()
	var frames: Dictionary={}
	var lenses:=[ [[],[],[]], [[],[],[]] ]
	var heads: Array[Dictionary]=[]
	var shafts:=Breakaway.new()
	shafts.name="TrafficSignalMasts"
	shafts.collision_layer=1
	shafts.collision_mask=0
	shafts.add_to_group("rochester_signal_pole")
	visual.add_child(shafts)
	var mast_shape:=CylinderShape3D.new()
	mast_shape.radius=0.16
	mast_shape.height=6.9
	for item: Dictionary in approaches.values():
		var other: Dictionary=item.get("receiving",approaches.get(item.opposite,{}))
		var right: Vector2=item.right
		var approach: Vector2=item.direction
		# A T's stem has no receiving road. Put its mast past the stop
		# line on the same curb, rather than inventing an opposite leg.
		var far: Vector2=(item.port+approach*0.55 if other.is_empty()
			else other.port+other.direction*2.65)
		var curb: Vector2=far+right*(float(other.get("width",item.width))+1.08)
		var foot: float=sample_ground.call(curb)
		if mast_clearance.is_valid():
			var safe:Vector3=mast_clearance.call(_xyz(curb,foot))
			curb=Vector2(safe.x,safe.z)
			foot=safe.y
		if fixture_guard.is_valid():
			var safe:Vector3=fixture_guard.call(_xyz(curb,foot),right,0.29)
			if not safe.is_finite():
				if OS.get_environment("FQ_FIXTURE_TRACE")=="1":
					print("FQ_FIXTURE_SKIP mast ",_layout.get("id")," ",curb," y ",foot," outward ",right)
				continue
			curb=Vector2(safe.x,safe.z)
			foot=safe.y
		var y := foot+6.80
		var stem:=_xyz(curb-local_origin,foot)
		var shape:=CollisionShape3D.new()
		shape.shape=mast_shape
		shape.position=stem+Vector3.UP*(mast_shape.height*0.5)
		shafts.add_child(shape)
		var mount := Transform3D(Basis.IDENTITY,stem)
		var fixture := shafts.own_fixture(shape,mount,_broken_masts,str(item.id),Breakaway.SIGNAL,_refresh_pedestrians)
		var beam_end:=_xyz(far-right*1.80-local_origin,y)
		var span_begin:=_xyz(curb-local_origin,y)
		_add_geometry(frames,"pole",Transform3D(Basis.IDENTITY,stem+Vector3.UP*3.45),fixture)
		# The concrete/steel foot stays attached to the pavement.
		_add_geometry(frames,"base",Transform3D(Basis.IDENTITY,stem+Vector3.UP*0.12))
		_add_geometry(frames,"brace",_bar(span_begin,beam_end),fixture)
		var beam := _bar(span_begin-stem,beam_end-stem)
		Breakaway.add_fall_box(fixture,Vector3(0.22,span_begin.distance_to(beam_end),0.22),
			Transform3D(beam.basis.orthonormalized(),beam.origin))
		for lateral:float in [float(item.width)*0.47,-0.75]:
			var q:=_xyz(far+right*lateral-local_origin,y-0.82)
			var b:=Basis.looking_at(_xyz(-approach,0.0))
			var pose:=Transform3D(b,q)
			_add_geometry(frames,"back",pose,fixture)
			_add_geometry(frames,"shell",pose.translated_local(Vector3(0.0,0.0,0.075)),fixture)
			_add_geometry(frames,"hanger",pose.translated_local(Vector3(0.0,0.70,0.0)),fixture)
			for i in 3:
				var at:=pose.translated_local(Vector3(0.0,0.36-i*0.36,0.18))
				_add_geometry(frames,"hood",at,fixture)
				lenses[item.axis][i].append({"form":at.translated_local(Vector3(0.0,0.0,0.028)),"fixture":fixture})
			heads.append({"id":item.id,"axis":item.axis,"out":approach,
				"face":pose.basis.z,"position":q+_xyz(local_origin,0.0),"pole":stem+_xyz(local_origin,0.0)})
	for key: String in frames:
		_batch(visual,_mesh_library[key],frames[key],key)
	for axis in 2:
		for i in 3:
			_batch(visual,_lenses[axis][i].mesh,lenses[axis][i],"Lens_%d_%d"%[axis,i])
	visual.set_meta("heads",heads)
	_pedestrians.mount(visual,local_origin,fixture_guard)


func _prepare_materials()->void:
	if not _lenses.is_empty():
		return
	for axis in 2:
		var group: Array=[]
		for i in 3:
			var material:=StandardMaterial3D.new()
			material.roughness=0.56
			material.emission_enabled=true
			material.emission=COLORS[i]
			var glass:=SphereMesh.new()
			glass.radial_segments=16
			glass.rings=5
			glass.radius=0.150
			glass.height=0.3
			glass.material=material
			group.append({"material":material,"mesh":glass})
		_lenses.append(group)
	_refresh_lenses()


func _refresh_lenses()->void:
	for axis in _lenses.size():
		var lamp: String=_phase_plan[_index].lamp if not _phase_plan.is_empty() and _phase_plan[_index].axis==axis else "red"
		for i in 3:
			var material: StandardMaterial3D=_lenses[axis][i].material
			var lit: bool=["red","yellow","green"][i]==lamp
			material.albedo_color=COLORS[i].darkened(0.33 if lit else 0.86)
			material.emission_energy_multiplier=ACTIVE_LEVELS[i] if lit else 0.0


func _prepare_meshes()->void:
	if not _mesh_library.is_empty():
		return
	var steel:=_solid(Color(0.37,0.39,0.38),0.33)
	var body:=_solid(Color(0.115,0.125,0.111))
	var shade:=_solid(Color(0.045,0.05,0.041))
	_mesh_library={
		"pole":_tube(0.10,0.20,6.90,steel),"base":_tube(0.25,0.28,0.36,steel),
		"brace":_tube(0.083,0.12,1.0,steel),"back":_box(Vector3(0.57,1.26,0.08),shade),
		"shell":_box(Vector3(0.42,1.12,0.14),body),"hanger":_box(Vector3(0.10,0.38,0.12),steel),
		"hood":_visor(shade)}


func _solid(color:Color,metal:float=0.0)->StandardMaterial3D:
	var mat:=StandardMaterial3D.new()
	mat.albedo_color=color
	mat.roughness=0.63
	mat.metallic=metal
	return mat


func _tube(top:float,bottom:float,length_m:float,mat:Material)->CylinderMesh:
	var mesh:=CylinderMesh.new()
	mesh.top_radius=top
	mesh.bottom_radius=bottom
	mesh.height=length_m
	mesh.radial_segments=14
	mesh.rings=0
	mesh.material=mat
	return mesh


func _box(size_m:Vector3,mat:Material)->BoxMesh:
	var mesh:=BoxMesh.new()
	mesh.size=size_m
	mesh.material=mat
	return mesh


func _visor(mat:Material)->ArrayMesh:
	var st:=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(mat)
	for i in 12:
		var a:=lerpf(-0.30,PI+0.30,float(i)/12.0)
		var b:=lerpf(-0.30,PI+0.30,float(i+1)/12.0)
		var p:=Vector3(cos(a)*0.175,sin(a)*0.175,-0.02)
		var q:=Vector3(cos(b)*0.175,sin(b)*0.175,-0.02)
		var f:=Vector3(0,0,0.12+sin(a)*0.22)
		var g:=Vector3(0,0,0.12+sin(b)*0.22)
		for v:Vector3 in [p,p+f,q,p+f,q+g,q,q,p+f,p,q,q+g,p+f]:
			st.set_normal(Vector3(v.x,v.y,0.0).normalized())
			st.add_vertex(v)
	return st.commit()


func _batch(parent:Node3D,mesh:Mesh,items:Array,label:String)->void:
	if items.is_empty():
		return
	var multi:=MultiMesh.new()
	multi.transform_format=MultiMesh.TRANSFORM_3D
	multi.mesh=mesh
	multi.instance_count=items.size()
	for i in items.size():
		multi.set_instance_transform(i,items[i].form)
	var batch:=MultiMeshInstance3D.new()
	batch.name=label
	batch.multimesh=multi
	batch.visibility_range_end=VIEW_M
	batch.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(batch)
	for i in items.size():
		var fixture: Dictionary = items[i].fixture
		if not fixture.is_empty():
			Breakaway.register_batched(fixture,batch,i,items[i].form,label.begins_with("Lens_"))


func _add_geometry(batches:Dictionary,key:String,form:Transform3D,fixture:Dictionary={})->void:
	var instances: Array = batches.get_or_add(key,[])
	instances.append({"form":form,"fixture":fixture})


func _bar(a:Vector3,b:Vector3)->Transform3D:
	var direction:=a.direction_to(b)
	var rotation:=Basis(Quaternion(Vector3.UP,direction))
	return Transform3D(rotation.scaled_local(Vector3(1.0,a.distance_to(b),1.0)),(a+b)*0.5)


func _xyz(p:Vector2,y:float)->Vector3:
	return Vector3(p.x,y,p.y)
