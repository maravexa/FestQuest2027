## WeaponAssembler — builds the 3D node tree for an assembled weapon from a WeaponBlueprint: one
## WeaponComponent per class, each instanced + dyed + socketed under a single root. The root reproduces
## the original normalised weapon (the split kept source coords + the grip at the origin), so the caller
## mounts and sizes it through the exact same GearFit / model_height path a one-piece weapon GLB uses
## (see PlayerAvatar._build_weapon_blueprint).
##
## Pure static, autoload-free (it lives beside the other shared/3d runtime helpers and reuses
## ClothingDyer + ModelMeshBuilder), so it runs inside a SubViewport — the Blacksmith editor preview
## and the live overworld player build weapons through the SAME call, WYSIWYG.
class_name WeaponAssembler

## The material name the procedural grip sleeve carries, so ClothingDyer keys its dye by "grip".
const GRIP_MAT_NAME: String = "grip"
## Component classes whose part the grip sleeve wraps (handle for melee, bow for the bow).
const SHAFT_CLASSES: Array[StringName] = [&"handle", &"bow"]
## The long "axis" member of a hafted/polearm weapon — measured so a second end (end2) seats at its butt.
const AXIS_CLASSES: Array[StringName] = [&"pole", &"long_haft", &"haft"]


## Builds the assembled weapon root for `bp`. Returns a Node3D (empty if no component resolves) or null
## for a null blueprint. The root carries each component as a child holder at its socket transform.
##
## Phase 1L: a shared head/end pool fills several POSITIONS (side1/side2, end1/end2) from one record, so the
## assembler stations the SECOND end per slot (the GLB + socket are identical across positions, so the
## placement difference can only come from here): side2 mirrors 180° about the up axis (back-to-back at the
## same head station); end2 flips point-down and drops to the measured butt of the pole. side1/end1 + every
## pre-1L weapon stay identity → byte-identical.
static func assemble(bp: WeaponBlueprint) -> Node3D:
	if bp == null:
		return null
	var root := Node3D.new()
	root.name = "WeaponAssembly"
	var shaft: Node3D = null          # handle / bow — the grip sleeve is sized to wrap it.
	var grip_comp: WeaponComponent = null
	var axis_bottom_y: float = 0.0    # min-Y of the pole/long member — where a butt end (end2) seats.
	var deferred: Array = []          # [comp] for end2, built after the loop measures the axis length.
	for pair: Array in _ordered_slot_ids(bp):
		var slot: StringName = StringName(pair[0])
		var cid: String = pair[1]
		var comp: WeaponComponent = WeaponComponentRegistry.get_component(StringName(cid))
		if comp == null:
			push_warning("WeaponAssembler: unknown component '%s'." % cid)
			continue
		if comp.procedural == &"grip_sleeve":
			grip_comp = comp  # built last, once the shaft is known.
			continue
		if slot == &"end2":
			deferred.append(comp)  # built after the loop, once the pole length is known.
			continue
		var part: Node3D = _build_mesh_part(comp, _slot_station(slot))
		if part == null:
			continue
		root.add_child(part)
		if SHAFT_CLASSES.has(comp.component_class):
			shaft = part
		if AXIS_CLASSES.has(comp.component_class):
			axis_bottom_y = _merged_aabb(part).position.y
	# Deferred butt ends (end2): flip 180° about X (point down) and drop to the pole's measured bottom.
	for comp: WeaponComponent in deferred:
		var station := Transform3D(Basis(Vector3.RIGHT, PI), Vector3(0.0, axis_bottom_y, 0.0))
		var part: Node3D = _build_mesh_part(comp, station)
		if part != null:
			root.add_child(part)
	# Grip last: a procedural sleeve sized to the shaft it wraps.
	if grip_comp != null:
		var grip: Node3D = _build_grip_sleeve(grip_comp, shaft)
		if grip != null:
			root.add_child(grip)
	return root


## The ordered (slot, component_id) pairs for `bp` — mirrors WeaponBlueprint.ordered_component_ids() but
## keeps the SLOT each part fills (lost by the id-only list), so the assembler can station side2 / end2.
static func _ordered_slot_ids(bp: WeaponBlueprint) -> Array:
	var out: Array = []
	for cls: StringName in WeaponBlueprint.CLASS_ORDER:
		var key: String = String(cls)
		if bp.components.has(key) and str(bp.components[key]) != "":
			out.append([key, str(bp.components[key])])
	# Forward-compat: any slot not in CLASS_ORDER, in dictionary order.
	for key: Variant in bp.components:
		var ks: String = str(key)
		if str(bp.components[key]) != "" and not WeaponBlueprint.CLASS_ORDER.has(StringName(ks)):
			out.append([ks, str(bp.components[key])])
	return out


