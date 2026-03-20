## AIOpponentEstimator — running estimate of the player's deck composition
## based on observed plays. Only used at difficulty tier 3+.
class_name AIOpponentEstimator
extends RefCounted

## All cards observed being played by the opponent.
var observed_cards: Array[TCGCardInstance] = []

## Records a card play for estimation tracking.
func record_play(card: TCGCardInstance) -> void:
	observed_cards.append(card)

## Returns the estimated type vector from observed plays (normalized).
## At tier 1-2, returns a flat [0.33, 0.33, 0.33] estimate.
func get_estimated_type_vector(tier: int = 1) -> Vector3:
	if tier < 3:
		return Vector3(0.33, 0.33, 0.33)
	if observed_cards.is_empty():
		return Vector3(0.33, 0.33, 0.33)
	var vec: Vector3i = Vector3i.ZERO
	for card: TCGCardInstance in observed_cards:
		match card.definition.living_type:
			Constants.LivingType.LIVING:
				vec.x += 1
			Constants.LivingType.UNDEAD:
				vec.y += 1
			Constants.LivingType.MECH:
				vec.z += 1
	return TypeVectorMath.normalize(vec)

## Returns confidence level (0.0 to 1.0) based on number of observations.
## More observations = higher confidence. Caps at 1.0 after 10 observations.
func get_confidence() -> float:
	return minf(float(observed_cards.size()) / 10.0, 1.0)
