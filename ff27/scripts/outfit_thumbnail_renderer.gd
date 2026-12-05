## OutfitThumbnailRenderer — renders a small 3D thumbnail of a wearable item (a skinned outfit's parts, or a
## rigid piece's model GLB) to a cached Texture2D for the Character Creator's Clothing tab.
##
## Mirrors PortraitRenderer's proven pattern: an in-tree SubViewport with its OWN World3D (no overworld
## light/animation bleed), a soft key + ambient fill, an orthographic camera framed on the item's bounds.
## A garment GLB is shown in its authored bind pose (no body needed) — recognisable as "a tunic / boots /
## sword". Renders are cached per item id (ImageTexture copies, so a grid can show many at once), and every
## path degrades to a readable rarity-tinted fallback tile when an item has no renderable mesh.
##
## Usage: add to the tree once, then `await renderer.render_thumbnail(item_id, px)`. Cached ids return
## instantly. Reusable + ff27-scoped (it reads EquipmentData / ItemDatabase).
class_name OutfitThumbnailRenderer
extends Node

## Square thumbnail size in pixels (UI may request another).
const DEFAULT_PX: int = 96

var _viewport: SubViewport = null
var _camera: Camera3D = null
var _content: Node3D = null
## item_id (String) → rendered Texture2D, so each tile keeps its own image and re-opens are instant.
var _cache: Dictionary = {}
## Serialises renders: one shared viewport can only render one item at a time, so concurrent callers
## (a tab firing several row thumbnails at once) take turns rather than racing on the viewport content.
var _busy: bool = false


func _ready() -> void:
	_build_viewport()


## Returns a thumbnail Texture2D for `item_id` at `px` square. Coroutine: it awaits one render frame the first
## time an id is seen (then caches the result). Falls back to a rarity-tinted tile when the item can't render.
func render_thumbnail(item_id: String, px: int = DEFAULT_PX) -> Texture2D:
	if _cache.has(item_id):
		return _cache[item_id]
	if DisplayServer.get_name() == "headless":
		return _fallback_tile(item_id, px)
	if not is_inside_tree():
		return null
	if _viewport == null:
		_build_viewport()
	var tree := get_tree()
	# Take a turn: wait until the shared viewport is free, then claim it (no await between the check and the
	# claim, so cooperative coroutines can't both pass). A cached result may appear while we waited.
	while _busy:
		await tree.process_frame
		if not is_inside_tree():
			return null
		if _cache.has(item_id):
			return _cache[item_id]
	_busy = true

	var paths: Array = _model_paths(item_id)
	if paths.is_empty():
		return _cache_and_return(item_id, _fallback_tile(item_id, px))

	_clear_content()
	var any: bool = false
	for path: String in paths:
		var added: bool = await _add_model(path)
		if not is_inside_tree() or not is_instance_valid(_viewport):
			_busy = false
			return null  # the owning screen freed the renderer while a model loaded
		any = added or any
	if not any:
		return _cache_and_return(item_id, _fallback_tile(item_id, px))

	_viewport.size = Vector2i(px, px)
	if not _frame_camera():
		return _cache_and_return(item_id, _fallback_tile(item_id, px))

	# Render exactly one frame on demand, then copy the result into a standalone ImageTexture so the next
	# item's render can reuse the viewport without overwriting this tile.
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	if not is_inside_tree():
		return null
	var img: Image = _viewport.get_texture().get_image()
	if img == null or img.is_empty():
		return _cache_and_return(item_id, _fallback_tile(item_id, px))
	return _cache_and_return(item_id, ImageTexture.create_from_image(img))


## Drops a cached thumbnail (e.g. after a mod changes an item) so it re-renders next request.
func invalidate(item_id: String) -> void:
	_cache.erase(item_id)


# ── Internal ──────────────────────────────────────────────────────────────────────────────────────────

## Caches the result, releases the shared viewport for the next queued render, and returns. Reached only
## after _busy was claimed, so clearing it here covers every post-claim exit (fallbacks + success).
func _cache_and_return(item_id: String, tex: Texture2D) -> Texture2D:
	_cache[item_id] = tex
	_busy = false
	return tex


