extends Node3D

const Layout := preload("res://ff27/airports/kroc/layout.gd")
const FIELD := Color("#729056")
const RUNWAY := Color("#42484a")
const TAXI := Color("#646865")
const APRON := Color("#979995")
const PAINT := Color("#ecebd7")
const YELLOW := Color("#f6be39")
var _batches := {}


func _ready() -> void:
	# Batch static blocks and pavement marks by color. One mesh per material.
	_box(Vector3(0,-0.56,0),Vector3(16000,1,16000),FIELD)
	_box(Layout.chart(582,396),Vector3(570,0.09,276),APRON)
	_box(Layout.chart(480,401),Vector3(220,0.09,238),APRON)
	for route: Array in [Layout.ALPHA,Layout.BRAVO,Layout.FOXTROT,Layout.HOTEL,
			Layout.D_TO_EAST_STAND,Layout.EAST_PUSH,Layout.EAST_TO_HOLD,Layout.ENTER_28,
			Layout.EXIT_22_TO_WEST,Layout.ENTER_22,Layout.WEST_PUSH,Layout.WEST_TO_HOLD]:
		_taxiway(route)
	for strip: Array in Layout.RUNWAYS:
		_runway(strip[0],strip[1],strip[2])
	_hold_marks(Layout.taxi(Layout.ENTER_28))
	_hold_marks(Layout.taxi(Layout.ENTER_22))
	_terminal()
	_flush()


func _box(point: Vector3, size: Vector3, color: Color, yaw: float = 0) -> void:
	if not _batches.has(color):
		_batches[color] = []
	_batches[color].append(Transform3D(Basis(Vector3.UP,yaw).scaled_local(size),point))


func _strip(a: Vector3, b: Vector3, width: float, height: float, color: Color, thickness := 0.04) -> void:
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
		_strip(points[start],end,21,0.12,TAXI)
		_strip(points[start],end,0.55,0.17,YELLOW)
		start = i


func _runway(first: String, second: String, width: float) -> void:
	var a := Layout.end_point(first)
	var b := Layout.end_point(second)
	_strip(a,b,width,0.21,RUNWAY)
	var direction := a.direction_to(b)
	var side := direction.cross(Vector3.UP)
	var length := a.distance_to(b)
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
		for j in [-4,-3,-2,-1,1,2,3,4]:
			var mark: Vector3 = threshold + forward*6 + side*float(j)*width/11.0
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
		label.transform = Transform3D(Basis(side if id==first else -side,forward,Vector3.UP),place)
		add_child(label)


func _hold_marks(entry: PackedVector3Array) -> void:
	var forward := entry[0].direction_to(entry[1])
	var side := forward.cross(Vector3.UP)
	for i in range(2):
		var center := entry[0]+forward*(float(i)*0.9)
		_strip(center-side*10.1,center+side*10.1,0.42,0.19,YELLOW)


func _terminal() -> void:
	var wall := Color("#c1c9c7")
	var glass := Color("#56717a")
	var roof := Color("#cad2ce")
	var terminal := Layout.chart(575,355)
	_box(terminal+Vector3.UP*6,Vector3(179,12,62),wall)
	_box(terminal+Vector3.UP*10,Vector3(181,4,63),glass)
	_box(terminal+Vector3.UP*13,Vector3(186,1.5,67),roof)
	for corners: Array in [[[555,363],[536,401]],[[594,363],[615,399]]]:
		var ends := Layout.taxi(corners)
		_strip(ends[0],ends[1],19,5,glass,10)
		_strip(ends[0],ends[1],22,10.5,roof,1.2)
		_strip(ends[0],ends[1],19.2,2.1,wall,4.2)
		var stem := ends[1]-ends[0]
		for i in range(1,17):
			var pier := ends[0]+stem*float(i)/17
			_box(pier+Vector3.UP*6.2,Vector3(19.3,6.5,1.1),wall,atan2(stem.x,stem.z))
	# The tower and south-side hangars identify the separate GA side of 07/25.
	var tower := Layout.chart(471,754)
	_box(tower+Vector3.UP*14,Vector3(7,28,7),wall)
	_box(tower+Vector3.UP*29,Vector3(12,4,12),glass)
	_box(tower+Vector3.UP*31.3,Vector3(13,1,13),roof)
	for i in range(6):
		var hangar := Layout.chart(507+float(i)*12,701-float(i))
		_box(hangar+Vector3.UP*4,Vector3(29,8,37),wall)
		_box(hangar+Vector3.UP*8.5,Vector3(31,1,39),roof)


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
		add_child(draw)
	_batches.clear()
