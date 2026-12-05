## Immutable north extension over the original GIS grid. Its source hash is
## checked before adding new roads, so local editor documents keep their base.
extends RefCounted

const BayWaterline := preload("res://ff27/data/rochester/rochester_bay_waterline.gd")
const PACK := "res://ff27/data/rochester/rochester-waterfront.gis.gz"
const WIDTH := 1153
const ORIGINAL_NORTH := 6144.0
const NORTH := 13312.0
const WORLD_WEST := -9216.0
const LEVEL := 75.18 # visual lake datum for the 3DEP grid, not a live lake level
const MAX_BYTES := 18*1024*1024

var complete := false
var heights: PackedByteArray
var _road_heights: PackedByteArray
# NYSDOT BIN 7036000 carries the railroad over this stretch of Lake Ontario
# State Parkway. Both Parkway carriageways run on the surveyed ground below.
# Fractional road levels here identify topology, not a four-metre road ramp.
const GROUND_PASSAGES := {
	"P-947A":{"bounds":Rect2(-1965.0,-11984.0,215.0,216.0),"rows":{
		"437607409":Vector2(-1963.99,-11980.01),"437607558":Vector2(-1937.21,-11958.37),
		"441651300":Vector2(-1927.23,-11978.51),"441651298":Vector2(-1924.46,-11976.42),
	}},
	# Immediately north of Fawn Hill Road the isolated raised node would
	# make a four-metre spike on level ground with no road running below it.
	"C-132":{"bounds":Rect2(-2404.0,-11346.1,4.0,12.0),"rows":{
		"437607911":Vector2(-2402.0,-11339.29),"437607917":Vector2(-2401.98,-11334.84),
	}},
	# This ordinary road follows the west hillside. The raised topology
	# tag adds four metres in 9.32 m despite neither crossing nor deck,
	# then fades for the rest of the same legacy import edge.
	"Hoffman Road":{"bounds":Rect2(3723.0,-7979.0,135.0,196.0),"rows":{
		"437612667":Vector2(3857.44,-7787.5),"437612647":Vector2(3848.14,-7788.15),
	}},
	# City aerials show both approaches are continuous ground roads, not
	# bridges: Denise at Ripplewood and Britton at Fleming Creek / Cor Mar.
	# Keep both original links and junctions; remove only the phantom rise.
	"Denise Road":{"bounds":Rect2(-1767.5,-9968.0,106.0,13.0),"rows":{
		"437609662":Vector2(-1662.16,-9958.61),"437609660":Vector2(-1673.04,-9959.06),
	}},
	"C-101":{"bounds":Rect2(-1542.5,-9342.0,65.0,13.0),"rows":{
		"438832610":Vector2(-1477.97,-9333.02),"438832611":Vector2(-1488.83,-9333.81),
	}},
}
var _ground_passages := {}
# City pavement polygon 3342 ends at the Spencer / Cliff turnaround.
# The existing connected junction already seats the only supported first
# ~3 m of full road width. Dropping precisely this source continuation
# keeps the remaining 76 m gorge fall off the mesh, route and earthwork.
const SPENCER_GORGE_CONTINUATION := Rect2(-809.0,-1639.0,72.6,18.0)
# 3DEP/Aerial show a wooded ravine over this exact subspan. Do not
# bulldoze the ravine for a planned road, or drop the Rudman tie.
const WESTWOOD_UNBUILT_MIDDLE := Rect2(5693.00,-6503.69,102.47,58.0)
var water: Array[PackedVector2Array] = []
# Generalized blueprints laid along the official river/lake outlines (metres).
# West-pier bends align with the charted edge; pier/terminal art is illustrative.
const PORT := Vector2(725,-11507)
const PIER_WEST := [Vector2(691,-11182),Vector2(715,-11212),Vector2(936,-11506),Vector2(972,-11526),Vector2(1128,-11752)]
const PIER_EAST := [Vector2(1082,-11395),Vector2(1200,-11590),Vector2(1156,-11700)]
var places: Array = [
	[Vector2(3010,-12420),Vector3.ZERO,"Lake Ontario"],
	[Vector2(675,-11437),Vector3.ZERO,"Port of Rochester"],
	[Vector2(615,-11720),Vector3.ZERO,"Ontario Beach Park"],
	[Vector2(1008,-11594),Vector3.ZERO,"Charlotte Pier"],
	[Vector2(1190,-11506),Vector3.ZERO,"Summerville Pier"],
]
var _lake: Array[PackedVector2Array] = []
var _lake_extents: Array[Rect2] = []
var _lower_river: Array[PackedVector2Array] = []
var spot := Vector2.INF
var pier_lines: Array = [PackedVector2Array(PIER_WEST),PackedVector2Array(PIER_EAST)]


