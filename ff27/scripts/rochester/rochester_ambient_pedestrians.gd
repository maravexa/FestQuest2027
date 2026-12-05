## Ambient street walk and crossing controller. Reuses the baked sidewalk
## centre lines, surveyed/inferred zebra extents and existing signal clock.
extends Node3D

const WALK_MPS := 1.30
const WALK_RANGE := 105.0
const CROSS_RANGE := 145.0
const CAP := 18
const PALETTES := [Color("#647495"),Color("#bd794c"),Color("#49786f"),Color("#a66e8e"),Color("#77726a")]
const SKINS := [Color("#b58262"),Color("#6e4934"),Color("#d4aa91"),Color("#9b6149")]

var _network: Node
var _actors: Dictionary = {}
var _tiles: Dictionary = {}
var _seconds := 0.0
var _scan_left := 0.0
var _look: Dictionary = {}
var _skin := SphereMesh.new()
var _torso := CapsuleMesh.new()
var _limb := BoxMesh.new()


func configure(network: Node) -> void:
	_network = network
	_skin.radius=0.104
	_skin.height=0.23
	_skin.radial_segments=8
	_skin.rings=3
	_torso.radius=0.186
	_torso.height=0.62
	_torso.radial_segments=8
	_torso.rings=3
	_limb.size=Vector3(0.11,0.47,0.13)


func register_walks(tile: Node3D, paths: Array) -> void:
	if not paths.is_empty():
		_tiles[tile.name]={"root":weakref(tile),"paths":paths}


func occupied(county_id: String, source_id: StringName) -> bool:
	var key := "%s:%s" % [county_id,source_id]
	var a: Dictionary=_actors.get(key,{})
	return bool(a.get("crossing_now",false))


func tick(dt: float, eye: Vector3) -> void:
	_seconds+=dt
	_scan_left-=dt
	if _scan_left<=0.0:
		_scan_left=0.38
		_scan(eye)
	for key: String in _actors:
		var a: Dictionary = _actors[key]
		var p: Vector3
		var heading: Vector3
		var walking := true
		if a.has("site"):
			var path: Dictionary=a.path
			var x: Vector3=path.a if not a.reverse else path.b
			var y: Vector3=path.b if not a.reverse else path.a
			var direction: Vector3=(y-x).normalized()
			var phase: Dictionary=_network.pedestrian_at(a.site,StringName(path.source_id))
			var old: float=a.distance
			# Only a waiting walker may consult WALK; an already-committed
			# walker keeps clearing even if the visible signal is removed.
			if old<0.0:
				a.distance=minf(0.0,old+WALK_MPS*dt)
			elif old>0.0 or phase.get("may_enter",false):
				a.distance=old+WALK_MPS*dt
			walking=not is_equal_approx(old,float(a.distance))
			p=x+direction*float(a.distance)
			heading=direction
			a.crossing_now=float(a.distance)>0.0 and float(a.distance)<float(path.distance_m)
			if float(a.distance)>=float(path.distance_m)+1.0:
				a.distance=-1.0
				a.reverse=not bool(a.reverse)
		else:
			var pts: PackedVector3Array=a.path
			var length: float=a.length
			var d:=fposmod(_seconds*WALK_MPS+float(a.offset),length*2.0)
			var backward:=d>length
			d=length*2.0-d if backward else d
			var i:=1
			var distances: PackedFloat32Array=a.distances
			while i<pts.size()-1 and distances[i]<d:
				i+=1
			p=pts[i-1].lerp(pts[i],clampf(inverse_lerp(distances[i-1],distances[i],d),0,1))
			heading=(pts[i]-pts[i-1])*(-1.0 if backward else 1.0)
		heading.y=0
		var actor: Node3D=a.node
		actor.position=p+Vector3.UP*0.02
		if heading.length_squared()>0.0001:
			actor.rotation.y=atan2(-heading.x,-heading.z)
		var swing:=sin(_seconds*10.0+float(a.offset))*0.54 if walking else 0.0
		var parts:Array=a.limbs
		for i in 4:
			parts[i].rotation.x=swing*(1.0 if i in [0,3] else -1.0)


