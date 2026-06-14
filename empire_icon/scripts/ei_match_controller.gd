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
## Cost labels under buttons, each {label: Label, cost: Callable() -> Dictionary} → text + afford tint.
var _cost_rows: Array[Dictionary] = []
## Build-bar entries {def: EIBuildingDef, button: Button} so faction-themed names refresh after setup.
var _build_entries: Array[Dictionary] = []
## Hover tooltip (unit / resource / building info under the cursor).
var _hover_panel: PanelContainer = null
var _hover_title: Label = null
var _hover_body: Label = null
var _hover_entity = null
## Red placement-ghost error text ("Cannot build on water", "Insufficient resources", …).
var _place_error: Label = null
## Last known world-mouse position (HUD space) for live hover/placement refresh between motion events.
var _last_mouse_local: Vector2 = Vector2.ZERO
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

	# Bottom-left command column. Each entry is a button + a small cost label beneath it.
	var cmd := VBoxContainer.new()
	cmd.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	cmd.position = Vector2(14, -220)
	cmd.add_theme_constant_override("separation", 6)
	cmd.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(cmd)

	_villager_btn = _add_cost_button(cmd, "Spawn Villager", func() -> Dictionary: return EILibrary.VILLAGER_COST)
	_villager_btn.pressed.connect(func(): _world.player_state().try_spawn_villager(); _refresh_hud())
	_fighter_btn = _add_cost_button(cmd, "Recruit Fighter", func() -> Dictionary: return EILibrary.FIGHTER_COST)
	_fighter_btn.pressed.connect(func(): _world.player_state().try_recruit_fighter(); _refresh_hud())
	_research_btn = _add_cost_button(cmd, "Research", Callable(self, "_current_research_cost"))
	_research_btn.pressed.connect(_on_research_pressed)
	_levelup_btn = _add_cost_button(cmd, "Level Up", Callable(self, "_current_levelup_cost"))
	_levelup_btn.pressed.connect(func(): _world.player_state().try_start_level_up(); _refresh_hud())

	# Bottom-center build bar. Each building is a button + cost label; camp/outpost names are themed
	# per faction and filled in on the first refresh (after setup() builds the world).
	var build := HBoxContainer.new()
	build.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	build.position = Vector2(-330, -56)
	build.add_theme_constant_override("separation", 6)
	build.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(build)
	for def: EIBuildingDef in EILibrary.building_defs():
		var entry := VBoxContainer.new()
		entry.add_theme_constant_override("separation", 0)
		# STOP so a click on the cost caption is absorbed rather than falling through to the world.
		entry.mouse_filter = Control.MOUSE_FILTER_STOP
		build.add_child(entry)
		var b := _make_button(def.display_name)
		b.custom_minimum_size = Vector2(124, 30)
		b.pressed.connect(_arm_building.bind(def))
		entry.add_child(b)
		var cl := _make_cost_label()
		entry.add_child(cl)
		_cost_rows.append({"label": cl, "cost": (func() -> Dictionary: return def.cost)})
		_build_entries.append({"def": def, "button": b})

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

	_build_hover_panel(hud)

	# Placement-ghost error text that follows the cursor (only while an invalid build is armed).
	_place_error = _make_label("")
	_place_error.add_theme_color_override("font_color", Color(1.0, 0.4, 0.35))
	_place_error.add_theme_font_size_override("font_size", 15)
	_place_error.visible = false
	hud.add_child(_place_error)

	_marquee = EIMarqueeOverlay.new()
	add_child(_marquee)


