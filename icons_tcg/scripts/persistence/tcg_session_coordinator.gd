extends RefCounted
## Profile-bound live Quickplay checkpoint adapter. The codec owns safe boundaries;
## the shared store owns durability. Neither spectator snapshots nor replay logs are saves.
signal checkpoint_write_failed(message: String)

const Journal = preload("res://icons_tcg/scripts/persistence/tcg_command_journal.gd")
const JOURNAL_SEGMENT_LIMIT := 32
## Retained diagnostic/legacy mode. Production captures once per human turn.
static var legacy_journal_diagnostics := false
var use_command_journal := legacy_journal_diagnostics
var _autosaved_turn := -1
var _journal: RefCounted = Journal.new()
var _journal_active := false
var _journal_command: Dictionary = {}
var _journal_payload: Dictionary = {}
var _journal_json := ""
var _journal_sequence := 0
var journal_fallback_reason := ""
var last_journal_capture_usec := 0
var last_journal_prepare_usec := 0
var last_journal_prepare_timings_us: Dictionary = {}
var last_journal_completed_timings_us: Dictionary = {}
var last_checkpoint_capture_usec := 0
var last_checkpoint_timings_us: Dictionary = {}
var last_autosave_timings_us: Dictionary = {}
var _last_match_usec := 0
var _autosave_started_usec := 0
var _autosave_expected_revision := 0
## Scalar totals are bounded telemetry; differences delimit an action without retaining saves.
var autosave_totals: Dictionary = {"requests": 0, "pending_coalesced": 0, "busy_coalesced": 0, "stale_callbacks": 0, "capture_attempts": 0, "unsupported_captures": 0, "submitted": 0, "completed": 0, "noops": 0, "errors": 0, "capture_usec": 0, "match_usec": 0, "submit_usec": 0, "finish_usec": 0, "main_blocked_usec": 0, "durable_observed_usec": 0, "worker_total_usec": 0, "scheduling_usec": 0, "scheduling_frames": 0}

const Tournament = preload("res://icons_tcg/scripts/persistence/tcg_tournament_progress.gd")
const Campaign = preload("res://icons_tcg/scripts/persistence/tcg_campaign_rewards.gd")
const Writer = preload("res://shared/persistence/async_session_writer.gd")
var _writer: RefCounted
var _tree: SceneTree
var _queued_again := false
var _closed := false
var spin_index := 0
var _batch_rewards := false

const Store = preload("res://shared/persistence/active_session_store.gd")
const Settlement = preload("res://icons_tcg/scripts/persistence/tcg_match_settlement.gd")
const Codec = preload("res://icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gd")
var profile_id := ""
var store: RefCounted
var revision := 0
var session_id := ""
var context: Dictionary = {}
var last_error := ""
var write_error := ""
var _write_failure_reported := false
var has_checkpoint := false
var retired := false
var _pending := false
var _request_generation := 0
var _request_frame := 0
var _request_started_usec := 0
var _dispatched_generation := -1
var _battle: WeakRef

func attach(battle: Node, launch_context: Dictionary, loaded: Dictionary = {}) -> void:
	profile_id = str(ProfileMgr.get_profile_id())
	store = Store.new(profile_id, ProfileMgr.get_profile_dir(), "icons_tcg")
	_writer = Writer.new(profile_id, ProfileMgr.get_profile_dir(), "icons_tcg")
	_tree = battle.get_tree()
	_tree.process_frame.connect(_poll_write)
	battle.tree_exiting.connect(close)
	_battle = weakref(battle)
	context = launch_context.duplicate(true)
	battle.match_manager.recovery_command_started.connect(_on_command_started)
	battle.match_manager.recovery_command_completed.connect(_on_command_completed)
	battle.match_manager.recovery_command_rejected.connect(_on_command_rejected)
	if use_command_journal and not loaded.is_empty() and loaded.session.payload.get("recovery_kind") == "command_journal":
		var resumed: Dictionary = _journal.resume(loaded.session.payload.journal)
		_journal_active = bool(resumed.get("ok", false))
		if _journal_active:
			var exported: Dictionary = _journal.export_serialized_journal()
			_journal_active = bool(exported.get("ok", false))
			if _journal_active:
				_journal_payload = exported.payload
				_journal_json = exported.payload_json
				_journal_sequence = _journal_payload.entries.size()
	if loaded.is_empty():
		var current: Dictionary = store.load_session()
		revision = int(current.get("revision", 0))
		session_id = "%s-%s" % [Time.get_ticks_usec(), Crypto.new().generate_random_bytes(12).hex_encode()]
		if context.get("mode")=="tournament":session_id=str(context.tournament.session)
	else:
		revision = int(loaded.revision)
		session_id = str(loaded.session.session_id)
		has_checkpoint = true

