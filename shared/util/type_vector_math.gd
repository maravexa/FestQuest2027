## TypeVectorMath — matrix math helpers for deck type composition analysis.
## Used by AI systems and analytics to reason about [Living, Undead, Mech] ratios.
class_name TypeVectorMath
extends Node

## Counts [Living, Undead, Mech] cards in the given id list.
## card_db: the CardDatabase autoload.
static func compute_type_vector(card_ids: Array[StringName], card_db: Node) -> Vector3i:
	var vec: Vector3i = Vector3i.ZERO
	for cid: StringName in card_ids:
		var card: CardDefinition = card_db.get_card(cid)
		if card == null:
			continue
		match card.living_type:
			Constants.LivingType.LIVING:
				vec.x += 1
			Constants.LivingType.UNDEAD:
				vec.y += 1
			Constants.LivingType.MECH:
				vec.z += 1
	return vec

## Converts an integer type vector to normalized float ratios summing to 1.0.
static func normalize(vec: Vector3i) -> Vector3:
	var total: int = vec.x + vec.y + vec.z
	if total == 0:
		return Vector3.ZERO
	return Vector3(float(vec.x), float(vec.y), float(vec.z)) / float(total)

## Standard dot product of two Vector3 values.
static func dot_product(a: Vector3, b: Vector3) -> float:
	return a.dot(b)

## Computes the effective heal impact of a heal_row against a normalized deck composition.
## heal_row: a row from Constants.HealEffMatrix (e.g. HealEffMatrix["heal"]).
## target_composition: normalized type vector of the target deck/party.
static func heal_effectiveness(heal_row: Vector3, target_composition: Vector3) -> float:
	return heal_row.dot(target_composition)
