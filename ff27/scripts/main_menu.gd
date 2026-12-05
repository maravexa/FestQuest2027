## MainMenu — the game's title screen (run/main_scene). A standard RPG start menu laid out in THREE
## columns: the left column holds the Overworld entries (working ones — Continue / Enter the
## Overworld / Procedural & Infinite Map Test / Quit — plus greyed-out stubs for features still
## under development); the middle column lists all five mini-games and, beneath them, the CyberGIRL
## layer manager (in its signature cyan), the Credits button (which re-uses the Icons & Minions
## credits screen, AboutScreen) and the FestQuest button (boots the FQ meta layer's megabuilding
## apartment map); and the right column holds every editor / creator dev tool (Character
## Creator, Clothing Editor, Theme Editor, Card / 3D Object / Cutscene editors, Script Forge).
## Overworld buttons hand the chosen start mode to the overworld scene through OverworldBootParams,
## since change_scene_to_file() takes no arguments. Mini-game buttons launch each layer's main scene
## standalone via GameLayerMgr.launch_standalone() so its Exit returns here.
class_name MainMenu
extends Control

const OVERWORLD_SCENE: String = "res://ff27/scenes/overworld.tscn"
const CHARACTER_CREATOR_SCENE: String = "res://ff27/scenes/character_creator.tscn"
const MAIN_MENU_SCENE: String = "res://ff27/scenes/main_menu.tscn"

## The five mini-game layer entry scenes, launched standalone from the middle column.
const TCG_MAIN_SCENE: String = "res://icons_tcg/scenes/tcg_main.tscn"
const MINI_MAIN_SCENE: String = "res://icons_mini/scenes/mini_main.tscn"
const TD_MAIN_SCENE: String = "res://icons_td/scenes/td_main.tscn"
const EMPIRE_MAIN_SCENE: String = "res://empire_icon/scenes/ei_main.tscn"
const BRAWL_MAIN_SCENE: String = "res://icon_brawl/scenes/ib_main.tscn"
const ARENA_MAIN_SCENE: String = "res://icon_arena/scenes/ia_main.tscn"
const PROFILING_SCENE: String = "res://ff27/scenes/profiling.tscn"

## The Icons & Minions card-tooling scenes the title-screen Card Editor button opens as an overlay.
## The Card Editor is its own scene; Shop / Deck Builder / Deck Editor are three tabs of the deck
## builder, reachable via the shared EditorNavBar inside the editor (so its nav buttons aren't dead).
const CARD_EDITOR_SCENE: String = "res://icons_tcg/scenes/card_editor.tscn"
const DECK_BUILDER_SCENE: String = "res://icons_tcg/scenes/deck_builder.tscn"

## CyberGIRL's signature cyan (the CyberDeckColorScheme primary) — paints the title text and the
## CyberGIRL menu button so both read in the layer manager's brand colour.
const CYBERGIRL_CYAN: Color = Color(0.0, 1.0, 1.0)

static var creator_return_focus: String = ""
var _seed_input: LineEdit = null
var _creator_route_buttons: Dictionary = {}

## The currently-open card-tooling overlay (Card Editor / Deck Builder), or null when none is open.
var _card_tool_overlay: Control = null

## Themeable elements (main_title context): the backdrop and the plain menu buttons. Special
## buttons (start / exit / disabled) keep their semantic colours and are not re-themed.
var _backdrop: ColorRect = null
var _plain_buttons: Array[Button] = []


