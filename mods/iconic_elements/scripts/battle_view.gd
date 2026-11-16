extends Control
## Alternate rules on the production match controls. Actions remain owned by the local/LAN engine.
signal action_requested(action: Dictionary)
signal exit_requested
signal suspend_requested
const SemanticAV = preload("res://mods/iconic_elements/scripts/semantic_av.gd")
const Metrics = preload("res://shared/util/runtime_work_metrics.gd")
const DeviceNavigation = preload("res://mods/iconic_elements/scripts/action_navigation.gd")
const DirectionNavigation = preload("res://shared/util/action_navigation.gd")
const InputGuard = preload("res://shared/util/gameplay_input_guard.gd")
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Tile = preload("res://mods/iconic_elements/scripts/card_view.gd")
const ElementsHand = preload("res://mods/iconic_elements/scripts/vertical_hand.gd")
const Pip = preload("res://mods/iconic_elements/scripts/quanta_pip.gd")
const Support = preload("res://mods/iconic_elements/scripts/support_presenter.gd")
const Preview = preload("res://mods/iconic_elements/scripts/preview_controller.gd")
const StatusPip = preload("res://mods/iconic_elements/scripts/status_pip.gd")
const Timing = preload("res://mods/iconic_elements/scripts/presentation_timing.gd")
const Timeline = preload("res://mods/iconic_elements/scripts/action_timeline.gd")
const QuantaProgressBorder = preload("res://mods/iconic_elements/scripts/quanta_progress_border.gd")
const Sandbox = preload("res://mods/iconic_elements/scripts/sandbox_controller.gd")
const HandTile = preload("res://mods/iconic_elements/scripts/hand_card.gd")
const CoinFlip = preload("res://shared/ui/coin_flip_overlay.gd")
const SharedParticlePreset = preload("res://shared/types/particle_preset.gd")
const SharedParticlePresetLibrary = preload("res://shared/util/particle_preset_library.gd")
const SharedParticleColorMappings = preload("res://shared/util/particle_color_mapping_library.gd")
const AbilityPresentation = preload("res://mods/iconic_elements/scripts/ability_presentation.gd")
const ParticleDefaults = preload("res://mods/iconic_elements/scripts/particle_defaults.gd")
const ParticleQuality = preload("res://shared/vfx/particle_quality.gd")
const ParticlePathEffect = preload("res://shared/vfx/particle_path_effect_2d.gd")
const GraveyardMenu = preload("res://icons_tcg/ui/conjure_select_menu.gd")
const REFERENCE := Vector2(1600, 980)
const PANEL_GAP := 8.0
const CARD_EDGE := 110.0
const PERMANENT_EDGE := 92.0
const CREATURE_STEP := Vector2(118, 110)
const CREATURE_FIELD_WIDTH := 1074.0
const SUPPORT_HEIGHT := 148.0
const CREATURE_FIELD_HEIGHT := 330.0
## Generation particles travel upward out of permanent cards. Keep the scroll's horizontal crop,
## but give their alpha ramp enough vertical room to finish instead of cutting off at the panel edge.
const PERMANENT_EFFECT_OVERFLOW := 96.0
const OPPONENT_FIELD_X := 228.0
const PLAYER_FIELD_X := 298.0
const OPPONENT_FIELD_Y := 156.0
const PLAYER_FIELD_Y := 494.0
const EQUIPMENT_WIDTH := 440.0
const INK := Color("e6e6e6")
const MUTED := Color("aaaaaa")
const GOLD := Color("ddcc99")
const PANEL_FILL := Color(0.13, 0.13, 0.13, 0.6)
const PANEL_EDGE := Color(0.45, 0.45, 0.45, 0.55)
var catalog
var engine
var local_side: int = 0
var multiplayer_mode: bool = false
var action_gate: Callable
var recovery_gate: Callable
var _stage: Control
var _content: Control
var _combat_log: CombatLogController
var _hand_area: Control
var _hands: Dictionary = {}
var _identities: Dictionary = {}
var _end_button: Button
var _support: GameBoardController
var _pending_hand: int = -1
var _pending_unit: int = -1
var _discard_mode: bool = false
var _shown_side: int = 0
var _log_cursor: int = 0
var _last_turn: int = -1
var _last_event_id: int = 0
var _last_timer_signature: String = ""
var _unit_controls: Dictionary = {}
var _mark_centers: Dictionary = {}
var _floating_quanta: Array[Label] = []
var _floating_quanta_table: Array[Label] = []
var _quanta_wipes: Array[CPUParticles2D] = []
var _quanta_replay_until: Dictionary = {}
var _custom_visual_actions: Dictionary = {}
var _quanta_counts: Dictionary = {}
var _floating_health: Array[Label] = []
var _permanent_scrolls: Dictionary = {}
var _permanent_group_slots: Dictionary = {0: {}, 1: {}}
var _bond_shown: Dictionary = {}
var _permanent_effects: Dictionary = {}
var _refresh_generation := 0
var _settled_generation := -1
var _preview: Control
var _pause_overlay: PauseOverlay
var _lifecycle_pause_pending := false
var _application_suspended := false
var _presentation_epoch := 0
var _progress_ms := 0
var _active_beat: Array[Dictionary] = []
const PRESENTATION_TIMEOUT_MS := 15000
const Diagnostics = preload("res://mods/iconic_elements/scripts/presentation_diagnostics.gd")
var _widgets: Dictionary = {}
var _seen_widgets: Dictionary = {}
var _previous_unit_centers: Dictionary = {}
var _ability_tracers: AttackArrowsOverlay
var _visible_players: Dictionary = {}
var _live_players: Dictionary = {}
var _unit_sides: Dictionary = {}
var _timeline := Timeline.new()
var _pending_combat_events: Array[Dictionary] = _timeline.pending
var _draining_combat_events: bool:
	get: return _timeline.running
var _presented_player_hp: Dictionary = {}
var _presented_unit_hp: Dictionary = {}
var _hold_presented_player_hp := false
var _presentation_players: Dictionary = {}
var _displayed_damage_forecast: Dictionary = {}
var _unseen_combat_events := false
var _unseen_face_attacks := false
var _unseen_automatic_attacks := false
var _beat_in_flight := false
var _blocking_sequence_active := false
var _death_effects: Array[Node2D] = []
var _mark_touch_index := -1
var _mark_touch_frame: Control
var _death_particle_preset: Resource
var _graveyard_menu: ConjureSelectMenu
var _graveyard_catcher: ColorRect
var _coin_flip_presenting := true
var _sandbox: RefCounted
var _navigation := DeviceNavigation.new()
var _direction_navigation := DirectionNavigation.new()
var _navigation_frame: Panel
var _cancel_target: Button

func configure(p_catalog, p_engine, p_local_side: int = 0, p_multiplayer_mode: bool = false) -> void:
	catalog = p_catalog
	engine = p_engine
	local_side = p_local_side
	multiplayer_mode = p_multiplayer_mode
	_shown_side = maxi(0, local_side)
	# A late join starts at the current public event watermark, without replaying old animations.
	_last_event_id = int(engine.get("event_sequence")) if engine.get("event_sequence") != null else 0
	var events: Variant = engine.get("events")
	if events is Array:
		for event: Dictionary in events:
			_last_event_id = maxi(_last_event_id, int(event.get("id", 0)))

func _ready() -> void:
	add_to_group(&"minigame_back_owners")
	_progress_ms = Time.get_ticks_msec()
	tree_exiting.connect(func() -> void:
		_presentation_epoch += 1
		_quanta_replay_until.clear()
		_custom_visual_actions.clear()
		SemanticAV.cancel_owner(get_instance_id()))
	if SemanticAV.private_enabled():
		AudioMgr.require_original_sfx(self)
	MiniGameSettings.video_changed.connect(_on_particle_quality_changed)
	_prepare_death_particle()
	_sandbox = Sandbox.new(self)
	add_child(_timeline)
	_timeline.effects_active = func() -> bool: return _coin_flip_presenting
	_timeline.can_advance = func() -> bool: return not _beat_in_flight
	_timeline.pre_weapon_permanent_count = func(side: int) -> int:
		var count := 0
		if side in [0, 1]:
			# Original p4/p5 are fixed controllers and p10 is the weapon.
			# The first seven ordinary permanent slots occur before p10.
			for unit: Dictionary in _display_player(side).get("pillars", []):
				if int(unit.get("slot", 16)) < 7:
					count += 1
		return count
	_timeline.beat_started.connect(_present_combat_beat)
	_timeline.finished.connect(_presentation_completed)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var background := ColorRect.new()
	background.color = Color.BLACK
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stage = Control.new()
	_stage.name = "ElementsField"
	_stage.size = REFERENCE
	add_child(_stage)
	_content = Control.new()
	_content.name = "BoardState"
	_content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stage.add_child(_content)
	_build_shared_controls()
	_preview = Preview.new()
	_preview.match_context = true
	_preview.hand_rect_provider = func() -> Rect2: return _hand_area.get_global_rect() if is_instance_valid(_hand_area) else Rect2()
	_preview.input_passthrough = true
	add_child(_preview)
	resized.connect(_fit)
	_fit()
	_navigation_frame = Panel.new()
	_navigation_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_navigation_frame.z_index = 30
	_navigation_frame.add_theme_stylebox_override("panel", Adapter.panel_style(Color(0, 0, 0, 0), Color(1.0, 0.85, 0.15), 4))
	_navigation_frame.hide()
	_stage.add_child(_navigation_frame)
	refresh()
	_show_opening_coin_flip.call_deferred()

func _on_particle_quality_changed(game: StringName, key: StringName) -> void:
	if game != &"iconic_elements" or key not in [&"", &"particle_quality"]:
		return
	_prepare_death_particle()
	for effect: Node2D in _death_effects.duplicate():
		if is_instance_valid(effect): effect.call("cancel")
	_death_effects.clear()
	for particles: CPUParticles2D in _quanta_wipes.duplicate():
		if is_instance_valid(particles):
			particles.queue_free()
	_quanta_wipes.clear()
	_quanta_replay_until.clear()
	_custom_visual_actions.clear()
	# Cloak widgets are rebuilt immediately; their static masks always preserve concealment.
	for widget_key: Variant in _widgets.keys():
		if str(widget_key).begins_with("cloak_fog:"):
			var widget: Control = _widgets[widget_key]
			if is_instance_valid(widget):
				widget.queue_free()
			_widgets.erase(widget_key)
	refresh()

func _prepare_death_particle() -> void:
	if not ParticleQuality.enabled(&"iconic_elements"):
		return
	if _death_particle_preset == null:
		_death_particle_preset = SharedParticlePresetLibrary.load_by_id(
			"common_smoke_puff", &"iconic_elements") as Resource
	if _death_particle_preset != null:
		# ParticlePreset builds procedural textures on first use. Warm this during screen setup/settings
		# changes so destroying a permanent does not generate a 52 px smoke texture at tracer impact.
		_death_particle_preset.call("make_texture")

func _show_opening_coin_flip() -> void:
	if engine == null or not is_inside_tree():
		_coin_flip_presenting = false
		return
	var first_side := int(engine.opening_side)
	var winner_text := "PLAYER %d GOES FIRST" % (first_side + 1)
	if local_side >= 0:
		winner_text = "YOU GO FIRST" if first_side == local_side else "OPPONENT GOES FIRST"
	var overlay: CoinFlipOverlay = CoinFlip.new()
	overlay.configure(CoinFlip.tcg_opening_request(first_side,
		StringName("side_%d" % first_side), winner_text))
	add_child(overlay)
	if SemanticAV.private_enabled():
		var owner := overlay.get_instance_id()
		overlay.tree_exiting.connect(func() -> void: SemanticAV.cancel_owner(owner))
		SemanticAV.play_opening(owner)
	await overlay.finished
	_coin_flip_presenting = false
	_refresh_hand()

func _build_shared_controls() -> void:
	_combat_log = CombatLogController.new()
	_combat_log.name = "MatchTopBar"
	_combat_log.show_speed_button = true
	_combat_log.speed_descending_cycle = false
	_combat_log.speed_glyphs = {0: ">", 1: ">>", 2: ">>>"}
	_combat_log.speed_display_names = ["1 · 0.50s", "2 · 0.25s", "3 · 0.05s"]
	_combat_log.show_info_button = true
	_combat_log.game_context = DevCheats.Game.ICONIC_ELEMENTS
	_combat_log.card_row_height = CombatLogController.CARD_ROW_HEIGHT
	_combat_log.card_reference_resolver = _log_card_reference
	_combat_log.extra_command_help = ["  /sandbox               toggle in-match Sandbox tools (Dev Tools)"]
	_combat_log.command_submitted.connect(_on_dev_command)
	# The match-bar X is a pause request, just like Escape. Leaving the match is
	# deliberately a second action inside PauseOverlay so an accidental click
	# cannot abandon a run.
	_combat_log.exit_requested.connect(_show_pause_overlay)
	_end_button = Button.new()
	_end_button.name = "EndTurn"
	_end_button.custom_minimum_size = Vector2(120, CombatLogController.control_height())
	_end_button.add_theme_font_size_override("font_size", 16)
	for state: String in ["normal", "hover", "pressed", "disabled", "focus"]:
		var style := Adapter.panel_style(Color(0.13, 0.13, 0.13, 0.9), GOLD, 4)
		style.content_margin_top = 2
		style.content_margin_bottom = 2
		style.content_margin_left = 12
		style.content_margin_right = 12
		_end_button.add_theme_stylebox_override(state, style)
	_end_button.pressed.connect(_end_turn)
	var actions := HBoxContainer.new()
	actions.add_child(_end_button)
	_cancel_target = Button.new()
	_cancel_target.text = "Cancel Target"
	_cancel_target.custom_minimum_size = Vector2(120, CombatLogController.control_height())
	_cancel_target.pressed.connect(_clear_selection)
	_cancel_target.hide()
	actions.add_child(_cancel_target)
	_combat_log.left_action = actions
	add_child(_combat_log)
	_combat_log.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_combat_log.offset_left = 6
	_combat_log.offset_right = -6
	_combat_log.offset_top = 4
	_combat_log.attach_overlay(self, 4 + CombatLogController.bar_height())
	_support = Support.new()
	_support.name = "SharedCornerPresenters"
	_stage.add_child(_support)
	var opponent := 1 - _shown_side
	# Public opposing plays flash over the top-left deck/hand area, never over our cards.
	var opponent_flash := _corner_host(Rect2(14, 8, Timing.HAND_EDGE, 466), "OpponentCardFlash")
	opponent_flash.z_index = 10
	var player_timer := _corner_host(_creature_grid_cell(_shown_side, 9), "PlayerTurnTimer")
	var opponent_timer := _corner_host(_creature_grid_cell(opponent, 17), "OpponentTurnTimer")
	_support.configure_hosts(null, opponent_flash, player_timer, opponent_timer)
	_ability_tracers = AttackArrowsOverlay.new()
	_ability_tracers.batch_dart_geometry = true
	_ability_tracers.set_particle_quality_game(&"iconic_elements")
	_ability_tracers.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Effects land over target cards. Per-request source occlusion preserves the
	# launch beneath the source footprint without raising any source/target cards.
	_ability_tracers.z_index = 25
	_stage.add_child(_ability_tracers)

func _corner_host(rect: Rect2, node_name: String) -> Control:
	var host := Control.new()
	host.name = node_name
	host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(_stage, host, rect)
	return host

func _fit() -> void:
	if _stage == null:
		return
	var top := float(CombatLogController.bar_height() + 8)
	var available := Vector2(size.x, maxf(1, size.y - top - 6))
	# Use the full landscape viewport rather than preserving a fixed aspect and
	# leaving black side bars on wide Android screens.
	_stage.scale = Vector2(available.x / REFERENCE.x, available.y / REFERENCE.y)
	_stage.position = Vector2(0, top)

