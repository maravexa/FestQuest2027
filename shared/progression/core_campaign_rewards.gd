extends RefCounted
## Frozen standard-economy rewards and atomic transaction participants. No reel UI dependency.
const TABLES = preload("res://shared/progression/core_reward_policy.gd")
const ProfileJSON = preload("res://shared/util/profile_json.gd")
const TIERS := {"common": 0, "odd": 1, "rare": 2, "exotic": 3}

static func freeze(session_id: String, campaign: Dictionary, cards: Array, tier_override: int = -1, bounty: StringName = &"", through_losers: bool = false) -> Array:
	var allowed: Array[CardDefinition] = []
	var scoped: Array[CardDefinition] = []
	for card: CardDefinition in cards:
		if card == null: continue
		allowed.append(card)
		if int(card.season) == int(campaign.season): scoped.append(card)
	var pool: Array[CardDefinition] = scoped if not scoped.is_empty() else allowed
	if pool.is_empty(): return []
	var rng := RandomNumberGenerator.new()
	rng.seed = ("campaign-reels-v1:" + session_id).hash()
	var tier: int = tier_override if tier_override >= 0 else TIERS[str(campaign.tier).trim_prefix("xl_")]
	var locked: Array = Array(StatsMgr.locked_collectables())
	var spins: Array = []
	var guaranteed: CardDefinition
	if tier == TABLES.TOURNAMENT_TIER and ((not through_losers) or rng.randf() < TABLES.LOSERS_BRACKET_GUARANTEE):
		guaranteed = CardDatabase.get_card(bounty) if bounty != &"" else null
		if guaranteed == null or guaranteed.rarity != Constants.Rarity.EXOTIC or guaranteed.card_class != Constants.CardClass.ICON:
			var icons: Array[CardDefinition] = []
			var unowned: Array[CardDefinition] = []
			for card: CardDefinition in CardDatabase.get_all_cards():
				if card.rarity == Constants.Rarity.EXOTIC and card.card_class == Constants.CardClass.ICON and (int(campaign.season) < 0 or int(card.season) == int(campaign.season)):
					icons.append(card)
					if not CardCollectionMgr.has_card(card.id): unowned.append(card)
			var choices := unowned if not unowned.is_empty() else icons
			if not choices.is_empty(): guaranteed = choices[rng.randi_range(0, choices.size()-1)]
	for index in int(TABLES.TIER_SPINS[tier]):
		if index == 0 and guaranteed != null:
			spins.append({"kind": "card", "card": str(guaranteed.id), "faces": [str(guaranteed.id), str(guaranteed.id), str(guaranteed.id)]})
			continue
		var spin := {"kind": "none", "faces": []}
		var won := rng.randf() < float(TABLES.TIER_WIN_CHANCE[tier])
		if won:
			var roll := rng.randf()
			var rarity: int = TABLES.TIER_OWN_RARITY[tier]
			if roll < TABLES.OUTCOME_SAME_TIER:
				spin.kind = "card"
			elif roll < TABLES.OUTCOME_SAME_TIER + TABLES.collectable_chance(tier):
				spin.kind = "art"
				spin.path = ""
				if not locked.is_empty():
					var picked := rng.randi_range(0, locked.size() - 1)
					spin.path = str(locked[picked])
					locked.remove_at(picked)
			else:
				spin.kind = "card"
				var position := (roll - TABLES.OUTCOME_SAME_TIER - TABLES.collectable_chance(tier)) * 100.0
				var cumulative := 0.0
				for row: Array in TABLES.ADJACENT_OUTCOMES[tier]:
					cumulative += float(row[0])
					if position < cumulative:
						spin.kind = "jackpot" if str(row[1]) == "jackpot" else "card"
						rarity = int(row[2])
						break
			if spin.kind == "card":
				var matches: Array[CardDefinition] = []
				for card: CardDefinition in pool:
					if int(card.rarity) == rarity: matches.append(card)
				var choices := matches if not matches.is_empty() else pool
				spin.card = str(choices[rng.randi_range(0, choices.size() - 1)].id)
				spin.faces = [spin.card, spin.card, spin.card]
			elif spin.kind == "art" and not spin.path.is_empty():
				spin.faces = [spin.path, spin.path, spin.path]
		if spin.faces.is_empty():
			spin.faces = _losing_faces(pool, rng)
		spins.append(spin)
	return spins

static func _losing_faces(pool: Array[CardDefinition], rng: RandomNumberGenerator) -> Array:
	var faces: Array = []
	for i in 3: faces.append(str(pool[rng.randi_range(0, pool.size() - 1)].id))
	var unique := {}
	for card: CardDefinition in pool: unique[card.id] = true
	if unique.size() > 1:
		var attempts := 0
		while faces[1] == faces[0] and attempts < 16:
			faces[1] = str(pool[rng.randi_range(0, pool.size() - 1)].id)
			attempts += 1
		attempts = 0
		while faces[2] == faces[0] and faces[2] == faces[1] and attempts < 16:
			faces[2] = str(pool[rng.randi_range(0, pool.size() - 1)].id)
			attempts += 1
	return faces

static func valid_spins(spins: Variant, maximum: int = 5) -> bool:
	if not spins is Array or spins.size() > maximum: return false
	for spin: Variant in spins:
		if not spin is Dictionary or spin.get("kind") not in ["none", "card", "art", "jackpot"] or not spin.get("faces") is Array or spin.faces.size() != 3: return false
		if spin.kind == "card" and (not spin.get("card") is String or CardDatabase.get_card(StringName(spin.card)) == null): return false
		if spin.kind == "art" and (not spin.get("path") is String or not _valid_art(spin.path)): return false
		if spin.kind == "card" and spin.faces != [spin.card, spin.card, spin.card]: return false
		if spin.kind == "art" and not spin.path.is_empty() and spin.faces != [spin.path, spin.path, spin.path]: return false
		for face: Variant in spin.faces:
			if not face is String or (CardDatabase.get_card(StringName(face)) == null and not _valid_art(face)): return false
	return true

