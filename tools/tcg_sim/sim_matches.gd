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
var _deck_mode: int = TCGConst.DeckMode.STANDARD
var _mirror_only: bool = false
var _selftest: bool = false
var _progress: bool = false
var _filter_decks: PackedStringArray = PackedStringArray()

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

	var decks: Array[DeckDefinition] = _load_decks(_deck_dir)
	if decks.is_empty():
		printerr("sim_matches: no decks in %s" % _deck_dir)
		quit(1)
		return

	var legality: Array[Dictionary] = _check_legality(decks)
	# Each pair is (deck_i, deck_j, full_grid_index). The full-grid index seeds the pair's matches,
	# so it must survive filtering — sharding balances load over LIST POSITION instead.
	var pairs: Array[Vector3i] = _build_pairs(decks.size())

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

	for game: int in range(_games):
		var player_mode: int = modes[rng.randi() % modes.size()]
		var opponent_mode: int = modes[rng.randi() % modes.size()]
		# Non-zero: setup_match treats 0 as "leave the global RNG alone".
		var match_seed: int = 1 + absi(hash([_base_seed, pair_index, game]))
		var outcome: Dictionary = _play_match(
			player_deck, opponent_deck, player_mode, opponent_mode, match_seed)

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
		var mode_key: String = "%d_%d" % [player_mode, opponent_mode]
		mode_pairs[mode_key] = int(mode_pairs.get(mode_key, 0)) + (1 if outcome["player_won"] else 0)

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
	}


## Plays one match to completion and returns its outcome. The manager is deliberately NOT added to
## the tree (see the file header) so the whole match resolves inside start_match().
func _play_match(
	player_deck: DeckDefinition,
	opponent_deck: DeckDefinition,
	player_mode: int,
	opponent_mode: int,
	match_seed: int
) -> Dictionary:
	var mm: Node = _match_manager_script.new()
	mm.ai_action_delay = 0.0
	mm.turn_time_limit = 0.0

	mm.setup_match(
		player_deck, opponent_deck, _personality(opponent_mode, &"sim_opponent"),
		[CoreEnums.Season.S25], false, match_seed, false)

	# board_state only exists after setup_match, so the player-seat AI is wired up here.
	mm.player_ai = _ai_controller_script.new()
	mm.player_ai.setup(_personality(player_mode, &"sim_player"), mm.board_state, true)

	var result: Array[String] = [""]
	mm.match_ended.connect(func(r: String) -> void: result[0] = r)
	mm.start_match()

	# The engine ends a match that passes TCG_MAX_TURNS as "defeat"; current_turn is the only way
	# to tell that apart from a real HP loss.
	var timeout: bool = mm.current_turn > TCGConst.TCG_MAX_TURNS
	var outcome: Dictionary = {
		"player_won": result[0] == "victory",
		"timeout": timeout,
		"turns": mm.current_turn,
		"player_hp": mm.board_state.get_hp(true),
		"opponent_hp": mm.board_state.get_hp(false),
		"stats": mm.get_match_stats(),
	}
	mm.free()
	return outcome


func _personality(mode: int, id: StringName) -> Resource:
	var p: Resource = _ai_personality_script.new()
	p.mode = mode
	p.difficulty_tier = _tier
	p.personality_id = id
	return p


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
	mm.setup_match(decks[0], decks[0], _personality(0, &"sim_regression"),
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
