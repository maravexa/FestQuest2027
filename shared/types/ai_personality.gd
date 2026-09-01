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
## Named AI decision features this seat runs with (parsed by AIController into AIFeatures — the
## canonical names live there, this stays a plain string list so shared/types keeps no icons_tcg
## dependency). "all" = every feature on (the shipped default); "none" or an empty list = the
## pre-feature baseline AI. The per-seat switch exists for the balance simulator's asymmetric
## sweeps (docs/0.5_BALANCE_AUDIT.md round 5: a symmetric AI change is invisible to the sweep).
@export var ai_features: PackedStringArray = ["all"]

@export_group("Split Personality")
## If true, this personality can flip to secondary_mode when a BoardCondition is met.
@export var is_split_personality: bool = false
@export var secondary_mode: Constants.AIPersonalityMode = Constants.AIPersonalityMode.DEFENSIVE
## The BoardCondition resource that triggers the personality flip.
@export var flip_trigger: Resource = null