## A small cursor-following info panel: title (entity name) + body (HP / activity / amount).
func _build_hover_panel(hud: Control) -> void:
	_hover_panel = PanelContainer.new()
	MenuStyle.apply_popup_panel(_hover_panel)
	_hover_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hover_panel.visible = false
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 1)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hover_panel.add_child(vb)
	_hover_title = Label.new()
	_hover_title.add_theme_font_size_override("font_size", 16)
	_hover_title.add_theme_color_override("font_color", Color(1.0, 0.95, 0.7))
	_hover_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(_hover_title)
	_hover_body = Label.new()
	_hover_body.add_theme_font_size_override("font_size", 13)
	_hover_body.add_theme_color_override("font_color", Color(0.85, 0.88, 0.92))
	_hover_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(_hover_body)
	hud.add_child(_hover_panel)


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


## Small cost caption shown under a button ("60 Food, 20 Metal"); tinted red when unaffordable.
func _make_cost_label() -> Label:
	var l := Label.new()
	l.text = ""
	l.add_theme_font_size_override("font_size", 12)
	l.add_theme_color_override("font_color", Color(0.85, 0.85, 0.6))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Add a [button + cost caption] entry to a column, register the caption for refresh, return the button.
func _add_cost_button(column: VBoxContainer, text: String, cost_getter: Callable) -> Button:
	var entry := VBoxContainer.new()
	entry.add_theme_constant_override("separation", 0)
	# STOP so a click on the cost caption is absorbed rather than falling through to the world.
	entry.mouse_filter = Control.MOUSE_FILTER_STOP
	column.add_child(entry)
	var b := _make_button(text)
	entry.add_child(b)
	var cl := _make_cost_label()
	cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	entry.add_child(cl)
	_cost_rows.append({"label": cl, "cost": cost_getter})
	return b


## Cost to research the next un-researched gear node of the current tier ({} when the tier is done).
func _current_research_cost() -> Dictionary:
	if _world == null:
		return {}
	var st := _world.player_state()
	if st == null:
		return {}
	for c in st.civ.gear_for_tier(st.civ.current_tier):
		if not st.civ.is_researched(c.id):
			return EILibrary.gear_research_cost(c.rarity)
	return {}


## Cost to purchase the advance into the next civ tier ({} at max tier).
func _current_levelup_cost() -> Dictionary:
	if _world == null:
		return {}
	var st := _world.player_state()
	if st == null:
		return {}
	var target: int = EILibrary.next_tier(st.civ.current_tier)
	if target < 0:
		return {}
	return EILibrary.LEVEL_UP_COST.get(target, {})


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

	_refresh_costs(eco)
	_refresh_build_names()


## Update every button's cost caption text + affordability tint (red when unaffordable).
func _refresh_costs(eco: EIEconomy) -> void:
	for row: Dictionary in _cost_rows:
		var label: Label = row["label"]
		var getter: Callable = row["cost"]
		var cost: Dictionary = getter.call()
		if cost.is_empty():
			label.text = "—"
			label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
			continue
		label.text = EILibrary.format_cost(cost)
		var afford: bool = eco != null and eco.can_afford(cost)
		label.add_theme_color_override("font_color", Color(0.85, 0.85, 0.6) if afford else Color(1.0, 0.45, 0.4))


## Fill in faction-themed build-button names (camp/outpost) once the world (and faction) exist.
func _refresh_build_names() -> void:
	if _world == null:
		return
	for entry: Dictionary in _build_entries:
		var def: EIBuildingDef = entry["def"]
		var button: Button = entry["button"]
		button.text = EILibrary.display_name_for(def, _world.player_faction)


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
	_hide_hover()
	_placement.arm(def, _world)
	_flash("Placing %s — left-click to build, right-click to cancel" % EILibrary.display_name_for(def, _world.player_faction))


func _arm_ability(slot: int) -> void:
	var st := _world.player_state()
	if st == null or not st.god.can_cast(slot):
		return
	_placement.cancel()
	_hide_place_error()
	_hide_hover()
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
				_hide_hover()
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
			_hide_place_error()
		else:
			_issue_command(camera, mouse_local)


