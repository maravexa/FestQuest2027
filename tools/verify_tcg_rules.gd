## verify_tcg_rules.gd — headless check for the Icons TCG rules invariants a compile pass cannot see.
##
##     godot --headless --script tools/verify_tcg_rules.gd
##
## Prints one line per check and exits non-zero on any failure, so it drops into CI as-is. Five
## groups, each guarding a rule that has regressed before:
##
##   1. SPAWN COSTS — support is flat at one point except Common Gear (the potion tier), which is
##      free. Asserted against the real CardDatabase, class by class and rarity by rarity.
##   2. STANCE-AWARE KEYWORDS — the contract in docs/games/icons-tcg/turns-and-combat.md -> "Stance decides when a
##      keyword is live": the ability slot a keyword is printed on decides when it is live, a slot
##      assignment beats the top-level index array, passives are always on, and equipped GEAR is
##      never stance-gated. This is the invariant that broke and let Mages splash in DEFENSE stance.
##   3. SP_DRAIN + AURAS — Mushroom Spirit Taylor's Spore Blight taxes the opponent's spawn-point
##      refresh only while she holds ATTACK stance, and an aura broadcaster switches off when it
##      braces.
##   4. TURN ACTIONS — actionless turns really are actionless, protected defenders expose the face,
##      and playable cards count only when they have a legal destination.
##   5. GEAR BALANCE + RETURN PREVIEW — the knife/melee weapon families, additive stun/dodge,
##      overhealing Mead, and melee counter/pip consequences are all pinned to their card data.
##
## Two engine gotchas this works around (both documented in tools/tcg_sim/README.md):
##   • Autoload names are NOT global identifiers while a --script tool is compiling — the tool IS
##     the main loop, so it compiles before the autoload list is applied. Autoloads are fetched from
##     the tree by name, and engine classes are load()ed at run time.
##   • Autoload _ready() runs AFTER SceneTree._initialize(), so the work happens on a later frame
##     from _process(), not in _initialize().
extends SceneTree

var _frames: int = 0
var _fails: Array[String] = []

func _ok(label: String, got: Variant, want: Variant) -> void:
	if got == want:
		print("  PASS  %-52s = %s" % [label, str(got)])
	else:
		print("  FAIL  %-52s = %s  (want %s)" % [label, str(got), str(want)])
		_fails.append(label)

func _process(_delta: float) -> bool:
	_frames += 1
	if _frames < 3:
		return false
	_test_match_rules()
	_test_costs()
	_test_julia_cost_aura()
	_test_recruit_cost_auras()
	_test_stance_keywords()
	_test_despawn()
	_test_turn_actions()
	_test_trashfighter_weapons_and_return_preview()
	print("")
	print("FAILURES: ", _fails.size() if not _fails.is_empty() else "none")
	for f in _fails:
		print("   ", f)
	quit(1 if not _fails.is_empty() else 0)
	return true


# --- 0. Match-scoped rules ---------------------------------------------------

func _test_match_rules() -> void:
	print("\n=== Match-scoped rules ===")
	var rules_script: GDScript = load("res://shared/types/tcg_match_rules.gd")
	var rules: Resource = load("res://icons_tcg/data/match_rules/default.tres")
	_ok("standard fixed draw", rules.draw_count(0), 1)
	_ok("standard draw stays one with cards held", rules.draw_count(6), 1)
	_ok("standard paid draw buys one card", rules.cards_per_paid_draw, 1)
	_ok("standard paid draw costs one SP", rules.paid_draw_sp_cost, 1)
	_ok("standard ATTACK SHD regen equals base", rules.shield_regen_amount(5, 0), 5)
	_ok("standard DEFENSE SHD regen doubles base", rules.shield_regen_amount(5, 1), 10)
	_ok("zero SHD has one ATTACK recharge before Storm", rules.shield_regen_amount(0, 0), 1)
	_ok("zero SHD has two DEFENSE recharge before Storm", rules.shield_regen_amount(0, 1), 2)
	var disabled_regen: Resource = rules.duplicate(true)
	disabled_regen.attack_shield_regen_rate = 0.0
	_ok("custom zero regen rate stays disabled", disabled_regen.shield_regen_amount(0, 0), 0)
	_ok("standard base HP regen is off", rules.hp_regen_amount(9, 1), 0)
	_ok("standard spawning Icons are enemy-untargetable",
		rules.icons_targetable_while_spawning, false)
	_ok("standard spawning Minions are enemy-untargetable",
		rules.minions_targetable_while_spawning, false)

	var custom: Resource = rules_script.from_dict({
		"draw_mode": 1,
		"max_hand_size": 4,
		"opening_hand_size": 99,
		"deckout_damage": 17,
		"max_turns": 2,
		"spawn_points_per_turn": 6,
		"cards_per_paid_draw": 3,
		"paid_draw_sp_cost": 2,
		"icons_targetable_while_spawning": true,
		"minions_targetable_while_spawning": true,
	})
	_ok("custom refill draw uses available hand space", custom.draw_count(1), 3)
	_ok("opening hand validates against hand limit", custom.opening_hand_size, 4)
	_ok("legacy deck-out override normalizes to fixed five", custom.deckout_damage, 5)
	_ok("legacy turn limit normalizes to unlimited", custom.max_turns, 0)
	_ok("legacy public turn-cap constant denotes unlimited", Constants.TCG_MAX_TURNS, 0)
	_ok("rules dictionary round-trips fixed fatigue", rules_script.from_dict(custom.to_dict()).deckout_damage, 5)
	_ok("rules dictionary round-trips unlimited turns", rules_script.from_dict(custom.to_dict()).max_turns, 0)
	custom.deckout_damage = 99
	custom.max_turns = 1
	_ok("direct property writes cannot change fatigue", custom.deckout_damage, 5)
	_ok("direct property writes cannot impose a turn limit", custom.max_turns, 0)
	_ok("rules dictionary round-trips paid draw count", rules_script.from_dict(custom.to_dict()).cards_per_paid_draw, 3)
	_ok("rules dictionary round-trips paid draw price", rules_script.from_dict(custom.to_dict()).paid_draw_sp_cost, 2)
	_ok("rules dictionary round-trips Icon spawn targetability",
		rules_script.from_dict(custom.to_dict()).icons_targetable_while_spawning, true)
	_ok("rules dictionary round-trips Minion spawn targetability",
		rules_script.from_dict(custom.to_dict()).minions_targetable_while_spawning, true)
	var legacy_path: String = "user://legacy_match_rules_fixture.tres"
	var legacy_file := FileAccess.open(legacy_path, FileAccess.WRITE)
	legacy_file.store_string('[gd_resource type="Resource" script_class="TCGMatchRules" load_steps=2 format=3]\n\n[ext_resource type="Script" path="res://shared/types/tcg_match_rules.gd" id="1"]\n\n[resource]\nscript = ExtResource("1")\ndeckout_damage = 17\nmax_turns = 2\n')
	legacy_file.close()
	var legacy_rules: Resource = ResourceLoader.load(legacy_path, "", ResourceLoader.CACHE_MODE_IGNORE)
	_ok("legacy resource file loads with fixed fatigue", legacy_rules.deckout_damage, 5)
	_ok("legacy resource file cannot restore a turn limit", legacy_rules.max_turns, 0)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(legacy_path))

	var board: Object = load("res://icons_tcg/scripts/tcg_board_state.gd").new()
	var mulligan_script: GDScript = load("res://icons_tcg/scripts/ai/ai_mulligan.gd")
	for tier: int in range(1, 5):
		_ok("tier %d mulligan accepts an empty opening hand" % tier,
			mulligan_script.evaluate_hand(board.player_hand, 0, tier).is_empty(), true)
	board.player_hand.append(_make("tf_scraphopper"))
	for tier: int in range(1, 5):
		_ok("tier %d mulligan keeps the only opening card" % tier,
			mulligan_script.evaluate_hand(board.player_hand, 0, tier), [0])
	board.player_hand.clear()
	board.max_hand_size = custom.max_hand_size
	board.deckout_damage = custom.deckout_damage
	var opening_hp: int = board.player_hp
	var empty_opening: Dictionary = board.draw_cards(true, 7, false)
	_ok("empty opening deal is exempt from fatigue", empty_opening.deckout_damage_taken, 0)
	_ok("empty opening deal preserves player HP", board.player_hp, opening_hp)
	for card_id: String in ["tf_scraphopper", "tf_deer_herd", "tf_rotborn_possum", "tf_armored_wolf", "tf_wild_beast_crispy"]:
		board.player_deck.append(_make(card_id))
	var draw_result: Dictionary = board.draw_cards(true, 5, false)
	_ok("board enforces custom hand limit", draw_result.cards_drawn.size(), 4)
	_ok("opening deal suppresses fatigue", draw_result.deckout_damage_taken, 0)
	var deckout: Dictionary = board.draw_cards(true, 1)
	_ok("successful overflow draw causes no fatigue", deckout.deckout_damage_taken, 0)
	_ok("full-hand draw consumes the last card in deck", board.player_deck.size(), 0)
	_ok("overflow draw preserves the hand limit", board.player_hand.size(), 4)
	_ok("overflow draw goes to the owner's graveyard", board.player_graveyard.size(), 1)
	_ok("overflow draw does not report a card added to hand", deckout.cards_drawn.size(), 0)
	board.player_deck.clear()
	board.player_hp = 20
	board.player_shield = 17
	deckout = board.draw_cards(true, 0)
	_ok("an explicit zero-card request is not a draw attempt", deckout.deckout_damage_taken, 0)
	deckout = board.draw_cards(true, 1)
	_ok("empty deck causes fatigue even with a full hand", deckout.deckout_damage_taken, 5)
	_ok("fatigue subtracts player HP directly", board.player_hp, 15)
	_ok("fatigue leaves identity shield intact", board.player_shield, 17)
	board.player_hand.clear()
	deckout = board.draw_cards(true, 1)
	_ok("subsequent failed draw repeats fixed fatigue", deckout.deckout_damage_taken, 5)
	_ok("repeated fatigue reaches identity HP", board.player_hp, 10)
	board.opponent_hp = 20
	board.opponent_shield = 23
	board.opponent_deck.append(_make("tf_scraphopper"))
	deckout = board.draw_cards(false, 3)
	_ok("partial multi-draw takes the available card", deckout.cards_drawn.size(), 1)
	_ok("partial multi-draw charges fatigue once, not per missing card", deckout.deckout_damage_taken, 5)
	_ok("seat two fatigue bypasses shield", board.opponent_hp, 15)
	_ok("seat two shield survives fatigue", board.opponent_shield, 23)
	board.opponent_deck.append(_make("tf_scraphopper"))
	deckout = board.draw_cards(false, 1)
	_ok("successfully drawing the final card does not cause fatigue", deckout.deckout_damage_taken, 0)
	_ok("final successful draw preserves player HP", board.opponent_hp, 15)
	board.opponent_hp = 3
	board.opponent_shield = 0
	board.damage_player(false, 5)
	board.damage_player(false, 3)
	_ok("committed overkill keeps ticking below zero", board.opponent_hp, -5)
	_ok("first defeated side remains authoritative during overkill", board.get_defeated_side(), 0)

	var paid_rules: Resource = rules_script.from_dict({
		"cards_per_paid_draw": 1,
		"paid_draw_sp_cost": 1,
		"max_hand_size": 4,
	})
	var paid_board: Object = load("res://icons_tcg/scripts/tcg_board_state.gd").new()
	paid_board.max_hand_size = paid_rules.max_hand_size
	for card_id: String in ["tf_scraphopper", "tf_deer_herd", "tf_rotborn_possum"]:
		paid_board.player_deck.append(_make(card_id))
	var paid_manager: Object = load("res://icons_tcg/scripts/tcg_match_manager.gd").new()
	paid_manager.rules = paid_rules
	paid_manager.board_state = paid_board
	paid_manager.match_state = 2 # IN_PROGRESS
	paid_manager.current_phase = Constants.TurnPhase.PLAY
	paid_manager.is_player_turn = true
	paid_manager.active_spawn_points = 6
	_ok("paid draw is legal with SP, deck, and hand room", paid_manager.can_purchase_draw(true), true)
	_ok("paid draw request succeeds", paid_manager.request_purchase_draw(), true)
	_ok("first paid draw costs one SP", paid_manager.active_spawn_points, 5)
	_ok("paid draw adds the configured card count", paid_board.player_hand.size(), 1)
	_ok("second paid draw price rises to two", paid_manager.current_paid_draw_cost(), 2)
	_ok("second paid draw succeeds", paid_manager.request_purchase_draw(), true)
	_ok("second paid draw deducts two SP", paid_manager.active_spawn_points, 3)
	_ok("third paid draw price rises to three", paid_manager.current_paid_draw_cost(), 3)
	_ok("third paid draw succeeds", paid_manager.request_purchase_draw(), true)
	_ok("progressive paid draws spend 1+2+3 SP", paid_manager.active_spawn_points, 0)
	paid_manager.free()

	var shielded: Object = _make("il_royal_guard")
	shielded.stance = Constants.Stance.DEFENSE
	shielded.base_shield = 5
	shielded.current_shield = 0
	shielded.definition = shielded.definition.duplicate(true)
	shielded.definition.defense_ability.shield_modifier = 10
	_ok("DEF regenerates twice SHD including its stance modifier",
		shielded.regenerate_shields(rules.shield_regen_amount(shielded.get_effective_shield(), shielded.stance)), 15)
	shielded.stance = Constants.Stance.ATTACK
	shielded.current_shield = 0
	shielded.element_stacks[Constants.ElementType.STORM] = 2
	_ok("Storm taxes recharge by one per pip", shielded.regenerate_shields(5), 3)
	_ok("Storm limits rate rather than ceiling", shielded.regenerate_shields(5), 2)
	shielded.element_stacks[Constants.ElementType.STORM] = 7
	_ok("negative recharge preview drains shield", shielded.shield_after_regeneration(5), 3)
	_ok("negative recharge drains shield on upkeep", shielded.regenerate_shields(5), -2)
	_ok("negative recharge floors shield at zero", shielded.regenerate_shields(0), -3)
	_ok("shield drain never spills into HP", shielded.current_hp, shielded.max_hp)
	shielded.element_stacks.clear()
	shielded.element_stacks[Constants.ElementType.SHRED] = 5
	_ok("SHRED still blocks recharge at effective ceiling", shielded.regenerate_shields(5), 0)
	shielded.element_stacks.clear()
	shielded.current_shield = 7
	shielded.overshield = 2
	shielded.element_stacks[Constants.ElementType.STORM] = 6
	_ok("negative recharge consumes overshield first", shielded.regenerate_shields(5), -1)
	_ok("drained overshield cannot be regenerated", shielded.overshield, 1)
	shielded.element_stacks.clear()
	_ok("upkeep preserves held shield above its cap", shielded.regenerate_shields(5), 0)

