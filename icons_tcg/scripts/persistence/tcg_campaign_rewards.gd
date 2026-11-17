extends RefCounted
## TCG compatibility adapter for shared deterministic Campaign reward plans;
## this adapter freezes outcomes and journals claims before cosmetic animation.
const ProfileJSON = preload("res://shared/util/profile_json.gd")
const TABLES = preload("res://shared/progression/core_reward_policy.gd")
const TIERS := {"common": 0, "odd": 1, "rare": 2, "exotic": 3}
const MULTIPLIERS := {"common": 0.5, "odd": 1.0, "rare": 1.5, "exotic": 2.5}

static func valid_campaign(data: Dictionary) -> bool:
	var tier := str(data.get("tier", ""))
	var base := tier.trim_prefix("xl_")
	return (data.get("season") is int or data.get("season") is float) and data.season == floor(data.season) \
		and (data.get("faction") is int or data.get("faction") is float) and data.faction == floor(data.faction) \
		and base in TIERS and (tier == base or tier == "xl_" + base) \
		and int(data.season) in StatsMgr.CAMPAIGN_SEASONS \
		and int(data.faction) in Constants.GuildFaction.values() \
		and (data.get("multiplier") is int or data.get("multiplier") is float) \
		and is_equal_approx(float(data.multiplier), MULTIPLIERS[base])

const CoreRewards = preload("res://shared/progression/core_campaign_rewards.gd")

static func freeze(session_id: String, campaign: Dictionary, cards: Array, tier_override: int = -1, bounty: StringName = &"", through_losers: bool = false) -> Array:
	return CoreRewards.freeze(session_id, campaign, cards, tier_override, bounty, through_losers)

static func valid_spins(spins: Variant, maximum: int = 5) -> bool:
	return CoreRewards.valid_spins(spins, maximum)

static func view(spin: Dictionary) -> Dictionary:
	return CoreRewards.view(spin)

## Receipt cursor is authoritative; retrying the same index replays presentation only.
static func progress(profile_id: String, session_id: String, terminal: Dictionary) -> Dictionary:
	if not ProfileMgr.has_profile() or str(ProfileMgr.get_profile_id()) != profile_id:
		return {"error": ERR_UNAUTHORIZED}
	var status: Dictionary = CurrencyMgr.profile_transaction_status("tcg-match:v1:" + session_id, profile_id, str(terminal.currency_id))
	if status.error != OK: return {"error": status.error}
	var loaded := ProfileJSON.read(ProfileMgr.get_profile_dir().path_join("tcg_settlements.json"), {})
	if loaded.error != OK: return {"error": loaded.error}
	if loaded.data.get("version") != 1 or not loaded.data.get("receipts") is Dictionary: return {"error": ERR_FILE_CORRUPT}
	var raw: Variant = loaded.data.receipts.get(session_id)
	if not raw is Dictionary: return {"error": ERR_FILE_CORRUPT}
	var receipt: Dictionary = raw
	if not status.applied or receipt.get("fingerprint") != JSON.stringify(JSON.parse_string(JSON.stringify(terminal))).sha256_text(): return {"error": ERR_FILE_CORRUPT}
	var claimed: Variant = receipt.get("claimed", 0)
	if not (claimed is int or claimed is float) or claimed != floor(claimed) or claimed < 0 or claimed > terminal.get("spins", []).size(): return {"error": ERR_FILE_CORRUPT}
	return {"error": OK, "claimed": int(claimed), "document": loaded.data}

