## Focused verification for Necromancy's exact graveyard picker contract and its shared UI mode.
##
##   godot --headless --path . --script tools/verify_necromancy_picker.gd -- --no-mods
extends SceneTree

const CoreEnums := preload("res://autoloads/constants/core_enums.gd")
const TCGConst := preload("res://autoloads/constants/tcg_constants.gd")
const MATCH_MANAGER_PATH := "res://icons_tcg/scripts/tcg_match_manager.gd"
const INSTANCE_PATH := "res://icons_tcg/scripts/tcg_card_instance.gd"
const RESOLVER_PATH := "res://icons_tcg/scripts/effects/special_resolver.gd"
const MENU_PATH := "res://icons_tcg/ui/conjure_select_menu.gd"

var _frames: int = 0
var _fails: int = 0
var _card_db: Node
var _mm_script: GDScript
var _instance_script: GDScript
var _resolver: GDScript


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames < 2:
		return false
	_run()
	return true


func _check(label: String, condition: bool) -> void:
	print("  %s %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_fails += 1


func _mk(card_id: StringName, is_player: bool) -> Variant:
	return _instance_script.create_from_definition(_card_db.get_card(card_id), is_player)


func _fresh_match() -> Node:
	var deck: Resource = load("res://shared/data/decks/exotic/mages_guild_elemental_storm.tres")
	var opponent: Resource = load("res://shared/data/decks/exotic/shadow_legion_dark_shadows.tres")
	var personality: Resource = load("res://shared/types/ai_personality.gd").new()
	personality.mode = 0
	personality.difficulty_tier = 2
	var match_manager: Node = _mm_script.new()
	match_manager.ai_action_delay = 0.0
	match_manager.turn_time_limit = 0.0
	match_manager.setup_match(deck, opponent, personality, [CoreEnums.Season.S25], false, 119, false)
	return match_manager


func _fill_front_to_one_slot(match_manager: Node) -> void:
	for i: int in TCGConst.FRONT_ROW_SIZE - 1:
		var body: Variant = _mk(&"sl_pirate_grunt", true)
		match_manager.board_state.place_creature(body, TCGConst.BoardRow.FRONT, i, true)


func _run() -> void:
	_card_db = root.get_node("CardDatabase")
	_mm_script = load(MATCH_MANAGER_PATH)
	_instance_script = load(INSTANCE_PATH)
	_resolver = load(RESOLVER_PATH)
	print("--- verify_necromancy_picker ---")

	var match_manager: Node = _fresh_match()
	_fill_front_to_one_slot(match_manager)
	var own_pick: Variant = _mk(&"mg_novice_flame_mage", true)
	var enemy_pick: Variant = _mk(&"sl_minor_vampire", false)
	var invalid_icon: Variant = _mk(&"mg_arch_mage_mara", false)
	match_manager.board_state.get_graveyard(true).append(own_pick)
	match_manager.board_state.get_graveyard(false).append(enemy_pick)
	match_manager.board_state.get_graveyard(false).append(invalid_icon)
	var necromancy: Variant = _mk(&"sl_special_necromancy", true)
	var result: Dictionary = _resolver.resolve_special(
		necromancy, null, match_manager.board_state, true, [invalid_icon, enemy_pick, own_pick, enemy_pick])
	_check("exact payload raises only the first valid requested Common Minion",
		result.get("targets_hit", []).size() == 1
		and not match_manager.board_state.get_graveyard(false).has(enemy_pick)
		and match_manager.board_state.get_graveyard(true).has(own_pick)
		and match_manager.board_state.get_graveyard(false).has(invalid_icon))
	_check("raised picker body is re-homed as Undead",
		enemy_pick.controller_is_player
		and int(enemy_pick.current_living_type) == int(CoreEnums.LivingType.UNDEAD))

	# Viewer snapshots must carry stable graveyard instance ids for the same payload to cross LAN.
	var next_id: int = 20
	var id_provider := func(card: Variant) -> int:
		if int(card.net_id) <= 0:
			next_id += 1
			card.net_id = next_id
		return int(card.net_id)
	var side_view: Dictionary = match_manager.board_state.build_side_view(true, true, id_provider)
	var all_grave_ids_valid: bool = true
	for grave_view: Dictionary in side_view.get("graveyard", []):
		all_grave_ids_valid = all_grave_ids_valid and int(grave_view.get("inst", 0)) > 0
	_check("graveyard snapshot entries expose stable ids for LAN picker relay", all_grave_ids_valid)

	# Exercise the actual modal mode: source tabs visible, progress title correct, selectable cards
	# are supplied without scanning the full card catalogue.
	var menu: Control = load(MENU_PATH).new()
	root.add_child(menu)
	var defs: Array[CardDefinition] = [own_pick.definition, enemy_pick.definition]
	menu.open_for_necromancy(defs, true, 1, 3)
	_check("Necromancy modal shows staged progress and both graveyard source tabs",
		menu.visible and menu._grave_source_row.visible
		and menu._title_label.text == "Necromancy — choose Common Minions (1/3)")
	menu.queue_free()
	match_manager.free()

	print("--- verify_necromancy_picker %s (%d failures) ---" % [
		"PASSED" if _fails == 0 else "FAILED", _fails])
	quit(0 if _fails == 0 else 1)