# --- 1. SP costs -------------------------------------------------------------

func _test_costs() -> void:
	print("\n=== SP costs (Gear / Special) ===")
	var db: Node = root.get_node("CardDatabase")
	var metrics: GDScript = load("res://icons_tcg/scripts/stats/tcg_deck_metrics.gd")
	var by_class_rarity: Dictionary = {}
	for card: Variant in db.get_all_cards():
		var key: String = "%d/%d" % [card.card_class, card.rarity]
		if not by_class_rarity.has(key):
			by_class_rarity[key] = metrics.spawn_cost(card)
	# class 2 = GEAR, 3 = SPECIAL; rarity 0=Common 1=Odd 2=Rare 3=Exotic
	_ok("gear  common", by_class_rarity.get("2/0"), 1)
	_ok("gear  odd", by_class_rarity.get("2/1"), 1)
	_ok("gear  rare", by_class_rarity.get("2/2"), 2)
	_ok("gear  exotic", by_class_rarity.get("2/3"), 2)
	# No Common Specials are shipped (the class starts at Odd), so price the rung off the ladder.
	_ok("special common (ladder)", metrics.special_spawn_cost(0), 1)
	_ok("special odd", by_class_rarity.get("3/1"), 1)
	_ok("special rare", by_class_rarity.get("3/2"), 1)
	_ok("special exotic", by_class_rarity.get("3/3"), 1)
	var painted_sp: String = CardTextMarkup.colorize("-1 SP Cost for GEAR")
	_ok("card text highlights SP with the shared gold stat color",
		"color=#%s" % Color(Constants.STAT_COLORS.sp).to_html(false) in painted_sp, true)


func _test_julia_cost_aura() -> void:
	print("\n=== Recycler Julia turn-start Gear discount ===")
	var board: Object = load("res://icons_tcg/scripts/tcg_board_state.gd").new()
	var julia: Object = _make("tf_recycler_julia")
	var gear: Object = _make("tf_jagged_armor")
	board.get_back_row(true)[0] = julia
	_ok("Julia no longer carries Scraphunter",
		julia.has_intrinsic_keyword(&"OVERSHIELD_ON_GEAR_BREAK"), false)
	_ok("Julia carries the Gear price keyword",
		julia.has_intrinsic_keyword(&"SP_COST_REDUCTION_GEAR"), true)
	var manager: Object = load("res://icons_tcg/scripts/tcg_match_manager.gd").new()
	manager.board_state = board

	julia.stance = Constants.Stance.DEFENSE
	board.turn_spawn_cost_reductions[true] = manager._turn_start_cost_reductions(true)
	_ok("DEF turn start snapshots -1 Gear SP",
		board.turn_spawn_cost_reductions[true].get(Constants.CardClass.GEAR, 0), 1)
	_ok("Odd Gear costs zero after captured -1 discount", board.spawn_cost_for(gear, true), 0)
	var effects: Array = manager.get_player_economy_effects(true)
	_ok("Julia price aura is exposed in player effects", effects.size(), 1)
	_ok("Julia effect reports a Gear-scoped SP reduction",
		String((effects[0] as Dictionary).get("scope", "")), "GEAR cost")
	var second_julia: Object = _make("tf_recycler_julia")
	second_julia.stance = Constants.Stance.DEFENSE
	board.get_back_row(true)[1] = second_julia
	board.turn_spawn_cost_reductions[true] = manager._turn_start_cost_reductions(true)
	_ok("two DEF Julias stack the class reduction",
		board.turn_spawn_cost_reductions[true].get(Constants.CardClass.GEAR, 0), 2)
	_ok("stacked Julia popup rows combine their amount",
		(manager.get_player_economy_effects(true)[0] as Dictionary).get("amount", 0), -2)
	board.get_back_row(true)[1] = null

	# Mid-turn stance changes do not rewrite the snapshot.
	julia.stance = Constants.Stance.ATTACK
	_ok("switching to ATK mid-turn keeps the earned discount", board.spawn_cost_for(gear, true), 0)
	board.turn_spawn_cost_reductions[true] = manager._turn_start_cost_reductions(true)
	_ok("next turn beginning in ATK restores normal Gear price", board.spawn_cost_for(gear, true), 1)
	manager.free()


func _test_recruit_cost_auras() -> void:
	print("\n=== Scoped Recruit turn-start discounts ===")
	var board: Object = load("res://icons_tcg/scripts/tcg_board_state.gd").new()
	var manager: Object = load("res://icons_tcg/scripts/tcg_match_manager.gd").new()
	manager.board_state = board
	var rachel: Object = _make("il_empress_rachel")
	var bonehunter: Object = _make("sl_bonehunter_squatch")
	var imperial_minion: Object = _make("il_legion_recruit")
	var imperial_icon: Object = _make("il_empress_rachel")
	var imperial_gear: Object = _make("il_imperial_armor")
	var skeleton: Object = _make("sl_skeleton_warrior")
	var giant_skeleton: Object = _make("sl_giant_skeleton")
	var other_minion: Object = _make("sl_pirate_grunt")

	rachel.stance = Constants.Stance.DEFENSE
	bonehunter.stance = Constants.Stance.DEFENSE
	_ok("Rachel no longer carries generic SP_GAIN", rachel.has_intrinsic_keyword(&"SP_GAIN"), false)
	_ok("Bonehunter no longer carries generic SP_GAIN", bonehunter.has_intrinsic_keyword(&"SP_GAIN"), false)
	board.get_back_row(true)[0] = rachel
	board.get_back_row(true)[1] = bonehunter
	board.turn_spawn_cost_reductions[true] = manager._turn_start_cost_reductions(true)
	_ok("scoped Recruit does not create a class-wide Minion discount",
		board.turn_spawn_cost_reductions[true].get(Constants.CardClass.MINION, 0), 0)
	_ok("Rachel + Bonehunter capture two narrow scopes",
		board.turn_spawn_cost_reduction_scopes[true].size(), 2)
	_ok("Recruit Imperial reduces a Common Imperial Minion to one",
		board.spawn_cost_for(imperial_minion, true), 1)
	_ok("Recruit Imperial does not discount an Imperial Icon",
		board.spawn_cost_for(imperial_icon, true), imperial_icon.get_spawn_cost())
	_ok("Recruit Imperial does not discount Imperial Gear",
		board.spawn_cost_for(imperial_gear, true), imperial_gear.get_spawn_cost())
	_ok("Recruit Skeleton keeps Common Skeleton at one",
		board.spawn_cost_for(skeleton, true), 1)
	_ok("Recruit Skeleton reduces a non-Common Skeleton by one",
		board.spawn_cost_for(giant_skeleton, true), giant_skeleton.get_spawn_cost() - 1)
	_ok("neither Recruit discounts another faction's non-Skeleton Minion",
		board.spawn_cost_for(other_minion, true), other_minion.get_spawn_cost())
	_ok("Recruit discounts are side-local",
		board.spawn_cost_for(imperial_minion, false), imperial_minion.get_spawn_cost())
	var effects: Array = manager.get_player_economy_effects(true)
	_ok("two Recruit effects reach the economy popup", effects.size(), 2)

	# The stance is sampled once at turn start. Moving to ATTACK now leaves this turn's prices alone;
	# beginning the next turn in ATTACK removes both scopes.
	rachel.stance = Constants.Stance.ATTACK
	bonehunter.stance = Constants.Stance.ATTACK
	_ok("mid-turn stance changes keep Recruit Imperial captured",
		board.spawn_cost_for(imperial_minion, true), 1)
	_ok("mid-turn stance changes keep Recruit Skeleton captured",
		board.spawn_cost_for(skeleton, true), 1)
	board.turn_spawn_cost_reductions[true] = manager._turn_start_cost_reductions(true)
	_ok("next turn in ATK restores the Imperial Minion price",
		board.spawn_cost_for(imperial_minion, true), imperial_minion.get_spawn_cost())
	_ok("next turn in ATK restores the Skeleton Minion price",
		board.spawn_cost_for(skeleton, true), skeleton.get_spawn_cost())
	manager.free()

