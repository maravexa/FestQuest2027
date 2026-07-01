## ItemDatabase — static data defining all items in the game.
## Pure data, no scene dependencies. Any script can call ItemDatabase.get_item("frost_shard").
class_name ItemDatabase

enum Category {
	WEAPON,
	MATERIAL,
	DATASHARD,
	CONSUMABLE,
	QUEST_ITEM,
	## Worn, non-weapon gear: armour, shields, cloaks, amulets, quivers, outfits. (Formerly the
	## catch-all "EQUIPMENT" category — weapons now live under WEAPON, so what remains is armour.)
	ARMOR,
	CURRENCY,
	FOOD,
	## Herbs are "enchanted food": a class of their own. Food always grants flat health
	## when eaten; herbs grant an effect (herb_effect). Cooking a herb into a dish carries
	## that effect onto the meal. See RecipeDatabase / CookingManager.
	HERB,
	## Code snippets: the cyber-loot (firmware / functions / operators) compiled into Scripts
	## at the Script Forge. Owned counts live in ScriptForge, not InventoryManager; the
	## structured per-snippet data lives in CodeSnippet .tres via SnippetDatabase. This
	## category exists so snippets group and label consistently wherever items are listed.
	CODE,
	## Weapon components (handle / guard / blade / head / grip / bow / string), the Blacksmith's
	## permutation parts. Definitions live in WeaponComponent .tres via WeaponComponentRegistry;
	## owned counts are inventory stacks (produced by disassembly, consumed by forging).
	WEAPON_COMPONENT,
	## Ammo: musket balls, arrows, cannonballs, rum bottles — the consumable side of ranged combat.
	## Counts are inventory stacks (crafted / bought, consumed on reload, refunded on arrow recovery);
	## the per-type damage profile + riders live in AmmoDefinition .tres via AmmoRegistry. Phase 2.
	AMMO
}

## Weapon sub-class — the filterable family a WEAPON-category item belongs to. NONE marks a
## non-weapon (so weapon_class_of() can be called on any item id). MELEE = swords/axes/polearms,
## RANGED = bows + firearms, SPELL = the Mage Staff / spellbook / scroll spell-foci. Derived, not
## stored: weapon_class_of() resolves it from the WeaponBlueprint family (see RangedConstants) or the
## hand-authored spell-focus list, so there is a single source of truth.
enum WeaponClass {
	NONE,
	MELEE,
	RANGED,
	SPELL
}

const WEAPON_CLASS_NAMES: Dictionary = {
	WeaponClass.MELEE: "Melee",
	WeaponClass.RANGED: "Ranged",
	WeaponClass.SPELL: "Spell"
}

## Held spell-foci that live in a weapon slot but are cast, not swung — classified SPELL. These are the
## hand-authored ITEMS ids; forged weapons are classified from their blueprint family instead.
const SPELL_WEAPON_IDS: PackedStringArray = ["mage_staff", "book", "scroll"]

enum Rarity {
	COMMON,
	UNCOMMON,
	RARE,
	EPIC,
	LEGENDARY
}

const RARITY_COLORS: Dictionary = {
	Rarity.COMMON: Color(0.7, 0.7, 0.7),
	Rarity.UNCOMMON: Color(0.3, 0.8, 0.3),
	Rarity.RARE: Color(0.3, 0.5, 0.9),
	Rarity.EPIC: Color(0.6, 0.3, 0.8),
	Rarity.LEGENDARY: Color(0.9, 0.6, 0.1)
}

const CATEGORY_NAMES: Dictionary = {
	Category.WEAPON: "Weapons",
	Category.MATERIAL: "Materials",
	Category.DATASHARD: "Datashards",
	Category.CONSUMABLE: "Consumables",
	Category.QUEST_ITEM: "Quest Items",
	Category.ARMOR: "Armor",
	Category.CURRENCY: "Currency",
	Category.FOOD: "Food",
	Category.HERB: "Herbs",
	Category.CODE: "Code Snippets",
	Category.WEAPON_COMPONENT: "Weapon Components",
	Category.AMMO: "Ammo"
}

## Flat health granted by eating a FOOD item, defaulted from its rarity when the item
## def doesn't set "food_health" explicitly. Cooked dishes override this with their own,
## higher, authored values.
const FOOD_HEALTH_BY_RARITY: Dictionary = {
	Rarity.COMMON: 15,
	Rarity.UNCOMMON: 22,
	Rarity.RARE: 32,
	Rarity.EPIC: 45,
	Rarity.LEGENDARY: 60
}

## The effect a herb imparts, keyed by effect_id. potency is per-tick (regen) or a flat
## magnitude (vigor / resist); duration is in real-time overworld seconds. PlayerVitals
## applies these when a herb — or a herb-infused meal — is eaten.
const HERB_EFFECTS: Dictionary = {
	"regen":  {"label": "Regen",  "potency": 6,  "duration": 12.0},
	"vigor":  {"label": "Vigor",  "potency": 15, "duration": 20.0},
	"resist": {"label": "Resist", "potency": 25, "duration": 18.0}
}

