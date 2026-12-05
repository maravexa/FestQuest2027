## Authored game WALK/clearance logic for already-valid road approaches.
## Heads are batched game-authored street furniture, not a surveyed inventory.
extends RefCounted

const Ramps := preload("res://ff27/scripts/roads/rochester_curb_ramps.gd")
const Breakaway := preload("res://ff27/scripts/roads/rochester_breakaway_props.gd")
const Face := preload("res://ff27/scripts/roads/rochester_pedestrian_signal.gdshader")
const WALK_S := 7.0
const CLEAR_SPEED := 1.0668 # Monroe County documents 3.5 ft/s; game model only.
const LAST_BUFFER_S := 1.0
const START_M := 0.80
const END_M := 3.15
const CENTER_M := (START_M+END_M)*0.5
const HEAD_OFFSET_M := 1.58
const HEAD_HEIGHT_M := 2.25
const PROVENANCE := "inferred_from_compiled_sidewalks"

var crossings: Dictionary = {}
var _faces: MultiMesh
var _face_ids: Array[String] = []
var _broken: Dictionary = {}
var _shown: PackedInt32Array
var _last_phase: Dictionary={}
var _last_time := 0.0
static var _mesh_cache: Dictionary = {}


static func stamp(draw:PackedVector3Array, arm:Dictionary, source_id:String, evidence:String=PROVENANCE) -> Dictionary:
	return Ramps.stamp_crossing(draw,arm,Vector2.ONE*CENTER_M,(END_M-START_M)*0.5,source_id,evidence)


func configure(layout:Array,approaches:Dictionary)->void:
	crossings.clear()
	_faces=null
	_face_ids.clear()
	_shown.clear()
	_last_phase={}
	_last_time=0.0
	for crossing:Dictionary in layout:
		var id:=str(crossing.get("source_id",""))
		if id.is_empty() or crossings.has(id) or not approaches.has(id):
			continue
		var a:Vector3=crossing.get("a",Vector3.INF)
		var b:Vector3=crossing.get("b",Vector3.INF)
		var distance:=Vector2(a.x-b.x,a.z-b.z).length()
		if not a.is_finite() or not b.is_finite() or distance<5.0 or distance>17.0 \
				or not crossing.has("out_a") or not crossing.has("out_b") or not crossing.has("half_depth_m"):
			continue
		var resolved:=crossing.duplicate(true)
		resolved.axis=1-int(approaches[id].axis)
		resolved.clearance_s=ceilf(distance/CLEAR_SPEED)
		resolved.distance_m=distance
		crossings[id]=resolved


func track_damage(history: Dictionary) -> void:
	_broken = history


static func _head_key(crossing_id: String,side: int) -> String:
	return "walk/%s/%d"%[crossing_id,side]


func state(id:String,phase:Dictionary,elapsed:float)->Dictionary:
	var crossing:Dictionary=crossings.get(id,{})
	if crossing.is_empty():
		return {"indication":"unknown","may_enter":false,"may_clear":false}
	var elapsed_nonnegative:=maxf(0,elapsed)
	var clear_s:float=crossing.clearance_s
	var duration:=float(phase.get("duration",0.0))
	var both_dark:=_broken.has(_head_key(id,0)) and _broken.has(_head_key(id,1))
	var permitted:bool=not both_dark and phase.get("lamp","")=="green" and int(phase.get("axis",-1))==int(crossing.axis) \
		and duration>=WALK_S+clear_s+LAST_BUFFER_S
	var indicate:="dont_walk"
	if permitted and elapsed_nonnegative<WALK_S:
		indicate="walk"
	elif permitted and elapsed_nonnegative<WALK_S+clear_s:
		indicate="clear"
	return {"indication":indicate,"may_enter":indicate=="walk","may_clear":indicate!="dont_walk",
		"seconds_to_clear":ceili(maxf(0.0,WALK_S+clear_s-elapsed_nonnegative)) if indicate=="clear" else 0,
		"provenance":crossing.provenance,"clearance_s":clear_s}


