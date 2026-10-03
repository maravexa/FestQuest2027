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
