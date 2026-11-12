extends RefCounted
## Profile-bound settlement and presentation through the existing TCG reward screen and reels.
## Receipts, currency and achievement progress commit together; unplayed spins are forfeited.
const ProfileJSON = preload("res://shared/util/profile_json.gd")
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Collection = preload("res://mods/iconic_elements/scripts/collection_service.gd")
const DetailPanel = preload("res://mods/iconic_elements/scripts/detail_panel.gd")
const Loot = preload("res://mods/iconic_elements/scripts/loot_policy.gd")
const SemanticAV = preload("res://mods/iconic_elements/scripts/semantic_av.gd")
const RECEIPT_FILE := "iconic_elements_rewards.json"

var _season_session:RefCounted
var _season_collection:RefCounted
var _season_disk_sha:=""
var _season_owned_file:=""
var engine: RefCounted
var side: int = 0
var level: int = 0
var multiplayer_mode: bool = false
var opponent_ids: Array = []
var opponent_name := ""
var profile_id := ""
var profile_path := ""
var error := ""
var _settlement: Dictionary = {}
var _presented := false
var _closed := false
var _screen: PostGameController
var _collection: RefCounted
var _definitions: Dictionary = {}
var _presented_cards: Array[String] = []
var _pending_files: Dictionary = {}
var _pending_delta := 0
var _pending_dirty := false
var _committed_once := false
var _flush_failed := false
var _pair_reward_pending := 0
var _match_electrum_reward := 0
# Presentation-only frozen components. Receipts and payout remain owned by settle/flush.
var _entry_refund := 0
var _win_reward := 0
const CURRENCY_ID := Collection.CURRENCY_ID

func configure(p_engine: RefCounted, p_side: int = 0, p_level: int = 0, p_multiplayer: bool = false, p_opponent_ids: Array = [], p_opponent_name: String = "") -> void:
	engine = p_engine
	side = p_side if p_side in [0, 1] else -1
	level = clampi(p_level, 0, Loot.LEVEL_SPINS.size() - 1)
	multiplayer_mode = p_multiplayer
	opponent_ids = p_opponent_ids.duplicate()
	opponent_name = p_opponent_name
	var profile: Node = _root().get_node("ProfileMgr")
	# A reused terminal engine remains bound to the profile that began it.
	if not engine.has_meta("iconic_elements_reward_profile"):
		engine.set_meta("iconic_elements_reward_profile", str(profile.get_profile_id()))
		engine.set_meta("iconic_elements_reward_path", str(profile.get_profile_path(RECEIPT_FILE)))
	profile_id = str(engine.get_meta("iconic_elements_reward_profile"))
	profile_path = str(engine.get_meta("iconic_elements_reward_path"))

## Season admission/terminal payout remains authoritative; only reels use this shared flow.
func configure_season(p_engine:RefCounted,p_session:RefCounted,p_collection:RefCounted)->void:
	var policy=preload("res://mods/iconic_elements/scripts/seasons/s25_policy.gd")
	configure(p_engine,0,policy.LEGACY_LEVELS[int(p_engine.level_id)],false,p_engine._s25_setup.card_ids[1],str(p_engine.players[1].name))
	_season_session=p_session;_season_collection=p_collection;_collection=p_collection
	_season_owned_file=Collection.FILE_NAME
	_season_disk_sha=FileAccess.get_sha256(profile_path.get_base_dir().path_join(_season_owned_file))

func _root() -> Window:
	return (Engine.get_main_loop() as SceneTree).root

func profile_is_current() -> bool:
	var profile: Node = _root().get_node("ProfileMgr")
	return not _closed and not profile_id.is_empty() and profile.has_profile() and str(profile.get_profile_id()) == profile_id

func cancel() -> void:
	_closed = true

## One transaction at reel completion, or the explicit background/exit safety boundary.
func flush() -> bool:
	if not _pending_dirty: return true
	if not profile_is_current(): return false
	if _season_collection!=null and not _flush_failed and FileAccess.get_sha256(profile_path.get_base_dir().path_join(_season_owned_file))!=_season_disk_sha:
		error="The S25 collection changed before its reel rewards could save.";return false
	var token := str(engine.match_id)
	var record: Dictionary = _pending_files[RECEIPT_FILE].matches[token]
	var identity := "iconic_elements:reward:" + token
	if _committed_once: identity = "iconic_elements:reward-batch:%s:%d" % [token, int(record.get("consumed_spins", 0))]
	var status: int = CurrencyMgr.apply_currency_transaction(CURRENCY_ID, identity, _pending_delta, _pending_files, profile_id, false, "Campaign rewards")
	if status != OK:
		_flush_failed = true
		error = "Rewards could not be saved. Retry before leaving Elements."
		return false
	_pending_delta = 0
	_pending_dirty = false
	_committed_once = true
	_flush_failed = false
	AchievementMgr.accept_profile_transaction()
	if _season_collection!=null:
		if not _season_collection.load_profile():error=_season_collection.error;return false
		_season_disk_sha=FileAccess.get_sha256(profile_path.get_base_dir().path_join(_season_owned_file))
	return true

