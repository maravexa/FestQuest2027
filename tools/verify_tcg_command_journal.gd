extends Node
const Journal = preload("res://icons_tcg/scripts/persistence/tcg_command_journal.gd")
const Codec = preload("res://icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gd")
var failures := 0
func check(label: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1
func _ready() -> void:
	var root := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if root.is_empty() or not OS.get_user_data_dir().begins_with(root + "/"):
		AudioMgr.request_quit(1)
		return
	run.call_deferred()
func run() -> void:
	var path := "user://tcg-command-journal.json"
	var journal := Journal.new()
	if "--journal-read" in OS.get_cmdline_user_args():
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		var loaded: Dictionary = journal.replay(data.payload)
		check("fresh process replays whole tape", loaded.ok)
		if loaded.ok:
			check("fresh process terminal state matches", Journal.state_digest(Codec.new().snapshot_terminal(loaded.manager).state) == data.expected)
			loaded.manager.free()
		var specials: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("user://tcg-special-journal.json"))
		var recovered: Dictionary = journal.replay(specials.payload)
		check("fresh process special tape replays", recovered.ok)
		if recovered.ok:
			check("fresh process special state parity", Journal.state_digest(Codec.new().snapshot(recovered.manager).state) == specials.expected)
			recovered.manager.free()
	else:
		var factory := preload("res://tools/verify_tcg_match_checkpoint.gd").new()
		var manager: TCGMatchManager = factory.fixture()
		factory.free()
		var actor: TCGCardInstance = manager.board_state.player_front_row[2]
		var target: TCGCardInstance = manager.board_state.opponent_front_row[2]
		actor.mesmerized_by = null
		check("begin complete human checkpoint", journal.begin(manager).ok)
		check("rejected draw not recorded", not journal.capture_completed({"type": "paid_draw"}, manager).ok)
		var command := {"type": "stance", "actor": Journal.card_reference(manager, actor), "stance": Constants.Stance.ATTACK}
		manager.request_stance(true, actor, Constants.Stance.ATTACK)
		check("record stance", journal.capture_completed(command, manager).ok)
		command = {"type": "attack", "actor": Journal.card_reference(manager, actor), "target": Journal.card_reference(manager, target), "stance": Constants.Stance.ATTACK, "direction": 1}
		var rng := manager.board_state.match_rng.state
		manager.request_attack(actor, Constants.Stance.ATTACK, target, 1)
		check("attack consumed random stream", rng != manager.board_state.match_rng.state)
		check("record randomized attack", journal.capture_completed(command, manager).ok)
		manager.request_end_play_phase()
		check("record entire AI continuation", journal.capture_completed({"type": "end_turn"}, manager).ok)
		manager.concede(true)
		check("record terminal concession", journal.capture_completed({"type": "concede"}, manager).ok)
		var exported: Dictionary = journal.export_journal()
		check("only four accepted commands recorded", exported.payload.entries.size() == 4)
		var payload: Dictionary = JSON.parse_string(JSON.stringify(exported.payload, "", true, true))
		var replayed: Dictionary = journal.replay(payload)
		check("JSON command tape replays", replayed.ok)
		var expected := Journal.state_digest(Codec.new().snapshot_terminal(manager).state)
		if replayed.ok:
			check("full terminal state equivalence", Journal.state_digest(Codec.new().snapshot_terminal(replayed.manager).state) == expected)
			replayed.manager.free()
		for corruption: String in ["checksum", "unknown", "reference", "digest"]:
			var bad: Dictionary = payload.duplicate(true)
			match corruption:
				"checksum": bad.checksum = "wrong"
				"unknown": bad.entries[0].command.type = "execute_arbitrary_method"
				"reference": bad.entries[0].command.actor.definition = "wrong"
				"digest": bad.entries[0].digest = "wrong"
			if corruption != "checksum":
				bad.erase("checksum")
				bad.checksum = JSON.stringify(Journal._plain(bad), "", true, true).sha256_text()
			check("reject " + corruption, not journal.replay(bad).ok)
		check("failed replays never alter live state", Journal.state_digest(Codec.new().snapshot_terminal(manager).state) == expected)
		FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify({"payload": payload, "expected": expected}, "", true, true))
		manager.free()
		var timed_factory := preload("res://tools/verify_tcg_match_checkpoint.gd").new()
		var timed: TCGMatchManager = timed_factory.fixture()
		timed_factory.free()
		timed.turn_time_limit = 30.0
		check("timed journal accepts checkpoint", journal.begin(timed).ok)
		check("timed command without clock boundary rejected", not journal.capture_completed({"type": "paid_draw"}, timed).ok)
		timed.free()
	journal.close()
	if not "--journal-read" in OS.get_cmdline_user_args():
		test_specials()
		test_specialized_actions()
	print("TCG COMMAND JOURNAL: " + ("PASS" if failures == 0 else "FAIL"))
	AudioMgr.request_quit(0 if failures == 0 else 1)

