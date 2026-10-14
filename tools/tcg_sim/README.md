# `tools/tcg_sim` — Icons TCG balance tooling

Headless Godot tools plus Python orchestration and analysis scripts. Together they answer "is this
set of decks balanced, and if not, which lever moves it" with numbers instead of impressions.

| File | What it does |
|------|--------------|
| `deck_stats.gd` | Static analysis. Resolves a folder of `DeckDefinition` decks through the real `CardDatabase` and emits every extractable per-deck metric plus cross-deck ranks and z-scores. The per-deck formulas (and the keyword-tech bucket lists) live in the shared in-game engine `icons_tcg/scripts/stats/tcg_deck_metrics.gd` (`TCGDeckMetrics`) — the same class the deck builder's pillar strip, Deck Stats tab, and card summary compute from — so edit formulas THERE, and the audit + live UI stay in lockstep. |
| `sim_matches.gd` | Empirical analysis. Plays real AI-vs-AI matches through the shipped `TCGMatchManager`. Telemetry profiles range from outcome-only hypothesis sweeps to full per-turn audit/event collection. Seats are configurable independently with `--tier-p1/--tier-p2` and `--features-p1/--features-p2`. `--progress-json` emits machine-readable start/progress/done/failure events including rate and ETA. `--match-log=` writes per-match JSONL; `--events-out= --events-sample=K` samples complete `CombatEvent` streams. |
| `tcg_sweep.py` | Primary sweep coordinator. Creates immutable manifests, schedules bounded local or SSH tasks, streams durable progress/ETA, retries and resumes incomplete work, compresses and checksums artifacts, verifies provenance and pair coverage, then invokes the strict merger. |
| `../bench_tcg_phase_timing.gd` | CPU timing probe. Replays one deterministic TCG matchup headlessly and reports setup, full-match, and DRAW / PLAY / END wall-clock timings through the manager's existing `phase_changed` signal. PLAY intentionally remains combined: splitting AI scoring, action application, and combat requires production instrumentation or a script-profiler capture. |
| `merge_results.py` | Strictly validates and folds sharded sim output into seat-combined matchups, per-deck and per-faction win rates with Wilson intervals. Legacy pre-manifest shards require `--allow-legacy`. |
| `analyze_flow.py` | The game-flow report over a sweep's `flow` blocks: per-deck steamroll/comeback/collapse profiles, volley usage, stance occupancy, matchup texture (earliest-decided and grindiest cells), wipe-victim stance. `--ab` reads an asymmetric sweep as a candidate-vs-baseline AI comparison (P1 = candidate): overall + mirror head-to-head strength with CIs, per-deck deltas, and behavioral deltas (did the candidate actually volley/brace more). |
| `analyze_progression.py` | Streams a sweep's `--match-log` corpus plus turn-telemetry shards to measure the retrospective final-lead turn, live leader accuracy by absolute turn and threat-margin band, comeback rates at several deficit depths, lead-change frequency, and survivor-conditioned average board/economy progression. |
| `analyze_keywords.py` | Streams the turn-stamped `kf` timeline into global and per-deck keyword-fire summaries: first-fire turn, winner/loser distribution, pre/post-final-lead timing, and win rate after cumulative fire thresholds. These are experiment leads, not causal estimates. |
| `run_experiment.py` | Hypothesis runner: sweeps a baseline plus N variants in one session. Each variant is a set of guarded find/replace patches (constants, keyword code, card `.tres`, deck lists) applied to the tree, swept at the shared seed, and ALWAYS restored. `experiments/example_experiment.json` is the spec template. |
| `compare_experiments.py` | The per-variant delta report: exact moved-cell attribution (unmoved cells are bit-identical), per-deck deltas with two-proportion z-tests, guild rollups, band/spread/SD headlines, largest cell swings. |
| `composition_audit.py` | Classifies every S25 gear and Special into a category (multi-target / splash / tempo / friendly-buff; offense / defense / utility gear) by reading `SpecialResolver` and the card `.tres` files, then counts them per deck. This is the *what is in the decks* half of a balance question. |
| `mine_cards.py` | Within-matchup card-impact mining over the `--match-log` corpus: per card, win rate when it was actually PLAYED vs when it was not, matchup held fixed (draw variance as the instrument — the complement of `outlier_cards.py`'s list diffing). `--pairs` mines co-play synergy surplus (combos worth more together than apart). Pointers, not verdicts: survivorship inflates every lift (compare against the report's median) and an AI-misplayed card mines low regardless of its ceiling. |
| `outlier_cards.py` | Attributes lopsided matchups to the cards that actually DIFFER between the two decks. This is the *which card is doing it* half. |
| `build_tune_report_data.py` | Folds a BEFORE/AFTER pair of merged sweeps (same seed + tier) into one blob for the tune-report page: per-guild and per-deck win rates with their deltas, per-guild internal spread, and the moved-cell census. `--leak-decks` names the decks the change actually touched, so cells that CANNOT have been moved by it are reported separately as the run's noise floor instead of reading as signal. |
| `report_template.html` | The tune-report page — guild table, then a diverging deck-win-rate chart against the pre-change ghost, then the authored changes-and-suggestions section. Carries no hand-typed numbers: `build_report_html.py --raw --narrative <prose>.json` injects the measured blob at `__DATA__`, so re-running the pipeline re-sources the whole document. |

