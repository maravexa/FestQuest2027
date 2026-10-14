## ModelThumbnailer — renders a 3D model to a flat ImageTexture for thumbnail grids, either from a model
## FILE (.glb / .gltf, via request) or from a Node3D BUILT on demand (via request_built — e.g. a
## character assembled from cosmetics, which has no file path).
##
## The AssetPickerGrid can LIST 3D models, but a GLB loads as a PackedScene (not a Texture2D), so model
## cells would otherwise render blank. This fills that gap the way Empire Icon's build-button thumbnails
## do — instance the model into an off-screen SubViewport with an iso camera + even lighting — but instead
## of keeping one live viewport per model (a GPU cost that scales with the grid), it renders ONCE, reads
## the frame back into an ImageTexture, frees the model, and parks the viewport. The result is cached by
## path (static, shared across every grid) so re-opening a picker is instant.
##
## Self-contained within shared/: it instances the GLB directly and frames the camera with GlbLibrary's
## merged-AABB helper, so it does NOT reach into ff27's ModelMeshBuilder (the "delete ff27/ and the
## shared layers still work" invariant holds).
##
## Usage:
##   var t := ModelThumbnailer.new(); add_child(t)
##   t.request("res://…/foo.glb", func(tex): if tex: button.icon = tex)
##   t.request_built("character:hero", func(): return build_character(), func(tex): if tex: button.icon = tex)
class_name ModelThumbnailer
extends Node

## Square render resolution. Larger than an on-screen thumbnail so the downscaled icon stays crisp.
const RENDER_SIZE: int = 128
## Iso view direction (front / right / above), matching the EI thumbnail + in-match camera feel.
const VIEW_DIR: Vector3 = Vector3(0.85, 0.9, 1.0)

## path -> ImageTexture, shared across all thumbnailers for the session (the asset tree is static).
static var _cache: Dictionary = {}
const MAX_CACHE_ENTRIES := 96
const MAX_QUEUED := 64
const MAX_ACTIVE := 2
static var _active := 0
var _next_token := 0
var _cancelled: Dictionary = {}
var _active_token := 0

var _viewport: SubViewport = null
var _cam: Camera3D = null
var _root: Node3D = null
var _queue: Array[Dictionary] = []  # {key: String, make: Callable -> Node3D, cb: Callable}
var _busy: bool = false


func _ready() -> void:
	_build_viewport()


## Request a thumbnail for `path`; `cb` is called with a Texture2D (or null on failure), possibly later.
## Cached results return immediately. Requests are rendered one at a time so a big grid never spikes.
func request(path: String, cb: Callable) -> int:
	if path == "":
		cb.call(null)
		return 0
	if _cache.has(path):
		cb.call(_cache[path])
		return 0
	var p: String = path
	# The maker awaits _instance_model (a coroutine — it background-loads the GLB), so the
	# maker itself is a coroutine; _render_job awaits it transitively.
	if _queue.size() >= MAX_QUEUED:
		return -1
	_next_token += 1
	_queue.append({"key": path, "make": func() -> Node3D: return await _instance_model(p), "cb": cb, "token": _next_token})
	_drain()
	return _next_token


## Like request(), but for a model that has no source file — a Node3D BUILT on demand (e.g. a character
## assembled from cosmetics via the avatar pipeline). `key` namespaces the render cache (pass a stable
## per-model string); `build` is invoked once on a cache miss to produce the node to render. Same
## render-once / read-back / free / cache flow as the path-based request.
func request_built(key: String, build: Callable, cb: Callable) -> int:
	if key == "" or not build.is_valid():
		cb.call(null)
		return 0
	if _cache.has(key):
		cb.call(_cache[key])
		return 0
	if _queue.size() >= MAX_QUEUED:
		return -1
	_next_token += 1
	_queue.append({"key": key, "make": build, "cb": cb, "token": _next_token})
	_drain()
	return _next_token


func cancel(token: int) -> void:
	if token <= 0:
		return
	for index: int in range(_queue.size() - 1, -1, -1):
		if int(_queue[index].token) == token:
			_queue.remove_at(index)
	if _active_token == token:
		_cancelled[token] = true

func _process(_delta: float) -> void:
	_drain()

func _exit_tree() -> void:
	_queue.clear()
	if _busy:
		_active = maxi(0, _active - 1)
		_busy = false

func pending() -> int:
	return _queue.size() + int(_busy)