func test_specials() -> void:
	var factory := preload("res://tools/verify_tcg_match_checkpoint.gd").new()
	var manager: TCGMatchManager = factory.fixture()
	factory.free()
	var board := manager.board_state
	var fallen := TCGCardInstance.create_from_definition(CardDatabase.get_card(&"tf_scraphopper"), true)
	board.bind_card(fallen)
	board.player_graveyard.append(fallen)
	var selected: Array[TCGCardInstance] = []
	for side: bool in [true, false]:
		var body := TCGCardInstance.create_from_definition(CardDatabase.get_card(&"tf_scraphopper"), side)
		board.bind_card(body)
		board.get_graveyard(side).append(body)
		selected.append(body)
	for id: StringName in [&"sl_special_necromancy", &"tf_special_regrowth", &"mg_special_ball_lightning"]:
		var special := TCGCardInstance.create_from_definition(CardDatabase.get_card(id), true)
		board.bind_card(special)
		board.player_hand.append(special)
	manager.active_spawn_points = 100
	var journal := Journal.new()
	check("special fixture accepted", journal.begin(manager).ok)
	var special: TCGCardInstance = board.player_hand[-2]
	var command := {"type": "special", "card": Journal.card_reference(manager, special), "target": null,
		"aux": {"kind": "card", "value": Journal.card_reference(manager, fallen)}}
	var malformed := command.duplicate(true)
	malformed.aux = {"kind": "cards", "value": [command.aux.value, command.aux.value]}
	check("duplicate selected identities rejected", not journal.capture_completed(malformed, manager).ok)
	malformed.aux = {"kind": "call", "value": "arbitrary_method"}
	check("unknown auxiliary union rejected", not journal.capture_completed(malformed, manager).ok)
	check("explicit Regrowth commits", manager.request_play_special(int(command.card.index), null, fallen))
	check("chosen graveyard identity raised", not board.player_graveyard.has(fallen) and not board.find_card_position(fallen).is_empty())
	check("record explicit graveyard choice", journal.capture_completed(command, manager).ok)
	special = board.player_hand[-1]
	var target: TCGCardInstance = board.opponent_front_row[2]
	command = {"type": "special", "card": Journal.card_reference(manager, special), "target": Journal.card_reference(manager, target), "aux": null}
	var revision := manager._state_revision
	check("targeted special commits", manager.request_play_special(int(command.card.index), target))
	check("special changed authoritative state", manager._state_revision > revision)
	check("record targeted area special", journal.capture_completed(command, manager).ok)
	special = board.player_hand[-1]
	var refs := []
	for body: TCGCardInstance in selected: refs.append(Journal.card_reference(manager, body))
	command = {"type": "special", "card": Journal.card_reference(manager, special), "target": null, "aux": {"kind": "cards", "value": refs}}
	check("explicit Necromancy list commits", manager.request_play_special(int(command.card.index), null, selected))
	check("both selected bodies raised under new ownership", selected.all(func(body: TCGCardInstance) -> bool: return body.owner_is_player and not board.find_card_position(body).is_empty()))
	check("record ordered multi-graveyard choices", journal.capture_completed(command, manager).ok)
	var payload: Dictionary = JSON.parse_string(JSON.stringify(journal.export_journal().payload, "", true, true))
	var replayed := journal.replay(payload)
	check("special JSON tape replays", replayed.ok)
	if replayed.ok:
		check("special full-state parity", Journal.state_digest(Codec.new().snapshot(replayed.manager).state) == Journal.state_digest(Codec.new().snapshot(manager).state))
		replayed.manager.free()
	var expected := Journal.state_digest(Codec.new().snapshot(manager).state)
	FileAccess.open("user://tcg-special-journal.json", FileAccess.WRITE).store_string(JSON.stringify({"payload": payload, "expected": expected}, "", true, true))
	var late: Dictionary = payload.duplicate(true)
	late.entries[-1].digest = "wrong"
	late.erase("checksum")
	late.checksum = JSON.stringify(Journal._plain(late), "", true, true).sha256_text()
	check("late divergent prefix never publishes partial state", not journal.replay(late).ok)
	check("late failure preserves live state", Journal.state_digest(Codec.new().snapshot(manager).state) == expected)
	journal.close()
	manager.free()

