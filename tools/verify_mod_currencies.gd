extends Node
const Store = preload("res://shared/util/profile_json.gd")
const ELECTRUM := "iconic_elements:electrum"
const OTHER := "fixture:tokens"
var failures := 0

func _ready() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func run() -> void:
	ProfileMgr.create_profile("Mod currency fixture", "res://icons_tcg/data/test/test_player_deck.tres")
	var first := str(ProfileMgr.get_profile_id())
	CurrencyMgr.set_doubloons(91)
	CurrencyMgr.add_credits(27)
	check(CurrencyMgr.register_currency(ELECTRUM, {"name": "Electrum", "symbol_overlay": "e"}) == OK, "register Electrum")
	check(CurrencyMgr.register_currency(OTHER, {"name": "Tokens"}) == OK, "register independent mod")
	check(CurrencyMgr.register_currency("doubloons", {"name": "Collision"}) == ERR_INVALID_PARAMETER, "reject unnamespaced identity")
	check(CurrencyMgr.apply_currency_transaction(ELECTRUM, "award", 100, {"fixture.json": {"cards": 1}}, first) == OK, "commit with participant")
	check(CurrencyMgr.apply_currency_transaction(ELECTRUM, "award", 100, {"fixture.json": {"cards": 2}}, first) == OK, "duplicate receipt is no-op")
	check(Store.read(ProfileMgr.get_profile_path("fixture.json")).data.cards == 1, "duplicate does not rewrite participant")
	check(CurrencyMgr.apply_currency_transaction(OTHER, "award", 13, {}, first) == OK, "identities are per currency")
	check(CurrencyMgr.apply_currency_transaction(ELECTRUM, "spend", -30, {}, first) == OK, "spend")
	check(CurrencyMgr.apply_currency_transaction(ELECTRUM, "overspend", -71, {}, first) == ERR_UNAVAILABLE, "overspend rejected")
	check(CurrencyMgr.apply_currency_transaction(ELECTRUM, "overflow", 9223372036854775807, {}, first) == ERR_INVALID_PARAMETER, "overflow cannot corrupt balance")
	check(CurrencyMgr.get_currency(ELECTRUM) == 70 and CurrencyMgr.get_lifetime_currency(ELECTRUM) == 100, "balance and lifetime")
	check(CurrencyMgr.get_doubloons_raw() == 91 and CurrencyMgr.get_credits() == 27 and CurrencyMgr.get_currency(OTHER) == 13, "isolated currencies")
	var blocker := ProfileMgr.get_profile_path(CurrencyMgr.CURRENCY_FILE) + ".tmp"
	check(DirAccess.make_dir_recursive_absolute(blocker) == OK, "inject currency write interruption")
	check(CurrencyMgr.apply_currency_transaction(ELECTRUM, "recover", 7, {"fixture.json": {"cards": 3}}, first) != OK, "interruption returns error")
	check(DirAccess.remove_absolute(blocker) == OK, "release interruption")
	check(CurrencyMgr.get_currency(ELECTRUM) == 77, "read replays journal")
	check(CurrencyMgr.apply_currency_transaction(ELECTRUM, "recover", 7, {}, first) == OK and CurrencyMgr.get_currency(ELECTRUM) == 77, "retry recovered receipt")
	check(DirAccess.make_dir_recursive_absolute(blocker) == OK, "inject interrupted entry fee")
	check(CurrencyMgr.apply_currency_transaction(ELECTRUM, "entry", -20, {}, first, true) != OK, "interrupted fee fails")
	check(DirAccess.remove_absolute(blocker) == OK, "release fee interruption")
	check(CurrencyMgr.get_currency(ELECTRUM) == 77, "interrupted fee refunded")
	check(CurrencyMgr.apply_currency_transaction(ELECTRUM, "entry", -20, {}, first, true) == OK and CurrencyMgr.get_currency(ELECTRUM) == 57, "retry fee once")
	var valid := CurrencyMgr.serialize()
	var broken := valid.duplicate(true)
	broken.custom_currencies[ELECTRUM].balance = -1
	check(Store.write(ProfileMgr.get_profile_path(CurrencyMgr.CURRENCY_FILE), broken) == OK, "malformed fixture")
	var malformed_bytes := FileAccess.get_file_as_bytes(ProfileMgr.get_profile_path(CurrencyMgr.CURRENCY_FILE))
	check(CurrencyMgr.apply_currency_transaction(OTHER, "blocked", 1, {}, first) == ERR_FILE_CORRUPT, "malformed custom balance blocks all transactions")
	check(FileAccess.get_file_as_bytes(ProfileMgr.get_profile_path(CurrencyMgr.CURRENCY_FILE)) == malformed_bytes, "malformed file retained")
	check(Store.write(ProfileMgr.get_profile_path(CurrencyMgr.CURRENCY_FILE), valid) == OK, "restore fixture")
	ProfileMgr.create_profile("Other currency fixture", "res://icons_tcg/data/test/test_player_deck.tres")
	check(CurrencyMgr.get_currency(ELECTRUM) == 0, "new profile owns separate purse")
	check(CurrencyMgr.apply_currency_transaction(ELECTRUM, "stale", 20, {}, first) == ERR_UNAUTHORIZED, "stale profile owner rejected")
	ProfileMgr.switch_profile(first)
	check(CurrencyMgr.get_currency(ELECTRUM) == 57 and CurrencyMgr.get_currency(OTHER) == 13, "profile switch restores both mod purses")
	CurrencyMgr.deserialize({"doubloons": 91, "credits": 27})
	check(CurrencyMgr.get_currency(ELECTRUM) == 57, "old save slots cannot roll back profile mod currency")
	var symbol: Control = preload("res://shared/ui/currency_symbol.gd").new()
	add_child(symbol)
	symbol.size = Vector2(36, 36)
	symbol.configure(CurrencyMgr.get_currency_definition(ELECTRUM))
	check(symbol.get_child(1).text == "e", "Electrum symbol uses lowercase overlay")
	var coin_style := symbol.get_child(0).get_theme_stylebox("panel") as StyleBoxFlat
	check(coin_style.corner_radius_top_left == 18, "coin stays circular at display size")
	symbol.configure({"name": "Custom", "icon_path": "res://assets/icon.png"})
	check(symbol.get_child(0) is TextureRect, "custom image symbol supported")
	symbol.queue_free()
	var legacy := CurrencyMgr.serialize()
	legacy.erase("custom_currencies")
	check(Store.write(ProfileMgr.get_profile_path(CurrencyMgr.CURRENCY_FILE), legacy) == OK, "legacy fixture")
	CurrencyMgr.reload_from_disk()
	check(CurrencyMgr.get_currency(ELECTRUM) == 0 and CurrencyMgr.get_doubloons_raw() == 91, "legacy saves retain doubloons without conversion")
	print("MOD CURRENCIES: %s" % ("PASS" if failures == 0 else "FAIL"))
	AudioMgr.request_quit(0 if failures == 0 else 1)
