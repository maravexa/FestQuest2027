## Decorative temperate planting on the streamed Rochester tiles only.
## No wetland, forestry, or tree-inventory survey is implied by this pass.
extends RefCounted

const TILE := 256
const OXFORD_PLANTING := preload("res://ff27/scripts/rochester/rochester_oxford_planting.gd")
const LIB := "res://ff27/assets/rochester_greenery/"
const PARK_DETAIL := Rect2(1952,282,432,342)
const TREE_GEOMETRY := {"oak":[LIB+"roc-oak.glb",LIB+"roc-oak-far.glb"],
	"pine":[LIB+"roc-pine.glb",LIB+"roc-pine-far.glb"]}
const HIGH_CAP := 4
const MID_CAP := 5
const NEAR_STAT_LIMIT := [7000,1000]
const HIGH_RANGE := Vector2(38.0,48.0)
const MID_RANGE := Vector2(72.0,82.0)
const DETAIL_STEP := 0.12
const LIMIT := 36
const ARRIVAL := [
	[Vector2(-132,-260),"flowers",0.95],[Vector2(-125,-258),"oak",0.88],
	[Vector2(-113,-257),"hedge",1.15],[Vector2(-102,-258),"flowers",1.0],
	[Vector2(-72,-269),"hedge",1.04],[Vector2(-58,-276),"oak",0.86],
	[Vector2(-54,-277.4),"hedge",0.85],[Vector2(-47,-279),"flowers",1.1],
	[Vector2(-68,-303),"hedge",1.05],[Vector2(-52,-311),"oak",1.0],
	[Vector2(-129,-249),"redmaple",1.0],[Vector2(-119,-252),"shrub_01",1.05],
	[Vector2(-142,-253),"birch",0.86],[Vector2(-63,-279),"shrub_02",0.8],
]
const HEIGHT_FLOOR := 86.0 # Avoid the lake shore; this is not a water mask.
# Runtime palette is narrower than the authoring library. Keep active material/
# geometry variants predictable per tile. Heights measured in world meters.
const MODELS := {
	"hedge": [preload(LIB+"roc-shrub-spire.glb"),1.14,0.9,66.0],
	"flowers": [preload(LIB+"roc-shrub-leafy.glb"),0.64,1.0,60.0],
}
# Directional cards share a single draw. Heights and widths are in world
# metres; shrub cards join that batch rather than adding material passes.
const TREES := {
	"oak":Vector2(11.1,8.8),"pine":Vector2(7.7,10.4),"maple":Vector2(10.7,10.1),
	"birch":Vector2(10.5,13.1),"spruce":Vector2(11.3,14.2),"scots":Vector2(12.0,14.1),
	"redmaple":Vector2(10.4,4.56),
}
const SHRUB_CARDS := {"shrub_01":Vector2(2.24,0.55),"shrub_02":Vector2(3.65,1.38)}
# First two carry the original 384-pixel azimuths. The rest index eight
# views per style in the shared 192-pixel atlas. Preserve manifest order.
const CARD_STYLES := ["oak","pine","maple","birch","spruce","scots","redmaple","shrub_01","shrub_02"]
const TREE_SHADER := preload("res://ff27/shaders/rochester_foliage_impostor.gdshader")
const OAK_TEXTURE := preload(LIB+"roc-oak-atlas.webp")
const PINE_TEXTURE := preload(LIB+"roc-pine-atlas.webp")
const SPECIES_TEXTURE := preload(LIB+"roc-species-atlas.webp")
const CELL := 128
const PROP_LIMIT := 9
const CLEARANCE_CELL := 64.0
var _meshes: Dictionary = {}
var _tree_mesh: QuadMesh
var _detail_root:Node3D
var _near_batches:Dictionary={}
var _tree_requests:Array[Dictionary]=[]
var _tree_requests_started:=false
var _selected:Dictionary={}
var _next_tick:=0.0
var _detail_triangles:=[0,0]
# These light-canopy prototypes failed the matched art review. Only the
# private comparison fixture opts in; the detailed atlas stays live in play.
var _compare_unapproved_canopies:=false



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
	var trees := []
	for row: Dictionary in placements:
		var local: Vector2 = row.position-o
		if TREES.has(row.kind) or SHRUB_CARDS.has(row.kind):
			trees.append([local,row])
			continue
		var key := Vector2i(floori(local.x/CELL),floori(local.y/CELL))
		var center := Vector2(key)*CELL+Vector2.ONE*CELL*0.5
		var f := Transform3D(Basis(Vector3.UP,row.yaw).scaled_local(Vector3.ONE*row.size),
				Vector3(local.x-center.x,row.y-0.035,local.y-center.y))
		var groups: Dictionary = cells.get_or_add(key,{})
		var bucket: Array = groups.get_or_add(row.kind,[])
		bucket.append(f)
	if not trees.is_empty():
		_mount_trees(group,trees,tile)
	for key: Vector2i in cells:
		var sub := Node3D.new()
		var center := Vector2(key)*CELL+Vector2.ONE*CELL*0.5
		sub.name = "PlantCell_%d_%d" % [key.x,key.y]
		sub.position = Vector3(center.x,0.0,center.y)
		group.add_child(sub)
		for kind: String in cells[key]:
			for part: Dictionary in _palette(kind):
				_mount_part(sub,cells[key][kind],part,kind)


