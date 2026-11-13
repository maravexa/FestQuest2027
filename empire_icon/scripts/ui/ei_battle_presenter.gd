class_name EIBattlePresenter
extends Node3D
## Read-only consumer of authoritative EIWorld events. Add to the match's 3D world,
## configure before spawning, and suppress throughout snapshot reconstruction.
## No timers, damage callbacks, combat decisions or simulation RNG belong here.

const TracerConfig = preload("res://shared/vfx/tracer_configuration.gd")
const GAME: StringName = &"empire"
const ACCENT_NAME: StringName = &"EmpireTravelAccent"

var _world: Node = null
var _suppressed: bool = false
var _ended: bool = false
var _travel: Array[Dictionary] = []

func configure(world: Node) -> void:
	clear()
	_world = world
	_ended = false

func set_suppressed(value: bool) -> void:
	_suppressed = value
	if value:
		clear()

func on_match_started() -> void:
	_ended = false

func on_match_ended(player_won: bool = false) -> void:
	if _ended:
		return
	clear()
	_ended = true
	if not _suppressed:
		AudioMgr.play_sfx(&"victory" if player_won else &"defeat", 0.0, get_instance_id())

func on_spawn(subject: Node3D) -> void:
	if not _may_present(subject):
		return
	var config := resolve_source(subject)
	# Spawn/cast clips are optional; empty retains the quiet existing spawn.
	_play_optional(config.spawn_sound_id)

func on_hit(subject: Node3D, damage: int, source: Object = null) -> void:
	if damage <= 0 or not _may_present(subject):
		return
	var config := resolve_source(source)
	_impact(subject.global_position + Vector3.UP * 0.7, config)
	# The authoritative event fires on arrival for ranged attacks and immediately
	# for melee. No visual-arrival callback can alter EIProjectile's hit timing.
	AudioMgr.play_ability_hit(config.sound_effect_id, config.element, 0.0, get_instance_id())

func on_projectile_fired(projectile: Node3D, source: Object, target: Node3D) -> void:
	if not is_instance_valid(projectile):
		return
	_remove_projectile_accent(projectile)
	var config := resolve_source(source)
	# Retain authored presentation if the shooter disappears before arrival.
	projectile.set_meta("ei_presentation_config", config)
	if not _may_present_at(_faction(source), projectile.global_position):
		return
	_play_optional(config.cast_sound_id)
	if not ParticleQuality.can_spawn(GAME) or config.tracer_particle_id == &"__none__":
		return
	if config.shape == ProjectileShape.Kind.NONE or config.shape == ProjectileShape.Kind.BURST:
		return
	if config.shape == ProjectileShape.Kind.CONE:
		if is_instance_valid(target):
			ProjectileFx3D.spawn_cone(self, projectile.global_position, target.global_position,
				config.element, 0.6 * config.vfx_scale, 1.0, GAME)
		return
	# BALL/BOLT/BEAM decorate the real travelling bolt. BEAM deliberately uses a
	# short streak here: an instant full-length beam would reveal a hidden target.
	var shape: int = ProjectileShape.Kind.BALL if config.shape == ProjectileShape.Kind.BALL else ProjectileShape.Kind.BOLT
	var accent := ProjectileFx3D.build_core_mesh(config.element, shape, 0.4 * config.vfx_scale)
	accent.name = ACCENT_NAME
	projectile.add_child(accent)
	if is_instance_valid(target) and projectile.global_position.distance_squared_to(target.global_position) > 0.001:
		accent.look_at(target.global_position, Vector3.UP)
	ParticleQuality.track(accent, GAME)
	_travel.append({"projectile": weakref(projectile), "accent": weakref(accent), "faction": _faction(source)})

func on_ability_cast(faction: int, pos: Vector3, definition: EIGodAbilityDef) -> void:
	if definition == null or not _may_present_at(faction, pos):
		return
	var card: CardDefinition = CardDatabase.get_card(definition.card_id)
	var ability: CardAbility = card.get_special_ability() if card != null else null
	var config := _resolve_ability(ability, definition.element)
	_play_optional(config.cast_sound_id)
	_impact(pos + Vector3.UP * 0.5, config, clampf(definition.radius / 4.0, 0.5, 3.0))
	AudioMgr.play_ability_hit(config.sound_effect_id, config.element, 0.0, get_instance_id())

