# Icons & Minions — Keyword Audit

**Date:** 2026-06-21
**Scope:** Every keyword registered in `KEYWORD_REGISTRY` (`autoloads/constants/tcg_constants.gd`), cross-referenced against the engine code that consumes keywords and against the shipped card data (`shared/data/cards/**.tres`).

## Method

A keyword is **FUNCTIONAL** when engine logic actually reads it — i.e. it is consumed by one of the keyword-lookup paths:

- `has_keyword()` / `has_active_stance_keyword()` (`tcg_card_instance.gd`)
- `find_ability_with_keyword()` / `_find_keyword_ability()` (parameterized keywords: DODGE/STUN/RESIST…)
- `ability.keyword == &"…"` direct comparisons (CLEANSE, HASTE…)
- the aura scan (`aura_calculator.gd`) and the per-turn healing scan (`tcg_upkeep_resolver.gd`)

A keyword is **NONFUNCTIONAL** when it appears **only** in the registry (and possibly in card `.tres` data) but no engine code branches on it. It does nothing at runtime.

Two facts shaped the audit:

1. **Specials are dispatched by `card_def.id`, not by keyword.** `SpecialResolver.resolve_special()` is one big `match card_def.id:` block and never reads the special card's `keyword`. Therefore every keyword that exists *only* to label a SPECIAL card (the `SPECIAL_EFFECT` group, the `STEAL_*` group, etc.) is cosmetic — the special still works, but the **keyword** is inert.
2. A keyword being absent from card data does **not** make it nonfunctional (the engine still honors it for mods / the card editor), and a keyword being present on cards does **not** make it functional (e.g. `CHARM`).

## Summary

| | Count |
|---|---|
| Total registry entries (at audit time) | 106 |
| **Functional** (engine reads them) | 64 + the parametric `REFLECT_MELEE_<N>` family |
| Deprecated aliases **still honored** (functional) | 2 — `INSPIRATION`, `LOOT!` |
| **Nonfunctional** (no engine code reads them) | **40** |

> **Cleanup status (2026-06-21):** all 40 nonfunctional keywords were removed — Group A (24),
> Group B (12, with their cards stripped), and Group C (4). Registry dropped from **106 → 66** entries.
> See "Cleanup performed" at the bottom.

---

## NONFUNCTIONAL keywords (recommend removal)

These 40 keywords are registered but **no engine code consumes them**. Grouped by cleanup risk.

### A. Safe to delete outright — registered but on **zero** cards (24)

No `.gd` reads them and no `.tres` uses them. Pure dead registry entries from earlier design iterations.

**`SPECIAL_EFFECT` group (never dispatched — specials run by id):**
`CHAIN_DAMAGE`, `AOE_MAX_HP`, `AOE_CLEANSE_HEAL`, `STUN_AND_HEAL`, `EXECUTE`, `SACRIFICE_DAMAGE`

**`REDFANG_ARMADA` legacy (the registry already comments "defined but not used"):**
`BLOODLUST_FURY`, `BLOODLUST_FRENZY`, `BLOODLUST_ARMOR`, `BLOODLUST_RESILIENCE`, `BLOODLUST_HUNGER`, `RAID_PLUNDER`, `RAID_BURN`, `RAID_CRIMSON_TIDE`, `RAID_TERROR`

**`MOTLEY_FLOTILLA`:** `VANISH`, `PERFORMER`, `STAGEHAND`
**`SCRAPHAULERS`:** `SALVAGE`, `RETROFIT`, `ELEMENTAL_SCRAPPER`
**`GILDED_GALLEY`:** `DEVOUR`
**`BLACK_BANNER`:** `STEAL_STATS`, `STEAL_ABILITY`

> These are S26-guild keyword stubs that were planned but never implemented and never authored onto a card. Deleting them touches nothing but the registry.

### B. Nonfunctional but still referenced by shipped cards — need a card edit before removal (12)

The keyword does nothing at runtime, **but cards still list it**, so removing the registry entry will fail mod/card validation (`Constants.is_keyword_known()`) for those cards. Strip the keyword from the listed cards first, or migrate it to a real mechanic.

| Keyword | Group | Cards affected | Notes |
|---|---|---|---|
| `CHARM` | PAINTED_SIRENS | **7** cards (`s26_ps_riptide_duelist`, `…_resonance_lord_abyssara`, `…_the_muse_hannah`, `…_choirmistress_ondine`, `…_coralline_striker`, `…_tattoo_sirens_mark`, `…_tidecaller_lancer`) | No charm mechanic exists anywhere in code. |
| `NOTE_A`–`NOTE_I` (9) | PAINTED_SIRENS | **9** cards total (one chord-note each) | The Painted Sirens "notes/chord" system was never implemented. |
| `MASS_DISPEL` | SPECIAL_EFFECT | 1 (`lw_jessamy_wren`) | Card's special works via its `id` dispatch; the keyword label is inert. |
| `STEAL_GEAR` | BLACK_BANNER | 1 (`mt_espionage`) | Steal handled by special-`id` dispatch + `GEAR_STEAL_CHANCES`; the keyword itself is never read. |

