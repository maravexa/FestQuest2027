extends Control
## Alternate rules on the production match controls. Actions remain owned by the local/LAN engine.
signal action_requested(action: Dictionary)
signal exit_requested
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Tile = preload("res://mods/iconic_elements/scripts/card_view.gd")
const ElementsHand = preload("res://mods/iconic_elements/scripts/vertical_hand.gd")
const Pip = preload("res://mods/iconic_elements/scripts/quanta_pip.gd")
const Support = preload("res://mods/iconic_elements/scripts/support_presenter.gd")
const Preview = preload("res://mods/iconic_elements/scripts/preview_controller.gd")
const StatusPip = preload("res://mods/iconic_elements/scripts/status_pip.gd")
const REFERENCE := Vector2(1600, 980)
const CARD_EDGE := 105.0
const CREATURE_STEP := Vector2(118, 95)
const CREATURE_FIELD_WIDTH := 1060.0
const INK := Color("e6e6e6")
const MUTED := Color("aaaaaa")
const GOLD := Color("ddcc99")
const PANEL_FILL := Color(0.13, 0.13, 0.13, 0.6)
const PANEL_EDGE := Color(0.45, 0.45, 0.45, 0.55)
var catalog
var engine
var local_side: int = 0
var multiplayer_mode: bool = false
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
var _floating_health: Array[Label] = []
var _permanent_scrolls: Dictionary = {}
var _permanent_effects: Dictionary = {}
var _refresh_generation := 0
var _settled_generation := -1
var _preview: Control
var _pause_overlay: PauseOverlay
var _widgets: Dictionary = {}
var _seen_widgets: Dictionary = {}
var _previous_unit_centers: Dictionary = {}
var _ability_tracers: AttackArrowsOverlay
var _visible_players: Dictionary = {}
var _unit_sides: Dictionary = {}
var _pending_combat_events: Array[Dictionary] = []
var _draining_combat_events := false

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
	_preview.input_passthrough = true
	_preview.touch_play_requested.connect(func(index: int) -> void: _hand_selected(index))
	add_child(_preview)
	resized.connect(_fit)
	_fit()
	refresh()

func _build_shared_controls() -> void:
	_combat_log = CombatLogController.new()
	_combat_log.name = "MatchTopBar"
	_combat_log.show_speed_button = true
	_combat_log.show_info_button = UITouch.is_touch_device()
	_combat_log.game_context = DevCheats.Game.ICONIC_ELEMENTS
	_combat_log.card_row_height = CombatLogController.CARD_ROW_HEIGHT
	_combat_log.card_reference_resolver = _log_card_reference
	_combat_log.exit_requested.connect(func() -> void: exit_requested.emit())
	_end_button = Button.new()
	_end_button.name = "EndTurn"
	_end_button.custom_minimum_size = Vector2(120, CombatLogController.control_height())
	_end_button.add_theme_font_size_override("font_size", 20)
	for state: String in ["normal", "hover", "pressed", "disabled", "focus"]:
		var style := Adapter.panel_style(Color(0.13, 0.13, 0.13, 0.9), GOLD, 4)
		style.content_margin_top = 2
		style.content_margin_bottom = 2
		style.content_margin_left = 12
		style.content_margin_right = 12
		_end_button.add_theme_stylebox_override(state, style)
	_end_button.pressed.connect(_end_turn)
	_combat_log.left_action = _end_button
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
	var opponent_flash := _corner_host(Rect2(14, 8, 142, 142), "OpponentCardFlash")
	opponent_flash.z_index = 10
	var player_timer := _corner_host(_creature_grid_cell(_shown_side, 18), "PlayerTurnTimer")
	var opponent_timer := _corner_host(_creature_grid_cell(opponent, 8), "OpponentTurnTimer")
	_support.configure_hosts(null, opponent_flash, player_timer, opponent_timer)
	_ability_tracers = AttackArrowsOverlay.new()
	_ability_tracers.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ability_tracers.z_index = 12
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
	if _content == null or engine == null or engine.players.size() != 2:
		return
	# Resolve privacy once per refresh, not once per tile and target affordance.
	_visible_players.clear()
	_unit_sides.clear()
	for side in 2:
		var player: Dictionary = engine.visible_player(side, local_side)
		_visible_players[side] = player
		for zone: String in ["creatures", "pillars"]:
			for unit: Dictionary in player.get(zone, []):
				_unit_sides[int(unit.get("uid", -1))] = side
		for zone: String in ["weapon", "shield"]:
			if not player.get(zone, {}).is_empty():
				_unit_sides[int(player[zone].get("uid", -1))] = side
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
	var foe := 1 - _shown_side
	_draw_player(foe, Rect2(1300, 8, 280, 176), false)
	_draw_quanta(foe, Rect2(1300, 194, 280, 284))
	_draw_quanta(_shown_side, Rect2(10, 502, 280, 280))
	_draw_player(_shown_side, Rect2(10, 792, 280, 176), true)
	_draw_permanents(foe, Rect2(230, 0, 720, 152))
	_draw_equipment(foe, Rect2(960, 0, 330, 152))
	_draw_creatures(foe)
	_draw_creatures(_shown_side)
	_draw_permanents(_shown_side, Rect2(300, 828, 720, 152))
	_draw_equipment(_shown_side, Rect2(1030, 828, 330, 152))
	_draw_hand(foe, Rect2(10, 4, 210, 474))
	_draw_hand(_shown_side, Rect2(1370, 502, 210, 474))
	for key: String in _widgets.keys():
		if not _seen_widgets.has(key):
			var stale: Control = _widgets[key]
			stale.get_parent().remove_child(stale)
			stale.queue_free()
			_widgets.erase(key)
	_sync_log()
	_last_turn = int(engine.turn)
	_refresh_hand()
	_refresh_generation += 1
	_events_after_layout(_refresh_generation)