func request_checkpoint() -> void:
	if not use_command_journal and not _automatic_boundary(): return
	autosave_totals.requests += 1
	if _pending: autosave_totals.pending_coalesced += 1
	if _closed or _pending or retired:
		return
	_pending = true
	_request_generation += 1
	# Give deferred board/presentation refreshes from this action one frame to join
	# this request before its fresh snapshot. Explicit barriers remain immediate.
	_request_frame = Engine.get_process_frames()
	_request_started_usec = Time.get_ticks_usec()

func _automatic_boundary() -> bool:
	var battle: Node = _battle.get_ref() if _battle != null else null
	if not is_instance_valid(battle) or battle.match_manager == null: return false
	var manager: TCGMatchManager = battle.match_manager
	return manager.current_turn != _autosaved_turn and manager.is_player_turn and manager._waiting_for_player_combat and manager.match_state == TCGMatchManager.MatchState.IN_PROGRESS and manager.current_phase == Constants.TurnPhase.PLAY and manager._recovery_pending_command.is_empty()

func _flush_deferred(generation: int) -> void:
	# A stale callback must not clear a newer request queued after a durable barrier.
	if generation != _request_generation:
		autosave_totals.stale_callbacks += 1
		return
	_pending = false
	if _closed: return
	if not use_command_journal and not _automatic_boundary(): return
	if _writer.has_work():
		autosave_totals.busy_coalesced += 1
		_queued_again = true
		return
	if not write_error.is_empty() or retired or context.has("terminal") or str(ProfileMgr.get_profile_id()) != profile_id: return
	var battle: Node = _battle.get_ref()
	if not is_instance_valid(battle) or battle._sandbox_engaged: return
	var autosave_started := Time.get_ticks_usec()
	var scheduling_usec := autosave_started - _request_started_usec
	var scheduling_frames := Engine.get_process_frames() - _request_frame
	autosave_totals.scheduling_usec += scheduling_usec
	autosave_totals.scheduling_frames += scheduling_frames
	autosave_totals.capture_attempts += 1
	var snapshot: Dictionary = _capture_payload(battle.match_manager)
	autosave_totals.capture_usec += last_checkpoint_capture_usec
	autosave_totals.match_usec += _last_match_usec
	if not snapshot.get("ok", false):
		autosave_totals.unsupported_captures += 1
		autosave_totals.main_blocked_usec += Time.get_ticks_usec() - autosave_started
		if snapshot.has("storage_error"):
			autosave_totals.errors+=1
			_accept_write({"error":int(snapshot.storage_error),"message":str(snapshot.error)})
		return
	var submit_started := Time.get_ticks_usec()
	var error: int = _writer.submit_json_receipt(session_id, snapshot.payload_json, context, revision) if snapshot.has("payload_json") else _writer.submit_receipt(session_id, snapshot.state, context, revision)
	last_autosave_timings_us = {"scheduling": scheduling_usec, "scheduling_frames": scheduling_frames, "capture": last_checkpoint_capture_usec, "match": _last_match_usec, "submit": Time.get_ticks_usec() - submit_started, "main_blocked": Time.get_ticks_usec() - autosave_started}
	autosave_totals.submit_usec += last_autosave_timings_us.submit
	autosave_totals.main_blocked_usec += last_autosave_timings_us.main_blocked
	if error == OK:
		autosave_totals.submitted += 1
		if not use_command_journal: _autosaved_turn = battle.match_manager.current_turn
		_autosave_started_usec = autosave_started
		_autosave_expected_revision = revision
	else:
		autosave_totals.errors += 1
	if error != OK: _accept_write({"error": error, "message": "Automatic checkpoint could not start."})