func refresh() -> void:
	var started_us: int = Time.get_ticks_usec() if Metrics.enabled else 0
	if _content == null or engine == null or engine.players.size() != 2:
		return
	var unseen := _summarize_unseen_events()
	_unseen_combat_events = bool(unseen.combat)
	_unseen_face_attacks = bool(unseen.face)
	_unseen_automatic_attacks = bool(unseen.automatic)
	_blocking_sequence_active = _blocking_sequence_active or bool(unseen.blocking)
	_live_players.clear()
	for side in 2:
		_live_players[side] = engine.visible_player(side, local_side)
	# Hold the public pre-action board while its native effects are presented.
	if _presentation_players.is_empty() and _unseen_combat_events:
		_presentation_players = _visible_players.duplicate(true)
	# Effects may create sources within the same atomic action, and the player may
	# play another creature while a prior cosmetic tail is still finishing. Keep
	# old targets for their death beats, but admit every newly observed source on
	# every refresh of the retained pose. Adding every new unit would expose
	# replacements (notably Skull Shield's Skeleton) before the causal tracer.
	if not _presentation_players.is_empty():
		_retain_new_event_sources(unseen.sources)
		for event: Dictionary in engine.visible_events(local_side):
			if int(event.get("id", 0)) <= _last_event_id or bool(event.get("hidden", false)):
				continue
			var equipment: Dictionary = event.get("equipment_after", {})
			if not equipment.is_empty():
				_presentation_players[int(event.side)][str(equipment.kind)] = equipment.duplicate(true)
		_retire_committed_hand_cards()
	# Resolve privacy once per refresh, not once per tile and target affordance.
	_visible_players.clear()
	_unit_sides.clear()
	for side in 2:
		var latest: Dictionary = _live_players[side]
		var player: Dictionary = _presentation_players.get(side, latest).duplicate(true)
		_visible_players[side] = player
		for zone: String in ["creatures", "pillars"]:
			for unit: Dictionary in player.get(zone, []):
				_unit_sides[int(unit.get("uid", -1))] = side
		for zone: String in ["weapon", "shield"]:
			if not player.get(zone, {}).is_empty():
				_unit_sides[int(player[zone].get("uid", -1))] = side
	_hold_presented_player_hp = _draining_combat_events or not _pending_combat_events.is_empty() \
		or _unseen_face_attacks
	var turn_changed := _last_turn != int(engine.turn)
	if turn_changed or engine.winner >= 0:
		_pending_hand = -1
		_pending_unit = -1
		_discard_mode = false
	for uid: int in _unit_controls:
		var old_tile: Control = _unit_controls[uid]
		_previous_unit_centers[uid] = old_tile.get_global_rect().get_center()
	_seen_widgets.clear()
	_unit_controls.clear()
	var phase_started: int = Time.get_ticks_usec() if Metrics.enabled else 0
	var foe := 1 - _shown_side
	_draw_player(foe, Rect2(1310, 0, 282, 184), false)
	phase_started = _measure_bind_phase(&"elements.bind.player", phase_started)
	_draw_quanta(foe, Rect2(1310, 192, 282, 294))
	phase_started = _measure_bind_phase(&"elements.bind.quanta", phase_started)
	_draw_quanta(_shown_side, Rect2(8, 494, 282, 294))
	phase_started = _measure_bind_phase(&"elements.bind.quanta", phase_started)
	_draw_player(_shown_side, Rect2(8, 796, 282, 184), true)
	phase_started = _measure_bind_phase(&"elements.bind.player", phase_started)
	_draw_permanents(foe, Rect2(OPPONENT_FIELD_X, 0, CREATURE_FIELD_WIDTH - PANEL_GAP - EQUIPMENT_WIDTH, SUPPORT_HEIGHT))
	phase_started = _measure_bind_phase(&"elements.bind.permanents", phase_started)
	_draw_equipment(foe, Rect2(OPPONENT_FIELD_X + CREATURE_FIELD_WIDTH - EQUIPMENT_WIDTH, 0, EQUIPMENT_WIDTH, SUPPORT_HEIGHT))
	phase_started = _measure_bind_phase(&"elements.bind.equipment", phase_started)
	_draw_creatures(foe)
	phase_started = _measure_bind_phase(&"elements.bind.creatures", phase_started)
	_draw_creatures(_shown_side)
	phase_started = _measure_bind_phase(&"elements.bind.creatures", phase_started)
	_draw_permanents(_shown_side, Rect2(PLAYER_FIELD_X, 832, CREATURE_FIELD_WIDTH - PANEL_GAP - EQUIPMENT_WIDTH, SUPPORT_HEIGHT))
	phase_started = _measure_bind_phase(&"elements.bind.permanents", phase_started)
	_draw_equipment(_shown_side, Rect2(PLAYER_FIELD_X + CREATURE_FIELD_WIDTH - EQUIPMENT_WIDTH, 832, EQUIPMENT_WIDTH, SUPPORT_HEIGHT))
	phase_started = _measure_bind_phase(&"elements.bind.equipment", phase_started)
	_draw_hand(foe, Rect2(8, 0, 212, 486))
	phase_started = _measure_bind_phase(&"elements.bind.hand", phase_started)
	_draw_hand(_shown_side, Rect2(1380, 494, 212, 486))
	phase_started = _measure_bind_phase(&"elements.bind.hand", phase_started)
	for key: String in _widgets.keys():
		if not _seen_widgets.has(key):
			var stale: Control = _widgets[key]
			stale.get_parent().remove_child(stale)
			stale.queue_free()
			_widgets.erase(key)
	_sync_log()
	_last_turn = int(engine.turn)
	_refresh_hand()
	phase_started = _measure_bind_phase(&"elements.bind.hand", phase_started)
	_refresh_generation += 1
	_events_after_layout(_refresh_generation)
	if Metrics.enabled: Metrics.record(&"elements.presentation_bind", Time.get_ticks_usec() - started_us, {"widgets": _widgets.size(), "units": _unit_controls.size()})

func _retain_new_event_sources(event_sources: Dictionary) -> void:
	for side: int in _presentation_players:
		var latest: Dictionary = _live_players[side]
		var active: Array = _presentation_players[side].get("active_spells", [])
		for spell: Dictionary in latest.get("active_spells", []):
			if event_sources.has(int(spell.uid)) and not active.any(func(old: Dictionary) -> bool: return int(old.uid) == int(spell.uid)):
				active.append(spell.duplicate(true))
		_presentation_players[side]["active_spells"] = active
		for zone: String in ["creatures", "pillars"]:
			var retained: Array = _presentation_players[side].get(zone, [])
			var known: Dictionary = {}
			for unit: Dictionary in retained:
				known[int(unit.uid)] = true
			for unit: Dictionary in latest.get(zone, []):
				if not known.has(int(unit.uid)) and event_sources.has(int(unit.uid)):
					retained.append(unit.duplicate(true))
			_presentation_players[side][zone] = retained
		for zone: String in ["weapon", "shield"]:
			var unit: Dictionary = latest.get(zone, {})
			if _presentation_players[side].get(zone, {}).is_empty() \
					and event_sources.has(int(unit.get("uid", -1))):
				_presentation_players[side][zone] = unit.duplicate(true)

func _retire_committed_hand_cards() -> void:
	# A blocking turn snapshot may hide the next draw, but a card which authoritative
	# state has already removed must leave the hand immediately. Retaining additions
	# while intersecting old UIDs with the live hand preserves both guarantees.
	for side: int in _presentation_players:
		var live: Dictionary = _live_players.get(side, {})
		var live_uids: Dictionary = {}
		for uid: Variant in live.get("hand_uids", []):
			live_uids[int(uid)] = true
		var retained: Dictionary = _presentation_players[side]
		var kept_cards: Array = []
		var kept_ids: Array = []
		var kept_uids: Array = []
		var cards: Array = retained.get("hand_cards", [])
		var ids: Array = retained.get("hand", [])
		var uids: Array = retained.get("hand_uids", [])
		for index in uids.size():
			if not live_uids.has(int(uids[index])):
				continue
			kept_uids.append(uids[index])
			kept_ids.append(ids[index] if index < ids.size() else "")
			if index < cards.size():
				kept_cards.append(cards[index])
		retained["hand"] = kept_ids
		retained["hand_uids"] = kept_uids
		retained["hand_cards"] = kept_cards
		retained["hand_count"] = kept_uids.size()

func _process(_delta: float) -> void:
	if is_match_paused() or not is_presenting_actions():
		_progress_ms = Time.get_ticks_msec()
	elif Time.get_ticks_msec() - _progress_ms > PRESENTATION_TIMEOUT_MS:
		recover_presentation("presentation deadline")
	_update_device_navigation(_delta)
	if engine == null or _support == null:
		return
	_refresh_damage_previews()
	var value: Variant = engine.get("timer_seconds")
	var seconds := float(value) if value != null and multiplayer_mode and engine.winner < 0 else -1.0
	var signature := "%d:%d" % [ceili(seconds), int(engine.turn)]
	if signature != _last_timer_signature:
		_last_timer_signature = signature
		_support.set_turn_timer(seconds, int(engine.turn) == _shown_side)

func _sync_log() -> void:
	var turn_number: Variant = engine.get("turn_number")
	_combat_log.set_turn_context(int(turn_number) if turn_number != null else 0, "P")
	var raw_offset: Variant = engine.get("log_offset")
	var offset := int(raw_offset) if raw_offset != null else 0
	var end: int = offset + engine.log.size()
	if _log_cursor > end:
		_combat_log.clear()
		_log_cursor = 0
	_log_cursor = maxi(_log_cursor, offset)
	while _log_cursor < end:
		_combat_log.add_event(str(engine.log[_log_cursor - offset]), "normal", "match", engine.log_card_references(_log_cursor))
		_log_cursor += 1

func _log_card_reference(key: String) -> Dictionary:
	var card: Dictionary = engine.cards.get(key, {})
	return {"texture": Adapter.card_art(card), "name": str(card.name)} if not card.is_empty() else {}

func _notice(message: String, event_type: String = "normal") -> void:
	_combat_log.add_event(message, event_type, "hint")

func _on_dev_command(command: String) -> void:
	var first := command.strip_edges().to_lower().split(" ", false)[0] if not command.strip_edges().is_empty() else ""
	if first == "sandbox":
		if recovery_gate.is_valid():
			_notice("Sandbox edits are unavailable in recoverable matches.", "warning")
			return
		_sandbox.toggle_sandbox_mode()
	else:
		_combat_log.add_event("unknown command \"/%s\". Type /help for the list." % command, "warning", "dev")

func _creature_grid_cell(side: int, grid_index: int) -> Rect2:
	var field_x := PLAYER_FIELD_X if side == _shown_side else OPPONENT_FIELD_X
	var field_y := PLAYER_FIELD_Y if side == _shown_side else OPPONENT_FIELD_Y
	var inset_x := (CREATURE_FIELD_WIDTH - (CARD_EDGE + CREATURE_STEP.x * 8.0)) * 0.5
	var cell := Rect2(Vector2(field_x + inset_x + (grid_index % 9) * CREATURE_STEP.x,
		field_y + (grid_index / 9) * CREATURE_STEP.y), Vector2.ONE * CARD_EDGE)
	return cell

func _creature_cell(side: int, slot: int) -> Rect2:
	# Native slot order owns attacks and Flooding, but its presentation begins in
	# the seven-card centre row and expands from the middle outward. The remaining
	# sixteen slots fill the two eight-card outer rows in the same centre-out order.
	slot = clampi(slot, 0, 22)
	var center_columns: Array[int] = [3, 2, 4, 1, 5, 0, 6]
	var outer_columns: Array[int] = [3, 4, 2, 5, 1, 6, 0, 7]
	var native_row := 1 if slot < 7 else (0 if slot < 15 else 2)
	var column := center_columns[slot] if slot < 7 else outer_columns[slot - 7 if slot < 15 else slot - 15]
	var row := native_row if side == _shown_side else 2 - native_row
	var origin := _creature_grid_cell(side, 0).position + Vector2(0, row * CREATURE_STEP.y)
	origin.x += CREATURE_STEP.x * (1.0 + column if native_row == 1 else 0.5 + column)
	return Rect2(origin, Vector2.ONE * CARD_EDGE)

func _draw_creatures(side: int) -> void:
	var player := _display_player(side)
	var creatures: Array = player.get("creatures", [])
	var top := OPPONENT_FIELD_Y if side != _shown_side else PLAYER_FIELD_Y
	var left := OPPONENT_FIELD_X if side != _shown_side else PLAYER_FIELD_X
	var field := _panel(_content, Rect2(left, top, CREATURE_FIELD_WIDTH, CREATURE_FIELD_HEIGHT), PANEL_FILL, PANEL_EDGE)
	field.name = "Creatures%d" % side
	if bool(player.get("cloaked", false)) and side != local_side:
		_draw_cloak_fog(side, &"creatures", field.get_rect())
	field.mouse_filter = Control.MOUSE_FILTER_STOP
	if not field.has_meta("sandbox_connected"):
		field.set_meta("sandbox_connected", true)
		field.gui_input.connect(func(event: InputEvent) -> void:
			if _sandbox.handles_ctrl_click() and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
				var local_point: Vector2 = _stage.get_global_transform().affine_inverse() * event.global_position
				var closest_slot := 0
				var closest_distance := INF
				for candidate in 23:
					var distance := _creature_cell(side, candidate).get_center().distance_squared_to(local_point)
					if distance < closest_distance:
						closest_distance = distance
						closest_slot = candidate
				_sandbox.open_zone_editor(side, "creature", closest_slot)
				field.accept_event())
	var safe_slots := int(player.get("flooding_safe_slots", 23))
	if safe_slots < 23:
		for slot in range(safe_slots, 23):
			var flooded_cell := _creature_cell(side, slot)
			var water := _panel(_content, flooded_cell.grow(2), Color(0, 0, 0, 0), Color(0.2, 0.7, 0.95, 0.7))
			water.name = "FloodedSlot%d_%d" % [side, slot]
			water.z_index = 1
	for index in creatures.size():
		_draw_creature(side, creatures[index], index)
	if bool(player.get("cloaked", false)) and side != local_side:
		_draw_cloak_label(side, field.get_rect())

func _draw_creature(side: int, unit: Dictionary, fallback_slot: int = 0) -> void:
	var slot := clampi(int(unit.get("slot", fallback_slot)), 0, 22)
	var shown := unit.duplicate(true)
	shown["gravity_pull"] = int(_display_player(side).get("status", {}).get("gpull", 0)) == int(unit.get("uid", -1))
	var tile := _tile(shown, _creature_cell(side, slot), true)
	tile._ability.show()
	if not tile.has_meta("field_connected"):
		tile.set_meta("field_connected", true)
		tile.mouse_entered.connect(func() -> void: tile.z_index = 5)
		tile.mouse_exited.connect(func() -> void: tile.z_index = 4 if tile.selected else 2)
		tile.set_meta("side", side)
	if tile.z_index != 5:
		tile.z_index = 4 if tile.selected else 2

func _draw_cloak_fog(side: int, zone: StringName, rect: Rect2) -> void:
	var key := "cloak_fog:%d:%s" % [side, str(zone)]
	var fog: Control = _widgets.get(key)
	if fog == null:
		fog = Control.new()
		fog.name = "CloakFog%d%s" % [side, str(zone).capitalize()]
		fog.clip_contents = true
		fog.mouse_filter = Control.MOUSE_FILTER_IGNORE
		fog.z_index = 26
		_widgets[key] = fog
		var mask := ColorRect.new()
		mask.name = "DarknessMask"
		mask.color = Color(0.015, 0.01, 0.025, 1.0)
		mask.mouse_filter = Control.MOUSE_FILTER_IGNORE
		mask.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		fog.add_child(mask)
		if ParticleQuality.enabled(&"iconic_elements"):
			var particles := CPUParticles2D.new()
			particles.name = "DarknessFogParticles"
			var particle_preset: Resource = SharedParticlePresetLibrary.load_by_id(
				"iconic_elements_quanta_generation", &"iconic_elements")
			if particle_preset == null:
				particle_preset = SharedParticlePreset.new()
			particle_preset.apply_to(particles, maxf(rect.size.x, rect.size.y),
				_quanta_particle_palette(11).colors)
			particles.one_shot = false
			particles.amount = 144
			ParticleQuality.apply_to(particles, &"iconic_elements")
			particles.lifetime = 3.2
			particles.explosiveness = 0.0
			particles.emission_rect_extents = rect.size * 0.5
			particles.direction = Vector2.UP
			particles.spread = 180.0
			particles.gravity = Vector2.ZERO
			particles.initial_velocity_min = 4.0
			particles.initial_velocity_max = 12.0
			particles.scale_amount_min = 5.0
			particles.scale_amount_max = 9.0
			if particles.material is CanvasItemMaterial:
				(particles.material as CanvasItemMaterial).blend_mode = CanvasItemMaterial.BLEND_MODE_MIX
			particles.emitting = true
			fog.add_child(particles)
	_seen_widgets[key] = true
	_place(_content, fog, rect.grow(-4))
	var particles := fog.get_node_or_null("DarknessFogParticles") as CPUParticles2D
	if particles != null:
		particles.position = fog.size * 0.5
		particles.emission_rect_extents = fog.size * 0.5

func _draw_cloak_label(side: int, rect: Rect2) -> void:
	var key := "cloak_label:%d" % side
	var label: Label = _widgets.get(key)
	if label == null:
		label = Label.new()
		label.name = "CloakedLabel%d" % side
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_color_override("font_color", Color.WHITE)
		label.add_theme_color_override("font_outline_color", Color(0.78, 0.9, 1.0, 0.9))
		label.add_theme_color_override("font_shadow_color", Color(1, 1, 1, 0.72))
		label.add_theme_constant_override("outline_size", 10)
		label.add_theme_constant_override("shadow_outline_size", 16)
		label.z_index = 28
		_widgets[key] = label
	_seen_widgets[key] = true
	label.text = "CLOAKED"
	label.add_theme_font_size_override("font_size", 66)
	_place(_content, label, rect)

func _draw_hand(side: int, rect: Rect2) -> void:
	_panel(_content, rect, PANEL_FILL, PANEL_EDGE).name = "HandSection%d" % side
	var key := "silence:%d" % side
	var silence: PanelContainer = _widgets.get(key)
	if silence == null:
		silence = PanelContainer.new()
		silence.name = "SilencedHand%d" % side
		silence.mouse_filter = Control.MOUSE_FILTER_IGNORE
		silence.z_index = 12
		silence.add_theme_stylebox_override("panel", Adapter.panel_style(Color(0.18,0.03,0.28,0.25), Adapter.element_color(12), 2))
		var label := Label.new()
		label.text = "SILENCED"
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_color_override("font_color", Adapter.element_text_color(12))
		label.add_theme_color_override("font_outline_color", Color.BLACK)
		label.add_theme_constant_override("outline_size", 4)
		label.add_theme_font_size_override("font_size", 25)
		silence.add_child(label)
		_widgets[key] = silence
	_seen_widgets[key] = true
	_place(_content, silence, Rect2(rect.position+Vector2(4,4), Vector2(rect.size.x-8,44)))
	# Native status serializes only nonzero entries; omitted casts is exactly zero.
	silence.visible = int(_display_player(side).get("status", {}).get("casts", 0)) == 0
	if _hands.has(side):
		return
	var hand := ElementsHand.new()
	hand.name = "PlayerHand" if side == _shown_side else "OpponentHand"
	_place(_content, hand, rect.grow(-4))
	hand.card_pressed.connect(func(index: int) -> void:
		if _sandbox.handles_ctrl_click():
			var visible: Dictionary = _live_players.get(side, {})
			if index >= 0 and index < visible.get("hand_cards", []).size() and not bool(visible.hand_cards[index].get("hidden", false)):
				_sandbox.open_card_editor(side, int(visible.hand_cards[index].uid))
			else:
				_sandbox.open_hand_editor(side)
			return
		if side == local_side:
			_hand_selected(index)
		else:
			var visible := _display_player(side)
			if index < visible.get("hand_uids", []).size():
				_target(side, int(visible.hand_uids[index])))
	hand.hover_preview_requested.connect(_show_hover_preview)
	hand.hover_preview_ended.connect(_hide_hover_preview)
	hand.gui_input.connect(func(event: InputEvent) -> void:
		if _sandbox.handles_ctrl_click() and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_sandbox.open_hand_editor(side)
			hand.accept_event())
	_hands[side] = hand
	if side == _shown_side:
		_hand_area = hand

