## EIMatchController — the Empire Icon match: builds a nested SubViewport (own_world_3d) holding
## the 3D field + RTSCameraRig, draws the HUD over it, and routes all RTS input (box-select,
## right-click commands, building placement, god abilities on 1–8). Reports match_finished.
##
## The scene tree is built in code (the editor isn't available to author a complex .tscn safely),
## so ei_match.tscn is just a bare Control with this script attached.
class_name EIMatchController
extends Control

signal match_finished(map_id: StringName, won: bool)

var config: Dictionary = {}
var map: Dictionary = {}

var _vp_container: SubViewportContainer = null
var _vp: SubViewport = null
## A plain full-rect STOP Control layered above the viewport but below the HUD; it catches all
## world (map) mouse input via _gui_input. See _build_viewport for why _unhandled_input failed.
var _input_catcher: Control = null
var _world: EIWorld = null
var _rig: RTSCameraRig = null
var _marquee: EIMarqueeOverlay = null

var _selection := EISelection.new()
var _placement := EIPlacement.new()
var _targeter := EIAbilityTargeter.new()
var _left_dragging: bool = false

# HUD refs
var _res_labels: Dictionary = {}   # EILibrary.ResourceKind → Label
var _pop_label: Label = null
var _tier_label: Label = null
var _research_btn: Button = null
var _levelup_btn: Button = null
var _villager_btn: Button = null
var _fighter_btn: Button = null
var _ability_btns: Array[Button] = []
var _status_label: Label = null
var _end_overlay: Control = null
## True once the match is decided (set when the end overlay is shown) so ESC at the end screen
## returns to the menu with the correct result rather than reporting a fresh forfeit.
var _ended_won: bool = false
## The in-match pause menu (Resume / Exit Skirmish), shown on ESC. Non-null while paused.
var _pause_overlay: Control = null
var _hud_dirty_t: float = 0.0


# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_viewport()
	_build_hud()


func _build_viewport() -> void:
	_vp_container = SubViewportContainer.new()
	_vp_container.stretch = true
	_vp_container.mouse_filter = Control.MOUSE_FILTER_IGNORE  # rendering only; input is caught below
	_vp_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_vp_container)

	_vp = SubViewport.new()
	_vp.own_world_3d = true
	_vp.handle_input_locally = false
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_vp_container.add_child(_vp)

	# A plain Control on top of the viewport (and BELOW the HUD, which is added after this) catches
	# every world click via _gui_input — the exact pattern TDField uses. The original code routed
	# world input through _unhandled_input, but this match runs under EIMainController, a
	# PanelContainer whose default STOP mouse_filter swallowed the click as GUI input before it could
	# ever become "unhandled" — so map clicks never reached the controller (HUD buttons worked only
	# because they are STOP Controls that handle their own clicks). A STOP catcher grabs the click
	# deterministically, regardless of the nested-SubViewport input quirks; the HUD (IGNORE) and its
	# buttons (STOP) sit above it, so buttons still win their own clicks and only true map clicks fall
	# through to here.
	_input_catcher = Control.new()
	_input_catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	_input_catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	_input_catcher.gui_input.connect(_on_world_gui_input)
	add_child(_input_catcher)


## Called by EIMainController after instantiation (mirrors TD's battle setup contract).
func setup(cfg: Dictionary) -> void:
	config = cfg
	map = EILibrary.get_map(StringName(cfg.get("map_id", &"ei_m1_twin_harbors")))
	if map.is_empty():
		map = EILibrary.maps()[0]

	_world = EIWorld.new()
	_vp.add_child(_world)
	_rig = RTSCameraRig.new()
	_rig.self_drive = true
	_vp.add_child(_rig)

	_world.match_over.connect(_on_match_over)
	_world.build_match(
		map,
		int(cfg.get("player_faction", Constants.GuildFaction.IMPERIAL_LEGION)),
		int(cfg.get("enemy_faction", Constants.GuildFaction.SHADOW_LEGION)),
		cfg.get("hero_deck", []),
		int(cfg.get("ai_personality", Constants.AIPersonalityMode.ATTRITION)))

	_rig.bounds_half = _world.half_size
	# hq is the untyped EIBuilding cross-reference on EIFactionState (see `var hq = null`
	# there); use `=` rather than `:=` so the type isn't inferred from an untyped value.
	var hq = _world.player_state().hq
	if hq != null:
		_rig.set_focus(hq.global_position)
	_refresh_hud()


