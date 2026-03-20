## ShopManager — manages both Slithering Crescent shop instances with independent timers.
## FestQuest 2D shop uses Doubloons; FF27 3D shop uses Credits.
## Rotation is deterministic from seed (save/reload safe, invariant #6).
extends Node

## Rotation interval constants in seconds of in-game play time.
const FQ_ROTATION_INTERVAL: float = 1200.0   # ~20 min FQ play
const FF27_ROTATION_INTERVAL: float = 1800.0  # ~30 min FF27 play

## Accumulated in-game play time per layer (seconds).
var _fq_timer: float = 0.0
var _ff27_timer: float = 0.0

## Current rotation seeds (deterministic inventory, invariant #6).
var _fq_seed: int = 0
var _ff27_seed: int = 0

## Current rotation number per shop.
var _fq_rotation: int = 0
var _ff27_rotation: int = 0

## Card IDs purchased in recent rotations for dupe prevention.
## Array of Arrays: each inner array = card IDs purchased in that rotation.
var _fq_recent_purchases: Array = [[], [], []]

## Cached inventory for current rotation.
var _fq_cached_inventory: Array = []
var _fq_cached_rotation: int = -1

# ---------------------------------------------------------------------------
# Permanent shelf pricing
# ---------------------------------------------------------------------------

const FQ_COMMON_PRICE: int = 30    # 3 silver
const FQ_ODD_PRICE: int = 80       # 8 silver
const FQ_RARE_PRICE: int = 250     # 2 gold 5 silver

# ---------------------------------------------------------------------------
# Timer advancement — call each process frame from the active layer
# ---------------------------------------------------------------------------

## Advance FestQuest shop timer by delta seconds (call only when FQ layer active).
func advance_fq_time(delta: float) -> void:
	_fq_timer += delta
	while _fq_timer >= FQ_ROTATION_INTERVAL:
		_fq_timer -= FQ_ROTATION_INTERVAL
		_rotate_fq_shop()

## Advance FF27 shop timer by delta seconds (call only when FF27 layer active).
func advance_ff27_time(delta: float) -> void:
	_ff27_timer += delta
	while _ff27_timer >= FF27_ROTATION_INTERVAL:
		_ff27_timer -= FF27_ROTATION_INTERVAL
		_ff27_rotation += 1

## Returns seconds remaining until next FQ rotation.
func get_fq_time_remaining() -> float:
	return maxf(0.0, FQ_ROTATION_INTERVAL - _fq_timer)

## Returns seconds remaining until next FF27 rotation.
func get_ff27_time_remaining() -> float:
	return maxf(0.0, FF27_ROTATION_INTERVAL - _ff27_timer)

func _rotate_fq_shop() -> void:
	_fq_rotation += 1
	# Shift purchase history: drop oldest, add new empty slot
	if _fq_recent_purchases.size() >= 3:
		_fq_recent_purchases.pop_front()
	_fq_recent_purchases.append([])
	_fq_cached_rotation = -1  # invalidate cache

# ---------------------------------------------------------------------------
# Rotation seed helpers
# ---------------------------------------------------------------------------

## Returns the deterministic seed for the current FQ shop rotation.
func get_fq_rotation_seed() -> int:
	return _fq_seed ^ (_fq_rotation * 0x9E3779B9)

## Returns the deterministic seed for the current FF27 shop rotation.
func get_ff27_rotation_seed() -> int:
	return _ff27_seed ^ (_ff27_rotation * 0x9E3779B9)

# ---------------------------------------------------------------------------
# FestQuest shop inventory
# ---------------------------------------------------------------------------