func _refresh_hand() -> void:
	for side: int in _hands:
		# Manual actions stay on the same turn and may overlap their cosmetic tails,
		# so their committed hand is immediately actionable. A blocking action can
		# cross the turn boundary: retain its complete old hand until the causal
		# sequence releases rather than disclosing the next turn's draw early.
		var visible: Dictionary = _visible_players.get(side, {}) if _blocking_sequence_active \
			else _live_players.get(side, _visible_players.get(side, {}))
		var silence: Control = _widgets.get("silence:%d" % side)
		if is_instance_valid(silence): silence.visible = int(visible.get("status", {}).get("casts", 0)) == 0
		var data: Array = []
		for index in visible.get("hand_cards", []).size():
			var card: Dictionary = visible.hand_cards[index].duplicate(true)
			card["presentation_in_hand"] = true
			card["presentation_hand_index"] = index
			card["presentation_playable"] = side == local_side and _my_turn() and bool(card.get("can_play", false))
			var targetable := _can_target(side, int(card.get("uid", -1)))
			card["presentation_targetable"] = targetable or side == local_side and _discard_mode
			card["presentation_selected"] = side == local_side and _pending_hand == index
			card["presentation_dimmed"] = side == local_side and not _discard_mode and not targetable and (not _my_turn() or not card.get("can_play", false))
			data.append(card)
		_hands[side].update_cards(data)
	_end_button.disabled = not _my_turn()
	_end_button.text = "DISCARD" if _discard_mode else "DONE (spacebar)" if _my_turn() else "MATCH OVER" if engine.winner >= 0 else "WATCHING" if local_side < 0 else "OPPONENT'S TURN"
	_end_button.tooltip_text = "Choose a hand card to discard and end the turn" if _discard_mode else "Finish your turn (Spacebar)"

func _display_player(side: int) -> Dictionary:
	return _visible_players.get(side, {})

func _hand_data(index: int) -> Dictionary:
	if local_side < 0 or index < 0 or index >= engine.players[local_side].hand.size():
		return {}
	var card: Dictionary = engine.hand_card(local_side, index).duplicate()
	card["presentation_in_hand"] = true
	return card

func _events_after_layout(generation: int) -> void:
	# Scroll restoration and Container sorting are deferred by Godot. Event positions
	# must use their settled transforms, including when several refreshes share a frame.
	await get_tree().process_frame
	_process_settled_events.call_deferred(generation)

func _process_settled_events(generation: int) -> void:
	if is_inside_tree() and generation == _refresh_generation:
		_settled_generation = generation
		for side: int in _permanent_scrolls:
			var scroll: ScrollContainer = _permanent_scrolls[side]
			var clip: Control = _permanent_effects[side]
			var bar := scroll.get_h_scroll_bar()
			var visible_height := scroll.size.y - (bar.size.y if bar.visible else 0.0)
			clip.position = scroll.position - Vector2(0, PERMANENT_EFFECT_OVERFLOW)
			clip.size = Vector2(scroll.size.x, visible_height + PERMANENT_EFFECT_OVERFLOW)
			clip.get_child(0).position.y = PERMANENT_EFFECT_OVERFLOW
		_process_events()
		_previous_unit_centers.clear()

func _process_events() -> void:
	var events: Variant = engine.visible_events(local_side) if engine.has_method("visible_events") else engine.get("events")
	if not events is Array:
		return
	var new_events: Array[Dictionary] = []
	for event: Dictionary in events:
		var event_id := int(event.get("id", 0))
		if event_id <= _last_event_id:
			continue
		_last_event_id = event_id
		if bool(event.get("hidden", false)):
			continue
		new_events.append(event)
	for event: Dictionary in _presentation_ordered_events(new_events):
		if str(event.get("type", "")) == "ability_resolved":
			var custom := AbilityPresentation.resolve(_event_source_card(event), event)
			if not str(custom.get("sound_effect_id", "")).is_empty() or not str(custom.get("impact_particle_id", "")).is_empty():
				_queue_combat_event(event)
				continue
			if not SemanticAV.private_enabled():
				continue
			var offset := SemanticAV.enhancement_offset(event, _event_source_card(event), new_events, engine.cards)
			if offset == 0:
				continue
			event["enhancement_offset"] = offset
			_queue_combat_event(event)
			continue
		match str(event.get("type", "")):
			"quanta", "semantic_av", "contributor", "state_changed": _queue_combat_event(event)
			"ability_used": _play_event_sound(event, &"attack_magic")
			"ability_name":
				if SemanticAV.private_enabled():
					_queue_combat_event(event)
			"ability_target": _queue_combat_event(event)
			"attack_target": _queue_combat_event(event)
			"health_change": _queue_combat_event(event)
			"death": _queue_combat_event(event)
			"remove": _queue_combat_event(event)
			"replace", "summon": _queue_combat_event(event)
			"play":
				var id := str(event.get("card_id", ""))
				var played_kind := str(engine.cards.get(id, {}).get("kind", ""))
				if SemanticAV.private_enabled() and played_kind in ["creature", "pillar", "permanent", "weapon", "shield"]:
					SemanticAV.play_field_card(played_kind, int(event.side), get_instance_id())
				if played_kind == "spell":
					if SemanticAV.private_enabled():
						var has_effect := new_events.any(func(fx: Dictionary): return int(fx.get("source_uid", -1)) == int(event.get("source_uid", -2)) and str(fx.get("type", "")) in ["ability_target", "ability_name"])
						if not has_effect:
							SemanticAV.play({"type": "ability_used", "audio_owner": get_instance_id(), "source_uid": event.get("source_uid", -1), "presentation_id": str(event.get("sequence", engine.events.size()))}, engine.cards.get(id, {}))
					else:
						_play_card_sound(engine.cards.get(id, {}), &"attack_magic")
				if int(event.side) != _shown_side and engine.cards.has(id):
					_support.flash_presentation(Adapter.presentation(engine.cards[id]))
	_unseen_combat_events = false
	_unseen_face_attacks = false
	_unseen_automatic_attacks = false
	if not _draining_combat_events and _coin_flip_presenting:
		_drain_combat_events.call_deferred()

func _presentation_ordered_events(source: Array[Dictionary]) -> Array[Dictionary]:
	# Native observation order is causal, including resource mutations.
	return source.duplicate()

func _summarize_unseen_events() -> Dictionary:
	var result := {"combat": false, "face": false, "automatic": false,
		"blocking": false, "sources": {}}
	var events: Variant = engine.visible_events(local_side) if engine.has_method("visible_events") else engine.get("events")
	if not events is Array:
		return result
	for event: Dictionary in events:
		if int(event.get("id", 0)) <= _last_event_id or bool(event.get("hidden", false)):
			continue
		var event_type := str(event.get("type", ""))
		if event_type in ["attack_target", "health_change", "ability_target", "ability_name", "death", "remove", "replace", "summon", "quanta", "contributor", "state_changed", "semantic_av"]:
			result.combat = true
			result.blocking = bool(result.blocking) or bool(event.get("blocks_input", true))
		if event_type == "health_change" and str(event.get("target_kind", "")) == "player":
			# Hold the pre-effect identity HP for healing/damage sequences even when
			# they are not paired with an explicit face-attack observation.
			result.face = true
		if event_type == "attack_target":
			result.automatic = true
			if str(event.get("target_kind", "")) == "player":
				result.face = true
		var uid := int(event.get("source_uid", -1))
		if uid >= 0:
			result.sources[uid] = true
	return result

func _queue_combat_event(source_event: Dictionary) -> void:
	var event := _combat_event_with_positions(source_event)
	_blocking_sequence_active = _blocking_sequence_active or bool(event.get("blocks_input", true))
	var target_uid := int(event.get("target_uid", -1))
	if str(event.get("type", "")) == "health_change" and str(event.get("target_kind", "")) != "player" \
			and target_uid >= 0 and not _presented_unit_hp.has(target_uid):
		var hp_after := int(event.get("hp_after", 0))
		_presented_unit_hp[target_uid] = hp_after - int(event.get("amount", 0))
		_set_presented_unit_hp(target_uid, int(_presented_unit_hp[target_uid]))
	_pending_combat_events.append(event)
	if not _draining_combat_events:
		_drain_combat_events.call_deferred()

func _combat_event_with_positions(source_event: Dictionary) -> Dictionary:
	var event := source_event.duplicate(true)
	if str(event.get("source_kind", "")).is_empty():
		event["source_kind"] = str(_event_source_card(event).get("kind", ""))
	var source := int(event.get("source_uid", -1))
	var target := int(event.get("target_uid", -1))
	if str(event.get("source_kind", "")) == "spell":
		var mark_frame := _content.get_node_or_null("Mark%d" % int(event.get("source_side", -1))) as Control
		if is_instance_valid(mark_frame):
			event["source_position"] = mark_frame.get_global_rect().get_center()
		else:
			var source_identity: Control = _identities.get(int(event.get("source_side", -1)))
			if is_instance_valid(source_identity):
				event["source_position"] = source_identity.get_global_rect().get_center()
	elif str(event.get("source_kind", "")) == "player":
		var source_identity: Control = _identities.get(int(event.get("source_side", -1)))
		if is_instance_valid(source_identity):
			event["source_position"] = source_identity.get_global_rect().get_center()
	elif _unit_controls.has(source):
		event["source_position"] = _unit_controls[source].get_global_rect().get_center()
	elif _previous_unit_centers.has(source):
		event["source_position"] = _previous_unit_centers[source]
	elif str(event.get("cause", "")) == "ability":
		# An AOE spell has already left the hand by presentation time.
		var mark_frame := _content.get_node_or_null("Mark%d" % int(event.get("source_side", -1))) as Control
		if is_instance_valid(mark_frame):
			event["source_position"] = mark_frame.get_global_rect().get_center()
	if str(event.get("target_kind", "")) == "player":
		var target_identity: Control = _identities.get(int(event.get("target_side", -1)))
		if is_instance_valid(target_identity):
			event["target_position"] = target_identity.get_global_rect().get_center()
	elif _unit_controls.has(target):
		event["target_position"] = _unit_controls[target].get_global_rect().get_center()
	elif _previous_unit_centers.has(target):
		event["target_position"] = _previous_unit_centers[target]
	for role: String in ["source", "target"]:
		var slot := int(event.get(role + "_slot", -1))
		var side := int(event.get(role + "_side", -1))
		var kind := str(event.get(role + "_kind", ""))
		if not event.has(role + "_position") and side in [0,1]:
			if kind in ["shield", "weapon"]:
				event[role+"_position"] = _content.get_global_transform() * _equipment_cell(side, kind).get_center()
			elif bool(event.get(role+"_hidden", false)):
				var zone := "creatures" if kind == "creature" else "permanents"
				var fog: Control = _widgets.get("cloak_fog:%d:%s" % [side,zone])
				if is_instance_valid(fog): event[role+"_position"] = fog.get_global_rect().get_center()
		if not event.has(role + "_position") and kind == "creature" and slot >= 0 and side in [0, 1]:
			event[role + "_position"] = _content.get_global_transform() * _creature_cell(side, slot).get_center()
	return event

func _drain_combat_events() -> void:
	# Several events may schedule a drain in one frame. Once the first drain
	# settles, later empty callbacks must not finish/rebind the board again.
	if _pending_combat_events.is_empty() and not _coin_flip_presenting:
		return
	_timeline.start()

func _present_combat_beat(group: Array[Dictionary]) -> void:
	_active_beat = group.duplicate(true)
	_progress_ms = Time.get_ticks_msec()
	Diagnostics.record("beat", {"match": engine.match_id, "revision": engine.revision,
		"ids": group.map(func(e: Dictionary): return e.get("id", -1)), "pending": _pending_combat_events.size(), "epoch": _presentation_epoch})
	# A beat owns one causal effect. State changes happen at tracer arrival; shield
	# retaliation starts at that same boundary and returns to the original source.
	_beat_in_flight = true
	var traces: Array[Dictionary] = []
	for event: Dictionary in group:
		if str(event.get("type", "")) in ["ability_target", "attack_target"]:
			traces.append(event)
	if traces.is_empty():
		var synthetic_targets: Dictionary = {}
		for event: Dictionary in group:
			if str(event.get("type", "")) == "health_change" \
					and str(event.get("cause", "")) == "ability" and int(event.get("amount", 0)) < 0:
				var target_uid := int(event.get("target_uid", -1))
				if not synthetic_targets.has(target_uid):
					var trace := event.duplicate(true)
					trace["type"] = "ability_target"
					trace["damage"] = -int(event.get("amount", 0))
					traces.append(trace)
					synthetic_targets[target_uid] = true
	if traces.is_empty():
		_present_arrived_events(group)
		_beat_in_flight = false
		return
	var arrival_state := {"left": traces.size()}
	for trace: Dictionary in traces:
		_show_ability_tracer(trace, func() -> void:
			arrival_state.left = int(arrival_state.left) - 1
			if int(arrival_state.left) > 0:
				return
			_present_trace_arrival(group, traces))

func _present_trace_arrival(group: Array[Dictionary], traces: Array[Dictionary]) -> void:
	var attacker_uids: Dictionary = {}
	for trace: Dictionary in traces:
		if str(trace.get("type", "")) == "attack_target":
			attacker_uids[int(trace.get("source_uid", -1))] = trace
			if str(trace.get("target_kind", "")) == "shield" and trace.has("target_charges_after"):
				_set_presented_unit_value(int(trace.get("target_side", -1)),
					int(trace.get("target_uid", -1)), "charges", int(trace.target_charges_after))
		elif int(trace.get("damage", 0)) == 0:
			_apply_presented_unit_state(int(trace.get("target_side", -1)), int(trace.get("target_uid", -1)), [], trace.get("state_after", {}))
	var primary: Array[Dictionary] = []
	var returns: Array[Dictionary] = []
	for event: Dictionary in group:
		if (attacker_uids.has(int(event.get("target_uid", -1))) and (str(event.get("type", "")) in ["death", "remove"] \
				or str(event.get("type", "")) == "health_change" \
				and int(event.get("source_uid", -1)) != int(event.get("target_uid", -1)))) \
				or str(event.get("type", "")) == "replace" and attacker_uids.has(int(event.get("source_uid", -1))):
			returns.append(event)
		else:
			primary.append(event)
	_present_arrived_events(primary)
	var return_traces: Array[Dictionary] = []
	var damage_return: Dictionary = {}
	for event: Dictionary in returns:
		if str(event.get("type", "")) == "health_change":
			damage_return = event.duplicate(true)
			break
	if not damage_return.is_empty():
		damage_return["type"] = "ability_target"
		damage_return["damage"] = maxi(0, -int(damage_return.get("amount", 0)))
		damage_return["attack_type"] = Constants.AttackType.MELEE
		return_traces.append(damage_return)
	for trace: Dictionary in traces:
		var status_return := _shield_status_return_trace(trace)
		if not status_return.is_empty():
			return_traces.append(status_return)
	if return_traces.is_empty():
		_present_arrived_events(returns)
		_beat_in_flight = false
		return
	_beat_in_flight = true
	var return_state := {"left": return_traces.size()}
	for index in return_traces.size():
		var return_trace: Dictionary = return_traces[index]
		return_trace["automatic_attack_return"] = bool(return_trace.get("blocks_input", false))
		# Reverse tracers share the attack path without painting directly over it or each other.
		var from_position: Variant = return_trace.get("source_position")
		var to_position: Variant = return_trace.get("target_position")
		if from_position is Vector2 and to_position is Vector2:
			var direction: Vector2 = (to_position - from_position).normalized()
			var perpendicular := Vector2(-direction.y, direction.x)
			var lane := 1.0 if return_traces.size() == 1 \
				else float(index) - float(return_traces.size() - 1) * 0.5
			return_trace["tracer_offset"] = perpendicular * 20.0 * lane
		_show_ability_tracer(return_trace, func() -> void:
			if bool(return_trace.get("status_return", false)):
				_apply_presented_unit_state(int(return_trace.get("target_side", -1)),
					int(return_trace.get("target_uid", -1)), ["frozen", "delayed"], {"frozen": int(return_trace.get("source_frozen_after", 0)), "delayed": int(return_trace.get("source_delayed_after", 0))})
			return_state.left = int(return_state.left) - 1
			if int(return_state.left) == 0:
				_present_arrived_events(returns)
				_beat_in_flight = false)

