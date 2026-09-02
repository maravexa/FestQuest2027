# Remediation Plan

> Sequences all 97 findings into landable batches. 42 pre-alpha, 55 post-alpha.
> Severity and effort come from the per-area reports; the batching and ordering are this
> document's contribution.

**Ordering principle:** batches are ordered so that each one leaves the tree in a shippable
state. A–C alone produce a legally and technically publishable 0.4.2. D–I make it a *good*
alpha. Nothing in J+ should be attempted before launch.

---

# Pre-alpha

## Batch A — Legal and identity · **blocks release**

Nothing else matters if this is wrong, and none of it is engineering work.

| Item | Where | Effort |
|---|---|---|
| Add root `LICENSE` — code terms, plus an explicit asset clause covering `card_art` / `concept_art` / CC0 audio. Permissive if the advertised modding pipeline is meant to work. | new file | small |
| Add `THIRD_PARTY_NOTICES.md` inlining `assets/audio/LICENSES.md`, the **Godot Engine MIT notice**, and the Quaternius rig terms | new file | small |
| **Fix the About screen credits.** Retitle Audio roles to `Audio Implementation`, add `Placeholder Audio (CC0)` listing Kenney, RandomMind, XCVG, rubberduck, Bart Kelsey, Sound Spark LLC, Kistol, qubodup | `about_screen.gd:53` | small |
| **Make attribution ship.** `.md` files are not Godot resources and `export_filter="all_resources"` drops them — 0 `.md` are in the pack. Back a new "Licenses & Attribution" About section with a `const` table or a `.txt`/`.tres` | `about_screen.gd` | small |
| Bump version to `0.4.2-Alpha` in **all four** places: `Constants.BUILD_VERSION`, both `export_path` strings, and the stale copy in `docs/CORE_DATA_SPINE.md` | `constants.gd:20`, `export_presets.cfg:399,449` | trivial |
| Rewrite `README.md` player-first (see `07_DOCUMENTATION.md` for the proposed structure) — it is currently wrong on Godot version, multiplayer, autoload count, and the directory tree | `README.md` | medium |
| Add `CHANGELOG.md` and `KNOWN_ISSUES.md` | new files | small |

> **Consider a single version constant.** Four hand-maintained copies is why this drifted. Have
> the export presets read the version, or add a `--check` to the release script.

## Batch B — Stop shipping debug output · **blocks release**

| Item | Where | Effort |
|---|---|---|
| Flip `PERSIST_DIAG_ENABLED` / `CARDDB_DIAG_ENABLED` to `false`, or gate on `OS.has_feature("editor")`. 39 call sites currently dump save contents and absolute home paths to stdout on **every boot and every save** | `shared/util/debug_log.gd:13,17` | trivial |
| Delete `_diagnose_card_loading()` — self-labelled "remove after root cause is found", and it re-enumerates `DirAccess` plus a redundant `ResourceLoader.load()` probe every boot | `02_card_database.gd:35,52` | trivial |
| Demote 234 per-card `card art not found` warnings to **one aggregated count** | `02_card_database.gd:284` | trivial |
| Remove the orphan `test_cyber_girl.{gd,tscn}` harness (ships in the pack, broken script UID) | repo root | trivial |
| Re-save 36 card `.tres` carrying stale `ext_resource` UIDs (72 UID-miss warnings per boot) | `shared/data/cards/` | trivial |

## Batch C — Make the release pipeline real · **blocks release**

| Item | Where | Effort |
|---|---|---|
| Bump CI to Godot **4.7.x** and add an **Icons TCG** job building presets 3 and 4. Today a `v*` tag builds the wrong product on the wrong engine | `.github/workflows/release.yml` | small |
| Fix the self-test's statistics: 18 uncorrected 95 % intervals ⇒ ~60 % false-failure rate. Apply Šidák/Bonferroni over deck count and/or pin the seed, then correct the README's "all 18 pass" claim | `tools/tcg_sim/sim_matches.gd` | small |
| Add the **aura caveat** to `docs/S25_EXOTIC_BALANCE_AUDIT.md` and `tools/tcg_sim/README.md` — the 129,600-match sweep ran with all auras inert (see Batch K for the real fix) | docs | trivial |

## Batch D — Memory: make TIER-4GB comfortable

Pure code. Zero quality cost, zero download cost. Takes steady memory 400.5 → ~218 MiB and
removes the 697.7 MiB peak. Full analysis in [`HARDWARE_TIERS.md`](HARDWARE_TIERS.md).