# --- 2. Stance-aware keywords ------------------------------------------------

func _make(card_id: String) -> Object:
	return _make_for_side(card_id, true)

func _make_for_side(card_id: String, side: bool) -> Object:
	var db: Node = root.get_node("CardDatabase")
	var inst_script: GDScript = load("res://icons_tcg/scripts/tcg_card_instance.gd")
	return inst_script.create_from_definition(db.get_card(StringName(card_id)), side)

func _both(card_id: String, kw: StringName) -> Array:
	var c: Object = _make(card_id)
	c.stance = 0  # ATTACK
	var atk: bool = c.has_keyword(kw)
	c.stance = 1  # DEFENSE
	var def: bool = c.has_keyword(kw)
	return [atk, def]

func _test_stance_keywords() -> void:
	print("\n=== Stance-aware keywords  [ATTACK, DEFENSE] ===")
	# SPLASH on attack_ability + also in the top-level index array -> ATTACK only.
	_ok("mg_fire_mage_mik SPLASH", _both("mg_fire_mage_mik", &"SPLASH"), [true, false])
	_ok("mg_ice_mage_ram SPLASH", _both("mg_ice_mage_ram", &"SPLASH"), [true, false])
	# VALOR (was COMMAND) on the attack ability, Recruit Imperial on the defense ability,
	# UNTARGETABLE_UNTIL_LAST passive.
	_ok("il_empress_rachel VALOR", _both("il_empress_rachel", &"VALOR"), [true, false])
	_ok("il_empress_rachel RECRUIT_IMPERIAL",
		_both("il_empress_rachel", &"RECRUIT_IMPERIAL"), [false, true])
	_ok("il_empress_rachel UNTARGETABLE_UNTIL_LAST", _both("il_empress_rachel", &"UNTARGETABLE_UNTIL_LAST"), [true, true])
	_ok("sl_bonehunter_squatch RECRUIT_SKELETON",
		_both("sl_bonehunter_squatch", &"RECRUIT_SKELETON"), [false, true])
	# VALOR on an attack ability (minstrels) vs on a passive (S26 blacksmith).
	_ok("bc_minstrel_austin VALOR", _both("bc_minstrel_austin", &"VALOR"), [true, false])
	_ok("s26_ra_blacksmith_rio uses RECYCLE and gear cost reduction", _both("s26_ra_blacksmith_rio", &"RECYCLE"), [false, true])
	# PARRY on a defense ability + top-level index -> DEFENSE only.
	_ok("il_royal_guard PARRY", _both("il_royal_guard", &"PARRY"), [false, true])
	# The Royal General / Royal Captain slot swap: PARRY moved to the PASSIVE slot (always on),
	# INSPIRE to the DEFENSE ability (live only while they brace).
	_ok("il_royal_general_daniel PARRY", _both("il_royal_general_daniel", &"PARRY"), [true, true])
	_ok("il_royal_general_daniel INSPIRE", _both("il_royal_general_daniel", &"INSPIRE"), [false, true])
	_ok("il_royal_general_daniel PARRY chance",
		_make("il_royal_general_daniel").find_active_ability_with_keyword(&"PARRY").get_keyword_pct(100), 100)
	_ok("il_royal_captain_tony PARRY", _both("il_royal_captain_tony", &"PARRY"), [true, true])
	_ok("il_royal_captain_tony INSPIRE", _both("il_royal_captain_tony", &"INSPIRE"), [false, true])
	_ok("il_royal_captain_tony PARRY chance",
		_make("il_royal_captain_tony").find_active_ability_with_keyword(&"PARRY").get_keyword_pct(100), 100)
	# The stance-blind read must still see everything, in either stance.
	var mik: Object = _make("mg_fire_mage_mik")
	mik.stance = 1
	_ok("intrinsic read still stance-blind", mik.has_intrinsic_keyword(&"SPLASH"), true)
	# Ordinary gear keywords are worn properties: never gated by the wearer's stance.
	var wearer: Object = _make("il_royal_guard")
	var amulet: Object = _make("gg_emberheart_amulet")
	wearer.equipped_amulet = amulet
	# Assigning the slot directly bypasses equip_gear(), which is what normally drops the per-stance
	# printed-keyword cache; do it by hand or the DEFENSE set built at creation stays stale.
	wearer.invalidate_printed_keywords()
	wearer.stance = 0
	_ok("gear FIRE_IMMUNE in ATTACK", wearer.has_keyword(&"FIRE_IMMUNE"), true)
	wearer.stance = 1
	_ok("gear FIRE_IMMUNE in DEFENSE", wearer.has_keyword(&"FIRE_IMMUNE"), true)
	# ...and the wearer's own stance gate is unaffected by carrying gear.
	_ok("wearer PARRY still DEFENSE-gated", [
		(func() -> bool: wearer.stance = 0; return wearer.has_keyword(&"PARRY")).call(),
		(func() -> bool: wearer.stance = 1; return wearer.has_keyword(&"PARRY")).call()],
		[false, true])

	# Shadow Cloak is the one gear exception: its UNTARGETABLE follows Scraphopper's Burrow and
	# switches on only while the wearer braces. The printed-anywhere query remains stance-blind.
	var cloak_wearer: Object = _make("il_royal_guard")
	cloak_wearer.equip_gear(_make("sl_shadow_cloak"))
	cloak_wearer.stance = Constants.Stance.ATTACK
	_ok("Shadow Cloak inactive in ATTACK", cloak_wearer.has_keyword(&"UNTARGETABLE"), false)
	cloak_wearer.stance = Constants.Stance.DEFENSE
	_ok("Shadow Cloak active in DEFENSE", cloak_wearer.has_keyword(&"UNTARGETABLE"), true)
	cloak_wearer.stance = Constants.Stance.ATTACK
	_ok("Shadow Cloak remains intrinsic", cloak_wearer.has_intrinsic_keyword(&"UNTARGETABLE"), true)
	var burrow_planner: GDScript = load("res://icons_tcg/scripts/ai/ai_burrow_planner.gd")
	_ok("Shadow Cloak can surface through the AI planner",
		burrow_planner.can_release_burrow(cloak_wearer), true)
	_ok("Shadow Assassin UNTARGETABLE stance gate",
		_both("sl_shadow_assassin", &"UNTARGETABLE"), [false, true])
	_ok("Scraphopper Burrow UNTARGETABLE stance gate",
		_both("tf_scraphopper", &"UNTARGETABLE"), [false, true])
	_ok("Rotborn Possum Play Dead grants DEF-stance dodge",
		_both("tf_rotborn_possum", &"DODGE"), [false, true])
	var assassin: Object = _make("sl_shadow_assassin")
	assassin.stance = Constants.Stance.ATTACK
	_ok("Shadow Assassin keeps 5 ATK-stance DMG", assassin.get_effective_attack(), 5)
	assassin.stance = Constants.Stance.DEFENSE
	_ok("Shadow Assassin DEF-stance DMG is reduced to floor", assassin.get_effective_attack(), 1)
	_ok("Shadow Assassin Poison Blades passive stays live in DEFENSE",
		assassin.has_keyword(&"POISON_BLADES"), true)
	var speed_exception: Object = _make("sl_pirate_corsair")
	_ok("speed-modified Pirate Corsair keeps base DMG", speed_exception.definition.attack, 3)
	_ok("speed-modified Pirate Corsair gets no ATK DMG modifier",
		speed_exception.definition.attack_ability.damage_modifier, 0)
	var floor_creature: Object = _make("gg_baker_julie")
	_ok("base-1 Baker Julie stays at the DMG floor", floor_creature.definition.attack, 1)
	_ok("base-1 Baker Julie's ATK modifier stays unchanged",
		floor_creature.definition.attack_ability.damage_modifier, 2)
	var vanilla_s27: Resource = load(
		"res://shared/data/cards/s27/campbellcorp/cb_festival_steward.tres")
	_ok("vanilla S27 creature moved to base-1 DMG", vanilla_s27.attack, 1)
	_ok("vanilla S27 creature gained an ATK-only DMG modifier",
		vanilla_s27.attack_ability.damage_modifier, 1)
	_ok("Slider Aura Farm stance gate",
		_both("tf_slippin_cyd", &"OVERHEAL_PER_TURN"), [false, true])
	_ok("Slider Momentum passive",
		_both("tf_slippin_cyd", &"MOMENTUM"), [true, true])
	_ok("Trashcat Multiply passive",
		_both("tf_trashcat_litter", &"OVERHEAL_PER_TURN"), [true, true])
	_ok("Trashcat Scatter is DEF-stance only",
		_both("tf_trashcat_litter", &"RESIST_RANGED"), [false, true])
	var db: Node = root.get_node("CardDatabase")
	for slider_id: StringName in [&"tf_slippin_cyd", &"tf_sliding_christian"]:
		var slider_def: Object = db.get_card(slider_id)
		_ok("%s DEF is Aura Farm" % slider_id,
			slider_def.defense_ability.ability_name, "Aura Farm")
		_ok("%s Aura Farm grants 2 HP" % slider_id,
			slider_def.defense_ability.keyword_value, 2)
		_ok("%s passive is Momentum" % slider_id,
			slider_def.passive_ability.keyword, &"MOMENTUM")
	var litter_def: Object = db.get_card(&"tf_trashcat_litter")
	_ok("Trashcat DEF is Scatter", litter_def.defense_ability.ability_name, "Scatter")
	_ok("Trashcat Scatter resists 33%", litter_def.defense_ability.keyword_value, 33)
	_ok("Trashcat Scatter resists ranged only", litter_def.defense_ability.keyword, &"RESIST_RANGED")
	_ok("Trashcat passive is Multiply", litter_def.passive_ability.ability_name, "Multiply")
	var mama: Object = _make("tf_mama_trash_cat")
	mama.stance = Constants.Stance.ATTACK
	var mama_attack: int = mama.get_effective_attack()
	var mama_speed: int = mama.get_effective_speed()
	mama.record_ally_slain("Feral Vengeance", "self", 2)
	_ok("Feral Vengeance leaves damage unchanged", mama.get_effective_attack(), mama_attack)
	_ok("Feral Vengeance grants speed per ally slain", mama.get_effective_speed(), mama_speed + 2)
	mama.prepare_for_combat()
	mama.tick_buffs()
	mama.tick_buffs()
	_ok("Feral Vengeance speed expires after one turn", mama.get_effective_speed(), mama_speed)
	for skeleton_id: StringName in [&"sl_skeleton_warrior", &"sl_giant_skeleton"]:
		var skeleton_def: Object = db.get_card(skeleton_id)
		_ok("%s passive is Restless Bones" % skeleton_id,
			skeleton_def.passive_ability.ability_name, "Restless Bones")
		_ok("%s passive grants RESTLESS_BONES" % skeleton_id,
			skeleton_def.passive_ability.keyword, &"RESTLESS_BONES")
		_ok("%s no longer carries HASTE" % skeleton_id,
			_both(String(skeleton_id), &"HASTE"), [false, false])
		_ok("%s now spawns sleeping" % skeleton_id,
			_make(String(skeleton_id)).creature_state, Constants.CreatureState.SLEEPING)
	_ok("Skeleton Warrior PHYSICAL RESIST is DEF-stance only",
		_both("sl_skeleton_warrior", &"RESIST"), [false, true])
	_ok("Skeleton Warrior no longer carries FORMATION",
		_both("sl_skeleton_warrior", &"FORMATION"), [false, false])
	_ok("Giant Skeleton no longer carries OVERSHIELD_ON_DEATH",
		_both("sl_giant_skeleton", &"OVERSHIELD_ON_DEATH"), [false, false])
	var giant_def: Object = db.get_card(&"sl_giant_skeleton")
	_ok("Giant Skeleton DEF is Boney Frame", giant_def.defense_ability.ability_name, "Boney Frame")
	_ok("Giant Skeleton Boney Frame resists ranged damage",
		_both("sl_giant_skeleton", &"RESIST_RANGED"), [false, true])
	_ok("Giant Skeleton no longer carries RESIST",
		_both("sl_giant_skeleton", &"RESIST"), [false, false])
	_ok("Bonehunter Squatch remains the Bonehunter passive carrier",
		_both("sl_bonehunter_squatch", &"OVERSHIELD_ON_DEATH"), [true, true])

	# Activated actions stay stance-blind on purpose.
	var michael: Object = _make("mg_conjurer_michael")
	michael.stance = 0
	_ok("mg_conjurer_michael RAISE_DEAD intrinsic in ATTACK",
		michael.has_intrinsic_keyword(&"RAISE_DEAD"), true)
	var taylor_raise: Object = _make("sl_mushroom_spirit_taylor")
	_ok("Taylor DEF uses the resurrection keyword",
		taylor_raise.definition.defense_ability.keyword, &"RAISE_DEAD")
	_ok("Taylor resurrection type matches Conjurer Michael",
		[
			taylor_raise.definition.defense_ability.attack_type,
			taylor_raise.definition.defense_ability.element,
		], [
			michael.definition.defense_ability.attack_type,
			michael.definition.defense_ability.element,
		])