Output lands in `tools/tcg_sim/out/` (git-ignored).

### Turn telemetry and the “final lead” marker

Every ordinary sweep now stores compact per-turn distributions in each shard's `turn_telemetry`.
For both seats and every absolute game turn, numeric leaves retain their sample count, sum, squared
sum, and exact integer histogram. Lighter `deck_turn_telemetry` keeps the moments without duplicating
histograms for every XL deck. Audit/events profiles also retain `pair_turn_telemetry` inside each
ordered pair, with separate P1/P2 moments and survivor counts (no histograms). This distinct key
avoids double-counting pair samples in the existing shard/deck aggregation paths. This is enough to derive global means, standard deviations, medians,
and arbitrary percentile bands without enabling the much larger per-match log. The measured state is:

- instantaneous face HP/max HP; cumulative board HP/max HP, DMG, SHD, SPD, bodies and ATTACK stance;
- deck, hand, and graveyard sizes plus banked and active-side available spawn points;
- cumulative cards, creatures, and Specials played; damage dealt; and spawn points received;
- match-level SP spent, SP banked at completed turn ends, paid draws, terminal cause, first-mover
  outcome, final face damage, deck-out damage, healing, resistance prevention, and gear equips for
  both seats;
- cumulative pips given/received plus current board pips, split by element;
- cumulative resolved fires for every registered keyword, split by side and keyword; and
- live stance-aware carrier counts for every registered keyword, including gear, grants, and auras.

Samples are taken at the start of every game turn. The active side's spawn-point budget is annotated
at PLAY after upkeep, drains, queued bonuses, and `SP_GAIN` resolve. Element-gain counters measure
new stacks after DRAW-phase decay and attribute emitted hostile stack applications to the opposite
side. Per-match `--match-log` timelines and sampled `--events-out` streams remain the tools for
investigating individual causal sequences.

When `--match-log` is enabled, every row also carries `k1` / `k2` per-match keyword-fire counts and
the compact `kf` fire timeline. Each `kf` entry is
`[turn, side, keyword, source_card_id, target_card_id, occurrence_kind, amount]`, with side `1` for
P1 and `0` for P2. A fire means a mechanic actually resolved; it never counts the engine or AI merely
querying `has_keyword()`. Continuous mechanics have no honest single fire, so their per-turn exposure
is represented separately by `keyword_carriers_active`. This permits outcome analysis by first-fire
turn, cumulative fire threshold, active carrier count, and pre/post-lead-window usage without
inflating counts from AI search.

