## sim_matches.gd — headless AI-vs-AI match simulator for Icons TCG balance work.
##
## Plays real matches through the shipped TCGMatchManager with an AIController on BOTH seats
## (TCGMatchManager.player_ai), so what is measured is the actual engine, not a re-implementation.
##
## Usage:
##   godot --headless --script tools/tcg_sim/sim_matches.gd -- [options]
##
##   --decks=res://shared/data/decks/exotic/   deck folder to sweep. Comma-separated folders
##                        sweep their union; with multiple folders each deck's stable name is
##                        prefixed "<folder>/<file>" so basenames may repeat across folders.
##   --games=N            matches per ordered pair (default 40)
##   --seed=S             base seed; the whole run is reproducible from it (default 20250)
##   --shard=I --shards=K run only every K-th of the pairs to be played, for parallel processes
##   --out=PATH           where to write the result JSON
##   --tier=N             AI difficulty tier (default 2, matching the Campaign bounty board)
##   --tier-p1=N --tier-p2=N   per-seat tier override (default: --tier). The asymmetric-skill
##                        instrument docs/0.5_BALANCE_AUDIT.md §6 R8-4 asked for.
##   --features-p1=SPEC --features-p2=SPEC   per-seat AIFeatures (see ai_features.gd):
##                        "all" (default), "none", or a comma list e.g. "aoe_combo,mix".
##                        A new-vs-old AI A/B is --features-p1=all --features-p2=none — the seat
##                        win rate then reads directly as the new AI's strength.
##   --match-log=PATH     write one JSON line per match (decks, modes, seed, result, flow
##                        features, compact board timelines) to PATH with a .sN shard suffix —
##                        the learning/mining corpus. Off by default.
##   --events-out=PATH    with --events-sample=K (default 0): for the first K games of each pair,
##                        dump the full structured CombatEvent stream as one JSON line per match
##                        (same .sN shard suffix). The deep-mining corpus; large — sample sparingly.
##   --deck-mode=M        deck legality mode for the folder: standard (default), xl, rainbow.
##                        XL sweeps validate against DeckMode.XL (80 cards, doubled COMMON/ODD
##                        copy caps); mixed folders holding cross-guild rainbow decks use rainbow.
##   --mirror             only play each deck against itself (the seat-bias validation test)
##   --selftest           mirror sweep + deck legality + timeout floor; exits non-zero on failure
##   --filter-decks=A,B   only play pairs where at least one side is a listed deck (deck FILE
##                        basenames without .tres). Cells keep their full-grid pair_index, so a
##                        filtered sweep's cells are bit-identical to the same cells of a full
##                        sweep at the same --seed — which is what makes a cheap targeted variant
##                        run comparable against a full baseline.
##   --progress           print a line per completed pair
##
## Determinism: every pair derives its own RandomNumberGenerator from hash([--seed, pair_index])
## to pick each match's AI personality modes, then setup_match() seeds the global RNG that drives
## shuffles, the coin flip and every in-match roll. Same --seed + same FULL-GRID pair index =>
## identical results — independent of --shards and --filter-decks, so any subset of the grid can
## be re-run and diffed cell-for-cell against any other run at the same seed.
##
## Why the manager is never added to the scene tree: every `await get_tree().create_timer(...)` in
## the AI combat loop is guarded by `is_inside_tree()`. Kept out of the tree, those pacing delays
## (including three unconditional 0.3 s ones) are skipped and a whole match resolves synchronously
## inside a single start_match() call. Nothing else in the manager needs the tree — the turn clock
## is off and signals work regardless.
extends SceneTree

## Autoload names are not registered as globals when a `--script` main-loop script is compiled, so
## the enum/const tables are preloaded directly. See tools/tcg_sim/README.md.
const CoreEnums := preload("res://autoloads/constants/core_enums.gd")
const TCGConst := preload("res://autoloads/constants/tcg_constants.gd")

const DEFAULT_DECK_DIR: String = "res://shared/data/decks/exotic/"
const DEFAULT_OUT: String = "res://tools/tcg_sim/out/results.json"

## Engine classes are loaded at RUN time, never named as compile-time identifiers. Naming
## TCGMatchManager directly would make the analyzer compile it while this script is being compiled
## — before the autoload list is applied — and its `CardDatabase` references would fail to resolve.
## Loading the scripts on frame 2, once the autoloads are up, compiles them cleanly.
const MATCH_MANAGER_PATH: String = "res://icons_tcg/scripts/tcg_match_manager.gd"
const AI_CONTROLLER_PATH: String = "res://icons_tcg/scripts/ai/ai_controller.gd"
const AI_PERSONALITY_PATH: String = "res://shared/types/ai_personality.gd"

var _frames: int = 0
var _card_db: Node = null
var _match_manager_script: GDScript = null
var _ai_controller_script: GDScript = null
var _ai_personality_script: GDScript = null

var _deck_dir: String = DEFAULT_DECK_DIR
var _out_path: String = DEFAULT_OUT
var _games: int = 40
var _base_seed: int = 20250
var _shard: int = 0
var _shards: int = 1
var _tier: int = 2
var _tier_p1: int = -1  ## -1 = use _tier
var _tier_p2: int = -1
var _features_p1: String = "all"
var _features_p2: String = "all"
## KW-2 experiment: enforce the stance contract on the parameterised keywords (dodge/stun/resist).
## Engine-wide, not per-seat — it is a RULES change, so both sides play under it.
var _match_log_path: String = ""
var _events_out_path: String = ""
var _events_sample: int = 0
var _deck_mode: int = TCGConst.DeckMode.STANDARD
var _mirror_only: bool = false
var _selftest: bool = false
var _progress: bool = false
var _filter_decks: PackedStringArray = PackedStringArray()

