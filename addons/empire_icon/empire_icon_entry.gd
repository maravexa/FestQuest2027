# addons/empire_icon/empire_icon_entry.gd
class_name EmpireIconEntry
extends IMiniGame

## Lightweight IMiniGame implementation for the Empire Icon RTS layer.
## Wraps GameLayerMgr.push_layer() so the plugin integrates with the existing layer stack
## without knowing about core internals. Mirrors IconsTDEntry.
## Deps: plugin_api/i_mini_game, plugin_api/game_context

const GAME_ID: StringName = &"empire_icon"
const SAVE_VERSION: int = 1
const MAIN_SCENE: String = "res://empire_icon/scenes/ei_main.tscn"

## Empire Icon is scoped to Season 25 for now (S26/S27 ignored per design).
const SEASON_FILTER: Array[int] = [Constants.Season.S25]

func get_game_id() -> StringName:
	return GAME_ID


func get_ui_descriptor() -> Dictionary:
	return {
		"currency_id": "doubloons", "currency_label": "Doubloons", "currency_icon": "",
		"display_name": get_display_name(),
		"description": "",
		"icon_hint": get_icon_hint(),
		"dimension_tag": "3D",
		"sort_order": 30,
		"achievement_game_id": GAME_ID,
		"settings_game_id": &"empire",
		"help_scene_path": "res://empire_icon/scripts/ui/ei_help_menu.gd",
		"mod_game_id": GAME_ID,
		"pause_context_ids": [&"empire_play"],
		"theme_contexts": [&"empire_icon"],
		"dev_game_context": DevCheats.Game.EMPIRE_ICON,
	}


func get_display_name() -> String:
	return "Empire Icon"


func get_description() -> String:
	# Report live progress: matches won, plus the count of S25 Icons available to field.
	return "Battles won: %d · Icons: %d" % [_get_wins(), _get_unlocked_icon_count()]


func get_icon_hint() -> String:
	return "RTS"


func get_save_version() -> int:
	return SAVE_VERSION


func load_save(data: Dictionary) -> void:
	var mgr: Node = _get_ei_save_mgr()
	if mgr != null and mgr.has_method("deserialize"):
		mgr.deserialize(data)


func extract_save() -> Dictionary:
	var mgr: Node = _get_ei_save_mgr()
	if mgr != null and mgr.has_method("serialize"):
		return mgr.serialize()
	return {}


func start(context: GameContext) -> void:
	# Convert GameContext back to the legacy context dict GameLayerMgr expects.
	# Empire Icon always plays the S25 pool regardless of the launch context.
	var ctx: Dictionary = {
		"season_filter": SEASON_FILTER,
		"launch_mode": context.launch_mode,
	}
	ctx.merge(context.extras)
	var layer_mgr: Node = _get_layer_mgr()
	if layer_mgr != null:
		layer_mgr.push_layer(MAIN_SCENE, ctx)


func suspend() -> void:
	pass  # GameLayerMgr.push_layer handles process_mode internally.


func resume() -> void:
	pass  # GameLayerMgr.pop_layer restores the scene automatically.

# ---------------------------------------------------------------------------
# Internal helpers — use autoload paths, never direct imports
# ---------------------------------------------------------------------------

func _get_layer_mgr() -> Node:
	var mgr: Node = Engine.get_main_loop().root.get_node_or_null("GameLayerMgr")
	if mgr == null:
		push_warning("EmpireIconEntry: GameLayerMgr autoload not found")
	return mgr


func _get_ei_save_mgr() -> Node:
	return Engine.get_main_loop().root.get_node_or_null("EmpireIconSaveManager")


func _get_wins() -> int:
	var mgr: Node = _get_ei_save_mgr()
	if mgr != null and mgr.has_method("get_wins"):
		return mgr.get_wins()
	return 0


## Distinct S25 Icons the active profile has unlocked — the pool Empire Icon draws heroes from.
func _get_unlocked_icon_count() -> int:
	var collection: Node = Engine.get_main_loop().root.get_node_or_null("CardCollectionMgr")
	if collection == null or not collection.has_method("get_available_cards"):
		return 0
	var count: int = 0
	for card: CardDefinition in collection.get_available_cards(SEASON_FILTER):
		if card != null and card.card_class == Constants.CardClass.ICON:
			count += 1
	return count