The old report label **decisive turn** overstated its calculation. The value is the first turn in the
eventual winner's final uninterrupted positive run on the heuristic threat score
`2×DMG + HP + SHD + 3×bodies + 0.5×face HP`. It says “the winner never gave this estimated lead
back”; it does **not** prove that the game was mathematically or strategically decided. Reports call
it **final lead gained**, show the share occurring before turn 10, and use the same definition for
Standard and XL.

For the stronger live question—“if one side leads now, how often do they actually win?”—run:

```bash
python3 tools/tcg_sim/analyze_progression.py \
    'tools/tcg_sim/out/sweeps/<round>/results/*.matches.jsonl.gz' \
    --results 'tools/tcg_sim/out/sweeps/<round>/results/shard-*.json.gz' \
    --out tools/tcg_sim/out/<round>/progression_analysis.json
```

Pass `--rules=res://path/to/preset.tres` to run the same grid under any `TCGMatchRules` resource.
The output metadata embeds both the preset path and its full dictionary, so two balance reports
cannot silently compare different draw, economy, HP, or stance-regeneration rules.
Matches have no turn cap. Failed draws always cost 5 player HP directly, bypassing shields;
legacy `max_turns` and `deckout_damage` overrides cannot change those rules.
The simulator periodically unwinds the synchronous AI turn stack and resumes the same match; this
is an execution safeguard for long games, not a timeout or an added match rule.

Leader accuracy is conditional on games still alive at that turn. Late-turn rates therefore describe
the increasingly unusual long games that survived, rather than the original sweep population.

## Curated season sweep pools

`tcg_sweep.py plan --preset Standard` uses only the 18 S25 Exotic decks.
`--preset XL` uses only the 183 S25 XL decks (including Rainbow).
`--preset XL_AllSeasons` adds the three ready S26 Redfang Armada archetypes to that full XL pool.
`--preset Standard_AllSeasons` uses those 18 Standard decks plus the three ready S26
Redfang Armada archetypes: Blood Frenzy, Gnashing Fangs and Redfang Raiders. Other S26
factions stay excluded until their decks are ready; extend the preset's directory union then.

```bash
python tools/tcg_sim/tcg_sweep.py plan tools/tcg_sim/out/sweeps/<run> \
    --preset Standard_AllSeasons --games 400 --seed 20250 --tier 2
python tools/tcg_sim/tcg_sweep.py run tools/tcg_sim/out/sweeps/<run> --workers 10
```

Generate `deck_stats.json` using the same folder union recorded in `manifest.json`, then
merge and build the report. Keep this report at `reports/deck-balance/standard-allseasons/`
using `build_balance_report.py --out-dir`; the existing `latest/` report retains the S25
Standard and XL datasets. Both report entry pages link to each other. Season selection is
saved in the URL (`?season=S26#decks`) and filters deck/guild rows, rosters, flow and focal
matchup rows. Opponents and win-rate denominators remain the full sweep pool, so S26 can
be compared against S25. Overview totals, aggregate distributions, turn telemetry and XL
retain their original sweep scope, explicitly labeled in the page.

## Repo-local balance report

The current interactive audit is a versioned repository artifact, not a cloud upload:

```bash
# Analysis first: use an existing seat-combined sweep.  This writes structured data before HTML.
python3 tools/tcg_sim/build_balance_report.py \
    --merged tools/tcg_sim/out/<round>/merged.json \
    --flow-dir tools/tcg_sim/out/<round>

# Opens reports/deck-balance/latest/index.html on Linux.
./tools/report open balance
```

To include an already-analyzed XL sweep, first produce its enriched `summary.json` with
`xl/analyze_xl.py` and generate static metrics for the same comma-separated XL deck-folder union
with `deck_stats.gd`. Pass those artifacts as `--xl-summary .../summary.json --xl-stats
.../deck_stats.json`. The report builder only consumes completed analysis and never starts the
long XL sweep itself.

