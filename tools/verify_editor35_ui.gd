extends "res://tools/verify_ui33.gd"
func run() -> void:
	ProfileMgr.create_profile("Editor35 disposable", "res://icons_tcg/data/test/test_player_deck.tres")
	var editor = load("res://icons_tcg/scenes/card_editor.tscn").instantiate(); add_child(editor); await frames(30)
	check(editor._workspace != null and editor._workspace.sections.item_count == 7 and editor._extra_fields.size() == 7, "TCG shared workspace fully initialized")
	var card := CardDefinition.new(); card.card_name = "Saved sentinel"; card.attack_ability = CardAbility.new()
	card.attack_ability.set_meta("editor_source_json", {"future_ability": "keep"}); card.attack_ability.sound_effect_id = &"future_custom_sound"; card.attack_ability.keyword = &"SWEEP"; card.attack_ability.overheals = true; card.attack_ability.damage_pattern = 2; card.attack_ability.sweep_distance = 6; card.attack_ability.sweep_decay = 2
	card.special_target_type = Constants.SpecialTarget.SINGLE_ENEMY; card.splash_radius = 3; card.splash_decay = 2
	editor._load_core_card_for_editing(card); await frames()
	check(editor._atk_data.overheals.button_pressed, "overheals loaded in real form")
	check(editor._atk_data.sweep_distance.value == 6 and editor._atk_data.sweep_decay.value == 2, "Sweep real form populated")
	check(editor._atk_data.footprint_rows.sweep_distance.visible and not editor._atk_data.footprint_rows.fan_width.visible, "type specific controls")
	editor._atk_data.damage_pattern.select(0); editor._atk_data.damage_pattern.item_selected.emit(0); await frames()
	check(editor._atk_data.footprint_rows.sweep_distance.visible, "Auto footprint exposes keyword-driven Sweep parameters")
	editor._atk_data.damage_pattern.select(3); editor._atk_data.damage_pattern.item_selected.emit(3); await frames()
	check(editor._preview_definition.attack_ability.sweep_distance == 6, "hidden Sweep value preserved")
	check(editor._preview_definition.attack_ability.sound_effect_id == &"future_custom_sound", "missing asset reference retained without fallback rewrite")
	check(CustomCardCodec.ability_to_json(editor._preview_definition.attack_ability).future_ability == "keep", "unknown ability data survives actual form edit")
	check(editor._atk_data.footprint_rows.fan_width.visible, "Fan control discoverable")
	editor._apply_all_fields()
	var json := CustomCardCodec.definition_to_json(editor._preview_definition, "sentinel")
	editor._load_card_for_editing(json); await frames()
	check(editor._preview_definition.attack_ability.overheals and editor._preview_definition.splash_radius == 3, "editor JSON reopen preserves authored fields")
	for extent in [Vector2i(360,800), Vector2i(800,360), Vector2i(1024,600), Vector2i(1440,900)]:
		get_window().size = extent; get_window().content_scale_size = extent; await frames(15)
		editor._workspace.section_selected.emit(editor.EditMode.ABILITY_ATK); await frames()
		check(editor._workspace.form.size.x > 150, "TCG usable form width")
		check(editor._workspace.form.get_global_rect().end.x <= extent.x + 1, "TCG form contained")
		check(editor._atk_data.ability_name_input.get_global_rect().end.x <= extent.x, "actual TCG input contained")
		check(editor._atk_data.element.size.y >= 48, "TCG touch field height")
		var target: Control = editor._card_preview._region_control(editor._card_preview._highlighted_region)
		if target != null and editor._card_preview.is_visible_in_tree():
			check(editor._card_preview._region_highlight.get_global_rect().is_equal_approx(target.get_global_rect()), "preview highlight follows settled target")
		await shot("editor35-tcg-%dx%d" % [extent.x,extent.y])
	get_window().size = Vector2i(360,800); get_window().content_scale_size = Vector2i(360,800); await frames(15)
	for mode in range(7):
		editor._workspace.section_selected.emit(mode); await frames(10)
		check(editor._edit_mode == mode, "section navigation " + str(mode))
		if mode == 1:
			check(editor._asset_browser_scroll.visible and not editor._asset_frame_scroll.visible, "narrow asset browser owns one scroll surface")
			editor._asset_frame_requested = true; editor._layout_asset_panes(); await frames()
			check(editor._box_2d.visible and not editor._box_3d.visible, "narrow framing shows selected asset only")
			editor._asset_frame_requested = false; editor._layout_asset_panes(); await frames()
		if mode in [0,1,2]: await shot("editor35-phone-section-" + str(mode))
	editor._remember_editor_snapshot()
	var saved_snapshot: String = editor._editor_saved_snapshot
	editor._name_input.text = "Unsaved sentinel"; editor._apply_all_fields()
	check(editor._editor_snapshot() != saved_snapshot, "dirty draft detected")
	editor._request_editor_close(); await frames()
	var confirm: StyledConfirmDialog
	for child in editor.get_children():
		if child is StyledConfirmDialog: confirm = child
	check(confirm != null, "dirty Back requires decision")
	if confirm != null: confirm.canceled.emit(); await frames()
	check(editor._preview_definition.card_name == "Unsaved sentinel", "cancel keeps draft")
	editor._workspace._preview_requested = true; editor._workspace.layout()
	check(editor._workspace.preview.visible, "shared preview control")
	editor._workspace._keyboard = 200; editor._workspace.layout()
	check(editor._workspace._root.offset_bottom == -200, "simulated keyboard clearance")
	editor._workspace._keyboard = 0; editor._workspace.layout()
	editor.queue_free(); await frames()
	var catalog := Catalog.new(); catalog.rebuild(CardDatabase.get_all_cards())
	var target := ""
	for id in catalog.cards:
		if catalog.cards[id].kind == "creature": target = id; break
	var elements = preload("res://mods/iconic_elements/scripts/card_settings_editor.gd").new(); elements.configure(catalog, target); add_child(elements); await frames(20)
	check(elements._shell.sections.item_count == 3 and elements._shell.get_script() == preload("res://shared/ui/editor_workspace.gd"), "Elements same workspace component")
	for extent in [Vector2i(360,800), Vector2i(800,360), Vector2i(1024,600), Vector2i(1440,900)]:
		get_window().size = extent; get_window().content_scale_size = extent; await frames(15)
		elements._show_section(1); await frames()
		check(elements._shell.form.size.x > 150, "Elements usable form width")
		check(elements._shell.form.get_global_rect().end.x <= extent.x + 1, "Elements form contained")
		await shot("editor35-elements-%dx%d" % [extent.x,extent.y])
	elements.queue_free(); await frames()
	get_window().size = Vector2i(360,800); get_window().content_scale_size = Vector2i(360,800)
	var filters := GridContainer.new(); filters.columns = 3; filters.size = Vector2(330,760); add_child(filters)
	var factory = preload("res://icons_tcg/ui/faction_filter_button.gd")
	for faction in Constants.GuildFaction.values():
		if not Constants.GUILD_DISPLAY_NAMES.has(faction): continue
		var button: Button = factory.create(faction); filters.add_child(button)
		check(button.custom_minimum_size.y == 2 * UITouch.button_height(30), "faction double height")
	check(factory.split_name("Trashfighters") == "Trash\nFighters" and factory.split_name("Scrap Haulers") == "Scrap\nHaulers", "requested faction splits")
	await frames(20)
	check(filters.columns == 2, "faction grid reduces columns for complete two-line labels")
	for button in filters.get_children():
		check(button._orb.size.x >= button.size.y - 10 and button._orb.get_global_rect().end.x <= button.get_global_rect().end.x, "full-height orb fits faction chip")
	await shot("editor35-factions")
	filters.queue_free(); await frames()
	print("EDITOR35 UI: %d checks; %d failures" % [checks,failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