func _shield_status_return_trace(attack: Dictionary) -> Dictionary:
	if str(attack.get("type", "")) != "attack_target" \
			or str(attack.get("target_kind", "")) != "shield":
		return {}
	var attacker_uid := int(attack.get("source_uid", -1))
	var attacker_tile: Control = _unit_controls.get(attacker_uid)
	if not is_instance_valid(attacker_tile):
		return {}
	var gained_freeze := int(attack.get("source_frozen_after", 0)) > int(attacker_tile.data.get("frozen", 0))
	var gained_delay := int(attack.get("source_delayed_after", 0)) > int(attacker_tile.data.get("delayed", 0))
	if not gained_freeze and not gained_delay:
		return {}
	var result := attack.duplicate(true)
	result["type"] = "ability_target"
	result["source_side"] = int(attack.get("target_side", -1))
	result["target_side"] = int(attack.get("source_side", -1))
	result["source_uid"] = int(attack.get("target_uid", -1))
	result["target_uid"] = attacker_uid
	result["source_kind"] = "shield"
	result["target_kind"] = str(attack.get("source_kind", "creature"))
	result["source_card_id"] = ""
	result["source_position"] = attack.get("target_position")
	result["target_position"] = attack.get("source_position")
	result["damage"] = 0
	result["attack_type"] = Constants.AttackType.RANGED
	result["status_return"] = true
	var shield_card := _event_source_card(result)
	result["element"] = int(shield_card.get("element", attack.get("element", 0)))
	return result

func _present_arrived_events(events: Array[Dictionary]) -> void:
	var shown_effects: Dictionary = {}
	for event: Dictionary in events:
		if event.has("state_after") and str(event.get("type", "")) != "quanta":
			_apply_presented_unit_state(int(event.get("target_side", event.get("side", -1))), int(event.get("target_uid", event.get("uid", -1))), [], event.state_after)
		if str(event.get("type", "")) == "state_changed":
			_present_unit_snapshot(event)
		_present_semantic_av(event)
		var ability_name := str(event.get("ability_name", ""))
		var target_position: Variant = event.get("target_position")
		var effect_key := "%d:%s" % [int(event.get("target_uid", -1)), ability_name]
		if not ability_name.is_empty() and target_position is Vector2 and not shown_effects.has(effect_key) \
				and str(event.get("type", "")) in ["ability_name", "health_change", "death", "remove"]:
			shown_effects[effect_key] = true
			_show_numeric_text(target_position + Vector2(0, 26), ability_name,
				Adapter.element_text_color(int(event.get("element", 0))), Timing.duration(1.0))
		match str(event.get("type", "")):
			"health_change":
				_show_health_change(event)
				_tick_presented_player_hp(event)
				_tick_presented_unit_hp(event)
				_present_bond_total(event)
			"death", "remove": _present_death(event)
			"replace": _present_replacement(event)
			"summon": _present_summon(event)
			"quanta": _show_quanta_change(event)
			"contributor":
				var link := event.duplicate(true)
				link["attack_type"] = Constants.AttackType.RANGED
				_show_ability_tracer(link)

func _present_unit_snapshot(event: Dictionary) -> void:
	var unit: Dictionary = event.get("unit_after", {})
	var side := int(event.get("side", -1))
	var uid := int(event.get("target_uid", -1))
	if unit.is_empty() or side not in [0, 1] or uid < 0: return
	var kind := str(unit.get("kind", ""))
	if not _unit_controls.has(uid):
		_unit_sides[uid] = side
		if kind == "creature":
			if _presentation_players.has(side): _presentation_players[side].creatures.append(unit.duplicate(true))
			_visible_players[side].creatures.append(unit.duplicate(true))
			_draw_creature(side, unit)
		elif kind in ["weapon", "shield"]:
			var old_uid := int(_visible_players[side].get(kind, {}).get("uid", -1))
			var old: Control = _unit_controls.get(old_uid)
			if is_instance_valid(old): old.hide()
			_unit_controls.erase(old_uid)
			if _presentation_players.has(side): _presentation_players[side][kind] = unit.duplicate(true)
			_visible_players[side][kind] = unit.duplicate(true)
			var panel: Control = _content.get_node_or_null("Equipment%d" % side)
			if panel != null: _draw_equipment(side, panel.get_rect())
		elif kind in ["permanent", "pillar"]:
			if _presentation_players.has(side): _presentation_players[side].pillars.append(unit.duplicate(true))
			_visible_players[side].pillars.append(unit.duplicate(true))
			var panel: Control = _content.get_node_or_null("Permanents%d" % side)
			if panel != null: _draw_permanents(side, panel.get_rect())
	_apply_presented_unit_state(side, uid, unit.keys(), unit)

func _present_bond_total(event: Dictionary) -> void:
	if int(event.get("amount", 0)) <= 0 or str(event.get("target_kind", "")) != "player": return
	var source := _event_source_card(event)
	if not Adapter._has_skill(source, "empathy"): return
	var revision_key := str(event.get("presentation_id", "")).get_slice(":", 0)
	var key := "%s:%d" % [revision_key, int(event.get("source_uid", -1))]
	if _bond_shown.has(key): return
	var matching: Array = engine.events.filter(func(e: Dictionary): return str(e.get("type", "")) == "health_change" and int(e.get("amount", 0)) > 0 and str(e.get("target_kind", "")) == "player" and int(e.get("source_uid", -2)) == int(event.get("source_uid", -1)) and str(e.get("presentation_id", "")).get_slice(":", 0) == revision_key)
	if not matching.is_empty() and int(matching[-1].get("id", -1)) != int(event.get("id", -2)): return
	var total := 0
	for healing: Dictionary in matching: total += int(healing.amount)
	_bond_shown[key] = true
	if _bond_shown.size() > 128: _bond_shown.erase(_bond_shown.keys()[0])
	var tile: Control = _unit_controls.get(int(event.get("source_uid", -1)))
	if is_instance_valid(tile):
		_show_numeric_text(tile.get_global_rect().get_center(), "+%d" % total, Color("77dd83"), Timing.duration(1.0))

func _present_semantic_av(event: Dictionary) -> void:
	if str(event.get("type", "")) in ["attack_target", "ability_target"]:
		return # The tracer owns this event's sound at arrival.
	event["audio_owner"] = get_instance_id()
	var source_card := _event_source_card(event)
	var settings := AbilityPresentation.resolve(source_card, event)
	var visual_key := _custom_visual_key(event, source_card)
	var custom_impact := str(settings.get("impact_particle_id", ""))
	if str(event.get("type", "")) == "ability_resolved" and not custom_impact.is_empty() and not _custom_visual_actions.has(visual_key):
		_custom_visual_actions[visual_key] = true
		if custom_impact != "__none__":
			var at: Variant = event.get("target_position", event.get("source_position"))
			if at is Vector2:
				if SharedParticlePresetLibrary.load_by_id(custom_impact, &"iconic_elements") == null: custom_impact = "common_element_impact"
				var source_tile: Control = _unit_controls.get(int(event.get("source_uid", -1)))
				var scale_factor := maxf(.3, source_tile.size.x / 100.0) if is_instance_valid(source_tile) else 1.0
				_ability_tracers.play_particle_at(at, StringName(custom_impact), Constants.ElementType.NONE, Adapter.element_text_color(int(source_card.get("element", 0))), scale_factor, &"iconic_elements")
	var effect := SemanticAV.play(event, source_card)
	if not custom_impact.is_empty(): return
	if effect.is_empty() or str(effect.particle).is_empty() or not ParticleQuality.enabled(&"iconic_elements"):
		return
	var position: Variant = event.get("target_position", event.get("source_position"))
	if position is Vector2 and _ability_tracers != null:
		var color := Adapter.element_color(2 if str(effect.semantic) == "poison_applied" else 5)
		if str(effect.semantic) == "neuro_applied":
			color = Adapter.state_color("neuro")
		_ability_tracers.play_particle_at(position, StringName(effect.particle), Constants.ElementType.NONE, color)

func _presentation_completed() -> void:
	_active_beat.clear()
	_progress_ms = Time.get_ticks_msec()
	_hold_presented_player_hp = false
	_blocking_sequence_active = false
	_presentation_players.clear()
	_presented_unit_hp.clear()
	# Cancellation also settles the timeline as the view and its children leave the tree.
	if not is_inside_tree() or is_queued_for_deletion() \
			or not is_instance_valid(_content) or not _content.is_inside_tree():
		return
	refresh()
	_sync_presented_player_hp()

func _combat_effects_active() -> bool:
	return _coin_flip_presenting or not _floating_health.is_empty() or not _floating_quanta.is_empty() \
		or not _floating_quanta_table.is_empty() or not _quanta_wipes.is_empty() \
		or not _death_effects.is_empty() \
		or (_ability_tracers != null and not _ability_tracers.is_idle())

## Causal completion for AI, LAN acknowledgements and post-game mounting. Cosmetic tails are independent.
## Manual player input uses the narrower blocking-sequence policy below.
func is_presenting_actions() -> bool:
	return _draining_combat_events or not _pending_combat_events.is_empty() \
		or _unseen_combat_events or _beat_in_flight or _coin_flip_presenting

func _input_presentation_blocked() -> bool:
	return _coin_flip_presenting or _blocking_sequence_active

func recover_presentation(reason: String) -> void:
	# Rules have already committed atomically. Reconcile display to that revision,
	# never reissue a command or infer a winner/reward from a failed animation.
	Diagnostics.record("presentation_reconcile", {"reason": reason, "match": engine.match_id,
		"revision": engine.revision, "active": _active_beat, "pending": _pending_combat_events,
		"effects": _ability_tracers._particle_effects.size() if _ability_tracers != null else 0})
	Diagnostics.save()
	_presentation_epoch += 1
	_quanta_replay_until.clear()
	_custom_visual_actions.clear()
	SemanticAV.cancel_owner(get_instance_id())
	_beat_in_flight = false
	_coin_flip_presenting = false
	if _ability_tracers != null: _ability_tracers.clear_all()
	_timeline.cancel()
	_presentation_completed()
	_notice("Animation interrupted. The board was restored to the committed action; diagnostic saved.", "error")

func wait_for_presentations() -> void:
	while is_inside_tree() and is_presenting_actions():
		await get_tree().process_frame

func _tracer_source_occlusion(event: Dictionary) -> Rect2:
	var origin: Vector2 = event.get("source_position", Vector2.ZERO)
	var side := int(event.get("source_side", -1))
	for zone: String in ["creatures", "permanents"]:
		var fog: Control = _widgets.get("cloak_fog:%d:%s" % [side, zone])
		if is_instance_valid(fog) and fog.is_visible_in_tree() and fog.get_global_rect().has_point(origin):
			return fog.get_global_rect()
	var tile: Control = _unit_controls.get(int(event.get("source_uid", -1)))
	return tile.get_global_rect() if is_instance_valid(tile) else Rect2()

func _tracer_color(_event: Dictionary, element: int) -> Color:
	return Adapter.element_text_color(element)

func _show_ability_tracer(event: Dictionary, on_arrival: Callable = Callable()) -> void:
	# Targeted casts describe an interaction even when it buffs, freezes or otherwise
	# changes no HP. Automatic attacks also retain a zero-damage shield endpoint so
	# a successful full block remains visible.
	var event_type := str(event.get("type", ""))
	var dodged := event_type == "attack_target" and str(event.get("outcome", "")) == "dodge" and not bool(event.get("shield_absorbed", false))
	var duration := Timing.tracer_duration()
	if duration <= 0.0:
		if not dodged and event_type != "contributor":
			_play_event_sound(event, &"attack_magic" if event_type == "ability_target" else &"attack_physical")
		if on_arrival.is_valid():
			on_arrival.call()
		return
	var source_position: Variant = event.get("source_position")
	var target_position: Variant = event.get("target_position")
	if not source_position is Vector2 or not target_position is Vector2:
		if on_arrival.is_valid():
			on_arrival.call()
		return
	var tracer_damage: int = maxi(0, int(event.get("damage", 0)))
	var source_card := _event_source_card(event)
	var element := int(event.get("element", 0))
	var settings := AbilityPresentation.resolve(source_card, event)
	_custom_visual_actions[_custom_visual_key(event, source_card)] = true
	if _custom_visual_actions.size() > 512: _custom_visual_actions.erase(_custom_visual_actions.keys()[0])
	var tracer_particle := AbilityPresentation.tracer(settings, ParticleDefaults.event_tracer(element, source_card, event))
	if tracer_particle != &"__none__" and SharedParticlePresetLibrary.load_by_id(str(tracer_particle), &"iconic_elements") == null:
		tracer_particle = ParticleDefaults.event_tracer(element, source_card, event)
	var effect_only := ParticleDefaults.effect_only(event, source_card) and str(settings.get("projectile_style", "")).is_empty() and str(settings.get("tracer_particle_id", "")).is_empty()
	if effect_only: tracer_particle = &""
	var authored_impact := StringName(str(settings.get("impact_particle_id", "")))
	var impact_particle := &"common_hit_sparks" if authored_impact == &"" and tracer_particle in [&"common_lightning_bolt", &"core_element_storm_beam"] else ParticleDefaults.impact_for(element, authored_impact)
	if impact_particle != &"__none__" and SharedParticlePresetLibrary.load_by_id(
			str(impact_particle), &"iconic_elements") == null:
		impact_particle = ParticleDefaults.impact_for(element)
	var request := AttackArrowsOverlay.FlashRequest.new(source_position, target_position,
		tracer_damage, Constants.ElementType.NONE)
	request.duration_scale = duration
	var source_tile: Control = _unit_controls.get(int(event.get("source_uid", -1)))
	request.vfx_scale = maxf(.3, source_tile.size.x / 100.0) if is_instance_valid(source_tile) else 1.0
	request.source_occlusion = _tracer_source_occlusion(event)
	request.attack_type = Constants.AttackType.RANGED if effect_only else int(event.get("attack_type", Constants.AttackType.MELEE))
	request.offset = event.get("tracer_offset", Vector2.ZERO)
	request.color_override = _tracer_color(event, element)
	request.tracer_particle_id = tracer_particle
	request.impact_particle_id = impact_particle
	if authored_impact == &"" and impact_particle == &"common_hit_sparks":
		request.impact_color_override = _tracer_color(event, element)
	request.particle_context = &"iconic_elements"
	request.tracer_options = settings.get("beam_parameters",{})
	if (event_type == "attack_target" and bool(event.get("blocks_input", false))) or bool(event.get("automatic_attack_return", false)):
		# A native tracer traverses within one original frame; launch deadlines
		# remain independent of its cosmetic hold/fade lifetime.
		request.travel_seconds = Timing.duration(1.0 / 21.0)
	elif SemanticAV.ability_key(event, source_card) in ["lightning", "thunderstorm", "rain of fire"]:
		request.instant_impact = true
	if event_type == "ability_target" and int(event.get("source_uid", -1)) == int(event.get("target_uid", -2)) \
			and tracer_damage == 0:
		request.tracer_particle_id = &"__none__"
		request.impact_particle_id = &"common_buff_rise" if authored_impact == &"" else impact_particle
		request.impact_color_override = _tracer_color(event, element)
		request.instant_impact = true
	var epoch := _presentation_epoch
	request.arrived.connect(func() -> void:
		if epoch != _presentation_epoch or not is_inside_tree() or is_queued_for_deletion(): return
		if not dodged and event_type != "contributor":
			_play_event_sound(event, &"attack_magic" if event_type == "ability_target" else &"attack_physical")
		if event_type == "attack_target" and str(event.get("source_kind", "")) == "creature":
			_show_numeric_text(source_position, "BLOCK" if bool(event.get("shield_absorbed", false)) else "MISS" if dodged or tracer_damage == 0 else str(tracer_damage), Color("ff7777"), duration)
			if dodged:
				AudioMgr.play_sfx(&"attack_miss", 0.05)
		if on_arrival.is_valid():
			on_arrival.call())
	_ability_tracers.add_flash_request(request)

func _tick_presented_player_hp(event: Dictionary) -> void:
	if str(event.get("type", "")) != "health_change" or str(event.get("target_kind", "")) != "player":
		return
	var side: int = int(event.get("target_side", -1))
	if side not in [0, 1] or not _presented_player_hp.has(side):
		return
	var delta := int(event.get("amount", 0))
	var shown_hp: int = int(event.get("hp_after", int(_presented_player_hp[side]) + delta))
	_presented_player_hp[side] = shown_hp
	var identity: IdentitySquare = _identities.get(side)
	var player: Dictionary = _display_player(side)
	if identity != null and not player.is_empty():
		identity.update_hp(shown_hp, int(event.get("max_hp", player.get("max_hp", 100))))

func _sync_presented_player_hp() -> void:
	for side: int in [0, 1]:
		var player: Dictionary = _display_player(side)
		if player.is_empty():
			continue
		var hp: int = int(player.get("hp", 0))
		_presented_player_hp[side] = hp
		var identity: IdentitySquare = _identities.get(side)
		if identity != null:
			identity.update_hp(hp, int(player.get("max_hp", 100)))

func _tick_presented_unit_hp(event: Dictionary) -> void:
	if str(event.get("type", "")) != "health_change" or str(event.get("target_kind", "")) == "player":
		return
	var uid := int(event.get("target_uid", -1))
	if uid < 0:
		return
	var hp_after := int(event.get("hp_after", int(_presented_unit_hp.get(uid, 0)) + int(event.get("amount", 0))))
	_presented_unit_hp[uid] = hp_after
	var tile: Control = _unit_controls.get(uid)
	if is_instance_valid(tile):
		tile.data["hp"] = hp_after
		if event.has("attack_after"):
			tile.data["attack"] = int(event.attack_after)
		tile.refresh_presentation()
	if hp_after <= 0:
		# The tracer endpoint was captured when the event entered the queue. The retained card can
		# therefore disappear in this same impact beat instead of lingering until every tail finishes.
		_hide_presented_unit(uid)

func _set_presented_unit_hp(uid: int, hp: int) -> void:
	var tile: Control = _unit_controls.get(uid)
	if not is_instance_valid(tile):
		return
	tile.data["hp"] = hp
	tile.refresh_presentation()

