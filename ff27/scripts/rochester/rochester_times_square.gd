## Original game silhouette, separately authored from Rochester's generic lots.
## Public references: Rochester DRI Round 8 p. 11 and the building owner's gallery.
extends RefCounted

const WindowLights = preload("res://ff27/scripts/rochester/rochester_window_lights.gd")
const CENTER := Vector2(23.3, -208.1)
const BASE := Vector3(26.0, 9.0, 28.0)
const HEIGHT := 78.7
const TITLE := "Times Square Building"


static func build(ground: float) -> Node3D:
	var root := Node3D.new()
	root.name = "TimesSquareLandmark"
	root.position = Vector3(CENTER.x, ground, CENTER.y)
	root.set_meta("landmark_name", TITLE)
	var masonry: Array[Transform3D] = []
	var ribs: Array[Transform3D] = []
	var glass: Array[Transform3D] = []
	var lit_panes: Array = []
	var tier_index := 0
	var crown: Array[Transform3D] = []
	for tier: Array in [
		[Vector3(26, 9, 28), 4.0], [Vector3(22, 30, 24), 23.0],
		[Vector3(18, 15, 20), 45.0], [Vector3(11, 12, 13), 58.0],
	]:
		var size: Vector3 = tier[0]
		var mid: float = tier[1]
		masonry.append(_piece(Basis.IDENTITY, Vector3.UP * mid, size))
		for i: int in 4:
			var side := Basis(Vector3.UP, i * PI * 0.5)
			var width := size.x if i % 2 == 0 else size.z
			var depth := size.z if i % 2 == 0 else size.x
			var bays := maxi(2, roundi(width / 3.2))
			for bay in bays:
				var x := (float(bay) + 0.5) * width / bays - width * 0.5
				ribs.append(_piece(side, side * Vector3(x-0.90, mid, -depth*0.5), Vector3(0.36, size.y, 0.38)))
				var stories := maxi(1, floori(size.y / 3.2))
				for j in stories:
					var h := mid - size.y * 0.5 + (j + 0.65) * size.y / stories
					var pane := side * Vector3(x, h, -depth*0.5-0.015)
					glass.append(_piece(side, pane, Vector3(1.06, 1.88, 0.08)))
					var tint := WindowLights.tint_index(TITLE.hash(), i, tier_index*16+j, bay, 42)
					WindowLights.place(lit_panes, side, pane + side*Vector3.FORWARD*0.049, 1.06, 1.88, tint)
		ribs.append(_piece(Basis.IDENTITY, Vector3.UP * (mid + size.y * 0.5), Vector3(size.x+0.32, 0.46, size.z+0.32)))
		tier_index += 1
	# A stylized four-fin brushed aluminum crown. The 12.8 m rise matches the
	# owner's 42-foot description; geometry and ornament are independently made.
	for i in 4:
		var radial := Basis(Vector3.UP, PI * 0.25 + i * PI * 0.5)
		for j in 4:
			var fin_y := HEIGHT - 12.8 + (j + 0.5) * 3.2
			var outward := 0.7 + float(j) * 0.68
			var sweep := Basis(Vector3.RIGHT, -0.23)
			crown.append(_piece(radial*sweep, radial*Vector3(0,fin_y,-outward),
				Vector3(0.42,3.34,3.8-0.62*j)))
	_batch(root, "StoneTerraces", masonry, Color("#ddccb6"), true)
	_batch(root, "VerticalMullions", ribs, Color("#ece0c9"), false)
	_batch(root, "WindowBays", glass, Color("#344c57"), false)
	WindowLights.mount(root, lit_panes)
	_batch(root, "FourFinCrown", crown, Color("#a8b8c3"), true)
	var body := StaticBody3D.new()
	body.name = "LandmarkCollision"
	body.collision_layer = 1
	body.collision_mask = 0
	body.add_to_group("rochester_building_surface")
	body.add_to_group("rochester_skyline_surface")
	root.add_child(body)
	var box := BoxShape3D.new()
	box.size = BASE + Vector3(0, 1.0, 0)
	var shape := CollisionShape3D.new()
	shape.shape = box
	shape.position.y = 3.5
	body.add_child(shape)
	return root


static func _piece(basis: Basis, where: Vector3, size: Vector3) -> Transform3D:
	return Transform3D(basis.scaled_local(size), where)


static func _batch(root: Node3D, label: String, places: Array[Transform3D], tint: Color, casts: bool) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.roughness = 0.73
	var mesh := BoxMesh.new()
	mesh.material = mat
	var instances := MultiMesh.new()
	instances.mesh = mesh
	instances.transform_format = MultiMesh.TRANSFORM_3D
	instances.instance_count = places.size()
	for i in places.size():
		instances.set_instance_transform(i, places[i])
	var item := MultiMeshInstance3D.new()
	item.name = label
	item.multimesh = instances
	root.add_child(item)
	if casts:
		item.add_to_group(ProfilerGroups.BUILDINGS)
		VideoSettings.apply_object_shadows_to(item)
	else:
		item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
