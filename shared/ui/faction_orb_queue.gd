extends Node
## One CPU compositor at a time; no resource or scene-tree access on the worker.
var _pending: Array[Dictionary] = []
var _thread: Thread
var _target: WeakRef
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
func enqueue(texture: ImageTexture, compose: Callable) -> void:
	_pending.append({"texture": weakref(texture), "compose": compose})
	set_process(true)
func _process(_dt: float) -> void:
	if _thread != null:
		if _thread.is_alive(): return
		var image: Image = _thread.wait_to_finish()
		var texture: ImageTexture = _target.get_ref()
		if texture != null and image != null: texture.update(image)
		_thread = null
		_target = null
	while not _pending.is_empty():
		var job: Dictionary = _pending.pop_front()
		if job.texture.get_ref() == null: continue
		_target = job.texture
		_thread = Thread.new()
		if _thread.start(job.compose) != OK:
			# A platform without worker support still completes the artwork.
			var texture: ImageTexture = _target.get_ref()
			if texture != null: texture.update(job.compose.call())
			_thread = null
			_target = null
		return
	set_process(false)
func _exit_tree() -> void:
	_pending.clear()
	if _thread != null: _thread.wait_to_finish()