func _apply_presented_unit_state(side: int, uid: int, requested_keys: Array = [], snapshot: Dictionary = {}) -> void:
	var tile: Control = _unit_controls.get(uid)
	if not is_instance_valid(tile) or side not in [0, 1] or not engine.has_method("find_unit"):
		return
	var current: Dictionary = snapshot.duplicate(true)
	if current.is_empty():
		return
	var status: Dictionary = tile.data.get("status", {}).duplicate(true)
	for key: String in ["poison", "frozen", "delayed", "charges", "neuro"]:
		if current.has(key):
			status[key] = int(current[key])
	current["status"] = status
	var state_keys: Array = requested_keys if not requested_keys.is_empty() else \
		["attack", "hp", "max_hp", "block", "poison", "frozen", "delayed", "flags", "status", "description", "instance_text",
		"charges", "skills", "abilities", "cast_cost", "cast_element", "can_activate", "requires_target", "legal_targets"]
	if current.has("charges") and tile.data.has("presentation_group_uids"):
		var old_charges := int(tile.data.get("charges", 0))
		for retained: Dictionary in _presentation_players.get(side, {}).get("pillars", []):
			if int(retained.uid) == uid:
				old_charges = int(retained.get("charges", 0))
		if "charges" in state_keys:
			tile.data["presentation_stack_count"] = int(tile.data.get("presentation_stack_count", 0)) + maxi(1, int(current.charges)) - maxi(1, old_charges)
	var next_state: Dictionary = tile.data.duplicate(true)
	for key: String in state_keys:
		if current.has(key):
			next_state[key] = current[key]
	_show_gained_pips(tile, next_state)
	for key: String in state_keys:
		if current.has(key):
			tile.data[key] = current[key]
	if _presentation_players.has(side):
		for zone: String in ["creatures", "pillars"]:
			for retained: Dictionary in _presentation_players[side].get(zone, []):
				if int(retained.get("uid", -1)) == uid:
					for key: String in state_keys:
						if current.has(key):
							retained[key] = current[key]
		for zone: String in ["weapon", "shield"]:
			var retained: Dictionary = _presentation_players[side].get(zone, {})
			if int(retained.get("uid", -1)) == uid:
				for key: String in state_keys:
					if current.has(key):
						retained[key] = current[key]
	for zone: String in ["creatures", "pillars"]:
		for visible: Dictionary in _visible_players.get(side, {}).get(zone, []):
			if int(visible.get("uid", -1)) == uid:
				for key: String in state_keys:
					if current.has(key): visible[key] = current[key]
	for zone: String in ["weapon", "shield"]:
		var visible: Dictionary = _visible_players.get(side, {}).get(zone, {})
		if int(visible.get("uid", -1)) == uid:
			for key: String in state_keys:
				if current.has(key): visible[key] = current[key]
	tile.refresh_presentation()

func _show_gained_pips(tile: Control, next_state: Dictionary) -> void:
	if str(next_state.get("kind", "")) != "creature" or _ability_tracers == null:
		return
	for effect: Dictionary in Adapter.gained_pip_effects(tile.data, next_state):
		var status_key := str(effect.get("status_key", ""))
		var explicit_application := false
		if status_key in ["poison", "neuro"]:
			for event: Dictionary in engine.get("events"):
				if str(event.get("semantic", "")) == status_key + "_applied" \
						and int(event.get("target_uid", -1)) == int(tile.data.get("uid", -2)) \
						and str(event.get("presentation_id", "")).begins_with(str(engine.get("revision")) + ":"):
					explicit_application = true
		if explicit_application:
			continue # Preserve snapshot-only feedback; do not double an explicit application.
		_ability_tracers.play_particle_at(tile.get_global_rect().get_center(),
			effect.particle, Constants.ElementType.NONE, effect.color)

func _set_presented_unit_value(side: int, uid: int, key: String, value: Variant) -> void:
	var tile: Control = _unit_controls.get(uid)
	if not is_instance_valid(tile) or side not in [0, 1]:
		return
	tile.data[key] = value
	if _presentation_players.has(side):
		for zone: String in ["creatures", "pillars"]:
			for retained: Dictionary in _presentation_players[side].get(zone, []):
				if int(retained.get("uid", -1)) == uid:
					retained[key] = value
		for zone: String in ["weapon", "shield"]:
			var retained: Dictionary = _presentation_players[side].get(zone, {})
			if int(retained.get("uid", -1)) == uid:
				retained[key] = value
	tile.refresh_presentation()

func _present_summon(event: Dictionary) -> void:
	var side := int(event.get("side", -1))
	var uid := int(event.get("target_uid", -1))
	if side not in [0, 1] or not engine.has_method("find_unit"):
		return
	var summoned: Dictionary = event.get("unit_after", {})
	if summoned.is_empty(): summoned = engine.find_unit(side, uid)
	if summoned.is_empty():
		return
	if _presentation_players.has(side):
		var creatures: Array = _presentation_players[side].get("creatures", [])
		if not creatures.any(func(card: Dictionary) -> bool: return int(card.get("uid", -1)) == uid):
			creatures.append(summoned.duplicate(true))
	refresh()
	var tile: Control = _unit_controls.get(uid)
	var duration := Timing.duration(1.0)
	if not is_instance_valid(tile) or duration <= 0.0 or not ParticleQuality.enabled(&"iconic_elements"):
		return
	var preset: Resource = SharedParticlePresetLibrary.load_by_id("iconic_elements_aether_orbit", &"iconic_elements")
	if preset == null:
		return
	var effect := ParticlePathEffect.new()
	_stage.add_child(effect)
	var at := _stage.get_global_transform().affine_inverse() * tile.get_global_rect().get_center()
	_death_effects.append(effect)
	effect.tree_exited.connect(func() -> void: _death_effects.erase(effect))
	effect.configure_impact(preset, at, duration, 1.0, &"iconic_elements",
		PackedColorArray([Adapter.element_color(int(event.get("element", 0)))]))

func _present_replacement(event: Dictionary) -> void:
	var side := int(event.get("side", -1))
	var old_uid := int(event.get("source_uid", -1))
	var new_uid := int(event.get("target_uid", -1))
	if side not in [0, 1] or new_uid <= 0 or not engine.has_method("find_unit"):
		return
	var replacement: Dictionary = event.get("unit_after", {})
	if replacement.is_empty():
		replacement = engine.find_unit(side, new_uid) # Legacy replay compatibility.
	if replacement.is_empty():
		return
	if _presentation_players.has(side):
		var creatures: Array = _presentation_players[side].get("creatures", [])
		for index in range(creatures.size() - 1, -1, -1):
			if int(creatures[index].get("uid", -1)) in [old_uid, new_uid]:
				creatures.remove_at(index)
		creatures.append(replacement.duplicate(true))
		_presentation_players[side]["creatures"] = creatures
		# Only the creature area changes at this causal replacement boundary.
		# Keep unrelated intermediate quanta, health and hand presentation intact.
		_visible_players[side]["creatures"] = creatures.duplicate(true)
		_unit_sides[new_uid] = side
		var previous_tile: Control = _unit_controls.get(old_uid)
		if is_instance_valid(previous_tile):
			previous_tile.hide()
		_unit_controls.erase(old_uid)
		_draw_creature(side, replacement)
	else:
		refresh()

func _hide_presented_unit(uid: int) -> void:
	var tile: Control = _unit_controls.get(uid)
	if is_instance_valid(tile) and tile.data.has("presentation_group_uids"):
		_remove_presented_permanent(uid, tile)
		return
	_remove_presented_unit_from_pose(uid)
	if is_instance_valid(tile):
		tile.hide()

func _remove_presented_unit_from_pose(uid: int) -> void:
	var side := int(_unit_sides.get(uid, -1))
	if not _presentation_players.has(side):
		return
	for zone: String in ["creatures", "pillars"]:
		var retained: Array = _presentation_players[side].get(zone, [])
		for index in range(retained.size() - 1, -1, -1):
			if int(retained[index].get("uid", -1)) == uid:
				retained.remove_at(index)
		_presentation_players[side][zone] = retained
	for zone: String in ["weapon", "shield"]:
		if int(_presentation_players[side].get(zone, {}).get("uid", -1)) == uid:
			_presentation_players[side][zone] = {}

func _remove_presented_permanent(uid: int, tile: Control) -> void:
	# Permanent controls group identical native instances. At the destruction impact remove only the
	# observed UID from both the retained pose and its tile, so Deflagration neither leaves a singleton
	# visible nor hides surviving copies in the same stack while the cosmetic tail finishes.
	var removed_count := 1
	var side := int(_unit_sides.get(uid, -1))
	if _presentation_players.has(side):
		var retained: Array = _presentation_players[side].get("pillars", [])
		for index in range(retained.size() - 1, -1, -1):
			if int(retained[index].get("uid", -1)) == uid:
				removed_count = maxi(1, int(retained[index].get("charges", 0)))
				retained.remove_at(index)
				break
		_presentation_players[side]["pillars"] = retained
	var members: Array = tile.data.get("presentation_group_uids", []).duplicate()
	members.erase(uid)
	tile.data["presentation_group_uids"] = members
	tile.data["presentation_stack_count"] = maxi(0,
		int(tile.data.get("presentation_stack_count", members.size() + removed_count)) - removed_count)
	_unit_controls.erase(uid)
	if members.is_empty() or int(tile.data.presentation_stack_count) <= 0:
		tile.hide()
	else:
		tile.refresh_presentation()

func _present_death(event: Dictionary) -> void:
	var uid := int(event.get("target_uid", -1))
	var position: Variant = event.get("target_position")
	if not position is Vector2:
		var tile: Control = _unit_controls.get(uid)
		if is_instance_valid(tile):
			position = tile.get_global_rect().get_center()
	if position is Vector2 and ParticleQuality.enabled(&"iconic_elements"):
		_prepare_death_particle()
		if _death_particle_preset != null:
			var effect := ParticlePathEffect.new()
			_stage.add_child(effect)
			effect.position = _stage.get_global_transform().affine_inverse() * position
			_death_effects.append(effect)
			effect.tree_exited.connect(func() -> void: _death_effects.erase(effect))
			effect.configure_impact(_death_particle_preset, effect.position,
				Timing.duration(1.0), 1.0, &"iconic_elements")
	_hide_presented_unit(uid)

func _show_health_change(event: Dictionary) -> void:
	var duration := Timing.duration(1.0)
	var amount := int(event.get("amount", 0))
	var target_position: Variant = event.get("target_position")
	if not SemanticAV.private_enabled() and amount < 0 and str(event.get("source_card_id", "")).is_empty() \
			and str(event.get("cause", "")) != "ability":
		AudioMgr.play_sfx(&"attack_physical", 0.05)
	if duration <= 0.0 or amount == 0 or not target_position is Vector2:
		return
	_show_numeric_text(target_position, "+%d" % amount if amount > 0 else str(amount),
		Color("65e58d") if amount > 0 else Color("ff7777"), duration)

func _event_source_card(event: Dictionary) -> Dictionary:
	var id := str(event.get("source_card_id", ""))
	if not id.is_empty() and engine.cards.has(id):
		return engine.cards[id]
	var side := int(event.get("source_side", event.get("side", -1)))
	var uid := int(event.get("source_uid", -1))
	if side in [0, 1] and uid > 0 and engine.has_method("find_unit"):
		return engine.find_unit(side, uid)
	return {}

func _play_event_sound(event: Dictionary, fallback: StringName) -> void:
	event["audio_owner"] = get_instance_id()
	if SemanticAV._play_custom(event, _event_source_card(event)):
		return
	if SemanticAV.private_enabled():
		event["audio_owner"] = get_instance_id()
		SemanticAV.play(event, _event_source_card(event))
		return
	_play_card_sound(_event_source_card(event), fallback)

func _play_card_sound(card: Dictionary, fallback: StringName) -> void:
	if SemanticAV.private_enabled():
		return # Native effects own private playback; a card play is not an impact.
	var sound_id := StringName(str(card.get("sound_effect_id", "")))
	if sound_id == &"__none__":
		return
	if sound_id != &"" and AudioMgr.sound_path(sound_id) != "":
		AudioMgr.play_sfx(sound_id, 0.05)
	else:
		AudioMgr.play_sfx(fallback, 0.05)

func _show_numeric_text(target_position: Vector2, value: String, color: Color, duration: float) -> void:
	var local_position: Vector2 = _stage.get_global_transform().affine_inverse() * target_position
	var label := _text(_stage, value, Rect2(local_position - Vector2(34, 18), Vector2(68, 40)), 32, color)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_constant_override("outline_size", 4)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.z_index = 13
	_floating_health.append(label)
	var tween := create_tween().set_parallel(true).set_speed_scale(1.0 / duration)
	tween.tween_property(label, "position:y", label.position.y - 48, 0.95)
	tween.tween_property(label, "modulate:a", 0.0, 0.55).set_delay(0.4)
	tween.chain().tween_callback(func() -> void:
		_floating_health.erase(label)
		label.queue_free())

func _show_quanta_change(event: Dictionary) -> void:
	var duration := Timing.duration(1.0)
	if duration <= 0.0:
		return
	var side := int(event.get("side", -1))
	var element := int(event.get("element", 0))
	var amount := int(event.get("amount", 0))
	if side in [0, 1] and element in range(1, 13) and _visible_players.has(side):
		var quanta: Dictionary = _visible_players[side].get("quanta", {})
		quanta[element] = clampi(int(event.get("quanta_after", int(quanta.get(element, 0)) + amount)), 0, 75)
		var pip: Control = _widgets.get("quanta:%d:%d" % [side, element])
		if is_instance_valid(pip):
			pip.configure(element)
			pip.tooltip_text = "%s · %d quanta" % [Catalog.ELEMENTS[element], int(quanta[element])]
		var meter: Control = _widgets.get("quanta_meter:%d:%d" % [side, element])
		if is_instance_valid(meter):
			meter.configure(int(quanta[element]), Adapter.element_text_color(element))
		var count: Label = _quanta_counts.get("%d:%d" % [side, element])
		if is_instance_valid(count):
			count.text = str(quanta[element])
			count.add_theme_color_override("font_color",
				Adapter.element_text_color(element) if int(quanta[element]) > 0 else MUTED.darkened(0.2))
	_show_quanta_table_gain(event, duration)
	if amount < 0:
		var pip: Control = _widgets.get("quanta:%d:%d" % [side, element])
		if is_instance_valid(pip) and _ability_tracers != null and ParticleQuality.enabled(&"iconic_elements"):
			_ability_tracers.play_particle_at(pip.get_global_rect().get_center(), &"common_debuff_fall",
				Constants.ElementType.NONE, Adapter.element_color(element))
		return
	_show_quanta_gain(event, duration)

func _show_quanta_gain(event: Dictionary, duration: float = -1.0) -> void:
	if duration < 0.0:
		duration = Timing.duration(1.0)
	if duration <= 0.0:
		return
	var uid := int(event.get("uid", -1))
	var tile: Control = _unit_controls.get(uid)
	var position_hint: Vector2
	var effects_parent: Control = _stage
	if is_instance_valid(tile):
		var global_center: Vector2 = tile.get_global_transform() * Vector2(tile.size.x * 0.5, tile.size.y * 0.35)
		var side := int(event.get("side", -1))
		var scroll: ScrollContainer = _permanent_scrolls.get(side)
		if scroll != null and scroll.is_ancestor_of(tile):
			var clip: Control = _permanent_effects[side]
			if not clip.get_global_rect().has_point(global_center):
				return
			effects_parent = clip.get_child(0)
		position_hint = effects_parent.get_global_transform().affine_inverse() * global_center
		if _admit_quanta_replay("%d:%d:%d:%d" % [int(event.get("side", -1)), uid, int(tile.data.get("code", 0)), int(event.get("element", 0))], duration):
			_spawn_quanta_wipe(effects_parent,
				effects_parent.get_global_transform().affine_inverse() * (tile.get_global_transform() * Vector2(tile.size.x * 0.5, tile.size.y)),
				tile.size.x, int(event.get("element", 0)), duration)
			var pulse := tile.create_tween().set_speed_scale(1.0 / duration)
			pulse.tween_property(tile, "self_modulate", Color(1.8, 1.8, 1.8), 0.14)
			pulse.tween_property(tile, "self_modulate", Color.WHITE, 0.45)
	elif uid < 0 and _mark_centers.has(int(event.get("side", -1))):
		position_hint = _mark_centers[int(event.side)]
		if _admit_quanta_replay("mark:%d:%d" % [int(event.side), int(event.get("element", 0))], duration):
			_spawn_quanta_wipe(_stage, position_hint + Vector2(0, 66), 132.0,
				int(event.get("element", 0)), duration)
	else:
		return
	var label := _text(effects_parent, "+%d" % int(event.get("amount", 1)), Rect2(position_hint - Vector2(30, 16), Vector2(60, 36)), 30, Adapter.element_text_color(int(event.get("element", 4))))
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_constant_override("outline_size", 4)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.z_index = 5
	_floating_quanta.append(label)
	var tween := create_tween().set_parallel(true).set_speed_scale(1.0 / duration)
	tween.tween_property(label, "position:y", label.position.y - 44, 0.95)
	tween.tween_property(label, "modulate:a", 0.0, 0.55).set_delay(0.4)
	tween.chain().tween_callback(func() -> void:
		_floating_quanta.erase(label)
		label.queue_free())

func _quanta_replay_seconds(duration: float) -> float:
	var preset: Resource = SharedParticlePresetLibrary.load_by_id("iconic_elements_quanta_generation", &"iconic_elements")
	var lifetime := maxf(0.42, (preset.lifetime if preset != null else 1.44) * duration)
	var spread: float = 2.0 - (preset.explosiveness if preset != null else 0.3)
	# The last particles fade after one emission window plus one lifetime.
	return maxf(0.12, duration * 0.3) + maxf(0.04, duration * 0.1) + lifetime * spread * 0.8

func _admit_quanta_replay(key: String, duration: float) -> bool:
	var now := Time.get_ticks_usec()
	for expired: String in _quanta_replay_until.keys():
		if int(_quanta_replay_until[expired]) <= now: _quanta_replay_until.erase(expired)
	if _quanta_replay_until.has(key): return false
	_quanta_replay_until[key] = now + int(_quanta_replay_seconds(duration) * 1000000.0)
	return true

