## Bounded TD foundation presentation contract; requires disposable user data.
extends Node

const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Presentation = preload("res://icons_td/scripts/render/td_authored_presentation.gd")
const Library = preload("res://shared/util/particle_preset_library.gd")
const Defaults = preload("res://shared/vfx/element_particle_defaults.gd")
const Beam = preload("res://shared/vfx/beam_parameters.gd")
const PRESET_ID: StringName = &"td_presentation_fullbeam_fixture"
const CAST: StringName = &"ui_confirm"
const HIT: StringName = &"ui_click"
const SPAWN: StringName = &"ui_toggle"
var failures := 0
var heard: Array[StringName] = []

func check(label: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1

func _ready() -> void:
	if not Guard.require_isolated("TD presentation"):
		AudioMgr.request_quit(2)
		return
	await get_tree().process_frame
	var old_quality: Variant = MiniGameSettings.video_value(&"td", &"particle_quality")
	AudioMgr.sfx_started.connect(_on_sfx_started)
	_install_preset()
	_mapping()
	_fullbeam_and_quality()
	_audio_policy()
	_special_cues()
	_deployment()
	var high := _authoritative_run(3, true)
	var off := _authoritative_run(0, false)
	check("mounted field/audio preserve ordered authoritative signals across High/Off and cosmetic changes", high.events == off.events and not high.events.is_empty())
	check("mounted field/audio preserve state, RNG, cooldowns and economy at every scripted boundary", high.states == off.states and high.states.size() >= 7)
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(var_to_bytes({"events": high.events, "states": high.states}))
	print("TD PRESENTATION PARITY: events=%d boundaries=%d sha256=%s" % [high.events.size(), high.states.size(), digest.finish().hex_encode()])
	await _capture_production()
	MiniGameSettings.set_video(&"td", &"particle_quality", old_quality)
	AudioMgr.sfx_started.disconnect(_on_sfx_started)
	DirAccess.remove_absolute(EditorPersistence.mod_path("particles/icons_td", str(PRESET_ID)))
	Library.invalidate(&"icons_td")
	await get_tree().process_frame
	print("TD PRESENTATION: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)

func _on_sfx_started(id: StringName, _stream: AudioStream, _voice: AudioStreamPlayer) -> void:
	heard.append(id)

func _reset_audio() -> void:
	heard.clear()
	AudioMgr._last_played_ms.clear()

func _install_preset() -> void:
	var preset := ParticlePreset.new()
	preset.preset_id = str(PRESET_ID)
	preset.display_name = "TD presentation isolated fullbeam"
	preset.path_style = ParticlePreset.PathStyle.BEAM
	preset.inherit_element_color = true
	check("isolated context preset saves without touching source assets", Library.save(preset, &"icons_td", false) == OK)

func _icon(id: StringName = &"td_presentation_icon") -> CardDefinition:
	var card := CardDefinition.new()
	card.id = id
	card.card_name = "Presentation fixture"
	card.card_class = Constants.CardClass.ICON
	card.hp = 1000
	card.attack = 8
	card.speed = 1
	card.splash_radius = 1
	card.attack_ability = CardAbility.new()
	card.attack_ability.attack_type = Constants.AttackType.RANGED
	card.attack_ability.element = Constants.ElementType.STORM
	card.attack_ability.projectile_shape = ProjectileShape.Kind.BEAM
	card.attack_ability.vfx_scale = 1.7
	card.attack_ability.tracer_particle_id = PRESET_ID
	card.attack_ability.impact_particle_id = &"__none__"
	card.attack_ability.sound_effect_id = HIT
	card.attack_ability.cast_sound_id = CAST
	card.attack_ability.spawn_sound_id = SPAWN
	card.attack_ability.beam_flow = 2
	card.attack_ability.beam_flow_velocity = 135.0
	card.attack_ability.beam_core_visible = false
	card.attack_ability.beam_orbit_pattern = 1
	card.attack_ability.beam_density = 1.75
	return card

func _special(id: StringName) -> CardDefinition:
	var card := CardDatabase.get_card(id).duplicate(true) as CardDefinition
	var ability := card.get_special_ability()
	ability.tracer_particle_id = PRESET_ID
	ability.impact_particle_id = &"__none__"
	ability.cast_sound_id = CAST
	ability.sound_effect_id = HIT
	ability.vfx_scale = 1.6
	ability.beam_flow = 1
	ability.beam_density = 1.5
	return card

func _engine(cards: Array[CardDefinition]) -> TDEngine:
	var map := TDMapDef.new()
	map.cols = 12
	map.rows = 8
	map.start_essence = 5000
	map.base_hp = 20
	for x: int in 12: map.path.append(Vector2i(x, 3))
	map.waves = [{"count": 1, "interval": 1000.0, "reward": 4}, {"count": 1, "interval": 1000.0, "reward": 4}]
	var engine := TDEngine.new()
	engine.setup(map, cards, 1729)
	engine.set_layout(Vector2(1200, 800))
	return engine

func _enemy(engine: TDEngine, offset := Vector2.ZERO) -> TDEnemy:
	var card := _icon(&"td_presentation_creep")
	card.card_class = Constants.CardClass.MINION
	card.attack_ability = null
	card.splash_radius = 0
	var enemy := TDEnemy.new(card, engine.get_path_points(), 0.0, 1.0, engine.match_rng)
	enemy.world_pos = engine.cell_to_world(Vector2i(3, 3)) + offset * engine.cell_size
	enemy.inst.current_hp = 1000
	enemy.inst.max_hp = 1000
	enemy.inst.current_shield = 0
	engine.enemies.append(enemy)
	return enemy

func _mount(engine: TDEngine) -> TDField:
	# Reset only the cosmetic repeat guard before each signal, so duplicate cast
	# attempts cannot pass merely because AudioMgr coalesces simultaneous cues.
	engine.hit_landed.connect(func(_info: Dictionary) -> void: AudioMgr._last_played_ms.clear())
	engine.special_cast.connect(func(_info: Dictionary) -> void: AudioMgr._last_played_ms.clear())
	var audio := TDBattleAudioPresenter.new()
	engine.hit_landed.connect(audio.on_hit_landed)
	engine.special_cast.connect(audio.on_special_cast)
	engine.creep_killed.connect(audio.on_creep_killed)
	engine.base_leaked.connect(audio.on_base_leaked)
	engine.tower_leveled.connect(audio.on_tower_leveled)
	var field := TDField.new()
	field.set_meta("fixture_audio", audio) # Signal connections do not own RefCounted presenters.
	add_child(field)
	field.set_anchors_preset(Control.PRESET_TOP_LEFT)
	field.size = Vector2(1200, 800)
	field.attach(engine)
	field.set_process(false) # The fixture owns fixed-step time, not frame scheduling.
	field.tower_deployed.connect(audio.on_tower_placed)
	field.tower_sold.connect(audio.on_tower_sold)
	field.placement_rejected.connect(audio.on_placement_rejected)
	return field

func _mapping() -> void:
	var ability := _icon().attack_ability
	var resolved: Dictionary = Presentation.from_ability(ability, Constants.ElementType.STORM)
	check("TD adapter retains fullbeam shape, scale, options and independent semantic cues", resolved.shape == ProjectileShape.Kind.BEAM and resolved.vfx_scale == 1.7 and resolved.tracer_options == Beam.read(ability) and resolved.cast_sound_id == CAST and resolved.spawn_sound_id == SPAWN)
	ability.vfx_scale = 12.0
	ability.beam_flow_velocity = -20.0
	ability.beam_density = 50.0
	resolved = Presentation.from_ability(ability, Constants.ElementType.FIRE)
	check("TD uses shared bounded tracer configuration", resolved.vfx_scale == 4.0 and resolved.tracer_options.beam_flow_velocity == 0.0 and resolved.tracer_options.beam_density == 3.0)
	var empty: Dictionary = Presentation.from_ability(null, Constants.ElementType.FROST)
	check("missing ability receives actual-element defaults and no cast/spawn cue", empty.tracer_particle_id == Defaults.tracer_for(Constants.ElementType.FROST) and empty.impact_particle_id == Defaults.impact_for(Constants.ElementType.FROST) and empty.cast_sound_id == &"" and empty.spawn_sound_id == &"")
	ability.tracer_particle_id = &"__none__"
	ability.impact_particle_id = &"__none__"
	ability.sound_effect_id = &"__none__"
	resolved = Presentation.from_ability(ability, Constants.ElementType.FIRE)
	check("explicit none survives shared resolution independently of element defaults", resolved.tracer_particle_id == &"__none__" and resolved.impact_particle_id == &"__none__" and resolved.sound_effect_id == &"__none__")

func _fullbeam_and_quality() -> void:
	MiniGameSettings.set_video(&"td", &"particle_quality", 3)
	var card := _icon()
	var engine := _engine([card])
	var field := _mount(engine)
	check("fullbeam fixture deploys", engine.try_place_tower(Vector2i(3, 2), card))
	var primary := _enemy(engine)
	_enemy(engine, Vector2(0.2, 0))
	var hits: Array[Dictionary] = []
	var requests: Array[AttackArrowsOverlay.FlashRequest] = []
	engine.hit_landed.connect(func(info: Dictionary) -> void: hits.append(info))
	field._attack_arrows.flash_request_added.connect(func(request: AttackArrowsOverlay.FlashRequest) -> void: requests.append(request))
	_reset_audio()
	engine._fire(engine.towers[0], primary)
	check("tower cast sounds once while both primary and splash retain resolved hit audio", heard.count(CAST) == 1 and heard.count(HIT) == 2)
	check("only primary hit carries cast cue", hits.size() == 2 and hits[0].get("cast_sound_id", &"") == CAST and hits[1].get("cast_sound_id", &"") == &"")
	var payload_ok := requests.size() == 2
	for request: AttackArrowsOverlay.FlashRequest in requests:
		payload_ok = payload_ok and request.duration_scale == 0.4 and request.particle_context == &"icons_td" and request.tracer_options == Beam.read(card.attack_ability) and request.shape == ProjectileShape.Kind.BEAM and request.vfx_scale == 1.7 and not request.authored_audio_at_impact and request.cast_sound_id == &""
	check("fullbeam payload reaches named FlashRequest with TD lifetime/context and immediate-audio ownership", payload_ok)
	var companion_ok := field._attack_arrows._particle_effects.size() == 2
	for effect: Node2D in field._attack_arrows._particle_effects:
		var companion: Node2D = effect.get("_companion")
		companion_ok = companion_ok and companion != null and companion.get("parameters") == Beam.read(card.attack_ability)
	check("context-local fullbeam resolves into actual path companions with authored options", companion_ok)
	var audio_before_arrival := heard.duplicate()
	field._attack_arrows._process(0.11)
	check("overlay arrival does not replay resolved hit or cast audio", heard == audio_before_arrival)
	var text_count := field._floating_text._texts.size()
	MiniGameSettings.set_video(&"td", &"particle_quality", 0)
	check("live Effects Off cancels decoration while retaining classic arrows and floating outcomes", field._attack_arrows._particle_effects.is_empty() and field._attack_arrows._arrows.size() == 2 and not bool(field._attack_arrows._arrows[0].custom_tracer) and field._floating_text._texts.size() == text_count and text_count >= 2)
	engine._fire(engine.towers[0], primary)
	check("Effects Off still commits new classic arrows and resolved text", field._attack_arrows._arrows.size() == 4 and field._attack_arrows._particle_effects.is_empty() and field._floating_text._texts.size() > text_count)
	MiniGameSettings.set_video(&"td", &"particle_quality", 3)
	engine._fire(engine.towers[0], primary)
	check("live High restores newly authored decoration", field._attack_arrows._particle_effects.size() == 2)
	field._attack_arrows.clear_all()
	card.attack_ability.tracer_particle_id = &"missing_td_presentation_preset"
	card.attack_ability.impact_particle_id = &"missing_td_presentation_impact"
	engine._fire(engine.towers[0], primary)
	check("missing context presets fall back to readable classic outcomes", not bool(field._attack_arrows._arrows[0].custom_tracer) and not bool(field._attack_arrows._arrows[0].suppress_tracer) and not bool(field._attack_arrows._arrows[0].custom_impact))
	field._attack_arrows.clear_all()
	card.attack_ability.tracer_particle_id = &""
	card.attack_ability.impact_particle_id = &""
	engine._fire(engine.towers[0], primary)
	check("empty authored presets resolve through actual STORM defaults", requests.back().tracer_particle_id == Defaults.tracer_for(Constants.ElementType.STORM) and requests.back().impact_particle_id == Defaults.impact_for(Constants.ElementType.STORM) and bool(field._attack_arrows._arrows[0].custom_tracer))
	field._attack_arrows.clear_all()
	card.attack_ability.tracer_particle_id = &"__none__"
	card.attack_ability.impact_particle_id = &"__none__"
	engine._fire(engine.towers[0], primary)
	check("explicit none suppresses decoration without removing resolved floating outcomes", bool(field._attack_arrows._arrows[0].suppress_tracer) and bool(field._attack_arrows._arrows[0].suppress_impact) and field._attack_arrows._particle_effects.is_empty() and not field._floating_text._texts.is_empty())
	field.free()

func _audio_policy() -> void:
	var audio := TDBattleAudioPresenter.new()
	for sound: StringName in [&"", &"missing_td_presentation_sound", HIT]:
		_reset_audio()
		audio.on_hit_landed({"element": Constants.ElementType.FIRE, "sound_effect_id": sound, "shield_absorbed": 1, "hp_lost": 1})
		check("hit audio falls back or uses authored registered ID: " + str(sound), heard == ([HIT, &"shield_break"] if sound == HIT else [&"attack_fire", &"shield_break"]))
	for outcome: Dictionary in [{"dodged": true}, {"immune": true}, {"sound_effect_id": &"__none__"}]:
		var info := {"element": Constants.ElementType.FIRE, "shield_absorbed": 1, "hp_lost": 1, "cast_sound_id": CAST}
		info.merge(outcome, true)
		_reset_audio()
		audio.on_hit_landed(info)
		check("dodge/immune/none silence hit and shield while retaining independent cast " + str(outcome), heard == [CAST])
	_reset_audio()
	audio.on_hit_landed({"sound_effect_id": &"__none__", "cast_sound_id": &"__none__"})
	check("explicit none cast and hit are silent", heard.is_empty())
	_reset_audio()
	audio.on_hit_landed({"cast_sound_id": &"missing_td_presentation_cast", "sound_effect_id": HIT})
	check("missing cast cue is silent while registered hit remains", heard == [HIT])

func _start_special(engine: TDEngine, card: CardDefinition) -> void:
	check("Special fixture unlocks " + str(card.id), engine.try_unlock_special(card))
	check("Special fixture starts wave " + str(card.id), engine.start_next_wave())
	engine._wave_director._spawn_index = engine._wave_director._spawn_queue.size()
	engine.towers[0].cooldown_remaining = 999.0

func _special_cues() -> void:
	for id: StringName in [&"mg_special_ball_lightning", &"tf_special_noxmist"]:
		var icon := _icon()
		var special := _special(id)
		var engine := _engine([icon, special])
		var field := _mount(engine)
		engine.try_place_tower(Vector2i(3, 2), icon)
		_start_special(engine, special)
		var primary := _enemy(engine)
		_enemy(engine, Vector2(0.2, 0))
		var hits: Array[Dictionary] = []
		var order: Array[String] = []
		engine.hit_landed.connect(func(info: Dictionary) -> void: hits.append(info); order.append("hit"))
		engine.special_cast.connect(func(_info: Dictionary) -> void: order.append("cast"))
		_reset_audio()
		check("Special fixture commits " + str(id), engine.try_cast_special(special, primary.world_pos))
		for frame: int in 120: engine.update(1.0 / 60.0)
		var no_hit_cast := not hits.is_empty()
		for hit: Dictionary in hits: no_hit_cast = no_hit_cast and hit.get("cast_sound_id", &"") == &"" and hit.get("tracer_options", {}) == Beam.read(special.get_special_ability())
		var expected_hits := 4 if id == &"tf_special_noxmist" else 2
		check("Special targets/pulses carry options without repeating cast cue " + str(id), no_hit_cast and heard.count(CAST) == 1 and hits.size() == expected_hits and order[0] == "hit" and order.count("cast") == 1)
		field.free()
	var icon := _icon()
	var utility := _special(&"bc_special_encore")
	utility.get_special_ability().projectile_shape = ProjectileShape.Kind.BEAM
	var engine := _engine([icon, utility])
	var field := _mount(engine)
	engine.try_place_tower(Vector2i(3, 2), icon)
	_start_special(engine, utility)
	var requests: Array[AttackArrowsOverlay.FlashRequest] = []
	var casts: Array[Dictionary] = []
	field._attack_arrows.flash_request_added.connect(func(request: AttackArrowsOverlay.FlashRequest) -> void: requests.append(request))
	engine.special_cast.connect(func(info: Dictionary) -> void: casts.append(info))
	_reset_audio()
	check("utility Special commits", engine.try_cast_special(utility, engine.towers[0].world_pos))
	check("utility sounds one cast and one hit cue", heard == [CAST, HIT])
	check("utility named request is immediate BURST with actual element, authored scale and options", requests.size() == 1 and requests[0].instant_impact and requests[0].shape == ProjectileShape.Kind.BURST and requests[0].element == int(casts[0].element) and requests[0].vfx_scale == 1.6 and requests[0].tracer_options == Beam.read(utility.get_special_ability()) and not requests[0].authored_audio_at_impact)
	field.free()

func _deployment() -> void:
	for spawn: StringName in [SPAWN, &"__none__", &"", &"missing_td_presentation_spawn"]:
		var card := _icon()
		card.attack_ability.spawn_sound_id = spawn
		var engine := _engine([card])
		var field := _mount(engine)
		var deployed: Array[CardDefinition] = []
		var placed: Array[bool] = []
		field.tower_deployed.connect(func(value: CardDefinition) -> void: deployed.append(value))
		field.tower_placed.connect(func() -> void: placed.append(true))
		field.set_selected_card(card)
		_reset_audio()
		field._handle_left_click(Vector2i(3, 2), engine.cell_to_world(Vector2i(3, 2)))
		var expected: Array = [] if spawn == &"__none__" else [SPAWN if spawn == SPAWN else &"card_play"]
		check("successful field deployment retains zero-arg notification and resolves spawn cue " + str(spawn), deployed == [card] and placed == [true] and heard == expected)
		field.set_selected_card(card)
		_reset_audio()
		field._handle_left_click(Vector2i(4, 2), engine.cell_to_world(Vector2i(4, 2)))
		check("rejected duplicate deployment has no spawn cue " + str(spawn), deployed.size() == 1 and placed.size() == 1 and heard == [&"ui_error"])
		field.set_selected_card(null)
		_reset_audio()
		field._handle_right_click(Vector2i(3, 2), true)
		check("sale sounds independently without deployment notification " + str(spawn), deployed.size() == 1 and placed.size() == 1 and heard == [&"ui_back"] and engine.towers.is_empty())
		field.free()
	_reset_audio()
	TDBattleAudioPresenter.new().on_tower_placed()
	check("legacy no-card placement presenter retains card-play fallback", heard == [&"card_play"])

func _rule_hit(info: Dictionary) -> Dictionary:
	var result := info.duplicate(true)
	for key: String in ["shape", "vfx_scale", "tracer_particle_id", "impact_particle_id", "sound_effect_id", "cast_sound_id", "spawn_sound_id", "tracer_options"]:
		result.erase(key)
	return result

func _snapshot(engine: TDEngine) -> Dictionary:
	# Capture every script variable, including private director timing/rewards,
	# zone pulses/buffs/fractional carry and complete TCG instance status state.
	# Definitions are shared immutable rule identities; presentation changes below
	# intentionally retain those same IDs. Reference ordinals avoid process IDs.
	return _state_value(engine, {}) as Dictionary

func _state_value(value: Variant, seen: Dictionary) -> Variant:
	if value is Dictionary:
		var out: Dictionary = {}
		for key: Variant in value:
			if str(key) not in ["shape", "vfx_scale", "tracer_particle_id", "impact_particle_id", "sound_effect_id", "cast_sound_id", "spawn_sound_id", "tracer_options"]:
				out[key] = _state_value(value[key], seen)
		return out
	if value is Array:
		var out: Array = []
		for item: Variant in value: out.append(_state_value(item, seen))
		return out
	if value is CardDefinition:
		return {"card_id": value.id}
	if value is RandomNumberGenerator:
		return {"rng_seed": value.seed, "rng_state": value.state}
	if value is Object:
		if not is_instance_valid(value): return null
		var identity: int = value.get_instance_id()
		if seen.has(identity): return {"reference": seen[identity]}
		seen[identity] = seen.size()
		var out: Dictionary = {"reference_id": seen[identity]}
		for property: Dictionary in value.get_property_list():
			if int(property.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE:
				out[property.name] = _state_value(value.get(property.name), seen)
		return out
	return value

func _capture_production() -> void:
	var destination := OS.get_environment("TD_PRESENTATION_CAPTURE_DIR")
	if destination.is_empty(): return
	check("production capture directory created", DirAccess.make_dir_recursive_absolute(destination) == OK)
	ProfileMgr.create_profile("TD presentation rendered", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
	for dimensions: Vector2i in [Vector2i(1280, 720), Vector2i(1024, 768)]:
		for quality: int in [3, 0]:
			MiniGameSettings.set_video(&"td", &"particle_quality", quality)
			var map: TDMapDef = TDLevelLibrary.get_level(&"td_l1_harbor_approach")
			var cards: Array[CardDefinition] = TDRosterPolicy.resolve(TDRosterPolicy.starter_ids())
			check("production capture resolves legitimate owned starter Icons", not cards.is_empty())
			if cards.is_empty(): return
			var special_count := 0
			for candidate: CardDefinition in CardCollectionMgr.get_available_cards([Constants.Season.S25]):
				if candidate.card_class == Constants.CardClass.SPECIAL and TDRosterPolicy.is_eligible(candidate) and special_count < 4:
					cards.append(candidate)
					special_count += 1
			check("production dense roster has four owned Icons and four owned Specials", cards.size() == 8 and special_count == 4)
			cards = cards.duplicate()
			cards[0] = cards[0].duplicate(true)
			var ability := cards[0].attack_ability
			ability.tracer_particle_id = PRESET_ID
			ability.impact_particle_id = &"__none__"
			ability.projectile_shape = ProjectileShape.Kind.BEAM
			ability.beam_flow = 1
			ability.beam_core_visible = false
			ability.beam_orbit_pattern = 1
			ability.beam_density = 2.0
			# An explicit render target avoids desktop window-manager bounds and
			# root-window scaling silently turning the 4:3 capture into 16:9.
			var viewport := SubViewport.new()
			viewport.size = dimensions
			viewport.disable_3d = true
			viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			add_child(viewport)
			var battle: TDBattleController = load("res://icons_td/scenes/td_battle.tscn").instantiate()
			viewport.add_child(battle)
			battle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			battle.setup(map, cards)
			battle._field.set_process(false)
			await get_tree().process_frame
			await get_tree().process_frame
			var engine: TDEngine = battle._engine
			engine.match_rng.seed = 1729
			var field: TDField = battle._field
			await _exercise_hud(battle, viewport, dimensions, destination, quality)
			check("production capture places ordinary starter at authored map cost", engine.towers.size() == 1)
			if engine.towers.is_empty():
				viewport.free()
				continue
			var primary := _enemy(engine)
			primary.world_pos = engine.get_path_points()[mini(4, engine.get_path_points().size() - 1)]
			var second := _enemy(engine)
			second.world_pos = primary.world_pos + Vector2(engine.cell_size * 0.4, 0)
			engine._fire(engine.towers[0], primary)
			field.queue_redraw() # Simulation processing is frozen after input acceptance.
			field._attack_arrows._process(0.11)
			field._attack_arrows.set_process(false)
			field._floating_text.set_process(false)
			for effect: Node2D in field._attack_arrows._particle_effects:
				effect.call("_process", 0.11)
				effect.set_process(false)
				var companion: Node2D = effect.get("_companion")
				if companion != null:
					companion.call("_process", 0.11)
					companion.set_process(false)
			await get_tree().process_frame
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			var filename := "td-presentation-%dx%d-%s.png" % [dimensions.x, dimensions.y, "high" if quality == 3 else "off"]
			var screenshot := viewport.get_texture().get_image()
			check("production presentation capture " + filename, screenshot.get_size() == dimensions and screenshot.save_png(destination.path_join(filename)) == OK)
			viewport.free()

func _key(viewport: Viewport, keycode: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.pressed = true
	viewport.push_input(event, true)
	await get_tree().process_frame
	event = InputEventKey.new()
	event.keycode = keycode
	viewport.push_input(event, true)
	await get_tree().process_frame

func _exercise_hud(battle: TDBattleController, viewport: SubViewport, dimensions: Vector2i, destination: String, quality: int) -> void:
	var hud := battle.find_child("HUDScroll", true, false) as ScrollContainer
	var palette := battle._palette
	check("production palette exposes usable portrait controls at " + str(dimensions), palette.size.y >= 92.0 and palette._buttons.size() == 8 and palette._buttons[0].size.x >= 48.0 and palette._buttons[0].size.y >= 48.0)
	check("production HUD owns vertical scrolling without an inner competitor", hud != null and hud.follow_focus and palette.vertical_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED and palette.get_v_scroll_bar().max_value <= palette.get_v_scroll_bar().page)
	if hud == null or palette._buttons.is_empty(): return
	hud.scroll_vertical = 0
	palette._buttons[0].grab_focus()
	await get_tree().process_frame
	await get_tree().process_frame
	check("first portrait is visible and keyboard focusable", palette._buttons[0].has_focus() and hud.get_global_rect().encloses(palette._buttons[0].get_global_rect()))
	await _key(viewport, KEY_E)
	check("keyboard Next Card arms the production palette selection", battle._field.selected_card == palette._cards[0])
	var cell := Vector2i(-1, -1)
	for x: int in battle._engine.cols:
		for y: int in battle._engine.rows:
			if cell.x < 0 and battle._engine.is_buildable(Vector2i(x, y)): cell = Vector2i(x, y)
	battle._field.move_controller_cursor(Vector2i.ZERO)
	battle._field.move_controller_cursor(cell - battle._field._hover_cell)
	await _key(viewport, KEY_ENTER)
	check("keyboard Select deploys through production field at normal cost", battle._engine.towers.size() == 1 and battle._engine.towers[0].definition == palette._cards[0])
	palette._buttons.back().grab_focus()
	await get_tree().process_frame
	await get_tree().process_frame
	check("keyboard focus scrolls the outer HUD to the last loadout card", hud.scroll_vertical > 0 and hud.get_global_rect().encloses(palette._buttons.back().get_global_rect()))
	battle._start_btn.grab_focus()
	await get_tree().process_frame
	await get_tree().process_frame
	check("Start Wave remains reachable through outer-HUD focus scrolling", battle._start_btn.has_focus() and hud.get_global_rect().encloses(battle._start_btn.get_global_rect()))
	viewport.gui_release_focus()
	hud.scroll_vertical = 0
	await get_tree().process_frame
	await get_tree().process_frame
	var touch_scroll: Node = load("res://shared/ui/touch_scroll.gd").new()
	viewport.add_child(touch_scroll)
	touch_scroll.set_process_input(true) # Simulated desktop gestures use the shipped input owner.
	var max_scroll := roundi(hud.get_v_scroll_bar().max_value - hud.get_v_scroll_bar().page)
	check("dense production loadout requires outer HUD scrolling", max_scroll > 0)
	var target_ok := true
	for gesture: int in 4:
		if hud.scroll_vertical >= max_scroll: break
		var position: Vector2 = hud.get_global_rect().position + Vector2(hud.size.x * 0.5, hud.size.y * 0.75)
		# The first gesture begins on the actual palette, proving that its disabled
		# vertical scroller does not steal ownership from the outer HUD.
		if gesture == 0: position = palette._buttons[1].get_global_rect().get_center()
		var motion := InputEventMouseMotion.new()
		motion.position = position
		viewport.push_input(motion, true)
		await get_tree().process_frame
		var press := InputEventScreenTouch.new()
		press.index = 0
		press.position = position
		press.pressed = true
		viewport.push_input(press, true)
		var distance := minf(240.0, maxf(60.0, position.y - 45.0))
		var drag := InputEventScreenDrag.new()
		drag.index = 0
		drag.position = position - Vector2(0, distance)
		drag.relative = Vector2(0, -distance)
		viewport.push_input(drag, true)
		target_ok = target_ok and touch_scroll.get("_pan_target") == hud
		var release := InputEventScreenTouch.new()
		release.index = 0
		release.position = drag.position
		viewport.push_input(release, true)
		await get_tree().process_frame
	check("simulated palette/HUD touch drags route to the one outer scroll owner", target_ok and hud.scroll_vertical > 0 and palette.scroll_vertical == 0)
	check("simulated touch scrolling reaches last card and Start Wave", hud.get_global_rect().encloses(palette._buttons.back().get_global_rect()) and hud.get_global_rect().encloses(battle._start_btn.get_global_rect()))
	check("simulated scroll gestures preserve deployment/economy without accidental selection", battle._engine.towers.size() == 1 and battle._field.selected_card == null and battle._engine.essence == battle._engine.map_def.start_essence - battle._engine.towers[0].paid_cost)
	if quality == 3:
		await RenderingServer.frame_post_draw
		var filename := "td-presentation-%dx%d-hud-bottom.png" % [dimensions.x, dimensions.y]
		check("production touch-scrolled HUD capture " + filename, viewport.get_texture().get_image().save_png(destination.path_join(filename)) == OK)
	touch_scroll.free()
	hud.scroll_vertical = 0
	await get_tree().process_frame
	await get_tree().process_frame

func _authoritative_run(quality: int, decorated: bool) -> Dictionary:
	MiniGameSettings.set_video(&"td", &"particle_quality", quality)
	var icon := _icon()
	var special := _special(&"tf_special_noxmist")
	if not decorated:
		for ability: CardAbility in [icon.attack_ability, special.get_special_ability()]:
			ability.tracer_particle_id = &"__none__"
			ability.impact_particle_id = &"__none__"
			ability.sound_effect_id = &"__none__"
			ability.cast_sound_id = &"__none__"
			ability.spawn_sound_id = &"__none__"
			ability.vfx_scale = 0.2
			ability.beam_flow = 0
	var engine := _engine([icon, special])
	var field := _mount(engine)
	var events: Array = []
	engine.hit_landed.connect(func(info: Dictionary) -> void: events.append(["hit", _rule_hit(info)]))
	engine.special_cast.connect(func(info: Dictionary) -> void: events.append(["special", _rule_hit(info)]))
	engine.essence_changed.connect(func(value: int) -> void: events.append(["essence", value]))
	engine.base_hp_changed.connect(func(value: int) -> void: events.append(["base_hp", value]))
	engine.wave_changed.connect(func(index: int, total: int) -> void: events.append(["wave", index, total]))
	engine.status_message.connect(func(value: String) -> void: events.append(["status", value]))
	engine.towers_changed.connect(func() -> void: events.append(["towers"]))
	engine.specials_changed.connect(func() -> void: events.append(["specials"]))
	engine.creep_killed.connect(func(pos: Vector2, boss: bool) -> void: events.append(["killed", pos, boss]))
	engine.base_leaked.connect(func(element: Constants.ElementType, damage: int) -> void: events.append(["leak", element, damage]))
	engine.tower_leveled.connect(func(pos: Vector2, level: int) -> void: events.append(["level", pos, level]))
	engine.level_won.connect(func() -> void: events.append(["won"]))
	engine.level_lost.connect(func() -> void: events.append(["lost"]))
	var states: Array[Dictionary] = [_snapshot(engine)]
	field.set_selected_card(icon)
	field._handle_left_click(Vector2i(3, 2), engine.cell_to_world(Vector2i(3, 2)))
	_start_special(engine, special)
	states.append(_snapshot(engine))
	var first := _enemy(engine)
	var second := _enemy(engine, Vector2(0.2, 0))
	engine._fire(engine.towers[0], first)
	states.append(_snapshot(engine))
	engine.try_cast_special(special, first.world_pos)
	states.append(_snapshot(engine))
	for frame: int in 120: engine.update(1.0 / 60.0)
	states.append(_snapshot(engine))
	first.inst.current_hp = 1
	engine._fire(engine.towers[0], first)
	engine._cleanup_enemies()
	states.append(_snapshot(engine))
	engine._leak(second)
	field._handle_right_click(Vector2i(3, 2), true)
	states.append(_snapshot(engine))
	engine.forfeit()
	states.append(_snapshot(engine))
	field.free()
	return {"events": events, "states": states}
