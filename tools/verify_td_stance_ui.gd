## Whole production battle contexts, bounded stance previews and simulated input.
extends Node
const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
var failures := 0

func check(label: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1

func _ready() -> void:
	if not Guard.require_isolated("TD stance UI"):
		get_tree().quit(2)
		return
	await get_tree().process_frame
	var destination := OS.get_environment("TD_STANCE_CAPTURE_DIR")
	if not destination.is_empty(): DirAccess.make_dir_recursive_absolute(destination)
	for dimensions: Vector2i in [Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(1024, 600), Vector2i(1024, 768)]:
		for id: StringName in [&"tf_beast_herder_arty", &"il_imperial_trebuchet", &"mg_fire_mage_mik", &"gg_chef_liz"]:
			await _context(dimensions, id, destination)
	await get_tree().process_frame
	await get_tree().process_frame
	print("TD STANCE UI: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)

func _context(dimensions: Vector2i, id: StringName, destination: String) -> void:
	var viewport := SubViewport.new()
	viewport.size = dimensions
	viewport.disable_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	var battle: TDBattleController = load("res://icons_td/scenes/td_battle.tscn").instantiate()
	viewport.add_child(battle)
	battle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var cards: Array[CardDefinition] = [CardDatabase.get_card(id)]
	for other: StringName in [&"tf_beast_herder_arty", &"il_imperial_trebuchet", &"mg_fire_mage_mik", &"gg_chef_liz", &"gg_special_royal_feast", &"mg_special_blizzard", &"il_special_arrow_volley", &"tf_special_overgrowth"]:
		if other != id: cards.append(CardDatabase.get_card(other))
	battle.setup(TDLevelLibrary.get_level(&"td_l1_harbor_approach"), cards)
	battle._field.set_process(false)
	await get_tree().process_frame
	await get_tree().process_frame
	if is_instance_valid(battle._pause_overlay):
		battle._pause_overlay._on_resume()
		await get_tree().process_frame
	battle._process(0.0)
	var field: TDField = battle._field
	var engine: TDEngine = battle._engine
	var cell := Vector2i(8, 3)
	field.set_selected_card(cards[0])
	field._handle_left_click(cell, engine.cell_to_world(cell))
	check("normal-cost production placement " + str(id), engine.towers.size() == 1 and engine.essence == 0)
	if engine.towers.is_empty(): viewport.free(); return
	var tower := engine.towers[0]
	field._hover_cell = cell
	field._controller_cursor = true
	field._special_cursor = tower.world_pos
	field.inspect_controller_cursor()
	await get_tree().process_frame
	await get_tree().process_frame
	var popup: TDPreviewPopup = field._preview._popup
	check("controller inspection selects and pins tower", field.get_selected_tower() == tower and popup.visible and popup.shown_ref == tower)
	await _resume_context(battle)
	var switch_button := battle._tower_actions.get_child(0) as Button
	switch_button.grab_focus()
	switch_button.pressed.emit()
	battle._process(0.0)
	field._refresh_preview()
	check("visible stance action switches and reports lock", tower.stance == Constants.Stance.DEFENSE and switch_button.disabled and switch_button.text.contains("2.0"))
	check("controller cannot bypass switch lock", not field.toggle_selected_tower_stance())
	var label := "%dx%d-%s" % [dimensions.x, dimensions.y, id]
	for enlarged: bool in [false, true]:
		if enlarged:
			# Stress the actual production layout with enlarged glyphs, without persisting a theme.
			for node: Node in popup.find_children("*", "Label", true, false):
				var text := node as Label
				text.add_theme_font_size_override("font_size", roundi(text.get_theme_font_size("font_size") * 1.25))
		await get_tree().process_frame
		await get_tree().process_frame
		field._preview._position(field, engine, tower)
		await get_tree().process_frame
		check("bounded inspector " + label, popup.size.x <= 361.0 and popup.position.x >= 0.0 and popup.position.y >= 0.0 and popup.position.x + popup.size.x <= field.size.x + 1.0 and popup.position.y + popup.size.y <= field.size.y + 1.0)
		var columns_fit := true
		for node: Node in popup.find_children("*", "Label", true, false):
			var text := node as Label
			var rect := text.get_global_rect()
			columns_fit = columns_fit and rect.position.x >= popup.global_position.x - 1.0 and rect.end.x <= popup.global_position.x + popup.size.x + 1.0
		check("text fits inspector width " + label + " enlarged=" + str(enlarged), columns_fit)
		check("readable stance headers and scrollable pinned details", popup._atk_heading.get_theme_font_size("font_size") >= 14 and popup._content_scroll.mouse_filter == Control.MOUSE_FILTER_STOP)
		if not destination.is_empty():
			await RenderingServer.frame_post_draw
			var screenshot := viewport.get_texture().get_image()
			check("capture " + label, screenshot.get_size() == dimensions and screenshot.save_png(destination.path_join(label + ("-large" if enlarged else "") + ".png")) == OK)
	# Exercise scroll-to-bottom without triggering a sale or stance change.
	popup._content_scroll.scroll_vertical = 10000
	await get_tree().process_frame
	check("scroll preserves selected tower and Essence", engine.towers.size() == 1 and engine.essence == 0)
	await _resume_context(battle)
	field.time_scale = 0.0
	var lock := tower.stance_switch_remaining
	check("pause blocks stance input", not field.toggle_selected_tower_stance() and tower.stance_switch_remaining == lock)
	field.time_scale = 1.0
	tower.tick_effects(2.0)
	check("switch is available after simulation lock expires", field.toggle_selected_tower_stance())
	field.cancel_selection()
	field._refresh_preview()
	check("cancel dismisses pinned inspection", field.get_selected_tower() == null and not popup.visible)
	viewport.free()
	await get_tree().process_frame

## A rendered fixture may share the desktop with other test windows. Resume through the real
## overlay after focus loss; controlled pause assertions below remain explicit.
func _resume_context(battle: TDBattleController) -> void:
	for attempt: int in 3:
		await get_tree().process_frame
		if is_instance_valid(battle._pause_overlay): battle._pause_overlay._on_resume()
		await get_tree().process_frame
		battle._process(0.0)
		if not battle._is_blocked(): return
	check("desktop context resumed for scripted input", false)
