extends Node
const AV = preload("res://mods/iconic_elements/scripts/semantic_av.gd")
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Match = preload("res://mods/iconic_elements/scripts/match.gd")
const Loot = preload("res://mods/iconic_elements/scripts/loot_policy.gd")
const Collection = preload("res://mods/iconic_elements/scripts/collection_service.gd")
const Rewards = preload("res://mods/iconic_elements/scripts/reward_flow.gd")
const Progression = preload("res://mods/iconic_elements/scripts/progression_policy.gd")
const ProfileGuard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
class WaitingBattle extends Control:
	signal released
	func wait_for_presentations() -> void:
		await released

var failures := 0
var checks := 0
var catalog = Catalog.new()
var opponent: Array = []
var collection = Collection.new()

func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error("IconicElements rewards: " + label)

func _ready() -> void:
	if not ProfileGuard.require_isolated("Iconic Elements rewards"):
		AudioMgr.request_quit(2)
		return
	run.call_deferred()

func fresh() -> RefCounted:
	var engine = Match.new()
	check(engine.start(catalog.cards, [catalog.starter_deck(6), opponent], [6, 7], 128, 0), "start reward fixture")
	return engine

func flow(engine: RefCounted, level: int = 0, side: int = 0, pvp: bool = false) -> RefCounted:
	var rewards = Rewards.new()
	rewards.configure(engine, side, level, pvp, opponent)
	return rewards

func total_owned(season: int = -1) -> int:
	var count := 0
	for card: CardDefinition in CardDatabase.get_all_cards():
		if season < 0 or int(card.season) == season:
			count += CardCollectionMgr.get_owned_count(card.id)
	return count

func original_owned() -> int:
	collection.load_profile()
	var count := 0
	for amount: int in collection.owned_cards().values():
		count += amount
	return count

func check_loot_policy() -> void:
	var pool := Loot.pool(catalog.cards, ["etg_v_1600", "etg_v_1016", "etg_v_3016", "missing", "etg_v_1601", "etg_v_1601", "etg_v_1604", "etg_v_3600"])
	check(pool == ["etg_v_1601", "etg_v_1601", "etg_v_1604"], "ordinary levels exclude upgraded cards while retaining eligible deck duplicates")
	check(not Loot.eligible(catalog.cards["etg_v_1032"]), "generated-only cards excluded from loot")
	var nymph: Dictionary = Loot.roll(catalog.cards, ["etg_v_1620"])
	check(nymph.faces == [Loot.RELIC_ID, Loot.RELIC_ID, Loot.RELIC_ID] and nymph.card_id == Loot.RELIC_ID, "rarity15 Nymph replaces with Relic1033")
	var upgraded: Dictionary = Loot.roll(catalog.cards, ["etg_v_3620"], Callable(), true)
	check(upgraded.card_id == Loot.RELIC_ID and Loot.pool(catalog.cards, ["etg_v_3620"]).is_empty(), "upgraded eligibility is explicit and ordinary levels exclude it")
	var choices: Array = [0, 0, 1, 1, 1, 0, 1, 2]
	var rolled: Dictionary = Loot.roll(catalog.cards, ["etg_v_3600", "etg_v_1601"], func(_count: int) -> int: return int(choices.pop_front()), true)
	check(choices.is_empty() and rolled.faces == ["etg_v_3600", "etg_v_1601", "etg_v_1601"] and rolled.card_id == "", "False God uses its upgraded deck pool with the original candidate rolls")
	choices = [0, 1, 1, 0, 0, 0, 1]
	var pair: Dictionary = Loot.roll(catalog.cards, ["etg_v_1601", "etg_v_1604"], func(_count: int) -> int: return int(choices.pop_front()))
	check(pair.electrum == 5 and pair.card_id == "", "first-two pair awards5 Electrum without a card")
	choices = [0, 1, 1, 0, 1, 1, 1]
	rolled = Loot.roll(catalog.cards, ["etg_v_1601", "etg_v_1604"], func(_count: int) -> int: return int(choices.pop_front()))
	check(choices.is_empty() and rolled.faces == ["etg_v_1604", "etg_v_1604", "etg_v_1604"] and rolled.card_id == "etg_v_1604", "four weighted candidates and three draws with replacement pay only an exact match")
	check(Loot.roll(catalog.cards, ["etg_v_1600"]).faces.is_empty(), "all-free deck has no reward fallback into Icons")
	check(Loot.currency(0, 75, 100) == 1 and Loot.currency(3, 100, 100) == 40 and Loot.currency(4, 100, 100) == 80 and Loot.currency(6, 100, 100) == 120, "level rows apply full-health mastery to independent base+HP rewards")
	check(Loot.currency(3,150,100)==50, "overhealing is preserved: level-3 win50 plus refund10 can also produce60")