func _process(_delta: float) -> void:
	if engine == null or _support == null:
		return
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

func _creature_grid_cell(side: int, grid_index: int) -> Rect2:
	var field_x := 300.0 if side == _shown_side else 230.0
	var field_y := 493.0 if side == _shown_side else 158.0
	var inset_x := (CREATURE_FIELD_WIDTH - (CARD_EDGE + CREATURE_STEP.x * 8.0)) * 0.5
	return Rect2(Vector2(field_x + inset_x + (grid_index % 9) * CREATURE_STEP.x,
		field_y + 4.0 + (grid_index / 9) * CREATURE_STEP.y), Vector2.ONE * CARD_EDGE)

func _creature_slot_order(side: int) -> Array[int]:
	# Original slots begin at the middle of the field and grow outwards. Slots 0–5
	# are the stable centre-six protected after Flooding settles; the native rules
	# briefly expose slots 6–7 as safe when Flooding first enters play.
	var order: Array[int] = [13, 12, 14, 11, 15, 10, 16]
	var outer_row := 0 if side == _shown_side else 2
	for column: int in [4, 3, 5, 2, 6, 1, 7, 0, 8]:
		order.append(outer_row * 9 + column)
	var edge_row := 2 if side == _shown_side else 0
	for column: int in [4, 3, 5, 2, 6, 1, 7]:
		order.append(edge_row * 9 + column)
	return order

func _creature_cell(side: int, slot: int) -> Rect2:
	var order := _creature_slot_order(side)
	return _creature_grid_cell(side, order[clampi(slot, 0, order.size() - 1)])

func _draw_creatures(side: int) -> void:
	var player := _display_player(side)
	var creatures: Array = player.get("creatures", [])
	var top := 158 if side != _shown_side else 493
	var left := 230 if side != _shown_side else 300
	var field := _panel(_content, Rect2(left, top, CREATURE_FIELD_WIDTH, 329), PANEL_FILL, PANEL_EDGE)
	field.name = "Creatures%d" % side
	var safe_slots := int(player.get("flooding_safe_slots", 23))
	if safe_slots < 23:
		for slot in range(safe_slots, 23):
			var flooded_cell := _creature_cell(side, slot)
			var water := _panel(_content, flooded_cell.grow(2), Color(0, 0, 0, 0), Color(0.2, 0.7, 0.95, 0.7))
			water.name = "FloodedSlot%d_%d" % [side, slot]
			water.z_index = 1
	for index in creatures.size():
		var unit: Dictionary = creatures[index]
		var slot := clampi(int(unit.get("slot", index)), 0, 22)
		var tile := _tile(unit, _creature_cell(side, slot), true)
		if not tile.has_meta("field_connected"):
			tile.set_meta("field_connected", true)
			tile.mouse_entered.connect(func() -> void: tile.z_index = 5)
			tile.mouse_exited.connect(func() -> void: tile.z_index = 4 if tile.selected else 2)
			tile.set_meta("side", side)
		if tile.z_index != 5:
			tile.z_index = 4 if tile.selected else 2
	if bool(player.get("cloaked", false)) and side != local_side:
		_text(_content, "CLOAKED", Rect2(690, top + 154, 220, 26), 22, MUTED).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

