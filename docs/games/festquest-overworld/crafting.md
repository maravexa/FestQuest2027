# Crafting & Cooking Systems

Two parallel station-based production systems in the FF27 overworld. Both are recipe-driven
(recipes unlock over time), consume ingredients from the live overworld inventory, are reached
by interacting with a world station, and commit behind a one-second progress bar. During
development both can also be opened from the Dev Menu (Build Mode → **Systems** tab).

## Inventory substrate

Both systems operate on **`InventoryManager`** (autoload) + **`ItemDatabase`** (`ff27/scripts/item_database.gd`)
— the real overworld inventory where harvested ingredients live. They do **not** use the legacy
`ResourceInventory` / GearDefinition spec path (that remains for tactical gear).

## Item categories

`ItemDatabase.Category` gains **`HERB`**. The relevant edible categories:

| Category | Eating effect |
|----------|---------------|
| `FOOD`   | Restores flat health (`food_health`, defaulted from rarity via `FOOD_HEALTH_BY_RARITY`). |
| `HERB`   | "Enchanted food" — grants an effect (`herb_effect`), not health. |

Herb effects are defined once in `ItemDatabase.HERB_EFFECTS` (`regen` / `vigor` / `resist`):
each is `{label, potency, duration}`. Ten items are `HERB` (`wintermint`, `sagebrush`,
`marshroot`, `dried_herbs`, `mint`, `thyme`, `rosemary`, `onion`, `leeks`, `basil`).

## Recipes — `RecipeDatabase` (`ff27/scripts/recipe_database.gd`)

Static data, mirroring `ItemDatabase`. Two families:

- **`CRAFTING_RECIPES`**: `{inputs:{item_id:qty}, output, output_qty, default_unlocked}`. Inputs
  may be *any* item id.
- **`COOKING_RECIPES`**: `{food_inputs:{item_id:qty}, base_output, allows_herb, default_unlocked}`.

### Herb-infused meals (no per-instance metadata)

`InventoryManager` is count-based, so cooked meals are represented as **distinct item ids**:

- Plain cook → the recipe's `base_output` (a hand-authored `cooked_*` FOOD item).
- Cook with a herb → a derived id `meal_<recipe>__<herb>`. `ItemDatabase.get_item()` reconstructs
  the meal definition on demand via `RecipeDatabase.derive_meal_def()` (health from the dish,
  effect from the herb). The id encodes everything, so **no extra save data** is needed.

## Managers

- **`CookingManager`** (autoload `cooking_manager.gd`): known recipes, `can_cook` / `cook(recipe, herb)`.
- **`CraftingManager`** (autoload `07_crafting_manager.gd`): extended with the inventory-backed
  `unlock_recipe` / `can_craft` / `craft_recipe` path (legacy gear spec path untouched).

Both unlock their `default_unlocked` recipes in `_ready()` and serialize their known-recipe lists.

## Eating & vitals — `PlayerVitals` (autoload `player_vitals.gd`)

The overworld had no vitals system; `PlayerVitals` adds three Skyrim-style pools:
`current_health` / `max_health` (the eating/combat pool), plus spendable `current_stamina` and
`current_magic` (`stamina_changed` / `magic_changed`, `spend_stamina` / `spend_magic` and their
regen). It also owns active timed effects (ticked in real time — `regen` actually heals),
`eat(item_id)` (FOOD heals, HERB / infused meals also apply the effect), and serialize/deserialize.
Surfaced by Skyrim-style health / stamina / magic bars in `OverworldHUD`; food is eaten from the
inventory panel's **Eat** button.

## Stations & UI

- `CraftingBench` (`crafting_bench.gd`) and `CookingStation` (`cooking_station.gd`,
  `scenes/terminals/cooking_station.tscn`) are `TerminalInteractable`s that emit
  `SignalBus.open_crafting_requested` / `open_cooking_requested`. Placed by `world_builder.gd`.
- `OverworldController` hosts the shared `StationMenu` (`station_menu.gd`) on a
  `PROCESS_MODE_ALWAYS` CanvasLayer over the paused world (same pattern as the pause menu). The
  menu lists known recipes, shows an ingredient checklist (have / need), offers a herb slot in
  cook mode, and commits behind a one-second progress bar.

### CyberGIRL Crafting hub (second entry point)

The same `StationMenu` (craft + cook modes) and the `ScriptForgeMenu` are also reachable from the
CyberGIRL menu → Inventory → **Crafting**, which opens `CyberGirlCraftingHub`
(`cyber_girl/scripts/crafting_hub.gd`, scene `cyber_girl/scenes/crafting_hub.tscn`) — a single
detail screen with **Crafting / Cooking / Scripting** tabs. It reuses the real menus rather than
duplicating them: each is switched into **embedded mode** via `StationMenu.set_embedded(true)` /
`ScriptForgeMenu.set_embedded(true)`, which hides the full-screen dimming catcher and the Close
button, leaves `ui_cancel` for the hub's Back/ESC, and lets the panel fill the device screen. The
in-world stations and the Build-Mode **Systems** tab remain unchanged, so both entry points share
one source of truth per system.

## Save / load

`FF27SaveManager` serializes `CookingManager`, `CraftingManager`, and `PlayerVitals`, and resets
them on `new_game()`.
