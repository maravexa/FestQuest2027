## Isolated production seams for C05/C06/C07/C10. No repository resources are saved.
extends Node

const CardSave = preload("res://icons_tcg/scripts/editor/card_save_workflow.gd")
const DeckSave = preload("res://icons_tcg/scripts/editor/deck_save_workflow.gd")
const Presenter = preload("res://icons_tcg/scripts/battle/battle_results_presenter.gd")
const SaveManager = preload("res://icons_tcg/scripts/icons_save_manager.gd")
const STARTER: String = "res://shared/data/decks/s25_starter_decks/trashfighters.tres"
var failures: int = 0
var refreshes: int = 0

class BoardProbe extends GameBoardController:
	var presented_hp: Array[int] = []
	var cleared_hp: int = 0
	func _ready() -> void:
		pass
	func get_card_global_center(_card: TCGCardInstance) -> Vector2:
		return Vector2(30, 60)
	func get_identity_global_center(_side: bool) -> Vector2:
		return Vector2(100, 100)
	func present_identity_hp(_side: bool, current_hp: int, _max_hp: int) -> void:
		presented_hp.append(current_hp)
	func clear_presented_identity_hp(_side: bool) -> void:
		cleared_hp += 1

class LogProbe extends CombatLogController:
	var lines: Array[String] = []
	func add_event(text: String, _kind: String = "normal", _action: String = "", _card_references: Array = []) -> void:
		lines.append(_extract_card_references(text).text)

class TextProbe extends FloatingCombatText:
	var labels: Array[String] = []
	func spawn_text(_pos: Vector2, text: String, _color: Color, _size: float = 1.0) -> void:
		labels.append(text)