func _spawn_quanta_wipe(parent: Control, bottom_center: Vector2, width: float,
		element: int, duration: float) -> void:
	var base_color := Adapter.element_color(element)
	var color := base_color.darkened(0.12)
	# Keep the leading wash subdued so the actual quanta hue remains legible. The
	# sparse particles are emitted across the complete card rather than from one
	# tight strip, producing a distributed twinkle instead of a white fountain.
	var cover := ColorRect.new()
	cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cover.color = Color(color.r, color.g, color.b, 0.2 if element != 0 else 0.1)
	cover.position = bottom_center - Vector2(width * 0.5, 0.0)
	cover.size = Vector2(width, 0.0)
	cover.z_index = 7
	parent.add_child(cover)
	var particles: CPUParticles2D = null
	var particle_preset: Resource = null
	if ParticleQuality.enabled(&"iconic_elements") \
			and _quanta_wipes.size() < ParticleQuality.active_effect_cap(&"iconic_elements"):
		particles = CPUParticles2D.new()
		particle_preset = SharedParticlePresetLibrary.load_by_id("iconic_elements_quanta_generation", &"iconic_elements")
		if particle_preset == null:
			particle_preset = SharedParticlePreset.new()
		var palette := _quanta_particle_palette(element)
		particle_preset.apply_to(particles, width, palette.colors)
		ParticleQuality.apply_to(particles, &"iconic_elements")
		if element > 0 and particles.material is CanvasItemMaterial:
			var mapped_blend := SharedParticleColorMappings.blend_mode_for(
				&"iconic_elements", str(element), particle_preset.blend_mode)
			(particles.material as CanvasItemMaterial).blend_mode = \
				CanvasItemMaterial.BLEND_MODE_ADD if mapped_blend == SharedParticlePreset.Blend.ADD \
				else CanvasItemMaterial.BLEND_MODE_MIX
	if particles != null:
		particles.lifetime = maxf(0.42, particles.lifetime * duration)
		particles.position = bottom_center + Vector2(0, width * particle_preset.origin_y)
		particles.z_index = 8
		parent.add_child(particles)
		_quanta_wipes.append(particles)
		particles.finished.connect(func() -> void:
			_quanta_wipes.erase(particles)
			particles.queue_free())
	var fill_time := maxf(0.12, duration * 0.3)
	var hold_time := maxf(0.04, duration * 0.1)
	var clear_time := maxf(0.18, duration * 0.42)
	var wipe := create_tween()
	wipe.set_parallel(true)
	wipe.tween_property(cover, "position:y", bottom_center.y - width, fill_time)
	wipe.tween_property(cover, "size:y", width, fill_time)
	wipe.chain().tween_interval(hold_time)
	if particles != null:
		var particle_ref: WeakRef = weakref(particles)
		wipe.chain().tween_callback(func() -> void:
			var live_particles = particle_ref.get_ref()
			if is_instance_valid(live_particles) and ParticleQuality.enabled(&"iconic_elements"):
				live_particles.emitting = true)
	wipe.chain().set_parallel(true)
	wipe.tween_property(cover, "position:y", bottom_center.y - width * 1.35, clear_time)
	wipe.tween_property(cover, "modulate:a", 0.0, clear_time)
	wipe.chain().tween_callback(cover.queue_free)

static func _quanta_particle_palette(element: int) -> Gradient:
	var palette := Gradient.new()
	if element == 0:
		# Quantum/Chroma generation must read as a spectrum, never as Light quanta.
		palette.offsets = PackedFloat32Array([0.0, 0.17, 0.34, 0.51, 0.68, 0.84, 1.0])
		palette.colors = PackedColorArray([
			Color("d32fbe"), Color("ff3426"), Color("f2cc4d"), Color("b4ee43"),
			Color("55b8ff"), Color("48206e"), Color("71f5ff")])
	else:
		var mapped := SharedParticleColorMappings.color_for(&"iconic_elements", str(element),
			Adapter.element_color(element))
		var base := _particle_saturated(mapped)
		palette.offsets = PackedFloat32Array([0.0, 0.34, 0.7, 1.0])
		palette.colors = PackedColorArray([
			_particle_saturated(base.darkened(0.34)),
			_particle_saturated(base.darkened(0.12)),
			_particle_saturated(base.lightened(0.14)),
			_particle_saturated(base.lightened(0.32))])
	return palette

static func _particle_saturated(color: Color) -> Color:
	# White Light and black Darkness have no hue to saturate. Preserve those endpoints; every
	# chromatic quanta color and each derived ramp stop is clamped to full saturation.
	if color.s <= 0.001:
		return color
	return Color.from_hsv(color.h, 1.0, color.v, color.a)

func _show_quanta_table_gain(event: Dictionary, duration: float) -> void:
	var element := int(event.get("element", 0))
	var pip: Control = _widgets.get("quanta:%d:%d" % [int(event.get("side", -1)), element])
	if not is_instance_valid(pip):
		return
	var center := pip.get_global_rect().get_center() + Vector2(42, 0)
	var local_position := _stage.get_global_transform().affine_inverse() * center
	var amount := int(event.get("amount", 1))
	var label := _text(_stage, "+%d" % amount if amount > 0 else str(amount),
		Rect2(local_position - Vector2(30, 16), Vector2(60, 36)), 28, Adapter.element_text_color(element))
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_constant_override("outline_size", 4)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.z_index = 13
	_floating_quanta_table.append(label)
	var tween := create_tween().set_parallel(true).set_speed_scale(1.0 / duration)
	tween.tween_property(label, "position:y", label.position.y - 44, 0.95)
	tween.tween_property(label, "modulate:a", 0.0, 0.55).set_delay(0.4)
	tween.chain().tween_callback(func() -> void:
		_floating_quanta_table.erase(label)
		label.queue_free())

func _tile(card: Dictionary, rect: Rect2, small: bool, hand_index: int = -1, parent: Node = null) -> Button:
	var key := str(card.get("presentation_control_key", "unit:%d" % int(card.get("uid", -1))))
	var fresh := not _widgets.has(key)
	var tile: Button = Tile.new() if fresh else _widgets[key]
	tile.show()
	_widgets[key] = tile
	_seen_widgets[key] = true
	if not fresh and hand_index < 0:
		_show_gained_pips(tile, card)
	tile.battlefield_instance = hand_index < 0 and not bool(card.get("presentation_active_spell", false))
	tile.configure(card, small)
	tile.show_cost = hand_index >= 0
	var uid := -1 if bool(card.get("presentation_active_spell", false)) else int(card.get("uid", -1))
	tile.set_meta("side", _unit_side(uid))
	tile.selected = uid >= 0 and _pending_unit == uid or hand_index >= 0 and _pending_hand == hand_index
	if uid >= 0:
		tile.targetable = _can_target(_unit_side(uid), uid)
		tile.target_color = Adapter.targeting_color(_targeting_source(), card)
		tile.ability_ready = _ability_is_ready(uid)
		for member: int in card.get("presentation_group_uids", []):
			tile.targetable = tile.targetable or _can_target(_unit_side(member), member)
			tile.ability_ready = tile.ability_ready or _ability_is_ready(member)
		_unit_controls[uid] = tile
	if fresh:
		tile.hover_preview_requested.connect(_show_hover_preview)
		tile.hover_preview_ended.connect(_hide_hover_preview)
		if uid >= 0 and not card.has("presentation_group_uids"):
			tile.pressed.connect(func() -> void:
				if tile.pointer_activation_allowed(): _board_selected(int(tile.get_meta("side")), int(tile.data.uid)))
	_place(_content if parent == null else parent, tile, rect)
	if not fresh:
		tile.refresh_presentation()
	return tile

func _ability_is_ready(uid: int) -> bool:
	if not _my_turn() or _unit_side(uid) != local_side:
		return false
	# The live native flag includes remaining casts, freeze/delay and exact
	# quanta affordability; presentation snapshots may be intentionally stale.
	var live: Dictionary = engine.find_unit(local_side, uid)
	return not live.is_empty() and bool(live.get("can_activate", false)) \
		and engine.action_unavailable_reason(local_side, uid).is_empty()

func _show_hover_preview(card: Dictionary, global_position_hint: Vector2) -> void:
	if _preview != null and not bool(card.get("hidden", false)):
		var anchor := global_position_hint
		_preview.show_elements_hover(card, anchor)

func _hide_hover_preview() -> void:
	if _preview != null:
		_preview.hide_elements_hover()

func _draw_player(side: int, rect: Rect2, friendly: bool) -> void:
	var phase: int = Time.get_ticks_usec() if Metrics.enabled else 0
	var player := _display_player(side)
	var color := Adapter.element_text_color(int(player.mark))
	_panel(_content, rect, PANEL_FILL, PANEL_EDGE).name = "IdentitySection%d" % side
	var edge := minf(rect.size.x - 8.0, rect.size.y - 8.0)
	var identity_x := rect.position.x + 4.0 if friendly else rect.end.x - edge - 4.0
	var identity_rect := Rect2(Vector2(identity_x, rect.position.y + 4.0), Vector2.ONE * edge)
	var identity: IdentitySquare = _identities.get(side)
	if identity == null:
		identity = IdentitySquare.new()
		identity.name = "PlayerIdentity" if friendly else "OpponentIdentity"
		_place(_content, identity, identity_rect)
		identity.setup(Constants.GuildFaction.IMPERIAL_LEGION, int(player.get("max_hp", 100)), friendly)
		identity.set_hp_fill_color_override(IdentitySquare.HP_GREEN)
		identity.identity_clicked.connect(func(_friendly: bool) -> void: _identity_selected(side))
		var poison := StatusPip.new()
		poison.name = "PlayerPoison%d" % side
		var status_layer := Control.new()
		status_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		identity.add_child(status_layer)
		_place(status_layer, poison, Rect2(8, 99, 38, 38))
		identity.set_meta("poison_pip", poison)
		identity.set_meta("status_layer", status_layer)
		_identities[side] = identity
	identity.apply_color_override(Color(0.14, 0.14, 0.14), color)
	phase = _measure_bind_phase(&"elements.identity.palette", phase)
	var authoritative_hp: int = int(player.hp)
	if not _presented_player_hp.has(side):
		_presented_player_hp[side] = authoritative_hp
	elif not _hold_presented_player_hp:
		_presented_player_hp[side] = authoritative_hp
	var presented_hp: int = int(_presented_player_hp[side])
	var maximum_hp: int = int(player.get("max_hp", 100))
	if identity._current_hp != presented_hp or identity._max_hp != maximum_hp:
		identity.update_hp(presented_hp, maximum_hp)
	phase = _measure_bind_phase(&"elements.identity.hp", phase)
	var forecast := _incoming_damage_forecast(side)
	identity.set_damage_preview(int(forecast.raw), int(forecast.actual))
	phase = _measure_bind_phase(&"elements.identity.forecast", phase)
	var name_text: String = _player_name(side)
	var picture_source: Texture2D
	var picture_focus: ArtFocus
	if side == local_side and ProfileMgr.has_profile():
		var picture: StringName = ProfileMgr.get_profile_picture()
		picture_source = ProfileMgr.get_picture_source_texture(picture)
		picture_focus = ProfileMgr.get_picture_focus(picture)
		name_text = ProfileMgr.get_username()
	else:
		var portrait: Dictionary = engine.cards.get(str(player.get("portrait_card_id", "")), {})
		picture_source = Adapter.detail_art(portrait)
	# Retained identities already own responsive resize/refit. Repeating unchanged HP/name binding
	# would rerun the shared font-size search, and repeating artwork binding would rebuild its atlas.
	if identity.get_bottom_label() != name_text: identity.set_bottom_label(name_text)
	var focus_signature: Array = [picture_focus.focal_point, picture_focus.zoom] if picture_focus != null else []
	if not identity.has_meta("elements_picture_focus") or identity._profile_source != picture_source or identity.get_meta("elements_picture_focus") != focus_signature:
		identity.set_profile_texture(picture_source, picture_focus)
		identity.set_meta("elements_picture_focus", focus_signature)
	phase = _measure_bind_phase(&"elements.identity.portrait", phase)
	if _can_target(side, -1):
		identity.set_outer_border(Color("81ecc3"), 3)
	identity.tooltip_text = "%s · %d / %d HP · %d cards in deck%s" % [_player_name(side), player.hp, player.max_hp, player.deck.size(), " · Poison %d" % int(player.poison) if int(player.get("poison", 0)) != 0 else ""]
	identity.get_meta("poison_pip").configure("poison", int(player.get("poison", 0)))
	phase = _measure_bind_phase(&"elements.identity.poison", phase)
	var player_status: Dictionary = player.get("status", {}) if player.get("status", {}) is Dictionary else {}
	var neuro_count := int(player_status.get("neuro", 1 if "neuro" in player.get("flags", []) else 0))
	var neuro_active: bool = neuro_count > 0
	if neuro_active and not identity.has_meta("neuro_pip"):
		var neuro := StatusPip.new()
		neuro.name = "PlayerNeurotoxin%d" % side
		_place(identity.get_meta("status_layer"), neuro, Rect2(50, 99, 38, 38))
		identity.set_meta("neuro_pip", neuro)
	if identity.has_meta("neuro_pip"):
		identity.get_meta("neuro_pip").configure("neuro", neuro_count)
	if neuro_active:
		identity.tooltip_text += " · Neurotoxin %d: each card you play adds %d poison; Purify removes it" % [neuro_count, neuro_count]
	_place(_content, identity, identity_rect)
	_draw_deck_and_graveyard(side, rect, identity_rect, friendly)
	phase = _measure_bind_phase(&"elements.identity.utilities", phase)

func _draw_deck_and_graveyard(side: int, rect: Rect2, identity_rect: Rect2, friendly: bool) -> void:
	var gap := 6.0
	var utility_x := identity_rect.end.x + gap if friendly else rect.position.x + 4.0
	var utility_end := rect.end.x - 4.0 if friendly else identity_rect.position.x - gap
	var utility := Rect2(Vector2(utility_x, rect.position.y + 4.0),
		Vector2(maxf(1.0, utility_end - utility_x), rect.size.y - 8.0))
	var half := (utility.size.y - gap) * 0.5
	var card_width := minf(utility.size.x, half * 5.0 / 7.0)
	var inset := (utility.size.x - card_width) * 0.5
	var deck_rect := Rect2(utility.position + Vector2(inset, 0), Vector2(card_width, half))
	var grave_rect := Rect2(Vector2(utility.position.x + inset, utility.position.y + half + gap), Vector2(card_width, half))
	_panel(_content, deck_rect, PANEL_FILL, PANEL_EDGE).name = "Deck%d" % side
	var deck_count := _text(_content, str(_display_player(side).deck.size()), deck_rect, 28, INK)
	deck_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	deck_count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var key := "graveyard:%d" % side
	var grave: Button = _widgets.get(key)
	if grave == null:
		grave = Button.new()
		grave.name = "Graveyard%d" % side
		grave.text = "☠"
		grave.add_theme_font_size_override("font_size", 42)
		for state: String in ["normal", "hover", "pressed", "focus"]:
			grave.add_theme_stylebox_override(state, Adapter.panel_style(PANEL_FILL.lightened(0.05 if state == "hover" else 0.0), PANEL_EDGE, 4))
		grave.pressed.connect(_open_graveyard.bind(side))
		_widgets[key] = grave
	_seen_widgets[key] = true
	var graveyard: Array = _display_player(side).get("graveyard", [])
	grave.tooltip_text = "%s graveyard · %d card%s" % [_player_name(side), graveyard.size(), "" if graveyard.size() == 1 else "s"]
	_place(_content, grave, grave_rect)

func _open_graveyard(side: int) -> void:
	if _graveyard_menu == null:
		_graveyard_catcher = ColorRect.new()
		_graveyard_catcher.color = Color(0, 0, 0, 0.55)
		_graveyard_catcher.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_graveyard_catcher.mouse_filter = Control.MOUSE_FILTER_STOP
		_graveyard_catcher.z_index = 30
		_graveyard_catcher.gui_input.connect(func(event: InputEvent) -> void:
			if event is InputEventMouseButton and event.pressed:
				_close_graveyard())
		add_child(_graveyard_catcher)
		preload("res://shared/ui/overlay_host.gd").own(_graveyard_catcher, false)
		_graveyard_menu = GraveyardMenu.new()
		_graveyard_menu.z_index = 31
		_graveyard_menu.back_pressed.connect(_close_graveyard)
		_graveyard_menu.card_hovered.connect(func(card: TCGCardInstance, _tile: HandCard) -> void:
			_show_hover_preview(card.definition.get_meta("iconic_elements", {}), get_viewport_rect().get_center()))
		_graveyard_menu.card_hover_exited.connect(_hide_hover_preview)
		_graveyard_menu.card_preview_requested.connect(func(definition: CardDefinition) -> void:
			_preview.show_presentation(Adapter.presentation(definition.get_meta("iconic_elements", {})), get_viewport_rect().get_center()))
		add_child(_graveyard_menu)
	var definitions: Array[CardDefinition] = []
	for card: Dictionary in _display_player(side).get("graveyard", []):
		definitions.append(Adapter.make_definition(card))
	_graveyard_catcher.show()
	_graveyard_menu.open_for_view(definitions, side == _shown_side)

func _close_graveyard() -> void:
	if _graveyard_catcher != null:
		_graveyard_catcher.hide()
	if _graveyard_menu != null:
		_graveyard_menu.hide()
	_hide_hover_preview()

