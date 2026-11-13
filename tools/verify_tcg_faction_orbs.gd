extends Node

const OrbRenderer = preload("res://shared/ui/faction_orb_renderer.gd")
const ThemeData = preload("res://icons_tcg/scripts/faction_theme.gd")
const Editor = preload("res://icons_tcg/ui/faction_settings_editor.gd")
const Filter = preload("res://icons_tcg/ui/faction_filter_button.gd")
const STARTER := "res://icons_tcg/data/test/test_player_deck.tres"
var failures := 0
var checks := 0

func check(condition: bool, label: String) -> void:
	checks += 1
	print(("PASS " if condition else "FAIL ") + label)
	if not condition:
		failures += 1

func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		push_error("Faction checks require disposable storage")
		get_tree().quit(2)
		return
	# Exercise the same root-mount boundary as first-run profile previews.
	OrbRenderer.request_texture({"primary": "123456"}, false, null)
	OrbRenderer.request_texture({"primary": "abcdef"}, false, null)
	run.call_deferred()

func frames() -> void:
	for i in 8:
		await get_tree().process_frame

func run() -> void:
	check(get_tree().root.get_children().filter(func(child: Node) -> bool: return child.name == "FactionOrbCompositor").size() == 1,
		"requests during root mounting share one deferred compositor")
	ProfileMgr.create_profile("Faction A", STARTER)
	var scope_a: String = ProfileMgr.get_profile_dir()
	var id_a: String = str(ProfileMgr.get_profile_id())
	var doc := ThemeData.defaults()
	check(doc.factions.size() == Constants.GuildFaction.size(), "defaults cover every stable faction ID")
	for faction: int in Constants.GuildFaction.values():
		var texture := ThemeData.texture(faction)
		var image := texture.get_image()
		if "--capture" in OS.get_cmdline_user_args():
			image.save_png(ProfileMgr.get_profile_path("orb_%02d.png" % faction))
		check(image.get_pixel(0, 0).a == 0.0 and image.get_pixel(128, 128).a > 0.0,
			"faction %d has a transparent circular orb and visible center" % faction)
		check(ResourceLoader.exists(ThemeData.sigil_path(faction)), "faction %d resolves a CC0 PNG" % faction)
	var button := Filter.create(0)
	add_child(button)
	var panel := CardDetailCreaturePanel.new()
	panel.size = Vector2(360, 600)
	add_child(panel)
	var instance := TCGCardInstance.new()
	instance.definition = CardDefinition.new()
	instance.definition.faction = 0
	panel.update_card(instance, false)
	await frames()
	check(panel._guild_orb.get_parent().get_child(0) == panel._guild_orb
		and panel._guild_orb.get_parent().get_child(1) == panel._guild_label,
		"detail footer places orb directly left of faction text")
	var original: PackedByteArray = button._orb.texture.get_image().get_data()
	doc.factions["0"].primary = "123456"
	check(ThemeData.save_profile(doc, scope_a) == OK, "core theme saves in its owning profile")
	check(button._orb.texture.get_image().get_data() != original
		and panel._guild_orb.texture == button._orb.texture, "live filter and detail refresh to the same saved orb")
	check(ThemeData.load_profile(true).factions["0"].primary == "123456", "saved core theme reloads")
	doc.enabled = false
	check(ThemeData.save_profile(doc, scope_a) == OK and button._orb.texture.get_image().get_data() == original,
		"disabling overrides restores the initialized faction orb")
	doc.enabled = true
	ThemeData.save_profile(doc, scope_a)
	ProfileMgr.create_profile("Faction B", STARTER)
	check(button._orb.texture.get_image().get_data() == original, "profile switch restores second profile defaults")
	check(ThemeData.save_profile(doc, scope_a) == ERR_UNAUTHORIZED, "stale profile draft cannot save")
	check(not FileAccess.file_exists(ThemeData.path()), "rejected save does not create second-profile settings")
	ProfileMgr.switch_profile(id_a)
	check(button._orb.texture.get_image().get_data() != original, "returning to first profile restores its overrides")
	var invalid := doc.duplicate(true)
	invalid.factions["0"].gradient_stops = []
	check(ThemeData.save_profile(invalid, scope_a) == ERR_INVALID_DATA, "empty gradient is rejected without replacing saved settings")
	var entries := DevEditorRegistry.entries(DevCheats.Game.ICONS_MINIONS)
	check(entries.any(func(entry: Dictionary) -> bool: return entry.id == "tcg_faction_editor"),
		"core developer catalogue exposes faction editor")
	button.queue_free()
	panel.queue_free()
	await frames()
	get_viewport().content_scale_size = Vector2i(1024, 600)
	get_viewport().size = Vector2i(1024, 600)
	var entry: Dictionary = entries.filter(func(value: Dictionary) -> bool: return value.id == "tcg_faction_editor")[0]
	check(DevEditorRegistry.open(entry, self, self, DevCheats.Game.ICONS_MINIONS), "core developer action launches editor")
	var editor: Control = get_viewport().get_child(get_viewport().get_child_count() - 1)
	await frames()
	check(editor is Editor and editor._element_buttons.size() == 20, "core editor lists all twenty factions")
	var source := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	source.fill(Color.TRANSPARENT)
	source.fill_rect(Rect2i(8, 4, 16, 24), Color.WHITE)
	var source_path: String = ProfileMgr.get_profile_path("source.png")
	source.save_png(source_path)
	editor._import_sigil(source_path)
	var first_path: String = editor._current().sigil_path
	editor._save()
	var saved_bytes := FileAccess.get_file_as_bytes(first_path)
	source.fill(Color.BLACK)
	source.save_png(source_path)
	editor._import_sigil(source_path)
	check(editor._current().sigil_path != first_path and FileAccess.get_file_as_bytes(first_path) == saved_bytes,
		"unsaved replacement import preserves the saved sigil")
	editor._document = ThemeData.load_profile(true)
	editor._load_element(0)
	for dimensions: Vector2i in [Vector2i(1024, 600), Vector2i(600, 900)]:
		get_viewport().size = dimensions
		get_viewport().content_scale_size = dimensions
		await frames()
		editor._shell._compact_page = 2
		editor._shell._show_compact_page()
		await frames()
		check(editor._quick_grid.columns == (2 if editor._shell.detail_column.size.x < 330 else 3), "sigil choices adapt to the form width at %s" % dimensions)
		var preview_rect: Rect2 = editor._shell.inventory_column.get_global_rect()
		var form_rect: Rect2 = editor._shell.detail_column.get_global_rect()
		check(not editor._shell.inventory_column.is_visible_in_tree() or not preview_rect.intersects(form_rect), "editor preview and form stay separate at %s" % dimensions)
		check(Rect2(Vector2.ZERO, dimensions).encloses(form_rect), "editor form stays within viewport at %s" % dimensions)
		if "--capture" in OS.get_cmdline_user_args():
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(ProfileMgr.get_profile_path("editor_%dx%d.png" % [dimensions.x, dimensions.y]))
	editor.queue_free()
	await frames()
	print("TCG FACTION ORBS: %s (%d checks; %d failures)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	get_tree().quit(0 if failures == 0 else 1)