func merge(base_hash: String, roads: Dictionary) -> bool:
	if not FileAccess.file_exists(PACK):
		return false
	var blob := FileAccess.get_file_as_bytes(PACK).decompress_dynamic(MAX_BYTES,FileAccess.COMPRESSION_GZIP)
	var data: Variant = JSON.parse_string(blob.get_string_from_utf8())
	if not data is Dictionary or int(data.get("format",0))!=1 or int(data.get("epsg",0))!=26918 or data.get("base_sha256","")!=base_hash or float(data.get("north",0))!=NORTH:
		return false
	var new_heights := Marshalls.base64_to_raw(data.heights)
	var road_heights := Marshalls.base64_to_raw(data.get("road_heights",""))
	if road_heights.size()!=new_heights.size() or new_heights.size()!=WIDTH*(int(NORTH-ORIGINAL_NORTH)/16+1)*2:
		return false
	for entry: Array in data.water:
		var poly := PackedVector2Array()
		for xy: Array in entry[1]:
			poly.append(Vector2(float(xy[0]),float(xy[1])))
		if poly.size()<3:
			return false
		water.append(poly)
		if entry[0]=="Lake Ontario":
			_lake.append(poly)
			var extent := Rect2(poly[0],Vector2.ZERO)
			for point: Vector2 in poly:
				extent = extent.expand(point)
			_lake_extents.append(extent)
		elif entry[0]=="Genesee River":
			_lower_river.append(poly)
	if _lake.is_empty():
		return false
	# Disarm a local vertical interpretation when a source revision has
	# moved either passage or changed the route identities.
	var matched_ground_passages := {}
	for key: String in data.roads:
		for row: Array in data.roads[key]:
			if row.size()<10 or not GROUND_PASSAGES.has(row[7]):
				continue
			var expected:Vector2=GROUND_PASSAGES[row[7]].rows.get(str(row[9]),Vector2.INF)
			if Vector2(row[0],row[1]).distance_squared_to(expected)<0.0004:
				var hits:Dictionary=matched_ground_passages.get_or_add(row[7],{})
				hits[str(row[9])]=true
		var incoming:Array=data.roads[key]
		if key in ["-4,-7","-3,-7","-4,-11","-5,-10","22,-26"]:
			incoming=_verified_waterfront_rows(incoming)
		if not roads.has(key):
			roads[key] = incoming
		else:
			roads[key].append_array(incoming)
	heights=new_heights
	_road_heights=road_heights
	_ground_passages.clear()
	for route:String in matched_ground_passages:
		var spec:Dictionary=GROUND_PASSAGES[route]
		if matched_ground_passages[route].size()==spec.rows.size():
			_ground_passages[route]=spec.bounds
	spot=PORT
	complete=true
	return true


