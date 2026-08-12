# Icons TCG 0.4.2-Alpha — Pre-Launch Audit

**Baseline:** commit `0e2401e7`, clean tree · Godot 4.7.1 · audited 2026-08-11
**Scope:** the `tcg_only` standalone shipping surface, established by a real export (41.9 MB pack,
4,839 files) rather than inferred from the exclude filter.

**97 findings. 94 confirmed** by an independent adversarial verifier, 1 plausible, 1 unverified,
1 refuted and dropped. 76 carry a verifier correction that narrows or qualifies the original
claim; those corrections are reflected throughout.

---

## Bottom line

**The code is in better shape than the file sizes suggest. The product around it is not.**

The engine compiles clean, CPU cost is a non-issue, resolution independence holds up under test,
the keyword registry is already a disciplined single source of truth, and coding standards are
near-spotless across 43,000 lines of shipping TCG code. The five "God Objects" turn out to be the
**residue of a decomposition that stopped** — their split targets (`effects/`, `match/`,
`battle/`, `ai/`, `net/`) already exist — not a design failure.

What is not ready is everything that turns a codebase into a released product: there is no
licence, the About screen credits the author for other people's audio, the release binary prints
the player's save file to stdout, CI cannot build this artifact at all, and the AI's advertised
four difficulty tiers are provably two.

**Recommendation: 0.4.2-Alpha is roughly two focused days from shippable.** 42 findings are
pre-alpha, but most are trivial or small; the 55 post-alpha items are genuine engineering work
that should not be attempted before launch.

---

## Ship blockers

Do not publish without these.

| # | Blocker | Where |
|---|---|---|
| 1 | **No LICENSE file anywhere.** README says "License: TBD". Shipping a public binary with no grant leaves distribution and modding rights undefined — while the project actively advertises a modding pipeline. `assets/audio/LICENSES.md` already tells contributors to check "the project's distribution terms", which were never written. | `README.md:81` |
| 2 | **The About screen credits the author for Music and Sound Design** over audio that is entirely third-party CC0 (Kenney, RandomMind, XCVG, rubberduck, Bart Kelsey, Sound Spark LLC, Kistol, qubodup). Worse, the counter-record does not ship: `assets/audio/LICENSES.md` is a `.md`, and `export_filter="all_resources"` excludes non-resources — **0 `.md` files are in the pack**. The public build claims authorship of other people's work with no attribution anywhere inside it. | `icons_tcg/ui/about_screen.gd:53` |
| 3 | **The release binary prints debug diagnostics, including raw save-file contents.** 11 `[DIAG]` lines from a block self-labelled `TEMP DIAGNOSTIC — remove after root cause is found`, plus 12 `[PERSIST-DIAG]` lines dumping username, absolute home paths, collection and currency — from 39 call sites across three shipping autoloads. The flags are hardcoded `true` and route to bare `print()` *deliberately*, so exports show them. | `shared/util/debug_log.gd:13,17` |
| 4 | **CI cannot build this alpha.** `release.yml` pins Godot **4.6** (project is 4.7.1) and builds only the three full-game presets. There is no Icons TCG job. A `v*` tag today produces the wrong product on the wrong engine. | `.github/workflows/release.yml` |
| 5 | **Version still reads `0.4.1-Alpha` in three unsynced places** — `Constants.BUILD_VERSION` (the source of truth, shown in-game) and two hand-written `export_path` strings. A fourth stale copy sits in `docs/CORE_DATA_SPINE.md`. | `constants.gd:20`, `export_presets.cfg:399,449` |

---

## The five findings that matter most

### 1. Memory is the only real performance problem — and it is a peak problem

```
baseline                                    112.3 MiB
steady   (boot warmer completes, ~2.4 s)    400.5 MiB
peak     (concept-art gallery opened)       697.7 MiB
```

`CardDatabase` warms **all 258 card textures into an unbounded, never-evicting cache** (290.9 MiB
of uncompressed RGB8) whether or not the player opens a screen showing them, costing **1.99 s of
main-thread blocking** using the sync loader — while a complete async path exists in the same
file. The gallery then holds 94 full-resolution 768×1075 images to draw 280 px thumbnails.

