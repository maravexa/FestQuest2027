extends RefCounted
## Quickplay terminal settlement uses the existing profile journal. The currency
## receipt, detailed stats and result receipt become one recoverable transaction.
const ProfileJSON = preload("res://shared/util/profile_json.gd")
const RECEIPTS_FILE := "tcg_settlements.json"
const Tournament = preload("res://icons_tcg/scripts/persistence/tcg_tournament_progress.gd")
const VERSION := 1
const Campaign = preload("res://icons_tcg/scripts/persistence/tcg_campaign_rewards.gd")

static func frozen_result(session_id: String, manager: TCGMatchManager, eligible: bool = true, campaign: Dictionary = {}, cards: Array = [], tutorial_id: String = "") -> Dictionary:
	var won := manager.match_state == TCGMatchManager.MatchState.VICTORY
	var reward := 0
	if won and eligible:
		# Independent reward RNG: retries never reroll and gameplay RNG is untouched.
		var rng := RandomNumberGenerator.new()
		rng.seed = ("quickplay-reward-v1:" + session_id).hash()
		var hp := maxi(manager.board_state.player_hp, 0)
		var percent := float(hp) / float(Constants.PLAYER_MAX_HP)
		if hp >= Constants.PLAYER_MAX_HP: reward = rng.randi_range(15, 25) + 25
		elif percent > 0.8: reward = rng.randi_range(25, 30)
		elif percent > 0.4: reward = rng.randi_range(20, 25)
		else: reward = rng.randi_range(15, 20)
	var terminal := {"version": VERSION, "result": "victory" if won else "defeat", "reward": reward,
		"eligible": eligible, "earnings_eligible": eligible, "currency_id": str(preload("res://shared/util/game_currency.gd").for_context(0).currency_id),
		"stats": JSON.parse_string(JSON.stringify(manager.get_match_stats()))}
	if not campaign.is_empty():
		terminal.campaign = campaign.duplicate(true)
		terminal.spins = Campaign.freeze(session_id, campaign, cards) if won and eligible else []
		if eligible:
			if won: terminal.reward = maxi(int(round(reward * float(campaign.multiplier))), 0)
			else:
				var rng := RandomNumberGenerator.new()
				rng.seed = ("campaign-loss-v1:" + session_id).hash()
				var scale: float = {"common": 0.5, "rare": 0.5}.get(str(campaign.tier), 1.0)
				terminal.reward = -mini(CurrencyMgr.get_currency(terminal.currency_id), maxi(int(round(rng.randi_range(6, 20) * float(campaign.multiplier) * scale)), 0))
	if not tutorial_id.is_empty():
		terminal.tutorial_id = tutorial_id
		terminal.reward = TutorialLevels.COMPLETION_DOUBLOONS if won and eligible else 0
	return terminal