# ---------------------------------------------------------------------------
# HUD
# ---------------------------------------------------------------------------

func _build_hud() -> void:
	var hud := Control.new()
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(hud)

	# Top resource bar.
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 18)
	top.position = Vector2(14, 8)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(top)
	for res: int in [EILibrary.ResourceKind.FOOD, EILibrary.ResourceKind.WOOD, EILibrary.ResourceKind.STONE, EILibrary.ResourceKind.METAL]:
		var lbl := _make_label("%s: 0" % EILibrary.RESOURCE_NAMES[res])
		lbl.add_theme_color_override("font_color", EILibrary.RESOURCE_COLORS[res])
		top.add_child(lbl)
		_res_labels[res] = lbl
	_pop_label = _make_label("Pop: 0/0")
	top.add_child(_pop_label)
	_tier_label = _make_label("Tier: Common")
	top.add_child(_tier_label)

	# Bottom-left command column.
	var cmd := VBoxContainer.new()
	cmd.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	cmd.position = Vector2(14, -150)
	cmd.add_theme_constant_override("separation", 4)
	cmd.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(cmd)
	_villager_btn = _make_button("Spawn Villager")
	_villager_btn.pressed.connect(func(): _world.player_state().try_spawn_villager(); _refresh_hud())
	cmd.add_child(_villager_btn)
	_fighter_btn = _make_button("Recruit Fighter")
	_fighter_btn.pressed.connect(func(): _world.player_state().try_recruit_fighter(); _refresh_hud())
	cmd.add_child(_fighter_btn)
	_research_btn = _make_button("Research")
	_research_btn.pressed.connect(_on_research_pressed)
	cmd.add_child(_research_btn)
	_levelup_btn = _make_button("Level Up")
	_levelup_btn.pressed.connect(func(): _world.player_state().try_start_level_up(); _refresh_hud())
	cmd.add_child(_levelup_btn)

	# Bottom-center build bar.
	var build := HBoxContainer.new()
	build.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	build.position = Vector2(-260, -44)
	build.add_theme_constant_override("separation", 4)
	build.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(build)
	for def: EIBuildingDef in EILibrary.building_defs():
		var b := _make_button(def.display_name)
		b.pressed.connect(_arm_building.bind(def))
		build.add_child(b)

	# Bottom-right ability bar (1–8).
	var abilities := HBoxContainer.new()
	abilities.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	abilities.position = Vector2(-360, -44)
	abilities.add_theme_constant_override("separation", 3)
	abilities.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(abilities)
	for i in range(EIGodAbilities.SLOT_COUNT):
		var ab := _make_button(str(i + 1))
		ab.custom_minimum_size = Vector2(40, 36)
		ab.pressed.connect(_arm_ability.bind(i))
		abilities.add_child(ab)
		_ability_btns.append(ab)

	_status_label = _make_label("")
	_status_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_status_label.position = Vector2(-100, 40)
	hud.add_child(_status_label)

	_marquee = EIMarqueeOverlay.new()
	add_child(_marquee)


func _make_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 16)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _make_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(150, 30)
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	return b


