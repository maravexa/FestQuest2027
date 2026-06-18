## PortraitRenderer — renders a character PORTRAIT (head, optionally + shoulders) to a ViewportTexture for
## the card / inventory / dialogue UI (character Phase 3). It fulfils the IFacePortrait contract.
##
## It cashes in the PORTRAIT INVARIANT frozen in Phase 0: a portrait is reconstructible from `face` + `skin`
## ALONE (CharacterDefinition.portrait_inputs()). PortraitRenderer takes exactly that pair — it never sees the
## body, equipment, or skeletal scale — so a roster/card thumbnail is cheap and independent of the live
## character. It builds a face_v1 head in its OWN SubViewport in a fixed NEUTRAL pose, so overworld animation
## state cannot bleed into the portrait (separate World3D, no AnimationPlayer ticking it).
##
## Add it to the scene tree (a SubViewport must be in-tree to render), call render_portrait(), and hand the
## returned ViewportTexture to a TextureRect in your card frame. Re-call when face/skin change.
##
## LAYERING: plugin_api/, so the impure ops are injected — register_head_builder() (build the head; default
## loads CharacterStandard.FACE_V1_SCENE) and register_cosmetics_applier() (hair / tint via ff27/PlayerAvatar).
## Face morphs are applied through the shared HumanoidBodyShape (head mesh tagged "face", so only face.*
## channels move it). Degrades to an empty viewport when no head is available.
class_name PortraitRenderer
extends Node

## Default portrait texture size (square; UI can request another). Native fidelity.
const DEFAULT_SIZE: Vector2i = Vector2i(256, 256)
## A retro portrait renders at this vertical resolution before nearest-upscale by the consumer — higher than
## the full-screen body floor (RenderProfile.RETRO_HEIGHT) because a face is small and detail-critical.
const RETRO_PORTRAIT_HEIGHT: int = 128

## Injected: build the head under `parent` and return its root Node3D (with skeleton + face.* blendshapes).
##   Callable(parent: Node3D) -> Node3D
static var _head_builder: Callable = Callable()
## Injected: apply skin/cosmetics (hair, tint) to the head model.  Callable(head_root: Node3D, skin: Dictionary)
static var _cosmetics_applier: Callable = Callable()

var _viewport: SubViewport
var _camera: Camera3D
var _head_root: Node3D
var _retro: bool = false


static func register_head_builder(c: Callable) -> void:
	_head_builder = c


static func register_cosmetics_applier(c: Callable) -> void:
	_cosmetics_applier = c


func _ready() -> void:
	_build_viewport()


## Renders a portrait from `portrait_inputs` ({ "face": MorphSet, "skin": Dictionary }) at `size`, returning
## the ViewportTexture (re-rendered into the same texture each call, so a cached reference stays valid). This
## is the IFacePortrait entry point. Returns null only if the head can't be built.
func render_portrait(portrait_inputs: Dictionary, size: Vector2i = DEFAULT_SIZE) -> Texture2D:
	if _viewport == null:
		_build_viewport()
	_apply_size(size)
	if not _rebuild_head():
		push_warning("PortraitRenderer: no face_v1 head available (register a head builder or ship the GLB).")
		return null

	# Apply face morphs (head mesh is tagged "face", so body.* are ignored even if present) + skin.
	var face: MorphSet = portrait_inputs.get("face", null)
	var skin: Dictionary = portrait_inputs.get("skin", {})
	if _cosmetics_applier.is_valid():
		_cosmetics_applier.call(_head_root, skin)
	var shape: Dictionary = skin.duplicate(true)
	shape["morphs"] = face.resolved() if face != null else {}
	HumanoidBodyShape.attach(_head_root, shape)

	# Composite a FACE tattoo onto the head so it appears in the portrait (same shared UV atlas as the body,
	# so a tattoo crossing the neck seam reads consistently here too). Baked at the portrait resolution.
	var tattoo: TattooDesign = portrait_inputs.get("tattoo", null)
	if tattoo != null and not tattoo.is_empty() and tattoo.fits_current_body():
		var res: int = _viewport.size.y
		HumanoidSkin.apply_tattoo(_head_root, TattooBaker.bake(tattoo, res))
	else:
		HumanoidSkin.clear_tattoo(_head_root)

	_frame_camera()
	# Render one frame on demand (no per-frame cost, no animation bleed), then hand back the texture.
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	return _viewport.get_texture()


