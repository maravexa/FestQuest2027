class_name ShopData

## Static data class defining all shop inventories in the FF27 overworld.
## sell_price = what the SHOP charges the player to buy it
## buy_price = what the SHOP pays the player for it
## stock = -1 for infinite, positive number for limited per-visit stock

const DEFAULT_BUY_RATE: float = 0.4  # for items not in the shop's table

const SHOPS: Dictionary = {
	"imperial_quartermaster": {
		"name": "Imperial Quartermaster",
		"guild": ZoneData.Guild.IMPERIAL_LEGION,
		"cell": 2,
		"position_offset": Vector3(-8, 0, 6),
		"greeting": "The Legion supplies the finest equipment. What do you need?",
		"barks": [
			"Everything here is Legion-certified. Quality guaranteed.",
			"We supply every guild office in the Capitol. Volume discounts... eventually.",
			"The Trashfighters think they can compete with our gear. Amusing."
		],
		"stock": {
			"health_potion": {"sell_price": 12, "buy_price": 5, "stock": -1},
			"energy_tonic": {"sell_price": 10, "buy_price": 4, "stock": -1},
			"iron_scrap": {"sell_price": 5, "buy_price": 2, "stock": -1},
			"climbing_rope": {"sell_price": 15, "buy_price": 6, "stock": 3},
			"smoke_bomb": {"sell_price": 25, "buy_price": 10, "stock": 5},
		}
	},
	"gourmet_vendor": {
		"name": "Gourmet Provisions",
		"guild": ZoneData.Guild.GOURMET_GUILD,
		"cell": 5,
		"position_offset": Vector3(6, 0, -6),
		"greeting": "Welcome! Taste the finest plant-based provisions in the faire.",
		"barks": [
			"Everything is locally sourced. The Trashfighter Highlands have the best wild herbs.",
			"Try the energy tonic — our own recipe. It's basically liquid sunshine.",
			"We're the only guild that feeds everyone. Remember that at tip time."
		],
		"stock": {
			"health_potion": {"sell_price": 10, "buy_price": 5, "stock": -1},
			"energy_tonic": {"sell_price": 8, "buy_price": 4, "stock": -1},
			"dried_herbs": {"sell_price": 4, "buy_price": 2, "stock": -1},
			"recipe_mushroom_stew": {"sell_price": 20, "buy_price": 8, "stock": 1},
		}
	},
	"trashfighter_dealer": {
		"name": "Scrap Exchange",
		"guild": ZoneData.Guild.TRASHFIGHTERS,
		"cell": 7,
		"position_offset": Vector3(4, 0, 6),
		"greeting": "One person's trash, another's treasure. Let's trade.",
		"barks": [
			"Everything here was salvaged, repaired, and marked up. That's the cycle of life.",
			"I'll buy your junk. Literally. I'll buy actual junk from you.",
			"The Mages Guild thinks they're above trading scrap. Then they come here at midnight."
		],
		"stock": {
			"scrap_metal": {"sell_price": 5, "buy_price": 3, "stock": -1},
			"iron_scrap": {"sell_price": 4, "buy_price": 2, "stock": -1},
			"smoke_bomb": {"sell_price": 20, "buy_price": 10, "stock": -1},
			"climbing_rope": {"sell_price": 12, "buy_price": 5, "stock": -1},
			"tinkers_toolkit": {"sell_price": 35, "buy_price": 15, "stock": 1},
		}
	},
	"bard_curiosities": {
		"name": "Curiosities & Curios",
		"guild": ZoneData.Guild.BARDS_COLLEGE,
		"cell": 8,
		"position_offset": Vector3(-6, 0, 6),
		"greeting": "Artifacts, oddities, and stories — everything has a price and a tale.",
		"barks": [
			"This datashard? Found it in the deep swamp. Cost me a good pair of boots.",
			"I trade in information as much as goods. What do you know?",
			"The Shadow Legion sold me this cipher. Or did I steal it? The story changes."
		],
		"stock": {
			"datashard_fragment": {"sell_price": 15, "buy_price": 8, "stock": 10},
			"encrypted_datashard_bundle": {"sell_price": 65, "buy_price": 30, "stock": 2},
			"shadow_legion_cipher": {"sell_price": 100, "buy_price": 50, "stock": 1},
			"waterlogged_journal": {"sell_price": 18, "buy_price": 8, "stock": 1},
			"health_potion": {"sell_price": 14, "buy_price": 5, "stock": -1},
		}
	},
	"mage_artificer": {
		"name": "Artificer's Alcove",
		"guild": ZoneData.Guild.MAGES_GUILD,
		"cell": 1,
		"position_offset": Vector3(-5, 0, -4),
		"greeting": "You've made it to the summit. The rarest goods require the longest journey.",
		"barks": [
			"The frost shards power everything in the Spire. I can spare a few... for a price.",
			"This charm took three mages a week to enchant. Naturally, it's expensive.",
			"The Gourmet Guild keeps asking me to enchant their ovens. The answer is still no."
		],
		"stock": {
			"frost_shard": {"sell_price": 45, "buy_price": 20, "stock": 3},
			"swamp_crystal": {"sell_price": 35, "buy_price": 15, "stock": 2},
			"frost_ward_charm": {"sell_price": 60, "buy_price": 25, "stock": 1},
			"shadow_cloak": {"sell_price": 130, "buy_price": 55, "stock": 1},
			"health_potion": {"sell_price": 15, "buy_price": 5, "stock": -1},
			"energy_tonic": {"sell_price": 12, "buy_price": 4, "stock": -1},
		}
	}
}


