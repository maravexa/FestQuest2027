# addons/icons_and_minions/icons_and_minions_entry.gd
class_name IconsAndMinionsEntry
extends IMiniGame

## Lightweight IMiniGame implementation for the Icons & Minions card game.
## Wraps GameLayerMgr.push_layer() so the plugin integrates with the existing
## layer stack without knowing about core internals.
## Deps: plugin_api/i_mini_game, plugin_api/game_context

const GAME_ID: StringName = &"icons_and_minions"
const SAVE_VERSION: int = 1
const MAIN_SCENE: String = "res://icons_tcg/scenes/tcg_main.tscn"
# Keep these small installed data Resources alive from main-thread registration.
# Pinned Godot leaks a native token when a background-compiled script is their
# first preload owner. Game/menu scenes still load through ThreadedLoads.
const _INSTALLED_DATA = [
	preload("res://icons_tcg/data/recovery_compatibility.tres"),
	preload("res://shared/data/particles/core_spawn_rainbow_orbit.tres"),
]

func get_game_id() -> StringName:
	return GAME_ID


func get_ui_descriptor() -> Dictionary:
	return {
		"currency_id": "doubloons", "currency_label": "Doubloons", "currency_icon": "",
		"display_name": get_display_name(),
		"description": "",
		"icon_hint": get_icon_hint(),
		"dimension_tag": "2D",
		"sort_order": 10,
		"achievement_game_id": &"icons_tcg",
		"settings_game_id": &"tcg",
		"mod_game_id": &"icons_tcg",
		"pause_context_ids": [&"tcg_play"],
		"help_scene_path": "res://icons_tcg/ui/help_menu.gd",
		"credits_scene_path": "res://icons_tcg/ui/about_screen.gd",
		"theme_contexts": [&"core", &"iconic_elements"],
		"dev_game_context": DevCheats.Game.ICONS_MINIONS,
	}


## Optional display metadata for the CyberGIRL MiniGames panel.
func get_display_name() -> String:
	return "Icons & Minions"


func get_description() -> String:
	# Report the player's live progress so the CyberGIRL entry doubles as a
	# progress readout: cards unlocked out of the total in the database, plus
	# the share of achievements earned. Both update as the player progresses.
	return "Cards: %d/%d · Achievements: %d%%" % [
		_get_unlocked_card_count(), _get_total_card_count(), _get_achievement_percent()
	]


func get_icon_hint() -> String:
	return "TCG"


func get_save_version() -> int:
	return SAVE_VERSION


func load_save(data: Dictionary) -> void:
	# Delegate to IconsSaveManager if available; it owns the TCG save state.
	var mgr: Node = _get_icons_save_mgr()
	if mgr != null and mgr.has_method("deserialize"):
		mgr.deserialize(data)


func extract_save() -> Dictionary:
	var mgr: Node = _get_icons_save_mgr()
	if mgr != null and mgr.has_method("serialize"):
		return mgr.serialize()
	return {}


func start(context: GameContext) -> void:
	# Convert GameContext back to the legacy context dict GameLayerMgr expects.
	var ctx: Dictionary = {
		"season_filter": context.season_filter,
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
		push_warning("IconsAndMinionsEntry: GameLayerMgr autoload not found")
	return mgr


func _get_icons_save_mgr() -> Node:
	return Engine.get_main_loop().root.get_node_or_null("IconsSaveManager")


## Total number of cards currently in the database — the denominator of the card
## unlock progress shown in the menu blurb.
func _get_total_card_count() -> int:
	var db: Node = Engine.get_main_loop().root.get_node_or_null("CardDatabase")
	if db != null and db.has_method("get_all_cards"):
		return db.get_all_cards().size()
	push_warning("IconsAndMinionsEntry: CardDatabase autoload not found")
	return 0


## Number of distinct cards the active profile has unlocked — the numerator of the
## card unlock progress shown in the menu blurb (not the total in the game).
func _get_unlocked_card_count() -> int:
	var collection: Node = Engine.get_main_loop().root.get_node_or_null("CardCollectionMgr")
	if collection != null and collection.has_method("get_unique_card_count"):
		return collection.get_unique_card_count()
	push_warning("IconsAndMinionsEntry: CardCollectionMgr autoload not found")
	return 0


## Share of the achievement roster the active profile has unlocked, as a whole percent.
func _get_achievement_percent() -> int:
	var ach: Node = Engine.get_main_loop().root.get_node_or_null("AchievementMgr")
	if ach == null or not ach.has_method("get_total_count"):
		push_warning("IconsAndMinionsEntry: AchievementMgr autoload not found")
		return 0
	var total: int = ach.get_total_count()
	if total <= 0:
		return 0
	return int(round(float(ach.get_unlocked_count()) / float(total) * 100.0))