func _accept_write(result: Dictionary) -> bool:
	if int(result.error) != OK:
		last_error = str(result.get("message", "Could not save match."))
		write_error = last_error
		_autosaved_turn = -1
		if not _closed and not _write_failure_reported and str(ProfileMgr.get_profile_id()) == profile_id:
			_write_failure_reported = true
			checkpoint_write_failed.emit(write_error)
		return false
	revision = int(result.revision)
	has_checkpoint = true
	last_error = ""
	write_error = ""
	_write_failure_reported = false
	return true

func _poll_write() -> void:
	if _closed: return
	if _pending and _dispatched_generation != _request_generation and Engine.get_process_frames() > _request_frame:
		_dispatched_generation = _request_generation
		_flush_deferred.call_deferred(_request_generation)
	if _writer.has_work() and _writer.is_ready():
		var ok := _accept_write(_finish_autosave())
		if ok and _queued_again:
			_queued_again = false
			request_checkpoint()

func _finish_autosave() -> Dictionary:
	var finish_started := Time.get_ticks_usec()
	var result: Dictionary = _writer.finish()
	var finish_usec := Time.get_ticks_usec() - finish_started
	autosave_totals.finish_usec += finish_usec
	autosave_totals.main_blocked_usec += finish_usec
	if _autosave_started_usec != 0:
		# Observed completion includes frame polling delay; it is not worker CPU time.
		last_autosave_timings_us.durable_observed = Time.get_ticks_usec() - _autosave_started_usec
		last_autosave_timings_us.store = result.get("_timing_us", {})
		last_autosave_timings_us.saved = int(result.error) == OK
		autosave_totals.completed += 1
		autosave_totals.durable_observed_usec += last_autosave_timings_us.durable_observed
		autosave_totals.worker_total_usec += int(result.get("_timing_us", {}).get("total", 0))
		if int(result.error) != OK: autosave_totals.errors += 1
		elif int(result.revision) == _autosave_expected_revision: autosave_totals.noops += 1
		_autosave_started_usec = 0
	return result

func _drain() -> bool:
	_queued_again = false
	return _accept_write(_finish_autosave()) if _writer != null and _writer.has_work() else true

func close() -> void:
	_closed = true
	_journal.close()
	_pending = false
	_queued_again = false
	_drain()
	if is_instance_valid(_tree) and _tree.process_frame.is_connected(_poll_write): _tree.process_frame.disconnect(_poll_write)

func _acknowledge_queued_requests() -> void:
	_request_generation += 1
	_pending = false
	_queued_again = false

func checkpoint() -> bool:
	var started := Time.get_ticks_usec()
	last_checkpoint_timings_us = {}
	var saved := _checkpoint_fresh()
	if saved and not use_command_journal:
		var battle:Node=_battle.get_ref() if _battle!=null else null
		if is_instance_valid(battle):_autosaved_turn=battle.match_manager.current_turn
	last_checkpoint_timings_us.total = Time.get_ticks_usec() - started
	last_checkpoint_timings_us.saved = saved
	return saved

func _checkpoint_fresh() -> bool:
	var drain_started := Time.get_ticks_usec()
	var drained := _drain()
	last_checkpoint_timings_us.drain = Time.get_ticks_usec() - drain_started
	if not drained: return false
	if context.has("terminal"):
		return true
	if retired or str(ProfileMgr.get_profile_id()) != profile_id:
		last_error = "The match belongs to a different profile."
		return false
	var battle: Node = _battle.get_ref()
	if not is_instance_valid(battle) or battle._sandbox_engaged:
		last_error = "Recovery is unavailable for sandbox matches."
		return false
	var snapshot: Dictionary = _capture_payload(battle.match_manager)
	last_checkpoint_timings_us.capture = last_checkpoint_capture_usec
	last_checkpoint_timings_us.match = _last_match_usec
	if not bool(snapshot.get("ok", false)):
		last_error = str(snapshot.get("error", "A checkpoint is available only between actions on your play turn."))
		return false
	var commit_started := Time.get_ticks_usec()
	var result: Dictionary = store.commit_json_receipt(session_id, snapshot.payload_json, context, revision) if snapshot.has("payload_json") else store.commit_receipt(session_id, snapshot.state, context, revision)
	last_checkpoint_timings_us.commit = Time.get_ticks_usec() - commit_started
	last_checkpoint_timings_us.store = result.get("_timing_us", {})
	var accepted := _accept_write(result)
	if accepted: _acknowledge_queued_requests()
	return accepted

