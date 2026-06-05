## AdminControlBar — the tournament leader's in-match control strip.
##
## The tournament leader holds no hand of cards: instead this bar sits where the player hand
## panel would (same bottom-of-screen slot, same card-shaped widgets and outline styling as
## `HandCard`) and turns each "card" into an admin action/toggle button. The leader referees the
## match from here rather than playing it.
##
## Buttons:
##   - End Phase  -> ends the current PLAY phase (advance to COMBAT) for the active turn
##   - End Turn   -> ends the active player's turn completely
##   - Sandbox    -> toggle; when on, the leader can edit anything on the board (sandbox tools)
##   - End Match  -> force-ends the match and shows the post-match popup
##   - Next       -> advances the screen (post-match popup -> bracket -> next match)
##
## Pure UI: emits signals, owns no game state. The host controller wires these to the match
## manager / screen flow.
class_name AdminControlBar
extends PanelContainer

## Fired for a momentary action button. `action` is one of &"end_phase", &"end_turn",
## &"end_match", &"next".
signal action_pressed(action: StringName)

## Fired when the Sandbox toggle changes.
signal sandbox_toggled(enabled: bool)

## Card outline styling, mirrored from HandCard so the admin bar reads as repurposed hand cards.
const CARD_W: float = 104.0
const CARD_H: float = 146.0  # ~5:7, matching the hand card aspect
const BG_COLOR: Color = Color("#2A2A3E")
const BORDER_IDLE: Color = Color("#444466")
const BORDER_ACTIVE: Color = Color.GOLD
const BORDER_DISABLED: Color = Color("#33333A")

const ACTIONS: Array = [
	{"id": &"end_phase", "label": "End\nPhase", "toggle": false},
	{"id": &"end_turn", "label": "End\nTurn", "toggle": false},
	{"id": &"sandbox", "label": "Sandbox", "toggle": true},
	{"id": &"end_match", "label": "End\nMatch", "toggle": false},
	{"id": &"next", "label": "Next", "toggle": false},
]

var _sandbox_on: bool = false
var _row: HBoxContainer = null
## id(StringName) -> its card PanelContainer, for enable/disable + toggle repaint.
var _cards: Dictionary = {}
## id(StringName) -> enabled bool.
var _enabled: Dictionary = {}

func _ready() -> void:
	_build()

func _build() -> void:
	var bg: StyleBoxFlat = StyleBoxFlat.new()
	bg.bg_color = Color(0.133, 0.133, 0.133, 0.5)  # same translucent panel as the hand area
	bg.set_content_margin_all(6)
	add_theme_stylebox_override("panel", bg)

	_row = HBoxContainer.new()
	_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_row.add_theme_constant_override("separation", 8)
	add_child(_row)

	for action: Dictionary in ACTIONS:
		var id: StringName = action["id"]
		_enabled[id] = true
		var card: PanelContainer = _make_card(id, String(action["label"]))
		_cards[id] = card
		_row.add_child(card)
	_repaint_all()

func _make_card(id: StringName, label_text: String) -> PanelContainer:
	var card: PanelContainer = PanelContainer.new()
	card.custom_minimum_size = Vector2(CARD_W, CARD_H)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.set_meta("admin_id", id)
	card.gui_input.connect(_on_card_input.bind(id))

	var label: Label = Label.new()
	label.set_anchors_preset(Control.PRESET_FULL_RECT)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE  # let clicks reach the card panel
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 16)
	label.add_theme_color_override("font_color", Color.WHITE)
	label.text = label_text
	card.add_child(label)
	return card

func _on_card_input(event: InputEvent, id: StringName) -> void:
	if not (event is InputEventMouseButton):
		return
	var mb: InputEventMouseButton = event as InputEventMouseButton
	if not (mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT):
		return
	if not bool(_enabled.get(id, false)):
		return
	if id == &"sandbox":
		_sandbox_on = not _sandbox_on
		_repaint_card(id)
		sandbox_toggled.emit(_sandbox_on)
	else:
		action_pressed.emit(id)

# ---------------------------------------------------------------------------
# Host-driven state
# ---------------------------------------------------------------------------

## Enables/disables a single control by id (e.g. disable End Phase / End Turn / End Match while
## no match is in progress, leaving Next active on the bracket / post-match screens).
func set_action_enabled(id: StringName, enabled: bool) -> void:
	_enabled[id] = enabled
	_repaint_card(id)

## Convenience: the in-match controls (End Phase / End Turn / End Match) on or off together.
func set_match_controls_enabled(enabled: bool) -> void:
	set_action_enabled(&"end_phase", enabled)
	set_action_enabled(&"end_turn", enabled)
	set_action_enabled(&"end_match", enabled)

func set_next_enabled(enabled: bool) -> void:
	set_action_enabled(&"next", enabled)

func is_sandbox_on() -> bool:
	return _sandbox_on

func set_sandbox(enabled: bool) -> void:
	if _sandbox_on == enabled:
		return
	_sandbox_on = enabled
	_repaint_card(&"sandbox")

# ---------------------------------------------------------------------------
# Painting
# ---------------------------------------------------------------------------

func _repaint_all() -> void:
	for id: StringName in _cards:
		_repaint_card(id)

func _repaint_card(id: StringName) -> void:
	var card: PanelContainer = _cards.get(id, null)
	if card == null:
		return
	var enabled: bool = bool(_enabled.get(id, false))
	var active: bool = id == &"sandbox" and _sandbox_on
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = BG_COLOR if enabled else BG_COLOR.darkened(0.3)
	sb.set_corner_radius_all(3)
	sb.set_border_width_all(3 if active else 2)
	sb.border_color = BORDER_ACTIVE if active else (BORDER_IDLE if enabled else BORDER_DISABLED)
	sb.set_content_margin_all(2)
	card.add_theme_stylebox_override("panel", sb)
	card.modulate = Color.WHITE if enabled else Color(0.6, 0.6, 0.6, 1.0)
