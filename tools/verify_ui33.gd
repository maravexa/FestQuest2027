extends Node
const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Service = preload("res://mods/iconic_elements/scripts/collection_service.gd")
const View = preload("res://mods/iconic_elements/scripts/collection_view.gd")
var checks := 0
var failures := 0
func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok: failures += 1; push_error(label)
func frames(n := 8) -> void:
	for i in n: await get_tree().process_frame
func buttons(node: Node) -> Array[Button]:
	var out: Array[Button] = []
	if node is Button: out.append(node)
	for child: Node in node.get_children(): out.append_array(buttons(child))
	return out
func shot(label: String) -> void:
	if DisplayServer.get_name() == "headless": return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OS.get_environment("PARITY_PCM_DIR").get_base_dir() + "/" + label + ".png")
func _ready() -> void:
	if not Guard.require_isolated("UI33"): AudioMgr.request_quit(2); return
	run.call_deferred()
func run() -> void:
	ProfileMgr.create_profile("UI33 disposable", "res://icons_tcg/data/test/test_player_deck.tres")
	var catalog := Catalog.new(); catalog.rebuild(CardDatabase.get_all_cards())
	var service := Service.new(); service.configure(catalog); service.choose_starter(6)
	var view := View.new(); view.configure(catalog, false); add_child(view); await frames(30)
	check(not view._shell.controls_button.visible, "Controls tab removed")
	check(not view._identity.is_visible_in_tree(), "mark removed from header")
	var header: Button = view._deck_browser._scroll_header
	check(header.get_theme_stylebox("normal") is StyleBoxTexture, "mark gradient fills header")
	for ratio in [0.1,0.5,0.9]:
		var input := InputEventMouseButton.new(); input.button_index = MOUSE_BUTTON_LEFT; input.pressed = true
		input.position = header.get_global_rect().position + header.size * Vector2(ratio,0.5); input.global_position = input.position
		get_viewport().push_input(input, true); input.pressed = false; get_viewport().push_input(input,true); await frames()
		check(is_instance_valid(view._config_popup), "whole header opens same config")
		if is_instance_valid(view._config_popup):
			var labels: Array[String] = []
			for button in buttons(view._config_popup): labels.append(button.text)
			for label in ["Save Deck", "Rename Deck", "Choose Saved Deck", "New Deck", "Clear All", "Add Selected Card", "Remove Selected Card", "Import Deck Code", "Copy Deck Code"]:
				check(labels.has(label), "config retains " + label)
			view._close_deck_config(); await frames()
	view._open_deck_config(); await frames()
	for button in buttons(view._config_popup):
		if button.text == Catalog.ELEMENTS[7]: button.pressed.emit(); break
	await frames()
	check(int(view.working_deck.mark) == 7, "config mark button changes actual deck")
	check(header.get_theme_stylebox("normal") is StyleBoxTexture, "mark refresh retains gradient")
	var portraits: Array[StringName] = view._identity.icon_choices()
	if not portraits.is_empty():
		var tile: Button = view._identity._portrait_tile(portraits[0]); view._config_popup.body.add_child(tile)
		tile.pressed.emit(); await frames()
		check(str(view.working_deck.portrait_card_id) == str(portraits[0]), "config picture routes to saved identity")
	view._close_deck_config(); await frames()
	view._open_deck_config(); await frames()
	for button in buttons(view._config_popup):
		if button.text == "Save Deck": button.pressed.emit(); break
	await frames()
	check(not is_instance_valid(view._config_popup), "config action closes modal before invoking control")
	check(view._controls.get_parent() == view._shell.controls_host, "controls survive popup close")
	for extent in [Vector2i(1024,600), Vector2i(600,900)]:
		get_window().size = extent; get_window().content_scale_size = extent; await frames(15)
		view._shell._compact_page = 2; view._shell._show_compact_page(); await frames(15)
		check(view._header_name.size.y >= 40, "deck title has visible text height")
		check(header.get_global_rect().encloses(view._header_name.get_global_rect()), "header name fits beside picture")
		check(view._header_picture.size.x <= header.size.x * 0.46, "portrait width reserves readable title")
		view._open_deck_config(); await frames()
		check(Rect2(Vector2.ZERO,Vector2(extent)).encloses(view._config_popup.panel.get_global_rect()), "config fits viewport")
		check(view._name_edit.get_global_rect().end.y < extent.y/2, "deck name entry top half")
		await shot("ui33-config-%dx%d" % [extent.x,extent.y])
		view._close_deck_config(); await frames()
		await shot("ui33-deck-%dx%d" % [extent.x,extent.y])
	view._bar._open_currency_tracker(); await frames()
	check(is_instance_valid(view._bar._currency_overlay), "profile currency shortcut opens tracker")
	if is_instance_valid(view._bar._currency_overlay):
		check(view._bar._currency_overlay._chart.axis_label == "TRANSACTION", "shortcut selects Currency")
		check(view._bar.handle_back(), "currency back handled")
		await frames(); check(is_instance_valid(view) and not is_instance_valid(view._bar._currency_overlay), "back returns to same deck")
	view.queue_free(); await frames()
	print("UI33: %d checks; %d failures" % [checks,failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
