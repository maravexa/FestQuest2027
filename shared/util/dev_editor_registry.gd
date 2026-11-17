class_name DevEditorRegistry
extends RefCounted
## Context-aware catalogue for the developer screen's EDITORS page.
##
## Entries are data first: the UI can rebuild the list without instantiating every editor, and an
## export that omitted an editor simply omits its row. Launching stays path-based so the shared
## ProfileBar / Dev Console path does not acquire compile-time dependencies on every mini-game.

const PARTICLE_EDITOR_PATH := "res://shared/ui/particle_editor/particle_editor.gd"
const THEME_EDITOR_PATH := "res://shared/ui/theme_editor/theme_editor.gd"
const OBJECT_EDITOR_PATH := "res://shared/ui/object_editor/object_editor.gd"
const MODPACK_EDITOR_PATH := "res://shared/ui/modpack_editor.gd"
const MODPACK_PICKER_PATH := "res://shared/ui/modpack_picker.gd"
const CORE_FACTION_EDITOR_PATH := "res://icons_tcg/ui/faction_settings_editor.gd"
const ELEMENTS_LAUNCHER_PATH := "res://mods/iconic_elements/scripts/dev_editor_launcher.gd"

## Returns the top-level authoring tools that are valid in `game_context`. Contextual inspectors
## that require a live match object (hands, creatures, equipment, etc.) deliberately stay where
## that object exists and are not advertised as standalone editors.
static func entries(game_context: int) -> Array[Dictionary]:
	var context: int = TCGModContext.effective_game(game_context)
	var out: Array[Dictionary] = []
	match context:
		DevCheats.Game.ICONS_MINIONS, DevCheats.Game.ICONIC_ELEMENTS:
			_add(out, "card_editor", "CARD EDITOR", "card", "res://icons_tcg/scenes/deck_builder.tscn")
			_add(out, "deck_editor", "DECK EDITOR", "deck", "res://icons_tcg/scenes/deck_builder.tscn")
			if context == DevCheats.Game.ICONIC_ELEMENTS:
				_add(out, "elements_faction_editor", "FACTION EDITOR", "elements_faction", ELEMENTS_LAUNCHER_PATH, "Iconic Elements")
			else:
				_add(out, "tcg_faction_editor", "FACTION EDITOR", "core_faction", CORE_FACTION_EDITOR_PATH)
		DevCheats.Game.ICONS_TD:
			_add(out, "td_map_editor", "MAP EDITOR", "script", "res://icons_td/scripts/ui/td_map_editor.gd")
			_add(out, "card_editor", "CARD EDITOR", "card", "res://icons_tcg/scenes/deck_builder.tscn")
		DevCheats.Game.EMPIRE_ICON:
			_add(out, "ei_faction_editor", "FACTION EDITOR", "script", "res://empire_icon/scripts/ui/ei_faction_editor.gd")
			_add(out, "ei_research_editor", "RESEARCH TREE EDITOR", "script", "res://empire_icon/scripts/ui/ei_research_tree_editor.gd")
			_add(out, "card_editor", "CARD EDITOR", "card", "res://icons_tcg/scenes/deck_builder.tscn")
		DevCheats.Game.ICON_ARENA:
			_add(out, "ia_map_editor", "MAP EDITOR", "script", "res://icon_arena/scripts/ui/ia_map_editor.gd")
			_add(out, "card_editor", "CARD EDITOR", "card", "res://icons_tcg/scenes/deck_builder.tscn")
		DevCheats.Game.ICON_BRAWL:
			_add(out, "ib_fighter_editor", "FIGHTER EDITOR", "script", "res://icon_brawl/scripts/ui/ib_fighter_editor.gd")
			_add(out, "ib_stage_editor", "STAGE EDITOR", "script", "res://icon_brawl/scripts/ui/ib_stage_editor.gd")
			_add(out, "card_editor", "CARD EDITOR", "card", "res://icons_tcg/scenes/deck_builder.tscn")

	# Automated fixtures need a source checkout and isolated desktop child processes.
	if OS.get_name() == "Linux" and not OS.has_feature("template") and FileAccess.file_exists(ProjectSettings.globalize_path("res://tools/ui_test_worker.py")):
		_add(out, "testing_editor", "TESTING EDITOR", "script", "res://shared/ui/testing_editor/testing_editor.gd")

	# The Mods screen's EDIT flow is shared by every native mini-game context.
	if BuildProfile.has_mods_menu() and ResourceLoader.exists(MODPACK_PICKER_PATH):
		_add(out, "modpack_editor", "MODPACK EDITOR", "modpack", MODPACK_EDITOR_PATH)
	# These are the shared Dev Settings editors already available from every mini-game pause menu.
	_add(out, "particle_editor", "PARTICLE EDITOR", "particle", PARTICLE_EDITOR_PATH)
	_add(out, "theme_editor", "THEME EDITOR", "theme", THEME_EDITOR_PATH)
	if BuildProfile.has_3d():
		_add(out, "object_editor", "3D OBJECT EDITOR", "object", OBJECT_EDITOR_PATH)
	return out