func _build_viewport() -> void:
	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.transparent_bg = true
	_viewport.msaa_3d = Viewport.MSAA_2X
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_viewport.size = Vector2i(RENDER_SIZE, RENDER_SIZE)
	add_child(_viewport)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.0, 0.0, 0.0, 0.0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.74, 0.76, 0.82)
	env.ambient_light_energy = 1.0
	var we := WorldEnvironment.new()
	we.environment = env
	_viewport.add_child(we)

	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-50.0, -35.0, 0.0)
	key.light_energy = 1.1
	key.shadow_enabled = false
	_viewport.add_child(key)

	_cam = Camera3D.new()
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_cam.current = true
	_viewport.add_child(_cam)

	_root = Node3D.new()
	_viewport.add_child(_root)


func _drain() -> void:
	if _busy or _queue.is_empty() or _active >= MAX_ACTIVE or not is_inside_tree():
		return
	_busy = true
	_active += 1
	var job: Dictionary = _queue.pop_front()
	_active_token = int(job.token)
	_render_job(job)


func _render_job(job: Dictionary) -> void:
	var key: String = job["key"]
	var cb: Callable = job["cb"]
	if _cache.has(key):
		_finish(cb, _cache[key])
		return
	var maker: Callable = job["make"]
	var model: Node3D = null
	if maker.is_valid():
		# The maker may be a coroutine (_instance_model background-loads its GLB); awaiting a
		# plain synchronous maker (request_built) just returns its value immediately.
		model = await maker.call() as Node3D
	if not is_inside_tree() or not is_instance_valid(_viewport):
		if is_instance_valid(model):
			model.queue_free()
		return  # picker was freed while the model loaded
	if model == null:
		_finish(cb, null)
		return
	if _cancelled.has(_active_token):
		model.queue_free()
		_finish(cb, null)
		return
	_root.add_child(model)
	_frame_camera(model)
	# Render exactly one frame, then read it back. Two waits guarantee the UPDATE_ONCE frame has drawn.
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	if not is_inside_tree() or not is_instance_valid(_viewport):
		return  # picker was freed mid-render
	var tex: Texture2D = null
	var img: Image = _viewport.get_texture().get_image()
	if img != null:
		tex = ImageTexture.create_from_image(img)
		_cache.erase(key)
		_cache[key] = tex
		while _cache.size() > MAX_CACHE_ENTRIES:
			_cache.erase(_cache.keys()[0])
	if is_instance_valid(model):
		model.queue_free()
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_finish(cb, tex)


func _finish(cb: Callable, tex: Texture2D) -> void:
	if not _busy:
		return
	if not _cancelled.has(_active_token) and cb.is_valid():
		cb.call(tex)
	_cancelled.erase(_active_token)
	_active_token = 0
	_active = maxi(0, _active - 1)
	_busy = false
	# Defer the next drain instead of calling _drain() directly. A cached job finishes synchronously
	# (_render_job hits the cache → _finish with no await), so a direct call here recurses
	# _finish → _drain → _render_job → _finish once per queued cache-hit. On a large model grid whose
	# queue is re-filled while still draining (e.g. a picker rebuild), that cascade runs in a single
	# frame and blows the stack — and frees grid cells out from under in-flight callbacks. Deferring
	# processes each remaining job on a fresh frame/stack, keeping the chain flat.
	_drain.call_deferred()


## Coroutine: the GLB loads on the ResourceLoader's background thread (a big model no longer
## stalls the frame the way the old synchronous load() here did); only instantiate() — cheap
## for a thumbnail-scale model — runs on the main thread.
func _instance_model(path: String) -> Node3D:
	if not ResourceLoader.exists(path):
		return null
	var ps: PackedScene = await ThreadedLoads.load_async(get_tree(), path, "PackedScene") as PackedScene
	if ps == null:
		return null
	var inst: Node = ps.instantiate()
	if inst is Node3D:
		return inst as Node3D
	inst.queue_free()
	return null


## Aim the orthographic camera at the model's centre from the iso direction, sized to its diagonal so
## tall and flat-wide models alike frame with a little margin (mirrors EIModelThumbnail's framing).
func _frame_camera(model: Node3D) -> void:
	var aabb: AABB = GlbLibrary.merged_aabb(model)
	var center: Vector3 = aabb.position + aabb.size * 0.5
	var span: float = maxf(aabb.size.length(), 0.5)
	_cam.size = span * 1.1
	var dist: float = span + 6.0
	_cam.position = center + VIEW_DIR.normalized() * dist
	_cam.look_at(center, Vector3.UP)
	_cam.near = 0.05
	_cam.far = dist * 2.0 + 50.0
