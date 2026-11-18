extends Node3D
## Stationary effects. The existing combat resolver advances this state on the host.
const Visual = preload("res://icon_brawl/scripts/render/ib_spell_visual.gd")

var caster: IBFighter
var shape: int
var combat: Dictionary
var radius: float
var remaining: float
var healing := false
var network_id := 0
var _touched: Dictionary = {}


func configure(source: IBFighter, look: int, pos: Vector3, blast: Dictionary, seconds: float, is_healing: bool) -> void:
	caster = source
	shape = look
	combat = blast.duplicate(true)
	combat.attack_source = &"field"
	_touched = combat.get("prior_contacts", {}).duplicate()
	radius = float(blast.radius)
	remaining = seconds
	healing = is_healing
	global_position = pos
	var mesh := Visual.build(shape, int(combat.element))
	mesh.scale = Vector3.ONE * radius
	add_child(mesh)


func contains(point: Vector3) -> bool:
	return global_position.distance_squared_to(point) <= radius * radius


func resolve(delta: float, resolver: IBCombatResolver, fighters: Array[IBFighter]) -> void:
	if is_queued_for_deletion():
		return
	if not is_instance_valid(caster) or caster._ko_pending:
		queue_free()
		return
	if combat.get("follow_caster", false):
		global_position = caster.hurt_center()
		combat.world_pos = global_position
	if shape != Visual.BARRIER:
		for target: IBFighter in fighters:
			var id := target.get_instance_id()
			if target._ko_pending or not target.visible or _touched.has(id) or not contains(target.hurt_center()):
				continue
			var friendly: bool = caster.match_ctrl.are_allies(caster, target)
			var undead := target.definition.living_type == Constants.LivingType.UNDEAD
			if healing and friendly and not undead:
				_touched[id] = true
				target.damage_model.damage_percent = maxf(0.0, target.damage_model.damage_percent - float(combat.strength))
			elif (undead if healing else not friendly) and not target.is_invulnerable():
				_touched[id] = true
				resolver._apply_hit(caster, combat, target)
	remaining -= delta
	if remaining <= 0.0:
		queue_free()
