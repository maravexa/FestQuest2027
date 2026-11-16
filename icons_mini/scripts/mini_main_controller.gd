## Android/Icons Mini boot menu. Game metadata is shared with CyberGIRL's plugin entries.
class_name MiniMainController
extends PanelContainer

const MINI_MAIN_SCENE: String = "res://icons_mini/scenes/mini_main.tscn"
const FULL_MAIN_SCENE: String = "res://ff27/scenes/main_menu.tscn"
const TILE_ART := {
	&"icons_and_minions": "tcg", &"iconic_elements": "elements", &"icons_td": "td",
	&"empire_icon": "empire", &"icon_arena": "arena", &"icon_brawl": "brawl",
}
var _tile_progress: Dictionary = {}
var _tile_art_cache: Dictionary = {}
const PLAY_GREEN: Color = Color("#2ECC71")

var _profile_bar: ProfileBar
var _menu_container: MarginContainer
var _mods_instance: Control
var _column: VBoxContainer
var _heading: UIText
var _page_area: Control
var _track: Control
## The outer two tiles are only visible during a slide; the middle three form the resting strip.
var _tiles: Array[Button] = []
var _games: Array[Dictionary] = []
var _active_page: int = 0
var _slide: Tween
var _tile_side: float = 0
var _tile_step: float = 0
var _code_font: int = 48
var _play_button: Button
var _mods_button: Button
var _leave_button: Button
var _arrows: Array[Button] = []
var _swipe_start := Vector2.ZERO
var _swiping: bool = false
var _launch_pending := false
var _launch_generation := 0
var _launch_resource: PackedScene

func _ready() -> void:
	add_to_group("menu_quit_owners")
	TCGRulesetHost.launch_identity = &""
	AudioMgr.play_music(&"menu")
	MenuStyle.apply_black_background(self)
	_reload_games()
	_build_menu()
	_profile_bar = ProfileBar.new()
	_profile_bar.exit_action = _leave
	_profile_bar.escape_enabled = false
	add_child(_profile_bar)
	ProfileMgr.profile_switched.connect(func(_id: String, _name: String) -> void: _refresh_progress())
	StatsMgr.stats_changed.connect(_refresh_progress)
	CardCollectionMgr.collection_reloaded.connect(_refresh_progress)
	CardCollectionMgr.card_added.connect(func(_id: StringName, _source: String) -> void: _refresh_progress())
	CardCollectionMgr.card_removed.connect(func(_id: StringName) -> void: _refresh_progress())
	ProfileMgr.profile_created.connect(func(_name: String) -> void: _refresh_progress())
	AchievementMgr.achievements_changed.connect(_refresh_progress)
	IconsTDSaveManager.progress_changed.connect(_refresh_progress)
	for service in [EmpireIconSaveManager,IconArenaSaveManager,IconBrawlSaveManager]:
		service.progress_changed.connect(_refresh_progress)
	PluginLoader.plugin_registered.connect(_on_plugin_catalog_changed)
	PluginLoader.plugin_unregistered.connect(_on_plugin_catalog_changed)
	ModLoader.mod_list_changed.connect(_on_plugin_catalog_changed)
	resized.connect(_layout_menu)
	_refresh_progress()
	_layout_menu.call_deferred()
	if not _games.is_empty():
		_tiles[2].grab_focus.call_deferred()
	_profile_bar.check_first_run()


func _reload_games() -> void:
	_games = PluginLoader.get_ui_descriptors(false)
	# Manifests describe hierarchy; only an explicitly reviewed host provider can launch.
	var insertion := 1
	for mod: Dictionary in ModLoader.get_mods_for_game(&"icons_mini"):
		var id := StringName(mod.mod_id)
		var selection := _launch_selection(id)
		if selection.is_empty(): continue
		var provider := TCGRulesetHost.provider_for_identity({"id": id})
		var info := PluginLoader.get_ui_descriptor(selection.plugin_id, false)
		if info.is_empty(): continue
		info.game_id = id
		info.display_name = str(provider.display_identity().get("name", mod.get("name", id)))
		info.icon_hint = "ELEMENTS" if id == &"iconic_elements" else info.display_name.to_upper()
		info.dev_game_context = provider.console_game(DevCheats.Game.ICONS_MINIONS)
		info.achievement_game_id = StringName("mod:" + str(id))
		_games.insert(mini(insertion, _games.size()), info)
		insertion += 1
	if _games.is_empty():
		_active_page = 0
	else:
		_active_page = clampi(_active_page, 0, _games.size() - 1)


