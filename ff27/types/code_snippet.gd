## CodeSnippet — a single piece of loot used to compile Scripts at the Script Forge.
## Three classes share this schema:
##   FIRMWARE — names the device LivingType a script may run on (no RAM). meks_86=Mech,
##              bio_8z=Living, vira_1=Undead. Firmware rarity gates the rarity of the
##              object/creature the script can hack (common firmware → common targets).
##   FUNCTION — the actual effect (has a RAM cost). Same effect at every rarity, larger
##              values at higher rarity (effect_value scales with rarity as the "level").
##   OPERATOR — AND / OR / NOT (no RAM). Lets a script hold more than one function; the
##              operator's rarity sets how many functions it grants and the max function
##              rarity it may cover. See ScriptForge for the compile rules.
##
## Snippets drop from datashards (the cyber-loot that replaced pre-made hacks). They are
## consumed when a script compiles but recorded on the CompiledScript so a decompile returns
## them for reuse.
class_name CodeSnippet
extends Resource

enum SnippetClass { FIRMWARE, FUNCTION, OPERATOR }
enum OperatorKind { AND, OR, NOT }

@export_group("Identity")
@export var snippet_id: StringName = &""
@export var snippet_name: String = ""
@export var snippet_class: SnippetClass = SnippetClass.FUNCTION
@export var rarity: Constants.Rarity = Constants.Rarity.COMMON
@export var description: String = ""

@export_group("Function")
## Logical effect key — also used by a NOT operator to identify the effect it negates.
@export var function_key: StringName = &""
## RAM cost of this function (0 for firmware and operators).
@export var ram_cost: int = 0
@export var element: Constants.ElementType = Constants.ElementType.PHYSICAL
## Effect magnitude at COMMON; scales by value_per_level per rarity tier above COMMON.
@export var base_value: int = 0
@export var value_per_level: int = 0
## Who the function acts on — "self" / "ally" / "ally_all" / "all". Metadata for the
## (future) execution pass; the crafting system only reads it for display.
@export var target_mode: String = "self"

@export_group("Firmware")
## The device LivingType this firmware lets the compiled script run on.
@export var firmware_type: Constants.LivingType = Constants.LivingType.LIVING

@export_group("Operator")
@export var operator_kind: OperatorKind = OperatorKind.AND


## Effect magnitude at this snippet's rarity (rarity doubles as the function "level":
## COMMON = level 1, ODD = level 2, …). Returns 0 for non-function snippets.
func effect_value() -> int:
	return base_value + value_per_level * int(rarity)


## How many function slots (AND / OR) or negations (NOT) this operator grants:
## COMMON = 1, ODD = 2, RARE = 3, EXOTIC = 4. Returns 0 for non-operator snippets.
func operator_slots() -> int:
	if snippet_class != SnippetClass.OPERATOR:
		return 0
	return Constants.OPERATOR_SLOTS_BY_RARITY.get(rarity, int(rarity) + 1)