var _match_log_file: FileAccess = null
var _events_file: FileAccess = null

## Deck file basenames (without .tres), parallel to the loaded deck array — the stable names
## --filter-decks matches against and the experiment tooling keys on.
var _deck_files: Array[String] = []


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--decks="):
			_deck_dir = arg.trim_prefix("--decks=")
		elif arg.begins_with("--out="):
			_out_path = arg.trim_prefix("--out=")
		elif arg.begins_with("--games="):
			_games = maxi(1, int(arg.trim_prefix("--games=")))
		elif arg.begins_with("--seed="):
			_base_seed = int(arg.trim_prefix("--seed="))
		elif arg.begins_with("--shard="):
			_shard = int(arg.trim_prefix("--shard="))
		elif arg.begins_with("--shards="):
			_shards = maxi(1, int(arg.trim_prefix("--shards=")))
		elif arg.begins_with("--tier="):
			_tier = clampi(int(arg.trim_prefix("--tier=")), 1, 4)
		elif arg.begins_with("--tier-p1="):
			_tier_p1 = clampi(int(arg.trim_prefix("--tier-p1=")), 1, 4)
		elif arg.begins_with("--tier-p2="):
			_tier_p2 = clampi(int(arg.trim_prefix("--tier-p2=")), 1, 4)
		elif arg.begins_with("--features-p1="):
			_features_p1 = arg.trim_prefix("--features-p1=")
		elif arg.begins_with("--features-p2="):
			_features_p2 = arg.trim_prefix("--features-p2=")
		elif arg.begins_with("--match-log="):
			_match_log_path = arg.trim_prefix("--match-log=")
		elif arg.begins_with("--events-out="):
			_events_out_path = arg.trim_prefix("--events-out=")
		elif arg.begins_with("--events-sample="):
			_events_sample = maxi(0, int(arg.trim_prefix("--events-sample=")))
		elif arg.begins_with("--deck-mode="):
			match arg.trim_prefix("--deck-mode="):
				"xl":
					_deck_mode = TCGConst.DeckMode.XL
				"rainbow":
					_deck_mode = TCGConst.DeckMode.RAINBOW
				_:
					_deck_mode = TCGConst.DeckMode.STANDARD
		elif arg == "--mirror":
			_mirror_only = true
		elif arg == "--selftest":
			_selftest = true
			_mirror_only = true
		elif arg.begins_with("--filter-decks="):
			_filter_decks = arg.trim_prefix("--filter-decks=").split(",", false)
		elif arg == "--progress":
			_progress = true
	# _deck_dir may be a comma-separated list of folders; normalize each entry.
	var dirs: PackedStringArray = _deck_dir.split(",", false)
	for i: int in range(dirs.size()):
		if not dirs[i].ends_with("/"):
			dirs[i] += "/"
	_deck_dir = ",".join(dirs)


func _process(_delta: float) -> bool:
	# Autoload _ready() has not run on frame 0 — CardDatabase would still be empty.
	_frames += 1
	if _frames < 2:
		return false
	_run()
	return true


func _run() -> void:
	_card_db = root.get_node_or_null("CardDatabase")
	if _card_db == null:
		printerr("sim_matches: CardDatabase autoload not found")
		quit(1)
		return
	_match_manager_script = load(MATCH_MANAGER_PATH)
	_ai_controller_script = load(AI_CONTROLLER_PATH)
	_ai_personality_script = load(AI_PERSONALITY_PATH)
	_warn_if_mods_loaded()

	var decks: Array[DeckDefinition] = _load_decks(_deck_dir)
	if decks.is_empty():
		printerr("sim_matches: no decks in %s" % _deck_dir)
		quit(1)
		return

	var legality: Array[Dictionary] = _check_legality(decks)
	# Each pair is (deck_i, deck_j, full_grid_index). The full-grid index seeds the pair's matches,
	# so it must survive filtering — sharding balances load over LIST POSITION instead.
	var pairs: Array[Vector3i] = _build_pairs(decks.size())

	# Optional per-match corpora, one file per shard so parallel processes never clobber each other.
	if not _match_log_path.is_empty():
		_match_log_file = _open_shard_log(_match_log_path)
	if not _events_out_path.is_empty() and _events_sample > 0:
		_events_file = _open_shard_log(_events_out_path)

	var started_ms: int = Time.get_ticks_msec()
	var rows: Array[Dictionary] = []
	for list_pos: int in range(pairs.size()):
		if list_pos % _shards != _shard:
			continue
		var pair: Vector3i = pairs[list_pos]
		rows.append(_run_pair(decks[pair.x], decks[pair.y], Vector2i(pair.x, pair.y), pair.z))
		if _progress:
			var last: Dictionary = rows[rows.size() - 1]
			print("  [%d/%d] %s vs %s -> %d-%d (%d timeouts)" % [
				rows.size(), (pairs.size() + _shards - 1 - _shard) / _shards,
				last["player_deck"], last["opponent_deck"],
				last["player_wins"], last["opponent_wins"], last["timeouts"]])
	var elapsed_ms: int = Time.get_ticks_msec() - started_ms

	var payload: Dictionary = {
		"meta": {
			"deck_dir": _deck_dir,
			"deck_count": decks.size(),
			"games_per_pair": _games,
			"base_seed": _base_seed,
			"difficulty_tier": _tier,
			"tier_p1": _tier_p1 if _tier_p1 > 0 else _tier,
			"tier_p2": _tier_p2 if _tier_p2 > 0 else _tier,
			"features_p1": _features_p1,
			"features_p2": _features_p2,
			"shard": _shard,
			"shards": _shards,
			"mirror_only": _mirror_only,
			"deck_files": _deck_files,
			"filter_decks": Array(_filter_decks),
			"pairs_played": rows.size(),
			"elapsed_ms": elapsed_ms,
			"engine": Engine.get_version_info()["string"],
		},
		"legality": legality,
		"pairs": rows,
	}
	if _match_log_file != null:
		_match_log_file.close()
	if _events_file != null:
		_events_file.close()
	_write_json(_out_path, payload)
	print("sim_matches: %d pairs x %d games in %.1fs -> %s" % [
		rows.size(), _games, elapsed_ms / 1000.0, _out_path])

	if _selftest:
		quit(0 if _report_selftest(rows, legality, decks) else 1)
		return
	quit(0)


