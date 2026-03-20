## IconChallenge — a named Icon opponent in one round of a tournament bracket.
## Each round of a TournamentBracket is one IconChallenge.
## The deck is hand-authored; the exotic reward is a one-time drop on first clear.
class_name IconChallenge
extends Resource

@export_group("Narrative")
@export var icon_id: StringName = &""
@export var icon_name: String = ""
## Portrait texture shown in pre/post match dialogue UI.
@export var portrait: Texture2D = null
## Lines of dialogue shown before the match begins.
@export var pre_match_dialogue: Array[String] = []
## Lines of dialogue shown after the player wins.
@export var defeat_dialogue: Array[String] = []

@export_group("Deck")
## Hand-authored themed deck for this specific opponent. Never generated.
@export var deck: DeckDefinition = null
## AI personality + difficulty tier controlling this opponent's play style.
@export var ai_personality: AIPersonality = null

@export_group("Rewards")
## The ID of the exotic card awarded the first time this Icon is defeated.
## Empty means no exotic reward.
@export var exotic_card_id: StringName = &""
## If true, the exotic card drops exactly once per save file (ever). Default: true.
@export var first_clear_only: bool = true
## If true, this opponent can be challenged again after being defeated (rematches).
@export var rematch_enabled: bool = true
## Optional extra rewards beyond the exotic card (credits, doubloons, etc.).
@export var bonus_rewards: Dictionary = {}
