## Ambient street walk and crossing controller. Reuses the baked sidewalk
## centre lines, surveyed/inferred zebra extents and existing signal clock.
extends Node3D

const WALK_MPS := 1.30
const WALK_RANGE := 105.0
const CROSS_RANGE := 145.0
const CAP := 18
const CharacterView = preload("res://ff27/scripts/rochester/rochester_character_view.gd")
const Hitbox = preload("res://ff27/scripts/rochester/rochester_pedestrian_hitbox.gd")
const Ragdoll = preload("res://ff27/scripts/rochester/rochester_humanoid_ragdoll.gd")
const VIEW_BUILD_PERIOD := 0.12
const RAGDOLL_CAP := 4
const KNOCKDOWN_TIME := 4.0
const DOWN_KEEP_M := 125.0

var _network: Node
var _actors: Dictionary = {}
var _tiles: Dictionary = {}
var _seconds := 0.0
var _scan_left := 0.0
var _parking: Node3D
var _templates: Dictionary = {}
var _parked: Dictionary = {}
var _view_build_left := 0.0
var _views_created := 0
var _knocked_down := 0
var _impact_count := 0


func configure(network: Node) -> void:
	_network = network
	_parking = Node3D.new()
	_parking.name = "CharacterViewPool"
	_parking.visible = false
	add_child(_parking)


func render_stats() -> Dictionary:
	var active := 0
	for actor: Dictionary in _actors.values():
		if is_instance_valid(actor.get("view")):
			active += 1
	var parked := 0
	for views: Array in _parked.values():
		parked += views.size()
	return {"active":active,"parked":parked,"templates":_templates.size(),"created":_views_created,
		"ragdolls":_knocked_down,"impacts":_impact_count}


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
	_view_build_left-=dt
	if _scan_left<=0.0:
		_scan_left=0.38
		_scan(eye)
	var closest_viewless: Dictionary = {}
	var closest_range := INF
	for key: String in _actors:
		var a: Dictionary = _actors[key]
		var p: Vector3
		var heading: Vector3
		var walking := true
		if is_instance_valid(a.get("ragdoll")):
			# Navigation cannot continue dragging the unstable rig along its old path.
			# Current path and Character Creator view survive the knockdown.
			a.down_time = float(a.down_time)+dt
			var torso: Vector3 = a.ragdoll.core_position()
			if a.has("site") and torso.is_finite():
				var path_a: Vector3 = a.path.a
				var path_b: Vector3 = a.path.b
				a.crossing_now = Geometry3D.get_closest_point_to_segment(torso,path_a,path_b).distance_to(torso) < 1.35
			if float(a.down_time) < KNOCKDOWN_TIME or float(a.health) <= 0.0:
				continue
			_release_impact(a,torso)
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
		if a.has("rejoin_at"):
			var from: Vector3 = a.rejoin_at
			var next := from.move_toward(p,maxf(WALK_MPS*dt*1.35,0.0))
			heading = next-from
			a.rejoin_at = next
			if next.distance_to(p)>0.18:
				p = next
			else:
				a.erase("rejoin_at")
		actor.position=p+Vector3.UP*0.02
		if heading.length_squared()>0.0001:
			actor.rotation.y=atan2(-heading.x,-heading.z)
		var range_sq := actor.global_position.distance_squared_to(eye)
		var view: Node3D = a.get("view")
		if is_instance_valid(view):
			view.update_gait(walking,dt,range_sq)
		elif range_sq < closest_range:
			closest_range = range_sq
			closest_viewless = a
	# Limit expensive cold visual construction independently of crossing occupancy.
	# Never hold the player loading veil for a full crowd.
	if _view_build_left <= 0.0 and not closest_viewless.is_empty():
		_view_build_left = VIEW_BUILD_PERIOD
		_mount_view(closest_viewless)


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
		var nearby_fall := false
		if is_instance_valid(a.get("ragdoll")):
			var position: Vector3 = a.ragdoll.core_position()
			if not position.is_finite():
				position = a.node.global_position
			nearby_fall = position.distance_to(eye)<DOWN_KEEP_M
		if (bool(a.get("crossing_now",false)) and not is_instance_valid(a.get("ragdoll"))) or nearby_fall:
			keep[key]=true
	for o: Dictionary in options:
		if keep.size()>=CAP:
			break
		keep[o.key]=true
		if not _actors.has(o.key):
			_spawn(o)
	for key:String in _actors.keys():
		if not keep.has(key):
			_release_impact(_actors[key],Vector3.INF)
			_park_view(_actors[key])
			_actors[key].node.queue_free()
			_actors.erase(key)


