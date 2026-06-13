## DatashardContents — the resolved contents of an opened datashard.
## Built at open time from the sealed Datashard flags.
class_name DatashardContents
extends Resource

@export_group("Cards")
## The resolved card, or null if contains_card was false or roll failed.
@export var card: CardDefinition = null

@export_group("Credits")
@export var credits: int = 0

@export_group("Crafting")
## Array of {resource_id: StringName, quantity: int}
@export var crafting_resources: Array = []
## CraftingSpec ids unlocked.
@export var crafting_specs: Array[StringName] = []

@export_group("Code snippets")
## CodeSnippet ids found — the cyber-loot compiled into Scripts at the Script Forge.
## Routed to ScriptForge when the shard opens.
@export var code_snippet_ids: Array[StringName] = []

@export_group("Hacks (deprecated)")
## DEPRECATED: pre-made hacks were replaced by compiled Scripts. Kept only so old saves and
## any authored content still load; new shards drop code_snippet_ids instead.
@export var hack_ids: Array[StringName] = []

## Returns true if this contents object has anything worth showing.
func is_empty() -> bool:
	return card == null and credits == 0 and crafting_resources.is_empty() \
		and crafting_specs.is_empty() and code_snippet_ids.is_empty() and hack_ids.is_empty()