static func valid_terminal(terminal: Dictionary) -> bool:
	if terminal.has("tournament_transition"):
		var postgame: Variant=terminal.get("postgame")
		if not postgame is Dictionary or not postgame.get("tournament",false) or not Tournament.valid_transition(terminal.tournament_transition) or terminal.tournament_transition.result!=terminal.get("result"):return false
	if terminal.has("earnings_eligible") and (not terminal.earnings_eligible is bool or (terminal.earnings_eligible and not terminal.get("eligible", false))): return false
	if terminal.get("version") != (2 if terminal.has("tournament_transition") else VERSION) or terminal.get("result") not in ["victory", "defeat"] or not terminal.get("stats") is Dictionary or not terminal.get("eligible") is bool: return false
	if not (terminal.get("reward") is int or terminal.get("reward") is float) or terminal.reward != floor(terminal.reward): return false
	if not terminal.get("currency_id") is String or terminal.currency_id.is_empty() or (not terminal.eligible and terminal.reward != 0): return false
	if terminal.has("postgame"):
		var info: Variant = terminal.postgame
		if not info is Dictionary or not info.get("champion") is bool or not info.get("tournament") is bool or not Campaign.valid_spins(terminal.get("spins"), 10): return false
		if info.champion and (not info.tournament or terminal.result != "victory" or not terminal.eligible): return false
		if not terminal.eligible and not terminal.spins.is_empty(): return false
		if terminal.has("campaign"):
			var data: Variant = terminal.campaign
			if not data is Dictionary: return false
			if info.tournament:
				if data.get("tier") not in ["tournament", "xl_tournament"] or int(data.get("season", -1)) not in StatsMgr.CAMPAIGN_SEASONS or int(data.get("faction", -1)) not in Constants.GuildFaction.values(): return false
			elif not Campaign.valid_campaign(data): return false
		if info.tournament and not info.champion and (terminal.reward != 0 or not terminal.spins.is_empty()): return false
		return terminal.reward >= -50 and terminal.reward <= (375 if info.champion else 125)
	if terminal.has("tutorial_id"):
		return terminal.tutorial_id is String and not TutorialLevels.get_level(terminal.tutorial_id).is_empty() and not terminal.has("campaign") and terminal.reward == (TutorialLevels.COMPLETION_DOUBLOONS if terminal.result == "victory" and terminal.eligible else 0)
	if terminal.has("campaign"):
		if not terminal.campaign is Dictionary or not Campaign.valid_campaign(terminal.campaign) or not Campaign.valid_spins(terminal.get("spins")): return false
		var expected: int = Campaign.TABLES.TIER_SPINS[Campaign.TIERS[str(terminal.campaign.tier).trim_prefix("xl_")]] if terminal.eligible and terminal.result == "victory" else 0
		if terminal.spins.size() != expected: return false
		return terminal.campaign is Dictionary and Campaign.valid_campaign(terminal.campaign) and Campaign.valid_spins(terminal.get("spins")) and terminal.reward >= -50 and terminal.reward <= 125 and ((terminal.result == "victory" and terminal.reward >= 0) or (terminal.result == "defeat" and terminal.reward <= 0 and terminal.spins.is_empty()))
	return terminal.reward >= 0 and terminal.reward <= 50 and (terminal.result == "victory" or terminal.reward == 0)

