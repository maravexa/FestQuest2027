extends Node

const InputGuard = preload("res://shared/util/gameplay_input_guard.gd")
const Navigation = preload("res://shared/util/action_navigation.gd")
const Field = preload("res://icons_td/scripts/render/td_field.gd")
const Battle = preload("res://mods/iconic_elements/scripts/battle_view.gd")
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Match = preload("res://mods/iconic_elements/scripts/match.gd")
const Backend = preload("res://mods/iconic_elements/scripts/backend.gd")
var failures: int = 0
var native_checked: bool = false

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func action(name: StringName) -> InputEventAction:
	var event := InputEventAction.new()
	event.action = name
	event.pressed = true
	return event

func repeated(id: String) -> Array:
	var deck: Array = []
	deck.resize(30)
	deck.fill(id)
	return deck

func _ready() -> void:
	for path: String in ["res://icons_td/scripts/ui/td_battle_controller.gd", "res://icons_td/scripts/ui/td_help_menu.gd", "res://mods/iconic_elements/scripts/action_navigation.gd"]:
		check(load(path) != null, "Device runtime parses " + path)
	var guard_initial: Dictionary = InputGuard.debug_snapshot(self)
	var large := Node.new()
	add_child(large)
	for i: int in 500:
		large.add_child(Control.new())
	for i: int in 100: check(not InputGuard.blocked(self), "Idle public scene is not modal")
	check(InputGuard.debug_snapshot(self).discovery_walks == guard_initial.discovery_walks, "Idle guard does not walk a large tree repeatedly")
	var nested := StyledConfirmDialog.new()
	large.add_child(nested)
	nested.setup("Fixture", "", "Close")
	nested.popup()
	check(InputGuard.blocked(self), "Incrementally added nested dialog blocks")
	nested.hide()
	check(not InputGuard.blocked(self), "Hidden cached modal releases game input")
	nested.show()
	nested.queue_free()
	check(not InputGuard.blocked(self), "Queued modal no longer blocks")
	large.queue_free()
	var nav := Navigation.new()
	check(nav.sample(Vector2.RIGHT, 0.01) == Vector2i.RIGHT, "Navigation has immediate edge")
	check(nav.sample(Vector2.RIGHT, 0.1) == Vector2i.ZERO, "Held navigation respects initial delay")
	check(nav.sample(Vector2.RIGHT, 0.25) == Vector2i.RIGHT, "Held navigation repeats")
	nav.reset()
	check(nav.sample(Vector2.RIGHT, 1) == Vector2i.ZERO, "Suspended held direction waits for release")
	nav.sample(Vector2.ZERO, 0.1)
	check(nav.sample(Vector2.LEFT, 0.01) == Vector2i.LEFT, "Neutral rearms navigation")
	var map := TDMapDef.new()
	map.cols = 6
	map.rows = 6
	map.path = [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(3, 0), Vector2i(4, 0), Vector2i(5, 0)]
	map.start_essence = 1000
	map.waves = [{"count": 1, "interval": 1000.0, "reward": 4}]
	var icon: CardDefinition = CardDatabase.get_card(&"mg_fire_mage_mik")
	check(icon != null, "TD fixture Icon exists")
	var engine := TDEngine.new()
	var recall: CardDefinition = CardDatabase.get_card(&"mg_special_recall")
	engine.setup(map, [icon, recall])
	var field := Field.new()
	add_child(field)
	field.attach(engine)
	engine.set_layout(Vector2(600, 600))
	field.set_selected_card(icon)
	field.move_controller_cursor(Vector2i.ZERO)
	field.confirm_controller_cursor()
	check(engine.towers.size() == 1 and field.selected_card == null, "TD controller places through authoritative handler")
	field.inspect_controller_cursor()
	check(field.get_selected_tower() == engine.towers[0], "Controller inspection pins and selects tower")
	var stance: bool = engine.towers[0].is_attacking()
	field.toggle_selected_tower_stance()
	check(engine.towers[0].is_attacking() != stance, "Controller tower stance works")
	engine.start_next_wave()
	engine.try_unlock_special(recall)
	field.set_selected_card(recall)
	field.confirm_controller_cursor()
	check(not field._recall_source.is_empty(), "Controller Recall captures source without casting")
	var relocated: TDTower = engine.towers[0]
	field.move_controller_cursor(Vector2i.RIGHT)
	field.confirm_controller_cursor()
	check(relocated.cell == field._hover_cell and field.selected_card == null, "Controller Recall destination invokes native relocation")
	field.inspect_controller_cursor()
	field.sell_selected_tower()
	check(engine.towers.is_empty(), "Controller sell uses engine")
	field.set_selected_card(icon)
	field._recall_source = {"source_cell": Vector2i(2, 2)}
	check(field.cancel_selection() and field.selected_card == null and field._recall_source.is_empty(), "Cancel clears armed card and Recall source")
	field.queue_free()
	var backend := Backend.new()
	if backend.is_available():
		native_checked = true
		await _elements()
	else:
		print("ELEMENTS NATIVE DEVICE FIXTURE UNAVAILABLE: " + backend.error)
	if RuntimeWorkMetrics.enabled:
		print("ELEMENTS PRESENTATION METRICS: " + JSON.stringify(RuntimeWorkMetrics.snapshot(&"elements.presentation_bind")))
	print("GAMEPLAY DEVICE ACTIONS: %s (%d failures; native=%s)" % ["PASS" if failures == 0 else "FAIL", failures, native_checked])
	get_tree().quit(0 if failures == 0 else 1)

