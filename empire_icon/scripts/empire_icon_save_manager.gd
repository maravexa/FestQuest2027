extends "res://shared/progression/mini_game_profile_store.gd"
## Profile-owned Empire roster and progression with compatible plugin-slot keys.
const HERO_DECK_SIZE: int = 4
signal faction_changed(faction: int)
signal hero_deck_changed(card_ids: Array)

func _init() -> void:
	game_id = &"empire_icon"
	roster_key = "hero_deck"
	roster_limit = HERO_DECK_SIZE
	faction_scoped = true
	hero_rarities_only = true

func get_hero_deck() -> Array[StringName]:
	return get_deck()

func has_hero_deck() -> bool:
	return has_deck()

func set_hero_deck(ids: Array) -> bool:
	return set_deck(ids)

func add_hero(id: StringName) -> bool:
	return add_to_deck(id)

func remove_hero(id: StringName) -> bool:
	return remove_from_deck(id)

func _emit_state() -> void:
	super._emit_state()
	faction_changed.emit(get_faction())
	hero_deck_changed.emit(get_hero_deck())


func _faction_supported(faction: int) -> bool:
	if super._faction_supported(faction): return true
	var library: GDScript = load("res://empire_icon/scripts/ei_library.gd")
	return library.is_known_faction(faction)


func _has_custom_gameplay() -> bool:
	var library: GDScript = load("res://empire_icon/scripts/ei_library.gd")
	return get_faction() not in library.S25_GUILDS or library.has_registered_gameplay_content()