## Freeze an authoritative terminal payload before any profile participant changes.
func prepare_terminal(manager: TCGMatchManager, eligible: bool) -> bool:
	if not _drain(): return false
	if str(ProfileMgr.get_profile_id()) != profile_id:
		last_error = "Switch back to the match's profile to settle its result."
		return false
	if context.has("terminal"):
		return Settlement.valid_terminal(context.terminal)
	var encoded: Dictionary = _capture_payload(manager, true)
	if not encoded.get("ok", false):
		last_error = str(encoded.get("error", "Could not capture the finished match."))
		return false
	var candidate := context.duplicate(true)
	var tournament: bool=context.get("mode")=="tournament"
	candidate.terminal = Settlement.frozen_result(session_id, manager, eligible and not (context.get("mode") == "tutorial" and context.get("forfeit", false)), {} if tournament else context.get("campaign", {}), _battle.get_ref()._collect_opponent_cards() if context.has("campaign") and not tournament else [], str(context.get("tutorial_id", "")))
	if tournament:
		var frozen:=Tournament.freeze(context,session_id,manager,candidate.terminal,_battle.get_ref()._collect_opponent_cards(),eligible)
		if frozen.error!=OK:
			last_error=str(frozen.message)
			return false
		candidate.terminal=frozen.terminal
	if bool(context.get("forfeit", false)) and not tournament:
		candidate.terminal.stats = {}
	var result: Dictionary = store.commit_receipt(session_id, encoded.state, candidate, revision)
	if result.error != OK:
		last_error = str(result.get("message", "Could not preserve the pending result."))
		return false
	context = candidate
	revision = int(result.revision)
	has_checkpoint = true
	last_error = ""
	return true

## Results preview keeps the durable terminal checkpoint, with profile changes held until reels end.
func stage_terminal() -> Dictionary:
	if not context.get("terminal") is Dictionary: return {"error": ERR_INVALID_DATA}
	if not _batch_rewards:
		var status: Dictionary = CurrencyMgr.profile_transaction_status("tcg-match:v1:" + session_id, profile_id, str(context.terminal.currency_id))
		if status.error != OK: return status
		if status.applied and context.terminal.has("campaign"):
			var progress := Campaign.progress(profile_id, session_id, context.terminal)
			if progress.error != OK: return progress
			spin_index = int(progress.claimed)
		_batch_rewards = true
	return {"error": OK, "reward": int(context.terminal.reward)}

func flush_rewards() -> bool:
	if not _batch_rewards: return true
	var result := Settlement.settle(profile_id, session_id, context.terminal, spin_index)
	if result.error != OK:
		last_error = str(result.get("message", "Rewards could not be saved; retry."))
		return false
	return true

func settle_terminal() -> Dictionary:
	if not context.get("terminal") is Dictionary:
		return {"error": ERR_INVALID_DATA, "message": "No durable terminal result is available."}
	var result: Dictionary = Settlement.settle(profile_id, session_id, context.terminal)
	if result.error != OK:
		last_error = str(result.get("message", "Settlement is pending."))
		return result
	if context.terminal.has("campaign"):
		var progress: Dictionary = Campaign.progress(profile_id, session_id, context.terminal)
		if progress.error != OK: return {"error": progress.error, "message": "Campaign rewards could not recover; retry."}
		spin_index = int(progress.claimed)
		if spin_index < context.terminal.spins.size(): return result
	# A crash here reloads the terminal session and reuses its committed receipt.
	if not retire():
		return {"error": ERR_CANT_CREATE, "message": "Payout is committed. Retry to finish closing recovery. " + last_error}
	return result

func retire() -> bool:
	if not _drain(): return false
	if retired:
		return true
	if str(ProfileMgr.get_profile_id()) != profile_id:
		last_error = "Switch back to the match's profile before settling this result."
		return false
	# A new run without a committed checkpoint has no old state that can replay rewards.
	if not has_checkpoint:
		retired = true
		return true
	var result: Dictionary = store.retire(session_id, revision)
	if int(result.error) != OK:
		last_error = str(result.get("message", "Could not retire match recovery."))
		return false
	revision = int(result.revision)
	retired = true
	return true

