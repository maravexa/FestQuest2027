## EIMatchController — the Empire Icon match: builds a nested SubViewport (own_world_3d) holding
## the 3D field + RTSCameraRig, draws the HUD over it, and routes all RTS input (box-select,
## right-click commands, building placement, god abilities on 1–8). Reports match_finished.
##
## The scene tree is built in code (the editor isn't available to author a complex .tscn safely),
## so ei_match.tscn is just a bare Control with this script attached.
class_name EIMatchController
extends Control

signal match_finished(map_id: StringName, won: bool)
signal setup_failed(message: String)
const Session = preload("res://empire_icon/scripts/persistence/ei_session_coordinator.gd")

## Height of the shared combat-log top bar; the resource-readout strip sits just below it.
const COMBAT_LOG_BAR_HEIGHT: float = 34.0


var config: Dictionary = {}
var map: Dictionary = {}

var _hud: Control = null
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

## The bottom command bar (build grid · resources · profile · research/level-up · ability grid + the
## build-button details popup) is the EIHud component; the controller owns the reference, builds it in
## _build_hud, sets its world in setup(), and drives refresh(). The IDLE button lives on the HUD; the
## controller-side _on_idle_villager_pressed (wired in as a callback) does the camera + selection jump.
var _hud_component: EIHud = null

var _status_label: Label = null
var _end_overlay: Control = null
## Shared in-match top bar + combat log (elapsed-time stamps, Exit button, chat + DevCheats console).
var _combat_log: CombatLogController = null
## Hover / selection preview panel (unit / resource / building info under the cursor). Doubles as the
## left-click popup: clicking a unit or resource PINS it to that entity (_pinned_entity) until the
## unit is deselected / the resource is clicked away. Carries the asset's portrait in its top-left.
var _hover_card: HoverInfoCard = null
## The entity the portrait texture was last built for, so the per-frame text refresh doesn't rebuild
## the (atlas-cropped) portrait every tick — only when the previewed entity actually changes.
var _hover_portrait_for = null
## Portrait resolved for _hover_portrait_for, so the per-tick header refresh does not re-crop it.
var _hover_portrait_texture: Texture2D = null

var _hover_entity = null
## When set, the preview panel is PINNED to this entity (a single-selected unit or a clicked resource)
## and stays shown — locked beside the entity, not following the cursor — until it is deselected /
## cleared. null = ordinary transient hover. (Buildings/ships use their own action popups instead.)
var _pinned_entity = null
## Cached solid-color portrait swatches for resource nodes / guild fallbacks (keyed by a small int).
var _swatch_cache: Dictionary = {}
## The building currently showing its faction-colored perimeter border because the cursor is over it
## (null when none). Cleared/reassigned by _set_hover_perimeter; bypassed while placing (all show then).
var _perimeter_hover = null  # EIBuilding
## The left-click action popup for a friendly building or a selected ship (EIBuildingPanel). It owns its
## own popup state + content; the controller just opens / ticks / closes it (extracted from here).
var _building_panel: EIBuildingPanel = null
## The in-match research tree popup (EIResearchPopup), opened from the bottom-bar / CC "Research" button.
var _research_popup: EIResearchPopup = null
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
## The loading veil shown while the world streams in; exit is blocked while _building is true.
var _loading_veil: EILoadingVeil = null
var _building: bool = false
var _touch_controls: Control
var _cursor_marker: Label
var _controller_cursor: bool = false
var _device_select_dragging := false
var _window_focused: bool = true
var _require_neutral: bool = false
var _run_receipt: Dictionary = {}
var _settlement: Dictionary = {}
var _session: RefCounted
var _setup_profile := ""
var _setup_cancelled := false
var _profile_suspended := false
var _cancel_consumed_frame: int = -1


# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_viewport()
	_build_hud()
	tree_exiting.connect(_close_session)
	ProfileMgr.profile_switched.connect(_on_session_profile_switched)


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
	_setup_profile = str(ProfileMgr.get_profile_id())
	var loaded: Dictionary = cfg.get("recovery", {})
	if not loaded.is_empty():
		var valid: Dictionary = Session.validate_loaded(loaded)
		if not valid.ok:
			_abort_setup(str(valid.error))
			return
		config = loaded.session.context.config.duplicate(true)
		_run_receipt = loaded.session.context.receipt.duplicate(true)
		var heroes: Array = []
		for id: String in config.hero_deck: heroes.append(CardDatabase.get_card(StringName(id)))
		config.hero_deck = heroes
	else:
		config = cfg.duplicate()
		EmpireIconSaveManager.set_faction(int(cfg.get("player_faction", Constants.GuildFaction.IMPERIAL_LEGION)))
		config["hero_deck"] = EmpireIconSaveManager.resolve_roster()
		var practice: bool = bool(cfg.get("practice", false)) or int(cfg.get("player_faction", Constants.GuildFaction.IMPERIAL_LEGION)) not in EILibrary.S25_GUILDS
		for enemy: Variant in cfg.get("enemy_factions", [cfg.get("enemy_faction", Constants.GuildFaction.SHADOW_LEGION)]):
			if int(enemy) not in EILibrary.S25_GUILDS: practice = true
		_run_receipt = EmpireIconSaveManager.begin_run(StringName(cfg.get("map_id", &"")), practice)
	map = EILibrary.get_map(StringName(config.get("map_id", &"ei_m1_twin_harbors")))
	if map.is_empty():
		_abort_setup("The Empire map is unavailable. Recovery files have been preserved.")
		return

	_world = EIWorld.new()
	_vp.add_child(_world)
	_rig = RTSCameraRig.new()
	_rig.self_drive = false
	# Hold SHIFT to free WASD/Q/E for the bottom-bar building hotkeys (Shift+key) without the camera
	# also panning/rotating on those keys.
	_rig.suspend_keys_on_shift = true
	_vp.add_child(_rig)

	_world.match_over.connect(_on_match_over)

	# The left-click action popup is a standalone component (EIBuildingPanel): give it the world + HUD, a
	# camera getter (so it positions itself beside the entity), and a callback to refresh the bottom bar
	# after an action. Created before the first await so _process never sees world != null with a null panel.
	_building_panel = EIBuildingPanel.new()
	_building_panel.reserved_height = func() -> float: return _hud_component.reserved_height
	_building_panel.setup(_world, _hud, func() -> Camera3D: return _rig.get_camera() if _rig != null else null, _refresh_hud, _open_research)

	# The in-match research tree popup is its own overlay component (read-only EIResearchTreeCanvas). The
	# bottom-bar and command-center "Research" buttons both open it via the _open_research callable.
	_research_popup = EIResearchPopup.new()
	_research_popup.on_changed = _refresh_hud
	_hud.add_child(_research_popup)
	if _hud_component != null:
		_hud_component.set_open_research(_open_research)

	# The bottom command bar (EIHud) was built in _build_hud (before the world existed); give it the world
	# now so its refresh() can read the economy / faction state.
	if _hud_component != null:
		_hud_component.world = _world

	# Build the world behind a loading veil. The world's resource scatter is planned on a background
	# thread and instantiated across frames, so the veil's spinner animates instead of freezing.
	# Exit is blocked (handle_back is a no-op) while _building, so the world can't be torn down
	# out from under the still-running build.
	_building = true
	_loading_veil = EILoadingVeil.new()
	add_child(_loading_veil)
	await _loading_veil.fade_in()
	if not _setup_active():
		_abort_setup("The profile changed while the Empire world was loading.")
		return
	if not loaded.is_empty():
		var restored: Dictionary = await _world.restore_state(loaded.session.payload)
		if not _setup_active():
			_abort_setup("The profile changed while Empire recovery was loading.")
			return
		if not bool(restored.get("ok", false)):
			_abort_setup(str(restored.get("error", "Empire world could not be restored. Recovery files have been preserved.")))
			return
		if not Session.loaded_is_current(loaded):
			_abort_setup("Empire recovery changed while loading. Reopen Play to retry.")
			return
		var adopted: Dictionary = EmpireIconSaveManager.adopt_session_receipt(_run_receipt, loaded.session.context.get("terminal", {}))
		if not adopted.ok:
			_abort_setup(str(adopted.error))
			return
	else:
		var enemy_factions: Array = config.get("enemy_factions", [int(config.get("enemy_faction", Constants.GuildFaction.SHADOW_LEGION))])
		var ai_personalities: Array = config.get("ai_personalities", [int(config.get("ai_personality", Constants.AIPersonalityMode.ATTRITION))])
		config.enemy_factions = enemy_factions
		config.ai_personalities = ai_personalities
		await _world.build_match(map, int(config.get("player_faction", Constants.GuildFaction.IMPERIAL_LEGION)), enemy_factions, config.get("hero_deck", []), ai_personalities)
	if not _setup_active():
		_abort_setup("The profile changed while the Empire world was loading.")
		return
	config.hero_deck = _world.player_state()._hero_deck.duplicate()
	_session = Session.new()
	_session.checkpoint_write_failed.connect(func(message: String) -> void: _flash(message))
	if not _session.attach(_world, config, _run_receipt, loaded):
		_abort_setup(_session.last_error)
		return
	if loaded.is_empty() and not _session.checkpoint():
		_abort_setup(_session.last_error)
		return

	_rig.bounds_half = _world.half_size
	# hq is the untyped EIBuilding cross-reference on EIFactionState (see `var hq = null`
	# there); use `=` rather than `:=` so the type isn't inferred from an untyped value.
	var hq = _world.player_state().hq
	if hq != null:
		_rig.set_focus(hq.global_position)
	_refresh_hud()

	# Keep _building true through the reveal so the match can't be exited (and freed) mid fade-out,
	# which would resume this coroutine on a freed node. Cleared once the veil is gone.
	await _loading_veil.fade_out()
	if not _setup_active():
		_abort_setup("The profile changed while the Empire world was loading.")
		return
	_loading_veil.queue_free()
	_loading_veil = null
	_building = false
	load("res://shared/util/mini_game_renderer_settings.gd").attach(_world, _vp, &"empire")
	var presenter := preload("res://empire_icon/scripts/ui/ei_battle_presenter.gd").new()
	_world._content_root.add_child(presenter)
	_world.presenter = presenter
	presenter.configure(_world)
	presenter.on_match_started()
	if _session.context.has("terminal"):
		_show_end_overlay(bool(_session.context.terminal.won))
	elif not _window_focused:
		_show_pause_menu()
	else:
		_world.simulation_enabled = true