func test_specialized_actions() -> void:
	for kind: String in ["conjure", "recycle", "restless", "launch"]:
		var factory := preload("res://tools/verify_tcg_match_checkpoint.gd").new()
		var manager: TCGMatchManager = factory.fixture()
		factory.free()
		manager.active_spawn_points = 100
		# Leave hand capacity for recycling without changing the graph after journaling starts.
		while manager.board_state.player_hand.size() > 2:
			manager.board_state.player_deck.append(manager.board_state.player_hand.pop_back())
		var actor_id: StringName = {"conjure": &"mg_conjurer_michael", "recycle": &"sl_pirate_corsair", "restless": &"sl_skeleton_warrior", "launch": &"il_imperial_trebuchet"}[kind]
		var actor := TCGCardInstance.create_from_definition(CardDatabase.get_card(actor_id), true)
		manager.board_state.bind_card(actor)
		if kind == "restless": manager.board_state.player_graveyard.append(actor)
		else:
			manager.board_state.place_creature(actor, Constants.BoardRow.BACK if actor.definition.card_class == Constants.CardClass.ICON else Constants.BoardRow.FRONT, 0, true)
			actor.creature_state = Constants.CreatureState.AWAKE
			actor.prepare_for_combat()
		var command := {"type": kind, "actor": Journal.card_reference(manager, actor)}
		var chosen: TCGCardInstance
		var target: TCGCardInstance
		if kind in ["conjure", "recycle"]:
			chosen = TCGCardInstance.create_from_definition(CardDatabase.get_card(&"il_legion_recruit" if kind == "conjure" else &"il_imperial_armor"), false)
			manager.board_state.bind_card(chosen)
			manager.board_state.opponent_graveyard.append(chosen)
			command.merge({"stance": Constants.Stance.ATTACK if kind == "conjure" else Constants.Stance.DEFENSE, "source_side": false, "chosen": Journal.card_reference(manager, chosen)})
		elif kind == "launch":
			chosen = TCGCardInstance.create_from_definition(CardDatabase.get_card(&"il_legion_recruit"), true)
			manager.board_state.place_creature(chosen, Constants.BoardRow.FRONT, 1, true)
			chosen.creature_state = Constants.CreatureState.AWAKE
			chosen.prepare_for_combat()
			target = manager.board_state.opponent_front_row[2]
			target.stance = Constants.Stance.ATTACK
			command.merge({"stance": Constants.Stance.ATTACK, "sacrifice": Journal.card_reference(manager, chosen), "target": Journal.card_reference(manager, target)})
		var journal := Journal.new()
		check(kind + " baseline", journal.begin(manager).ok)
		var revision := manager._state_revision
		match kind:
			"conjure": manager.request_conjure_minion(actor, command.stance, false, chosen)
			"recycle": manager.request_recycle_gear(actor, command.stance, false, chosen)
			"restless": manager.request_restless_bones(actor)
			"launch":
				manager.request_launch_attack(actor, command.stance, chosen, target)
		check(kind + " real action committed", manager._state_revision > revision)
		check(kind + " verified capture", journal.capture_completed(command, manager).ok)
		var payload: Dictionary = JSON.parse_string(JSON.stringify(journal.export_journal().payload, "", true, true))
		var replayed := journal.replay(payload)
		check(kind + " JSON replay", replayed.ok)
		if replayed.ok:
			check(kind + " full-state parity", Journal.state_digest(Codec.new().snapshot(replayed.manager).state) == Journal.state_digest(Codec.new().snapshot(manager).state))
			replayed.manager.free()
		journal.close()
		manager.free()
