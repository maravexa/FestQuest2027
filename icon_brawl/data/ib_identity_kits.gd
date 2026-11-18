extends RefCounted
## Hand-authored Season 25 defaults. Saved fighter variants use their own move table.

const Catalog = preload("res://icon_brawl/data/ib_fighter_catalog.gd")
const MAGE_SPEED := {&"mg_ice_mage_ram": 6.3, &"mg_heal_mage_misha": 7.0, &"mg_arch_mage_mara": 7.5, &"mg_fire_mage_mik": 8.6}
const CASTER_MOVES := {
	&"mg_arch_mage_mara": [
		{ "name": "Ball Lightning", "preset": "charge_shot", "damage": 2.6, "bonus": 1.65, "speed": 5.8, "life": 3.0, "stun": 0.65, "element": 1 },
		{ "name": "Sparks", "preset": "projectile", "damage": 0.65, "speed": 8.0, "life": 0.48, "wave": 0.31, "stun": 0.30, "element": 1 },
		{ "name": "Thunderbolt", "preset": "burst", "action": &"lightning", "damage": 2.25, "radius": 1.65, "stun": 0.45, "air": &"bounce", "element": 1, "pose": &"rise" },
		{ "name": "Greater Ward", "preset": "burst", "action": &"ward", "ward": 1, "element": 1, "cooldown": 8.0 },
	],
	&"mg_ice_mage_ram": [
		{ "name": "Iceball", "preset": "charge_shot", "damage": 1.9, "bonus": 1.3, "speed": 9.0, "life": 1.8, "freeze": 0.55, "element": 2 },
		{ "name": "Frost Shot", "preset": "projectile", "damage": 1.1, "speed": 10.0, "life": 0.50, "wave": 0.17, "freeze": 0.27, "element": 2 },
		{ "name": "Ice Mist", "preset": "burst", "action": &"mist", "damage": 1.25, "radius": 2.1, "freeze": 0.85, "air": &"float", "duration": 2.5, "element": 2, "pose": &"rise" },
		{ "name": "Ice Ward", "preset": "burst", "action": &"ward", "ward": 2, "element": 2, "cooldown": 8.0 },
	],
	&"mg_fire_mage_mik": [
		{ "name": "Fireball", "preset": "charge_shot", "damage": 2.2, "bonus": 1.3, "speed": 12.5, "life": 1.6, "burn": 2.0, "element": 0 },
		{ "name": "Short Flame", "preset": "projectile", "damage": 1.20, "speed": 13.0, "life": 0.43, "wave": 0.23, "burn": 2.0, "element": 0 },
		{ "name": "Fire Disk", "preset": "spin", "damage": 0.86, "active": 0.65, "radius": 1.7, "air": &"glide", "duration": 2.15, "burn": 2.0, "element": 0, "pose": &"spin" },
		{ "name": "Fire Ward", "preset": "burst", "action": &"ward", "ward": 3, "element": 0, "cooldown": 7.0 },
	],
	&"mg_heal_mage_misha": [
		{ "name": "Arcane Ball", "preset": "projectile", "damage": 1.9, "speed": 8.2, "life": 1.75, "radius": 0.80, "element": 4 },
		{ "name": "Arcane Bolt", "preset": "projectile", "damage": 1.35, "speed": 24.0, "life": 0.62, "radius": 0.36, "element": 4 },
		{ "name": "Healing Mist", "preset": "burst", "action": &"healing", "damage": 2.2, "radius": 2.45, "air": &"glide", "duration": 2.2, "element": 6, "pose": &"rise" },
		{ "name": "Arcane Barrier", "preset": "burst", "action": &"barrier", "radius": 2.2, "element": 4, "cooldown": 9.0 },
	],
}
const RUNNERS := [&"tf_slippin_cyd", &"tf_sliding_christian"]
const RIO := &"il_blademaster_rio"
const RUNNER_MOVES := [
	{ "name": "Shoulder Check", "preset": "burst", "damage": 1.05, "pose": &"dash" },
	{ "name": "Power Slide", "preset": "dash", "damage": 1.45, "radius": 0.93, "action": &"slide", "pose": &"sweep" },
	{ "name": "Triple Hop", "preset": "recovery", "action": &"footstool", "damage": 0.82, "air": &"footstool", "duration": 3.5, "pose": &"rise" },
	{ "name": "Divebomb", "preset": "burst", "action": &"dive", "damage": 1.5, "stun": 0.55, "pose": &"air_down" },
]
const RIO_MOVES := [
	{ "name": "Double-Blade Strike", "preset": "breaker", "damage": 2.45, "charge": true, "bonus": 1.1, "radius": 1.12, "pose": &"blade_a" },
	{ "name": "Blade Chain", "preset": "multi", "damage": 0.78, "action": &"blade_chain", "pose": &"blade_a" },
	{ "name": "Two-Blade Cyclone", "preset": "spin", "damage": 0.80, "radius": 1.65, "air": &"glide", "duration": 0.75, "pose": &"spin" },
	{ "name": "Counter-Parry", "preset": "burst", "action": &"parry", "pose": &"uppercut", "cooldown": 1.05 },
]

static func moves_for(id: StringName) -> Array:
	if CASTER_MOVES.has(id):
		return CASTER_MOVES[id]
	if id in RUNNERS:
		return RUNNER_MOVES
	return RIO_MOVES if id == RIO else []


static func specials(id: StringName) -> Array[IBAttackDef]:
	var result: Array[IBAttackDef] = []
	var kit := moves_for(id)
	if kit.is_empty():
		return result
	var data := Catalog.create(str(id))
	for spec: Dictionary in kit:
		data.moves["0:2:0"].preset = spec.preset
		var move := Catalog.resolve(data, "0:2:0")
		move.id = StringName(str(spec.name).to_snake_case())
		move.damage_mult = spec.get("damage", 1.0)
		move.radius = spec.get("radius", move.radius)
		move.active = spec.get("active", move.active)
		move.chargeable = spec.get("charge", move.chargeable)
		move.charge_bonus = spec.get("bonus", move.charge_bonus)
		move.kit = spec
		match StringName(spec.get("action", &"")):
			&"slide":
				move.active = 0.36
				move.recovery = 0.26
				move.dash_speed = 14.0
				move.reach = 1.15
			&"parry":
				move.startup = 0.035
				move.active = 0.25
				move.recovery = 0.31
			&"blade_chain":
				move.startup = 0.075
				move.active = 0.16
				move.recovery = 0.24
				move.hit_count = 1
			&"footstool":
				move.recovery = 0.11
		if spec.has("element"):
			var element: int = spec.element
			move.presentation = {"cast_particle": "common_lightning_bolt" if spec.get("action") == &"lightning" else "",
				"hit_particle": ElementParticleDefaults.IMPACT_BY_ELEMENT.get(element, ""),
				"cast_sound": "", "hit_sound": ""}
		result.append(move)
	return result


static func tune_basics(id: StringName, move: IBAttackDef) -> void:
	if MAGE_SPEED.has(id):
		move.damage_mult *= 0.58
		move.reach *= 0.72
		move.radius *= 0.76
		move.startup *= 1.30
		move.recovery *= 1.16
	elif id in RUNNERS:
		move.damage_mult *= 1.22
		move.startup *= 0.88
		if move.id == &"sweep":
			move.active *= 1.25
	elif id == RIO:
		move.reach *= 1.18
		move.damage_mult *= 1.12