## The per-slot station composed onto a part's holder. side2 mirrors the head 180° about the up axis
## (back-to-back, same station); every other slot (incl. side1 / end1) is identity → pre-1L weapons
## assemble byte-identically. (end2 is stationed in assemble() — it needs the measured pole length.)
static func _slot_station(slot: StringName) -> Transform3D:
	if slot == &"side2":
		return Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)
	return Transform3D.IDENTITY


## Instances a component's GLB under a socket holder, applies the per-slot `station` + its fit scale, and
## dyes it. Returns null when the mesh is missing (so the assembly degrades gracefully to its other parts).
static func _build_mesh_part(comp: WeaponComponent, station: Transform3D = Transform3D.IDENTITY) -> Node3D:
	if comp.mesh_path == "" or not ResourceLoader.exists(comp.mesh_path):
		push_warning("WeaponAssembler: component '%s' has no loadable mesh '%s'." % [comp.id, comp.mesh_path])
		return null
	var packed: PackedScene = load(comp.mesh_path) as PackedScene
	if packed == null:
		return null
	var part: Node3D = packed.instantiate() as Node3D
	if part == null:
		return null
	# A holder carries the socket placement (and any per-slot station) so the component's own (source-coord)
	# internal transform is left intact — identity sockets reassemble in place; side2/end2 mirror via station.
	var holder := Node3D.new()
	holder.name = "Part_%s" % String(comp.component_class)
	holder.transform = station * comp.socket
	# Blade orientation fix (from main): the blade GLBs curve toward +X about their long (+Y) axis, which —
	# once the weapon is mounted in the hand — bows the curve and edge BACKWARD, toward the wielder. A 180°
	# spin about the blade's long axis flips it forward again while leaving the spine / tip in place. Applied
	# AFTER the per-slot station so the two compose (a blade never uses a non-identity station, so for blades
	# this is exactly main's `comp.socket × flip`).
	if comp.component_class == &"blade":
		holder.transform *= Transform3D(Basis(Vector3.UP, PI), Vector3.ZERO)
	if comp.fit_scale != 1.0:
		holder.scale = holder.scale * comp.fit_scale
	holder.add_child(part)
	ClothingDyer.apply_to_root(holder, comp.material_maps)
	return holder


## Builds the procedural grip sleeve: a low-poly cylinder wrapping the lower ~60% of the shaft (handle
## or bow), with a material named "grip" so the component's material_maps (leather / shadow) dye it.
## Falls back to a sword-sized default when there is no shaft to measure.
static func _build_grip_sleeve(comp: WeaponComponent, shaft: Node3D) -> Node3D:
	var mi := MeshInstance3D.new()
	mi.name = "Part_grip"
	var mesh := CylinderMesh.new()
	mesh.radial_segments = 10  # CLAUDE.md primitive budget (≤10).
	mesh.rings = 1
	var radius: float = 0.06
	var height: float = 0.42
	var center_y: float = 0.03
	if shaft != null:
		var ab: AABB = _merged_aabb(shaft)
		if ab.size.y > 0.001:
			height = ab.size.y * 0.6
			center_y = ab.position.y + ab.size.y * 0.3  # lower 60% of the shaft.
			radius = maxf(ab.size.x, ab.size.z) * 0.5 * 1.2 + 0.004
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	var mat := StandardMaterial3D.new()
	mat.resource_name = GRIP_MAT_NAME  # ClothingDyer keys the dye by this surface name.
	mat.albedo_color = Color(0.40, 0.27, 0.15)
	mesh.material = mat
	mi.mesh = mesh
	mi.position = Vector3(0.0, center_y, 0.0)
	mi.scale = mi.scale * comp.fit_scale
	ClothingDyer.apply_to_root(mi, comp.material_maps)
	return mi


## Merged AABB (in `root`'s local space) of every MeshInstance3D under `root`. Inlined here (rather than
## reusing ff27's ModelMeshBuilder) so this assembler keeps no ff27 dependency.
static func _merged_aabb(root: Node3D) -> AABB:
	var bounds: AABB = AABB()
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


## Transform mapping `descendant`'s local space into `root`'s (accumulating up to, not including, root).
static func _relative_xform(root: Node3D, descendant: Node3D) -> Transform3D:
	var x: Transform3D = Transform3D.IDENTITY
	var n: Node3D = descendant
	while n != null and n != root:
		x = n.transform * x
		n = n.get_parent() as Node3D
	return x
