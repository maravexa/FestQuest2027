## Visual Genesee surface for the South/Broad corridor, not a new swimming
## or boat system. Bounded USGS NHDPlus HR reach 120006547 station sample,
## checked against Rochester official hydrography. Metro-wide water is separate.
extends RefCounted

const LEVEL := 147.63 # Game surface above coarse DEM interpolation at flat water.
const STATIONS := [
	Vector3(-510,122.3,200.5),Vector3(-480,133.9,211.7),Vector3(-460,141.7,217.3),
	Vector3(-440,149.4,223.0),Vector3(-420,157.2,228.8),Vector3(-405,162.7,233.2),
	Vector3(-390,168.1,238.4),Vector3(-375,173.5,243.0),Vector3(-355,181.7,249.2),
	Vector3(-320,197.1,264.9),Vector3(-295,198.6,274.4),Vector3(-270,205.6,296.0),
	Vector3(-245,211.8,314.1),Vector3(-220,209.7,327.9),Vector3(-195,203.4,338.2),
	Vector3(-188,204.5,340.1),Vector3(-170,207.6,344.9),Vector3(-145,220.1,351.6),
	Vector3(-120,237.5,358.5),Vector3(-95,252.7,365.3),Vector3(-65,268.5,367.6),
	Vector3(-45,272.8,350.2),Vector3(-35,272.2,353.6),Vector3(-20,271.1,364.2),
	Vector3(-10,269.7,364.7),Vector3(5,267.5,365.3),Vector3(20,256.2,362.8),
	Vector3(30,258.7,362.6),Vector3(55,259.5,367.8),Vector3(75,257.6,372.5),
	Vector3(90,255.2,371.5),Vector3(110,252.4,370.1),Vector3(125,250.4,369.1),
]
const COLOUR := Color(0.114,0.25,0.28,0.96)
const OFFSHORE := 0.8
const TERMINAL_FEATHER := 24.0
var _outline := PackedVector2Array()
var _bounds := Rect2()
var _shore_index: Dictionary = {}
var _surface: StandardMaterial3D


func setup(manifest: Dictionary) -> void:
	_outline.clear()
	_shore_index.clear()
	if manifest.get("id")!="south-broad-v1":
		return
	for row: Vector3 in STATIONS:
		_outline.append(Vector2(row.y+OFFSHORE,row.x))
	for i in range(STATIONS.size()-1,-1,-1):
		var row:Vector3=STATIONS[i]
		_outline.append(Vector2(row.z-OFFSHORE,row.x))
	_bounds=Rect2(_outline[0],Vector2.ZERO)
	for q in _outline:
		_bounds=_bounds.expand(q)


func contains(point:Vector2)->bool:
	return not _outline.is_empty() and _bounds.has_point(point) and Geometry2D.is_point_in_polygon(point,_outline)


func overlaps(footprint:PackedVector2Array)->bool:
	if _outline.is_empty() or footprint.size()<3:
		return false
	var b:=Rect2(footprint[0],Vector2.ZERO)
	for p in footprint:
		b=b.expand(p)
	return _bounds.intersects(b,true) and not Geometry2D.intersect_polygons(footprint,_outline).is_empty()


func mount_tile(parent:Node3D,tile:Vector2i)->void:
	if _outline.is_empty():
		return
	var origin:=Vector2(tile)*256.0
	var bound:=Rect2(origin,Vector2.ONE*256.0)
	if not bound.intersects(_bounds):
		return
	var mesh:ArrayMesh=_shore_index.get(tile)
	if mesh==null:
		mesh=_bake_tile(bound)
		if mesh==null:
			return
		_shore_index[tile]=mesh
	var view:=MeshInstance3D.new()
	view.name="RochesterPilotGenesee"
	view.mesh=mesh
	view.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	view.add_to_group("rochester_pilot_river_surface")
	parent.add_child(view)


func _bake_tile(tile:Rect2)->ArrayMesh:
	var tool:=SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var vertices:=0
	var box:=PackedVector2Array([tile.position,Vector2(tile.end.x,tile.position.y),
		tile.end,Vector2(tile.position.x,tile.end.y)])
	for i in range(1,STATIONS.size()):
		var a:Vector3=STATIONS[i-1]
		var b:Vector3=STATIONS[i]
		# Triangulate small planar sheets so the feather bands have per-
		# station colour and don't fade the entire river from one corner.
		var piece:=PackedVector2Array([Vector2(a.y+OFFSHORE,a.x),Vector2(a.z-OFFSHORE,a.x),
			Vector2(b.z-OFFSHORE,b.x),Vector2(b.y+OFFSHORE,b.x)])
		for poly in Geometry2D.intersect_polygons(piece,box):
			var indices:=Geometry2D.triangulate_polygon(poly)
			for index in indices:
				var p:Vector2=poly[index]
				var c:=COLOUR
				c.a*=smoothstep(0.0,TERMINAL_FEATHER,minf(p.y-STATIONS[0].x,STATIONS[-1].x-p.y))
				tool.set_color(c)
				tool.set_normal(Vector3.UP)
				tool.add_vertex(Vector3(p.x-tile.position.x,LEVEL,p.y-tile.position.y))
				vertices+=1
	if vertices==0:
		return null
	if _surface==null:
		_surface=WaterSurface.material().duplicate()
		_surface.shading_mode=BaseMaterial3D.SHADING_MODE_PER_PIXEL
		_surface.roughness=0.30
		_surface.metallic_specular=0.48
	tool.set_material(_surface)
	return tool.commit()