The good news: **TIER-4GB needs no art changes at all.** A bounded LRU + async warmer + a
virtualized gallery are pure code fixes with zero quality and zero download cost, taking steady
memory to ~218 MiB and removing the spike. Only TIER-2GB requires touching the art pipeline.
See [`HARDWARE_TIERS.md`](HARDWARE_TIERS.md).

**CPU needs no work whatsoever** — 20.2 ms/match, ~1.4 ms per AI turn.

### 2. The balance audit was run with auras disabled

`update_aura_bonuses()` is called from **exactly one place: UI code** in
`game_board_controller.gd:406`. Headless AI-vs-AI matches never touch it, so every aura is inert
in simulation — and the simulator reports nothing amiss. The 129,600-match sweep behind
`docs/S25_EXOTIC_BALANCE_AUDIT.md` therefore measured a game **without PACK_LEADER, MAGIC_CIRCLE,
COMMAND, FORMATION, INSPIRE, VALOR, COMPANION, TENURE, STUDY or MAGNUM_OPUS**.

This does not just invalidate a document; it means a repaint currently mutates game state. The
fix is to move aura recomputation into `TCGMatchManager` at the points board composition changes.
Until then, `S25_EXOTIC_BALANCE_AUDIT.md` and the tcg_sim README need an explicit caveat.

### 3. The four AI difficulty tiers are two

A 129,600-match sweep (4 tiers × 32,400) shows tiers **3 and 4 are bit-identical** — same SHA-256
over all 324 pair rows, all 15 telemetry metrics equal to the last decimal. The entire tier-1→4
ladder moves measured AI output by **under 1 %**. Only three lines in the codebase read
`difficulty_tier`, and one of them — the mulligan — is a no-op at every shipped tier because
`keep_count = 3 + tier` always exceeds the 5-card opening hand, killing 20 authored tuning values.

Underneath the costume: the AI **plays every scored action regardless of score** (the apply loop
executes every planned action, and specials cost no spawn points), so every "don't play this"
signal the scorer computes is discarded. 44 of 108 SPECIAL cards are aimed at board slot 0 with
no evaluation at all. The AI module reads 3 of 77 keywords.

### 4. Cards do not do what they say

Mechanically diffing all three representations of every SPECIAL card (108 cards, 101 resolver
arms, 80 preview entries) found the *coverage* story clean — but the semantics are not:

- **Spellweaver Jess's Cleanse removes 1 token; the card says 2.**
- **Feast of Champions** defaults to `ALL_ENEMIES` while its resolver heals the friendly board.
- **Necromancy's** text says "your graveyard"; the resolver raids the opponent's.
- `preview_attack` has **no CLEANSE branch**, so Jess previews a heal she never delivers.
- Four drain specials show only the damage half in the hover preview.
- Seven S27 specials have authored text and **no resolver arm** — they fizzle silently.

### 5. The only automated correctness gate is red — for a statistical reason

`sim_matches.gd --selftest --games=400` **fails on HEAD at the default seed**, and passes at
`--seed=777`. This is not an engine regression: the gate runs 18 independent 95 % confidence
intervals with no multiplicity correction, giving **≈60 % chance of at least one false failure**.
The README even identifies the cause, then claims "at n=400 all 18 pass."

A coin-flip gate will be ignored. Apply a Šidák/Bonferroni correction over the deck count and/or
pin the seed.

---

## What is genuinely healthy

Worth stating plainly, because an audit that only lists problems misrepresents the project.

- **Compiles clean.** Zero script errors across the whole tree.
- **Coding standards near-spotless**: 2 untyped vars project-wide, zero bare `print()` in game
  code, zero untyped params, zero reserved `Resource` field names.
- **Resolution independence holds.** A headless probe across 10 scenes × 4 aspect ratios found
  **zero** controls rendering outside the viewport. `canvas_items` + `keep_height` plus genuinely
  container-based runtime layout does the job.
