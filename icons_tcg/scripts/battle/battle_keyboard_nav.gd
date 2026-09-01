## BattleKeyboardNav — the keyboard / controller cursor for an Icons & Minions match.
##
## Owns WHERE the gold selector is and WHAT the direction keys mean right now; it never implements a
## game action itself. Every confirm dispatches the same `CardBattleController` handler a mouse click
## would, so keyboard and mouse cannot drift apart — a rule change lands in one place and both input
## methods inherit it.
##
## THREE MODES, and the difference between them is only which squares the arrows may visit:
##
##   HAND      Nothing selected. ←/→ walk the hand, ↑/↓ expand and collapse the hand panel,
##             confirm picks up the card under the cursor.
##   BOARD     A card is in hand-limbo waiting for a slot or a target. The hand has dropped to half
##             height and the arrows are PINNED to the squares the controller highlighted — you
##             cannot steer the cursor at an illegal target, so confirm is always safe to press.
##   FREEFORM  Toggled with the freeform key. The pin comes off and the cursor roams every square on
##             the board, valid or not, driving the same card preview a mouse hover would. Confirm
##             opens that square's detail (card panel, graveyard viewer, deck panel, player stats).
##
## Freeform is a look-around mode, not a play mode: it is available whenever the board is, including
## the opponent's turn, which is the point — a controller player needs some way to read the board
## while the AI moves.
class_name BattleKeyboardNav
extends RefCounted

## Which set of squares the arrows are currently walking.
enum Zone { NONE, HAND, BOARD }

## How heavily off-axis drift is punished when choosing the next square in a direction. At 2.0 a
## candidate one column sideways has to be twice as close as a straight-ahead one to win, which keeps
## vertical movement in a column without making a diagonal step impossible when the column runs out.
const PERPENDICULAR_PENALTY: float = 2.0

## Minimum on-axis separation (px) for a square to count as "in that direction" at all. Guards
## against same-row neighbours whose centres differ by a rounding error.
const AXIS_EPSILON: float = 1.0

var _bc: CardBattleController
var _cursor: BattleCursorOverlay = null

var zone: int = Zone.NONE
## True while the arrows are unpinned from the hand / target set and roaming the whole board.
var freeform: bool = false
var hand_index: int = 0
## The focused board cell descriptor from GameBoardController.get_focus_cells(); empty when the
## cursor is in the hand or parked.
var _cell: Dictionary = {}

func _init(bc: CardBattleController) -> void:
	_bc = bc

func attach_cursor(cursor: BattleCursorOverlay) -> void:
	_cursor = cursor

# ---------------------------------------------------------------------------
# Input entry points — each returns true when it consumed the press
# ---------------------------------------------------------------------------

## A direction press. `dir` is one of the four unit vectors in screen space (y+ is down).
func handle_direction(dir: Vector2i) -> bool:
	if not _board_ready():
		return false
	# The first direction press only summons the cursor. Moving as well would jump the selector a
	# square away from wherever the player expected it to appear.
	if zone == Zone.NONE:
		_engage()
		return true

	if freeform:
		return _step_board(dir, _bc._game_board.get_focus_cells())
	if zone == Zone.HAND:
		return _step_hand(dir)
	return _step_board(dir, _target_cells())

## The confirm press (select / lock in / open details).
func handle_select() -> bool:
	if not _board_ready():
		return false
	if zone == Zone.NONE:
		_engage()
		return true
	if freeform:
		return _confirm_freeform()
	if zone == Zone.HAND:
		return _confirm_hand()
	return _confirm_board()

## The stance press — flips the focused creature between ATTACK and DEFENSE. Dispatches the same
## controller handler a right-click (and a touch long-press) lands on, so the stance rules — which
## states allow a flip, the burrow exemption, the arrow-preview re-check — stay in one place.
##
## Only ever meaningful on one of the player's own occupied squares; the handler itself rejects
## anything else, but a press that cannot flip anything is left unconsumed rather than swallowed.
func handle_stance() -> bool:
	if not _board_ready():
		return false
	# Same rule the direction and confirm keys follow: the first press only summons the cursor.
	if zone == Zone.NONE:
		_engage()
		return true
	if _cell.is_empty() or str(_cell["kind"]) != "slot" or not bool(_cell["is_player"]):
		return false
	_bc._on_board_slot_right_clicked(_cell["slot_index"], _cell["is_front_row"], _cell["is_player"])
	return true

## The freeform toggle. Entering parks the cursor on the board (keeping the square it was already on
## when it had one); leaving hands it back to whatever the current selection wants.
func handle_freeform_toggle() -> bool:
	if not _board_ready():
		return false
	freeform = not freeform
	if freeform:
		if _cell.is_empty():
			_focus_cell(_default_board_cell())
		else:
			_focus_cell(_cell)
		_bc.log_hint("Freeform look — arrows roam the board, %s opens a square, %s returns." % [
			_key_label(&"tcg_select"), _key_label(&"tcg_freeform")])
	else:
		_bc.clear_hover_for_nav()
		_resync_after_state_change()
	return true

