extends Node3D
## Exercises the actual ranged input, chamber, fuel clock and cone against a damageable fixture.

class DamageTarget extends StaticBody3D:
	var hits := 0
	var burn_only := true

	func apply_damage_packet(packet: DamagePacket, _source: Node) -> void:
		hits += 1
		burn_only = burn_only and packet.slash == 0.0 and packet.pierce == 0.0 \
			and packet.chop == 0.0 and packet.blunt == 0.0 and packet.riders.size() == 1 \
			and packet.riders[0].kind == &"burn"


var _failures := 0
var _ignitions := 0


func _ready() -> void:
	var profile := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if profile.is_empty() or not OS.get_user_data_dir().begins_with(profile + "/"):
		_check("isolated profile required", false)
		AudioMgr.request_quit(1)
		return
	call_deferred("_exercise")


func _exercise() -> void:
	AudioMgr.set_muted(&"master", true)
	AudioMgr.sfx_started.connect(func(id: StringName, _stream: AudioStream, _player: AudioStreamPlayer) -> void:
		if id == &"attack_fire":
			_ignitions += 1)

	var body := CharacterBody3D.new()
	add_child(body)
	var model := Node3D.new()
	body.add_child(model)
	var ranged := OverworldRanged.new()
	body.add_child(ranged)
	ranged.setup(body, model)
	var forward := _target(Vector3(0.0, 1.1, 3.0))
	var sideways := _target(Vector3(3.0, 1.1, 0.0))
	var instance := RangedStateStore.create_instance(&"bp_flamespitter_davy")
	_check("Davy's Breath equips", EquipmentMgr.equip(String(instance)))
	ranged.on_press()
	_check("empty press has no flame or ignition", ranged._flame_beam == null and _ignitions == 0)
	await get_tree().physics_frame
	await get_tree().physics_frame

	RangedStateStore.add_round(instance, &"rum_bottle", 1)
	ranged.on_press()
	var beam := ranged._flame_beam
	_check("successful press starts a beam and one CC0 cue", is_instance_valid(beam) and _ignitions == 1)
	if not is_instance_valid(beam):
		AudioMgr.request_quit(1)
		return
	_check("beam points down the damage cone", (-beam.global_basis.z).is_equal_approx(Vector3.BACK))
	_check("beam shares preset texture with bounded particles", beam._flames.mesh.material.albedo_texture
		== OverworldRanged.FLAME_BEAM_PRESET.make_texture() and beam._flames.amount <= beam.MAX_PARTICLES)
	model.rotation.y = PI * 0.5
	ranged.tick(RangedConstants.FLAMESPITTER_TICK_INTERVAL * 0.5)
	_check("aim follows the muzzle between burn pulses", (-beam.global_basis.z).is_equal_approx(Vector3.RIGHT) and forward.hits == 1)
	model.rotation.y = 0.0
	ranged.tick(RangedConstants.FLAMESPITTER_TICK_INTERVAL * 0.5)
	_check("held trigger reuses one emitter and cue", ranged._flame_beam == beam and _ignitions == 1)
	_check("only targets in the original cone burn", forward.hits == 2 and forward.burn_only and sideways.hits == 0)
	ranged.tick(RangedConstants.FLAMESPITTER_TICK_INTERVAL)
	ranged.tick(RangedConstants.FLAMESPITTER_TICK_INTERVAL)
	_check("one unit spent after four original burn ticks", RangedStateStore.loaded_count(instance) == 0 and forward.hits == 4)
	_check("fuel depletion stops the beam", ranged._flame_beam == null and not beam.visible)
	ranged.on_release()
	await get_tree().process_frame
	_check("depleted beam is freed", not is_instance_valid(beam))

	for stop_kind: String in ["release", "cancel", "swap", "scene exit"]:
		await get_tree().create_timer(0.08).timeout
		ranged.tick(RangedConstants.FLAMESPITTER_TICK_INTERVAL)
		RangedStateStore.add_round(instance, &"rum_bottle", 1)
		ranged.on_press()
		beam = ranged._flame_beam
		_check(stop_kind + " fixture starts a fresh effect", is_instance_valid(beam))
		match stop_kind:
			"release":
				ranged.on_release()
			"cancel":
				ranged.cancel()
			"swap":
				EquipmentMgr.unequip_slot(EquipmentData.Slot.TWO_HANDED)
				ranged.on_release()
				EquipmentMgr.equip(String(instance))
			"scene exit":
				body.queue_free()
		await get_tree().process_frame
		_check(stop_kind + " removes the effect", not is_instance_valid(beam))

	print("OVERWORLD FLAME BEAM: %s (%d failures)" % ["PASS" if not _failures else "FAIL", _failures])
	AudioMgr.request_quit(1 if _failures else 0)


func _target(at: Vector3) -> DamageTarget:
	var target := DamageTarget.new()
	target.collision_layer = 1 << 2
	target.position = at
	var shape := CollisionShape3D.new()
	shape.shape = SphereShape3D.new()
	target.add_child(shape)
	add_child(target)
	return target


func _check(label: String, condition: bool) -> void:
	print(("PASS " if condition else "FAIL ") + label)
	if not condition:
		_failures += 1
