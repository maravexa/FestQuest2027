## RecipeDatabase — static data defining every cooking and crafting recipe.
## Pure data, no scene dependencies (mirrors ItemDatabase). Managers query it; the
## station UIs render it.
##
## Two recipe families:
##   • CRAFTING_RECIPES — take any item ids as inputs and produce an output item.
##   • COOKING_RECIPES  — take FOOD ingredients and produce a dish that grants flat
##     health. A dish may optionally be infused with one HERB, which carries the herb's
##     effect onto the meal (see derive_meal_def / infused_meal_id).
##
## Recipe dictionaries use the shape:
##   crafting: {display_name, inputs:{item_id:qty}, output, output_qty, default_unlocked}
##   cooking:  {display_name, food_inputs:{item_id:qty}, base_output, allows_herb, default_unlocked}
class_name RecipeDatabase

const CRAFTING_RECIPES: Dictionary = {
	# Ranged ammo (Phase 2): craft balls from scrap and arrows from wood (the per-shot credit/powder sink is
	# separate). Cannonballs are pricier. All default-unlocked so ranged combat is self-supplying from the start.
	"make_rusty_balls": {
		"display_name": "Rusty Musket Balls",
		"inputs": {"iron_scrap": 1},
		"output": "musket_ball_rusty",
		"output_qty": 10,
		"default_unlocked": true
	},
	"make_steel_balls": {
		"display_name": "Steel Musket Balls",
		"inputs": {"iron_scrap": 2},
		"output": "musket_ball_steel",
		"output_qty": 10,
		"default_unlocked": true
	},
	"make_cannonball": {
		"display_name": "Cannonball",
		"inputs": {"iron_scrap": 4},
		"output": "cannonball",
		"output_qty": 2,
		"default_unlocked": true
	},
	"make_bodkin_arrows": {
		"display_name": "Bodkin Arrows",
		"inputs": {"wood": 1},
		"output": "arrow_bodkin",
		"output_qty": 8,
		"default_unlocked": true
	},
	"make_broadhead_arrows": {
		"display_name": "Broadhead Arrows",
		"inputs": {"wood": 1},
		"output": "arrow_broadhead",
		"output_qty": 8,
		"default_unlocked": true
	},
	"make_climbing_rope": {
		"display_name": "Climbing Rope",
		"inputs": {"wood": 3},
		"output": "climbing_rope",
		"output_qty": 1,
		"default_unlocked": true
	},
	"make_smoke_bomb": {
		"display_name": "Smoke Bomb",
		"inputs": {"scrap_metal": 1, "stone": 1},
		"output": "smoke_bomb",
		"output_qty": 1,
		"default_unlocked": true
	},
	"smelt_iron_scrap": {
		"display_name": "Smelt Iron Scrap",
		"inputs": {"iron_ore": 2},
		"output": "iron_scrap",
		"output_qty": 3,
		"default_unlocked": true
	},
	"brew_health_potion": {
		"display_name": "Health Potion",
		"inputs": {"red_berries": 2, "blueberries": 1},
		"output": "health_potion",
		"output_qty": 1,
		"default_unlocked": false
	},
	"mix_energy_tonic": {
		"display_name": "Energy Tonic",
		"inputs": {"apple": 1, "grain": 2},
		"output": "energy_tonic",
		"output_qty": 1,
		"default_unlocked": false
	}
}

const COOKING_RECIPES: Dictionary = {
	"berry_medley": {
		"display_name": "Berry Medley",
		"food_inputs": {"blackberries": 2, "red_berries": 1},
		"base_output": "cooked_berry_medley",
		"allows_herb": true,
		"default_unlocked": true
	},
	"grilled_apple": {
		"display_name": "Grilled Apples",
		"food_inputs": {"apple": 2},
		"base_output": "cooked_grilled_apple",
		"allows_herb": true,
		"default_unlocked": true
	},
	"mushroom_skewer": {
		"display_name": "Mushroom Skewer",
		"food_inputs": {"imperial_toadstool": 2},
		"base_output": "cooked_mushroom_skewer",
		"allows_herb": true,
		"default_unlocked": true
	},
	"hearty_stew": {
		"display_name": "Hearty Stew",
		"food_inputs": {"scrapcap": 1, "concrete_morel": 1, "grain": 1},
		"base_output": "cooked_hearty_stew",
		"allows_herb": true,
		"default_unlocked": false
	}
}