# ---------------------------------------------------------------------------
# Lifecycle hooks called by CardBattleController
# ---------------------------------------------------------------------------

## A hand card has just been selected and the board is showing its legal squares — pin the cursor to
## the first of them. Called after the controller has finished painting highlights.
func on_targeting_started() -> void:
	if zone == Zone.NONE or freeform:
		return
	var cells: Array[Dictionary] = _target_cells()
	if cells.is_empty():
		return
	zone = Zone.BOARD
	_focus_cell(cells[0])

## A selection was cancelled or committed — the cursor belongs back in the hand.
func on_selection_ended() -> void:
	if zone == Zone.NONE or freeform:
		return
	_return_to_hand()

## The hand or board was rebuilt under the cursor. Re-points it at the equivalent place rather than
## letting it hold a freed node.
func refresh() -> void:
	if zone == Zone.NONE:
		return
	if not _board_ready():
		disengage()
		return
	_resync_after_state_change()

## Drops the cursor entirely (match over, mouse took charge, board torn down).
func disengage() -> void:
	zone = Zone.NONE
	freeform = false
	_cell = {}
	if _cursor != null:
		_cursor.clear()

func is_engaged() -> bool:
	return zone != Zone.NONE

# ---------------------------------------------------------------------------
# Engagement + re-sync
# ---------------------------------------------------------------------------

## Where the cursor appears on the first press: on the hand when there is a hand to act with,
## otherwise on the board.
##
## The hint names the D-PAD rather than "controller" because the left stick does not drive this
## cursor — see CardBattleController._direction_of for why.
func _engage() -> void:
	if _hand_is_actionable():
		_return_to_hand()
		_bc.log_hint("Arrows / d-pad: ←/→ pick a card, ↑/↓ raise and lower the hand, %s selects, %s flips stance, %s frees the cursor." % [
			_key_label(&"tcg_select"), _key_label(&"tcg_stance"), _key_label(&"tcg_freeform")])
		return
	zone = Zone.BOARD
	_focus_cell(_default_board_cell())
	_bc.log_hint("Arrows / d-pad move the cursor, %s flips stance, %s frees the cursor." % [
		_key_label(&"tcg_stance"), _key_label(&"tcg_freeform")])

## Re-points the cursor after the interaction state changed underneath it: onto the live target set
## when one exists, back to the hand when it does not.
func _resync_after_state_change() -> void:
	var cells: Array[Dictionary] = _target_cells()
	if not cells.is_empty():
		zone = Zone.BOARD
		_focus_cell(_nearest_to_current(cells))
		return
	if _hand_is_actionable():
		_return_to_hand()
		return
	zone = Zone.BOARD
	_focus_cell(_nearest_to_current(_bc._game_board.get_focus_cells()))

func _return_to_hand() -> void:
	zone = Zone.HAND
	_cell = {}
	var count: int = _hand_count()
	if count <= 0:
		if _cursor != null:
			_cursor.clear()
		return
	hand_index = clampi(hand_index, 0, count - 1)
	_paint_hand_cursor()

# ---------------------------------------------------------------------------
# HAND zone
# ---------------------------------------------------------------------------

func _step_hand(dir: Vector2i) -> bool:
	# ↑ / ↓ are the hand panel's own expand / collapse while nothing is selected — the one direction
	# pair that is not cursor movement.
	if dir.y != 0:
		_bc.set_hand_expanded(dir.y < 0)
		if dir.y < 0:
			_paint_hand_cursor()
		elif _cursor != null:
			_cursor.clear()  # nothing to point at behind a tucked-away hand
		return true

	var count: int = _hand_count()
	if count <= 0:
		return true
	# The hand is a short strip, so it wraps: from the last card another → returns to the first
	# rather than stalling against an invisible wall.
	hand_index = posmod(hand_index + dir.x, count)
	_paint_hand_cursor()
	_bc.preview_hand_card(hand_index)
	return true

func _confirm_hand() -> bool:
	if not _bc.is_hand_expanded():
		_bc.set_hand_expanded(true)
		_paint_hand_cursor()
		return true
	if _hand_count() <= 0:
		return true
	_bc._on_hand_card_clicked(hand_index)
	# A card that took hold has already moved the cursor to the board: _select_hand_card calls
	# on_targeting_started() once its highlights are painted. Nothing more to do here in that case.
	# The controller may equally have refused the card (unaffordable, wrong phase) and cancelled
	# straight back out, which leaves the cursor in the hand — repaint it, because the cancel path
	# rebuilt the tile it was pointing at.
	if not _bc.has_pending_target_selection():
		_paint_hand_cursor()
	return true

func _paint_hand_cursor() -> void:
	if _cursor == null:
		return
	var card: Control = _bc.hand_card_control(hand_index)
	if card == null:
		_cursor.clear()
		return
	_cursor.set_target(card)

func _hand_count() -> int:
	return _bc.hand_card_count()