func _ready() -> void:
	# Gameplay captures the mouse; arriving here (first boot or quit-to-menu) must free it.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# The Icons TCG standalone starts on the Icons & Minions main menu, never on this screen — this
	# title screen advertises overworlds, sibling mini-games and dev tools that build does not have.
	# An EXPORTED standalone never reaches here at all (project.godot's `run/main_scene.tcg_only`
	# boots tcg_main.tscn directly); this redirect is what makes an EDITOR run with `--tcg-only`
	# behave the same, since feature-tag overrides only exist in a real export.
	if BuildProfile.is_tcg_only():
		_redirect_to(TCG_MAIN_SCENE)
		return
	# Same affordance for the Icons Mini build: an exported build boots mini_main.tscn via
	# project.godot's `run/main_scene.icons_mini` override; this redirect makes an EDITOR run
	# with `--icons-mini` (or `--mini-2d`) land on the same title screen.
	if BuildProfile.is_icons_mini():
		_redirect_to(MINI_MAIN_SCENE)
		return
	preload("res://shared/ui/menu_input_defaults.gd").ensure_pad_defaults()
	_build_ui()
	var initial: Button = _creator_route_buttons.get(creator_return_focus, _creator_route_buttons["Enter the Overworld"])
	creator_return_focus = ""
	# An immediate scene transition (e.g. automated boot or a fast
	# input) can detach this menu before the deferred focus runs.
	(func() -> void:
		if is_instance_valid(initial) and initial.is_inside_tree() and initial.is_visible_in_tree():
			initial.grab_focus()).call_deferred()
	# The title screen is where menu music starts. play_music() no-ops on the track already
	# playing, so quitting a mini-game back to here rejoins the loop instead of restarting it.
	AudioMgr.play_music(&"menu")


## Swaps this title screen out for a product's own boot scene (see the redirects in _ready).
##
## DEFERRED, and it has to be: change_scene_to_file() frees the running scene, and during _ready()
## the SceneTree is still mid-add_child of that very scene — so the immediate call fails with
## "Parent node is busy adding/removing children" and the redirect silently does not happen until
## the engine retries. Deferring runs the swap at idle, once the tree is settled.
func _redirect_to(scene_path: String) -> void:
	get_tree().change_scene_to_file.call_deferred(scene_path)


## Opens the global audio mixer over the title screen.
func _on_settings_pressed() -> void:
	AudioSettingsPopup.open_over(self)


func _build_ui() -> void:
	var backdrop: ColorRect = ColorRect.new()
	backdrop.color = Color(0.06, 0.06, 0.09)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)
	_backdrop = backdrop

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var outer: VBoxContainer = VBoxContainer.new()
	outer.add_theme_constant_override("separation", 10)
	center.add_child(outer)

	var title: Label = Label.new()
	MenuStyle.style_heading(title, "FESTQUEST 2027", 72)
	title.add_theme_color_override("font_color", CYBERGIRL_CYAN)
	outer.add_child(title)

	outer.add_child(_make_spacer(16))

	# Three columns: Overworld on the left, all five mini-games in the middle, editors on the right.
	var columns: HBoxContainer = HBoxContainer.new()
	columns.add_theme_constant_override("separation", 48)
	columns.alignment = BoxContainer.ALIGNMENT_CENTER
	outer.add_child(columns)

	var left_column: VBoxContainer = VBoxContainer.new()
	left_column.add_theme_constant_override("separation", 10)
	columns.add_child(left_column)

	var middle_column: VBoxContainer = VBoxContainer.new()
	middle_column.add_theme_constant_override("separation", 10)
	columns.add_child(middle_column)

	var right_column: VBoxContainer = VBoxContainer.new()
	right_column.add_theme_constant_override("separation", 10)
	columns.add_child(right_column)

	_build_left_column(left_column)
	_build_minigames_column(middle_column)
	_build_editors_column(right_column)

	UIThemeMgr.theme_changed.connect(_on_theme_changed)
	_apply_theme()