The canonical outputs are `reports/deck-balance/latest/data.json` and
`reports/deck-balance/latest/index.html`. `data.json` is the complete analyzed result; the HTML
embeds that exact structured data solely so it also works when opened directly with `file://`.
The page does presentation, filtering, sorting, and disclosure only — it does not recalculate the
audit. Per-turn state and economy metrics render as turn-indexed mean lines with shaded p10–p90
bands; expandable tables retain the exact mean, SD, median, sample count, and band values. Standard
verbose pages are generated under `reports/deck-balance/latest/decks/` and
`guilds/`. XL has a parallel Overview, Guilds, Decks, Matchups, and Statistics navigation set,
with verbose pages under `reports/deck-balance/latest/xl/decks/` and `xl/guilds/`. Duo deck cells
and charts use smoothly blended faction colors; Rainbow decks use the full faction gradient.
Every generated document uses the shared HTML5 shell in `report_ui.css`: labeled global and
on-page navigation landmarks, a responsive sticky page tree, native collapsible `details`
sections with fullscreen focus controls, keyboard focus treatments, reduced-motion and print
modes, and distinct Standard/XL navigation themes. Fullscreen sections scale their typography,
spacing, charts, tables, statistical columns, and card grids with the available viewport while
using bounded sizes to preserve readable line lengths. Shared interaction and chart primitives live
in `report_ui.js` and are inlined alongside the CSS for local viewing. Entity links use high-
contrast badge backgrounds rather than outlined text. Chart palettes retain faction identity while offsetting repeated categorical
colors for legibility. Distribution charts choose readable equal-width bins from their observed
range and scale their marks to the largest populated bucket;
keyword-heavy breakdowns use vertically stacked horizontal bars so long labels cannot widen the
page. Shadow Legion uses its black-and-white identity with explicit white edge contrast on dark
cells and charts. Confidence estimates use interval plots around the 50% reference; matchup
overview pages use complete guild heatmaps, faction-clustered deck-versus-guild counterplay
matrices, and equal-width histograms; continuous survival curves
use line charts; small part-to-whole sets use donuts; nominal categories use ranked horizontal
bars; and heterogeneous scalar summaries use metric tiles. Sankey and windrose charts are not used
because the audit does not currently serialize conserved node-to-node flows or angular variables.
The renderer inlines the shared assets, so card grids and every other page remain
repository-local and require no network. The builder runs
`validate_balance_report.py` after rendering and checks standard and XL deck, guild,
matchup-record, variant, detail-page, 80-card roster, chart, and local-art counts against the
analyzed data.

Standard matchup tables, deck best/worst entries, verbose deck matchup rows, and Overview's
Major findings link to `matchup.html`. Two guild-grouped deck selectors and a swap control update
the comparison; the URL fragment preserves both selections for sharing, reload, and Back/Forward.
The page embeds `report.matchup_detail` from canonical `data.json` and works through `file://`.
It combines matching ordered-pair shards into outcomes, seat splits, combat/economy rates, flow,
ending causes, and keyword counts. Raw totals and denominators remain visible. Historical timeouts are
excluded from win/flow rates but included in combat averages; mirrors count one population with
A=P1 and B=P2. First-mover outcomes are separate from seating. Missing fields show unavailable.
Pair-level turn trajectories and individual histories are not reconstructed from deck-wide data.
XL enrichment is not currently included.

The matchup observatory leads with adjacent A/B charts sharing a zero baseline, then six
synchronized per-turn scaling plots (board DMG/SHD/HP, bodies, face HP, cumulative damage) and an
explorer for resources, elemental pips, keyword fires/carriers, and sample coverage. Changing the
turn range or shared cursor updates both sides together. Solid A and dashed/hatched B distinguish
decks while colors encode the relevant stat or element; dark elements retain a visible outline.
Both deck rosters include local art, colored base stats, keywords, and complete displayed ability
text. Keyword charts and descriptive tuning leads can filter both rosters to the relevant rules.
Exact values, population SDs, and denominators remain available in collapsed tables.