func _mount_trees(parent: Node3D, trees: Array,tile:Vector2i) -> void:
	if _tree_mesh == null:
		_tree_mesh = QuadMesh.new()
		_tree_mesh.size = Vector2.ONE
		_tree_mesh.center_offset.y = 0.47 # transparent ground margin from bake
		var material := ShaderMaterial.new()
		material.shader=TREE_SHADER
		material.set_shader_parameter("oak",OAK_TEXTURE)
		material.set_shader_parameter("conifer",PINE_TEXTURE)
		material.set_shader_parameter("species",SPECIES_TEXTURE)
		_tree_mesh.material=material
	var mm := MultiMesh.new()
	mm.transform_format=MultiMesh.TRANSFORM_3D
	mm.use_custom_data=true
	mm.mesh=_tree_mesh
	mm.instance_count=trees.size()
	var extent := AABB()
	var candidates:Array=[]
	for i in trees.size():
		var local: Vector2 = trees[i][0]
		var entry: Dictionary = trees[i][1]
		var shape: Vector2 = TREES.get(entry.kind,SHRUB_CARDS.get(entry.kind,Vector2.ONE))*entry.size
		var pos := Vector3(local.x,entry.y-0.02,local.y)
		var pose := Transform3D(Basis.from_scale(Vector3(shape.x,shape.y,1.0)),pos)
		mm.set_instance_transform(i,pose)
		var shader_data:=Color(float(CARD_STYLES.find(entry.kind))/8.0,
			fposmod(entry.yaw/TAU,1.0),float(entry.get("tone",0.5)),0)
		mm.set_instance_custom_data(i,shader_data)
		if TREE_GEOMETRY.has(entry.kind) and PARK_DETAIL.has_point(entry.position):
			candidates.append({"id":"%d:%d:%d"%[tile.x,tile.y,i],"kind":entry.kind,
				"position":Vector3(entry.position.x,entry.y,entry.position.y),"scale":entry.size,"yaw":entry.yaw,
				"card":mm,"index":i,"custom":shader_data})
		var bounds := AABB(pose.origin-Vector3(shape.x*0.5,0.7,shape.x*0.5),Vector3(shape.x,shape.y+1.4,shape.x))
		extent = bounds if i==0 else extent.merge(bounds)
	mm.custom_aabb=extent
	var batch := MultiMeshInstance3D.new()
	batch.name="RochesterTreeImpostors"
	batch.multimesh=mm
	batch.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(batch)
	if not candidates.is_empty():
		parent.set_meta(&"park_near_tree_candidates",candidates)


