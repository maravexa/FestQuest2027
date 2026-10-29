extends Node
## Real Original moves exercise presentation and LAN privacy through the same Godot adapter.
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Match = preload("res://mods/iconic_elements/scripts/match.gd")
const Bridge = preload("res://mods/iconic_elements/scripts/network_bridge.gd")
var checks := 0
var failures := 0
var catalog = Catalog.new()

func _ready() -> void:
	run.call_deferred()

func check(condition: bool, message: String) -> bool:
	checks += 1
	if not condition:
		failures += 1
		push_error("IconicElements privacy: " + message)
	return condition

func repeated(id: String, count: int) -> Array:
	var result: Array = []
	result.resize(count)
	result.fill(id)
	return result

func index_of(engine: RefCounted, side: int, id: String) -> int:
	return engine.players[side].hand.find(id)

func pass_turn(engine: RefCounted) -> bool:
	var side: int = engine.turn
	var discard := -1
	if engine.players[side].hand.size() == 8:
		discard = index_of(engine, side, "etg_v_1600") if side == 0 else 0
		if discard < 0:
			discard = 0
	return check(engine.end_turn(side, discard), "native turn advances with an owned discard when needed: " + str(engine.error))

func fixture() -> RefCounted:
	var deck: Array = repeated("etg_v_1600", 18) + repeated("etg_v_2114", 6) + repeated("etg_v_1606", 6)
	for seed_value in range(1, 33):
		var engine = Match.new()
		if not engine.start(catalog.cards, [deck, repeated("etg_v_2011", 30)], [11, 10], seed_value, 0):
			check(false, "real native fixture starts: " + str(engine.error))
			return null
		var hand: Array = engine.players[0].hand
		if hand.count("etg_v_1600") < 2 or not hand.has("etg_v_2114") or not hand.has("etg_v_1606"):
			continue
		# Increase mark income through native initialization, without editing runtime state.
		for side in 2:
			var response: Dictionary = engine._backend.request({"cmd": "configure", "side": side, "mark_power": 10})
			if not check(response.get("ok", false), "native resource setup accepts original initialization parameters"):
				return null
			engine._adopt_state(response.state)
		return engine
	check(false, "bounded seed selection supplies original fixture cards")
	return null

func newer(events: Array, watermark: int, kind: String) -> Array:
	return events.filter(func(event: Dictionary) -> bool: return int(event.get("id", 0)) > watermark and str(event.get("type", "")) == kind)

func concealed_hand(player: Dictionary) -> bool:
	return player.hand.all(func(id: String) -> bool: return id.is_empty()) and player.hand_cards.all(func(card: Dictionary) -> bool: return card.get("hidden", false) and not card.has("code") and not card.has("art_source_id"))

