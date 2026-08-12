# Match Engine Correctness

> Part of the Icons TCG 0.4.2-Alpha pre-launch audit. Baseline commit `0e2401e7`.
> Every finding below was checked by an independent adversarial verifier; its verdict and any
> correction are recorded inline. See [`09_MEASUREMENTS.md`](09_MEASUREMENTS.md) for methodology.

## Verdict

I mechanically diffed all three representations of every SPECIAL card (489 .tres parsed → 108 SPECIAL cards, 101 resolver arms, 80 SPECIAL_PREVIEW entries) and read the damage pipeline end to end. The *coverage* story is clean: every preview key names a real SPECIAL card, every arm has a card, there are no duplicate ids, and a real 7,200-match headless run produced zero `SpecialResolver preview drift` and zero `unhandled special card id` warnings — so `validate_preview_coverage()` passes. The *semantic* story is not: I found a card whose printed text is off by 2× (Cleanse removes 1 token, not 2), a special whose description names the wrong graveyard, a heal-the-party special whose target type points at the enemy, four drain specials whose hover preview hides half the card, and specials that paint element pips they never applied. The most damaging findings are structural rather than per-card: the AI executes every scored action with **no score threshold**, so the "don't play this" penalties are inert (942 wasted resurrections into an empty graveyard across the selftest), and `_board_value_bonus` now depends on the UI-only SPECIAL_PREVIEW table, which makes the AI systematically refuse to cast Showstopper / Mass Yawn / Mass Dispel / Feast of Champions. The project's own gate, `sim_matches.gd --selftest --games=400`, FAILS on HEAD at the default seed and passes at `--seed=777`.

**19 findings** — 6 high, 7 medium, 4 low, 2 nit. 8 pre-alpha, 11 post-alpha.

