extends Node
const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const ElementsPreview = preload("res://mods/iconic_elements/scripts/preview_controller.gd")
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
var checks := 0
var failures := 0
func check(ok: bool, message: String) -> void:
	checks += 1
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1
func frames(count := 12) -> void:
	for index in count: await get_tree().process_frame
func _ready() -> void:
	if not Guard.require_isolated("Card inspection"): get_tree().quit(2); return
	run.call_deferred()
func resize_to(extent: Vector2i) -> void:
	get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	get_window().content_scale_size = Vector2i.ZERO
	get_window().size = extent
	await frames()
func capture(name: String) -> void:
	if DisplayServer.get_name() == "headless": return
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="):
			var path := arg.trim_prefix("--capture-dir=")
			DirAccess.make_dir_recursive_absolute(path)
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(path.path_join(name + ".png"))
func geometry(preview: CardPreviewController, label: String) -> void:
	var screen := Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size)
	var outer := preview.get_preview_rect()
	check(screen.encloses(outer), label + " contained in viewport")
	check(preview._preview_panel.scale == Vector2.ONE, label + " preserves UI font scale")
	var card := preview._creature_panel.get_global_rect()
	print("GEOMETRY ", label, " outer=", outer, " card=", card, " minimum=", preview._creature_panel.get_combined_minimum_size())
	check(absf(card.size.x / card.size.y - 5.0 / 7.0) < 0.005, label + " 5:7 portrait")
	check(outer.grow(1).encloses(card), label + " portrait contained")
	var panels: Array[Control] = [preview._aura_panel_container, preview._gear_panel_container]
	for flank: Control in panels:
		if not flank.visible: continue
		var box := flank.get_global_rect()
		print("FLANK ",label," ",box," min=",flank.get_combined_minimum_size())
		check(outer.grow(1).encloses(box), label + " flank contained")
		check(not box.intersects(card), label + " flank separated from portrait")
	if panels[0].visible and panels[1].visible:
		check(not panels[0].get_global_rect().intersects(panels[1].get_global_rect()), label + " lists separated")
