## Isolated layout and navigation regression coverage.
extends Node
var failures: int = 0
func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok:
		failures += 1
func frames(count: int = 12) -> void:
	for i: int in count:
		await get_tree().process_frame
func _ready() -> void:
	_run.call_deferred()
func capture(viewport: SubViewport, label: String) -> void:
	if "--capture" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		viewport.get_texture().get_image().save_png("/tmp/fq-layout-" + label + ".png")
func _run() -> void:
	if OS.get_environment("FQ_TEST_DATA") != "1" or not OS.get_environment("XDG_DATA_HOME").begins_with("/tmp/"):
		push_error("Use isolated /tmp XDG_DATA_HOME and FQ_TEST_DATA=1.")
		get_tree().quit(1)
		return
	ProfileMgr.create_profile("Layout probe", "res://shared/data/decks/s26_starter_decks/redfang_armada_starter.tres")
	var standard: DeckDefinition = load("res://shared/data/decks/exotic/mages_guild_elemental_storm.tres").duplicate(true)
	standard.deck_name = "Same Name"
	var xl: DeckDefinition = standard.duplicate(true)
	xl.card_ids.append_array(standard.card_ids)
	DeckMgr.save_deck(standard)
	DeckMgr.save_xl_deck(xl)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1920, 1080)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	var picker := SavedDeckPickerPopup.new()
	viewport.add_child(picker)
	picker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for dimensions: Vector2i in [Vector2i(1920,1080), Vector2i(1280,720), Vector2i(960,540)]:
		viewport.size = dimensions
		await frames(20)
		var grid: VBoxContainer = picker._grid
		check(viewport.get_visible_rect().encloses(picker._panel.get_global_rect()), "picker fits %s" % dimensions)
		check(grid._search.global_position.y > grid._scroll.global_position.y, "search is below deck grid")
		check(grid.footer.get_child(1).global_position.x > grid._search.global_position.x, "Close is bottom right")
		grid.set_filters_expanded(true)
		await frames()
		var widths: Array[float] = []
		for button: Button in grid._buttons:
			if int(button.get_meta("guild")) < 0:
				continue
			widths.append(button.size.x)
			var text_width: float = button.get_theme_font("font").get_string_size(button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, button.get_theme_font_size("font_size")).x
			check(text_width + 8 <= button.size.x, "full faction name fits: " + button.text)
			check(button.get_theme_font_size("font_size") == grid.FILTER_FONT_SIZE, "uniform faction text size")
			var fill: Color = button.get_theme_stylebox("normal").bg_color
			var ink: Color = button.get_theme_color("font_color")
			var light: float = maxf(fill.srgb_to_linear().get_luminance(), ink.srgb_to_linear().get_luminance())
			var dark: float = minf(fill.srgb_to_linear().get_luminance(), ink.srgb_to_linear().get_luminance())
			check((light + 0.05) / (dark + 0.05) >= 4.5, "faction text has readable contrast")
		check(widths.all(func(width: float) -> bool: return absf(width - widths[0]) <= 1), "all faction buttons have equal width")
		grid.set_filters_expanded(false)
		await frames()
		check(grid._scroll.size.y > grid.size.y * 0.55, "collapsed filters reserve most height for deck art")
		await capture(viewport, "picker-%d" % dimensions.x)
	var grid: VBoxContainer = picker._grid
	var saw_xl: bool = false
	var ordered: bool = true
	for tile: Button in grid._deck_tiles:
		var entry: Dictionary = tile.get_meta("entry")
		if entry["xl"]: saw_xl = true
		elif saw_xl: ordered = false
	check(saw_xl and ordered, "default order is Standard then XL")
	grid._set_size_filter(1)
	check(grid.filtered_entries().size() == 1 and grid.filtered_entries()[0]["deck"] == xl, "XL filter picks the XL record with a shared name")
	grid._set_size_filter(0)
	check(grid.filtered_entries().all(func(entry: Dictionary) -> bool: return not entry["xl"]), "Standard filter excludes XL")
	picker.queue_free()
	await frames()
	var audio := AudioSettingsPopup.new()
	viewport.add_child(audio)
	audio.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var heights: Array[float] = []
	for dimensions: Vector2i in [Vector2i(960,540), Vector2i(1280,720), Vector2i(1920,1080)]:
		viewport.size = dimensions
		await frames(25)
		var slider: HSlider = audio._panel._rows[&"master"]["slider"]
		heights.append(slider.size.y)
		check(audio.get_global_rect().encloses(audio._panel.get_global_rect()), "audio content fits %s" % dimensions)
		for channel: StringName in AudioMgr.CHANNELS:
			var other: HSlider = audio._panel._rows[channel]["slider"]
			check(absf(other.size.y - slider.size.y) <= 1, "audio rows share available height")
			check(other.get_theme_stylebox("slider").get_minimum_size().y >= 10, "audio track is visibly thick")
		await capture(viewport, "audio-%d" % dimensions.x)
	check(heights[2] > heights[0] * 1.4, "audio controls grow with available height")
	audio.queue_free()
	await frames()
	var screen := Control.new()
	viewport.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var row := HBoxContainer.new()
	row.size = Vector2(1500, 600)
	screen.add_child(row)
	var filters := VBoxContainer.new()
	filters.custom_minimum_size = Vector2(700, 400)
	row.add_child(filters)
	var wrap := CollapsiblePanel.wrap(filters, true)
	var content := PanelContainer.new()
	content.custom_minimum_size = Vector2(500, 400)
	row.add_child(content)
	var expander := DeckPanelExpander.wrap(content)
	await frames()
	check(wrap._toggle.z_index == 0 and expander._toggle.z_index == 0, "arrows stay in their screen draw order")
	expander.set_expanded(true)
	await frames()
	check(expander._floating.get_parent() == expander, "expanded panel belongs to its screen canvas")
	var next_menu := ColorRect.new()
	next_menu.color = Color.BLUE
	next_menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.add_child(next_menu)
	await frames()
	if "--capture" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		var rendered: Image = viewport.get_texture().get_image()
		var point: Vector2 = wrap._toggle.get_global_rect().get_center()
		check(rendered.get_pixelv(Vector2i(point)).b > 0.95, "later menu visually covers previous collapse arrow")
		point = expander._toggle.get_global_rect().get_center()
		check(rendered.get_pixelv(Vector2i(point)).b > 0.95, "later menu visually covers previous expansion arrow")
	next_menu.queue_free()
	screen.hide()
	await frames()
	check(not expander.is_expanded() and not wrap._toggle.is_visible_in_tree(), "hiding screen retires all arrow and floating-panel chrome")
	screen.show()
	await frames()
	check(content.get_parent() == expander and wrap._toggle.is_visible_in_tree(), "reopening restores docked content and valid arrows")
	var button := DeckPickerButton.new()
	screen.add_child(button)
	button.add_item("Deck")
	button.set_item_deck(0, standard)
	button._open_picker()
	screen.hide()
	await frames()
	check(button._layer == null, "hidden owner closes canvas-layer deck picker")
	screen.show()
	var sound := SoundButton.new()
	screen.add_child(sound)
	sound.open_popup()
	var mixer: AudioSettingsPopup = sound._popup
	sound.queue_free()
	await frames()
	check(not is_instance_valid(mixer), "root-parented audio popup cannot outlive its button")
	screen.queue_free()
	await frames()
	var session := MultiplayerSession.new()
	add_child(session)
	session.role = MultiplayerSession.Role.HOST
	session.set_local_deck(MultiplayerSession.deck_ids_of(xl), 0)
	var lobby := MultiplayerLobbyController.new()
	lobby.session = session
	viewport.add_child(lobby)
	check(lobby._session_deck() == xl, "lobby resolves selected XL deck even with duplicate Standard name")
	lobby._pick_deck(standard)
	check(session.local_deck_ids().size() == 40 and lobby._session_deck() == standard, "lobby switches back to Standard")
	lobby.queue_free()
	session.queue_free()
	var builder: DeckBuilderController = load("res://icons_tcg/scenes/deck_builder.tscn").instantiate()
	viewport.add_child(builder)
	await frames()
	var xl_index: int = -1
	for i: int in builder._saved_decks_dropdown._entries.size():
		if builder._saved_decks_dropdown._entries[i].get("deck") == xl:
			xl_index = i
	check(xl_index > 0, "Standard-mode deck picker includes saved XL decks")
	if xl_index > 0:
		builder._on_saved_deck_chosen(xl_index)
		check(builder._xl_mode and builder._deck_card_ids.size() == 80, "choosing XL adopts XL editing mode and correct same-name deck")
	builder.queue_free()
	await frames()
	viewport.queue_free()
	await frames()
	print("Layout/navigation verification: %d failures" % failures)
	get_tree().quit(0 if failures == 0 else 1)
