extends RefCounted
## One owner-scoped resource warmup; never stores scene instances or profile data.
signal settled
var path := ""
var resource: PackedScene
var loading := false
func start(tree: SceneTree, scene_path: String) -> void:
	if loading or resource != null: return
	path = scene_path
	loading = true
	_drain(tree)
func _drain(tree: SceneTree) -> void:
	# Native requests cannot be canceled: retain this small owner until collected exactly once.
	var keep_alive: RefCounted = self
	resource = await ThreadedLoads.load_async(tree,path,"PackedScene") as PackedScene
	loading = false
	settled.emit()
func fetch() -> PackedScene:
	if loading: await settled
	return resource