func _handle_mouse_motion(camera: Camera3D, mouse_local: Vector2) -> void:
	_last_mouse_local = mouse_local
	var ground := _ground_at(camera, mouse_local)
	if _left_dragging:
		_selection.drag(mouse_local)
		_marquee.rect = _selection.get_marquee_rect()
		_marquee.active = true
		_marquee.queue_redraw()
		_hide_hover()
	elif _placement.is_armed():
		var afford: bool = _world.player_economy().can_afford(_placement.armed_def.cost)
		_placement.update(ground, afford)
		_update_place_error(mouse_local)
		_hide_hover()
	elif _targeter.is_armed():
		_targeter.update(ground)
		_hide_hover()
	else:
		_update_hover(camera, mouse_local)


# ---------------------------------------------------------------------------
# Hover tooltip + placement error
# ---------------------------------------------------------------------------

func _update_hover(camera: Camera3D, mouse_local: Vector2) -> void:
	var e = _hover_pick(camera, mouse_local)
	_hover_entity = e
	if e == null:
		_hide_hover()
		return
	_refresh_hover_text()
	_hover_panel.visible = true
	_position_hover(mouse_local)


func _hide_hover() -> void:
	_hover_entity = null
	if _hover_panel != null:
		_hover_panel.visible = false


## Nearest visible unit / building / resource node to the cursor (within a px radius), for the tooltip.
func _hover_pick(camera: Camera3D, mouse_local: Vector2):
	var best = null
	var best_d: float = 36.0
	var candidates: Array = []
	candidates.append_array(_world.get_units(_world.player_faction))
	candidates.append_array(_world.get_units(_world.enemy_faction))
	candidates.append_array(_world.get_all_buildings())
	candidates.append_array(_world.get_resource_nodes())
	for c in candidates:
		if not is_instance_valid(c) or not c.visible:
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


func _refresh_hover_text() -> void:
	var e = _hover_entity
	if e == null or not is_instance_valid(e):
		_hide_hover()
		return
	if e is EIUnit:
		_hover_title.text = e.display_name()
		var lines: PackedStringArray = PackedStringArray()
		lines.append("HP: %d/%d" % [maxi(e.current_hp, 0), e.max_hp])
		lines.append(e.activity_text())
		var carry: String = e.carry_text()
		if carry != "":
			lines.append(carry)
		_hover_body.text = "\n".join(lines)
	elif e is EIResourceNode:
		_hover_title.text = e.resource_name()
		_hover_body.text = "Remaining: %d" % e.amount_left()
	elif e is EIBuilding:
		_hover_title.text = EILibrary.display_name_for(e.def, e.faction)
		var blines: PackedStringArray = PackedStringArray()
		blines.append("HP: %d/%d" % [maxi(e.current_hp, 0), e.max_hp])
		if e.under_construction:
			blines.append("Under construction")
		elif e.garrison_kind() != EIBuildingDef.Garrison.NONE:
			blines.append("Garrison: %d/%d" % [e.garrison_count(), e.garrison_capacity()])
		_hover_body.text = "\n".join(blines)
	else:
		_hide_hover()


func _position_hover(mouse_local: Vector2) -> void:
	_hover_panel.reset_size()
	var sz: Vector2 = _hover_panel.size
	var vp: Vector2 = get_viewport_rect().size
	var p: Vector2 = mouse_local + Vector2(18.0, 18.0)
	p.x = clampf(p.x, 0.0, maxf(0.0, vp.x - sz.x))
	p.y = clampf(p.y, 0.0, maxf(0.0, vp.y - sz.y))
	_hover_panel.position = p


func _update_place_error(mouse_local: Vector2) -> void:
	if _place_error == null:
		return
	if not _placement.is_armed() or _placement.valid or _placement.reason == "":
		_place_error.visible = false
		return
	_place_error.text = _placement.reason
	_place_error.visible = true
	_place_error.position = mouse_local + Vector2(18.0, -30.0)


## Ray-march the cursor onto the actual terrain surface (terrain is no longer flat).
func _ground_at(camera: Camera3D, mouse_local: Vector2) -> Vector3:
	return WorldPicker.pick_terrain(camera, mouse_local, Callable(_world, "get_height_at"))