# ---------------------------------------------------------------------------
# Setup
# ---------------------------------------------------------------------------

## Headless runs share the developer's real user:// profile, so an unflagged sweep quietly measures
## whatever mods and Card Editor cards that machine has installed. A seeded diff cannot detect it —
## baseline and variant load the same wrong catalogue — so the only defence is saying so out loud.
## Pass --no-mods (run_experiment.py always does) to load the shipped catalogue alone.
func _warn_if_mods_loaded() -> void:
	var mod_loader: Node = root.get_node_or_null("ModLoader")
	if mod_loader == null or mod_loader.mods_disabled:
		return
	var mod_count: int = mod_loader.get_loaded_mods().size()
	if mod_count > 0:
		printerr("sim_matches: WARNING — %d mod(s) are loaded; results describe a MODIFIED catalogue. Re-run with --no-mods." % mod_count)


func _load_decks(dir_list: String) -> Array[DeckDefinition]:
	var out: Array[DeckDefinition] = []
	_deck_files.clear()
	var dirs: PackedStringArray = dir_list.split(",", false)
	for dir_path: String in dirs:
		var dir: DirAccess = DirAccess.open(dir_path)
		if dir == null:
			printerr("sim_matches: cannot open %s" % dir_path)
			continue
		var names: Array[String] = []
		for entry: String in dir.get_files():
			if entry.ends_with(".tres"):
				names.append(entry)
		names.sort()  # stable pair indices across shards and runs
		for entry: String in names:
			var res: Resource = load(dir_path + entry)
			if res is DeckDefinition:
				out.append(res)
				# With a single folder the stable name stays the bare basename (back-compat with
				# the experiment tooling); a multi-folder union prefixes the folder so basenames
				# may repeat across folders without colliding.
				var stem: String = entry.trim_suffix(".tres")
				if dirs.size() > 1:
					stem = dir_path.trim_suffix("/").get_file() + "/" + stem
				_deck_files.append(stem)
	return out