func check(label: String, condition: bool) -> void:
	print(("PASS " if condition else "FAIL ") + label)
	if not condition:
		failures += 1

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var isolated: String = OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		check("isolated profile required", false)
		get_tree().quit(1)
		return
	_test_views()
	_test_save_compatibility()
	_test_card_workflow()
	_test_deck_workflow()
	await _test_presenter()
	await _test_editor_integration()
	print("TCG PRESENTATION/PERSISTENCE: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)

func _test_views() -> void:
	var card := TCGCardInstance.create_from_definition(CardDatabase.get_card(&"tf_scraphopper"), true)
	card.current_hp = 3
	card.overheal = 2
	card.current_attack = 7
	card.current_shield = 4
	card.creature_state = Constants.CreatureState.AWAKE
	card.stance = Constants.Stance.ATTACK
	card.is_stunned = true
	card.lost_turn_count = 2
	card.stun_source = "fixture stun"
	card.stun_source_kind = "special"
	card.is_frozen = true
	card.frozen_source = "fixture frost"
	card.frozen_source_kind = "ability"
	card.element_stacks = {Constants.ElementType.FIRE: 3, Constants.ElementType.SANGUINE: 1}
	card.feast_heal_amount = 4
	card.feast_heal_turns = 2
	card.feast_heal_source = "fixture feast"
	card.damage_over_time_effects = [{"damage": 3, "turns": 2, "source_name": "fixture dot"}]
	card.board_aura_effects = [{"id": "fixture aura", "stat": "attack", "amount": 2, "ticks_remaining": 3}]
	var slots: Dictionary = {"weapon": "equipped_weapon", "shield": "equipped_shield_gear",
		"armor": "equipped_armor", "amulet": "equipped_amulet", "potion": "equipped_consumable"}
	for definition: CardDefinition in CardDatabase.get_all_cards():
		var subclass: String = definition.subclass.to_lower()
		if definition.card_class == Constants.CardClass.GEAR and slots.has(subclass) and card.get(slots[subclass]) == null:
			card.set(slots[subclass], TCGCardInstance.create_from_definition(definition, true))
	card.consumable_turns_remaining = 3
	var view: Dictionary = card.to_net_view(99)
	check("V01 all five equipment slots included", view.gear.size() == 5)
	for owner: bool in [true, false]:
		var restored := TCGCardInstance.from_net_view(view, owner)
		check("V02 complete view roundtrip side=%s" % owner, restored.to_net_view(99) == view)
		check("V03 ownership is recipient-relative", restored.owner_is_player == owner and restored.controller_is_player == owner and restored.net_display)
		restored.board_aura_effects[0].amount = 100
		restored.damage_over_time_effects[0].damage = 100
		check("V04 decoded mutable effects cannot change sender view", view.board_auras[0].amount == 2 and view.damage_over_time[0].damage == 3)
	var old := TCGCardInstance.from_net_view({"card_id": "tf_scraphopper", "hp": 2, "atk": 8, "shield": 5, "speed": 3}, true)
	check("V05 old snapshots default additive statuses and gear", old != null and not old.is_stunned and not old.is_frozen and old.board_aura_effects.is_empty() and old.consumable_turns_remaining == 0)
	check("V06 authoritative display values bypass live stat math", old.get_effective_attack() == 8 and old.get_effective_speed() == 3 and old.current_shield == 5)
	check("V07 unknown card IDs remain skipped", TCGCardInstance.from_net_view({"card_id": "not_a_card"}, false) == null)
	var additive := TCGCardInstance.from_net_view({"card_id": "tf_scraphopper", "spawn_cost": 2,
		"damage_over_time": [7, {"damage": 1}], "board_auras": null, "gear": ["unknown_gear"]}, true)
	check("V08 additive hand price and malformed effect rows decode safely", additive.get_spawn_cost() == 2 and additive.damage_over_time_effects.size() == 1 and additive.board_aura_effects.is_empty() and additive.equipped_weapon == null)

func _test_save_compatibility() -> void:
	var store: Node = SaveManager.new()
	store.record_match("legacy", true, &"bracket")
	store.set_sandbox_state({&"selection": ["a", "b"]})
	store.set_jukebox_prefs({"visualizer": "kaleido", "palette": "guild_3", "cycle": true, "hold": 40.0, "fade": 0.5})
	var payload: Dictionary = store.serialize()
	store.deserialize(JSON.parse_string(JSON.stringify(payload)))
	check("S01 old payload survives JSON roundtrip with preferences", store.serialize() == payload)
	var history: Array = store.get_match_history()
	history[0].opponent = "mutated"
	check("S02 compatibility readers return independent copies", store.get_match_history()[0].opponent == "legacy")
	store.deserialize({"match_history": [7, {}, {"timestamp": {}, "won": []}], "sandbox_state": [],
		"jukebox_prefs": {"hold": [], "fade": -20, "cycle": {}}})
	check("S03 malformed legacy rows and preference values normalize", store.get_match_history().size() == 2 and store.get_match_history()[1].timestamp == 0 and store.get_sandbox_state().is_empty() and store.get_jukebox_prefs().hold == 15.0 and store.get_jukebox_prefs().fade == 0.0)
	store.deserialize({})
	check("S04 missing old keys clear previous slot state", store.get_match_history().is_empty() and store.get_sandbox_state().is_empty() and store.get_jukebox_prefs().is_empty())
	store.set_jukebox_prefs({"hold": 20})
	store.deserialize({"version": 999, "match_history": [{"opponent": "future"}], "jukebox_prefs": {"hold": 40}})
	check("S07 future schema skips all slot fields", store.get_match_history().is_empty() and store.get_jukebox_prefs().is_empty())
	var oversized: Array = []
	for i: int in range(205):
		oversized.append({"timestamp": i})
	store.deserialize({"match_history": oversized})
	check("S05 old history is capped oldest-first", store.get_match_history().size() == 200 and store.get_match_history()[0].timestamp == 5)
	ProfileMgr.create_profile("Audit persistence fixture", STARTER)
	MatchHistoryMgr.record_match({"header": {"result": "WIN", "opponent_name": "profile history"}, "events": [], "snapshots": [], "log": []})
	var before: Array[Dictionary] = MatchHistoryMgr.list_matches()
	IconsSaveManager.deserialize(payload)
	IconsSaveManager.clear_match_history()
	MatchHistoryMgr.reload_from_disk()
	check("S06 old slot restore leaves real profile history and replay intact", before.size() == 1 and MatchHistoryMgr.list_matches() == before and not MatchHistoryMgr.load_replay(before[0].id).is_empty())
	store.free()

func _working_card() -> CardDefinition:
	var card := CardDefinition.new()
	card.id = &"audit_fixture"
	card.card_name = "Audit Fixture"
	card.hp = 12
	card.attack = 4
	card.attack_ability = CardAbility.new()
	card.attack_ability.ability_name = "Fixture heal"
	card.attack_ability.element = Constants.ElementType.HEAL
	card.attack_ability.overheals = true
	card.art_focus = ArtFocus.new()
	card.art_focus.focal_point = Vector2(0.25, 0.75)
	card.art_focus.zoom = 1.5
	card.model_character_id = &"fixture_character"
	return card

func _test_card_workflow() -> void:
	var existing := _working_card()
	existing.doubloon_cost = 1234
	existing.companion_partner_ids = [&"friend"]
	existing.splash_radius = 2
	var working: CardDefinition = existing.duplicate(true)
	working.attack = 9
	var merged: CardDefinition = CardSave.prepare_core_card(working, existing, "audit_fixture", [])
	check("E01 core mapping preserves omitted fields without mutating cached source", existing.attack == 4 and merged.attack == 9 and merged.doubloon_cost == 1234 and merged.companion_partner_ids == [&"friend"] and merged.splash_radius == 2 and merged.attack_ability.overheals)
	check("E02 editor subresources remain independently owned", merged.attack_ability != working.attack_ability and merged.art_focus != working.art_focus)
	for card_class: int in [Constants.CardClass.GEAR, Constants.CardClass.SPECIAL]:
		var single: CardDefinition = working.duplicate(true)
		single.card_class = card_class
		var primary: StringName = &"gear_ability" if card_class == Constants.CardClass.GEAR else &"special_ability"
		single.set(primary, working.attack_ability.duplicate(true))
		single.defense_ability = CardAbility.new()
		single.passive_ability = CardAbility.new()
		var saved_single: CardDefinition = CardSave.prepare_core_card(single, existing, "single", [])
		check("E10 single-ability class preserves its driving slot %s" % card_class, saved_single.get(primary).overheals and saved_single.defense_ability == null and saved_single.passive_ability == null)
	var empty: CardDefinition = CardSave.prepare_core_card(working, existing, "empty", [&"attack_ability"])
	check("E11 explicitly empty ability section removes prior ability", empty.attack_ability == null)
	var path: String = "user://audit_workflow/card.tres"
	check("E03 core save succeeds in isolated fixture directory", CardSave.save_core(merged, path) == OK)
	var reloaded := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as CardDefinition
	check("E04 resource reload preserves abilities, omitted fields and portrait", reloaded.attack == 9 and reloaded.attack_ability.overheals and reloaded.doubloon_cost == 1234 and reloaded.art_focus.focal_point == Vector2(0.25, 0.75))
	var dir: String = "user://audit_workflow/mod/"
	var image := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	image.fill(Color.RED)
	var saved: Dictionary = CardSave.save_mod(working, ImageTexture.create_from_image(image), "fixture", dir)
	check("E05 mod save persists card JSON and selected portrait", saved.error == OK and FileAccess.file_exists(dir + "art/audit_fixture.png"))
	var cards: Dictionary = CardSave.load_mod_cards(dir)
	var converted: CardDefinition = ModLoader._convert_mod_card(cards.cards[0], "fixture")
	check("E06 actual mod loader reads saved identity, stats and framing", converted.card_name == working.card_name and converted.attack == 9 and converted.attack_ability.element == Constants.ElementType.HEAL and converted.art_focus.focal_point == working.art_focus.focal_point and converted.model_character_id == working.model_character_id)
	working.attack = 10
	CardSave.save_mod(working, null, "fixture", dir)
	check("E07 saving same named mod card replaces one entry", CardSave.load_mod_cards(dir).cards.size() == 1 and CardSave.load_mod_cards(dir).cards[0].base_damage == 10)
	var file := FileAccess.open(dir + "cards.json", FileAccess.WRITE)
	file.store_string("{malformed existing pack")
	file.close()
	check("E08 malformed pack refuses destructive replacement", CardSave.save_mod(working, null, "fixture", dir).error != OK and FileAccess.get_file_as_string(dir + "cards.json") == "{malformed existing pack")

func _test_deck_workflow() -> void:
	var starter := load(STARTER) as DeckDefinition
	var owned: Callable = func(_id: StringName) -> int: return 999
	check("D01 standard starter is saveable through extracted policy", DeckSave.blockers(starter.deck_name, starter.card_ids, false, CardDatabase, owned).is_empty())
	var ids: Array[StringName] = starter.card_ids.duplicate()
	ids.append_array(starter.card_ids)
	check("D02 doubled starter uses XL policy", DeckSave.blockers("XL", ids, true, CardDatabase, owned).is_empty())
	var blockers: Array[String] = DeckSave.blockers("", [], false, CardDatabase, owned)
	check("D03 structural errors retain name then exact size ordering", blockers.size() >= 2 and blockers[0] == "Give the deck a name." and blockers[1].contains("exactly 40"))
	check("D04 ownership remains a separate saving requirement", not DeckSave.blockers("owned", starter.card_ids, false, CardDatabase, func(_id: StringName) -> int: return 0).is_empty())
	var deck: DeckDefinition = DeckSave.build_deck(" Copy ", starter.card_ids, &"tf_scraphopper")
	DeckMgr.save_deck(deck)
	DeckMgr.reload_for_profile()
	var loaded: DeckDefinition = DeckMgr.get_deck(&"Copy")
	check("D05 profile deck save/reload retains cards and portrait", loaded != null and loaded.card_ids == starter.card_ids and loaded.profile_card_id == &"tf_scraphopper")
	var path: String = "user://audit_workflow/deck.tres"
	ResourceSaver.save(deck, path)
	var cached := load(path) as DeckDefinition
	var result: Dictionary = DeckSave.save_core(path, "Renamed", ids)
	var core := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as DeckDefinition
	check("D06 developer core-deck save retains portrait and permits authored sizes", result.error == OK and cached.deck_name == "Renamed" and core.deck_name == "Renamed" and core.card_ids == ids and core.profile_card_id == &"tf_scraphopper")

func _test_presenter() -> void:
	var board := BoardProbe.new()
	add_child(board)
	var log := LogProbe.new()
	var floating := TextProbe.new()
	var result_delay: float = 0.2
	var presenter = Presenter.new(board, log, null, floating,
		func(_card: TCGCardInstance) -> String: return "fixture e2",
		func() -> void: refreshes += 1, func() -> float: return result_delay)
	var card := TCGCardInstance.create_from_definition(CardDatabase.get_card(&"tf_scraphopper"), true)
	presenter.on_attack_resolved(card, card, {"dodged": true, "keyword_events": [{"text": "keyword fixture"}]})
	check("P01 results render without controller selection or match state", log.lines.size() == 2 and log.lines[0].contains("DODGE") and log.lines[1] == "keyword fixture" and floating.labels == ["DODGE"] and refreshes == 1)
	presenter.on_attack_resolved(card, card, {"healed": 3})
	check("P02 committed healing renders result amount and refreshes", log.lines[-1].contains("3 HP") and floating.labels[-1] == "+3" and refreshes == 2)
	presenter.on_direct_damage_dealt(card, false, 2, Constants.ElementType.PHYSICAL)
	presenter.on_direct_damage_dealt(card, false, 3, Constants.ElementType.PHYSICAL)
	await get_tree().process_frame
	check("P03 synchronous face hits present one HP step before the next", board.presented_hp.size() == 1)
	await presenter.wait_for_face_hits()
	check("P04 queued face hits finish separately and release their HP override", board.presented_hp.size() == 2 and board.cleared_hp == 2)
	presenter.on_direct_damage_dealt(card, false, 2, Constants.ElementType.PHYSICAL)
	presenter.on_direct_damage_dealt(card, false, 3, Constants.ElementType.PHYSICAL)
	var cancelled_outcome: Array[bool] = []
	_record_presenter_completion(presenter, cancelled_outcome)
	var presented_before_cancel: int = board.presented_hp.size()
	presenter.cancel_presentations()
	await get_tree().process_frame
	check("P06 cancellation releases the result waiter without presenting pending hits",
		cancelled_outcome == [false] and board.presented_hp.size() == presented_before_cancel)
	result_delay = 0.01
	presenter.on_parry_resolved(card, card, 2, Constants.ElementType.PHYSICAL)
	board.free()
	await get_tree().create_timer(0.03).timeout
	check("P05 delayed effects tolerate battle view removal", not is_instance_valid(board))
	log.free()
	floating.free()

func _record_presenter_completion(presenter: RefCounted, outcome: Array[bool]) -> void:
	outcome.append(await presenter.wait_for_face_hits())

func _test_editor_integration() -> void:
	var editor := load("res://icons_tcg/scenes/card_editor.tscn").instantiate() as CardEditorController
	editor.panel_only = true
	add_child(editor)
	var source := _working_card()
	var path: String = "user://audit_workflow/editor_card.tres"
	ResourceSaver.save(source, path)
	source = load(path) as CardDefinition
	editor._load_core_card_for_editing(source)
	editor._loaded_core_path = path
	editor._loaded_core_id = source.id
	editor._name_input.text = "Edited Fixture"
	editor._dmg_spin.spin.value = 9
	editor._on_save_to_core_pressed()
	var reloaded := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as CardDefinition
	check("E09 real editor load/edit/save dispatch reaches workflow", reloaded.card_name == "Edited Fixture" and source.attack == 9 and reloaded.attack == 9 and reloaded.attack_ability.overheals and reloaded.art_focus.zoom == 1.5)
	editor.queue_free()
	await get_tree().process_frame