func run() -> void:
	ProfileMgr.create_profile("Card inspection", "res://icons_tcg/data/test/test_player_deck.tres")
	var catalog := Catalog.new(); catalog.rebuild(CardDatabase.get_all_cards())
	var devourer: Dictionary = catalog.cards.etg_v_2102.duplicate(true)
	check(Adapter.formatted_rules(devourer).contains("Siphon · Passive") and Adapter.formatted_rules(devourer).contains("Burrow") and not Adapter.formatted_rules(devourer).contains("· Active") and not Adapter.formatted_rules(devourer).contains("· Triggered"), "only passive descriptions receive a category label")
	var groups: Array = devourer.abilities
	check(groups.any(func(group: Dictionary) -> bool: return str(group.get("classification", "")) == "passive"), "catalog contains native passive authority")
	devourer.merge({"uid": 123, "attack": 4, "full_attack": 10, "base_attack": 10, "printed_attack": 4, "hp": 2, "max_hp": 8, "frozen": 2, "delayed": 1, "charges": 3, "gravity_pull": true, "status": {"frozen": 2, "delayed": 1, "charges": 3, "new_status": 7}}, true)
	var rows := Adapter.inspection_effects(devourer)
	check(rows.any(func(row: Dictionary) -> bool: return row.label == "ATK" and row.detail == "4"), "ATK has one current value")
	check(rows.any(func(row: Dictionary) -> bool: return row.label == "HP" and row.detail == "2"), "HP has one current value")
	check(rows.any(func(row: Dictionary) -> bool: return row.label == "Frozen" and row.get("turns") == 2), "Frozen has actual duration")
	check(rows.any(func(row: Dictionary) -> bool: return row.label.to_lower() == "new status" and row.detail == "7"), "unrecognized nonzero native status remains inspectable")
	check(rows.any(func(row: Dictionary) -> bool: return row.label == "Charges" and row.detail == "3"), "equipment counters remain inspectable")
	check(rows.any(func(row: Dictionary) -> bool: return row.label == "Max ATK" and row.detail == "10"), "Max ATK has a separate key")
	check(rows.any(func(row: Dictionary) -> bool: return row.label == "Max HP" and row.detail == "8"), "Max HP has a separate key")
	check(not str(rows).contains("printed") and not str(rows).contains("base 10"), "inspection omits printed attack diagnostics")
	var hidden: Variant = Adapter.presentation({"hidden": true, "abilities": groups, "status": {"frozen": 8}, "name": "Secret"})
	check(hidden.inspection_effects.is_empty() and hidden.payload == {"hidden": true}, "hidden presentation cannot retain inspection secrets")
	var old_rows := Adapter.inspection_effects({"kind": "creature", "attack": 0, "hp": 1})
	check(not str(old_rows).contains("full "), "older zero-eliding payload never guesses full ATK")
	var definition := CardDefinition.new(); definition.id = &"inspection_fixture"; definition.card_name = "Inspection creature"; definition.hp = 12; definition.attack = 8
	definition.passive_ability = CardAbility.new(); definition.passive_ability.ability_name = "Long passive title for wrapping"; definition.passive_ability.description = "A passive description that should remain readable. ".repeat(8)
	var card := TCGCardInstance.create_from_definition(definition, true)
	var gear_definition: CardDefinition
	for candidate: CardDefinition in CardDatabase.get_all_cards():
		if candidate.card_class == Constants.CardClass.GEAR and CardDatabase.get_active_card_texture(candidate.id) != null:
			gear_definition = candidate; break
	check(gear_definition != null, "authored equipped card illustration exists")
	card.equipped_amulet = TCGCardInstance.create_from_definition(gear_definition, true)
	card.equipped_armor = card.equipped_amulet; card.equipped_weapon = card.equipped_amulet
	card.equipped_shield_gear = card.equipped_amulet; card.equipped_consumable = card.equipped_amulet; card.consumable_turns_remaining = 2
	var tcg := CardPreviewController.new(); tcg.match_context = true; add_child(tcg)
	var elements := ElementsPreview.new(); elements.match_context = true; add_child(elements)
	await frames()
	var many: Array[Dictionary] = []
	for index in 26:
		many.append({"category": "STATUS", "label": "Status %d" % index, "detail": "+%d DMG" % index, "value":str(index), "turns": index + 1})
	for extent: Vector2i in [Vector2i(1280,720), Vector2i(1024,600), Vector2i(1024,768), Vector2i(1440,1080)]:
		await resize_to(extent)
		tcg.queue_preview(card, Vector2(extent) * 0.5, false, null, true, true)
		tcg._update_preview_size(); tcg._position_preview(Vector2(extent) * 0.5)
		await frames()
		geometry(tcg, "TCG %s" % extent)
		check(tcg._creature_panel._passive_ability_text.size.y >= 36.0, "passive rules retain readable space at %s" % extent)
		check(tcg._aura_rows[0]._name_label.get_theme_font_size("font_size") >= UITextStandard.size_for(UITextStandard.Role.CAPTION, tcg._aura_rows[0]), "status inspection respects text floor at %s" % extent)
		var wheel := InputEventMouseButton.new(); wheel.pressed = true; wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN; wheel.position = Vector2.ZERO
		tcg._input(wheel); await frames()
		check(tcg._aura_scroll.scroll_vertical == 0, "hover source does not scroll effects at %s" % extent)
		wheel.shift_pressed = true; tcg._input(wheel); await frames()
		check(tcg._gear_scroll.scroll_vertical == 0, "hover source does not scroll equipment at %s" % extent)
		tcg._aura_scroll.scroll_vertical = 0
		check(not tcg._aura_overflow_label.visible, "real TCG effects remain visible at %s" % extent)
		var row := tcg._aura_rows[0]
		check(row._name_label.autowrap_mode == TextServer.AUTOWRAP_WORD_SMART and row.get_global_rect().size.x <= tcg._aura_panel_container.size.x, "effect headline wraps within column at %s" % extent)
		var art := tcg._amulet_slot._art_rect
		check(tcg._amulet_slot._gear_name_label.get_global_rect().size.x <= tcg._gear_panel_container.size.x, "equipment name wraps within column at %s" % extent)
		check(art.visible and art.texture != null and art.stretch_mode == TextureRect.STRETCH_KEEP_ASPECT_CENTERED and art.size.y >= 24, "equipped illustration has usable contain fit at %s" % extent)
		check(not tcg._gear_scroll.get_v_scroll_bar().visible, "equipment inspection has no scrolling at %s" % extent)
		tcg.scroll_inspection(100.0, tcg._gear_panel_container.get_global_rect().get_center()); await frames()
		check(tcg._gear_scroll.scroll_vertical == 0, "equipment stays fixed at %s" % extent)
		tcg._gear_scroll.scroll_vertical = 0; await frames()
		await capture("tcg-%d" % extent.x); tcg.hide_preview()
		elements.show_presentation(Adapter.presentation(devourer), Vector2(extent) * 0.5); elements.populate_inspection_effects(many); elements._update_preview_size(); await frames()
		check(elements._aura_rows.filter(func(row: AuraSlotDisplay) -> bool: return row.visible).size() == 26, "all 26 dense native KV rows retained at %s" % extent)
		geometry(elements, "Elements %s" % extent)
		check(elements._aura_panel_container.visible and not elements._gear_panel_container.visible, "Elements shares status panel without inventing creature equipment at %s" % extent)
		check(elements._aura_rows[0].get_script() == tcg._aura_rows[0].get_script(), "both mods use the same effect renderer at %s" % extent)
		await capture("elements-%d" % extent.x); elements.hide_preview()
	elements.show_presentation(hidden, Vector2.ZERO)
	check(not elements.is_preview_visible(), "hidden rebind dismisses prior inspection")
	elements.show_elements_hover(devourer, Vector2(10,10)); elements.hide()
	check(not elements.is_preview_visible() and elements._pending_presentation == null, "hidden owner cancels hover and pending model")
	tcg.queue_free(); elements.queue_free(); await frames()
	print("CARD INSPECTION: %d checks; %d failures" % [checks, failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
