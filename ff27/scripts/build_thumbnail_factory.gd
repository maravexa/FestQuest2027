extends RefCounted
class_name BuildThumbnailFactory

## Builds the 3D subject node used to render a build-palette thumbnail for a single
## catalogue entry. Tool entries (sculpt / flatten / smooth / eyedropper / delete /
## harvest / paint / vegetation / zone / path) get a bespoke icon mesh; every other
## entry instantiates its scene and dresses it exactly as it would look once placed.
##
## Extracted verbatim from BuildModeController so the palette code and the mesh/
## material construction live apart. Pure factory: no controller state is touched —
## everything comes from `entry` and the shared mesh builders / registries.
static func build_subject(entry: Dictionary) -> Node3D:
	if entry.get("tool", &"") == SceneAssetRegistry.TOOL_SCULPT:
		var icon := MeshInstance3D.new()
		var sphere := SphereMesh.new()
		sphere.radius = 0.5
		sphere.height = 1.0
		sphere.radial_segments = 8
		sphere.rings = 4
		icon.mesh = sphere
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.45, 0.78, 1.0)
		icon.material_override = mat
		return icon

	# The Plane Normalizer shows a flat square slab — its leveling footprint.
	if entry.get("tool", &"") == SceneAssetRegistry.TOOL_FLATTEN:
		var slab := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(1.0, 0.16, 1.0)
		slab.mesh = box
		var slab_mat := StandardMaterial3D.new()
		slab_mat.albedo_color = Color(0.55, 0.85, 0.6)
		slab.material_override = slab_mat
		return slab

	# The smoothing brush shows a low rounded mound — a softened hill.
	if entry.get("tool", &"") == SceneAssetRegistry.TOOL_SMOOTH:
		var mound := MeshInstance3D.new()
		var dome := SphereMesh.new()
		dome.radius = 0.6
		dome.height = 0.6
		dome.radial_segments = 8
		dome.rings = 4
		mound.mesh = dome
		var mound_mat := StandardMaterial3D.new()
		mound_mat.albedo_color = Color(0.55, 0.75, 0.85)
		mound.material_override = mound_mat
		return mound

	# The eyedropper shows a tilted pipette: a slim shaft with a darker tip.
	if entry.get("tool", &"") == SceneAssetRegistry.TOOL_EYEDROPPER:
		var dropper := Node3D.new()
		var shaft := MeshInstance3D.new()
		var shaft_box := BoxMesh.new()
		shaft_box.size = Vector3(0.18, 1.2, 0.18)
		shaft.mesh = shaft_box
		var shaft_mat := StandardMaterial3D.new()
		shaft_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		shaft_mat.albedo_color = Color(0.8, 0.82, 0.88)
		shaft.material_override = shaft_mat
		shaft.rotation_degrees = Vector3(0.0, 0.0, 30.0)
		dropper.add_child(shaft)
		var tip := MeshInstance3D.new()
		var tip_box := BoxMesh.new()
		tip_box.size = Vector3(0.16, 0.3, 0.16)
		tip.mesh = tip_box
		var tip_mat := StandardMaterial3D.new()
		tip_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		tip_mat.albedo_color = Color(0.25, 0.55, 0.95)
		tip.material_override = tip_mat
		tip.position = Vector3(0.36, -0.62, 0.0)
		tip.rotation_degrees = Vector3(0.0, 0.0, 30.0)
		dropper.add_child(tip)
		return dropper

	# The delete tool shows a red X built from two crossed bars.
	if entry.get("tool", &"") == SceneAssetRegistry.TOOL_DELETE:
		return _make_x_icon()

	# Harvest tools show a tool icon: an axe for wood, a pickaxe for stone.
	if entry.get("tool", &"") == SceneAssetRegistry.TOOL_HARVEST:
		return _make_harvest_icon(StringName(entry.get("harvest", &"")))

	# A paint swatch shows a flat tile in its ground colour — an unmistakable colour chip.
	if entry.get("tool", &"") == SceneAssetRegistry.TOOL_PAINT:
		var swatch := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(1.0, 0.16, 1.0)
		swatch.mesh = box
		var swatch_mat := StandardMaterial3D.new()
		swatch_mat.albedo_color = entry.get("paint_color", Color.WHITE)
		swatch.material_override = swatch_mat
		return swatch

	# A vegetation brush shows a flat tile: green for planting, red for clearing.
	if entry.get("tool", &"") == SceneAssetRegistry.TOOL_VEGETATION:
		var veg_tile := MeshInstance3D.new()
		var veg_box := BoxMesh.new()
		veg_box.size = Vector3(1.0, 0.16, 1.0)
		veg_tile.mesh = veg_box
		var veg_mat := StandardMaterial3D.new()
		veg_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		veg_mat.albedo_color = Color(0.2, 0.8, 0.3) if float(entry.get("veg_value", 1.0)) >= 0.5 else Color(0.8, 0.3, 0.25)
		veg_tile.material_override = veg_mat
		return veg_tile

	# A zone brush shows a flat tile: violet for painting a territory (the live colour
	# tracks the Zone tab's selection at brush time), red for clearing back to the grid.
	if entry.get("tool", &"") == SceneAssetRegistry.TOOL_ZONE:
		var zone_tile := MeshInstance3D.new()
		var zone_box := BoxMesh.new()
		zone_box.size = Vector3(1.0, 0.16, 1.0)
		zone_tile.mesh = zone_box
		var zone_mat := StandardMaterial3D.new()
		zone_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		zone_mat.albedo_color = Color(0.55, 0.4, 0.85) if not bool(entry.get("zone_clear", false)) else Color(0.8, 0.3, 0.25)
		zone_tile.material_override = zone_mat
		return zone_tile

	# A path brush shows a flat tile: tan for painting a path, red for clearing.
	if entry.get("tool", &"") == SceneAssetRegistry.TOOL_PATH:
		var path_tile := MeshInstance3D.new()
		var path_box := BoxMesh.new()
		path_box.size = Vector3(1.0, 0.16, 1.0)
		path_tile.mesh = path_box
		var path_mat := StandardMaterial3D.new()
		path_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		path_mat.albedo_color = Color(0.82, 0.66, 0.38) if float(entry.get("path_value", 1.0)) >= 0.5 else Color(0.8, 0.3, 0.25)
		path_tile.material_override = path_mat
		return path_tile

	var inst: Node3D = (load(entry.scene) as PackedScene).instantiate() as Node3D
	# Strip scripts before entering the tree so a scripted asset (the chest, or an
	# NPC) doesn't run its _ready and register itself off-screen in this viewport.
	inst.set_script(null)
	# Rocks preview with their real faceted mesh (and mineral tint), aquatic plants with their
	# blades, and GLB-backed assets with their art model — so thumbnails match the placed look.
	RockMeshBuilder.dress(inst, entry)
	AquaticMeshBuilder.dress(inst, entry)
	ModelMeshBuilder.dress(inst, entry)
	FrondFanBuilder.dress(inst, entry)
	# Palms preview with their procedural trunk + frond head at adult size (no-op without the flag).
	PalmMeshBuilder.dress(inst, entry)
	if bool(entry.get(PalmMeshBuilder.PALM_MESH_FLAG, false)):
		PalmMeshBuilder.apply_growth(inst, SceneAssetRegistry.GROWTH_UNITS_MAX)
	inst.scale = Vector3.ONE * float(entry.scale)
	# NPCs are tinted at runtime by their (now-stripped) script, so paint the
	# thumbnail body in its guild colour here instead, to keep the cells distinct.
	if entry.get("category", &"") == SceneAssetRegistry.CATEGORY_NPC:
		_tint_npc_thumbnail(inst, entry.guild)
	return inst