const ITEMS: Dictionary = {
	# === CURRENCY ===
	"gold_coin": {
		"name": "Gold Coin",
		"category": Category.CURRENCY,
		"rarity": Rarity.COMMON,
		"description": "Standard currency of the faire. Accepted by all guilds.",
		"value": 1,
		"stackable": true,
		"max_stack": 9999
	},

	# === MATERIALS ===
	"wood": {
		"name": "Wood",
		"category": Category.MATERIAL,
		"rarity": Rarity.COMMON,
		"description": "A bundle of harvested wood, chopped from trees and bushes. A basic building and crafting material.",
		"value": 2,
		"stackable": true,
		"max_stack": 99
	},
	"stone": {
		"name": "Stone",
		"category": Category.MATERIAL,
		"rarity": Rarity.COMMON,
		"description": "A chunk of stone broken from a rock. A basic building and crafting material.",
		"value": 2,
		"stackable": true,
		"max_stack": 99
	},
	"iron_scrap": {
		"name": "Iron Scrap",
		"category": Category.MATERIAL,
		"rarity": Rarity.COMMON,
		"description": "Salvaged metal. The Trashfighters can make something useful out of this.",
		"value": 2,
		"stackable": true,
		"max_stack": 99
	},
	"scrap_metal": {
		"name": "Scrap Metal",
		"category": Category.MATERIAL,
		"rarity": Rarity.COMMON,
		"description": "A chunk of reclaimed metal. Building material for the resourceful.",
		"value": 3,
		"stackable": true,
		"max_stack": 99
	},
	"palm_fronds": {
		"name": "Palm Fronds",
		"category": Category.MATERIAL,
		"rarity": Rarity.COMMON,
		"description": "Broad, fibrous fronds stripped from a fern or a palm's crown. Woven for thatch, matting and cordage.",
		"value": 3,
		"stackable": true,
		"max_stack": 99
	},
	"dried_herbs": {
		"name": "Dried Herbs",
		"category": Category.HERB,
		"herb_effect": "regen",
		"rarity": Rarity.COMMON,
		"description": "Aromatic herbs gathered from the Highlands. Cooked into a dish, they keep the body knitting itself back together.",
		"value": 2,
		"stackable": true,
		"max_stack": 99
	},
	# === FOOD (harvested edibles) ===
	"blackberries": {
		"name": "Blackberries",
		"category": Category.FOOD,
		"rarity": Rarity.COMMON,
		"description": "Plump dark berries foraged from a marsh bramble. A Gourmet Guild staple.",
		"value": 3,
		"stackable": true,
		"max_stack": 99
	},
	"blueberries": {
		"name": "Blueberries",
		"category": Category.FOOD,
		"rarity": Rarity.UNCOMMON,
		"description": "Hardy blue berries that ripen on the slopes of Pinefrost. Sweet and cold to the touch.",
		"value": 4,
		"stackable": true,
		"max_stack": 99
	},
	"red_berries": {
		"name": "Red Berries",
		"category": Category.FOOD,
		"rarity": Rarity.COMMON,
		"description": "Tart crimson berries from a Highland thicket. Best cooked before eating.",
		"value": 3,
		"stackable": true,
		"max_stack": 99
	},
	"purple_berries": {
		"name": "Purple Berries",
		"category": Category.FOOD,
		"rarity": Rarity.RARE,
		"description": "Rare violet berries from the deep marsh. Faintly luminous — the Mages Guild prizes them.",
		"value": 12,
		"stackable": true,
		"max_stack": 99
	},

	# --- Flowers (one per territory, picked from harvestable blooms) ---
	"frostbloom": {
		"name": "Frostbloom",
		"category": Category.MATERIAL,
		"rarity": Rarity.UNCOMMON,
		"description": "A pale blue blossom that flowers in the snow of Pinefrost Mountain. Its petals are cold to the touch and never wilt.",
		"value": 5,
		"stackable": true,
		"max_stack": 99
	},
	"imperial_poppy": {
		"name": "Imperial Poppy",
		"category": Category.MATERIAL,
		"rarity": Rarity.COMMON,
		"description": "A vivid red poppy that grows throughout the Capitol. The Imperial Legion uses it for ceremonial dyes.",
		"value": 3,
		"stackable": true,
		"max_stack": 99
	},
	"marsh_orchid": {
		"name": "Marsh Orchid",
		"category": Category.MATERIAL,
		"rarity": Rarity.RARE,
		"description": "A luminous violet orchid that thrives in the deep waters of Murkwater Marsh. Rare and prized by alchemists.",
		"value": 14,
		"stackable": true,
		"max_stack": 99
	},
	"highland_marigold": {
		"name": "Highland Marigold",
		"category": Category.MATERIAL,
		"rarity": Rarity.COMMON,
		"description": "A hardy golden marigold that blankets the Trashfighter Highlands. The Gourmet Guild candies its petals.",
		"value": 3,
		"stackable": true,
		"max_stack": 99
	},
	"crackweed_bloom": {
		"name": "Crackweed Bloom",
		"category": Category.MATERIAL,
		"rarity": Rarity.COMMON,
		"description": "A scrappy pink bloom that pushes up through the cracked tarmac of the Parking Lot. Stubborn, like the Trashfighters who love it.",
		"value": 2,
		"stackable": true,
		"max_stack": 99
	},
	"goldcup": {
		"name": "Goldcup",
		"category": Category.MATERIAL,
		"rarity": Rarity.COMMON,
		"description": "A cheerful golden-cupped bloom that opens with the sun. Common in meadows, beloved by every guild's dye-makers.",
		"value": 3,
		"stackable": true,
		"max_stack": 99
	},
	"violet_bell": {
		"name": "Violet Bell",
		"category": Category.MATERIAL,
		"rarity": Rarity.UNCOMMON,
		"description": "A nodding purple bell-flower that chimes faintly in the wind, or so the Bards insist. Prized for ink.",
		"value": 5,
		"stackable": true,
		"max_stack": 99
	},
	"coral_aster": {
		"name": "Coral Aster",
		"category": Category.MATERIAL,
		"rarity": Rarity.COMMON,
		"description": "A warm coral aster with a sunburst of narrow petals. The Gourmet Guild floats them in summer punch.",
		"value": 3,
		"stackable": true,
		"max_stack": 99
	},
	"azure_star": {
		"name": "Azure Star",
		"category": Category.MATERIAL,
		"rarity": Rarity.UNCOMMON,
		"description": "A vivid blue star-flower that holds its colour even when dried. The Mages Guild grinds the petals into pigment.",
		"value": 5,
		"stackable": true,
		"max_stack": 99
	},
	"crimson_rose": {
		"name": "Crimson Rose",
		"category": Category.MATERIAL,
		"rarity": Rarity.RARE,
		"description": "A deep crimson rose, velvet-petalled and thorn-stemmed. The Imperial Legion lays them at the Capitol's victory arch.",
		"value": 8,
		"stackable": true,
		"max_stack": 99
	},

	# --- Mushrooms (one per territory, gathered from harvestable clusters) ---
	"frostcap": {
		"name": "Frostcap",
		"category": Category.FOOD,
		"rarity": Rarity.UNCOMMON,
		"description": "A pale blue mushroom that fruits in the snowdrifts of Pinefrost Mountain. The Mages Guild brews it into a cold-resisting tonic.",
		"value": 6,
		"stackable": true,
		"max_stack": 99
	},
	"imperial_toadstool": {
		"name": "Imperial Toadstool",
		"category": Category.FOOD,
		"rarity": Rarity.COMMON,
		"description": "A stout red toadstool common in the shaded corners of the Capitol. Mildly bitter — best in a Gourmet Guild stew, never raw.",
		"value": 3,
		"stackable": true,
		"max_stack": 99
	},
	"bog_glowshroom": {
		"name": "Bog Glowshroom",
		"category": Category.FOOD,
		"rarity": Rarity.RARE,
		"description": "A luminous violet mushroom from the deepest reaches of Murkwater Marsh. It glows faintly in the dark and fetches a high price.",
		"value": 16,
		"stackable": true,
		"max_stack": 99
	},
	"scrapcap": {
		"name": "Scrapcap",
		"category": Category.FOOD,
		"rarity": Rarity.COMMON,
		"description": "A rusty-capped mushroom that thrives on the refuse heaps of the Trashfighter Highlands. Heartier than it looks.",
		"value": 3,
		"stackable": true,
		"max_stack": 99
	},
	"concrete_morel": {
		"name": "Concrete Morel",
		"category": Category.FOOD,
		"rarity": Rarity.COMMON,
		"description": "A grey morel that sprouts in the seams of the Parking Lot tarmac. An acquired taste, the Gourmet Guild insists.",
		"value": 4,
		"stackable": true,
		"max_stack": 99
	},

	# --- Tree fruit (picked from short fruit trees, like berries from bushes) ---
	"apple": {
		"name": "Apple",
		"category": Category.FOOD,
		"rarity": Rarity.COMMON,
		"description": "A crisp red apple from a Highland fruit tree. The Gourmet Guild's most honest ingredient.",
		"value": 3,
		"stackable": true,
		"max_stack": 99
	},
	"frostplum": {
		"name": "Frostplum",
		"category": Category.FOOD,
		"rarity": Rarity.UNCOMMON,
		"description": "A frost-dusted violet plum from the orchard slopes of Pinefrost Mountain. Eaten half-frozen by tradition.",
		"value": 5,
		"stackable": true,
		"max_stack": 99
	},
	"bogfig": {
		"name": "Bogfig",
		"category": Category.FOOD,
		"rarity": Rarity.COMMON,
		"description": "A dark, honey-sweet fig from a squat marsh tree. The Bards College swears it improves the singing voice.",
		"value": 4,
		"stackable": true,
		"max_stack": 99
	},
	"plum": {
		"name": "Plum",
		"category": Category.FOOD,
		"rarity": Rarity.COMMON,
		"description": "A deep-violet plum, taut-skinned and dripping with juice. A Gourmet Guild orchard staple.",
		"value": 3,
		"stackable": true,
		"max_stack": 99
	},
	"peach": {
		"name": "Peach",
		"category": Category.FOOD,
		"rarity": Rarity.UNCOMMON,
		"description": "A blushing, fuzz-skinned peach warmed by the sun. Sweet enough to make a Bard forget the next verse.",
		"value": 4,
		"stackable": true,
		"max_stack": 99
	},
	"pear": {
		"name": "Pear",
		"category": Category.FOOD,
		"rarity": Rarity.COMMON,
		"description": "A pale green pear, grainy and honeyed. Keeps for weeks in a cool cellar.",
		"value": 3,
		"stackable": true,
		"max_stack": 99
	},
	"cherry": {
		"name": "Cherries",
		"category": Category.FOOD,
		"rarity": Rarity.COMMON,
		"description": "A handful of glossy red cherries from a slender orchard tree. Gone almost as fast as they're picked.",
		"value": 3,
		"stackable": true,
		"max_stack": 99
	},
	"orange": {
		"name": "Orange",
		"category": Category.FOOD,
		"rarity": Rarity.UNCOMMON,
		"description": "A bright citrus orange, peel pebbled and fragrant. The Gourmet Guild candies the rind.",
		"value": 4,
		"stackable": true,
		"max_stack": 99
	},
	"mango": {
		"name": "Mango",
		"category": Category.FOOD,
		"rarity": Rarity.RARE,
		"description": "A golden tropical mango, lush and resinous-sweet. A rare prize this far from the warm coasts.",
		"value": 9,
		"stackable": true,
		"max_stack": 99
	},

	# --- Herbs (picked from small wild herbs) ---
	"wintermint": {
		"name": "Wintermint",
		"category": Category.HERB,
		"herb_effect": "regen",
		"rarity": Rarity.COMMON,
		"description": "A sharp-scented mountain mint. Clears the head and steadies the pulse; the Mages Guild chews it before exams.",
		"value": 3,
		"stackable": true,
		"max_stack": 99
	},
	"sagebrush": {
		"name": "Sagebrush",
		"category": Category.HERB,
		"herb_effect": "vigor",
		"rarity": Rarity.COMMON,
		"description": "A dusty Highland herb. Dried into seasoning, it puts a fire in the belly that half the faire's cooking secretly depends on.",
		"value": 3,
		"stackable": true,
		"max_stack": 99
	},
	"marshroot": {
		"name": "Marshroot",
		"category": Category.HERB,
		"herb_effect": "resist",
		"rarity": Rarity.UNCOMMON,
		"description": "A pungent root herb pulled from the soft ground of Murkwater Marsh. Potent in tinctures; toughens the hide against harm.",
		"value": 5,
		"stackable": true,
		"max_stack": 99
	},
	"mint": {
		"name": "Mint",
		"category": Category.HERB,
		"herb_effect": "regen",
		"rarity": Rarity.COMMON,
		"description": "Bright cool-scented mint. Steeped or chewed, it settles the stomach and keeps a body knitting itself back together.",
		"value": 3,
		"stackable": true,
		"max_stack": 99
	},
	"thyme": {
		"name": "Thyme",
		"category": Category.HERB,
		"herb_effect": "regen",
		"rarity": Rarity.COMMON,
		"description": "A low, woody thyme with a warm earthy bite. The Gourmet Guild can't cook without it.",
		"value": 3,
		"stackable": true,
		"max_stack": 99
	},
	"rosemary": {
		"name": "Rosemary",
		"category": Category.HERB,
		"herb_effect": "vigor",
		"rarity": Rarity.COMMON,
		"description": "A spiky, resinous rosemary sprig. Sharpens the senses and puts iron in the legs for a long march.",
		"value": 3,
		"stackable": true,
		"max_stack": 99
	},
	"onion": {
		"name": "Onion",
		"category": Category.HERB,
		"herb_effect": "vigor",
		"rarity": Rarity.COMMON,
		"description": "A papery-skinned bulb onion, green tops and all. Pungent raw; the backbone of every honest stew.",
		"value": 3,
		"stackable": true,
		"max_stack": 99
	},
	"leeks": {
		"name": "Leeks",
		"category": Category.HERB,
		"herb_effect": "resist",
		"rarity": Rarity.COMMON,
		"description": "A bundle of tall pale leeks. Mild and oniony, they fortify a broth — and the one who drinks it.",
		"value": 3,
		"stackable": true,
		"max_stack": 99
	},
	"basil": {
		"name": "Basil",
		"category": Category.HERB,
		"herb_effect": "regen",
		"rarity": Rarity.COMMON,
		"description": "Fragrant broad-leaf basil. The Bards College says a sprig behind the ear steadies the nerves before a show.",
		"value": 3,
		"stackable": true,
		"max_stack": 99
	},

	# --- Grain, nuts and vine fruit (from grass tufts, tall trees and vines) ---
	"grain": {
		"name": "Grain",
		"category": Category.FOOD,
		"rarity": Rarity.COMMON,
		"description": "A handful of wild grain threshed from a grass tuft. The Gourmet Guild mills it into flour.",
		"value": 2,
		"stackable": true,
		"max_stack": 99
	},
	"nuts": {
		"name": "Nuts",
		"category": Category.FOOD,
		"rarity": Rarity.COMMON,
		"description": "A pocketful of hard-shelled nuts dropped by a fully grown tree. Travel food that never spoils.",
		"value": 3,
		"stackable": true,
		"max_stack": 99
	},
	"coconut": {
		"name": "Coconut",
		"category": Category.FOOD,
		"rarity": Rarity.UNCOMMON,
		"description": "A heavy green coconut picked from an island palm. Crack it for sweet water and rich white flesh — a castaway's feast.",
		"value": 5,
		"stackable": true,
		"max_stack": 99
	},
	# Legacy id kept so old save inventories still resolve — vines now grant the
	# per-biome grape items below instead.
	"vine_fruit": {
		"name": "Vine Fruit",
		"category": Category.FOOD,
		"rarity": Rarity.UNCOMMON,
		"description": "A cluster of small sweet fruit from a wild vine strung between trees. The riper the vine, the heavier the bunch.",
		"value": 4,
		"stackable": true,
		"max_stack": 99
	},

	# --- Grapes (per-biome vine harvest; the biome decides which variety a vine bears) ---
	"imperial_grapes": {
		"name": "Imperial Grapes",
		"category": Category.FOOD,
		"rarity": Rarity.UNCOMMON,
		"description": "Plump ceremonial grapes from vines trellised through the City. The Imperial Legion presses them for victory wine.",
		"value": 4,
		"stackable": true,
		"max_stack": 99
	},
	"frost_grapes": {
		"name": "Frost Grapes",
		"category": Category.FOOD,
		"rarity": Rarity.UNCOMMON,
		"description": "Pale, ice-dusted grapes that sweeten in the cold of the Frost Mountains and the tundra beyond.",
		"value": 4,
		"stackable": true,
		"max_stack": 99
	},
	"highland_grapes": {
		"name": "Highland Grapes",
		"category": Category.FOOD,
		"rarity": Rarity.UNCOMMON,
		"description": "Hardy green grapes from vines strung across the Highlands. Tart enough to make a Trashfighter wince.",
		"value": 4,
		"stackable": true,
		"max_stack": 99
	},
	"bog_grapes": {
		"name": "Bog Grapes",
		"category": Category.FOOD,
		"rarity": Rarity.UNCOMMON,
		"description": "Dark, dusky grapes from vines draped between bog willows. The Bards College swears by the vintage.",
		"value": 4,
		"stackable": true,
		"max_stack": 99
	},
	"wild_grapes": {
		"name": "Wild Grapes",
		"category": Category.FOOD,
		"rarity": Rarity.UNCOMMON,
		"description": "Small untamed grapes from wild vines that grow wherever nobody planted them — even the Badlands tarmac.",
		"value": 4,
		"stackable": true,
		"max_stack": 99
	},
	"cactus_fruit": {
		"name": "Cactus Fruit",
		"category": Category.FOOD,
		"rarity": Rarity.COMMON,
		"description": "A sweet magenta fruit picked carefully from a desert cactus. Worth the spines, mostly.",
		"value": 3,
		"stackable": true,
		"max_stack": 99
	},
	"swamp_crystal": {
		"name": "Swamp Crystal",
		"category": Category.MATERIAL,
		"rarity": Rarity.RARE,
		"description": "A crystalline formation from the deep marsh. Faintly hums with energy.",
		"value": 25,
		"stackable": true,
		"max_stack": 10
	},
	"frost_shard": {
		"name": "Frost Shard",
		"category": Category.MATERIAL,
		"rarity": Rarity.RARE,
		"description": "A sliver of ice from Pinefrost Mountain that never melts. The Mages Guild is very interested in these.",
		"value": 30,
		"stackable": true,
		"max_stack": 10
	},
	"climbing_rope": {
		"name": "Climbing Rope",
		"category": Category.MATERIAL,
		"rarity": Rarity.UNCOMMON,
		"description": "Sturdy hemp rope. Essential for Highland expeditions.",
		"value": 8,
		"stackable": true,
		"max_stack": 5
	},

	# --- Ores (mined from ore rocks; every biome carries one metal in its mineral table) ---
	"iron_ore": {
		"name": "Iron Ore",
		"category": Category.MATERIAL,
		"rarity": Rarity.COMMON,
		"description": "A rust-streaked chunk of iron ore chipped from a mineral rock. The backbone of honest smithing.",
		"value": 5,
		"stackable": true,
		"max_stack": 99
	},
	"copper_ore": {
		"name": "Copper Ore",
		"category": Category.MATERIAL,
		"rarity": Rarity.COMMON,
		"description": "A green-flecked lump of copper ore. Soft, conductive and endlessly useful.",
		"value": 5,
		"stackable": true,
		"max_stack": 99
	},
	"tin_ore": {
		"name": "Tin Ore",
		"category": Category.MATERIAL,
		"rarity": Rarity.COMMON,
		"description": "A dull silvery nugget of tin ore. Alloyed with copper it makes something better than either.",
		"value": 5,
		"stackable": true,
		"max_stack": 99
	},
	"silver_ore": {
		"name": "Silver Ore",
		"category": Category.MATERIAL,
		"rarity": Rarity.UNCOMMON,
		"description": "A bright vein of silver ore from the cold uplands. The Mages Guild pays well for the pure stuff.",
		"value": 12,
		"stackable": true,
		"max_stack": 99
	},
	"gold_ore": {
		"name": "Gold Ore",
		"category": Category.MATERIAL,
		"rarity": Rarity.RARE,
		"description": "A heavy chunk of ore threaded with unmistakable gold. The desert keeps its riches buried.",
		"value": 25,
		"stackable": true,
		"max_stack": 99
	},

	# --- Gems (mined from gem rocks; each biome's mineral table lists its native stones) ---
	"quartz": {
		"name": "Quartz",
		"category": Category.MATERIAL,
		"rarity": Rarity.COMMON,
		"description": "A cloudy crystal point pried from a gem rock. Common, but no two are alike.",
		"value": 6,
		"stackable": true,
		"max_stack": 99
	},
	"amethyst": {
		"name": "Amethyst",
		"category": Category.MATERIAL,
		"rarity": Rarity.UNCOMMON,
		"description": "A violet crystal that catches the light. City jewellers can't keep it in stock.",
		"value": 14,
		"stackable": true,
		"max_stack": 99
	},
	"onyx": {
		"name": "Onyx",
		"category": Category.MATERIAL,
		"rarity": Rarity.UNCOMMON,
		"description": "A banded black stone, cold and glassy. The Shadow Legion favours it for sigils.",
		"value": 14,
		"stackable": true,
		"max_stack": 99
	},
	"emerald": {
		"name": "Emerald",
		"category": Category.MATERIAL,
		"rarity": Rarity.RARE,
		"description": "A deep green gem from the old hills. Said to hold a little of the forest's patience.",
		"value": 30,
		"stackable": true,
		"max_stack": 99
	},
	"ruby": {
		"name": "Ruby",
		"category": Category.MATERIAL,
		"rarity": Rarity.RARE,
		"description": "A blood-red gem that smoulders in sunlight. The desert gives them up grudgingly.",
		"value": 30,
		"stackable": true,
		"max_stack": 99
	},
	"sapphire": {
		"name": "Sapphire",
		"category": Category.MATERIAL,
		"rarity": Rarity.RARE,
		"description": "A clear blue gem from the high frost. The Mages Guild grinds flawed ones into focus dust.",
		"value": 30,
		"stackable": true,
		"max_stack": 99
	},
	"opal": {
		"name": "Opal",
		"category": Category.MATERIAL,
		"rarity": Rarity.RARE,
		"description": "A milky stone shot through with shifting colour. No two facets ever agree.",
		"value": 30,
		"stackable": true,
		"max_stack": 99
	},
	"diamond": {
		"name": "Diamond",
		"category": Category.MATERIAL,
		"rarity": Rarity.EPIC,
		"description": "A flawless crystal harder than anything else the ground offers. Tundra prospectors dream of these.",
		"value": 60,
		"stackable": true,
		"max_stack": 99
	},

	# === COOKED DISHES (produced by the Cooking Station; see RecipeDatabase) ===
	"cooked_berry_medley": {
		"name": "Berry Medley",
		"category": Category.FOOD,
		"food_health": 30,
		"rarity": Rarity.COMMON,
		"description": "A warm bowl of foraged berries, stewed soft. Honest Gourmet Guild comfort food.",
		"value": 12,
		"stackable": true,
		"max_stack": 20
	},
	"cooked_grilled_apple": {
		"name": "Grilled Apples",
		"category": Category.FOOD,
		"food_health": 25,
		"rarity": Rarity.COMMON,
		"description": "Highland apples blistered over the coals until they go to syrup.",
		"value": 10,
		"stackable": true,
		"max_stack": 20
	},
	"cooked_mushroom_skewer": {
		"name": "Mushroom Skewer",
		"category": Category.FOOD,
		"food_health": 35,
		"rarity": Rarity.UNCOMMON,
		"description": "Toadstools charred on a stick. Bitter, filling, and best not eaten raw.",
		"value": 14,
		"stackable": true,
		"max_stack": 20
	},
	"cooked_hearty_stew": {
		"name": "Hearty Stew",
		"category": Category.FOOD,
		"food_health": 60,
		"rarity": Rarity.RARE,
		"description": "Mushrooms, grain and grit, simmered down into the kind of meal that gets a Trashfighter through a cold night.",
		"value": 28,
		"stackable": true,
		"max_stack": 20
	},

	# === DATASHARDS ===
	"datashard_fragment": {
		"name": "Datashard Fragment",
		"category": Category.DATASHARD,
		"rarity": Rarity.UNCOMMON,
		"description": "A fragment of encrypted data. Collect enough to reconstruct a full datashard.",
		"value": 10,
		"stackable": true,
		"max_stack": 99
	},
	"encrypted_datashard_bundle": {
		"name": "Encrypted Datashard Bundle",
		"category": Category.DATASHARD,
		"rarity": Rarity.RARE,
		"description": "A locked data package recovered from an Access Point. Requires decryption.",
		"value": 50,
		"stackable": true,
		"max_stack": 10
	},
	"shadow_legion_cipher": {
		"name": "Shadow Legion Cipher",
		"category": Category.DATASHARD,
		"rarity": Rarity.EPIC,
		"description": "A decryption key used by the Shadow Legion. What secrets does it unlock?",
		"value": 75,
		"stackable": true,
		"max_stack": 5
	},

	# === QUEST ITEMS ===
	"imperial_seal": {
		"name": "Imperial Seal",
		"category": Category.QUEST_ITEM,
		"rarity": Rarity.RARE,
		"description": "The official seal of the Imperial Legion. Grants access to restricted areas.",
		"value": 0,
		"stackable": false,
		"max_stack": 1
	},
	"old_map_fragment": {
		"name": "Old Map Fragment",
		"category": Category.QUEST_ITEM,
		"rarity": Rarity.UNCOMMON,
		"description": "A torn piece of an old map. Shows a path that doesn't appear on modern maps.",
		"value": 0,
		"stackable": false,
		"max_stack": 1
	},
	"waterlogged_journal": {
		"name": "Waterlogged Journal",
		"category": Category.QUEST_ITEM,
		"rarity": Rarity.UNCOMMON,
		"description": "A soggy journal recovered from the Marsh. Most of the ink has run, but some entries are legible.",
		"value": 0,
		"stackable": false,
		"max_stack": 1
	},
	"tinkers_toolkit": {
		"name": "Tinker's Toolkit",
		"category": Category.QUEST_ITEM,
		"rarity": Rarity.UNCOMMON,
		"description": "A well-worn set of tools. Tinker Cog would probably appreciate having this back.",
		"value": 0,
		"stackable": false,
		"max_stack": 1
	},
	"trashfighter_schematics": {
		"name": "Trashfighter Schematics",
		"category": Category.QUEST_ITEM,
		"rarity": Rarity.RARE,
		"description": "Technical blueprints for some kind of reclamation device. The Trashfighters clearly have ambitions.",
		"value": 0,
		"stackable": false,
		"max_stack": 1
	},
	"cybergirl_compass_module": {
		"name": "CyberGIRL Compass Module",
		"category": Category.QUEST_ITEM,
		"rarity": Rarity.UNCOMMON,
		"description": "A navigation firmware upgrade for your CyberGIRL device. Enables a compass heading display.",
		"value": 0,
		"stackable": false,
		"max_stack": 1
	},
	"cybergirl_map_module": {
		"name": "CyberGIRL Map Module",
		"category": Category.QUEST_ITEM,
		"rarity": Rarity.RARE,
		"description": "An advanced cartographic module for your CyberGIRL device. Enables a real-time terrain minimap.",
		"value": 0,
		"stackable": false,
		"max_stack": 1
	},

	# === CONSUMABLES ===
	"recipe_mushroom_stew": {
		"name": "Recipe: Mushroom Stew",
		"category": Category.CONSUMABLE,
		"rarity": Rarity.UNCOMMON,
		"description": "A Gourmet Guild recipe card. Teaches how to prepare a hearty mushroom stew.",
		"value": 15,
		"stackable": false,
		"max_stack": 1
	},
	"health_potion": {
		"name": "Health Potion",
		"category": Category.CONSUMABLE,
		"rarity": Rarity.COMMON,
		"description": "A basic restorative brew. Tastes like mint and regret.",
		"value": 10,
		"stackable": true,
		"max_stack": 20
	},
	"energy_tonic": {
		"name": "Energy Tonic",
		"category": Category.CONSUMABLE,
		"rarity": Rarity.COMMON,
		"description": "A fizzy drink that restores energy. The Gourmet Guild's best seller.",
		"value": 8,
		"stackable": true,
		"max_stack": 20
	},
	"smoke_bomb": {
		"name": "Smoke Bomb",
		"category": Category.CONSUMABLE,
		"rarity": Rarity.UNCOMMON,
		"description": "A Trashfighter special. Creates a cloud of concealing smoke.",
		"value": 20,
		"stackable": true,
		"max_stack": 10
	},

	# === ARMOR (worn, non-weapon gear: charms, cloaks, shields, amulets, quivers) ===
	"frost_ward_charm": {
		"name": "Frost Ward Charm",
		"category": Category.ARMOR,
		"rarity": Rarity.RARE,
		"description": "A Mages Guild enchantment that protects against cold. Useful on Pinefrost.",
		"value": 45,
		"stackable": false,
		"max_stack": 1
	},
	"shadow_cloak": {
		"name": "Shadow Cloak",
		"category": Category.ARMOR,
		"rarity": Rarity.EPIC,
		"description": "A cloak woven by the Shadow Legion. Makes the wearer harder to notice.",
		"value": 100,
		"stackable": false,
		"max_stack": 1
	},

	# --- Wearable gear (worn visibly on the overworld character; see EquipmentData) ---
	# The legacy one-piece melee/ranged weapon items were removed; weapons are now Blacksmith
	# WeaponBlueprints. What remains here is shields (ARMOR), the Mage Staff + held spell-foci
	# (WEAPON / WeaponClass.SPELL), and accessories (ARMOR).
	"shield": {
		"name": "Wooden Shield",
		"category": Category.ARMOR,
		"rarity": Rarity.COMMON,
		"description": "A sturdy round board with an iron boss. Carried in the left hand.",
		"value": 35,
		"stackable": false,
		"max_stack": 1
	},
	"mage_staff": {
		"name": "Mage Staff",
		"category": Category.WEAPON,
		"rarity": Rarity.RARE,
		"description": "A gnarled wooden staff crowned with a glowing blue crystal. Held in both hands.",
		"value": 220,
		"stackable": false,
		"max_stack": 1
	},
	# One-handed held spell-foci (cast, not swung — WeaponClass.SPELL)
	"book":         {"name": "Spellbook",    "category": Category.WEAPON, "rarity": Rarity.UNCOMMON, "description": "A leather-bound tome of incantations, carried in one hand.", "value": 80, "stackable": false, "max_stack": 1},
	"scroll":       {"name": "Scroll",       "category": Category.WEAPON, "rarity": Rarity.UNCOMMON, "description": "A rolled vellum scroll inscribed with runes, held in one hand.", "value": 60, "stackable": false, "max_stack": 1},
	# Shields (off-hand armour)
	"shield_celtic": {"name": "Golden Celtic Shield", "category": Category.ARMOR, "rarity": Rarity.RARE,   "description": "An ornate round shield with golden Celtic knotwork. Carried in the left hand.", "value": 160, "stackable": false, "max_stack": 1},
	"shield_heater": {"name": "Heater Shield",        "category": Category.ARMOR, "rarity": Rarity.COMMON, "description": "A classic flat-topped knight's shield. Carried in the left hand.", "value": 50, "stackable": false, "max_stack": 1},
	"maras_amulet": {
		"name": "Mara's Amulet",
		"category": Category.ARMOR,
		"rarity": Rarity.RARE,
		"description": "A simple blue pendant on a slender chain, said to carry Mara's blessing. Worn around the neck.",
		"value": 80,
		"stackable": false,
		"max_stack": 1
	},
	"arrow_quiver": {
		"name": "Arrow Quiver",
		"category": Category.ARMOR,
		"rarity": Rarity.COMMON,
		"description": "A leather quiver of fletched arrows, slung across the back.",
		"value": 30,
		"stackable": false,
		"max_stack": 1
	},
	# ── Ranged ammo (Phase 2): counts stack here; the AmmoDefinition .tres hold the profile + riders. ──
	"musket_ball_rusty": {"name": "Rusty Ball", "category": Category.AMMO, "rarity": Rarity.COMMON, "description": "Salvaged scrap shot — cheap and weak, and it fouls a rifled barrel.", "value": 1, "stackable": true, "max_stack": 99},
	"musket_ball_steel": {"name": "Steel Ball", "category": Category.AMMO, "rarity": Rarity.UNCOMMON, "description": "A clean-cast lead-and-steel ball — the standard hard-hitting round.", "value": 4, "stackable": true, "max_stack": 99},
	"musket_ball_silver": {"name": "Silver Ball", "category": Category.AMMO, "rarity": Rarity.RARE, "description": "Blessed silver shot — murder on the undead, gentler on the living.", "value": 9, "stackable": true, "max_stack": 99},
	"cannonball": {"name": "Cannonball", "category": Category.AMMO, "rarity": Rarity.RARE, "description": "A hand-cannon's iron ball — devastating, with a concussive splash.", "value": 12, "stackable": true, "max_stack": 99},
	"arrow_bodkin": {"name": "Bodkin Arrow", "category": Category.AMMO, "rarity": Rarity.COMMON, "description": "A needle-pointed armour-piercing arrow. Often recovered after a shot.", "value": 2, "stackable": true, "max_stack": 99},
	"arrow_broadhead": {"name": "Broadhead Arrow", "category": Category.AMMO, "rarity": Rarity.COMMON, "description": "A wide cutting head — bleeds soft targets. Often recovered.", "value": 2, "stackable": true, "max_stack": 99},
	"arrow_fire": {"name": "Fire Arrow", "category": Category.AMMO, "rarity": Rarity.UNCOMMON, "description": "A pitch-wrapped arrow that sets its mark alight.", "value": 5, "stackable": true, "max_stack": 99},
	"arrow_silver": {"name": "Silver Arrow", "category": Category.AMMO, "rarity": Rarity.RARE, "description": "A silver-tipped arrow — bane of the undead.", "value": 8, "stackable": true, "max_stack": 99},
	"arrow_explode": {"name": "Exploding Arrow", "category": Category.AMMO, "rarity": Rarity.RARE, "description": "A powder-charged arrow that bursts on impact.", "value": 10, "stackable": true, "max_stack": 99},
	# Rum bottles fuel the flamespitter — one UNIT of rum per second of flame. The canonical "rum_bottle" is
	# a FULL 5-unit bottle (what the gunsmith sells); partial + empty bottles turn up in loot at random fill.
	# See RangedConstants.RUM_BOTTLE_ITEMS (index = units) and the flamespitter fuel path in OverworldRanged.
	"rum_bottle_empty": {"name": "Rum Bottle (Empty)", "category": Category.AMMO, "rarity": Rarity.COMMON, "description": "An empty grog bottle — no fuel left for a flamespitter.", "value": 1, "stackable": true, "max_stack": 99},
	"rum_bottle_1": {"name": "Rum Bottle (1/5)", "category": Category.AMMO, "rarity": Rarity.COMMON, "description": "A near-empty grog bottle — 1 unit of flamespitter fuel (1s of flame).", "value": 1, "stackable": true, "max_stack": 99},
	"rum_bottle_2": {"name": "Rum Bottle (2/5)", "category": Category.AMMO, "rarity": Rarity.COMMON, "description": "A part-drunk grog bottle — 2 units of flamespitter fuel (2s of flame).", "value": 2, "stackable": true, "max_stack": 99},
	"rum_bottle_3": {"name": "Rum Bottle (3/5)", "category": Category.AMMO, "rarity": Rarity.COMMON, "description": "A half-full grog bottle — 3 units of flamespitter fuel (3s of flame).", "value": 2, "stackable": true, "max_stack": 99},
	"rum_bottle_4": {"name": "Rum Bottle (4/5)", "category": Category.AMMO, "rarity": Rarity.COMMON, "description": "A mostly-full grog bottle — 4 units of flamespitter fuel (4s of flame).", "value": 3, "stackable": true, "max_stack": 99},
	"rum_bottle": {"name": "Rum Bottle (Full)", "category": Category.AMMO, "rarity": Rarity.COMMON, "description": "A full grog bottle — 5 units of fuel for a flamespitter's burning cone (5s of flame).", "value": 3, "stackable": true, "max_stack": 99},
	# Worn outfits (the MakeHuman wardrobe + any future built-ins) are OutfitDefinitions served by
	# OutfitRegistry; ItemDatabase.get_item() falls back to it for their name/description, so they need
	# no entry here. (The Peasant/Ranger sets were removed during curation.)
}


