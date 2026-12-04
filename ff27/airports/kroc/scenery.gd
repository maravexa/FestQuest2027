extends Node3D

const Layout := preload("res://ff27/airports/kroc/layout.gd")
const FIELD := Color("#729056")
const RUNWAY := Color("#42484a")
const TAXI := Color("#646865")
const APRON := Color("#979995")
const PAINT := Color("#ecebd7")
const YELLOW := Color("#f6be39")
var _batches := {}
var grade: RefCounted
var pavement := preload("res://ff27/airports/kroc/pavement.gd").new()
var _last_strength := -1.0
var _lamp_materials: Array[ShaderMaterial] = []
const EDGE_LIGHT := Color("#fff2b0")
const TAXI_LIGHT := Color("#367dff")
const THRESHOLD_LIGHT := Color("#42e784")
const END_LIGHT := Color("#eb3d38")



func _ready() -> void:
	# Batch static blocks and pavement marks by color. One mesh per material.
	pavement.grade = grade
	if grade == null:
		_box(Vector3(0,-0.56,0),Vector3(16000,1,16000),FIELD)
	pavement.charted_pavement()
	for route: Array in [Layout.ALPHA,Layout.BRAVO,Layout.FOXTROT,Layout.HOTEL,
			Layout.D_TO_EAST_STAND,Layout.EAST_PUSH,Layout.EAST_TO_HOLD,Layout.ENTER_28,
			Layout.EXIT_22_TO_WEST,Layout.ENTER_22,Layout.WEST_PUSH,Layout.WEST_TO_HOLD]:
		_taxiway(route)
	for strip: Array in Layout.RUNWAYS:
		_runway(strip[0],strip[1],strip[2])
	_hold_marks(Layout.taxi(Layout.ENTER_28))
	_hold_marks(Layout.taxi(Layout.ENTER_22))
	_terminal()
	pavement.finish(self)
	_flush()


func _box(point: Vector3, size: Vector3, color: Color, yaw: float = 0) -> void:
	if grade != null:
		point.y += pavement.elevation(point)
	if not _batches.has(color):
		_batches[color] = []
	_batches[color].append(Transform3D(Basis(Vector3.UP,yaw).scaled_local(size),point))


func _strip(a: Vector3, b: Vector3, width: float, height: float, color: Color, thickness := 0.04) -> void:
	if thickness < 0.1:
		pavement.strip(a,b,width,height+0.23,color)
		return
	var middle := (a+b)*0.5
	middle.y = height
	var axis := b-a
	_box(middle,Vector3(width,thickness,axis.length()+0.15),color,atan2(axis.x,axis.z))


func _taxiway(vertices: Array) -> void:
	var points := Layout.rounded(Layout.taxi(vertices)).get_baked_points()
	# Merge collinear baked samples. Overlap across bends to close pavement seams.
	var start := 0
	for i in range(1,points.size()):
		if i+1 < points.size() and points[start].direction_to(points[i]).dot(points[i].direction_to(points[i+1])) > 0.999:
			continue
		var end := points[i]
		if vertices in [Layout.ALPHA,Layout.BRAVO,Layout.FOXTROT]:
			var side := points[start].direction_to(end).cross(Vector3.UP)*11
			for j in range(0,floori(points[start].distance_to(end)/45)):
				var lamp := points[start]+points[start].direction_to(end)*(22.5+45*j)
				_box(lamp+side+Vector3.UP*0.55,Vector3(0.6,0.50,0.6),TAXI_LIGHT)
				_box(lamp-side+Vector3.UP*0.55,Vector3(0.6,0.50,0.6),TAXI_LIGHT)
		_strip(points[start],end,0.55,0.17,YELLOW)
		start = i