func mount(parent:Node3D,origin:Vector2,fixture_guard:Callable=Callable())->void:
	if crossings.is_empty():
		return
	_prepare_library()
	var group:=Node3D.new()
	group.name="PedestrianSignalHeads"
	parent.add_child(group)
	var heads: Array[Dictionary]=[]
	var housing:Array[Transform3D]=[]
	var displays:Array[Transform3D]=[]
	var posts:Array[Transform3D]=[]
	var shift:=Vector3(origin.x,0,origin.y)
	_face_ids.clear()
	for id:String in crossings:
		var crossing:Dictionary=crossings[id]
		for ends:Array in [[crossing.a,crossing.b,crossing.out_a,0],[crossing.b,crossing.a,crossing.out_b,1]]:
			var at:Vector3=ends[0]
			var toward:Vector3=ends[1]-at
			toward.y=0.0
			toward=toward.normalized()
			# The center station is the pedestrian entry, not a post anchor.
			# Put the pole outside the crossing's wider painted envelope.
			var away:Vector2=ends[2]
			var clearance:=float(crossing.half_depth_m)+0.25
			var base:=at-toward*HEAD_OFFSET_M+Vector3(away.x*clearance,0.13,away.y*clearance)
			if fixture_guard.is_valid():
				var safe:Vector3=fixture_guard.call(base,Vector2(-toward.x,-toward.z),0.095)
				if not safe.is_finite():
					continue
				base=safe
			var pose:=Transform3D(Basis.looking_at(toward,Vector3.UP,true),base+Vector3.UP*HEAD_HEIGHT_M-shift)
			housing.append(pose)
			displays.append(pose.translated_local(Vector3(0.0,0.0,0.081)))
			posts.append(Transform3D(Basis.IDENTITY,base+Vector3.UP*0.99-shift))
			_face_ids.append(id)
			heads.append({"source_id":id,"base":base,"face":pose.basis.z,"across":toward,"side":ends[3]})
	if heads.is_empty():
		group.queue_free()
		return
	var columns := _batch(group,_mesh_cache.post,posts,"PedestrianPosts")
	var housings := _batch(group,_mesh_cache.case,housing,"PedestrianHousings")
	var faces := _batch(group,_mesh_cache.face,displays,"PedestrianDisplays",true)
	_faces = faces.multimesh
	var hitboxes := Breakaway.new()
	hitboxes.name = "WalkPostCollisions"
	hitboxes.collision_layer = 1
	hitboxes.collision_mask = 0
	hitboxes.add_to_group("rochester_walk_signal_post")
	columns.add_child(hitboxes)
	for i in heads.size():
		var base: Vector3 = heads[i].base-shift
		var pole := CollisionShape3D.new()
		pole.shape = _mesh_cache.collider
		pole.position = base+Vector3.UP*(float(pole.shape.height)*0.5)
		hitboxes.add_child(pole)
		var mount_pose := Transform3D(Basis.IDENTITY,base)
		var fixture := hitboxes.own_fixture(pole,mount_pose,_broken,
			_head_key(_face_ids[i],int(heads[i].side)),Breakaway.SIGN,_on_head_break)
		Breakaway.register_batched(fixture,columns,i,posts[i])
		Breakaway.register_batched(fixture,housings,i,housing[i])
		Breakaway.register_batched(fixture,faces,i,displays[i],true)
	_shown.resize(_face_ids.size())
	_shown.fill(-1)
	group.set_meta("head_aims",heads)
	group.set_meta("crossings",crossings.duplicate(true))
	refresh(_last_phase,_last_time)



func _on_head_break() -> void:
	refresh(_last_phase,_last_time)


func refresh(phase:Dictionary,elapsed:float)->void:
	_last_phase=phase
	_last_time=elapsed
	if not is_instance_valid(_faces):
		return
	for i in _face_ids.size():
		var signal_state:=state(_face_ids[i],phase,elapsed)
		var indication: String=signal_state.indication
		var code:=0
		if indication=="walk":
			code=1
		elif indication=="clear" and fposmod(elapsed,1.0)>=0.5:
			code=2
		if code!=_shown[i]:
			_shown[i]=code
			_faces.set_instance_custom_data(i,Color(float(code)*0.5,0.0,0.0,1.0))


static func _prepare_library()->void:
	if not _mesh_cache.is_empty():
		return
	var slate:=StandardMaterial3D.new()
	slate.albedo_color=Color(0.10,0.11,0.10)
	slate.roughness=0.65
	var steel:=StandardMaterial3D.new()
	steel.albedo_color=Color(0.40,0.39,0.36)
	steel.metallic=0.36
	steel.roughness=0.74
	var case_mesh:=BoxMesh.new()
	case_mesh.size=Vector3(0.48,0.48,0.16)
	case_mesh.material=slate
	var post:=CylinderMesh.new()
	post.top_radius=0.064
	post.bottom_radius=0.076
	post.height=2.42
	post.radial_segments=8
	post.rings=0
	post.material=steel
	var q:=QuadMesh.new()
	q.size=Vector2(0.405,0.405)
	var face_material:=ShaderMaterial.new()
	face_material.shader=Face
	q.material=face_material
	var bounds := CylinderShape3D.new()
	bounds.radius = 0.075
	bounds.height = 2.33
	_mesh_cache={"case":case_mesh,"post":post,"face":q,"collider":bounds}


func _batch(parent:Node3D,mesh:Mesh,transforms:Array[Transform3D],label:String,use_custom:bool=false)->MultiMeshInstance3D:
	var multi:=MultiMesh.new()
	multi.transform_format=MultiMesh.TRANSFORM_3D
	multi.use_custom_data=use_custom
	multi.mesh=mesh
	multi.instance_count=transforms.size()
	for i in transforms.size():
		multi.set_instance_transform(i,transforms[i])
	var item:=MultiMeshInstance3D.new()
	item.name=label
	item.multimesh=multi
	item.visibility_range_end=165.0
	item.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(item)
	return item