## Left column — the Overworld entries plus under-development stubs and Quit.
func _build_left_column(column: VBoxContainer) -> void:
	column.add_child(_make_column_header("— Overworld —"))
	column.add_child(_make_spacer(8))

	var continue_btn: Button = _add_button(column, "Continue")
	if not FF27SaveManager.preferred_continue_slot().is_empty():
		continue_btn.pressed.connect(_on_continue_pressed)
		_plain_buttons.append(continue_btn)
	else:
		continue_btn.disabled = true
		continue_btn.tooltip_text = "No save found"
		MenuStyle.style_disabled_button(continue_btn)

	var new_game_btn := _add_button(column, "New Game")
	new_game_btn.pressed.connect(_on_new_game_pressed.bind("New Game"))
	_creator_route_buttons["New Game"] = new_game_btn
	_plain_buttons.append(new_game_btn)

	var overworld_btn: Button = _add_button(column, "Enter the Overworld")
	MenuStyle.style_start_button(overworld_btn)
	overworld_btn.pressed.connect(_on_enter_overworld_pressed)
	_creator_route_buttons["Enter the Overworld"] = overworld_btn

	var procgen_btn: Button = _add_button(column, "Procedural Map Test")
	procgen_btn.pressed.connect(_on_procedural_pressed)
	_plain_buttons.append(procgen_btn)

	var infinite_btn: Button = _add_button(column, "Infinite Map Test")
	infinite_btn.pressed.connect(_on_infinite_pressed)
	_plain_buttons.append(infinite_btn)

	var island_btn: Button = _add_button(column, "Island Map Test")
	island_btn.tooltip_text = "Circle Island — central volcano / hills / lagoon / fort + docks, ringed by beach, with islet dungeon portals"
	island_btn.pressed.connect(_on_island_pressed)
	_plain_buttons.append(island_btn)

	var cove_btn: Button = _add_button(column, "Crimson Cove Test")
	cove_btn.tooltip_text = "Crimson Cove — a central cove + waterway east; crescent of Hills (N), Fort (S), Volcano (W), with docks in the cove"
	cove_btn.pressed.connect(_on_crimson_cove_pressed)
	_plain_buttons.append(cove_btn)

	var tutorial_btn: Button = _add_button(column, "Crimson Cove Tutorial")
	tutorial_btn.tooltip_text = "Stranded on a small island: fell palms, mine pebbles, cut ferns/grass, find the trapdoor to a dungeon — and stay out of the shark-filled sea (no boats)."
	tutorial_btn.pressed.connect(_on_crimson_tutorial_pressed)
	_plain_buttons.append(tutorial_btn)
	column.add_child(_make_seed_row())

	_add_stub_button(column, "Load Game")

	# Settings currently holds exactly one thing that exists — the audio mix — so it opens the
	# mixer directly rather than a one-row menu. When display/controls land here it becomes a
	# settings screen with an Audio row, and this call moves onto that row.
	var settings_btn: Button = _add_button(column, "Settings")
	settings_btn.tooltip_text = "Audio levels (master, music, sound effects)"
	settings_btn.pressed.connect(_on_settings_pressed)
	_plain_buttons.append(settings_btn)

	column.add_child(_make_spacer(16))

	var quit_btn: Button = _add_button(column, "Quit")
	MenuStyle.style_exit_button(quit_btn)
	quit_btn.pressed.connect(_on_quit_pressed)


## Middle column — all five mini-games, each launched standalone (its Exit returns here).
func _build_minigames_column(column: VBoxContainer) -> void:
	column.add_child(_make_column_header("— Mini-Games —"))
	column.add_child(_make_spacer(8))

	var tcg_btn: Button = _add_button(column, "Icons & Minions")
	tcg_btn.pressed.connect(_on_minigame_pressed.bind(TCG_MAIN_SCENE))
	_plain_buttons.append(tcg_btn)

	var td_btn: Button = _add_button(column, "Icons TD")
	td_btn.pressed.connect(_on_minigame_pressed.bind(TD_MAIN_SCENE))
	_plain_buttons.append(td_btn)

	var empire_btn: Button = _add_button(column, "Empire Icon")
	empire_btn.pressed.connect(_on_minigame_pressed.bind(EMPIRE_MAIN_SCENE))
	_plain_buttons.append(empire_btn)

	var brawl_btn: Button = _add_button(column, "Icon Brawl")
	brawl_btn.pressed.connect(_on_minigame_pressed.bind(BRAWL_MAIN_SCENE))
	_plain_buttons.append(brawl_btn)

	var arena_btn: Button = _add_button(column, "Icon Arena")
	arena_btn.pressed.connect(_on_minigame_pressed.bind(ARENA_MAIN_SCENE))
	_plain_buttons.append(arena_btn)

	var mini_btn: Button = _add_button(column, "Icons Mini (Android)")
	mini_btn.tooltip_text = "Preview the Android mini-games launcher"
	mini_btn.pressed.connect(_on_minigame_pressed.bind(MINI_MAIN_SCENE))
	_plain_buttons.append(mini_btn)

	var profiling_btn: Button = _add_button(column, "Profiling")
	profiling_btn.tooltip_text = "Developer: run bounded runtime captures into user://profiling/"
	profiling_btn.pressed.connect(func() -> void: get_tree().change_scene_to_file(PROFILING_SCENE))
	_plain_buttons.append(profiling_btn)

	# Beneath the mini-games: the CyberGIRL layer manager (in its signature cyan) and the Credits
	# button (which re-uses the Icons & Minions credits screen).
	column.add_child(_make_spacer(16))

	var cybergirl_btn: Button = _add_button(column, "CyberGIRL")
	MenuStyle.style_menu_button_colored(cybergirl_btn, CYBERGIRL_CYAN)
	# Dark text reads cleanly on the bright cyan fill (white would wash out). The CyberGIRL button
	# keeps this cyan through theme changes, so it is NOT added to _plain_buttons (like start / exit).
	for key: String in ["font_color", "font_hover_color", "font_pressed_color"]:
		cybergirl_btn.add_theme_color_override(key, Color(0.05, 0.05, 0.08))
	cybergirl_btn.pressed.connect(_on_cybergirl_pressed)

	var credits_btn: Button = _add_button(column, "Credits")
	credits_btn.pressed.connect(_on_credits_pressed)
	_plain_buttons.append(credits_btn)

	# The FestQuest (FQ) meta layer — the cyberpunk future RPG that sits above everything else.
	# Boots the overworld shell straight into the megabuilding apartment map.
	var festquest_btn: Button = _add_button(column, "FestQuest")
	festquest_btn.tooltip_text = "FQ meta layer — a studio apartment high in a megabuilding, at midnight, in the rain"
	festquest_btn.pressed.connect(_on_festquest_pressed)
	_plain_buttons.append(festquest_btn)


