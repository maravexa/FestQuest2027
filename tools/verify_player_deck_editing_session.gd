## Production-backed checks for the player deck draft extracted from DeckBuilderController.
## This runner is storage-free: it uses shipped resources and never selects or writes a profile.
extends Node

const PlayerDeckEditingSession = preload(
	"res://icons_tcg/scripts/editor/player_deck_editing_session.gd")

var _failures: int = 0

class RecordingDeckMgr extends Node:
	var standard: DeckDefinition
	var xl: DeckDefinition
	var result: Error = OK
	func save_deck(deck: DeckDefinition) -> Error:
		standard = deck
		return result
	func save_xl_deck(deck: DeckDefinition) -> Error:
		xl = deck
		return result

func _ready() -> void:
	await get_tree().process_frame
	_check_isolation_and_dirty_state()
	_check_standard_and_xl_loading()
	_check_policy_and_authoring_boundaries()
	print("\n%d checks failed" % _failures)
	print("RESULT: %s" % ("FAIL" if _failures > 0 else "PASS"))
	get_tree().quit(1 if _failures > 0 else 0)

func _ok(label: String, condition: bool, detail: String = "") -> void:
	if condition:
		print("  ok   %s" % label)
	else:
		_failures += 1
		print("  FAIL %s%s" % [label, ("  <- " + detail) if not detail.is_empty() else ""])

func _check_isolation_and_dirty_state() -> void:
	print("\n-- session isolation and dirty state --")
	var first := PlayerDeckEditingSession.new()
	var second := PlayerDeckEditingSession.new()
	first.add_card(&"mg_arch_mage_mara")
	_ok("independent sessions do not share working cards",
		first.card_ids.size() == 1 and second.card_ids.is_empty())
	_ok("editing marks only that session dirty", first.dirty and not second.dirty)
	first.mark_saved(&"Draft")
	_ok("mark_saved records identity and clears dirty state",
		first.loaded_name == &"Draft" and not first.dirty)
	first.set_deck_name("Renamed Draft")
	_ok("editing the name marks an otherwise-clean draft dirty", first.dirty)
	first.set_deck_name("Draft")
	_ok("restoring the loaded name clears name-only dirtiness", not first.dirty)
	first.remove_one(&"mg_arch_mage_mara")
	_ok("removing a card marks the draft dirty", first.card_ids.is_empty() and first.dirty)

func _check_standard_and_xl_loading() -> void:
	print("\n-- Standard and XL session semantics --")
	var session := PlayerDeckEditingSession.new()
	session.bind_profile("profile-a")
	var standard: DeckDefinition = load(
		"res://shared/data/decks/exotic/mages_guild_elemental_storm.tres") as DeckDefinition
	var xl_deck: DeckDefinition = load(
		"res://shared/data/decks/xl/pillarmax/mg_flame.tres") as DeckDefinition
	session.load_deck(standard)
	_ok("loading Standard copies its 40-card draft",
		session.card_ids.size() == 40 and not session.xl and not session.dirty)
	session.load_deck(xl_deck)
	_ok("loading an XL resource adopts XL and copies 80 cards",
		session.card_ids.size() == 80 and session.xl and not session.dirty)
	var original_count: int = xl_deck.card_ids.size()
	session.remove_one(session.card_ids[0])
	_ok("editing the player draft cannot mutate the authored resource",
		xl_deck.card_ids.size() == original_count and session.card_ids.size() == original_count - 1)
	session.load_deck(standard)
	_ok("loading Standard while in XL preserves the controller's chosen XL format",
		session.xl and session.card_ids.size() == 40)
	session.append_ids(standard.card_ids)
	_ok("XL combine appends a detached Standard list and marks dirty",
		session.card_ids.size() == 80 and session.dirty)

func _check_policy_and_authoring_boundaries() -> void:
	print("\n-- validation and workflow boundaries --")
	var session := PlayerDeckEditingSession.new()
	session.bind_profile("profile-a")
	var standard: DeckDefinition = load(
		"res://shared/data/decks/exotic/mages_guild_elemental_storm.tres") as DeckDefinition
	session.load_deck(standard)
	var blockers: Array[String] = session.blockers("Owned Deck", CardDatabase,
		func(_id: StringName) -> int: return 999)
	_ok("session delegates a legal Standard draft to production validation", blockers.is_empty(),
		str(blockers))
	var built: DeckDefinition = session.build_deck("  Player Copy  ", &"mg_arch_mage_mara")
	_ok("session delegates save construction without changing schema",
		built.deck_name == "Player Copy" and built.card_ids == session.card_ids
			and built.profile_card_id == &"mg_arch_mage_mara")
	var recorder := RecordingDeckMgr.new()
	var saved: DeckDefinition = session.save("Standard Route", &"", recorder, "profile-a")
	_ok("Standard save routing commits through the manager and advances session identity",
		recorder.standard == saved and recorder.xl == null
			and session.loaded_name == &"Standard Route" and not session.dirty)
	session.set_format(true)
	saved = session.save("XL Route", &"", recorder, "profile-a")
	_ok("XL save routing remains separate from Standard",
		recorder.xl == saved and session.loaded_name == &"XL Route" and not session.dirty)
	session.add_card(&"mg_arch_mage_mara")
	recorder.result = ERR_CANT_CREATE
	saved = session.save("Failed Route", &"", recorder, "profile-a")
	_ok("an explicit manager failure keeps the draft dirty and reports no saved deck",
		saved == null and session.dirty and session.last_save_error == ERR_CANT_CREATE)
	recorder.result = OK
	saved = session.save("Wrong Profile", &"", recorder, "profile-b")
	_ok("a stale profile-bound draft cannot save into the active profile",
		saved == null and session.dirty and session.last_save_error == ERR_BUSY)
	recorder.free()
	_ok("player session has no roster persistence authority",
		not session.has_method("save_current") and not session.has_method("reload_profile"))
	_ok("player session has no shipped-resource authoring authority",
		not session.has_method("save_core"))