## Resolve again after asynchronous loading: a disabled or removed extension cannot launch.
func _launch_selection(game_id: StringName) -> Dictionary:
	for mod: Dictionary in ModLoader.get_mods_for_game(&"icons_mini"):
		if StringName(mod.mod_id) != game_id: continue
		var extension: Dictionary = mod.get("extension", {})
		# Other engines need their own reviewed host integration before becoming playable.
		if extension.get("parent", "") != "icons_and_minions" or not ModLoader.is_mod_enabled(str(game_id)): return {}
		var provider := TCGRulesetHost.provider_for_identity({"id": game_id})
		if provider.ruleset_id() != game_id or not provider.is_active(): return {}
		return {"plugin_id": &"icons_and_minions", "ruleset_id": game_id}
	if PluginLoader.get_plugin(game_id) == null: return {}
	return {"plugin_id": game_id, "ruleset_id": &"core_tcg" if game_id == &"icons_and_minions" else &""}

func _on_plugin_catalog_changed(_game_id: StringName = &"") -> void:
	var selected_id: StringName = &""
	if not _games.is_empty():
		selected_id = _games[_active_page].game_id
	_reload_games()
	for index: int in _games.size():
		if _games[index].game_id == selected_id:
			_active_page = index
			break
	_refresh_progress()
	_layout_tiles()

func _build_menu() -> void:
	_menu_container = MarginContainer.new()
	add_child(_menu_container)
	_column = VBoxContainer.new()
	_menu_container.add_child(_column)
	_heading = _label("ICONS MINI", UITextStandard.Role.SUBTITLE, MenuStyle.COIN_GOLD)
	_column.add_child(_heading)
	var carousel := HBoxContainer.new()
	carousel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	carousel.add_theme_constant_override("separation", 4)
	_column.add_child(carousel)
	var previous := _button("‹")
	previous.tooltip_text = "Previous game (Q / Left)"
	previous.pressed.connect(func() -> void: _select_page(_active_page - 1))
	carousel.add_child(previous)
	_arrows.append(previous)
	_page_area = Control.new()
	_page_area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_page_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_page_area.resized.connect(_layout_tiles)
	carousel.add_child(_page_area)
	_track = Control.new()
	_track.clip_contents = true
	_page_area.add_child(_track)
	for slot: int in 5:
		var tile := _button("")
		tile.clip_text = true
		tile.pressed.connect(_on_tile_pressed.bind(slot))
		_track.add_child(tile)
		tile.clip_contents = true
		var art := TextureRect.new()
		art.name = "GameArt"
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		art.offset_left=4;art.offset_top=4;art.offset_right=-4;art.offset_bottom=-4
		tile.add_child(art)
		var metadata := PanelContainer.new()
		metadata.name = "GameMetadata"
		metadata.mouse_filter = Control.MOUSE_FILTER_IGNORE
		metadata.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		metadata.grow_vertical = Control.GROW_DIRECTION_BEGIN
		metadata.offset_left=8;metadata.offset_right=-8;metadata.offset_bottom=-8
		var black := StyleBoxFlat.new();black.bg_color=Color(0,0,0,0.76);black.set_content_margin_all(12)
		metadata.add_theme_stylebox_override("panel",black);tile.add_child(metadata)
		var content := VBoxContainer.new();content.name="Content";content.add_theme_constant_override("separation",8);content.mouse_filter=Control.MOUSE_FILTER_IGNORE;metadata.add_child(content)
		for spec:Array in [["Name",UITextStandard.Role.TITLE],["Progress",UITextStandard.Role.BODY],["Achievements",UITextStandard.Role.BODY]]:
			var label:=_label("",spec[1],Color.WHITE if spec[0]!="Achievements" else MenuStyle.COIN_GOLD)
			label.name=spec[0];label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART;label.size_flags_horizontal=Control.SIZE_EXPAND_FILL
			content.add_child(label)
		metadata.minimum_size_changed.connect(func():_fit_tile_metadata(tile))
		var tag := _label("", UITextStandard.Role.CAPTION, Color.WHITE)
		tag.name = "DimensionTag"
		tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		tile.add_child(tag)
		_tiles.append(tile)
	var next := _button("›")
	next.tooltip_text = "Next game (E / Right)"
	next.pressed.connect(func() -> void: _select_page(_active_page + 1))
	carousel.add_child(next)
	_arrows.append(next)
	_play_button = _button("PLAY")
	MenuStyle.style_navigation_button(_play_button, PLAY_GREEN)
	_play_button.pressed.connect(func() -> void:
		if not _games.is_empty():
			_launch_game(_games[_active_page].game_id))
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	_column.add_child(footer)
	_mods_button = _button("MODS")
	MenuStyle.style_mod_button(_mods_button)
	_mods_button.pressed.connect(_show_mods)
	footer.add_child(_mods_button)
	footer.add_child(_play_button)