func _check_legality(decks: Array[DeckDefinition]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for deck: DeckDefinition in decks:
		var result: Dictionary = deck.validate(_deck_mode, _card_db)
		out.append({
			"deck": deck.deck_name,
			"valid": result["valid"],
			"errors": result["errors"],
		})
	return out


## Every ORDERED pair, so each matchup is played from both seats and any first-player or seat
## asymmetry cancels in the aggregate instead of being assumed away.
##
## Each entry is (i, j, full_grid_index) with full_grid_index = i * n + j. The index is what seeds
## the pair's matches, so --mirror and --filter-decks subsets keep the SAME index (and therefore
## the same matches) their cells would have in a full sweep at the same --seed.
func _build_pairs(n: int) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	for i: int in range(n):
		for j: int in range(n):
			if _mirror_only and i != j:
				continue
			if not _filter_decks.is_empty() \
					and _deck_files[i] not in _filter_decks and _deck_files[j] not in _filter_decks:
				continue
			out.append(Vector3i(i, j, i * n + j))
	return out


# ---------------------------------------------------------------------------
# Running
# ---------------------------------------------------------------------------

func _run_pair(
	player_deck: DeckDefinition,
	opponent_deck: DeckDefinition,
	pair: Vector2i,
	pair_index: int
) -> Dictionary:
	# Both seats roll a random personality per match at difficulty tier 2, mirroring
	# TCGMainController._build_campaign_config() so the results describe the decks players face.
	#
	# The personality stream is derived PER PAIR from (base seed, full-grid pair index) — never
	# from a run-wide RNG — so a pair's matches are identical whatever subset of the grid this
	# process happens to be running (any --shards split, any --filter-decks subset). A run-wide
	# stream would advance differently per layout and silently decorrelate cells across runs.
	var rng := RandomNumberGenerator.new()
	rng.seed = 1 + absi(hash([_base_seed, pair_index, "personalities"]))
	var modes: Array = TCGConst.AIPersonalityMode.values()
	var player_wins: int = 0
	var opponent_wins: int = 0
	var timeouts: int = 0
	var turns_total: int = 0
	var player_hp_total: int = 0
	var opponent_hp_total: int = 0
	var stats_total: Dictionary = {}
	var mode_pairs: Dictionary = {}
	var flow_agg: Dictionary = _new_flow_agg()

	for game: int in range(_games):
		var player_mode: int = modes[rng.randi() % modes.size()]
		var opponent_mode: int = modes[rng.randi() % modes.size()]
		# Non-zero: setup_match treats 0 as "leave the global RNG alone".
		var match_seed: int = 1 + absi(hash([_base_seed, pair_index, game]))
		var dump_events: bool = _events_file != null and game < _events_sample
		var outcome: Dictionary = _play_match(
			player_deck, opponent_deck, player_mode, opponent_mode, match_seed, dump_events)

		if outcome["timeout"]:
			timeouts += 1
		elif outcome["player_won"]:
			player_wins += 1
		else:
			opponent_wins += 1
		turns_total += int(outcome["turns"])
		player_hp_total += int(outcome["player_hp"])
		opponent_hp_total += int(outcome["opponent_hp"])
		_accumulate(stats_total, outcome["stats"])
		if not outcome["timeout"]:
			_fold_flow(flow_agg, outcome["flow"], outcome["player_won"])
		var mode_key: String = "%d_%d" % [player_mode, opponent_mode]
		mode_pairs[mode_key] = int(mode_pairs.get(mode_key, 0)) + (1 if outcome["player_won"] else 0)

		if _match_log_file != null:
			_match_log_file.store_line(JSON.stringify({
				"pair": pair_index, "game": game, "seed": match_seed,
				"p1": player_deck.deck_name, "p2": opponent_deck.deck_name,
				"m1": player_mode, "m2": opponent_mode,
				"won": outcome["player_won"], "timeout": outcome["timeout"],
				"turns": outcome["turns"],
				"hp1": outcome["player_hp"], "hp2": outcome["opponent_hp"],
				"flow": outcome["flow"],
				"tl1": outcome["timeline_p1"], "tl2": outcome["timeline_p2"],
				"c1": outcome["cards_p1"], "c2": outcome["cards_p2"],
			}))
		if dump_events:
			_events_file.store_line(JSON.stringify({
				"pair": pair_index, "game": game, "seed": match_seed,
				"p1": player_deck.deck_name, "p2": opponent_deck.deck_name,
				"won": outcome["player_won"],
				"events": outcome["events"],
			}))

	var decided: int = player_wins + opponent_wins
	return {
		"pair_index": pair_index,
		"player_index": pair.x,
		"opponent_index": pair.y,
		"player_deck": player_deck.deck_name,
		"opponent_deck": opponent_deck.deck_name,
		"games": _games,
		"player_wins": player_wins,
		"opponent_wins": opponent_wins,
		"timeouts": timeouts,
		# Win rate over DECIDED games only. Timeouts are excluded rather than scored, because the
		# engine ends a turn-limit match as "defeat" — an automatic loss for the player seat, which
		# would otherwise be silently credited to the opponent seat.
		"player_win_rate": (float(player_wins) / float(decided)) if decided > 0 else 0.0,
		"mean_turns": float(turns_total) / float(_games),
		"mean_player_hp": float(player_hp_total) / float(_games),
		"mean_opponent_hp": float(opponent_hp_total) / float(_games),
		"stats_totals": stats_total,
		"flow": flow_agg,
	}


## Plays one match to completion and returns its outcome. The manager is deliberately NOT added to
## the tree (see the file header) so the whole match resolves inside start_match().
func _play_match(
	player_deck: DeckDefinition,
	opponent_deck: DeckDefinition,
	player_mode: int,
	opponent_mode: int,
	match_seed: int,
	dump_events: bool = false
) -> Dictionary:
	var mm: Node = _match_manager_script.new()
	mm.ai_action_delay = 0.0
	mm.turn_time_limit = 0.0
	# Recording the structured event stream costs two board scans per event, and a sweep reads it
	# back only for the games --events-sample selects. Both switches are observation-only: neither
	# the recorder nor the display projection feeds a decision, so results stay bit-identical.
	mm.record_combat_events = dump_events

	mm.setup_match(
		player_deck, opponent_deck,
		_personality(opponent_mode, &"sim_opponent", _tier_p2 if _tier_p2 > 0 else _tier, _features_p2),
		[CoreEnums.Season.S25], false, match_seed, false)

	# board_state only exists after setup_match, so these are set here.
	mm.board_state.compute_display_projections = false
	mm.player_ai = _ai_controller_script.new()
	mm.player_ai.setup(
		_personality(player_mode, &"sim_player", _tier_p1 if _tier_p1 > 0 else _tier, _features_p1),
		mm.board_state, true)

	# Per-(turn, side) special casts and per-(turn, victim side) deaths — the raw material of the
	# volley/wipe flow features. Signal observation only; consumes no RNG and never mutates.
	# Card params stay untyped: naming TCGCardInstance at compile time would pull it (and its
	# autoload references) into this tool's compile chain — the silent-failure mode the file
	# header warns about.
	var turn_specials: Dictionary = {true: {}, false: {}}
	var turn_kills: Dictionary = {true: {}, false: {}}
	# Cards actually PLAYED per side, by id — the within-matchup mining signal: across one cell's
	# hundreds of games the deck lists are constant and only the draws vary, so "win rate when this
	# card was played vs when it was not" isolates per-card impact in a way list diffing cannot.
	var cards_played: Dictionary = {true: {}, false: {}}
	var count_play: Callable = func(side: bool, card: Variant) -> void:
		if card == null or card.get("definition") == null:
			return
		var per: Dictionary = cards_played[side]
		var id: String = String(card.definition.id)
		per[id] = int(per.get(id, 0)) + 1
	mm.special_played.connect(func(card: Variant, _r: Dictionary) -> void:
		var side: bool = bool(card.controller_is_player)
		var per: Dictionary = turn_specials[side]
		per[mm.current_turn] = int(per.get(mm.current_turn, 0)) + 1
		count_play.call(side, card))
	mm.creature_spawned.connect(func(card: Variant, _row: Variant, _slot: Variant) -> void:
		count_play.call(bool(card.controller_is_player), card))
	mm.gear_equipped.connect(func(creature: Variant, gear: Variant) -> void:
		count_play.call(bool(creature.controller_is_player), gear))
	mm.creature_killed.connect(func(card: Variant) -> void:
		var per: Dictionary = turn_kills[bool(card.controller_is_player)]
		per[mm.current_turn] = int(per.get(mm.current_turn, 0)) + 1)

	var result: Array[String] = [""]
	mm.match_ended.connect(func(r: String) -> void: result[0] = r)
	mm.start_match()

	# The engine ends a match that passes TCG_MAX_TURNS as "defeat"; current_turn is the only way
	# to tell that apart from a real HP loss.
	var timeout: bool = mm.current_turn > TCGConst.TCG_MAX_TURNS
	var player_won: bool = result[0] == "victory"
	var outcome: Dictionary = {
		"player_won": player_won,
		"timeout": timeout,
		"turns": mm.current_turn,
		"player_hp": mm.board_state.get_hp(true),
		"opponent_hp": mm.board_state.get_hp(false),
		"stats": mm.get_match_stats(),
		"flow": _extract_flow(mm, player_won, turn_specials, turn_kills),
	}
	if _match_log_file != null:
		outcome["timeline_p1"] = _compact_timeline(mm.stats.player_board_timeline)
		outcome["timeline_p2"] = _compact_timeline(mm.stats.opponent_board_timeline)
		outcome["cards_p1"] = cards_played[true]
		outcome["cards_p2"] = cards_played[false]
	if dump_events:
		outcome["events"] = _json_safe(mm.get_combat_events())
	mm.free()
	return outcome


func _personality(mode: int, id: StringName, tier: int, features_spec: String) -> Resource:
	var p: Resource = _ai_personality_script.new()
	p.mode = mode
	p.difficulty_tier = tier
	p.personality_id = id
	p.ai_features = _features_list(features_spec)
	return p


## Parses a --features-pN spec into the AIPersonality.ai_features list: "all" (every feature on,
## the shipped default), "none" (the pre-feature baseline AI), or an explicit comma list.
func _features_list(spec: String) -> PackedStringArray:
	match spec:
		"all":
			return PackedStringArray(["all"])
		"none", "":
			return PackedStringArray()
		_:
			return spec.split(",", false)


# ---------------------------------------------------------------------------
# Flow telemetry — when was the match actually decided, and what decided it
# ---------------------------------------------------------------------------

## Board-sample value on the shared threat scale (AIEvaluator's weights): attack double, bodies
## triple, HP/shield at par, face HP at half. One number per side per sampled turn.
func _sample_value(s: Dictionary) -> float:
	return 2.0 * float(s.get("atk", 0)) + float(s.get("hp", 0)) + float(s.get("shield", 0)) \
		+ 3.0 * float(s.get("count", 0)) + 0.5 * float(s.get("face_hp", 0))


## Winner-perspective deficit large enough to call the win a comeback. On the _sample_value scale
## one modest body is worth ~10 (2·atk + hp + shield + 3), so 25 means the winner was down two-plus
## bodies' worth of board+face at some point — trailing by a single trade does not qualify.
const COMEBACK_DEFICIT: float = 25.0
## Bins of the winner-perspective advantage curve (0% .. 100% of match length inclusive).
const FLOW_CURVE_BINS: int = 11

## Per-match flow features, all derived from the per-turn board timeline (TCGMatchStats) plus the
## per-turn special/kill counters observed above. Timeout matches still produce a dict, but the
## caller only folds decided ones into the aggregate.
func _extract_flow(mm: Node, player_won: bool, turn_specials: Dictionary, turn_kills: Dictionary) -> Dictionary:
	var tl_p: Array = mm.stats.player_board_timeline
	var tl_o: Array = mm.stats.opponent_board_timeline
	var n: int = mini(tl_p.size(), tl_o.size())
	var wsign: float = 1.0 if player_won else -1.0
	var wadv: Array[float] = []
	for i: int in range(n):
		wadv.append((_sample_value(tl_p[i]) - _sample_value(tl_o[i])) * wsign)

	# Lead changes: sign flips of the advantage across the samples, zeros carried through.
	var lead_changes: int = 0
	var last_sign: int = 0
	for v: float in wadv:
		var s: int = 1 if v > 0.0 else (-1 if v < 0.0 else 0)
		if s != 0:
			if last_sign != 0 and s != last_sign:
				lead_changes += 1
			last_sign = s

	# Decisive sample: the start of the winner's FINAL uninterrupted positive run — "from here the
	# winner never gave the lead back", i.e. where the steamroll began.
	var decisive_idx: int = maxi(n - 1, 0)
	for j: int in range(n - 1, -1, -1):
		if wadv[j] > 0.0:
			decisive_idx = j
		else:
			break

	var max_deficit: float = 0.0
	for v: float in wadv:
		max_deficit = maxf(max_deficit, -v)

	# Winner-perspective advantage curve resampled to FLOW_CURVE_BINS points over the match.
	var curve: Array[float] = []
	for b: int in range(FLOW_CURVE_BINS):
		var idx: int = 0 if n <= 1 else roundi(float(b) / float(FLOW_CURVE_BINS - 1) * float(n - 1))
		curve.append(wadv[idx] if idx < n else 0.0)

	# First blood: earliest turn either side lost a body, and whether the eventual winner drew it.
	var first_blood_turn: int = 0
	var first_blood_by_winner: bool = false
	for side: bool in [true, false]:
		for turn: Variant in turn_kills[side]:
			if first_blood_turn == 0 or int(turn) < first_blood_turn:
				first_blood_turn = int(turn)
				# `side` is the VICTIM's side; the killer is the other one.
				first_blood_by_winner = (not side) == player_won

	# Volley features per seat: multi-special turns and what they killed. A "wipe volley" is a turn
	# with 2+ own specials and 3+ enemy deaths — the saved-up AoE alpha strike. The victim's
	# ATTACK-stance fraction is read off their board sample at the START of that turn, which is
	# what tells a punished overextension from an ordinary trade.
	var out: Dictionary = {
		"n_samples": n,
		"decisive_idx": decisive_idx,
		"decisive_frac": (float(decisive_idx) / float(n - 1)) if n > 1 else 0.0,
		"lead_changes": lead_changes,
		"max_deficit": max_deficit,
		"comeback": max_deficit >= COMEBACK_DEFICIT,
		"curve": curve,
		"first_blood_turn": first_blood_turn,
		"first_blood_by_winner": first_blood_by_winner,
	}
	for side: bool in [true, false]:
		var prefix: String = "p1_" if side else "p2_"
		var casts: Dictionary = turn_specials[side]
		var enemy_deaths: Dictionary = turn_kills[not side]
		var victim_tl: Array = tl_o if side else tl_p
		var max_specials: int = 0
		var volley_turns: int = 0
		var volley_kills: int = 0
		var wipe_volleys: int = 0
		var wipe_victim_atk_frac: float = 0.0
		var wipe_victim_atk_n: int = 0
		for turn: Variant in casts:
			var c: int = int(casts[turn])
			max_specials = maxi(max_specials, c)
			if c < 2:
				continue
			volley_turns += 1
			var deaths: int = int(enemy_deaths.get(turn, 0))
			volley_kills += deaths
			if deaths >= 3:
				wipe_volleys += 1
				var sample_idx: int = int(turn) - 1
				if sample_idx >= 0 and sample_idx < victim_tl.size():
					var vs: Dictionary = victim_tl[sample_idx]
					if int(vs.get("count", 0)) > 0:
						wipe_victim_atk_frac += float(vs.get("atk_stance", 0)) / float(vs.get("count", 0))
						wipe_victim_atk_n += 1
		out[prefix + "max_specials"] = max_specials
		out[prefix + "volley_turns"] = volley_turns
		out[prefix + "volley_kills"] = volley_kills
		out[prefix + "wipe_volleys"] = wipe_volleys
		out[prefix + "wipe_victim_atk_frac"] = wipe_victim_atk_frac
		out[prefix + "wipe_victim_atk_n"] = wipe_victim_atk_n
		# Mean ATTACK-stance occupancy across the side's samples (bodies permitting).
		var own_tl: Array = tl_p if side else tl_o
		var occ_sum: float = 0.0
		var occ_n: int = 0
		for s: Variant in own_tl:
			if int(s.get("count", 0)) > 0:
				occ_sum += float(s.get("atk_stance", 0)) / float(s.get("count", 0))
				occ_n += 1
		out[prefix + "atk_occupancy"] = (occ_sum / float(occ_n)) if occ_n > 0 else 0.0
	return out


## Fresh per-pair flow aggregate. Everything is a plain sum plus its own count, so the Python side
## derives means without needing per-match rows.
func _new_flow_agg() -> Dictionary:
	var curve_sum: Array[float] = []
	curve_sum.resize(FLOW_CURVE_BINS)
	curve_sum.fill(0.0)
	return {
		"n": 0, "p1_wins": 0,
		"decisive_frac_sum": 0.0, "decisive_idx_sum": 0.0, "samples_sum": 0.0,
		# Winner-oriented sums split by WHICH seat won, so per-deck "how do I win" profiles can be
		# derived from pair aggregates alone (no match log needed).
		"decisive_frac_w1_sum": 0.0, "decisive_frac_w2_sum": 0.0,
		"comebacks_w1": 0, "comebacks_w2": 0,
		"max_deficit_w1_sum": 0.0, "max_deficit_w2_sum": 0.0,
		"lead_changes_sum": 0.0, "comebacks": 0, "max_deficit_sum": 0.0,
		"first_blood_by_winner": 0, "first_blood_turn_sum": 0.0, "first_blood_n": 0,
		"curve_sum": curve_sum,
		"p1_max_specials_sum": 0.0, "p2_max_specials_sum": 0.0,
		"p1_volley_turns_sum": 0.0, "p2_volley_turns_sum": 0.0,
		"p1_volley_kills": 0, "p2_volley_kills": 0,
		"p1_wipe_volleys": 0, "p2_wipe_volleys": 0,
		"wipe_victim_atk_frac_sum": 0.0, "wipe_victim_atk_n": 0,
		"p1_atk_occupancy_sum": 0.0, "p2_atk_occupancy_sum": 0.0,
		"winner_volley_turns_sum": 0.0, "loser_volley_turns_sum": 0.0,
	}


## Folds one decided match's flow features into the pair aggregate.
func _fold_flow(agg: Dictionary, flow: Dictionary, player_won: bool) -> void:
	agg["n"] = int(agg["n"]) + 1
	if player_won:
		agg["p1_wins"] = int(agg["p1_wins"]) + 1
	agg["decisive_frac_sum"] = float(agg["decisive_frac_sum"]) + float(flow["decisive_frac"])
	agg["decisive_idx_sum"] = float(agg["decisive_idx_sum"]) + float(flow["decisive_idx"])
	agg["samples_sum"] = float(agg["samples_sum"]) + float(flow["n_samples"])
	agg["lead_changes_sum"] = float(agg["lead_changes_sum"]) + float(flow["lead_changes"])
	var w: String = "w1" if player_won else "w2"
	agg["decisive_frac_" + w + "_sum"] = float(agg["decisive_frac_" + w + "_sum"]) + float(flow["decisive_frac"])
	agg["max_deficit_" + w + "_sum"] = float(agg["max_deficit_" + w + "_sum"]) + float(flow["max_deficit"])
	if bool(flow["comeback"]):
		agg["comebacks"] = int(agg["comebacks"]) + 1
		agg["comebacks_" + w] = int(agg["comebacks_" + w]) + 1
	agg["max_deficit_sum"] = float(agg["max_deficit_sum"]) + float(flow["max_deficit"])
	if int(flow["first_blood_turn"]) > 0:
		agg["first_blood_n"] = int(agg["first_blood_n"]) + 1
		agg["first_blood_turn_sum"] = float(agg["first_blood_turn_sum"]) + float(flow["first_blood_turn"])
		if bool(flow["first_blood_by_winner"]):
			agg["first_blood_by_winner"] = int(agg["first_blood_by_winner"]) + 1
	var curve_sum: Array = agg["curve_sum"]
	var curve: Array = flow["curve"]
	for b: int in range(mini(curve_sum.size(), curve.size())):
		curve_sum[b] = float(curve_sum[b]) + float(curve[b])
	for prefix: String in ["p1_", "p2_"]:
		agg[prefix + "max_specials_sum"] = float(agg[prefix + "max_specials_sum"]) + float(flow[prefix + "max_specials"])
		agg[prefix + "volley_turns_sum"] = float(agg[prefix + "volley_turns_sum"]) + float(flow[prefix + "volley_turns"])
		agg[prefix + "volley_kills"] = int(agg[prefix + "volley_kills"]) + int(flow[prefix + "volley_kills"])
		agg[prefix + "wipe_volleys"] = int(agg[prefix + "wipe_volleys"]) + int(flow[prefix + "wipe_volleys"])
		agg[prefix + "atk_occupancy_sum"] = float(agg[prefix + "atk_occupancy_sum"]) + float(flow[prefix + "atk_occupancy"])
		agg["wipe_victim_atk_frac_sum"] = float(agg["wipe_victim_atk_frac_sum"]) + float(flow[prefix + "wipe_victim_atk_frac"])
		agg["wipe_victim_atk_n"] = int(agg["wipe_victim_atk_n"]) + int(flow[prefix + "wipe_victim_atk_n"])
	var winner_prefix: String = "p1_" if player_won else "p2_"
	var loser_prefix: String = "p2_" if player_won else "p1_"
	agg["winner_volley_turns_sum"] = float(agg["winner_volley_turns_sum"]) + float(flow[winner_prefix + "volley_turns"])
	agg["loser_volley_turns_sum"] = float(agg["loser_volley_turns_sum"]) + float(flow[loser_prefix + "volley_turns"])


## Board timeline as compact per-sample arrays for the match-log corpus:
## [atk, hp, shield, count, atk_stance, face_hp].
func _compact_timeline(timeline: Array) -> Array:
	var out: Array = []
	for s: Variant in timeline:
		out.append([int(s.get("atk", 0)), int(s.get("hp", 0)), int(s.get("shield", 0)),
			int(s.get("count", 0)), int(s.get("atk_stance", 0)), int(s.get("face_hp", 0))])
	return out


## Recursively converts a Variant into something JSON.stringify handles losslessly: StringNames
## become Strings, card instances become their card id, other Objects their string form. The
## CombatEvent overflow `data` payloads carry raw resolver dicts, which can hold live instances.
## (Duck-typed on purpose — naming TCGCardInstance here would put it in this tool's compile chain.)
func _json_safe(v: Variant) -> Variant:
	match typeof(v):
		TYPE_DICTIONARY:
			var d: Dictionary = {}
			for key: Variant in v:
				d[str(key)] = _json_safe(v[key])
			return d
		TYPE_ARRAY:
			var a: Array = []
			for item: Variant in v:
				a.append(_json_safe(item))
			return a
		TYPE_STRING_NAME:
			return String(v)
		TYPE_OBJECT:
			if v == null:
				return null
			var def: Variant = v.get("definition")
			if def != null:
				var id: Variant = def.get("id")
				if id != null:
					return String(id)
			return str(v)
		_:
			return v


## Opens a shard-suffixed JSONL log ("out/ml.jsonl" -> "out/ml.s3.jsonl" on shard 3), creating the
## directory as needed.
func _open_shard_log(path: String) -> FileAccess:
	var suffixed: String = "%s.s%d.%s" % [path.get_basename(), _shard, path.get_extension()]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(suffixed.get_base_dir()))
	var f: FileAccess = FileAccess.open(suffixed, FileAccess.WRITE)
	if f == null:
		printerr("sim_matches: cannot write %s" % suffixed)
	return f


