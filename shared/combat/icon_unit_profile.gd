## IconUnitProfile — the shared "Icon card → playable 3D unit" standard.
##
## Every layer that fields an Icon as a live 3D character (Empire Icon today; Icon Arena and Icon
## Brawl next) repeats the same two steps: (1) read a CardDefinition's base combat stats, and (2)
## build its 3D model + attach the humanoid animator. This RefCounted factors BOTH so the fighter,
## the shooter pawn, and the RTS unit derive units identically instead of re-implementing EIUnit.setup.
##
## Scope on purpose (mirrors CardStatProfile): this is CARD-DATA ONLY — no gear, auras, element
## stacks, or match-state buffs. Layers layer their own runtime math (knockback %, shield regen,
## research bonuses) on top of these base values. It does not replace CardStatProfile; it composes it.
##
## "Icon rank" = Constants.CardClass.ICON. icon_cards() is the one place the roster filter lives, so
## "any Icon-rank card is a playable unit" is standardized rather than hand-rolled per layer.
class_name IconUnitProfile
extends RefCounted

## The card this profile was derived from. Kept so callers can reach special_ability, keywords,
## faction, rarity, and the 3D model fields without re-passing the definition.
var definition: CardDefinition = null

## Base hit points (card.hp). Layers multiply/scale as they see fit (e.g. EIUnit's role scaling,
## Icon Brawl's hp*10 red-zone threshold).
var hp: int = 1
## Base shield (card.defense, via CardStatProfile in DEFENSE stance). Drives shield bars / shield rings.
var shield_base: int = 0
## Base per-hit attack (card.attack, via CardStatProfile in ATTACK stance).
var attack: int = 1
## Movement/turn speed stat (card.speed).
var speed: int = 1
## MELEE / RANGED / SPELL — fixes range tier and projectile behaviour.
var attack_type: Constants.AttackType = Constants.AttackType.MELEE
## On-hit element carried by the attack ability (PHYSICAL when none).
var element: Constants.ElementType = Constants.ElementType.PHYSICAL
## 0–100 chance the attack's element procs on hit.
var proc_chance: int = 0


## Build a stat profile from a card. Uses CardStatProfile so the formula matches every other layer.
## Stances are fixed (ATTACK for offense, DEFENSE for the shield read) because action games have no
## stance toggle — they want the card's "full" attack and "full" shield baseline.
static func from_card(card: CardDefinition) -> IconUnitProfile:
	var p := IconUnitProfile.new()
	p.definition = card
	if card == null:
		return p
	p.hp = maxi(card.hp, 1)
	p.shield_base = CardStatProfile.shield_for_stance(card, Constants.Stance.DEFENSE)
	p.attack = CardStatProfile.attack_for_stance(card, Constants.Stance.ATTACK)
	p.speed = maxi(card.speed, 1)
	p.attack_type = CardStatProfile.attack_type(card)
	p.element = CardStatProfile.element(card)
	p.proc_chance = CardStatProfile.proc_chance(card)
	return p


## The card's special ability (the elemental "ulti" / Icon Brawl special attack), or null. Falls back
## to the attack ability the same way CardDefinition.get_special_ability does.
func get_special() -> CardAbility:
	if definition == null:
		return null
	return definition.get_special_ability()


## Build the unit's 3D visual and attach the humanoid animator, returning {model, animator}.
## `model` is always a Node3D (humanoid when the card sets model_character_id, else a primitive).
## `animator` is a HumanoidAnimator, or null for primitives — callers MUST null-check it (mirrors
## EIUnit). The +PI Y-flip matches EIUnit: authored humanoids face +Z, gameplay forward is -Z.
static func build_unit_visual(card: CardDefinition, shape_override: int = -1) -> Dictionary:
	var model: Node3D = UnitModelFactory.build(card, shape_override)
	if model != null:
		model.rotation.y += PI
	var animator: HumanoidAnimator = null
	if model != null:
		animator = HumanoidAnimator.attach(model)
	return {"model": model, "animator": animator}


## Every playable Icon-rank card available in the given seasons. The single canonical roster filter:
## CardClass.ICON over CardCollectionMgr's owned/available cards. Defaults to S25 to match the
## existing nested layers (Empire Icon / IconsTD). Always returns a typed array (possibly empty).
static func icon_cards(seasons: Array = [Constants.Season.S25]) -> Array[CardDefinition]:
	var out: Array[CardDefinition] = []
	var collection: Node = Engine.get_main_loop().root.get_node_or_null("CardCollectionMgr")
	if collection == null or not collection.has_method("get_available_cards"):
		return out
	for card: CardDefinition in collection.get_available_cards(seasons):
		if card != null and card.card_class == Constants.CardClass.ICON:
			out.append(card)
	return out