func _draw_hand(side: int, rect: Rect2) -> void:
	_panel(_content, rect, PANEL_FILL, PANEL_EDGE).name = "HandSection%d" % side
	if _hands.has(side):
		return
	var hand := ElementsHand.new()
	hand.name = "PlayerHand" if side == _shown_side else "OpponentHand"
	_place(_content, hand, rect.grow(-4))
	hand.card_pressed.connect(func(index: int) -> void:
		if side == local_side:
			_hand_selected(index)
		else:
			var visible := _display_player(side)
			if index < visible.get("hand_uids", []).size():
				_target(side, int(visible.hand_uids[index])))
	hand.preview_requested.connect(_show_card_preview)
	hand.hover_preview_requested.connect(_show_hover_preview)
	hand.hover_preview_ended.connect(_hide_hover_preview)
	_hands[side] = hand
	if side == _shown_side:
		_hand_area = hand

func _refresh_hand() -> void:
	for side: int in _hands:
		var visible := _display_player(side)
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
	_end_button.text = "DISCARD" if _discard_mode else "END TURN" if _my_turn() else "MATCH OVER" if engine.winner >= 0 else "WATCHING" if local_side < 0 else "OPPONENT'S TURN"
	_end_button.tooltip_text = "Choose a hand card to discard and end the turn" if _discard_mode else "End your turn"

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
			clip.size = scroll.size - Vector2(0, bar.size.y if bar.visible else 0)
		_process_events()
		_previous_unit_centers.clear()

func _process_events() -> void:
	var events: Variant = engine.visible_events(local_side) if engine.has_method("visible_events") else engine.get("events")
	if not events is Array:
		return
	for event: Dictionary in events:
		var event_id := int(event.get("id", 0))
		if event_id <= _last_event_id:
			continue
		_last_event_id = event_id
		if bool(event.get("hidden", false)):
			continue
		match str(event.get("type", "")):
			"quanta": _show_quanta_gain(event)
			"ability_target": _show_ability_tracer(_combat_event_with_positions(event))
			"attack_target": _queue_combat_event(event)
			"health_change": _show_health_change(_combat_event_with_positions(event))
			"play":
				var id := str(event.get("card_id", ""))
				if int(event.side) != _shown_side and engine.cards.has(id):
					_support.flash_card(false, Adapter.make_instance(engine.cards[id]))

func _queue_combat_event(source_event: Dictionary) -> void:
	_pending_combat_events.append(_combat_event_with_positions(source_event))
	if not _draining_combat_events:
		_drain_combat_events.call_deferred()

func _combat_event_with_positions(source_event: Dictionary) -> Dictionary:
	var event := source_event.duplicate(true)
	var source := int(event.get("source_uid", -1))
	var target := int(event.get("target_uid", -1))
	if str(event.get("source_kind", "")) in ["player", "spell"]:
		var source_identity: Control = _identities.get(int(event.get("source_side", -1)))
		if is_instance_valid(source_identity):
			event["source_position"] = source_identity.get_global_rect().get_center()
	elif _unit_controls.has(source):
		event["source_position"] = _unit_controls[source].get_global_rect().get_center()
	elif _previous_unit_centers.has(source):
		event["source_position"] = _previous_unit_centers[source]
	if str(event.get("target_kind", "")) == "player":
		var target_identity: Control = _identities.get(int(event.get("target_side", -1)))
		if is_instance_valid(target_identity):
			event["target_position"] = target_identity.get_global_rect().get_center()
	elif _unit_controls.has(target):
		event["target_position"] = _unit_controls[target].get_global_rect().get_center()
	elif _previous_unit_centers.has(target):
		event["target_position"] = _previous_unit_centers[target]
	return event

