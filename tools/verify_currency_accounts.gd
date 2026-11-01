extends Node
const Ledger = preload("res://shared/util/currency_ledger.gd")
const Store = preload("res://shared/util/profile_json.gd")
const Games = preload("res://shared/util/game_currency.gd")
class SeparateGame extends IMiniGame:
	func get_game_id() -> StringName: return &"fixture_separate"
	func get_ui_descriptor() -> Dictionary:
		return {"currency_id": "doubloons_iconsTD", "currency_label": "Doubloons", "currency_icon": "", "dev_game_context": 99}
var failures := 0
var checks := 0
func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok: failures += 1; push_error(message)
func _ready() -> void: run.call_deferred()
func run() -> void:
	if OS.get_environment("TCG_CONTRACT_USER_ROOT").is_empty(): AudioMgr.request_quit(2); return
	ProfileMgr.create_profile("Accounts", "res://icons_tcg/data/test/test_player_deck.tres")
	var profile := str(ProfileMgr.get_profile_id())
	# Old schema: preserve balances and receipts; do not manufacture historical provenance.
	var legacy := {"doubloons": 1234, "credits": 47, "lifetime_doubloons": 2000, "transactions": {"old": true}, "custom_currencies": {}}
	check(Store.write(ProfileMgr.get_profile_path(CurrencyMgr.CURRENCY_FILE), legacy) == OK, "legacy fixture")
	CurrencyMgr.reload_from_disk()
	check(CurrencyMgr.ensure_currency_history("doubloons") == OK and CurrencyMgr.ensure_currency_history("credits") == OK, "open existing accounts")
	var rows := CurrencyMgr.get_currency_history("doubloons")
	check(rows.size() == 1 and rows[0].score_after == 1234 and rows[0].game_id == "", "legacy opening preserves balance with unknown origin")
	check(CurrencyMgr.ensure_currency_history("doubloons") == OK and CurrencyMgr.get_currency_history("doubloons").size() == 1, "opening migration idempotent")
	check(CurrencyMgr.serialize().transactions.has("old") and CurrencyMgr.get_lifetime_doubloons() == 2000, "legacy receipts and lifetime preserved")
	check(Games.for_context(0).currency_id == "doubloons" and Games.for_context(1).currency_id == "doubloons", "TCG and TD declare same shared account")
	CurrencyMgr.add_doubloons(20, "Match reward", "icons_and_minions")
	CurrencyMgr.add_doubloons(30, "Reel jackpot", "icons_td")
	check(CurrencyMgr.get_currency("doubloons") == 1284, "shared income combines once")
	rows = CurrencyMgr.get_currency_history("doubloons")
	check(rows[-2].game_id == "icons_and_minions" and rows[-1].game_id == "icons_td", "shared account retains individual origins")
	check(CurrencyMgr.register_currency("doubloons_iconsTD", {"name": "Doubloons"}) == OK, "distinct ID accepts identical label")
	check(CurrencyMgr.apply_currency_transaction("doubloons_iconsTD", "one", 88, {}, profile, false, "Fixture reward", "icons_td") == OK, "separate account credit")
	check(CurrencyMgr.get_currency("doubloons_iconsTD") == 88 and CurrencyMgr.get_currency("doubloons") == 1284, "same label never merges balances")
	var separate := SeparateGame.new(); add_child(separate); PluginLoader.register(separate)
	CurrencyMgr.add_doubloons(12, "Declared game reward", "fixture_separate")
	check(CurrencyMgr.get_currency("doubloons_iconsTD") == 100 and CurrencyMgr.get_currency("doubloons") == 1284, "game declaration routes existing mutation API to its distinct account")
	check(CurrencyMgr.spend_doubloons(5, "Declared game purchase", "fixture_separate") and CurrencyMgr.get_currency("doubloons_iconsTD") == 95, "declared account spending")
	check(Games.for_context(99).currency_id == "doubloons_iconsTD", "widget declaration matches mutation routing")
	PluginLoader.unregister(&"fixture_separate"); separate.queue_free()
	check(CurrencyMgr.apply_currency_transaction("credits", "one", 3, {}, profile, false, "Loot", "ff27") == OK and CurrencyMgr.get_credits() == 50, "generic core credits retain existing purse")
	check(CurrencyMgr.apply_profile_transaction("purchase", -84, {}, profile, false, false, "Card purchase", "icons_and_minions") == OK, "atomic debit")
	check(CurrencyMgr.apply_profile_transaction("purchase", -84, {}, profile) == OK and CurrencyMgr.get_doubloons_raw() == 1200, "replayed debit does not duplicate ledger")
	check(CurrencyMgr.spend_doubloons(100000) == false and CurrencyMgr.get_doubloons_raw() == 1200, "economic insufficient funds rule preserved")
	check(CurrencyMgr.apply_profile_transaction("credits:one", 1, {}, profile) == OK and CurrencyMgr.get_currency("doubloons") == 1201, "receipt identities cannot collide across core accounts")
	check(CurrencyMgr.apply_currency_transaction("credits", "one", 3, {}, profile) == OK and CurrencyMgr.get_credits() == 50, "core receipt remains idempotent within its account")
	check(CurrencyMgr.apply_profile_transaction("credits:one", 1, {}, profile) == OK and CurrencyMgr.get_currency("doubloons") == 1201, "same identity replay remains idempotent")
	CurrencyMgr.reload_from_disk()
	for id: String in ["doubloons", "credits", "doubloons_iconsTD"]:
		check(Ledger.reconcile(CurrencyMgr.get_currency_history(id), id, CurrencyMgr.get_currency(id)).is_empty(), "reloaded ledger reconciles " + id)
	var synthetic: Array = []
	var balance := 100
	for i in 12:
		var delta := 10 if i % 2 == 0 else -6
		synthetic.append({"currency_id": "a", "game_id": "one" if i % 2 == 0 else "two", "settled_at": 3600 + i * 600, "score_before": balance, "score_delta": delta, "score_after": balance + delta, "reason": "fixture"})
		balance += delta
	var candles := Ledger.candles(synthetic, "a", 5)
	check(candles.size() == 3 and candles[0].count == 5 and candles[2].count == 2, "bundles 5 retain final partial bucket")
	check(candles[0].open == 100 and candles[0].high == 118 and candles[0].low == 100 and candles[0].close == 118, "OHLC covers before/after balances")
	check(Ledger.candles(synthetic, "a", 10).size() == 2, "bundle 10")
	check(Ledger.candles(synthetic, "a", 1, 3600).size() == 2, "UTC bucket boundaries")
	check(Ledger.select(synthetic, "a", 0, -1, 3600, 7200).size() == 6, "half-open date window")
	check(Ledger.select(synthetic, "a", 2, 4).size() == 3, "inclusive transaction range")
	check(Ledger.select(synthetic, "a", 0, -1, 0, 0, "one").size() == 6, "game provenance filter")
	check(Ledger.candles([], "a").is_empty() and Ledger.candles(synthetic, "other").is_empty(), "empty and mixed accounts never fabricate samples")
	check(Ledger.candles([synthetic[0]], "a")[0].high == 110, "single transaction OHLC")
	var malformed := CurrencyMgr.get_currency_history("doubloons"); malformed[-1].score_after += 1
	check(not Ledger.reconcile(malformed, "doubloons", 1201).is_empty(), "reconciliation catches corruption")
	var bar := ProfileBar.new(); bar.game_context = 1; add_child(bar)
	await get_tree().process_frame
	bar._open_currency_tracker()
	check(bar._currency_overlay != null and bar._currency_overlay.account_id == "doubloons", "profile widget opens default current game account")
	var screen: Control = bar._currency_overlay
	check(screen._date("2026-02-30") == -1 and screen._date("2028-02-29") > 0 and screen._date("nonsense") == -1, "date inputs reject invalid days and accept leap day")
	var shared_count := 0
	for i: int in screen._accounts.item_count:
		if screen._accounts.get_item_metadata(i) == "doubloons": shared_count += 1
	check(shared_count == 1, "account browser lists shared account only once")
	check(screen._filtered.size() == CurrencyMgr.get_currency_history("doubloons").size(), "transaction log includes complete history")
	for size: Vector2i in [Vector2i(1920,1080),Vector2i(800,360)]:
		get_window().size = size
		for i in 8: await get_tree().process_frame
		check(screen._accounts.size.x <= screen.size.x and screen._chart.size.x <= screen.size.x, "account screen controls fit " + str(size))
		for arg: String in OS.get_cmdline_user_args():
			if arg.begins_with("--capture-dir=") and DisplayServer.get_name() != "headless":
				var path := arg.trim_prefix("--capture-dir="); DirAccess.make_dir_recursive_absolute(path)
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png(path.path_join("accounts-%d.png" % size.x))
	bar.queue_free(); await get_tree().process_frame
	ProfileMgr.create_profile("Other account", "res://icons_tcg/data/test/test_player_deck.tres")
	check(CurrencyMgr.get_currency("doubloons_iconsTD") == 0 and CurrencyMgr.get_currency_history("doubloons").is_empty(), "profile isolation")
	print("CURRENCY ACCOUNTS: %d checks; %d failures" % [checks, failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
