extends Node

const ShopTransactions = preload("res://icons_tcg/scripts/shop_transaction_service.gd")
const ProfileJSON = preload("res://shared/util/profile_json.gd")
const ProfileGuard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const STARTER := "res://icons_tcg/data/test/test_player_deck.tres"
const IDENTITY := "core-shop-restart:buy"
const EXPECTATION_FILE := "user://core_shop_restart_expectation.json"
var failures := 0

func _ready() -> void:
	if not ProfileGuard.require_isolated("Core Shop restart"):
		AudioMgr.request_quit(2)
		return
	run.call_deferred()

func require(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error(message)

func run() -> void:
	var phase := "recover"
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--shop-transaction-phase="):
			phase = argument.get_slice("=", 1)
	if phase == "prepare":
		prepare_interrupted_buy()
	else:
		recover_interrupted_buy()
	AudioMgr.request_quit(1 if failures else 0)

func prepare_interrupted_buy() -> void:
	ProfileMgr.create_profile("Core Shop restart", STARTER)
	CurrencyMgr.set_doubloons(10000)
	var card: CardDefinition = CardDatabase.get_all_cards()[0]
	var expectation := {
		"card_id": str(card.id),
		"count": CardCollectionMgr.get_owned_count(card.id) + 1,
		"balance": CurrencyMgr.get_doubloons_raw() - 41,
		"profile_id": str(ProfileMgr.get_profile_id()),
	}
	require(ProfileJSON.write(EXPECTATION_FILE, expectation) == OK, "write restart expectation")
	var blocker := ProfileMgr.get_profile_path(CardCollectionMgr.COLLECTION_FILE) + ".tmp"
	require(DirAccess.make_dir_recursive_absolute(blocker) == OK, "install restart interruption")
	require(ShopTransactions.buy(card.id, 41, expectation.profile_id, IDENTITY) != OK, "interrupted restart buy reports failure")
	require(DirAccess.remove_absolute(blocker) == OK, "remove restart interruption")
	require(FileAccess.file_exists(ProfileMgr.get_profile_path(ProfileJSON.JOURNAL)), "restart journal survives first process")
	print("CORE SHOP RESTART PREPARED")

func recover_interrupted_buy() -> void:
	var loaded := ProfileJSON.read(EXPECTATION_FILE)
	require(loaded.error == OK and not loaded.data.is_empty(), "restart expectation exists")
	if loaded.data.is_empty():
		return
	var expected: Dictionary = loaded.data
	var id := StringName(str(expected.card_id))
	require(not FileAccess.file_exists(ProfileMgr.get_profile_path(ProfileJSON.JOURNAL)), "startup consumed pending Shop journal")
	require(CardCollectionMgr.get_owned_count(id) == int(expected.count), "startup restores exact purchased count")
	require(CurrencyMgr.get_doubloons_raw() == int(expected.balance), "startup restores exact purchase balance")
	require(ShopTransactions.buy(id, 41, str(expected.profile_id), IDENTITY) == OK, "committed identity retries successfully")
	require(CardCollectionMgr.get_owned_count(id) == int(expected.count) and CurrencyMgr.get_doubloons_raw() == int(expected.balance), "restart retry does not duplicate purchase")
	print("CORE SHOP RESTART: %s" % ("PASS" if failures == 0 else "FAIL"))