func _runway(first: String, second: String, width: float) -> void:
	var a := Layout.end_point(first)
	var b := Layout.end_point(second)
	_strip(a,b,width,0.21,RUNWAY)
	var direction := a.direction_to(b)
	var side := direction.cross(Vector3.UP)
	var length := a.distance_to(b)
	for i in range(1,ceili(length/60)):
		var lamp := a+direction*(length*i/ceili(length/60))
		for edge in [-1,1]:
			_box(lamp+side*(width*0.5+1.2)*float(edge)+Vector3.UP*0.68,Vector3(0.8,0.55,0.8),EDGE_LIGHT)
	for edge in [-1,1]:
		var offset: Vector3 = side*(width*0.5-1.0)*edge
		_strip(a+offset,b+offset,0.65,0.26,PAINT)
	for i in range(2, floori(length/60.0)-1):
		var along := float(i)*60
		if along < float(Layout.DISPLACED.get(first,0))+105 or length-along < float(Layout.DISPLACED.get(second,0))+105:
			continue
		_strip(a+direction*along,a+direction*(along+27),1,0.27,PAINT)
	for id in [first,second]:
		var tip := Layout.end_point(id)
		var forward := direction if id == first else -direction
		var threshold := tip + forward*float(Layout.DISPLACED.get(id,0))
		for i in range(8):
			var lateral := side*width*(float(i)/7-0.5)
			_box(threshold+forward*2+lateral+Vector3.UP*0.57,Vector3(0.9,0.28,0.9),THRESHOLD_LIGHT)
			_box(tip-forward*2+lateral+Vector3.UP*0.57,Vector3(0.9,0.28,0.9),END_LIGHT)
		if first!="07":
			for lateral in [-1,1]:
				var aim := threshold+forward*305+side*float(lateral)*width*0.27
				_strip(aim,aim+forward*42,5.8,0.27,PAINT)
		var lanes := 6 if width>40 else 4
		for j in range(-lanes,lanes+1):
			if j==0:
				continue
			var mark: Vector3 = threshold + forward*6 + side*float(j)*width/(2*lanes+2)
			_strip(mark,mark+forward*22,1.7,0.27,PAINT)
		var displaced: float = Layout.DISPLACED.get(id,0.0)
		for metres in range(20,int(displaced)-7,32):
			var head := tip+forward*metres
			_strip(head,head-forward*8-side*2.8,0.85,0.27,PAINT)
			_strip(head,head-forward*8+side*2.8,0.85,0.27,PAINT)
		var label := Label3D.new()
		label.text = id
		label.font_size = 96
		label.pixel_size = 0.21
		label.outline_size = 0
		label.modulate = PAINT
		label.double_sided = false
		var place := threshold + forward*56 + Vector3.UP*0.29
		place.y += pavement.elevation(place)+0.24
		label.transform = Transform3D(Basis(side if id==first else -side,forward,Vector3.UP),place)
		add_child(label)


func _hold_marks(entry: PackedVector3Array) -> void:
	var forward := entry[0].direction_to(entry[1])
	var side := forward.cross(Vector3.UP)
	for i in range(2):
		var center := entry[0]+forward*(float(i)*0.9)
		_strip(center-side*10.1,center+side*10.1,0.42,0.19,YELLOW)


	for row in [2,3]:
		var center := entry[0]+forward*(float(row)*0.9)
		for j in range(-5,5):
			var mark := center+side*(float(j)*2)
			_strip(mark,mark+side,0.42,0.19,YELLOW)


