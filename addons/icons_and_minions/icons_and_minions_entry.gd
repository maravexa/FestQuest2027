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

func get_game_id() -> StringName:
	return GAME_ID


## Optional display metadata for the CyberGIRL MiniGames panel.
func get_display_name() -> String:
	return "Icons & Minions"


func get_description() -> String:
	# Report the live card count so the CyberGIRL entry stays accurate as new
	# cards ship, rather than carrying a stale hardcoded total.
	return "Card game — %d cards" % _get_card_count()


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


## Total number of cards currently in the database, used for the menu blurb.
func _get_card_count() -> int:
	var db: Node = Engine.get_main_loop().root.get_node_or_null("CardDatabase")
	if db != null and db.has_method("get_all_cards"):
		return db.get_all_cards().size()
	push_warning("IconsAndMinionsEntry: CardDatabase autoload not found")
	return 0