# --- 3. SP_DRAIN + aura stance gating in a live match -------------------------

func _test_despawn() -> void:
	print("\n=== SP_DRAIN + auras on a live board ===")
	var db: Node = root.get_node("CardDatabase")
	var bs: Object = load("res://icons_tcg/scripts/tcg_board_state.gd").new()
	var inst: GDScript = load("res://icons_tcg/scripts/tcg_card_instance.gd")
	var mm: Node = load("res://icons_tcg/scripts/tcg_match_manager.gd").new()
	mm.board_state = bs

	# Taylor on the OPPONENT side (false), a plain body on the player side.
	var taylor: Object = inst.create_from_definition(db.get_card(&"sl_mushroom_spirit_taylor"), false)
	bs.get_front_row(false)[0] = taylor
	_ok("Taylor carries SP_DRAIN in ATTACK", (func() -> bool:
		taylor.stance = 0
		return taylor.has_keyword(&"SP_DRAIN")).call(), true)
	taylor.stance = 0
	_ok("despawn penalty vs player, Taylor in ATTACK", mm._despawn_penalty_against(true), 1)
	taylor.stance = 1
	_ok("despawn penalty vs player, Taylor in DEFENSE", mm._despawn_penalty_against(true), 0)
	taylor.stance = 0
	_ok("despawn penalty vs opponent (own side)", mm._despawn_penalty_against(false), 0)
	_ok("resulting new spawn points (3 - 1)",
		maxi(0, Constants.SPAWN_POINTS_PER_TURN - mm._despawn_penalty_against(true)), 2)

	# Banking is side-specific and is added before the new turn becomes playable. SP_DRAIN taxes
	# only this turn's income; it cannot erase points the player deliberately saved earlier.
	taylor.stance = 0
	mm.is_player_turn = true
	mm.spawn_point_banks[true] = 4
	mm._execute_draw_phase()
	_ok("bank survives SP_DRAIN and gains 2 new SP", mm.active_spawn_points, 6)
	_ok("telemetry counts new income, not carried bank", mm.spawn_points_received_total[true], 2)

	# VALOR aura must switch off when its carrier braces.
	var bs2: Object = load("res://icons_tcg/scripts/tcg_board_state.gd").new()
	var austin: Object = inst.create_from_definition(db.get_card(&"bc_minstrel_austin"), true)
	var buddy: Object = inst.create_from_definition(db.get_card(&"bc_minstrel_libby"), true)
	bs2.get_front_row(true)[0] = austin
	bs2.get_front_row(true)[1] = buddy
	austin.stance = 0
	buddy.stance = 1  # so only austin broadcasts
	var aura: GDScript = load("res://icons_tcg/scripts/effects/aura_calculator.gd")
	_ok("VALOR aura from ATTACK-stance minstrel",
		int(aura.get_aura_bonuses(buddy, bs2, true)["damage"]), 1)
	austin.stance = 1
	_ok("VALOR aura from DEFENSE-stance minstrel",
		int(aura.get_aura_bonuses(buddy, bs2, true)["damage"]), 0)

	mm.free()

# --- 4. Shared turn-action availability -------------------------------------