func _setup_active() -> bool:
	return not _setup_cancelled and is_inside_tree() and not is_queued_for_deletion() and ProfileMgr.has_profile() and str(ProfileMgr.get_profile_id()) == _setup_profile

func _abort_setup(message: String) -> void:
	_building = false
	if _world != null: _world.simulation_enabled = false
	_close_session()
	setup_failed.emit(message)

func _on_session_profile_switched(_profile_id: String, _username: String) -> void:
	if _setup_profile.is_empty() or _setup_active(): return
	_profile_suspended = true
	if _building: _setup_cancelled = true
	if _world != null: _world.simulation_enabled = false
	_reset_device_input()
	if not _building and _end_overlay == null: _show_pause_menu()

func _close_session() -> void:
	if _session != null: _session.close()



# ---------------------------------------------------------------------------
# HUD
# ---------------------------------------------------------------------------

func _build_hud() -> void:
	var hud := Control.new()
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(hud)
	_hud = hud

	# Shared top bar + combat log across the very top: elapsed-time-stamped event log, chat + the
	# Empire-Icon-filtered DevCheats console, and the always-present Exit (X) that opens the same
	# pause / quit prompt as Esc (routed through handle_back). Created first; the resource readout
	# sits on its own strip just below it.
	_combat_log = CombatLogController.new()
	_combat_log.time_mode = CombatLogController.TimeMode.ELAPSED
	_combat_log.game_context = DevCheats.Game.EMPIRE_ICON
	_combat_log.anchor_left = 0.0
	_combat_log.anchor_right = 1.0
	_combat_log.anchor_top = 0.0
	_combat_log.anchor_bottom = 0.0
	_combat_log.offset_left = 0.0
	_combat_log.offset_right = 0.0
	_combat_log.offset_top = 0.0
	_combat_log.offset_bottom = COMBAT_LOG_BAR_HEIGHT
	_combat_log.exit_requested.connect(func() -> void: handle_back())
	_combat_log.command_submitted.connect(_on_combat_log_command)
	_combat_log.dev_command_executed.connect(func(_command: String) -> void:
		EmpireIconSaveManager.mark_run_assisted(_run_receipt))
	hud.add_child(_combat_log)

	# The thick bottom command bar (build grid · center cluster · god-ability grid) is its own component
	# (EIHud), built into this HUD root. The controller injects the actions that touch its own state —
	# arm a building placement / a god ability, jump to the next idle villager — and sets its world in
	# setup() once it exists. The HUD drives research / level-up through the shared EICivCommands.
	_hud_component = EIHud.new()
	_hud_component.setup(hud, _arm_building, _arm_ability, _on_idle_villager_pressed)
	_hud_component.build()
	_hud_component.layout_changed.connect(_layout_touch_controls)

	_status_label = EIWidgets.make_label("")
	_status_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_status_label.position = Vector2(-100, COMBAT_LOG_BAR_HEIGHT + 44.0)
	hud.add_child(_status_label)

	_build_hover_card(hud)

	# Placement-ghost error text that follows the cursor (only while an invalid build is armed).
	_place_error = EIWidgets.make_label("")
	_place_error.add_theme_color_override("font_color", Color(1.0, 0.4, 0.35))
	_place_error.add_theme_font_size_override("font_size", 15)
	_place_error.visible = false
	hud.add_child(_place_error)

	# (The match title and the top-right Exit button now live on the shared combat-log top bar created
	# above; its X routes through handle_back() to the same Resume / Exit Skirmish pause prompt.)

	_cursor_marker = Label.new()
	_cursor_marker.text = "⊕"
	_cursor_marker.add_theme_font_size_override("font_size", 28)
	_cursor_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cursor_marker.visible = false
	hud.add_child(_cursor_marker)
	_touch_controls = load("res://shared/ui/gameplay_touch_controls.gd").new()
	_touch_controls.overlay_toggle = true
	add_child(_touch_controls)
	var move_actions: Array[StringName] = [&"ei_pan_left", &"ei_pan_right", &"ei_pan_up", &"ei_pan_down"]
	var aim_actions: Array[StringName] = [&"ei_cursor_left", &"ei_cursor_right", &"ei_cursor_up", &"ei_cursor_down"]
	_touch_controls.gui_exclusion = func(point: Vector2) -> bool:
		return _building_panel != null and _building_panel.contains_viewport_point(point)
	_touch_controls.setup(
		move_actions,
		{&"ei_select": "Select", &"ei_command": "Command", &"ei_cancel": "Cancel",
		 &"ei_select_next": "Next", &"ei_zoom_in": "+", &"ei_zoom_out": "−",
		 &"ei_rotate_left": "↶", &"ei_rotate_right": "↷"},
		aim_actions)
	_layout_touch_controls()
	resized.connect(_layout_touch_controls)

	_marquee = EIMarqueeOverlay.new()
	add_child(_marquee)

	# Attach the combat log's expandable panel over the match and open it with a start line.
	_combat_log.attach_overlay(self, COMBAT_LOG_BAR_HEIGHT)
	_combat_log.add_event("Skirmish started.", "normal", "match")