static func _add(out: Array[Dictionary], id: String, label: String, action: String,
		required_path: String, source: String = "FestQuest") -> void:
	if not ResourceLoader.exists(required_path):
		return
	out.append({
		"id": id,
		"label": label,
		"action": action,
		"path": required_path,
		"source": source,
	})


## Launches one catalogue entry above the Dev Console. `profile_bar` owns card-tooling navigation so
## roster/mod context is preserved; standalone overlays use `host` as their viewport anchor.
static func open(entry: Dictionary, host: Node, profile_bar: Node, game_context: int) -> bool:
	var action: String = str(entry.get("action", ""))
	match action:
		"card":
			profile_bar.call("open_editor", EditorNavBar.View.CARD_EDITOR)
			return true
		"deck":
			profile_bar.call("open_editor", EditorNavBar.View.DECK_EDITOR)
			return true
		"script":
			var script := load(str(entry.get("path", ""))) as GDScript
			if script != null:
				script.open_for(host)
				return true
		"particle":
			return _open_particle_editor(host, game_context)
		"modpack":
			_open_modpack_picker(host)
			return true
		"theme":
			ThemeEditor.open_for(_theme_context(game_context), host)
			return true
		"object":
			if BuildProfile.has_3d():
				var object_editor := load(OBJECT_EDITOR_PATH) as GDScript
				if object_editor != null:
					object_editor.open_for(host)
					return true
		"core_faction":
			var script := load(CORE_FACTION_EDITOR_PATH) as GDScript
			if script != null:
				var editor: Control = script.new()
				editor.z_index = 1100
				editor.closed.connect(editor.queue_free)
				editor.card_editor_requested.connect(func() -> void:
					editor.queue_free()
					profile_bar.call_deferred("open_editor", EditorNavBar.View.CARD_EDITOR))
				editor.particle_editor_requested.connect(func() -> void:
					editor.queue_free()
					_open_particle_editor.call_deferred(host, game_context))
				host.get_viewport().add_child(editor)
				return true
		"elements_faction":
			var launcher := load(ELEMENTS_LAUNCHER_PATH) as GDScript
			if launcher != null:
				launcher.open_faction_editor(host, profile_bar)
				return true
	return false


static func _open_modpack_picker(host: Node) -> void:
	var picker_script := load(MODPACK_PICKER_PATH) as GDScript
	if picker_script == null:
		return
	var picker: Control = picker_script.new()
	picker.name = "ModpackPicker"
	picker.z_index = 1100
	picker.setup("Edit Which Modpack?")
	picker.chosen.connect(func(mod_id: String, dir: String) -> void:
		picker.queue_free()
		var script := load(MODPACK_EDITOR_PATH) as GDScript
		if script == null:
			return
		var editor: Control = script.new()
		editor.z_index = 1100
		editor.setup(mod_id, dir, _mod_display_name(mod_id))
		editor.closed.connect(func() -> void: editor.queue_free())
		host.add_child(editor))
	picker.canceled.connect(func() -> void: picker.queue_free())
	host.add_child(picker)
	picker.popup()


static func _mod_display_name(mod_id: String) -> String:
	if mod_id == ModLoader.CUSTOM_MOD_ID:
		return "My Custom Content"
	for mod: Dictionary in ModLoader.get_loaded_mods():
		if str(mod.get("mod_id", "")) == mod_id:
			return str(mod.get("name", mod_id))
	return mod_id


static func _open_particle_editor(host: Node, game_context: int) -> bool:
	var context: int = TCGModContext.effective_game(game_context)
	if context == DevCheats.Game.ICONIC_ELEMENTS:
		var launcher := load(ELEMENTS_LAUNCHER_PATH) as GDScript
		if launcher != null:
			launcher.open_particle_editor(host)
			return true
		return false
	var editor := load(PARTICLE_EDITOR_PATH) as GDScript
	if editor == null:
		return false
	if context == DevCheats.Game.ICONS_TD:
		var cards: Array = CardDatabase.get_all_cards().filter(func(card: CardDefinition) -> bool:
			return card.card_class == Constants.CardClass.ICON)
		var preview_script := load("res://icons_td/scripts/ui/td_particle_tower_preview.gd") as GDScript
		var backdrop_factory := func(definition: CardDefinition) -> Control:
			return preview_script.new().setup(definition) if preview_script != null else Control.new()
		editor.open_for(host, &"icons_td", cards, Callable(), Callable(), backdrop_factory)
	elif context == DevCheats.Game.ICONS_MINIONS:
		editor.open_for(host, &"core", CardDatabase.get_all_cards())
	else:
		# Empire/Arena/Brawl pause menus already expose the core particle editor without a card
		# catalogue; keep the consolidated launcher identical to those original entry points.
		editor.open_for(host, &"core")
	return true


static func _theme_context(game_context: int) -> StringName:
	match TCGModContext.effective_game(game_context):
		DevCheats.Game.ICONS_TD: return &"td_menu"
		DevCheats.Game.EMPIRE_ICON: return &"empire_menu"
		DevCheats.Game.ICON_ARENA: return &"arena_menu"
		DevCheats.Game.ICON_BRAWL: return &"brawl_menu"
		_: return &"tcg_menu"
