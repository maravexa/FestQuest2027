## BottomBarController — the hand toggle, the hand count, and the end-turn button.
##
## The "Turn N — X PHASE" readout that used to sit in the centre is gone. In a one-phase turn
## (DRAW → PLAY → END, with combat folded into PLAY) it only ever read "PLAY PHASE", and the turn
## number is already on the board beside the active side's graveyard — so it was a permanent label
## restating something the board says better.
class_name BottomBarController
extends PanelContainer

## Theme context for this widget's text roles (Unified Theme Editor → "Icons TCG — In-Match").
const TEXT_CONTEXT: StringName = &"tcg_play"

signal end_phase_pressed
signal hand_toggle_pressed

## The end-turn button's only caption. See the comment where it is built.
const END_BUTTON_TEXT: String = "END"

var _hand_label: Label = null
var _end_phase_btn: Button = null
var _hand_toggle_btn: Button = null

func _ready() -> void:
	_build_ui()

func _build_ui() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	custom_minimum_size = Vector2(0, 36)

	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.1, 0.15, 0.9)
	style.set_content_margin_all(6)
	style.set_corner_radius_all(3)
	add_theme_stylebox_override("panel", style)

	var hbox: HBoxContainer = HBoxContainer.new()
	hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_theme_constant_override("separation", 4)
	add_child(hbox)

	# Hand toggle — far left
	_hand_toggle_btn = Button.new()
	_hand_toggle_btn.text = "▲ HAND"
	_hand_toggle_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_hand_toggle_btn.custom_minimum_size = Vector2(90, 0)
	_hand_toggle_btn.pressed.connect(func() -> void: hand_toggle_pressed.emit())
	hbox.add_child(_hand_toggle_btn)

	# One spacer, not two: with the centre readout gone there is nothing to centre, so the bar is
	# simply the hand controls at one end and the end-turn button at the other.
	#
	# The turn-clock readout does not live here either — it sits on the board, in the empty square
	# beside the active player's graveyard (see GameBoardController.set_turn_timer), so all three
	# views can tell at a glance which side is acting.
	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(spacer)

	# Hand count
	_hand_label = Label.new()
	_hand_label.text = "Hand: 0/7"
	_hand_label.size_flags_horizontal = Control.SIZE_SHRINK_END
	_hand_label.custom_minimum_size = Vector2(80, 0)
	UITextStandard.attach(_hand_label, UITextStandard.Role.BODY, {"context": TEXT_CONTEXT, "color": Color(0.78, 0.78, 0.84)})
	hbox.add_child(_hand_label)

	# End button — far right. One phase means one thing this button ever does, so it carries one
	# short word rather than a per-phase caption ("End Play" / "End Combat" / "End Turn") that had
	# three spellings for the same press.
	_end_phase_btn = Button.new()
	_end_phase_btn.text = END_BUTTON_TEXT
	_end_phase_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	_end_phase_btn.custom_minimum_size = Vector2(90, 0)
	_end_phase_btn.pressed.connect(func() -> void: end_phase_pressed.emit())
	hbox.add_child(_end_phase_btn)

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

## Shows or hides the END button for the phase. `turn` is unused now that the centre readout is
## gone, but the signature is kept: every caller passes it and the parameter documents that this is
## the per-turn refresh.
func update_phase(_turn: int, phase: Constants.TurnPhase) -> void:
	var interactive: bool = phase == Constants.TurnPhase.PLAY or phase == Constants.TurnPhase.COMBAT
	_end_phase_btn.visible = interactive
	if interactive:
		_end_phase_btn.disabled = false

func update_hand_count(count: int) -> void:
	_hand_label.text = "Hand: %d/%d" % [count, Constants.MAX_HAND_SIZE]

func set_end_phase_visible(p_visible: bool) -> void:
	_end_phase_btn.visible = p_visible

func update_hand_toggle_text(is_expanded: bool) -> void:
	_hand_toggle_btn.text = "▼ HAND" if is_expanded else "▲ HAND"

## Spectators have no hand, so the hand-toggle button is hidden for them.
func set_hand_toggle_visible(p_visible: bool) -> void:
	if _hand_toggle_btn != null:
		_hand_toggle_btn.visible = p_visible