> **Resolved (2026-06-21):** option (b) was taken — all 12 Group B keywords were stripped from their
> cards and removed from the registry. The `CHARM` / `NOTE_*` chord descriptions remain as flavour text on
> the cards (the cards never charmed/chorded anything, so behaviour is unchanged); `MASS_DISPEL` and
> `STEAL_GEAR` specials are unaffected (they dispatch by id). See "Cleanup performed".

### C. Deprecated aliases no longer honored by the engine (4)

Marked `DEPRECATED` in the registry and kept "for mod validation," but the migration is complete — **no code path reads them anymore**.

`DODGE_50`, `DODGE_25` — migrated to parameterized `DODGE` (`get_dodge_pct()`); `get_dodge_chance()` only reads `&"DODGE"`. No card uses them.
`FORAGER` — superseded by `FORAGE`. No card uses it.
`HEAL` — healing is driven by the HEAL **element** (`element = 6`), not a keyword. ⚠ **Correction to the
original audit:** `HEAL` *was* still authored as a redundant label on 2 cards (`nc_head_chef_davi`,
`mg_alchemist_alicia`). The cleanup stripped the inert keyword from both cards (their heal is unchanged —
it runs off the HEAL element) before removing the registry entry.

---

## FUNCTIONAL keywords (keep) — for reference

Verified read sites (file:line) so future audits can re-confirm quickly.

### Combat pipeline / stats
- `FURY` — `tcg_card_instance.gd:366`
- `HERDSTRIKE` — `tcg_card_instance.gd:369`
- `VITALITY` — `tcg_card_instance.gd:280`
- `BODY_DOUBLE` — `tcg_card_instance.gd:401,694,814`
- `FIRE_IMMUNE` — `tcg_card_instance.gd:457`, `tcg_match_manager.gd:1569,1632`
- `ANTIDOTE` — `tcg_card_instance.gd:477`, `damage_pipeline.gd:138`
- `ROTBORN` — `tcg_card_instance.gd:745,751`, `ai_play_scorer.gd:177`
- `CHEF_MASTERY` — `tcg_card_instance.gd:962`, `tcg_match_manager.gd:1592,1601`
- `UNDEAD_BANE` — `damage_pipeline.gd:45`
- `BEAST_WHISPERER` — `damage_pipeline.gd:50`
- `BOUNTY_HUNTER` — `damage_pipeline.gd:55`
- `HIGH_HEAT` — `damage_pipeline.gd:80`, `effect_elements.gd:50,59`
- `ARMOR_BREAK` *(code-only)* — `tcg_card_instance.gd:301`

### Dodge / stun / resist (parameterized via `find_ability_with_keyword`)
- `DODGE` — `tcg_card_instance.gd:558`
- `STUN` — `tcg_match_manager.gd:1763`
- `RESIST` — `damage_pipeline.gd` (coverage rule: `resist_covers()` — element match, plus MAGIC⊇SPELL and PHYSICAL⊇MELEE/RANGED)
- `RESIST_ALL` — `damage_pipeline.gd:109`
- `RESIST_MELEE` — `damage_pipeline.gd:125`

### Targeting / state
- `DIRECT` — `tcg_board_state.gd:290`
- `TAUNT` — `tcg_board_state.gd:311,332`
- `UNTARGETABLE` — `tcg_card_instance.gd:708`
- `BURROW` — targeting (`tcg_card_instance` / `tcg_board_state`)
- `STEALTH_100` — `tcg_card_instance.gd:691`

### On-hit / on-kill triggers
- `BURN_ON_HIT` — `tcg_match_manager.gd:1649`
- `LIFESTEAL` — `tcg_match_manager.gd:1665`
- `POISON_BLADES` — `tcg_match_manager.gd:1657`
- `ELEMENTAL_PARRY` — `tcg_match_manager.gd:1696`
- `PICKPOCKET` — `tcg_match_manager.gd:1719`
- `LOOT` (+ alias `LOOT!`) — `tcg_match_manager.gd:1727`
- `BLOODLUST` — `tcg_match_manager.gd:1751`
- `BONEHUNTER` — `tcg_match_manager.gd:1756`
- `MOMENTUM` — `tcg_match_manager.gd:1735,1741`, `effect_momentum.gd`
- `PARRY` / `REFLECT_MELEE` (+ parametric `REFLECT_MELEE_<N>`) — `tcg_match_manager.gd:1985`, `effect_momentum.gd:171,198,239`
- `SPLASH` / `AOE_HEAL` *(code-only)* — `tcg_match_manager.gd:1672,2082`

