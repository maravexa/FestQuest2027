extends Node
const AV = preload("res://mods/iconic_elements/scripts/semantic_av.gd")
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Match = preload("res://mods/iconic_elements/scripts/match.gd")
const Battle = preload("res://mods/iconic_elements/scripts/battle_view.gd")
const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
var checks := 0
var failures := 0
var heard: Array[String] = []
var played_hashes: Array[String] = []
var capture := AudioEffectCapture.new()
func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("Private match audio: " + label)
func _ready() -> void:
	if not Guard.require_isolated("Private match audio"):
		AudioMgr.request_quit(2)
		return
	run.call_deferred()
func started(id: StringName, stream: AudioStream, voice: AudioStreamPlayer) -> void:
	heard.append(str(id))
	check(voice.playing and voice.stream == stream, "real AudioStreamPlayer starts " + str(id))
	if stream is AudioStreamMP3:
		var hash := HashingContext.new()
		hash.start(HashingContext.HASH_SHA256)
		hash.update(stream.data)
		played_hashes.append(hash.finish().hex_encode())
	elif stream is AudioStreamWAV:
		check(stream.has_meta("original_placement") and not stream.data.is_empty(), "placement PCM retains source provenance")
		played_hashes.append(str(stream.get_meta("original_sha256", "")))
func run() -> void:
	check(AV.private_enabled(), "packaged private feature automatically active")
	AudioMgr.sfx_started.connect(started)
	var phase := OS.get_environment("ICONIC_MATCH_TEST_PHASE")
	var sfx_bus := AudioServer.get_bus_index("SFX")
	if phase == "upgrade":
		check(AudioServer.is_bus_mute(sfx_bus), "upgrade preserves deliberate saved mute")
		check(FileAccess.file_exists("user://private_audio_old_disabled"), "upgrade reused prior disposable state")
	AudioMgr.set_muted(&"sfx", false)
	AudioMgr.set_volume(&"sfx", 0.8)
	capture.buffer_length = 10.0
	AudioServer.add_bus_effect(sfx_bus, capture)
	var catalog := Catalog.new()
	catalog.rebuild(CardDatabase.get_all_cards())
	var deck: Array = []
	deck.resize(40)
	deck.fill("etg_v_1600")
	for side: int in [0, 1]:
		for scenario: Array in [["Poison", ["38"], 1-side], ["Parallel Universe", ["2427"], side], ["Reverse Time", ["200", "2397"], side], ["Adrenaline", ["2489"], side], ["Ice Bolt", ["2412", "2413"], 1-side], ["Fire Bolt", ["2412"], 1-side], ["Drain Life", ["38"], 1-side], ["Nova", ["40"], side]]:
			var card := {}
			for entry: Dictionary in catalog.cards.values():
				if entry.get("name", "") == scenario[0] and str(entry.get("id", "")).begins_with("etg_v_") and int(entry.get("code", 0)) < 3000:
					card = entry
					break
			check(not card.is_empty(), "catalogue original " + str(scenario[0]))
			if card.is_empty():
				continue
			var model := Match.new()
			check(model.start(catalog.cards, [deck, deck], [6, 6], 97, side), "native match starts")
			var target_side := int(scenario[2])
			check(model.sandbox_edit({"operation":"spawn", "side":target_side, "zone":"creature", "slot":0, "code":1101}), "controlled target setup")
			check(model.sandbox_edit({"operation":"spawn", "side":side, "zone":"hand", "code":int(str(card.id).trim_prefix("etg_v_"))}), "controlled hand setup")
			var index: int = model.players[side].hand_cards.size()-1
			var source: Dictionary = model.hand_card(side,index)
			if int(source.cost) > 0:
				check(model.sandbox_edit({"operation":"quanta", "side":side, "element":int(source.cost_element), "value":75}), "pay actual cost")
			var target: int = target_side+1 if scenario[0] == "Poison" else int(model.players[target_side].creatures[0].uid)
			var board := Battle.new()
			board.configure(catalog, model, side, true)
			add_child(board)
			await get_tree().process_frame
			await board.wait_for_presentations()
			capture.clear_buffer()
			heard.clear()
			played_hashes.clear()
			AudioMgr._last_played_ms.clear()
			check(model.play(side,index) if scenario[0] in ["Poison", "Nova"] else model.play(side,index,target_side,target), "real legal native cast " + str(scenario[0]))
			board.refresh()
			await get_tree().process_frame
			await board.wait_for_presentations()
			# Audio tails intentionally outlive causal completion; capture the authored
			# delayed Ice Bolt cue and Nova onset before destroying this match owner.
			await get_tree().create_timer(1.0).timeout
			if scenario[0] == "Nova":
				check(heard.size() == 12, "Nova retains exactly twelve authored voices with no enhancement duplicate")
			for id: String in scenario[1]:
				check(heard.has("elements_private/"+id), "match route " + str(scenario[0]) + " -> " + id)
				check(played_hashes.has(AV.HASHES.SHA256[id]), "voice carries original fingerprint " + id)
			var pcm := capture.get_buffer(capture.get_frames_available())
			var nonzero := false
			for sample: Vector2 in pcm:
				if sample.length_squared() > 0.00000001:
					nonzero = true
					break
			check(nonzero, "actual match SFX bus emits nonzero PCM")
			if str(scenario[0]) == "Parallel Universe":
				check(heard.count("elements_private/2427") == 2, "Parallel source and admitted copy each sound once")
			check(heard.all(func(id): return id.begins_with("elements_private/")), "no generic match sounds")
			var count := heard.size()
			AudioMgr.play_sfx(&"attack_magic")
			AudioMgr.play_sfx(&"ui_click")
			check(heard.size() == count, "shared presenter/button fallback blocked in private match")
			print("MATCH AUDIO ", scenario[0], " seat=",side," heard=",heard," hashes=",played_hashes," captured_frames=",pcm.size()," nonzero=",nonzero)
			board.queue_free()
			await get_tree().process_frame
	AudioServer.remove_bus_effect(sfx_bus, AudioServer.get_bus_effect_count(sfx_bus)-1)
	AudioMgr.sfx_started.disconnect(started)
	if phase == "fresh":
		AudioMgr.set_muted(&"sfx", true)
		var marker := FileAccess.open("user://private_audio_old_disabled", FileAccess.WRITE)
		marker.store_string("legacy private enable was never requested")
	print("PRIVATE MATCH AUDIO: %d checks; %d failures; driver=%s" % [checks,failures,AudioServer.get_driver_name()])
	AudioMgr.request_quit(0 if failures == 0 else 1)