func _refresh_hud() -> void:
	if _world == null:
		return
	var eco := _world.player_economy()
	var st := _world.player_state()
	if eco != null:
		for res: int in _res_labels.keys():
			_res_labels[res].text = "%s: %d" % [EILibrary.RESOURCE_NAMES[res], eco.get_amount(res)]
		_pop_label.text = "Pop: %d/%d" % [eco.pop_used, eco.pop_cap]
	if st != null:
		_tier_label.text = "Tier: %s" % _tier_name(st.civ.current_tier)
		# Research label / level-up state.
		var gear: Array = st.civ.gear_for_tier(st.civ.current_tier)
		var done: int = 0
		for c in gear:
			if st.civ.is_researched(c.id):
				done += 1
		_research_btn.text = "Research (%d/%d)" % [done, gear.size()]
		_research_btn.disabled = done >= gear.size()
		_fighter_btn.disabled = st.civ.current_tier < Constants.Rarity.ODD
		if st.civ.leveling:
			_levelup_btn.text = "Leveling… %d%%" % int(st.civ.level_up_fraction() * 100.0)
			_levelup_btn.disabled = true
		else:
			_levelup_btn.text = "Level Up"
			_levelup_btn.disabled = not st.civ.can_start_level_up()
		# Ability buttons.
		for i in range(_ability_btns.size()):
			var btn := _ability_btns[i]
			if not st.god.is_unlocked(i):
				btn.disabled = true
				btn.text = str(i + 1)
			else:
				var cd: float = st.god.cooldown_remaining(i)
				btn.disabled = cd > 0.0
				btn.text = (str(i + 1)) if cd <= 0.0 else ("%ds" % int(ceil(cd)))


func _tier_name(tier: int) -> String:
	match tier:
		Constants.Rarity.COMMON: return "Common"
		Constants.Rarity.ODD: return "Odd"
		Constants.Rarity.RARE: return "Rare"
		_: return "Exotic"


func _on_research_pressed() -> void:
	var st := _world.player_state()
	for c in st.civ.gear_for_tier(st.civ.current_tier):
		if not st.civ.is_researched(c.id):
			if st.try_research(c):
				break
	_refresh_hud()


# ---------------------------------------------------------------------------
# Arming placement / abilities
# ---------------------------------------------------------------------------

func _arm_building(def: EIBuildingDef) -> void:
	_targeter.cancel()
	_selection.clear()
	_placement.arm(def, _world)
	_flash("Placing %s — left-click to build, right-click to cancel" % def.display_name)


func _arm_ability(slot: int) -> void:
	var st := _world.player_state()
	if st == null or not st.god.can_cast(slot):
		return
	_placement.cancel()
	var def := st.god.get_def(slot)
	_targeter.arm(slot, def, _world)
	_flash("%s armed — left-click to cast" % def.display_name)


func _flash(text: String) -> void:
	if _status_label != null:
		_status_label.text = text


# ---------------------------------------------------------------------------
# Input
# ---------------------------------------------------------------------------

## Keyboard shortcuts only (god abilities 1–8). World mouse input is handled in
## _on_world_gui_input on the STOP SubViewportContainer; ESC/back (cancel armed tool, then the
## pause menu) flows through handle_back() from the CyberGIRL. The HUD ability buttons also arm
## abilities, so they stay usable even where the hotkeys' unhandled-input path is unreliable.
func _unhandled_input(event: InputEvent) -> void:
	if _world == null or _end_overlay != null or _pause_overlay != null:
		return
	for i in range(EIGodAbilities.SLOT_COUNT):
		if event.is_action_pressed("ei_ability_%d" % (i + 1)):
			_arm_ability(i)
			get_viewport().set_input_as_handled()
			return


## World (map) mouse input, caught on the STOP SubViewportContainer (see _build_viewport) so the
## parent PanelContainer can't swallow the click. Left/right click + wheel + motion behave exactly
## as before — only the delivery path changed from _unhandled_input to this _gui_input handler.
func _on_world_gui_input(event: InputEvent) -> void:
	if _world == null or _rig == null or _end_overlay != null or _pause_overlay != null:
		return
	var camera := _rig.get_camera()
	var mouse_local: Vector2 = _vp_container.get_local_mouse_position()
	if event is InputEventMouseButton:
		_handle_mouse_button(event, camera, mouse_local)
	elif event is InputEventMouseMotion:
		_handle_mouse_motion(camera, mouse_local)


