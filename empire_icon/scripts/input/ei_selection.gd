## EISelection — marquee box-select + single-click select for the player's units.
##
## Pure logic + a selection set; the match controller feeds it screen positions and the camera,
## and renders the marquee rect on the HUD. Only player-owned units are selectable. Picking uses
## camera.unproject_position (screen projection) so no physics colliders are needed.
class_name EISelection
extends RefCounted

## px drag distance below which a left-release counts as a single click, not a marquee.
const CLICK_THRESHOLD: float = 6.0
## px radius for single-click unit picking.
const PICK_RADIUS: float = 28.0

var selected: Array = []  # EIUnit
var marquee_active: bool = false
var marquee_start: Vector2 = Vector2.ZERO
var marquee_end: Vector2 = Vector2.ZERO


func begin(screen_pos: Vector2) -> void:
	marquee_active = true
	marquee_start = screen_pos
	marquee_end = screen_pos


func drag(screen_pos: Vector2) -> void:
	marquee_end = screen_pos


## Finish a marquee/click. player_units = Array[EIUnit] owned by the player.
func finish(camera: Camera3D, player_units: Array) -> void:
	marquee_active = false
	if camera == null:
		return
	if marquee_start.distance_to(marquee_end) <= CLICK_THRESHOLD:
		_single_pick(camera, player_units)
	else:
		_box_pick(camera, player_units)


func get_marquee_rect() -> Rect2:
	var top_left := Vector2(minf(marquee_start.x, marquee_end.x), minf(marquee_start.y, marquee_end.y))
	var size := (marquee_end - marquee_start).abs()
	return Rect2(top_left, size)


func clear() -> void:
	for u in selected:
		if is_instance_valid(u):
			u.set_selected(false)
	selected.clear()


## Replace the selection with a single unit (used by the Idle Villager button to jump-select).
func select_only(unit) -> void:
	_set_selection([unit] if unit != null else [])


func _set_selection(units: Array) -> void:
	clear()
	for u in units:
		if is_instance_valid(u) and u.is_alive():
			u.set_selected(true)
			selected.append(u)


func _single_pick(camera: Camera3D, player_units: Array) -> void:
	var best = null
	var best_d: float = PICK_RADIUS
	for u in player_units:
		if not is_instance_valid(u) or not u.is_selectable():
			continue
		if camera.is_position_behind(u.global_position):
			continue
		var sp: Vector2 = camera.unproject_position(u.global_position + Vector3(0.0, 0.6, 0.0))
		var d: float = sp.distance_to(marquee_end)
		if d < best_d:
			best_d = d
			best = u
	if best != null:
		_set_selection([best])
	else:
		clear()


func _box_pick(camera: Camera3D, player_units: Array) -> void:
	var rect: Rect2 = get_marquee_rect()
	var hits: Array = []
	for u in player_units:
		if not is_instance_valid(u) or not u.is_selectable():
			continue
		if camera.is_position_behind(u.global_position):
			continue
		var sp: Vector2 = camera.unproject_position(u.global_position + Vector3(0.0, 0.6, 0.0))
		if rect.has_point(sp):
			hits.append(u)
	# Marquee with no hits clears; this matches RTS convention.
	_set_selection(hits)


## Prune freed/garrisoned units from the selection (call when a selected unit may have died or
## entered a garrison — both make it unselectable).
func prune() -> void:
	var alive: Array = []
	for u in selected:
		if is_instance_valid(u) and u.is_selectable():
			alive.append(u)
	selected = alive