func _draw_quanta(side: int, rect: Rect2) -> void:
	var player := _display_player(side)
	var panel := _panel(_content, rect, PANEL_FILL, PANEL_EDGE)
	panel.name = "Quanta%d" % side
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	if not panel.has_meta("sandbox_connected"):
		panel.set_meta("sandbox_connected", true)
		panel.gui_input.connect(func(event: InputEvent) -> void:
			if _sandbox.handles_ctrl_click() and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
				_sandbox.open_quanta_editor(side)
				panel.accept_event())
	# Each orb straddles the cell's left edge and stands slightly taller than the
	# row, matching the Original table silhouette while the panel gutter contains it.
	var cell_size := Vector2(100.0, 34.0)
	var column_gap := 24.0
	var row_step := 42.0
	var origin := rect.position + Vector2((rect.size.x - cell_size.x * 2.0 - column_gap) * 0.5, 12.0)
	for element in range(1, 13):
		var column := (element - 1) / 6
		var row := (element - 1) % 6
		var cell := Rect2(origin + Vector2(column * (cell_size.x + column_gap),
			row * row_step + column * row_step * 0.5), cell_size)
		_panel(_content, cell, Color(0.06, 0.06, 0.07, 0.45), PANEL_EDGE.darkened(0.25))
		var amount := int(player.quanta.get(element, player.quanta.get(str(element), 0)))
		var meter_key := "quanta_meter:%d:%d" % [side, element]
		var meter: Control = _widgets.get(meter_key)
		if meter == null:
			meter = QuantaProgressBorder.new()
			_widgets[meter_key] = meter
		_seen_widgets[meter_key] = true
		meter.configure(amount, Adapter.element_text_color(element))
		_place(_content, meter, cell)
		var pip_edge := cell.size.y + 6.0
		var point := Vector2(cell.position.x - pip_edge * 0.5,
			cell.position.y + (cell.size.y - pip_edge) * 0.5)
		var pip_key := "quanta:%d:%d" % [side, element]
		var pip: Control = _widgets.get(pip_key)
		if pip == null:
			pip = Pip.new()
			_widgets[pip_key] = pip
		_seen_widgets[pip_key] = true
		pip.configure(element)
		pip.tooltip_text = "%s · %d quanta" % [Catalog.ELEMENTS[element], amount]
		_place(_content, pip, Rect2(point, Vector2.ONE * pip_edge))
		var count_x := cell.position.x + pip_edge * 0.55
		var count := _text(_content, str(amount), Rect2(Vector2(count_x, cell.position.y),
			Vector2(cell.end.x - count_x - 4.0, cell.size.y)), 23,
			Adapter.element_text_color(element) if amount > 0 else MUTED.darkened(0.2))
		_quanta_counts["%d:%d" % [side, element]] = count
		count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

func _raw_incoming_creature_damage(target_side: int) -> int:
	# Kept as a compatibility seam for presentation fixtures and callers. The raw total now includes
	# the attacking weapon as well as every attack-ready creature.
	return int(_incoming_damage_forecast(target_side).raw)

func _incoming_damage_forecast(target_side: int) -> Dictionary:
	var empty := {"raw": 0, "actual": 0}
	if engine == null or engine.winner >= 0 or target_side not in [0, 1]:
		return empty
	# End-turn resolution changes the authoritative turn before its attack animation starts. Retain
	# the forecast that was visible when the turn was committed until that blocking sequence ends.
	if _blocking_sequence_active:
		return _displayed_damage_forecast.get(target_side, empty)
	var attacker_side := 1 - target_side
	var attacker: Dictionary = engine.visible_player(attacker_side, local_side)
	var attacks: Array[Dictionary] = []
	for creature: Dictionary in attacker.get("creatures", []):
		attacks.append(creature)
	var weapon: Dictionary = attacker.get("weapon", {})
	if not weapon.is_empty():
		attacks.append(weapon)
	var raw := 0
	for unit: Dictionary in attacks:
		if int(unit.get("frozen", 0)) <= 0 and int(unit.get("delayed", 0)) <= 0:
			raw += maxi(0, int(unit.get("attack", 0)))
	var actual := _fallback_actual_damage(attacker, target_side)
	if engine.has_method("damage_forecast"):
		var native: Dictionary = engine.damage_forecast(attacker_side)
		if int(native.get("target", -1)) == target_side:
			actual = maxi(0, int(native.get("actual", actual)))
	# Rare attack amplifiers can make resolved damage exceed the printed sum. Never truncate the
	# orange truth bar; expand the raw envelope so both values remain representable.
	raw = maxi(raw, actual)
	var result := {"raw": raw, "actual": actual}
	_displayed_damage_forecast[target_side] = result
	return result

func _fallback_actual_damage(attacker: Dictionary, target_side: int) -> int:
	var defender: Dictionary = engine.visible_player(target_side, local_side)
	var shield: Dictionary = defender.get("shield", {})
	var reduction := maxi(0, int(shield.get("block", 0)))
	var gravity_pull := int(defender.get("status", {}).get("gpull", 0)) != 0
	var total := 0
	var units: Array[Dictionary] = []
	for creature: Dictionary in attacker.get("creatures", []):
		units.append(creature)
	var weapon: Dictionary = attacker.get("weapon", {})
	if not weapon.is_empty():
		units.append(weapon)
	for unit: Dictionary in units:
		if int(unit.get("frozen", 0)) > 0 or int(unit.get("delayed", 0)) > 0:
			continue
		var damage := maxi(0, int(unit.get("attack", 0)))
		var flags: Array = unit.get("flags", [])
		if str(unit.get("kind", "")) == "creature" and gravity_pull:
			damage = 0
		elif "momentum" not in flags and "psionic" not in flags:
			damage = maxi(0, damage - reduction)
		total += damage
	return total

func _refresh_damage_previews() -> void:
	for side: int in [0, 1]:
		var identity: IdentitySquare = _identities.get(side)
		if identity != null:
			var forecast := _incoming_damage_forecast(side)
			identity.set_damage_preview(int(forecast.raw), int(forecast.actual))

func _permanent_cell(side: int, slot: int, available: Vector2) -> Rect2:
	# Spread the first six supports across the band before backfilling the opposite
	# row and intermediate gaps. Dense overlap therefore begins near half capacity
	# instead of making the second permanent cover the first immediately.
	const SCATTER_ORDER: Array[Vector2] = [
		Vector2(0, 0), Vector2(1, 1), Vector2(2, 0), Vector2(3, 1),
		Vector2(4, 0), Vector2(5, 1), Vector2(0, 1), Vector2(1, 0),
		Vector2(2, 1), Vector2(3, 0), Vector2(4, 1), Vector2(5, 0),
		Vector2(0.5, 1), Vector2(1.5, 0), Vector2(3.5, 1), Vector2(4.5, 0),
	]
	var position := SCATTER_ORDER[clampi(slot, 0, SCATTER_ORDER.size() - 1)]
	var row := int(position.y)
	if side != _shown_side:
		row = 1 - row
	var step_x := (available.x - PERMANENT_EDGE) / 5.0
	var step_y := available.y - PERMANENT_EDGE
	return Rect2(Vector2(position.x * step_x, row * step_y), Vector2.ONE * PERMANENT_EDGE)

func _draw_permanents(side: int, rect: Rect2) -> void:
	var panel := _panel(_content, rect, PANEL_FILL, PANEL_EDGE)
	panel.name = "Permanents%d" % side
	if bool(_display_player(side).get("cloaked", false)) and side != local_side:
		_draw_cloak_fog(side, &"permanents", rect)
	var scroll: ScrollContainer = _permanent_scrolls.get(side)
	if scroll == null:
		scroll = ScrollContainer.new()
		scroll.name = "PermanentScroll%d" % side
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.follow_focus = true
		_place(_content, scroll, rect.grow(-4))
		_permanent_scrolls[side] = scroll
		var bar := scroll.get_h_scroll_bar()
		var clip := Control.new()
		clip.name = "PermanentEffects%d" % side
		clip.clip_contents = true
		clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		clip.z_index = 6
		_place(_stage, clip, Rect2(rect.position + Vector2(4, 4 - PERMANENT_EFFECT_OVERFLOW),
			Vector2(rect.size.x - 8, rect.size.y - 8 + PERMANENT_EFFECT_OVERFLOW)))
		var effects_row := Control.new()
		effects_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		effects_row.position.y = PERMANENT_EFFECT_OVERFLOW
		clip.add_child(effects_row)
		_permanent_effects[side] = clip
		bar.value_changed.connect(func(value: float) -> void: effects_row.position.x = -value)
		for state: String in ["scroll", "grabber", "grabber_highlight", "grabber_pressed"]:
			var style := StyleBoxFlat.new()
			style.bg_color = Color(0.4, 0.4, 0.4, 0.7) if state != "scroll" else Color(0.08, 0.08, 0.08, 0.8)
			style.content_margin_top = 3
			style.content_margin_bottom = 3
			bar.add_theme_stylebox_override(state, style)
		var content_row := Control.new()
		content_row.mouse_filter = Control.MOUSE_FILTER_PASS
		scroll.add_child(content_row)
		scroll.set_meta("cards_row", content_row)
		scroll.gui_input.connect(func(event: InputEvent) -> void: _scroll_permanents(event, scroll, side))
	scroll.z_index = 27 if bool(_display_player(side).get("cloaked", false)) and side != local_side else 0
	var row: Control = scroll.get_meta("cards_row")
	var pillars: Array = _display_player(side).get("pillars", [])
	var groups: Dictionary = {}
	for unit: Dictionary in pillars:
		var key := str(unit.id)
		if not groups.has(key):
			groups[key] = []
		groups[key].append(unit)
	var available := rect.size - Vector2(8, 8)
	row.custom_minimum_size = available
	var assigned: Dictionary = _permanent_group_slots[side]
	for key: String in assigned.keys():
		if not groups.has(key): assigned.erase(key)
	for key: String in groups:
		if assigned.has(key): continue
		var candidate := maxi(0, int(groups[key][0].get("slot", 0)))
		while candidate in assigned.values(): candidate += 1
		assigned[key] = candidate
	var slot := 0
	for members: Array in groups.values():
		var unit: Dictionary = members[0].duplicate(true)
		var count := 0
		var uids: Array[int] = []
		for member: Dictionary in members:
			count += maxi(1, int(member.get("charges", 0)))
			uids.append(int(member.uid))
		unit["presentation_mark"] = int(_display_player(side).get("mark", 0))
		unit["presentation_stack_count"] = count
		unit["presentation_permanent_square"] = true
		unit["presentation_active_count"] = members.filter(func(member: Dictionary) -> bool: return bool(engine.find_unit(side,int(member.uid)).get("can_activate",false))).size()
		unit["presentation_has_activation"] = members.any(func(member: Dictionary) -> bool: return Adapter.has_cast(member))
		unit["presentation_group_uids"] = uids
		unit["presentation_control_key"] = "group:%d:%s" % [side, str(unit.id)]
		var cell := _permanent_cell(side, int(assigned[str(unit.id)]), available)
		var tile := _tile(unit, cell, true, -1, row)
		# Field cards remain legible over cloak fog while tracers pass beneath it.
		tile.z_index = 2
		# The compact support rows expose full rules in their hover/click preview.
		tile._ability.hide()
		for uid: int in uids:
			_unit_controls[uid] = tile
		if not tile.has_meta("group_connected"):
			tile.set_meta("group_connected", true)
			tile.pressed.connect(func() -> void:
				if tile.pointer_activation_allowed(): _stack_selected(side, tile.data.presentation_group_uids))
			tile.gui_input.connect(func(event: InputEvent) -> void: _scroll_permanents(event, scroll, side))
		slot = maxi(slot, int(assigned[str(unit.id)]) + 1)
	for spell: Dictionary in _display_player(side).get("active_spells", []):
		var card := spell.duplicate(true)
		card["presentation_active_spell"] = true
		card["presentation_permanent_square"] = true
		card["presentation_control_key"] = "active:%d:%d" % [side, int(spell.uid)]
		var tile := _tile(card, _permanent_cell(side, slot, available), true, -1, row)
		tile.z_index = 2
		tile._ability.hide()
		slot += 1
	# Match draw order and pointer order, including the vertically mirrored seat.
	var ordered: Array[Node] = row.get_children()
	ordered.sort_custom(func(a: Control, b: Control) -> bool:
		return a.position.y < b.position.y if a.position.y != b.position.y else a.position.x < b.position.x)
	for tile: Node in ordered:
		row.move_child(tile, row.get_child_count() - 1)

func _scroll_permanents(event: InputEvent, scroll: ScrollContainer, side: int) -> void:
	if _sandbox.handles_ctrl_click() and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if not _sandbox.debug_menu_open:
			_sandbox.open_zone_editor(side, "permanent")
		scroll.accept_event()
		return
	if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		scroll.scroll_horizontal += -125 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 125
		scroll.accept_event()

func _stack_selected(side: int, uids: Array[int]) -> void:
	if _sandbox.handles_ctrl_click():
		# A permanent click is observed by both its Button and containing ScrollContainer.
		# Only the first handler may build the editor; opening it twice in one input frame
		# previously rebuilt the whole catalogue twice and could lock the game.
		if not _sandbox.debug_menu_open:
			_sandbox.open_zone_editor(side, "permanent")
		return
	# A visual group still represents distinct native objects. Submit exactly one
	# legal target or one available activation; native destroy/charge rules decide
	# what is removed. A fresh tap then selects the next available object.
	if _pending_hand >= 0 or _pending_unit >= 0:
		for uid: int in uids:
			if _can_target(side, uid):
				_board_selected(side, uid)
				return
		return
	for uid: int in uids:
		if _ability_is_ready(uid):
			_board_selected(side, uid)
			return
	if not uids.is_empty(): _board_selected(side, uids[0])

func _equipment_cell(side: int, kind: String) -> Rect2:
	var left := OPPONENT_FIELD_X if side != _shown_side else PLAYER_FIELD_X
	var rect := Rect2(left + CREATURE_FIELD_WIDTH-EQUIPMENT_WIDTH, 0 if side != _shown_side else 832, EQUIPMENT_WIDTH, SUPPORT_HEIGHT)
	var edge := rect.size.y-8.0
	var index := ["shield", "weapon", "mark"].find(kind)
	return Rect2(Vector2(rect.position.x+(rect.size.x-(edge*3+12))*0.5+index*(edge+6),rect.position.y+4),Vector2.ONE*edge)

func _draw_equipment(side: int, rect: Rect2) -> void:
	_panel(_content, rect, PANEL_FILL, PANEL_EDGE).name = "Equipment%d" % side
	var player := _display_player(side)
	# Four pixels of breathing room on each vertical edge is the only inset; the
	# three equipment squares otherwise use the maximum height the panel permits.
	var edge := rect.size.y - 8.0
	for index in 3:
		var kind: String = ["shield", "weapon", "mark"][index]
		var strip_width := edge * 3.0 + 12.0
		var cell := Rect2(Vector2(rect.position.x + (rect.size.x - strip_width) * 0.5 + index * (edge + 6.0), rect.position.y + 4.0), Vector2.ONE * edge)
		if kind == "mark":
			var mark_frame := _panel(_content, cell, PANEL_FILL, Adapter.element_color(int(player.mark)))
			mark_frame.name = "Mark%d" % side
			mark_frame.clip_contents = true
			mark_frame.mouse_filter = Control.MOUSE_FILTER_STOP
			mark_frame.tooltip_text = "Mark of %s" % Catalog.ELEMENTS[int(player.mark)]
			if not mark_frame.has_meta("mark_hover_connected"):
				mark_frame.set_meta("mark_hover_connected", true)
				mark_frame.mouse_entered.connect(func() -> void:
					if UITouch.is_touch_device():
						return
					var card := _mark_preview_card(side)
					if not card.is_empty():
						_show_hover_preview(card, mark_frame.get_global_rect().get_center()))
				mark_frame.mouse_exited.connect(func() -> void:
					if _mark_touch_index < 0:
						_hide_hover_preview())
				mark_frame.gui_input.connect(func(event: InputEvent) -> void:
					if event is InputEventScreenTouch and event.pressed and _mark_touch_index < 0:
						_mark_touch_index = event.index
						_mark_touch_frame = mark_frame
						_show_hover_preview(_mark_preview_card(side), mark_frame.get_global_transform() * event.position)
					if _sandbox.handles_ctrl_click() and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
						_sandbox.open_mark_editor(side)
						mark_frame.accept_event())
			var key := "markpip:%d" % side
			var pip: TextureRect = _widgets.get(key)
			if pip == null:
				pip = TextureRect.new()
				pip.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				pip.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
				pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
				_widgets[key] = pip
			_seen_widgets[key] = true
			pip.texture = Adapter.mark_art(int(player.mark))
			_place(mark_frame, pip, Rect2(Vector2.ZERO, cell.size))
			_mark_centers[side] = cell.get_center()
			continue
		var unit: Dictionary = player[kind].duplicate(true)
		unit["presentation_equipment"] = true
		if unit.has("uid"):
			var equipment := _tile(unit, cell, true)
			equipment._ability.hide()
		else:
			var empty_cell := _panel(_content, cell, PANEL_FILL, PANEL_EDGE)
			empty_cell.mouse_filter = Control.MOUSE_FILTER_STOP
			if not empty_cell.has_meta("sandbox_equipment_connected"):
				empty_cell.set_meta("sandbox_equipment_connected", true)
				empty_cell.gui_input.connect(func(event: InputEvent) -> void:
					if _sandbox.handles_ctrl_click() and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
						_sandbox.open_equipment_editor(side, kind)
						empty_cell.accept_event())
			var key := "equipment_icon:%d:%s" % [side, kind]
			var icon: TextureRect = _widgets.get(key)
			if icon == null:
				icon = TextureRect.new()
				_widgets[key] = icon
			_seen_widgets[key] = true
			icon.texture = Adapter.shared_icon("icon_sword_weapon" if kind == "weapon" else "icon_outline_shield")
			icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			icon.modulate = MUTED.darkened(0.55)
			icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var icon_size := Vector2.ONE * roundf(edge * 0.64)
			_place(_content, icon, Rect2(cell.get_center() - icon_size * 0.5, icon_size))

