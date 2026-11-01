extends Node
## Shared path-based artwork loading. Widgets own subscriptions, never load queues or caches.
const Loads = preload("res://shared/util/threaded_loads.gd")
const NODE_NAME := "CardArtworkService"
const FINALIZE_BUDGET_US := 2000
static var _shared_instance: Node
var max_inflight := 4
var max_queued := 256
var max_cache_bytes := 96 * 1024 * 1024
var max_cache_entries := 96
var _cache: Dictionary = {}
var _missing: Dictionary = {}
var _jobs: Dictionary = {}
var _subscriptions: Dictionary = {}
var _path_revisions: Dictionary = {}
var _next_token := 0
var _resident_bytes := 0
var _inflight := 0

static func shared() -> Node:
	if is_instance_valid(_shared_instance):
		return _shared_instance
	var tree := Engine.get_main_loop() as SceneTree
	var service := tree.root.get_node_or_null(NODE_NAME)
	if service == null:
		service = load("res://shared/ui/artwork_service.gd").new()
		service.name = NODE_NAME
		# Consumers can request art while their scene's _ready is still mounting children.
		tree.root.add_child.call_deferred(service)
	_shared_instance = service
	return service

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	max_cache_entries = BuildProfile.card_texture_cache_cap()
	max_cache_bytes = BuildProfile.card_texture_cache_bytes()
	set_process(not _jobs.is_empty())

func _key(reference: Dictionary) -> String:
	var path := str(reference.get("path", ""))
	var modified := FileAccess.get_modified_time(path) if not path.begins_with("res://") else 0
	return "%s|%s|%d|%d" % [path, str(reference.get("revision", "")), modified, int(_path_revisions.get(path, 0))]

func _fetch(key: String) -> Texture2D:
	if not _cache.has(key):
		return null
	var entry: Dictionary = _cache[key]
	_cache.erase(key)
	_cache[key] = entry
	return entry.texture

func _store(key: String, path: String, texture: Texture2D) -> void:
	if texture == null:
		_missing[key] = path
		return
	if _cache.has(key):
		_resident_bytes -= int(_cache[key].bytes)
	# Conservative RGBA8 estimate: does not read pixels back from the renderer.
	var bytes := texture.get_width() * texture.get_height() * 4
	_cache.erase(key)
	_cache[key] = {"texture": texture, "bytes": bytes, "path": path}
	_resident_bytes += bytes
	while not _cache.is_empty() and (_resident_bytes > max_cache_bytes or (max_cache_entries > 0 and _cache.size() > max_cache_entries)):
		var oldest: String = _cache.keys()[0]
		_resident_bytes -= int(_cache[oldest].bytes)
		_cache.erase(oldest)

## Positive tokens identify cancellable subscriptions; 0 means immediate delivery.
## -1 reports queue backpressure: retry on a later frame, preserving the placeholder.
func subscribe(reference: Dictionary, owner: Object, apply: Callable, priority := 0) -> int:
	if owner == null or not apply.is_valid():
		return 0
	var supplied := reference.get("texture") as Texture2D
	var path := str(reference.get("path", ""))
	if supplied != null or path.is_empty():
		apply.call(supplied)
		return 0
	var key := _key(reference)
	if _cache.has(key) or _missing.has(key):
		apply.call(_fetch(key))
		return 0
	if not (ResourceLoader.exists(path) if path.begins_with("res://") else FileAccess.file_exists(path)):
		_missing[key] = path
		apply.call(null)
		return 0
	# Backpressure leaves metadata/placeholder visible. Browser consumers retry next frame.
	if not _jobs.has(key) and _jobs.size() - _inflight >= max_queued:
		return -1
	_next_token += 1
	var token := _next_token
	_subscriptions[token] = {"key": key, "owner": weakref(owner), "apply": apply}
	if not _jobs.has(key):
		_jobs[key] = {"path": path, "priority": priority, "started": false, "ready": false, "texture": null, "tokens": []}
	var job: Dictionary = _jobs[key]
	job.priority = maxi(int(job.priority), priority)
	job.tokens.append(token)
	set_process(true)
	return token

## Legacy asynchronous getters have no subscription handle; keep their callback contract under
## backpressure while normal browser consumers own explicit cancellation/retry lifetimes.
var _waiting_deliveries: Dictionary = {}
var _delivery_serial := 0

func deliver(reference: Dictionary, owner: Object, apply: Callable) -> void:
	if owner == null or not apply.is_valid():
		return
	var weak_owner: WeakRef = weakref(owner)
	_delivery_serial += 1
	var delivery_id := _delivery_serial
	_waiting_deliveries[delivery_id] = weak_owner
	if not is_inside_tree():
		await ready
	while weak_owner.get_ref() != null and apply.is_valid():
		if subscribe(reference, weak_owner.get_ref(), apply) >= 0:
			_waiting_deliveries.erase(delivery_id)
			return
		await get_tree().process_frame

	_waiting_deliveries.erase(delivery_id)

func cancel(token: int) -> void:
	if not _subscriptions.has(token):
		return
	var key: String = _subscriptions[token].key
	_subscriptions.erase(token)
	if _jobs.has(key):
		_jobs[key].tokens.erase(token)
		if _jobs[key].tokens.is_empty() and not _jobs[key].started:
			_jobs.erase(key)

func _decode_user(path: String) -> Image:
	var image := Image.new()
	return image if image.load(path) == OK else null

