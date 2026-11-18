## Card-derived sword, bow and spell weapons. Zoom changes FOV, never reach.
class_name IAWeapon
extends Resource

const DISTANCE_RANGE := 55.0
const DAMAGE_MULTIPLIER := 2

func zoom_levels() -> Array[float]:
	match ammo_type:
		Constants.AttackType.RANGED: return [45.0, 37.5, 30.0]
		Constants.AttackType.SPELL: return [25.0, 20.0, 15.0, 10.0]
	return []

@export_group("Identity")
## Stable id for the weapon (derived from the source card + slot). StringName for fast comparison.
@export var weapon_id: StringName = &""
@export var display_name: String = "Ability"
## The card this ability-weapon was derived from (portrait / provenance).
@export var source_card_id: StringName = &""
## True for a defense-slot ability; false for attack. Glow always comes from element.
@export var is_defense: bool = false

@export_group("Ammo / style")
## Which ammo pool this weapon draws from (also its firing STYLE): MELEE / RANGED / SPELL.
@export var ammo_type: Constants.AttackType = Constants.AttackType.MELEE
## Rays per strike (one for all three supported weapon styles). One ammo unit per strike.
@export var pellets: int = 1
## Half-angle of the pellet spread cone in degrees (0 = pin-point accurate).
@export var spread_deg: float = 0.0

@export_group("Ballistics")
## Shots per second (gates fire()).
@export var fire_rate: float = 4.0
## Damage dealt per hitscan pellet (Arena-scaled from the card attack/defense stat).
@export var damage: int = 10 * DAMAGE_MULTIPLIER
## Maximum hitscan range in world units.
@export var range: float = 60.0

@export_group("Element / VFX")
## On-hit element carried by the shot (drives the tracer/impact palette).
@export var element: Constants.ElementType = Constants.ElementType.PHYSICAL
## 0–100 chance the element procs on hit (carried from the ability; cosmetic in the bootstrap).
@export var proc_chance: int = 0
@export var cast_sound_id: StringName = &""
@export var sound_effect_id: StringName = &""
@export var impact_particle_id: StringName = &""
## The unified projectile SHAPE (ProjectileShape.Kind int; 0 = Auto). Cosmetic only.
@export var projectile_shape: int = 0
## Projectile/impact VFX size multiplier (cosmetic only).
@export var vfx_scale: float = 1.0


## Build an ability-weapon from a card's attack (is_defense = false) or defense (true) ability. Falls
## back to the other ability, then to a bare melee default, so a slot is ALWAYS populated. Damage comes
## from the shared CardStatProfile kernel (attack stat for the attack slot, shield stat for defense).
static func from_card_ability(card: CardDefinition, is_defense: bool) -> IAWeapon:
	var w := IAWeapon.new()
	w.is_defense = is_defense
	if card != null:
		w.source_card_id = card.id
	var ability: CardAbility = null
	if card != null:
		ability = card.defense_ability if is_defense else card.attack_ability
		if ability == null:
			ability = card.attack_ability if is_defense else card.defense_ability
	var atype: int = ability.attack_type if ability != null else Constants.AttackType.MELEE
	w.ammo_type = atype
	w.element = ability.element if ability != null else Constants.ElementType.PHYSICAL
	w.proc_chance = ability.elemental_chance if ability != null else 0
	w.cast_sound_id = ability.cast_sound_id if ability != null else &""
	w.sound_effect_id = ability.sound_effect_id if ability != null else &""
	w.impact_particle_id = ability.impact_particle_id if ability != null else &""
	w.projectile_shape = ability.projectile_shape if ability != null else 0
	w.vfx_scale = ability.vfx_scale if ability != null else 1.0

	# Damage from the card stats: attack stat for the attack slot, shield stat for the defense slot.
	var base_damage: int
	if is_defense:
		base_damage = maxi(CardStatProfile.shield_for_stance(card, Constants.Stance.DEFENSE), 1)
	else:
		base_damage = maxi(CardStatProfile.attack_for_stance(card, Constants.Stance.ATTACK), 1)

	var style: Dictionary = _style_for(atype)
	w.range = style["range"]
	w.pellets = style["pellets"]
	w.spread_deg = style["spread_deg"]
	# Damage per strike derives from the shared card stat.
	w.damage = maxi(ceili(float(base_damage) / float(maxi(w.pellets, 1))), 1) * DAMAGE_MULTIPLIER
	# Fire rate: the style base nudged slightly by the card's speed stat (a faster Icon cycles faster).
	var speed: int = maxi(card.speed, 1) if card != null else 1
	w.fire_rate = float(style["fire_rate"]) * (1.0 + float(speed) * 0.02)

	w.display_name = _weapon_name(card, ability)
	w.weapon_id = StringName("%s_%s" % [String(w.source_card_id), "def" if is_defense else "atk"])
	return w


## A fresh, independent copy of this weapon (its own Resource instance) — pickups carry a copy so a
## dropped weapon never shares state with the pawn it fell from.
func make_instance() -> IAWeapon:
	return duplicate(true) as IAWeapon


## Short style tag for the HUD: SWORD / BOW / SPELL.
func style_label() -> String:
	match ammo_type:
		Constants.AttackType.RANGED:
			return "BOW"
		Constants.AttackType.SPELL:
			return "SPELL"
		_:
			return "SWORD"


# ---------------------------------------------------------------------------
# Style / ammo tables (keyed by AttackType) — the three weapon styles lives here.
# ---------------------------------------------------------------------------

## Firing style for an AttackType: range / fire_rate / pellets / spread. MELEE is a single short-range strike.
static func _style_for(atype: int) -> Dictionary:
	match atype:
		Constants.AttackType.RANGED:
			return {"range": DISTANCE_RANGE, "fire_rate": 2.0, "pellets": 1, "spread_deg": 0.0}
		Constants.AttackType.SPELL:
			return {"range": DISTANCE_RANGE, "fire_rate": 1.1, "pellets": 1, "spread_deg": 0.0}
		_:
			return {"range": 2.5, "fire_rate": 2.0, "pellets": 1, "spread_deg": 0.0}


## The three ammo types, in HUD order.
static func ammo_types() -> Array[int]:
	return [Constants.AttackType.MELEE, Constants.AttackType.RANGED, Constants.AttackType.SPELL]


## Starting ammo a fresh pawn holds for an ammo type.
static func start_ammo(atype: int) -> int:
	match atype:
		Constants.AttackType.RANGED:
			return 90
		Constants.AttackType.SPELL:
			return 15
		_:
			return 30


## Ammo granted by an ammo-orb pickup of this type.
static func pickup_ammo(atype: int) -> int:
	match atype:
		Constants.AttackType.RANGED:
			return 40
		Constants.AttackType.SPELL:
			return 6
		_:
			return 12


## Display name for the weapon: the ability's name, else the card name, else a generic label.
static func _weapon_name(card: CardDefinition, ability: CardAbility) -> String:
	if ability != null and ability.ability_name != "":
		return ability.ability_name
	if card != null and card.card_name != "":
		return card.card_name
	return "Ability"