`matchup_report.py` pools pair moments across seating orders before deriving means and SDs,
including zero exposure for sparse keyword leaves. Schema v2 stores each unordered pair's
trajectories once and marks reversed views, with compact `[turn, mean, sd, n]` points. Mirror
trajectories retain distinct seats and are not doubled. Samples are conditional on games still
running; the UI shades the tail once either side falls below 10% of its initial sample count.
SD is not a confidence interval, and no pair percentile band is fabricated from moments. Older
sweeps without pair moments may show explicitly labeled deck-wide context instead. Tuning leads
highlight selected combat/economy metrics with at least a 15% relative gap between sides; these
are descriptive prompts for controlled tests, not causal or significance claims.

To enrich a historical report while preserving its existing roster/card analysis, use its original
merged sweep and matching provenance-bearing shards, then render and validate normally:

```bash
python3 tools/tcg_sim/matchup_report.py \
    --data reports/deck-balance/latest/data.json \
    --merged tools/tcg_sim/out/sweeps/<round>/merged.json \
    --flow-dir tools/tcg_sim/out/sweeps/<round>
python3 tools/tcg_sim/render_balance_report.py \
    --data reports/deck-balance/latest/data.json \
    --template tools/tcg_sim/balance_report_template.html \
    --deck-template tools/tcg_sim/deck_balance_detail_template.html \
    --guild-template tools/tcg_sim/guild_balance_detail_template.html \
    --out reports/deck-balance/latest/index.html
python3 tools/tcg_sim/validate_balance_report.py \
    --data reports/deck-balance/latest/data.json \
    --html reports/deck-balance/latest/index.html
```

Omit `--flow-dir` for outcome-only details when rich shards are unavailable. Supplied shards must
pass the strict loader and match the merged sweep's configuration/provenance; legacy unverified
shards are not silently accepted for rich comparisons. The ordinary report builder adds the
same comparison data automatically. Narrow regression coverage lives in
`tests/test_matchup_report.py` alongside the existing merger and telemetry/report tests.

When producing a balance report, follow this order: complete analysis, write structured data,
render HTML, validate report completeness, then return the exact `index.html` path in the final
handoff. Keep the generated `reports/deck-balance/latest/` pair committed when reporting a result.

The `xl/` subfolder holds the DeckXL generation + analysis tooling (the 183 XL decks and the
XL sweeps of `docs/XL_SWEEP_0.5.0.md`) — see `xl/README.md`.

## Telemetry profiles

Choose the least expensive profile that answers the question. The selected profile and all run
arguments are part of the immutable config identity, so unlike profiles cannot be mixed.

| Profile | Contents | Intended use |
|---------|----------|--------------|
| `outcomes` | Wins, turns, final HP, AI personality matchup counts, legacy timeout fields | Fast baseline/variant attribution and win-rate sweeps |
| `balance` | Outcomes plus `TCGMatchStats` totals and flow aggregates | Routine balance diagnosis without per-turn distributions |
| `audit` | Balance plus global, per-deck, and per-pair turn telemetry and keyword fires | Full report generation; default for direct simulator compatibility |
| `events` | Audit plus required sampled event corpora | Deep causal/event-sequence investigations |

In a representative 100-match local probe, `outcomes` and `balance` each took about 1.5 seconds
while `audit` took 2.3 seconds. The match loop remains the dominant cost and no further obvious safe
engine hot-path optimization was found; profile selection is the useful speed lever in this pass.

## Running