func _handle_mouse_button(event: InputEventMouseButton, camera: Camera3D, mouse_local: Vector2) -> void:
	if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
		_rig.zoom(-1)
		return
	if event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
		_rig.zoom(1)
		return

	if event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			if _targeter.is_armed():
				_cast_armed_ability(camera, mouse_local)
			elif _placement.is_armed():
				_confirm_placement(camera, mouse_local)
			else:
				_selection.begin(mouse_local)
				_left_dragging = true
		else:
			if _left_dragging:
				_selection.drag(mouse_local)
				_selection.finish(camera, _world.get_units(_world.player_faction))
				_left_dragging = false
				_marquee.active = false
				_marquee.queue_redraw()
	elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		if _targeter.is_armed():
			_targeter.cancel()
		elif _placement.is_armed():
			_placement.cancel()
		else:
			_issue_command(camera, mouse_local)


func _handle_mouse_motion(camera: Camera3D, mouse_local: Vector2) -> void:
	var ground := _ground_at(camera, mouse_local)
	if _left_dragging:
		_selection.drag(mouse_local)
		_marquee.rect = _selection.get_marquee_rect()
		_marquee.active = true
		_marquee.queue_redraw()
	elif _placement.is_armed():
		var afford: bool = _world.player_economy().can_afford(_placement.armed_def.cost)
		_placement.update(ground, afford)
	elif _targeter.is_armed():
		_targeter.update(ground)


## Ray-march the cursor onto the actual terrain surface (terrain is no longer flat).
func _ground_at(camera: Camera3D, mouse_local: Vector2) -> Vector3:
	return WorldPicker.pick_terrain(camera, mouse_local, Callable(_world, "get_height_at"))


func _confirm_placement(camera: Camera3D, mouse_local: Vector2) -> void:
	var ground := _ground_at(camera, mouse_local)
	var afford: bool = _world.player_economy().can_afford(_placement.armed_def.cost)
	_placement.update(ground, afford)
	if not _placement.valid:
		_flash("Cannot build there")
		return
	if not _world.player_economy().spend(_placement.armed_def.cost):
		_flash("Not enough resources")
		return
	_world.place_building(_placement.armed_def, _world.player_faction, true, ground, false)
	_placement.cancel()
	_refresh_hud()


func _cast_armed_ability(camera: Camera3D, mouse_local: Vector2) -> void:
	var ground := _ground_at(camera, mouse_local)
	var st := _world.player_state()
	if st.god.cast(_targeter.armed_slot, _world, ground):
		_flash("")
	_targeter.cancel()
	_refresh_hud()


func _issue_command(camera: Camera3D, mouse_local: Vector2) -> void:
	_selection.prune()
	if _selection.selected.is_empty():
		return
	var ground := _ground_at(camera, mouse_local)
	var target = _pick_target(camera, mouse_local)
	var idx: int = 0
	for u in _selection.selected:
		if not is_instance_valid(u):
			continue
		if target is EIUnit and target.faction != u.faction:
			u.command_attack(target)
		elif target is EIBuilding and target.faction != u.faction:
			u.command_attack(target)
		elif target is EIResourceNode:
			u.command_gather(target)
		else:
			# Spread destinations a little so units don't stack on one point.
			var off := Vector3(float(idx % 4) * 1.2, 0.0, float(idx / 4) * 1.2)
			u.command_move(ground + off)
		idx += 1


## Project enemies/buildings/resource nodes to screen and return the nearest within a px radius.
func _pick_target(camera: Camera3D, mouse_local: Vector2):
	var best = null
	var best_d: float = 32.0
	var candidates: Array = []
	candidates.append_array(_world.get_units(_world.enemy_faction))
	candidates.append_array(_world.get_all_buildings())
	candidates.append_array(_world.get_resource_nodes())
	for c in candidates:
		if not is_instance_valid(c):
			continue
		var wp: Vector3 = c.global_position + Vector3(0.0, 0.6, 0.0)
		if camera.is_position_behind(wp):
			continue
		var sp: Vector2 = camera.unproject_position(wp)
		var d: float = sp.distance_to(mouse_local)
		if d < best_d:
			best_d = d
			best = c
	return best