static func _valid_art(path: String) -> bool:
	if path.is_empty(): return true
	if path.begins_with("skin:"): return StringName(path.trim_prefix("skin:")) in CardSkinMgr.EARNED_SKINS
	for entries: Array in ConceptArtLibrary.list_entries_by_season().values():
		for entry: Dictionary in entries:
			if str(entry.get("path", "")) == path: return true
	return false

static func view(spin: Dictionary) -> Dictionary:
	var faces: Array = []
	for id: String in spin.faces:
		var card := CardDatabase.get_card(StringName(id))
		if card != null: faces.append(card)
		elif id.begins_with("skin:"):
			faces.append({"name": id.trim_prefix("skin:").capitalize() + " card skin", "color": Color.WHITE})
		else: faces.append(id)
	var result := {"faces": faces}
	if spin.kind == "card": result.card = CardDatabase.get_card(StringName(spin.card))
	elif spin.kind == "art": result.art = spin.path
	elif spin.kind == "jackpot": result.jackpot = TABLES.JACKPOT_DOUBLOONS
	return result

## Build one detached after-image for a revealed range; the owning settlement commits it once.
static func prepare_batch(profile_id: String, session_id: String, terminal: Dictionary,
		start: int, count: int, documents: Dictionary, game_id: String = "icons_and_minions") -> Dictionary:
	var source := "td_reward" if game_id == "icons_td" else "tcg_reward"
	var prefix := "td-spin:v1" if game_id == "icons_td" else "tcg-spin:v1"
	var spins: Array = terminal.get("spins", [])
	if start < 0 or count < start or count > spins.size(): return {"error": ERR_INVALID_PARAMETER}
	var collection: Dictionary = {}
	var delta := 0
	var acquired: Array[StringName] = []
	var first: Array[StringName] = []
	var skins: Array[StringName] = []
	for index in range(start, count):
		var spin: Dictionary = spins[index]
		if spin.kind == "card":
			if collection.is_empty():
				var status: int = CardCollectionMgr.prepare_shop_transaction(profile_id)
				if status != OK: return {"error": status}
				collection = CardCollectionMgr.serialize()
			var key := str(spin.card)
			var owned: Dictionary = collection.owned_cards
			acquired.append(StringName(key))
			if not owned.has(key): first.append(StringName(key))
			if not owned.has(key): owned[key] = {"count": 0, "source": source, "date_acquired": Time.get_date_string_from_system()}
			owned[key].count = int(owned[key].count) + 1
			collection.shop_transactions["%s:%s:%d" % [prefix, session_id, index]] = true
			documents[CardCollectionMgr.COLLECTION_FILE] = collection
		elif spin.kind == "art" and not str(spin.path).is_empty():
			if str(spin.path).begins_with("skin:"):
				skins.append(StringName(str(spin.path).trim_prefix("skin:")))
				var prepared: Dictionary = CardSkinMgr.prepare_reward_unlock(profile_id, StringName(str(spin.path).trim_prefix("skin:")))
				if prepared.error != OK: return prepared
				if not documents.has(CardSkinMgr.SKINS_FILE): documents[CardSkinMgr.SKINS_FILE] = prepared.candidate
				for skin in prepared.candidate.unlocked_skins:
					if not documents[CardSkinMgr.SKINS_FILE].unlocked_skins.has(skin): documents[CardSkinMgr.SKINS_FILE].unlocked_skins.append(skin)
			else:
				if not documents.has(StatsMgr.STATS_FILE):
					var loaded := ProfileJSON.read(ProfileMgr.get_profile_dir().path_join(StatsMgr.STATS_FILE), StatsMgr.serialize())
					if loaded.error != OK or not StatsMgr._valid_stats_document(loaded.data): return {"error": ERR_FILE_CORRUPT}
					documents[StatsMgr.STATS_FILE] = loaded.data
				var stats: Dictionary = documents[StatsMgr.STATS_FILE]
				if not stats.has("unlocked_collectables"): stats.unlocked_collectables = []
				if not stats.unlocked_collectables.has(spin.path): stats.unlocked_collectables.append(spin.path)
		elif spin.kind == "jackpot": delta += TABLES.JACKPOT_DOUBLOONS
	return {"error": OK, "delta": delta, "acquired": acquired, "first": first, "skins": skins}

static func _refresh_participants() -> void:
	StatsMgr.accept_match_result_transaction()
	CardCollectionMgr.reload_from_disk()
	CardSkinMgr.reload_from_disk()
	CurrencyMgr.publish_profile_transaction()

static func publish_batch(profile_id: String, prepared: Dictionary, source: String = "tcg_reward") -> void:
	if str(ProfileMgr.get_profile_id()) != profile_id: return
	for skin: StringName in prepared.get("skins", []): CardSkinMgr.accept_reward_unlock(skin)
	_refresh_participants()
	for id: StringName in prepared.get("acquired", []):
		if str(ProfileMgr.get_profile_id()) != profile_id: return
		CardCollectionMgr.card_added.emit(id, source)
	for id: StringName in prepared.get("first", []):
		if str(ProfileMgr.get_profile_id()) != profile_id: return
		CardCollectionMgr.card_first_acquired.emit(id)
