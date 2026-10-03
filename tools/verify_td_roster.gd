## Exercises the shared editor with TD class caps and the default Icon-only contract.
extends Control

const Rules = preload("res://shared/types/card_roster_rules.gd")
var failures: int = 0
var save_calls: int = 0
var saved_ids: Array = []

func check(label: String, condition: bool) -> void:
	print(("PASS " if condition else "FAIL ") + label)
	if not condition:
		failures += 1

func _ready() -> void:
	var isolated: String = OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		get_tree().quit(2)
		return
	await get_tree().process_frame
	ProfileMgr.create_profile("TD roster fixture", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
	var icons: Array[CardDefinition] = []
	var specials: Array[CardDefinition] = []
	var excluded: CardDefinition
	for card: CardDefinition in CardDatabase.query([Constants.Season.S25], [], &""):
		if card.card_class == Constants.CardClass.ICON and icons.size() < 5:
			icons.append(card)
		elif card.card_class == Constants.CardClass.SPECIAL and specials.size() < 5:
			specials.append(card)
		elif card.card_class == Constants.CardClass.GEAR:
			excluded = card
	for card: CardDefinition in icons + specials + [excluded]:
		CardCollectionMgr.owned_cards[card.id] = {"count": 1, "source": "fixture", "date_acquired": "fixture"}
	check("fixture has five of each supported class", icons.size() == 5 and specials.size() == 5)
	var ids: Array[StringName] = []
	for card: CardDefinition in icons.slice(0, 4):
		ids.append(card.id)
	check("fifth Icon rejected with all Special slots free", not TDRosterPolicy.can_add(ids, icons[4].id))
	check("Special accepted beside four Icons", TDRosterPolicy.can_add(ids, specials[0].id))
	var special_ids: Array[StringName] = []
	for card: CardDefinition in specials.slice(0, 4):
		special_ids.append(card.id)
	check("fifth Special rejected with all Icon slots free", not TDRosterPolicy.can_add(special_ids, specials[4].id))
	ids.append_array(special_ids)
	check("four plus four persists", IconsTDSaveManager.set_deck(ids))
	IconsTDSaveManager.reload_from_disk()
	check("four plus four reloads unchanged", IconsTDSaveManager.get_deck() == ids)
	check("duplicates cannot be added", not TDRosterPolicy.can_add([icons[0].id], icons[0].id))
	check("gear and missing cards rejected", not TDRosterPolicy.can_add([], excluded.id) and not TDRosterPolicy.can_add([], &"missing_td_card"))
	var foreign := icons[0].duplicate() as CardDefinition
	foreign.season = Constants.Season.S26
	check("non-S25 rejected", not TDRosterPolicy.supports(foreign))
	CardCollectionMgr.owned_cards.erase(icons[4].id)
	check("unowned card rejected", not TDRosterPolicy.can_add([], icons[4].id))
	var normalized: Dictionary = TDRosterPolicy.normalize(ids + [icons[4].id, &"missing_td_card"])
	check("normalization preserves invalid IDs in reserve", normalized.card_ids == ids and normalized.reserve_ids.size() == 2)
	var defaults := Rules.new()
	check("default mini-game roster remains four Icons only", defaults.total_limit == 4 and defaults.accepts(icons[0]) and not defaults.accepts(specials[0]))
	await _editor(icons, specials, ids)
	print("TD ROSTER: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)

func _save(ids: Array) -> bool:
	save_calls += 1
	saved_ids = ids.duplicate()
	return true

func _editor(icons: Array[CardDefinition], specials: Array[CardDefinition], ids: Array[StringName]) -> void:
	var editor := DeckBuilderController.new()
	editor.roster_mode = true
	editor.roster_limit = 8
	editor.roster_class_limits = {Constants.CardClass.ICON: 4, Constants.CardClass.SPECIAL: 4}
	editor.roster_eligibility = TDRosterPolicy.is_eligible
	editor.roster_get = func() -> Array: return []
	editor.roster_set = _save
	editor.game_context = DevCheats.Game.ICONS_TD
	add_child(editor)
	await get_tree().process_frame
	check("editor catalog accepts owned Specials", editor._is_roster_card(specials[0]))
	for card: CardDefinition in icons.slice(0, 4) + specials.slice(0, 4):
		editor._on_inventory_card_double_clicked(card)
	check("actual editor builds mixed roster", editor._deck_card_ids == ids)
	check("both class counts shown", editor._deck_count_label.text.contains("Icons 4/4") and editor._deck_count_label.text.contains("Specials 4/4"))
	editor._on_inventory_card_double_clicked(specials[4])
	check("actual editor blocks fifth Special", editor._deck_card_ids == ids)
	var context_ok: bool = false
	for child: Node in editor.get_children():
		if child is ProfileBar:
			context_ok = child.game_context == DevCheats.Game.ICONS_TD
	check("nested profile tooling retains TD context", context_ok)
	editor._on_save_pressed()
	check("valid editor save calls storage once", save_calls == 1 and saved_ids == ids and editor._status_label.text.begins_with("Saved"))
	editor.roster_set = func(_cards: Array) -> bool: return false
	editor._on_save_pressed()
	check("storage failure is shown without saved claim", editor._status_label.text.begins_with("Could not save"))
	editor.roster_set = _save
	CardCollectionMgr.owned_cards.erase(specials[0].id)
	editor._on_save_pressed()
	check("save revalidates changed collection ownership", save_calls == 1 and not editor._status_label.text.begins_with("Saved"))
	# The embedded profile controls can switch owners while the roster editor stays open.
	var owner: String = ProfileMgr.get_profile_id()
	editor.roster_get = IconsTDSaveManager.get_deck
	editor.roster_set = IconsTDSaveManager.set_deck
	ProfileMgr.create_profile("TD roster fixture B", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
	check("new profile discards previous owner's open draft", editor._deck_card_ids.is_empty())
	var second: Array[StringName] = TDRosterPolicy.starter_ids().slice(0, 1)
	IconsTDSaveManager.set_deck(second)
	var second_owner: String = ProfileMgr.get_profile_id()
	ProfileMgr.switch_profile(owner)
	check("switch restores first owner's saved roster", editor._deck_card_ids == IconsTDSaveManager.get_deck())
	ProfileMgr.switch_profile(second_owner)
	check("switch restores second owner's roster instead of first draft", editor._deck_card_ids == second)
	editor._on_save_pressed()
	check("saving after a switch keeps current owner's selection", IconsTDSaveManager.get_deck() == second)
	editor.queue_free()
	await get_tree().process_frame