## Adds every numeric leaf of `src` into `dst`, recursing through nested dictionaries. Used to fold
## each match's TCGMatchStats.to_dict() into a per-pair total without naming all 27 keys.
func _accumulate(dst: Dictionary, src: Dictionary) -> void:
	for key: Variant in src:
		var value: Variant = src[key]
		var skey: String = str(key)
		match typeof(value):
			TYPE_INT, TYPE_FLOAT:
				dst[skey] = float(dst.get(skey, 0.0)) + float(value)
			TYPE_DICTIONARY:
				if not dst.has(skey):
					dst[skey] = {}
				_accumulate(dst[skey], value)


# ---------------------------------------------------------------------------
# Self-test
# ---------------------------------------------------------------------------

## Mirror matches are the load-bearing check on the side-aware AI: a deck played against ITSELF by
## the same AI on both seats must win about half the time. A significant deviation means the
## player-seat plumbing is biased, and every other number the simulator produces is suspect.
## Returns true when every check passes.
func _report_selftest(rows: Array[Dictionary], legality: Array[Dictionary], decks: Array[DeckDefinition]) -> bool:
	var ok: bool = true
	print("\n--- self-test ---")

	if not _check_no_player_ai_regression(decks):
		ok = false

	for entry: Dictionary in legality:
		if not entry["valid"]:
			ok = false
			print("  FAIL legality: %s -> %s" % [entry["deck"], entry["errors"]])
	print("  legality: %d decks checked" % legality.size())

	var total_games: int = 0
	var total_timeouts: int = 0
	for row: Dictionary in rows:
		total_games += int(row["games"])
		total_timeouts += int(row["timeouts"])
		var decided: int = int(row["player_wins"]) + int(row["opponent_wins"])
		if decided < 30:
			print("  SKIP mirror %s — only %d decided games" % [row["player_deck"], decided])
			continue
		var rate: float = float(row["player_wins"]) / float(decided)
		var ci: Array = _wilson(int(row["player_wins"]), decided)
		var balanced: bool = ci[0] <= 0.5 and ci[1] >= 0.5
		if not balanced:
			ok = false
		print("  %s mirror %-30s %.3f  95%% CI [%.3f, %.3f]  n=%d" % [
			"PASS" if balanced else "FAIL", row["player_deck"], rate, ci[0], ci[1], decided])

	var timeout_rate: float = float(total_timeouts) / float(maxi(total_games, 1))
	# Above this the win rates would be describing the turn-limit rule more than the decks.
	var timeout_ok: bool = timeout_rate <= 0.10
	if not timeout_ok:
		ok = false
	print("  %s timeout rate %.3f (%d/%d)" % [
		"PASS" if timeout_ok else "FAIL", timeout_rate, total_timeouts, total_games])
	print("--- self-test %s ---" % ("PASSED" if ok else "FAILED"))
	return ok


