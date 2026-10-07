extends GameBoardController
## Reuses the production corner-square card flashes and turn clock without a standard TCG board.
const Tile = preload("res://mods/iconic_elements/scripts/card_view.gd")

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
	var tile := Tile.new()
	tile.configure(card.definition.get_meta("iconic_elements", {}))
	tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(tile)