func _shortcode(info: Dictionary) -> String:
	return str(info.get("icon_hint", "?"))

func _game_name(info: Dictionary) -> String:
	return str(info.get("display_name", str(info.get("game_id", &"")).replace("_", " ").capitalize()))

func _refresh_progress() -> void:
	_tile_progress.clear()
	for index in _games.size():
		var info: Dictionary = _games[index]
		var description := ""
		if info.game_id == &"iconic_elements":
			var provider := TCGRulesetHost.provider_for_identity({"id": &"iconic_elements"})
			if provider.has_method("launcher_progress"): description = provider.launcher_progress()
		else:
			var live := PluginLoader.get_ui_descriptor(info.game_id)
			description = str(live.get("description", "")).split(" · Achievements:")[0]
		if info.achievement_game_id == &"icons_tcg":
			description += " · Matches: %d · Wins: %d" % [StatsMgr.get_total_matches_played(),StatsMgr.get_total_campaign_wins()]
		var earned := 0
		var total := 0
		for entry: Dictionary in AchievementMgr.get_roster():
			if AchievementMgr.game_for(entry.id) != info.achievement_game_id: continue
			total += 1
			if AchievementMgr.is_unlocked(entry.id): earned += 1
		_tile_progress[info.game_id] = {"description": description.replace(" · ","\n"), "achievements": "Achievements: %d / %d" % [earned,total]}
	for tile: Button in _tiles:
		if tile.has_meta("game_index"): _fill_tile(tile,int(tile.get_meta("game_index")))

func _fill_tile(tile: Button, index: int) -> void:
	var info:Dictionary=_games[index]
	var key:String=str(TILE_ART.get(info.game_id,""))
	if not key.is_empty() and not _tile_art_cache.has(key):
		_tile_art_cache[key]=load("res://icons_mini/assets/game_tiles/"+key+"-v1.png")
	(tile.get_node("GameArt") as TextureRect).texture=_tile_art_cache.get(key)
	var content:VBoxContainer=tile.get_node("GameMetadata/Content")
	(content.get_node("Name") as Label).text=_game_name(info)
	var progress:Dictionary=_tile_progress.get(info.game_id,{})
	(content.get_node("Progress") as Label).text=str(progress.get("description",""))
	(content.get_node("Achievements") as Label).text=str(progress.get("achievements",""))
	_fit_tile_metadata.call_deferred(tile)

func _fit_tile_metadata(tile: Button) -> void:
	if not is_instance_valid(tile):return
	var panel:PanelContainer=tile.get_node("GameMetadata")
	panel.offset_top=-maxf(80,panel.get_combined_minimum_size().y+8)

func _layout_menu() -> void:
	if _column == null: return
	var short: bool = size.y < 650
	var narrow: bool = size.x < 700
	var spacing: int = 4 if short else 12
	_column.add_theme_constant_override("separation", spacing)
	for edge: String in ["left", "right", "bottom"]:
		_menu_container.add_theme_constant_override("margin_" + edge, 8 if short else 16)
	_menu_container.add_theme_constant_override("margin_top", int(ProfileBar.BAR_BOTTOM) + (8 if short else 16))
	_heading.visible = not short
	var title_font := UITextStandard.size_for(UITextStandard.Role.TITLE if short else UITextStandard.Role.DISPLAY, self, 1.2 if short else clampf(size.x / 1200.0, 0.75, 1.5))
	var play_font: int = roundi(title_font * 0.8)
	_code_font = roundi(title_font * 0.67)
	_play_button.add_theme_font_size_override("font_size", play_font)
	_play_button.custom_minimum_size = Vector2(0, maxi(48, roundi(play_font * 1.4 + 12)))
	_play_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_play_button.size_flags_vertical = Control.SIZE_FILL
	for button: Button in [_mods_button, _leave_button]:
		if button == null: continue
		button.add_theme_font_size_override("font_size", _code_font)
		button.custom_minimum_size = Vector2(0, maxi(48, roundi(_code_font * 1.5 + 16)))
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.size_flags_vertical = Control.SIZE_FILL
	for arrow: Button in _arrows:
		arrow.add_theme_font_size_override("font_size", 28 if narrow or short else 48)
		arrow.custom_minimum_size = Vector2(40 if narrow or short else 72, 56 if narrow or short else 88)
	_layout_tiles.call_deferred()