func run() -> void:
	catalog.rebuild(CardDatabase.get_all_cards())
	if not check(catalog.error.is_empty(), "Original native catalogue is available"):
		finish()
		return
	var engine := fixture()
	if engine == null:
		finish()
		return
	for i in 2:
		if not check(engine.play(0, index_of(engine, 0, "etg_v_1600")), "actual original Fire pillar plays"):
			finish()
			return
	var pillar_uid: int = engine.players[0].pillars[0].uid
	for i in 3:
		if not pass_turn(engine):
			finish()
			return
	# Side 1 now has Time quanta from its first turn and can cast real Precognition.
	if not check(engine.play(1, index_of(engine, 1, "etg_v_2011")), "native Precognition resolves"):
		finish()
		return
	check(engine.players[1].precognition, "native effect grants Precognition status")
	check(engine.view_for_side(1).players[0].hand == engine.players[0].hand, "earned Precognition reveals the other player's exact hand")
	check(concealed_hand(engine.view_for_side(-1).players[0]), "spectator gains no Precognition privilege")
	if not pass_turn(engine) or not check(engine.play(0, index_of(engine, 0, "etg_v_2114")), "native Cloak resolves"):
		finish()
		return
	check(engine.players[0].cloaked and engine.players[1].precognition, "actual Cloak overlaps the earned Precognition window")
	var hidden_view: Dictionary = engine.view_for_side(1)
	check(concealed_hand(hidden_view.players[0]), "Cloak conceals identity even from a player with Precognition")
	check(hidden_view.players[0].pillars.size() == 1 and "cloak" in hidden_view.players[0].pillars[0].flags, "Cloak itself is visible while resource permanents are concealed")
	check(not hidden_view.get("damage_forecasts", {}).has("0"), "Cloak does not leak hidden attack totals through the LAN forecast")
	var owner_view: Dictionary = engine.view_for_side(0)
	check(owner_view.players[0].pillars.size() == 2, "owner keeps the actual hidden field")
	var remote_copy := Match.new()
	remote_copy.receive_view(owner_view)
	check(remote_copy.damage_forecast(0) == owner_view.damage_forecasts["0"]
		and remote_copy.damage_forecast(1) == owner_view.damage_forecasts["1"],
		"a LAN receiver retains both host-resolved damage forecasts without a local native engine")
	var cloak_uid: int = hidden_view.players[0].pillars[0].uid
	var before_resources: int = engine.event_sequence
	if not pass_turn(engine):
		finish()
		return
	var own_resources := newer(engine.visible_events(0), before_resources, "quanta")
	check(own_resources.any(func(event: Dictionary) -> bool: return int(event.get("uid", -1)) == pillar_uid and int(event.get("amount", 0)) == 2), "owner receives actual stacked-pillar production")
	for viewer in [1, -1]:
		var resource_events := newer(engine.visible_events(viewer), before_resources, "quanta")
		check(resource_events.all(func(event: Dictionary) -> bool: return bool(event.get("hidden", false)) and not event.has("uid") and not event.has("element") and not event.has("amount")), "hidden source resource effects reveal no UID or production detail to viewer %d" % viewer)
	if not pass_turn(engine):
		finish()
		return
	var before_removal: int = engine.event_sequence
	if not check(engine.play(0, index_of(engine, 0, "etg_v_1606"), 0, cloak_uid), "native Deflagration destroys the last owned Cloak"):
		finish()
		return
	check(not engine.players[0].cloaked, "native Cloak is actually removed")
	var owner_removals := newer(engine.visible_events(0), before_removal, "remove")
	check(owner_removals.size() == 1 and int(owner_removals[0].target_uid) == cloak_uid,
		"native destruction reports the exact removed permanent UID")
	for viewer in [1, -1]:
		var view: Dictionary = engine.view_for_side(viewer)
		check(not str(view.log.back()).contains("Deflagration"), "cloak removal action log uses pre-action secrecy for viewer %d" % viewer)
		check(not view.get("log_refs", {}).has(engine.log_offset + engine.log.size() - 1), "cloak removal log includes no hidden card-art reference for viewer %d" % viewer)
		var plays := newer(view.events, before_removal, "play")
		check(plays.is_empty() or plays.all(func(event: Dictionary) -> bool: return bool(event.get("hidden", false)) and not event.has("card_id")), "cloak removal play identity stays private for viewer %d" % viewer)
		var removals := newer(view.events, before_removal, "remove")
		check(removals.size() == 1 and bool(removals[0].get("hidden", false))
			and not removals[0].has("target_uid"),
			"hidden permanent removal reveals neither identity nor UID to viewer %d" % viewer)
		var resources := newer(view.events, before_resources, "quanta").filter(
			func(event: Dictionary) -> bool: return int(event.get("side", -1)) == 0)
		check(resources.all(func(event: Dictionary) -> bool: return bool(event.get("hidden", false)) and not event.has("uid") and not event.has("element") and not event.has("amount")), "historical hidden resource effects remain private after Cloak ends for viewer %d" % viewer)
	check(newer(engine.visible_events(0), before_removal, "play").any(func(event: Dictionary) -> bool: return event.get("card_id", "") == "etg_v_1606"), "owner still receives its cloak removal card flash")
	var bridge := Bridge.new()
	bridge.catalog = catalog
	bridge._build_allowed_ids()
	var baseline: Dictionary = engine.view_for_side(-1)
	var definitions: Dictionary = engine.wire_catalog()
	check(bridge.valid_snapshot_cards(baseline, definitions), "real sanitized Original spectator snapshot validates")
	var generalized: Dictionary = baseline.duplicate(true)
	generalized.events.append({"id": 32000, "type": "ability_target", "side": 0,
		"source_side": 0, "target_side": 1, "source_uid": 32000, "target_uid": 2,
		"source_kind": "spell", "target_kind": "player", "source_element": 7,
		"cast_cost": 0, "cast_element": 0, "damage": 0, "element": 7})
	generalized.events.append({"id": 32001, "type": "health_change", "side": 1,
		"target_side": 1, "target_uid": 2, "target_kind": "player", "amount": 2, "cause": "poison"})
	check(bridge.valid_snapshot_cards(generalized, definitions), "LAN accepts player-square spell interactions and observed healing")
	for field: String in ["code", "art_source_id", "description", "name", "kind", "uid"]:
		var malformed: Dictionary = baseline.duplicate(true)
		var hidden: Dictionary = malformed.players[0].hand_cards[0]
		hidden[field] = {"code": 7000, "art_source_id": "forbidden_s27_art", "description": "Deflagration", "name": "Deflagration", "kind": "creature", "uid": "7"}[field]
		check(not bridge.valid_snapshot_cards(malformed, definitions), "opaque hand back rejects leaked/malformed " + field)
	bridge.free()
	verify_native_observations()
	finish()