## The cursor-following info panel, also used (pinned) as the left-click popup for units/resources. A
## portrait of the asset sits in the TOP-LEFT, with the title + body (HP / activity / amount) beside it.
func _build_hover_card(hud: Control) -> void:
	# The shared hover card (portrait + title + body) — see HoverInfoCard for what this replaced.
	_hover_card = HoverInfoCard.new()
	_hover_card.visible = false
	hud.add_child(_hover_card)


## Refresh the bottom command bar (resource readout, civ buttons, idle count, ability bar, build costs).
## Delegates to the EIHud component; kept as a thin method so the existing callers (_process, the panel's
## on-action callback, setup) need no change.
func _refresh_hud() -> void:
	if _hud_component != null:
		_hud_component.refresh()


## Open the in-match research tree popup (from the bottom-bar / command-center "Research" button).
func _open_research() -> void:
	if _research_popup != null and _world != null:
		_building_panel.close()
		_research_popup.open(_world)


## Idle Villager button: jump the camera + selection to the idle villager nearest the current view,
## stepping to the next-nearest on a repeat press, so the player can quickly put idle workers to work.
func _on_idle_villager_pressed() -> void:
	if _world == null or _rig == null:
		return
	var idle: Array = _world.get_idle_villagers(_world.player_faction)
	if idle.is_empty():
		return
	var cam: Camera3D = _rig.get_camera()
	var focus: Vector3 = cam.global_position if cam != null else Vector3.ZERO
	idle.sort_custom(func(a, b) -> bool:
		return a.global_position.distance_squared_to(focus) < b.global_position.distance_squared_to(focus))
	# If the nearest is already the (only) selected unit, step to the next so repeats cycle through.
	var pick = idle[0]
	if idle.size() > 1 and _selection.selected.size() == 1 and _selection.selected[0] == idle[0]:
		pick = idle[1]
	if not is_instance_valid(pick):
		return
	_building_panel.close()
	_hide_hover()
	_selection.select_only(pick)
	_rig.set_focus(pick.global_position)
	# Single unit now selected → open its action popup (same as a single-click selection).
	_set_pinned(null)
	_building_panel.open_unit(pick)


# ---------------------------------------------------------------------------
# Arming placement / abilities
# ---------------------------------------------------------------------------

func _arm_building(def: EIBuildingDef) -> void:
	_targeter.cancel()
	_selection.clear()
	_hide_hover()
	if _hud_component != null:
		_hud_component.hide_build_detail()
	_building_panel.close()
	_placement.arm(def, _world)
	# While placing, reveal every building's faction-colored keep-out border so the player can see spacing.
	_set_all_perimeters(true)
	_flash("Placing %s — left-click to build, right-click to cancel" % EILibrary.display_name_for(def, _world.player_faction))


func _arm_ability(slot: int) -> void:
	var st := _world.player_state()
	if st == null or not st.god.can_cast(slot):
		return
	_disarm_placement()
	_hide_hover()
	_building_panel.close()
	var def := st.god.get_def(slot)
	_targeter.arm(slot, def, _world)
	_flash("%s armed — left-click to cast" % def.display_name)


func _flash(text: String) -> void:
	if _status_label != null:
		_status_label.text = text
	# Mirror status flashes into the combat log so the skirmish keeps a timestamped event trail.
	if _combat_log != null and not text.strip_edges().is_empty():
		_combat_log.add_event(text, "combat", "status")

## The combat log already ran any shared DevCheats cheat and /clear itself; Empire Icon has no extra
## commands, so anything emitted here is an unknown command.
func _on_combat_log_command(command: String) -> void:
	if _combat_log != null:
		_combat_log.add_event("unknown command \"/%s\". Type /help for the list." % command, "warning", "dev")


# ---------------------------------------------------------------------------
# Input
# ---------------------------------------------------------------------------

## TAB toggles the combat-log dropdown and NEVER cycles UI focus in skirmish mode. Handled in _input
## (which runs BEFORE the viewport's focus navigation) and consumed, so Tab can't tab through the HUD
## buttons regardless of their focus mode. While typing in the chat box it is just swallowed (so Tab
## there does nothing odd) rather than toggling the log.
func _input(event: InputEvent) -> void:
	if _world != null and event.is_action_pressed("ei_cancel"):
		_cancel_consumed_frame = Engine.get_process_frames()
		handle_back()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_TAB:
		if not (get_viewport().gui_get_focus_owner() is LineEdit) and _combat_log != null:
			_combat_log.toggle_expanded()
		get_viewport().set_input_as_handled()


## Keyboard shortcuts: god abilities 1–8, and the SHIFT+key building hotkeys (the camera ignores
## WASD/Q/E while SHIFT is held — see RTSCameraRig.suspend_keys_on_shift — so they don't collide).
## World mouse input is handled in _on_world_gui_input on the STOP SubViewportContainer; ESC/back
## flows through handle_back() from the CyberGIRL. The HUD buttons also arm everything, so they stay
## usable even where the hotkeys' unhandled-input path is unreliable.
func _unhandled_input(event: InputEvent) -> void:
	if not _gameplay_input_enabled():
		return
	for i in range(EIGodAbilities.SLOT_COUNT):
		if event.is_action_pressed("ei_ability_%d" % (i + 1)):
			_arm_ability(i)
			get_viewport().set_input_as_handled()
			return
	# Building hotkeys: SHIFT + Q/W/E/R/A/S/D/F (the 8th, F, is the IDLE finder).
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo and ke.shift_pressed:
			for spec: Dictionary in EIHud.BUILDING_GRID:
				if ke.keycode == EIHud.grid_hotkey(spec["id"]):
					if spec["id"] == &"_idle":
						_on_idle_villager_pressed()
					else:
						_arm_building(EILibrary.building_def(spec["id"]))
					get_viewport().set_input_as_handled()
					return


