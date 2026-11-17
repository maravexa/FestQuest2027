extends Node
const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Policy = preload("res://shared/progression/core_reward_policy.gd")
const Core = preload("res://shared/progression/core_campaign_rewards.gd")
const Timing = preload("res://shared/ui/reel_timing.gd")
const Adapter = preload("res://icons_tcg/scripts/persistence/tcg_campaign_rewards.gd")
var failures := 0
func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1
func _ready() -> void:
	if not Guard.require_isolated("Core reward policy"): AudioMgr.request_quit(2); return
	run.call_deferred()
func run() -> void:
	ProfileMgr.create_profile("Core rewards", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
	check(Policy.TIER_SPINS == {0:1,1:2,2:3,3:5,4:10}, "baseline spin allowances preserved")
	check(Policy.TIER_WIN_CHANCE == {0:.25,1:.25,2:.25,3:.25,4:.5}, "baseline win probabilities preserved")
	check(Policy.OUTCOME_SAME_TIER == .8 and Policy.OUTCOME_COLLECTABLE == .1 and Policy.collectable_chance(4) == 0, "conditional card and collectible bands preserved")
	check(Policy.ADJACENT_OUTCOMES == {0:[[10,"rarity",1]],1:[[5,"rarity",0],[5,"rarity",2]],2:[[5,"rarity",1],[5,"rarity",3]],3:[[5,"rarity",2],[5,"jackpot",0]],4:[[20,"jackpot",0]]}, "adjacent and jackpot bands preserved")
	check(Policy.JACKPOT_DOUBLOONS == 1000 and Policy.LOSERS_BRACKET_GUARANTEE == .5, "raw copper jackpot and losers championship probability preserved")
	var pool: Array = [CardDatabase.get_card(&"tf_scraphopper"),CardDatabase.get_card(&"mg_alchemist_cadence")]
	var parity := true
	for tier: int in 5:
		for index: int in 100:
			var id := "parity-%d-%d" % [tier,index]
			var plan := Core.freeze(id, {"season":0}, pool, tier, &"mg_alchemist_cadence", true)
			parity = parity and plan == Adapter.freeze(id, {"season":0}, pool, tier, &"mg_alchemist_cadence", true) and Core.valid_spins(plan, 10)
	check(parity, "shared resolver and compatibility adapter agree for 500 seeded plans")
	var legacy_path := OS.get_environment("CORE_REWARD_LEGACY_PATH")
	if not legacy_path.is_empty():
		var legacy: GDScript = load(legacy_path)
		var historical := true
		for tier: int in 5:
			for index: int in 100:
				var id := "legacy-%d-%d" % [tier,index]
				historical = historical and Core.freeze(id, {"season":0}, pool, tier, &"mg_alchemist_cadence", true) == legacy.freeze(id, {"season":0}, pool, tier, &"mg_alchemist_cadence", true)
		check(historical, "500 plans remain byte-equivalent to pre-extraction historical resolver")
	var balance := CurrencyMgr.get_currency("doubloons")
	var count := CardCollectionMgr.get_owned_count(&"tf_scraphopper")
	for mode: String in ["manual", "all"]:
		var machine := SlotMachineController.new()
		machine.show_spin_button = false
		machine.spin_count_override = 1
		machine.custom_spin_provider = func() -> Dictionary: return {"faces": [pool[0],pool[1],pool[0]]}
		add_child(machine)
		machine.configure(pool, 0, 0)
		check(machine.spin_timing_profile == Timing.profile(), "core machine defaults to shared authored cadence")
		await get_tree().process_frame
		await get_tree().process_frame
		var start := Time.get_ticks_usec()
		var locks: Array[float] = []
		machine.reel_settled.connect(func(_index: int) -> void: locks.append((Time.get_ticks_usec()-start)/1000000.0))
		if mode == "all": machine.spin_all()
		else: machine.spin_once()
		await machine.finished
		var elapsed := (Time.get_ticks_usec()-start)/1000000.0
		print("CADENCE ", mode, " locks=", locks, " complete=", elapsed)
		var expected: Array = Timing.profile()[mode]
		check(locks.size() == 3, mode + " locks all three production reels")
		for index in mini(3, locks.size()):
			check(absf(locks[index] - float(expected[index])/Timing.RATE) < .22, mode + " authored reel lock " + str(index))
		check(absf(elapsed - (float(expected[3])/Timing.RATE + (Timing.FINAL_PAUSE if mode == "all" else 0))) < .25, mode + " production completion has no extra legacy hold")
		machine.queue_free()
		await get_tree().process_frame
	check(CurrencyMgr.get_currency("doubloons") == balance and CardCollectionMgr.get_owned_count(&"tf_scraphopper") == count, "presentation-only providers cannot mint prizes")
	print("CORE REWARD POLICY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
