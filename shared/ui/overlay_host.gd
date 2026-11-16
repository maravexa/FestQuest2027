extends Node
## Viewport-local presentation ownership. Registration is event driven; gameplay clocks remain
## the caller's responsibility. Layers are allocated only for active overlay surfaces.
const HOST_KEY := &"owned_ui_overlay_host"
const FIRST_LAYER := 300
var _entries: Array[Dictionary] = []
var _owners: Dictionary = {}
var _inspections: Array[WeakRef] = []
var _moving := false
var _redirecting := false
var _focus_pending := false

static func for_viewport(viewport: Viewport) -> Node:
	var existing = viewport.get_meta(HOST_KEY) if viewport.has_meta(HOST_KEY) else null
	if is_instance_valid(existing): return existing
	var host: Node = load("res://shared/ui/overlay_host.gd").new()
	host.name = "OwnedUIOverlays"
	host.process_mode = Node.PROCESS_MODE_ALWAYS
	viewport.set_meta(HOST_KEY, host)
	viewport.add_child.call_deferred(host)
	return host

static func own(surface: Control, modal: bool = true, owner: Node = null, dismiss_on_modal: bool = false) -> void:
	if surface.has_meta(&"overlay_registration"): return
	if owner == null and surface.has_meta(&"overlay_owner"):
		owner = surface.get_meta(&"overlay_owner").get_ref()
	if owner == null: owner = surface.get_parent()
	while owner is CanvasLayer: owner = owner.get_parent()
	if owner == null: return
	surface.set_meta(&"overlay_registration", true)
	if modal: surface.set_meta(&"blocks_gameplay_input", true)
	var host = for_viewport(surface.get_viewport())
	host._register(surface, owner, modal, dismiss_on_modal)

static func watch_inspection(presenter: Node) -> void:
	for_viewport(presenter.get_viewport())._inspections.append(weakref(presenter))

static func release(surface: Control) -> void:
	if not surface.has_meta(&"overlay_registration"): return
	var service = for_viewport(surface.get_viewport())
	var entry: Dictionary = service._entry_for(surface.get_instance_id())
	if entry.is_empty(): return
	var owner = entry.owner.get_ref()
	if not is_instance_valid(owner): return
	service._moving = true
	surface.reparent(owner, false)
	service._moving = false
	service._surface_exiting(entry)
	surface.visibility_changed.disconnect(service._visibility_id.bind(entry.id))
	surface.tree_exiting.disconnect(service._surface_exiting_id.bind(entry.id))
	surface.remove_meta(&"overlay_registration")

static func blocked(host: Node) -> bool:
	var service = host.get_viewport().get_meta(HOST_KEY) if host.get_viewport().has_meta(HOST_KEY) else null
	return is_instance_valid(service) and service.top_modal() != null

static func route_system_back(viewport: Viewport) -> bool:
	var service = viewport.get_meta(HOST_KEY) if viewport.has_meta(HOST_KEY) else null
	if not is_instance_valid(service): return false
	var modal = service.top_modal()
	if modal == null: return false
	# Android notifications lock the tree. Use the existing Escape path after dispatch, and
	# coalesce repeated notifications against the same scope.
	if not service.has_meta(&"back_pending"):
		service.set_meta(&"back_pending", true)
		service._dispatch_back.call_deferred(weakref(modal))
	return true

func _dispatch_back(expected: WeakRef) -> void:
	remove_meta(&"back_pending")
	if expected.get_ref() != top_modal(): return
	var event := InputEventKey.new()
	event.keycode = KEY_ESCAPE
	event.pressed = true
	get_viewport().push_input(event, true)

static func is_active(surface: Control) -> bool:
	var service = surface.get_viewport().get_meta(HOST_KEY) if surface.get_viewport().has_meta(HOST_KEY) else null
	return not is_instance_valid(service) or service.top_modal() == null or service.top_modal() == surface or service.top_modal().is_ancestor_of(surface)

func _ready() -> void:
	get_viewport().gui_focus_changed.connect(_focus_changed)

