extends Node
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Match = preload("res://mods/iconic_elements/scripts/match.gd")
const Menu = preload("res://mods/iconic_elements/scripts/menu.gd")
const Battle = preload("res://mods/iconic_elements/scripts/battle_view.gd")
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Bridge = preload("res://mods/iconic_elements/scripts/network_bridge.gd")
const Collection = preload("res://mods/iconic_elements/scripts/collection_service.gd")
const CollectionView = preload("res://mods/iconic_elements/scripts/collection_view.gd")
const FactionTheme = preload("res://mods/iconic_elements/scripts/faction_theme.gd")
const ParticleDefaults = preload("res://mods/iconic_elements/scripts/particle_defaults.gd")
const ParticleProfile = preload("res://shared/ui/particle_profile_button.gd")
const ParticleLibrary = preload("res://shared/util/particle_preset_library.gd")
const ProfileGuard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
var failures := 0
var checks := 0
var capture_dir := ""

func _ready() -> void:
	if not ProfileGuard.require_isolated("Elements editing"):
		AudioMgr.request_quit(2)
		return
	run.call_deferred()

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error("Elements editing: " + message)

func repeated(id: String) -> Array:
	var result: Array = []
	result.resize(30)
	result.fill(id)
	return result

func frames() -> void:
	for index in 4:
		await get_tree().process_frame

func capture(name: String) -> void:
	if capture_dir.is_empty() or DisplayServer.get_name() == "headless":
		return
	await frames()
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(capture_dir.path_join(name + ".png"))

func no_native_windows(node: Node) -> bool:
	for child: Node in node.get_children():
		if child is Window and child.visible:
			return false
		if not no_native_windows(child):
			return false
	return true