```bash
# 1. Static metrics for the S25 Exotic tier
godot --headless --script tools/tcg_sim/deck_stats.gd

# 2. Validate the simulator BEFORE trusting any sweep (see "Validation" below).
python3 tools/tcg_sim/tcg_sweep.py plan tools/tcg_sim/out/sweeps/selftest \
    --tasks 1 --selftest --games 400 --telemetry-profile outcomes
python3 tools/tcg_sim/tcg_sweep.py run tools/tcg_sim/out/sweeps/selftest --workers 1
python3 tools/tcg_sim/tcg_sweep.py verify tools/tcg_sim/out/sweeps/selftest

# Optional: CPU phase attribution for one repeatable representative matchup.
godot --headless --script tools/bench_tcg_phase_timing.gd -- \
    --no-mods --games=10 --seed=20250 --out=user://profiling/tcg_phase_timing.json

# 3. Plan once. Tasks are deterministic units; workers are concurrent Godot processes.
python3 tools/tcg_sim/tcg_sweep.py plan tools/tcg_sim/out/sweeps/round-1 \
    --tasks 64 --games 400 --seed 20250 --telemetry-profile audit

# 4. Run locally, inspect from another shell or agent, and resume after interruption if needed.
python3 tools/tcg_sim/tcg_sweep.py run tools/tcg_sim/out/sweeps/round-1 --workers 16
python3 tools/tcg_sim/tcg_sweep.py status tools/tcg_sim/out/sweeps/round-1
python3 tools/tcg_sim/tcg_sweep.py resume tools/tcg_sim/out/sweeps/round-1 --workers 16

# 5. Verify checksums/provenance/coverage, then merge.
python3 tools/tcg_sim/tcg_sweep.py verify tools/tcg_sim/out/sweeps/round-1
python3 tools/tcg_sim/tcg_sweep.py merge tools/tcg_sim/out/sweeps/round-1
```

The summary merger discards unused per-pair turn distributions as each shard is read, so full
XL grids do not retain all detailed telemetry in memory. Original artifacts remain intact;
the matchup observatory still loads their full telemetry. A failed merge can be retried with
`tcg_sweep.py merge <run-dir>` without rerunning games.
Deck indices and names come from simulation rows, never the static-stat array order; XL folder
unions and static analysis may sort decks differently. Static stats supply faction lookup by name.

The coordinator writes `manifest.json` once, updates `status.json` atomically, and stores gzip
artifacts plus SHA-256 sidecars under `results/`. Each Godot process also has its own log. Progress
events report completed/total matches, EWMA matches per second, current pair, elapsed time, and ETA;
the coordinator folds those into a run-wide status without scraping human log prose.

For several synchronized SSH nodes, copy `hosts.example.json`, edit the paths/slot counts, and pass
it to both run and preflight verification:

```bash
python3 tools/tcg_sim/tcg_sweep.py run tools/tcg_sim/out/sweeps/round-1 \
    --inventory tools/tcg_sim/hosts.json --workers 32
python3 tools/tcg_sim/tcg_sweep.py verify tools/tcg_sim/out/sweeps/round-1 \
    --inventory tools/tcg_sim/hosts.json
```

Every participating checkout must remain unchanged for the run and match the manifest's Git
revision, relevant-content fingerprint, Godot version, and Godot executable checksum. Configure
non-default SSH ports in SSH config or use the inventory's separate `ssh_args` and `scp_args` lists.
Remote workers execute the same manifest/task protocol as local workers; only transport differs.
Temporary source-patch experiments remain local because applying a variant to independent live
remote checkouts is deliberately unsupported.

### The tune report (before/after HTML)

Answering "what did this change do" needs TWO sweeps at the same seed and tier — one on the tree
before the change, one after — because determinism makes an unchanged cell bit-identical and that is
what turns the comparison into a census rather than an estimate. Stash the edit, sweep, restore it,
sweep again:

```bash
# BEFORE — with the change reverted (keep a copy of the edited files first, and verify
# `git diff` comes back byte-identical after you restore them)
... sweep into out/<round>_base/ ... && python3 tools/tcg_sim/merge_results.py \
    --glob 'tools/tcg_sim/out/<round>_base/results_*.json' \
    --out tools/tcg_sim/out/<round>_base/merged.json --allow-legacy

# AFTER — same seed, same tier, change reapplied → out/<round>/merged.json

python3 tools/tcg_sim/build_tune_report_data.py \
    --base tools/tcg_sim/out/<round>_base/merged.json \
    --after tools/tcg_sim/out/<round>/merged.json \
    --leak-decks "EXOTIC - Deck A,EXOTIC - Deck B" \
    --title "What this round changed" \
    --out tools/tcg_sim/out/<round>/tune_report.json

python3 tools/tcg_sim/build_report_html.py --raw \
    --template tools/tcg_sim/report_template.html \
    --data tools/tcg_sim/out/<round>/tune_report.json \
    --narrative tools/tcg_sim/out/<round>/narrative.json \
    --out <somewhere>/report.html
```