### Splash / launch / acrobat / cleanse / research
- `LAUNCHER` / `LAUNCHABLE` — `tcg_match_manager.gd:1320,1884…`, `card_battle_controller.gd`
- `ACROBAT` / `GRACEFUL_TRANSITIONS` — `tcg_match_manager.gd:2153,2154`
- `CLEANSE` — `tcg_match_manager.gd:1583`
- `RESEARCH` — `tcg_match_manager.gd` (Tutelage path)
- `GRAVE_ROB` / `RECYCLE` / `REUSE` — `tcg_match_manager.gd:886…`, `card_battle_controller.gd`, `graveyard_menus_controller.gd`
- `HASTE` — `tcg_card_instance.gd:169–171` *(implemented and on 4 cards — note the registry's "not used" comment for the Redfang Armada block is **stale**; `HASTE` is the one functional keyword in that block)*

### Per-turn healing scan (`tcg_upkeep_resolver.gd`)
- `REGENERATE` — `:` (healing)
- `FORAGE` — healing
- `MAX_HEAL` — healing
- `TRANSMUTATION_WARD` — damage→HP conversion (1 point per source, via `resolve_max_heal`)
- `MENDING` — `:83`
- `AURA_FARM` — `:70`
- `SCAVENGER` — `:58`

### Auras (`aura_calculator.gd`)
- `VALOR` — `:17,90`
- `INSPIRE` (+ alias `INSPIRATION`) — `:22,92`
- `RALLY` — `:26,94`
- `COMPANION` — `:33,98`
- `PACK_LEADER` — `:44,106`
- `FORMATION` — `:52,116,157`
- `MAGIC_CIRCLE` — `:57,121`
- `ENERGY_SIPHON` — `:65,131`
- `COMMAND` — `:74,139`

### Attack typing *(code-only)*
- `RANGED` — drives attack-type resolution

---

## Recommended cleanup order

1. **Delete Group A (24 keywords)** from `KEYWORD_REGISTRY` — zero blast radius.
2. **Strip Group B keywords from their cards** (Painted Sirens cards + `lw_jessamy_wren` + `mt_espionage`), then delete those 12 registry entries — *or* decide to actually implement the Painted Sirens charm/note mechanic.
3. **Drop Group C (4 deprecated aliases)** when ready to break external-mod back-compat.
4. **Fix the stale comment** on the `REDFANG_ARMADA` block — `HASTE` is functional; only the `BLOODLUST_*` / `RAID_*` siblings are dead.

Because the public `KEYWORDS` / `ALL_KEYWORDS` arrays are **derived** from `KEYWORD_REGISTRY`, removing an entry there automatically removes it from the authoring dropdowns and mod validation — no other file needs editing for the deletions themselves (only the card `.tres` edits in step 2).

---

## Cleanup performed (2026-06-21)

All four steps of the recommended order were executed across two passes. The registry dropped from
**106 → 66** entries (all 40 nonfunctional keywords removed).

**Group A removed (24)** — `CHAIN_DAMAGE`, `AOE_MAX_HP`, `AOE_CLEANSE_HEAL`, `STUN_AND_HEAL`, `EXECUTE`,
`SACRIFICE_DAMAGE`, `BLOODLUST_FURY`, `BLOODLUST_FRENZY`, `BLOODLUST_ARMOR`, `BLOODLUST_RESILIENCE`,
`BLOODLUST_HUNGER`, `RAID_PLUNDER`, `RAID_BURN`, `RAID_CRIMSON_TIDE`, `RAID_TERROR`, `VANISH`, `PERFORMER`,
`STAGEHAND`, `SALVAGE`, `RETROFIT`, `ELEMENTAL_SCRAPPER`, `DEVOUR`, `STEAL_STATS`, `STEAL_ABILITY`.
*(The original audit header said "26" — the enumerated list was always 24; the count was a typo, now corrected.)*

**Group C removed (4)** — `DODGE_50`, `DODGE_25`, `FORAGER`, `HEAL`. Removing `HEAL` also required stripping
the inert keyword from `nc_head_chef_davi.tres` and `mg_alchemist_alicia.tres` (heal behaviour unchanged —
driven by the HEAL element).

**Group B removed (12)** — `CHARM`, `NOTE_A`–`NOTE_I` (9), `MASS_DISPEL`, `STEAL_GEAR`. Each was stripped
from the cards that listed it first: the keyword was cleared on the ability sub-resources (set to the
conventional empty `&""`) and removed from the card-level `keywords` arrays across 17 cards —
14 Painted Sirens cards plus `lw_jessamy_wren` (`MASS_DISPEL`) and `mt_espionage` (`STEAL_GEAR`). The
specials are unaffected (they dispatch by `card_def.id`), and the Painted Sirens creatures behave exactly
as before (nothing ever read `CHARM`/`NOTE_*`). The cards' description/flavour text still references the
intended chord/charm fantasy; only the inert keyword data was removed.

**Stale comment fixed** — the `REDFANG_ARMADA` registry comment no longer claims its keywords are unused;
`HASTE` is correctly noted as the one implemented keyword in that block.

**Still honored / kept** — the deprecated-but-live aliases `INSPIRATION` (INSPIRE alias, read by
AuraCalculator) and `LOOT!` (LOOT alias, read in the combat loop) remain registered.
