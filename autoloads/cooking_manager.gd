## CookingManager — known cooking recipes and meal preparation at the Cooking Station.
##
## Operates on the live overworld inventory (InventoryManager / ItemDatabase), where the
## harvested food and herbs actually live. A recipe takes FOOD ingredients and produces a
## dish that grants flat health; adding one HERB carries the herb's effect onto the meal.
## Recipes are unlocked over time (some are known by default; see RecipeDatabase).
extends Node

signal recipe_unlocked(recipe_id: StringName)
@warning_ignore("unused_signal")
signal cooked(output_id: String, recipe_id: StringName)

## Known recipe ids (unlocked, not necessarily cooked).
var _known_recipes: Array[StringName] = []


func _ready() -> void:
	for id: StringName in RecipeDatabase.get_default_unlocked_cooking():
		unlock_recipe(id)


## Adds a recipe to the known list (idempotent).
func unlock_recipe(recipe_id: StringName) -> void:
	if recipe_id not in _known_recipes:
		_known_recipes.append(recipe_id)
		recipe_unlocked.emit(recipe_id)


func knows_recipe(recipe_id: StringName) -> bool:
	return recipe_id in _known_recipes


func get_known_recipes() -> Array[StringName]:
	return _known_recipes.duplicate()


## True when the recipe is known, all food ingredients are in stock, and — if a herb is
## supplied — the recipe allows a herb and the herb is in stock.
func can_cook(recipe_id: StringName, herb_id: String = "") -> bool:
	var recipe: Dictionary = RecipeDatabase.get_cooking_recipe(recipe_id)
	if recipe.is_empty() or not knows_recipe(recipe_id):
		return false
	var food_inputs: Dictionary = recipe.get("food_inputs", {})
	for item_id: String in food_inputs:
		if InventoryManager.get_quantity(item_id) < int(food_inputs[item_id]):
			return false
	if not herb_id.is_empty():
		if not recipe.get("allows_herb", false):
			return false
		var herb: Dictionary = ItemDatabase.get_item(herb_id)
		if herb.get("category", -1) != ItemDatabase.Category.HERB:
			return false
		if InventoryManager.get_quantity(herb_id) < 1:
			return false
	return true


## Consumes the ingredients (and the herb, if any) and adds the resulting meal to the
## inventory. Returns the produced item id on success, or "" on failure. Validates
## everything before consuming anything, so a failed cook never eats ingredients.
func cook(recipe_id: StringName, herb_id: String = "") -> String:
	if not can_cook(recipe_id, herb_id):
		return ""
	var recipe: Dictionary = RecipeDatabase.get_cooking_recipe(recipe_id)
	var food_inputs: Dictionary = recipe.get("food_inputs", {})
	for item_id: String in food_inputs:
		InventoryManager.remove_item(item_id, int(food_inputs[item_id]))
	if not herb_id.is_empty():
		InventoryManager.remove_item(herb_id, 1)

	var output_id: String = RecipeDatabase.output_meal_id(recipe_id, herb_id)
	InventoryManager.add_item(output_id, 1)
	cooked.emit(output_id, recipe_id)
	return output_id


func serialize() -> Dictionary:
	var ids: Array = []
	for id: StringName in _known_recipes:
		ids.append(String(id))
	return {"known_recipes": ids}


func deserialize(data: Dictionary) -> void:
	_known_recipes.clear()
	for id: String in data.get("known_recipes", []):
		_known_recipes.append(StringName(id))