## Right column — every editor / creator dev tool.
func _build_editors_column(column: VBoxContainer) -> void:
	column.add_child(_make_column_header("— Editors —"))
	column.add_child(_make_spacer(8))

	var character_btn: Button = _add_button(column, "Character Creator")
	character_btn.pressed.connect(_on_character_creator_pressed)
	_creator_route_buttons["Character Creator"] = character_btn
	_plain_buttons.append(character_btn)

	var clothing_btn: Button = _add_button(column, "Clothing Editor")
	clothing_btn.tooltip_text = "Dev: dye base garments AND hairstyles into recoloured variants and save them to core or a mod"
	clothing_btn.pressed.connect(_on_clothing_editor_pressed)
	_plain_buttons.append(clothing_btn)

	var blacksmith_btn: Button = _add_button(column, "Blacksmith Editor")
	blacksmith_btn.tooltip_text = "Dev: assemble weapons from mix-and-match components (handle / guard / blade / grip …) and save them to core"
	blacksmith_btn.pressed.connect(_on_blacksmith_editor_pressed)
	_plain_buttons.append(blacksmith_btn)

	var ship_btn: Button = _add_button(column, "Ship Builder")
	ship_btn.tooltip_text = "Dev: build procedural pirate ships from a hull archetype + rigging, nudge their mount sockets, and save to core"
	ship_btn.pressed.connect(_on_ship_builder_pressed)
	_plain_buttons.append(ship_btn)

	var shipyard_btn: Button = _add_button(column, "Shipyard")
	shipyard_btn.tooltip_text = "Buy pirate-ship hulls with Credits, name your ships, and upgrade their masts / sails / cannons"
	shipyard_btn.pressed.connect(_on_shipyard_pressed)
	_plain_buttons.append(shipyard_btn)

	var theme_btn: Button = _add_button(column, "Theme Editor")
	theme_btn.pressed.connect(_on_theme_editor_pressed)
	_plain_buttons.append(theme_btn)

	var card_editor_btn: Button = _add_button(column, "Card Editor")
	card_editor_btn.tooltip_text = "Dev: create and edit Icons & Minions cards (and their 3D objects)"
	card_editor_btn.pressed.connect(_on_card_editor_pressed)
	_plain_buttons.append(card_editor_btn)

	var object_editor_btn: Button = _add_button(column, "3D Object Editor")
	object_editor_btn.tooltip_text = "Dev: browse every GLB model in the project and preview its animations"
	object_editor_btn.pressed.connect(_on_object_editor_pressed)
	_plain_buttons.append(object_editor_btn)

	var cutscene_editor_btn: Button = _add_button(column, "Cutscene Editor")
	cutscene_editor_btn.tooltip_text = "Dev: author 2D cutscenes — background slideshow + dialogue, with intro/outro transitions"
	cutscene_editor_btn.pressed.connect(_on_cutscene_editor_pressed)
	_plain_buttons.append(cutscene_editor_btn)

	var script_forge_btn: Button = _add_button(column, "Script Forge")
	script_forge_btn.tooltip_text = "Dev: compile and decompile Scripts (cyber-magic) from code snippets"
	script_forge_btn.pressed.connect(_on_script_forge_pressed)
	_plain_buttons.append(script_forge_btn)

	var map_maker_btn: Button = _add_button(column, "Map Maker")
	map_maker_btn.tooltip_text = "Dev: design overworld + island maps — spawn type, biome/island parameters, layer toggles, and a live bird's-eye preview"
	map_maker_btn.pressed.connect(_on_map_maker_pressed)
	_plain_buttons.append(map_maker_btn)


