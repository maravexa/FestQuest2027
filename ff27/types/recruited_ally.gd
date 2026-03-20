## RecruitedAlly — a party member recruited via allegiance quests in FF27.
## Fixed living type and unique signature ability.
class_name RecruitedAlly
extends Resource

@export_group("Identity")
@export var ally_id: StringName = &""
@export var ally_name: String = ""
@export var living_type: Constants.LivingType = Constants.LivingType.LIVING

@export_group("Stats")
@export var hp: int = 150
@export var attack: int = 12
@export var defense: int = 12
@export var speed: int = 10

@export_group("Abilities")
## Signature ability unique to this ally.
@export var signature_ability: Resource = null
@export var standard_abilities: Array[Resource] = []

@export_group("Equipment")
@export var equipped_weapon: Resource = null
@export var equipped_armor: Resource = null
@export var equipped_accessory: Resource = null
@export var equipped_hack: Resource = null

@export_group("Recruitment")
## Whether the player has recruited this ally.
@export var is_recruited: bool = false