static func read_current() -> Dictionary:
	if not ProfileMgr.has_profile():
		return {"error": OK, "found": false}
	return Store.new(str(ProfileMgr.get_profile_id()), ProfileMgr.get_profile_dir(), "icons_tcg").load_session()

static func deck_data(deck: DeckDefinition) -> Dictionary:
	return {"name": deck.deck_name, "difficulty": deck.campaign_difficulty, "portrait": str(deck.profile_card_id), "cards": Array(deck.card_ids)}

static func deck_from(data: Dictionary) -> DeckDefinition:
	var deck := DeckDefinition.new()
	deck.deck_name = str(data.get("name", "Recovered deck"))
	deck.profile_card_id = StringName(str(data.get("portrait", "")))
	deck.campaign_difficulty = clampi(int(data.get("difficulty", 0)), 0, 4)
	for id: Variant in data.get("cards", []):
		deck.card_ids.append(StringName(str(id)))
	return deck


static func valid_launch_context(data: Dictionary) -> bool:
	if data.has("terminal") and (not data.terminal is Dictionary or not Settlement.valid_terminal(data.terminal)):return false
	if data.get("mode") not in ["quickplay", "campaign", "tutorial", "tournament"]:
		return false
	if data.mode == "tournament" and not Tournament.valid_launch(data):return false
	if data.mode == "tutorial" and (not data.get("tutorial_id") is String or TutorialLevels.get_level(data.tutorial_id).is_empty() or data.has("campaign")): return false
	if data.mode == "campaign" and (not data.get("campaign") is Dictionary or not Campaign.valid_campaign(data.campaign)): return false
	for key: String in ["player_deck", "opponent_deck"]:
		var deck: Variant = data.get(key)
		if not deck is Dictionary or not deck.get("cards") is Array or deck.cards.is_empty() or deck.cards.size() > 4096:
			return false
		if not deck.get("name") is String or not deck.get("portrait") is String:
			return false
		for id: Variant in deck.cards:
			if not (id is String or id is StringName) or CardDatabase.get_card(StringName(id)) == null:
				return false
	for key: String in ["player_guild", "opponent_guild"]:
		if not (data.get(key) is int or data.get(key) is float) or int(data[key]) not in Constants.GuildFaction.values() or data[key] != int(data[key]):
			return false
	if not data.get("season_filter") is Array:
		return false
	for season: Variant in data.season_filter:
		if not (season is int or season is float) or int(season) not in Constants.Season.values() or season != int(season):
			return false
	return true

func claim_spin() -> Dictionary:
	if _batch_rewards:
		if str(ProfileMgr.get_profile_id()) != profile_id or remaining_spins() <= 0: return {}
		var spin: Dictionary = context.terminal.spins[spin_index]
		spin_index += 1
		return Campaign.view(spin)
	var result: Dictionary = Campaign.claim(profile_id, session_id, context.terminal, spin_index)
	if result.error != OK:
		last_error = "Campaign reward could not be saved. Retry the same spin."
		return {}
	spin_index = int(result.claimed)
	return result.spin

func remaining_spins() -> int:
	return maxi(context.get("terminal", {}).get("spins", []).size() - spin_index, 0)

func finish_rewards() -> bool:
	if remaining_spins() > 0:
		last_error = "Finish the remaining Campaign spins before returning."
		return false
	if not flush_rewards(): return false
	return retire()

