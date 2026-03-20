## DeckTemplate — a procedurally-generated deck blueprint based on type ratios.
## Used for non-bracket AI opponents whose decks are generated, not hand-authored.
class_name DeckTemplate
extends Resource

@export_group("Identity")
@export var template_id: StringName = &""

@export_group("Composition")
## Target type ratios [Living, Undead, Mech] (must sum to ~1.0).
@export var type_ratios: Vector3 = Vector3(0.6, 0.3, 0.1)
@export var seasons: Array = [Constants.Season.S25]
@export var min_cards: int = 20
@export var max_cards: int = 30

@export_group("Rarity Weights")
@export var common_weight: float = 0.6
@export var odd_weight: float = 0.3
@export var rare_weight: float = 0.1
@export var exotic_weight: float = 0.0
