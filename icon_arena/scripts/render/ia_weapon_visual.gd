extends Node3D
## Small authored-in-code silhouettes shared by held weapons, pickups and arrow flights.
## Cosmetic only: the world's resolved strike remains authoritative.
var weapon: IAWeapon
var _motion: Tween
var _parts: Node3D
static var _glow_texture: GradientTexture2D

func setup(value: IAWeapon) -> void:
	weapon = value
	_parts = Node3D.new()
	add_child(_parts)
	match weapon.ammo_type:
		Constants.AttackType.RANGED: _bow()
		Constants.AttackType.SPELL: _hands()
		_: _sword()
	name = weapon.style_label().capitalize()

func strike(duration := 0.5, animate := true) -> void:
	if _motion != null: _motion.kill()
	_parts.rotation = Vector3.ZERO
	_parts.position = Vector3.ZERO
	if not animate: return # The third-person hand is already driven by its sword clip.
	_motion = create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	if weapon.ammo_type == Constants.AttackType.MELEE:
		_parts.rotation.z = -0.8
		_motion.tween_interval(duration*0.28)
		_motion.tween_property(_parts, "rotation:z", 0.7, duration*0.24)
		_motion.tween_property(_parts, "rotation:z", 0.0, duration*0.48)
	else:
		_motion.tween_property(_parts, "position:z", 0.12, 0.06)
		_motion.tween_property(_parts, "position:z", 0.0, 0.16)

func _material(color: Color, glow := false) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	if glow:
		mat.emission_enabled = true
		mat.emission = color
		mat.emission_energy_multiplier = 1.4
	return mat

func _box(size: Vector3, pos: Vector3, color: Color, glow := false) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.position = pos
	part.material_override = _material(color, glow)
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_parts.add_child(part)
	return part

func _line(a: Vector3, b: Vector3, radius: float, color: Color) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = a.distance_to(b)
	mesh.radial_segments = 6
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.position = (a + b) * 0.5
	var axis := (b-a).normalized()
	var side := axis.cross(Vector3.FORWARD).normalized()
	if side.length_squared() < 0.01: side = axis.cross(Vector3.UP).normalized()
	part.basis = Basis(side, axis, side.cross(axis))
	part.material_override = _material(color)
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_parts.add_child(part)

func _sword() -> void:
	var blueprint := WeaponBlueprintRegistry.get_blueprint(&"bp_sword_basic")
	if blueprint != null:
		var cutlass := WeaponAssembler.assemble(blueprint)
		if cutlass != null and cutlass.get_child_count() >= 3:
			var fit := GearFit.get_fit("bp_sword_basic")
			ModelMeshBuilder.fit_node(cutlass,float(fit.height),0.0,float(fit.scale))
			cutlass.position = fit.pos
			cutlass.rotation_order = EULER_ORDER_YZX
			cutlass.rotation_degrees = fit.rot
			cutlass.set_meta(&"arena_cutlass",true)
			_parts.add_child(cutlass)
			return
		if cutlass != null: cutlass.free()
	_box(Vector3(0.09, 0.25, 0.08), Vector3(0, -0.12, 0), Color("513923"))
	_box(Vector3(0.38, 0.06, 0.12), Vector3.ZERO, Color("d6ac63"))
	var blade := _box(Vector3(0.12, 0.82, 0.045), Vector3(0, 0.45, 0), Color("ccd9e6"))
	blade.rotation.z = -0.04
	_box(Vector3(0.025, 0.7, 0.052), Vector3(0, 0.45, 0), ElementPalette.for_element(weapon.element).core_color(), true)

func _bow() -> void:
	var points: Array[Vector3] = [Vector3(0, -0.6, -0.15), Vector3(0, -0.4, 0.12), Vector3(0, 0, 0.22), Vector3(0, 0.4, 0.12), Vector3(0, 0.6, -0.15)]
	for i: int in points.size()-1: _line(points[i], points[i+1], 0.035, Color("966439"))
	_line(points[0], points[-1], 0.008, Color("ece3cd"))
	var arrow := arrow_visual(weapon.element)
	arrow.position.z = -0.3
	_parts.add_child(arrow)

func _hands() -> void:
	for side: float in [-1.0, 1.0]:
		var origin := Vector3(side * 0.27, -0.06, 0)
		_box(Vector3(0.16, 0.08, 0.22), origin, Color("ad866b"))
		for finger: int in 4:
			_box(Vector3(0.028, 0.055, 0.14), origin + Vector3((finger-1.5)*0.037, 0.02, -0.15), Color("c49a7b"))
		_box(Vector3(0.055, 0.06, 0.12), origin + Vector3(-side*0.10, 0, -0.04), Color("c49a7b"))
		var energy := ProjectileFx3D.build_core_mesh(weapon.element, ProjectileShape.Kind.BALL, 0.15)
		energy.position = origin + Vector3(0, 0.13, -0.28)
		_parts.add_child(energy)
		var halo := glow_visual(weapon.element, 0.45)
		halo.position = energy.position
		_parts.add_child(halo)

static func arrow_visual(element: int) -> Node3D:
	var node := Node3D.new()
	node.name = "Arrow"
	var shaft := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.025, 0.025, 0.7)
	shaft.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = ElementPalette.for_element(element).core_color()
	mat.emission_enabled = true
	mat.emission = mat.albedo_color
	shaft.material_override = mat
	node.add_child(shaft)
	var head := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.065
	cone.height = 0.16
	cone.radial_segments = 4
	head.mesh = cone
	head.material_override = mat
	head.rotation.x = -PI/2
	head.position.z = -0.4
	node.add_child(head)
	return node

## Soft emissive identity cue remains readable on Compatibility without postprocess bloom.
## The colour still comes from the same shared elemental palette as cores/impacts.
static func glow_visual(element: int, diameter: float) -> Sprite3D:
	if _glow_texture == null:
		var gradient := Gradient.new()
		gradient.offsets = PackedFloat32Array([0.0, 0.3, 1.0])
		gradient.colors = PackedColorArray([Color(1,1,1,0.8), Color(1,1,1,0.35), Color(1,1,1,0)])
		_glow_texture = GradientTexture2D.new()
		_glow_texture.width = 64
		_glow_texture.height = 64
		_glow_texture.fill = GradientTexture2D.FILL_RADIAL
		_glow_texture.fill_from = Vector2(0.5,0.5)
		_glow_texture.fill_to = Vector2(1,0.5)
		_glow_texture.gradient = gradient
	var halo := Sprite3D.new()
	halo.texture = _glow_texture
	halo.pixel_size = diameter / 64.0
	halo.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	halo.shaded = false
	halo.modulate = ElementPalette.for_element(element).core_color()
	return halo