func _scan(eye: Vector3) -> void:
	var options: Array[Dictionary]=[]
	if is_instance_valid(_network):
		for site: String in _network.loaded:
			var row: Dictionary=_network.sites.get(site,{})
			if row.is_empty() or eye.distance_to(row.center)>CROSS_RANGE:
				continue
			for path: Dictionary in row.plan.crossings:
				var key := "%s:%s" % [site,path.source_id]
				var distance := eye.distance_to((path.a+path.b)*0.5)
				options.append({"key":key,"distance":distance*0.55,"site":site,"path":path})
	for tile: StringName in _tiles.keys():
		var ref: Node3D=_tiles[tile].root.get_ref() as Node3D
		if not is_instance_valid(ref):
			_tiles.erase(tile)
			continue
		if not ref.is_inside_tree() or ref.global_position.distance_to(eye)>WALK_RANGE+370.0:
			continue
		var paths: Array=_tiles[tile].paths
		for i in paths.size():
			var pts: PackedVector3Array=paths[i]
			var distance:=eye.distance_to(pts[pts.size() >> 1])
			if distance<WALK_RANGE:
				options.append({"key":"%s/%s"%[tile,i],"distance":distance,"path":pts})
	options.sort_custom(func(a: Dictionary,b: Dictionary)->bool: return a.distance<b.distance if a.distance!=b.distance else a.key<b.key)
	var keep: Dictionary={}
	# Don't remove someone standing in moving traffic when the camera crosses an LOD boundary.
	for key:String in _actors:
		var a: Dictionary=_actors[key]
		if bool(a.get("crossing_now",false)):
			keep[key]=true
	for o: Dictionary in options:
		if keep.size()>=CAP:
			break
		keep[o.key]=true
		if not _actors.has(o.key):
			_spawn(o)
	for key:String in _actors.keys():
		if not keep.has(key):
			_actors[key].node.queue_free()
			_actors.erase(key)


func _spawn(option: Dictionary) -> void:
	var key: String=option.key
	var n:=absi(key.hash())
	var root:=Node3D.new()
	root.name="AmbientPedestrian"
	add_child(root)
	var cloth:=_mat(PALETTES[n%PALETTES.size()])
	var skin:=_mat(SKINS[floori(float(n)/11.0)%SKINS.size()])
	var trousers:=_mat(Color("#394650").lightened(0.025*float(n%5)))
	_part(root,_torso,cloth,Vector3(0,1.26,0))
	_part(root,_skin,skin,Vector3(0,1.68,0))
	var limbs: Array[Node3D]=[]
	for side in [-1,1]:
		for is_arm: bool in [false,true]:
			var pivot:=Node3D.new()
			root.add_child(pivot)
			pivot.position=Vector3(float(side)*(0.232 if is_arm else 0.092),1.48 if is_arm else 0.94,0)
			var mesh:=_part(pivot,_limb,cloth if is_arm else trousers,Vector3(0,-0.235 if is_arm else -0.47,0))
			if not is_arm:
				mesh.scale.y=1.90
			limbs.append(pivot)
	var a: Dictionary={"node":root,"path":option.path,"offset":float(n%110),"limbs":limbs}
	if option.has("site"):
		a.site=option.site
		a.reverse=n%2==1
		a.distance=-1.0
		a.crossing_now=false
	else:
		var pts: PackedVector3Array=option.path
		var distances:=PackedFloat32Array([0.0])
		for i in range(1,pts.size()):
			distances.append(distances[i-1]+pts[i-1].distance_to(pts[i]))
		a.distances=distances
		a.length=distances[-1]
	_actors[key]=a


func _mat(color: Color) -> StandardMaterial3D:
	if not _look.has(color):
		var m:=StandardMaterial3D.new()
		m.albedo_color=color
		_look[color]=m
	return _look[color]


func _part(root: Node3D, geometry: Mesh, material: Material, at: Vector3) -> MeshInstance3D:
	var part:=MeshInstance3D.new()
	part.mesh=geometry
	part.material_override=material
	part.position=at
	part.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(part)
	return part