func verify_native_observations() -> void:
	for paid: bool in [false, true]:
		var definitions: Dictionary = catalog.cards.duplicate(true)
		for id: String in ["etg_v_1307", "etg_v_1603"]:
			var changes := {"cost": 0, "attack": 0, "hp": 10 if id == "etg_v_1307" else 1, "cast_cost": 1 if paid else 0, "cast_element": 6}
			definitions[id].merge(changes, true)
			definitions[id]["mod_override"] = changes
		var engine := Match.new()
		if not check(engine.start(definitions, [repeated("etg_v_1307", 30), repeated("etg_v_1603", 30)], [6, 6], 29, 0), "native observation fixture starts"):
			continue
		check(engine.play(0, 0), "Otyugh enters the native field")
		pass_turn(engine)
		check(engine.play(1, 0), "native victim enters the field")
		pass_turn(engine)
		var source: int = engine.players[0].creatures[0].uid
		var target: int = engine.players[1].creatures[0].uid
		var before: int = engine.event_sequence
		check(engine.activate(0, source, 1, target), "actual native Devour activation resolves")
		check(engine.players[1].creatures.is_empty(), "Devour caused an actual native death")
		var traces := newer(engine.visible_events(-1), before, "ability_target")
		check(traces.size() == 1 and traces[0].source_uid == source and traces[0].target_uid == target and traces[0].element == (6 if paid else 3), "creature ability event carries native UIDs and paid/free element selection")
		check(engine.log.any(func(line: String) -> bool: return line == "Fire Spirit dies from Otyugh's Devour."), "real creature death log attributes the exact native ability source")
		var bridge := Bridge.new()
		bridge.catalog = catalog
		bridge._build_allowed_ids()
		var snapshot: Dictionary = engine.view_for_side(-1)
		check(bridge.valid_snapshot_cards(snapshot, engine.wire_catalog()), "public native targeted ability validates for LAN")
		var bad := snapshot.duplicate(true)
		for event: Dictionary in bad.events:
			if event.get("type") == "ability_target":
				event.element = 99
		check(not bridge.valid_snapshot_cards(bad, engine.wire_catalog()), "LAN rejects malformed ability color metadata")
		var observations: Array = engine._backend.request({"cmd": "state"}).state.observations
		var previous: Array = engine.players.duplicate(true)
		previous[0].cloaked = true
		previous[1].cloaked = true
		before = engine.event_sequence
		engine._record_observations(observations, previous)
		check(engine.log.back() == "A cloaked creature dies from an ability." and engine.log_card_references(engine.log.size() - 1).is_empty(), "hidden death/source identities never enter public prose or illustration refs")
		for viewer: int in [-1, 0, 1]:
			var hidden := newer(engine.visible_events(viewer), before, "ability_target")
			check(hidden.size() == 1 and hidden[0].get("hidden", false) and hidden[0].size() == 4, "two cloaked owners expose no cross-owner tracer identity")
		for hidden_side in [0, 1]:
			var contribution_previous: Array = engine.players.duplicate(true)
			contribution_previous[hidden_side].cloaked = true
			before = engine.event_sequence
			engine._record_observations([{"type":"contributor", "source_side":0, "side":1, "source_code":2106, "source_uid":9001, "uid":9002, "presentation_id":"privacy:contributor", "contribution_direction":"source_to_recipient"}], contribution_previous)
			for viewer in [-1, 0, 1]:
				var contributions := newer(engine.visible_events(viewer), before, "contributor")
				check(contributions.size()==1 and (viewer==hidden_side or (contributions[0].get("hidden",false) and not contributions[0].has("target_uid"))), "cross-owner contributor obeys both identity boundaries")
		bridge.free()

func finish() -> void:
	print("ICONIC ELEMENTS PRIVACY: %s (%d checks; %d failures)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