static func get_shop(shop_id: String) -> Dictionary:
	if shop_id in SHOPS:
		var shop: Dictionary = SHOPS[shop_id].duplicate(true)
		shop["id"] = shop_id
		return shop
	return {}


# Lust perks scale trade prices: SHOP_BUY lowers what the player PAYS (sell_price), SHOP_SELL raises what
# the player RECEIVES (buy_price). Both mults are 1.0 with no perk invested, leaving base prices unchanged.
static func get_sell_price(shop_id: String, item_id: String) -> int:
	var shop: Dictionary = SHOPS.get(shop_id, {})
	var stock: Dictionary = shop.get("stock", {})
	if item_id in stock:
		return maxi(1, int(round(int(stock[item_id].sell_price) * SkillEffects.get_mult(SkillEffectDef.Channel.SHOP_BUY))))
	return -1


static func get_buy_price(shop_id: String, item_id: String) -> int:
	var sell_mult: float = SkillEffects.get_mult(SkillEffectDef.Channel.SHOP_SELL)
	var shop: Dictionary = SHOPS.get(shop_id, {})
	var stock: Dictionary = shop.get("stock", {})
	if item_id in stock:
		return int(round(int(stock[item_id].buy_price) * sell_mult))
	var item_def: Dictionary = ItemDatabase.get_item(item_id)
	if item_def.is_empty():
		return 0
	if item_def.category == ItemDatabase.Category.QUEST_ITEM:
		return 0
	return maxi(1, int(round(item_def.value * DEFAULT_BUY_RATE * sell_mult)))


static func get_shop_items_for_display(shop_id: String) -> Array[Dictionary]:
	var shop: Dictionary = SHOPS.get(shop_id, {})
	var stock: Dictionary = shop.get("stock", {})
	var result: Array[Dictionary] = []
	for item_id: String in stock:
		var stock_info: Dictionary = stock[item_id]
		if stock_info.stock == 0:
			continue
		var item: Dictionary = ItemDatabase.get_item(item_id)
		if item.is_empty():
			continue
		# Use the getters so the displayed prices already reflect Lust trade perks.
		item["sell_price"] = get_sell_price(shop_id, item_id)
		item["buy_price"] = get_buy_price(shop_id, item_id)
		item["stock_remaining"] = stock_info.stock
		result.append(item)
	return result
