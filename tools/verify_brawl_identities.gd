extends RefCounted
## Real match setup, sampled match input and host combat rules for the seven named kits.

const Visual = preload("res://icon_brawl/scripts/render/ib_spell_visual.gd")
const TARGET := &"il_empress_rachel"
const IDS: Array[StringName] = [
	&"mg_arch_mage_mara", &"mg_ice_mage_ram", &"mg_fire_mage_mik", &"mg_heal_mage_misha",
	&"tf_slippin_cyd", &"tf_sliding_christian", &"il_blademaster_rio",
]
const INPUT: Array[StringName] = [&"", &"brawl_move_right", &"brawl_aim_up", &"brawl_drop"]
var _host: Node
var _match: IBMatchController
var _caster: IBFighter
var _foe: IBFighter
var _checks := 0
var _failures := 0


func run(host: Node) -> int:
	_host = host
	var roster := IDS.duplicate()
	roster.append(TARGET)
	for id in roster:
		CardCollectionMgr.add_card(id, "Brawl identity verification")
	IconBrawlSaveManager.set_deck(roster)
	var speeds: Dictionary = {}
	for id in IDS:
		_match = IBMatchController.new()
		_host.add_child(_match)
		_match.setup({"fighter_id": id, "opponent_id": TARGET, "stage_id": &"ib_flatform", "training": true})
		_caster = _match._fighters[0]
		_foe = _match._fighters[1]
		_foe.set_physics_process(false)
		_check(_caster.definition.id == id and _caster.ability_names().size() == 4, "%s has a real production four-way kit" % id)
		speeds[id] = _caster._run_speed
		for slot in range(4):
			await _prepare()
			var expected: IBAttackDef = _caster.identity_specials[slot]
			await _press(slot, 15 if expected.chargeable else 2)
			_check(_caster._current_move == expected, "%s selects %s through the real input direction" % [id, expected.id])
		match id:
			&"mg_arch_mage_mara": await _verify_mara()
			&"mg_ice_mage_ram": await _verify_ram()
			&"mg_fire_mage_mik": await _verify_mik()
			&"mg_heal_mage_misha": await _verify_misha()
			&"tf_slippin_cyd", &"tf_sliding_christian": await _verify_runner()
			&"il_blademaster_rio": await _verify_rio()
		_match.queue_free()
		await _host.get_tree().process_frame
	_check(speeds[IDS[1]] < speeds[IDS[3]] and speeds[IDS[3]] < speeds[IDS[0]] and speeds[IDS[0]] < speeds[IDS[2]], "Ram is slowest; Misha and Mara sit between Ram and Mik")
	_check(speeds[IDS[4]] > speeds[IDS[2]] and speeds[IDS[5]] > speeds[IDS[2]], "Both sliders outrun the fastest mage")
	print("BRAWL IDENTITIES: %d checks; %d failures" % [_checks, _failures])
	return _failures


func _prepare(height := 0.0, target := Vector3(8, 0.1, 0)) -> void:
	_match._reset_training()
	_caster._meter = 0.0
	_caster.global_position = Vector3(0, height + 0.03, 0)
	_caster._set_facing(1)
	_caster._iframe_time = 0.0
	_foe._iframe_time = 0.0
	_foe.global_position = target
	await _frames(5)


func _press(slot: int, hold := 2) -> void:
	var direction := INPUT[slot]
	if direction != &"":
		Input.action_press(direction)
	Input.action_press(&"brawl_special")
	await _frames(hold)
	Input.action_release(&"brawl_special")
	if direction != &"":
		Input.action_release(direction)