func run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--ie-capture="):
			capture_dir = arg.trim_prefix("--ie-capture=")
	ProfileMgr.create_profile("Mod Card Editor", "res://icons_tcg/data/test/test_player_deck.tres")
	var catalog := Catalog.new()
	check(catalog.load_customizations(), "new profile starts without customizations")
	catalog.rebuild(CardDatabase.get_all_cards())
	var original: Dictionary = catalog.original_definitions().etg_v_1603.duplicate(true)
	var changes := {"attack": 9, "hp": 14, "cost": 0, "cast_cost": 0,
		"tracer_particle_id": "iconic_elements_spark_bolt",
		"impact_particle_id": "iconic_elements_spark_scatter",
		"sound_effect_id": "attack_magic",
		"art_focus": {"focal_point": [0.7, 0.35], "zoom": 1.6}}
	var bundled_art: String = catalog.cards.etg_v_1603.bundled_art_path
	check(catalog.save_card("etg_v_1603", changes) == OK, "save mod stats")
	check(catalog.cards.etg_v_1603.attack == 9 and catalog.cards.etg_v_1603.hp == 14 and catalog.cards.etg_v_1603.bundled_art_path == bundled_art, "library sees edited values and retains bundled artwork")
	check(catalog.original_definitions().etg_v_1603 == original, "import is immutable")
	var restored := Catalog.new()
	check(restored.load_customizations(), "reload saved profile edits")
	restored.rebuild(CardDatabase.get_all_cards())
	check(restored.cards.etg_v_1603 == catalog.cards.etg_v_1603, "reload preserves values, art and native text")
	check(restored.cards.etg_v_1603.tracer_particle_id == "iconic_elements_spark_bolt"
		and restored.cards.etg_v_1603.impact_particle_id == "iconic_elements_spark_scatter"
		and restored.cards.etg_v_1603.sound_effect_id == "attack_magic",
		"reload preserves independent tracer, impact and hit-sound choices")
	var focused_definition: CardDefinition = Adapter.make_instance(restored.cards.etg_v_1603).definition
	check(focused_definition.art_focus != null
		and focused_definition.art_focus.focal_point == Vector2(0.7, 0.35)
		and is_equal_approx(focused_definition.art_focus.zoom, 1.6),
		"saved mod focal point reaches shared square/reward crop metadata")
	var collection := Collection.new()
	collection.configure(restored)
	check(collection.choose_starter(6) == OK, "editing fixture confirms one Original starter")
	await verify_readable_previews(restored)
	var engine := Match.new()
	check(engine.start(restored.cards, [repeated("etg_v_1603"), repeated("etg_v_1700")], [6, 7], 9, 0), "edited deck starts in native engine")
	check(engine.hand_card(0, 0).attack == 9 and engine.hand_card(0, 0).hp == 14 and engine.hand_card(0, 0).can_play, "native opening uses saved stats and zero cost")
	check(engine.play(0, 0), "edited creature plays")
	check(engine.players[0].creatures[0].attack == 9 and engine.players[0].creatures[0].hp == 14, "field uses actual edited gameplay values")
	engine.end_turn(0)
	engine.end_turn(1, 0)
	var battle := Battle.new()
	battle.configure(restored, engine, 0)
	add_child(battle)
	await battle.wait_for_presentations()
	await frames()
	battle._show_ability_tracer({"type": "ability_target", "source_card_id": "etg_v_1603",
		"source_side": 0, "source_uid": engine.players[0].creatures[0].uid,
		"element": 6, "damage": 3, "source_position": Vector2(200, 200),
		"target_position": Vector2(500, 200)})
	check(not battle._ability_tracers._arrows.is_empty()
		and battle._ability_tracers._arrows.back().custom_tracer
		and battle._ability_tracers._arrows.back().custom_impact,
		"battle presentation uses the card's authored tracer and impact presets")
	battle._ability_tracers.clear_all()
	var uid: int = engine.players[0].creatures[0].uid
	check(battle._unit_controls[uid].ability_ready and battle._unit_controls[uid].get_theme_stylebox("normal").border_color == Adapter.PLAYABLE_GOLD, "unused available creature activation has gold border")
	check(engine.activate(0, uid), "native activation consumes available ability")
	battle.refresh()
	check(not battle._unit_controls[uid].ability_ready and battle._unit_controls[uid].get_theme_stylebox("normal").border_color != Adapter.PLAYABLE_GOLD, "used activation loses gold border")
	battle.queue_free()
	await frames()
	var bridge := Bridge.new()
	bridge._build_allowed_ids()
	check(bridge.valid_definitions(restored.cards), "LAN accepts explicit validated host overrides")
	var forged: Dictionary = restored.cards.duplicate(true)
	forged.etg_v_1603.attack = 98
	check(not bridge.valid_definitions(forged), "undeclared altered stat is rejected")
	forged = restored.cards.duplicate(true)
	forged.etg_v_1603.mod_override.hp = 500
	check(not bridge.valid_definitions(forged), "out-of-range host stat is rejected")
	forged = restored.cards.duplicate(true)
	forged.etg_v_1603.skills = []
	check(not bridge.valid_definitions(forged), "fixed native skills cannot be altered")
	bridge.free()
	var before := FileAccess.get_file_as_string(catalog.customization_path())
	check(catalog.save_card("etg_v_1603", {"cost": 0.5}) != OK and catalog.save_card("etg_v_1603", {"art_source_id": "mg_fire_mage_mik"}) != OK and catalog.save_card("etg_v_1603", {"art_file": "custom.png"}) != OK, "fractional costs and non-bundled artwork edits are rejected")
	check(FileAccess.get_file_as_string(catalog.customization_path()) == before, "invalid edits preserve saved file")
	var menu := Menu.new()
	add_child(menu)
	while not bool(menu.get_meta("menu_ready",true)):await get_tree().process_frame
	await frames()
	await capture("menu")
	menu._choose_deck()
	await frames()
	var picker: SavedDeckPickerPopup
	for child: Node in menu.get_children():
		if child is SavedDeckPickerPopup:
			picker = child
	check(picker != null and picker._grid._entries.size() == 1, "unified deck picker lists only the profile's earned Elements deck")
	await capture("deck-picker")
	check(no_native_windows(menu), "deck grid uses no native window")
	picker.entry_picked.emit(picker._grid._entries[0])
	await frames()
	check(menu.selected_deck_id == "ie_player_starter_6", "shared grid keeps the chosen profile loadout")
	menu._show_help()
	await frames()
	await capture("help")
	check(no_native_windows(menu), "help uses unified in-game popup")
	for child: Node in menu.get_children():
		if child is StyledConfirmDialog:
			child._on_confirm()
	await frames()
	menu._open_editor()
	var library: Control = menu._overlay
	while not bool(library.get_meta("menu_ready",true)):await get_tree().process_frame
	library._select_card("etg_v_1603")
	await capture("library")
	library._edit_button.pressed.emit()
	await frames()
	var editor: Control = library._mod_editor
	check(editor is PanelContainer and editor._shell != null and editor._fields.has("attack")
		and editor._fields.has("tracer_particle_id") and editor._fields.has("impact_particle_id")
		and editor._fields.has("sound_effect_id"),
		"library gear opens a card editor with independent tracer, impact and sound pickers")
	var close_buttons := editor.find_children("*", "Button", true, false).filter(
		func(button: Button) -> bool: return button.text == "CLOSE")
	var editor_title: Label = editor._shell.form.get_child(0)
	check(close_buttons.is_empty() and not editor_title.text.is_empty() and editor._shell.sections.item_count == 3,
		"card editor exposes named sections and shared Save/Back navigation")
	check(editor._shell.preview.is_ancestor_of(editor._preview) and editor._shell.form.size.x > 150,
		"card editor uses shared responsive form and preview panes")
	check(editor._fields.tracer_particle_id is ParticleProfile
		and editor._fields.impact_particle_id is ParticleProfile,
		"particle choices use square live profiles instead of dropdowns")
	check(ParticleDefaults.tracer_for(6) == &"iconic_elements_flame_beam"
		and ParticleDefaults.tracer_for(7) == &"iconic_elements_frost_beam"
		and range(13).all(func(element: int) -> bool:
			return ParticleLibrary.load_by_id(ParticleDefaults.tracer_for(element), &"iconic_elements") != null),
		"automatic tracers resolve every quanta faction to a loadable matching beam")
	editor._open_particle_picker("tracer_particle_id", "Classic tracer (default)")
	await frames()
	var live_tiles: Array[Node] = editor._particle_popup.find_children("*", "ParticleProfileButton", true, false)
	check(live_tiles.size() > 13 and live_tiles.any(func(tile: Node) -> bool:
		return tile.preset != null and (tile._particles != null or tile._companion != null)),
		"particle picker opens a grid of live animated preset profiles")
	editor._particle_popup.queue_free()
	editor._particle_popup = null
	await frames()
	var attack_cell:Control=(editor._fields.attack as SpinBox).get_parent()
	var value:Label=attack_cell.get_child(1).get_child(1)
	var caption:Label=attack_cell.get_child(2)
	check(value.get_theme_font_size("font_size") >= 30 and caption.get_theme_font_size("font_size") >= 22,
		"card editor stat arrows expose bright large values and readable captions")
	editor._fields.attack.value = 11
	editor._open_crop_editor()
	await frames()
	check(is_instance_valid(editor._crop_popup) and editor._crop_overlay is FocusFramingOverlay,
		"mod card editor exposes the shared draggable crop-focus control")
	editor._crop_focus.focal_point = Vector2(0.25, 0.6)
	editor._crop_focus.zoom = 2.0
	editor._apply_crop()
	await capture("card-editor")
	check(not is_instance_valid(editor._art_picker), "stat editor opens without an artwork picker")
	editor._save()
	var editor_focus := Adapter.card_focus(menu.catalog.cards.etg_v_1603)
	check(menu.catalog.cards.etg_v_1603.attack == 11 and menu.catalog.cards.etg_v_1603.bundled_art_path == bundled_art
		and editor_focus != null and editor_focus.focal_point.is_equal_approx(Vector2(0.25, 0.6))
		and is_equal_approx(editor_focus.zoom, 2.0),
		"editor saves stats and crop focus while retaining the bundled illustration")
	editor.faction_editor_requested.emit()
	await frames()
	var faction: Control = library._mod_editor
	check(faction != null and faction._shell != null and faction._element_buttons.size() == 12,
		"Faction Editor swaps into the same inherited shop layout with all twelve elements")
	check(faction._gradient_checks.primary.button_pressed and faction._gradient_checks.alt.button_pressed
		and not faction._gradient_checks.highlight.button_pressed and not faction._gradient_checks.lowlight.button_pressed,
		"new faction gradients include only Primary and Alt by default")
	check((faction._quick_buttons.black as Button).get_theme_stylebox("normal").border_color == Color.WHITE,
		"black sigil quick-pick keeps a visible white keyline on the black editor")
	faction._document.enabled = true
	faction._document.elements["6"].enabled = true
	faction._document.elements["6"].gradient = "radial"
	faction._load_element(6)
	faction._toggle_gradient_color(true, "highlight")
	await capture("faction-editor")
	var sigil_source := ProfileMgr.get_profile_path("faction-sigil.png")
	var sigil_image := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	sigil_image.fill(Color.TRANSPARENT)
	sigil_image.fill_rect(Rect2i(16, 4, 32, 56), Color(1, 1, 1, 0.8))
	check(sigil_image.save_png(sigil_source) == OK, "faction fixture writes a PNG sigil")
	faction._import_sigil(sigil_source)
	faction._choose_quick_color("black")
	faction._orb_scale.value = 0.6
	faction._mark_scale.value = 1.1
	faction._save()
	var theme_document := FactionTheme.load_profile(true)
	var default_pip := load(Adapter.pip_path(6)) as Texture2D
	check(theme_document.enabled and theme_document.elements["6"].enabled
		and theme_document.elements["6"].gradient == "radial"
		and theme_document.elements["6"].gradient_stops == ["primary", "alt", "highlight"]
		and theme_document.elements["6"].sigil_color == "black",
		"faction colors, selected gradient stops, enable switches and sigil choice persist per profile")
	check(Adapter.pip_texture(6) != default_pip and Adapter.mark_art(6).get_size() == Vector2(256, 256),
		"enabled theme supplies separate circle-orb and rectangular Mark textures")
	faction.card_editor_requested.emit()
	await frames()
	editor = library._mod_editor
	editor._reset()
	check(menu.catalog.cards.etg_v_1603.attack == original.attack and not menu.catalog.customizations.has("etg_v_1603"), "reset restores source stats and automatic art")
	editor.closed.emit()
	menu.queue_free()
	await frames()
	var path := catalog.customization_path()
	ProfileMgr.create_profile("Other Elementalist", "res://icons_tcg/data/test/test_player_deck.tres")
	check(catalog.save_card("etg_v_1603", changes) == ERR_UNAUTHORIZED, "stale editor cannot write across profile switches")
	var other := Catalog.new()
	check(other.load_customizations() and other.customizations.is_empty() and other.customization_path() != path, "profiles keep separate mod edits")
	var concurrent := Catalog.new()
	check(concurrent.load_customizations(), "second editor opens same profile before any save")
	check(other.save_card("etg_v_1603", {"attack": 8}) == OK, "first editor saves its card")
	check(concurrent.save_card("etg_v_1115", {"attack": 3}) == OK, "stale second editor saves a different card")
	var merged := Catalog.new()
	check(merged.load_customizations() and merged.customizations.etg_v_1603.attack == 8 and merged.customizations.etg_v_1115.attack == 3, "independent card edits survive interleaved editor saves")
	check(other.save_card("etg_v_1603", {}) == OK and other.customizations.has("etg_v_1115"), "reset one card preserves a newer edit to another card")
	var malformed := FileAccess.open(other.customization_path(), FileAccess.WRITE)
	malformed.store_string("malformed fixture")
	malformed.close()
	check(concurrent.save_card("etg_v_1115", {"attack": 4}) == ERR_FILE_CORRUPT, "editor rejects a file corrupted after it opened")
	check(FileAccess.get_file_as_string(other.customization_path()) == "malformed fixture", "late malformed file is preserved byte for byte")
	print("ICONIC ELEMENTS EDITING: %s (%d checks; %d failures)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)

func verify_readable_previews(catalog) -> void:
	var shop := CollectionView.new()
	shop.configure(catalog, true)
	add_child(shop)
	while not bool(shop.get_meta("menu_ready",true)):await get_tree().process_frame
	shop._select_card("etg_v_1603")
	await frames()
	var panel = shop._detail
	var card: Dictionary = catalog.cards.etg_v_1603
	var artwork := load(str(card.bundled_art_path)) as Texture2D
	check(artwork != null and Adapter.card_art(card) == artwork, "board uses the card's bundled illustration")
	check(Adapter.detail_art(card) == artwork and panel._art_rect.texture == artwork, "Shop detail uses the same bundled source illustration")
	panel.scale_to_height(420)
	check(panel._atk_ability_text.get_theme_font_size("normal_font_size") == 28 and panel._card_name_label.get_theme_font_size("font_size") == 32, "rules sit one step below the card-name baseline")
	check(panel._atk_ability_text.scroll_active and panel._atk_ability_text.mouse_filter == Control.MOUSE_FILTER_STOP, "rules accept in-panel scrolling")
	panel.scale_to_height(panel.size.y)
	await frames()
	var header: Control = panel._stats_area.get_node("ElementsTopBar")
	var value: RichTextLabel = header.get_node("Row/Cost")
	check(header.visible and header.get_node("Row/Name").text == card.name and value.visible and not value.text.is_empty(), "Elements header shows the edited card's name and always shows its quanta orb")
	var priced: Dictionary = catalog.cards.etg_v_1605
	panel.update_card(Adapter.make_instance(priced))
	check("34x34" in (header.get_node("Row/Cost") as RichTextLabel).text
		and panel._footer_panel.get_node_or_null("ElementsFooter/ElementPip") == null
		and panel._art_stats.get_parent() == panel._art_rect
		and panel._art_stats.text == Adapter.stats_bbcode(priced),
		"detail header has a quanta orb and stats float over the art without a footer orb")
	panel.update_card(Adapter.make_instance(card))
	var compact_card := card.duplicate(true)
	compact_card.name = "A Properly Readable Long Card Name"
	compact_card.cost = 0
	panel.size = Vector2(160, 224)
	panel.update_card(Adapter.make_instance(compact_card))
	await frames()
	panel._scale_fonts(224)
	check(value.visible and value.text.begins_with("[img=34x34]") and not value.get_parsed_text().contains("0") and value.custom_minimum_size.x == 38, "zero-cost detail cards show only the orb in a narrow header field")
	var compact_name := header.get_node("Row/Name") as Label
	check(compact_name.get_theme_font_size("font_size") <= 21, "miniature shop detail cards use a smaller header type size")
	panel.update_card(Adapter.make_instance(card))
	check(not panel._shd_stat.visible and not panel._spd_stat.visible and panel._atk_ability_text.horizontal_alignment == HORIZONTAL_ALIGNMENT_LEFT, "Elements rules replace obsolete shared stat captions and align left")
	await capture("shop-detail")
	# Exercise genuine overflow and a native quanta token without changing saved rules.
	var long_card := card.duplicate(true)
	long_card.description = "Pay 2:6 to use this ability.\n".repeat(30)
	panel.update_card(Adapter.make_instance(long_card))
	await frames()
	var font_before: int = panel._atk_ability_text.get_theme_font_size("normal_font_size")
	check(panel._atk_ability_text.get_content_height() > panel._atk_ability_text.size.y and font_before >= 24, "long rules overflow at readable size instead of shrinking")
	panel.scroll_rules(1)
	check(panel._atk_ability_text.get_v_scroll_bar().value > 0, "scroll exposes overflowing rules")
	check("[img=%dx%d]" % [font_before - 2, font_before - 2] in panel._atk_ability_text.text, "rules pips scale with doubled text")
	# Open through the real inspection action before exercising the long-rules fixture.
	shop._inventory_browser.card_right_clicked.emit(shop._definition("etg_v_1603"))
	shop._preview.show_card_floating(Adapter.make_instance(long_card), Vector2(200, 200))
	await frames()
	var floating = shop._preview._creature_panel
	check(floating._art_rect.texture == artwork and floating._atk_ability_text.get_theme_font_size("normal_font_size") * floating.inspection_render_scale >= UITextStandard.size_for(UITextStandard.Role.CAPTION, floating), "floating preview uses bundled art and readable rules")
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	wheel.position = shop._preview.get_preview_rect().get_center()
	shop._preview._input(wheel)
	check(floating._atk_ability_text.get_v_scroll_bar().value > 0, "click-open preview wheel scrolls its rules")
	var scrolled: float = floating._atk_ability_text.get_v_scroll_bar().value
	wheel.position = Vector2(-10, -10)
	shop._preview._input(wheel)
	check(floating._atk_ability_text.get_v_scroll_bar().value == scrolled, "click-open preview leaves browser scrolling outside its bounds")
	shop._preview.queue_preview(Adapter.make_instance(long_card), Vector2(200, 200), true, null, true, true)
	await frames()
	check(floating._atk_ability_text.mouse_filter == Control.MOUSE_FILTER_IGNORE, "automatic preview preserves source hover even when clamped under cursor")
	shop._preview._input(wheel)
	check(floating._atk_ability_text.get_v_scroll_bar().value > 0, "hover preview can scroll while the pointer stays over its source card")
	shop._preview.show_card_floating(Adapter.make_instance(card), Vector2(200, 200))
	await frames()
	check(floating._atk_ability_text.get_v_scroll_bar().value == 0, "changing card resets scroll for its new rules")
	panel.update_card(Adapter.make_instance(card))
	await capture("shop-floating-preview")
	var tooltip := Adapter.card_tooltip(card)
	var tooltip_label := tooltip.get_child(0) as RichTextLabel
	check(tooltip_label.get_theme_font_size("normal_font_size") == 32 and "28x28" in tooltip_label.text, "field tooltips double text and cost pip sizes together")
	tooltip.free()
	shop.queue_free()
	await frames()
