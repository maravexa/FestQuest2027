extends Node
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const ShopTile = preload("res://mods/iconic_elements/scripts/shop_card.gd")
const HandTile = preload("res://mods/iconic_elements/scripts/hand_card.gd")
const Preview = preload("res://mods/iconic_elements/scripts/preview_controller.gd")
const Support = preload("res://mods/iconic_elements/scripts/support_presenter.gd")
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
		"description": "Gain 1 Fire.\nDeal 2 damage.",
		"abilities": [{"event": "OwnAttack", "names": ["Generate"], "text": "Gain 1 Fire."},
			{"event": "Death", "names": ["Explosion"], "text": "Deal 2 damage."}],
		"skills": [{"event": "ownattack", "skills": [{"id": "gain", "args": [1, 6]}]},
			{"event": "death", "skills": [{"id": "damage", "args": [2]}]}]}
	var model: Variant = Adapter.presentation(native)
	check(model.stable_id == &"pilot" and model.title == "Pilot", "native identity is retained")
	check(model.costs.size() == 1 and int(model.costs[0].value) == 3, "resource cost is retained")
	check(model.ability_sections.size() == 1, "native ability section is available")
	check("[b]Generate[/b]\nGain 1 Fire." in Adapter.formatted_rules(native)
		and "[b]Explosion[/b]\nDeal 2 damage." in Adapter.formatted_rules(native)
		and "Own Attack" not in Adapter.formatted_rules(native),
		"native ability names lead prose without timing/category labels")
	check(Adapter.formatted_rules({"kind": "spell", "name": "Chaos Seed",
		"cost": 1, "cost_element": 1, "description": "A random effect is inflicted."})
		.begins_with("[b]%s : Chaos Seed[/b]\nA random effect is inflicted." % Adapter.cost_bbcode({"cost": 1, "cost_element": 1})),
		"spell rules put quanta cost and name before their prose")
	var activated := {"kind": "creature", "cast_cost": 3, "cast_element": 6,
		"description": "3:6 Destroy target permanent.",
		"abilities": [{"event": "Cast", "names": ["Destroy"]}]}
	check(Adapter.formatted_rules(activated).begins_with("[b]%s : Destroy[/b]\nDestroy target permanent."
		% Adapter.cost_bbcode(activated, true)) and "Cast" not in Adapter.formatted_rules(activated)
		and Adapter.formatted_rules(activated).count(Adapter.cost_bbcode(activated, true)) == 1,
		"activated rules use cost and spell name without a Cast label")
	check(Adapter.ability_classification({"event":"Cast"})=="active" and Adapter.ability_classification({"event":"OwnAttack"})=="triggered" and Adapter.ability_classification({"classification":"passive"})=="passive", "inspection classifications remain available independently of compact prose")
	check(Adapter.formatted_rules({"kind":"creature","description":"Keep this rule.","abilities":[{"event":"OwnAttack","classification":"passive","names":["Persist"]}]}).contains("[b]Persist · Passive[/b]"),"native passive remains explicitly labelled")
	check(Adapter.state_color("neuro") == Color("f2cc4d")
		and Adapter.state_color("adrenaline") == Color("62d26f"),
		"Neurotoxin is yellow and Adrenaline is green")
	var effects := Adapter.gained_pip_effects({"poison": 1}, {"poison": 3, "status": {"adrenaline": 1}})
	check(effects.size() == 2 and effects[0].particle == &"common_debuff_fall"
		and effects[0].color == Adapter.element_color(2)
		and effects[1].particle == &"common_buff_rise" and effects[1].color == Color("62d26f"),
		"new poison uses purple debuff feedback and Adrenaline uses green buff feedback")
	check(Adapter.gained_pip_effects({"poison": 3}, {"poison": 2}).is_empty(),
		"unchanged or reduced counters do not replay status feedback")
	check(not Adapter.status_lines({"charges": 3}).any(func(line: String) -> bool: return "Charges" in line),
		"charge diagnostics are absent from card details")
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
	check(detail.get_presentation() == model, "presentation-bound detail exposes its display model")
	check(title.text == "Pilot", "mounted detail shows native title")
	check("Generate" in str(detail._rules_bbcode) and "Explosion" in str(detail._rules_bbcode),
		"mounted detail shows native multi-trigger text")
	tile.setup_presentation(hidden)
	check(title.text.is_empty() and str(detail._rules_bbcode).is_empty(), "hidden rebind clears visible text")
	tile.setup_presentation(model)
	check(title.text == "Pilot" and "Generate" in str(detail._rules_bbcode), "visible rebind restores text")
	tile.queue_free()
	var hand := HandTile.new()
	hand.custom_minimum_size = Vector2(240, 340)
	add_child(hand)
	await get_tree().process_frame
	hand.setup_presentation(model, 2)
	check(hand.get_card_instance() == null and hand.get_presentation() == model,
		"presentation-bound hand tile retains no gameplay instance")
	check(hand._name_label.text == "Pilot" and not hand._trigger_summary.text.is_empty(),
		"mounted hand tile shows native identity and rules")
	hand.setup_presentation(hidden, 2)
	check(hand._name_label.text.is_empty() and hand._trigger_summary.text.is_empty()
		and hand._art_rect.texture == null, "hidden hand rebind clears prior identity, rules, and art")
	hand.setup_presentation(model, 2)
	check(hand._name_label.text == "Pilot", "visible hand rebind restores presentation")
	hand.release_art()
	check(hand.get_presentation() == null and hand.get_card_instance() == null,
		"parked hand tile clears presentation and gameplay references")
	hand.queue_free()
	var preview := Preview.new()
	add_child(preview)
	await get_tree().process_frame
	preview.show_presentation(model, Vector2(100, 100))
	check(preview.is_preview_visible() and preview._pending_card == null,
		"mounted preview shows without a synthetic gameplay instance")
	check(preview._creature_panel._current_card == null,
		"presentation preview detail retains no gameplay reference")
	check(preview._creature_panel.get_presentation() == model,
		"presentation preview exposes stable display identity without gameplay state")
	preview.hide_preview()
	check(not preview.is_preview_visible() and preview._pending_presentation == null,
		"hiding presentation preview clears pending display state")
	preview.queue_presentation(model, Vector2(100, 100))
	preview.queue_preview(null, Vector2.ZERO)
	check(preview._pending_presentation == null,
		"legacy preview binding clears an older pending presentation")
	preview.queue_free()
	var support := Support.new()
	var flash_host := Control.new()
	add_child(flash_host)
	add_child(support)
	support._opp_card_flash_slot = flash_host
	support.flash_presentation(hidden)
	check(flash_host.get_child_count() == 0, "hidden presentation creates no public play flash")
	support.flash_presentation(model)
	check(flash_host.get_child_count() == 1 and support._opponent_flash_stack.size() == 1,
		"public play flash mounts directly from presentation data")
	var flash_tile: Variant = flash_host.get_child(0).get_child(0)
	check(flash_tile.data.get("name", "") == "Pilot",
		"mounted public play flash carries the visible native identity")
	support.queue_free()
	flash_host.queue_free()
	await get_tree().process_frame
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
