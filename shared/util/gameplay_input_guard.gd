## Root-mounted dialogs suppress game shortcuts even when siblings of the match view.
## Discover each tree once; subsequent queries inspect only weak modal candidates and focus.
class_name GameplayInputGuard
extends RefCounted

static var _trees: Dictionary = {}

static func blocked(host: Node) -> bool:
	if preload("res://shared/ui/overlay_host.gd").blocked(host): return true
	var focus: Control = host.get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit or focus is SpinBox: return true
	var state: Dictionary = _state(host.get_tree())
	var retained: Array[WeakRef] = []
	var result: bool = false
	for reference: WeakRef in state.modals:
		var modal: Node = reference.get_ref()
		if not is_instance_valid(modal) or modal.is_queued_for_deletion(): continue
		retained.append(reference)
		if modal is CanvasItem and modal.get_viewport() == host.get_viewport() and modal.is_visible_in_tree(): result = true
	state.modals = retained
	return result

static func _state(tree: SceneTree) -> Dictionary:
	var id: int = tree.get_instance_id()
	if _trees.has(id) and _trees[id].tree.get_ref() == tree: return _trees[id]
	var state := {"tree": weakref(tree), "modals": [], "discovery_walks": 1}
	_trees[id] = state
	_collect(tree.root, state)
	tree.node_added.connect(func(node: Node) -> void:
		if _candidate(node): state.modals.append(weakref(node)))
	return state

static func _collect(node: Node, state: Dictionary) -> void:
	if _candidate(node): state.modals.append(weakref(node))
	for child: Node in node.get_children(): _collect(child, state)

static func _candidate(node: Node) -> bool:
	return node.has_meta("blocks_gameplay_input") or node is StyledConfirmDialog or node is StyledPromptDialog or node is DevConsoleController or node is AudioSettingsPopup or node is MiniGameSettingsPopup or node is PauseOverlay or node is ProfileCreatorOverlay or node is ConjureSelectMenu

static func debug_snapshot(host: Node) -> Dictionary:
	var state: Dictionary = _state(host.get_tree())
	return {"discovery_walks": state.discovery_walks, "modal_candidates": state.modals.size()}
