## CasualOpponent — a non-bracket TCG opponent for casual play.
class_name CasualOpponent
extends Resource

@export_group("Identity")
@export var opponent_id: StringName = &""
@export var opponent_name: String = ""

@export_group("Deck & AI")
@export var deck_template: Resource = null
@export var personality: AIPersonality = null

@export_group("Rewards")
## Doubloons awarded on win.
@export var doubloon_reward: int = 0
## Possible card drops from defeating this opponent.
@export var card_drop_ids: Array[StringName] = []