func _drain_combat_events() -> void:
	if _draining_combat_events:
		return
	_draining_combat_events = true
	while is_inside_tree() and not _pending_combat_events.is_empty():
		_show_ability_tracer(_pending_combat_events.pop_front())
		var delay := MatchAnimation.step_delay()
		if delay > 0.0:
			await get_tree().create_timer(delay).timeout
	_draining_combat_events = false

func _show_ability_tracer(event: Dictionary) -> void:
	# Targeted casts describe an interaction even when it buffs, freezes or otherwise
	# changes no HP. Automatic attacks, on the other hand, only trace an actual hit.
	if str(event.get("type", "")) == "attack_target" and int(event.get("damage", 0)) <= 0:
		return
	var duration := MatchAnimation.duration(1.0)
	if duration <= 0.0:
		return
	var source_position: Variant = event.get("source_position")
	var target_position: Variant = event.get("target_position")
	if not source_position is Vector2 or not target_position is Vector2:
		return
	_ability_tracers.add_flash_arrow(source_position, target_position, 3, Constants.ElementType.NONE,
		Vector2.ZERO, duration, ProjectileShape.Kind.BOLT, 1.0, Constants.AttackType.MELEE,
		Adapter.element_text_color(int(event.get("element", 0))))

func _show_health_change(event: Dictionary) -> void:
	var duration := MatchAnimation.duration(1.0)
	var amount := int(event.get("amount", 0))
	var target_position: Variant = event.get("target_position")
	if duration <= 0.0 or amount <= 0 or not target_position is Vector2:
		return
	var local_position: Vector2 = _stage.get_global_transform().affine_inverse() * target_position
	var label := _text(_stage, "+%d" % amount, Rect2(local_position - Vector2(34, 18), Vector2(68, 40)), 32, Color("65e58d"))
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

func _show_quanta_gain(event: Dictionary) -> void:
	var duration := MatchAnimation.duration(1.0)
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
		var pulse := tile.create_tween().set_speed_scale(1.0 / duration)
		pulse.tween_property(tile, "self_modulate", Color(1.8, 1.8, 1.8), 0.14)
		pulse.tween_property(tile, "self_modulate", Color.WHITE, 0.45)
	elif uid < 0 and _mark_centers.has(int(event.get("side", -1))):
		position_hint = _mark_centers[int(event.side)]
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

func _tile(card: Dictionary, rect: Rect2, small: bool, hand_index: int = -1, parent: Node = null) -> Button:
	var key := str(card.get("presentation_control_key", "unit:%d" % int(card.get("uid", -1))))
	var fresh := not _widgets.has(key)
	var tile: Button = Tile.new() if fresh else _widgets[key]
	_widgets[key] = tile
	_seen_widgets[key] = true
	tile.configure(card, small)
	tile.show_cost = hand_index >= 0
	var uid := int(card.get("uid", -1))
	tile.set_meta("side", _unit_side(uid))
	tile.selected = uid >= 0 and _pending_unit == uid or hand_index >= 0 and _pending_hand == hand_index
	if uid >= 0:
		tile.targetable = _can_target(_unit_side(uid), uid)
		tile.ability_ready = _my_turn() and _unit_side(uid) == local_side and bool(card.get("can_activate", false))
		for member: int in card.get("presentation_group_uids", []):
			tile.targetable = tile.targetable or _can_target(_unit_side(member), member)
			tile.ability_ready = tile.ability_ready or _my_turn() and _unit_side(member) == local_side and bool(engine.find_unit(local_side, member).get("can_activate", false))
		_unit_controls[uid] = tile
	if fresh:
		tile.preview_requested.connect(_show_card_preview)
		tile.hover_preview_requested.connect(_show_hover_preview)
		tile.hover_preview_ended.connect(_hide_hover_preview)
		if not card.has("presentation_group_uids"):
			tile.pressed.connect(func() -> void: _board_selected(int(tile.get_meta("side")), int(tile.data.uid)))
	_place(_content if parent == null else parent, tile, rect)
	if not fresh:
		tile.refresh_presentation()
	return tile

func _show_card_preview(card: Dictionary, global_position_hint: Vector2) -> void:
	if _preview != null and not bool(card.get("hidden", false)):
		_preview.show_elements_card(card, global_position_hint)