func _user_ready(image: Image, key: String) -> void:
	if not _jobs.has(key):
		return
	_jobs[key].texture = ImageTexture.create_from_image(image) if image != null and not _jobs[key].tokens.is_empty() else null
	_jobs[key].ready = true

func _process(_delta: float) -> void:
	# Remove dead consumers before dispatch. Started ResourceLoader requests still drain once.
	for token: int in _subscriptions.keys():
		var subscription: Dictionary = _subscriptions[token]
		if subscription.owner.get_ref() == null or not subscription.apply.is_valid():
			cancel(token)
	var start := Time.get_ticks_usec()
	var budget := mini(FINALIZE_BUDGET_US, FrameWorkBudget.remaining_us())
	if budget <= 0:
		return
	var deadline := start + budget
	for key: String in _jobs.keys():
		var job: Dictionary = _jobs[key]
		if not job.started:
			continue
		if job.path.begins_with("res://") and not job.ready:
			if not Loads.is_ready(job.path):
				continue
			job.texture = Loads.take_result(job.path) as Texture2D
			job.ready = true
		if job.ready:
			_complete(key)
		if Time.get_ticks_usec() >= deadline:
			break
	var active_paths: Dictionary = {}
	for active: Dictionary in _jobs.values():
		if active.started:
			active_paths[active.path] = true
	while _inflight < max_inflight and Time.get_ticks_usec() < deadline:
		var next := ""
		var priority := -2147483648
		for key: String in _jobs:
			if not _jobs[key].started and not active_paths.has(_jobs[key].path) and int(_jobs[key].priority) > priority:
				# ResourceLoader tasks are keyed by physical path. Drain a previous revision's
				# task before starting another revision of that same file.
				next = key
				priority = int(_jobs[key].priority)
		if next.is_empty():
			break
		var job: Dictionary = _jobs[next]
		job.started = true
		active_paths[job.path] = true
		_inflight += 1
		if not job.path.begins_with("res://"):
			var workers := get_node_or_null("/root/JobSystem")
			if workers != null and workers.has_method("try_submit_streaming"):
				if not workers.try_submit_streaming(_decode_user.bind(job.path), _user_ready.bind(next), 0.0):
					job.started = false
					_inflight -= 1
					break
			else:
				_user_ready(_decode_user(job.path), next)
		elif not Loads.request(job.path, "Texture2D"):
			job.ready = true
	FrameWorkBudget.charge(start)
	set_process(not _jobs.is_empty())

func _complete(key: String) -> void:
	var job: Dictionary = _jobs[key]
	_jobs.erase(key)
	_inflight -= 1
	# Imported textures can finish after their last subscriber leaves. Retain successful results
	# in the bounded LRU so deferred renderer initialization does not race immediate destruction.
	# Canceled raw-image decodes produce no texture and must not become cached missing images.
	if job.texture != null or not job.tokens.is_empty():
		_store(key, job.path, job.texture)
	for token: int in job.tokens:
		var subscription: Dictionary = _subscriptions.get(token, {})
		_subscriptions.erase(token)
		if not subscription.is_empty() and subscription.owner.get_ref() != null and subscription.apply.is_valid():
			subscription.apply.call(job.texture)

## Compatibility for match/detail consumers requiring a texture immediately; shares the same LRU.
func load_now(reference: Dictionary) -> Texture2D:
	var supplied := reference.get("texture") as Texture2D
	var path := str(reference.get("path", ""))
	if supplied != null or path.is_empty():
		return supplied
	var key := _key(reference)
	if _cache.has(key) or _missing.has(key):
		return _fetch(key)
	if not (ResourceLoader.exists(path) if path.begins_with("res://") else FileAccess.file_exists(path)):
		_missing[key] = path
		return null
	var texture: Texture2D
	if not path.begins_with("res://"):
		var image := _decode_user(path)
		texture = ImageTexture.create_from_image(image) if image != null else null
	else:
		texture = load(path) as Texture2D
	_store(key, path, texture)
	return texture

func invalidate_path(path: String) -> void:
	_path_revisions[path] = int(_path_revisions.get(path, 0)) + 1
	for key: String in _cache.keys():
		if _cache[key].path == path:
			_resident_bytes -= int(_cache[key].bytes)
			_cache.erase(key)
	for key: String in _missing.keys():
		if _missing[key] == path:
			_missing.erase(key)
	for token: int in _subscriptions.keys():
		if _jobs[_subscriptions[token].key].path == path:
			cancel(token)

func statistics() -> Dictionary:
	return {"cached": _cache.size(), "bytes": _resident_bytes, "inflight": _inflight,
		"queued": _jobs.size() - _inflight, "subscriptions": _subscriptions.size()}

## Only work owned by a currently visible descendant delays this menu's art milestone.
func visible_work_complete(root: Control) -> bool:
	for subscription: Dictionary in _subscriptions.values():
		if _visible_descendant(subscription.owner.get_ref(), root): return false
	for owner_ref: WeakRef in _waiting_deliveries.values():
		if _visible_descendant(owner_ref.get_ref(), root): return false
	return true

func _visible_descendant(owner: Object, root: Control) -> bool:
	if not owner is Node or not (owner == root or root.is_ancestor_of(owner)): return false
	if not owner is Control: return true
	if not owner.is_visible_in_tree(): return false
	var area: Rect2 = owner.get_global_rect().intersection(root.get_global_rect())
	var ancestor: Node = owner.get_parent()
	while ancestor != null and ancestor != root:
		if ancestor is Control and ancestor.clip_contents: area = area.intersection(ancestor.get_global_rect())
		ancestor = ancestor.get_parent()
	return area.has_area()