func _layout_tiles() -> void:
	if _tiles.size() != 5 or _games.is_empty(): return
	if _slide != null: _slide.kill()
	var inset: float = 16.0
	var gap: float = 12.0 if size.x < 700 else 24.0
	_tile_side = floorf(maxf(1, minf((_page_area.size.x - inset * 2 - gap * 2) / 3, _page_area.size.y - inset * 2)))
	_tile_step = _tile_side + gap
	_track.size = Vector2(_tile_side * 3 + gap * 2 + inset * 2, _tile_side + inset * 2)
	_track.position = (_page_area.size - _track.size) * 0.5
	for slot: int in _tiles.size():
		var tile: Button = _tiles[slot]
		var relative: int = slot - 2
		var index: int = posmod(_active_page + relative, _games.size())
		tile.set_meta("game_index", index)
		tile.text = ""
		_fill_tile(tile,index)
		tile.tooltip_text = _game_name(_games[index]) + (" · Play" if relative == 0 else " · Select")
		tile.custom_minimum_size = Vector2.ZERO
		tile.size = Vector2.ONE * _tile_side
		tile.position = Vector2(inset + _tile_step * (relative + 1), inset)
		tile.visible = absi(relative) <= 1
		tile.add_theme_font_size_override("font_size", _code_font)
		_paint_tile(tile, relative == 0)
		var tag: UIText = tile.get_node("DimensionTag")
		tag.text = str(_games[index].dimension_tag)
		tag.position = Vector2(6, 6)
		tag.size = Vector2(maxf(1, _tile_side - 12), 20)

func _paint_tile(tile: Button, selected: bool) -> void:
	var accent: Color = MenuStyle.COIN_GOLD if selected else CyberDeckThemeMgr.get_color(&"primary")
	for state: String in ["normal", "hover", "pressed", "focus"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.075, 0.065, 0.025) if selected else Color(0.055, 0.065, 0.075)
		style.border_color = accent if selected or state in ["hover", "focus"] else accent.darkened(0.5)
		style.set_border_width_all(4 if selected else 2)
		style.set_corner_radius_all(12)
		style.set_content_margin_all(6)
		style.shadow_color = Color(MenuStyle.COIN_GOLD, 0.5) if selected else Color.TRANSPARENT
		style.shadow_size = 14 if selected else 0
		tile.add_theme_stylebox_override(state, style)
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		tile.add_theme_color_override(state, accent)

func _on_tile_pressed(slot: int) -> void:
	if slot == 2:
		_launch_game(_games[_active_page].game_id)
	else:
		_select_page(_active_page + slot - 2)

## Each step shifts one tile into the center; wrapping also works for a two-game product.
func _select_page(index: int) -> void:
	if _games.is_empty(): return
	var target: int = posmod(index, _games.size())
	if target == _active_page: return
	_layout_tiles()
	var direction: int = 1 if index > _active_page else -1
	_active_page = target
	_refresh_progress()
	_slide = create_tween().set_parallel(true)
	for slot: int in _tiles.size():
		var tile: Button = _tiles[slot]
		tile.visible = slot in ([1, 2, 3, 4] if direction > 0 else [0, 1, 2, 3])
		_paint_tile(tile, slot == 2 + direction)
		_slide.tween_property(tile, "position:x", tile.position.x - direction * _tile_step, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_slide.finished.connect(func() -> void:
		_slide = null
		_layout_tiles()
		_tiles[2].grab_focus())

func _input(event: InputEvent) -> void:
	if not _menu_container.is_visible_in_tree() or _profile_bar == null or _profile_bar.has_open_overlay(): return
	if event is InputEventScreenTouch:
		if event.pressed:
			_swiping = _page_area.get_global_rect().has_point(event.position)
			_swipe_start = event.position
		elif _swiping:
			_swiping = false
			var delta: Vector2 = event.position - _swipe_start
			if absf(delta.x) > 80 and absf(delta.x) > absf(delta.y) * 1.5:
				_select_page(_active_page + (-1 if delta.x > 0 else 1))
				get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		_leave()
	elif _menu_container.visible and not _profile_bar.has_open_overlay() and event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_Q, KEY_LEFT, KEY_E, KEY_RIGHT]:
			_select_page(_active_page + (-1 if event.keycode in [KEY_Q, KEY_LEFT] else 1))
			get_viewport().set_input_as_handled()