## Returns the current FQ shop inventory as an Array of ShopListing resources.
func get_festquest_inventory(act_season: Constants.Season) -> Array:
	if _fq_cached_rotation == _fq_rotation and _fq_cached_inventory.size() > 0:
		return _fq_cached_inventory

	var inventory: Array = []

	# Permanent shelf: 3-4 Common S25 cards at fixed low prices
	var season_filter: Array = [Constants.Season.S25]
	if act_season == Constants.Season.S26:
		season_filter = [Constants.Season.S25, Constants.Season.S26]

	var common_pool: Array[CardDefinition] = CardDatabase.query(season_filter, [Constants.Rarity.COMMON])
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = _fq_seed  # Use base seed for permanent shelf (always same)

	var perm_count: int = mini(common_pool.size(), rng.randi_range(3, 4))
	var perm_used: Array = []
	for i: int in range(perm_count):
		if common_pool.is_empty():
			break
		var idx: int = rng.randi() % common_pool.size()
		var card: CardDefinition = common_pool[idx]
		var listing: ShopListing = ShopListing.new()
		listing.item_type = ShopListing.ItemType.CARD
		listing.item_id = card.id
		listing.uses_doubloons = true
		listing.price = FQ_COMMON_PRICE
		listing.rarity = Constants.Rarity.COMMON
		listing.stock = -1  # unlimited
		inventory.append(listing)
		perm_used.append(card.id)
		common_pool.remove_at(idx)

	# Rotating shelf: deterministic from rotation seed
	var rot_rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rot_rng.seed = get_fq_rotation_seed()

	# Get recently purchased cards for dupe prevention
	var recent_ids: Array = []
	for rotation_purchases: Array in _fq_recent_purchases:
		recent_ids.append_array(rotation_purchases)

	# 2-3 Odd cards
	var odd_pool: Array[CardDefinition] = CardDatabase.query(season_filter, [Constants.Rarity.ODD])
	# Filter out recent purchases and permanent shelf cards
	var filtered_odd: Array[CardDefinition] = []
	for card: CardDefinition in odd_pool:
		if card.id not in recent_ids and card.id not in perm_used:
			filtered_odd.append(card)

	var odd_count: int = mini(filtered_odd.size(), rot_rng.randi_range(2, 3))
	for i: int in range(odd_count):
		if filtered_odd.is_empty():
			break
		var idx: int = rot_rng.randi() % filtered_odd.size()
		var card: CardDefinition = filtered_odd[idx]
		var listing: ShopListing = ShopListing.new()
		listing.item_type = ShopListing.ItemType.CARD
		listing.item_id = card.id
		listing.uses_doubloons = true
		listing.price = FQ_ODD_PRICE
		listing.rarity = Constants.Rarity.ODD
		listing.stock = 1
		inventory.append(listing)
		filtered_odd.remove_at(idx)

	# 0-1 Rare card (premium price)
	var rare_pool: Array[CardDefinition] = CardDatabase.query(season_filter, [Constants.Rarity.RARE])
	var filtered_rare: Array[CardDefinition] = []
	for card: CardDefinition in rare_pool:
		if card.id not in recent_ids:
			filtered_rare.append(card)

	if filtered_rare.size() > 0 and rot_rng.randf() < 0.4:
		var idx: int = rot_rng.randi() % filtered_rare.size()
		var card: CardDefinition = filtered_rare[idx]
		var listing: ShopListing = ShopListing.new()
		listing.item_type = ShopListing.ItemType.CARD
		listing.item_id = card.id
		listing.uses_doubloons = true
		listing.price = FQ_RARE_PRICE
		listing.rarity = Constants.Rarity.RARE
		listing.stock = 1
		inventory.append(listing)

	_fq_cached_inventory = inventory
	_fq_cached_rotation = _fq_rotation
	return inventory

# ---------------------------------------------------------------------------
# Purchase
# ---------------------------------------------------------------------------

## Purchases a card from the FQ shop. Returns true on success.
func purchase_card(card_id: StringName, currency: String) -> bool:
	# Find the listing in cached inventory
	var listing: ShopListing = null
	for l: ShopListing in _fq_cached_inventory:
		if l.item_id == card_id and (l.stock == -1 or l.stock > 0):
			listing = l
			break

	if listing == null:
		push_warning("ShopManager.purchase_card: card '%s' not found in inventory" % card_id)
		return false

	# Deduct currency
	var success: bool = false
	if currency == "doubloons":
		success = CurrencyMgr.spend_doubloons(listing.price)
	elif currency == "credits":
		success = CurrencyMgr.spend_credits(listing.price)

	if not success:
		return false

	# Add card to collection (invariant #4)
	CardCollectionMgr.add_card(card_id, "shop_fq")

	# Track purchase for dupe prevention
	if _fq_recent_purchases.size() > 0:
		_fq_recent_purchases[_fq_recent_purchases.size() - 1].append(card_id)

	# Reduce stock
	if listing.stock > 0:
		listing.stock -= 1

	return true

# ---------------------------------------------------------------------------
# Serialization
# ---------------------------------------------------------------------------

func serialize() -> Dictionary:
	return {
		"fq_timer": _fq_timer,
		"ff27_timer": _ff27_timer,
		"fq_seed": _fq_seed,
		"ff27_seed": _ff27_seed,
		"fq_rotation": _fq_rotation,
		"ff27_rotation": _ff27_rotation,
		"fq_recent_purchases": _fq_recent_purchases.duplicate(true),
	}

func deserialize(data: Dictionary) -> void:
	_fq_timer = float(data.get("fq_timer", 0.0))
	_ff27_timer = float(data.get("ff27_timer", 0.0))
	_fq_seed = int(data.get("fq_seed", 0))
	_ff27_seed = int(data.get("ff27_seed", 0))
	_fq_rotation = int(data.get("fq_rotation", 0))
	_ff27_rotation = int(data.get("ff27_rotation", 0))
	_fq_recent_purchases = data.get("fq_recent_purchases", [[], [], []])
	_fq_cached_rotation = -1  # invalidate cache
