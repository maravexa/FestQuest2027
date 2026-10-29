extends GameBoardController
## Reuses the production corner-square card flashes and turn clock without a standard TCG board.
const Tile = preload("res://mods/iconic_elements/scripts/card_view.gd")
const Timing = preload("res://mods/iconic_elements/scripts/presentation_timing.gd")
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
var _opponent_flash_stack: Array[Control] = []

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func configure_hosts(player_flash: Control, opponent_flash: Control, player_timer: Control, opponent_timer: Control) -> void:
	_player_card_flash_slot = player_flash
	_opp_card_flash_slot = opponent_flash
	_player_timer_slot = player_timer
	_opp_timer_slot = opponent_timer
	_build_turn_timer(true, player_timer)
	_build_turn_timer(false, opponent_timer)

func _build_flash_content(frame: Control, card: TCGCardInstance) -> void:
	_build_flash_presentation(frame, card.definition.get_meta("iconic_elements", {}))

func _build_flash_presentation(frame: Control, data: Dictionary) -> void:
	var tile := Tile.new()
	var shown := data.duplicate(true)
	if int(shown.get("code", 0)) in [1408, 3408]:
		shown["burrowed"] = false
		if shown.get("flags") is Array: shown.flags.erase("burrowed")
		if shown.get("status") is Dictionary: shown.status.erase("burrowed")
	tile.configure(shown)
	tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(tile)

func _flash_hold_duration() -> float: return Timing.flash_hold()
func _flash_fade_duration() -> float: return Timing.flash_fade()

func flash_card(is_player: bool, card: TCGCardInstance) -> void:
	if is_player or _opp_card_flash_slot == null:
		super.flash_card(is_player, card)
		return
	if card == null:
		return
	flash_presentation(Adapter.presentation(card.definition.get_meta("iconic_elements", {})))

func flash_presentation(model: Variant) -> void:
	if model == null or model.hidden or _opp_card_flash_slot == null:
		return
	_opponent_flash_stack = _opponent_flash_stack.filter(func(item: Control) -> bool: return is_instance_valid(item))
	var frame := AspectRatioContainer.new()
	frame.ratio = 1.0
	frame.stretch_mode = AspectRatioContainer.STRETCH_FIT
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.position = Vector2(0, minf(_opponent_flash_stack.size() * Timing.HAND_STEP, 266.0))
	frame.size = Vector2.ONE * Timing.HAND_EDGE
	frame.z_index = _opponent_flash_stack.size()
	_opp_card_flash_slot.add_child(frame)
	_build_flash_presentation(frame, model.payload)
	_opponent_flash_stack.append(frame)
	var tween := create_tween()
	tween.tween_interval(Timing.flash_hold())
	tween.tween_property(frame, "modulate:a", 0.0, Timing.flash_fade())
	tween.tween_callback(func() -> void:
		_opponent_flash_stack.erase(frame)
		if is_instance_valid(frame):
			frame.queue_free())
