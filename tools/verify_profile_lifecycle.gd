extends Node
## Real profile deletion and live menu invalidation, only in disposable runner storage.
var failures := 0
var checks := 0

func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		push_error("Profile lifecycle requires isolated TCG_CONTRACT_USER_ROOT")
		get_tree().quit(2)
		return
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("Profile lifecycle: " + label)

func frames() -> void:
	for index in 4:
		await get_tree().process_frame

func run() -> void:
	ProfileMgr.create_profile("Alpha Earlier", "res://icons_tcg/data/test/test_player_deck.tres")
	var earlier := ProfileMgr.get_profile_id()
	ProfileMgr.create_profile("Zulu Recent", "res://icons_tcg/data/test/test_player_deck.tres")
	var recent := ProfileMgr.get_profile_id()
	CurrencyMgr.add_doubloons(73)
	var expected_currency: int = CurrencyMgr.get_doubloons_raw()
	ModLoader.set_mod_enabled("iconic_elements", true)
	var collection: RefCounted = load("res://mods/iconic_elements/scripts/collection_service.gd").new()
	collection.configure(TCGModContext.elements_catalog())
	check(collection.choose_starter(6) == OK, "fallback profile owns starter")
	ProfileMgr.create_profile("Delete Active", "res://icons_tcg/data/test/test_player_deck.tres")
	var removed := ProfileMgr.get_profile_id()
	ModLoader.set_mod_enabled("iconic_elements", true)
	collection.configure(TCGModContext.elements_catalog())
	check(collection.choose_starter(6) == OK, "active profile owns starter")
	var menu: Control = load("res://mods/iconic_elements/scenes/main_menu.tscn").instantiate()
	add_child(menu)
	await frames()
	menu._profile_bar._open_player_profile()
	await frames()
	check(menu._profile_bar._player_profile_overlay is PlayerProfileController, "campaign bar opens shared profile screen")
	menu._profile_bar._close_player_profile()
	await frames()
	menu._open_editor()
	# Production construction deliberately yields to the frame budget. Wait for its
	# published readiness contract instead of assuming a fixed four-frame duration.
	for index in 1200:
		if menu._overlay!=null and bool(menu._overlay.get_meta("menu_ready",false)):break
		await get_tree().process_frame
	check(menu._overlay!=null and bool(menu._overlay.get_meta("menu_ready",false)),"collection reaches bounded production readiness")
	if menu._overlay==null or menu._overlay._bar==null:
		AudioMgr.request_quit(1);return
	check(menu._overlay != null, "campaign collection overlay mounted")
	menu._overlay._bar._open_player_profile()
	await frames()
	check(menu._overlay._bar._player_profile_overlay is PlayerProfileController, "collection bar opens shared profile screen")
	var manager := ProfileManagerScreen.new()
	menu._overlay._bar._player_profile_overlay.add_child(manager)
	manager._do_delete(removed, "Delete Active", true)
	check(ProfileMgr.get_profile_id() == recent, "deleting active adopts last-used profile")
	check(CurrencyMgr.get_doubloons_raw() == expected_currency, "fallback reloads currency")
	check(not DirAccess.dir_exists_absolute(ProfileMgr.dir_for_id(removed)), "deleted profile stays removed")
	await frames()
	check(menu._overlay == null and menu._profile_bar.visible, "profile switch safely closes stale overlay and restores campaign")
	check(menu._profile_bar._profile_name_label.text == "Zulu Recent", "campaign bar refreshes selected identity")
	menu.queue_free()
	await frames()
	check(ProfileMgr.switch_profile(earlier), "another remaining profile remains selectable")
	check(ProfileMgr.delete_profile(earlier), "delete selected core profile")
	check(ProfileMgr.get_profile_id() == recent, "remaining profile selected")
	var bar := ProfileBar.new()
	add_child(bar)
	var second_bar := ProfileBar.new()
	add_child(second_bar)
	check(ProfileMgr.delete_profile(recent), "delete final profile")
	check(not ProfileMgr.has_profile() and bar._first_run_overlay != null, "last deletion opens shared first-run creator")
	bar._on_first_run_created("Recovered", "res://icons_tcg/data/test/test_player_deck.tres", false)
	check(ProfileMgr.has_profile() and bar._first_run_overlay == null, "fresh profile creation recovers without restart")
	check(second_bar._first_run_overlay == null, "profile creation clears first-run prompts from every live bar")
	bar.queue_free()
	second_bar.queue_free()
	await frames()
	print("PROFILE LIFECYCLE: %s (%d checks; %d failures)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