## Engine commands are observed only after admission and after their full synchronous
## cascade / opponent turn. Board refreshes never invent command history.
func _on_command_started(command: Dictionary) -> void:
	if not use_command_journal: return
	var started_usec := Time.get_ticks_usec()
	last_journal_prepare_timings_us = {}
	if _closed or retired or context.has("terminal"): return
	var manager: TCGMatchManager = _battle.get_ref().match_manager
	_journal_command = command.duplicate(true)
	# Capture once. The same detached data both checks continuity and seeds a new
	# segment; beginning a segment must not snapshot this live boundary again.
	var snapshot_started := Time.get_ticks_usec()
	var before: Dictionary = Codec.new().snapshot(manager)
	last_journal_prepare_timings_us.live_snapshot = Time.get_ticks_usec() - snapshot_started
	if not before.get("ok", false):
		_journal_active = false
		journal_fallback_reason = str(before.get("error", "Unsupported command boundary."))
		last_journal_prepare_usec = Time.get_ticks_usec() - started_usec
		last_journal_prepare_timings_us.total = last_journal_prepare_usec
		return
	var begun: Dictionary = {}
	var phase_started := Time.get_ticks_usec()
	if not _journal_active:
		begun = _journal.begin_from_state(before.state)
		last_journal_prepare_timings_us.begin = Time.get_ticks_usec() - phase_started
		last_journal_prepare_timings_us.begin_stages = _journal.last_prepare_timings_us.duplicate()
	elif _journal_sequence >= JOURNAL_SEGMENT_LIMIT:
		# The segment boundary is not a reason to rebuild an already identical
		# detached verifier. This API performs the one exact continuity comparison.
		begun = _journal.rebase_verified_from_state(before.state)
		last_journal_prepare_timings_us.rebase = Time.get_ticks_usec() - phase_started
		last_journal_prepare_timings_us.rebase_stages = _journal.last_prepare_timings_us.duplicate()
		if not begun.get("ok", false):
			phase_started = Time.get_ticks_usec()
			begun = _journal.begin_from_state(before.state)
			last_journal_prepare_timings_us.begin = Time.get_ticks_usec() - phase_started
			last_journal_prepare_timings_us.begin_stages = _journal.last_prepare_timings_us.duplicate()
	else:
		var matched: bool = _journal.matches_state(before.state)
		last_journal_prepare_timings_us.continuity_match = Time.get_ticks_usec() - phase_started
		if not matched:
			phase_started = Time.get_ticks_usec()
			begun = _journal.begin_from_state(before.state)
			last_journal_prepare_timings_us.begin = Time.get_ticks_usec() - phase_started
			last_journal_prepare_timings_us.begin_stages = _journal.last_prepare_timings_us.duplicate()
	if not begun.is_empty():
		_journal_active = bool(begun.get("ok", false))
		if _journal_active:
			_journal_sequence = 0
			_journal_payload = {} # export only after a completed accepted command
			_journal_json = ""
		else:
			journal_fallback_reason = str(begun.get("error", "Unsupported command boundary."))
	last_journal_prepare_usec = Time.get_ticks_usec() - started_usec
	last_journal_prepare_timings_us.total = last_journal_prepare_usec

func _on_command_completed(command: Dictionary) -> void:
	if not use_command_journal:
		request_checkpoint()
		return
	var started_usec := Time.get_ticks_usec()
	last_journal_completed_timings_us = {}
	if _closed or retired: return
	var manager: TCGMatchManager = _battle.get_ref().match_manager
	var admitted := command.duplicate(true)
	admitted.erase("clock_after")
	if _journal_active and admitted == _journal_command:
		var phase_started := Time.get_ticks_usec()
		var live: Dictionary = Codec.new().snapshot_terminal(manager) if manager.match_state in [TCGMatchManager.MatchState.VICTORY, TCGMatchManager.MatchState.DEFEAT] else Codec.new().snapshot(manager)
		last_journal_completed_timings_us.live_snapshot = Time.get_ticks_usec() - phase_started
		phase_started = Time.get_ticks_usec()
		var captured: Dictionary = _journal.capture_completed_state(command, live.state) if live.get("ok", false) else live
		last_journal_completed_timings_us.detached_validation = Time.get_ticks_usec() - phase_started
		if live.get("ok", false): last_journal_completed_timings_us.validation_stages = _journal.last_capture_timings_us.duplicate()
		if captured.get("ok", false):
			phase_started = Time.get_ticks_usec()
			var exported: Dictionary = _journal.export_serialized_journal()
			last_journal_completed_timings_us.export = Time.get_ticks_usec() - phase_started
			last_journal_completed_timings_us.export_stages = _journal.last_export_timings_us.duplicate()
			_journal_active = bool(exported.get("ok", false))
			if _journal_active:
				_journal_payload = exported.payload
				_journal_json = exported.payload_json
				_journal_sequence = int(captured.sequence)
				journal_fallback_reason = ""
			else:
				journal_fallback_reason = str(exported.get("error", "Could not export command segment."))
		else:
			_journal_active = false
			journal_fallback_reason = str(captured.get("error", "Command replay could not verify this boundary."))
	else:
		_journal_active = false
	_journal_command.clear()
	last_journal_capture_usec = Time.get_ticks_usec() - started_usec
	last_journal_completed_timings_us.total = last_journal_capture_usec
	request_checkpoint()

