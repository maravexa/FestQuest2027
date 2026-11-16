## MatchReplayRecorder — records a live Icons TCG match into a replayable record for the
## profile's Match History (Player Profile → Stats → Match History).
##
## It rides the exact seam LAN spectating already uses: on every state-changing engine signal it
## builds a SPECTATOR-perspective board snapshot (TCGBoardState.build_side_view — host orientation,
## both hands hidden, the same dictionaries CardBattleController.apply_snapshot consumes), buffers
## the board-relative damage tracers and card flashes the LAN host would relay, and captures every
## rendered combat-log line verbatim through CombatLogController.event_sink. Playback is therefore
## the LAN referee's trick with a file instead of a wire: a spectator CardBattleController fed
## these snapshots renders the match exactly as a LAN watcher would have seen it live.
##
## Snapshot cadence: signals are coalesced per frame (as the LAN host does), but a PRIMARY action
## signal arriving while a flush is already pending force-flushes first — so a whole AI turn
## resolved inside one frame (Animation Speed: Instant) still records one snapshot per action
## instead of a single end-of-turn jump.
##
## Purely observational: it never mutates the match, and it assigns replay ids from a private map
## (never touching TCGCardInstance.net_id) so it can run beside the LAN host's id registry without
## the two counters colliding.
class_name MatchReplayRecorder
extends RefCounted

## Record format version, stamped into the header at finalize.
const RECORD_VERSION: int = 1

var _bc: CardBattleController = null
var _mm: TCGMatchManager = null

## Recorded board snapshots, in order: {"t": ms since setup, "snap": <apply_snapshot dictionary>}.
var snapshots: Array = []
## Recorded combat-log lines, in order:
## {"t": ms, "snap": index of the snapshot this line plays with, "prefix", "text", "type", "action"}.
var log_lines: Array = []

var _t0_ms: int = 0
var _started_unix: int = 0
var _finalized: bool = false
var _snap_pending: bool = false

## Replay ids, private to this recorder: instance -> id. Handed to build_side_view as the
## id_provider so snapshots stay internally consistent without writing TCGCardInstance.net_id.
var _ids: Dictionary = {}
var _id_counter: int = 0

## Tracers / flash buffered since the last flush, riding the next snapshot exactly as the LAN
## host's _pending_tracers / _pending_flash do.
var _pending_tracers: Array = []
var _pending_flash: Dictionary = {}


## Wires the recorder to a battle controller whose engine match is set up (match_manager exists).
func setup(bc: CardBattleController) -> void:
	_bc = bc
	_mm = bc.match_manager
	_t0_ms = Time.get_ticks_msec()
	_started_unix = int(Time.get_unix_time_from_system())
	if _mm == null:
		return

	# PRIMARY actions: each one closes the previous pending snapshot first, so actions stay
	# individually visible even when a whole turn resolves inside one frame.
	_mm.turn_started.connect(func(_t: int, _p: bool) -> void: _mark(true))
	_mm.creature_spawned.connect(func(card: TCGCardInstance, _r: Variant, _s: Variant) -> void:
		_record_flash(card)
		_mark(true))
	_mm.gear_equipped.connect(func(_c: TCGCardInstance, gear: TCGCardInstance) -> void:
		_record_flash(gear)
		_mark(true))
	_mm.special_played.connect(func(card: TCGCardInstance, _res: Variant) -> void:
		_record_flash(card)
		_mark(true))
	_mm.attack_resolved.connect(func(_a: Variant, _b: Variant, _c: Variant) -> void: _mark(true))
	_mm.direct_damage_dealt.connect(func(_a: Variant, _b: Variant, _c: Variant, _d: Variant) -> void: _mark(true))
	_mm.conjure_resolved.connect(func(_a: Variant, _b: Variant) -> void: _mark(true))
	_mm.recycle_resolved.connect(func(_a: Variant, _b: Variant) -> void: _mark(true))
	_mm.cards_drawn.connect(func(_a: Variant, _b: Variant, _c: Variant) -> void: _mark(true))
	_mm.burn_tick.connect(func(_a: Variant, _b: Variant, _c: Variant) -> void: _mark(true))
	_mm.poison_tick.connect(func(_a: Variant, _b: Variant, _c: Variant) -> void: _mark(true))
	_mm.storm_tick.connect(func(_a: Variant, _b: Variant, _c: Variant) -> void: _mark(true))
	_mm.environment_pulse.connect(func(_a: Variant, _b: Variant, _c: Variant) -> void: _mark(true))
	_mm.forward_order_started.connect(func(_a: Variant, _b: Variant, _c: Variant) -> void: _mark(true))
	_mm.match_started.connect(func() -> void: _mark(true))
	_mm.match_ended.connect(func(_r: String) -> void: _mark(true))

	# SECONDARY mutations ride the pending snapshot (element pips, stuns, phase bookkeeping, …).
	for sig: StringName in [
		&"phase_changed", &"creature_killed", &"creature_state_changed", &"creature_stance_changed",
		&"creature_stunned", &"creature_frozen", &"creature_status_cleared",
		&"splash_resolved", &"splash_heal_resolved", &"parry_resolved", &"momentum_chain",
		&"element_stack_applied", &"shield_reset", &"consumable_expired", &"consumable_healed",
		&"sanguine_drain", &"deckout_damage", &"despawn_applied", &"upkeep_resolved",
		&"take_root_banked", &"turn_time_expired",
		&"bloodlust_triggered", &"soul_trap_triggered", &"bonehunter_triggered", &"soul_reaper_triggered", &"gear_looted",
		&"gear_disabled", &"scraphunter_triggered", &"overshield_on_kill_triggered",
	]:
		_mm.connect(sig, Callable(self, "_on_secondary"))

	# The host player's silent right-click stance flips (the one board change with no engine signal).
	_bc.board_display_changed.connect(func() -> void: _mark(false))
	# Board-relative damage tracers — the same events the LAN host relays to viewers.
	_bc.net_tracer_fired.connect(_on_tracer)
	# The rendered combat log, captured verbatim (prefix included) as it is appended.
	if _bc._combat_log != null:
		_bc._combat_log.event_sink = Callable(self, "_on_log_line")