func _confirm_placement(camera: Camera3D, mouse_local: Vector2) -> void:
	var ground := _ground_at(camera, mouse_local)
	var afford: bool = _world.player_economy().can_afford(_placement.armed_def.cost)
	_placement.update(ground, afford)
	if not _placement.valid:
		_flash(_placement.reason if _placement.reason != "" else "Cannot build there")
		return
	if not _world.player_economy().spend(_placement.armed_def.cost):
		_flash("Insufficient resources")
		return
	_world.place_building(_placement.armed_def, _world.player_faction, true, ground, false)
	_placement.cancel()
	_hide_place_error()
	_flash("")
	_refresh_hud()


func _hide_place_error() -> void:
	if _place_error != null:
		_place_error.visible = false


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

	# Feedback: highlight a harvest target + float its resource name.
	if target is EIResourceNode:
		target.flash_highlight()
		_world.spawn_floating_text(target.global_position + Vector3(0.0, 1.8, 0.0),
			target.resource_name(), EILibrary.RESOURCE_COLORS.get(target.resource_type, Color.WHITE))

	var idx: int = 0
	var garrisoned_any: bool = false
	var to_remove: Array = []
	for u in _selection.selected:
		if not is_instance_valid(u):
			continue
		if target is EIUnit and target.faction != u.faction:
			u.command_attack(target)
		elif target is EIBuilding and target.faction != u.faction:
			u.command_attack(target)
		elif target is EIBuilding and target.faction == u.faction and target.garrison_kind() != EIBuildingDef.Garrison.NONE:
			# Right-click a friendly outpost/farm → garrison (fighters man outposts, villagers farms).
			if target.garrison(u):
				to_remove.append(u)
				garrisoned_any = true
			else:
				u.command_move(target.global_position)
		elif target is EIResourceNode:
			u.command_gather(target)
		else:
			# Spread destinations a little so units don't stack on one point.
			var off := Vector3(float(idx % 4) * 1.2, 0.0, float(idx / 4) * 1.2)
			u.command_move(ground + off)
		idx += 1

	for u in to_remove:
		_selection.selected.erase(u)
	if garrisoned_any and target is EIBuilding:
		_world.spawn_floating_text(target.global_position + Vector3(0.0, 2.2, 0.0), "Garrisoned", Color(0.6, 1.0, 0.7))


## Project visible enemies/buildings/resource nodes to screen and return the nearest within a px
## radius. Friendly buildings are included so a right-click can garrison them; fogged/garrisoned
## entities are skipped (you can't target what you can't see).
func _pick_target(camera: Camera3D, mouse_local: Vector2):
	var best = null
	var best_d: float = 32.0
	var candidates: Array = []
	candidates.append_array(_world.get_units(_world.enemy_faction))
	candidates.append_array(_world.get_all_buildings())
	candidates.append_array(_world.get_resource_nodes())
	for c in candidates:
		if not is_instance_valid(c) or not c.visible:
			continue
		if c is EIUnit and not c.is_targetable():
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

	# Live-refresh the hover tooltip (amounts/HP change while the cursor sits still); drop it if the
	# entity died or slipped into fog.
	if _hover_entity != null:
		if not is_instance_valid(_hover_entity) or not _hover_entity.visible:
			_hide_hover()
		else:
			_refresh_hover_text()
			_position_hover(_last_mouse_local)

	# Keep the placement ghost + error text current as resources tick in while the cursor is still.
	if _placement.is_armed():
		var afford: bool = _world.player_economy().can_afford(_placement.armed_def.cost)
		_placement.update(_placement.ground_pos, afford)
		_update_place_error(_last_mouse_local)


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
		_hide_place_error()
		_flash("")
		return true
	if _pause_overlay != null:
		_resume_from_pause()
	else:
		_hide_hover()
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