# ---------------------------------------------------------------------------
# Tick / end
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	if _world == null:
		return
	_hud_dirty_t -= delta
	if _hud_dirty_t <= 0.0:
		_hud_dirty_t = 0.2
		_refresh_hud()


func _on_match_over(player_won: bool) -> void:
	if _end_overlay != null:
		return
	_show_end_overlay(player_won)


func _show_end_overlay(player_won: bool) -> void:
	_ended_won = player_won
	_end_overlay = PanelContainer.new()
	_end_overlay.set_anchors_preset(Control.PRESET_CENTER)
	_end_overlay.position = Vector2(-160, -70)
	_end_overlay.custom_minimum_size = Vector2(320, 140)
	var vb := VBoxContainer.new()
	_end_overlay.add_child(vb)
	var title := _make_label("VICTORY" if player_won else "DEFEAT")
	title.add_theme_font_size_override("font_size", 32)
	title.add_theme_color_override("font_color", Color(0.3, 1.0, 0.4) if player_won else Color(1.0, 0.3, 0.3))
	vb.add_child(title)
	var ret := _make_button("Return to Menu")
	ret.pressed.connect(func(): match_finished.emit(StringName(map.get("id", &"")), player_won))
	vb.add_child(ret)
	add_child(_end_overlay)


## Esc/back hook from the CyberGIRL. A stray ESC must NOT drop the player out of the skirmish:
## it closes an armed tool first, then toggles an in-match pause menu (Resume / Exit Skirmish).
## Only the menu's Exit button (or ESC at the end-of-match screen) actually leaves the match.
func handle_back() -> bool:
	if _end_overlay != null:
		# Match already decided — ESC returns to the Empire Icon menu, like the Return button.
		match_finished.emit(StringName(map.get("id", &"")), _ended_won)
		return true
	if _targeter.is_armed():
		_targeter.cancel()
		_flash("")
		return true
	if _placement.is_armed():
		_placement.cancel()
		_flash("")
		return true
	if _pause_overlay != null:
		_resume_from_pause()
	else:
		_show_pause_menu()
	return true


# ---------------------------------------------------------------------------
# Pause menu (ESC during a live match)
# ---------------------------------------------------------------------------

func _show_pause_menu() -> void:
	if _pause_overlay != null:
		return
	# Freeze the simulation while the menu is up (a true RTS pause). The camera rig and this
	# controller live outside _world, so the menu stays responsive and the view still pans.
	if _world != null:
		_world.process_mode = Node.PROCESS_MODE_DISABLED

	var overlay := Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(overlay)
	_pause_overlay = overlay

	var dim := ColorRect.new()
	dim.color = Color(0.0, 0.0, 0.0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.add_child(dim)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.position = Vector2(-170, -110)
	panel.custom_minimum_size = Vector2(340, 220)
	MenuStyle.apply_popup_panel(panel)
	overlay.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 16)
	panel.add_child(vb)

	var title := _make_label("PAUSED")
	title.add_theme_font_size_override("font_size", 34)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(title)

	var resume := _make_menu_button("Resume")
	resume.pressed.connect(_resume_from_pause)
	vb.add_child(resume)

	var exit := _make_menu_button("Exit Skirmish")
	MenuStyle.style_exit_button(exit)
	exit.pressed.connect(func(): match_finished.emit(StringName(map.get("id", &"")), false))
	vb.add_child(exit)


func _resume_from_pause() -> void:
	if _pause_overlay == null:
		return
	_pause_overlay.queue_free()
	_pause_overlay = null
	if _world != null:
		_world.process_mode = Node.PROCESS_MODE_INHERIT


func _make_menu_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	MenuStyle.style_menu_button(b, 24, 260, 48)
	return b
