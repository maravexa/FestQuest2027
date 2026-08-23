# `tools/tcg_sim` — Icons TCG balance tooling

Two headless Godot tools and three Python scripts. Together they answer "is this set of decks
balanced, and if not, which lever moves it" with numbers instead of impressions.

| File | What it does |
|------|--------------|
| `deck_stats.gd` | Static analysis. Resolves a folder of `DeckDefinition` decks through the real `CardDatabase` and emits every extractable per-deck metric plus cross-deck ranks and z-scores. The per-deck formulas (and the keyword-tech bucket lists) live in the shared in-game engine `icons_tcg/scripts/stats/tcg_deck_metrics.gd` (`TCGDeckMetrics`) — the same class the deck builder's pillar strip, Deck Stats tab, and card summary compute from — so edit formulas THERE, and the audit + live UI stay in lockstep. |
| `sim_matches.gd` | Empirical analysis. Plays real AI-vs-AI matches through the shipped `TCGMatchManager` and records outcomes plus full `TCGMatchStats` telemetry. |
| `merge_results.py` | Folds the sharded sim output into seat-combined matchups, per-deck and per-faction win rates with Wilson intervals. |
| `run_experiment.py` | Hypothesis runner: sweeps a baseline plus N variants in one session. Each variant is a set of guarded find/replace patches (constants, keyword code, card `.tres`, deck lists) applied to the tree, swept at the shared seed, and ALWAYS restored. `experiments/example_experiment.json` is the spec template. |
| `compare_experiments.py` | The per-variant delta report: exact moved-cell attribution (unmoved cells are bit-identical), per-deck deltas with two-proportion z-tests, guild rollups, band/spread/SD headlines, largest cell swings. |
| `composition_audit.py` | Classifies every S25 gear and Special into a category (multi-target / splash / tempo / friendly-buff; offense / defense / utility gear) by reading `SpecialResolver` and the card `.tres` files, then counts them per deck. This is the *what is in the decks* half of a balance question. |
| `outlier_cards.py` | Attributes lopsided matchups to the cards that actually DIFFER between the two decks. This is the *which card is doing it* half. |

Output lands in `tools/tcg_sim/out/` (git-ignored).

The `xl/` subfolder holds the DeckXL generation + analysis tooling (the 183 XL decks and the
XL sweeps of `docs/XL_SWEEP_0.5.0.md`) — see `xl/README.md`.

## Running

```bash
# 1. Static metrics for the S25 Exotic tier
godot --headless --script tools/tcg_sim/deck_stats.gd

# 2. Validate the simulator BEFORE trusting any sweep (see "Validation" below)
godot --headless --script tools/tcg_sim/sim_matches.gd -- \
    --selftest --games=400 --out=res://tools/tcg_sim/out/selftest.json

# 3. Full 18x18 sweep, 16 parallel shards (write each round into its own out/ subdirectory)
for i in $(seq 0 15); do
  godot --headless --script tools/tcg_sim/sim_matches.gd -- \
      --games=400 --seed=20250 --shard=$i --shards=16 \
      --out=res://tools/tcg_sim/out/results_$i.json &
done; wait

# 4. Merge and summarise
python3 tools/tcg_sim/merge_results.py
```

A match costs roughly **39 ms** sweep-average (measured 2026-08-16 after two optimization
passes — it was ~197 ms at round 24), so the full 324-ordered-pair × 400-game sweep
(129,600 matches) is about 5–6 minutes across 16 shards. If sweeps creep slower again,
profile before shrinking them: the cost history is `refresh_all_auras()` and the
printed-keyword scans dominating the combat loop (see `docs/0.5_BALANCE_AUDIT.md` §4).

### The parse verifier does NOT gate this

`godot --headless tools/verify_scripts_parse.tscn` is a SCENE, so the autoloads exist by the time it
loads anything — a runtime `Constants.foo()` call added to a script in this tool's compile-time
dependency chain (`CardDefinition`, `DeckDefinition`, `CardAbility`, …) passes it and the in-editor
game, then fails HERE with `Compile Error: Identifier not found: Constants`.

