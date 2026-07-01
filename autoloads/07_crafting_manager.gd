## CraftingManager — manages known crafting specs and gear fabrication.
## Specs are unlocked from datashards, shop rotations, and world chests.
extends Node

signal recipe_unlocked(recipe_id: StringName)
@warning_ignore("unused_signal")
signal crafted(output_id: String, recipe_id: StringName)

## Known spec ids (unlocked but not necessarily crafted).
var _known_specs: Array[StringName] = []

## Known general crafting recipe ids — the Crafting Station path, which takes any items
## from the overworld inventory (InventoryManager) and produces an output item. Distinct
## from the legacy GearDefinition/ResourceInventory spec path above.
var _known_recipes: Array[StringName] = []


func _ready() -> void:
	for id: StringName in RecipeDatabase.get_default_unlocked_crafting():
		unlock_recipe(id)


## ── Crafting Station recipes (InventoryManager-backed) ───────────────────────

## Adds a recipe to the known list (idempotent).
func unlock_recipe(recipe_id: StringName) -> void:
	if recipe_id not in _known_recipes:
		_known_recipes.append(recipe_id)
		recipe_unlocked.emit(recipe_id)


func knows_recipe(recipe_id: StringName) -> bool:
	return recipe_id in _known_recipes


func get_known_recipes() -> Array[StringName]:
	return _known_recipes.duplicate()


## Effective input quantity after Envy crafting-cost perks (CRAFT_COST). Shared by can_craft/craft_recipe
## so the affordability check and the consumption always agree. A real input never drops below 1.
func _input_cost(qty: int) -> int:
	if qty <= 0:
		return qty
	return maxi(1, int(round(qty * SkillEffects.get_mult(SkillEffectDef.Channel.CRAFT_COST))))


## True when the recipe is known and every (perk-discounted) input is in stock.
func can_craft(recipe_id: StringName) -> bool:
	var recipe: Dictionary = RecipeDatabase.get_crafting_recipe(recipe_id)
	if recipe.is_empty() or not knows_recipe(recipe_id):
		return false
	var inputs: Dictionary = recipe.get("inputs", {})
	for item_id: String in inputs:
		if InventoryManager.get_quantity(item_id) < _input_cost(int(inputs[item_id])):
			return false
	return true


## Consumes the recipe inputs and adds the output. Returns the produced item id on
## success, or "" on failure. Validates fully before consuming anything.
func craft_recipe(recipe_id: StringName) -> String:
	if not can_craft(recipe_id):
		return ""
	var recipe: Dictionary = RecipeDatabase.get_crafting_recipe(recipe_id)
	var inputs: Dictionary = recipe.get("inputs", {})
	for item_id: String in inputs:
		InventoryManager.remove_item(item_id, _input_cost(int(inputs[item_id])))
	var output_id: String = String(recipe.get("output", ""))
	# Envy CRAFT_OUTPUT perks (Efficient Recycling / Overflow) add flat output on top of the recipe.
	var output_qty: int = int(recipe.get("output_qty", 1)) + int(round(SkillEffects.get_add(SkillEffectDef.Channel.CRAFT_OUTPUT)))
	InventoryManager.add_item(output_id, maxi(1, output_qty))
	crafted.emit(output_id, recipe_id)
	return output_id


## ── Legacy GearDefinition spec path (ResourceInventory-backed) ───────────────

## Adds a crafting spec to the known list (idempotent).
func unlock_spec(spec_id: StringName) -> void:
	if spec_id not in _known_specs:
		_known_specs.append(spec_id)

## Returns true if the player knows a spec.
func knows_spec(spec_id: StringName) -> bool:
	return spec_id in _known_specs

## Returns all known spec ids.
func get_known_specs() -> Array[StringName]:
	return _known_specs.duplicate()

## Attempts to craft gear from a spec + required resources.
## spec: a GearDefinition resource. (Hacks are deprecated — cyber-spells are now player-
## compiled Scripts built at the Script Forge from code snippets, not crafted from specs.)
## Returns true on success, false if resources are insufficient.
func craft(spec: Resource) -> bool:
	if spec == null:
		push_warning("CraftingManager.craft: null spec")
		return false
	# Resource cost is stored on the spec as Dictionary: resource_id → quantity
	var cost: Dictionary = spec.get("crafting_cost") if spec.get("crafting_cost") != null else {}
	for resource_id: StringName in cost.keys():
		if ResourceInventory.get_quantity(resource_id) < int(cost[resource_id]):
			return false
	for resource_id: StringName in cost.keys():
		ResourceInventory.consume_resource(resource_id, int(cost[resource_id]))
	return true

func serialize() -> Dictionary:
	var spec_ids: Array = []
	for s: StringName in _known_specs:
		spec_ids.append(str(s))
	var recipe_ids: Array = []
	for r: StringName in _known_recipes:
		recipe_ids.append(str(r))
	return {"known_specs": spec_ids, "known_recipes": recipe_ids}

func deserialize(data: Dictionary) -> void:
	_known_specs.clear()
	for s: String in data.get("known_specs", []):
		_known_specs.append(StringName(s))
	_known_recipes.clear()
	for r: String in data.get("known_recipes", []):
		_known_recipes.append(StringName(r))