- **The keyword registry is exemplary** — 77 ids, single derived source of truth, explicit
  AUTHORABLE/CODE_ONLY/DEPRECATED status, no orphans. A prior audit already cleaned it.
- **SPECIAL card coverage is complete** in both directions — no duplicate ids, no orphan preview
  keys, and a 7,200-match run produced zero drift warnings.
- **CPU is a non-issue** and should absorb no optimization effort.
- **The engineering docs are accurate.** `STANDALONE_TCG_BUILD.md`, `ICONS_AND_MINIONS.md` and
  `CORE_DATA_SPINE.md` verified almost clean; `AI_LOGIC.md` already flags its unbuilt sections.

---

## A scope decision only you can make

**Card art coverage: S25 100 %, S26 22 %, S27 10 %.**

A fresh player sees S25, which is complete. But S26 unlocks by clearing the S25 bounty board
through Tournament tier — at which point **196 of 251 cards render as guild-coloured fallback
rectangles**, and every boot emits 235 "card art not found" warnings.

This is not a bug and the audit does not recommend a fix. It is a question: **gate S26 out of
0.4.2, or ship it knowing the reward for finishing S25 is a mostly art-less set?** Either is
defensible; shipping it unnoticed is not.

---

## Per-area verdicts

| Area | Findings | Verdict |
|---|---|---|
| [Architecture](01_ARCHITECTURE.md) | 14 | Disciplined inside; the damage is at the boundary. A dead `OceanState` autoload drags ~32 ff27 resources into the card game's boot via one type coupling. God Object splits are real but all post-alpha. |
| [UI](02_UI.md) | 10 | Layout is sound. Real defects: `HandCard` lacks the content-scale system `CardSlot` has (45–50 % of cards overflow their tile), stat pills encode meaning in tint alone (shd/spd indistinguishable under deuteranopia), theming wired on 1 of 15 screens. |
| [Performance](03_PERFORMANCE.md) | 12 | Memory only. CPU is fine. See [`HARDWARE_TIERS.md`](HARDWARE_TIERS.md). |
| [Features](04_FEATURES.md) | 11 | Most things are wired. The gaps are in *settings*: a "3D Objects" button opening a library of **zero** models, three mislabeled control rows, three video toggles nothing reads — while a complete video panel already ships unused. |
| [Match engine](05_MATCH_ENGINE.md) | 19 | Structurally sound, semantically drifting. Card text vs resolver vs preview disagree in specific, fixable ways. |
| [AI](06_AI.md) | 16 | A single-difficulty greedy planner wearing a four-tier costume. Includes a design proposal for realtime player-modelling ("Tells"), **post-alpha**. |
| [Documentation](07_DOCUMENTATION.md) | 14 | Engineering docs good, product docs absent. No LICENSE, CHANGELOG, known-issues or controls reference. 20 of 54 docs are point-in-time artifacts with no `docs/archive/` to hold them. |

**→ [`08_REMEDIATION_PLAN.md`](08_REMEDIATION_PLAN.md)** sequences all 97 into landable batches.

---

## Confidence and limits

Stated so this is not read as more complete than it is.

- **No real-GPU measurement.** All memory figures are from the headless dummy renderer. The
  TIER-2GB configuration should be validated on real hardware before it drives a decision.
- **No live-UI frame profiling** and **no multi-resolution visual verification** (resolution
  independence was probed programmatically, not screenshotted).
- **No LAN multiplayer testing**, though the netcode ships and is reachable from the main menu.
- **One early figure in this audit was wrong and was corrected**: texture memory was computed as
  RGBA8 (386.9 MB) before measurement showed card art decodes to RGB8 (290.9 MiB) — a 33 %
  overstatement. Two further findings were narrowed by verification and one refuted outright.
  All corrections are logged in [`09_MEASUREMENTS.md` §9](09_MEASUREMENTS.md).
- This audit **changed no production code**. Everything here is a recommendation.
