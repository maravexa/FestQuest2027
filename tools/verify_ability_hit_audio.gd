extends Node

var failures := 0
var heard: Array[StringName] = []

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		push_error("Ability audio check requires disposable contract-runner profile")
		AudioMgr.request_quit(2)
		return
	AudioMgr.sfx_started.connect(func(id: StringName, _stream: AudioStream, _voice: AudioStreamPlayer): heard.append(id))
	var card := TCGCardInstance.new()
	card.definition = CardDefinition.new()
	card.definition.attack_ability = CardAbility.new()
	var presenter := BattleAudioPresenter.new(null)
	var ability := card.definition.attack_ability
	for id: StringName in [&"", &"missing_fixture_sound", &"cc0_missing_fixture_sound", &"ui_confirm", &"__none__"]:
		await get_tree().create_timer(0.06).timeout
		heard.clear()
		ability.sound_effect_id = id
		presenter._play_authored_hit(card, Constants.ElementType.FIRE)
		var expected: Array = [] if id == &"__none__" else ([&"ui_confirm"] if id == &"ui_confirm" else [&"attack_fire"])
		check(heard == expected, "Live hit policy: " + str(id))
	var overlay := AttackArrowsOverlay.new()
	add_child(overlay)
	for id: StringName in [&"cc0_entropy_attack_impact", &"cc0_missing_remote_sound", &"__none__"]:
		await get_tree().create_timer(0.06).timeout
		heard.clear()
		ability.sound_effect_id = id
		if id == &"cc0_entropy_attack_impact":
			check(AudioMgr.hit_sound_uses_arrival(id), "Registered CC0 hit retains arrival scheduling")
			presenter._play_authored_hit(card, Constants.ElementType.FIRE)
			check(heard.is_empty(), "Registered CC0 hit does not play at mutation")
		var request := AttackArrowsOverlay.FlashRequest.new(Vector2.ZERO, Vector2(40, 0), 2, Constants.ElementType.FIRE)
		request.tracer_particle_id = &"__none__"
		request.impact_particle_id = &"__none__"
		request.sound_effect_id = id
		request.authored_audio_at_impact = true
		overlay.add_flash_request(request)
		check(heard.is_empty(), "Arrival audio waits for arrival: " + str(id))
		request.emit_arrived()
		request.emit_arrived()
		var expected: Array = [] if id == &"__none__" else ([id] if id == &"cc0_entropy_attack_impact" else [&"attack_fire"])
		check(heard == expected, "Arrival plays exactly one authored/fallback hit: " + str(id))
	check(not AudioMgr.hit_sound_uses_arrival(&"cc0_missing_fixture_sound"), "Missing CC0 hit uses live fallback")
	overlay.queue_free()
	await get_tree().process_frame
	print("ABILITY HIT AUDIO: PASS (0 failures)" if failures == 0 else "ABILITY HIT AUDIO: FAIL")
	AudioMgr.request_quit(1 if failures else 0)