## A column sub-heading styled like the old subtitle, centered above its buttons.
func _make_column_header(text: String) -> Label:
	var header: Label = Label.new()
	MenuStyle.style_heading(header, text, 22)
	header.add_theme_color_override("font_color", Color(0.6, 0.6, 0.7))
	return header


func _add_button(parent: Control, text: String) -> Button:
	var btn: Button = Button.new()
	btn.text = text
	MenuStyle.style_menu_button(btn)
	parent.add_child(btn)
	return btn


## A greyed-out placeholder for a menu entry that exists in the design but isn't built yet.
func _add_stub_button(parent: Control, text: String) -> Button:
	var btn: Button = _add_button(parent, "%s  (Under Development)" % text)
	btn.disabled = true
	btn.tooltip_text = "Under Development"
	MenuStyle.style_disabled_button(btn)
	return btn


## Optional seed entry for the procedural map test: digits only, blank = random seed.
func _make_seed_row() -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8)

	var label: Label = Label.new()
	label.text = "Seed (optional):"
	label.add_theme_font_size_override("font_size", 16)
	label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.7))
	row.add_child(label)

	_seed_input = LineEdit.new()
	_seed_input.placeholder_text = "random"
	_seed_input.custom_minimum_size = Vector2(160, 0)
	_seed_input.max_length = 10
	_seed_input.text_changed.connect(_on_seed_text_changed)
	row.add_child(_seed_input)
	return row


## Keeps the seed field numeric without blocking typing: strips anything that isn't a digit.
func _on_seed_text_changed(new_text: String) -> void:
	var digits: String = ""
	for ch: String in new_text:
		if ch >= "0" and ch <= "9":
			digits += ch
	if digits != new_text:
		var caret: int = _seed_input.caret_column
		_seed_input.text = digits
		_seed_input.caret_column = mini(caret, digits.length())


func _make_spacer(height: int) -> Control:
	var spacer: Control = Control.new()
	spacer.custom_minimum_size = Vector2(0, height)
	return spacer


func _on_continue_pressed() -> void:
	OverworldBootParams.auto_load_save = true
	_start_overworld()


func _on_new_game_pressed(origin: String = "New Game") -> void:
	creator_return_focus = origin
	OverworldBootParams.creator_starts_overworld = true
	var result := get_tree().change_scene_to_file(CHARACTER_CREATOR_SCENE)
	if result != OK:
		OverworldBootParams.creator_starts_overworld = false
		creator_return_focus = ""


func _on_enter_overworld_pressed() -> void:
	if not FileAccess.file_exists(PlayerCharacter.SETTINGS_FILE):
		_on_new_game_pressed("Enter the Overworld")
		return
	OverworldBootParams.initial_map_id = FestQuestMapLayer.START_MAP
	_start_overworld()


## Boots the FQ meta layer: the overworld shell loaded straight onto the megabuilding
## apartment map (the cyberpunk "real world" the VR RPG is played from).
func _on_festquest_pressed() -> void:
	OverworldBootParams.initial_map_id = &"fq_apartment"
	_start_overworld()


func _on_character_creator_pressed() -> void:
	creator_return_focus = "Character Creator"
	if get_tree().change_scene_to_file(CHARACTER_CREATOR_SCENE) != OK:
		creator_return_focus = ""


## Opens the Clothing Editor (dev tool) as an overlay on the title screen — load a base garment, dye it
## (Main / Alt / Accent), tune finish / scale, preview on a mannequin or floating, save a variant.
func _on_clothing_editor_pressed() -> void:
	ClothingEditor.open_for(self)


