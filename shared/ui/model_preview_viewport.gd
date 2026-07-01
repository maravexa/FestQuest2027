## ModelPreviewViewport — a self-contained 3D model-preview rig for the dev editors.
##
## Every editor that shows a live 3D model (ObjectEditor, ShipBuilderEditor, ClothingEditor,
## BlacksmithEditor, …) used to hand-roll the same rig: a SubViewport with its OWN World3D (so the
## overworld's lights / animations never bleed in), a neutral Environment, a key + fill DirectionalLight3D,
## a Camera3D, and a content root the preview model is parented under. This bundles that once.
##
## It extends SubViewportContainer so a consumer just drops it into its layout (inside the preview
## PanelContainer) exactly where the old hand-built SubViewportContainer went, sets `stretch`/size flags as
## usual, and reads back `camera`, `subject_root` and `sub_viewport` to drive its own orbit / framing.
##
## Two ways to use it:
##   • Low-level (interactive orbit editors): read `camera` + `subject_root`, add the model yourself and run
##     your own orbit math against `camera`. This is the drop-in path the interactive editors take.
##   • High-level (static thumbnails / non-orbit consumers): `set_subject(node)` + `frame_camera()` frames a
##     front 3/4-ish view automatically (perspective or orthogonal), mirroring OutfitThumbnailRenderer.
##
## Defaults match the interactive editors (perspective 45° camera, opaque neutral background, MSAA 2×,
## UPDATE_ALWAYS). Call the `set_*` configurators right after `new()` to tweak background / ambient /
## projection / transparency before the first frame.
class_name ModelPreviewViewport
extends SubViewportContainer

## Rig defaults (shared across the editors; only the background / ambient tint tends to differ per editor).
const DEFAULT_BACKGROUND: Color = Color(0.10, 0.11, 0.14)
const DEFAULT_AMBIENT: Color = Color(0.5, 0.52, 0.58)
const DEFAULT_AMBIENT_ENERGY: float = 1.0
const KEY_ROTATION_DEG: Vector3 = Vector3(-45.0, 40.0, 0.0)
const KEY_ENERGY: float = 1.15
const FILL_ROTATION_DEG: Vector3 = Vector3(-20.0, -130.0, 0.0)
const FILL_ENERGY: float = 0.45
const DEFAULT_FOV: float = 45.0

## The internal SubViewport (own World3D). Read-only for consumers that need the raw viewport.
var sub_viewport: SubViewport = null
## The preview camera. Interactive editors position this directly from their own orbit state.
var camera: Camera3D = null
## The content root every preview model is parented under (kept separate from the lights / camera).
var subject_root: Node3D = null

var _environment: Environment = null
var _key_light: DirectionalLight3D = null
var _fill_light: DirectionalLight3D = null


func _init() -> void:
	stretch = true
	_build_rig()


# ── Rig construction ─────────────────────────────────────────────────────────────────────────────────

func _build_rig() -> void:
	sub_viewport = SubViewport.new()
	sub_viewport.name = "PreviewViewport"
	sub_viewport.own_world_3d = true
	sub_viewport.transparent_bg = false
	sub_viewport.msaa_3d = Viewport.MSAA_2X
	sub_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(sub_viewport)

	var we := WorldEnvironment.new()
	_environment = Environment.new()
	_environment.background_mode = Environment.BG_COLOR
	_environment.background_color = DEFAULT_BACKGROUND
	_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_environment.ambient_light_color = DEFAULT_AMBIENT
	_environment.ambient_light_energy = DEFAULT_AMBIENT_ENERGY
	we.environment = _environment
	sub_viewport.add_child(we)

	_key_light = DirectionalLight3D.new()
	_key_light.rotation_degrees = KEY_ROTATION_DEG
	_key_light.light_energy = KEY_ENERGY
	_key_light.shadow_enabled = false
	sub_viewport.add_child(_key_light)

	_fill_light = DirectionalLight3D.new()
	_fill_light.rotation_degrees = FILL_ROTATION_DEG
	_fill_light.light_energy = FILL_ENERGY
	_fill_light.shadow_enabled = false
	sub_viewport.add_child(_fill_light)

	camera = Camera3D.new()
	camera.fov = DEFAULT_FOV
	camera.current = true
	sub_viewport.add_child(camera)

	subject_root = Node3D.new()
	subject_root.name = "PreviewRoot"
	sub_viewport.add_child(subject_root)