func _road_limits(tile: Vector2i, roads: Dictionary) -> Dictionary:
	var nearby := {}
	var area:=Rect2(Vector2(tile)*TILE,Vector2(TILE,TILE))
	for x in range(-1,2):
		for z in range(-1,2):
			var id := tile+Vector2i(x,z)
			for row: Array in roads.get("%d,%d" % [id.x,id.y],[]):
				var a := Vector2(row[0],row[1])
				var b := Vector2(row[2],row[3])
				var w := float(row[6])
				var bounds := Rect2(a.min(b),(b-a).abs()).grow(w+17.0).intersection(area)
				if not bounds.has_area():
					continue
				var lo := _clearance_cell(bounds.position)
				var hi := _clearance_cell(bounds.end)
				var line := [a,b,w,bounds]
				for u in range(lo.x,hi.x+1):
					for v in range(lo.y,hi.y+1):
						var bucket: Array = nearby.get_or_add(Vector2i(u,v),[])
						bucket.append(line)
	return nearby


func _occupied(root: Node3D) -> Array[Rect2]:
	var boxes: Array[Rect2] = []
	var origin:=Vector2(root.position.x,root.position.z)
	# New hollow façades batch collision into several pieces, but placement
	# must protect the entire footprint and all validated entry strips.
	for site:Dictionary in root.get_meta(&"rochester_building_plans",[]):
		var dim:Vector3=site.size
		var theta:float=site.yaw
		var a:=absf(cos(theta))
		var b:=absf(sin(theta))
		var half:=Vector2(a*dim.x+b*dim.z,b*dim.x+a*dim.z)*0.5
		var center:Vector2=site.center-origin
		boxes.append(Rect2(center-half,half*2.0).grow(0.80))
		for entry:Dictionary in site.entries:
			var strip:PackedVector2Array=entry.strip
			if strip.is_empty():
				continue
			var bounds:=Rect2(strip[0]-origin,Vector2.ZERO)
			for point in strip:
				bounds=bounds.expand(point-origin)
			boxes.append(bounds.grow(0.45))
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


func _place(tile: Vector2i, road_caps: Dictionary, buildings: Array[Rect2], sample_height: Callable) -> Array:
	var placements := []
	var props := 0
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
			if (not TREES.has(label) and props >= PROP_LIMIT) or distance < 3.0+margin or buildings.any(func(b:Rect2)->bool: return b.grow(margin).has_point(p-origin)):
				continue
			var y := float(sample_height.call(p))
			if is_finite(y) and y>HEIGHT_FLOOR:
				placements.append({"position":p,"kind":label,"y":y,"size":variant,"yaw":seed_.randf_range(-PI,PI),
					"clearance_m":distance,"arrival":true,"tone":_tone(p)})
				props += int(not TREES.has(label))
	# Surveyed medians are the deliberate exception to the decorative canopy
	# clearance. Validate the actual trunk footprint, not airborne leaffall.
	# Reject overlap rather than sliding the record arbitrarily onto a lane.
	for anchor: Array in OXFORD_PLANTING.BY_TILE.get(tile, []):
		var p: Vector2 = anchor[0]
		var q: float = anchor[1]
		var d := _clear_distance(p, road_caps)
		if d < 0.65 or d > 6.0:
			continue
		if buildings.any(func(box: Rect2) -> bool: return box.grow(0.55).has_point(p-origin)):
			continue
		var y: float = float(sample_height.call(p))
		if not is_finite(y) or y < HEIGHT_FLOOR:
			continue
		var tone := _tone(p)
		placements.append({"position":p,"kind":"maple","y":y,"size":q,"yaw":tone*TAU,
			"clearance_m":d,"oxford_inventory":true,"tone":tone})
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
			var key := _tree_kind(prop_roll,urban,a_roll)
			if props < PROP_LIMIT and prop_roll > 0.74:
				if prop_roll>0.948:
					key="flowers"
				elif prop_roll>0.876:
					key="shrub_01"
				elif prop_roll>0.808:
					key="shrub_02"
				else:
					key="hedge"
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
			var span := 2.5 if TREES.has(key) else 0.75
			if not is_finite(y) or y < HEIGHT_FLOOR:
				continue
			if absf(float(sample_height.call(p+Vector2.RIGHT*span))-y)>span*0.58 or 					absf(float(sample_height.call(p+Vector2.DOWN*span))-y)>span*0.58:
				continue
			placements.append({"position":p,"kind":key,"y":y,"size":q,"yaw":yaw,"clearance_m":near_road,"tone":_tone(p)})
			props += int(not TREES.has(key))
	return placements