func _journal_matches(state: Dictionary) -> bool:
	var started := Time.get_ticks_usec()
	var matched: bool = use_command_journal and _journal_active and not _journal_payload.is_empty() and _journal.matches_state(state)
	_last_match_usec = Time.get_ticks_usec() - started
	return matched

func _capture_payload(manager: TCGMatchManager, terminal: bool = false) -> Dictionary:
	var started_usec := Time.get_ticks_usec()
	_last_match_usec = 0
	var captured := _capture_payload_fresh(manager, terminal)
	last_checkpoint_capture_usec = Time.get_ticks_usec() - started_usec
	return captured

func _capture_payload_fresh(manager: TCGMatchManager, terminal: bool = false) -> Dictionary:
	if context.get("mode")=="tournament" and not context.has("terminal"):
		var binding:=Tournament.check_match(context,session_id)
		if binding.error!=OK:return {"ok":false,"error":str(binding.message),"storage_error":int(binding.error)}
	if context.get("mode") == "tutorial":
		var battle: Node = _battle.get_ref()
		if not is_instance_valid(battle) or battle._tutorial == null: return {"ok": false, "error": "Tutorial hint recovery is unavailable."}
		var hints: Dictionary = battle._tutorial.capture_recovery()
		if not hints.get("ok", false): return hints
		var encoded: Dictionary = Codec.new().snapshot_tutorial(manager, str(context.tutorial_id), terminal)
		if not encoded.get("ok", false): return encoded
		return {"ok": true, "state": {"recovery_kind": "tutorial", "version": 1, "checkpoint": encoded.state, "director": hints.state}}
	var captured: Dictionary = Codec.new().snapshot_terminal(manager) if terminal else Codec.new().snapshot(manager)
	if not captured.get("ok", false): return captured
	if _journal_matches(captured.state):
		# Fresh capture and exact continuity remain mandatory. Text is frozen only at
		# accepted export; a worker parses/validates a new graph, never this live one.
		var result := {"ok": true, "state": {"recovery_kind": "command_journal", "version": 1, "journal": _journal_payload}}
		if not _journal_json.is_empty():
			result["payload_json"] = '{"journal":' + _journal_json + ',"recovery_kind":"command_journal","version":1}'
		return result
	# Unknown action adapters, timed matches, or verification failure preserve the
	# authoritative checkpoint instead of replaying a misleading command prefix.
	_journal_active = false
	return captured

static func restore_payload(payload: Dictionary) -> Dictionary:
	if not payload.has("recovery_kind"): return Codec.new().restore(payload)
	if payload.get("recovery_kind") == "tutorial":
		if payload.size() != 4 or payload.get("version") != 1 or not payload.get("checkpoint") is Dictionary or not payload.get("director") is Dictionary:
			return {"ok": false, "error": "Malformed tutorial session."}
		var lesson := TutorialLevels.get_level(str(payload.director.get("lesson_id", "")))
		var valid: Dictionary = TutorialDirector.validate_recovery(payload.director, lesson)
		if not valid.get("ok", false): return valid
		var restored: Dictionary = Codec.new().restore(payload.checkpoint)
		if not restored.get("ok", false): return restored
		if restored.get("tutorial_id", "") != payload.director.lesson_id or bool(restored.terminal) != bool(payload.director.match_over):
			restored.manager.free()
			return {"ok": false, "error": "Tutorial engine and hint checkpoints disagree."}
		restored.tutorial_state = payload.director.duplicate(true)
		return restored
	if payload.size() != 3 or payload.get("recovery_kind") != "command_journal" or payload.get("version") != 1 or not payload.get("journal") is Dictionary:
		return {"ok": false, "error": "Unsupported session recovery payload."}
	var reader := Journal.new()
	var replayed: Dictionary = reader.replay(payload.journal)
	reader.close()
	if replayed.get("ok", false):
		replayed.terminal = replayed.manager.match_state in [TCGMatchManager.MatchState.VICTORY, TCGMatchManager.MatchState.DEFEAT]
	return replayed

func _on_command_rejected(_command: Dictionary) -> void:
	_journal_command.clear()