func _verify_mara() -> void:
	_check(_caster._model.name == &"CharacterModel_villager_fem", "Mara wears her saved MakeHuman character")
	_check(_caster.resolved_move(0, IBFighter.AttackDir.SIDE, true).damage_mult < 0.5, "Mara's weak attack uses the mage trade-off")
	await _prepare()
	Input.action_press(&"brawl_special")
	await _frames(3)
	var radius_start := _caster._charge_visual.scale.x
	await _frames(42)
	_check(_caster._charge_visual.scale.x > radius_start * 1.6, "Ball Lightning visibly grows while the button is held")
	Input.action_release(&"brawl_special")
	await _frames(14)
	var shot: Node = _match._projectiles.back().get_ref()
	_check(is_instance_valid(shot) and shot._speed < 7.0 and shot.hitbox.strength > 18.0 and shot.hitbox.kit.stun > 0.5, "Charged Ball Lightning is slow, dangerous and stunning")
	await _prepare(4.0, Vector3(-0.85, 3.3, 0))
	_caster.velocity.x = -3.0
	await _press(2)
	await _frames(12)
	_check(_has_field(Visual.THUNDER) and _caster.velocity.y > 0.0 and _caster.velocity.x < 0.0, "Air Thunderbolt calls a sky strike and bounces along current travel")
	_check(_foe.damage_model.damage_percent > 0.0 and _foe._hitstun_time >= 0.4, "Thunderbolt shocks an opponent on the rear side of the area")
	await _prepare()
	await _press(3)
	await _frames(13)
	_check(_caster.special.ward == 1 and is_equal_approx(_caster.special.ward_points, 60.0), "Greater Ward raises with 60 points of charge")
	_match.spawn_projectile(_foe, _hit(20.0))
	shot = _match._projectiles.back().get_ref()
	_check(_match._resolver._apply_hit(_foe, shot.hitbox, _caster, shot) and shot.owner_fighter == _caster and shot.direction.x > 0.0, "Greater Ward changes the projectile's owner and reverses flight")
	_match._resolver._apply_hit(_foe, _hit(75.0), _caster)
	_check(_caster.special.ward == 0 and _caster.damage_model.damage_percent == 0.0 and not _caster.is_stunned(), "Breaking Greater Ward takes the hit without dazing Mara")


func _verify_ram() -> void:
	await _prepare(4.0, Vector3(0.6, 2.7, 0))
	await _press(2)
	await _frames(17)
	_check(_caster.special.air_mode == &"float" and _caster.special.air_time > 2.0, "Ice Mist starts the long float")
	_check(_foe.special.freeze > 0.2 and _foe.damage_model.damage_percent > 0.0, "Ice Mist damages and freezes a nearby fighter")
	await _prepare()
	await _press(3)
	await _frames(13)
	_match._resolver._apply_hit(_foe, _hit(10.0), _caster)
	_check(is_equal_approx(_caster.damage_model.damage_percent, 2.0) and _foe.special.freeze > 0.0, "Ice Ward absorbs 80% and freezes a melee striker")
	var drained: float = _caster.special.ward_points
	_caster.special.tick(_caster, 0.9)
	_check(_caster.special.ward_points > drained, "Ice Ward regenerates after its quiet period")
	_check(not _caster.special.absorb(5.0, true).get("reflect", false), "Ice Ward absorbs a projectile without returning it")


func _verify_mik() -> void:
	await _prepare(4.0)
	await _press(2)
	await _frames(13)
	_check(_caster.special.air_mode == &"glide" and _caster.special.visual_state()[2] & 8, "Fire Disk spins and starts the glide")
	await _prepare()
	await _press(3)
	await _frames(13)
	_match._resolver._apply_hit(_foe, _hit(10.0), _caster)
	_check(is_equal_approx(_caster.damage_model.damage_percent, 6.0) and _foe.special.burn_rate == 4.0, "Fire Ward absorbs 40% and retaliates for double the ordinary burn rate")
	var prior := _foe.damage_model.damage_percent
	_foe.special.tick(_foe, 0.5)
	_check(is_equal_approx(_foe.damage_model.damage_percent - prior, 2.0), "Fire Ward's burn ticks damage on the attacker")


func _verify_misha() -> void:
	await _prepare(2.5, Vector3(1.15, 2.0, 0))
	_caster.team = 0
	_foe.team = 0
	_caster.damage_model.damage_percent = 20.0
	_foe.damage_model.damage_percent = 25.0
	await _press(2)
	await _frames(17)
	_check(_caster.special.air_mode == &"glide" and _caster.damage_model.damage_percent < 20.0 and _foe.damage_model.damage_percent < 25.0, "Gliding Healing Mist heals both caster and a living teammate")
	_caster.team = -1
	_foe.team = -1
	var original := _foe.definition
	var undead := original.duplicate() as CardDefinition
	undead.living_type = Constants.LivingType.UNDEAD
	_foe.definition = undead
	await _prepare(2.5, Vector3(1.15, 2.0, 0))
	await _press(2)
	await _frames(17)
	_check(_foe.damage_model.damage_percent > 0.0, "Healing Mist damages an undead fighter")
	_foe.definition = original
	await _prepare()
	await _press(3)
	await _frames(13)
	var barrier: Node = _match.spell_fields.back()
	var anchor: Vector3 = barrier.global_position
	_check(barrier.shape == Visual.BARRIER and barrier.remaining > 6.6 and barrier.remaining <= 7.0 and _match.arcane_protects(_caster, _foe), "Arcane Barrier protects the caster for seven seconds")
	_caster.global_position.x = 4.0
	_check(not _match.arcane_protects(_caster, _foe) and barrier.global_position == anchor, "The caster can walk out without moving the barrier")
	_caster.global_position.x = anchor.x
	_check(_match.arcane_protects(_caster, _foe), "Re-entering the stationary barrier restores cover")
	barrier.resolve(7.0, _match._resolver, _match._fighters)
	_check(barrier.is_queued_for_deletion(), "Arcane Barrier expires")