## World (map) mouse input, caught on the STOP SubViewportContainer (see _build_viewport) so the
## parent PanelContainer can't swallow the click. Left/right click + wheel + motion behave exactly
## as before — only the delivery path changed from _unhandled_input to this _gui_input handler.
func _on_world_gui_input(event: InputEvent) -> void:
	if not _gameplay_input_enabled():
		return
	# Godot sends an emulated mouse event ahead of the actual finger event. GUI
	# buttons still see it, but the world must act only on the real touch or mouse.
	if event is InputEventMouse and event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	var camera := _rig.get_camera()
	var mouse_local: Vector2 = _vp_container.get_local_mouse_position()
	if event is InputEventScreenTouch and event.pressed:
		_last_mouse_local = event.position
		_controller_cursor = true
		var focus_owner: Control = get_viewport().gui_get_focus_owner()
		if focus_owner != null: focus_owner.release_focus()
		_handle_mouse_motion(camera, _last_mouse_local)
		if _selection.selected.is_empty() or _targeter.is_armed() or _placement.is_armed():
			_activate_at_cursor(false)
	elif event is InputEventMouseButton:
		_controller_cursor = false
		_last_mouse_local = mouse_local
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
				_building_panel.close()
				_hide_hover()
				_selection.begin(mouse_local)
				_left_dragging = true
		else:
			if _left_dragging:
				_selection.drag(mouse_local)
				var was_click: bool = _selection.marquee_start.distance_to(_selection.marquee_end) <= EISelection.CLICK_THRESHOLD
				_selection.finish(camera, _world.get_units(_world.player_faction))
				_left_dragging = false
				_marquee.active = false
				_marquee.queue_redraw()
				var sel: Array = _selection.selected
				# A single selected ship opens its command popup (Fish / garrison roster).
				if sel.size() == 1 and sel[0] is EIUnit and sel[0].is_ship:
					_set_pinned(null)
					_building_panel.open_ship(sel[0])
				# A single selected LAND unit opens its action popup (level / XP / kills / harvested +
				# Rename), rarity-bordered by its level — replacing the old non-interactive pinned preview.
				elif sel.size() == 1 and sel[0] is EIUnit:
					_set_pinned(null)
					_building_panel.open_unit(sel[0])
				# A click that grabbed no unit → a friendly building opens its popup; else a resource node
				# pins its preview; else clear any pin.
				elif was_click and sel.is_empty():
					var b = _pick_friendly_building(camera, mouse_local)
					if b != null:
						_set_pinned(null)
						_building_panel.open_building(b)
					else:
						_set_pinned(_pick_resource(camera, mouse_local))
				else:
					_set_pinned(null)
	elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		if _targeter.is_armed():
			_targeter.cancel()
		elif _placement.is_armed():
			_disarm_placement()
		elif _building_panel.panel_building() != null and _building_panel.panel_building().produces_units():
			# A producer building's popup is open → right-click sets its rally point (popup stays open).
			_building_panel.panel_building().set_rally_point(_ground_at(camera, mouse_local))
			_flash("Rally point set")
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
	# While a unit/resource preview is PINNED (left-clicked), it owns the panel until deselected — don't
	# let a passing hover steal it.
	if _pinned_entity != null and is_instance_valid(_pinned_entity):
		return
	var e = _hover_pick(camera, mouse_local)
	_hover_entity = e
	# Light up the hovered building's faction-colored perimeter border (cleared when off a building).
	_set_hover_perimeter(e if e is EIBuilding else null)
	if e == null:
		_hide_hover()
		return
	_refresh_hover_text()
	_hover_card.visible = true
	_position_hover(mouse_local)


func _hide_hover() -> void:
	_hover_entity = null
	_pinned_entity = null
	_hover_portrait_for = null
	if _hover_card != null:
		_hover_card.visible = false
	_set_hover_perimeter(null)


## Pin the preview panel to `entity` (a single-selected land unit or a clicked resource) so it stays
## shown — locked beside the entity — until cleared. The pinned panel IS the hover preview (same panel,
## same content + portrait). Passing null clears the pin and hides the panel.
func _set_pinned(entity) -> void:
	if entity == null or not is_instance_valid(entity):
		_hide_hover()
		return
	_pinned_entity = entity
	_hover_entity = entity
	_refresh_hover_text()
	if _hover_card != null:
		_hover_card.visible = true
	_position_panel_for_pinned()


## Position the PINNED preview beside its entity (projected to screen), not at the cursor.
func _position_panel_for_pinned() -> void:
	if _hover_card == null or _pinned_entity == null or not is_instance_valid(_pinned_entity) or _rig == null:
		return
	var cam: Camera3D = _rig.get_camera()
	if cam == null:
		return
	_hover_card.reset_size()
	var sz: Vector2 = _hover_card.size
	var vp: Vector2 = get_viewport_rect().size
	var wp: Vector3 = _pinned_entity.global_position + Vector3(0.0, 1.0, 0.0)
	var p := Vector2(vp.x - sz.x - 16.0, 80.0)
	if not cam.is_position_behind(wp):
		p = cam.unproject_position(wp) + Vector2(20.0, -sz.y * 0.5)
	p.x = clampf(p.x, 8.0, maxf(8.0, vp.x - sz.x - 8.0))
	p.y = clampf(p.y, 8.0, maxf(8.0, vp.y - sz.y - 8.0))
	_hover_card.position = p


## The portrait texture for a previewed asset (item 10): a unit's focus-cropped card art (ship → its
## pictograph), a building's pictograph, or a resource's color swatch. null when none applies.
func _entity_portrait_texture(e) -> Texture2D:
	if e is EIUnit:
		if e.is_ship:
			return EIBuildingIcon.ship_texture(e.ship_def, e.faction) if e.ship_def != null else _guild_swatch_texture(e.faction)
		if e.definition != null:
			var src: Texture2D = CardDatabase.get_card_texture(e.definition.id)
			if src != null:
				return ArtFocus.make_atlas(src, e.definition.art_focus, 1.0)
		return _guild_swatch_texture(e.faction)
	if e is EIResourceNode:
		return _resource_swatch_texture(e.resource_type)
	if e is EIBuilding:
		return EIBuildingIcon.building_texture(e.def, e.faction)
	return null


## A cached solid-color square texture in a resource's readout color (the resource "profile pic").
func _resource_swatch_texture(res: int) -> Texture2D:
	if _swatch_cache.has(res):
		return _swatch_cache[res]
	var tex := _solid_swatch(EILibrary.RESOURCE_COLORS.get(res, Color(0.6, 0.6, 0.6)))
	_swatch_cache[res] = tex
	return tex


## A cached solid-color square texture in a faction's fill color (fallback unit/asset portrait).
func _guild_swatch_texture(faction: int) -> Texture2D:
	var key: int = 1000 + faction
	if _swatch_cache.has(key):
		return _swatch_cache[key]
	var tex := _solid_swatch(EILibrary.faction_fill_color(faction))
	_swatch_cache[key] = tex
	return tex


func _solid_swatch(col: Color) -> ImageTexture:
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	img.fill(col)
	return ImageTexture.create_from_image(img)


## Show the faction-colored perimeter border on the hovered building only (and hide the previous one).
## A no-op during placement, where _set_all_perimeters already shows every building's border.
func _set_hover_perimeter(b) -> void:
	if _placement.is_armed():
		return
	if _perimeter_hover == b:
		return
	if _perimeter_hover != null and is_instance_valid(_perimeter_hover):
		_perimeter_hover.set_perimeter_visible(false)
	_perimeter_hover = b
	if b != null and is_instance_valid(b):
		b.set_perimeter_visible(true)


## Reveal / hide every building's perimeter border at once (used while placing a building so all
## keep-out borders are visible). Resets the single hover-perimeter tracker when hiding.
func _set_all_perimeters(v: bool) -> void:
	if _world != null:
		_world.set_all_building_perimeters(v)
	if not v:
		_perimeter_hover = null


## Cancel an armed placement ghost and hide the now-irrelevant perimeter borders + error text.
func _disarm_placement() -> void:
	_placement.cancel()
	_hide_place_error()
	_set_all_perimeters(false)


