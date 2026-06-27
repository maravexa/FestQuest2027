## ShipAssembler — builds the 3D node tree for a customised pirate ship from a ShipBlueprint: the hull
## archetype's GLB (fitted to size) plus one procedural/GLB ShipPart per rigging socket, each seated on
## the hull's measured AABB through the socket's normalised descriptor. The ship counterpart of
## WeaponAssembler.
##
## Pure static, autoload-free, ff27-free (it lives beside the other shared/3d runtime helpers and reuses
## only ClothingDyer), so it runs inside a SubViewport — the Ship Builder editor preview and the live
## moored Boat build their ship through the SAME call, WYSIWYG. GLB fitting is inlined here (rather than
## reusing ff27's ModelMeshBuilder) to keep the "delete ff27/ and shared still builds" invariant.
##
## PROCEDURAL-FIRST rigging: masts, sails, flags, cannons, the wheel and the stern lantern are built from
## low-poly primitives (explicit low tessellation, per the Compatibility-renderer budget), so a ship
## assembles with no new GLB art. A part with a `mesh_path` is fitted + dyed instead — a drop-in upgrade.
class_name ShipAssembler

## Recipe names a ShipPart's `procedural` field can carry.
const RECIPE_SAIL: StringName = &"sail"
const RECIPE_MAST: StringName = &"mast"
const RECIPE_PENNANT: StringName = &"pennant"
const RECIPE_JOLLY_ROGER: StringName = &"jolly_roger"
const RECIPE_FIGUREHEAD: StringName = &"figurehead"
const RECIPE_CANNON_ROW: StringName = &"cannon_row"
const RECIPE_WHEEL: StringName = &"wheel"
const RECIPE_LANTERN: StringName = &"lantern"

const WOOD: Color = Color(0.36, 0.24, 0.14)
const WOOD_DARK: Color = Color(0.26, 0.17, 0.10)
const METAL: Color = Color(0.13, 0.13, 0.15)
const GOLD: Color = Color(0.74, 0.58, 0.22)


## Builds the assembled ship root for `bp`. `target_size` fits the hull's LARGEST extent to that many
## world units (0 = use the hull archetype's own `hull_length`) — the editor previews at the base size,
## the moored Boat passes its 5× length. Returns a Node3D, or null for a null/unresolvable blueprint.
static func assemble(bp: ShipBlueprint, target_size: float = 0.0) -> Node3D:
	if bp == null:
		return null
	var hull: ShipHull = ShipRegistry.get_hull(bp.hull_id)
	if hull == null:
		push_warning("ShipAssembler: unknown hull '%s'." % bp.hull_id)
		return null

	var root := Node3D.new()
	root.name = "ShipAssembly"

	var fit_len: float = target_size if target_size > 0.0 else hull.hull_length
	var fitted_aabb: AABB = _build_hull(root, hull, fit_len, bp)

	# Rig each socket the blueprint fills, seated on the (fitted) hull AABB.
	for socket_id: String in hull.ordered_socket_ids():
		var part_id: String = bp.part_for(socket_id)
		if part_id == "":
			continue
		var part: ShipPart = ShipRegistry.get_part(StringName(part_id))
		if part == null:
			push_warning("ShipAssembler: unknown part '%s'." % part_id)
			continue
		var desc: Dictionary = hull.sockets.get(socket_id, {})
		var socket_scale: float = float(desc.get("scale", 1.0)) * part.fit_scale
		var node: Node3D = _build_part(part, fitted_aabb.size, socket_scale, bp.sail_color)
		if node == null:
			continue
		node.transform = hull.socket_transform(socket_id, fitted_aabb) * node.transform
		root.add_child(node)
	return root


# ── Hull ─────────────────────────────────────────────────────────────────────────────────────────