func _show_hover_preview(card: Dictionary, global_position_hint: Vector2) -> void:
	if _preview != null and not bool(card.get("hidden", false)):
		var anchor := get_viewport_rect().get_center() if bool(card.get("presentation_in_hand", false)) and int(card.get("presentation_side", local_side)) == local_side else global_position_hint
		_preview.show_elements_hover(card, anchor)

func _hide_hover_preview() -> void:
	if _preview != null:
		_preview.hide_elements_hover()

func _draw_player(side: int, rect: Rect2, friendly: bool) -> void:
	var player := _display_player(side)
	var color := Adapter.element_text_color(int(player.mark))
	_panel(_content, rect, PANEL_FILL, PANEL_EDGE).name = "IdentitySection%d" % side
	var edge := minf(rect.size.x - 8.0, rect.size.y - 8.0)
	var identity_rect := Rect2(rect.position + Vector2((rect.size.x - edge) * 0.5, 4), Vector2.ONE * edge)
	var identity: IdentitySquare = _identities.get(side)
	if identity == null:
		identity = IdentitySquare.new()
		identity.name = "PlayerIdentity" if friendly else "OpponentIdentity"
		_place(_content, identity, identity_rect)
		identity.setup(Constants.GuildFaction.IMPERIAL_LEGION, int(player.get("max_hp", 100)), friendly)
		identity.identity_clicked.connect(func(_friendly: bool) -> void: _target(side, -1))
		var poison := StatusPip.new()
		poison.name = "PlayerPoison%d" % side
		var status_layer := Control.new()
		status_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		identity.add_child(status_layer)
		_place(status_layer, poison, Rect2(8, 99, 38, 38))
		identity.set_meta("poison_pip", poison)
		_identities[side] = identity
	identity.apply_color_override(Color(0.14, 0.14, 0.14), color)
	identity.update_hp(int(player.hp), int(player.get("max_hp", 100)))
	identity.set_bottom_label(_player_name(side))
	if side == local_side and ProfileMgr.has_profile():
		var picture: StringName = ProfileMgr.get_profile_picture()
		identity.set_profile_texture(ProfileMgr.get_picture_source_texture(picture), ProfileMgr.get_picture_focus(picture))
		identity.set_bottom_label(ProfileMgr.get_username())
	else:
		var portrait: Dictionary = engine.cards.get(str(player.get("portrait_card_id", "")), {})
		identity.set_profile_texture(Adapter.detail_art(portrait), null)
	if _can_target(side, -1):
		identity.set_outer_border(Color("81ecc3"), 3)
	identity.tooltip_text = "%s · %d / %d HP · %d cards in deck%s" % [_player_name(side), player.hp, player.max_hp, player.deck.size(), " · Poison %d" % int(player.poison) if int(player.get("poison", 0)) != 0 else ""]
	identity.get_meta("poison_pip").configure("poison", int(player.get("poison", 0)))
	_place(_content, identity, identity_rect)
	var footer_y := rect.end.y + 1 if not friendly else rect.position.y - 17
	var deck_count := _text(_content, "%d DECK" % player.deck.size(), Rect2(rect.position.x, footer_y, rect.size.x, 17), 14, INK)
	deck_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	deck_count.add_theme_constant_override("outline_size", 1)

func _draw_quanta(side: int, rect: Rect2) -> void:
	var player := _display_player(side)
	var panel := _panel(_content, rect, PANEL_FILL, PANEL_EDGE)
	panel.name = "Quanta%d" % side
	var row_height := rect.size.y / 6.0
	var width := rect.size.x / 2.0
	for element in range(1, 13):
		var point := rect.position + Vector2(((element - 1) / 6) * width + 5, ((element - 1) % 6) * row_height + 3)
		var amount := int(player.quanta.get(element, player.quanta.get(str(element), 0)))
		var pip_key := "quanta:%d:%d" % [side, element]
		var pip: Control = _widgets.get(pip_key)
		if pip == null:
			pip = Pip.new()
			_widgets[pip_key] = pip
		_seen_widgets[pip_key] = true
		pip.configure(element)
		pip.tooltip_text = "%s · %d quanta" % [Catalog.ELEMENTS[element], amount]
		_place(_content, pip, Rect2(point, Vector2(27, 27)))
		var count := _text(_content, str(amount), Rect2(point + Vector2(31, 0), Vector2(45, 27)), 23, Adapter.element_text_color(element) if amount > 0 else MUTED.darkened(0.2))
		count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