## Nearest visible unit / building / resource node to the cursor, for the tooltip. Small targets
## (units, resource nodes) win by screen proximity; a building is picked when the cursor falls within
## its border circle (see _building_at_ground), so hovering ANYWHERE inside a building's ring counts —
## fixing the old fixed-pixel test from the projected centre that missed the edges of large buildings.
func _hover_pick(camera: Camera3D, mouse_local: Vector2):
	var ground: Vector3 = _ground_at(camera, mouse_local)
	# 1) Nearest small target (unit / resource node) by screen projection — you point right at these.
	var best = null
	var best_d: float = 36.0
	var candidates: Array = []
	candidates.append_array(_world.get_units(_world.player_faction))
	candidates.append_array(_world.get_enemy_units())
	# Only resource nodes near the cursor's ground point (cheap with 12 000+ trees).
	candidates.append_array(_world.nodes_near(ground, 6.0))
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
	if best != null:
		return best
	# 2) A building whose border circle contains the cursor (hovering anywhere inside the ring counts).
	var b = _building_at_ground(ground, false)
	if b != null:
		return b
	# 3) Fallback: nearest building by projected on-screen circle (covers a tall model whose body is
	#    hovered while its ground point falls just outside the footprint circle).
	return _nearest_building_by_screen(camera, mouse_local)


## The building whose interaction circle (footprint + perimeter pad — the visible border ring) contains
## the cursor's ground point, nearest centre winning on overlap. This makes hovering / right-clicking
## ANYWHERE inside a building's border count as targeting it, instead of a fixed-pixel test from the
## model's projected centre (which missed the edges of large buildings). Only visible (un-fogged)
## buildings qualify; friendly_only restricts to the player's. null = none.
func _building_at_ground(ground: Vector3, friendly_only: bool):
	var best = null
	var best_d: float = INF
	for b in _world.get_all_buildings():
		if not is_instance_valid(b) or not b.visible:
			continue
		if friendly_only and b.faction != _world.player_faction:
			continue
		var d: float = Vector2(b.global_position.x - ground.x, b.global_position.z - ground.z).length()
		if d <= b.interaction_radius() and d < best_d:
			best_d = d
			best = b
	return best


## Nearest building whose ON-SCREEN circle the cursor falls within — the screen-projection fallback
## after the ground-circle test (catches a tall model whose body is hovered above its footprint). The
## per-building hit radius is the interaction ring projected to pixels (with a floor), so a large/tall
## building is hoverable across its whole body and the radius tracks the zoom — exactly what the old
## fixed-pixel test got wrong for big buildings.
func _nearest_building_by_screen(camera: Camera3D, mouse_local: Vector2):
	var best = null
	var best_d: float = INF
	for b in _world.get_all_buildings():
		if not is_instance_valid(b) or not b.visible:
			continue
		var center: Vector3 = b.global_position
		if camera.is_position_behind(center):
			continue
		var c2: Vector2 = camera.unproject_position(center + Vector3(0.0, 0.6, 0.0))
		# Pixel radius of the interaction ring: project a point interaction_radius() away on the ground.
		var edge: Vector3 = center + Vector3(b.interaction_radius(), 0.0, 0.0)
		var screen_r: float = 30.0
		if not camera.is_position_behind(edge):
			screen_r = maxf(c2.distance_to(camera.unproject_position(edge)), 30.0)
		var d: float = c2.distance_to(mouse_local)
		if d <= screen_r and d < best_d:
			best_d = d
			best = b
	return best


func _refresh_hover_text() -> void:
	var e = _hover_entity
	if e == null or not is_instance_valid(e):
		_hide_hover()
		return
	# Asset portrait in the panel's top-left (item 10): card art for units, a pictograph for buildings/
	# ships, a color swatch for resources. Rebuilt only when the previewed entity changes (the text
	# below refreshes every tick, but the portrait must not re-crop an atlas each frame).
	# The portrait is re-resolved only when the previewed entity changes: the text below refreshes
	# every tick, but _entity_portrait_texture re-crops an atlas and must not run per frame.
	if e != _hover_portrait_for:
		_hover_portrait_for = e
		_hover_portrait_texture = _entity_portrait_texture(e)
		# Recolor the preview border by the entity's rarity tier (units/buildings); neutral for resources.
		_apply_hover_border(_hover_border_color(e))
	if e is EIUnit:
		_set_hover_header(e.display_name())
		var lines: PackedStringArray = PackedStringArray()
		lines.append("HP: %d/%d" % [maxi(e.current_hp, 0), e.max_hp])
		lines.append(e.activity_text())
		var carry: String = e.carry_text()
		if carry != "":
			lines.append(carry)
		_hover_card.set_body_text("\n".join(lines))
	elif e is EIResourceNode:
		_set_hover_header(e.resource_name())
		_hover_card.set_body_text("Remaining: %d" % e.amount_left())
	elif e is EIBuilding:
		_set_hover_header(e.display_name())
		var blines: PackedStringArray = PackedStringArray()
		blines.append("HP: %d/%d" % [maxi(e.current_hp, 0), e.max_hp])
		if e.under_construction:
			blines.append("Under construction")
		elif e.garrison_kind() != EIBuildingDef.Garrison.NONE:
			blines.append("Garrison: %d/%d" % [e.garrison_count(), e.garrison_capacity()])
		_hover_card.set_body_text("\n".join(blines))
	else:
		_hide_hover()


## Rarity-tier color for the hover preview border: by level for a unit / building, neutral for a resource.
func _hover_border_color(e) -> Color:
	if e is EIUnit:
		return EILibrary.level_rarity_color(e.level)
	if e is EIBuilding:
		return EILibrary.level_rarity_color(e.rarity_level())
	return Color(0.5, 0.52, 0.6)


func _apply_hover_border(color: Color) -> void:
	if _hover_card != null:
		_hover_card.set_border_color(color)


## Title + the portrait resolved for the current entity (cached in _hover_portrait_texture).
func _set_hover_header(title: String) -> void:
	_hover_card.set_header(title, "", _hover_portrait_texture, Color.WHITE, 48)