func _register(surface: Control, owner: Node, modal: bool, dismiss_on_modal: bool) -> void:
	var focus := surface.get_viewport().gui_get_focus_owner()
	var entry := {"surface": weakref(surface), "owner": weakref(owner), "modal": modal,
		"owner_id": owner.get_instance_id(), "id": surface.get_instance_id(), "dismiss_on_modal": dismiss_on_modal, "layer": null, "focus": weakref(focus) if focus != null else null, "shown": false}
	_entries.append(entry)
	surface.visibility_changed.connect(_visibility_id.bind(entry.id))
	surface.tree_exiting.connect(_surface_exiting_id.bind(entry.id))
	if not _owners.has(entry.owner_id):
		_owners[entry.owner_id] = weakref(owner)
		owner.tree_exiting.connect(_owner_exiting_id.bind(entry.owner_id))
		if owner is CanvasItem: owner.visibility_changed.connect(_owner_visibility_id.bind(entry.owner_id))
	_attach.call_deferred(entry)

func _attach(entry: Dictionary) -> void:
	var surface = entry.surface.get_ref()
	var owner = entry.owner.get_ref()
	if not is_instance_valid(surface) or not is_instance_valid(owner) or not owner.is_inside_tree(): return
	var layer := CanvasLayer.new()
	layer.name = "OwnedOverlayCanvas"
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	owner.add_child(layer)
	entry.layer = layer
	_moving = true
	surface.reparent(layer, false)
	_moving = false
	_seal_wheel_boundary(surface)
	_visibility(entry)

func _seal_wheel_boundary(node: Node) -> void:
	# STOP alone still allows scroll events to pass to ancestors on Godot 4.7.2.
	# ScrollContainers retain their own scrolling; their outgoing boundary is sealed.
	if node is Control: node.mouse_force_pass_scroll_events = false
	for child in node.get_children():
		if child is Control: child.mouse_force_pass_scroll_events = false

func _visibility(entry: Dictionary) -> void:
	if _moving or not is_inside_tree(): return
	var surface = entry.surface.get_ref()
	if not is_instance_valid(surface): return
	var owner = entry.owner.get_ref()
	var shown: bool = surface.visible and not surface.is_queued_for_deletion() and is_instance_valid(owner)
	if owner is CanvasItem: shown = shown and owner.is_visible_in_tree()
	if shown and not entry.shown:
		var focused := get_viewport().gui_get_focus_owner()
		if focused != null and not surface.is_ancestor_of(focused): entry.focus = weakref(focused)
		_entries.erase(entry); _entries.append(entry)
		if entry.modal:
			_retire_inspection()
			# Retire passive inspection belonging to the previous screen/scope.
			for other in _entries.duplicate():
				var passive = other.surface.get_ref()
				if other.dismiss_on_modal and is_instance_valid(passive):
					var presenter = other.owner.get_ref()
					if is_instance_valid(presenter) and presenter.has_method("hide_preview"): presenter.hide_preview()
					else: passive.hide()
	entry.shown = shown
	_order()
	if shown and entry.modal: _ensure_focus.call_deferred()
	elif not shown and entry.modal:
		_retire_inspection()
		_restore_focus.call_deferred(entry)

func _order() -> void:
	var index := 0
	for entry in _entries:
		var surface = entry.surface.get_ref()
		if not is_instance_valid(surface): continue
		if is_instance_valid(entry.layer):
			entry.layer.visible = surface.visible
			entry.layer.layer = FIRST_LAYER + index
		if surface.visible: index += 1

func top_modal() -> Control:
	for i in range(_entries.size()-1, -1, -1):
		var entry: Dictionary = _entries[i]
		var surface = entry.surface.get_ref()
		if entry.modal and is_instance_valid(surface) and surface.is_inside_tree() and surface.is_visible_in_tree() and not surface.is_queued_for_deletion(): return surface
	return null

func _focus_changed(control: Control) -> void:
	if _redirecting: return
	var modal := top_modal()
	if modal != null and control != modal and not modal.is_ancestor_of(control) and not _focus_pending:
		_focus_pending = true
		_correct_focus.call_deferred()