**The failure is silent in the worst way.** The sim still writes its result files; every match is
decided by the fallback path, so every deck converges toward 50% and the sweep looks merely
*uninteresting* rather than broken (spread collapsing to ~2 points and every variant coming back
byte-identical is the signature). Caught once in round 34.

Cheap gate before trusting any sweep — it takes under a second:

```bash
godot --headless --script tools/tcg_sim/sim_matches.gd -- --games=2 --shard=0 --shards=16 \
    --out=res://tools/tcg_sim/out/probe.json 2>&1 | grep -iE "Compile Error|Identifier not found"
```

Silence means it compiled. The fix in a shared type is to `preload()` the constants script directly
rather than reaching through the autoload — see the note at the top of `shared/types/card_definition.gd`.

## Determinism & subsets (the basis of all attribution)

Every pair's matches derive from `hash([--seed, full_grid_pair_index])` — never from run-wide
RNG state — so a pair's results are identical whatever subset of the grid a process runs.
Consequences you can lean on:

- `--shards=K` never changes results, only how they are split across files.
- `--filter-decks=A,B` plays only pairs touching the named decks (file basenames), at ~2/N of
  full-grid cost, and its cells are bit-identical to the same cells of a full sweep — a cheap
  targeted variant run is directly comparable against a full baseline.
- After any change, cells that differ from baseline were moved by the change, exactly.

(Sweeps from before 2026-08-16 used run-wide RNG whose stream depended on the shard layout;
they are not cell-comparable with new runs. Re-run baselines rather than mixing.)

## Hypothesis testing (`run_experiment.py`)

```bash
cp tools/tcg_sim/experiments/example_experiment.json tools/tcg_sim/experiments/r1.json
# edit r1.json: one variant per hypothesis — a guarded patch set + optional filter_decks
python3 tools/tcg_sim/run_experiment.py tools/tcg_sim/experiments/r1.json
python3 tools/tcg_sim/compare_experiments.py tools/tcg_sim/out/r1
```

Patches are exact find/replace with `expect_count` guards — a stale patch (the constant moved,
the card was reseeded) aborts BEFORE anything runs instead of silently testing the wrong thing.
The tree is restored unconditionally afterwards and the runner verifies `git diff` is unchanged.
Full-grid variants cost one sweep each (~5–6 min); a `filter_decks` variant touching 2 of 18
decks costs ~20% of that. Sequential variants cannot contaminate each other.

## Attributing a matchup to cards (`outlier_cards.py`)

The sweep tells you *that* Magical Music loses 27-73 to Dark Shadows. It does not tell you which
cards are doing it. `outlier_cards.py` works on the **difference between the two deck lists**: the
cards both decks share cannot explain the result, so only the cards unique to one side are
candidates.

```bash
# per-matchup unique-card diff for every matchup past 50%±15pts
python3 tools/tcg_sim/outlier_cards.py out/round20/merged_r20.json --matchups

# per-card swing, restricted to same-guild pairs (the mode that actually isolates)
python3 tools/tcg_sim/outlier_cards.py out/round20/merged_r20.json --within-guild --min-n 2

# what MOVED between two sweeps
python3 tools/tcg_sim/outlier_cards.py out/round20/merged_r20.json --vs out/round19/merged_r19.json
```

**Use `--within-guild`.** Two decks from different guilds differ by 60-80 card copies out of 40
slots — essentially their whole lists — so a cross-guild matchup attributes its result to the entire
deck and the per-card numbers collapse into a guild-strength readout (every Shadow card positive,
every Bards card negative). Same-guild decks share their Icon/minion core and differ by only 12-28
copies, which is where real card isolation lives.

