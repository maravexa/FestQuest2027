## EIModelThumbnail — renders an Empire Icon building/ship's ACTUAL 3D GLB asset into a small
## off-screen viewport, so the bottom-bar build buttons can show the real model (an isometric view)
## instead of a procedural pictograph.
##
## It IS a fixed-size `SubViewport` (own_world_3d) holding an isometric orthographic camera, even
## ambient + key lighting, and the fitted model centered on the origin. Park it anywhere in the tree
## (a hidden holder node), then assign `get_texture()` to a Button's `icon` (with `expand_icon`). This
## mirrors the proven thumbnail pattern in ff27/scripts/build_mode_controller.gd (render to a sized
## SubViewport, expose its ViewportTexture as the button art) — the previous SubViewportContainer-
## embedded-in-a-Button approach rendered blank.
##
## Fallback-safe: setup_*() returns FALSE (and builds no 3D scene) when the GLB can't load (e.g.
## empire_icon/assets stripped), so the caller can drop back to the EIBuildingIcon pictograph and the
## HUD always renders.
class_name EIModelThumbnail
extends SubViewport

## Render resolution (square) of the off-screen thumbnail. Larger than the on-screen button so the
## downscaled icon stays crisp.
const RENDER_SIZE: int = 128
## Largest model extent (world units) the GLB is fit to, so tall and flat-wide buildings alike sit
## inside one consistent framing box.
const FIT_SIZE: float = 2.0
## Isometric view direction (front / right / above), matching the in-match camera's feel.
const VIEW_DIR: Vector3 = Vector3(0.85, 0.9, 1.0)

var _cam: Camera3D = null
var _model: Node3D = null


func _init() -> void:
	own_world_3d = true
	transparent_bg = true
	msaa_3d = Viewport.MSAA_2X
	# Static models render once after setup; the retained ViewportTexture remains valid.
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	size = Vector2i(RENDER_SIZE, RENDER_SIZE)


## Dress with a building's GLB (faction + level pick the art set, exactly like EIBuilding). Returns
## false (and builds nothing) when the model can't load, so the caller falls back to the pictograph.
## Call AFTER this node is in the tree (so get_texture() is valid).
func setup_building(building_id: StringName, faction: int, level: int) -> bool:
	if not _setup_model(EILibrary.building_model_path(building_id, faction, level)):
		return false
	# Recolor the rendered art to the faction's colors so the build button matches the in-world building.
	EIFactionPainter.paint(_model, faction)
	return true


## Dress with a ship's GLB (light boat / transport / war ship). Returns false when the model can't load.
func setup_ship(ship_id: StringName) -> bool:
	return _setup_model(EILibrary.ship_model_path(ship_id))


func _setup_model(path: String) -> bool:
	var model: Node3D = ModelMeshBuilder.build_fitted(path, 0.0, FIT_SIZE, 1.0) if path != "" else null
	if model == null:
		return false  # no 3D scene built on the fallback path — the caller uses the pictograph instead
	_build_scene()
	_model = model
	add_child(model)
	_frame_camera(model)
	# Defer until the viewport/model enter the rendering tree, including faction painting.
	_request_render.call_deferred()
	return true


## Even ambient (so unlit faces aren't black) plus a single key directional light for a little form,
## and the orthographic iso camera. All direct children of this SubViewport (its own World3D).
func _build_scene() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.0, 0.0, 0.0, 0.0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.74, 0.76, 0.82)
	env.ambient_light_energy = 1.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-50.0, -35.0, 0.0)
	key.light_energy = 1.1
	key.shadow_enabled = false
	add_child(key)

	_cam = Camera3D.new()
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_cam.current = true
	add_child(_cam)


## Aim the orthographic camera at the model's center from the iso direction, sized to the (fitted)
## model's diagonal so the whole thing frames with a little margin regardless of its proportions.
func _frame_camera(model: Node3D) -> void:
	if _cam == null:
		return
	var native: AABB = _local_aabb(model)
	var s: Vector3 = model.scale
	# The model sits at the origin with identity rotation, so its rendered AABB is the native AABB
	# scaled by the fit. Center can be off-origin (GLB pivots often sit at the model's base).
	var center: Vector3 = s * (native.position + native.size * 0.5)
	var span: float = (s * native.size).length()
	span = maxf(span, FIT_SIZE)
	_cam.size = span * 1.08
	var dist: float = span + 6.0
	_cam.position = center + VIEW_DIR.normalized() * dist
	_cam.look_at(center, Vector3.UP)
	_cam.near = 0.05
	_cam.far = dist * 2.0 + 10.0


# ---------------------------------------------------------------------------
# Local AABB (model-relative, pre-root-scale) — mirrors ModelMeshBuilder's fit math without reaching
# into its private helpers, so the thumbnail stays self-contained.
# ---------------------------------------------------------------------------

func _local_aabb(root: Node3D) -> AABB:
	var bounds: AABB = AABB()
	var have: bool = false
	for mi: MeshInstance3D in _collect_meshes(root):
		if mi.mesh == null:
			continue
		var ab: AABB = _relative_xform(root, mi) * mi.get_aabb()
		if have:
			bounds = bounds.merge(ab)
		else:
			bounds = ab
			have = true
	return bounds


func _collect_meshes(node: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if node is MeshInstance3D:
		out.append(node)
	for c: Node in node.get_children():
		out.append_array(_collect_meshes(c))
	return out


## Transform mapping descendant-local space into root-local space (accumulating up to, not including,
## root) so a mesh nested under extra GLB Node3D layers is measured correctly.
func _relative_xform(root: Node3D, descendant: Node3D) -> Transform3D:
	var x: Transform3D = Transform3D.IDENTITY
	var n: Node3D = descendant
	while n != null and n != root:
		x = n.transform * x
		n = n.get_parent() as Node3D
	return x


func _request_render() -> void:
	render_target_update_mode = SubViewport.UPDATE_ONCE