# ── Configuration (call right after new(), before the first frame) ─────────────────────────────────────

## Sets the solid background colour (each editor tends to want its own neutral tint).
func set_background_color(color: Color) -> void:
	_environment.background_color = color


## Sets the ambient fill colour + energy.
func set_ambient(color: Color, energy: float = DEFAULT_AMBIENT_ENERGY) -> void:
	_environment.ambient_light_color = color
	_environment.ambient_light_energy = energy


## Switches to a transparent background + clear-colour mode (for a composited thumbnail) or back to solid.
func set_transparent(on: bool) -> void:
	sub_viewport.transparent_bg = on
	_environment.background_mode = Environment.BG_CLEAR_COLOR if on else Environment.BG_COLOR


## Switches the camera between perspective (default) and orthogonal projection.
func set_orthogonal(on: bool) -> void:
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL if on else Camera3D.PROJECTION_PERSPECTIVE


## Sets the viewport's render size (for one-shot thumbnail renders that render to a fixed pixel size).
func set_render_size(px: Vector2i) -> void:
	sub_viewport.size = px


# ── Subject management ─────────────────────────────────────────────────────────────────────────────────

## Reparents `node` under the content root, clearing whatever was there. `null` just clears. Freed children
## are removed immediately (not queue_free) so a just-cleared model never lingers into the next render.
func set_subject(node: Node3D) -> void:
	clear_subject()
	if node != null:
		subject_root.add_child(node)


## Removes + frees every child of the content root (immediate, so nothing lingers a frame).
func clear_subject() -> void:
	if subject_root == null:
		return
	for child: Node in subject_root.get_children():
		subject_root.remove_child(child)
		child.free()


## The world-space merged AABB of the subject's meshes (empty when nothing is framed yet).
func subject_aabb() -> AABB:
	return merged_mesh_aabb(subject_root)


# ── Camera framing (for non-orbit consumers; orbit editors drive `camera` themselves) ──────────────────

## Frames `target` from the front so it fills the viewport with a little margin. `target` may be an AABB, a
## Node (its meshes' merged AABB is used), or null (the current subject). Handles both projections. Returns
## false when there is nothing measurable to frame.
func frame_camera(target: Variant = null, margin: float = 1.25) -> bool:
	var aabb: AABB = _resolve_aabb(target)
	if aabb.size == Vector3.ZERO:
		return false
	var center: Vector3 = aabb.get_center()
	if camera.projection == Camera3D.PROJECTION_ORTHOGONAL:
		var extent: float = maxf(maxf(aabb.size.x, aabb.size.y), 0.01)
		camera.size = extent * margin
		camera.position = center + Vector3(0.0, 0.0, aabb.size.z * 0.5 + extent + 0.5)
	else:
		var diag: float = maxf(aabb.size.length(), 0.01)
		var dist: float = diag * margin
		camera.position = center + Vector3(0.0, 0.0, dist)
		camera.near = maxf(0.01, dist * 0.01)
		camera.far = dist * 4.0 + 100.0
	camera.look_at(center, Vector3.UP)
	return true


func _resolve_aabb(target: Variant) -> AABB:
	if target is AABB:
		return target
	if target is Node:
		return merged_mesh_aabb(target as Node)
	return subject_aabb()


## The world-space merged AABB of every MeshInstance3D under `root` (self-contained — no GlbLibrary dep).
static func merged_mesh_aabb(root: Node) -> AABB:
	var acc := AABB()
	var first: bool = true
	if root == null:
		return acc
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