## Paints an NPC thumbnail body in its guild colour. The script that would normally
## do this (NPCInteractable._setup_guild_appearance) is stripped for thumbnails, so we
## apply a simple flat material to the body parts and an emissive cap to the indicator.
static func _tint_npc_thumbnail(root: Node3D, guild: int) -> void:
	var guild_color: Color = ZoneData.GUILD_COLORS.get(guild, Color.WHITE)
	var mesh_root: Node3D = root.get_node_or_null("MeshRoot")
	if mesh_root:
		var body_mat := StandardMaterial3D.new()
		body_mat.albedo_color = guild_color.lerp(Color(0.5, 0.5, 0.5), 0.4)
		for child_name: String in ["Body", "Head", "NoseIndicator", "LeftArm", "RightArm"]:
			var part: MeshInstance3D = mesh_root.get_node_or_null(child_name)
			if part:
				part.material_override = body_mat
	var indicator: MeshInstance3D = root.get_node_or_null("GuildIndicator")
	if indicator:
		var cap_mat := StandardMaterial3D.new()
		cap_mat.albedo_color = guild_color
		cap_mat.emission_enabled = true
		cap_mat.emission = guild_color
		cap_mat.emission_energy_multiplier = 2.0
		indicator.material_override = cap_mat


## Builds the red "X" thumbnail subject for the delete tool: two crossed bars facing
## the framing camera, so the palette cell reads as an unmistakable delete affordance.
static func _make_x_icon() -> Node3D:
	var root := Node3D.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.95, 0.25, 0.25)
	for angle: float in [45.0, -45.0]:
		var bar := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(1.3, 0.28, 0.28)
		bar.mesh = box
		bar.material_override = mat
		bar.rotation_degrees = Vector3(0.0, 0.0, angle)
		root.add_child(bar)
	return root


## Builds a simple tool thumbnail for a harvest tool: a wooden handle plus a grey head —
## a single angled blade for the axe (wood), or a double-pointed pick for the pickaxe
## (stone). Both read clearly enough in the small palette cell to tell them apart.
static func _make_harvest_icon(kind: StringName) -> Node3D:
	var root := Node3D.new()

	var wood_mat := StandardMaterial3D.new()
	wood_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	wood_mat.albedo_color = Color(0.5, 0.33, 0.18)
	var metal_mat := StandardMaterial3D.new()
	metal_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	metal_mat.albedo_color = Color(0.7, 0.72, 0.75)

	# Shared handle: a slim vertical shaft.
	var handle := MeshInstance3D.new()
	var handle_box := BoxMesh.new()
	handle_box.size = Vector3(0.14, 1.4, 0.14)
	handle.mesh = handle_box
	handle.material_override = wood_mat
	root.add_child(handle)

	if kind == SceneAssetRegistry.HARVEST_STONE:
		# Pickaxe: a long thin head across the top of the handle, tilted like a pick.
		var head := MeshInstance3D.new()
		var head_box := BoxMesh.new()
		head_box.size = Vector3(1.1, 0.16, 0.16)
		head.mesh = head_box
		head.material_override = metal_mat
		head.position = Vector3(0.0, 0.62, 0.0)
		head.rotation_degrees = Vector3(0.0, 0.0, 18.0)
		root.add_child(head)
	else:
		# Axe: a single blade offset to one side of the handle's top.
		var blade := MeshInstance3D.new()
		var blade_box := BoxMesh.new()
		blade_box.size = Vector3(0.5, 0.5, 0.12)
		blade.mesh = blade_box
		blade.material_override = metal_mat
		blade.position = Vector3(0.32, 0.55, 0.0)
		blade.rotation_degrees = Vector3(0.0, 0.0, -12.0)
		root.add_child(blade)

	return root