func check_score_consolidation() -> void:
	var state := Progression.initial()
	for index: int in 1102:
		var won := index % 2 == 0
		state = Progression.match_result(state, won, 0, 50, 100, {
			"match_id": "history-%d" % index, "settled_at": index + 1,
			"opponent": "Opponent", "opponent_deck": "Deck %d" % index,
			"opponent_portrait_id": "etg_v_1603", "match_duration_seconds": 90,
			"turns": 8, "opponent_hp": 0, "opponent_max_hp": 100,
			"player_deck_remaining": 12, "opponent_deck_remaining": 7})
	var history: Array = state.score_history
	var archive: Array = state.score_archive
	var represented := history.size()
	for bucket: Dictionary in archive:
		represented += int(bucket.match_count)
	check(history.size() == Progression.HISTORY_LIMIT
		and history[Progression.POINT_LIMIT - 1].kind == "point"
		and history[Progression.POINT_LIMIT].kind == "detail",
		"score retention keeps 900 compact points followed by 100 detailed matches")
	check(not archive.is_empty() and archive.size() <= Progression.ARCHIVE_LIMIT
		and archive.all(func(bucket: Dictionary) -> bool: return bucket.kind == "rollup"),
		"older score points use a fixed-size aggressive rollup archive")
	check(int(state.match_count) == 1102 and represented == 1102 and Progression.valid(state),
		"consolidation preserves total match count, score continuity and a valid profile schema")
	check(Progression.chart_entries(state).size() <= Progression.HISTORY_LIMIT + Progression.ARCHIVE_LIMIT,
		"chart storage remains capped at the configured sample budget")

