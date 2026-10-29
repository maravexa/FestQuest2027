extends Node
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Match = preload("res://mods/iconic_elements/scripts/match.gd")
const Backend = preload("res://mods/iconic_elements/scripts/backend.gd")
const Battle = preload("res://mods/iconic_elements/scripts/battle_view.gd")
var failures := 0
var checks := 0
var catalog = Catalog.new()

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error("IconicElements Original: " + message)

func _ready() -> void:
	run.call_deferred()

func repeated(id: String, count: int = 30) -> Array:
	var deck: Array = []
	deck.resize(count)
	deck.fill(id)
	return deck

func fresh(deck: Array = [], marks: Array = [6, 7]) -> RefCounted:
	var engine = Match.new()
	var player_deck := repeated("etg_v_1600") if deck.is_empty() else deck
	check(engine.start(catalog.cards, [player_deck, repeated("etg_v_1700")], marks, 123, 0), "native Original match starts")
	return engine

func run() -> void:
	catalog.rebuild(CardDatabase.get_all_cards())
	check(catalog.mode == "original" and catalog.cards.size() == 478, "active catalogue is exactly the original 478 rows")
	check(not catalog.cards.has("mg_fire_mage_mik") and not catalog.cards.has("ie_pillar_6"), "converted Icons gameplay hidden")
	var backend := Backend.new()
	check(backend.is_available(), "native Original engine is available")
	if not backend.is_available():
		finish()
		return
	var native: Dictionary = backend.request({"cmd": "catalog"})
	check(native.get("ok", false) and native.cards.size() == 478, "native catalogue matches imported row count")
	var max_cost := 0
	for definition: Dictionary in native.cards:
		var card: Dictionary = catalog.cards["etg_v_%d" % int(definition.code)]
		for key: String in ["name", "element", "cost", "cost_element", "attack", "hp", "cast_cost", "cast_element", "upgraded"]:
			check(card[key] == definition[key], "native/import parity %s %s" % [card.id, key])
		check(card.description == definition.description, "native full skill description " + str(card.id))
		check(not card.has("art_source_id"), "Original card never references core TCG artwork " + str(card.id))
		max_cost = maxi(max_cost, int(card.cost))
	check(max_cost == 15, "original printed cost gradient reaches 15")
	for element in range(1, 13):
		var deck: Dictionary = catalog.starter_definition(element)
		var engine = Match.new()
		check(engine.start(catalog.cards, [deck.cards, catalog.starter_deck(6)], [int(deck.mark), 6], 91), "authentic starter %d can start" % element)
		check(engine.phase == "play" and engine.players[0].hand.size() == 7 and engine.players[1].hand.size() == 7, "Original opening phase/hand")
		check(engine.players[1].quanta.values().all(func(q: int) -> bool: return q == 0), "Original has no Open second-player quanta bonus")
	var random_seats: Dictionary = {}
	for seed_value in [1, 7, 12, 42]:
		var random_match = Match.new()
		check(random_match.start(catalog.cards, [repeated("etg_v_1600"), repeated("etg_v_1700")], [6, 7], seed_value), "production random opening starts")
		random_seats[random_match.turn] = true
		var active: int = random_match.turn
		check(random_match.play(active, 0) and random_match.end_turn(active), "random opening seat can perform legal native actions")
		check(random_match.turn == 1 - active and random_match.players[1 - active].hand.size() == 8, "second seat gets its first normal draw")
	check(random_seats.size() == 2, "production default seed toss covers both seats")
	var engine = fresh()
	var twin = fresh()
	check(engine.state_hash == twin.state_hash and engine.players == twin.players, "same source seed reproduces Original state")
	check(engine.match_id != twin.match_id, "reward receipt identity independent of gameplay seed")
	var state_before: int = engine.state_hash
	check(not engine.play(1, 0) and not engine.apply_action(0, {"type": "play", "index": "0"}), "wrong-side/malformed actions rejected")
	check(engine.state_hash == state_before and engine.events.is_empty(), "rejected actions preserve native state and events")
	check(engine.play(0, 0) and engine.play(0, 0), "two zero-cost original pillars play")
	check(engine.players[0].pillars.size() == 1 and engine.players[0].pillars[0].charges == 2, "Original pillars stack on one field instance")
	var play_events: Array = engine.events.filter(func(event: Dictionary) -> bool: return event.type == "play")
	check(play_events.size() == 2 and play_events.all(func(event: Dictionary) -> bool:
		return int(event.get("source_uid", -1)) > 0),
		"public play events identify the exact runtime card entering play")
	var uid: int = engine.players[0].pillars[0].uid
	check(engine.end_turn(0), "Original end turn")
	check(engine.players[0].quanta[6] == 3, "mark plus stacked pillar generates exact quanta")
	var mark_events: Array = engine.events.filter(func(event: Dictionary) -> bool:
		return event.type == "quanta" and int(event.get("uid", 0)) == -1)
	check(mark_events.size() == 1 and mark_events[0].amount == 1 and mark_events[0].element == 6
		and str(mark_events[0].get("presentation_id", "")).begins_with(str(engine.revision) + ":")
		and int(mark_events[0].get("quanta_after", -1)) == 1,
		"mark production emits a revision-scoped resource presentation event")
	check(engine.events.any(func(e: Dictionary) -> bool: return e.type == "quanta" and e.uid == uid and e.amount == 2 and e.element == 6), "actual resource gain event identifies stacked pillar")
	check(engine.players[1].hand.size() == 8 and not engine.end_turn(1), "full original hand requires discard")
	check(engine.end_turn(1, 0), "owned full-hand discard advances turn")
	var player_view: Dictionary = engine.view_for_side(0)
	check(player_view.players[1].hand.all(func(id: String) -> bool: return id.is_empty()), "opponent hand identity concealed")
	check(player_view.players[1].hand_cards.all(func(c: Dictionary) -> bool: return c.hidden and c.id == "" and not c.has("code")), "hand target backs reveal no hidden card")
	check(player_view.players.all(func(p: Dictionary) -> bool: return p.deck.all(func(id: String) -> bool: return id.is_empty()) and not p.has("deck_codes")), "private deck order never serialized")
	var mirror = Match.new()
	mirror.cards = engine.wire_catalog()
	mirror.receive_view(player_view)
	check(mirror.match_id == engine.match_id and mirror.players[0].quanta[6] == 3, "LAN mirror preserves Original state and result identity")
	engine.players[0].precognition = true
	check(engine.visible_player(1, 0).hand[0] != "", "earned precognition reveals opponent cards")
	engine.players[1].cloaked = true
	check(engine.visible_player(1, 0).hand[0] == "" and engine.visible_player(1, 0).creatures.is_empty(), "cloak conceals opponent hand and field")
	engine._emit_event({"type": "play", "side": 1, "card_id": "etg_v_1700", "private": true})
	check(not engine.visible_events(0).back().has("card_id") and engine.visible_events(1).back().card_id == "etg_v_1700", "private cloak flashes redact identities for other viewers")
	engine = fresh(repeated("etg_v_2202"), [12, 7])
	for i in 2:
		engine.end_turn(0, 0 if engine.players[0].hand.size() == 8 else -1)
		engine.end_turn(1, 0)
	check(engine.hand_card(0, 0).requires_target, "original Lightning requires a target")
	check(not engine.play(0, 0), "targeted spell cannot silently choose a target")
	check(engine.play(0, 0, 1, -1) and engine.players[1].hp == 95, "Original Lightning deals five through real action pipeline")
	check(engine.events.any(func(e: Dictionary) -> bool: return e.type == "ability_target" and e.source_kind == "spell" and e.target_kind == "player"), "targeted spells graph from the caster's player square to a player square")
	check(engine.players[0].quanta[12] == 0, "spell pays original two Aether cost")
	var previous: Array = engine.players.duplicate(true)
	previous[0].weapon = {"uid": 9001, "kind": "weapon", "element": 6}
	previous[1].creatures = [{"uid": 9002, "kind": "creature", "element": 7}]
	var event_start: int = engine.events.size()
	engine._record_observations([
		{"type": "attack", "cause": "attack", "source_side": 0, "side": 1, "source_uid": 9001, "uid": 2, "amount": 4},
		{"type": "attack", "cause": "attack", "source_side": 0, "side": 1, "source_uid": 9001, "uid": 9002, "amount": 3},
	], previous)
	var weapon_events: Array = engine.events.slice(event_start)
	check(weapon_events.size() == 2 and weapon_events[0].source_kind == "weapon" and weapon_events[0].target_kind == "player" and weapon_events[1].target_kind == "creature", "weapon attacks graph to player and creature endpoints")
	verify_action_reasons()
	engine = fresh()
	check(engine.concede(1) and engine.winner == -1, "Original inactive resignation waits for its turn")
	check(engine.end_turn(0) and engine.winner == 0, "upstream turn entry settles pending resignation")
	state_before = engine.state_hash
	check(not engine.concede(0) and not engine.end_turn(1) and state_before == engine.state_hash, "first terminal result remains immutable")
	engine = fresh()
	check(engine.disconnect_side(1) and engine.winner == 0, "administrative disconnect uses native terminal handling")
	engine = fresh()
	check(engine.sandbox_edit({"operation": "quanta", "side": 0, "element": 6, "value": 44})
		and engine.players[0].quanta[6] == 44, "sandbox quanta edit reaches authoritative native state")
	check(engine.sandbox_edit({"operation": "player", "side": 1, "hp": 321, "max_hp": 400,
		"poison": -3, "mark": 8, "mark_power": 7, "draw_power": 2, "turn": 1})
		and engine.players[1].hp == 321 and engine.players[1].max_hp == 400
		and engine.players[1].mark == 8 and engine.turn == 1, "sandbox identity editor changes live health and player rules")
	check(engine.sandbox_edit({"operation": "spawn", "side": 0, "zone": "creature", "slot": 9, "code": 1502}),
		"sandbox spawns a creature into an exact native field cell")
	var sandbox_creatures: Array = engine.players[0].creatures.filter(func(card: Dictionary) -> bool: return int(card.slot) == 9)
	var sandbox_uid: int = int(sandbox_creatures[0].uid) if not sandbox_creatures.is_empty() else -1
	check(engine.sandbox_edit({"operation": "edit_card", "uid": sandbox_uid, "attack": 77, "hp": 66,
		"max_hp": 88, "cast_cost": 0, "casts": 1, "abilities_code": 0})
		and engine.find_unit(0, sandbox_uid).attack == 77 and engine.find_unit(0, sandbox_uid).skills.is_empty(),
		"sandbox edits live card stats and clears its native ability set")
	check(engine.sandbox_edit({"operation": "remove", "uid": sandbox_uid})
		and engine.find_unit(0, sandbox_uid).is_empty()
		and bool(engine.get_meta("iconic_elements_sandbox_used", false)), "sandbox removes live cards and permanently marks the match")
	engine = fresh()
	engine.configure_level(catalog.level_definitions()[6])
	check(engine.players[1].max_hp == 200 and engine.players[1].mark_power == 3 and engine.players[1].draw_power == 2, "False God uses Original powers")
	check(engine.players[1].quanta[7] == 0, "difficulty rebuild retains original opening rules")
	check(engine.players[1].deck_power == 2 and engine.players[1].deck.size() + engine.players[1].hand.size() == 60, "False God doubles its source deck before drawing")
	engine = fresh()
	engine.configure_level(catalog.level_definitions()[4])
	check(engine.players[1].max_hp == 150 and engine.players[1].deck_power == 1 and engine.players[1].low_hand_draw and engine.players[1].deck.size() + engine.players[1].hand.size() == 30, "AI4 retains source deck once with conditional draws and 150 HP")
	for element in [1, 6, 12]:
		engine = Match.new()
		engine.start(catalog.cards, [catalog.starter_deck(element), catalog.starter_deck(7)], [element, 7], 203 + element)
		for i in 600:
			if engine.winner >= 0:
				break
			if not engine.ai_step():
				check(false, "Original AI returns validated action: " + engine.error)
				break
		check(engine.winner >= 0, "Original starter AI duel reaches result %d" % element)
	engine = fresh()
	var battle := Battle.new()
	battle.configure(catalog, engine)
	add_child(battle)
	await get_tree().process_frame
	await get_tree().process_frame
	check(battle._combat_log is CombatLogController and battle._hand_area.get_script() == preload("res://mods/iconic_elements/scripts/vertical_hand.gd"), "Original mode retains shared top bar with persistent classic hand")
	check(battle._hand_area.get_card_control(0) is Button and battle._hand_area.get_card_control(0).size.x == battle._hand_area.get_card_control(0).size.y, "Original resource uses a square hand tile")
	battle._sandbox.sandbox_mode = true
	battle._sandbox.open_quanta_editor(0)
	check(battle._sandbox.debug_menu_open
		and battle._sandbox._popup.find_child("QuantaEditorPip1", true, false) != null
		and battle._sandbox._popup.find_child("QuantaEditorMeter1", true, false) != null,
		"sandbox quanta editor enlarges the board's orb-and-progress presentation")
	battle._sandbox.close_debug_menu()
	await get_tree().process_frame
	battle._sandbox.open_hand_editor(1)
	check(battle._sandbox.debug_menu_open
		and battle._sandbox._popup.find_child("SandboxHandCard*", true, false) != null
		and battle._sandbox._popup.find_child("EditCardGear", true, false) != null
		and battle._sandbox._popup.find_child("RemoveCardX", true, false) != null
		and battle._sandbox._popup.find_child("AddCardPickerButton", true, false) != null,
		"sandbox hand editor shows authoritative card previews with corner edit/remove controls and card picker access")
	battle._sandbox.close_debug_menu()
	await get_tree().process_frame
	battle._sandbox.open_zone_editor(1, "permanent")
	check(battle._sandbox.debug_menu_open
		and battle._sandbox._popup.find_child("OpenZoneCardPicker", true, false) is Button
		and battle._sandbox._popup.find_children("*", "OptionButton", true, false).is_empty(),
		"sandbox permanent editor opens without synchronously constructing the full catalogue menu")
	battle._sandbox.close_debug_menu()
	await get_tree().process_frame
	battle._sandbox.open_card_picker(1, "hand")
	await get_tree().process_frame
	await get_tree().process_frame
	var sandbox_browser := battle._sandbox._popup.find_child("SandboxCardPicker", true, false) as CardBrowserController
	var sandbox_filters := battle._sandbox._popup.find_child("SandboxPickerFilters", true, false) as Control
	var sandbox_elements := battle._sandbox._popup.find_child("SandboxElementFilters", true, false) as GridContainer
	var bazaar_ordered := sandbox_browser != null
	if sandbox_browser != null:
		for index in range(1, sandbox_browser._visible_cards.size()):
			var prior_definition: CardDefinition = sandbox_browser._visible_cards[index - 1]
			var current_definition: CardDefinition = sandbox_browser._visible_cards[index]
			if current_definition.faction < prior_definition.faction \
					or (current_definition.faction == prior_definition.faction \
					and current_definition.card_name.to_lower() < prior_definition.card_name.to_lower()):
				bazaar_ordered = false
				break
	check(battle._sandbox.debug_menu_open
		and sandbox_browser != null and sandbox_filters != null and sandbox_filters.size.x <= 280
		and sandbox_elements != null and sandbox_elements.get_child_count() == 14
		and sandbox_browser._filter_bar_container != null and not sandbox_browser._filter_bar_container.visible
		and sandbox_browser._grouped and sandbox_browser._sort_field == "guild" and bazaar_ordered,
		"sandbox picker uses compact Iconic element/type filters at left and Bazaar element/name ordering")
	battle._sandbox.close_debug_menu()
	await get_tree().process_frame
	battle._sandbox.open_player_editor(0)
	var player_rule_dropdowns: Array[Node] = battle._sandbox._popup.find_children("*", "ThemedDropdown", true, false)
	check(battle._sandbox.debug_menu_open and battle.is_match_paused()
		and player_rule_dropdowns.size() == 1
		and (player_rule_dropdowns[0] as ThemedDropdown).theme_context == &"tcg_menu"
		and (player_rule_dropdowns[0] as OptionButton).get_item_id(1) == 1,
		"sandbox player/rules editor pauses local AI and keeps stable IDs in the themed selector")
	battle._sandbox.close_debug_menu()
	await get_tree().process_frame
	battle._sandbox.open_card_editor(0, int(engine.hand_card(0, 0).uid))
	var attack_field: SpinBox = battle._sandbox._popup.find_child("SandboxAttackField", true, false)
	var health_field: SpinBox = battle._sandbox._popup.find_child("SandboxHpField", true, false)
	var play_element: OptionButton = battle._sandbox._popup.find_child("SandboxPlayElement", true, false)
	var remove_card: Button = battle._sandbox._popup.find_child("SandboxRemoveCard", true, false)
	check(battle._sandbox.debug_menu_open and attack_field != null and health_field != null
		and attack_field.get_line_edit().get_theme_color("font_color") == battle._sandbox.ATTACK_RED
		and health_field.get_line_edit().get_theme_color("font_color") == battle._sandbox.HEALTH_GREEN
		and play_element is ThemedDropdown
		and (play_element as ThemedDropdown).theme_context == &"tcg_menu"
		and play_element.get_item_icon(1) != null and play_element.get_item_id(12) == 12
		and remove_card != null and remove_card.get_theme_color("font_color") == battle._sandbox.ATTACK_RED,
		"sandbox card editor color-codes combat stats, uses quanta-orb element choices, and styles removal as destructive")
	battle._sandbox.close_debug_menu()
	await get_tree().process_frame
	engine.play(0, 0)
	engine.end_turn(0)
	battle.refresh()
	var quanta_deadline := Time.get_ticks_msec() + 2000
	while battle._floating_quanta.size() < 2 and Time.get_ticks_msec() < quanta_deadline:
		await get_tree().process_frame
	check(battle._floating_quanta.size() == 2 and battle._floating_quanta.all(func(flash: Label) -> bool: return flash.text == "+1"), "native production animates the original resource and Mark")
	battle.refresh()
	await get_tree().process_frame
	await get_tree().process_frame
	check(battle._floating_quanta.size() == 2, "duplicate Original view does not replay resource gain")
	battle.queue_free()
	await get_tree().process_frame
	finish()