## True when there is a hand worth putting a cursor on: the player's own PLAY phase, cards in hand.
func _hand_is_actionable() -> bool:
	return not _bc.is_spectator and not _bc.is_viewer and _hand_count() > 0

# ---------------------------------------------------------------------------
# BOARD zone
# ---------------------------------------------------------------------------

func _step_board(dir: Vector2i, cells: Array[Dictionary]) -> bool:
	if cells.is_empty():
		return true
	if _cell.is_empty():
		_focus_cell(cells[0])
		return true
	var from: Vector2 = _cell_center(_cell)
	var best: Dictionary = {}
	var best_score: float = INF
	for cell: Dictionary in cells:
		if cell["control"] == _cell.get("control"):
			continue
		var to: Vector2 = _cell_center(cell)
		var delta: Vector2 = to - from
		var along: float = delta.x * dir.x + delta.y * dir.y
		if along <= AXIS_EPSILON:
			continue  # behind the cursor, or level with it
		var across: float = absf(delta.y if dir.x != 0 else delta.x)
		var score: float = along + across * PERPENDICULAR_PENALTY
		if score < best_score:
			best_score = score
			best = cell
	if best.is_empty():
		# Nothing that way. In the pinned target set, stepping down off the board's bottom edge is
		# the natural way back to the hand you came from.
		if not freeform and dir.y > 0 and _hand_is_actionable():
			_return_to_hand()
		return true
	_focus_cell(best)
	return true

func _confirm_board() -> bool:
	if _cell.is_empty():
		return true
	_dispatch_cell_click(_cell)
	return true

## Freeform confirm — a request to READ the square, never to play it. The controller's own click
## handlers already open the deck / player / graveyard panels on an idle click, so those reuse the
## same path; a creature slot has no click-to-read equivalent (a mouse gets it from hover) and asks
## the preview panel directly.
func _confirm_freeform() -> bool:
	if _cell.is_empty():
		return true
	if _cell["kind"] == "slot":
		_bc.preview_board_creature(_cell["slot_index"], _cell["is_front_row"], _cell["is_player"])
		return true
	_dispatch_cell_click(_cell)
	return true

func _dispatch_cell_click(cell: Dictionary) -> void:
	match str(cell["kind"]):
		"slot":
			_bc._on_board_slot_clicked(cell["slot_index"], cell["is_front_row"], cell["is_player"])
		"identity":
			_bc._on_identity_clicked(cell["is_player"])
		"deck":
			_bc._on_deck_or_graveyard_clicked(cell["is_player"])
		"graveyard":
			_bc._graveyard_menus.on_graveyard_clicked(cell["is_player"])

func _focus_cell(cell: Dictionary) -> void:
	if cell.is_empty():
		if _cursor != null:
			_cursor.clear()
		return
	_cell = cell
	if _cursor != null:
		_cursor.set_target(cell["control"] as Control)
	# Moving the cursor is the keyboard's hover: it drives the same previews and damage tracers a
	# mouse would, so a controller player sees what a mouse player sees.
	_bc.hover_for_nav(cell)

## The board cells the arrows may visit while a card is waiting for a slot or target: exactly the
## squares the controller has painted as live. Empty when nothing is being targeted.
func _target_cells() -> Array[Dictionary]:
	var highlighted: Array[Control] = _bc._game_board.get_highlighted_controls()
	if highlighted.is_empty():
		return []
	var cells: Array[Dictionary] = []
	for cell: Dictionary in _bc._game_board.get_focus_cells():
		if highlighted.has(cell["control"]):
			cells.append(cell)
	return cells

## Opening position for a cursor arriving on the board with nothing selected: the player's own front
## row, which is where a turn's decisions usually start.
func _default_board_cell() -> Dictionary:
	var cells: Array[Dictionary] = _bc._game_board.get_focus_cells()
	for cell: Dictionary in cells:
		if cell["row"] == 2:
			return cell
	return cells[0] if not cells.is_empty() else {}

## The member of `cells` closest to where the cursor is now — used when the reachable set changes
## under the cursor so it lands somewhere sensible instead of jumping to index 0.
func _nearest_to_current(cells: Array[Dictionary]) -> Dictionary:
	if cells.is_empty():
		return {}
	if _cell.is_empty():
		return cells[0]
	var from: Vector2 = _cell_center(_cell)
	var best: Dictionary = cells[0]
	var best_d: float = INF
	for cell: Dictionary in cells:
		var d: float = _cell_center(cell).distance_squared_to(from)
		if d < best_d:
			best_d = d
			best = cell
	return best

func _cell_center(cell: Dictionary) -> Vector2:
	var control: Control = cell.get("control") as Control
	if control == null or not is_instance_valid(control):
		return Vector2.ZERO
	return control.get_global_rect().get_center()

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _board_ready() -> bool:
	return _bc != null and _bc._game_board != null and is_instance_valid(_bc._game_board)

## The key currently bound to a battle action, for the on-screen hints. Read live so a rebind in the
## Settings popup is reflected in the next hint the player sees.
func _key_label(action: StringName) -> String:
	return MiniGameSettings.get_key_label(&"tcg", action)