func run() -> void:
	var profile := get_node("/root/ProfileMgr")
	profile.create_profile("IconicElements Rewards Test", "res://icons_tcg/data/test/test_player_deck.tres")
	catalog.rebuild(CardDatabase.get_all_cards())
	opponent = catalog.starter_deck(7)
	collection.configure(catalog)
	check(collection.choose_starter(6) == OK, "reward fixture owns its selected Original starter")
	check_loot_policy()
	check_score_consolidation()
	var engine = fresh()
	var rewards = flow(engine)
	var prize_cards: Array[CardDefinition] = rewards.reward_cards()
	check(not prize_cards.is_empty() and prize_cards.size() == Loot.pool(catalog.cards, opponent).size(), "reward pool retains Original deck identity and eligible weighting")
	for prize: CardDefinition in prize_cards:
		check(str(prize.id).begins_with("etg_v_") and Rewards.card_allowed(prize), "prizes retain Original IDs instead of donating art IDs")
	var balance: int = CurrencyMgr.get_currency(Collection.CURRENCY_ID)
	check(rewards.settle().is_empty() and CurrencyMgr.get_currency(Collection.CURRENCY_ID) == balance, "active games never pay")
	engine.winner = 0
	var doubloons_before := CurrencyMgr.get_doubloons_raw()
	var paid: Dictionary = rewards.settle()
	check(CurrencyMgr.get_currency(Collection.CURRENCY_ID) == balance, "result preview does not save match payout")
	check(rewards.flush(), "no-spin result saves at completion")
	check(CurrencyMgr.get_doubloons_raw() == doubloons_before, "Elements rewards leave shared Doubloons untouched")
	check(paid.fresh and paid.doubloons == 2 and paid.spins == 0 and paid.full_health_bonus,
		"Level 0 doubles Electrum for a full-health victory without adding spins")
	check(CurrencyMgr.get_currency(Collection.CURRENCY_ID) == balance + int(paid.doubloons), "legitimate currency credited")
	collection.load_profile()
	var first_history: Array = collection.progression_state().get("score_history", [])
	check(first_history.size() == 1 and first_history[0].match_id == engine.match_id
		and first_history[0].won and first_history[0].score_before == 0
		and first_history[0].score_delta == 2 and first_history[0].score_after == 2,
		"campaign settlement records one inspectable score point with its exact delta")
	check(AchievementMgr.is_unlocked(&"mod:iconic_elements:first_victory"), "settled campaign win earns mod achievement")
	check(rewards.settle() == paid and CurrencyMgr.get_currency(Collection.CURRENCY_ID) == balance + int(paid.doubloons), "repeated terminal settlement pays once")
	var duplicate = flow(engine)
	check(not duplicate.settle().fresh and duplicate.settle().spins == 0, "new result presenter cannot reclaim spent receipt")
	check(CurrencyMgr.get_currency(Collection.CURRENCY_ID) == balance + int(paid.doubloons), "persistent receipt prevents duplicate currency")
	var achievements: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(profile.get_profile_path("achievements.json")))
	check(int(achievements.mod_progress.get("mod:iconic_elements:campaign_win", 0)) == 1, "persistent receipt prevents duplicate achievement progress")
	var receipt_path: String = profile.get_profile_path(Rewards.RECEIPT_FILE)
	var stored: Variant = JSON.parse_string(FileAccess.get_file_as_string(receipt_path))
	check(stored is Dictionary and stored.matches.has(engine.match_id), "receipt persisted under origin profile")
	var receipt_before := FileAccess.get_file_as_string(receipt_path)
	engine.winner = 1 # Model a stale presenter; persisted outcome remains authoritative.
	var replay = flow(engine)
	check(int(replay.settle().get("winner", -1)) == 0, "duplicate receipt retains first settled winner")
	var replay_screen: PostGameController = replay.present(self)
	check(replay_screen.title_label.text.to_upper().contains("VICTORY"), "reentered result displays persisted first winner")
	check(replay.present(self) == replay_screen, "duplicate result entry reuses one screen")
	replay.cancel()
	replay_screen.queue_free()
	await get_tree().process_frame
	engine.winner = 0
	check(FileAccess.get_file_as_string(receipt_path) == receipt_before, "duplicate result entry does not rewrite receipt")
	for level: int in range(7):
		var won = fresh()
		won.winner = 0
		var expected: Array[int] = [0, 1, 2, 3, 3, 3, 3]
		var level_flow := flow(won, level)
		if level == 6:
			level_flow.opponent_ids = ["etg_v_3620"]
		var grant: Dictionary = level_flow.settle()
		check(level_flow.flush(), "explicit result exit commits staged match")
		check(grant.spins == expected[level], "level %d uses its configured Spoils of War spins" % level)
	var lost = fresh()
	lost.winner = 1
	balance = CurrencyMgr.get_currency(Collection.CURRENCY_ID)
	var lost_flow = flow(lost, 6)
	var loss: Dictionary = lost_flow.settle()
	check(lost_flow.flush(), "no-spin defeat commits at completion")
	var loss_screen: PostGameController = lost_flow.present(self)
	await get_tree().process_frame
	check(loss_screen._slot_placeholder.text.is_empty(), "loss Spoils message is blank")
	loss_screen.queue_free()
	check(loss.fresh and loss.spins == 0 and loss.doubloons == 0 and CurrencyMgr.get_currency(Collection.CURRENCY_ID) == balance, "defeat/concede no reward or currency penalty")
	collection.load_profile()
	var loss_point: Dictionary = collection.progression_state().score_history.back()
	check(not loss_point.won and loss_point.level == 6 and loss_point.score_delta == -30
		and loss_point.score_after == loss_point.score_before - 30,
		"campaign defeats append a negative score point")
	var sandbox = fresh()
	sandbox.set_meta("iconic_elements_sandbox_used", true)
	sandbox.winner = 0
	var sandbox_grant: Dictionary = flow(sandbox, 6).settle()
	check(not sandbox_grant.fresh and sandbox_grant.doubloons == 0 and sandbox_grant.spins == 0
		and str(sandbox_grant.note).contains("Sandbox") and CurrencyMgr.get_currency(Collection.CURRENCY_ID) == balance,
		"sandbox-touched matches never award currency, progression or spins")
	for seat: int in [0, 1, -1]:
		var online = fresh()
		online.winner = 0
		var grant: Dictionary = flow(online, 6, seat, true).settle()
		check(grant.spins == 0 and grant.doubloons == 0 and CurrencyMgr.get_currency(Collection.CURRENCY_ID) == balance, "PVP/spectator grants nothing for seat%d" % seat)
	var spectator: Dictionary = flow(fresh(), 6, -1).settle()
	check(spectator.is_empty(), "spectator active fixture remains unsettled")
	achievements = JSON.parse_string(FileAccess.get_file_as_string(profile.get_profile_path("achievements.json")))
	check(int(achievements.mod_progress.get("mod:iconic_elements:campaign_win", 0)) == 8, "losses, PVP and spectators do not advance campaign achievements")
	var normalized = fresh()
	normalized.players[0].max_hp = 200
	normalized.players[0].hp = 150
	normalized.winner = 0
	normalized.set_meta("iconic_elements_entry_cost", 5)
	var scaled: Dictionary = flow(normalized, 2).settle()
	check(scaled.doubloons == 17, "Original HP reward uses HP/100 and refunds actual entry cost without mastery at150/200")
	var wrong_profile = fresh()
	var bound = flow(wrong_profile)
	bound.profile_id = "not-the-active-profile"
	wrong_profile.winner = 0
	balance = CurrencyMgr.get_currency(Collection.CURRENCY_ID)
	check(not bound.settle().fresh and CurrencyMgr.get_currency(Collection.CURRENCY_ID) == balance, "origin profile guard rejects switched profile")
	var unreadable = fresh()
	var blocked = flow(unreadable)
	blocked.profile_path = profile.get_profile_path("invalid_elements_receipts.json")
	var invalid := FileAccess.open(blocked.profile_path, FileAccess.WRITE)
	invalid.store_string("{not-valid")
	invalid.close()
	unreadable.winner = 0
	check(not blocked.settle().fresh and CurrencyMgr.get_currency(Collection.CURRENCY_ID) == balance, "invalid receipt file cannot grant untracked rewards")
	var allowed: CardDefinition = prize_cards[0]
	var excluded: CardDefinition = CardDatabase.get_card(&"mg_fire_mage_mik")
	var slots := SlotMachineController.new()
	add_child(slots)
	check(is_equal_approx(SlotMachineController.SPIN_DURATION + SlotMachineController.LOCK_DURATION + SlotMachineController.RESULT_HOLD, 4.0)
		and is_equal_approx(SlotMachineController.SPIN_DURATION, 1.0)
		and is_equal_approx(SlotMachineController.LOCK_DURATION, 2.0)
		and is_equal_approx(SlotMachineController.RESULT_HOLD, 1.0),
		"shared reels divide every four-second spin into spin, lock and result phases")
	slots.reward_card_filter = Rewards.card_allowed
	slots.reward_card_texture = rewards._card_texture
	slots.configure([excluded, allowed], 0)
	check(slots._pool == [allowed], "mod filter rejects core Icons prize IDs")
	slots.reward_card_filter = Callable()
	slots.reward_card_texture = Callable()
	slots.configure([excluded, CardDatabase.get_card(&"mg_ice_mage_ram")], 0)
	check(slots._pool.size() == 2 and slots._spins_remaining == 1, "unset hooks preserve standard pool and spin count")
	check(not slots.custom_spin_provider.is_valid(), "standard reels retain standard RNG tables")
	slots.queue_free()
	await get_tree().process_frame
	var champion = fresh()
	champion.winner = 0
	var prize_flow = flow(champion, 6)
	prize_flow.opponent_ids = ["etg_v_3620"]
	var base_match_reward := int(prize_flow.settle().doubloons)
	var original_window_size := get_window().size
	var original_content_scale_size := get_window().content_scale_size
	var result: PostGameController = prize_flow.present(self)
	for _frame: int in 3:
		await get_tree().process_frame
	check(result != null and result.visible and result._slot_machine._spins_remaining == 3, "shared PostGameController opens actual FalseGod spoils")
	check(not result.note_label.visible, "Elements results omit the extra title-band note")
	check(not result._title_band.visible, "Elements victory removes empty upper band")
	check(result._spin_counter.visible and result._spin_counter_label.text == "SPINS\n3",
		"Elements spins appear in the left Spoils square")
	check(absf(result._spin_counter.get_global_rect().position.x
		- result._spoils_stage.get_global_rect().position.x) <= 2.0
		and absf(result._reward_flash.get_global_rect().end.x
		- result._spoils_stage.get_global_rect().end.x) <= 2.0,
		"spin count and latest prize occupy opposite Spoils edges")
	var reel_rect: Rect2 = (result._slot_machine._reels[0]["panel"] as Control).get_global_rect().merge(
		(result._slot_machine._reels[2]["panel"] as Control).get_global_rect())
	check(absf(result._spin_counter.get_global_rect().get_center().y - reel_rect.get_center().y) <= 2.0
		and absf(result._reward_flash.get_global_rect().get_center().y - reel_rect.get_center().y) <= 2.0
		and absf(reel_rect.get_center().y - result._spoils_stage.get_global_rect().get_center().y) <= 2.0,
		"spin count, centred reels and latest prize share one horizontal axis")
	check(result._slot_machine._status_label.get_global_rect().end.y < reel_rect.position.y,
		"the Electrum total floats above without shifting the reels")
	get_window().size = Vector2i(1024, 600)
	get_window().content_scale_size = Vector2i(1024, 600)
	for _frame: int in 5:
		await get_tree().process_frame
	reel_rect = (result._slot_machine._reels[0]["panel"] as Control).get_global_rect().merge(
		(result._slot_machine._reels[2]["panel"] as Control).get_global_rect())
	var spoils_rect := result._spoils_stage.get_global_rect()
	check(result._slot_machine.reel_scale > 0.7 and spoils_rect.encloses(reel_rect),
		"1024x600 gives the three primary reels the body instead of pinning them to the minimum scale")
	check(spoils_rect.encloses(result._spin_counter.get_global_rect())
		and spoils_rect.encloses(result._reward_flash.get_global_rect()),
		"1024x600 keeps both secondary Spoils panels contained around the reels")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(OS.get_environment("PARITY_PCM_DIR").get_base_dir()+"/spoils-1024x600.png")
	get_window().size = Vector2i(600, 900)
	get_window().content_scale_size = Vector2i(600, 900)
	for _frame: int in 5:
		await get_tree().process_frame
	var narrow_reel_edge: float = (result._slot_machine._reels[0]["panel"] as Control).size.x
	check(narrow_reel_edge > result._spin_counter.size.x
		and narrow_reel_edge > result._reward_flash.size.x,
		"narrow layouts shrink side readouts before shrinking the primary reels")
	spoils_rect = result._spoils_stage.get_global_rect()
	reel_rect = (result._slot_machine._reels[0]["panel"] as Control).get_global_rect().merge(
		(result._slot_machine._reels[2]["panel"] as Control).get_global_rect())
	check(spoils_rect.encloses(reel_rect)
		and spoils_rect.encloses(result._spin_counter.get_global_rect())
		and spoils_rect.encloses(result._reward_flash.get_global_rect())
		and not reel_rect.intersects(result._spin_counter.get_global_rect())
		and not reel_rect.intersects(result._reward_flash.get_global_rect()),
		"narrow Spoils geometry remains contained and non-overlapping")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(OS.get_environment("PARITY_PCM_DIR").get_base_dir()+"/spoils-600x900.png")
	get_window().size = original_window_size
	get_window().content_scale_size = original_content_scale_size
	for _frame: int in 5:
		await get_tree().process_frame
	check(result._rewards_note_label.visible and result._rewards_note_label.text.contains("Win (full HP ×2)") and result._rewards_note_label.text.contains("Entry refund:") and result._rewards_note_label.text.contains("Reel bonuses: 0"),
		"Rewards tab separates full-health win, refund and reel bonuses")
	var spin_balance := CurrencyMgr.get_currency(Collection.CURRENCY_ID)
	check(result._slot_machine._status_label.text == "ELECTRUM: %d" % base_match_reward,
		"the gold reel caption starts with this match's Electrum reward rather than the profile balance")
	check(result._slot_machine._status_label.get_theme_color("font_color").is_equal_approx(Color("#FFD24A")),
		"the Electrum caption retains the former Spins text color")
	var copies := original_owned()
	var icons_copies := total_owned()
	var s27_copies := total_owned(Constants.Season.S27)
	var private_reward_cues: Array[int] = []
	var cue_listener := func(_id, stream, _voice) -> void:
		var offset := int(stream.get_meta("original_placement", 0))
		if offset in [6510321, 6510346]:
			private_reward_cues.append(offset)
	AudioMgr.sfx_started.connect(cue_listener)
	await wait_save(result)
	result._on_action_pressed()
	check(result._slot_machine.is_spinning(), "SPIN ALL starts real reward machine")
	var flashed_cards: Array[String] = []
	var pair_pre_balances: Array[String] = []
	var pair_balances: Array[String] = []
	var pair_sound_times: Array[int] = []
	result._slot_machine.reel_settled.connect(func(index: int) -> void:
		if index == 0:
			pair_pre_balances.append(result._slot_machine._status_label.text)
		if index == 1:
			pair_balances.append(result._slot_machine._status_label.text)
			pair_sound_times.append(int(AudioMgr._last_played_ms.get(&"attack_magic", -1))))
	result._slot_machine.card_won.connect(func(card: CardDefinition) -> void:
		if result._reward_flash_texture.texture != null and result._reward_flash_name.text == card.card_name:
			flashed_cards.append(card.card_name))
	await result._slot_machine.finished
	await wait_save(result)
	check(not result._slot_machine.has_spins_remaining() and result._slot_machine._spins_remaining == 0, "all three Original FalseGod spins consumed")
	check(CurrencyMgr.get_currency(Collection.CURRENCY_ID) == spin_balance + base_match_reward + 15, "match and three triples also receive their first-two matching5 Electrum each")
	check(pair_pre_balances == ["ELECTRUM: %d" % base_match_reward,
		"ELECTRUM: %d" % (base_match_reward + 5), "ELECTRUM: %d" % (base_match_reward + 10)],
		"matching Electrum remains presentation-latched while the second reel is still spinning")
	check(pair_balances == ["ELECTRUM: %d" % (base_match_reward + 5),
		"ELECTRUM: %d" % (base_match_reward + 10), "ELECTRUM: %d" % (base_match_reward + 15)],
		"every matching pair refreshes the Electrum caption exactly when its second reel locks")
	if AV.private_enabled():
		check(private_reward_cues.count(6510321) == 3 and private_reward_cues.count(6510346) == 3,
			"private pairs and triples dispatch their distinct original child frames exactly once")
	else:
		check(pair_sound_times.size() == 3 and pair_sound_times[0] >= 0
			and pair_sound_times[0] < pair_sound_times[1] and pair_sound_times[1] < pair_sound_times[2],
			"every matching pair plays the spell sound on its second reel")
	AudioMgr.sfx_started.disconnect(cue_listener)
	check(result._rewards_doubloon_label.text=="Match credit: +%d Electrum" % (base_match_reward+15), "Rewards summary includes the same latched reel credit")
	check(result._rewards_note_label.text.contains("Reel bonuses: 15") and result._rewards_note_label.text.ends_with("Total credit: %d" % (base_match_reward+15)), "reward breakdown follows the same second-reel latch and exact paid total")
	check(result._spin_counter_label.text == "SPINS\n0", "the left square tracks spins remaining through the sequence")
	check(original_owned() == copies + 3, "three matching Relic outcomes persist in EtG collection")
	check(total_owned() == icons_copies, "EtG rewards never write donor cards into core Icons collection")
	check(result._won_cards.size() == 3 and result._won_cards[0].id == StringName(Loot.RELIC_ID), "shared result tiles name actual Original prize")
	check(flashed_cards.size() == 3 and result._reward_flash_texture.texture == null,
		"each won card flashes beside the shared reels and the final flash clears when spins finish")
	check(result._reward_texture(result._reward_entries[0]) != null, "Original prize uses mapped card art in reward tile")
	var reward_tiles := result._rewards_row.get_children()
	var reward_images: Array[Node] = reward_tiles[0].find_children("*", "TextureRect", true, false) if not reward_tiles.is_empty() else []
	var reward_labels: Array[Node] = reward_tiles[0].find_children("*", "Label", true, false) if not reward_tiles.is_empty() else []
	check(not reward_images.is_empty() and reward_images[0].visible
		and reward_images[0].stretch_mode == TextureRect.STRETCH_SCALE
		and reward_images[0].texture is AtlasTexture
		and reward_labels.any(func(label: Label) -> bool: return label.text == result._won_cards[0].card_name),
		"Rewards tab fills focused card art and preserves the awarded card name")
	result._on_reward_tile_pressed(0)
	check(result._reward_preview != null and result._reward_preview.find_children("*", "CardDetailCreaturePanel", true, false).size() == 1, "reward tile opens shared mod-specific detail preview")
	result._close_reward_preview()
	check(total_owned(Constants.Season.S27) == s27_copies, "claim spins cannot award S27 cards")
	var after_cards := original_owned()
	balance = CurrencyMgr.get_currency(Collection.CURRENCY_ID)
	result._slot_machine.spin_all()
	check(not result._slot_machine.is_spinning() and original_owned() == after_cards and CurrencyMgr.get_currency(Collection.CURRENCY_ID) == balance, "spent spins cannot be replayed")
	var back := [false]
	result.back_requested.connect(func() -> void: back[0] = true)
	await wait_save(result)
	result._on_action_pressed()
	check(back[0], "CONTINUE emits menu dismissal")
	prize_flow.cancel()
	result.queue_free()
	await get_tree().process_frame
	var reopen: Dictionary = flow(champion, 6).settle()
	check(reopen.spins == 0 and reopen.doubloons == 0 and original_owned() == after_cards, "reopening a finished result cannot farm rewards")
	var abandoned = fresh()
	abandoned.winner = 0
	var abandoned_flow = flow(abandoned, 1)
	abandoned_flow.opponent_ids = ["etg_v_1620"]
	var abandoned_result: PostGameController = abandoned_flow.present(self)
	abandoned_result._on_action_pressed()
	check(abandoned_flow.flush(), "explicit exit flushes the started spin")
	abandoned_flow.cancel()
	await abandoned_result._slot_machine.finished
	check(original_owned() == after_cards + 1, "exit retains the staged started spin and forfeits unstarted spins")
	abandoned_result.queue_free()
	await get_tree().process_frame
	var retry_engine = fresh()
	retry_engine.winner = 0
	var retry_flow = flow(retry_engine, 1)
	retry_flow.opponent_ids = ["etg_v_1603"]
	check(retry_flow.settle().fresh, "retry fixture settles match first")
	var before_retry := original_owned()
	var retry_balance := CurrencyMgr.get_currency(Collection.CURRENCY_ID)
	var blocker := ProfileMgr.get_profile_path(Collection.FILE_NAME) + ".tmp"
	check(DirAccess.make_dir_recursive_absolute(blocker) == OK, "inject spin participant failure")
	var retried: Dictionary = retry_flow.roll_spin()
	check(retried.faces.size() == 3 and not retry_flow.flush(), "revealed batch remains pending on write failure")
	check(DirAccess.remove_absolute(blocker) == OK, "release spin participant failure")
	check(retry_flow.flush() and retried.card != null and original_owned() == before_retry + 1 and CurrencyMgr.get_currency(Collection.CURRENCY_ID) == retry_balance + retry_flow._base_reward() + 5, "live retry commits the same result and spin exactly once")
	check(retry_flow.roll_spin().faces.is_empty() and original_owned() == before_retry + 1, "retry did not create an additional spin entitlement")
	var menu: Control = load("res://mods/iconic_elements/scenes/main_menu.tscn").instantiate()
	add_child(menu)
	var menu_deadline := Time.get_ticks_msec() + 10000
	while not menu.get_meta("menu_ready", false) and Time.get_ticks_msec() < menu_deadline:
		await get_tree().process_frame
	check(menu.get_meta("menu_ready", false), "campaign ready before match input")
	menu._start_level(0)
	menu.match_state.winner = 1
	menu._reward_flow.settle()
	await menu._show_results()
	check(menu._overlay is PostGameController and menu._overlay.visible, "normal terminal action replaces board with postgame")
	await wait_save(menu._overlay)
	menu._overlay._on_action_pressed()
	check(menu._overlay == null and menu._profile_bar.visible and menu._menu.visible, "result dismissal restores usable menu and ProfileBar")
	menu._start_level(1)
	balance = CurrencyMgr.get_currency(Collection.CURRENCY_ID)
	menu.match_state.winner = 0
	menu._reward_flow.settle()
	await menu._show_results()
	check(menu._overlay is PostGameController and menu._overlay._slot_machine.has_spins_remaining(), "resolved Original match automatically opens Spoils of War")
	check(CurrencyMgr.get_currency(Collection.CURRENCY_ID) == balance, "normal winning action defers payout until spins finish")
	await wait_save(menu._overlay)
	menu._overlay._on_action_pressed()
	await menu._overlay._slot_machine.finished
	await wait_save(menu._overlay)
	menu._overlay._on_action_pressed()
	check(menu._overlay == null and menu._profile_bar.visible, "claiming win spins then Continue restores menu")
	menu._start_level(0)
	menu.match_state.winner = 1
	menu._reward_flow.settle()
	var old_board: Control = menu._overlay
	menu.remove_child(old_board)
	old_board.queue_free()
	var waiting := WaitingBattle.new()
	menu.add_child(waiting)
	menu._overlay = waiting
	menu._show_results()
	check(menu._results_shown, "terminal presentation waits on the captured battle")
	menu._close_overlay()
	menu._start_level(0)
	var replacement: Control = menu._overlay
	var replacement_flow: RefCounted = menu._reward_flow
	waiting.released.emit()
	check(menu._overlay == replacement and menu._reward_flow == replacement_flow,
		"cancelled terminal callback cannot replace or cancel the reentered battle")
	check(menu.match_state.winner < 0, "reentered active match remains unsettled")
	menu._close_overlay()
	menu.queue_free()
	await get_tree().process_frame
	print("ICONIC ELEMENTS REWARDS: %s (%d checks; %d failures)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)

func wait_save(screen:PostGameController)->void:
	if screen._spins_pending():return
	if not screen._saving and not screen._save_complete:screen._begin_reward_save()
	var deadline:int=Time.get_ticks_msec()+5000
	while screen._saving and Time.get_ticks_msec()<deadline:await get_tree().process_frame
	check(screen._save_complete,"durable result save finishes before Continue")