func _clearance_cell(point: Vector2) -> Vector2i:
	return Vector2i(floori(point.x/CLEARANCE_CELL),floori(point.y/CLEARANCE_CELL))


func _clear_distance(p:Vector2,road_caps:Dictionary)->float:
	var nearest:=INF
	for seg: Array in road_caps.get(_clearance_cell(p),[]):
		if seg[3].has_point(p):
			nearest=minf(nearest,p.distance_to(Geometry2D.get_closest_point_to_segment(p,seg[0],seg[1]))-float(seg[2]))
	return nearest


static func _tree_kind(roll:float,urban:bool,tint_roll:float)->String:
	var conifers := 0.16 if urban else 0.34
	if roll < conifers:
		if roll < conifers*0.36:
			return "pine"
		return "spruce" if roll<conifers*0.69 else "scots"
	if urban and tint_roll<0.07:
		return "redmaple"
	if roll<conifers+0.15:
		return "birch"
	if roll<conifers+0.32:
		return "maple"
	return "oak"


static func _tone(p:Vector2)->float:
	return float(posmod(hash(Vector2i((p*7.0).round())),1024))/1023.0


func _footprint(kind:String,scale_:float)->float:
	if TREES.has(kind):
		return minf(5.0,(TREES[kind] as Vector2).x*0.44)*scale_
	if SHRUB_CARDS.has(kind):
		return (SHRUB_CARDS[kind] as Vector2).x*0.55*scale_
	return float(MODELS[kind][2])*scale_


func _palette(k: String) -> Array:
	if _meshes.has(k):
		return _meshes[k]
	var spec: Array = MODELS[k]
	var res: PackedScene = spec[0]
	var scene := res.instantiate() as Node3D
	var parts := []
	_collect(scene,Transform3D.IDENTITY,parts)
	scene.free()
	if not parts.is_empty():
		var bounds: AABB = parts[0].pose*parts[0].mesh.get_aabb()
		for row: Dictionary in parts:
			bounds = bounds.merge(row.pose*row.mesh.get_aabb())
		var factor: float = float(spec[1])/maxf(bounds.size.y,0.01)
		var ground := Vector3(bounds.get_center().x,bounds.position.y,bounds.get_center().z)
		for row: Dictionary in parts:
			row.pose = Transform3D(Basis.from_scale(Vector3.ONE*factor),-ground*factor)*row.pose
	_meshes[k]=parts
	return parts


func _collect(node: Node3D, inherited: Transform3D, parts: Array) -> void:
	var f := inherited*node.transform
	if node is MeshInstance3D and node.mesh != null:
		parts.append({"mesh":node.mesh,"pose":f})
	for child: Node in node.get_children():
		if child is Node3D:
			_collect(child,f,parts)


func _mount_part(parent: Node3D, forms: Array, part: Dictionary, kind: String) -> void:
	var mm := MultiMesh.new()
	mm.transform_format=MultiMesh.TRANSFORM_3D
	mm.mesh=part.mesh
	mm.instance_count=forms.size()
	for i in forms.size():
		mm.set_instance_transform(i,forms[i]*part.pose)
	var inst := MultiMeshInstance3D.new()
	inst.name=kind+"_Close"
	inst.multimesh=mm
	# Actual primitive extents, rather than the parent tile center, decide
	# whether a small ground-cover colony is near enough to read.
	inst.visibility_range_end = MODELS[kind][3]
	inst.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(inst,true)


