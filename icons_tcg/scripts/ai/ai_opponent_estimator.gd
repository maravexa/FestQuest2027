## AIOpponentEstimator — running estimate of the player's deck composition
## based on observed plays. Only used at difficulty tier 3+.
## Now tracks card class distribution and element stacks seen.
##
## NOTE: recording is live (TCGMatchManager calls record_play on every player
## card play), but the query methods below are not yet consumed — tier-3+
## adaptive scoring is a roadmap item. When wiring it, feed
## get_estimated_type_vector() into AIPlayScorer's heal/steal decisions
## (e.g. deprioritize HEAL into undead-heavy decks, prioritize gear steal
## against mech-heavy decks).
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
func get_confidence() -> float:
	return minf(float(observed_cards.size()) / 10.0, 1.0)

## Returns the observed card class distribution (tier 3+ only).
## {CardClass: int} count.
func get_class_distribution(tier: int = 1) -> Dictionary:
	if tier < 3:
		return {}
	var dist: Dictionary = {}
	for card: TCGCardInstance in observed_cards:
		var cc: Constants.CardClass = card.definition.card_class
		dist[cc] = dist.get(cc, 0) + 1
	return dist

## Estimates how many Icons the opponent might have based on observations.
func estimate_icon_count(tier: int = 1) -> int:
	var dist: Dictionary = get_class_distribution(tier)
	return dist.get(Constants.CardClass.ICON, 0)