## Instances + fits the hull GLB under `root`, optionally tints it, and returns its FITTED merged AABB
## (in root space) so the rigging can be placed against it. Falls back to a tapered box when the GLB is
## missing (empire_icon/assets stripped), mirroring Boat._build_fallback.
static func _build_hull(root: Node3D, hull: ShipHull, fit_len: float, bp: ShipBlueprint) -> AABB:
	var holder := Node3D.new()
	holder.name = "Hull"
	root.add_child(holder)

	var packed: PackedScene = null
	if hull.model_path != "" and ResourceLoader.exists(hull.model_path):
		packed = load(hull.model_path) as PackedScene
	var model: Node3D = null
	if packed != null:
		model = packed.instantiate() as Node3D
	if model == null:
		return _build_fallback_hull(holder, fit_len)

	holder.add_child(model)
	var native: AABB = _merged_aabb(model)
	# Fit by the LENGTH (the hull's modelled bow runs +Z) so `hull_length` controls the ship's length
	# and the artist's proportions are preserved on every archetype. Fitting by the LARGEST extent
	# squashes ships whose masts make them taller than they are long (the galleon), so they all came
	# out a same-ish size. Fall back to the largest extent only for a degenerate (flat) hull.
	var length_extent: float = native.size.z if native.size.z > 0.0001 else maxf(native.size.x, maxf(native.size.y, native.size.z))
	var s: float = hull.hull_scale
	if length_extent > 0.0001 and fit_len > 0.0:
		s *= fit_len / length_extent
	holder.scale = Vector3.ONE * s
	if bp.tint_hull:
		_tint_all_surfaces(holder, bp.hull_color)
	# Fitted AABB in root space: the native bounds carried through the holder's uniform scale.
	return AABB(native.position * s, native.size * s)


static func _build_fallback_hull(holder: Node3D, fit_len: float) -> AABB:
	var mi := MeshInstance3D.new()
	mi.name = "HullFallback"
	var mesh := BoxMesh.new()
	var size := Vector3(fit_len * 0.34, fit_len * 0.18, fit_len)
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = _mat(WOOD, "wood")
	mi.position.y = size.y * 0.5
	holder.add_child(mi)
	return AABB(Vector3(-size.x * 0.5, 0.0, -size.z * 0.5), size)


# ── Part dispatch ──────────────────────────────────────────────────────────────────────────────────

static func _build_part(part: ShipPart, hull_size: Vector3, scale: float, sail_color: Color) -> Node3D:
	# GLB part: instance, fit to a fraction of the ship, dye.
	if part.mesh_path != "" and ResourceLoader.exists(part.mesh_path):
		return _build_glb_part(part, hull_size, scale, sail_color)
	var node: Node3D = null
	var recipe: StringName = part.procedural
	if recipe == RECIPE_SAIL:
		node = _build_sail(hull_size, scale, sail_color)
	elif recipe == RECIPE_MAST:
		node = _build_mast(hull_size, scale, sail_color)
	elif recipe == RECIPE_PENNANT:
		node = _build_flag(hull_size, scale, sail_color, false)
	elif recipe == RECIPE_JOLLY_ROGER:
		node = _build_flag(hull_size, scale, Color(0.06, 0.06, 0.07), true)
	elif recipe == RECIPE_FIGUREHEAD:
		node = _build_figurehead(hull_size, scale)
	elif recipe == RECIPE_CANNON_ROW:
		node = _build_cannon_row(hull_size, scale)
	elif recipe == RECIPE_WHEEL:
		node = _build_wheel(hull_size, scale)
	elif recipe == RECIPE_LANTERN:
		node = _build_lantern(hull_size, scale)
	else:
		push_warning("ShipAssembler: unknown procedural recipe '%s'." % part.procedural)
		return null
	if node != null and not part.material_maps.is_empty():
		ClothingDyer.apply_to_root(node, part.material_maps)
	return node