func _elements() -> void:
	var catalog := Catalog.new()
	catalog.rebuild(CardDatabase.get_all_cards())
	var match_state := Match.new()
	check(match_state.start(catalog.cards, [repeated("etg_v_1600"), repeated("etg_v_1700")], [6, 7], 123, 0), "Native Elements fixture starts")
	var battle := Battle.new()
	battle.configure(catalog, match_state, 0, false)
	add_child(battle)
	# The fixture tests gameplay action routing after the ordinary opening presentation settles.
	await get_tree().create_timer(3.3).timeout
	var grave: Button = battle._widgets["graveyard:0"]
	var normal_style: StyleBox = grave.get_theme_stylebox("normal")
	var expected_tooltip: String = grave.tooltip_text
	for i: int in 20: battle.refresh()
	check(grave.get_theme_stylebox("normal") == normal_style and grave.tooltip_text == expected_tooltip, "Unchanged native refresh retains graveyard style resources and complete visible output")
	var actions: Array[Dictionary] = []
	battle.action_requested.connect(func(value: Dictionary) -> void: actions.append(value))
	battle._navigation.active = true
	battle._navigation.rebuild(battle)
	var choices: Array = battle._navigation.entries.filter(func(value: Dictionary) -> bool: return value.kind == "hand")
	check(not choices.is_empty(), "Playable native hand is navigable")
	if not choices.is_empty():
		battle._navigation.key = choices[0].key
		battle._input(action(&"ie_inspect"))
		check(actions.is_empty() and battle._preview.is_preview_visible(), "Controller inspect does not submit an action")
		battle._input(action(&"ie_cancel"))
		check(not battle._preview.is_preview_visible(), "Controller cancel closes deliberate inspection")
		battle._input(action(&"ie_select"))
		check(actions.size() == 1 and actions[0].type == "play", "Controller select uses native hand play handler")
	battle._pending_hand = 0
	battle._discard_mode = true
	battle._input(action(&"ie_cancel"))
	check(battle._pending_hand == -1 and not battle._discard_mode, "Cancel exits armed target/discard")
	var before: int = actions.size()
	var modal := StyledConfirmDialog.new()
	get_tree().root.add_child(modal)
	modal.setup("Fixture", "", "Close")
	modal.popup()
	battle._input(action(&"ie_end_turn"))
	check(actions.size() == before, "Root sibling dialog suppresses battle hotkeys")
	modal.queue_free()
	battle.queue_free()
	await get_tree().process_frame
	var definitions: Dictionary = catalog.cards.duplicate(true)
	definitions.etg_v_2202.cost = 0
	definitions.etg_v_2202.mod_override = {"cost": 0}
	var targeted := Match.new()
	check(targeted.start(definitions, [repeated("etg_v_2202"), repeated("etg_v_1700")], [12, 7], 123, 0), "Targeted native fixture starts")
	var target_battle := Battle.new()
	target_battle.configure(catalog, targeted, 0, false)
	add_child(target_battle)
	await get_tree().create_timer(3.3).timeout
	var targeted_actions: Array[Dictionary] = []
	target_battle.action_requested.connect(func(value: Dictionary) -> void: targeted_actions.append(value))
	target_battle._navigation.active = true
	target_battle._navigation.rebuild(target_battle)
	var hand_choices: Array = target_battle._navigation.entries.filter(func(value: Dictionary) -> bool: return value.kind == "hand")
	check(not hand_choices.is_empty(), "Targeted native card is navigable")
	if not hand_choices.is_empty():
		target_battle._navigation.key = hand_choices[0].key
		target_battle._input(action(&"ie_select"))
		check(target_battle._pending_hand >= 0 and targeted_actions.is_empty(), "Select arms targeted native card")
		target_battle._navigation.rebuild(target_battle)
		check(target_battle._navigation.entries.all(func(value: Dictionary) -> bool: return target_battle._can_target(value.side, value.uid)), "Armed controller candidates equal native legal target subset")
		var targets: Array = target_battle._navigation.entries.filter(func(value: Dictionary) -> bool: return value.kind == "identity" and value.side == 1)
		check(not targets.is_empty(), "Opponent player is a legal navigable target")
		if not targets.is_empty():
			target_battle._navigation.key = targets[0].key
			target_battle._input(action(&"ie_select"))
			check(targeted_actions.size() == 1 and targeted_actions[0].target_side == 1 and targeted_actions[0].target_uid == -1, "Controller target submits authoritative player UID sentinel")
	check(targeted.end_turn(0), "Native fixture grows full hand through a legal turn")
	check(targeted.end_turn(1, 0), "Native opponent completes turn")
	target_battle.refresh()
	# Fixture bypasses only the visual tail to exercise the unchanged native full-hand gate.
	target_battle._blocking_sequence_active = false
	target_battle._coin_flip_presenting = false
	target_battle._input(action(&"ie_end_turn"))
	check(target_battle._discard_mode, "Controller DONE requests a native full-hand discard")
	target_battle._navigation.rebuild(target_battle)
	check(target_battle._navigation.entries.all(func(value: Dictionary) -> bool: return value.kind == "hand" and value.side == 0), "Discard navigation contains only local hand identities")
	target_battle.queue_free()
