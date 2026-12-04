## Decorative temperate planting on the streamed Rochester tiles only.
## No wetland, forestry, or tree-inventory survey is implied by this pass.
extends RefCounted

const TILE := 256
const LIB := "res://ff27/assets/rochester_greenery/"
const LIMIT := 36
const ARRIVAL := [
	[Vector2(-132,-260),"flowers",0.95],[Vector2(-125,-258),"oak",0.88],
	[Vector2(-113,-257),"hedge",1.15],[Vector2(-102,-258),"flowers",1.0],
	[Vector2(-72,-269),"planter",1.04],[Vector2(-58,-276),"oak",0.86],
	[Vector2(-54,-277.4),"hedge",0.85],[Vector2(-47,-279),"flowers",1.1],
	[Vector2(-68,-303),"hedge",1.05],[Vector2(-52,-311),"oak",1.0],
]
const HEIGHT_FLOOR := 86.0 # Avoid the lake shore; this is not a water mask.
# Runtime palette is narrower than the authoring library. Keep active material/
# geometry variants predictable per tile. Heights measured in world meters.
const MODELS := {
	"oak": [preload(LIB+"roc-oak.glb"),preload(LIB+"roc-oak-far.glb"),8.8,1.0,250.0],
	"pine": [preload(LIB+"roc-pine.glb"),preload(LIB+"roc-pine-far.glb"),10.4,1.1,265.0],
	"hedge": [preload(LIB+"roc-shrub-spire.glb"),preload(LIB+"plant-bushdetailed.glb"),1.15,0.9,130.0],
	"boulder": [preload(LIB+"rock-largea.glb"),null,0.62,1.2,105.0],
	"grasses": [preload(LIB+"grass-leafslarge.glb"),null,0.44,0.75,68.0],
	"flowers": [preload(LIB+"roc-shrub-leafy.glb"),preload(LIB+"flower-purplea.glb"),0.48,1.0,68.0],
	"planter": [preload(LIB+"urban-planter.glb"),null,0.64,1.0,100.0],
}
const NEAR_M := 82.0
const CELL := 128
var _meshes: Dictionary = {}


func mount_tile(root: Node3D, tile: Vector2i, roads: Dictionary, sample_height: Callable, landmarks: Array = []) -> void:
	var o := Vector2(tile)*TILE
	var candidates := _road_limits(tile,roads)
	var buildings := _occupied(root)
	for row: Array in landmarks:
		var center: Vector2 = Vector2(row[0])-o
		var radius := Vector2(row[1].x,row[1].z)*0.5 + Vector2.ONE
		var area := Rect2(center-radius,radius*2.0)
		if Rect2(Vector2.ZERO,Vector2(TILE,TILE)).grow(7.0).intersects(area):
			buildings.append(area)
	var placements := _place(tile,candidates,buildings,sample_height)
	if placements.is_empty():
		return
	var group := Node3D.new()
	group.name = "RochesterGreenery"
	group.set_meta("placements",placements)
	root.add_child(group)
	var cells := {}
	for row: Dictionary in placements:
		var p: Vector2 = row.position-o
		var key := Vector2i(floori(p.x/CELL),floori(p.y/CELL))
		var center := Vector2(key)*CELL+Vector2.ONE*CELL*0.5
		var f := Transform3D(Basis(Vector3.UP,row.yaw).scaled_local(Vector3.ONE*row.size),
				Vector3(p.x-center.x,row.y-0.035,p.y-center.y))
		var groups: Dictionary = cells.get_or_add(key,{})
		var bucket: Array = groups.get_or_add(row.kind,[])
		bucket.append(f)
	for key: Vector2i in cells:
		var sub := Node3D.new()
		var center := Vector2(key)*CELL+Vector2.ONE*CELL*0.5
		sub.name = "PlantCell_%d_%d" % [key.x,key.y]
		sub.position = Vector3(center.x,0.0,center.y)
		group.add_child(sub)
		for kind: String in cells[key]:
			var prototypes: Array = _palette(kind)
			for lod in prototypes.size():
				for part: Dictionary in prototypes[lod]:
					_mount_part(sub,cells[key][kind],part,kind,lod,prototypes.size()>1)


func _road_limits(tile: Vector2i, roads: Dictionary) -> Array:
	var nearby := []
	for x in range(-1,2):
		for z in range(-1,2):
			var id := tile+Vector2i(x,z)
			for row: Array in roads.get("%d,%d" % [id.x,id.y],[]):
				var a := Vector2(row[0],row[1])
				var b := Vector2(row[2],row[3])
				var w := float(row[6])
				nearby.append([a,b,w,Rect2(a.min(b),(b-a).abs()).grow(w+17.0)])
	return nearby


func _occupied(root: Node3D) -> Array[Rect2]:
	var boxes: Array[Rect2] = []
	for node: StaticBody3D in root.find_children("*","StaticBody3D",true,false):
		if not node.is_in_group("rochester_building_surface") and not node.is_in_group("rochester_legacy_building_surface"):
			continue
		for child: Node in node.get_children():
			if not child is CollisionShape3D or not child.shape is BoxShape3D:
				continue
			var f: Transform3D = node.transform*child.transform
			var half: Vector3 = child.shape.size*0.5
			var p := Vector2(f.origin.x,f.origin.z)
			var ext := Vector2(absf(f.basis.x.x)*half.x+absf(f.basis.z.x)*half.z,
				absf(f.basis.x.z)*half.x+absf(f.basis.z.z)*half.z)
			boxes.append(Rect2(p-ext,ext*2.0).grow(0.8))
	return boxes


