## Real DeckMgr persistence checks. The contract runner supplies a disposable user directory.
extends Node

const PlayerDeckEditingSession = preload(
	"res://icons_tcg/scripts/editor/player_deck_editing_session.gd")
const DeckBuilderController = preload("res://icons_tcg/scripts/deck_builder_controller.gd")
const STARTER := "res://shared/data/decks/s25_starter_decks/mages_guild.tres"

var _failures := 0
var _standard_signals := 0
var _xl_signals := 0

func _ready() -> void:
	await get_tree().process_frame
	var isolated_root: String = OS.get_environment("TCG_CONTRACT_USER_ROOT").trim_suffix("/")
	if isolated_root.is_empty() or not OS.get_user_data_dir().begins_with(isolated_root + "/"):
		push_error("deck_profile_safety requires the isolated contract runner")
		get_tree().quit(2)
		return
	ProfileMgr.create_profile("Deck Safety A", STARTER)
	var profile_a: String = ProfileMgr.get_profile_id()
	var standard_before: DeckDefinition = DeckMgr.get_active_deck()
	var xl_before := _copy_deck(standard_before, "Safe XL", true)
	_ok("baseline XL save succeeds", DeckMgr.save_xl_deck(xl_before) == OK)
	var disk_path: String = ProfileMgr.get_profile_path(DeckMgr.DECKS_FILE)
	var disk_before: String = FileAccess.get_file_as_string(disk_path)
	DeckMgr.deck_saved.connect(func(_deck: DeckDefinition) -> void: _standard_signals += 1)
	DeckMgr.xl_deck_saved.connect(func(_deck: DeckDefinition) -> void: _xl_signals += 1)

	var replacement := _copy_deck(standard_before, standard_before.deck_name, false)
	replacement.card_ids[0] = replacement.card_ids[1]
	_force_temporary_write_failure(disk_path)
	_ok("Standard save reports the forced write failure",
		DeckMgr.save_deck(replacement) != OK)
	_ok("failed Standard save restores runtime and emits no success",
		DeckMgr.get_deck(StringName(standard_before.deck_name)) == standard_before
			and _standard_signals == 0 and _xl_signals == 0)
	_ok("failed Standard save preserves the prior disk document",
		FileAccess.get_file_as_string(disk_path) == disk_before)
	_clear_temporary_write_failure(disk_path)

	var xl_replacement := _copy_deck(xl_before, xl_before.deck_name, true)
	xl_replacement.card_ids[0] = xl_replacement.card_ids[1]
	_force_temporary_write_failure(disk_path)
	_ok("XL save reports the forced write failure", DeckMgr.save_xl_deck(xl_replacement) != OK)
	_ok("failed XL save restores runtime, provenance, and signals",
		DeckMgr.get_xl_deck(StringName(xl_before.deck_name)) == xl_before
			and DeckMgr.has_saved_xl_deck() and _standard_signals == 0 and _xl_signals == 0)
	_ok("failed XL save preserves the prior disk document",
		FileAccess.get_file_as_string(disk_path) == disk_before)
	_clear_temporary_write_failure(disk_path)

	var session := PlayerDeckEditingSession.new()
	session.bind_profile(profile_a)
	session.load_deck(standard_before)
	session.add_card(standard_before.card_ids[0])
	_force_temporary_write_failure(disk_path)
	var failed_draft: DeckDefinition = session.save("Unsaved Draft", &"", DeckMgr, profile_a)
	_ok("a real manager write failure leaves the player draft dirty",
		failed_draft == null and session.dirty and session.last_save_error != OK
			and DeckMgr.get_deck(&"Unsaved Draft") == null)
	_clear_temporary_write_failure(disk_path)
	var controller: Control = DeckBuilderController.new()
	add_child(controller)
	while not bool(controller.get_meta("menu_ready",true)):await get_tree().process_frame
	await get_tree().process_frame
	controller._set_xl_mode(true)
	controller._deck_name_edit.text = "Old Profile Draft"
	controller._player_deck_session.add_card(standard_before.card_ids[0])
	ProfileMgr.create_profile("Deck Safety B", STARTER)
	await get_tree().process_frame
	_ok("the mounted production controller resets draft, name, and format on profile switch",
		controller._player_deck_session.profile_id == ProfileMgr.get_profile_id()
			and controller._player_deck_session.card_ids.is_empty()
			and not controller._player_deck_session.dirty
			and controller._deck_name_edit.text.is_empty()
			and not controller._xl_mode
			and controller._xl_toggle_button.text == "Format: Standard")
	var stale_result: DeckDefinition = session.save("Must Not Cross Profiles", &"", DeckMgr,
		ProfileMgr.get_profile_id())
	_ok("a profile-A draft cannot write after profile B becomes active",
		stale_result == null and session.dirty and session.last_save_error == ERR_BUSY
			and DeckMgr.get_deck(&"Must Not Cross Profiles") == null)
	var themed: DeckDefinition = (load("res://shared/data/decks/odd/named_misha.tres") as DeckDefinition).duplicate(true)
	_ok("flavored deck saves through actual profile manager", DeckMgr.save_deck(themed) == OK)
	DeckMgr.set_active_deck(StringName(themed.deck_name))
	DeckMgr._load_from_disk()
	var reopened: DeckDefinition = DeckMgr.get_deck(StringName(themed.deck_name))
	_ok("flavored tier, difficulty and active selection survive disk reload", reopened != null and reopened.deck_name == "ODD - Misha's Healers" and reopened.campaign_difficulty == 2 and reopened.card_ids == themed.card_ids and DeckMgr.get_active_deck_name() == StringName(themed.deck_name))
	var themed_session = PlayerDeckEditingSession.new()
	themed_session.load_deck(reopened)
	_ok("player editing preserves explicit difficulty", themed_session.build_deck("My Healers").campaign_difficulty == 2)
	_ok("user tier prefixes are preserved outside known shipped aliases", DeckMgr._migrated_shipped_deck_name("ODD - My Healers") == "ODD - My Healers")
	var legacy: Dictionary = DeckMgr.serialize()
	for row: Dictionary in legacy.player_decks: row.erase("campaign_difficulty")
	DeckMgr.deserialize(legacy)
	_ok("legacy decks without optional difficulty keep their names and use fallback", DeckMgr.get_deck(StringName(themed.deck_name)) != null and DeckMgr.get_deck(StringName(themed.deck_name)).campaign_difficulty == 0)
	_ok("integral JSON difficulty survives and malformed values fall back", DeckMgr._saved_campaign_difficulty(2.0) == 2 and DeckMgr._saved_campaign_difficulty(1.5) == 0 and DeckMgr._saved_campaign_difficulty(true) == 0 and DeckMgr._saved_campaign_difficulty("2") == 0)
	controller.queue_free()

	print("\n%d checks failed" % _failures)
	print("RESULT: %s" % ("FAIL" if _failures else "PASS"))
	get_tree().quit(1 if _failures else 0)

func _copy_deck(source: DeckDefinition, deck_name: String, xl: bool) -> DeckDefinition:
	var out := DeckDefinition.new()
	out.deck_name = deck_name
	out.card_ids = source.card_ids.duplicate()
	if xl:
		out.card_ids.append_array(source.card_ids)
	return out

func _force_temporary_write_failure(path: String) -> void:
	var temporary := path + ".tmp"
	if FileAccess.file_exists(temporary):
		DirAccess.remove_absolute(temporary)
	DirAccess.make_dir_recursive_absolute(temporary)

func _clear_temporary_write_failure(path: String) -> void:
	DirAccess.remove_absolute(path + ".tmp")

func _ok(label: String, condition: bool) -> void:
	if condition:
		print("  ok   %s" % label)
	else:
		_failures += 1
		print("  FAIL %s" % label)