static func settle(profile_id: String, session_id: String, terminal: Dictionary, claimed: int = 0) -> Dictionary:
	if not ProfileMgr.has_profile() or str(ProfileMgr.get_profile_id()) != profile_id:
		return _failure(ERR_UNAUTHORIZED, "Switch back to the match's profile to finish settlement.")
	if session_id.is_empty() or not valid_terminal(terminal) or claimed < 0 or claimed > terminal.get("spins", []).size():
		return _failure(ERR_INVALID_DATA, "The pending result is unsupported; recovery is preserved.")
	var currency := str(preload("res://shared/util/game_currency.gd").for_context(0).currency_id)
	if currency != terminal.currency_id:
		return _failure(ERR_UNAVAILABLE, "The match's currency configuration has changed; recovery is preserved.")
	var identity := "tcg-match:v1:" + session_id
	var scope := ProfileMgr.get_profile_dir()
	var status: Dictionary = CurrencyMgr.profile_transaction_status(identity, profile_id, currency)
	if status.error != OK: return _failure(status.error, "The profile transaction could not recover; retry after repairing storage.")
	var loaded := ProfileJSON.read(scope.path_join(RECEIPTS_FILE), {"version": VERSION, "receipts": {}})
	if loaded.error != OK: return _failure(loaded.error, "Result receipts could not be read; files preserved.")
	if loaded.data.get("version") != VERSION or not loaded.data.get("receipts") is Dictionary:
		return _failure(ERR_FILE_CORRUPT, "Result receipts are unsupported; files preserved.")
	var fingerprint := JSON.stringify(JSON.parse_string(JSON.stringify(terminal))).sha256_text()
	var receipts: Dictionary = loaded.data.receipts
	if receipts.has(session_id):
		var receipt: Variant = receipts[session_id]
		if not receipt is Dictionary or receipt.get("fingerprint") != fingerprint or not status.applied:
			return _failure(ERR_FILE_CORRUPT, "The result and currency receipts disagree; files preserved.")
		if terminal.has("tournament_transition"):
			var progression:=Tournament.prepare_transaction(terminal,session_id,{},true)
			if progression.error!=OK:return _failure(progression.error,progression.message)
		var paid: Variant = receipt.get("reward")
		if not (paid is int or paid is float) or paid != floor(paid) or (terminal.reward >= 0 and paid != terminal.reward) or (terminal.reward < 0 and (paid < terminal.reward or paid > 0)):
			return _failure(ERR_FILE_CORRUPT, "The payout receipt is invalid; files preserved.")
		if (terminal.has("campaign") or terminal.has("postgame")) and claimed > int(receipt.get("claimed", 0)):
			var batch := Campaign.claim_batch(profile_id, session_id, terminal, claimed)
			if batch.error != OK: return _failure(batch.error, "Campaign rewards could not be saved; retry.")
		StatsMgr.accept_match_result_transaction()
		CurrencyMgr.publish_profile_transaction()
		if terminal.has("campaign") or terminal.has("postgame"): Campaign._refresh_participants()
		return {"error": OK, "reward": int(receipt.get("reward", terminal.reward)), "replayed": true}
	if status.applied:
		return _failure(ERR_FILE_CORRUPT, "The currency receipt has no matching result receipt; files preserved.")
	var prepared: Dictionary
	if terminal.eligible:
		prepared = StatsMgr.prepare_match_result_transaction(terminal.stats, terminal.result == "victory", profile_id, terminal.get("campaign", {}), str(terminal.get("tutorial_id", "")))
	else:
		var existing := ProfileJSON.read(scope.path_join(StatsMgr.STATS_FILE), StatsMgr.serialize())
		prepared = {"error": existing.error, "candidate": existing.data}
	if prepared.error != OK: return _failure(prepared.error, "Match statistics could not be prepared; no new payout was applied.")
	if terminal.get("postgame", {}).get("champion", false):
		prepared.candidate.tournaments_won = int(prepared.candidate.get("tournaments_won", 0)) + 1
	var effective_reward := int(terminal.reward)
	if effective_reward < 0: effective_reward = -mini(-effective_reward, CurrencyMgr.get_currency(currency))
	var candidate: Dictionary = loaded.data.duplicate(true)
	candidate.receipts[session_id] = {"fingerprint": fingerprint, "reward": effective_reward, "result": terminal.result, "claimed": claimed}
	var documents := {StatsMgr.STATS_FILE: prepared.candidate, RECEIPTS_FILE: candidate}
	var spin_delta := 0
	var batch: Dictionary = {}
	if terminal.has("campaign") or terminal.has("postgame"):
		batch = Campaign.prepare_batch(profile_id, session_id, terminal, 0, claimed, documents)
		if batch.error != OK: return _failure(batch.error, "Campaign rewards could not be prepared; retry.")
		spin_delta = int(batch.delta)
	if terminal.has("tournament_transition"):
		var progression:=Tournament.prepare_transaction(terminal,session_id,documents)
		if progression.error!=OK:return _failure(progression.error,progression.message)
	var result := CurrencyMgr.apply_profile_transaction(identity, effective_reward + spin_delta, documents,
		profile_id, false, true, "Tutorial completion" if terminal.has("tutorial_id") else ("Campaign match result" if terminal.has("campaign") else "Quickplay match reward"), "icons_and_minions", currency, maxi(0, effective_reward + spin_delta) if terminal.get("earnings_eligible", false) and currency == "doubloons" else 0)
	if result != OK:
		return _failure(result, "Match settlement is pending. Retry to finish the same transaction; do not start another match.")
	if terminal.has("campaign") or terminal.has("postgame"): Campaign.publish_batch(profile_id, batch)
	else:
		StatsMgr.accept_match_result_transaction()
		CurrencyMgr.publish_profile_transaction()
	return {"error": OK, "reward": effective_reward, "replayed": false}

static func _failure(code: int, message: String) -> Dictionary:
	return {"error": code, "message": message, "reward": 0}
