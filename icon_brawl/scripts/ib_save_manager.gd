extends "res://shared/progression/mini_game_profile_store.gd"
## Profile document owns progression; legacy plugin payloads remain recovery input.
const DECK_SIZE: int = 8

func _init() -> void:
	game_id = &"icon_brawl"
	roster_limit = DECK_SIZE