## One pooled visual population for the whole first corridor, not a Node
## per tree or per tile. The card and true mesh share position and scale.
## Selection is rate-limited and remembers the current quality near a seam.
func tick_near(delta:float,camera:Vector3,loaded:Dictionary,host:Node3D)->void:
	if not _compare_unapproved_canopies:
		return
	_next_tick-=delta
	if _next_tick>0.0:
		return
	_next_tick=DETAIL_STEP
	var at:=Vector2(camera.x,camera.z)
	# Begin decoding with ample distance ahead of the switch. Cards stay
	# active until the comparison mesh is ready, and at most one
	# prototype installs on any tick.
	if PARK_DETAIL.grow(165.0).has_point(at):
		_warm_near_pool(host)
	if not PARK_DETAIL.grow(MID_RANGE.y).has_point(at):
		if not _selected.is_empty():
			_publish_near([],[])
		return
	var z0:=floori((camera.z-MID_RANGE.y)/TILE)
	var z1:=floori((camera.z+MID_RANGE.y)/TILE)
	var x0:=floori((camera.x-MID_RANGE.y)/TILE)
	var x1:=floori((camera.x+MID_RANGE.y)/TILE)
	var choices:Array=[]
	for x in range(x0,x1+1):
		for z in range(z0,z1+1):
			var tile:Node3D=loaded.get(Vector2i(x,z))
			if not is_instance_valid(tile):
				continue
			var plants:=tile.get_node_or_null("RochesterGreenery")
			if not plants:
				continue
			for row:Dictionary in plants.get_meta(&"park_near_tree_candidates",[]):
				var distance:=camera.distance_to(row.position)
				var previous:int=int(_selected.get(row.id,{}).get("quality",-1))
				if distance<(MID_RANGE.y if previous>=0 else MID_RANGE.x):
					choices.append({"entry":row,"distance":distance,"previous":previous,
						"score":distance*(0.88 if previous>=0 else 1.0)})
	choices.sort_custom(func(a:Dictionary,b:Dictionary)->bool:
		return float(a.score)<float(b.score) if not is_equal_approx(a.score,b.score) else str(a.entry.id)<str(b.entry.id))
	var high:Array=[]
	var mid:Array=[]
	for picked:Dictionary in choices:
		if high.size()<HIGH_CAP and picked.distance<(HIGH_RANGE.y if picked.previous==0 else HIGH_RANGE.x):
			high.append(picked.entry)
		elif mid.size()<MID_CAP:
			mid.append(picked.entry)
	_publish_near(high,mid)


func _publish_near(high:Array,mid:Array)->void:
	var next:={}
	var counts:={}
	_detail_triangles=[0,0]
	for quality in 2:
		var rows:=high if quality==0 else mid
		for row:Dictionary in rows:
			var key:="%s:%d"%[row.kind,quality]
			var detail:Dictionary=_near_batches.get(key,{})
			if detail.is_empty():
				continue # Leave the proven card visible if assets are unavailable.
			var i:int=counts.get(key,0)
			counts[key]=i+1
			var pose:=Transform3D(Basis(Vector3.UP,-float(row.yaw)).scaled_local(Vector3.ONE*float(row.scale)),row.position)
			for part:Dictionary in detail.parts:
				var multi:MultiMesh=part.instance
				multi.set_instance_transform(i,pose*part.pose)
			_detail_triangles[quality]+=detail.triangles
			next[row.id]={"entry":row,"quality":quality}
	for id:String in _selected:
		var old:Dictionary=_selected[id].entry
		if not next.has(id) or next[id].entry.card!=old.card:
			_set_card(old,false)
	for id:String in next:
		var row:Dictionary=next[id].entry
		if not _selected.has(id) or _selected[id].entry.card!=row.card:
			_set_card(row,true)
	for key:String in _near_batches:
		for part:Dictionary in _near_batches[key].parts:
			part.instance.visible_instance_count=int(counts.get(key,0))
	_selected=next


func _set_card(row:Dictionary,hidden:bool)->void:
	var batch:MultiMesh=row.card
	if is_instance_valid(batch) and int(row.index)<batch.instance_count:
		var value:Color=row.custom
		value.a=1.0 if hidden else 0.0
		batch.set_instance_custom_data(row.index,value)