## Switches the portrait between native fidelity and the retro (low-res) read. The consumer applies the
## retro_post shader to the displaying TextureRect (the RenderProfile pattern); this only sets the render
## resolution so the face pixelates at a sensible floor. Re-render after toggling.
func set_retro(enabled: bool) -> void:
	_retro = enabled


# ── Internal ──────────────────────────────────────────────────────────────────────────────────────────

func _build_viewport() -> void:
	_viewport = SubViewport.new()
	_viewport.name = "PortraitViewport"
	_viewport.own_world_3d = true               # isolated world — no overworld lights/animation bleed in.
	_viewport.transparent_bg = true             # composite the portrait over the card frame.
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_viewport.size = DEFAULT_SIZE
	add_child(_viewport)

	# Flat, soft key + ambient fill so the face reads cleanly under any skin tone (no harsh shadow). Shadows
	# stay off (Compatibility budget). A neutral grey ambient keeps colours faithful.
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.55, 0.58)
	env.ambient_light_energy = 1.0
	var world := World3D.new()
	world.environment = env
	_viewport.world_3d = world

	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-25.0, 35.0, 0.0)  # upper-front-left key, portrait-flattering.
	key.light_energy = 1.1
	key.shadow_enabled = false
	_viewport.add_child(key)

	_camera = Camera3D.new()
	_camera.fov = 24.0  # a portrait lens — minimal perspective distortion on the face.
	_viewport.add_child(_camera)


func _apply_size(size: Vector2i) -> void:
	if _retro:
		var aspect: float = float(size.x) / float(maxi(1, size.y))
		_viewport.size = Vector2i(int(round(RETRO_PORTRAIT_HEIGHT * aspect)), RETRO_PORTRAIT_HEIGHT)
	else:
		_viewport.size = size


## Builds the head once (reused across re-renders). Returns false when no head source is available.
func _rebuild_head() -> bool:
	if _head_root != null and is_instance_valid(_head_root):
		return true
	if _head_builder.is_valid():
		var built: Variant = _head_builder.call(_viewport)
		_head_root = built as Node3D
	elif ResourceLoader.exists(CharacterStandard.FACE_V1_SCENE):
		var packed: PackedScene = load(CharacterStandard.FACE_V1_SCENE) as PackedScene
		if packed != null:
			_head_root = packed.instantiate() as Node3D
			if _head_root != null:
				_viewport.add_child(_head_root)
	if _head_root == null:
		return false
	# Tag the head's mesh(es) so HumanoidBodyShape routes only face.* morphs to them.
	for n: Node in _head_root.find_children("*", "MeshInstance3D", true, false):
		(n as MeshInstance3D).set_meta(HumanoidBodyShape.MORPH_NS_META, "face")
	return true


## Frames the camera on the head: looks at the head's AABB centre from the front, distance set so the head
## fills the frame with a little headroom. Uses the rendered meshes' combined bounds (pose is neutral/static).
func _frame_camera() -> void:
	if _head_root == null or _camera == null:
		return
	var aabb: AABB = _combined_aabb(_head_root)
	var centre: Vector3 = aabb.get_center()
	var height: float = maxf(aabb.size.y, 0.1)
	# Distance to fit the head height in the vertical FOV, with ~15% headroom.
	var dist: float = (height * 1.15 * 0.5) / tan(deg_to_rad(_camera.fov) * 0.5)
	_camera.position = centre + Vector3(0.0, 0.0, dist + aabb.size.z * 0.5)
	_camera.look_at(centre, Vector3.UP)


## The combined world AABB of every visible mesh under `root` (the head + neck collar). Empty when none.
static func _combined_aabb(root: Node3D) -> AABB:
	var acc := AABB()
	var first: bool = true
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var box: AABB = mi.global_transform * mi.get_aabb()
		if first:
			acc = box
			first = false
		else:
			acc = acc.merge(box)
	return acc