## The GLB/GLTF model path(s) that visually represent `item_id`: a skinned outfit's parts, else a rigid
## piece's single `model`. Empty when the item has no mesh (e.g. the procedural helmet / quiver).
func _model_paths(item_id: String) -> Array:
	if EquipmentData.is_skinned(item_id):
		return EquipmentData.parts_for(item_id)
	var entry: Dictionary = EquipmentData.entry_for(item_id)
	var model: String = str(entry.get("model", ""))
	return [model] if model != "" else []


func _build_viewport() -> void:
	_viewport = SubViewport.new()
	_viewport.name = "OutfitThumbViewport"
	_viewport.transparent_bg = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_viewport.size = Vector2i(DEFAULT_PX, DEFAULT_PX)

	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.55, 0.6)
	env.ambient_light_energy = 1.0
	var world := World3D.new()
	world.environment = env
	_viewport.world_3d = world
	# Give the viewport its private scenario before it enters the live scene tree.
	add_child(_viewport)

	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-30.0, 35.0, 0.0)
	key.light_energy = 1.2
	key.shadow_enabled = false
	_viewport.add_child(key)

	_content = Node3D.new()
	_content.name = "Content"
	_viewport.add_child(_content)

	_camera = Camera3D.new()
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_viewport.add_child(_camera)


func _clear_content() -> void:
	if _content == null:
		return
	# Free immediately (not queue_free) so the just-cleared meshes don't linger into this render's frame.
	for c: Node in _content.get_children():
		_content.remove_child(c)
		c.free()


## Instantiates one GLB/GLTF under the content root (PackedScene for imported res://, runtime glTF parse for
## a user:// mod path — mirrors HumanoidCosmetics._instantiate). Returns true when a mesh was added.
## Coroutine: the imported-resource path loads on the ResourceLoader's background thread so a heavy
## garment GLB doesn't stall the frame; the rare user:// mod parse stays synchronous (GLTFDocument
## has no threaded path).
func _add_model(scene_path: String) -> bool:
	if scene_path == "":
		return false
	var inst: Node = null
	if ResourceLoader.exists(scene_path):
		var packed: PackedScene = await ThreadedLoads.load_async(get_tree(), scene_path, "PackedScene") as PackedScene
		if not is_instance_valid(_content):
			return false  # renderer freed while the model loaded
		if packed != null:
			inst = packed.instantiate()
	if inst == null:
		var lower: String = scene_path.to_lower()
		if (lower.ends_with(".glb") or lower.ends_with(".gltf")) and FileAccess.file_exists(scene_path):
			var doc := GLTFDocument.new()
			var state := GLTFState.new()
			if doc.append_from_file(scene_path, state) == OK:
				inst = doc.generate_scene(state)
	if inst == null:
		return false
	_content.add_child(inst)
	return not _content.find_children("*", "MeshInstance3D", true, false).is_empty()


## Frames the orthographic camera on the content's combined AABB from the front (+Z), so the item fills the
## tile with a little margin. Returns false when there is nothing to frame.
func _frame_camera() -> bool:
	var aabb: AABB = _combined_aabb(_content)
	if aabb.size == Vector3.ZERO:
		return false
	var centre: Vector3 = aabb.get_center()
	var extent: float = maxf(maxf(aabb.size.x, aabb.size.y), 0.01)
	_camera.size = extent * 1.25
	_camera.position = centre + Vector3(0.0, 0.0, aabb.size.z * 0.5 + extent + 0.5)
	_camera.look_at(centre, Vector3.UP)
	return true


static func _combined_aabb(root: Node) -> AABB:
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


## A readable fallback tile: a rarity-tinted rounded square (so the UI still reads cleanly when an item has
## no renderable mesh, or a render fails). The slot row / picker draw the item name beside it regardless.
func _fallback_tile(item_id: String, px: int) -> Texture2D:
	var item: Dictionary = ItemDatabase.get_item(item_id)
	var base: Color = ItemDatabase.get_rarity_color(item.get("rarity", 0))
	var img := Image.create(px, px, false, Image.FORMAT_RGBA8)
	var bg := Color(base.r * 0.32 + 0.06, base.g * 0.32 + 0.06, base.b * 0.32 + 0.07, 1.0)
	img.fill(bg)
	# A simple inset border in the rarity colour so tiles read as distinct, framed swatches.
	var border := base
	var m: int = maxi(2, px / 16)
	for x: int in range(px):
		for y: int in range(px):
			if x < m or y < m or x >= px - m or y >= px - m:
				img.set_pixel(x, y, border)
	return ImageTexture.create_from_image(img)