## Closes the record: flushes any pending snapshot, stamps the header, and returns the full
## record — {header, log, events, snapshots} — for MatchHistoryMgr.record_match().
func finalize(result: String, header: Dictionary) -> Dictionary:
	if _snap_pending:
		_flush_now()
	_finalized = true
	if _bc != null and _bc._combat_log != null:
		_bc._combat_log.event_sink = Callable()
	header["version"] = RECORD_VERSION
	header["result"] = result
	header["started_unix"] = _started_unix
	header["duration_ms"] = Time.get_ticks_msec() - _t0_ms
	header["build"] = str(Constants.BUILD_VERSION)
	return {
		"header": header,
		"log": log_lines,
		"events": _mm.get_combat_events() if _mm != null else [],
		"snapshots": snapshots,
	}


# ---------------------------------------------------------------------------
# Internals
# ---------------------------------------------------------------------------

## Variadic-tolerant secondary handler (the widest connected signal carries five arguments).
func _on_secondary(_a: Variant = null, _b: Variant = null, _c: Variant = null, _d: Variant = null, _e: Variant = null) -> void:
	_mark(false)

func _on_tracer(event: Dictionary) -> void:
	if _finalized:
		return
	_pending_tracers.append(event)
	_mark(false)

func _on_log_line(prefix: String, text: String, event_type: String, action: String) -> void:
	if _finalized:
		return
	log_lines.append({
		"t": Time.get_ticks_msec() - _t0_ms,
		# The line plays back together with the snapshot that shows its consequences — the one
		# about to be flushed (== the current count).
		"snap": snapshots.size(),
		"prefix": prefix, "text": text, "type": event_type, "action": action,
	})

func _record_flash(card: TCGCardInstance) -> void:
	if card != null and card.definition != null:
		_pending_flash = {"card_id": String(card.definition.id), "owner_is_player": card.owner_is_player}

func _mark(primary: bool) -> void:
	if _finalized or _mm == null:
		return
	# A primary action landing while a snapshot is already owed closes that one first, so two
	# actions resolved in the same engine frame record as two snapshots.
	if primary and _snap_pending:
		_flush_now()
	if not _snap_pending:
		_snap_pending = true
		_flush_deferred.call_deferred()

func _flush_deferred() -> void:
	if _snap_pending:
		_flush_now()

func _flush_now() -> void:
	_snap_pending = false
	if _mm == null or _mm.board_state == null:
		return
	snapshots.append({"t": Time.get_ticks_msec() - _t0_ms, "snap": _build_snapshot()})
	_pending_tracers = []
	_pending_flash = {}

## Replay id for a card instance — private get-or-assign map (see class doc for why not net_id).
func _id_for(card: TCGCardInstance) -> int:
	if card == null:
		return 0
	if not _ids.has(card):
		_id_counter += 1
		_ids[card] = _id_counter
	return int(_ids[card])

## A spectator-perspective snapshot (host orientation, both hands hidden) in exactly the shape
## CardBattleController.apply_snapshot consumes — see net_match_bridge.gd SNAPSHOT SCHEMA and the
## spectator branch of MultiplayerBattleViewController._build_snapshot_for_peer.
func _build_snapshot() -> Dictionary:
	var bs: TCGBoardState = _mm.board_state
	var idp: Callable = Callable(self, "_id_for")
	var snap: Dictionary = {
		"v": 1,
		"turn": _mm.current_turn,
		"phase": int(_mm.current_phase),
		"turn_seconds_left": _mm.get_turn_time_left(),
		"your_turn": false,
		"active_is_player": _mm.is_player_turn,
		"you": bs.build_side_view(true, false, idp),
		"them": bs.build_side_view(false, false, idp),
		"log": _pending_tracers.duplicate(),
	}
	if not _pending_flash.is_empty():
		# Spectator mapping: bottom ("is_player" true) is the engine's `true` side.
		snap["flash"] = {
			"card_id": String(_pending_flash.get("card_id", "")),
			"is_player": bool(_pending_flash.get("owner_is_player", true)),
		}
	return snap