func _correct_focus() -> void:
	_focus_pending = false
	_ensure_focus()

func _ensure_focus() -> void:
	var modal := top_modal()
	if modal == null: return
	var focused := get_viewport().gui_get_focus_owner()
	if focused != null and (focused == modal or modal.is_ancestor_of(focused)): return
	var controls: Array[Control] = []
	_focusable(modal, controls)
	if controls.is_empty(): return
	_redirecting = true
	controls[0].grab_focus()
	_redirecting = false

func _focusable(node: Node, result: Array[Control]) -> void:
	if node is Viewport: return
	if node is Control:
		if not node.is_visible_in_tree(): return
		if node.focus_mode != Control.FOCUS_NONE and not (node is BaseButton and node.disabled): result.append(node)
	for child in node.get_children(): _focusable(child, result)

func _input(event: InputEvent) -> void:
	var modal := top_modal()
	if modal == null: return
	_ensure_focus()
	if event.is_action_pressed("ui_focus_next") or event.is_action_pressed("ui_focus_prev"):
		var controls: Array[Control] = []
		_focusable(modal, controls)
		if not controls.is_empty():
			var index := controls.find(get_viewport().gui_get_focus_owner())
			var step := -1 if event.is_action_pressed("ui_focus_prev") else 1
			controls[posmod(index+step, controls.size())].grab_focus()
		get_viewport().set_input_as_handled()

func _restore_focus(entry: Dictionary) -> void:
	var previous = entry.focus.get_ref() if entry.focus != null else null
	var modal := top_modal()
	if is_instance_valid(previous) and previous.is_inside_tree() and previous.is_visible_in_tree() and (modal == null or modal.is_ancestor_of(previous)):
		previous.grab_focus()
	else: _ensure_focus()

func _owner_visibility(entry: Dictionary) -> void:
	var owner = entry.owner.get_ref()
	var surface = entry.surface.get_ref()
	if is_instance_valid(owner) and not owner.is_visible_in_tree() and is_instance_valid(surface): surface.hide()

func _owner_exiting(entry: Dictionary) -> void:
	if _moving: return
	var surface = entry.surface.get_ref()
	if is_instance_valid(surface): surface.queue_free()

func _surface_exiting(entry: Dictionary) -> void:
	if _moving: return
	_entries.erase(entry)
	var owner = entry.owner.get_ref()
	var retained := false
	for other in _entries:
		if other.owner_id == entry.owner_id: retained = true
	if not retained:
		_owners.erase(entry.owner_id)
		if is_instance_valid(owner):
			var exiting := _owner_exiting_id.bind(entry.owner_id)
			var visibility := _owner_visibility_id.bind(entry.owner_id)
			if owner.tree_exiting.is_connected(exiting): owner.tree_exiting.disconnect(exiting)
			if owner is CanvasItem and owner.visibility_changed.is_connected(visibility): owner.visibility_changed.disconnect(visibility)
	if is_instance_valid(entry.layer): entry.layer.queue_free()
	_order()
	if entry.modal:
		_retire_inspection()
		_restore_focus.call_deferred(entry)

func _entry_for(id: int) -> Dictionary:
	for entry in _entries:
		if entry.id == id: return entry
	return {}

func _visibility_id(id: int) -> void:
	var entry := _entry_for(id)
	if not entry.is_empty(): _visibility(entry)

func _owner_exiting_id(id: int) -> void:
	for entry in _entries.duplicate():
		if entry.owner_id == id: _owner_exiting(entry)

func _owner_visibility_id(id: int) -> void:
	for entry in _entries.duplicate():
		if entry.owner_id == id: _owner_visibility(entry)

func _surface_exiting_id(id: int) -> void:
	var entry := _entry_for(id)
	if not entry.is_empty(): _surface_exiting(entry)

func _retire_inspection() -> void:
	var retained: Array[WeakRef] = []
	for reference in _inspections:
		var presenter = reference.get_ref()
		if is_instance_valid(presenter):
			retained.append(reference)
			presenter.cancel_floating_preview()
	_inspections = retained