func _draw_permanents(side: int, rect: Rect2) -> void:
	_panel(_content, rect, PANEL_FILL, PANEL_EDGE).name = "Permanents%d" % side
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
		_place(_stage, clip, rect.grow(-4))
		var effects_row := Control.new()
		effects_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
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
		scroll.gui_input.connect(func(event: InputEvent) -> void: _scroll_permanents(event, scroll))
	var row: Control = scroll.get_meta("cards_row")
	var pillars: Array = _display_player(side).get("pillars", [])
	var groups: Dictionary = {}
	for unit: Dictionary in pillars:
		var key := str(unit.id)
		if not groups.has(key):
			groups[key] = []
		groups[key].append(unit)
	row.custom_minimum_size = Vector2(maxf(0, groups.size() * (CARD_EDGE + 8) - 8), CARD_EDGE + 22)
	var slot := 0
	for members: Array in groups.values():
		var unit: Dictionary = members[0].duplicate(true)
		var count := 0
		var uids: Array[int] = []
		for member: Dictionary in members:
			count += maxi(1, int(member.get("charges", 0)))
			uids.append(int(member.uid))
		unit["presentation_stack_count"] = count
		unit["presentation_group_uids"] = uids
		unit["presentation_control_key"] = "group:%d:%s" % [side, str(unit.id)]
		var cell := Rect2(Vector2(slot * (CARD_EDGE + 8), 0), Vector2.ONE * CARD_EDGE)
		var tile := _tile(unit, cell, true, -1, row)
		for uid: int in uids:
			_unit_controls[uid] = tile
		if not tile.has_meta("group_connected"):
			tile.set_meta("group_connected", true)
			tile.pressed.connect(func() -> void: _stack_selected(side, tile.data.presentation_group_uids))
			tile.gui_input.connect(func(event: InputEvent) -> void: _scroll_permanents(event, scroll))
		slot += 1

func _scroll_permanents(event: InputEvent, scroll: ScrollContainer) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		scroll.scroll_horizontal += -125 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 125
		scroll.accept_event()

func _stack_selected(side: int, uids: Array[int]) -> void:
	if uids.size() == 1:
		_board_selected(side, uids[0])
		return
	var choices: Array[int] = []
	for uid: int in uids:
		if _pending_hand < 0 and _pending_unit < 0 or _can_target(side, uid):
			choices.append(uid)
	if choices.size() == 1:
		_board_selected(side, choices[0])
		return
	if choices.is_empty():
		return
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 10)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.add_child(column)
	var popup = preload("res://mods/iconic_elements/scripts/popup.gd").open_content(self, "CHOOSE PERMANENT", scroll, Vector2(600, 400))
	for uid: int in choices:
		var card: Dictionary = engine.find_unit(side, uid)
		var button := Button.new()
		button.text = "%s · slot %d · ×%d%s" % [card.name, int(card.get("slot", 0)) + 1, maxi(1, int(card.get("charges", 0))), " · ready" if card.get("can_activate", false) else ""]
		MenuStyle.style_menu_button(button, 20, 0, 46)
		button.pressed.connect(func() -> void:
			popup.queue_free()
			_board_selected(side, uid))
		column.add_child(button)

func _draw_equipment(side: int, rect: Rect2) -> void:
	_panel(_content, rect, PANEL_FILL, PANEL_EDGE).name = "Equipment%d" % side
	var player := _display_player(side)
	for index in 3:
		var kind: String = ["weapon", "shield", "mark"][index]
		var strip_width := CARD_EDGE * 3.0 + 12.0
		var cell := Rect2(Vector2(rect.position.x + (rect.size.x - strip_width) * 0.5 + index * (CARD_EDGE + 6.0), rect.position.y + (rect.size.y - CARD_EDGE) * 0.5), Vector2.ONE * CARD_EDGE)
		if kind == "mark":
			_panel(_content, cell, PANEL_FILL, Adapter.element_color(int(player.mark))).name = "Mark%d" % side
			var key := "markpip:%d" % side
			var pip: Control = _widgets.get(key)
			if pip == null:
				pip = Pip.new()
				_widgets[key] = pip
			_seen_widgets[key] = true
			pip.configure(int(player.mark))
			_place(_content, pip, cell.grow(-8))
			_mark_centers[side] = cell.get_center()
			continue
		var unit: Dictionary = player[kind]
		if not unit.is_empty():
			_tile(unit, cell, true)
		else:
			_panel(_content, cell, PANEL_FILL, PANEL_EDGE)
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
			_place(_content, icon, Rect2(cell.position + Vector2(29, 20), Vector2(59, 59)))
			_text(_content, "CLOAKED" if bool(player.get("cloaked", false)) and side != local_side else kind.to_upper(), Rect2(cell.position + Vector2(2, 88), Vector2(113, 25)), 16, MUTED).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

