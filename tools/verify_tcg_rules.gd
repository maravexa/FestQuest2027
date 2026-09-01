## verify_tcg_rules.gd — headless check for the Icons TCG rules invariants a compile pass cannot see.
##
##     godot --headless --script tools/verify_tcg_rules.gd
##
## Prints one line per check and exits non-zero on any failure, so it drops into CI as-is. Three
## groups, each guarding a rule that has regressed before:
##
##   1. SPAWN COSTS — support is flat at one point except Common Gear (the potion tier), which is
##      free. Asserted against the real CardDatabase, class by class and rarity by rarity.
##   2. STANCE-AWARE KEYWORDS — the contract in docs/ICONS_AND_MINIONS.md -> "Stance decides when a
##      keyword is live": the ability slot a keyword is printed on decides when it is live, a slot
##      assignment beats the top-level index array, passives are always on, and equipped GEAR is
##      never stance-gated. This is the invariant that broke and let Mages splash in DEFENSE stance.
##   3. SP_DRAIN + AURAS — Mushroom Spirit Taylor's Spore Blight taxes the opponent's spawn-point
##      refresh only while she holds ATTACK stance, and an aura broadcaster switches off when it
##      braces.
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
	_test_costs()
	_test_stance_keywords()
	_test_despawn()
	print("")
	print("FAILURES: ", _fails.size() if not _fails.is_empty() else "none")
	for f in _fails:
		print("   ", f)
	quit(1 if not _fails.is_empty() else 0)
	return true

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
	_ok("gear  common", by_class_rarity.get("2/0"), 0)
	_ok("gear  odd", by_class_rarity.get("2/1"), 1)
	_ok("gear  rare", by_class_rarity.get("2/2"), 1)
	_ok("gear  exotic", by_class_rarity.get("2/3"), 1)
	# No Common Specials are shipped (the class starts at Odd), so price the rung off the ladder.
	_ok("special common (ladder)", metrics.special_spawn_cost(0), 1)
	_ok("special odd", by_class_rarity.get("3/1"), 1)
	_ok("special rare", by_class_rarity.get("3/2"), 1)
	_ok("special exotic", by_class_rarity.get("3/3"), 1)

# --- 2. Stance-aware keywords ------------------------------------------------

func _make(card_id: String) -> Object:
	var db: Node = root.get_node("CardDatabase")
	var inst_script: GDScript = load("res://icons_tcg/scripts/tcg_card_instance.gd")
	return inst_script.create_from_definition(db.get_card(StringName(card_id)), true)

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
	# VALOR (was COMMAND) on the attack ability, SP_GAIN on the defense ability, UNTARGETABLE_UNTIL_LAST passive.
	_ok("il_empress_rachel VALOR", _both("il_empress_rachel", &"VALOR"), [true, false])
	_ok("il_empress_rachel SP_GAIN", _both("il_empress_rachel", &"SP_GAIN"), [false, true])
	_ok("il_empress_rachel UNTARGETABLE_UNTIL_LAST", _both("il_empress_rachel", &"UNTARGETABLE_UNTIL_LAST"), [true, true])
	# VALOR on an attack ability (minstrels) vs on a passive (S26 blacksmith).
	_ok("bc_minstrel_austin VALOR", _both("bc_minstrel_austin", &"VALOR"), [true, false])
	_ok("s26_ra_blacksmith_rio VALOR", _both("s26_ra_blacksmith_rio", &"VALOR"), [true, true])
	# PARRY on a defense ability + top-level index -> DEFENSE only.
	_ok("il_royal_guard PARRY", _both("il_royal_guard", &"PARRY"), [false, true])
	# The Royal General / Royal Captain slot swap: PARRY moved to the PASSIVE slot (always on),
	# INSPIRE to the DEFENSE ability (live only while they brace).
	_ok("il_royal_general_daniel PARRY", _both("il_royal_general_daniel", &"PARRY"), [true, true])
	_ok("il_royal_general_daniel INSPIRE", _both("il_royal_general_daniel", &"INSPIRE"), [false, true])
	_ok("il_royal_captain_tony INSPIRE", _both("il_royal_captain_tony", &"INSPIRE"), [false, true])
	# The stance-blind read must still see everything, in either stance.
	var mik: Object = _make("mg_fire_mage_mik")
	mik.stance = 1
	_ok("intrinsic read still stance-blind", mik.has_intrinsic_keyword(&"SPLASH"), true)
	# Gear keywords are worn properties: never gated by the wearer's stance.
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

	# Activated actions stay stance-blind on purpose.
	var michael: Object = _make("mg_conjurer_michael")
	michael.stance = 0
	_ok("mg_conjurer_michael RAISE_DEAD intrinsic in ATTACK",
		michael.has_intrinsic_keyword(&"RAISE_DEAD"), true)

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
	_ok("resulting spawn points (4 - 1)",
		maxi(0, Constants.SPAWN_POINTS_PER_TURN - mm._despawn_penalty_against(true)), 3)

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