static func _build_glb_part(part: ShipPart, hull_size: Vector3, scale: float, sail_color: Color) -> Node3D:
	var packed: PackedScene = load(part.mesh_path) as PackedScene
	if packed == null:
		return null
	var model: Node3D = packed.instantiate() as Node3D
	if model == null:
		return null
	var holder := Node3D.new()
	holder.name = "Part"
	holder.add_child(model)
	var native: AABB = _merged_aabb(model)
	var largest: float = maxf(native.size.x, maxf(native.size.y, native.size.z))
	# Fit a GLB part to a modest fraction of the ship length, times the socket scale.
	if largest > 0.0001:
		holder.scale = Vector3.ONE * (hull_size.z * 0.2 * scale / largest)
	# A GLB SAIL takes the blueprint's sail colour on its cloth surfaces (Sail / Fabric / White), so an
	# extracted artist sail recolours with the dye picker exactly like the procedural one.
	if String(part.part_class) == "sail":
		_tint_sail_cloth(holder, sail_color)
	if not part.material_maps.is_empty():
		ClothingDyer.apply_to_root(holder, part.material_maps)
	return holder


# ── Procedural rigging builders (low-poly, explicit tessellation per the budget) ─────────────────────

## A bare cloth sail — no pole, since the hull GLB now carries the masts. A single two-sided quad
## centred on the holder origin, so the sail socket drapes it over the hull's mast. The cheap,
## always-available base sail; the premium sails are the extracted artist GLBs (see ShipRegistry).
static func _build_sail(hull_size: Vector3, scale: float, sail_color: Color) -> Node3D:
	var holder := Node3D.new()
	holder.name = "Sail"
	var sail := MeshInstance3D.new()
	sail.name = "Cloth"
	var quad := QuadMesh.new()
	quad.size = Vector2(hull_size.z * 0.32 * scale, hull_size.z * 0.5 * scale)
	sail.mesh = quad
	sail.material_override = _sail_mat(sail_color)
	holder.add_child(sail)
	return holder


## A mast: a vertical pole, a horizontal yard near the top, and a square sail. Base at the holder origin
## (the socket seats it on the deck), extending +Y. Legacy — hulls now carry their own masts and use the
## bare `sail` recipe; kept for any hull that still declares a `mast` socket.
static func _build_mast(hull_size: Vector3, scale: float, sail_color: Color) -> Node3D:
	var holder := Node3D.new()
	holder.name = "Mast"
	var height: float = hull_size.z * 0.85 * scale
	var radius: float = maxf(hull_size.x * 0.018, hull_size.z * 0.010)
	_cylinder(holder, radius, radius, height, Vector3(0.0, height * 0.5, 0.0), Vector3.ZERO, WOOD, "wood")
	var yard_len: float = hull_size.z * 0.34 * scale
	# Yard: a thin cylinder laid along X (rotate 90° about Z), high on the mast.
	_cylinder(holder, radius * 0.7, radius * 0.7, yard_len, Vector3(0.0, height * 0.74, 0.0), Vector3(0.0, 0.0, 90.0), WOOD, "wood")
	var sail := MeshInstance3D.new()
	sail.name = "Sail"
	var quad := QuadMesh.new()
	quad.size = Vector2(yard_len * 0.92, height * 0.46)
	sail.mesh = quad
	sail.material_override = _sail_mat(sail_color)
	sail.position = Vector3(0.0, height * 0.5, 0.0)
	holder.add_child(sail)
	return holder


## A flag on a short staff. `dark` marks the jolly roger (black, kept black regardless of sail colour).
static func _build_flag(hull_size: Vector3, scale: float, color: Color, _dark: bool) -> Node3D:
	var holder := Node3D.new()
	holder.name = "Flag"
	var staff_h: float = hull_size.y * 0.22 * scale
	var r: float = hull_size.z * 0.006
	_cylinder(holder, r, r, staff_h, Vector3(0.0, staff_h * 0.5, 0.0), Vector3.ZERO, WOOD_DARK, "wood")
	var flag := MeshInstance3D.new()
	flag.name = "Cloth"
	var quad := QuadMesh.new()
	var fw: float = hull_size.z * 0.13 * scale
	quad.size = Vector2(fw, fw * 0.6)
	flag.mesh = quad
	flag.material_override = _sail_mat(color)
	# Hang off one side of the staff top, facing across the ship.
	flag.position = Vector3(fw * 0.5, staff_h - fw * 0.3, 0.0)
	flag.rotation_degrees = Vector3(0.0, 90.0, 0.0)
	holder.add_child(flag)
	return holder


