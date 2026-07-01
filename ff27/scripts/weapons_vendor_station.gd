class_name WeaponsVendorStation
extends TerminalInteractable

## A dockside weapons vendor stall. On interact it opens the SHARED overworld trading UI — the dual-panel
## grid the shopkeepers use (InventoryManager.open_trade_requested → InventoryPanel trade mode) — stocked
## with weapons. This replaces the old one-item-at-a-time WeaponsVendorPanel overlay.
##
## `ranged_vendor` flips the stall from the melee BLACKSMITH (random forged blades) to the ranged GUNSMITH
## (authored bows + firearms, each sold with a starter ammo stack so it can be fired immediately). Both are
## bought with Credits and are buy-only (InventoryPanel switches to credits + buy-only when the shop items
## carry a "weapon_offer" payload). Visual is the market_stall prop under this body (see weapons_vendor.tscn).

## When true this stall sells RANGED weapons (bow + firearms) instead of melee blades.
@export var ranged_vendor: bool = false
## How many random melee weapons the blacksmith offers (ignored for the ranged stall).
@export var melee_offer_count: int = 12

## The ranged stock: an authored blueprint id + the ammo a buyer needs to fire it + a fair credit price.
## The bow leads (friendliest to test). Rows whose blueprint content is absent are skipped at open time.
const RANGED_STOCK: Array[Dictionary] = [
	{"bp": &"bp_bow_gull", "ammo": "arrow_broadhead", "qty": 30, "price": 90},
	{"bp": &"bp_pistol_corsair", "ammo": "musket_ball_steel", "qty": 20, "price": 130},
	{"bp": &"bp_musket_deadeye", "ammo": "musket_ball_steel", "qty": 20, "price": 170},
	{"bp": &"bp_double_barrel_fangs", "ammo": "musket_ball_steel", "qty": 24, "price": 200},
	{"bp": &"bp_blunderbuss_scattergut", "ammo": "musket_ball_steel", "qty": 30, "price": 210},
	{"bp": &"bp_hand_cannon_widowmaker", "ammo": "cannonball", "qty": 10, "price": 260},
	{"bp": &"bp_spy_musket_longeye", "ammo": "musket_ball_steel", "qty": 16, "price": 260},
	{"bp": &"bp_flamespitter_davy", "ammo": "rum_bottle", "qty": 18, "price": 220},
]

## Ranged AMMUNITION the gunsmith also stocks (bought with Credits, buy-only, unlimited). Each purchase
## grants `bundle` rounds for `price` Credits. Rows whose ammo item id is unknown are skipped at open time.
const AMMO_STOCK: Array[Dictionary] = [
	{"id": "musket_ball_rusty", "bundle": 20, "price": 20},
	{"id": "musket_ball_steel", "bundle": 20, "price": 80},
	{"id": "musket_ball_silver", "bundle": 10, "price": 90},
	{"id": "cannonball", "bundle": 8, "price": 96},
	{"id": "arrow_bodkin", "bundle": 25, "price": 30},
	{"id": "arrow_broadhead", "bundle": 25, "price": 30},
	{"id": "arrow_fire", "bundle": 15, "price": 75},
	{"id": "rum_bottle", "bundle": 6, "price": 60},
]


func _ready() -> void:
	super._ready()
	terminal_type = "weapons_vendor"
	prompt_text = "[E] Ranged Weapons" if ranged_vendor else "[E] Weapons Vendor"


func _on_interact() -> void:
	super._on_interact()
	if ranged_vendor:
		InventoryManager.open_trade_requested.emit("dock_gunsmith", "Dock Gunsmith", _ranged_offers())
	else:
		InventoryManager.open_trade_requested.emit("dock_blacksmith", "Dock Blacksmith", _melee_offers())
	_complete_interaction()


## Authored ranged-weapon offers (blueprint + starter ammo) followed by loose ammunition, as InventoryPanel
## shop-item dicts. The gunsmith sells both the guns AND the rounds to feed them.
func _ranged_offers() -> Array:
	var offers: Array = []
	for s: Dictionary in RANGED_STOCK:
		var bp: WeaponBlueprint = WeaponBlueprintRegistry.get_blueprint(s["bp"])
		if bp == null:
			continue   # blueprint content not present in this build — skip rather than show a dead row.
		offers.append({
			"id": String(s["bp"]),
			"name": bp.display_name,
			"rarity": 2,
			"sell_price": int(s["price"]),
			"stock_remaining": 1,
			"weapon_offer": {
				"blueprint_id": String(s["bp"]),
				"ammo_id": String(s["ammo"]),
				"ammo_qty": int(s["qty"]),
			},
		})
	# Loose ammunition: unlimited stock, bought in bundles. `bundle_qty` grants a whole stack per purchase
	# (InventoryPanel adds that many when a plain — non-weapon_offer — row is bought).
	for a: Dictionary in AMMO_STOCK:
		var item: Dictionary = ItemDatabase.get_item(String(a["id"]))
		if item.is_empty():
			continue   # ammo item not defined in this build — skip the dead row.
		var bundle: int = int(a["bundle"])
		offers.append({
			"id": String(a["id"]),
			"name": "%s x%d" % [String(item.get("name", a["id"])), bundle],
			"rarity": int(item.get("rarity", 1)),
			"sell_price": int(a["price"]),
			"bundle_qty": bundle,
		})
	return offers


## Random forged melee weapons, as InventoryPanel shop-item dicts (deterministic per stall position).
func _melee_offers() -> Array:
	var seed_value: int = int(round(global_position.x * 13.0 + global_position.z * 7.0))
	var offers: Array = []
	var i: int = 0
	for o: Dictionary in WeaponShopGenerator.generate(seed_value, melee_offer_count):
		offers.append({
			"id": "dock_melee_%d" % i,
			"name": str(o.get("name", "Weapon")),
			"rarity": 1,
			"sell_price": int(o.get("price", 120)),
			"stock_remaining": 1,
			"weapon_offer": {
				"weapon_type": o.get("weapon_type", &"single_blade"),
				"components": o.get("components", {}),
				"name": str(o.get("name", "")),
			},
		})
		i += 1
	return offers