func _verify_runner() -> void:
	await _prepare()
	await _press(1)
	await _frames(14)
	_check(_caster.velocity.x > 8.0 and _caster._crouching, "Power Slide puts a runner in a fast low stance")
	await _prepare()
	await _press(2)
	await _frames(10)
	_check(_caster.special.air_mode == &"footstool" and _caster.special.hops == 2 and _caster.velocity.y > 0.0, "Triple Hop starts with the first hop and two more available")
	for hops_left: int in [1, 0]:
		Input.action_press(&"brawl_jump")
		await _frames(2)
		Input.action_release(&"brawl_jump")
		await _frames(2)
		_check(_caster.special.hops == hops_left, "Triple Hop spends only one extra hop per Jump press")
	_caster.global_position = Vector3(0, 2.1, 0)
	_caster.velocity.y = -8.0
	_foe.global_position = Vector3(0, 0.03, 0)
	await _frames(7)
	_check(_foe.damage_model.damage_percent > 0.0 and _caster.velocity.y > 0.0, "Descending through an opponent's head footstools and rebounds")
	await _prepare()
	await _press(3)
	await _frames(12)
	var ground: float = _match.spell_fields.back().radius
	await _prepare(6.0, Vector3(0.35, 2.3, 0))
	await _press(3)
	var crater := 0.0
	var hit_in_descent := false
	for frame in range(45):
		if _caster.special.air_mode == &"dive" and not _caster.is_on_floor() and _foe.damage_model.damage_percent > 0.0:
			hit_in_descent = _foe._hitstun_time > 0.0
		if _has_field(Visual.DIVE):
			crater = _match.spell_fields.back().radius
			break
		await _frames(1)
	_check(hit_in_descent, "Divebomb hits and stuns a fighter in the falling path before touching the floor")
	_check(crater > ground + 0.70, "A higher Divebomb landing creates a larger stun impact than Ground Smash")


func _verify_rio() -> void:
	for hand in ["RightHand", "LeftHand"]:
		var attach := _caster._model.find_child(hand, true, false)
		_check(attach != null and attach.has_node("EquipMesh"), "Rio wears a real cutlass on " + hand)
	await _prepare()
	await _press(1)
	for frame in range(27):
		if _caster._attack_state == IBFighter.AttackState.RECOVERY: break
		await _frames(1)
	Input.action_press(&"brawl_special")
	await _frames(2)
	Input.action_release(&"brawl_special")
	_check(_caster.special.chain_left == 1 and _caster._attack_motion == &"blade_b", "Blade Chain accepts a follow-up during recovery and advances to blade two")
	await _prepare()
	await _press(3)
	await _frames(6)
	_match._resolver._apply_hit(_foe, _hit(12.0), _caster)
	_check(_caster.damage_model.damage_percent == 0.0 and _foe.damage_model.damage_percent > 0.0 and _caster.special.parry == 0.0, "Counter-Parry absorbs a melee commitment and counters once")


func _hit(strength: float) -> Dictionary:
	return {"world_pos": _caster.hurt_center(), "radius": 0.55, "strength": strength,
		"element": 5, "kind": 0, "knock_dir": Vector3(-1.0, 0.25, 0.0), "knock_scale": 0.5, "priority": 1}


func _has_field(shape: int) -> bool:
	for field in _match.spell_fields:
		if is_instance_valid(field) and not field.is_queued_for_deletion() and field.shape == shape:
			return true
	return false


func _frames(count: int) -> void:
	for frame in range(count):
		await _host.get_tree().physics_frame


func _check(ok: bool, message: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error(message)