func _spawn(option: Dictionary) -> void:
	var key: String=option.key
	var n:=absi(key.hash())
	var root:=Node3D.new()
	root.name="AmbientPedestrian"
	add_child(root)
	var hitbox := Hitbox.new()
	hitbox.name = "PedestrianHitbox"
	root.add_child(hitbox)
	hitbox.impact_received.connect(_hit.bind(key))
	var a: Dictionary={"node":root,"path":option.path,"offset":float(n%110),
		"style":CharacterView.style_of(n),"view":null,"hitbox":hitbox,"health":100.0}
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


func _mount_view(actor: Dictionary) -> void:
	var style: int = actor.style
	var view: Node3D
	var available: Array = _parked.get(style,[])
	if not available.is_empty():
		view = available.pop_back()
	else:
		var template: Node3D = _templates.get(style)
		if not is_instance_valid(template):
			template = CharacterView.new()
			_parking.add_child(template)
			if not template.build_from_creator(style):
				template.queue_free()
				return # A no-avatar build should not spawn proxy primitives.
			_templates[style] = template
		# At most CAP active/idle views, plus the four shared templates. Dispose a
		# parked look only if style demand changes and the strict cap is reached.
		if _views_created >= CAP:
			for other_style: int in _parked:
				var other: Array = _parked[other_style]
				if not other.is_empty():
					var excess: Node = other.pop_back()
					excess.free()
					_views_created -= 1
					break
		if _views_created >= CAP:
			return
		view = template.duplicate(Node.DUPLICATE_SCRIPTS) as Node3D
		_parking.add_child(view)
		view.bind_copy()
		_views_created += 1
	view.reparent(actor.node,false)
	view.restart_pose(roundi(float(actor.offset)))
	actor.view = view
	actor.hitbox.set_contact_active(true)


func _hit(point: Vector3, velocity: Vector3, severity: float, key: String) -> void:
	var actor: Dictionary = _actors.get(key,{})
	if actor.is_empty() or not is_instance_valid(actor.get("view")) or is_instance_valid(actor.get("ragdoll")) \
			or _knocked_down>=RAGDOLL_CAP:
		return
	var ragdoll := Ragdoll.new()
	ragdoll.name = "PedestrianImpactReaction"
	actor.node.add_child(ragdoll)
	# Use the source velocity plus a small stylized lift; rigid limbs determine
	# the rest. Damage is RPG knockdown state, not a human injury prediction.
	var momentum := velocity.limit_length(21.0)*0.48+Vector3.UP*0.7
	if not ragdoll.begin(actor.view,point,momentum):
		ragdoll.queue_free()
		return
	actor.ragdoll = ragdoll
	actor.hitbox.set_contact_active(false)
	actor.health = maxf(0.0,float(actor.health)-clampf(5.0+(severity-Hitbox.MIN_IMPACT)*3.2,5.0,100.0))
	actor.down_time = 0.0
	_knocked_down += 1
	_impact_count += 1


func _release_impact(actor: Dictionary, torso: Vector3) -> void:
	if not is_instance_valid(actor.get("ragdoll")):
		return
	var ragdoll: Node = actor.ragdoll
	ragdoll.dispose()
	ragdoll.queue_free()
	actor.erase("ragdoll")
	actor.crossing_now = false
	_knocked_down = maxi(0,_knocked_down-1)
	if torso.is_finite():
		var hit := get_world_3d().direct_space_state.intersect_ray(
				PhysicsRayQueryParameters3D.create(torso+Vector3.UP*0.2,torso-Vector3.UP*2.0,1))
		if not hit.is_empty():
			actor.rejoin_at = hit.position
	if is_instance_valid(actor.get("view")):
		actor.view.restart_pose(roundi(float(actor.offset)))
		actor.hitbox.set_contact_active(true)


func _park_view(actor: Dictionary) -> void:
	var view: Node3D = actor.get("view")
	if not is_instance_valid(view):
		return
	view.reparent(_parking,false)
	var style: int = actor.style
	if not _parked.has(style):
		_parked[style]=[]
	_parked[style].append(view)