func _cancel_navigation_for_quit() -> void:
	_launch_generation += 1
	_launch_pending = false
	_launch_resource = null
	if is_instance_valid(_play_button):
		_play_button.disabled = false
		_play_button.text = "PLAY"

func _launch_game(game_id: StringName) -> void:
	if _launch_pending or ThreadedLoads.is_quitting(): return
	_launch_pending = true
	_launch_generation += 1
	var generation := _launch_generation
	_play_button.disabled = true
	AudioMgr.play_sfx(&"ui_click")
	var started := Time.get_ticks_usec()
	# Present pressed/loading feedback before loading scene dependencies.
	_play_button.text = "LOADING…"
	await get_tree().process_frame
	await get_tree().process_frame
	if generation != _launch_generation or not _launch_pending or not is_inside_tree() or is_queued_for_deletion(): return
	var selection := _launch_selection(game_id)
	var plugin_id := StringName(selection.get("plugin_id", &""))
	var plugin := PluginLoader.get_plugin(plugin_id)
	if plugin != null:
		var path := str(plugin.get_script().get_script_constant_map().get("MAIN_SCENE", ""))
		if not path.is_empty():
			_launch_resource = await ThreadedLoads.load_async(get_tree(), path)
	if ThreadedLoads.is_quitting() or generation != _launch_generation or not _launch_pending or not is_inside_tree() or is_queued_for_deletion(): return
	if selection.is_empty() or selection != _launch_selection(game_id):
		_cancel_navigation_for_quit()
		return
	TCGRulesetHost.launch_identity = selection.ruleset_id
	print("MINI_LAUNCH_PREP ", game_id, " ", (Time.get_ticks_usec() - started) / 1000.0)
	var context := GameContext.new()
	var seasons: Array[int] = []
	seasons.assign(StatsMgr.get_unlocked_seasons())
	context.season_filter = seasons
	context.launch_mode = "standalone"
	context.extras["return_scene"] = MINI_MAIN_SCENE
	if not PluginLoader.start_game(plugin_id, context):
		push_warning("MiniMainController: registered game '%s' could not start" % game_id)
		_launch_pending = false
		_play_button.disabled = false
		_play_button.text = "PLAY"

func handle_back() -> bool:
	if _profile_bar != null and _profile_bar.handle_back(): return true
	if _mods_instance != null:
		_on_mods_back()
		return true
	return false

func _show_mods() -> void:
	if _mods_instance != null: return
	_menu_container.hide()
	_profile_bar.hide()
	var mods := UnifiedMods.new()
	mods.game_id = &"icons_mini"
	if not _games.is_empty():
		var descriptor: Dictionary = _games[_active_page]
		mods.creation_parent = descriptor.mod_game_id
		mods.game_context = int(descriptor.dev_game_context)
	_mods_instance = mods
	add_child(mods)
	mods.back_requested.connect(_on_mods_back)

func _on_mods_back() -> void:
	_reload_games()
	_mods_instance.queue_free()
	_mods_instance = null
	_menu_container.show()
	_profile_bar.show()
	_refresh_progress()

func _leave() -> void:
	_launch_generation += 1
	_launch_pending = false
	_play_button.disabled = false
	_play_button.text = "PLAY"
	if handle_back(): return
	if not BuildProfile.is_icons_mini():
		GameLayerMgr.launch_standalone(FULL_MAIN_SCENE, FULL_MAIN_SCENE)
		return
	var dialog := StyledConfirmDialog.new()
	dialog.setup("Exit Icons Mini?", "Your progress is already saved.", "Exit", "Stay")
	dialog.confirmed.connect(func() -> void: AudioMgr.request_quit())
	add_child(dialog)
	dialog.popup()

func _button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	MenuStyle.style_menu_button(button, 22, 0, 48)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return button

func _label(text: String, role: UITextStandard.Role, color: Color) -> UIText:
	var label := UIText.make(role, text, {"color": color})
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label
