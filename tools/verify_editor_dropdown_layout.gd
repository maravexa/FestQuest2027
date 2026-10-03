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
				fonts[dropdown.get_theme_font_size("font_size")] = true
				var row: BoxContainer = dropdown.get_parent() as BoxContainer
				var label: Label = row.get_child(0) as Label
				horizontal = horizontal and label.autowrap_mode == TextServer.AUTOWRAP_OFF and label.get_line_count() == 1
				contained = contained and dropdown.get_global_rect().end.x <= editor._edit_host.get_global_rect().end.x + 1
			check(heights.size() == 1 and fonts.size() == 1, "uniform fields at width %d mode %d: heights %s fonts %s" % [width, mode, heights.keys(), fonts.keys()])
			check(contained and horizontal, "horizontal labels and contained fields at width %d mode %d" % [width, mode])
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
