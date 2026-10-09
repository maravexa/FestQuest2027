extends Node

const ShopTransactions = preload("res://icons_tcg/scripts/shop_transaction_service.gd")
const ProfileJSON = preload("res://shared/util/profile_json.gd")
const ProfileGuard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const STARTER := "res://icons_tcg/data/test/test_player_deck.tres"
var checks := 0
var failures := 0
var collection_events: Array[String] = []
var observed_pairs: Array[Vector2i] = []

func _ready() -> void:
	if not ProfileGuard.require_isolated("Core Shop transactions"):
		AudioMgr.request_quit(2)
		return
	run.call_deferred()

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)

func run() -> void:
	ProfileMgr.create_profile("Core Shop transactions", STARTER)
	CurrencyMgr.set_doubloons(10000)
	var profile_id := str(ProfileMgr.get_profile_id())
	var card: CardDefinition = CardDatabase.get_all_cards()[0]
	var id := card.id
	CardCollectionMgr.card_added.connect(func(_id: StringName, _source: String) -> void: collection_events.append("add"))
	CardCollectionMgr.card_removed.connect(func(_id: StringName) -> void: collection_events.append("remove"))
	CurrencyMgr.doubloons_changed.connect(func(balance: int) -> void:
		observed_pairs.append(Vector2i(balance, CardCollectionMgr.get_owned_count(id))))

	var count_before := CardCollectionMgr.get_owned_count(id)
	var balance_before := CurrencyMgr.get_doubloons_raw()
	check(ShopTransactions.buy(id, 37, profile_id, "core-shop-test:buy") == OK, "buy commits")
	check(CardCollectionMgr.get_owned_count(id) == count_before + 1 and CurrencyMgr.get_doubloons_raw() == balance_before - 37, "buy publishes both participants")
	check(collection_events == ["add"] and observed_pairs[-1] == Vector2i(balance_before - 37, count_before + 1), "buy observers see only coherent committed state")
	check(ShopTransactions.buy(id, 37, profile_id, "core-shop-test:buy") == OK, "duplicate buy identity succeeds idempotently")
	check(CardCollectionMgr.get_owned_count(id) == count_before + 1 and CurrencyMgr.get_doubloons_raw() == balance_before - 37 and collection_events == ["add"], "duplicate buy changes neither participant nor collection signals")

	var journal_tmp := ProfileMgr.get_profile_path(ProfileJSON.JOURNAL) + ".tmp"
	check(DirAccess.make_dir_recursive_absolute(journal_tmp) == OK, "install pre-commit failure")
	var memory_count := CardCollectionMgr.get_owned_count(id)
	var memory_balance := CurrencyMgr.get_doubloons_raw()
	check(ShopTransactions.sell(id, 11, profile_id, "core-shop-test:precommit") != OK, "pre-commit failure is reported")
	check(CardCollectionMgr.get_owned_count(id) == memory_count and CurrencyMgr.get_doubloons_raw() == memory_balance and collection_events == ["add"], "pre-commit failure publishes no state or signals")
	check(DirAccess.remove_absolute(journal_tmp) == OK, "remove pre-commit failure")

	var collection_tmp := ProfileMgr.get_profile_path(CardCollectionMgr.COLLECTION_FILE) + ".tmp"
	check(DirAccess.make_dir_recursive_absolute(collection_tmp) == OK, "install participant failure")
	check(ShopTransactions.sell(id, 11, profile_id) != OK, "interrupted sale is reported")
	check(CardCollectionMgr.get_owned_count(id) == memory_count and CurrencyMgr.get_doubloons_raw() == memory_balance and collection_events == ["add"], "interrupted sale leaves live state unpublished")
	check(FileAccess.file_exists(ProfileMgr.get_profile_path(ProfileJSON.JOURNAL)), "interrupted sale retains recovery journal")
	check(DirAccess.remove_absolute(collection_tmp) == OK, "remove participant failure")
	check(ShopTransactions.sell(id, 11, profile_id) == OK, "retry recovers the same pending sale identity")
	check(CardCollectionMgr.get_owned_count(id) == memory_count - 1 and CurrencyMgr.get_doubloons_raw() == memory_balance + 11, "recovered retry applies the sale exactly once")

	var unlock_card: CardDefinition = CardDatabase.get_all_cards().filter(func(value: CardDefinition) -> bool: return not StatsMgr.is_card_unlock_purchased(value.id))[0]
	var unlock_balance := CurrencyMgr.get_doubloons_raw()
	check(ShopTransactions.unlock(unlock_card.id, 53, profile_id) == OK, "unlock commits")
	check(StatsMgr.is_card_unlock_purchased(unlock_card.id) and CurrencyMgr.get_doubloons_raw() == unlock_balance - 53, "unlock publishes entitlement and currency together")
	check(ShopTransactions.unlock(unlock_card.id, 53, profile_id) == ERR_ALREADY_EXISTS and CurrencyMgr.get_doubloons_raw() == unlock_balance - 53, "duplicate unlock cannot charge twice")

	var first_profile_count := CardCollectionMgr.get_owned_count(id)
	ProfileMgr.create_profile("Core Shop other profile", STARTER)
	var other_count := CardCollectionMgr.get_owned_count(id)
	var other_balance := CurrencyMgr.get_doubloons_raw()
	check(ShopTransactions.buy(id, 1, profile_id) == ERR_UNAUTHORIZED, "stale profile callback is rejected")
	check(CardCollectionMgr.get_owned_count(id) == other_count and CurrencyMgr.get_doubloons_raw() == other_balance, "stale callback changes neither active profile participant")
	check(first_profile_count == memory_count - 1, "first profile retained the recovered sale")

	print("CORE SHOP TRANSACTIONS: %s (%d checks; %d failures)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	AudioMgr.request_quit(1 if failures else 0)
