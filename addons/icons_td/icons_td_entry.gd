# addons/icons_td/icons_td_entry.gd
class_name IconsTDEntry
extends IMiniGame

## Lightweight IMiniGame implementation for the IconsTD tower-defense layer.
## Wraps GameLayerMgr.push_layer() so the plugin integrates with the existing
## layer stack without knowing about core internals. Mirrors IconsAndMinionsEntry.
## Deps: plugin_api/i_mini_game, plugin_api/game_context

const GAME_ID: StringName = &"icons_td"
const SAVE_VERSION: int = 2
const MAIN_SCENE: String = "res://icons_td/scenes/td_main.tscn"

## IconsTD is scoped to Season 25 for now (S26/S27 ignored per design).
const SEASON_FILTER: Array[int] = [Constants.Season.S25]

func get_game_id() -> StringName:
	return GAME_ID


func get_ui_descriptor() -> Dictionary:
	return {
		"currency_id": "doubloons", "currency_label": "Doubloons", "currency_icon": "",
		"display_name": get_display_name(),
		"description": "",
		"icon_hint": get_icon_hint(),
		"dimension_tag": "2D",
		"help_scene_path": "res://icons_td/scripts/ui/td_help_menu.gd",
		"sort_order": 20,
		"achievement_game_id": GAME_ID,
		"settings_game_id": &"td",
		"mod_game_id": GAME_ID,
		"pause_context_ids": [&"td_play"],
		"theme_contexts": [&"icons_td"],
		"dev_game_context": DevCheats.Game.ICONS_TD,
	}


## Optional display metadata for the CyberGIRL MiniGames panel.
func get_display_name() -> String:
	return "IconsTD"


func get_description() -> String:
	# Report live progress so the CyberGIRL entry doubles as a readout: levels cleared,
	# plus the count of S25 Icons unlocked to field as towers.
	return "Levels cleared: %d · Icons: %d" % [_get_levels_cleared(), _get_unlocked_icon_count()]


func get_icon_hint() -> String:
	return "TD"


func get_save_version() -> int:
	return SAVE_VERSION


func load_save(data: Dictionary) -> void:
	var mgr: Node = _get_td_save_mgr()
	if mgr != null and mgr.has_method("deserialize"):
		mgr.deserialize(data)


func extract_save() -> Dictionary:
	var mgr: Node = _get_td_save_mgr()
	if mgr != null and mgr.has_method("serialize"):
		return mgr.serialize()
	return {}


func start(context: GameContext) -> void:
	# Convert GameContext back to the legacy context dict GameLayerMgr expects.
	# IconsTD always plays the S25 pool regardless of the launch context.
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
		push_warning("IconsTDEntry: GameLayerMgr autoload not found")
	return mgr


func _get_td_save_mgr() -> Node:
	return Engine.get_main_loop().root.get_node_or_null("IconsTDSaveManager")


## Number of IconsTD levels the player has cleared (menu blurb numerator).
func _get_levels_cleared() -> int:
	var mgr: Node = _get_td_save_mgr()
	if mgr != null and mgr.has_method("get_cleared_count"):
		return mgr.get_cleared_count()
	return 0


## Distinct S25 Icons the active profile has unlocked — the pool IconsTD draws towers from.
func _get_unlocked_icon_count() -> int:
	var collection: Node = Engine.get_main_loop().root.get_node_or_null("CardCollectionMgr")
	if collection == null or not collection.has_method("get_available_cards"):
		return 0
	var count: int = 0
	for card: CardDefinition in collection.get_available_cards(SEASON_FILTER):
		if card != null and card.card_class == Constants.CardClass.ICON:
			count += 1
	return count