`--leak-decks` is what keeps the report honest. Name the decks the change actually touched, and any
moved cell with none of them on either side is reported as `moved.leak` — the run's noise floor —
rather than as an effect. It is never empty in practice: per-pair seeding holds *approximately*, not
exactly, and the r061 round measured 46 such cells at up to 1.3 points. Read that number first and
discount anything smaller.

`narrative.json` carries the authored prose only (`sub`, `notes`, `changes`, `findings`); every
figure on the page comes from the measured blob, so re-running the pipeline re-sources the document.

Use the live coordinator velocity and ETA for operational estimates. If sweep throughput regresses, profile the current implementation before reducing the workload.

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

### Always sweep with `--no-mods`

`ModLoader` loads `res://mods/`, `user://mods/` **and the active profile's Card Editor cards** at
startup, and a headless run shares the developer's real `user://` profile — so an unflagged sweep
measures whatever that machine happens to have installed. `--no-mods` disables the loader for the
session; both `tcg_sweep.py` and `run_experiment.py` pass it on every task automatically.

**A seeded diff cannot catch this.** Baseline and variant load the same wrong catalogue, so the
contamination cancels out of the comparison and every cell still looks bit-identical. The sim now
prints a `WARNING — N mod(s) are loaded` line to stderr when it starts without the flag; treat that
line as invalidating the run. (`CardDatabase.register_mod_card` additionally refuses to overwrite a
shipped card id, so a colliding mod can no longer silently replace a real card.)

## Determinism & subsets (the basis of all attribution)

Every pair's matches derive from `hash([--seed, full_grid_pair_index])` — never from run-wide
RNG state — so a pair's results are identical whatever subset of the grid a process runs.
Consequences you can lean on:

- `--shards=K` never changes results, only how they are split across files.
- `--filter-decks=A,B` plays only pairs touching the named decks (file basenames), at ~2/N of
  full-grid cost, and its cells are bit-identical to the same cells of a full sweep — a cheap
  targeted variant run is directly comparable against a full baseline.
- After any change, cells that differ from baseline were moved by the change, exactly.

(Sweeps from before 2026-08-16 used run-wide RNG whose stream depended on the shard layout. The
2026-09-09 toolchain also began explicitly seeding the P1 AI controller instead of letting it draw
from ambient global RNG. Both changes invalidate comparisons to older result baselines; re-run the
baseline with the same manifest-era simulator.)

The 2026-10-01 remediation moves engine setup, shuffles and effects to a board-owned RNG and
shares corrected ward prediction between UI and AI. Regenerate balance baselines with this source
version; an old seed/result pair is not a cross-version contract. AI seat streams remain separate
from the engine stream. See [ADR 0011](../../docs/architecture/decisions/0011-tcg-match-randomness-and-prediction.md).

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
Full-grid variants cost one sweep each; a `filter_decks` variant touching 2 of 18 decks costs about
20% of that. The runner defaults experiments to the `outcomes` profile, exposes coordinator
progress/ETA, and verifies every completed artifact. Sequential variants cannot contaminate each
other. Set `telemetry_profile` in the experiment JSON only when the hypothesis needs richer data.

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

# analyze a non-Exotic sweep against the matching deck resources
python3 tools/tcg_sim/outlier_cards.py out/common/merged.json \
    --decks 'shared/data/decks/common/*.tres' --within-guild --min-n 2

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
4. **Completed outcomes.** Every simulated match must finish with an explicit victory or defeat.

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