static func card_allowed(card: CardDefinition) -> bool:
	return card != null and str(card.id).begins_with("etg_v_") and card.has_meta("iconic_elements")

func _ensure_collection() -> bool:
	if _collection != null:
		return _collection.error.is_empty()
	var catalog := Catalog.new()
	catalog.cards = engine.cards.duplicate(true)
	_collection = Collection.new()
	_collection.configure(catalog)
	return _collection.error.is_empty()

func _definition(id: String) -> CardDefinition:
	if not _definitions.has(id) and _ensure_collection():
		_definitions[id] = _collection.card_definition(id)
	return _definitions.get(id) as CardDefinition

func reward_cards() -> Array[CardDefinition]:
	var out: Array[CardDefinition] = []
	for id: String in Loot.pool(engine.cards, opponent_ids, level in [4, 6] and _season_collection==null, level == 6 and _season_collection==null):
		var card := _definition(id)
		if card != null:
			out.append(card)
	return out

func roll_spin() -> Dictionary:
	# Finish the exact interrupted after-image before a later spin can extend the batch.
	if _flush_failed and not flush(): return {"faces": [], "card": null}
	if not profile_is_current() or not _ensure_collection() or _pending_files.is_empty() or _settlement.is_empty() or not bool(_settlement.get("fresh", false)):
		return {"faces": [], "card": null}
	var token := str(engine.get("match_id"))
	var receipt: Dictionary = _pending_files[RECEIPT_FILE]
	if not receipt.get("matches") is Dictionary or not receipt.matches.get(token) is Dictionary:
		return {"faces": [], "card": null}
	var record: Dictionary = receipt.matches[token]
	var spin_index := int(record.get("consumed_spins", 0))
	if spin_index >= int(record.get("spins", 0)):
		return {"faces": [], "card": null}
	var rng := RandomNumberGenerator.new()
	rng.seed = ("elements-reels-v1:%s:%d" % [token, spin_index]).hash()
	var rolled := Loot.roll(engine.cards, opponent_ids, func(count: int) -> int: return rng.randi_range(0, count - 1), level in [4, 6] and _season_collection==null, level == 6 and _season_collection==null)
	if rolled.faces.is_empty():
		return {"faces": [], "card": null}
	var prize_id := str(rolled.card_id)
	var owned_file:String=_season_owned_file if _season_collection!=null else Collection.FILE_NAME
	var candidate: Dictionary = _pending_files[owned_file].duplicate(true)
	if not prize_id.is_empty(): candidate.owned[prize_id] = int(candidate.owned.get(prize_id, 0)) + 1
	record.consumed_spins = spin_index + 1
	if not record.has("spin_results"):
		record.spin_results = []
	record.spin_results.append(rolled.duplicate(true))

	_pending_files[owned_file] = candidate
	_pending_delta += int(rolled.electrum)
	_pending_dirty = true
	return _present_roll(rolled)

func _present_roll(rolled: Dictionary) -> Dictionary:
	var prize_id := str(rolled.card_id)
	if not prize_id.is_empty():
		_presented_cards.append(prize_id)
	var faces: Array = []
	for id: String in rolled.faces:
		faces.append(_definition(id))
	var pair_reward := int(rolled.electrum)
	_pair_reward_pending = pair_reward
	return {"faces": faces, "card": _definition(prize_id) if not prize_id.is_empty() else null}

func _on_reel_settled(index: int) -> void:
	if index == 1 and _pair_reward_pending > 0:
		_match_electrum_reward += _pair_reward_pending
		_pair_reward_pending = 0
		_refresh_reward_breakdown()
		if is_instance_valid(_screen) and is_instance_valid(_screen._slot_machine):
			_screen._slot_machine.refresh_status()
		# Original reel child 2848 enters frame 2 for a first-two match.
		if SemanticAV.private_enabled():
			SemanticAV.play_child_frame("2848", 2, get_instance_id())
		else:
			AudioMgr.play_sfx(&"attack_magic", 0.05)

