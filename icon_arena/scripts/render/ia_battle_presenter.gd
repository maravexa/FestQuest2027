extends Node
## Scene-owned presentation observes resolved events; never changes combat timing.
var _world: IAWorld
var _started := false
var _finished := false
var _previous_music: StringName
var shots := 0
var hits := 0
var pickups := 0
var outcomes := 0

func bind_world(world: IAWorld) -> void:
	_world = world
	world.shot_started.connect(_shot)
	world.pawn_spawned.connect(_spawn)
	world.hit_resolved.connect(_hit)
	world.pawn_killed.connect(func(_pawn: IAPawn) -> void: AudioMgr.play_sfx(&"creature_death", 0.0, get_instance_id()))
	world.pickup_collected.connect(_pickup)

func start_match() -> void:
	_started = true
	_previous_music = AudioMgr.current_music()
	AudioMgr.play_music(&"battle", 0.8)

func _spawn(card: CardDefinition) -> void:
	var cue: StringName = card.attack_ability.spawn_sound_id if card != null and card.attack_ability != null else &""
	if cue == &"__none__": return
	AudioMgr.play_sfx(cue if cue != &"" and AudioMgr.sound_path(cue) != "" else &"card_play", 0.0, get_instance_id())

func finish_match(won: bool) -> void:
	if _finished: return
	_finished = true
	outcomes += 1
	AudioMgr.play_sfx(&"victory" if won else &"defeat", 0.0, get_instance_id())

func _shot(weapon: IAWeapon, origin: Vector3, direction: Vector3) -> void:
	shots += 1
	var shape := ProjectileShape.resolve(weapon.projectile_shape, weapon.ammo_type)
	var extent := clampf(weapon.vfx_scale, 0.1, 4.0)
	if shape == ProjectileShape.Kind.CONE:
		ProjectileFx3D.spawn_cone(_world, origin, origin + direction * 2.0, weapon.element, 0.4 * extent, 1.0, &"arena")
	elif shape in [ProjectileShape.Kind.BALL, ProjectileShape.Kind.BOLT] and ParticleQuality.can_spawn(&"arena"):
		var core := ProjectileFx3D.build_core_mesh(weapon.element, shape, 0.2 * extent)
		_world.add_child(core)
		core.global_position = origin + direction * 0.6
		if absf(direction.dot(Vector3.UP)) < 0.99: core.look_at(core.global_position + direction)
		ParticleQuality.track(core, &"arena")
		var lifetime := core.create_tween()
		lifetime.tween_interval(0.08)
		lifetime.tween_callback(core.queue_free)
	if weapon.cast_sound_id not in [&"", &"__none__"] and AudioMgr.sound_path(weapon.cast_sound_id) != "":
		AudioMgr.play_sfx(weapon.cast_sound_id, 0.0, get_instance_id())

func _hit(pos: Vector3, weapon: IAWeapon, damaged: bool) -> void:
	hits += 1
	if weapon.impact_particle_id != &"__none__":
		ImpactBurst.spawn(_world, pos, weapon.element, clampf(weapon.vfx_scale, 0.1, 4.0), 1.0, &"arena")
	if damaged:
		IADebugFx.spawn_hit_marker(_world, pos, ElementPalette.for_element(weapon.element).core_color())
		AudioMgr.play_ability_hit(weapon.sound_effect_id, weapon.element, 0.0, get_instance_id())

func _pickup(_orb: IAPickup, pawn: IAPawn) -> void:
	pickups += 1
	if pawn.is_player: AudioMgr.play_sfx(&"ui_confirm", 0.0, get_instance_id())

func _exit_tree() -> void:
	AudioMgr.stop_sfx_owner(get_instance_id())
	if _started and not AudioMgr.is_quitting():
		if _previous_music != &"": AudioMgr.play_music(_previous_music, 0.5)
		else: AudioMgr.stop_music(0.5)