func _terminal() -> void:
	var wall := Color("#c1c9c7")
	var glass := Color("#56717a")
	var roof := Color("#cad2ce")
	var terminal := Layout.terminal_point(855,578)
	_box(terminal+Vector3.UP*6.5,Vector3(185,13,71),wall)
	_box(terminal+Vector3.UP*10.5,Vector3(187,5,72),glass)
	_box(terminal+Vector3.UP*13.4,Vector3(190,1.4,74),roof)
	_terminal_solid(terminal,Vector3(185,13,71),0.0)
	var sign_label := Label3D.new()
	sign_label.text = "Frederick Douglass  •  Greater Rochester International Airport"
	sign_label.font_size = 80
	sign_label.pixel_size = 0.022
	sign_label.outline_size = 3
	sign_label.position = terminal+Vector3(0,pavement.elevation(terminal)+10.2,-36.4)
	sign_label.rotation.y = PI
	add_child(sign_label)
	var canopy := Layout.terminal_point(855,525)
	_box(canopy+Vector3.UP*8.0,Vector3(190,1.4,39),roof)
	for i in range(9):
		_box(canopy+Vector3(-87+i*22,4,-17),Vector3(1.5,8,1.5),wall)
	for corners: Array in [[[779,609],[703,735]],[[932,609],[999,731]]]:
		var a := Layout.terminal_point(corners[0][0],corners[0][1])
		var b := Layout.terminal_point(corners[1][0],corners[1][1])
		_strip(a,b,21,5.0,glass,10.0)
		_strip(a,b,23,10.6,roof,1.5)
		_strip(a,b,21.4,1.9,wall,3.8)
		var axis := b-a
		_terminal_solid((a+b)*0.5,Vector3(21,10,axis.length()),atan2(axis.x,axis.z))
		for i in range(1,18):
			var pier := a+axis*float(i)/18
			_box(pier+Vector3.UP*6.2,Vector3(21.6,6.7,1.1),wall,atan2(axis.x,axis.z))
		for i in range(1,5):
			var gate := a+axis*float(i)/5
			var outward := axis.normalized().cross(Vector3.UP)
			if corners[0][0]<850:
				outward = -outward
			var end := gate+outward*26+axis.normalized()*7
			_strip(gate,end,3.8,3.9,wall,3)
			_box(end+Vector3.UP*3.8,Vector3(5,3.2,5),glass)
	# The tower and south-side hangars identify the separate GA side of 07/25.
	var tower := Layout.chart(471,754)
	_box(tower+Vector3.UP*14,Vector3(7,28,7),wall)
	_box(tower+Vector3.UP*29,Vector3(12,4,12),glass)
	_box(tower+Vector3.UP*31.3,Vector3(13,1,13),roof)
	for i in range(6):
		var hangar := Layout.chart(507+float(i)*12,701-float(i))
		_box(hangar+Vector3.UP*4,Vector3(29,8,37),wall)
		_box(hangar+Vector3.UP*8.5,Vector3(31,1,39),roof)


func _terminal_solid(center: Vector3,size: Vector3,yaw: float) -> void:
	if grade == null:
		return
	var body := StaticBody3D.new()
	body.position = center+Vector3.UP*(pavement.elevation(center)+size.y*0.5)
	body.rotation.y = yaw
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	add_child(body)


func _flush() -> void:
	var unit := BoxMesh.new()
	for color: Color in _batches:
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.roughness = 0.93
		var body := MultiMesh.new()
		body.transform_format = MultiMesh.TRANSFORM_3D
		body.mesh = unit
		body.instance_count = _batches[color].size()
		for i in range(body.instance_count):
			body.set_instance_transform(i,_batches[color][i])
		var draw := MultiMeshInstance3D.new()
		draw.multimesh = body
		draw.material_override = material
		if color in [EDGE_LIGHT,TAXI_LIGHT,THRESHOLD_LIGHT,END_LIGHT]:
			var lamp := ShaderMaterial.new()
			lamp.shader = preload("res://ff27/airports/kroc/airfield_light.gdshader")
			lamp.set_shader_parameter("lamp_color",color)
			_lamp_materials.append(lamp)
			body.mesh = QuadMesh.new()
			draw.material_override = lamp
			draw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(draw)
	_batches.clear()


func set_light_strength(strength: float) -> void:
	if absf(strength-_last_strength)<0.001:
		return
	_last_strength = strength
	for material in _lamp_materials:
		material.set_shader_parameter("night",smoothstep(0.68,2.1,strength))