func verify_action_reasons() -> void:
	var engine = fresh(repeated("etg_v_2202"), [12, 7])
	var uid: int = engine.hand_card(0, 0).uid
	var before: int = engine.state_hash
	check(engine.action_unavailable_reason(0, uid) == "Insufficient Aether quanta: need 2, have 0.", "unaffordable spell explains exact element, required and available quanta")
	check(not engine.play(0, 0) and engine.error.contains("Insufficient Aether") and engine.state_hash == before, "rejected play exposes reason without mutating Original state")
	check(engine.action_unavailable_reason(1, int(engine.hand_card(1, 0).uid)) == "It is not your turn.", "inactive player gets turn explanation")
	var definitions: Dictionary = catalog.cards.duplicate(true)
	definitions.etg_v_1603.cost = 0
	definitions.etg_v_1603.cast_cost = 0
	definitions.etg_v_1603.mod_override = {"cost": 0, "cast_cost": 0}
	check(engine.start(definitions, [repeated("etg_v_1603"), repeated("etg_v_1700")], [6, 7], 31, 0), "zero-cost ability fixture starts through actual native overrides")
	check(engine.play(0, 0), "ability fixture creature enters field")
	if engine.players[0].creatures.is_empty():
		return
	uid = int(engine.players[0].creatures[0].uid)
	check(engine.action_unavailable_reason(0, uid) == "No activations remaining this turn.", "new creature exposes unavailable native cast count")
	engine.end_turn(0)
	engine.end_turn(1, 0)
	check(engine.action_unavailable_reason(0, uid).is_empty() and engine.activate(0, uid), "native turn refresh permits free activation")
	before = engine.state_hash
	check(not engine.activate(0, uid) and engine.error == "No activations remaining this turn." and engine.state_hash == before, "repeated native activation explains exhausted ability without spending resources")
	var mirror = Match.new()
	mirror.cards = engine.wire_catalog()
	mirror.receive_view(engine.view_for_side(0))
	var unit: Dictionary = mirror.find_unit(0, uid)
	unit.frozen = 2
	check(mirror.action_unavailable_reason(0, uid) == "Frozen for 2 more turns.", "peer-readable status explains frozen duration")
	unit.frozen = 0
	unit.delayed = 1
	check(mirror.action_unavailable_reason(0, uid) == "Delayed for 1 more turn.", "peer-readable status explains delay duration")
	unit.delayed = 0
	mirror.players[0].status.casts = 0
	mirror.hand_card(0, 0).can_activate = false
	check(mirror.action_unavailable_reason(0, int(mirror.hand_card(0, 0).uid)) == "Silenced: you cannot play cards this turn.", "peer-readable player cast status explains silence")

func finish() -> void:
	print("ICONIC ELEMENTS: %s (%d checks; %d core cards; %d failures)" % ["PASS" if failures == 0 else "FAIL", checks, catalog.cards.size(), failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
