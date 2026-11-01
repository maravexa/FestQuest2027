extends Node
const Bundle = preload("res://mods/iconic_elements/scripts/private_audio_bundle.gd")
const AudioPanel = preload("res://mods/iconic_elements/scripts/private_audio_panel.gd")
const AV = preload("res://mods/iconic_elements/scripts/semantic_av.gd")
const Match = preload("res://mods/iconic_elements/scripts/match.gd")
const Battle = preload("res://mods/iconic_elements/scripts/battle_view.gd")
const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Quality = preload("res://shared/vfx/particle_quality.gd")
var failures := 0
var checks := 0
func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("Semantic AV: " + label)
func _ready() -> void:
	if not Guard.require_isolated("Semantic AV"):
		AudioMgr.request_quit(2)
		return
	run.call_deferred()
func run() -> void:
	verify_bundle()
	for pair: Array in [["37","holylight"],["37","mitosisspell"],["40","gpullspell"],["34","swave"],["34","snipe"],["40","antimatter"],["2475","deadalive"]]:
		check(not AV.placement_for(pair[0],pair[1]).is_empty(),"native alias retains placement " + pair[1])
	for side: int in [0, 1]:
		var model = Match.new()
		model.players = [{"cloaked": false, "pillars": []}, {"cloaked": false, "pillars": []}]
		var observations: Array = []
		for kind: String in ["poison_applied", "neuro_applied", "poison_applied", "neuro_applied", "cure"]:
			observations.append({"type": kind, "side": side, "uid": side+1, "amount": 1,
				"source_side": 1-side, "source_uid": 12, "presentation_id": "1:2"})
		model._record_observations(observations, model.players.duplicate(true))
		check(model.events.size() == 5, "reapplication events are not collapsed")
		check(model.events.map(func(e): return e.semantic) == ["poison_applied", "neuro_applied", "poison_applied", "neuro_applied", "cure"], "causal status order retained")
		check(model.events.all(func(e): return e.target_side == side and e.target_kind == "player" and e.presentation_id == "1:2"), "target seat and causal group retained")
		var previous: Array = model.players.duplicate(true)
		model.players[side].pillars = [{"uid": 55, "id": "etg_v_2106", "name": "Nightfall"}]
		model._record_aura_av(previous)
		check(model.events[-1].semantic == "aura_added", "aura placement boundary")
		previous = model.players.duplicate(true)
		model.players[side].pillars = []
		model._record_aura_av(previous)
		check(model.events[-1].semantic == "aura_removed", "aura withdrawal boundary")
		model.events.clear()
		model.players[side].cloaked = true
		model._record_observations(observations, model.players.duplicate(true))
		check(model.visible_events(1-side).all(func(e): return e.get("hidden", false) and not e.has("semantic") and not e.has("target_uid")), "status particles do not reveal cloaked targets")
		model.events.clear()
		model.players[side].cloaked = false
		model.players[1-side].cloaked = true
		model._record_observations(observations, model.players.duplicate(true))
		check(model.events.all(func(e): return e.source_uid == -1 and e.source_code == 0 and e.source_card_id == ""), "public status does not disclose cloaked source")
	for pair: Array in [["poison_applied","38"],["cure","200"],["death","2475"]]:
		check(AV.cue({"type": "semantic_av", "semantic": pair[0]}).original == pair[1], "evidenced original ID " + str(pair[0]))
	check(AV.cue({"type":"health_change","amount":2,"target_kind":"player"}).original == "2699", "avatar heal mapping")
	check(AV.cue({"type":"health_change","amount":2,"target_kind":"creature"}).original == "", "original creature life timeline is silent")
	check(AV.cue({"type":"quanta"}).sound == "", "no invented original quanta sound")
	check(AV.original_ids({"type":"ability_used"}, {"skills":[{"event":"cast","skills":[{"id":"nova"}]}]}) == ["40"], "untargeted catalogue-array cast route")
	check(AV.original_ids({"type":"ability_target","ability_name":"Ice Bolt"}) == ["2412","2413"], "native display-name shared Ice Bolt clips")
	check(AV.original_ids({"type":"ability_target","ability_name":"Reverse Time"}) == ["2441"], "requested slow ticking cue for Reverse Time")
	check(AV.original_ids({"type":"ability_target","ability_name":"Unmapped"}).is_empty(), "unknown original cue is not a generic replacement")
	check(AV.cue({"type":"replace"}).original == "", "replacement remains explicit remaster cue")
	check(AV.external_root_allowed("/private/sounds", "", "/profiles"), "empty packed resource root is not a universal prefix")
	check(not AV.external_root_allowed("/repo/sounds", "/repo", "/profiles"), "repository bundle rejected")
	check(not AV.external_root_allowed("/profiles/sounds", "/repo", "/profiles"), "profile bundle rejected")
	check(not AV.external_root_allowed("relative/sounds", "/repo", "/profiles"), "relative bundle rejected")
	var poison := {"type":"semantic_av","semantic":"poison_applied"}
	var key := &"elements_private/38" if AV.original_stream("38") != null else &"attack_poison"
	var emitted: Array = []
	var listener := func(id: StringName, _stream: AudioStream, _voice: AudioStreamPlayer) -> void:
		if id == key: emitted.append(id)
	AudioMgr.sfx_started.connect(listener)
	AudioMgr._last_played_ms.erase(key)
	AV.play(poison, {"sound_effect_id":"__none__"})
	check(not AudioMgr._last_played_ms.has(key), "explicit card silence")
	AV.play(poison)
	var first := int(AudioMgr._last_played_ms.get(key, -1))
	AV.play(poison)
	# Original placements preserve overlapping voices; only generic fallback
	# uses the repeat guard. Millisecond equality does not prove coalescing.
	check(first >= 0 and emitted.size() == (2 if str(key).begins_with("elements_private/") else 1),
		"private repeats preserve voices; generic repeats coalesce")
	AudioMgr._last_played_ms[key] = Time.get_ticks_msec() - 51
	AV.play(poison)
	check(emitted.size() == (3 if str(key).begins_with("elements_private/") else 2), "later repeat admitted")
	AudioMgr.sfx_started.disconnect(listener)
	AudioMgr.set_muted(&"sfx", true)
	AV.play(poison)
	check(AudioServer.is_bus_mute(AudioServer.get_bus_index("SFX")), "SFX mute applies to private and fallback players")
	AudioMgr.set_muted(&"sfx", false)
	AudioMgr.set_volume(&"sfx", 0.0)
	AV.play(poison)
	check(AudioServer.is_bus_mute(AudioServer.get_bus_index("SFX")), "zero volume silences bus")
	AudioMgr.set_volume(&"sfx", 0.8)
	AudioMgr.set_muted(&"master", true)
	AV.play(poison)
	check(AudioServer.is_bus_mute(AudioServer.get_bus_index("Master")), "master mute")
	AudioMgr.set_muted(&"master", false)
	var battle := Battle.new()
	battle.engine = Match.new()
	var overlay := AttackArrowsOverlay.new()
	overlay.set_particle_quality_game(&"iconic_elements")
	add_child(overlay)
	battle._ability_tracers = overlay
	var at := poison.duplicate()
	at["target_position"] = Vector2(100, 100)
	MiniGameSettings.set_video(&"iconic_elements", &"particle_quality", 0)
	battle._present_semantic_av(at)
	check(not Quality.enabled(&"iconic_elements") and overlay._particle_effects.is_empty(), "particles off suppresses actual emitter")
	MiniGameSettings.set_video(&"iconic_elements", &"particle_quality", 3)
	battle._present_semantic_av(at)
	check(Quality.enabled(&"iconic_elements") and overlay._particle_effects.size() == 1, "player application spawns one emitter")
	battle._timeline.free() # Test never mounts Battle, so it owns this unattached child.
	battle.free()
	overlay.queue_free()
	AudioMgr._last_played_ms.erase(&"ui_confirm")
	AV.play(poison, {"sound_effect_id":"ui_confirm"})
	check(AudioMgr._last_played_ms.has(&"ui_confirm") == not AV.private_enabled(), "generic authored override is public-only")
	if AV.private_enabled():
		var decoded := 0
		for id: String in AV.HASHES.SHA256:
			var stream := AV.original_stream(id)
			check(stream != null and stream.get_length() > 0, "private fingerprint/decoder " + id)
			if stream != null:
				var playback := stream.instantiate_playback()
				playback.start()
				var samples := playback.mix_audio(1.0, 8192)
				check(samples.size() > 0 and samples.to_byte_array().size() > 0, "PCM decode " + id)
				playback.stop()
				decoded += 1
		print("PRIVATE MP3 DECODE: ", decoded, "; driver=", AudioServer.get_driver_name())
	else:
		check(AV.original_stream("38") == null, "default run cannot load originals")
	await get_tree().process_frame
	print("SEMANTIC AV: %s (%d checks; %d failures)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)

func verify_bundle() -> void:
	check(Bundle.available(), "development build permits private audio")
	check(not Bundle.export_requested(PackedStringArray(), "1"), "public export cannot request bundle injection")
	check(not Bundle.export_requested(PackedStringArray(["private_elements_audio"]), "1"), "legacy private feature cannot embed")
	check(not Bundle.export_requested(PackedStringArray(["private_elements_audio", "private_elements_audio_bundled"]), ""), "private tags alone cannot embed")
	check(Bundle.export_requested(PackedStringArray(["private_elements_audio", "private_elements_audio_bundled"]), "1"), "explicit private export can embed")
	if Bundle.bundled_enabled():
		check(OS.get_environment("ICONIC_PRIVATE_AUDIO").is_empty() and not Bundle.enabled(), "bundled playback needs no environment or saved opt-in")
		check(AV.original_stream("38") != null, "bundled effect active on first launch")
	else:
		check(Bundle.bundled_clip("38").is_empty(), "ordinary runtime rejects packaged sounds")
	check(not Bundle.enabled(), "fresh profile defaults off")
	check(Bundle.validate("{}".to_utf8_buffer()).has("error"), "foreign JSON rejected")
	check(Bundle.validate(JSON.stringify({"format": Bundle.FORMAT, "clips": {}}).to_utf8_buffer()).has("error"), "incomplete bundle rejected")
	var forged := {}
	for id: String in AV.HASHES.SHA256:
		forged[id] = Marshalls.raw_to_base64("fake".to_utf8_buffer())
	check(Bundle.validate(JSON.stringify({"format": Bundle.FORMAT, "clips": forged}).to_utf8_buffer()).has("error"), "wrong clip hashes rejected")
	var too_large := PackedByteArray()
	too_large.resize(Bundle.MAX_BYTES + 1)
	check(Bundle.validate(too_large).has("error"), "oversized bundle rejected")
	check(not Bundle.set_enabled(true).is_empty(), "cannot enable without verified bundle")
	var panel := AudioPanel.new()
	add_child(panel)
	check(panel._picker.use_native_dialog and panel._picker.access == FileDialog.ACCESS_FILESYSTEM, "native scoped picker configured")
	panel.queue_free()
	var path := OS.get_environment("ICONIC_PRIVATE_IMPORT_BUNDLE")
	if not path.is_empty():
		check(Bundle.import_path(path).is_empty(), "valid import")
		check(not Bundle.enabled() and Bundle.clip("38").is_empty(), "import alone does not enable")
		check(Bundle.set_enabled(true).is_empty(), "explicit opt-in")
		check(not Bundle.clip("38").is_empty(), "enabled clip available")
		Bundle._clips.clear()
		check(not Bundle.clip("38").is_empty(), "persisted bundle reload and revalidation")
		var original_hash := FileAccess.get_sha256(Bundle.STORE)
		var invalid := FileAccess.open("user://invalid-bundle.json", FileAccess.WRITE)
		invalid.store_string("{}")
		invalid.close()
		check(not Bundle.import_path("user://invalid-bundle.json").is_empty(), "invalid replacement rejected")
		check(FileAccess.get_sha256(Bundle.STORE) == original_hash, "failed import preserves existing bundle")
		check(Bundle.set_enabled(false).is_empty() and Bundle.clip("38").is_empty(), "disable stops imported playback")
		check(FileAccess.file_exists(Bundle.STORE), "disable retains imported data")