func _position_hover(mouse_local: Vector2) -> void:
	_hover_card.reset_size()
	var sz: Vector2 = _hover_card.size
	var vp: Vector2 = get_viewport_rect().size
	var p: Vector2 = mouse_local + Vector2(18.0, 18.0)
	p.x = clampf(p.x, 0.0, maxf(0.0, vp.x - sz.x))
	p.y = clampf(p.y, 0.0, maxf(0.0, vp.y - sz.y))
	_hover_card.position = p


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
	var b = _world.place_building(_placement.armed_def, _world.player_faction, true, ground, false)
	# Send whatever workers you had selected to construct the ghost (it stays a ghost until built).
	_selection.prune()
	for u in _selection.selected:
		if is_instance_valid(u):
			u.command_build(b)
	_disarm_placement()
	_flash("Building placed — selected units will construct it")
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
	var garrison_any: bool = false
	var build_any: bool = false
	var repair_any: bool = false
	var deposit_any: bool = false
	for u in _selection.selected:
		if not is_instance_valid(u):
			continue
		# Ships are water-locked: every command snaps to the nearest water (they auto-fire on enemies
		# in range, so a "move near the enemy" is also how they attack).
		if u.is_ship:
			var dest: Vector3 = ground
			if target != null and is_instance_valid(target):
				dest = target.global_position
			u.command_move(_world.nearest_water(dest))
			idx += 1
			continue
		if target is EIUnit and target.faction != u.faction:
			u.command_attack(target)
		elif target is EIUnit and target.faction == u.faction and target.is_ship and target.can_garrison(u):
			# Board a friendly ship: walk to it, garrison on arrival (boosts the ship's fire rate).
			u.command_garrison(target)
			garrison_any = true
		elif target is EIBuilding and target.faction != u.faction:
			u.command_attack(target)
		elif target is EIBuilding and target.faction == u.faction:
			if target.under_construction:
				# Any unit can help build it (1 progress/sec each, no cap).
				u.command_build(target)
				build_any = true
			elif u.can_deposit_at(target):
				# Carrying a load and right-clicked a friendly camp / command center → walk over and
				# deposit it (drops off once it reaches the building's border).
				u.command_return(target)
				deposit_any = true
			elif target.garrison_kind() != EIBuildingDef.Garrison.NONE and target.can_garrison(u):
				# Walk into the outpost/farm, then garrison on arrival (no teleport from afar).
				u.command_garrison(target)
				garrison_any = true
			elif target.needs_repair():
				# Damaged friendly building → walk over and repair it (3 HP/sec per unit). Reuses the
				# BUILD state (see EIUnit._tick_build), so any role can repair.
				u.command_build(target)
				repair_any = true
			else:
				var boff := Vector3(float(idx % 4) * 1.2, 0.0, float(idx / 4) * 1.2)
				u.command_move(target.global_position + boff)
		elif target is EIResourceNode:
			u.command_gather(target)
		else:
			# Spread destinations a little so units don't stack on one point.
			var off := Vector3(float(idx % 4) * 1.2, 0.0, float(idx / 4) * 1.2)
			u.command_move(ground + off)
		idx += 1

	if target != null and is_instance_valid(target):
		if build_any:
			_world.spawn_floating_text(target.global_position + Vector3(0.0, 2.4, 0.0), "Building", Color(0.7, 0.85, 1.0))
		elif repair_any:
			_world.spawn_floating_text(target.global_position + Vector3(0.0, 2.4, 0.0), "Repairing", Color(0.6, 1.0, 0.85))
		elif deposit_any:
			_world.spawn_floating_text(target.global_position + Vector3(0.0, 2.4, 0.0), "Depositing", Color(1.0, 0.9, 0.4))
		elif garrison_any:
			_world.spawn_floating_text(target.global_position + Vector3(0.0, 2.4, 0.0), "Garrisoning", Color(0.6, 1.0, 0.7))


## The right-click target under the cursor: a small target (enemy unit / friendly ship / resource node)
## wins by screen proximity, else the building whose border circle contains the cursor (so a right-click
## anywhere inside a building's ring attacks / builds / garrisons / repairs / deposits at it), else the
## nearest building by projected centre. Fogged / garrisoned entities are skipped.
func _pick_target(camera: Camera3D, mouse_local: Vector2):
	var ground: Vector3 = _ground_at(camera, mouse_local)
	# 1) Nearest small target (enemy unit / friendly ship / resource node) by screen projection.
	var best = null
	var best_d: float = 32.0
	var candidates: Array = []
	candidates.append_array(_world.get_enemy_units())
	# Friendly ships are pickable so selected land units can right-click one to board it.
	candidates.append_array(_world.get_units_by_role(_world.player_faction, EIUnit.Role.SHIP))
	# Only resource nodes near the cursor's ground point (cheap with 12 000+ trees).
	candidates.append_array(_world.nodes_near(ground, 6.0))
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
	if best != null:
		return best
	# 2) A building whose border circle contains the cursor (any faction).
	var b = _building_at_ground(ground, false)
	if b != null:
		return b
	# 3) Fallback: nearest building by projected on-screen circle.
	return _nearest_building_by_screen(camera, mouse_local)


# ---------------------------------------------------------------------------
# World picking (which friendly building / resource a click targeted → routed to EIBuildingPanel)
# ---------------------------------------------------------------------------

## The FRIENDLY building the cursor is over — opens its popup. The border-circle test first (reliable
## across the whole building, including the edges of large ones), then a projected-centre fallback for
## the model's upper body.
func _pick_friendly_building(camera: Camera3D, mouse_local: Vector2):
	var inside = _building_at_ground(_ground_at(camera, mouse_local), true)
	if inside != null:
		return inside
	var best = null
	var best_d: float = 50.0
	for b in _world.get_all_buildings():
		if not is_instance_valid(b) or not b.visible or b.faction != _world.player_faction:
			continue
		var wp: Vector3 = b.global_position + Vector3(0.0, 0.8, 0.0)
		if camera.is_position_behind(wp):
			continue
		var d: float = camera.unproject_position(wp).distance_to(mouse_local)
		if d < best_d:
			best_d = d
			best = b
	return best


## Nearest visible resource node to the cursor (within a px radius), or null — for the click-pin preview.
func _pick_resource(camera: Camera3D, mouse_local: Vector2):
	var best = null
	var best_d: float = 36.0
	for c in _world.nodes_near(_ground_at(camera, mouse_local), 6.0):
		if not is_instance_valid(c) or not c.visible:
			continue
		var wp: Vector3 = c.global_position + Vector3(0.0, 0.6, 0.0)
		if camera.is_position_behind(wp):
			continue
		var d: float = camera.unproject_position(wp).distance_to(mouse_local)
		if d < best_d:
			best_d = d
			best = c
	return best


# ---------------------------------------------------------------------------
# Tick / end
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	if _session != null:
		_session.poll()
		if not _setup_active() and not _profile_suspended:
			_profile_suspended = true
			if _world != null: _world.simulation_enabled = false
			_show_pause_menu()
			_flash("Switch back to this match's profile before continuing or saving.")
	_drive_device_input(delta)
	if _world == null or _building or _pause_overlay != null or _end_overlay != null:
		return
	_hud_dirty_t -= delta
	if _hud_dirty_t <= 0.0:
		_hud_dirty_t = 0.2
		_refresh_hud()

	# A PINNED preview (left-clicked unit/resource) takes precedence: keep it on its entity, beside it,
	# and drop it when the entity dies / fogs out / (for a unit) is deselected.
	if _pinned_entity != null:
		if not is_instance_valid(_pinned_entity) or not _pinned_entity.visible \
				or (_pinned_entity is EIUnit and not _pinned_entity.selected):
			_set_pinned(null)
		else:
			_refresh_hover_text()
			_position_panel_for_pinned()
	# Live-refresh the hover tooltip (amounts/HP change while the cursor sits still); drop it if the
	# entity died or slipped into fog.
	elif _hover_entity != null:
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
		# Keep every building's keep-out border lit (covers buildings finishing / leaving the fog).
		_set_all_perimeters(true)

	# Keep the action popup (building / ship) in sync (garrison roster, barracks level, production, …).
	if _building_panel != null:
		_building_panel.tick()
	# Keep the research popup's node states live (research finishing, resources changing).
	if _research_popup != null:
		_research_popup.tick()


func _on_match_over(player_won: bool) -> void:
	if _building or _end_overlay != null:
		return
	if _combat_log != null:
		_combat_log.add_event(
			"VICTORY — the map is yours!" if player_won else "DEFEAT — your empire has fallen.",
			"keywords" if player_won else "error", "result")
	_world.simulation_enabled = false
	_show_end_overlay.call_deferred(player_won)