| Item | Where | Effort |
|---|---|---|
| Convert `_texture_cache` to an **LRU, cap 96** (covers board 26 + hands 14 + preview + a filtered deck-builder page). All reads already funnel through three sites | `02_card_database.gd` | small |
| Switch the boot warmer to `get_card_texture_async()`, or drop it and warm per-screen. Currently **1.99 s of main-thread blocking** with a complete async path in the same file | `02_card_database.gd:443` | small |
| **Virtualize the concept-art grid** — assign textures only to tiles in the visible rect ±1 row. +297 MiB → ~47 MiB | `concept_art_gallery.gd` | medium |
| Route the cache cap through `BuildProfile` so the tier is one switch | `build_profile.gd` | trivial |

## Batch E — Boot hygiene

| Item | Where | Effort |
|---|---|---|
| Sever the `MapContext` / `TerrainGenerator` coupling in `OceanState._schedule_rogue()` — a dead overworld autoload currently pulls ~32 ff27 resources (16 scenes, 2 shaders, 3 materials, 11 scripts) into the card game's boot. Use a late-bound `set_map_context()` handle | `ff27/scripts/ocean_state.gd:93-96` | small |

> **Verified caveat:** 37 of the originally-claimed 69 loads are `mh_*.tres` cosmetics pulled by
> `CosmeticsCatalog._static_init()`, which `PlayerCharacter` also references — they **move**
> rather than disappear. And `preload()` loads a `PackedScene` without instantiating it. The win
> is real but smaller than it first appeared.

## Batch F — Cards that lie to the player

Cheap, high-visibility, and exactly what alpha testers file bugs about.

| Item | Where |
|---|---|
| **Spellweaver Jess's Cleanse removes 1 token; the card says 2** — pick which is correct | `special_resolver.gd` / card `.tres` |
| **Feast of Champions** defaults to `ALL_ENEMIES`; its resolver heals the friendly board | card `.tres` |
| **Necromancy** text says "your graveyard"; the resolver raids the opponent's | card `.tres` |
| Add the missing **CLEANSE branch to `preview_attack`** — Jess previews a heal she never delivers | `tcg_match_manager.gd:1511` |
| Stop painting element pips and tallying element stats for stacks the resolver never applies | `special_resolver.gd` |
| Board-wide stun/dispel specials are hard-penalised for having no `SPECIAL_PREVIEW` entry | `ai_play_scorer.gd` |

## Batch G — UI defects a tester will hit in the first ten minutes

| Item | Where |
|---|---|
| Give `HandCard` the content-scale system `CardSlot` already has (`_scaled()`). **45 % of cards overflow their deck-builder tile at 4:3, 50 % at 5:4** | `hand_card.gd` |
| Add a glyph or letter to stat-modifier pills — DMG/SHD/SPD/HP are tint-only, and shd vs spd are **ΔE 2.2 apart under deuteranopia**, i.e. identical | `card_slot.gd` |
| Fix sub-10 px physical text on the battle board (6.4 px at the most extreme supported aspect) | board UI |
| **Disable or hide the PauseOverlay "3D Objects" button** — it opens an editor onto a library of **zero** models (verified: 0 `.glb`/`.gltf` in the pack) | `pause_overlay.gd` |
| Fix the three mislabeled Controls rows and remove the three Video toggles nothing reads | settings UI |
| Hide the `tcg_play` Theme Editor context — a shipped no-op reachable from the battle pause menu | theme editor |
| **Wire the real video panel.** `OverworldVideoPanel` is dependency-free and already in the pack; `VideoSettings` is a live autoload already applying resolution/fullscreen at boot | `player_profile_controller.gd` |

## Batch H — Stop advertising an AI that does not exist

The honest minimum for an alpha. Real AI depth is Batch M.

| Item | Where |
|---|---|
| **Either make tiers 3 and 4 differ, or stop offering four.** They are bit-identical over 129,600 matches; the whole ladder spans <1 % | `ai_*.gd` |
| **Honour the scorer's negative signals** — the apply loop plays every planned action regardless of score, discarding every "don't play this" the scorer computes | `tcg_match_manager.gd` |
| Give the 44 SPECIAL cards currently aimed at slot 0 an actual target evaluation | `ai_play_scorer.gd` |
| Fix the mulligan no-op: `keep_count = 3 + tier` always exceeds the 5-card hand, killing 20 authored tuning values | `ai_mulligan.gd` |
| ALL_IN's kill-confirm compares raw HP and ignores shields, so it repeatedly picks non-lethal targets | `ai_controller.gd` |
| Stop calling global `randf()` from the JobSystem worker thread | `ai_play_scorer.gd` |

