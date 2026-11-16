## Only the balance launcher’s isolated profile may be populated by this helper.
extends Node
func _ready() -> void:
	var root := OS.get_environment("TCG_BALANCE_TEST_ROOT")
	if root.is_empty() or not OS.get_user_data_dir().begins_with(root.path_join("data") + "/"):
		push_error("Balance profile preparation requires its isolated launcher environment.")
		get_tree().quit(2)
		return
	await get_tree().process_frame
	if FileAccess.file_exists("user://s25_balance_prepared"):
		if not _add_missing_named_decks():
			get_tree().quit(1)
			return
		print("S25 BALANCE PROFILE: READY")
		get_tree().quit()
		return
	if not ProfileMgr.has_profile():
		ProfileMgr.create_profile("S25 Balance Test", "res://shared/data/decks/s25_starter_decks/imperial_legion.tres")
	CardCollectionMgr.grant_cards_for_season(Constants.Season.S25, 10, "s25_balance_fixture")
	for tier: String in ["odd", "rare", "exotic", "tournament"]:
		DevCheats.run("unlock " + tier, DevCheats.Game.ICONS_MINIONS)
	if not _add_missing_named_decks():
		get_tree().quit(1)
		return
	var ram: DeckDefinition = load("res://shared/data/decks/exotic/named_ram.tres")
	DeckMgr.set_active_deck(StringName(ram.deck_name))
	var marker := FileAccess.open("user://s25_balance_prepared", FileAccess.WRITE)
	if marker == null:
		get_tree().quit(1)
		return
	marker.store_string("Eight named decks; S25 collection; campaign tiers unlocked.\n")
	marker.close()
	print("S25 BALANCE PROFILE: READY")
	get_tree().quit()

## Add current canonical names without replacing saved tuning or deleting prior test decks.
func _add_missing_named_decks() -> bool:
	for name: String in ["ram", "mik", "mara", "misha", "rachel", "charlie", "rio", "squatch"]:
		var deck: DeckDefinition = load("res://shared/data/decks/exotic/named_%s.tres" % name)
		if DeckMgr.get_deck(StringName(deck.deck_name)) != null:
			continue
		if DeckMgr.save_deck(deck.duplicate(true)) != OK:
			push_error("Cannot prepare named balance deck.")
			return false
	return true