func _refresh_reward_breakdown() -> void:
	if not is_instance_valid(_screen) or not bool(_settlement.get("fresh", false)): return
	_screen.set_match_currency_credit(_match_electrum_reward)
	var win_label := "Win (full HP ×2)" if bool(_settlement.get("full_health_bonus", false)) else "Win"
	var reels := maxi(0, _match_electrum_reward-int(_settlement.doubloons))
	_screen.set_rewards_note("%s: %d Electrum · Entry refund: %d\nReel bonuses: %d · Total credit: %d" % [win_label, _win_reward, _entry_refund, reels, _match_electrum_reward])

func _electrum_status() -> String:
	return "ELECTRUM: %d" % _match_electrum_reward

func _award_card(card: CardDefinition) -> bool:
	# The staged collection, pair payment and spin receipt share the final batch.
	if not profile_is_current() or not card_allowed(card) or str(card.id) not in _presented_cards:
		return false
	_presented_cards.erase(str(card.id))
	# The original triple branch enters child frame 4; it is not the pair tail.
	if SemanticAV.private_enabled():
		SemanticAV.play_child_frame("2848", 4, get_instance_id())
	return true

func _card_texture(card: CardDefinition) -> Texture2D:
	return Adapter.card_art(card.get_meta("iconic_elements", {}))

func _card_color(card: CardDefinition) -> Color:
	return Adapter.element_text_color(int(card.get_meta("iconic_elements", {}).get("element", 0)))

func _card_preview(holder: Control, card: CardDefinition) -> void:
	var detail := DetailPanel.new()
	detail.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.add_child(detail)
	detail.update_presentation(Adapter.presentation(card.get_meta("iconic_elements", {})))