## A small carved prow ornament (a head + neck block), facing forward (+Z).
static func _build_figurehead(hull_size: Vector3, scale: float) -> Node3D:
	var holder := Node3D.new()
	holder.name = "Figurehead"
	var r: float = hull_size.z * 0.05 * scale
	var head := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = r
	sphere.height = r * 2.0
	sphere.radial_segments = 8
	sphere.rings = 4
	head.mesh = sphere
	head.material_override = _mat(GOLD, "metal")
	head.position = Vector3(0.0, 0.0, r * 0.6)
	holder.add_child(head)
	_box(holder, Vector3(r * 0.9, r * 1.4, r * 1.2), Vector3(0.0, -r * 0.9, 0.0), WOOD, "wood")
	return holder


## A row of broadside cannons along the deck edge. Barrels point +X; the port socket yaws 180° to face out.
static func _build_cannon_row(hull_size: Vector3, scale: float) -> Node3D:
	var holder := Node3D.new()
	holder.name = "CannonRow"
	var count: int = 3
	var span: float = hull_size.z * 0.5
	var barrel_len: float = hull_size.x * 0.22 * scale
	var br: float = maxf(hull_size.x * 0.03, 0.05) * scale
	for i: int in range(count):
		var z: float = -span * 0.5 + span * (float(i) / float(count - 1))
		# Barrel laid along X (rotate 90° about Z), muzzle poking outward.
		_cylinder(holder, br, br * 0.8, barrel_len, Vector3(barrel_len * 0.4, 0.0, z), Vector3(0.0, 0.0, 90.0), METAL, "metal")
		_box(holder, Vector3(br * 2.2, br * 1.6, br * 2.2), Vector3(0.0, -br, z), WOOD_DARK, "wood")
	return holder


## A ship's wheel: a low-poly ring standing fore-aft on a short post.
static func _build_wheel(hull_size: Vector3, scale: float) -> Node3D:
	var holder := Node3D.new()
	holder.name = "Wheel"
	var wr: float = hull_size.z * 0.05 * scale
	var post_h: float = wr * 1.6
	_cylinder(holder, wr * 0.12, wr * 0.12, post_h, Vector3(0.0, post_h * 0.5, 0.0), Vector3.ZERO, WOOD_DARK, "wood")
	var wheel := MeshInstance3D.new()
	wheel.name = "Ring"
	var torus := TorusMesh.new()
	torus.inner_radius = wr * 0.78
	torus.outer_radius = wr
	torus.rings = 10
	torus.ring_segments = 5
	wheel.mesh = torus
	wheel.material_override = _mat(WOOD, "wood")
	# Torus axis is Y by default; stand it up to face fore-aft (axis along Z).
	wheel.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	wheel.position = Vector3(0.0, post_h + wr * 0.4, 0.0)
	holder.add_child(wheel)
	return holder


## A stern lantern: a small emissive box in a frame.
static func _build_lantern(hull_size: Vector3, scale: float) -> Node3D:
	var holder := Node3D.new()
	holder.name = "Lantern"
	var sz: float = hull_size.z * 0.035 * scale
	_box(holder, Vector3(sz, sz * 1.4, sz), Vector3.ZERO, METAL, "metal")
	var glow := MeshInstance3D.new()
	glow.name = "Glow"
	var box := BoxMesh.new()
	box.size = Vector3(sz * 0.6, sz * 0.9, sz * 0.6)
	glow.mesh = box
	var m := StandardMaterial3D.new()
	m.resource_name = "glow"
	m.albedo_color = Color(1.0, 0.82, 0.45)
	m.emission_enabled = true
	m.emission = Color(1.0, 0.78, 0.4)
	m.emission_energy_multiplier = 2.0
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	glow.material_override = m
	holder.add_child(glow)
	return holder


