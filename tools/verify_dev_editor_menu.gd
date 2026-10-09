## Focused contract check for the context-aware EDITORS page in the shared developer screen.
##
##     godot --headless tools/verify_dev_editor_menu.tscn
extends Node

var _failures: int = 0


func _check(label: String, condition: bool, detail: String = "") -> void:
	print(("  ok   " if condition else "  FAIL ") + label + ("" if detail.is_empty() else " — " + detail))
	if not condition:
		_failures += 1


func _ids(context: int) -> PackedStringArray:
	var out := PackedStringArray()
	for entry: Dictionary in DevEditorRegistry.entries(context):
		out.append(str(entry.get("id", "")))
	return out


func _ready() -> void:
	var console := DevConsoleController.new()
	console.game_context = DevCheats.Game.ICONS_TD
	add_child(console)
	await get_tree().process_frame
	_check("developer screen has EDITORS, DEV CONSOLE and LOG VIEWER pages", console._pages.size() == 3)
	_check("DEV CONSOLE remains the initial page", console._active_page == console.PAGE_CONSOLE)
	_check("EDITORS is immediately left of DEV CONSOLE", console.PAGE_EDITORS + 1 == console.PAGE_CONSOLE)
	_check("IconsTD editor list renders its map entry",
		console.find_child("EditorEntry_td_map_editor", true, false) != null)
	_check("IconsTD editor list renders shared card, particle and theme entries",
		console.find_child("EditorEntry_card_editor", true, false) != null
		and console.find_child("EditorEntry_particle_editor", true, false) != null
		and console.find_child("EditorEntry_theme_editor", true, false) != null)
	var requested: Array[Dictionary] = []
	console.editor_requested.connect(func(entry: Dictionary) -> void: requested.append(entry))
	(console.find_child("EditorEntry_td_map_editor", true, false) as Button).pressed.emit()
	_check("an editor row emits its own catalogue entry",
		requested.size() == 1 and requested[0].get("id", "") == "td_map_editor")
	var td_map_entry: Dictionary = DevEditorRegistry.entries(DevCheats.Game.ICONS_TD).filter(
		func(entry: Dictionary) -> bool: return entry.get("id", "") == "td_map_editor")[0]
	_check("the registry launches IconsTD's standalone Map Editor",
		DevEditorRegistry.open(td_map_entry, self, self, DevCheats.Game.ICONS_TD))
	await get_tree().process_frame
	var td_layer: Node = get_viewport().get_node_or_null("TDMapEditorLayer")
	_check("the Map Editor launch mounts its overlay", td_layer != null)
	if td_layer != null:
		td_layer.queue_free()

	var tcg := _ids(DevCheats.Game.ICONS_MINIONS)
	_check("Icons & Minions includes Card and Deck editors",
		tcg.has("card_editor") and tcg.has("deck_editor"), str(tcg))
	if TCGModContext.effective_game(DevCheats.Game.ICONS_MINIONS) == DevCheats.Game.ICONIC_ELEMENTS:
		_check("enabled Iconic Elements contributes its Faction Editor",
			tcg.has("elements_faction_editor"), str(tcg))
	var empire := _ids(DevCheats.Game.EMPIRE_ICON)
	_check("Empire Icon includes Faction and Research Tree editors",
		empire.has("ei_faction_editor") and empire.has("ei_research_editor"), str(empire))
	var arena := _ids(DevCheats.Game.ICON_ARENA)
	_check("Icon Arena includes its Map Editor", arena.has("ia_map_editor"), str(arena))
	var brawl := _ids(DevCheats.Game.ICON_BRAWL)
	_check("Icon Brawl includes its Stage Editor", brawl.has("ib_stage_editor"), str(brawl))
	for entries: PackedStringArray in [tcg, empire, arena, brawl]:
		_check("every context includes shared Particle and Theme editors",
			entries.has("particle_editor") and entries.has("theme_editor"), str(entries))
		if BuildProfile.has_mods_menu():
			_check("every native context includes the Modpack Editor",
				entries.has("modpack_editor"), str(entries))
	if BuildProfile.has_mods_menu():
		var modpack_entry: Dictionary = DevEditorRegistry.entries(DevCheats.Game.ICONS_TD).filter(
			func(entry: Dictionary) -> bool: return entry.get("id", "") == "modpack_editor")[0]
		_check("the registry opens the Modpack picker",
			DevEditorRegistry.open(modpack_entry, self, self, DevCheats.Game.ICONS_TD))
		await get_tree().process_frame
		var picker: Node = find_child("ModpackPicker", true, false)
		_check("the Modpack picker is mounted", picker != null)
		if picker != null:
			picker.queue_free()

	console.queue_free()
	print("RESULT: " + ("PASS" if _failures == 0 else "FAIL"))
	AudioMgr.request_quit(_failures)
