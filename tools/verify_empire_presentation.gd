extends Node
## Isolated event-consumer probes, not physical/rendered/device acceptance.
const Presenter = preload("res://empire_icon/scripts/ui/ei_battle_presenter.gd")
var failures: int = 0
var clips: Array[Dictionary] = []

class Sight extends RefCounted:
	var revealed: bool = true
	func is_visible_now(_pos: Vector3) -> bool:
		return revealed

class WorldProbe extends Node3D:
	var player_faction: int = 1
	var sight := Sight.new()
	func fog() -> Sight:
		return sight

class Subject extends Node3D:
	var faction: int = 1
	var definition: CardDefinition
	var current_hp: int = 100
	var hit_presenter: Node = null
	func is_alive() -> bool:
		return current_hp > 0
	func take_hit(damage: int, source = null) -> void:
		current_hp -= damage
		if hit_presenter != null:
			hit_presenter.on_hit(self, damage, source)

func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		get_tree().quit(2)
		return
	AudioMgr.sfx_started.connect(_capture_audio)
	await _verify_events()
	await _verify_area_cast_chain()
	for template in UnitModelFactory._cache.values():
		if is_instance_valid(template): template.free()
	UnitModelFactory._cache.clear()
	AudioMgr.sfx_started.disconnect(_capture_audio)
	print("EMPIRE PRESENTATION: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)

func _check(value: bool, label: String) -> void:
	if not value:
		failures += 1
		push_error(label)

func _capture_audio(id: StringName, _stream: AudioStream, voice: AudioStreamPlayer) -> void:
	clips.append({"id": id, "voice": voice, "owner": int(voice.get_meta("sfx_owner", 0))})

func _reset_audio() -> void:
	clips.clear()
	AudioMgr._last_played_ms.clear()

func _verify_events() -> void:
	MiniGameSettings.set_video(&"empire", &"particle_quality", 3)
	var world := WorldProbe.new()
	add_child(world)
	var presenter := Presenter.new()
	world.add_child(presenter)
	presenter.configure(world)
	var source := Subject.new()
	var target := Subject.new()
	world.add_child(source)
	world.add_child(target)
	target.position = Vector3(8, 0, 0)
	target.faction = 2
	source.definition = CardDefinition.new()
	var ability := CardAbility.new()
	source.definition.attack_ability = ability
	ability.element = Constants.ElementType.FIRE
	ability.attack_type = Constants.AttackType.SPELL
	ability.vfx_scale = 2.0
	ability.sound_effect_id = &"cc0_fire_attack_impact"
	var config: Dictionary = presenter.resolve_source(source)
	_check(config.element == Constants.ElementType.FIRE and config.shape == ProjectileShape.Kind.BALL and config.vfx_scale == 2.0, "EI attack ability uses shared tracer configuration")
	ability.vfx_scale = 99.0
	_check(presenter.resolve_source(source).vfx_scale == 4.0, "shared authored size clamp is retained")
	ability.vfx_scale = 2.0

	var projectile := EIProjectile.new()
	world.add_child(projectile)
	projectile.set_physics_process(false)
	projectile.setup(target, 17, Color.WHITE, source)
	_reset_audio()
	presenter.on_projectile_fired(projectile, source, target)
	_check(projectile.get_node_or_null(NodePath(str(Presenter.ACCENT_NAME))) != null, "shared core decorates existing authoritative projectile")
	_check(projectile._mi != null and projectile._mi.visible and projectile._damage == 17 and projectile._target == target, "readable base and authoritative projectile fields stay intact")
	_check(clips.is_empty(), "impact clip is not played at launch")
	presenter.on_hit(target, 17, source)
	_check(presenter.get_child_count() == 1 and presenter.get_child(0) is CPUParticles3D, "actual shared impact burst is spawned on hit")
	_check(clips.size() == 1 and clips[0].id == &"cc0_fire_attack_impact" and clips[0].owner == presenter.get_instance_id(), "authored hit audio belongs to presenter and occurs on resolved hit")
	_check(target.current_hp == 100, "presentation cannot apply damage")
	var hit_voice: AudioStreamPlayer = clips[0].voice
	presenter.clear()
	_check(not hit_voice.playing, "clear stops owned hit voice")
	await get_tree().process_frame

	for sound_id: StringName in [&"", &"missing_presentation_fixture", &"__none__"]:
		ability.sound_effect_id = sound_id
		_reset_audio()
		presenter.on_hit(target, 17, source)
		_check(clips.is_empty() if sound_id == &"__none__" else clips.size() == 1 and clips[0].id == &"attack_fire", "empty/missing audio falls back and explicit none is silent: %s" % sound_id)
		presenter.clear()
		await get_tree().process_frame

	ability.sound_effect_id = &"cc0_fire_attack_impact"
	ability.tracer_particle_id = &"__none__"
	ability.impact_particle_id = &"__none__"
	_reset_audio()
	presenter.on_projectile_fired(projectile, source, target)
	presenter.on_hit(target, 17, source)
	_check(projectile.get_node_or_null(NodePath(str(Presenter.ACCENT_NAME))) == null and presenter.get_child_count() == 0, "explicit visual none suppresses decorative travel and impact")
	_check(clips.size() == 1, "visual suppression leaves semantic hit audio enabled")
	ability.tracer_particle_id = &"missing_fixture"
	ability.impact_particle_id = &"missing_fixture"
	presenter.clear()
	await get_tree().process_frame
	presenter.on_projectile_fired(projectile, source, target)
	presenter.on_hit(target, 17, source)
	_check(projectile.get_node_or_null(NodePath(str(Presenter.ACCENT_NAME))) != null and presenter.get_child_count() == 1, "missing visual IDs retain shared 3D element fallback")
	presenter.clear()
	await get_tree().process_frame

	ability.projectile_shape = ProjectileShape.Kind.NONE
	ability.impact_particle_id = &""
	presenter.on_projectile_fired(projectile, source, target)
	_reset_audio()
	presenter.on_hit(target, 17, source)
	_check(projectile.get_node_or_null(NodePath(str(Presenter.ACCENT_NAME))) == null and presenter.get_child_count() == 1, "shape None suppresses travel while independently enabled impact remains visible")
	_check(clips.size() == 1 and clips[0].id == ability.sound_effect_id, "shape None preserves authoritative hit audio")
	ability.projectile_shape = ProjectileShape.Kind.AUTO
	presenter.clear()
	await get_tree().process_frame

	# Drive the real authoritative projectile, with a fake target event surface.
	# Its only damage call owns the event; the presenter has no arrival callback.
	var arriving := EIProjectile.new()
	world.add_child(arriving)
	arriving.setup(target, 11, Color.WHITE, source)
	target.hit_presenter = presenter
	_reset_audio()
	presenter.on_projectile_fired(arriving, source, target)
	arriving.simulation_tick(0.1)
	_check(clips.is_empty() and target.current_hp == 100, "real projectile has no early hit/audio")
	arriving.simulation_tick(0.3)
	_check(target.current_hp == 89 and clips.size() == 1 and clips[0].id == &"cc0_fire_attack_impact", "real projectile arrival causes one authoritative hit and one shared audio event")
	target.hit_presenter = null
	target.current_hp = 100
	presenter.clear()
	await get_tree().process_frame
	await _verify_source_lifetime(world, presenter)

	world.sight.revealed = false
	source.faction = 2
	_reset_audio()
	presenter.on_hit(target, 17, source)
	presenter.on_projectile_fired(projectile, source, target)
	presenter.on_spawn(source)
	var god := EIGodAbilityDef.new()
	_present_hidden_ability(presenter, god)
	_check(clips.is_empty() and presenter.get_child_count() == 0 and projectile.get_node_or_null(NodePath(str(Presenter.ACCENT_NAME))) == null, "foreign hidden hit/launch/spawn/cast locations reveal no effects or audio")
	world.sight.revealed = true
	presenter.on_hit(target, 17, source)
	_check(clips.size() == 1, "current sight admits foreign hit presentation")
	presenter.clear()
	await get_tree().process_frame
	var special := CardDefinition.new()
	special.id = &"mod_eipresentation_special"
	special.card_class = Constants.CardClass.SPECIAL
	special.special_ability = CardAbility.new()
	special.special_ability.element = Constants.ElementType.FROST
	special.special_ability.sound_effect_id = &"cc0_water_attack_impact"
	special.special_ability.cast_sound_id = &"cc0_water_attack_cast"
	special.special_ability.vfx_scale = 1.5
	_check(CardDatabase.register_mod_card(special, "eipresentation"), "fixture special card registration succeeds")
	god.card_id = special.id
	_reset_audio()
	presenter.on_ability_cast(2, Vector3.ZERO, god)
	_check(clips.size() == 2 and clips[0].id == &"cc0_water_attack_cast" and clips[1].id == &"cc0_water_attack_impact" and presenter.get_child_count() == 1, "god cast resolves authored special ability through CardDatabase")
	CardDatabase.unregister_mod_cards("eipresentation")
	presenter.clear()
	await get_tree().process_frame

	# Spawn and launch use their separately authored clips, never an impact callback.
	for optional_id: StringName in [&"", &"missing_optional_fixture", &"__none__"]:
		ability.spawn_sound_id = optional_id
		ability.cast_sound_id = optional_id
		_reset_audio()
		presenter.on_spawn(source)
		presenter.on_projectile_fired(projectile, source, target)
		_check(clips.is_empty(), "unset/missing/none optional spawn and cast stay quiet: %s" % optional_id)
		presenter.clear()
		await get_tree().process_frame
	ability.spawn_sound_id = &"cc0_fire_creature_spawn"
	ability.cast_sound_id = &"cc0_fire_attack_cast"
	_reset_audio()
	presenter.on_spawn(source)
	presenter.on_projectile_fired(projectile, source, target)
	_check(clips.size() == 2 and clips[0].id == ability.spawn_sound_id and clips[1].id == ability.cast_sound_id, "spawn/cast clips use authored semantic slots")
	presenter.set_suppressed(true)
	await get_tree().process_frame
	_reset_audio()
	presenter.on_spawn(source)
	presenter.on_hit(target, 17, source)
	presenter.on_projectile_fired(projectile, source, target)
	presenter.on_ability_cast(2, Vector3.ZERO, god)
	_check(clips.is_empty() and presenter.get_child_count() == 0, "restore suppression silences every event")
	presenter.set_suppressed(false)
	presenter.on_projectile_fired(projectile, source, target)
	MiniGameSettings.set_video(&"empire", &"particle_quality", 0)
	await get_tree().process_frame
	_check(projectile.get_node_or_null(NodePath(str(Presenter.ACCENT_NAME))) == null, "switching Effects Off removes live decorative accent")
	_reset_audio()
	presenter.on_projectile_fired(projectile, source, target)
	presenter.on_hit(target, 17, source)
	_check(presenter.get_child_count() == 0 and projectile.get_node_or_null(NodePath(str(Presenter.ACCENT_NAME))) == null and projectile._mi.visible, "Effects Off keeps readable authoritative projectile and creates no decoration")
	_check(clips.size() == 2 and target.current_hp == 100 and projectile._damage == 17, "Effects Off preserves audio and event-independent authoritative fields")
	presenter.clear()
	MiniGameSettings.set_video(&"empire", &"particle_quality", 3)

	# A short unrelated voice must survive this scene's owner cleanup.
	_reset_audio()
	AudioMgr.play_sfx(&"cc0_water_attack_cast", 0.0, 123456)
	var unrelated_voice: AudioStreamPlayer = clips.back().voice
	presenter.on_match_ended(true)
	var result_count := clips.size()
	presenter.on_match_ended(true)
	_check(clips.size() == result_count and clips.back().id == &"victory", "match result is emitted once")
	presenter.clear()
	_check(unrelated_voice.playing, "presenter cleanup does not stop another owner's voice")
	AudioMgr.stop_sfx_owner(123456)
	presenter.queue_free()
	world.queue_free()
	await get_tree().process_frame

func _present_hidden_ability(presenter: Node, god: EIGodAbilityDef) -> void:
	presenter.on_ability_cast(2, Vector3.ZERO, god)

func _verify_source_lifetime(world: WorldProbe, presenter: Node) -> void:
	var target := Subject.new()
	world.add_child(target)
	target.faction = 2
	target.position = Vector3(8, 0, 0)
	target.hit_presenter = presenter
	var shooter := Subject.new()
	world.add_child(shooter)
	shooter.definition = CardDefinition.new()
	shooter.definition.attack_ability = CardAbility.new()
	shooter.definition.attack_ability.element = Constants.ElementType.FIRE
	shooter.definition.attack_ability.sound_effect_id = &"cc0_fire_attack_impact"
	shooter.definition.attack_ability.projectile_shape = ProjectileShape.Kind.BALL
	var pooled := EIProjectile.new()
	world.add_child(pooled)
	# Production pooling hides spent projectiles; reuse must replace any old
	# decoration even if it happens before the presenter's next process frame.
	pooled.recycler = func(spent: EIProjectile) -> void: spent.visible = false
	pooled.setup(target, 7, Color.WHITE, shooter)
	_reset_audio()
	presenter.on_projectile_fired(pooled, shooter, target)
	shooter.free()
	_check(presenter.resolve_source(pooled).sound_effect_id == &"cc0_fire_attack_impact", "launch metadata survives freed shooter")
	pooled.simulation_tick(0.1)
	_check(clips.is_empty() and target.current_hp == 100, "freed shooter does not cause early hit audio")
	pooled.simulation_tick(0.3)
	_check(target.current_hp == 93 and clips.size() == 1 and clips[0].id == &"cc0_fire_attack_impact" and not pooled.visible, "freed shooter retains authored arrival sound exactly once and returns projectile to pool")

	var next_shooter := Subject.new()
	world.add_child(next_shooter)
	next_shooter.definition = CardDefinition.new()
	var next_ability := CardAbility.new()
	next_shooter.definition.attack_ability = next_ability
	next_ability.element = Constants.ElementType.FROST
	next_ability.sound_effect_id = &"cc0_frost_attack_impact"
	next_ability.tracer_particle_id = &"__none__"
	next_ability.impact_particle_id = &"__none__"
	next_ability.vfx_scale = 0.75
	pooled.position = Vector3.ZERO
	pooled.visible = true
	pooled.setup(target, 9, Color.WHITE, next_shooter)
	_reset_audio()
	presenter.on_projectile_fired(pooled, next_shooter, target)
	var reused_config: Dictionary = presenter.resolve_source(pooled)
	_check(reused_config.element == Constants.ElementType.FROST and reused_config.sound_effect_id == &"cc0_frost_attack_impact" and reused_config.vfx_scale == 0.75, "pooled reuse overwrites cached launch configuration")
	_check(pooled.get_node_or_null(NodePath(str(Presenter.ACCENT_NAME))) == null, "pooled reuse removes prior core when next shot suppresses travel")
	next_shooter.free()
	pooled.simulation_tick(0.1)
	_check(clips.is_empty() and target.current_hp == 93, "pooled reuse keeps authored sound pending until arrival")
	pooled.simulation_tick(0.3)
	_check(target.current_hp == 84 and clips.size() == 1 and clips[0].id == &"cc0_frost_attack_impact", "pooled reuse with another freed shooter plays only new authored arrival clip")
	presenter.clear()
	pooled.queue_free()
	target.queue_free()
	await get_tree().process_frame


func _area_world(victims: int, heal: bool, presented: bool) -> EIWorld:
	var world := EIWorld.new()
	add_child(world)
	world.player_faction = 0
	world._simulation_rng.seed = 9944
	world._content_root = Node3D.new()
	world.add_child(world._content_root)
	world._fog = EIFogOfWar.new()
	world._content_root.add_child(world._fog)
	world._fog.configure(60.0, func(_x, _z): return 0.0)
	world._fog.update_vision([{"pos": Vector3.ZERO, "radius": 120.0}])
	var card := CardDefinition.new()
	card.id = &"area_target_fixture"
	card.card_name = "Area target"
	card.hp = 50
	card.rarity = Constants.Rarity.COMMON
	for i in victims:
		var u := world.spawn_unit(card, 0 if heal else 1, heal, Vector3(float(i), 0, 0))
		u.current_hp = 60
		u.armor = 2
	if victims > 0:
		world.place_building(EILibrary.building_def(&"tent"), 0 if heal else 1, heal, Vector3(1, 0, 1), true)
	# An opposing, non-target faction proves that target selection is unchanged.
	world.spawn_unit(card, 1 if heal else 0, not heal, Vector3.ZERO)
	if presented:
		var presenter := Presenter.new()
		world._content_root.add_child(presenter)
		presenter.configure(world)
		world.presenter = presenter
	return world

func _area_state(world: EIWorld, god: EIGodAbilities) -> Dictionary:
	var units: Array = []
	for unit in world._units: units.append([unit.current_hp, unit.xp, unit.kills, unit._attack_cd])
	var buildings: Array = []
	for building in world._buildings: buildings.append([building.current_hp, building._damage])
	return {"units": units, "buildings": buildings, "cooldown": god.cooldown_remaining(0), "tick": world.tick_index, "rng": str(world._simulation_rng.state)}

func _area_god(definition: EIGodAbilityDef) -> EIGodAbilities:
	var god := EIGodAbilities.new()
	god.faction = 0
	god.slots = [definition]
	god._cooldown = [0.0]
	god._unlocked = [true]
	god.unlocked_count = 1
	return god

func _verify_area_cast_chain() -> void:
	var special := CardDefinition.new()
	special.id = &"mod_eiarea_special"
	special.card_class = Constants.CardClass.SPECIAL
	special.special_ability = CardAbility.new()
	special.special_ability.element = Constants.ElementType.FROST
	_check(CardDatabase.register_mod_card(special, "eiarea"), "production AoE fixture special registration succeeds")
	var definition := EIGodAbilityDef.new()
	definition.card_id = special.id
	definition.element = Constants.ElementType.FROST
	definition.power = 15
	definition.radius = 6.0
	definition.cooldown = 120.0
	for quality in [3, 0]:
		MiniGameSettings.set_video(&"empire", &"particle_quality", quality)
		for count in [0, 1, 2]:
			for sound: StringName in [&"cc0_water_attack_impact", &"", &"missing_area_fixture", &"__none__"]:
				special.special_ability.sound_effect_id = sound
				special.special_ability.cast_sound_id = &""
				definition.is_heal = false
				var plain := _area_world(count, false, false)
				var live := _area_world(count, false, true)
				var plain_god := _area_god(definition)
				var live_god := _area_god(definition)
				_check(plain_god.cast(0, plain, Vector3.ZERO), "unpresented actual Special cast succeeds")
				_reset_audio()
				_check(live_god.cast(0, live, Vector3.ZERO), "presented actual Special cast succeeds")
				var expected: StringName = &"cc0_water_attack_impact" if sound == &"cc0_water_attack_impact" else &"attack_frost"
				_check(clips.is_empty() if sound == &"__none__" else clips.size() == 1 and clips[0].id == expected, "actual Special chain has one authored/fallback cue or explicit silence without a physical victim cue")
				_check(_area_state(plain, plain_god) == _area_state(live, live_god) and live_god.cooldown_remaining(0) == 120.0, "AoE presentation leaves actual HP/armor/building damage/XP/cooldown/RNG/tick identical")
				_check(live._area_hit_presentation_depth == 0, "AoE presentation scope ends synchronously")
				if count > 0:
					_check(live._units[0].current_hp == 47 and live._buildings[0]._damage == 7 and live._units.back().current_hp == 100, "production AoE retains armor, half building damage and friendly exclusion")
					_reset_audio()
					live._units[0].take_hit(1, null)
					_check(clips.size() == 1 and clips[0].id == &"attack_physical", "normal generic hits after a Special retain physical fallback")
				live.queue_free()
				plain.queue_free()
				await get_tree().process_frame
	# A registered optional cast remains independent of an explicitly silent hit.
	special.special_ability.sound_effect_id = &"__none__"
	special.special_ability.cast_sound_id = &"cc0_water_attack_cast"
	var live := _area_world(2, false, true)
	_reset_audio()
	_check(_area_god(definition).cast(0, live, Vector3.ZERO), "silent hit with separately authored cast succeeds")
	_check(clips.size() == 1 and clips[0].id == &"cc0_water_attack_cast", "hit __none__ preserves only the independent registered cast cue")
	live.queue_free()
	await get_tree().process_frame
	definition.is_heal = true
	special.special_ability.cast_sound_id = &""
	special.special_ability.sound_effect_id = &"cc0_heal_attack_impact"
	live = _area_world(2, true, true)
	var plain := _area_world(2, true, false)
	var live_god := _area_god(definition)
	var plain_god := _area_god(definition)
	plain_god.cast(0, plain, Vector3.ZERO)
	_reset_audio()
	_check(live_god.cast(0, live, Vector3.ZERO) and clips.size() == 1 and clips[0].id == &"cc0_heal_attack_impact", "actual heal Special retains one semantic cue")
	_check(_area_state(live, live_god) == _area_state(plain, plain_god) and live._units[0].current_hp == 75, "actual healing and cooldown remain independent of presentation")
	live.queue_free()
	plain.queue_free()
	await get_tree().process_frame
	# Terminal cues are independent of generic hit notifications, even inside AoE resolution.
	definition.is_heal = false
	definition.power = 10000
	special.special_ability.sound_effect_id = &"__none__"
	live = _area_world(0, false, true)
	live.place_building(EILibrary.building_def(&"command_center"), 0, true, Vector3(40, 0, 40), true)
	live.place_building(EILibrary.building_def(&"command_center"), 1, false, Vector3(1, 0, 1), true)
	live.match_over.connect(live.presenter.on_match_ended)
	_reset_audio()
	_check(_area_god(definition).cast(0, live, Vector3.ZERO), "terminal-producing actual Special cast succeeds")
	_check(live._over and live.terminal_outcome == 1 and clips.size() == 1 and clips[0].id == &"victory" and live._area_hit_presentation_depth == 0, "silent AoE victim hits do not suppress independent terminal victory cue")
	live.queue_free()
	CardDatabase.unregister_mod_cards("eiarea")
	await get_tree().process_frame
