## Run: godot --headless tools/verify_editor_dropdown_layout.tscn
extends Node
var failures: int = 0

func _ready() -> void:
	_run.call_deferred()

func check(ok: bool, message: String) -> void:
	print("%s %s" % ["PASS" if ok else "FAIL", message])
	if not ok:
		failures += 1

func _run() -> void:
	var host := Control.new()
	host.size = Vector2(360, 850)
	add_child(host)
	var editor = load("res://icons_tcg/scenes/card_editor.tscn").instantiate()
	editor.panel_only = true
	host.add_child(editor)
	for width: float in [360.0, 720.0, 1200.0]:
		host.size.x = width
		for mode: int in [editor.EditMode.IDENTITY, editor.EditMode.ABILITY_ATK, editor.EditMode.PASSIVE]:
			editor._show_edit_mode(mode)
			for i: int in range(8):
				await get_tree().process_frame
			var heights: Dictionary = {}
			var fonts: Dictionary = {}
			var contained: bool = true
			var horizontal: bool = true
			for dropdown: ThemedDropdown in editor._form_dropdowns:
				if not dropdown.is_visible_in_tree():
					continue
				heights[roundi(dropdown.size.y)] = true
				if roundi(dropdown.size.y)!=62:print("FIELD HEIGHT ",dropdown.get_path()," height=",dropdown.size.y," minimum=",dropdown.get_combined_minimum_size()," row=",dropdown.get_parent().size)
				fonts[dropdown.get_theme_font_size("font_size")] = true
				var row: Node=dropdown.get_parent()
				while row != null and not row.get_script()==preload("res://shared/ui/editor_field_row.gd"):row=row.get_parent()
				if row != null:
					var label:Label=row.get_child(0)
					horizontal=horizontal and (row.vertical or label.get_global_rect().end.x <= row.get_child(1).get_global_rect().position.x+1)
				if dropdown.get_global_rect().end.x > editor._edit_host.get_global_rect().end.x + 1:
					print("OVERFLOW ",dropdown.get_path()," rect=",dropdown.get_global_rect()," host=",editor._edit_host.get_global_rect())
					var node:Node=dropdown
					while node!=editor._edit_host and node!=null:
						if node is Control:print("ANCESTOR ",node.get_class()," ",node.get_script()," min=",node.get_combined_minimum_size()," size=",node.size)
						node=node.get_parent()
				contained = contained and dropdown.get_global_rect().end.x <= editor._edit_host.get_global_rect().end.x + 1
			check(heights.size() == 1 and fonts.size() == 1, "uniform fields at width %d mode %d: heights %s fonts %s" % [width, mode, heights.keys(), fonts.keys()])
			check(contained and horizontal, "responsive labels and contained fields at width %d mode %d" % [width, mode])
		if "--capture" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless":
			editor._show_edit_mode(editor.EditMode.IDENTITY)
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("/tmp/fq-embedded-%d.png" % width)
	host.queue_free()
	await get_tree().process_frame
	DevTools.set_deck_editor_enabled(true)
	var builder = load("res://icons_tcg/scenes/deck_builder.tscn").instantiate()
	add_child(builder)
	builder._set_active_tab(builder.Tab.DECK_EDITOR)
	for i: int in range(6):
		await get_tree().process_frame
	var picker: DeckPickerButton = builder._deck_picker
	check(not picker._catalog_entries().is_empty(), "shipped deck selector has deck grid entries")
	check(picker.get_theme_font_size("font_size") >= 30, "deck header selector fills its taller row")
	picker._open_picker()
	await get_tree().process_frame
	var popup: SavedDeckPickerPopup = picker._layer.get_child(0)
	popup._grid._search.text = "Blood"
	popup._grid._search.text_changed.emit("Blood")
	await get_tree().process_frame
	check(not popup._grid._deck_tiles.is_empty(), "shared deck grid filters shipped deck names")
	if "--capture" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("/tmp/fq-deck-dropdown.png")
	builder.queue_free()
	await get_tree().process_frame
	print("Editor dropdown layout: %d failures" % failures)
	get_tree().quit(1 if failures else 0)
