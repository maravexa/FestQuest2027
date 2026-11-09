extends Node
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Collection = preload("res://mods/iconic_elements/scripts/collection_service.gd")
const Oracle = preload("res://mods/iconic_elements/scripts/oracle_service.gd")
const Recovery = preload("res://mods/iconic_elements/scripts/recovery_coordinator.gd")
const JSONStore = preload("res://shared/util/profile_json.gd")
const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const FIXTURE := "user://elements_unsaved_admission_fixture.json"
var failures := 0
class Identity extends RefCounted:
	var match_id := "unsupported_build_attempt"
func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1
func _ready() -> void:
	if not Guard.require_isolated("Unsaved admission"):
		AudioMgr.request_quit(2)
		return
	run.call_deferred()
func run() -> void:
	var writing := "--write" in OS.get_cmdline_user_args()
	var catalog := Catalog.new()
	catalog.rebuild(CardDatabase.get_all_cards())
	if writing:
		ProfileMgr.create_profile("Unsaved admission", "res://icons_tcg/data/test/test_player_deck.tres")
		var collection := Collection.new()
		collection.configure(catalog)
		check(collection.choose_starter(6) == OK, "profile starter")
		var oracle := Oracle.new()
		oracle.configure(catalog)
		check(bool(oracle.claim(Oracle.utc_day(), 2027).get("ok", false)), "pet fixture")
		check(CurrencyMgr.apply_currency_transaction(Oracle.CURRENCY_ID, "admission_fixture", 100, {}, str(ProfileMgr.get_profile_id())) == OK, "entry funding")
		var fixture := {"profile": str(ProfileMgr.get_profile_id()), "balance": CurrencyMgr.get_currency(Oracle.CURRENCY_ID),
			"pet": str(oracle.active_pet().id), "battles": int(oracle.active_pet().battles),
			"blocker": ProfileMgr.get_profile_path(CurrencyMgr.CURRENCY_FILE) + ".tmp"}
		var file := FileAccess.open(FIXTURE, FileAccess.WRITE)
		file.store_string(JSON.stringify(fixture)); file.close()
		check(DirAccess.make_dir_recursive_absolute(str(fixture.blocker)) == OK, "fail currency replacement after Oracle participant commits")
		var context := {"mode": "campaign", "entry_cost": 5, "level": 1, "pet_id": fixture.pet, "opponent_ids": [], "opponent_name": "Fixture"}
		var coordinator := Recovery.new()
		check(not coordinator.admit_without_recovery(Identity.new(), catalog, context), "failed unsaved paid admission does not launch")
		check(FileAccess.file_exists(ProfileMgr.get_profile_path(JSONStore.JOURNAL)), "interrupted transaction retains rollback journal")
		var raw: Dictionary = JSONStore.read(ProfileMgr.get_profile_path(Oracle.FILE_NAME))
		check(int(raw.data.pet_battles) == int(fixture.battles) - 1, "fixture proves a partially applied pet write")
		check(coordinator.load_pending() and coordinator.session.is_empty(), "no false match recovery is advertised")
	else:
		var fixture: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))
		check(str(ProfileMgr.get_profile_id()) == str(fixture.profile), "restart retains admission profile")
		check(DirAccess.remove_absolute(str(fixture.blocker)) == OK, "storage recovers")
		check(JSONStore.recover(ProfileMgr.get_profile_dir()) == OK, "fresh process rolls back every admission participant")
		CurrencyMgr.reload_from_disk()
		var collection := Collection.new()
		collection.configure(catalog)
		var oracle := Oracle.new()
		oracle.configure(catalog)
		check(CurrencyMgr.get_currency(Oracle.CURRENCY_ID) == int(fixture.balance), "interrupted unsaved attempt charges no entry")
		check(int(oracle.active_pet().get("battles", 0)) == int(fixture.battles), "interrupted unsaved attempt consumes no pet")
		check(not oracle.current_fortune().get("pet_receipts", {}).has("unsupported_build_attempt"), "rollback removes failed pet receipt")
		var next := Identity.new()
		next.match_id = "next_unsaved_attempt"
		var coordinator := Recovery.new()
		var context := {"mode": "campaign", "entry_cost": 5, "level": 1, "pet_id": fixture.pet, "opponent_ids": [], "opponent_name": "Fixture"}
		check(coordinator.admit_without_recovery(next, catalog, context), "new attempt admits after complete rollback")
		check(CurrencyMgr.get_currency(Oracle.CURRENCY_ID) == int(fixture.balance) - 5, "new attempt charges exactly once")
		check(int(oracle.active_pet().get("battles", 0)) == int(fixture.battles) - 1, "new attempt consumes exactly one pet")
		var pet_blocker := ProfileMgr.get_profile_path(Oracle.FILE_NAME) + ".tmp"
		check(DirAccess.make_dir_recursive_absolute(pet_blocker) == OK, "block redundant Oracle writes")
		check(oracle.consume_pet_battle(str(fixture.pet), next.match_id), "already applied pet receipt succeeds without rewriting")
		check(DirAccess.remove_absolute(pet_blocker) == OK, "release Oracle blocker")
		check(CurrencyMgr.apply_currency_transaction(Oracle.CURRENCY_ID, "missing_participant", -1, {"missing_admission.json": {}}, str(ProfileMgr.get_profile_id()), true) == ERR_FILE_NOT_FOUND, "refundable transaction refuses an invented before image")
		check(CurrencyMgr.get_currency(Oracle.CURRENCY_ID) == int(fixture.balance) - 5, "rejected participant cannot debit currency")
		var inconsistent := Identity.new()
		inconsistent.match_id = "inconsistent_attempt"
		check(CurrencyMgr.apply_currency_transaction(Oracle.CURRENCY_ID, "iconic_elements:entry:" + inconsistent.match_id, -1, {}, str(ProfileMgr.get_profile_id())) == OK, "fixture has unmatched entry receipt")
		check(not coordinator.admit_without_recovery(inconsistent, catalog, context), "mismatched entry and pet receipts fail closed")
		check(CurrencyMgr.get_currency(Oracle.CURRENCY_ID) == int(fixture.balance) - 6 and int(oracle.active_pet().get("battles", 0)) == int(fixture.battles) - 1, "mismatch changes neither currency nor pet")
	print("ELEMENTS UNSAVED ADMISSION %s: %s (%d failures)" % ["WRITE" if writing else "RESTART", "PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