**The per-card swing is confounded and the tool says so.** Cards travel together: a card sitting in
the same list as a genuinely strong card inherits its score, and cards unique to a single deck all
receive the *identical* number (they are mathematically indistinguishable — no matchup separates
them). Read a high swing as "look here", never as "this card is worth +N%". The per-matchup diff
(`--matchups`) is the output with no model in it at all: those really are the only cards that differ.

Point `--decks=` at any deck folder to audit a different tier or season, e.g.
`--decks=res://shared/data/decks/s26/exotic/`.

## Validation — run the self-test before believing a sweep

`--selftest` runs four checks and exits non-zero on failure:

1. **`player_ai == null` regression.** A match started with no player-seat AI must still stop and
   wait for the UI. If it ever finishes on its own, the player branch has been rerouted through
   the AI and single-player would be playing itself.
2. **Mirror balance.** Every deck against itself, both seats played by the same AI, must win about
   half the time — each deck's 95% Wilson interval has to contain 0.5. This is the load-bearing
   check on the side-aware AI: a biased player seat shows up here and nowhere else.
3. **Deck legality.** Every deck passes `DeckDefinition.validate(STANDARD, CardDatabase)`.
4. **Timeout floor.** Under 10% of matches may hit `TCG_MAX_TURNS`.

**Use `--games=400` or more.** At n=60 a mirror's interval is ±0.12 and, with 18 decks tested at
95% confidence, a false failure is more likely than not. At n=400 all 18 pass.

## Design notes

**The manager is never added to the scene tree.** Every `await get_tree().create_timer(...)` in
the AI combat loop is guarded by `is_inside_tree()` — including three unconditional 0.3 s pacing
delays. Kept out of the tree, those are skipped and a whole match resolves synchronously inside
one `start_match()` call. Nothing else in the manager needs the tree: the turn clock is off and
signals work regardless.

**Autoloads are not global identifiers in a `--script` tool.** The tool script *is* the main loop,
so it is compiled before the autoload list is applied. Naming `CardDatabase` (or naming
`TCGMatchManager`, which references it) at compile time fails with "Identifier not found". Both
tools therefore preload the enum tables straight from `autoloads/constants/*.gd`, fetch
`CardDatabase` from the tree, and `load()` engine scripts at run time on frame 2. For the same
reason both do their work from `_process()` rather than `_initialize()` — autoload `_ready()` has
not run on frame 0.

**Both seats are the shipped AI.** `TCGMatchManager.player_ai` (added for this tooling) puts an
`AIController` on the player seat, so the simulator measures the real engine and the real AI
rather than a re-implementation. `player_ai` is null in every shipped path, and check 1 above
guards that.

**Both seat orders are played.** The sweep covers all 324 *ordered* pairs, and `merge_results.py`
combines (i, j) and (j, i) into one matchup, so first-player and seat asymmetry cancel instead of
being assumed to be zero. The merge also reports the overall player-seat win rate as a direct
measurement of that asymmetry.

**Timeouts are a third outcome.** The engine ends a match past `TCG_MAX_TURNS` as `"defeat"` —
an automatic loss for the player seat. Folding that into win rates would silently credit stalled
matches to the opponent seat, so timeouts are excluded from the numerator and reported separately.

**AI configuration matches the bounty board.** Both seats roll a random personality per match at
`difficulty_tier = 2`, the same as `TCGMainController._build_campaign_config()`, so results
describe the opponents players actually face.

## Known limitations

- **Opponent-deck estimation is inert.** `AIController.record_opponent_play()` is only called from
  `request_spawn` (the UI path), so in AI-vs-AI neither estimator is fed. It is symmetric, and only
  affects difficulty tier 3+, but a tier-3/4 sweep would not be measuring that subsystem.
- **Split personalities are untested.** Personalities are generated with
  `is_split_personality = false`, matching Campaign, so `AIPersonalityFSM` never flips. Its
  `BoardCondition.evaluate()` has not been reviewed for side-awareness.
- **`deck_stats.gd` cannot see equipped gear.** Gear-granted RESIST and keywords are not knowable
  before a match, so the static defense profile undercounts them. The simulator does see them.
