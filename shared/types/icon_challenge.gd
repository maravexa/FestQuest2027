## IconChallenge — a named Icon opponent in the tournament bracket.
## Has a hand-authored deck, personality, and optional exotic reward.
class_name IconChallenge
extends Resource

@export_group("Identity")
@export var icon_id: StringName = &""
@export var icon_name: String = ""

@export_group("Deck & AI")
## Hand-authored deck for this specific opponent.
@export var deck: DeckDefinition = null
@export var personality: AIPersonality = null

@export_group("Rewards")
## The exotic card awarded the first time this Icon is defeated. One-time drop.
@export var exotic_card_id: StringName = &""

@export_group("Meta")
## Tracks whether this Icon has ever been defeated (for exotic drop logic).
@export var first_clear_done: bool = false
