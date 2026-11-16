## AIPersonality — defines an AI opponent's behavioral strategy and difficulty.
class_name AIPersonality
extends Resource

@export_group("Identity")
@export var personality_id: StringName = &""
@export var mode: Constants.AIPersonalityMode = Constants.AIPersonalityMode.DEFENSIVE

@export_group("Difficulty")
## Difficulty tier 1–4. Controls execution quality, not strategy.
@export var difficulty_tier: int = 1

@export_group("Features")

## Feature names are parsed by AIFeatures. "all" enables adopted features and excludes experiments;
## "none" disables optional features. The simulator can configure the two seats independently.

@export var ai_features: PackedStringArray = ["all"]

@export_group("Split Personality")
## If true, this personality can flip to secondary_mode when a BoardCondition is met.
@export var is_split_personality: bool = false
@export var secondary_mode: Constants.AIPersonalityMode = Constants.AIPersonalityMode.DEFENSIVE
## The BoardCondition resource that triggers the personality flip.
@export var flip_trigger: Resource = null


## Authored deck grades select execution quality; custom decks retain the middle default.
static func tier_for_deck(deck: DeckDefinition) -> int:
	if deck == null:
		return 2
	if deck.campaign_difficulty > 0:
		return clampi(deck.campaign_difficulty, 1, 4)
	var name_upper: String = deck.deck_name.strip_edges().to_upper()
	if name_upper.begins_with("COMMON"):
		return 1
	if name_upper.begins_with("ODD"):
		return 2
	if name_upper.begins_with("RARE"):
		return 3
	if name_upper.begins_with("EXOTIC") or name_upper.begins_with("TOURNAMENT"):
		return 4
	return 2