## Batch I — Data integrity

| Item | Where |
|---|---|
| `IconsSaveManager` — the TCG's **own** save manager — has a 100 % dead API and a schema that will break on first real use | `icons_save_manager.gd` |
| S27 bracket exotics are written to a `DatashardInventory` nothing in the standalone can open | datashard path |

## Decision required — not a fix

**Card art: S25 100 %, S26 22 %, S27 10 %.** Unlocking S26 (by clearing the S25 bounty board
through Tournament tier) reveals **196 of 251 cards as guild-coloured rectangles**. Gate S26 out
of 0.4.2, or ship it as-is? Both defensible. Decide deliberately.

---

# Post-alpha

Sequenced by dependency, not severity. Do not start these before launch.

## Batch J — Specials become data

The root cause behind most of Batch F. `resolve_special()` is a ~700-line `match card_def.id:`
shadowed by a hand-maintained `SPECIAL_PREVIEW` dict; the two can silently diverge, and the drift
guard only checks existence in one direction. Finishing the already-started Phase C/D migration
to a single data-driven source eliminates the whole finding class — including the seven S27
specials that currently fizzle silently. **Large, high value, needs a quiet period.**

## Batch K — Auras move into the engine

`update_aura_bonuses()` is called **only from UI code**, so headless matches run aura-free and a
repaint mutates game state. Move recomputation into `TCGMatchManager` at the points board
composition changes (spawn, death, control transfer, gear, stance). **Then re-run the balance
sweep** — the existing numbers describe a different game.

## Batch L — The decomposition that stopped

The five God Objects, in dependency order. Split targets already exist as sibling packages.

| File | Lines | Notes |
|---|---|---|
| `tcg_match_manager.gd` | 2577 | turn loop + damage pipeline + keyword resolution |
| `card_battle_controller.gd` | 2533 | six responsibilities |
| `card_editor_controller.gd` | 2911 | UI builder + ~600 lines of card logic |
| `deck_builder_controller.gd` | 1804 | four products in one file |
| Combat results | — | undeclared `Dictionary` with three incompatible shapes — type these first |

Also here: repair the "delete `ff27/` and Icons TCG still works" invariant, broken in 34 places
(and correct CLAUDE.md, which still claims it holds).

## Batch M — AI depth

Build `AIDeckAnalyzer` and the 14-entry synergy table `docs/AI_LOGIC.md` already specifies;
teach the scorer more than 3 of 77 keywords; make gear scoring read gear stats; revive or delete
`AIOpponentEstimator` (currently records from 1 of 5 player paths, and nothing reads it).

**Then** consider the **"Tells"** design proposal in [`06_AI.md`](06_AI.md) — a tiny per-profile
opponent model for tournament rivals. It is a genuinely good fit for this architecture, but it
depends on the estimator seam being real first. **Explicitly not for 0.4.2.**

## Batch N — Theming and accessibility

Theming is wired on **1 of 15** TCG screens; 1,205 hardcoded overrides bypass the token system.
Four unrelated responsive-scaling implementations exist, none shared. Add UI-scale and colorblind
options — the per-game settings pipeline to host them already exists (`MiniGameSettings`).

## Batch O — Documentation upkeep

Create `docs/archive/` and move the 20 point-in-time artifacts (10 × `docs/findings/`, the
vegetation phase notes, the completed audits, the 0-byte `discovery_report.md`, the orphan
`computer_api_documentation.md`). Correct CLAUDE.md's resource-type count, autoload count, the
`ff27` deletability claim, and the "Fix Alpha Border = Off" rule that 352 of 354 `.import` files
violate — and teach `tools/set_art_compression.py` to check that field, since its `--check`
currently reports clean.

## Batch P — Long tail

21 zero-reference functions; ~230 lines of unreachable AI code and ~25 tuning values with no
effect; `CombatEventRecorder` accumulating with nothing reading it; 24 of 27 `TCGMatchStats`
fields never displayed; 9 orphan card-art PNGs; `has_intrinsic_keyword` stringifying every
`StringName` before comparing.

---

## Suggested sequence

```
Day 1   A + B + C          → legally and technically publishable
Day 2   D + E + F + G      → good alpha: memory fixed, cards honest, UI clean
Spill   H + I              → AI honesty, data integrity
        (S26 art decision)
─────── ship 0.4.2-Alpha ───────
Then    K → J → L → M → N → O → P
```

Batch K is first after launch: it is cheap relative to J and L, and until it lands **every
balance number the project has is measuring a game without auras**.