func _hand_selected(index: int) -> void:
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
	return engine != null and local_side >= 0 and engine.winner < 0 and engine.turn == local_side

func _unit_side(uid: int) -> int:
	return int(_unit_sides.get(uid, -1))

func _player_name(side: int) -> String:
	var player: Dictionary = engine.players[side]
	return str(player.get("name", "You" if side == local_side else "Opponent"))

func _show_help() -> void:
	preload("res://mods/iconic_elements/scripts/popup.gd").information(self, "HOW TO PLAY", "Gold hand titles indicate playable cards; gold field borders indicate available activations. Click a card and choose a highlighted target if needed.\n\nYour mark and permanents generate quanta. Creatures and weapons attack at the end of the turn. END requests a discard when your hand is full.\n\nClick a card for its complete rules. Hover a creature to lift it above adjacent rows. Scroll the permanent band to reach every support card. Click a permanent stack to choose an individual target or activation when needed.\n\nBlue outlined creature positions are flooded. FLOOD DANGER marks an unprotected creature that will drown after attacking; Water, Chroma, burrowed and immaterial creatures are protected. The safe positions follow native slot order, not the drawn rows.")

func _board_hotkeys_blocked() -> bool:
	var focused := get_viewport().gui_get_focus_owner()
	if focused is LineEdit or focused is TextEdit or focused is SpinBox:
		return true
	# PVP and shared audio settings can mount modal siblings or root overlays.
	return _visible_board_modal(get_tree().root)

func _visible_board_modal(node: Node) -> bool:
	if node is CanvasItem and not node.is_visible_in_tree():
		return false
	if node is StyledConfirmDialog or node is StyledPromptDialog or node is DevConsoleController or node is AudioSettingsPopup or node is MiniGameSettingsPopup or node is PauseOverlay or node is ProfileCreatorOverlay:
		return true
	for child: Node in node.get_children():
		if _visible_board_modal(child):
			return true
	return false

func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or not is_visible_in_tree():
		return
	# PreviewController receives Escape first and consumes it while a detail is open.
	# With no inspection surface, Escape always reaches the match exit action even if
	# a stale board control still owns keyboard focus.
	if event.is_action_pressed(&"ui_cancel") or event.keycode == KEY_ESCAPE:
		if _preview != null and _preview.is_preview_visible():
			return
		if _pause_overlay != null and is_instance_valid(_pause_overlay):
			return
		_show_pause_overlay()
		get_viewport().set_input_as_handled()
		return
	if _board_hotkeys_blocked():
		return
	# Handle Tab before GUI focus navigation consumes it. The configurable action
	# remains valid for controller/remapped input, while the literal key is the
	# documented desktop shortcut.
	if event.is_action_pressed(&"tcg_toggle_combat_log") or event.keycode == KEY_TAB:
		_combat_log.toggle_expanded()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(&"tcg_end_phase") or event.keycode in [KEY_ENTER, KEY_KP_ENTER]:
		_end_turn()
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
	return is_instance_valid(_pause_overlay)

func _show_pause_overlay() -> void:
	if _pause_overlay != null and is_instance_valid(_pause_overlay):
		return
	_pause_overlay = PauseOverlay.new()
	_pause_overlay.setup(&"tcg_play", "Quit Match")
	_pause_overlay.resumed.connect(func() -> void: _pause_overlay = null)
	_pause_overlay.quit_requested.connect(func() -> void:
		_pause_overlay = null
		exit_requested.emit())
	add_child(_pause_overlay)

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