func settle() -> Dictionary:
	if not _settlement.is_empty():
		return _settlement.duplicate(true)
	if _season_session!=null:return _settle_season_reels()
	if engine == null or engine.winner < 0 or engine.players.size() != 2:
		return {}
	_settlement = {"doubloons": 0, "spins": 0, "tier": 0, "fresh": false, "note": "", "winner": int(engine.winner)}
	if side not in [0, 1]:
		_settlement.note = "Spectators do not receive match rewards."
		return _settlement.duplicate(true)
	if bool(engine.get_meta("iconic_elements_sandbox_used", false)):
		_settlement.note = "Sandbox matches award no Electrum, score, quest progress or Spoils of War."
		return _settlement.duplicate(true)
	if bool(engine.get_meta("iconic_elements_practice", false)):
		_settlement.note = "Quickplay practice awards no Electrum, score, quest progress or Spoils of War."
		return _settlement.duplicate(true)
	if multiplayer_mode:
		_settlement.note = "LAN matches award no Electrum, score or Spoils of War."
		return _settlement.duplicate(true)
	if not profile_is_current():
		_settlement.note = "Rewards belong to the profile that started this match."
		return _settlement.duplicate(true)
	var token := str(engine.get("match_id"))
	if token.is_empty():
		error = "The match has no reward receipt identity."
		_settlement.note = error
		return _settlement.duplicate(true)
	var receipt := {"version": 1, "matches": {}}
	var pending := FileAccess.file_exists(profile_path.get_base_dir().path_join(ProfileJSON.JOURNAL))
	var recovered := ProfileJSON.recover(profile_path.get_base_dir())
	if recovered != OK:
		error = "Pending rewards could not be recovered (%s)." % error_string(recovered)
		_settlement.note = error
		return _settlement.duplicate(true)
	if pending:
		_root().get_node("CurrencyMgr").reload_from_disk()
		_root().get_node("AchievementMgr").accept_profile_transaction()
	if FileAccess.file_exists(profile_path):
		var parser := JSON.new()
		var parsed := parser.parse(FileAccess.get_file_as_string(profile_path))
		var loaded: Variant = parser.data
		if parsed != OK or not loaded is Dictionary or loaded.get("version") != 1 or not loaded.get("matches") is Dictionary:
			error = "Reward receipts could not be read; no new rewards were issued."
			_settlement.note = error
			return _settlement.duplicate(true)
		receipt = loaded
	if receipt.matches.has(token):
		if receipt.matches[token] is Dictionary:
			_settlement.winner = int(receipt.matches[token].get("winner", engine.winner))
		_settlement.note = "This match's rewards have already been settled."
		return _settlement.duplicate(true)
	if not _ensure_collection():
		error = str(_collection.error)
		_settlement.note = error
		return _settlement.duplicate(true)
	var won: bool = engine.winner == side
	var full_health: bool = won and int(engine.players[side].hp) >= int(engine.players[side].get("max_hp", 100))
	var amount := _base_reward() + int(engine.get_meta("iconic_elements_entry_cost", 0)) if won else 0
	_entry_refund = int(engine.get_meta("iconic_elements_entry_cost", 0)) if won else 0
	_win_reward = amount - _entry_refund
	var cards := reward_cards()
	var spins: int = Loot.LEVEL_SPINS[level] if won and not cards.is_empty() else 0
	receipt.matches[token] = {"doubloons": amount, "spins": spins, "level": level,
		"winner": int(engine.winner), "full_health_bonus": full_health,
		"settled_at": Time.get_unix_time_from_system()}
	var player: Dictionary = engine.players[side]
	var opponent_side := 1 - side
	var opponent: Dictionary = engine.players[opponent_side]
	var elapsed_seconds := 0
	if int(engine.get("started_at_ticks_msec")) > 0:
		elapsed_seconds = maxi(0, roundi(float(Time.get_ticks_msec() - int(engine.get("started_at_ticks_msec"))) / 1000.0))
	var progress: Dictionary = _collection.prepare_match_progress(won, level, int(player.hp), int(player.get("max_hp", 100)), {
		"match_id": token,
		"settled_at": int(receipt.matches[token].settled_at),
		"opponent": str(opponent.get("name", opponent_name)),
		"opponent_deck": str(opponent.get("deck_name", opponent_name)),
		"opponent_portrait_id": str(opponent.get("portrait_card_id", "")),
		"match_duration_seconds": elapsed_seconds,
		"turns": int(engine.get("turn_number")),
		"opponent_hp": int(opponent.get("hp", 0)),
		"opponent_max_hp": int(opponent.get("max_hp", 100)),
		"player_deck_remaining": int(player.get("deck_count", player.get("deck", []).size())),
		"opponent_deck_remaining": int(opponent.get("deck_count", opponent.get("deck", []).size())),
	})
	if progress.error != OK:
		_settlement.note = "Progression could not be saved; no new rewards were issued."
		return _settlement.duplicate(true)
	var files := {RECEIPT_FILE: receipt, Collection.FILE_NAME: progress.data}
	if won:
		var achievements: Node = _root().get_node("AchievementMgr")
		var prepared: Dictionary = achievements.prepare_mod_event("iconic_elements", "campaign_win", profile_id)
		if prepared.error != OK:
			error = "Achievement progress could not be read; saved files were preserved."
			_settlement.note = error
			return _settlement.duplicate(true)
		files[achievements.ACHIEVEMENTS_FILE] = prepared.data
	_pending_files = files
	_pending_delta = amount
	_pending_dirty = true
	_settlement.merge({"doubloons": amount, "spins": spins, "fresh": true,
		"full_health_bonus": full_health}, true)
	return _settlement.duplicate(true)

func _settle_season_reels()->Dictionary:
	_settlement={"doubloons":0,"spins":0,"tier":0,"fresh":false,"note":"","winner":int(engine.winner)}
	if not profile_is_current() or not _season_session.current() or not _season_collection.load_profile():
		_settlement.note="These rewards belong to the profile that started the match.";return _settlement.duplicate(true)
	if _season_session.document.get("status")!="settled" or _season_session.document.get("match_id")!=engine.match_id:
		_settlement.note="The authoritative season result must settle before reels.";return _settlement.duplicate(true)
	var loaded:Dictionary=ProfileJSON.read(profile_path,{"version":1,"matches":{}})
	if loaded.error!=OK or loaded.data.get("version")!=1 or not loaded.data.get("matches") is Dictionary:
		_settlement.note="Reward receipts could not be read; saved files were preserved.";return _settlement.duplicate(true)
	var receipt:Dictionary=loaded.data;var token:String=str(engine.match_id)
	if receipt.matches.has(token):_settlement.note="This match's rewards have already been settled.";return _settlement.duplicate(true)
	var reward:Dictionary=_season_session.document.reward
	var won:bool=bool(reward.won)
	var spins:int=Loot.LEVEL_SPINS[level] if won and not reward_cards().is_empty() else 0
	receipt.matches[token]={"doubloons":int(reward.electrum),"spins":spins,"level":level,"winner":int(engine.winner),"full_health_bonus":bool(reward.mastery),"settled_at":Time.get_unix_time_from_system(),"season":"s25","consumed_spins":0}
	var shared=Collection.new();shared.configure(engine_catalog())
	_pending_files={RECEIPT_FILE:receipt,_season_owned_file:shared.state()}
	_pending_delta=0;_pending_dirty=true
	_win_reward=int(reward.electrum);_entry_refund=0
	_settlement.merge({"doubloons":int(reward.electrum),"spins":spins,"fresh":true,"full_health_bonus":bool(reward.mastery)},true)
	return _settlement.duplicate(true)