**Only completed HP-zero results count.** The simulator accepts explicit victory or defeat from
the engine. An incomplete match fails the run instead of awarding a win or writing a completed
results file. Timeout fields remain in the output for compatibility with historical reports;
new matches set them to `false` or zero. Historical timeout rows remain separately reported.

**AI configuration is explicit.** Both seats default to a random personality per match at
`difficulty_tier = 2`. Campaign maps authored deck grades to tiers 1–4; use the separate seat-tier
options below to measure those opponents. A fixed-tier sweep does not represent the whole bounty board.

## Measuring the AI itself (asymmetric sweeps)

A symmetric AI improvement is invisible to the standard sweep — both seats get smarter at once and
matchup results may conceal the improvement. Compare candidates with different per-seat configurations:

```bash
# New AI (all features) vs the pre-feature baseline, full grid. The P1 seat win rate IS the new
# AI's strength; mirror cells are the same deck head-to-head, candidate vs baseline.
for i in $(seq 0 15); do
  godot --headless --script tools/tcg_sim/sim_matches.gd -- \
      --games=400 --seed=20250 --shard=$i --shards=16 \
      --features-p1=all --features-p2=none \
      --out=res://tools/tcg_sim/out/ab/results_$i.json &
done; wait
python3 tools/tcg_sim/analyze_flow.py tools/tcg_sim/out/ab --ab
```

`AIPersonality.ai_features` (default `["all"]`) is what carries the flags; the named features live
in `icons_tcg/scripts/ai/ai_features.gd` (`aoe_combo`, `aoe_threat`, `mix`). `--features-pN=none`
reproduces the pre-feature AI exactly — every feature is gated so that, switched off, no code path
and no RNG draw differs. Per-seat `--tier-p1/--tier-p2` works the same way for execution-quality
asymmetry (the §6 R8-4 instrument).

**Baselines are per-binary.** Compare feature configurations only within the same code state; a
sweep from an older tree is not cell-comparable once any engine file moved (re-run the baseline —
it is 6 minutes).

## Game-flow telemetry and the match corpus

Every sweep now records per pair a `flow` block (aggregated over the pair's decided games):
final lead gained (when the winner stopped trailing, as a fraction of match length), lead changes,
comebacks (won after trailing by 25+ heuristic threat, roughly two modest bodies' worth), first
blood, multi-special volley turns, wipe turns
(2+ specials cast and 3+ enemy deaths in one turn — follow-up combat included), the wipe victims'
ATTACK-stance fraction (were they overextended?), and mean ATTACK-stance occupancy.
`analyze_flow.py` renders the report; the raw sums live in the shard JSONs for anything deeper.

For per-match granularity, `--match-log=res://.../matches.jsonl` writes one line per match (flow
features + compact `[atk, hp, shield, count, atk_stance, face_hp]` per-turn timelines per side),
sharded as `matches.s<N>.jsonl`. `--events-out= --events-sample=K` additionally dumps the full
structured CombatEvent stream (TCGNotation squares, per-event payloads) for the first K games of
every pair. These are the training/mining corpora: combo mining, learned evaluation weights, and
any future learning bot can consume them offline without touching Godot.

## Known limitations

- **Opponent-deck estimation is inert.** `AIController.record_opponent_play()` is only called from
  `request_spawn` (the UI path), so in AI-vs-AI neither estimator is fed. It is symmetric, and only
  affects difficulty tier 3+, but a tier-3/4 sweep would not be measuring that subsystem.
  (`AIThreatModel` — the `aoe_threat` feature — does NOT depend on that feed: it reads deck + hand
  + graveyard off the board state directly, so it is fully live in AI-vs-AI at every tier.)
- **Split personalities are untested.** Personalities are generated with
  `is_split_personality = false`, matching Campaign, so `AIPersonalityFSM` never flips. Its
  `BoardCondition.evaluate()` has not been reviewed for side-awareness.
- **`deck_stats.gd` cannot see equipped gear.** Gear-granted RESIST and keywords are not knowable
  before a match, so the static defense profile undercounts them. The simulator does see them.
