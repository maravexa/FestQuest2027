## TDPreviewController — owns the IconsTD hover/click info popup for the play field.
##
## TDField used to carry all of this inline: the TDPreviewPopup node, the hover/pinned target
## bookkeeping, hit-testing a tower/creep under the cursor, and parking the popup beside it. That
## is a self-contained concern (what the player is inspecting, not how the board is drawn), so it
## lives here and TDField just forwards cursor + state to it.
##
## Hovering a tower/creep (when no Icon is armed) shows a transient popup; left-clicking one pins it
## until the player clicks elsewhere. The pinned target wins when both are set. The controller never
## captures input — the popup itself is mouse-IGNORE — so placement keeps flowing to the field.
class_name TDPreviewController
extends RefCounted

var _popup: TDPreviewPopup = null
## _hover_target is the tower/creep under the cursor (transient); _pinned_target is one the player
## left-clicked (persists). _popup_shown tracks what the popup currently renders so the static rows
## aren't rebuilt every frame (only a creep's live HP/status refreshes).
var _hover_target: Object = null
var _pinned_target: Object = null
var _popup_shown: Object = null

## Creates the popup (hidden) and parents it under `host` (the TDField). Call once from _ready().
func attach(host: Control) -> void:
	_popup = TDPreviewPopup.new()
	_popup.visible = false
	host.add_child(_popup)

## Pins `entity` (a TDTower / TDEnemy, or null to clear) so its popup stays up until the next click.
func pin(entity: Object) -> void:
	_pinned_target = entity

## Drops both hover + pin (e.g. when an Icon is armed for placement, or the match ends).
func clear() -> void:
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
	var best_d: float = hit_r
	for e: TDEnemy in engine.enemies:
		if not e.is_alive():
			continue
		var d: float = pos.distance_to(e.world_pos)
		if d <= best_d:
			best_d = d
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
	# Re-evaluate the hover target from the live mouse every frame (not just on motion) so a creep
	# that walks under — or out from under — a stationary cursor updates the popup correctly.
	var local_mouse: Vector2 = host.get_local_mouse_position()
	if not card_armed and Rect2(Vector2.ZERO, host.size).has_point(local_mouse):
		_hover_target = entity_at(engine, local_mouse)
	else:
		_hover_target = null
	if not _target_valid(engine, _pinned_target):
		_pinned_target = null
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
	var sz: Vector2 = _popup.get_combined_minimum_size()
	var gap: float = engine.cell_size * 0.5 + 10.0
	var top_margin: float = 8.0
	var bottom_margin: float = host.size.y - 8.0
	# Prefer the right of the target; flip left if it would run off the right edge.
	var px: float = anchor.x + gap
	if px + sz.x > host.size.x - 8.0:
		px = anchor.x - gap - sz.x
	px = clampf(px, 8.0, maxf(8.0, host.size.x - sz.x - 8.0))
	var py: float = clampf(anchor.y - sz.y * 0.5, top_margin, maxf(top_margin, bottom_margin - sz.y))
	_popup.position = Vector2(px, py)
	_popup.size = sz