func _base_reward() -> int:
	var player: Dictionary = engine.players[side]
	return Loot.currency(level, int(player.hp), int(player.get("max_hp", 100)))

func present(parent: Node) -> PostGameController:
	if is_instance_valid(_screen):
		return _screen
	var settled := settle()
	if settled.is_empty():
		return null
	var can_spin: bool = int(settled.spins) > 0 and not _presented
	_match_electrum_reward = int(settled.doubloons)
	_presented = true
	_screen = PostGameController.new()
	_screen.name = "IconicElementsResults"
	_screen.viewer_mode = multiplayer_mode or side < 0
	_screen.configure_reward_source({"award_card": _award_card, "preview": _card_preview, "finish": flush, "continue_sound": _continue_sound,
		"guard": profile_is_current, "filter": card_allowed, "spin": roll_spin,
		"timing": {"manual": [25, 38, 64, 79], "all": [19, 26, 46, 57]},
		"audio_cue": func(cue: String) -> void: SemanticAV.play_reel_cue(cue, get_instance_id()),
		"currency": CurrencyMgr.get_currency_definition(CURRENCY_ID),
		"spins": int(settled.spins), "texture": _card_texture, "color": _card_color,
		"status": _electrum_status, "side_spin_counter": true, "floating_status": true,
		"reel_settled": _on_reel_settled})
	parent.add_child(_screen)
	_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var won: bool = side >= 0 and int(settled.get("winner", engine.winner)) == side
	_screen.show_results("victory" if won else "defeat", Constants.GuildFaction.MAGES_GUILD, Constants.GuildFaction.MAGES_GUILD,
		int(engine.turn_number), null, {}, int(settled.doubloons), can_spin, int(settled.tier), reward_cards() if can_spin else [])
	_build_review(_screen)
	_screen.set_subtitle_rich("")
	var note: String = str(settled.note)
	_screen.set_note("")
	_screen._title_band.visible = _screen.title_label.visible
	_refresh_reward_breakdown()
	if side < 0:
		_screen.title_label.text = "MATCH COMPLETE"
	if not won and side >= 0:
		_screen.set_spoils_note("")
	elif not can_spin and not note.is_empty():
		_screen.set_spoils_note(note if not bool(settled.fresh) else "No spoils — win a challenge to earn spins.")
	if SemanticAV.private_enabled():
		AudioMgr.require_original_sfx(_screen)
		if side >= 0:
			SemanticAV.play_timeline("root", "win" if won else "lose", _screen.get_instance_id())
			_screen.tree_exiting.connect(func() -> void:
				SemanticAV.cancel_owner(_screen.get_instance_id())
				SemanticAV.cancel_owner(get_instance_id()))
	else:
		AudioMgr.play_sfx(&"victory" if won or side < 0 else &"defeat")
	return _screen

func _build_review(screen: PostGameController) -> void:
	# The alternate engine has no TCG pip/combat counters. Show only measured final state.
	var a: Dictionary = engine.players[maxi(side, 0)]
	var b: Dictionary = engine.players[1 - maxi(side, 0)]
	screen.set_summary_rows([
		{"label": "Turns", "player": str(engine.turn_number), "opponent": "—"},
		{"label": "Final HP", "player": str(int(a.hp)), "opponent": str(int(b.hp))},
		{"label": "Cards Remaining", "player": str(a.get("deck_count", a.deck.size())), "opponent": str(b.get("deck_count", b.deck.size()))},
		{"label": "Creatures on field", "player": str(a.creatures.size()), "opponent": str(b.creatures.size())},
		{"label": "Pillars on field", "player": str(a.pillars.size()), "opponent": str(b.pillars.size())}])

func engine_catalog()->RefCounted:
	var source=preload("res://mods/iconic_elements/scripts/catalog.gd").new()
	source.rebuild(CardDatabase.get_all_cards());source.enable_season_inventory()
	return source

func _continue_sound()->void:
	if SemanticAV.private_enabled():SemanticAV.play_menu_click()
	else:AudioMgr.play_sfx(&"ui_confirm")