func _on_blacksmith_editor_pressed() -> void:
	BlacksmithEditor.open_for(self)


## Opens the Ship Builder (dev tool) as an overlay on the title screen — pick a pirate-ship hull
## archetype, rig it with procedural masts / flags / cannons / figurehead, tint the sails + hull, and
## save the assembled ship to core. ShipAssembler builds the preview the same way the moored Boat does.
func _on_ship_builder_pressed() -> void:
	ShipBuilderEditor.open_for(self)


## Opens the player-facing Shipyard (economy) over the title screen — buy hull archetypes with Credits,
## name each ship, and upgrade its rigging. Owned ships moor on the island dock.
func _on_shipyard_pressed() -> void:
	ShipyardMenu.open_for(self)


## Opens the shared 3D Object Editor (dev tool) as an overlay on the title screen — browse every GLB
## in the project, inspect its metadata / scene-cost, and preview rig-compatible animations on it.
func _on_object_editor_pressed() -> void:
	ObjectEditor.open_for(self)


## Opens the Map Maker (dev tool) as an overlay on the title screen — design overworld + island maps
## with a live bird's-eye preview, then Travel boots the overworld straight onto the designed map.
func _on_map_maker_pressed() -> void:
	MapMakerEditor.open_for(self)


## Opens the Icons & Minions Card Editor directly over the title screen (dev tool).
func _on_card_editor_pressed() -> void:
	_open_card_tool(EditorNavBar.View.CARD_EDITOR)


## Opens the 2D Cutscene Editor (dev tool) as an overlay on the title screen — author a slideshow of
## background images layered with the reusable dialogue component, with chosen intro/outro transitions.
func _on_cutscene_editor_pressed() -> void:
	CutsceneEditor.open_for(self)


## Opens one of the four card-tooling views as a full-screen overlay above the title screen, freeing
## whichever is open first. Mirrors the in-game ProfileBar host so the editor's shared EditorNavBar
## buttons all work from the menu too: Card Editor is its own scene; Shop / Deck Builder / Deck Editor
## open the deck builder on the matching tab. BACK closes the overlay back to this menu.
func _open_card_tool(view: int) -> void:
	_close_card_tool()
	var is_card_editor: bool = view == EditorNavBar.View.CARD_EDITOR
	var path: String = CARD_EDITOR_SCENE if is_card_editor else DECK_BUILDER_SCENE
	var scene: PackedScene = load(path)
	if scene == null:
		push_warning("MainMenu: could not load card-tool scene '%s'." % path)
		return
	var screen: Control = scene.instantiate()
	if screen is DeckBuilderController:
		(screen as DeckBuilderController).start_tab = _view_to_builder_tab(view)
	add_child(screen)
	_card_tool_overlay = screen
	# The view's nav bar bubbles navigation up through its controller; BACK closes the whole flow.
	screen.nav_requested.connect(_open_card_tool)
	screen.back_requested.connect(_close_card_tool)


## Maps an EditorNavBar view to the DeckBuilderController tab that hosts it (Shop / Deck Builder /
## Deck Editor all live in the one deck-builder scene).
func _view_to_builder_tab(view: int) -> int:
	match view:
		EditorNavBar.View.SHOP:
			return DeckBuilderController.Tab.SHOP
		EditorNavBar.View.DECK_EDITOR:
			return DeckBuilderController.Tab.DECK_EDITOR
		_:
			return DeckBuilderController.Tab.DECK_BUILDER


## Frees the open card-tooling overlay (if any), returning to the title screen.
func _close_card_tool() -> void:
	if _card_tool_overlay != null and is_instance_valid(_card_tool_overlay):
		_card_tool_overlay.queue_free()
	_card_tool_overlay = null


## Opens the Unified Theme Editor as an overlay on the title screen, pre-selected to the
## main-title context. The dropdown inside reaches every other context.
func _on_theme_editor_pressed() -> void:
	ThemeEditor.open_for(&"main_title", self)


## Opens the CyberGIRL (the diegetic layer manager) directly over the title screen. Registers this
## screen as the base layer first — the same pattern the overworld and the CyberGIRL test harness
## use — so GameLayerMgr pauses it on open and resumes it when the player backs all the way out
## (Esc at the bare menu → GameLayerMgr.close_cyber_girl()), landing back here. The CyberGIRL
## overlay is its own CanvasLayer (layer 10), so it draws on top of this menu unmodified.
func _on_cybergirl_pressed() -> void:
	GameLayerMgr.register_base_layer(self)
	GameLayerMgr.open_cyber_girl()


