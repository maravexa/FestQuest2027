## ItemDatabase — static data defining all items in the game.
## Pure data, no scene dependencies. Any script can call ItemDatabase.get_item("frost_shard").
class_name ItemDatabase

enum Category {
	WEAPON,
	MATERIAL,
	DATASHARD,
	CONSUMABLE,
	QUEST_ITEM,
	EQUIPMENT,
	CURRENCY
}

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
	Category.EQUIPMENT: "Equipment",
	Category.CURRENCY: "Currency"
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
	"dried_herbs": {
		"name": "Dried Herbs",
		"category": Category.MATERIAL,
		"rarity": Rarity.COMMON,
		"description": "Aromatic herbs gathered from the Highlands. Used in cooking and alchemy.",
		"value": 2,
		"stackable": true,
		"max_stack": 99
	},
	"blackberries": {
		"name": "Blackberries",
		"category": Category.MATERIAL,
		"rarity": Rarity.COMMON,
		"description": "Plump dark berries foraged from a marsh bramble. A Gourmet Guild staple.",
		"value": 3,
		"stackable": true,
		"max_stack": 99
	},
	"blueberries": {
		"name": "Blueberries",
		"category": Category.MATERIAL,
		"rarity": Rarity.UNCOMMON,
		"description": "Hardy blue berries that ripen on the slopes of Pinefrost. Sweet and cold to the touch.",
		"value": 4,
		"stackable": true,
		"max_stack": 99
	},
	"red_berries": {
		"name": "Red Berries",
		"category": Category.MATERIAL,
		"rarity": Rarity.COMMON,
		"description": "Tart crimson berries from a Highland thicket. Best cooked before eating.",
		"value": 3,
		"stackable": true,
		"max_stack": 99
	},
	"purple_berries": {
		"name": "Purple Berries",
		"category": Category.MATERIAL,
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

	# --- Mushrooms (one per territory, gathered from harvestable clusters) ---
	"frostcap": {
		"name": "Frostcap",
		"category": Category.MATERIAL,
		"rarity": Rarity.UNCOMMON,
		"description": "A pale blue mushroom that fruits in the snowdrifts of Pinefrost Mountain. The Mages Guild brews it into a cold-resisting tonic.",
		"value": 6,
		"stackable": true,
		"max_stack": 99
	},
	"imperial_toadstool": {
		"name": "Imperial Toadstool",
		"category": Category.MATERIAL,
		"rarity": Rarity.COMMON,
		"description": "A stout red toadstool common in the shaded corners of the Capitol. Mildly bitter — best in a Gourmet Guild stew, never raw.",
		"value": 3,
		"stackable": true,
		"max_stack": 99
	},
	"bog_glowshroom": {
		"name": "Bog Glowshroom",
		"category": Category.MATERIAL,
		"rarity": Rarity.RARE,
		"description": "A luminous violet mushroom from the deepest reaches of Murkwater Marsh. It glows faintly in the dark and fetches a high price.",
		"value": 16,
		"stackable": true,
		"max_stack": 99
	},
	"scrapcap": {
		"name": "Scrapcap",
		"category": Category.MATERIAL,
		"rarity": Rarity.COMMON,
		"description": "A rusty-capped mushroom that thrives on the refuse heaps of the Trashfighter Highlands. Heartier than it looks.",
		"value": 3,
		"stackable": true,
		"max_stack": 99
	},
	"concrete_morel": {
		"name": "Concrete Morel",
		"category": Category.MATERIAL,
		"rarity": Rarity.COMMON,
		"description": "A grey morel that sprouts in the seams of the Parking Lot tarmac. An acquired taste, the Gourmet Guild insists.",
		"value": 4,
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

	# === EQUIPMENT ===
	"frost_ward_charm": {
		"name": "Frost Ward Charm",
		"category": Category.EQUIPMENT,
		"rarity": Rarity.RARE,
		"description": "A Mages Guild enchantment that protects against cold. Useful on Pinefrost.",
		"value": 45,
		"stackable": false,
		"max_stack": 1
	},
	"shadow_cloak": {
		"name": "Shadow Cloak",
		"category": Category.EQUIPMENT,
		"rarity": Rarity.EPIC,
		"description": "A cloak woven by the Shadow Legion. Makes the wearer harder to notice.",
		"value": 100,
		"stackable": false,
		"max_stack": 1
	}
}


static func get_item(item_id: String) -> Dictionary:
	if item_id in ITEMS:
		var item: Dictionary = ITEMS[item_id].duplicate()
		item["id"] = item_id
		return item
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