static func _verified_waterfront_rows(rows:Array)->Array:
	var accepted:Array=[]
	for row:Array in rows:
		if row.size()<10:
			accepted.append(row)
			continue
		var a:=Vector2(row[0],row[1])
		var b:=Vector2(row[2],row[3])
		var id:=str(row[9])
		if row[7]=="Spencer Street" and id=="800004270" 			and SPENCER_GORGE_CONTINUATION.has_point(a) and SPENCER_GORGE_CONTINUATION.has_point(b):
			continue
		if row[7]=="Westwood Drive" and id=="443591482" 			and WESTWOOD_UNBUILT_MIDDLE.has_point(a) and WESTWOOD_UNBUILT_MIDDLE.has_point(b):
			continue
		# City pavement polygon 580 covers a ~6 m full-width cap here,
		# stopping short of the mapped but not paved Brewer alignment.
		if row[7]=="West Avenue A" and id=="437624850" 			and a.distance_squared_to(Vector2(-900.87,-2786.99))<.0004 			and b.distance_squared_to(Vector2(-1023.92,-2787.33))<.0004:
			var trimmed:=row.duplicate()
			trimmed[2]=-1002.70
			trimmed[3]=-2787.27
			trimmed[6]=3.0
			accepted.append(trimmed)
			continue
		# Preserve the access stub nearer Ravine Avenue; do not extend
		# asphalt through the final vegetated hillside (City ortho).
		if row[7]=="Clarkson Street" and id=="437625354" 			and a.distance_squared_to(Vector2(-1227.44,-2536.23))<.0004 			and b.distance_squared_to(Vector2(-1235.41,-2560.0))<.0004:
			continue
		accepted.append(row)
	return accepted


## Return only the vertical input; preserve the original GIS value for
## routing, layering and junction matching.
func imported_deck_level(point:Vector2, level:float, route:String)->float:
	if _ground_passages.has(route) and Rect2(_ground_passages[route]).has_point(point):
		return 0.0
	return level


## Regularize the 16 m roadway raster longitudinally at this lower
## passage only. The original ground/terrain raster stays unchanged.
func imported_road_surface(point:Vector2,route:String)->float:
	var h:=elevation_at(point.x,point.y,true)
	if route=="Hoffman Road" and _ground_passages.has(route) 		and Rect2(3798.0,-7808.0,97.0,40.0).has_point(point):
		# Direct USGS 3DEP corridor samples remain ~85.2 m for ±24 m
		# around the false hump. Blend to the actual western hillside.
		var w:=smoothstep(3798.0,3828.0,point.x)*(1.0-smoothstep(3873.0,3895.0,point.x))
		return lerpf(h,85.2,w)
	if route!="P-947A" or not _ground_passages.has(route) or not Rect2(_ground_passages[route]).has_point(point):
		return h
	# Approximate local travel tangent from the packed lane pairs. Fade to
	# the original ground-following road outside the verified corridor.
	var along:=Vector2(0.77,0.64)*28.0
	var w:=smoothstep(-1965.0,-1939.0,point.x)*(1.0-smoothstep(-1759.0,-1750.0,point.x))
	var pooled:=(elevation_at(point.x-along.x,point.y-along.y,true)*2.0+h
		+elevation_at(point.x+along.x,point.y+along.y,true)*2.0)*0.2
	return lerpf(h,pooled,w)


func elevation_at(x: float, z: float, road_deck: bool = false) -> float:
	var samples := _road_heights if road_deck else heights
	var rows := samples.size()/(WIDTH*2)
	var gx := clampf((x-WORLD_WEST)/16.0,0.0,WIDTH-1.001)
	var gz := clampf((z+NORTH)/16.0,0.0,rows-1.0)
	var ix := floori(gx)
	var iz := mini(floori(gz),rows-2)
	var i := (iz*WIDTH+ix)*2
	var j := i+WIDTH*2
	var a := lerpf(samples.decode_s16(i),samples.decode_s16(i+2),gx-ix)
	var b := lerpf(samples.decode_s16(j),samples.decode_s16(j+2),gx-ix)
	return lerpf(a,b,gz-iz)*0.1


func open_lake(point: Vector2) -> bool:
	for i in range(_lake.size()):
		if _lake_extents[i].has_point(point) and Geometry2D.is_point_in_polygon(point,_lake[i]):
			return true
	return false


func lake_outlines() -> Array:
	return _lake


