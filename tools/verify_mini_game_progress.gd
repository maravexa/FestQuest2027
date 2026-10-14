extends Node

const Store = preload("res://shared/progression/mini_game_profile_store.gd")
const STARTER := "res://shared/data/decks/s25_starter_decks/imperial_legion.tres"
var failures: int = 0
var observer_calls: int = 0

class ResultHook extends IModHook:
	var calls: int = 0
	func get_mod_id() -> StringName: return &"progress_observer_fixture"
	func get_hook_names() -> Array[StringName]: return [&"mini_game_result"]
	func on_hook(_name: StringName, payload: Dictionary) -> Dictionary:
		calls += 1
		payload.qualified = false
		return payload

func _ready() -> void:
	var isolated: String = OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		get_tree().quit(2)
		return
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1

func _run() -> void:
	ProfileMgr.create_profile("3D progress A", STARTER)
	CardCollectionMgr.reset_for_new_profile("")
	var owner_a: String = str(ProfileMgr.get_profile_id())
	var manager: Node = IconArenaSaveManager
	var icons: Array = CardDatabase.query([Constants.Season.S25], [], &"").filter(func(card: CardDefinition) -> bool: return card.card_class == Constants.CardClass.ICON)
	icons.sort_custom(func(a, b) -> bool: return String(a.id) < String(b.id))
	_check(icons.size() >= 10, "fixture has enough Icons")
	for card: CardDefinition in icons.slice(0, 9):
		CardCollectionMgr.add_card(card.id, "verification")
	_check(manager.get_deck().size() == 8, "default roster uses owned Icons within cap")
	_check(manager.set_deck([]) and manager.get_deck().is_empty(), "explicit empty roster stays empty")
	manager.reload_from_disk()
	_check(manager.get_deck().is_empty(), "explicit empty survives reload")
	var ids: Array = []
	for card: CardDefinition in icons.slice(0, 10): ids.append(card.id)
	ids.append(&"missing_progress_fixture")
	_check(manager.set_deck(ids), "oversized/unowned roster input persists validated active and reserves")
	_check(manager.get_deck().size() == 8 and manager.serialize().reserve_ids.size() == 3, "size/ownership/missing rules keep three reserves")
	_check(manager.remove_from_deck(icons[0].id), "active roster removal persists")
	_check(icons[8].id in manager.get_deck(), "eligible reserve promotes into free slot")
	_check(manager.remove_from_deck(icons[8].id) and icons[8].id not in manager.get_deck(), "removing promoted reserve does not resurrect it")
	CardCollectionMgr.add_card(icons[9].id, "verification")
	_check(icons[9].id in manager.get_deck(), "previously unowned reserve restores after acquisition")
	var before_blob: Dictionary = manager.serialize()
	manager.deserialize({"roster": [icons[0].id], "wins": 900, "losses": 800, "profile_id": "foreign"})
	_check(manager.get_wins() == 0 and manager.serialize().legacy_imports.size() == 1, "foreign legacy counters are preserved without credits")
	_check(manager.get_deck() == manager._normalized(before_blob.roster + before_blob.reserve_ids).card_ids, "foreign legacy cannot replace roster")
	var hook := ResultHook.new()
	ModRegistry.register_mod(hook)
	var attempt: Dictionary = manager.begin_run(&"verification_arena")
	var snapshot: Dictionary = manager.serialize()
	var path: String = ProfileMgr.get_profile_path(manager.file_name())
	var prior: String = FileAccess.get_file_as_string(path)
	var blocker: String = path + ".tmp"
	DirAccess.make_dir_recursive_absolute(blocker)
	var failed: Dictionary = manager.settle_run(attempt, true)
	_check(not failed.saved and manager.serialize() == snapshot and FileAccess.get_file_as_string(path) == prior and hook.calls == 0, "failed atomic commit keeps disk/memory/observer unchanged")
	DirAccess.remove_absolute(blocker)
	var retried: Dictionary = manager.settle_run(attempt, false)
	_check(retried.saved and retried.qualified and manager.get_wins() == 1 and manager.get_losses() == 0, "retry retains first victory and qualification")
	_check(hook.calls == 1 and manager._runs.is_empty(), "first durable commit observes once and releases transient run")
	var duplicate: Dictionary = manager.settle_run(attempt, false)
	_check(duplicate.saved and duplicate.duplicate and manager.get_wins() == 1 and hook.calls == 1, "repeated terminal is idempotent after cleanup")
	var restart: Node = Store.new()
	restart.game_id = &"icon_arena"
	restart.roster_limit = 8
	add_child(restart)
	var after_restart: Dictionary = restart.settle_run(attempt, false)
	_check(after_restart.saved and after_restart.duplicate and restart.get_wins() == 1, "fresh owner recognizes committed receipt")
	restart.free()
	var practice: Dictionary = manager.begin_run(&"verification_practice", true)
	manager.settle_run(practice, true)
	_check(manager.get_wins() == 1 and manager.serialize().practice_wins == 1, "practice is durable without qualified credits")
	var switched_run: Dictionary = manager.begin_run(&"verification_switch")
	ProfileMgr.create_profile("3D progress B", STARTER)
	CardCollectionMgr.reset_for_new_profile("")
	var owner_b: String = str(ProfileMgr.get_profile_id())
	_check(manager.get_wins() == 0 and manager.get_deck().is_empty(), "new profile starts isolated")
	var foreign_terminal: Dictionary = manager.settle_run(switched_run, false)
	_check(not foreign_terminal.saved and manager.get_losses() == 0, "foreign initiating profile cannot settle here")
	ProfileMgr.switch_profile(owner_a)
	manager.settle_run(switched_run, true)
	_check(manager.get_wins() == 1 and manager.get_losses() == 1, "first foreign terminal freezes defeat for owner retry")
	ProfileMgr.switch_profile(owner_b)
	var b_path: String = ProfileMgr.get_profile_path(manager.file_name())
	var corrupt := FileAccess.open(b_path, FileAccess.WRITE)
	corrupt.store_string('{"version":1,"profile_id":"' + owner_b + '","receipts":{"bad":{"qualified":"yes"}}}')
	corrupt.close()
	var broken: String = FileAccess.get_file_as_string(b_path)
	manager.reload_from_disk()
	_check(manager._load_failed and not manager.set_deck([]) and FileAccess.get_file_as_string(b_path) == broken, "malformed document is preserved and blocks overwrite")
	manager.reset_for_new_profile()
	_check(FileAccess.get_file_as_string(b_path) == broken, "reset cannot overwrite existing corrupt profile")
	DirAccess.remove_absolute(b_path)
	manager.reload_from_disk()
	manager.deserialize({"roster": [icons[0].id], "wins": 50, "losses": 12})
	_check(manager.get_wins() == 0 and manager.serialize().legacy_imports.size() == 1 and str(icons[0].id) in manager.serialize().reserve_ids, "missing profile doc imports only owned eligibility with full legacy recovery")
	var empire: Node = EmpireIconSaveManager
	var custom_faction: EIFactionDef = EILibrary.create_custom_faction()
	var custom_hero: CardDefinition = icons[0].duplicate() as CardDefinition
	custom_hero.id = &"progress_custom_faction_hero"
	custom_hero.faction = custom_faction.faction
	custom_hero.rarity = Constants.Rarity.RARE
	CardDatabase._cards[custom_hero.id] = custom_hero
	CardCollectionMgr.add_card(custom_hero.id, "verification")
	empire.set_faction(custom_faction.faction)
	_check(empire.get_faction() == custom_faction.faction and empire.set_hero_deck([custom_hero.id]) and empire.get_hero_deck() == [custom_hero.id], "authored custom factions retain owned eligible heroes")
	empire.set_faction(Constants.GuildFaction.IMPERIAL_LEGION)
	_check(empire.get_hero_deck().is_empty() and custom_hero.id in empire.serialize().reserve_ids, "outgoing faction heroes remain reserves")
	empire.set_faction(custom_faction.faction)
	_check(empire.get_hero_deck() == [custom_hero.id], "returning faction restores its owned reserve")
	custom_hero.rarity = Constants.Rarity.COMMON
	_check(empire.get_hero_deck().is_empty(), "Empire rejects unsupported hero rarity at launch")
	var mod_card: CardDefinition = icons[0].duplicate() as CardDefinition
	mod_card.id = &"mod_progress_fixture_enemy"
	CardDatabase._cards[mod_card.id] = mod_card
	var mod_run: Dictionary = manager.begin_run(&"mod_card_fixture")
	var mod_result: Dictionary = manager.settle_run(mod_run, true)
	_check(mod_result.saved and not mod_result.qualified and manager.get_wins() == 0, "active mod cards affecting opponent pools disqualify progression")
	CardDatabase._cards.erase(mod_card.id)
	empire.set_faction(Constants.GuildFaction.IMPERIAL_LEGION)
	var mod_building := EIBuildingDef.new()
	mod_building.id = &"progress_mod_building_fixture"
	mod_building.display_name = "Fixture Observatory"
	EILibrary.register_mod_building(mod_building, "progress_mod_building")
	var empire_mod_run: Dictionary = empire.begin_run(&"ei_island_verdant")
	_check(empire_mod_run.practice, "registered Empire balance definitions mark practice at launch")
	EILibrary.unregister_mod("progress_mod_building")
	var transient_mod_run: Dictionary = manager.begin_run(&"transient_mod_fixture")
	CardDatabase._cards[mod_card.id] = mod_card
	ModLoader.mod_enabled_changed.emit(&"progress_fixture", true)
	CardDatabase._cards.erase(mod_card.id)
	ModLoader.mod_enabled_changed.emit(&"progress_fixture", false)
	var transient_result: Dictionary = manager.settle_run(transient_mod_run, false)
	_check(transient_result.saved and not transient_result.qualified, "enable then disable mod cannot restore pending qualification")
	MiniGameSettings.set_video(&"arena", &"particle_quality", 0)
	var visual_run: Dictionary = manager.begin_run(&"visual_settings_fixture")
	_check(not visual_run.practice, "visual quality does not disqualify authoritative gameplay")
	var archive_path: String = "user://mini_game_profile_fixture.zip"
	var exported: Dictionary = ProfileArchive.export_archive(archive_path, owner_a)
	_check(bool(exported.get("ok", false)), "existing profile archive includes 3D documents")
	var imported: Dictionary = ProfileArchive.import_archive(archive_path)
	_check(bool(imported.get("ok", false)), "explicit archive import creates restored profile")
	var imported_owner: String = str(ProfileMgr.get_profile_id())
	_check(imported_owner != owner_a and manager.get_wins() == 1 and manager.get_losses() == 1 and not manager._load_failed, "archive adoption rebinds validated 3D receipt ownership")
	_check(not manager.settle_run(attempt, false).saved, "original profile receipt cannot settle copied profile")
	var rebound: Dictionary = attempt.duplicate(true)
	rebound.profile_id = imported_owner
	_check(manager.settle_run(rebound, false).duplicate and manager.get_wins() == 1, "imported committed receipt remains idempotent under new owner")
	var staging: String = "user://progress_future_import_fixture"
	DirAccess.make_dir_recursive_absolute(staging)
	var future_path: String = staging.path_join(manager.file_name())
	var future_file := FileAccess.open(future_path, FileAccess.WRITE)
	var future_source: String = '{"version":99,"profile_id":"future_source","unknown":{"retain":true}}'
	future_file.store_string(future_source)
	future_file.close()
	_check(manager.rebind_imported_document(staging, "new_owner") and FileAccess.get_file_as_string(future_path) == future_source, "future imported document remains byte-identical")
	CardDatabase._cards.erase(custom_hero.id)
	ModRegistry.unregister_mod(hook.get_mod_id())
	print("MINI GAME PROGRESS: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