static func claim(profile_id: String, session_id: String, terminal: Dictionary, index: int) -> Dictionary:
	var state := progress(profile_id, session_id, terminal)
	if state.error != OK: return state
	var spins: Array = terminal.get("spins", [])
	if index < 0 or index >= spins.size() or index > int(state.claimed): return {"error": ERR_INVALID_PARAMETER}
	var identity := "tcg-spin:v1:%s:%d" % [session_id, index]
	var status: Dictionary = CurrencyMgr.profile_transaction_status(identity, profile_id, str(terminal.currency_id))
	if status.error != OK: return status
	if index < int(state.claimed):
		if not status.applied: return {"error": ERR_FILE_CORRUPT}
		_refresh_participants()
		return {"error": OK, "spin": view(spins[index]), "claimed": int(state.claimed), "replayed": true}
	if status.applied: return {"error": ERR_FILE_CORRUPT}
	var spin: Dictionary = spins[index]
	var documents := {}
	var collection: Dictionary = {}
	var delta := 0
	if spin.kind == "card":
		var error: int = CardCollectionMgr.prepare_shop_transaction(profile_id)
		if error != OK: return {"error": error}
		collection = CardCollectionMgr.prepare_shop_collection_change(StringName(spin.card), 1, "tcg_reward", identity)
		if collection.is_empty(): return {"error": ERR_INVALID_DATA}
		documents[CardCollectionMgr.COLLECTION_FILE] = collection
	elif spin.kind == "art" and not str(spin.path).is_empty():
		if str(spin.path).begins_with("skin:"):
			var prepared: Dictionary = CardSkinMgr.prepare_reward_unlock(profile_id, StringName(str(spin.path).trim_prefix("skin:")))
			if prepared.error != OK: return prepared
			documents[CardSkinMgr.SKINS_FILE] = prepared.candidate
		else:
			var loaded := ProfileJSON.read(ProfileMgr.get_profile_dir().path_join(StatsMgr.STATS_FILE), StatsMgr.serialize())
			if loaded.error != OK or not StatsMgr._valid_stats_document(loaded.data): return {"error": ERR_FILE_CORRUPT}
			var candidate: Dictionary = loaded.data.duplicate(true)
			candidate.unlocked_collectables = candidate.get("unlocked_collectables", []).duplicate()
			if not candidate.unlocked_collectables.has(spin.path): candidate.unlocked_collectables.append(spin.path)
			documents[StatsMgr.STATS_FILE] = candidate
	elif spin.kind == "jackpot": delta = TABLES.JACKPOT_DOUBLOONS
	var receipts: Dictionary = state.document.duplicate(true)
	receipts.receipts[session_id].claimed = index + 1
	documents["tcg_settlements.json"] = receipts
	var error: int = CurrencyMgr.apply_profile_transaction(identity, delta, documents, profile_id, false, true, "Campaign reel reward", "icons_and_minions", str(terminal.currency_id), delta if terminal.get("earnings_eligible", false) and terminal.currency_id == "doubloons" else 0)
	if error != OK: return {"error": error}
	if not collection.is_empty(): CardCollectionMgr.accept_shop_transaction(collection, StringName(spin.card), 1, "tcg_reward")
	if spin.kind == "art" and str(spin.path).begins_with("skin:"): CardSkinMgr.accept_reward_unlock(StringName(str(spin.path).trim_prefix("skin:")))
	_refresh_participants()
	return {"error": OK, "spin": view(spin), "claimed": index + 1, "replayed": false}

static func _refresh_participants() -> void:
	StatsMgr.accept_match_result_transaction()
	CardCollectionMgr.reload_from_disk()
	CardSkinMgr.reload_from_disk()
	CurrencyMgr.publish_profile_transaction()

static func prepare_batch(profile_id: String, session_id: String, terminal: Dictionary,
		start: int, count: int, documents: Dictionary) -> Dictionary:
	return CoreRewards.prepare_batch(profile_id, session_id, terminal, start, count, documents)

static func claim_batch(profile_id: String, session_id: String, terminal: Dictionary, count: int) -> Dictionary:
	var state := progress(profile_id, session_id, terminal)
	if state.error != OK: return state
	if count <= int(state.claimed): return {"error": OK}
	var documents := {}
	var prepared := prepare_batch(profile_id, session_id, terminal, int(state.claimed), count, documents)
	if prepared.error != OK: return prepared
	var receipts: Dictionary = state.document.duplicate(true)
	receipts.receipts[session_id].claimed = count
	documents["tcg_settlements.json"] = receipts
	var status: int = CurrencyMgr.apply_profile_transaction("tcg-spin-batch:v1:%s:%d" % [session_id, count], int(prepared.delta), documents, profile_id, false, true, "Campaign reel rewards", "icons_and_minions", str(terminal.currency_id), int(prepared.delta) if terminal.get("earnings_eligible", false) and terminal.currency_id == "doubloons" else 0)
	if status == OK: publish_batch(profile_id, prepared)
	return {"error": status}


static func publish_batch(profile_id: String, prepared: Dictionary) -> void:
	CoreRewards.publish_batch(profile_id, prepared)