func _mount_water(parent: Node3D, outline: PackedVector2Array, material: Material) -> void:
	var points := Geometry2D.triangulate_polygon(outline)
	if points.is_empty():
		return
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(material)
	for i: int in points:
		var p: Vector2=outline[i]
		surface.set_normal(Vector3.UP)
		surface.set_color(Color(6.2/16.0,0.0,0.0,1.0))
		surface.set_uv(p*0.06)
		surface.add_vertex(Vector3(p.x,LEVEL,p.y))
	var mesh := MeshInstance3D.new()
	mesh.mesh=surface.commit()
	mesh.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh.add_to_group("rochester_open_water")
	parent.add_child(mesh)


func mount(parent: Node3D, shared_water: Material = null, replaced_river: bool = false) -> void:
	if not complete:
		return
	var root := Node3D.new()
	root.name="RochesterLakeOntario"
	parent.add_child(root)
	var mat := StandardMaterial3D.new()
	mat.albedo_color=Color(0.047,0.20,0.26)
	mat.cull_mode=BaseMaterial3D.CULL_DISABLED
	mat.roughness=0.27
	mat.metallic_specular=0.52
	var open_water:Material=shared_water if shared_water!=null else mat
	for outline: PackedVector2Array in _lake:
		_mount_water(root,outline,open_water)
	# Preserve every original physics/water query; this official Bay
	# shoreline only mounts the existing visual lake surface.
	var bay := Node3D.new()
	bay.name="RochesterIrondequoitBaySurface"
	root.add_child(bay)
	_mount_water(bay,PackedVector2Array(BayWaterline.POINTS),open_water)
	# The river's plotted connection extends farther upstream than the 3D
	# lake-level pool. Clip the visual sheet before the first upstream grade.
	var pool := PackedVector2Array([Vector2(WORLD_WEST,-NORTH),Vector2(9216,-NORTH),Vector2(9216,-8705),Vector2(WORLD_WEST,-8705)])
	if not replaced_river:
		for outline: PackedVector2Array in _lower_river:
			for piece: PackedVector2Array in Geometry2D.intersect_polygons(outline,pool):
				_mount_water(root,piece,mat)


	_mount_harbor(root)


func _mount_harbor(root: Node3D) -> void:
	var concrete := StandardMaterial3D.new()
	concrete.albedo_color=Color(0.45,0.45,0.41)
	concrete.roughness=0.92
	var roof := StandardMaterial3D.new()
	roof.albedo_color=Color(0.22,0.26,0.27)
	for j in range(pier_lines.size()):
		var line: PackedVector2Array=pier_lines[j]
		var width:=6.4 if j==0 else 4.0
		for i in range(1,line.size()):
			var a:=line[i-1]
			var b:=line[i]
			var center:=(a+b)*0.5
			var path:=b-a
			_box(root,Vector3(center.x,75.72,center.y),Vector3(width,2.7,path.length()+1.4),
				atan2(path.x,path.y),concrete,j==0,"Charlotte Pier" if j==0 else "Summerville Jetty")
	# A blockout of the terminal, separate from the road and on the west bank.
	_box(root,Vector3(786,79.8,-11478),Vector3(19,10.0,39),0.51,concrete,true,"Port Terminal")
	_box(root,Vector3(786,85.0,-11478),Vector3(20,0.65,40),0.51,roof,false,"Terminal Roof")


func _box(root:Node3D, location:Vector3, size:Vector3, bearing:float, material:Material, solid:bool, label:String) -> void:
	var view:=MeshInstance3D.new()
	view.name=label
	var cube:=BoxMesh.new()
	cube.size=size
	view.mesh=cube
	view.material_override=material
	view.position=location
	view.rotation.y=bearing
	root.add_child(view,true)
	if solid:
		var body:=StaticBody3D.new()
		var shape:=CollisionShape3D.new()
		var box:=BoxShape3D.new()
		box.size=size
		shape.shape=box
		body.add_child(shape)
		view.add_child(body)
