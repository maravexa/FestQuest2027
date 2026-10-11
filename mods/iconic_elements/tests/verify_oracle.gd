extends Node
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Collection = preload("res://mods/iconic_elements/scripts/collection_service.gd")
const Oracle = preload("res://mods/iconic_elements/scripts/oracle_service.gd")
const OracleView = preload("res://mods/iconic_elements/scripts/oracle_view.gd")
const Match = preload("res://mods/iconic_elements/scripts/match.gd")
const ProfileGuard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
var checks := 0
var failures := 0

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error("Oracle: " + message)

func _ready() -> void:
	if not ProfileGuard.require_isolated("Elements Oracle"):
		AudioMgr.request_quit(2)
		return
	run.call_deferred()

func run() -> void:
	ProfileMgr.create_profile("Oracle audit", "res://icons_tcg/data/test/test_player_deck.tres")
	var profile := str(ProfileMgr.get_profile_id())
	var catalog := Catalog.new()
	catalog.rebuild(CardDatabase.get_all_cards())
	var collection := Collection.new()
	collection.configure(catalog)
	check(collection.choose_starter(6) == OK, "starter foundation")
	var oracle := Oracle.new()
	oracle.configure(catalog)
	var core_money := CurrencyMgr.get_doubloons_raw()
	var before: Dictionary = collection.owned_cards()
	var today := Oracle.utc_day()
	var claimed: Dictionary = oracle.claim(today, 2027)
	check(claimed.get("ok", false) and claimed.get("fresh", false), "first daily claim commits")
	if not claimed.get("ok", false):
		get_tree().quit(1)
		return
	var fortune: Dictionary = claimed.fortune
	check(not str(fortune.get("fortune_text", "")).is_empty(), "claim persists card-specific fortune text")
	check(not str(fortune.get("pet_id", "")).is_empty() and int(fortune.get("pet_battles", 0)) == Oracle.PET_BATTLES,
		"claim persists a concealed three-battle pet")
	var pet_card: Dictionary = catalog.cards.get(str(fortune.get("pet_id", "")), {})
	check(str(pet_card.get("kind", "")) == "creature" and not bool(pet_card.get("upgraded", false)) and not bool(pet_card.get("token", false)),
		"pet is an eligible base creature")
	collection.load_profile()
	check(collection.owned_count(str(fortune.card_id)) == int(before.get(fortune.card_id, 0)) + 1, "exact card granted once")
	var earned := CurrencyMgr.get_currency(Oracle.CURRENCY_ID)
	check(earned == int(fortune.electrum) and core_money == CurrencyMgr.get_doubloons_raw(), "Electrum isolated from doubloons")
	var restarted := Oracle.new()
	restarted.configure(catalog)
	var repeat: Dictionary = restarted.claim(today, 99)
	check(repeat.ok and not repeat.fresh and repeat.fortune == fortune, "restart cannot reroll fortune")
	check(restarted.claim(today - 1, 123).fortune == fortune and CurrencyMgr.get_currency(Oracle.CURRENCY_ID) == earned, "clock rollback cannot duplicate daily award")
	collection.load_profile()
	check(collection.owned_count(str(fortune.card_id)) == int(before.get(fortune.card_id, 0)) + 1, "duplicate claims preserve ownership")
	for element in range(1, 13):
		check(not oracle.eligible_cards(element, false).is_empty() and oracle.eligible_cards(element, true).size() == 1, "element has ordinary and nymph fortune pools %d" % element)
		for id: String in oracle.eligible_cards(element, false):
			var card: Dictionary = catalog.cards[id]
			check(not card.token and not card.upgraded and not str(card.name).begins_with("Mark of "), "Oracle excludes generated/upgraded/Mark cards")
	check(Oracle.ZODIAC[1] == "Capricorn" and Oracle.ZODIAC[12] == "Gemini" and Oracle.ZODIAC[5] == "Aries", "approved zodiac pairings")
	var view := OracleView.new()
	view.configure(catalog)
	add_child(view)
	await get_tree().process_frame
	check(view.wheel is IconicElementsOracleWheel and view.wheel.ELEMENT_ORDER.size() == 12,
		"Oracle uses a twelve-sector quanta and zodiac wheel")
	check(view.wheel.selected_element == int(fortune.element)
		and view.reward_card.face_up
		and str(view.reward_card.card.get("id", "")) == str(fortune.card_id),
		"saved fortune aligns the wheel and awarded card")
	check(view._fortune_label.text == str(fortune.fortune_text)
		and view._electrum_value.text == "+%d" % int(fortune.electrum)
		and view._pet_value.text == "???"
		and view._card_value.text == str(catalog.cards[fortune.card_id].name),
		"right panel shows fortune, Electrum, concealed pet and card")
	for element in range(1, 13):
		check(view.wheel._quanta_textures.get(element) != null and view.wheel._zodiac_textures.get(element) != null,
			"wheel sector has paired images %d" % element)
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-oracle=") and DisplayServer.get_name() != "headless":
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(arg.trim_prefix("--capture-oracle="))
	view._reveal()
	check(view._preview.visible, "saved reward can be inspected")
	view.queue_free()
	await get_tree().process_frame
	var pet_match := Match.new()
	var pet_deck: Array = []
	for _index in 30:
		pet_deck.append("etg_v_1600")
	check(pet_match.start(catalog.cards, [pet_deck, pet_deck.duplicate()], [6, 7], 42, 0, [str(fortune.pet_id), ""]),
		"Oracle pet enters a non-PvP native match")
	check(pet_match.players[0].creatures.any(func(unit: Dictionary) -> bool: return unit.id == str(fortune.pet_id) and int(unit.slot) == 22),
		"pet occupies the final creature slot")
	pet_match.configure_level({"id": 1, "hp": 120})
	check(pet_match.players[0].creatures.any(func(unit: Dictionary) -> bool: return unit.id == str(fortune.pet_id) and int(unit.slot) == 22),
		"pet survives campaign difficulty configuration")
	check(restarted.active_pet().battles == 3, "pet begins with three non-PvP battles")
	check(restarted.consume_pet_battle(str(fortune.pet_id)) and restarted.active_pet().battles == 2, "first pet battle persists")
	check(restarted.consume_pet_battle(str(fortune.pet_id)) and restarted.active_pet().battles == 1, "second pet battle persists")
	check(restarted.consume_pet_battle(str(fortune.pet_id)) and restarted.active_pet().is_empty(), "third pet battle expires pet")
	check(not restarted.consume_pet_battle(str(fortune.pet_id)), "expired pet cannot be consumed again")
	var next: Dictionary = restarted.claim(today + 1, 2028)
	check(next.ok and next.fresh, "next UTC day allows a claim")
	var saved_path := ProfileMgr.get_profile_path(Oracle.FILE_NAME)
	var saved := FileAccess.get_file_as_string(saved_path)
	var corrupt := FileAccess.open(saved_path, FileAccess.WRITE)
	corrupt.store_string("{invalid")
	corrupt.close()
	check(not restarted.claim(today + 2).ok and FileAccess.get_file_as_string(saved_path) == "{invalid", "malformed fortune preserved and blocks payout")
	var restore := FileAccess.open(saved_path, FileAccess.WRITE)
	restore.store_string(saved)
	restore.close()
	ProfileMgr.create_profile("Oracle second", "res://icons_tcg/data/test/test_player_deck.tres")
	check(not oracle.claim(today + 3).ok and str(ProfileMgr.get_profile_id()) != profile, "stale profile cannot claim")
	check(CurrencyMgr.get_currency(Oracle.CURRENCY_ID) == 0, "new profile Electrum independent")
	var other_collection := Collection.new()
	other_collection.configure(catalog)
	check(other_collection.choose_starter(6) == OK, "second starter")
	var other_oracle := Oracle.new()
	other_oracle.configure(catalog)
	check(other_oracle.claim(today - 1, 2029).ok, "previous day fortune")
	var tomorrow_view := OracleView.new()
	tomorrow_view.configure(catalog)
	add_child(tomorrow_view)
	tomorrow_view._reveal()
	await tomorrow_view.reveal_finished
	check(not tomorrow_view._action.disabled and tomorrow_view._action.text == "VIEW CARD", "new UTC day completes the wheel reveal")
	check(other_oracle.current_fortune().last_day == today, "animated reveal saves today before showing reward")
	check(tomorrow_view.wheel.selected_element == int(tomorrow_view._fortune.element)
		and tomorrow_view._fortune_label.text == str(tomorrow_view._fortune.fortune_text),
		"animated wheel and fortune text match the award")
	var balance_before_failure := CurrencyMgr.get_currency(Oracle.CURRENCY_ID)
	var blocker := ProfileMgr.get_profile_path(Oracle.FILE_NAME) + ".tmp"
	check(DirAccess.make_dir_recursive_absolute(blocker) == OK, "inject Oracle participant interruption")
	check(not tomorrow_view.service.claim(today + 1, 2030).ok, "interrupted Oracle commit reports failure")
	check(DirAccess.remove_absolute(blocker) == OK, "release Oracle storage interruption")
	tomorrow_view._fortune = {}
	tomorrow_view._finished()
	var recovered_fortune: Dictionary = tomorrow_view._fortune
	check(not recovered_fortune.is_empty() and int(recovered_fortune.last_day) == today + 1, "view reloads recovered fortune rather than stale result")
	check(tomorrow_view._status.text.contains(str(catalog.cards[recovered_fortune.card_id].name)), "recovered UI names actual reward")
	check(CurrencyMgr.get_currency(Oracle.CURRENCY_ID) == balance_before_failure + int(recovered_fortune.electrum), "Oracle interrupted currency and card settle together once")
	check(not tomorrow_view.service.claim(today + 1, 999).fresh, "recovered Oracle cannot reroll")
	tomorrow_view.queue_free()
	await get_tree().process_frame
	print("ICONIC ELEMENTS ORACLE: %s (%d checks; %d failures)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	get_tree().quit(0 if failures == 0 else 1)
