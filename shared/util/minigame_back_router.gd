extends Node
## Android Back is navigation owned by the visible mini-game, never an implicit quit.
## Card battles close their simulation gate synchronously before opening Pause.
const OWNER_GROUP := &"minigame_back_owners"
const OverlayHost := preload("res://shared/ui/overlay_host.gd")
var _back_pending := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().quit_on_go_back = false

func _notification(what: int) -> void:
	if what != NOTIFICATION_WM_GO_BACK_REQUEST or not is_inside_tree():
		return
	var owners := get_tree().get_nodes_in_group(OWNER_GROUP)
	owners.reverse()
	for owner: Node in owners:
		if owner.is_queued_for_deletion() or not owner is Control or not owner.is_visible_in_tree():
			continue
		if OverlayHost.route_system_back(owner.get_viewport()): return
		owner.request_system_pause()
		return
	var scene := get_tree().current_scene
	if not scene is Control or not scene.is_visible_in_tree() or not scene.has_method("handle_back"):
		return
	if OverlayHost.route_system_back(scene.get_viewport()) or _back_pending:
		return
	# Window notifications lock the tree. Keep Escape's normal input order after dispatch.
	_back_pending = true
	_route_scene_back.call_deferred(weakref(scene))

func _route_scene_back(expected: WeakRef) -> void:
	_back_pending = false
	var scene := expected.get_ref() as Control
	if scene == null or scene != get_tree().current_scene or not scene.is_visible_in_tree() or scene.is_queued_for_deletion() or OverlayHost.blocked(scene):
		return
	var viewport := scene.get_viewport()
	var event := InputEventKey.new()
	event.keycode = KEY_ESCAPE
	event.pressed = true
	viewport.push_input(event, true)
	# Some standalone menus expose a back hook for their host without a root Escape handler.
	if not viewport.is_input_handled() and scene == get_tree().current_scene:
		scene.handle_back()
