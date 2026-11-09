extends Node
const Store = preload("res://shared/util/profile_json.gd")
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Collection = preload("res://mods/iconic_elements/scripts/collection_service.gd")
const Rewards = preload("res://mods/iconic_elements/scripts/reward_flow.gd")
const Match = preload("res://mods/iconic_elements/scripts/match.gd")
const ProfileGuard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const CARD := "etg_v_1603"
var failures := 0
var checks := 0

func _ready() -> void:
	if not ProfileGuard.require_isolated("Elements transactions"):
		AudioMgr.request_quit(2)
		return
	run.call_deferred()

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)

func run() -> void:
	var phase := "recover"
	var operation := "purchase"
	var cut := 0
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--transaction-phase="):
			phase = arg.get_slice("=", 1)
		if arg.begins_with("--transaction-operation="):
			operation = arg.get_slice("=", 1)
		if arg.begins_with("--transaction-cut="):
			cut = int(arg.get_slice("=", 1))
	if phase == "prepare":
		prepare(operation, cut)
	else:
		recover_and_check()
	print("PROFILE TRANSACTIONS %s: %s (%d checks; %d failures)" % [phase.to_upper(), "PASS" if failures == 0 else "FAIL", checks, failures])
	AudioMgr.request_quit(1 if failures else 0)

func prepare(operation: String, cut: int) -> void:
	ProfileMgr.create_profile("Transaction recovery", "res://icons_tcg/data/test/test_player_deck.tres")
	var catalog := Catalog.new()
	catalog.load_customizations()
	catalog.rebuild(CardDatabase.get_all_cards())
	var collection := Collection.new()
	collection.configure(catalog)
	check(collection.choose_starter(6) == OK, "starter fixture")
	check(collection.grant_cards([CARD]) == OK, "sale fixture")
	CurrencyMgr.set_doubloons(777)
	CurrencyMgr.apply_currency_transaction(Collection.CURRENCY_ID, "fixture:funds", 1000, {}, str(ProfileMgr.get_profile_id()))
	var expected := {"operation": operation, "balance": 1000, "owned": collection.owned_count(CARD), "progress": 0, "identity": "fixture-entry"}
	var files: Array[String] = [Collection.FILE_NAME, CurrencyMgr.CURRENCY_FILE]
	var rewards: RefCounted
	if operation == "purchase":
		expected.balance -= collection.card_price(CARD)
		expected.owned += 1
	elif operation == "sale":
		expected.balance += collection.sell_price(CARD)
		expected.owned -= 1
	elif operation in ["reward", "spin"]:
		files = [Rewards.RECEIPT_FILE, Collection.FILE_NAME, AchievementMgr.ACHIEVEMENTS_FILE, CurrencyMgr.CURRENCY_FILE]
		var engine := Match.new()
		check(engine.start(catalog.cards, [catalog.starter_deck(6), catalog.starter_deck(7)], [6, 7], 128, 0), "reward engine fixture")
		engine.winner = 0
		rewards = Rewards.new()
		rewards.configure(engine, 0, 1, false, [CARD])
		expected.balance += rewards._base_reward()
		expected.progress = 1
		expected.identity = "iconic_elements:reward:" + str(engine.match_id)
		if operation == "spin":
			check(rewards.settle().fresh, "stage prerequisite match before interrupting batch")
			check(rewards.roll_spin().faces.size() == 3, "stage one deterministic spin")
			expected.balance += 5
			expected.owned += 1
			expected.identity = "iconic_elements:reward:" + str(engine.match_id)
	elif operation == "entry":
		files = [CurrencyMgr.CURRENCY_FILE]
	var blocked_name: String = files[mini(cut, files.size() - 1)]
	var blocker := ProfileMgr.get_profile_path(blocked_name) + ".tmp"
	check(DirAccess.make_dir_recursive_absolute(blocker) == OK, "inject target write failure")
	var result: Error = OK
	match operation:
		"purchase": result = collection.purchase(CARD)
		"sale": result = collection.sell(CARD)
		"reward":
			check(rewards.settle().fresh and not rewards.flush(), "interrupted reward batch does not claim persistence")
			result = ERR_CANT_CREATE
		"spin":
			check(not rewards.flush(), "interrupted result and spin batch remains pending")
			result = ERR_CANT_CREATE
		"entry": result = CurrencyMgr.apply_currency_transaction(Collection.CURRENCY_ID, expected.identity, -25, {}, str(ProfileMgr.get_profile_id()), true)
	check(result != OK, "interrupted mutation reports failure")
	check(DirAccess.remove_absolute(blocker) == OK, "release injected failure")
	var journal_path := ProfileMgr.get_profile_path(Store.JOURNAL)
	var journal := Store.read(journal_path)
	check(journal.error == OK and not journal.data.is_empty(), "write-ahead journal survives interruption")
	if cut == files.size() and not journal.data.is_empty():
		# Model process exit after the last replacement but before journal deletion.
		for name: String in files:
			check(Store.write(ProfileMgr.get_profile_path(name), journal.data.files[name]) == OK, "finish replacement before simulated exit")
	check(Store.write("user://transaction_expectation.json", expected) == OK, "persist restart oracle")

