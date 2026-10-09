## Owns field inspection and bounds the non-interactive popup to the available play area.
class_name TDPreviewController
extends RefCounted

var _popup: TDPreviewPopup = null
## _hover_target is the tower/creep under the cursor (transient); _pinned_target is one the player
## left-clicked (persists). _popup_shown tracks what the popup currently renders so the static rows
## aren't rebuilt every frame (only a creep's live HP/status refreshes).
var _hover_target: Object = null
var _pinned_target: Object = null
var _popup_shown: Object = null
var _special_key: String = ""
var _placement_host: WeakRef = null
var _placement_anchor: Vector2 = Vector2.ZERO
var _placement_gap: float = 0.0
var _reflow_pending: bool = false

## Creates the popup (hidden) and parents it under `host` (the TDField). Call once from _ready().
func attach(host: Control) -> void:
	_popup = TDPreviewPopup.new()
	_popup.visible = false
	host.add_child(_popup)
	_popup.minimum_size_changed.connect(_queue_reflow)

## Pins `entity` (a TDTower / TDEnemy, or null to clear) so its popup stays up until the next click.
func pin(entity: Object) -> void:
	_pinned_target = entity

## Drops both hover + pin (e.g. when an Icon is armed for placement, or the match ends).
func clear() -> void:
	_special_key = ""
	_hover_target = null
	_pinned_target = null

## Forces the next refresh() to rebuild the static rows (e.g. after a tower's stance flips).
func invalidate() -> void:
	_popup_shown = null

## The tower or creep under a field-local point, or null. Creeps win when one sits close to the
## cursor (they overlay the path); otherwise the tower occupying that build cell, if any.
func entity_at(engine: TDEngine, pos: Vector2) -> Object:
	if engine == null:
		return null
	var hit_r: float = engine.cell_size * 0.45
	var best_creep: TDEnemy = null
	var best_d_squared: float = hit_r * hit_r
	for e: TDEnemy in engine.enemies:
		if not e.is_alive():
			continue
		var d_squared: float = pos.distance_squared_to(e.world_pos)
		if d_squared <= best_d_squared:
			best_d_squared = d_squared
			best_creep = e
	if best_creep != null:
		return best_creep
	return engine.get_tower_at(engine.world_to_cell(pos))

## Per-frame reconcile against the live pinned/hover target: hides the popup when nothing valid is
## shown (or the match ended / an Icon is armed), rebuilds static rows when the target changes,
## refreshes a shown creep's live HP/status otherwise, and reparks it beside the target.
func refresh(host: Control, engine: TDEngine, card_armed: bool) -> void:
	if _popup == null:
		return
	if not _target_valid(engine, _pinned_target):
		_pinned_target = null
	# Re-evaluate the hover target from the live mouse every frame (not just on motion) so a creep
	# that walks under a stationary cursor updates immediately. A valid pin always wins, so avoid
	# the dense-board hit scan while pinned; unpinning resumes the live query in this same refresh.
	var local_mouse: Vector2 = host.get_local_mouse_position()
	if _pinned_target == null and not card_armed and engine != null and not engine.game_over \
			and Rect2(Vector2.ZERO, host.size).has_point(local_mouse):
		_hover_target = entity_at(engine, local_mouse)
	else:
		_hover_target = null
	if not _target_valid(engine, _hover_target):
		_hover_target = null
	var target: Object = _pinned_target if _pinned_target != null else _hover_target
	if target == null or card_armed or (engine != null and engine.game_over):
		_popup.visible = false
		_popup_shown = null
		return
	_popup.visible = true
	if target != _popup_shown:
		if target is TDTower:
			_popup.display_tower(target as TDTower)
		elif target is TDEnemy:
			_popup.display_creep(target as TDEnemy)
		_popup_shown = target
	elif target is TDEnemy:
		_popup.update_creep_dynamic(target as TDEnemy)
	elif target is TDTower:
		_popup.update_tower_dynamic(target as TDTower)
	_position(host, engine, target)

## True if a tower/creep target is still live on the board (placed tower, alive & marching creep).
func _target_valid(engine: TDEngine, target: Object) -> bool:
	if target == null or engine == null:
		return false
	if target is TDTower:
		return target in engine.towers
	if target is TDEnemy:
		var e: TDEnemy = target as TDEnemy
		return e.is_alive() and e in engine.enemies
	return false

## Parks the popup beside the target's world position, flipping side / clamping so it stays inside
## the play area.
func _position(host: Control, engine: TDEngine, target: Object) -> void:
	var anchor: Vector2 = Vector2.ZERO
	if target is TDTower:
		anchor = (target as TDTower).world_pos
	elif target is TDEnemy:
		anchor = (target as TDEnemy).world_pos
	_place_bounded(host, anchor, engine.cell_size * 0.5 + 10.0)


func show_special(host: Control, card: CardDefinition, info: Dictionary, preview: Dictionary, pos: Vector2) -> void:
	if _popup == null:
		return
	var key: String = str([card.id, info, preview.get("valid"), preview.get("reason"),
		preview.get("needs_destination"), preview.get("enemies", []).size(), preview.get("towers", []).size(), preview.get("base")])
	if key != _special_key:
		_popup.display_special(card, info, preview)
		_special_key = key
	_popup_shown = null
	_popup.visible = true
	_place_bounded(host, pos, 18.0)


func _place_bounded(host: Control, anchor: Vector2, gap: float) -> void:
	_placement_host = weakref(host)
	_placement_anchor = anchor
	_placement_gap = gap
	var sz: Vector2 = _popup.get_combined_minimum_size()
	var available: Vector2 = (host.size - Vector2(16, 16)).max(Vector2.ONE)
	var fit: float = minf(1.0, minf(available.x / maxf(sz.x, 1), available.y / maxf(sz.y, 1)))
	_popup.scale = Vector2.ONE * fit
	var footprint: Vector2 = sz * fit
	var px: float = anchor.x + gap
	if px + footprint.x > host.size.x - 8.0:
		px = anchor.x - gap - footprint.x
	px = clampf(px, 8.0, maxf(8.0, host.size.x - footprint.x - 8.0))
	var py: float = clampf(anchor.y - footprint.y * 0.5, 8.0, maxf(8.0, host.size.y - footprint.y - 8.0))
	_popup.position = Vector2(px, py)
	_popup.size = sz


## Wrapped text settles after container layout; fit again when that changes the minimum.
func _queue_reflow() -> void:
	if _reflow_pending:
		return
	_reflow_pending = true
	_reflow.call_deferred()


func _reflow() -> void:
	_reflow_pending = false
	if _placement_host == null or not is_instance_valid(_popup):
		return
	var host := _placement_host.get_ref() as Control
	if is_instance_valid(host) and _popup.visible:
		_place_bounded(host, _placement_anchor, _placement_gap)