static func get_item(item_id: String) -> Dictionary:
	if item_id in ITEMS:
		var item: Dictionary = ITEMS[item_id].duplicate()
		item["id"] = item_id
		# Every FOOD item grants health when eaten; fall back to a rarity default so item
		# defs only need to set "food_health" when they want a non-standard value.
		if item.get("category", -1) == Category.FOOD and not item.has("food_health"):
			item["food_health"] = FOOD_HEALTH_BY_RARITY.get(item.get("rarity", Rarity.COMMON), 15)
		if item.get("category", -1) == Category.WEAPON:
			item["weapon_class"] = weapon_class_of(item_id)
		return item
	# Herb-infused meals (id "meal_<recipe>__<herb>") are not hand-authored — their
	# definition is derived deterministically from the recipe + herb, so the id alone is
	# enough to reconstruct them on load. RecipeDatabase owns that derivation.
	var derived: Dictionary = RecipeDatabase.derive_meal_def(item_id)
	if not derived.is_empty():
		return derived
	# Registry outfits (core / mod clothing) without a hand-authored ITEMS row above synthesise an
	# EQUIPMENT entry from their OutfitDefinition, so a loaded custom outfit lists, buys/sells and
	# equips exactly like the built-in outfits. (The shipped outfits keep their ITEMS rows and hit
	# the lookup above first.)
	var outfit: OutfitDefinition = OutfitRegistry.get_outfit(item_id)
	if outfit != null:
		return {
			"id": item_id,
			"name": outfit.display_name if outfit.display_name != "" else item_id,
			"category": Category.ARMOR,
			"rarity": Rarity.COMMON,
			"description": outfit.description,
			"value": 0,
			"stackable": false,
			"max_stack": 1,
		}
	# Blacksmith weapon components: stackable parts produced by disassembly, consumed by forging.
	var comp: WeaponComponent = WeaponComponentRegistry.get_component(StringName(item_id))
	if comp != null:
		return {
			"id": item_id,
			"name": comp.display_name if comp.display_name != "" else item_id,
			"category": Category.WEAPON_COMPONENT,
			"rarity": Rarity.COMMON,
			"description": "A weapon component (%s). Forge it into a weapon at the Blacksmith." % String(comp.component_class),
			"value": 5,
			"stackable": true,
			"max_stack": 99,
		}
	# Blacksmith-forged / core weapon blueprints: equippable single-item weapons.
	var bp: WeaponBlueprint = WeaponBlueprintRegistry.get_blueprint(StringName(item_id))
	if bp != null:
		return {
			"id": item_id,
			"name": bp.display_name if bp.display_name != "" else item_id,
			"category": Category.WEAPON,
			"weapon_class": weapon_class_of(item_id),
			"rarity": Rarity.COMMON,
			"description": "A weapon forged at the Blacksmith.",
			"value": 40,
			"stackable": false,
			"max_stack": 1,
		}
	push_warning("ItemDatabase: Unknown item_id '%s'" % item_id)
	return {}