## CardDefinition exposes attack_ability directly (there is no get_attack_ability).
## TracerConfiguration.ability_for targets TCG instances, so EI explicitly supplies
## its CardAbility to the same shared resolver. Ships/buildings use physical defaults.
func resolve_source(source: Object) -> Dictionary:
	if is_instance_valid(source):
		if source.has_meta("ei_presentation_config"):
			return source.get_meta("ei_presentation_config").duplicate()
		if source is CardAbility:
			return _resolve_ability(source, source.element)
		if source is CardDefinition:
			var direct: CardAbility = source.get_special_ability() if source.card_class == Constants.CardClass.SPECIAL else source.attack_ability
			return _resolve_ability(direct, source.get_attack_element())
		var card: CardDefinition = source.get("definition") as CardDefinition
		if card != null:
			return _resolve_ability(card.attack_ability, card.get_attack_element())
	return _resolve_ability(null, Constants.ElementType.PHYSICAL)

func _resolve_ability(ability: CardAbility, fallback_element: int) -> Dictionary:
	var element: int = ability.element if ability != null else fallback_element
	var config: Dictionary = TracerConfig.resolve(ability, element)
	config.element = element
	config.shape = ProjectileShape.resolve(int(config.shape), ability.attack_type if ability != null else Constants.AttackType.RANGED)
	config.spawn_sound_id = ability.spawn_sound_id if ability != null else &""
	config.cast_sound_id = ability.cast_sound_id if ability != null else &""
	return config

func _impact(pos: Vector3, config: Dictionary, scale_multiplier: float = 1.0) -> void:
	if config.impact_particle_id == &"__none__":
		return
	# Named ParticlePreset resources currently describe 2D emitters. The 3D
	# consumer uses the shared element burst, preserving suppression and scale.
	ImpactBurst.spawn(self, pos, config.element, config.vfx_scale * scale_multiplier, 1.0, GAME)

func _play_optional(sound_id: StringName) -> void:
	if sound_id != &"" and sound_id != &"__none__" and AudioMgr.sound_path(sound_id) != "":
		AudioMgr.play_sfx(sound_id, 0.0, get_instance_id())

func _faction(subject: Object) -> int:
	return int(subject.get("faction")) if is_instance_valid(subject) and subject.get("faction") != null else -1

func _may_present(subject: Node3D) -> bool:
	return is_instance_valid(subject) and _may_present_at(_faction(subject), subject.global_position)

func _may_present_at(faction: int, pos: Vector3) -> bool:
	if _suppressed or _ended or not is_instance_valid(_world) or not is_inside_tree():
		return false
	if faction == int(_world.get("player_faction")):
		return true
	var fog: Object = _world.fog() if _world.has_method("fog") else null
	# Missing sight knowledge must not reveal foreign actions during admission.
	return is_instance_valid(fog) and fog.is_visible_now(pos)

func _process(_delta: float) -> void:
	var alive: Array[Dictionary] = []
	for entry: Dictionary in _travel:
		var projectile: Node3D = entry.projectile.get_ref()
		var accent: Node3D = entry.accent.get_ref()
		if not is_instance_valid(accent):
			continue
		if not is_instance_valid(projectile) or not projectile.is_visible_in_tree() or not _may_present_at(entry.faction, projectile.global_position):
			accent.queue_free()
		else:
			alive.append(entry)
	_travel = alive

func _remove_projectile_accent(projectile: Node3D) -> void:
	var old := projectile.get_node_or_null(NodePath(str(ACCENT_NAME)))
	if old != null:
		projectile.remove_child(old)
		old.queue_free()

func clear() -> void:
	AudioMgr.stop_sfx_owner(get_instance_id())
	for entry: Dictionary in _travel:
		var accent: Node = entry.accent.get_ref()
		if is_instance_valid(accent):
			accent.queue_free()
	_travel.clear()
	for child: Node in get_children():
		child.queue_free()

func _exit_tree() -> void:
	clear()
