extends RefCounted
## Recoverable core Shop exchanges. Pricing and visibility remain in DeckBuilderController;
## this service coordinates detached profile-document after-images with CurrencyMgr.

const COLLECTION_SOURCE := "shop"
static var _pending: Dictionary = {}

static func buy(card_id: StringName, price: int, profile_id: String, identity: String = "") -> Error:
	if card_id == &"" or price < 0:
		return ERR_INVALID_PARAMETER
	var pending_key := _pending_key(profile_id, "buy", card_id)
	var operation_id := identity if not identity.is_empty() else str(_pending.get(pending_key, _identity("buy", card_id)))
	if identity.is_empty():
		_pending[pending_key] = operation_id
	var prepared := CardCollectionMgr.prepare_shop_transaction(profile_id)
	if prepared != OK:
		return prepared
	if CardCollectionMgr.has_shop_transaction(operation_id):
		CurrencyMgr.reload_from_disk()
		_pending.erase(pending_key)
		return OK
	var candidate: Dictionary = CardCollectionMgr.prepare_shop_collection_change(card_id, 1, COLLECTION_SOURCE, operation_id)
	if candidate.is_empty():
		return ERR_INVALID_DATA
	var result := CurrencyMgr.apply_profile_transaction(operation_id, -price,
		{CardCollectionMgr.COLLECTION_FILE: candidate}, profile_id, false, true, "Card purchase", "icons_and_minions")
	if result == OK:
		CardCollectionMgr.accept_shop_transaction(candidate, card_id, 1, COLLECTION_SOURCE)
		CurrencyMgr.publish_profile_transaction()
		_pending.erase(pending_key)
	return result

static func sell(card_id: StringName, price: int, profile_id: String, identity: String = "") -> Error:
	if card_id == &"" or price < 0:
		return ERR_INVALID_PARAMETER
	var pending_key := _pending_key(profile_id, "sell", card_id)
	var operation_id := identity if not identity.is_empty() else str(_pending.get(pending_key, _identity("sell", card_id)))
	if identity.is_empty():
		_pending[pending_key] = operation_id
	var prepared := CardCollectionMgr.prepare_shop_transaction(profile_id)
	if prepared != OK:
		return prepared
	if CardCollectionMgr.has_shop_transaction(operation_id):
		CurrencyMgr.reload_from_disk()
		_pending.erase(pending_key)
		return OK
	if not CardCollectionMgr.has_card(card_id):
		return ERR_UNAVAILABLE
	var candidate: Dictionary = CardCollectionMgr.prepare_shop_collection_change(card_id, -1, COLLECTION_SOURCE, operation_id)
	if candidate.is_empty():
		return ERR_INVALID_DATA
	var result := CurrencyMgr.apply_profile_transaction(operation_id, price,
		{CardCollectionMgr.COLLECTION_FILE: candidate}, profile_id, false, true, "Card sale", "icons_and_minions")
	if result == OK:
		CardCollectionMgr.accept_shop_transaction(candidate, card_id, -1, COLLECTION_SOURCE)
		CurrencyMgr.publish_profile_transaction()
		_pending.erase(pending_key)
	return result

static func unlock(card_id: StringName, cost: int, profile_id: String) -> Error:
	if card_id == &"" or cost < 0:
		return ERR_INVALID_PARAMETER
	var prepared: Dictionary = StatsMgr.prepare_shop_unlock_transaction(card_id, profile_id)
	if prepared.error != OK:
		return prepared.error
	var identity := "core_shop:unlock:%s" % str(card_id)
	var result := CurrencyMgr.apply_profile_transaction(identity, -cost,
		{StatsMgr.STATS_FILE: prepared.candidate}, profile_id, false, true, "Card unlock", "icons_and_minions")
	if result == OK:
		StatsMgr.accept_shop_unlock_transaction(prepared.candidate)
		CurrencyMgr.publish_profile_transaction()
	return result

static func _identity(kind: String, card_id: StringName) -> String:
	return "core_shop:%s:%s:%s" % [kind, str(card_id), Crypto.new().generate_random_bytes(16).hex_encode()]

static func _pending_key(profile_id: String, kind: String, card_id: StringName) -> String:
	return "%s\n%s\n%s" % [profile_id, kind, str(card_id)]