static func get_items_by_category(category: Category) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for item_id: String in ITEMS:
		if ITEMS[item_id].category == category:
			var item: Dictionary = ITEMS[item_id].duplicate()
			item["id"] = item_id
			result.append(item)
	return result


static func get_rarity_color(rarity: Rarity) -> Color:
	return RARITY_COLORS.get(rarity, Color.WHITE)


## The WeaponClass (MELEE / RANGED / SPELL) of a weapon item, or WeaponClass.NONE for anything that
## isn't a weapon. Single source of truth: spell-foci come from SPELL_WEAPON_IDS, everything else is
## resolved from its WeaponBlueprint family (ranged families per RangedConstants → RANGED, else MELEE).
static func weapon_class_of(item_id: String) -> WeaponClass:
	if SPELL_WEAPON_IDS.has(item_id):
		return WeaponClass.SPELL
	var bp: WeaponBlueprint = WeaponBlueprintRegistry.get_blueprint(StringName(item_id))
	if bp != null:
		return WeaponClass.RANGED if RangedConstants.is_ranged_family(bp.weapon_type) else WeaponClass.MELEE
	return WeaponClass.NONE


## The display name of a WeaponClass ("Melee" / "Ranged" / "Spell"), or "" for NONE.
static func weapon_class_name(wclass: WeaponClass) -> String:
	return WEAPON_CLASS_NAMES.get(wclass, "")


## The Category of a hand-authored item (ITEMS), or -1 when unknown. Cheap, warning-free — for callers
## that only need to classify an id (e.g. "is this ammo?") without the full get_item() synthesis.
static func category_of(item_id: String) -> int:
	return int(ITEMS[item_id].get("category", -1)) if item_id in ITEMS else -1


## True when `item_id` is an AMMO-category item (musket balls, arrows, cannonballs, rum). These are the
## items that can be equipped into the invisible ammo pouch (EquipmentData.Slot.AMMO) to select which
## round a ranged weapon draws.
static func is_ammo(item_id: String) -> bool:
	return category_of(item_id) == Category.AMMO