func _show_end_overlay(player_won: bool) -> void:
	_reset_device_input()
	if _pause_overlay != null:
		_pause_overlay.queue_free()
		_pause_overlay = null
	_world.freeze_result(player_won)
	player_won = _world.terminal_outcome == 1
	_ended_won = player_won
	if _world.presenter != null: _world.presenter.on_match_ended(player_won)
	_world.process_mode = Node.PROCESS_MODE_DISABLED
	if _session != null and _session.prepare_terminal(player_won):
		_settlement = _session.settle_terminal()
	else:
		_settlement = {"saved": false, "qualified": false, "error": _session.last_error if _session != null else "Empire recovery is unavailable."}
	# The shared end-of-match screen. A skirmish cannot be replayed from here (the map is rebuilt
	# from the menu), so it shows only the Return button.
	var overlay := MatchResultOverlay.new()
	add_child(overlay)
	var opts: Dictionary = _result_opts(player_won)
	var saved: bool = bool(_settlement.get("saved", false))
	if not saved:
		opts["note"] = "Progress could not be saved: %s" % str(_settlement.get("error", "Unknown error"))
		opts["show_retry"] = true
		opts["retry_label"] = "Retry Save"
		opts["continue_label"] = "Leave Unsaved"
	elif not bool(_settlement.get("qualified", false)):
		opts["note"] = "Practice or assisted run — no progression awarded."
	overlay.setup(player_won, opts)
	overlay.retry_requested.connect(_retry_terminal_save)
	overlay.continue_requested.connect(_return_after_result)
	_end_overlay = overlay


## This match's numbers, laid into the shared end-of-match screen's three columns: what happened
## (review), what the map was worth (spoils), and what the empire ended up holding (rewards). See
## `shared/ui/match_result_overlay.gd`. A skirmish cannot be replayed from here — the map is rebuilt
## from the menu — so the action bar is Return to Menu alone.
func _result_opts(player_won: bool) -> Dictionary:
	var player: int = _world.player_faction
	var mine: int = _world.get_units(player).size()
	var theirs: int = _world.get_enemy_units().size()
	var my_buildings: int = 0
	var their_buildings: int = 0
	for b: EIBuilding in _world.get_all_buildings():
		if b.faction == player:
			my_buildings += 1
		else:
			their_buildings += 1

	var economy: EIEconomy = _world.player_economy()
	var stock: Array = []
	for kind: int in [EILibrary.ResourceKind.FOOD, EILibrary.ResourceKind.WOOD,
			EILibrary.ResourceKind.STONE, EILibrary.ResourceKind.METAL]:
		stock.append("%s %d" % [EILibrary.RESOURCE_NAMES.get(kind, "?"), economy.get_amount(kind)])

	return {
		"context": EIWidgets.TEXT_CONTEXT,
		"continue_label": "Return to Menu",
		"show_retry": false,
		"subtitle": "%s — %s" % [str(map.get("name", "Skirmish")),
			"the map is yours" if player_won else "your empire has fallen"],
		"review_headings": ["STAT", "YOU", "ENEMY"],
		"review_rows": [
			["Units Standing", str(mine), str(theirs)],
			["Buildings Held", str(my_buildings), str(their_buildings)],
			["Population", "%d / %d" % [economy.pop_used, economy.pop_cap], "—"],
		],
		"spoils_lines": [{
			"text": "Every enemy command center razed." if player_won \
				else "Your command center was razed.",
			"color": MatchResultOverlay.WIN_COLOR if player_won else MatchResultOverlay.LOSE_COLOR,
		}],
		"reward_lines": stock,
		"rewards_empty": "Nothing was left in the stores.",
	}


## Esc/back hook from the CyberGIRL. A stray ESC must NOT drop the player out of the skirmish:
## it closes an armed tool first, then toggles an in-match pause menu (Resume / Exit Skirmish).
## Only the menu's Exit button (or ESC at the end-of-match screen) actually leaves the match.
func handle_back() -> bool:
	# Block exit while the world is still streaming in behind the veil (the build would be torn down
	# out from under itself). Consume the ESC so nothing else acts on it.
	if _building:
		return true
	if _end_overlay != null:
		# Match already decided — ESC returns to the Empire Icon menu, like the Return button.
		_return_after_result()
		return true
	if _targeter.is_armed():
		_targeter.cancel()
		_flash("")
		return true
	if _placement.is_armed():
		_disarm_placement()
		_flash("")
		return true
	if _research_popup != null and _research_popup.is_open():
		_research_popup.close()
		return true
	if _building_panel != null and _building_panel.is_open():
		_building_panel.close()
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
	if is_instance_valid(_pause_overlay):
		return
	_reset_device_input()
	# Freeze the simulation while the menu is up (a true RTS pause). The camera rig and this
	# controller live outside _world, so the menu stays responsive and the view still pans.
	if _world != null:
		_world.simulation_enabled = false
		_world.process_mode = Node.PROCESS_MODE_DISABLED
	if _session != null and _setup_active(): _session.checkpoint()

	# The shared pause menu (Resume / Settings / Theme / 3D Objects / Quit). This screen used to
	# hand-roll the same dimmer, panel and buttons; see PauseOverlay.add_extra for what actually
	# differed between the match screens.
	var overlay := PauseOverlay.new()
	add_child(overlay)
	overlay.setup(&"empire_play", "Exit Skirmish")
	overlay.resumed.connect(_resume_from_pause)
	overlay.quit_requested.connect(
		func() -> void: _show_end_overlay(false))
	_pause_overlay = overlay


func _resume_from_pause() -> void:
	if _session != null and not _setup_active():
		if is_instance_valid(_pause_overlay): _pause_overlay.queue_free()
		_pause_overlay = null
		_show_pause_menu.call_deferred()
		_flash("Switch back to this match's profile before continuing.")
		return
	if _pause_overlay == null:
		return
	# PauseOverlay frees itself when its own Resume/Quit/Esc fires, but handle_back() also routes
	# here with the overlay still alive — so free it only if it is not already on its way out.
	if is_instance_valid(_pause_overlay) and not _pause_overlay.is_queued_for_deletion():
		_pause_overlay.queue_free()
	_pause_overlay = null
	if _world != null:
		_world.process_mode = Node.PROCESS_MODE_INHERIT
		_world.simulation_enabled = true
	_profile_suspended = false


func _make_menu_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	MenuStyle.style_menu_button(b, 24, 260, 48)
	return b


