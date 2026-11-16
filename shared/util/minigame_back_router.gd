extends Node
## Android Back is navigation owned by the visible mini-game, never an implicit quit.
## Owners close their simulation gate synchronously and defer any scene-tree changes.
const OWNER_GROUP := &"minigame_back_owners"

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
		if preload("res://shared/ui/overlay_host.gd").route_system_back(owner.get_viewport()): return
		owner.request_system_pause()
		return