# ── Primitive + material helpers ─────────────────────────────────────────────────────────────────

static func _cylinder(parent: Node3D, bottom_r: float, top_r: float, height: float, pos: Vector3, rot_deg: Vector3, color: Color, mat_name: String) -> void:
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = bottom_r
	mesh.top_radius = top_r
	mesh.height = height
	mesh.radial_segments = 8
	mesh.rings = 1
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat(color, mat_name)
	mi.position = pos
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)


static func _box(parent: Node3D, size: Vector3, pos: Vector3, color: Color, mat_name: String) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat(color, mat_name)
	mi.position = pos
	parent.add_child(mi)


## A flat-shaded, specular-free StandardMaterial3D carrying `mat_name` as its surface name so ClothingDyer
## (and the editor's hull/sail tint) can key dyes by it. Mirrors IslandStructures._mat's toon-ish look.
static func _mat(color: Color, mat_name: String) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.resource_name = mat_name
	m.albedo_color = color
	m.metallic = 0.0
	m.roughness = 1.0
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	return m


## A two-sided sail/flag material named "sail" so a worn dye / tint can recolour it.
static func _sail_mat(color: Color) -> StandardMaterial3D:
	var m := _mat(color, "sail")
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


## Dyes ONLY the cloth surfaces (Sail / Fabric / White / Cloth) of a GLB sail to `color`, leaving its
## wooden spar its own colour — the GLB-sail equivalent of the procedural sail's _sail_mat(sail_color).
static func _tint_sail_cloth(root: Node3D, color: Color) -> void:
	var surfaces: Dictionary = {}
	for entry: Dictionary in ClothingDyer.inspect(root):
		var key: String = String(entry["key"])
		var low: String = key.to_lower()
		if low.contains("sail") or low.contains("fabric") or low.contains("white") or low.contains("cloth"):
			surfaces[key] = {"albedo": color.to_html(true)}
	if not surfaces.is_empty():
		ClothingDyer.apply_to_root(root, {"surfaces": surfaces})


## Tints every hull surface to `color` by building a ClothingDyer surface map over the model's surfaces —
## the dev-tool "paint the whole hull" path (the GLB's own material names are unknown, so we map them all).
static func _tint_all_surfaces(root: Node3D, color: Color) -> void:
	var surfaces: Dictionary = {}
	for entry: Dictionary in ClothingDyer.inspect(root):
		surfaces[String(entry["key"])] = {"albedo": color.to_html(true)}
	if not surfaces.is_empty():
		ClothingDyer.apply_to_root(root, {"surfaces": surfaces})


## Merged AABB (in `root`'s local space) of every MeshInstance3D under `root`. Inlined (not ff27's
## ModelMeshBuilder) so this assembler keeps no ff27 dependency — mirrors WeaponAssembler._merged_aabb.
static func _merged_aabb(root: Node3D) -> AABB:
	var bounds := AABB()
	var have: bool = false
	var meshes: Array[Node] = root.find_children("*", "MeshInstance3D", true, false)
	if root is MeshInstance3D:
		meshes.append(root)
	for n: Node in meshes:
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var local: AABB = _relative_xform(root, mi) * mi.get_aabb()
		if have:
			bounds = bounds.merge(local)
		else:
			bounds = local
			have = true
	return bounds


static func _relative_xform(root: Node3D, descendant: Node3D) -> Transform3D:
	var x := Transform3D.IDENTITY
	var n: Node3D = descendant
	while n != null and n != root:
		x = n.transform * x
		n = n.get_parent() as Node3D
	return x