func _place(tile: Vector2i, road_caps: Array, buildings: Array[Rect2], sample_height: Callable) -> Array:
	var placements := []
	var origin := Vector2(tile)*TILE
	var seed_ := RandomNumberGenerator.new()
	seed_.seed = hash(tile)^0x271249
	if tile == Vector2i(-1,-2):
		for anchor: Array in ARRIVAL:
			var p: Vector2 = anchor[0]
			var label: String = anchor[1]
			var variant: float = anchor[2]
			var distance := _clear_distance(p,road_caps)
			var margin := _footprint(label,variant)
			if distance < 3.0+margin or buildings.any(func(b:Rect2)->bool: return b.grow(margin).has_point(p-origin)):
				continue
			var y := float(sample_height.call(p))
			if is_finite(y) and y>HEIGHT_FLOOR:
				placements.append({"position":p,"kind":label,"y":y,"size":variant,"yaw":seed_.randf_range(-PI,PI),
					"clearance_m":distance,"arrival":true})
	# Per-tile jittered lattice, with lower density downtown and forest-like
	# groups in the outer blocks. Never align trees to a checkerboard.
	var urban := (origin+Vector2(128,128)).length() < 1450.0
	for iz in 7:
		for ix in 7:
			if placements.size() >= LIMIT:
				return placements
			var local := Vector2(10.0+ix*36.5,10.0+iz*36.5)+Vector2(seed_.randf_range(-4.5,4.5),seed_.randf_range(-4.5,4.5))
			var p := origin+local
			var a_roll := seed_.randf()
			var prop_roll := seed_.randf()
			var q := seed_.randf_range(0.74,1.11)
			var yaw := seed_.randf_range(-PI,PI)
			if urban and a_roll > 0.69:
				continue
			var near_road := _clear_distance(p,road_caps)
			if near_road < 3.0:
				continue # shoulders, sidewalks, painted islands and interiors
			var key := "oak"
			if prop_roll < (0.18 if urban else 0.31): key="pine"
			elif prop_roll > 0.91: key="flowers" if urban else "grasses"
			elif prop_roll > 0.83: key="boulder"
			elif prop_roll > 0.71: key="hedge"
			if urban and near_road < 10 and a_roll < 0.17:
				key = "planter"
			var footprint := _footprint(key,q)
			if placements.any(func(item:Dictionary)->bool: return p.distance_to(item.position) < maxf(3.0,footprint+1.0)):
				continue
			if near_road < 3.0+footprint:
				continue
			if buildings.any(func(box:Rect2)->bool: return box.grow(footprint).has_point(local)):
				continue
			# Reserve the walk-on spawn and both vehicle starts.
			if p.distance_to(Vector2(-109,-276)) < 20.0:
				continue
			# Drop steep banks/terrain edges. Sample the same triangle surface as
			# the actual camera/play surface, not the coarse GIS elevation grid.
			var y := float(sample_height.call(p))
			var span := 2.5 if key in ["oak","pine"] else 0.75
			if not is_finite(y) or y < HEIGHT_FLOOR:
				continue
			if absf(float(sample_height.call(p+Vector2.RIGHT*span))-y)>span*0.58 or 					absf(float(sample_height.call(p+Vector2.DOWN*span))-y)>span*0.58:
				continue
			placements.append({"position":p,"kind":key,"y":y,"size":q,"yaw":yaw,"clearance_m":near_road})
	return placements


func _clear_distance(p:Vector2,road_caps:Array)->float:
	var nearest:=INF
	for seg: Array in road_caps:
		if seg[3].has_point(p):
			nearest=minf(nearest,p.distance_to(Geometry2D.get_closest_point_to_segment(p,seg[0],seg[1]))-float(seg[2]))
	return nearest


func _footprint(kind:String,scale_:float)->float:
	return 4.5*scale_ if kind in ["oak","pine"] else float(MODELS[kind][3])*scale_


func _palette(k: String) -> Array:
	if _meshes.has(k):
		return _meshes[k]
	var lods := []
	var spec: Array = MODELS[k]
	for j in 2:
		if spec[j] == null:
			continue
		var res: PackedScene = spec[j]
		var scene := res.instantiate() as Node3D
		var parts := []
		_collect(scene,Transform3D.IDENTITY,parts)
		scene.free()
		if parts.is_empty():
			continue
		var bounds: AABB = parts[0].pose*parts[0].mesh.get_aabb()
		for row: Dictionary in parts:
			bounds = bounds.merge(row.pose*row.mesh.get_aabb())
		var factor: float = float(spec[2])/maxf(bounds.size.y,0.01)
		var ground := Vector3(bounds.get_center().x,bounds.position.y,bounds.get_center().z)
		for row: Dictionary in parts:
			row.pose = Transform3D(Basis.from_scale(Vector3.ONE*factor),-ground*factor)*row.pose
		lods.append(parts)
	_meshes[k]=lods
	return lods


func _collect(node: Node3D, inherited: Transform3D, parts: Array) -> void:
	var f := inherited*node.transform
	if node is MeshInstance3D and node.mesh != null:
		parts.append({"mesh":node.mesh,"pose":f})
	for child: Node in node.get_children():
		if child is Node3D:
			_collect(child,f,parts)


func _mount_part(parent: Node3D, forms: Array, part: Dictionary, kind: String,lod: int, has_lod: bool) -> void:
	var mm := MultiMesh.new()
	mm.transform_format=MultiMesh.TRANSFORM_3D
	mm.mesh=part.mesh
	mm.instance_count=forms.size()
	for i in forms.size():
		mm.set_instance_transform(i,forms[i]*part.pose)
	var inst := MultiMeshInstance3D.new()
	inst.name=kind+("_Close" if lod == 0 else "_Distance")
	inst.multimesh=mm
	inst.visibility_range_end = NEAR_M if has_lod and lod==0 else MODELS[kind][4]
	if lod>0:
		inst.visibility_range_begin=NEAR_M
	inst.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(inst,true)