func _test_turn_actions() -> void:
	print("\n=== Shared turn action availability ===")
	var availability: GDScript = load("res://icons_tcg/scripts/battle/turn_action_availability.gd")
	var capabilities: GDScript = load("res://icons_tcg/scripts/battle/attacker_capabilities.gd")
	# This --script harness must resolve the manager after autoload initialization. Reading its enum
	# through the runtime-loaded script keeps the live-state fixture explicit without an eager class
	# reference that tries to compile CardDatabase-dependent code during script startup.
	var manager_script: GDScript = load("res://icons_tcg/scripts/tcg_match_manager.gd")
	# A lone wounded healer can use its HEAL attack on itself. This must count as a real action for
	# turn-transition logic, be selected by the AI's heal targeter, and resolve through request_attack.
	var heal_board: Object = load("res://icons_tcg/scripts/tcg_board_state.gd").new()
	var self_healer: Object = _make("mg_heal_mage_misha")
	self_healer.creature_state = Constants.CreatureState.AWAKE
	self_healer.stance = Constants.Stance.ATTACK
	self_healer.current_hp = 1
	self_healer.prepare_for_combat()
	heal_board.get_back_row(true)[0] = self_healer
	_ok("lone injured healer has a self-heal action",
		capabilities.attacker_has_ally_or_graveyard_action(self_healer, heal_board), true)
	var heal_mm: Node = manager_script.new()
	heal_mm.board_state = heal_board
	heal_mm.match_state = manager_script.MatchState.IN_PROGRESS
	heal_mm.is_player_turn = true
	heal_mm.current_phase = Constants.TurnPhase.PLAY
	heal_mm._waiting_for_player_combat = true
	_ok("AI heal targeter may choose the caster", heal_mm._best_heal_ally(self_healer), self_healer)
	heal_mm.request_attack(self_healer, Constants.Stance.ATTACK, self_healer)
	_ok("self-target HEAL restores the caster", self_healer.current_hp, self_healer.max_hp)
	heal_mm.free()

	var board: Object = load("res://icons_tcg/scripts/tcg_board_state.gd").new()
	_ok("empty board + empty hand has no action",
		availability.has_actions(board, [], true, 4), false)
	_ok("legal paid draw prevents automatic turn end",
		availability.has_actions(board, [], true, 1, true), true)

	# A card's price is not enough: it must have somewhere legal to land.
	var axes: Object = _make("tf_rusty_axes")
	_ok("affordable weapon without a bearer has no action",
		availability.has_actions(board, [axes], true, 2), false)
	var bearer: Object = _make("tf_scraphopper")
	bearer.creature_state = Constants.CreatureState.AWAKE
	bearer.stance = Constants.Stance.ATTACK
	var bare_attack: int = bearer.current_attack
	board.get_front_row(true)[0] = bearer
	_ok("affordable weapon with an empty weapon slot is an action",
		availability.has_actions(board, [axes], true, 2), true)
	bearer.equip_gear(axes)
	var sword: Object = _make("tf_broken_sword")
	_ok("occupied weapon slot remains a replacement action",
		availability.has_actions(board, [sword], true, 2), true)
	_ok("replacement lookup returns the old weapon", bearer.get_gear_in_slot_for(sword), axes)
	var mm: Node = load("res://icons_tcg/scripts/tcg_match_manager.gd").new()
	mm.board_state = board
	mm.active_spawn_points = 3
	mm.is_player_turn = true
	# get_hand() preserves the board's typed-array metadata without naming TCGCardInstance here;
	# --script tools compile before CardDatabase is a global autoload identifier.
	var replacement_hand: Array = board.get_hand(true)
	replacement_hand.append(sword)
	_ok("authoritative replacement equips new weapon",
		mm._do_equip(sword, replacement_hand, 0, bearer), true)
	_ok("old weapon discarded to owner graveyard", board.get_graveyard(true).has(axes), true)
	_ok("replacement occupies weapon slot", bearer.equipped_weapon, sword)
	_ok("old weapon stat bonus was reversed", bearer.current_attack, bare_attack + 1)

	# A protected creature cannot also defend the identity square. With no targetable body, the
	# attacker may strike the face instead.
	var attacker: Object = _make("tf_deer_herd")
	attacker.creature_state = Constants.CreatureState.AWAKE
	attacker.prepare_for_combat()
	board.get_front_row(true)[1] = attacker
	var burrower: Object = _make_for_side("tf_scraphopper", false)
	burrower.creature_state = Constants.CreatureState.AWAKE
	burrower.stance = Constants.Stance.DEFENSE
	board.get_front_row(false)[0] = burrower
	_ok("burrowed defender yields no legal attack target",
		board.get_valid_targets(attacker, true).size(), 0)
	_ok("burrowed defender exposes the face",
		board.has_face_blocker(false), false)
	_ok("face attack remains available through a burrowed defender",
		availability.combat_action_count(board, true) > 0, true)

	mm.current_phase = Constants.TurnPhase.PLAY
	var hp_before: int = board.opponent_hp
	var face_hit: Dictionary = mm.request_resolve_single_direct_attack(attacker)
	_ok("direct attack passes a protected defender", face_hit.get("damage", 0) > 0, true)
	_ok("protected defender does not preserve identity HP", board.opponent_hp < hp_before, true)

	# Back-row spawn protection is not also a free player shield. A sleeping Icon cannot be selected,
	# but with the front row empty it leaves the identity square open. The same card blocks once awake;
	# if forced into the front line while still spawn-protected, it remains unable to block.
	board.remove_from_board(burrower)
	attacker.prepare_for_combat()
	var spawning_icon: Object = _make_for_side("tf_earth_witch_kat", false)
	_ok("new Icon begins in spawning state", spawning_icon.creature_state,
		Constants.CreatureState.SLEEPING)
	board.place_creature(spawning_icon, Constants.BoardRow.BACK, 0, false)
	_ok("spawning back-row Icon is not targetable",
		board.get_valid_targets(attacker, true).size(), 0)
	_ok("spawning back-row Icon does not block the face",
		board.has_face_blocker(false), false)
	_ok("face attack remains a legal combat action",
		availability.combat_action_count(board, true) > 0, true)
	var open_hp: int = board.opponent_hp
	var landed: Dictionary = mm.request_resolve_single_direct_attack(attacker)
	_ok("direct attack passes spawning back-row Icon", landed.get("damage", 0) > 0, true)
	_ok("open identity loses HP", board.opponent_hp < open_hp, true)

	spawning_icon.creature_state = Constants.CreatureState.AWAKE
	_ok("awake back-row Icon blocks the face", board.has_face_blocker(false), true)
	board.remove_from_board(spawning_icon)
	spawning_icon.creature_state = Constants.CreatureState.SLEEPING
	board.place_creature(spawning_icon, Constants.BoardRow.FRONT, 0, false)
	_ok("spawn-protected front-row creature does not block the face",
		board.has_face_blocker(false), false)
	board.remove_from_board(spawning_icon)
	var spawning_minion: Object = _make_for_side("tf_armored_wolf", false)
	board.place_creature(spawning_minion, Constants.BoardRow.FRONT, 0, false)
	_ok("standard spawning Minion is not targetable",
		spawning_minion.is_targetable_by(true), false)
	_ok("standard spawning Minion does not block the face",
		board.has_face_blocker(false), false)
	board.minions_targetable_while_spawning = true
	board.bind_card(spawning_minion)
	_ok("custom rule can expose spawning Minions",
		spawning_minion.is_targetable_by(true), true)
	_ok("exposed spawning Minion blocks from the front",
		board.has_face_blocker(false), true)
	mm.free()

	# Beast Whisperer is mitigation, not target immunity: Beasts may choose either Tamer, but their
	# creature-attack damage is halved. Non-Beasts land their full damage.
	var whisper_board: Object = load("res://icons_tcg/scripts/tcg_board_state.gd").new()
	var whisperer: Object = _make_for_side("sl_beast_tamer_sky", false)
	whisperer.creature_state = Constants.CreatureState.AWAKE
	whisper_board.get_front_row(false)[0] = whisperer
	var beast_attacker: Object = _make("tf_scraphopper")
	beast_attacker.creature_state = Constants.CreatureState.AWAKE
	beast_attacker.stance = Constants.Stance.ATTACK
	var assassin_attacker: Object = _make("sl_shadow_assassin")
	assassin_attacker.creature_state = Constants.CreatureState.AWAKE
	assassin_attacker.stance = Constants.Stance.ATTACK
	_ok("Beasts can target Beast Whisperers",
		whisper_board.get_valid_targets(beast_attacker, true), [whisperer])
	_ok("non-Beasts can target Beast Whisperers",
		whisper_board.get_valid_targets(assassin_attacker, true), [whisperer])
	var pipeline: GDScript = load("res://icons_tcg/scripts/effects/damage_pipeline.gd")
	var beast_events: Array[Dictionary] = []
	_ok("Sky takes half damage from Beasts",
		pipeline.offense_modifiers(beast_attacker, whisperer, 6, beast_events), 3)
	var ordinary_events: Array[Dictionary] = []
	_ok("Sky takes full damage from non-Beasts",
		pipeline.offense_modifiers(assassin_attacker, whisperer, 6, ordinary_events), 6)
	var jason: Object = _make_for_side("il_beast_tamer_jason", false)
	var jason_events: Array[Dictionary] = []
	_ok("Jason takes half damage from Beasts",
		pipeline.offense_modifiers(beast_attacker, jason, 6, jason_events), 3)

	# An elemental RESIST matches only the hit element. Heavy Armor covers PHYSICAL damage across
	# every attack type, but does not widen to non-PHYSICAL melee or ranged attacks.
	jason.stance = Constants.Stance.DEFENSE
	var physical_events: Array[Dictionary] = []
	_ok("PHYSICAL resist halves PHYSICAL melee damage",
		pipeline.defense_modifiers(jason, Constants.ElementType.PHYSICAL, 10, true,
			physical_events, Constants.AttackType.MELEE).damage, 5)
	physical_events.clear()
	_ok("PHYSICAL resist halves PHYSICAL ranged damage",
		pipeline.defense_modifiers(jason, Constants.ElementType.PHYSICAL, 10, false,
			physical_events, Constants.AttackType.RANGED).damage, 5)
	physical_events.clear()
	_ok("PHYSICAL resist halves PHYSICAL spell damage",
		pipeline.defense_modifiers(jason, Constants.ElementType.PHYSICAL, 10, false,
			physical_events, Constants.AttackType.SPELL).damage, 5)
	physical_events.clear()
	_ok("PHYSICAL resist leaves FIRE melee damage unchanged",
		pipeline.defense_modifiers(jason, Constants.ElementType.FIRE, 10, true,
			physical_events, Constants.AttackType.MELEE).damage, 10)
	physical_events.clear()
	_ok("PHYSICAL resist leaves FIRE ranged damage unchanged",
		pipeline.defense_modifiers(jason, Constants.ElementType.FIRE, 10, false,
			physical_events, Constants.AttackType.RANGED).damage, 10)

	# Tall Stage / DJ Booth are literal melee wards. Ranged and spell attacks bypass them even when
	# they deal PHYSICAL damage.
	var stage: Object = _make_for_side("bc_minstrel_austin", false)
	var resist_events: Array[Dictionary] = []
	_ok("Tall Stage halves MELEE damage",
		pipeline.defense_modifiers(stage, Constants.ElementType.PHYSICAL, 10, true,
			resist_events, Constants.AttackType.MELEE).damage, 5)
	resist_events.clear()
	_ok("Tall Stage leaves RANGED damage unchanged",
		pipeline.defense_modifiers(stage, Constants.ElementType.PHYSICAL, 10, false,
			resist_events, Constants.AttackType.RANGED).damage, 10)
	resist_events.clear()
	_ok("Tall Stage leaves SPELL damage unchanged",
		pipeline.defense_modifiers(stage, Constants.ElementType.PHYSICAL, 10, false,
			resist_events, Constants.AttackType.SPELL).damage, 10)

	# Huntress and Griller Apprentice brace against ranged attacks of every element, without
	# accidentally covering melee or spell attacks. Firebreather's generated text must name the
	# FIRE coverage list rather than its ability's default PHYSICAL element.
	var huntress: Object = _make_for_side("il_huntress", false)
	huntress.stance = Constants.Stance.DEFENSE
	resist_events.clear()
	_ok("Huntress DEF halves RANGED damage",
		pipeline.defense_modifiers(huntress, Constants.ElementType.MAGIC, 10, false,
			resist_events, Constants.AttackType.RANGED).damage, 5)
	resist_events.clear()
	_ok("Huntress DEF leaves MELEE damage unchanged",
		pipeline.defense_modifiers(huntress, Constants.ElementType.MAGIC, 10, true,
			resist_events, Constants.AttackType.MELEE).damage, 10)
	var griller: Object = _make_for_side("gg_griller_apprentice", false)
	griller.stance = Constants.Stance.DEFENSE
	resist_events.clear()
	_ok("Griller Apprentice DEF leaves RANGED damage unchanged",
		pipeline.defense_modifiers(griller, Constants.ElementType.MAGIC, 10, false,
			resist_events, Constants.AttackType.RANGED).damage, 10)
	var ability_text: GDScript = load("res://shared/ui/ability_text.gd")
	var firebreather_def: Object = root.get_node("CardDatabase").get_card(&"bc_firebreather").defense_ability
	_ok("Firebreather generated resist text uses covered FIRE element",
		ability_text.auto_description(firebreather_def), "+50% FIRE RESIST")

	# Vampire hunters resist damage from Undead creature sources while braced. Ordinary Living
	# attackers are unchanged, and runtime Undead conversion is read through attacker.is_undead().
	var vampire_hunter: Object = _make_for_side("il_vampire_hunter", false)
	vampire_hunter.stance = Constants.Stance.DEFENSE
	var undead_attacker: Object = _make("sl_giant_skeleton")
	var undead_events: Array[Dictionary] = []
	_ok("Vampire Hunter DEF halves damage from Undead sources",
		pipeline.offense_modifiers(undead_attacker, vampire_hunter, 10, undead_events), 5)
	var living_attacker: Object = _make("il_huntress")
	undead_events.clear()
	_ok("Vampire Hunter DEF leaves Living-source damage unchanged",
		pipeline.offense_modifiers(living_attacker, vampire_hunter, 10, undead_events), 10)
	var vampire_slayer: Object = _make_for_side("il_vampire_slayer", false)
	vampire_slayer.stance = Constants.Stance.DEFENSE
	undead_events.clear()
	_ok("Vampire Slayer DEF halves damage from Undead sources",
		pipeline.offense_modifiers(undead_attacker, vampire_slayer, 10, undead_events), 5)

	# Taylor's DEF action travels through the same manager/resolver path as Conjurer Michael.
	var conjure_board: Object = load("res://icons_tcg/scripts/tcg_board_state.gd").new()
	var conjure_mm: Node = manager_script.new()
	conjure_mm.board_state = conjure_board
	conjure_mm.match_state = manager_script.MatchState.IN_PROGRESS
	conjure_mm.is_player_turn = true
	conjure_mm.current_phase = Constants.TurnPhase.PLAY
	conjure_mm._waiting_for_player_combat = true
	conjure_mm.active_spawn_points = 3
	var taylor: Object = _make("sl_mushroom_spirit_taylor")
	conjure_board.place_creature(taylor, Constants.BoardRow.BACK, 0, true)
	taylor.creature_state = Constants.CreatureState.AWAKE
	taylor.prepare_for_combat()
	var corpse: Object = _make("il_legion_recruit")
	conjure_board.get_graveyard(true).append(corpse)
	_ok("Taylor DEF resurrects through the live action",
		conjure_mm.request_conjure_minion(
			taylor, Constants.Stance.DEFENSE, true, corpse), true)
	_ok("Taylor's chosen corpse returns to the board",
		conjure_board.get_all_creatures(true).has(corpse), true)
	_ok("Taylor raises the creature as Undead",
		corpse.get_effective_living_type(), Constants.LivingType.UNDEAD)
	conjure_mm.free()

	# Aura Farm reads keyword_value and its DEFENSE slot. Multiply is a passive +1 and therefore
	# pays in either stance.
	var growth_board: Object = load("res://icons_tcg/scripts/tcg_board_state.gd").new()
	var stats: Object = load("res://icons_tcg/scripts/match/tcg_match_stats.gd").new()
	var upkeep: GDScript = load("res://icons_tcg/scripts/match/tcg_upkeep_resolver.gd")
	var slider: Object = _make("tf_slippin_cyd")
	slider.creature_state = Constants.CreatureState.AWAKE
	slider.stance = Constants.Stance.DEFENSE
	growth_board.get_front_row(true)[0] = slider
	upkeep.run_healing_keywords(growth_board, true, stats)
	_ok("Aura Farm grants +2 HP in DEFENSE", slider.overheal, 2)
	slider.stance = Constants.Stance.ATTACK
	upkeep.run_healing_keywords(growth_board, true, stats)
	_ok("Aura Farm does not pay in ATTACK", slider.overheal, 2)
	var litter: Object = _make("tf_trashcat_litter")
	litter.creature_state = Constants.CreatureState.AWAKE
	litter.stance = Constants.Stance.ATTACK
	growth_board.get_front_row(true)[1] = litter
	upkeep.run_healing_keywords(growth_board, true, stats)
	_ok("Trashcat Multiply grants +1 HP in ATTACK", litter.overheal, 1)
	var deer: Object = _make("tf_deer_herd")
	deer.creature_state = Constants.CreatureState.AWAKE
	deer.stance = Constants.Stance.DEFENSE
	growth_board.get_back_row(true)[0] = deer
	deer.prepare_for_combat()
	upkeep.bank_multiply_turns(growth_board, true)
	_ok("Deer Herd banks exactly +1 after no attack", deer.multiply_banked, 1)
	upkeep.run_healing_keywords(growth_board, true, stats)
	_ok("Deer Herd receives exactly +1 after no attack", deer.overheal, 1)
	deer.prepare_for_combat()
	deer.commit_combat_turns()
	deer.combat_turns_remaining -= 1
	upkeep.bank_multiply_turns(growth_board, true)
	_ok("Deer Herd banks nothing after any attack", deer.multiply_banked, 0)
	upkeep.run_healing_keywords(growth_board, true, stats)
	_ok("Deer Herd receives no HP after attacking", deer.overheal, 1)