const MEAL_ID_PREFIX: String = "meal_"
const HERB_SEPARATOR: String = "__"


# ── Crafting queries ─────────────────────────────────────────────────────────

static func get_crafting_recipe(recipe_id: StringName) -> Dictionary:
	return CRAFTING_RECIPES.get(String(recipe_id), {})


static func get_all_crafting_recipe_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for id: String in CRAFTING_RECIPES:
		ids.append(StringName(id))
	return ids


# ── Cooking queries ──────────────────────────────────────────────────────────

static func get_cooking_recipe(recipe_id: StringName) -> Dictionary:
	return COOKING_RECIPES.get(String(recipe_id), {})


static func get_all_cooking_recipe_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for id: String in COOKING_RECIPES:
		ids.append(StringName(id))
	return ids


# ── Default-unlocked sets (used by the managers at startup) ───────────────────

static func get_default_unlocked_crafting() -> Array[StringName]:
	return _default_unlocked(CRAFTING_RECIPES)


static func get_default_unlocked_cooking() -> Array[StringName]:
	return _default_unlocked(COOKING_RECIPES)


static func _default_unlocked(table: Dictionary) -> Array[StringName]:
	var ids: Array[StringName] = []
	for id: String in table:
		if table[id].get("default_unlocked", false):
			ids.append(StringName(id))
	return ids


# ── Herb-infused meals ───────────────────────────────────────────────────────

## The deterministic output id for cooking a recipe, optionally with a herb. With no
## herb the dish is the recipe's plain base_output; with a herb it is a derived meal id
## whose definition ItemDatabase.get_item reconstructs via derive_meal_def.
static func output_meal_id(recipe_id: StringName, herb_id: String = "") -> String:
	var recipe: Dictionary = get_cooking_recipe(recipe_id)
	if recipe.is_empty():
		return ""
	if herb_id.is_empty():
		return String(recipe.get("base_output", ""))
	return infused_meal_id(recipe_id, herb_id)


static func infused_meal_id(recipe_id: StringName, herb_id: String) -> String:
	return "%s%s%s%s" % [MEAL_ID_PREFIX, String(recipe_id), HERB_SEPARATOR, herb_id]


## Reconstructs the ItemDatabase-style definition of a herb-infused meal from its id.
## Returns {} when the id is not an infused meal or references unknown content. The id
## encodes recipe + herb, so no per-instance metadata or extra save data is needed.
static func derive_meal_def(item_id: String) -> Dictionary:
	if not item_id.begins_with(MEAL_ID_PREFIX):
		return {}
	var body: String = item_id.substr(MEAL_ID_PREFIX.length())
	var sep: int = body.find(HERB_SEPARATOR)
	if sep == -1:
		return {}
	var recipe_id: String = body.substr(0, sep)
	var herb_id: String = body.substr(sep + HERB_SEPARATOR.length())

	var recipe: Dictionary = COOKING_RECIPES.get(recipe_id, {})
	if recipe.is_empty():
		return {}
	var base: Dictionary = ItemDatabase.get_item(String(recipe.get("base_output", "")))
	if base.is_empty():
		return {}
	var herb: Dictionary = ItemDatabase.get_item(herb_id)
	if herb.is_empty() or herb.get("category", -1) != ItemDatabase.Category.HERB:
		return {}

	var effect_id: String = herb.get("herb_effect", "")
	var effect_label: String = ItemDatabase.HERB_EFFECTS.get(effect_id, {}).get("label", "")
	# Infused meals inherit the dish's health and take on the herb's effect; rarity is the
	# more notable of the two, so a rare herb lifts a common dish.
	var rarity: int = maxi(int(base.get("rarity", ItemDatabase.Rarity.COMMON)), int(herb.get("rarity", ItemDatabase.Rarity.COMMON)))
	return {
		"id": item_id,
		"name": "%s %s" % [herb.get("name", "Herbal"), base.get("name", "Dish")],
		"category": ItemDatabase.Category.FOOD,
		"food_health": base.get("food_health", 15),
		"herb_effect": effect_id,
		"rarity": rarity,
		"description": "%s, infused with %s. Restores health and grants %s." % [base.get("name", "A dish"), herb.get("name", "a herb"), effect_label],
		"value": int(base.get("value", 10)) + int(herb.get("value", 0)),
		"stackable": true,
		"max_stack": 20
	}
