extends Node
const JSONStore = preload("res://shared/util/profile_json.gd")
var failures := 0
var signals_seen := 0
func check(label: String, value: bool) -> void:
	print(("PASS " if value else "FAIL ") + label)
	if not value: failures += 1
func _ready() -> void:
	var root := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if root.is_empty() or not OS.get_user_data_dir().begins_with(root + "/"):
		AudioMgr.request_quit(2)
		return
	run.call_deferred()
func run() -> void:
	ProfileMgr.create_profile("Skin transaction fixture", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
	var scope: String = ProfileMgr.get_profile_dir()
	var profile: String = ProfileMgr.get_profile_id()
	var path := scope.path_join(CardSkinMgr.SKINS_FILE)
	CardSkinMgr.skin_unlocked.connect(func(_skin: StringName) -> void: signals_seen += 1)
	check("earned skin initially locked", not CardSkinMgr.is_skin_unlocked(&"conceptart"))
	var candidate: Dictionary = CardSkinMgr.prepare_reward_unlock(profile, &"conceptart")
	check("prepare detached candidate", candidate.error == OK and "conceptart" in candidate.candidate.unlocked_skins and not CardSkinMgr.is_skin_unlocked(&"conceptart") and signals_seen == 0)
	check("wrong profile refused", CardSkinMgr.prepare_reward_unlock("wrong", &"conceptart").error == ERR_UNAUTHORIZED)
	check("unknown skin refused", CardSkinMgr.prepare_reward_unlock(profile, &"missing").error == ERR_INVALID_PARAMETER)
	check("atomic reward participant commits", JSONStore.commit(scope, {CardSkinMgr.SKINS_FILE: candidate.candidate}) == OK)
	CardSkinMgr.accept_reward_unlock(&"conceptart")
	CardSkinMgr.accept_reward_unlock(&"conceptart")
	check("publish reloads and signals once", CardSkinMgr.is_skin_unlocked(&"conceptart") and signals_seen == 1)
	# Simulate a completed transaction while manager cache still has the prior version.
	var changed: Dictionary = candidate.candidate.duplicate(true)
	changed.active_skin = {"tf_scraphopper": "conceptart"}
	check("external participant commits", JSONStore.commit(scope, {CardSkinMgr.SKINS_FILE: changed}) == OK)
	CardSkinMgr.unlock_skin(&"test_legacy_unlock")
	check("ordinary mutation reloads transaction revision", JSONStore.read(path).data.active_skin.get("tf_scraphopper") == "conceptart")
	var before := CardSkinMgr.serialize()
	var temporary := path + ".tmp"
	DirAccess.make_dir_recursive_absolute(temporary)
	CardSkinMgr.unlock_skin(&"failed_unlock")
	check("failed ordinary write rolls back memory and signal", CardSkinMgr.serialize() == before and signals_seen == 2)
	DirAccess.remove_absolute(temporary)
	var journal := scope.path_join(JSONStore.JOURNAL)
	FileAccess.open(journal, FileAccess.WRITE).store_string("broken")
	CardSkinMgr.set_active_skin(&"tf_scraphopper", CardDatabase.DEFAULT_SKIN)
	CardSkinMgr.deserialize({})
	CardSkinMgr.reset_for_new_profile()
	check("unrecoverable transaction blocks all mutators", CardSkinMgr.serialize() == before)
	check("pending corruption blocks reward planning", CardSkinMgr.prepare_reward_unlock(profile, &"conceptart").error != OK)
	DirAccess.remove_absolute(journal)
	# The legacy filename and keys remain supported, and automatic skins still top up.
	DirAccess.remove_absolute(path)
	JSONStore.write(scope.path_join(CardSkinMgr.LEGACY_SKINS_FILE), {"unlocked_themes": ["conceptart"], "active_theme": {"tf_scraphopper": "conceptart"}})
	CardSkinMgr.reload_from_disk()
	check("legacy payload preserves earned unlock and selection", CardSkinMgr.serialize().active_skin.get("tf_scraphopper") == "conceptart" and CardSkinMgr.is_skin_unlocked(&"conceptart"))
	check("registered automatic skins remain unlocked", CardDatabase.get_registered_skins().all(func(skin: StringName) -> bool: return skin in CardSkinMgr.EARNED_SKINS or CardSkinMgr.is_skin_unlocked(skin)))
	var valid := FileAccess.get_file_as_string(path)
	FileAccess.open(path, FileAccess.WRITE).store_string('{"unlocked_skins": 7}')
	CardSkinMgr.unlock_skin(&"do_not_overwrite")
	check("malformed typed data is preserved", FileAccess.get_file_as_string(path) == '{"unlocked_skins": 7}')
	FileAccess.open(path, FileAccess.WRITE).store_string(valid)
	print("CARD SKIN TRANSACTIONS: " + ("PASS" if failures == 0 else "FAIL"))
	AudioMgr.request_quit(0 if failures == 0 else 1)
