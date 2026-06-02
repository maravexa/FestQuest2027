## BottomBarController — turn/phase info and end-phase button.
class_name BottomBarController
extends PanelContainer

signal end_phase_pressed
signal hand_toggle_pressed

var _info_label: Label = null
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
	_hand_toggle_btn.text = "▲ Hand"
	_hand_toggle_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_hand_toggle_btn.custom_minimum_size = Vector2(90, 0)
	_hand_toggle_btn.pressed.connect(func() -> void: hand_toggle_pressed.emit())
	hbox.add_child(_hand_toggle_btn)

	# Left spacer — pushes turn label to center
	var left_spacer: Control = Control.new()
	left_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(left_spacer)

	# Turn/Phase label — centered by equal spacers on both sides
	_info_label = Label.new()
	_info_label.text = "Turn 0 — WAITING"
	_info_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_info_label.add_theme_font_size_override("font_size", 12)
	_info_label.add_theme_color_override("font_color", Color.WHITE)
	hbox.add_child(_info_label)

	# The turn-clock readout no longer lives here — it now sits on the board, in the empty square
	# beside the active player's graveyard (see GameBoardController.set_turn_timer), so all three
	# views can tell at a glance which side is acting.

	# Right spacer — pushes end button to right
	var right_spacer: Control = Control.new()
	right_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(right_spacer)

	# Hand count
	_hand_label = Label.new()
	_hand_label.text = "Hand: 0/7"
	_hand_label.size_flags_horizontal = Control.SIZE_SHRINK_END
	_hand_label.custom_minimum_size = Vector2(80, 0)
	_hand_label.add_theme_font_size_override("font_size", 11)
	_hand_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	hbox.add_child(_hand_label)

	# End Phase button — far right
	_end_phase_btn = Button.new()
	_end_phase_btn.text = "End Phase"
	_end_phase_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	_end_phase_btn.custom_minimum_size = Vector2(110, 0)
	_end_phase_btn.pressed.connect(func() -> void: end_phase_pressed.emit())
	hbox.add_child(_end_phase_btn)

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

func update_phase(turn: int, phase: Constants.TurnPhase) -> void:
	var phase_names: Array[String] = ["DRAW PHASE", "PLAY PHASE", "COMBAT PHASE", "END PHASE"]
	var phase_label: String = phase_names[phase] if phase < phase_names.size() else "UNKNOWN"
	_info_label.text = "Turn %d — %s" % [turn, phase_label]

	# Update button label contextually
	match phase:
		Constants.TurnPhase.PLAY:
			_end_phase_btn.text = "End Play"
			_end_phase_btn.visible = true
			_end_phase_btn.disabled = false
		Constants.TurnPhase.COMBAT:
			_end_phase_btn.text = "End Combat"
			_end_phase_btn.visible = true
			_end_phase_btn.disabled = false
		_:
			_end_phase_btn.visible = false

func update_hand_count(count: int) -> void:
	_hand_label.text = "Hand: %d/%d" % [count, Constants.MAX_HAND_SIZE]

func set_end_phase_visible(p_visible: bool) -> void:
	_end_phase_btn.visible = p_visible

func set_end_phase_label(text: String) -> void:
	_end_phase_btn.text = text

func update_hand_toggle_text(is_expanded: bool) -> void:
	_hand_toggle_btn.text = "▼ Hand" if is_expanded else "▲ Hand"

## Spectators have no hand, so the hand-toggle button is hidden for them.
func set_hand_toggle_visible(p_visible: bool) -> void:
	if _hand_toggle_btn != null:
		_hand_toggle_btn.visible = p_visible
