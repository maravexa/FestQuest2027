extends Node
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const ShopTile = preload("res://mods/iconic_elements/scripts/shop_card.gd")
const PresentationModel = preload("res://icons_tcg/scripts/presentation/card_presentation_model.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error("Presentation model: " + message)

func _ready() -> void:
	run.call_deferred()

func run() -> void:
	var native := {"id": "pilot", "name": "Pilot", "kind": "creature", "element": 6,
		"cost": 3, "cost_element": 6, "attack": 4, "hp": 5,
		"description": "Own Attack — Gain 1 Fire.\nDeath — Deal 2 damage.",
		"skills": [{"event": "ownattack", "skills": [{"id": "gain", "args": [1, 6]}]},
			{"event": "death", "skills": [{"id": "damage", "args": [2]}]}]}
	var model: Variant = Adapter.presentation(native)
	check(model.stable_id == &"pilot" and model.title == "Pilot", "native identity is retained")
	check(model.costs.size() == 1 and int(model.costs[0].value) == 3, "resource cost is retained")
	check(model.ability_sections.size() == 1, "native ability section is available")
	var hidden: Variant = Adapter.presentation({"id": "secret", "name": "Secret", "hidden": true})
	check(hidden.hidden and hidden.stable_id == &"" and hidden.title.is_empty(), "identity is redacted")
	check(hidden.costs.is_empty() and hidden.ability_sections.is_empty(), "hidden details do not leak")
	var tile := ShopTile.new()
	tile.custom_minimum_size = Vector2(240, 340)
	add_child(tile)
	await get_tree().process_frame
	tile.setup(Adapter.make_instance(native), -1)
	check(tile.get_card_instance() != null, "fixture establishes legacy instance binding")
	tile.setup_presentation(model)
	var detail: Variant = tile.get_node("ScaledDetailCard")
	var title := detail._stats_area.get_node("ElementsTopBar/Row/Name") as Label
	check(tile.get_card_instance() == null, "presentation-bound tile has no gameplay instance")
	check(detail._current_card == null, "presentation-bound detail drops legacy gameplay reference")
	check(title.text == "Pilot", "mounted detail shows native title")
	check("Own Attack" in str(detail._rules_bbcode) and "Death" in str(detail._rules_bbcode),
		"mounted detail shows native multi-trigger text")
	tile.setup_presentation(hidden)
	check(title.text.is_empty() and str(detail._rules_bbcode).is_empty(), "hidden rebind clears visible text")
	tile.setup_presentation(model)
	check(title.text == "Pilot" and "Own Attack" in str(detail._rules_bbcode), "visible rebind restores text")
	tile.queue_free()
	var definition := CardDefinition.new()
	definition.id = &"core_pilot"
	definition.card_name = "Core Pilot"
	definition.hp = 7
	definition.attack = 4
	definition.attack_ability = CardAbility.new()
	definition.attack_ability.ability_name = "Strike"
	definition.attack_ability.description = "Deal damage."
	var core_model: Variant = PresentationModel.from_tcg(TCGCardInstance.create_from_definition(definition, true))
	check(core_model.stable_id == &"core_pilot" and core_model.stat_rows.size() == 4,
		"core adapter exposes identity and stats")
	check(core_model.ability_sections.size() == 1 and core_model.ability_sections[0].heading == "Strike",
		"core adapter exposes authored ability text")
	var picker := DeckPickerButton.new()
	picker.add_item("One")
	picker.set_item_metadata(0, {"group_label": "Fire"})
	check(picker.get_item_metadata(0, &"group_label") == "Fire", "picker metadata round trips")
	picker.free()
	var browser := CardBrowserController.new()
	browser.set_grouped(false)
	browser.set_sort("name")
	check(not browser.is_grouped(), "browser group state round trips")
	browser.free()
	print("Presentation model checks: %d failure(s)" % failures)
	get_tree().quit(1 if failures > 0 else 0)
