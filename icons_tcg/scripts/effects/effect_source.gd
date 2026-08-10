## EffectSource — the shared vocabulary for "who granted this effect".
##
## Every system that records an active modifier on a creature (specials, auras, kill triggers,
## element ticks, on-hit procs) stores TWO display-only strings alongside it: a source NAME (the card
## or ability responsible) and a source KIND (this creature, an ally, an enemy, a special card, gear,
## an element). ActiveEffectCollector passes both to the preview's Active Effects column, which
## renders them as "(Bloodlust : Self)" / "(Shield Wall : Special)".
##
## Nothing here is ever read by combat logic — these strings exist purely so a player can see WHY a
## creature has +1 DMG without reading back through the combat log.
class_name EffectSource

## Granted by the creature's own keyword or ability (BLOODLUST, FORMATION, COMMAND...).
const SELF: String = "Self"
## Broadcast by a friendly creature on the board (VALOR, TENURE, COMPANION partner...).
const ALLY: String = "Ally"
## Inflicted by the opposing side (a STUN proc, a debuff attack).
const ENEMY: String = "Enemy"
## Applied by a SPECIAL card.
const SPECIAL: String = "Special"
## Applied by an equipped gear card (weapon / shield / armor / amulet / potion).
const GEAR: String = "Gear"
## Driven by accumulated element stacks (FROST freeze, POISON ticks).
const ELEMENT: String = "Element"

## Renders an attribution as "(Name : Kind)" — the format the Active Effects column shows.
## Returns "" when there is no name to attribute (nothing is rendered in that case), and falls back
## to just "(Name)" when the kind is unknown.
static func format(source_name: String, source_kind: String) -> String:
	if source_name == "":
		return ""
	if source_kind == "":
		return "(%s)" % source_name
	return "(%s : %s)" % [source_name, source_kind]

## Human-readable form of a keyword id: &"BLOODLUST" -> "Bloodlust", &"MAGIC_CIRCLE" -> "Magic Circle".
static func keyword_label(keyword: StringName) -> String:
	return str(keyword).capitalize()

## The kind describing `applier` from `receiver`'s point of view: its own ability, a friendly
## creature's, or an opponent's. Both sides use controller_is_player (not owner_is_player) so a
## stolen creature is attributed to whoever is actually commanding it right now.
static func relation(applier: TCGCardInstance, receiver: TCGCardInstance) -> String:
	if applier == null or receiver == null:
		return ""
	if applier == receiver:
		return SELF
	return ALLY if applier.controller_is_player == receiver.controller_is_player else ENEMY

## Display name of the card applying an effect. "" when the card or its definition is missing,
## which renders as no attribution line at all.
static func card_name(card: TCGCardInstance) -> String:
	if card == null or card.definition == null:
		return ""
	return card.definition.card_name

## Where a keyword that `creature` has actually comes from, as {name: String, kind: String} for the
## Active Effects column. One of the creature's own abilities reports the KEYWORD as SELF
## ("(Bloodlust : Self)") — deliberately the keyword and not the ability's authored name, since the
## cards carrying BLOODLUST name that ability things like "Arcane Bolt", which would tell the player
## nothing about the bonus they are looking at. An equipped gear card reports the gear's name as
## GEAR (there the card name IS the identifying thing), and a keyword present only through a
## friendly TENURE / MAGNUM_OPUS broadcast reports as ALLY. Mirrors the search order of
## TCGCardInstance.has_intrinsic_keyword() so the attribution names whatever actually granted it.
static func describe_keyword_source(creature: TCGCardInstance, keyword: StringName) -> Dictionary:
	var label: String = keyword_label(keyword)
	if creature == null:
		return {"name": label, "kind": SELF}
	var definition: CardDefinition = creature.definition
	if definition != null:
		for ability: Variant in [definition.attack_ability, definition.defense_ability, definition.class_ability]:
			var ab: CardAbility = ability as CardAbility
			if ab != null and str(ab.keyword) == str(keyword):
				return {"name": label, "kind": SELF}
		for kw: StringName in definition.keywords:
			if str(kw) == str(keyword):
				return {"name": label, "kind": SELF}
	for gear: Variant in [creature.equipped_weapon, creature.equipped_shield_gear, creature.equipped_armor, creature.equipped_amulet]:
		var gear_card: TCGCardInstance = gear as TCGCardInstance
		if gear_card == null or gear_card.definition == null:
			continue
		if gear_card.has_intrinsic_keyword(keyword):
			return {"name": gear_card.definition.card_name, "kind": GEAR}
	# Not intrinsic anywhere, so it can only be here through a friendly broadcast aura.
	if creature.has_keyword(keyword):
		return {"name": label, "kind": ALLY}
	return {"name": label, "kind": SELF}