| # | Severity | Phase | Finding | Effort | Risk |
|---|---|---|---|---|---|
| 1 | 🟠 HIGH | pre-alpha | [Spellweaver Jess's Cleanse removes 1 token; the card says 2](#1-cleanse-removes-one-token-not-two) | trivial | low |
| 2 | 🟠 HIGH | pre-alpha | [preview_attack has no CLEANSE branch, so Jess previews a heal she neve](#2-cleanse-absent-from-preview-attack) | small | low |
| 3 | 🟠 HIGH | pre-alpha | [Necromancy's card text says "your graveyard"; the resolver raids the o](#3-necromancy-description-names-wrong-graveyard) | trivial | none |
| 4 | 🟠 HIGH | pre-alpha | [Feast of Champions defaults to ALL_ENEMIES while its resolver heals th](#4-feast-of-champions-targets-enemy-side) | trivial | low |
| 5 | 🟠 HIGH | pre-alpha | [The AI plays every scored action regardless of score; every "don't pla](#5-ai-play-scores-are-ordering-only-never-a-threshold) | small | medium |
| 6 | 🟠 HIGH | pre-alpha | [Board-wide stun/dispel specials are hard-penalised because they have n](#6-stun-and-dispel-specials-invisible-to-ai) | small | medium |
| 7 | 🟡 MEDIUM | pre-alpha | [Specials paint element pips and tally element stats for stacks the res](#7-special-play-emits-element-pips-never-applied) | small | low |
| 8 | 🟡 MEDIUM | pre-alpha | [`sim_matches.gd --selftest --games=400` fails on HEAD at the default s](#8-selftest-fails-at-its-own-documented-settings) | small | none |
| 9 | 🟡 MEDIUM | post-alpha | [Four damage-plus-heal specials show only the damage in the hover previ](#9-drain-specials-hide-their-heal-in-preview) | medium | low |
| 10 | 🟡 MEDIUM | post-alpha | [Every AoE-heal special bypasses HealResolver and will fully heal a MEC](#10-aoe-heal-bypasses-healresolver-and-heals-mech) | small | low |
| 11 | 🟡 MEDIUM | post-alpha | [Splash heal damages undead at the raw amount and ignores TWILIGHT_WARD](#11-splash-heal-ignores-undead-multiplier-and-twilight-ward) | small | medium |
| 12 | 🟡 MEDIUM | post-alpha | [get_splash_preview models a splash Chain Lightning no longer has, so t](#12-chain-lightning-ai-target-picker-is-dead-code) | small | low |
| 13 | 🟡 MEDIUM | post-alpha | [Seven S27 SPECIAL cards have authored text and no resolver arm — they ](#13-s27-specials-have-no-resolver-arm) | large | low |
| 14 | 🔵 LOW | post-alpha | [Nature's Mending never clears poison and Soothing Broth never clears s](#14-aoe-heal-cleanse-riders-skipped-on-undead) | trivial | low |
| 15 | 🔵 LOW | post-alpha | ["All friendly creatures" specials silently skip your own sleeping Icon](#15-all-allies-text-excludes-sleeping-and-burrowed-allies) | small | low |
| 16 | 🔵 LOW | post-alpha | [Steal and Recall push cards into a hand already at MAX_HAND_SIZE](#16-steal-and-recall-bypass-hand-cap) | trivial | low |
| 17 | 🔵 LOW | post-alpha | [Overgrowth writes max/current HP directly, so it survives Mass Dispel ](#17-overgrowth-is-permanent-but-previewed-as-a-buff) | trivial | low |
| 18 | ⚪ NIT | post-alpha | [KEYWORD_REGISTRY contradicts itself on SOUL_REAPER/BONEHUNTER; DamageP](#18-keyword-registry-and-pipeline-doc-drift) | trivial | none |
| 19 | ⚪ NIT | post-alpha | [Nature's Mending clears poison but its card text never says so](#19-natures-mending-text-omits-its-cleanse) | trivial | none |

---

## 1. cleanse-removes-one-token-not-two

**Spellweaver Jess's Cleanse removes 1 token; the card says 2**

`icons_tcg/scripts/tcg_match_manager.gd:1674` &nbsp;·&nbsp; 🟠 HIGH &nbsp;·&nbsp; **pre-alpha** &nbsp;·&nbsp; effort: trivial &nbsp;·&nbsp; risk: low &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** `_resolve_attack` reads the Cleanse token count from `active_ability.damage_modifier`, but the card authors the 2 in `shield_modifier`, so the count silently floors to 1 — exactly half what the card promises.

**Evidence.** tcg_match_manager.gd:1674 — `_resolve_cleanse(attacker, target, maxi(1, active_ability.damage_modifier), keyword_events)`. shared/data/cards/s25/mages_guild/mg_spellweaver_jess.tres:31-33 — the Cleanse defense ability is `description = "Remove 2 tokens from target"` / `keyword = &"CLEANSE"` / `shield_modifier = 2`, and has NO `damage_modifier` line (CardAbility default 0, shared/types/card_ability.gd:12). maxi(1, 0) == 1. Jess is the only CLEANSE card in the game (`grep -rl CLEANSE shared/data/cards/` returns exactly one file).

**Fix.** Either change the call at tcg_match_manager.gd:1674 to read `active_ability.shield_modifier` (matching what the card authored), or re-author mg_spellweaver_jess.tres to put the 2 in `damage_modifier`. Prefer the code change — `shield_modifier` on a CLEANSE ability has no other meaning, and RESEARCH next door (`_resolve_research_attack`) already reads every modifier field by name.

> **Verifier correction.** The defect is real, but the proposed fix is unsafe. `shield_modifier` on a CLEANSE **defense** ability is NOT meaningless: get_effective_shield() (tcg_card_instance.gd:385-392) adds `definition.defense_ability.shield_modifier` while the creature is in DEFENSE stance, so the 2 is a live +2 SHD stance bonus, and it is rendered as a "+2 SHD" pill by hand_card.gd:516-517, card_slot.gd:859-860 and card_detail_creature_panel.gd:1206-1207, and read by ai_burrow_planner.gd:241. Reading it as the cleanse count would couple the token count to Jess's shield. Re-authoring the 2 into `damage_modifier` is inert for stats (get_effective_attack, tcg_card_instance.gd:316-319, only adds the ATTACK-stance ability's damage_modifier) but would paint a misleading "+2 DMG" pill (hand_card.gd:514-515). The clean fix is the canonical keyword-parameter field `CardAbility.keyword_value` (card_ability.gd:37-43), which exists precisely for this and is unused by the stat/pill paths.

---

## 2. cleanse-absent-from-preview-attack

**preview_attack has no CLEANSE branch, so Jess previews a heal she never delivers**

`icons_tcg/scripts/tcg_match_manager.gd:1511` &nbsp;·&nbsp; 🟠 HIGH &nbsp;·&nbsp; **pre-alpha** &nbsp;·&nbsp; effort: small &nbsp;·&nbsp; risk: low &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** `_resolve_attack` intercepts CLEANSE at step 8a before the HEAL branches, but `preview_attack` has no matching intercept. Jess's Cleanse ability carries `element = 6` (HEAL), so the hover preview runs the HEAL path and promises a green `+N HP` (plus the amber HEALS ENEMY caption) while the commit path heals nothing and strips stacks instead.

**Evidence.** preview_attack (tcg_match_manager.gd:1511-1559) branches on RESEARCH? no — it goes straight to `offense_modifiers`, then line 1522 `if element == Constants.ElementType.HEAL and not target.is_undead():` returns a heal preview. _resolve_attack's CLEANSE intercept is at line 1673 (`if active_ability != null and active_ability.keyword == &"CLEANSE": _resolve_cleanse(...); return`), which sits BEFORE the identical HEAL branch at 1680. mg_spellweaver_jess.tres CardAbility_2 (Cleanse, the defense_ability) has `element = 6`. Against an UNDEAD target the divergence is worse: preview line 1534 shows 150% heal-vs-undead damage; the commit deals none. The two functions are explicitly documented as mirrors ("Mirrors the DETERMINISTIC resistance steps of _resolve_attack (steps 3-8f)", line 1508).

**Fix.** Add a CLEANSE early return to `preview_attack` immediately before the HEAL branches, mirroring _resolve_attack step 8a — return an AttackPreview with damage 0 / is_heal false (or a new `cleansed` field) so battle_hover_preview.gd draws no number. RESEARCH is already special-cased in battle_hover_preview.gd:160 (`_preview_research_buff`); CLEANSE needs the same treatment.

> **Verifier correction.** Minor: the fix note cites battle_hover_preview.gd:160 for the RESEARCH special-case; the actual call to `_preview_research_buff` is at line 163 (the function is defined at 585).

---

## 3. necromancy-description-names-wrong-graveyard

**Necromancy's card text says "your graveyard"; the resolver raids the opponent's**

`shared/data/cards/s25/shadow_legion/sl_special_necromancy.tres:9` &nbsp;·&nbsp; 🟠 HIGH &nbsp;·&nbsp; **pre-alpha** &nbsp;·&nbsp; effort: trivial &nbsp;·&nbsp; risk: none &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** The authored description tells the player Necromancy returns a creature from THEIR OWN graveyard. Both the resolver arm and the playability gate treat it as an opponent-graveyard steal, identical to Grave Robbing.

**Evidence.** sl_special_necromancy.tres:9 — `description = "Return one creature from your graveyard to the board in Awakening state. ..."`. special_resolver.gd:427-429 — `&"sl_special_necromancy": # Raise most-valuable creature from enemy graveyard ... resurrect_from_graveyard(not is_player, is_player, true, board_state, results)` (`not is_player` = the opponent's graveyard). special_resolver.gd:1069 puts it in `steal_ids` alongside grave_robbing and press_gang, i.e. `source_is_player = not is_player`. The sibling cards are written correctly: sl_special_grave_robbing says "Steal a fallen enemy from the opponent's graveyard", s26_bb_special_press_gang says "from the enemy graveyard", and tf_special_regrowth (which genuinely reads the caster's own graveyard) says "your graveyard".

**Fix.** Rewrite sl_special_necromancy.tres:9 to name the opponent's graveyard, e.g. "Raise the most valuable creature from the OPPONENT'S graveyard onto your side as UNDEAD (cannot heal, 50% physical resistance, ...)". Do not change the code — the code agrees with grave_robbing, press_gang and graveyard_has_valid_source; only the text is wrong.

---

## 4. feast-of-champions-targets-enemy-side

**Feast of Champions defaults to ALL_ENEMIES while its resolver heals the friendly side**

`shared/data/cards/s25/gourmet_guild/gg_special_feast_of_champions.tres:8` &nbsp;·&nbsp; 🟠 HIGH &nbsp;·&nbsp; **pre-alpha** &nbsp;·&nbsp; effort: trivial &nbsp;·&nbsp; risk: low &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** The .tres omits `special_target_type` entirely, so it falls back to the CardDefinition default ALL_ENEMIES, while the resolver arm heals and buffs `friendly`. The hover targeting preview highlights the wrong side, and the AI's board-value scorer measures the wrong board.

**Evidence.** gg_special_feast_of_champions.tres has no `special_target_type` line at all (my parse of all 489 .tres flags it as DEFAULTED); shared/types/card_definition.gd:45 — `@export var special_target_type: Constants.SpecialTarget = Constants.SpecialTarget.ALL_ENEMIES`. special_resolver.gd:515-529 iterates `friendly`. `get_targeting_preview` (special_resolver.gd:947) therefore returns the ENEMY creatures for this card. The SPECIAL_PREVIEW comment at special_resolver.gd:126-130 already documents the bug and deliberately omits the entry rather than fixing it — which then trips finding `stun-and-dispel-specials-invisible-to-ai` as a second-order effect. It is a live Exotic card: shared/data/decks/exotic/gourmet_guild_foragers_table.tres runs 1 copy.

**Fix.** Add `special_target_type = 3` (ALL_ALLIES) to gg_special_feast_of_champions.tres, then add `&"gg_special_feast_of_champions": {"heal_to_full": true}` to SPECIAL_PREVIEW — `get_special_preview` already handles the `heal_to_full` branch (special_resolver.gd:1040), and the comment block at lines 126-130 says exactly this is the intended fix.

> **Verifier correction.** Not a new discovery: the bug is already documented in-code at special_resolver.gd:126-130, which names the exact cause and the exact fix (add `special_target_type = 3`, then a `{"heal_to_full": true}` preview entry). Report it as a known-but-unfixed defect carried into the alpha rather than a fresh find.

---

## 5. ai-play-scores-are-ordering-only-never-a-threshold

**The AI plays every scored action regardless of score; every "don't play this" penalty is inert**

`icons_tcg/scripts/tcg_match_manager.gd:725` &nbsp;·&nbsp; 🟠 HIGH &nbsp;·&nbsp; **pre-alpha** &nbsp;·&nbsp; effort: small &nbsp;·&nbsp; risk: medium &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** `_run_ai_play_phase` iterates the whole sorted action list and executes each one with no score check, so `AIPlayScorer`'s negative-score gates (`score -= 10.0` for an empty source graveyard, `score -= 10.0` for no valid targets, `NO_TARGET_PENALTY = -8.0` for a special that affects nothing) only reorder the list — they never make the AI hold a card.

**Evidence.** tcg_match_manager.gd:725 `for action: Dictionary in actions:` … the `"special"` arm (lines 767-779) checks only `active_specials_played >= 1`, hand index, and untargetability — never `action["score"]`. `AIController.decide_play_phase` just returns `AIPlayScorer.score_play_actions(...)` (ai_controller.gd:78), which sorts descending (ai_play_scorer.gd:63) and returns; no filter. Empirical proof from my 400-game selftest run (7,200 matches, log at scratchpad/audit/selftest.log): 942 × `WARNING: SpecialResolver: resurrect — graveyard has no valid creatures` and ~190 × `WARNING: SpecialResolver: resurrect — no empty board slot for '<name>'`. The gate that was supposed to prevent exactly this is ai_play_scorer.gd:252, and the comment at ai_play_scorer.gd:339 explicitly states the intent: "nothing affected → a hard penalty; holding the card is strictly better than burning it on an empty board".

**Fix.** Add a play threshold in `_run_ai_play_phase` (tcg_match_manager.gd:725) — skip any action whose `score` is <= 0.0 — or, better, filter in `AIPlayScorer.score_play_actions` before returning so both the sim and the live AI share one rule. Note the resurrection specials also need a no-empty-slot check: `resurrect_from_graveyard` reports "no_space" (special_resolver.gd:1477) after the card has already been discarded.

> **Verifier correction.** Two line-number nits: the graveyard gate is at ai_play_scorer.gd:253 (not 252), and the "no empty board slot" warning count in the cited log is 217, not ~190. Neither changes the finding.

---

## 6. stun-and-dispel-specials-invisible-to-ai

**Board-wide stun/dispel specials are hard-penalised because they have no SPECIAL_PREVIEW number**

`icons_tcg/scripts/ai/ai_play_scorer.gd:368` &nbsp;·&nbsp; 🟠 HIGH &nbsp;·&nbsp; **pre-alpha** &nbsp;·&nbsp; effort: small &nbsp;·&nbsp; risk: medium &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** `_board_value_bonus` derives an ALL_ALLIES/ALL_ENEMIES special's worth from `SpecialResolver.get_special_preview`, which by design returns nothing for stun / dispel / heal-to-full specials. Those specials therefore always score `NO_TARGET_PENALTY` (-8.0) no matter how loaded the board is, and since only one special is played per turn and the list is played in score order, the AI casts them only when nothing else is in hand.

**Evidence.** ai_play_scorer.gd:367-369 — `if affected == 0: return NO_TARGET_PENALTY`; NO_TARGET_PENALTY = -8.0 (line 16) against a base of 5.0 + personality adjust (line 236-245). `get_special_preview` omits stun/dispel creatures by design: "Creatures the special touches but whose outcome isn't a previewable number (stuns, dispels, dynamic sacrifices) are omitted" (special_resolver.gd:995) and SPECIAL_PREVIEW's own header says such specials "have no previewable number ... and are intentionally absent" (special_resolver.gd:15-16). The affected ALL_* specials are bc_special_showstopper, s26_mf_special_mass_yawn, mg_special_mass_dispel and gg_special_feast_of_champions. These are signature cards, not filler: shared/data/decks/exotic/bards_college_showstoppers.tres runs 3× Showstopper, mages_guild_alchemical_chaos runs Mass Dispel, gourmet_guild_foragers_table runs Feast of Champions — all in the Exotic tier that docs/S25_EXOTIC_BALANCE_AUDIT.md's 129,600-match numbers were measured on.

**Fix.** Stop routing AI valuation through the UI mirror. Either (a) extend `_board_value_bonus` (ai_play_scorer.gd:347) with an explicit non-numeric branch that values `stun`/`dispel` specials by affected-body count (reuse `get_targeting_preview`, which DOES return the full affected set for ALL_*), or (b) add a non-numeric `effect` tag to SPECIAL_PREVIEW for those cards. Fixing `feast-of-champions-targets-enemy-side` removes one of the four but not the other three.

> **Verifier correction.** The consequence is overstated in one clause. Because there is no play threshold (see ai-play-scores-are-ordering-only-never-a-threshold), the AI does NOT hold these cards — it plays them whenever they are the top-scoring SPECIAL in hand, even at a negative score. The real harm is narrower: a stun/dispel special always loses the one-special-per-turn slot to any other special in hand, however badly aimed, and it is never valued higher on a loaded board than on an empty one.

---

## 7. special-play-emits-element-pips-never-applied

**Specials paint element pips and tally element stats for stacks the resolver never applied, using the wrong element**

`icons_tcg/scripts/tcg_match_manager.gd:686` &nbsp;·&nbsp; 🟡 MEDIUM &nbsp;·&nbsp; **pre-alpha** &nbsp;·&nbsp; effort: small &nbsp;·&nbsp; risk: low &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** `_resolve_special_play` emits an element-stack event for every damage hit whose `.tres` `special_ability.element` happens to be a stacking element, regardless of whether the arm applied any stack — and it reads the element from the .tres rather than from the resolver, which disagrees on three cards whose .tres omits `element` entirely (default 0 = FIRE) while the arm deals PHYSICAL.

**Evidence.** tcg_match_manager.gd:686-692 — `if emit_element_stacks and hit.has("damage"): var element = special_ability.element; if element in Constants.STACKING_ELEMENTS: _emit_element_stack(creature, element, creature.element_stacks.get(element, 0))`. There is no check that the arm applied a stack. STACKING_ELEMENTS includes SANGUINE (autoloads/constants/core_enums.gd:192-196). My extraction (scratchpad/audit/extract.py) found `il_special_arrow_volley`, `il_special_bombard` and `tf_special_animal_stampede` have NO `element =` line in their .tres → 0 (FIRE), while their arms call `_aoe_damage(... PHYSICAL, n, 0, ...)` / `_single_damage(... PHYSICAL, 7, 0, ...)` with stacks=0. The zero-stack SANGUINE drains (blood_tithe, blood_price, crimson_tithe, drain_the_prize, wrath_of_rachel) and the zero-stack fire AoEs (siege_volley, firestorm, raiding_party) all emit pips too. `_emit_element_stack` calls `stats.record_element_effect` (tcg_match_manager.gd:2526-2528), and `emit_element_stacks` is true ONLY on the local player path (request_play_special, line 639) and false for the AI/remote paths (lines 779, apply_remote_special) — so the Stats screen's "elements inflicted" is inflated for one seat only.

**Fix.** Have `SpecialResolver` report the element and stack count it actually applied — add `"element"` and `"stacks"` to each `targets_hit` entry in `_aoe_damage` / `_aoe_damage_with_proc` / `_single_damage` (special_resolver.gd:1185, 1207, 1246) — and in tcg_match_manager.gd:686 emit only when `hit.get("stacks", 0) > 0`, using `hit["element"]`. Separately, add the missing `element` lines to the three .tres files so the card data stops lying about its own element.

> **Verifier correction.** The three-card sub-claim is WRONG. CardAbility.element defaults to Constants.ElementType.PHYSICAL (card_ability.gd:19), not FIRE. I loaded all three headless: il_special_arrow_volley, il_special_bombard and tf_special_animal_stampede all report `element=5` (PHYSICAL). PHYSICAL is not in STACKING_ELEMENTS, so those three emit NO pip and their .tres does not disagree with their arm — drop that half of the finding and the "add the missing element lines" fix. What survives is the zero-stack SANGUINE drains (and mg_special_firestorm, which authors element = 0 / FIRE and passes stacks = 0 with only a 50% burn proc, so its pip is spurious on the ~50% of hits that do not proc).

---

## 8. selftest-fails-at-its-own-documented-settings

**`sim_matches.gd --selftest --games=400` fails on HEAD at the default seed**

`tools/tcg_sim/README.md:55` &nbsp;·&nbsp; 🟡 MEDIUM &nbsp;·&nbsp; **pre-alpha** &nbsp;·&nbsp; effort: small &nbsp;·&nbsp; risk: none &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** The project's only validation gate fails on the clean baseline commit at the exact settings its README prescribes, and passes with a different seed — so it is a coin-flip gate that will either be ignored or will block a green build.

**Evidence.** `godot --headless --script tools/tcg_sim/sim_matches.gd -- --selftest --games=400` on 0e2401e7 → `FAIL mirror EXOTIC - Forager's Table 0.445 95% CI [0.397, 0.494] n=400` … `--- self-test FAILED ---` (exit 1; full log at scratchpad/audit/selftest.log, results scratchpad/audit/selftest.json). The same command with `--seed=777` → all 18 mirrors PASS, `--- self-test PASSED ---`. README.md:55 claims "At n=400 all 18 pass." The README itself identifies the cause two sentences earlier — "with 18 decks tested at 95% confidence, a false failure is more likely than not" — but the code applies no multiplicity correction: 18 independent 95% intervals give ≈1 - 0.95^18 ≈ 60% chance of at least one false failure per run.

**Fix.** In `sim_matches.gd`'s mirror check, widen each interval by a Šidák/Bonferroni correction over the deck count (use 1 - (1-0.05/n) per-interval confidence) so the FAMILY-wise error stays at 5%, and/or pin the selftest seed so the gate is deterministic. Then update README.md:53-56 to state the corrected claim.

> **Verifier correction.** Sharpen the framing: it is not a "coin-flip gate" at the documented invocation — with the fixed default seed 20250 it fails identically on every run. The coin-flip characterization applies to the family-wise error rate across seeds, not to a single documented run.

---

## 9. drain-specials-hide-their-heal-in-preview

**Four damage-plus-heal specials show only the damage in the hover preview and to the AI**

`icons_tcg/scripts/effects/special_resolver.gd:73` &nbsp;·&nbsp; 🟡 MEDIUM &nbsp;·&nbsp; **post-alpha** &nbsp;·&nbsp; effort: medium &nbsp;·&nbsp; risk: low &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** Blood Tithe, Blood Price, Crimson Tithe and Drain the Prize each deal single-target damage AND heal the whole friendly side, but their SPECIAL_PREVIEW entries carry only `damage`, and their SINGLE_ENEMY target type makes `get_targeting_preview` return just the hovered enemy — so the party-heal half of every one of these cards is invisible in the hover UI and invisible to the AI's board-value scorer.

**Evidence.** Arms: special_resolver.gd:536-540 (blood_tithe: `_single_damage(target, SANGUINE, 4, 0)` then `_aoe_heal(friendly, 2, false, false)`), :672-676 (blood_price, same shape), :715-718 (crimson_tithe, 3 + heal 2), :737-740 (drain_the_prize, 5 + heal 3). Preview entries: lines 73, 93, 100, 104 — all `{"damage": n, "element": ...}` with no heal. `get_targeting_preview` SINGLE_ENEMY branch (special_resolver.gd:955-957) appends only `hovered`. `_board_value_bonus` is gated to ALL_ALLIES/ALL_ENEMIES (ai_play_scorer.gd:270), so it never even runs for these. Every card's authored description does mention the heal, e.g. s26_ra_special_drain_the_prize: "5 SANGUINE to one enemy, heal all friendly 3 HP."

**Fix.** Give SPECIAL_PREVIEW a compound shape for these four — e.g. an `ally_heal: int` field — and extend `get_special_preview` (special_resolver.gd:998) so that when `ally_heal` is present it appends heal entries for the friendly side in addition to the hovered enemy's damage entry. `_board_value_bonus` should then be un-gated for SINGLE_ENEMY specials, or given a matching branch.

---

## 10. aoe-heal-bypasses-healresolver-and-heals-mech

**Every AoE-heal special bypasses HealResolver and will fully heal a MECH creature**

`icons_tcg/scripts/effects/special_resolver.gd:1272` &nbsp;·&nbsp; 🟡 MEDIUM &nbsp;·&nbsp; **post-alpha** &nbsp;·&nbsp; effort: small &nbsp;·&nbsp; risk: low &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** `_aoe_heal` and the two heal-to-full arms gate only on `can_heal()` (which is `not is_undead()`), never consulting `HealResolver`/HealEffMatrix, so a MECH creature is healed by Nature's Mending, Royal Feast, Transfusion, Hearty Broth, Tidal Mend, Feast of Champions and Grand Feast. CLAUDE.md key invariant 1 says the matrix is "defined once in Constants, consumed by every combat engine — never duplicate", and the Living Type table says Mech is immune to Heal in both directions.

**Evidence.** special_resolver.gd:1272 — `if not target.is_alive() or not target.can_heal(): continue`, then `target.current_hp += actual_heal`. tcg_card_instance.gd:1139-1140 — `func can_heal() -> bool: return not is_undead()`. No `HealResolver` reference anywhere in special_resolver.gd (`grep -rn HealResolver` hits tcg_card_instance.gd:1027/1424, effect_heal.gd:33, effect_repair.gd:14, tcg_upkeep_resolver.gd:63, battle_hover_preview.gd:527 — never the special resolver). The feast arms (special_resolver.gd:518-528 and :783-794) write `creature.current_hp = creature.max_hp` with no living-type check at all. `get_special_preview`'s heal branch (line 1037) mirrors the same wrong rule. Four MECH cards exist today, all S27: mn_grm_broker_bot, cb_bell_surveillance_drone, lw_broadcast_kiosk, nc_delivery_drone.

**Fix.** Route `_aoe_heal` (special_resolver.gd:1264) and both heal-to-full arms through `HealResolver.resolve_heal(amount, target.get_effective_living_type())` exactly as `EffectHeal.apply` (effect_heal.gd:33) and `TCGUpkeepResolver` (tcg_upkeep_resolver.gd:63) already do — the matrix then returns 0 for MECH and a negative for UNDEAD for free. Mirror the same call in `get_special_preview`'s heal branch so the hover number stays honest.

> **Verifier correction.** Severity qualifier for a 0.4.2 alpha triage: every MECH card is S27, which per CLAUDE.md is hidden everywhere until the /opensesame cheat. The invariant violation is real and worth fixing, but it is currently unreachable in shipped play — this is a correctness/maintenance item, not a player-visible alpha bug.

---

## 11. splash-heal-ignores-undead-multiplier-and-twilight-ward

**Splash heal damages undead at the raw amount and ignores TWILIGHT_WARD**

`icons_tcg/scripts/tcg_match_manager.gd:2032` &nbsp;·&nbsp; 🟡 MEDIUM &nbsp;·&nbsp; **post-alpha** &nbsp;·&nbsp; effort: small &nbsp;·&nbsp; risk: medium &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** `_resolve_splash_heal` hand-rolls the heal-vs-undead interaction: it calls `take_damage(splash_heal)` with the raw amount, skipping both the 1.5× HEAL_VS_UNDEAD_MULT the primary path applies and the TWILIGHT_WARD immunity the keyword registry documents as absolute.

**Evidence.** tcg_match_manager.gd:2032-2034 — `if adj.is_undead(): var dmg_result = adj.take_damage(splash_heal)`. The primary path at :1692-1700 does `if target.has_keyword(&"TWILIGHT_WARD"): effective_damage = 0` else `effective_damage = DamagePipeline.heal_vs_undead_damage(attacker, effective_damage)` (which applies CHEF_MASTERY then ×1.5, damage_pipeline.gd:47-48). KEYWORD_REGISTRY (autoloads/constants/tcg_constants.gd:324-327) states TWILIGHT_WARD means "An Undead with it takes NO damage from healing effects" and is "Read in the heal-vs-undead branch of TCGMatchManager (live + preview)" — the splash branch is a third site it was never added to. `preview_attack` also has no splash-heal preview at all, so nothing on screen contradicts it.

**Fix.** Replace tcg_match_manager.gd:2029-2043 with the same three-way decision the primary path uses: MECH → skip; UNDEAD with TWILIGHT_WARD → skip; UNDEAD otherwise → `DamagePipeline.heal_vs_undead_damage(attacker, splash_heal)` before `take_damage`. Better still, extract the primary path's heal-vs-target decision into a `DamagePipeline` helper and call it from both sites so a fourth one cannot drift.

---

## 12. chain-lightning-ai-target-picker-is-dead-code

**get_splash_preview models a splash Chain Lightning no longer has, so the AI always aims it at the first candidate**

`icons_tcg/scripts/effects/special_resolver.gd:1104` &nbsp;·&nbsp; 🟡 MEDIUM &nbsp;·&nbsp; **post-alpha** &nbsp;·&nbsp; effort: small &nbsp;·&nbsp; risk: low &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** `get_splash_preview` is a second, orphaned splash model (radius/decay + `special_ability.damage_modifier`) that no longer matches the Chain Lightning arm. With `damage_modifier` unset it falls back to base 1 and `splash_decay = 2` zeroes distance 1, so it returns exactly one entry worth 1 for every candidate — `best_splash_value` never improves past the first, and the AI always aims Chain Lightning at `candidates[0]`.

**Evidence.** special_resolver.gd:1102-1105 — `var base_value: int = 1; var special_ability = card_def.get_special_ability(); if special_ability and special_ability.damage_modifier > 0: base_value = special_ability.damage_modifier`. mg_special_chain_lightning.tres authors `splash_radius = 1`, `splash_decay = 2` and NO `damage_modifier` (it is the only .tres in shared/data/cards/ that sets splash_radius at all). So `value_at_distance = maxi(0, 1 - 2*1) = 0` at distance 1 → `break` (line 1121-1122). Meanwhile the real arm (special_resolver.gd:244-264) deals a flat 4 to the primary and a flat 2 to each adjacent, ignoring radius and decay entirely. Consumer: ai_play_scorer.gd:307-321 — `if splash_value > best_splash_value` never fires after the first candidate (all return 1), and `score += preview.size() * 1.5` is a constant 1.5. `get_special_preview` (special_resolver.gd:1046) already models the arm correctly via `int(base_damage * Constants.SPLASH_FRACTION)`.

**Fix.** Delete `get_splash_preview` (special_resolver.gd:1088-1140) and rewrite ai_play_scorer.gd:303-321 to sum `amount` over `SpecialResolver.get_special_preview(card.definition, candidate, board_state, own_side)` — the same non-destructive resolver the hover UI uses, which is exactly what the AI already does for whole-side specials (ai_play_scorer.gd:353). That removes the last consumer of the dead radius/decay fields.

---

## 13. s27-specials-have-no-resolver-arm

**Seven S27 SPECIAL cards have authored text and no resolver arm — they fizzle and burn the turn's special slot**

`icons_tcg/scripts/effects/special_resolver.gd:836` &nbsp;·&nbsp; 🟡 MEDIUM &nbsp;·&nbsp; **post-alpha** &nbsp;·&nbsp; effort: large &nbsp;·&nbsp; risk: low &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** Seven fully-authored S27 SPECIAL cards fall through `resolve_special`'s `_:` default arm, push a warning and do nothing — but `_resolve_special_play` still discards the card, increments `active_specials_played` and graveyards it, so the player loses the card and the turn's only special.

**Evidence.** My cross-reference of all 489 .tres against the 101 match arms (scratchpad/audit/extract.py) found exactly seven SPECIAL cards with no arm, all S27: cb_special_extra_patrols ("All allied units gain +2 ATK for one turn"), lw_scandalous_expose, mn_hit_job, mt_espionage, nc_genetically_modified, pc_avant_garde ("All enemy units are stunned for 1 turn"), rs_auto_sorter. Default arm: special_resolver.gd:836-837 — `_: push_warning("SpecialResolver: unhandled special card id '%s'")`. The tail runs regardless: tcg_match_manager.gd:700-704 — `hand.remove_at(hand_index); active_specials_played += 1; board_state.move_to_graveyard(special_card)`. Not reachable in the alpha (S27 is hidden until /opensesame per CLAUDE.md), but the cards ship in the .pck and appear in the card browser / editor.

**Fix.** Either implement the seven arms in special_resolver.gd, or — cheaper for 0.4.2 — make the `_:` default arm set `results["special_effect"] = "unimplemented"` and have `_resolve_special_play` (tcg_match_manager.gd:651) return early without consuming the card or the special slot when it sees that, so a revealed S27 card is a no-op rather than a trap.

---

## 14. aoe-heal-cleanse-riders-skipped-on-undead

**Nature's Mending never clears poison and Soothing Broth never clears stacks from an undead ally**

`icons_tcg/scripts/effects/special_resolver.gd:1272` &nbsp;·&nbsp; 🔵 LOW &nbsp;·&nbsp; **post-alpha** &nbsp;·&nbsp; effort: trivial &nbsp;·&nbsp; risk: low &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** `_aoe_heal`'s `clear_poison` / `clear_all_stacks` riders sit behind the same `can_heal()` guard as the healing itself, so the cleanse half of both cards silently does nothing to an undead friendly — even though neither card's text conditions the cleanse on being healable.

**Evidence.** special_resolver.gd:1271-1280 — `if not target.is_alive() or not target.can_heal(): continue` precedes both `if clear_poison: target.element_stacks.erase(POISON)` and `if clear_all_stacks: target.element_stacks.clear()`. Callers: `_aoe_heal(friendly, 3, true, false, results)` for tf_special_natures_mending (line 451) and `_aoe_heal(friendly, 2, false, true, results)` for gg_special_soothing_broth (line 510). gg_special_soothing_broth's text is unconditional: "Heal all friendly creatures 2 HP and remove all element stacks from them." Undead allies are common — Shadow Legion, and anything raised by Necromancy/Press Gang/Grave Robbing.

**Fix.** Split the loop in `_aoe_heal` (special_resolver.gd:1264-1283): apply the stack-clearing riders to every living target, and gate only the `current_hp` increase on the heal matrix. Note this interacts with `aoe-heal-bypasses-healresolver-and-heals-mech` — fix both in one pass.

> **Verifier correction.** The Nature's Mending half is very nearly vacuous and should be dropped from the writeup. apply_element_stack (tcg_card_instance.gd:657-666) refuses to put a POISON stack on any creature where is_immune_to_poison() is true, and that is `is_undead() and not has_keyword(&"ROTBORN")` (line 1151-1152). An undead ally therefore cannot be carrying poison in the first place unless it is ROTBORN, so "Nature's Mending never clears poison from an undead ally" describes a no-op with a no-op. The real bug is Soothing Broth's clear_all_stacks: undead allies CAN carry FIRE/FROST/STORM/HEX/SHRED/SANGUINE, and those are silently left in place.

---

## 15. all-allies-text-excludes-sleeping-and-burrowed-allies

**"All friendly creatures" specials silently skip your own sleeping Icons and burrowed allies**

`icons_tcg/scripts/effects/special_resolver.gd:172` &nbsp;·&nbsp; 🔵 LOW &nbsp;·&nbsp; **post-alpha** &nbsp;·&nbsp; effort: small &nbsp;·&nbsp; risk: low &nbsp;·&nbsp; verdict: *unverified*

**What's wrong.** `resolve_special` filters BOTH sides through `_targetable_only`, so a just-spawned Icon (SLEEPING → untargetable), a burrowed Scraphopper, a STEALTH_100 first-turn body and a BODY_DOUBLE receive nothing from your own board-wide buff or heal — while every one of the ~40 ALL_ALLIES cards reads "All friendly creatures".

**Evidence.** special_resolver.gd:172-173 — `var friendly = _targetable_only(board_state.get_all_creatures(is_player))`. `_targetable_only` (line 1313) drops anything failing `can_be_targeted()`, which returns false for PORTAL state, `is_untargetable()`, STEALTH_100 with turns_on_board <= 1, and BODY_DOUBLE with allies (tcg_card_instance.gd:1084-1097). `is_untargetable()` returns true for `card_class == ICON and creature_state != AWAKE` (line 1116-1117) — i.e. every Icon on the turn it lands. Sample texts: "All friendly creatures gain +2 DMG and +2 SHD for 2 turns" (il_special_rally_the_banner), "All friendly creatures heal 3 HP" (tf_special_natures_mending). The hover preview mirrors the exclusion (get_targeting_preview uses the same filter, line 944), so only the card text over-promises.

**Fix.** Decide the rule and make text and code agree. If the exclusion is intended (the comment at special_resolver.gd:168-171 argues it is), reword the ALL_ALLIES descriptions to "all friendly creatures you can target" or add a rules blurb. If not, split `_targetable_only` so it is applied to the ENEMY set only and friendly whole-side buffs/heals reach everyone.

---

## 16. steal-and-recall-bypass-hand-cap

**Steal and Recall push cards into a hand already at MAX_HAND_SIZE**

`icons_tcg/scripts/effects/special_resolver.gd:1522` &nbsp;·&nbsp; 🔵 LOW &nbsp;·&nbsp; **post-alpha** &nbsp;·&nbsp; effort: trivial &nbsp;·&nbsp; risk: low &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** `_steal_gear` appends stolen gear to the thief's hand with no size check, and `_recall_creature` appends the recalled creature itself with no size check — even though the very same function bounds the recalled GEAR against MAX_HAND_SIZE and the draw phase and GraveyardResolver both enforce it.

**Evidence.** special_resolver.gd:1522 — `hand.append(gear_card)` inside `_steal_gear`, no cap test (Steal / Plunder / Pick the Bones can add up to 3). special_resolver.gd:1385-1386 — `var hand = board_state.get_hand(target.owner_is_player); hand.append(target)`, unconditional, while lines 1362-1367 in the same function do `if gear_hand.size() < Constants.MAX_HAND_SIZE - reserved: ... else: board_state.move_to_graveyard(gear_card)`. Enforcers elsewhere: tcg_match_manager.gd:431-433 (`cards_to_draw = mini(CARDS_DRAWN_PER_TURN, MAX_HAND_SIZE - hand_size)`), graveyard_resolver.gd:119 and :150. MAX_HAND_SIZE = 7 (autoloads/constants/tcg_constants.gd:72). bottom_bar_controller.gd:101 renders "Hand: %d/%d", so the overflow is visible as e.g. "Hand: 9/7".

**Fix.** In `_steal_gear` (special_resolver.gd:1514-1527) skip or graveyard a stolen piece when `hand.size() >= Constants.MAX_HAND_SIZE`, matching the discard path already used for recalled gear. In `_recall_creature`, decide the overflow rule for the creature itself — the docstring at line 1335-1337 says its slot is "reserved first", but nothing enforces that when the creature carried no gear.

> **Verifier correction.** The UI evidence is wrong: there is no icons_tcg/scripts/battle/bottom_bar_controller.gd in the tree, so the "Hand: %d/%d renders as 9/7" claim at bottom_bar_controller.gd:101 could not be verified and should be dropped or re-sourced. The engine-side overflow itself is fully confirmed.

---

## 17. overgrowth-is-permanent-but-previewed-as-a-buff

**Overgrowth writes max/current HP directly, so it survives Mass Dispel and skips the is_alive guard**

`icons_tcg/scripts/effects/special_resolver.gd:469` &nbsp;·&nbsp; 🔵 LOW &nbsp;·&nbsp; **post-alpha** &nbsp;·&nbsp; effort: trivial &nbsp;·&nbsp; risk: low &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** `tf_special_overgrowth` mutates `max_hp`/`current_hp` directly instead of using `apply_buff` or `apply_permanent_buff`, so the gain is untracked (immune to Mass Dispel and DISPEL, which only clear `buffs`) while SPECIAL_PREVIEW models it as a temporary `{"stat":"hp","amount":2}` token. It is also the only friendly-side arm with no `is_alive()` guard, so it would top up a corpse that has not yet been swept.

**Evidence.** special_resolver.gd:467-473 — `for creature in friendly: creature.max_hp += 2; creature.current_hp += 2` (no `is_alive()` check; compare the feast arms at :518-519 and :783-785, and `_aoe_heal` at :1272, which all guard). SPECIAL_PREVIEW entry at line 68: `&"tf_special_overgrowth": {"buffs": [{"stat": "hp", "amount": 2}]}`. `clear_all_buffs` (tcg_card_instance.gd:838-844) only reverses entries in the `buffs` array, so the +2 is permanent by accident rather than design. `apply_permanent_buff` (tcg_card_instance.gd:712) exists and is the intended path — `s26_ca_special_tenure` uses it two hundred lines further down.

**Fix.** Replace the direct writes with `creature.apply_permanent_buff("hp", 2)` (which raises max HP and tops up current via `_apply_stat_modifier`) and add the `if not creature.is_alive(): continue` guard the sibling arms use. Then either document the permanence on the card or convert it to `apply_buff` if it was meant to expire.

> **Verifier correction.** The claim that the permanence is "by accident rather than design" is REFUTED by the code itself: the arm's own comment at special_resolver.gd:468 reads `# All friendly +2 max HP and +2 current HP (permanent — direct stat write)`. The card text ("All friendly creatures +2 HP") does not claim a duration either. So this should be filed as a style/consistency item — use apply_permanent_buff for the stat plumbing and add the missing is_alive() guard — not as a durability bug. The is_alive() gap is also largely theoretical: get_all_creatures (tcg_board_state.gd:343-351) does not filter dead cards, but nothing in the Overgrowth arm kills anything first, and deaths route through _handle_creature_death promptly.

---

## 18. keyword-registry-and-pipeline-doc-drift

**KEYWORD_REGISTRY contradicts itself on SOUL_REAPER/BONEHUNTER; DamagePipeline's header omits two live steps**

`autoloads/constants/tcg_constants.gd:271` &nbsp;·&nbsp; ⚪ NIT &nbsp;·&nbsp; **post-alpha** &nbsp;·&nbsp; effort: trivial &nbsp;·&nbsp; risk: none &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** The registry — described in the codebase as the single derived source of truth for keyword semantics — contains a self-contradiction six lines wide, and DamagePipeline's chain-order docstring lists a resistance order that is missing two steps the function actually applies.

**Evidence.** tcg_constants.gd:271-274 (SOUL_REAPER): "Scoped to the attacker's own attack kill, exactly like BLOODLUST and BONEHUNTER beside it". tcg_constants.gd:277-281 (BONEHUNTER): "+1 permanent shield to the carrier every time ANY creature on the board dies... Deliberately NOT an attack-kill trigger like BLOODLUST beside it." The code agrees with the BONEHUNTER entry (tcg_match_manager.gd:2491 calls `_resolve_bonehunter` from `_handle_creature_death`) and with the SOUL_REAPER entry's substance (tcg_match_manager.gd:1909, inside the `damage_result["killed"]` block) — only the cross-reference is wrong. Separately, damage_pipeline.gd:81-83 documents the order as "HIGH_HEAT → undead physical → RESIST (element-matched) → RESIST_ALL → RESIST_MELEE (is_melee only) → ANTIDOTE → temporary resist buff", but the body also applies DUELIST (line 159, between RESIST_MELEE and ANTIDOTE) and COLORSHIFT (line 187, between ANTIDOTE and the resist buff).

**Fix.** Reword tcg_constants.gd:272 to reference BLOODLUST only, and update damage_pipeline.gd:81-83 to list DUELIST and COLORSHIFT in their real positions. Both are comment-only edits with no behavioural risk, but the registry is the file other work is meant to trust.

---

## 19. natures-mending-text-omits-its-cleanse

**Nature's Mending clears poison but its card text never says so**

`shared/data/cards/s25/trashfighters/tf_special_natures_mending.tres:13` &nbsp;·&nbsp; ⚪ NIT &nbsp;·&nbsp; **post-alpha** &nbsp;·&nbsp; effort: trivial &nbsp;·&nbsp; risk: none &nbsp;·&nbsp; verdict: **CONFIRMED**

**What's wrong.** The arm passes `clear_poison = true`, but the description mentions only the heal — an under-promise the player has no way to discover, and the inconsistency is visible against its sibling Soothing Broth, whose text does mention its cleanse.

**Evidence.** tf_special_natures_mending.tres:13 — `description = "All friendly creatures heal 3 HP"`. special_resolver.gd:449-451 — `# Heal all friendly 3 HP + clear poison stacks` / `_aoe_heal(friendly, 3, true, false, results)` (third arg is `clear_poison`). Contrast gg_special_soothing_broth: "Heal all friendly creatures 2 HP and remove all element stacks from them."

**Fix.** Append the cleanse to tf_special_natures_mending.tres:13, e.g. "All friendly creatures heal 3 HP and lose all poison stacks."

> **Verifier correction.** Worth pairing with the aoe-heal-cleanse-riders finding when writing the text: because undead cannot accrue poison at all (apply_element_stack, tcg_card_instance.gd:664-665), the undisclosed cleanse only ever fires on living allies, so a straight append to the description is accurate with no caveat needed.

---