## Opens the Icons & Minions credits screen (AboutScreen — build details + a credits roll) as a
## full-screen overlay on the title screen, re-using the exact scene the Player Profile's About
## button shows. AboutScreen is a PanelContainer built without self-anchoring (it relies on its
## Player-Profile host, itself a PanelContainer, to stretch it); this menu's root is a plain Control,
## so we anchor it full-rect ourselves. Its Back button / Escape emit back_requested, freeing it.
func _on_credits_pressed() -> void:
	var about: AboutScreen = AboutScreen.new()
	# No mini-game layer is active here — this is the top-level title screen — so the Build Details
	# "Game" row is told the project name outright instead of resolving to one of the five layers.
	# Read from ProjectSettings so the Icons TCG standalone (config/name.tcg_only) names itself.
	about.game_title = String(ProjectSettings.get_setting("application/config/name", "FestQuest 2027"))
	about.set_anchors_preset(Control.PRESET_FULL_RECT)
	about.back_requested.connect(about.queue_free)
	add_child(about)


## Opens the Script Forge (the cyber-magic Script compiler / decompiler) as an overlay on the title
## screen — the same tool the overworld hosts over its paused world. Created fresh each open and
## freed on its `closed` signal (Close button / Escape).
func _on_script_forge_pressed() -> void:
	var forge: ScriptForgeMenu = ScriptForgeMenu.new()
	forge.closed.connect(forge.queue_free)
	add_child(forge)
	forge.open()


## Launches a mini-game layer's main scene standalone. GameLayerMgr remembers this title screen as
## the return target, so the mini-game's Exit (GameLayerMgr.pop_layer() with an empty stack) brings
## the player back here rather than warning about an empty stack.
func _on_minigame_pressed(scene_path: String) -> void:
	GameLayerMgr.launch_standalone(scene_path, MAIN_MENU_SCENE)


func _on_procedural_pressed() -> void:
	OverworldBootParams.initial_map_id = ProceduralMapRegistry.make_overworld_id(_seed_from_input())
	_start_overworld()


func _on_infinite_pressed() -> void:
	OverworldBootParams.initial_map_id = ProceduralMapRegistry.make_infinite_id(_seed_from_input())
	_start_overworld()


func _on_island_pressed() -> void:
	OverworldBootParams.initial_map_id = ProceduralMapRegistry.make_island_id(_seed_from_input())
	_start_overworld()


func _on_crimson_cove_pressed() -> void:
	OverworldBootParams.initial_map_id = ProceduralMapRegistry.make_island_id(_seed_from_input(), &"crimson")
	_start_overworld()


func _on_crimson_tutorial_pressed() -> void:
	# The tutorial template — the gentle radial isle (flanks read as grassy hills + beach) content-overridden
	# by IslandMap into the stranded-survivor sandbox. Kept at the clean `island_<seed>_tutorial` id (default
	# knobs, no dotted suffix) so the trapdoor dungeon round-trips back to the EXACT same island.
	OverworldBootParams.initial_map_id = ProceduralMapRegistry.make_island_id(_seed_from_input(), &"tutorial")
	_start_overworld()


## The seed field's value, or a random seed when it's blank.
func _seed_from_input() -> int:
	var text: String = _seed_input.text.strip_edges()
	return int(text) if text.is_valid_int() else (randi() % 1000000000)


func _start_overworld() -> void:
	LoadingScreen.boot_overworld(get_tree(),OVERWORLD_SCENE)


func _on_quit_pressed() -> void:
	AudioMgr.request_quit()


func _on_theme_changed(context_id: StringName) -> void:
	if context_id == &"main_title":
		_apply_theme()


## Re-themes the backdrop and the plain menu buttons from the main_title UITheme. Start / exit /
## disabled buttons keep their semantic colours.
func _apply_theme() -> void:
	var t: UITheme = UIThemeMgr.get_theme(&"main_title")
	if _backdrop != null:
		_backdrop.color = t.bg_solid
	for btn: Button in _plain_buttons:
		if is_instance_valid(btn):
			MenuStyle.apply_button_theme(btn, t)
