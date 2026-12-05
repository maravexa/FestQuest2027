## Main-thread view of one compiled road tile. The cooked face list is the
## only source for both render and physics. No independent reconstruction.
extends RefCounted

const Cook := preload("res://ff27/scripts/roads/world_road_cook.gd")
const MATS := {"asphalt":Color("#363940"),"junction":Color("#363940"),"dirt":Color("#685b48"),
	"gravel":Color("#888177"),"parking":Color("#454953"),"lane":Color("#e0e3df"),
	"edge":Color("#e0e3df"),"center":Color("#eebd52")}


static func create(body: Dictionary) -> Node3D:
	var root:=Node3D.new()
	root.name="AuthoredRoad_%d_%d" % [body.tile[0],body.tile[1]]
	var origin:=Vector3(body.tile[0]*Cook.TILE_M,0,body.tile[1]*Cook.TILE_M)
	root.position=origin
	var collision:=PackedVector3Array()
	var buckets: Dictionary={}
	for channel: String in Cook.CHANNELS:
		for record: Dictionary in body.get(channel,{}).values():
			var surface: String=record.surface
			var faces: PackedVector3Array=buckets.get(surface,PackedVector3Array())
			for triangle: Array in record.triangles_mm:
				for point: Array in triangle:
					var v:=Vector3(point[0],point[1],point[2])/Cook.UNIT_MM-origin
					if channel=="markings":
						v.y+=.009
					else:
						collision.append(v)
					faces.append(v)
			buckets[surface]=faces
	for surface: String in buckets:
		var mesh:=SurfaceTool.new()
		mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
		for v: Vector3 in buckets[surface]:
			mesh.set_uv(Vector2(v.x+origin.x,v.z+origin.z)*.5)
			mesh.add_vertex(v)
		mesh.generate_normals()
		mesh.index()
		var visual:=MeshInstance3D.new()
		visual.mesh=mesh.commit()
		var material:=StandardMaterial3D.new()
		material.albedo_color=MATS.get(surface,Color("#545760"))
		material.roughness=.91
		visual.material_override=material
		root.add_child(visual)
	if not collision.is_empty():
		var physics:=StaticBody3D.new()
		physics.name="AuthoredRoadCollision"
		physics.add_to_group("authored_road_surface",true)
		var shape:=ConcavePolygonShape3D.new()
		shape.set_faces(collision)
		var node:=CollisionShape3D.new()
		node.shape=shape
		physics.add_child(node)
		root.add_child(physics)
	return root