func _hand_selected(index: int) -> void:
	if _sandbox.handles_ctrl_click():
		var visible: Dictionary = _live_players.get(local_side, {})
		if index >= 0 and index < visible.get("hand_cards", []).size():
			_sandbox.open_card_editor(local_side, int(visible.hand_cards[index].uid))
		else:
			_sandbox.open_hand_editor(local_side)
		return
	if not _my_turn():
		_notice(engine.action_unavailable_reason(local_side, int(_hand_data(index).get("uid", -1))), "error")
		return
	if _discard_mode:
		_submit({"type": "end_turn", "discard_index": index})
		return
	var card := _hand_data(index)
	if _pending_hand >= 0 or _pending_unit >= 0:
		_target(local_side, int(card.get("uid", -1)))
		return
	if not bool(card.get("can_play", card.get("can_activate", false))):
		_notice(engine.action_unavailable_reason(local_side, int(card.get("uid", -1))), "error")
		return
	_pending_unit = -1
	if bool(card.get("requires_target", false)):
		_pending_hand = index
		refresh()
		_notice("%s: choose a highlighted target. Hands stay in their corners." % card.name)
	else:
		_submit({"type": "play", "index": index, "target_side": -1, "target_uid": -1})

func _board_selected(side: int, uid: int) -> void:
	if _sandbox.handles_ctrl_click():
		var sandbox_unit: Dictionary = engine.find_unit(side, uid)
		var sandbox_kind := str(sandbox_unit.get("kind", ""))
		if sandbox_kind in ["weapon", "shield"]:
			_sandbox.open_equipment_editor(side, sandbox_kind)
		else:
			_sandbox.open_card_editor(side, uid)
		return
	if _pending_hand >= 0 or _pending_unit >= 0:
		_target(side, uid)
		return
	var unit: Dictionary = engine.find_unit(side, uid)
	if side != local_side or unit.is_empty():
		return
	if not _my_turn() or not bool(unit.get("can_activate", false)):
		_notice(engine.action_unavailable_reason(local_side, uid), "error")
		return
	_pending_hand = -1
	if not bool(unit.get("requires_target", false)):
		_submit({"type": "activate", "source_uid": uid, "target_side": -1, "target_uid": -1})
		return
	_pending_unit = uid
	refresh()
	_notice("%s: choose a highlighted target." % unit.name)

func _target(side: int, uid: int) -> void:
	if not _my_turn() or _pending_hand < 0 and _pending_unit < 0:
		return
	if not _can_target(side, uid):
		_notice("That target is not valid. Choose a highlighted card or player.", "error")
		_clear_selection()
		return
	if _pending_hand >= 0:
		_submit({"type": "play", "index": _pending_hand, "target_side": side, "target_uid": uid})
	else:
		_submit({"type": "activate", "source_uid": _pending_unit, "target_side": side, "target_uid": uid})

func _targeting_source() -> Dictionary:
	if _pending_hand >= 0 and _pending_hand < engine.players[local_side].hand.size():
		return _hand_data(_pending_hand)
	if _pending_unit >= 0:
		return engine.find_unit(local_side, _pending_unit)
	return {}

func _can_target(side: int, uid: int) -> bool:
	if not _my_turn():
		return false
	var source_uid := -1
	if _pending_hand >= 0 and _pending_hand < engine.players[local_side].hand.size():
		source_uid = int(_hand_data(_pending_hand).get("uid", -1))
	elif _pending_unit >= 0:
		source_uid = _pending_unit
	return source_uid > 0 and engine.can_target(local_side, source_uid, side, uid)

func _end_turn() -> void:
	if not _my_turn():
		return
	if engine.players[local_side].hand.size() >= 8:
		_pending_hand = -1
		_pending_unit = -1
		_discard_mode = true
		refresh()
		_notice("Your hand is full. Choose one hand card to discard and end the turn.")
		return
	_submit({"type": "end_turn", "discard_index": -1})

func _submit(action: Dictionary) -> void:
	_pending_hand = -1
	_pending_unit = -1
	_discard_mode = false
	action_requested.emit(action)

func _clear_selection() -> void:
	_pending_hand = -1
	_pending_unit = -1
	_discard_mode = false
	refresh()

func _my_turn() -> bool:
	return _owns_active_turn() and not _input_presentation_blocked() \
		and (not action_gate.is_valid() or not action_gate.call())

func _owns_active_turn() -> bool:
	return engine != null and local_side >= 0 and engine.winner < 0 and engine.turn == local_side

func _unit_side(uid: int) -> int:
	return int(_unit_sides.get(uid, -1))

func _player_name(side: int) -> String:
	var player: Dictionary = engine.players[side]
	return str(player.get("name", "You" if side == local_side else "Opponent"))

func _identity_selected(side: int, inspect_only: bool = false) -> void:
	if _sandbox.handles_ctrl_click():
		_sandbox.open_player_editor(side)
		return
	if not inspect_only and (_pending_hand >= 0 or _pending_unit >= 0):
		_target(side, -1)
		return
	var player: Dictionary = _display_player(side)
	var display_name := ProfileMgr.get_username() if side == local_side and ProfileMgr.has_profile() else _player_name(side)
	var deck_name := str(player.get("deck_name", "")).strip_edges()
	if deck_name.is_empty():
		deck_name = _player_name(side)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 18)
	for entry: Array in [["Name", display_name], ["Deck", deck_name]]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 24)
		var caption := Label.new()
		caption.text = str(entry[0])
		caption.add_theme_color_override("font_color", MUTED)
		caption.add_theme_font_size_override("font_size", 22)
		caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(caption)
		var value := Label.new()
		value.text = str(entry[1])
		value.add_theme_color_override("font_color", INK)
		value.add_theme_font_size_override("font_size", 22)
		row.add_child(value)
		content.add_child(row)
	preload("res://mods/iconic_elements/scripts/popup.gd").open_content(self,
		"YOUR PROFILE" if side == local_side else "OPPONENT PROFILE", content, Vector2(620, 260))

func _show_help() -> void:
	preload("res://mods/iconic_elements/scripts/popup.gd").information(self, "HOW TO PLAY", "Gold hand titles indicate playable cards; gold field borders indicate available activations. Click a card and choose a highlighted target if needed.\n\nYour mark and permanents generate quanta. Creatures and weapons attack when you press DONE or Spacebar. DONE requests a discard when your hand is full.\n\nClick a card for its complete rules. Hover a creature or Mark to inspect it. Scroll the permanent band to reach every support card. Tap a permanent to activate the next ready copy. The glowing number shows ready copies; × shows the total stack.\n\nBlue outlined creature positions are flooded. FLOOD DANGER marks an unprotected creature that will drown after attacking; Water, Chroma, burrowed and immaterial creatures are protected. The safe positions follow native slot order, not the drawn rows.\n\nController: directions or left stick move the gold focus frame among available cards and native legal targets. A selects/plays/activates/confirms, X inspects without spending an action, B cancels a detail/armed target/discard before opening pause, left-stick press toggles free inspection, Start ends the turn and Back pauses. Y toggles the log. Keyboard uses arrows, configured Select/Inspect/Cancel/Free Inspection/End Turn actions from Settings; Spacebar retains DONE until directional navigation is engaged. Touch has a visible Cancel Target button while a target or discard is armed.")

func _board_hotkeys_blocked() -> bool:
	var focused := get_viewport().gui_get_focus_owner()
	if focused is LineEdit or focused is TextEdit or focused is SpinBox or focused is SpeedButton:
		return true
	# PVP and shared audio settings can mount modal siblings or root overlays.
	return InputGuard.blocked(self)

func _mark_preview_card(side: int) -> Dictionary:
	var mark := int(_display_player(side).get("mark", 0))
	if mark < 1 or mark > 12 or engine == null:
		return {}
	return engine.cards.get("etg_v_%d" % (1010 + mark), {})

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED]:
		_application_suspended = true
		_mark_touch_index = -1
		_mark_touch_frame = null
		_hide_hover_preview()
		_direction_navigation.reset()
		# Android propagates lifecycle notifications while Node's children are
		# locked. Creating a modal here leaves an orphan that blocks AI and X.
		if is_inside_tree() and engine != null and not _lifecycle_pause_pending:
			_lifecycle_pause_pending = true
			_apply_lifecycle_pause.call_deferred()
	elif what in [NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_APPLICATION_RESUMED]:
		_application_suspended = false
		# Background wall time is not a stalled presentation deadline.
		_progress_ms = Time.get_ticks_msec()

## Shared Android Back routing coalesces with background notifications.
func request_system_pause() -> void:
	if not is_inside_tree() or is_queued_for_deletion() or engine == null:
		return
	if not _lifecycle_pause_pending:
		_lifecycle_pause_pending = true
		_apply_lifecycle_pause.call_deferred()

func _apply_lifecycle_pause() -> void:
	_lifecycle_pause_pending = false
	if not is_inside_tree() or is_queued_for_deletion() or engine == null:
		return
	if not _board_hotkeys_blocked():
		_show_pause_overlay()


func _input(event: InputEvent) -> void:
	if _mark_touch_index >= 0:
		var released: bool = event is InputEventScreenTouch and event.index == _mark_touch_index and (not event.pressed or event.canceled)
		var dragged_off: bool = event is InputEventScreenDrag and event.index == _mark_touch_index and (not is_instance_valid(_mark_touch_frame) or not _mark_touch_frame.get_global_rect().has_point(event.position))
		if released or dragged_off:
			_mark_touch_index = -1
			_mark_touch_frame = null
			_hide_hover_preview()
	if not is_visible_in_tree():
		return
	if event is InputEventMouseMotion:
		_navigation.active = false
	# Quanta pips and numeric labels are siblings of their panel rather than its children, so a
	# top-level hit test makes the entire visible table honor the sandbox Ctrl+Click affordance.
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT \
			and _sandbox.handles_ctrl_click() and not _sandbox.debug_menu_open:
		for side in 2:
			var quanta_panel := _content.get_node_or_null("Quanta%d" % side) as Control
			if quanta_panel != null and quanta_panel.get_global_rect().has_point(event.global_position):
				_sandbox.open_quanta_editor(side)
				get_viewport().set_input_as_handled()
				return
	if event is InputEventKey and (not event.pressed or event.echo): return
	if _board_hotkeys_blocked(): return
	if event.is_action_pressed(&"ie_cancel"):
		if _preview != null and _preview.is_preview_visible(): _preview.hide_preview()
		elif _pending_hand >= 0 or _pending_unit >= 0 or _discard_mode: _clear_selection()
		else: _show_pause_overlay()
	elif event.is_action_pressed(&"ie_pause"):
		_show_pause_overlay()
	elif event.is_action_pressed(&"ie_log") or event.is_action_pressed(&"tcg_toggle_combat_log"):
		_combat_log.toggle_expanded()
	elif event.is_action_pressed(&"ie_end_turn"):
		_end_turn()
	elif event.is_action_pressed(&"ie_select"):
		# Retain the documented Spacebar DONE path until directional navigation is engaged.
		if event is InputEventKey and event.keycode == KEY_SPACE and not _navigation.active:
			_end_turn()
		else: _select_device_entry(false)
	elif event.is_action_pressed(&"ie_inspect"):
		_select_device_entry(true)
	elif event.is_action_pressed(&"ie_freeform"):
		_navigation.freeform = not _navigation.freeform
		_navigation.active = true
		_navigation.rebuild(self)
		_notice("Free inspection" if _navigation.freeform else "Available actions")
	else:
		for action: StringName in [&"ui_left", &"ui_right", &"ui_up", &"ui_down"]:
			if event.is_action(action):
				_navigation.active = true
				get_viewport().set_input_as_handled()
				return
		return
	get_viewport().set_input_as_handled()

func _unhandled_key_input(event: InputEvent) -> void:
	if _board_hotkeys_blocked():
		return
	if event.is_action_pressed(&"tcg_toggle_combat_log"):
		_combat_log.toggle_expanded()
		get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT and (_pending_hand >= 0 or _pending_unit >= 0):
		_clear_selection()
		get_viewport().set_input_as_handled()

## Local match owners suspend AI while this overlay (or its Settings child) is open.
## LAN owners keep authoritative clocks and remote actions running independently.
func is_match_paused() -> bool:
	return (recovery_gate.is_valid() and recovery_gate.call()) or _application_suspended or _lifecycle_pause_pending \
		or is_instance_valid(_pause_overlay) and _pause_overlay.is_inside_tree() and not _pause_overlay.is_queued_for_deletion() \
		or _sandbox != null and _sandbox.debug_menu_open

func _show_pause_overlay() -> void:
	if is_instance_valid(_pause_overlay):
		if _pause_overlay.is_inside_tree() and not _pause_overlay.is_queued_for_deletion():
			return
		# An unmounted modal cannot receive input and must not trap this match.
		if not _pause_overlay.is_queued_for_deletion():
			_pause_overlay.free()
		_pause_overlay = null
	_direction_navigation.reset()
	_pending_hand = -1
	_pending_unit = -1
	_discard_mode = false
	_hide_hover_preview()
	_pause_overlay = PauseOverlay.new()
	_pause_overlay.setup(&"tcg_play", "Quit Match", true, &"iconic_elements", _particle_card_definitions,
		func() -> HandCard: return HandTile.new(), Callable(),
		_make_particle_card_preview, _particle_color_texture, &"iconic_elements")
	_pause_overlay.resumed.connect(func() -> void: _pause_overlay = null)
	_pause_overlay.quit_requested.connect(func() -> void:
		_pause_overlay = null
		exit_requested.emit())
	add_child(_pause_overlay)

func _particle_card_definitions() -> Array:
	var particle_cards: Array = []
	for card: Dictionary in catalog.cards.values():
		particle_cards.append(Adapter.make_definition(card))
	return particle_cards

func _make_particle_card_preview(definition: CardDefinition) -> Control:
	var tile := Tile.new()
	tile.configure(definition.get_meta("iconic_elements", {}))
	return tile

func _particle_color_texture(element: int) -> Texture2D:
	return Adapter.element_icon(element)

func _panel(parent: Node, rect: Rect2, fill: Color, border: Color) -> Panel:
	var key := "panel:%d:%s" % [parent.get_instance_id(), rect.position]
	var panel: Panel = _widgets.get(key)
	if panel == null:
		panel = Panel.new()
		_widgets[key] = panel
	_seen_widgets[key] = true
	panel.add_theme_stylebox_override("panel", Adapter.panel_style(fill, border, 8))
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(parent, panel, rect)
	return panel

func _text(parent: Node, value: String, rect: Rect2, font_size: int, color: Color) -> Label:
	var key := "label:%d:%s" % [parent.get_instance_id(), rect.position]
	var retained := parent == _content
	var label: Label = _widgets.get(key) if retained else null
	if label == null:
		label = Label.new()
		if retained:
			_widgets[key] = label
	if retained:
		_seen_widgets[key] = true
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(parent, label, rect)
	return label

func _place(parent: Node, control: Control, rect: Rect2) -> void:
	if control.get_parent() == null:
		parent.add_child(control)
	elif control.get_parent() != parent:
		control.reparent(parent, false)
	control.position = rect.position
	control.size = rect.size


func _update_device_navigation(delta: float) -> void:
	if _navigation_frame == null or engine == null: return
	var blocked: bool = _board_hotkeys_blocked()
	_cancel_target.visible = not blocked and (_pending_hand >= 0 or _pending_unit >= 0 or _discard_mode)
	if blocked:
		_direction_navigation.reset()
		_navigation_frame.hide()
		return
	var direction: Vector2i = _direction_navigation.step(delta)
	if not _navigation.active and direction == Vector2i.ZERO:
		_navigation_frame.hide()
		return
	_navigation.rebuild(self)
	if direction != Vector2i.ZERO: _navigation.move(direction)
	var entry: Dictionary = _navigation.selected()
	_navigation_frame.visible = _navigation.active and not entry.is_empty()
	if not _navigation_frame.visible: return
	var rect: Rect2 = entry.control.get_global_rect()
	var inverse: Transform2D = _stage.get_global_transform_with_canvas().affine_inverse()
	_navigation_frame.position = inverse * rect.position
	_navigation_frame.size = rect.size / _stage.scale

func _select_device_entry(inspect: bool) -> void:
	_navigation.active = true
	_navigation.rebuild(self)
	var entry: Dictionary = _navigation.selected()
	if entry.is_empty(): return
	if inspect:
		if not entry.card.is_empty() and not bool(entry.card.get("hidden", false)):
			_preview.show_elements_card(entry.card, entry.control.get_global_rect().get_center())
		elif entry.kind == "identity": _identity_selected(entry.side, true)
		elif entry.kind == "graveyard": _open_graveyard(entry.side)
		return
	match str(entry.kind):
		"hand":
			if entry.side == local_side: _hand_selected(entry.index)
			else: _target(entry.side, entry.uid)
		"unit": _board_selected(entry.side, entry.uid)
		"identity": _identity_selected(entry.side)
		"graveyard": _open_graveyard(entry.side)
		"mark": _preview.show_elements_card(entry.card, entry.control.get_global_rect().get_center())


func _measure_bind_phase(category: StringName, started: int) -> int:
	if not Metrics.enabled: return 0
	var now: int = Time.get_ticks_usec()
	Metrics.record(category, now - started)
	return now

func _custom_visual_key(event: Dictionary, card: Dictionary) -> String:
	return "%s:%d:%s" % [str(event.get("presentation_id", event.get("sequence", ""))).get_slice(":", 0), int(event.get("source_uid", -1)), AbilityPresentation.key_for(event, card)]
