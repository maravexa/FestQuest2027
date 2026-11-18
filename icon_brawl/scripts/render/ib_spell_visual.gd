extends RefCounted
## Lightweight 3D cues shared by the host and LAN replicas.
const FIELD := 0
const THUNDER := 1
const BARRIER := 2
const DISK := 3
const GREATER := 4
const ICE := 5
const FIRE := 6
const PARRY := 7
const FROZEN := 8
const BURN := 9
const DIVE := 10

static func build(shape: int, element: int) -> Node3D:
	var root := Node3D.new()
	var color := ElementPalette.for_element(element).core_color()
	match shape:
		GREATER: color = Color("#59baff")
		ICE, FROZEN: color = Color("#99eeff")
		FIRE, BURN: color = Color("#ff7a35")
		PARRY: color = Color("#ffe386")
		BARRIER: color = Color("#c68bff")
		DIVE: color = Color("#ffd884")
	var material := _material(Color(color.r, color.g, color.b, 0.84))
	var ring := TorusMesh.new()
	ring.inner_radius = 0.96
	ring.outer_radius = 1.0
	ring.rings = 24
	ring.ring_segments = 6
	var line := _mesh(ring, material)
	line.rotation.x = PI / 2.0 if shape != DISK else PI / 5.0
	root.add_child(line)
	if shape in [BARRIER, GREATER, ICE, FIRE, FROZEN, FIELD]:
		var sphere := SphereMesh.new()
		sphere.radius = 0.98
		sphere.height = 1.96
		sphere.radial_segments = 16
		sphere.rings = 8
		root.add_child(_mesh(sphere, _material(Color(color.r, color.g, color.b, 0.13))))
	if shape == THUNDER:
		var beam := CylinderMesh.new()
		beam.top_radius = 0.12
		beam.bottom_radius = 0.20
		beam.height = 5.5
		beam.radial_segments = 7
		var shaft := _mesh(beam, material)
		shaft.position.y = beam.height * 0.49
		shaft.rotation.z = -0.10
		root.add_child(shaft)
	return root


static func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = color
	return material


static func _mesh(mesh: Mesh, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node
