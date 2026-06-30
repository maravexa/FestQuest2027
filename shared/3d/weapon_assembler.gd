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


## Builds the assembled weapon root for `bp`. Returns a Node3D (empty if no component resolves) or null
## for a null blueprint. The root carries each component as a child holder at its socket transform.
static func assemble(bp: WeaponBlueprint) -> Node3D:
	if bp == null:
		return null
	var root := Node3D.new()
	root.name = "WeaponAssembly"
	var shaft: Node3D = null          # handle / bow — the grip sleeve is sized to wrap it.
	var grip_comp: WeaponComponent = null
	for cid: String in bp.ordered_component_ids():
		var comp: WeaponComponent = WeaponComponentRegistry.get_component(StringName(cid))
		if comp == null:
			push_warning("WeaponAssembler: unknown component '%s'." % cid)
			continue
		if comp.procedural == &"grip_sleeve":
			grip_comp = comp  # built last, once the shaft is known.
			continue
		var part: Node3D = _build_mesh_part(comp)
		if part == null:
			continue
		root.add_child(part)
		if SHAFT_CLASSES.has(comp.component_class):
			shaft = part
	# Grip last: a procedural sleeve sized to the shaft it wraps.
	if grip_comp != null:
		var grip: Node3D = _build_grip_sleeve(grip_comp, shaft)
		if grip != null:
			root.add_child(grip)
	return root


## Instances a component's GLB under a socket holder, applies its fit scale, and dyes it. Returns null
## when the mesh is missing (so the assembly degrades gracefully to its other parts).
static func _build_mesh_part(comp: WeaponComponent) -> Node3D:
	if comp.mesh_path == "" or not ResourceLoader.exists(comp.mesh_path):
		push_warning("WeaponAssembler: component '%s' has no loadable mesh '%s'." % [comp.id, comp.mesh_path])
		return null
	var packed: PackedScene = load(comp.mesh_path) as PackedScene
	if packed == null:
		return null
	var part: Node3D = packed.instantiate() as Node3D
	if part == null:
		return null
	# A holder carries the socket placement so the component's own (source-coord) internal transform is
	# left intact — identity sockets reassemble in place; a future foreign part seats via its socket.
	var holder := Node3D.new()
	holder.name = "Part_%s" % String(comp.component_class)
	holder.transform = comp.socket
	# Blade orientation fix: the split blade GLBs curve toward +X about their long (+Y) axis, which —
	# once the weapon is mounted in the hand — bows the curve and edge BACKWARD, toward the wielder. A
	# 180° spin about the blade's long axis flips the curve forward again while leaving the spine / tip
	# in the same place (the grip end sits at the blade origin). Applied here so every blade is corrected
	# uniformly, and identically in the Blacksmith preview and the live overworld (both call assemble()).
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