## Regression guard on the side-aware AI change: with player_ai left null, the player seat must
## still be UI-driven. Concretely, a match started with no player-seat AI has to STOP and wait —
## either at the player's PLAY phase or at their COMBAT phase — instead of resolving itself. If
## this ever completes a match on its own, the player branch has been rerouted through the AI and
## single-player would be playing itself.
func _check_no_player_ai_regression(decks: Array[DeckDefinition]) -> bool:
	var mm: Node = _match_manager_script.new()
	mm.ai_action_delay = 0.0
	mm.turn_time_limit = 0.0
	mm.setup_match(decks[0], decks[0],
		_personality(0, &"sim_regression", _tier, _features_p2),
		[CoreEnums.Season.S25], false, 12345, false)
	# player_ai deliberately left null — this is the shipped single-player configuration.
	var ended: Array[bool] = [false]
	mm.match_ended.connect(func(_r: String) -> void: ended[0] = true)
	mm.start_match()
	var in_progress: int = _match_manager_script.MatchState.IN_PROGRESS
	var waiting: bool = not ended[0] and mm.match_state == in_progress
	var phase: int = mm.current_phase
	mm.free()
	var pass_check: bool = waiting
	print("  %s player_ai==null still waits for the UI (state IN_PROGRESS, phase %d)" % [
		"PASS" if pass_check else "FAIL", phase])
	return pass_check


## Wilson score interval at 95% — an honest error bar on a win rate, and well behaved at the small
## per-pair sample sizes and near-0/near-1 rates where the normal approximation falls apart.
func _wilson(successes: int, n: int) -> Array:
	if n <= 0:
		return [0.0, 1.0]
	var z: float = 1.959964
	var p: float = float(successes) / float(n)
	var denom: float = 1.0 + z * z / float(n)
	var centre: float = (p + z * z / (2.0 * float(n))) / denom
	var margin: float = z * sqrt(p * (1.0 - p) / float(n) + z * z / (4.0 * float(n) * float(n))) / denom
	return [maxf(0.0, centre - margin), minf(1.0, centre + margin)]


func _write_json(path: String, payload: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		printerr("sim_matches: cannot write %s" % path)
		quit(1)
		return
	f.store_string(JSON.stringify(payload, "  "))
	f.close()
