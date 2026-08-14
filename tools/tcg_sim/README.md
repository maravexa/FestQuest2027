# `tools/tcg_sim` — Icons TCG balance tooling

Two headless Godot tools and one merge script. Together they answer "is this set of decks
balanced, and if not, which lever moves it" with numbers instead of impressions.

| File | What it does |
|------|--------------|
| `deck_stats.gd` | Static analysis. Resolves a folder of `DeckDefinition` decks through the real `CardDatabase` and emits every extractable per-deck metric plus cross-deck ranks and z-scores. The per-deck formulas (and the keyword-tech bucket lists) live in the shared in-game engine `icons_tcg/scripts/stats/tcg_deck_metrics.gd` (`TCGDeckMetrics`) — the same class the deck builder's pillar strip, Deck Stats tab, and card summary compute from — so edit formulas THERE, and the audit + live UI stay in lockstep. |
| `sim_matches.gd` | Empirical analysis. Plays real AI-vs-AI matches through the shipped `TCGMatchManager` and records outcomes plus full `TCGMatchStats` telemetry. |
| `merge_results.py` | Folds the sharded sim output into seat-combined matchups, per-deck and per-faction win rates with Wilson intervals. |

Output lands in `tools/tcg_sim/out/` (git-ignored).

## Running

```bash
# 1. Static metrics for the S25 Exotic tier
godot --headless --script tools/tcg_sim/deck_stats.gd

# 2. Validate the simulator BEFORE trusting any sweep (see "Validation" below)
godot --headless --script tools/tcg_sim/sim_matches.gd -- \
    --selftest --games=400 --out=res://tools/tcg_sim/out/selftest.json

# 3. Full 18x18 sweep, 8 parallel shards
for i in 0 1 2 3 4 5 6 7; do
  godot --headless --script tools/tcg_sim/sim_matches.gd -- \
      --games=400 --seed=20250 --shard=$i --shards=8 \
      --out=res://tools/tcg_sim/out/results_$i.json &
done; wait

# 4. Merge and summarise
python3 tools/tcg_sim/merge_results.py
```

A match costs roughly **18 ms**, so the full 324-ordered-pair × 400-game sweep (129,600 matches)
is about 5 minutes across 8 cores.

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