func _warm_near_pool(host:Node3D)->void:
	if not _tree_requests_started:
		_tree_requests_started=true
		for species:String in TREE_GEOMETRY:
			for quality in 2:
				var path:String=TREE_GEOMETRY[species][quality]
				var err:=ResourceLoader.load_threaded_request(path,"PackedScene")
				var status:=ResourceLoader.load_threaded_get_status(path)
				if err==OK or status in [ResourceLoader.THREAD_LOAD_IN_PROGRESS,ResourceLoader.THREAD_LOAD_LOADED]:
					_tree_requests.append({"path":path,"kind":species,"quality":quality})
		return
	for i in _tree_requests.size():
		var request:Dictionary=_tree_requests[i]
		var status:=ResourceLoader.load_threaded_get_status(request.path)
		if status==ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			continue
		_tree_requests.remove_at(i)
		if status==ResourceLoader.THREAD_LOAD_LOADED:
			var pack:=ResourceLoader.load_threaded_get(request.path) as PackedScene
			if pack:
				_install_tree_pack(host,request.kind,request.quality,pack)
		return


func _install_tree_pack(host:Node3D,species:String,quality:int,pack:PackedScene)->void:
	var source:=pack.instantiate() as Node3D
	var parts:Array=[]
	_collect(source,Transform3D.IDENTITY,parts)
	source.free()
	if parts.is_empty():
		return
	var bounds:AABB=parts[0].pose*parts[0].mesh.get_aabb()
	var triangles:=0
	for part:Dictionary in parts:
		var mesh:Mesh=part.mesh
		bounds=bounds.merge(part.pose*mesh.get_aabb())
		for surface in mesh.get_surface_count():
			var arrays:=mesh.surface_get_arrays(surface)
			var ids:=arrays[Mesh.ARRAY_INDEX] as PackedInt32Array
			var vertices:=arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array
			triangles+=floori((ids.size() if not ids.is_empty() else vertices.size())/3.0)
	if triangles<=0 or triangles>NEAR_STAT_LIMIT[quality]:
		return
	if not is_instance_valid(_detail_root):
		_detail_root=Node3D.new()
		_detail_root.name="RochesterParkNearTrees"
		host.add_child(_detail_root)
	var scale:float=TREES[species].y/1.04/maxf(bounds.size.y,0.01)
	var floor_center:=Vector3(bounds.get_center().x,bounds.position.y,bounds.get_center().z)
	var normalize:=Transform3D(Basis.from_scale(Vector3.ONE*scale),-floor_center*scale)
	for part:Dictionary in parts:
		var batch:=MultiMesh.new()
		batch.transform_format=MultiMesh.TRANSFORM_3D
		batch.mesh=part.mesh
		batch.instance_count=HIGH_CAP if quality==0 else MID_CAP
		batch.visible_instance_count=0
		batch.custom_aabb=AABB(Vector3(PARK_DETAIL.position.x-12,-500,PARK_DETAIL.position.y-12),
			Vector3(PARK_DETAIL.size.x+24,1500,PARK_DETAIL.size.y+24))
		var instance:=MultiMeshInstance3D.new()
		instance.name="%s_%s"%[species,"Near" if quality==0 else "Mid"]
		instance.multimesh=batch
		instance.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_detail_root.add_child(instance,true)
		part.instance=batch
		part.pose=normalize*part.pose
	_near_batches["%s:%d"%[species,quality]]={"parts":parts,"triangles":triangles}


func near_stats()->Dictionary:
	var ids:={}
	var high:=0
	var mid:=0
	for id:String in _selected:
		var entry:Dictionary=_selected[id].entry
		var quality:int=_selected[id].quality
		ids[id]={"quality":quality,"position":entry.position,"kind":entry.kind}
		high+=int(quality==0)
		mid+=int(quality==1)
	return {"selected":ids,"high":high,"mid":mid,"triangles":_detail_triangles.duplicate(),"batches":_near_batches.size()}