## Layout touch regions over the playable field, above the actual responsive command bar.
func _layout_touch_controls() -> void:
	if _touch_controls == null: return
	_touch_controls.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var safe := preload("res://shared/ui/design/safe_region.gd").insets(self)
	_touch_controls.offset_left = safe.x
	_touch_controls.offset_top = maxf(COMBAT_LOG_BAR_HEIGHT, safe.y)
	_touch_controls.offset_right = -safe.z
	_touch_controls.offset_bottom = -maxf(safe.w, _hud_component.reserved_height if _hud_component != null else EIHud.BOTTOM_BAR_HEIGHT)
	var field_size: Vector2 = _touch_controls.size
	if field_size.x <= 0.0 or field_size.y <= 0.0: return
	var actions: Array[Dictionary] = []
	for region: Dictionary in _touch_controls._regions:
		if region.has("action"): actions.append(region)
	if field_size.y * 0.14 >= 44.0:
		# Restore the shared geometry after a short window is enlarged again.
		for i: int in actions.size():
			actions[i].rect = Rect2(0.65 + float(i % 3) * 0.115, 0.36 + float(i / 3) * 0.15, 0.105, 0.14)
	else:
		var available_width := field_size.x * 0.35 - 8.0
		var maximum_columns := maxi(1, int((available_width + 4.0) / 48.0))
		var maximum_rows := maxi(1, int((field_size.y - 8.0 + 4.0) / 48.0))
		var columns := mini(maximum_columns, maxi(3, ceili(float(actions.size()) / maximum_rows)))
		var rows := ceili(float(actions.size()) / columns)
		var button_width := maxf(44.0, minf(field_size.x * 0.105, (available_width - 4.0 * (columns - 1)) / columns))
		var top := maxf(0.0, field_size.y - 8.0 - rows * 44.0 - (rows - 1) * 4.0)
		for i: int in actions.size():
			actions[i].rect = Rect2(Vector2(field_size.x * 0.65 + (i % columns) * (button_width + 4.0), top + (i / columns) * 48.0) / field_size, Vector2(button_width, 44.0) / field_size)
	_touch_controls.queue_redraw()

func _gameplay_input_enabled() -> bool:
	if _world == null or _rig == null or _building or not _window_focused or _pause_overlay != null or _end_overlay != null or _profile_suspended:
		return false
	if _research_popup != null and _research_popup.is_open(): return false
	if _combat_log != null and _combat_log.is_expanded(): return false
	var owner: Control = get_viewport().gui_get_focus_owner()
	return not (owner is LineEdit or owner is TextEdit)

func _reset_device_input() -> void:
	_device_select_dragging = false
	_left_dragging = false
	_selection.marquee_active = false
	_require_neutral = true
	if _marquee != null:
		_marquee.active = false
		_marquee.queue_redraw()
	if _touch_controls != null: _touch_controls.reset()
	if _cursor_marker != null: _cursor_marker.visible = false

## Same authoritative click/command handlers for touch and controller actions.
func _activate_at_cursor(command: bool) -> void:
	var button := InputEventMouseButton.new()
	button.button_index = MOUSE_BUTTON_RIGHT if command else MOUSE_BUTTON_LEFT
	button.pressed = true
	_handle_mouse_button(button, _rig.get_camera(), _last_mouse_local)
	if not command:
		button.pressed = false
		_handle_mouse_button(button, _rig.get_camera(), _last_mouse_local)

func _drive_device_input(delta: float) -> void:
	var enabled: bool = _gameplay_input_enabled()
	if _touch_controls != null: _touch_controls.set_enabled(enabled)
	if not enabled:
		_reset_device_input()
		return
	var pan_dir: Vector2 = Input.get_vector("ei_pan_left", "ei_pan_right", "ei_pan_up", "ei_pan_down")
	var cursor_dir: Vector2 = Input.get_vector("ei_cursor_left", "ei_cursor_right", "ei_cursor_up", "ei_cursor_down")
	if _require_neutral:
		if pan_dir == Vector2.ZERO and cursor_dir == Vector2.ZERO and not Input.is_action_pressed("ei_select") and not Input.is_action_pressed("ei_command") and Input.get_axis("ei_rotate_right", "ei_rotate_left") == 0.0:
			_require_neutral = false
		return
	if not Input.is_key_pressed(KEY_SHIFT):
		_rig.pan(Vector2(pan_dir.x, -pan_dir.y), delta)
		_rig.rotate_yaw(Input.get_axis("ei_rotate_right", "ei_rotate_left") * deg_to_rad(RTSCameraRig.ROTATE_SPEED_DEG) * delta)
	if cursor_dir != Vector2.ZERO:
		var focus_owner: Control = get_viewport().gui_get_focus_owner()
		if focus_owner != null: focus_owner.release_focus()
		if not _controller_cursor: _last_mouse_local = _vp.size * 0.5
		_controller_cursor = true
		_last_mouse_local += cursor_dir * 500.0 * delta
		_last_mouse_local = _last_mouse_local.clamp(Vector2.ZERO, Vector2(_vp.size.x, maxf(0.0, size.y - _hud_component.reserved_height)))
		_handle_mouse_motion(_rig.get_camera(), _last_mouse_local)
	_cursor_marker.visible = _controller_cursor
	_cursor_marker.position = _last_mouse_local - Vector2(12, 18)
	if Input.is_action_just_pressed("ei_cancel") and _cancel_consumed_frame != Engine.get_process_frames():
		handle_back()
		return
	if Input.is_action_just_pressed("ei_zoom_in"): _rig.zoom(-1)
	if Input.is_action_just_pressed("ei_zoom_out"): _rig.zoom(1)
	if Input.is_action_just_pressed("ei_select_next"):
		_selection.prune()
		var units: Array = _world.get_units(_world.player_faction).filter(func(u) -> bool: return is_instance_valid(u) and u.is_targetable())
		if not units.is_empty():
			var index: int = units.find(_selection.selected[0]) if not _selection.selected.is_empty() else -1
			var unit = units[(index + 1) % units.size()]
			_building_panel.close()
			var focus_owner: Control = get_viewport().gui_get_focus_owner()
			if focus_owner != null: focus_owner.release_focus()
			_selection.select_only(unit)
			_rig.set_focus(unit.global_position)
	# Hold Select while moving the aim stick to box-select; release commits the
	# same marquee used by mouse drag. A tap still selects once.
	if Input.is_action_pressed("ei_select"):
		if not _device_select_dragging and not (get_viewport().gui_get_focus_owner() is BaseButton):
			_device_select_dragging = true
			_send_device_selection(true)
	elif _device_select_dragging:
		_device_select_dragging = false
		_send_device_selection(false)
	if Input.is_action_just_pressed("ei_command"): _activate_at_cursor(true)

func _send_device_selection(pressed: bool) -> void:
	var button := InputEventMouseButton.new()
	button.button_index = MOUSE_BUTTON_LEFT
	button.pressed = pressed
	_handle_mouse_button(button, _rig.get_camera(), _last_mouse_local)

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_window_focused = false
		_reset_device_input()
		if _world != null and not _building and _end_overlay == null: _show_pause_menu()
	elif what == NOTIFICATION_APPLICATION_PAUSED:
		_window_focused = false
		_reset_device_input()
		if _world != null and not _building and _end_overlay == null: _show_pause_menu()
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		_window_focused = true
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_window_focused = true


func _retry_terminal_save() -> void:
	if bool(_settlement.get("saved", false)): return
	if _end_overlay != null:
		_end_overlay.queue_free()
		_end_overlay = null
	_show_end_overlay(_ended_won)

func _return_after_result() -> void:
	if bool(_settlement.get("saved", false)):
		match_finished.emit(StringName(map.get("id", &"")), _ended_won)
		return
	var dialog := StyledConfirmDialog.new()
	dialog.setup("Leave without saving?", "This match's progress has not been saved. Retry Save remains available on the result screen.", "Leave Unsaved", "Stay")
	dialog.z_index = 1000
	add_child(dialog)
	dialog.confirmed.connect(func() -> void:
		match_finished.emit(StringName(map.get("id", &"")), _ended_won))
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup()