# --- 5. Gear balance + reverse attack previews -------------------------------

func _test_trashfighter_weapons_and_return_preview() -> void:
	print("\n=== Gear balance + return preview ===")
	var db: Node = root.get_node("CardDatabase")
	var special_resolver: GDScript = load("res://icons_tcg/scripts/effects/special_resolver.gd")
	# The translucent hover trace reads AttackPreview.damage. Pin the target-dependent Undead Bane
	# multiplier here so UI preview and committed combat cannot silently drift back apart.
	var bane_board: Object = load("res://icons_tcg/scripts/tcg_board_state.gd").new()
	var bane_manager: Node = load("res://icons_tcg/scripts/tcg_match_manager.gd").new()
	bane_manager.board_state = bane_board
	var vampire_slayer: Object = _make("il_vampire_slayer")
	var undead_target: Object = _make_for_side("sl_giant_skeleton", false)
	vampire_slayer.creature_state = Constants.CreatureState.AWAKE
	undead_target.creature_state = Constants.CreatureState.AWAKE
	vampire_slayer.stance = Constants.Stance.ATTACK
	undead_target.stance = Constants.Stance.ATTACK
	undead_target.current_hp = 20
	undead_target.max_hp = 20
	undead_target.current_shield = 0
	bane_board.get_back_row(true)[0] = vampire_slayer
	bane_board.get_front_row(false)[0] = undead_target
	var bane_preview: Object = bane_manager.preview_attack(vampire_slayer, undead_target)
	_ok("Vampire Slayer base attack is 4", vampire_slayer.get_effective_attack(), 4)
	_ok("damage trace previews Undead Bane's +50% (4 -> 6)", bane_preview.damage, 6)
	vampire_slayer.stance = Constants.Stance.DEFENSE
	var bane_defense_preview: Object = bane_manager.preview_attack(vampire_slayer, undead_target)
	_ok("Undead Bane preview remains active in DEFENSE", bane_defense_preview.damage, 6)
	bane_manager.free()
	var assassinate_def: Object = db.get_card(&"sl_special_assassinate")
	_ok("Assassinate text is 7 TRUE DMG",
		assassinate_def.special_ability.description, "7 TRUE DMG to 1 enemy, ignoring shields")
	_ok("Assassinate preview is 7 TRUE DMG",
		special_resolver.SPECIAL_PREVIEW[&"sl_special_assassinate"].get("damage"), 7)
	var assassinate_board: Object = load("res://icons_tcg/scripts/tcg_board_state.gd").new()
	var assassinate_target: Object = _make_for_side("il_royal_guard", false)
	assassinate_target.creature_state = Constants.CreatureState.AWAKE
	assassinate_target.current_hp = 20
	assassinate_target.max_hp = 20
	assassinate_target.current_shield = 20
	assassinate_board.get_front_row(false)[0] = assassinate_target
	var assassinate_result: Dictionary = special_resolver.resolve_special(
		_make("sl_special_assassinate"), assassinate_target, assassinate_board, true)
	_ok("Assassinate resolves exactly 7 damage", assassinate_result.get("total_damage"), 7)
	_ok("Assassinate removes 7 HP", assassinate_target.current_hp, 13)
	_ok("Assassinate bypasses shields", assassinate_target.current_shield, 20)
	var wall_def: Object = db.get_card(&"il_special_shield_wall")
	_ok("Shield Wall text is +2 SHD for 2 turns",
		wall_def.special_ability.description, "+2 SHD to all allies for 2 turns")
	var wall_board: Object = load("res://icons_tcg/scripts/tcg_board_state.gd").new()
	var wall_target: Object = _make("il_royal_guard")
	wall_target.creature_state = Constants.CreatureState.AWAKE
	wall_board.get_front_row(true)[0] = wall_target
	special_resolver.resolve_special(_make("il_special_shield_wall"), null, wall_board, true)
	_ok("Shield Wall adopts one board aura", wall_target.board_aura_effects.size(), 1)
	if not wall_target.board_aura_effects.is_empty():
		_ok("Shield Wall grants exactly +2 SHD",
			wall_target.board_aura_effects[0].effects[0].get("amount"), 2)
		_ok("Shield Wall stores two card turns",
			wall_target.board_aura_effects[0].get("ticks_remaining"), 4)
	_ok("Shield Wall creates one friendly board aura", wall_board.get_board_auras(true).size(), 1)
	wall_board.tick_board_auras()
	wall_board.tick_board_auras()
	var late_wall_target: Object = _make("il_legion_recruit")
	late_wall_target.creature_state = Constants.CreatureState.AWAKE
	var late_wall_defense: int = late_wall_target.current_defense
	wall_board.place_creature(late_wall_target, Constants.BoardRow.FRONT, 1, true)
	_ok("late ally inherits Shield Wall", late_wall_target.current_defense, late_wall_defense + 2)
	_ok("late ally inherits only Shield Wall time left",
		late_wall_target.board_aura_effects[0].get("ticks_remaining"), 2)
	wall_board.tick_board_auras()
	wall_board.tick_board_auras()
	_ok("late Shield Wall contribution expires with board aura",
		late_wall_target.current_defense, late_wall_defense)
	_ok("expired Shield Wall leaves no board record", wall_board.get_board_auras(true).is_empty(), true)
	var overgrowth_def: Object = db.get_card(&"tf_special_overgrowth")
	_ok("Overgrowth has no element", overgrowth_def.special_ability.element, Constants.ElementType.NONE)
	_ok("Overgrowth preview lasts three turns",
		special_resolver.SPECIAL_PREVIEW[&"tf_special_overgrowth"].get("turns"), 3)
	var overgrowth_board: Object = load("res://icons_tcg/scripts/tcg_board_state.gd").new()
	var overgrowth_target: Object = _make("tf_deer_herd")
	overgrowth_target.creature_state = Constants.CreatureState.AWAKE
	overgrowth_board.get_front_row(true)[0] = overgrowth_target
	var overgrowth_attack: int = overgrowth_target.get_effective_attack()
	var overgrowth_speed: int = overgrowth_target.get_effective_speed()
	var overgrowth_hp: int = overgrowth_target.current_hp
	var overgrowth_result: Dictionary = special_resolver.resolve_special(
		_make("tf_special_overgrowth"), null, overgrowth_board, true)
	_ok("Overgrowth grants +1 HP", overgrowth_target.current_hp, overgrowth_hp + 1)
	_ok("Overgrowth normalizes default SPD then adds one", overgrowth_target.current_speed, 2)
	_ok("Overgrowth grants +1 SPD", overgrowth_target.get_effective_speed(), overgrowth_speed + 1)
	_ok("Overgrowth does not grant DMG", overgrowth_target.get_effective_attack(), overgrowth_attack)
	_ok("Overgrowth queues +1 SP", overgrowth_result.get("ally_sp_bonus"), 1)
	_ok("Overgrowth SP lasts three turns", overgrowth_result.get("ally_sp_bonus_turns"), 3)
	_ok("Overgrowth adopts one board aura", overgrowth_target.board_aura_effects.size(), 1)
	if not overgrowth_target.board_aura_effects.is_empty():
		_ok("Overgrowth stores three card turns",
			overgrowth_target.board_aura_effects[0].get("ticks_remaining"), 6)
	for _tick: int in range(6):
		overgrowth_board.tick_board_auras()
	_ok("Overgrowth HP expires after three turns", overgrowth_target.current_hp, overgrowth_hp)
	_ok("Overgrowth SPD expires after three turns", overgrowth_target.get_effective_speed(), overgrowth_speed)

	# Forest Stampede is authored PHYSICAL/MELEE and uses both halves at runtime: Tall Stage reduces
	# the hit, then the surviving defender is forced out of DEF stance before the attack wave.
	var stampede_def: Object = db.get_card(&"tf_special_forest_stampede")
	_ok("Forest Stampede is authored PHYSICAL", stampede_def.special_ability.element,
		Constants.ElementType.PHYSICAL)
	_ok("Forest Stampede is authored MELEE", stampede_def.special_ability.attack_type,
		Constants.AttackType.MELEE)
	var stampede_board: Object = load("res://icons_tcg/scripts/tcg_board_state.gd").new()
	var melee_resister: Object = _make_for_side("bc_common_bard", false)
	melee_resister.creature_state = Constants.CreatureState.AWAKE
	melee_resister.stance = Constants.Stance.DEFENSE
	melee_resister.max_hp = 20
	melee_resister.current_hp = 20
	melee_resister.current_shield = 0
	stampede_board.get_front_row(false)[0] = melee_resister
	var stampede_preview: Array = special_resolver.get_special_preview(
		stampede_def, null, stampede_board, true)
	_ok("Forest Stampede preview applies MELEE resist", stampede_preview[0].get("amount"), 2)
	var stampede_result: Dictionary = special_resolver.resolve_special(
		_make("tf_special_forest_stampede"), null, stampede_board, true)
	_ok("Forest Stampede applies MELEE resist at commit", stampede_result.get("total_damage"), 2)
	_ok("Forest Stampede forces surviving DEF target to ATTACK", melee_resister.stance,
		Constants.Stance.ATTACK)

	# A Special rolls DODGE per target before damage/stacks/procs. Find a deterministic seed whose
	# first match-stream roll lands inside the 80% cap, then replay it through the resolver.
	var dodge_board: Object = load("res://icons_tcg/scripts/tcg_board_state.gd").new()
	var dodger: Object = _make_for_side("bc_common_bard", false)
	dodger.creature_state = Constants.CreatureState.AWAKE
	dodger.stance = Constants.Stance.ATTACK
	dodger.max_hp = 20
	dodger.current_hp = 20
	dodger.current_shield = 0
	dodger.apply_dodge_buff(0.80, 2, "test", "test")
	dodge_board.place_creature(dodger, Constants.BoardRow.FRONT, 0, false)
	var dodge_seed: int = 0
	while true:
		dodge_board.match_rng.seed = dodge_seed
		if dodge_board.match_rng.randf() < dodger.get_dodge_chance():
			break
		dodge_seed += 1
	dodge_board.match_rng.seed = dodge_seed
	var dodge_result: Dictionary = special_resolver.resolve_special(
		_make("tf_special_forest_stampede"), null, dodge_board, true)
	_ok("damaging Special can be dodged", dodge_result.targets_hit[0].result.get("dodged"), true)
	_ok("dodged Special deals no damage", dodger.current_hp, 20)

	# A SPELL special does not accidentally trigger MELEE resistance, and the committed tracer keeps
	# the Special ability's authored FIRE element.
	var spell_board: Object = load("res://icons_tcg/scripts/tcg_board_state.gd").new()
	var spell_target: Object = _make_for_side("bc_common_bard", false)
	spell_target.creature_state = Constants.CreatureState.AWAKE
	spell_target.stance = Constants.Stance.ATTACK
	spell_target.max_hp = 20
	spell_target.current_hp = 20
	spell_target.current_shield = 0
	spell_board.get_front_row(false)[0] = spell_target
	var fire_dance_result: Dictionary = special_resolver.resolve_special(
		_make("bc_special_fire_dance"), null, spell_board, true)
	_ok("SPELL Special bypasses MELEE-only resist", fire_dance_result.total_damage, 3)
	_ok("Special result carries authored FIRE element",
		fire_dance_result.targets_hit[0].result.get("element"), Constants.ElementType.FIRE)

	var fog_def: Object = db.get_card(&"sl_special_fog_of_war")
	_ok("Fog of War has no element", fog_def.special_ability.element, Constants.ElementType.NONE)
	var fog_board: Object = load("res://icons_tcg/scripts/tcg_board_state.gd").new()
	var fog_target: Object = _make("sl_pirate_grunt")
	fog_target.creature_state = Constants.CreatureState.AWAKE
	fog_board.get_front_row(true)[0] = fog_target
	var fog_shield: int = fog_target.current_shield
	special_resolver.resolve_special(_make("sl_special_fog_of_war"), null, fog_board, true)
	_ok("Fog of War grants +50% dodge", fog_target.get_dodge_chance(), 0.50)
	_ok("Fog of War lasts two turns", fog_target.board_aura_effects[0].ticks_remaining, 4)
	_ok("Fog of War no longer modifies SHD", fog_target.current_shield, fog_shield)

	var noxmist_board: Object = load("res://icons_tcg/scripts/tcg_board_state.gd").new()
	var noxmist_ally: Object = _make("tf_deer_herd")
	var noxmist_enemy: Object = _make_for_side("bc_common_bard", false)
	for body: Object in [noxmist_ally, noxmist_enemy]:
		body.creature_state = Constants.CreatureState.AWAKE
	noxmist_enemy.max_hp = 10
	noxmist_enemy.current_hp = 10
	noxmist_enemy.stance = Constants.Stance.ATTACK
	noxmist_board.get_front_row(true)[0] = noxmist_ally
	noxmist_board.get_front_row(false)[0] = noxmist_enemy
	special_resolver.resolve_special(_make("tf_special_noxmist"), null, noxmist_board, true)
	_ok("Noxmist grants allies +30% dodge", noxmist_ally.get_dodge_chance(), 0.30)
	_ok("Noxmist arms two poison pulses", noxmist_enemy.damage_over_time_effects[0].turns_remaining, 2)
	_ok("Noxmist deals no immediate damage", noxmist_enemy.current_hp, 10)
	noxmist_enemy.tick_damage_over_time()
	noxmist_enemy.tick_damage_over_time()
	_ok("Noxmist deals exactly 1 poison per turn for two turns", noxmist_enemy.current_hp, 8)
	_ok("Noxmist expires after two poison pulses", noxmist_enemy.damage_over_time_effects.is_empty(), true)
	_ok("Noxmist records ally and enemy board auras",
		noxmist_board.get_board_auras(true).size() + noxmist_board.get_board_auras(false).size(), 2)
	# End the cast turn. An enemy spawned in the following PLAY phase has missed the first eligible
	# upkeep and therefore inherits one future poison pulse, not a refreshed two-pulse effect.
	noxmist_board.tick_board_auras()
	var late_noxmist_enemy: Object = _make_for_side("il_legion_recruit", false)
	late_noxmist_enemy.creature_state = Constants.CreatureState.AWAKE
	noxmist_board.place_creature(late_noxmist_enemy, Constants.BoardRow.FRONT, 1, false)
	_ok("late enemy inherits Noxmist poison", late_noxmist_enemy.damage_over_time_effects.size(), 1)
	if not late_noxmist_enemy.damage_over_time_effects.is_empty():
		_ok("late enemy inherits only future Noxmist pulse",
			late_noxmist_enemy.damage_over_time_effects[0].get("turns_remaining"), 1)
	var noxmist_manager: Object = load("res://icons_tcg/scripts/tcg_match_manager.gd").new()
	noxmist_manager.board_state = noxmist_board
	_ok("profile lists friendly Noxmist aura", noxmist_manager.get_player_board_aura_effects(true).size(), 1)
	_ok("profile lists hostile Noxmist aura", noxmist_manager.get_player_board_aura_effects(false).size(), 1)
	noxmist_manager.free()

	var play_scorer: GDScript = load("res://icons_tcg/scripts/ai/ai_play_scorer.gd")
	var empty_counter_board: Object = load("res://icons_tcg/scripts/tcg_board_state.gd").new()
	var counter_hand: Variant = empty_counter_board.get_hand(false)
	counter_hand.append(_make_for_side("bc_firedancer", false))
	counter_hand.append(_make_for_side("bc_skydancer", false))
	var counter_plan: Array = play_scorer.score_play_actions(
		empty_counter_board, counter_hand, 99, 0,
		Constants.AIPersonalityMode.COUNTERSTEAL, 4, false)
	_ok("empty-board Countersteal AI retains a creature spawn",
		counter_plan.any(func(action: Dictionary) -> bool: return action.get("type", "") == "spawn"), true)

	var gear_board: Object = load("res://icons_tcg/scripts/tcg_board_state.gd").new()
	var gear_icon: Object = _make_for_side("tf_earth_witch_kat", false)
	var gear_minion: Object = _make_for_side("tf_deer_herd", false)
	for receiver: Object in [gear_icon, gear_minion]:
		receiver.creature_state = Constants.CreatureState.AWAKE
	gear_board.get_back_row(false)[0] = gear_icon
	gear_board.get_front_row(false)[0] = gear_minion
	var gear_card: Object = _make_for_side("tf_jagged_armor", false)
	var gear_actions: Array = play_scorer._score_gear(
		gear_card, 0, gear_board, Constants.AIPersonalityMode.DEFENSIVE)
	var icon_gear_score: float = -INF
	var minion_gear_score: float = -INF
	for action: Dictionary in gear_actions:
		if action.target == gear_icon:
			icon_gear_score = action.score
		elif action.target == gear_minion:
			minion_gear_score = action.score
	_ok("AI prioritizes an Icon for otherwise-equal Gear", icon_gear_score > minion_gear_score, true)

	var ritual: Object = _make_for_side("sl_special_blood_ritual", false)
	var conflict_plan: Array[Dictionary] = [
		{"type": "equip", "card": gear_card, "target": gear_minion, "score": 9.0},
		{"type": "equip", "card": gear_card, "target": gear_icon, "score": 8.0},
		{"type": "special", "card": ritual, "target": gear_minion, "score": 7.0},
	]
	var guarded_plan: Array = play_scorer._avoid_investing_in_planned_sacrifices(conflict_plan)
	var equips_sacrifice: bool = false
	var keeps_icon_fallback: bool = false
	for action: Dictionary in guarded_plan:
		if action.type == "equip" and action.target == gear_minion:
			equips_sacrifice = true
		if action.type == "equip" and action.target == gear_icon:
			keeps_icon_fallback = true
	_ok("AI drops Gear aimed at its planned sacrifice", equips_sacrifice, false)
	_ok("AI keeps a safe Gear fallback target", keeps_icon_fallback, true)

	var stampede_action: Dictionary = play_scorer._score_special(
		_make_for_side("tf_special_forest_stampede", true), 0, stampede_board,
		Constants.AIPersonalityMode.CONTROL, 4)
	_ok("AI will lead with Forest Stampede into a braced defender",
		not stampede_action.is_empty() and float(stampede_action.score) >= 0.0, true)
	var cases: Array = [
		["bc_flaming_knives", Constants.AttackType.RANGED, &"BURN_ON_HIT", "burn"],
		["sl_poison_knives", Constants.AttackType.RANGED, &"POISON_BLADES", "poison"],
		["tf_rusted_knives", Constants.AttackType.RANGED, &"SANGUINE_BLADES", "bleed"],
		["bc_flame_baton", Constants.AttackType.MELEE, &"BURN_ON_HIT", "burn"],
		["tf_rusty_axes", Constants.AttackType.MELEE, &"POISON_BLADES", "poison"],
		["tf_broken_sword", Constants.AttackType.MELEE, &"SANGUINE_BLADES", "bleed"],
	]
	for spec: Array in cases:
		var card: Object = db.get_card(StringName(spec[0]))
		var ability: Object = card.get_gear_ability()
		_ok("%s grants +1 DMG" % spec[0], card.attack, 1)
		_ok("%s is physical" % spec[0], ability.element, Constants.ElementType.PHYSICAL)
		_ok("%s damage type" % spec[0], ability.attack_type, spec[1])
		_ok("%s status rider" % spec[0], ability.keyword, spec[2])
		_ok("%s rider chance" % spec[0], ability.keyword_value, 100)
		var type_text: String = "RANGED" if spec[1] == Constants.AttackType.RANGED else "MELEE"
		_ok("%s compact description" % spec[0], ability.description,
			"Attacks now %s, PHYSICAL\n100%% chance to %s" % [type_text, spec[3]])

	# Stun gear adds rather than replacing the wearer's printed chance.
	var stunner: Object = _make("il_lucy_furr")
	stunner.stance = Constants.Stance.ATTACK
	_ok("printed stun starts at 50%", stunner.get_stun_chance(), 0.5)
	stunner.equip_gear(_make("bc_light_whip"))
	_ok("Light Whip adds 50% stun", stunner.get_stun_chance(), 1.0)
	var poi: Object = db.get_card(&"bc_enchanted_poi").get_gear_ability()
	_ok("Enchanted Poi authors +50% stun", poi.keyword_value, 50)
	var shovel: Object = db.get_card(&"gg_garden_shovel").get_gear_ability()
	var cleaver: Object = db.get_card(&"gg_gourmet_cleaver").get_gear_ability()
	var fork: Object = db.get_card(&"gg_grill_fork").get_gear_ability()
	_ok("Garden Shovel authors +100% stun", shovel.keyword_value, 100)
	_ok("Garden Shovel compact description", shovel.description, "100% chance to stun")
	var shovel_wearer: Object = _make("il_royal_guard")
	shovel_wearer.equip_gear(_make("gg_garden_shovel"))
	_ok("Garden Shovel makes a non-stunner's stun chance guaranteed",
		shovel_wearer.get_stun_chance(), 1.0)

	# Soothing Broth's preview and resolver share the same fixed heal amount, and the cleanse remains.
	var broth_board: Object = load("res://icons_tcg/scripts/tcg_board_state.gd").new()
	var broth_target: Object = _make("gg_line_cook")
	broth_target.current_hp = maxi(1, broth_target.max_hp - 4)
	broth_target.apply_element_stack(Constants.ElementType.POISON, 2)
	broth_board.get_front_row(true)[0] = broth_target
	var broth_before: int = broth_target.current_hp
	var broth_result: Dictionary = special_resolver.resolve_special(
		_make("gg_special_soothing_broth"), null, broth_board, true)
	_ok("Soothing Broth heals exactly 3 HP",
		broth_target.current_hp - broth_before, mini(3, broth_target.max_hp - broth_before))
	_ok("Soothing Broth still clears all element stacks", broth_target.element_stacks.is_empty(), true)
	_ok("Soothing Broth reports the landed heal",
		broth_result.get("total_healed", 0), mini(3, broth_target.max_hp - broth_before))
	_ok("Soothing Broth preview mirror says 3 HP",
		special_resolver.SPECIAL_PREVIEW.get(&"gg_special_soothing_broth", {}).get("heal"), 3)
	_ok("Gourmet Cleaver bleeds", cleaver.keyword, &"SANGUINE_BLADES")
	_ok("Gourmet Cleaver bleed chance", cleaver.keyword_value, 100)
	_ok("Gourmet Cleaver compact description", cleaver.description, "100% chance to bleed")
	_ok("Grill Fork shreds", fork.keyword, &"SHIELD_BREAK")
	_ok("Grill Fork shred chance", fork.keyword_value, 100)
	_ok("Grill Fork compact description", fork.description, "100% chance to shred")

	var shadow_wearer: Object = _make("il_royal_guard")
	shadow_wearer.creature_state = Constants.CreatureState.AWAKE
	shadow_wearer.equip_gear(_make("sl_ring_of_shadows"))
	shadow_wearer.equip_gear(_make("sl_shadow_cloak"))
	_ok("Shadow Cloak no longer adds dodge", shadow_wearer.get_dodge_chance(), 0.2)
	shadow_wearer.stance = Constants.Stance.ATTACK
	_ok("Shadow Cloak wearer targetable in ATTACK", shadow_wearer.is_untargetable(), false)
	shadow_wearer.stance = Constants.Stance.DEFENSE
	_ok("Shadow Cloak wearer untargetable in DEFENSE", shadow_wearer.is_untargetable(), true)

	var mead_wearer: Object = _make("tf_scraphopper")
	var mead: Object = _make("gg_hearty_mead")
	var potion_effect: GDScript = load("res://icons_tcg/scripts/effects/potion_effect.gd")
	_ok("Hearty Mead compact description", potion_effect.describe_per_turn(mead.definition),
		"1 HP/turn\nOverheals")
	var printed_max: int = mead_wearer.max_hp
	mead_wearer.equip_gear(mead)
	var mead_tick: Dictionary = mead_wearer.apply_consumable_upkeep()
	_ok("Hearty Mead is ordinary heal", mead_tick.get("kind"), &"heal")
	_ok("Hearty Mead does not raise max HP", mead_wearer.max_hp, printed_max)
	_ok("Hearty Mead surplus overheals", mead_wearer.overheal, 1)

	var board: Object = load("res://icons_tcg/scripts/tcg_board_state.gd").new()
	var mm: Node = load("res://icons_tcg/scripts/tcg_match_manager.gd").new()
	mm.board_state = board
	var melee: Object = _make("tf_deer_herd")
	melee.creature_state = Constants.CreatureState.AWAKE
	melee.stance = Constants.Stance.ATTACK
	var guard: Object = _make_for_side("il_royal_guard", false)
	guard.creature_state = Constants.CreatureState.AWAKE
	guard.stance = Constants.Stance.DEFENSE
	var parry_preview: Object = mm.preview_attack(melee, guard)
	_ok("melee preview shows parry damage", parry_preview.return_damage,
		guard.get_effective_attack())
	_ok("melee preview shows parry chance", parry_preview.return_damage_chance, 100)

	# Regression: Trashcat Litter is an ordinary PHYSICAL MELEE attacker. Several "counter all"
	# PARRY cards had accidentally serialized keyword_value=0, turning their advertised guarantee
	# into a literal 0% roll specifically in committed combat and its hover preview.
	var litter: Object = _make("tf_trashcat_litter")
	litter.creature_state = Constants.CreatureState.AWAKE
	litter.stance = Constants.Stance.ATTACK
	litter.max_hp = 100
	litter.current_hp = 100
	litter.current_shield = 0
	var expected_litter_counter: int = guard.get_effective_attack()
	mm._resolve_attack(litter, guard)
	_ok("Trashcat Litter is countered by PARRY", 100 - litter.current_hp,
		expected_litter_counter)

	var beast: Object = _make_for_side("tf_wild_beast_crispy", false)
	beast.creature_state = Constants.CreatureState.AWAKE
	beast.stance = Constants.Stance.DEFENSE
	var pip_preview: Object = mm.preview_attack(melee, beast)
	_ok("melee preview shows returned elemental pip", pip_preview.return_pip_element,
		int(Constants.ElementType.POISON))
	_ok("melee preview shows one returned pip", pip_preview.return_pip_count, 1)

	# Gourmet Guild's two frost wards are authored on DEF, so they are inactive while attacking and
	# return exactly the resource's stack_count in both hover preview and committed combat.
	for ward_id: String in ["gg_sous_chef", "gg_barkeep"]:
		var ward_def: Object = root.get_node("CardDatabase").get_card(StringName(ward_id))
		_ok("%s authors PIP_MELEE on DEF" % ward_id,
			ward_def.defense_ability.keyword, &"PIP_MELEE")
		_ok("%s authors a FROST ward" % ward_id,
			ward_def.defense_ability.element, Constants.ElementType.FROST)
		_ok("%s authors exactly one frost pip" % ward_id,
			ward_def.defense_ability.stack_count, 1)
		_ok("%s PIP_MELEE is DEF-gated" % ward_id,
			_both(ward_id, &"PIP_MELEE"), [false, true])
		var frost_ward: Object = _make_for_side(ward_id, false)
		frost_ward.creature_state = Constants.CreatureState.AWAKE
		frost_ward.stance = Constants.Stance.DEFENSE
		var fresh_melee: Object = _make("tf_deer_herd")
		fresh_melee.creature_state = Constants.CreatureState.AWAKE
		fresh_melee.stance = Constants.Stance.ATTACK
		fresh_melee.max_hp = 100
		fresh_melee.current_hp = 100
		var frost_preview: Object = mm.preview_attack(fresh_melee, frost_ward)
		_ok("%s preview returns FROST" % ward_id,
			frost_preview.return_pip_element, int(Constants.ElementType.FROST))
		_ok("%s preview returns exactly one pip" % ward_id,
			frost_preview.return_pip_count, 1)
		mm._resolve_attack(fresh_melee, frost_ward)
		_ok("%s committed melee returns exactly one frost pip" % ward_id,
			fresh_melee.element_stacks.get(Constants.ElementType.FROST, 0), 1)

	# The ranged mirror bypasses melee-only PARRY and PIP_MELEE exactly like committed combat.
	var knives: Object = _make("tf_rusted_knives")
	melee.equip_gear(knives)
	var ranged_preview: Object = mm.preview_attack(melee, guard)
	_ok("ranged preview has no parry return", ranged_preview.return_damage, 0)
	var ranged_pip_preview: Object = mm.preview_attack(melee, beast)
	_ok("ranged preview has no PIP_MELEE return", ranged_pip_preview.return_pip_count, 0)

	# PHYSICAL itself is stateless, like MAGIC. Only an explicitly authored keyword such as STUN or
	# POISON_BLADES may add a rider to a physical hit.
	var physical_attacker: Object = _make("il_legion_recruit")
	physical_attacker.creature_state = Constants.CreatureState.AWAKE
	physical_attacker.stance = Constants.Stance.ATTACK
	var physical_target: Object = _make_for_side("tf_scraphopper", false)
	physical_target.creature_state = Constants.CreatureState.AWAKE
	physical_target.max_hp = 10000
	physical_target.current_hp = 10000
	physical_target.current_shield = 0
	mm.board_state.match_rng.seed = 12345
	for _hit: int in range(64):
		mm._resolve_attack(physical_attacker, physical_target)
	_ok("plain PHYSICAL hits never stun", physical_target.lost_turn_count, 0)
	mm.free()