func recover_and_check() -> void:
	var expected: Dictionary = Store.read("user://transaction_expectation.json").data
	check(not expected.is_empty(), "restart oracle exists")
	if expected.is_empty():
		return
	check(not FileAccess.file_exists(ProfileMgr.get_profile_path(Store.JOURNAL)), "autoload restart consumed journal")
	check(CurrencyMgr.get_currency(Collection.CURRENCY_ID) == int(expected.balance), "restart recovers exact currency including interrupted entry refund")
	var catalog := Catalog.new()
	catalog.load_customizations()
	catalog.rebuild(CardDatabase.get_all_cards())
	var collection := Collection.new()
	collection.configure(catalog)
	check(collection.owned_count(CARD) == int(expected.owned), "restart recovers exact inventory")
	check(CurrencyMgr.get_doubloons_raw() == 777, "all Electrum recovery leaves shared Doubloons untouched")
	check(int(collection.progression_state().wins.get("1", 0)) == int(expected.progress), "quest event recovers once with match reward")
	check(collection.progression_state().get("score_history", []).size() == int(expected.progress),
		"score history recovers exactly once with match reward")
	check(int(AchievementMgr._mod_progress.get("mod:iconic_elements:campaign_win", 0)) == int(expected.progress), "restart recovers achievement event exactly once")
	if expected.operation in ["reward", "spin"]:
		check(CurrencyMgr.apply_currency_transaction(Collection.CURRENCY_ID, expected.identity, 999, {}, str(ProfileMgr.get_profile_id())) == OK, "retry committed identity succeeds")
		check(CurrencyMgr.get_currency(Collection.CURRENCY_ID) == int(expected.balance), "retry does not duplicate currency")
		check(Store.read(ProfileMgr.get_profile_path(Rewards.RECEIPT_FILE)).data.matches.size() == 1, "receipt survives with one match")
	if expected.operation == "reward":
		var receipt_path: String = ProfileMgr.get_profile_path(Rewards.RECEIPT_FILE)
		var receipt_before := FileAccess.get_file_as_string(receipt_path)
		var engine := Match.new()
		check(engine.start(catalog.cards, [catalog.starter_deck(6), catalog.starter_deck(7)], [6, 7], 128, 0), "recreate terminal presenter after restart")
		engine.match_id = str(expected.identity).trim_prefix("iconic_elements:reward:")
		engine.winner = 1 # Stale wrapper must not replace the stored winning outcome.
		var replay := Rewards.new()
		replay.configure(engine, 0, 1, false, [CARD])
		var duplicate: Dictionary = replay.settle()
		check(not duplicate.fresh and duplicate.spins == 0 and int(duplicate.get("winner", -1)) == 0, "restart presenter honors first receipt without new entitlement")
		check(CurrencyMgr.get_currency(Collection.CURRENCY_ID) == int(expected.balance), "restart presenter cannot repay match")
		check(FileAccess.get_file_as_string(receipt_path) == receipt_before, "restart presenter cannot rewrite settled outcome")
	CurrencyMgr.reload_from_disk()
	AchievementMgr.reload_from_disk()
	check(CurrencyMgr.get_currency(Collection.CURRENCY_ID) == int(expected.balance), "second recovery leaves currency unchanged")
	# A corrupt journal and a malformed participant must block new writes without loss.
	var corrupt_path := ProfileMgr.get_profile_path(Store.JOURNAL)
	check(Store.write(corrupt_path, {"version": 1, "files": {"currency.json": {}}, "checksum": "bad"}) == OK, "install malformed journal fixture")
	var before := FileAccess.get_file_as_string(ProfileMgr.get_profile_path(CurrencyMgr.CURRENCY_FILE))
	check(CurrencyMgr.apply_currency_transaction(Collection.CURRENCY_ID, "blocked", -1, {}, str(ProfileMgr.get_profile_id())) == ERR_FILE_CORRUPT, "malformed journal blocks transaction")
	CurrencyMgr.add_doubloons(500)
	check(FileAccess.get_file_as_string(ProfileMgr.get_profile_path(CurrencyMgr.CURRENCY_FILE)) == before, "core mutation also preserves corrupt pending profile")
	check(DirAccess.remove_absolute(corrupt_path) == OK, "remove only test-created malformed journal")
	var balance_before := CurrencyMgr.get_currency(Collection.CURRENCY_ID)
	var cards_before := collection.owned_count(CARD)
	var journal_blocker := corrupt_path + ".tmp"
	check(DirAccess.make_dir_recursive_absolute(journal_blocker) == OK, "inject failure before journal commit")
	check(collection.purchase(CARD) != OK, "journal failure rejects purchase")
	check(DirAccess.remove_absolute(journal_blocker) == OK, "release journal failure")
	collection.load_profile()
	check(CurrencyMgr.get_currency(Collection.CURRENCY_ID) == balance_before and collection.owned_count(CARD) == cards_before, "precommit failure changes neither side")
	check(CurrencyMgr.apply_currency_transaction(Collection.CURRENCY_ID, "other-profile", 100, {}, "not-active") == ERR_UNAUTHORIZED, "profile-bound writes reject stale callbacks")
	var currency_path := ProfileMgr.get_profile_path(CurrencyMgr.CURRENCY_FILE)
	var intact := FileAccess.get_file_as_string(currency_path)
	var invalid := FileAccess.open(currency_path, FileAccess.WRITE)
	invalid.store_string("{}")
	invalid.close()
	check(CurrencyMgr.apply_currency_transaction(Collection.CURRENCY_ID, "malformed-currency", 100, {}, str(ProfileMgr.get_profile_id())) == ERR_FILE_CORRUPT, "semantically malformed currency blocks writes")
	check(FileAccess.get_file_as_string(currency_path) == "{}", "malformed currency bytes are preserved")
	invalid = FileAccess.open(currency_path, FileAccess.WRITE)
	invalid.store_string(intact)
	invalid.close()
	CurrencyMgr.reload_from_disk()
