# Icons & Minions — Keyword Audit

Two audits live in this file. **Part 1 (2026-09-01)** is the linguistic-debt audit: naming, dead
entries, duplicates and missing keywords, with a remediation plan that was reviewed and **applied
the same day** (see "Applied" under Part 1). **Appendix A (2026-06-21)** is the earlier functional audit (does the engine
read the keyword at all?), which was completed and is kept for history.

---

# Part 1 — 2026-09-01: linguistic debt

**Status:** APPLIED on 2026-09-01 — see "Applied" below. The findings and plan are kept as written.
**Registry audited:** `KEYWORD_REGISTRY` in `autoloads/constants/tcg_constants.gd` at commit
`afb15867` **plus the two uncommitted entries in the working tree** (`RECOIL`, `REPAIR`) — 91 ids.
**Data audited:** 487 shipped `CardDefinition` `.tres` files (S25 196, S26 249, S27 42), 487
keyword-bearing abilities, 409 top-level `keywords` arrays.
**Code audited:** every `.gd` under `icons_tcg/`, `shared/`, `autoloads/`, `tools/`, `addons/` and
every `.py` under `tools/`; every `docs/*.md`.
**Tools run:** `godot --headless --script tools/audit_card_text.gd` (106 findings, 13 of them from a
rule the tool itself has let drift — see finding 5).

## Applied — 2026-09-01

**Status:** APPLIED. The review answered the eight open decisions and every phase below was carried
out on `main`, each behind its verification gates and a seeded `tcg_sim` sweep against the phase
before it. The registry went from **91 ids to 77**, with **43 retired ids** kept in
`Constants.KEYWORD_ALIASES` so mods and stale files load under the new names.

### Decisions taken

1. **Genre names are acceptable.** BLOODLUST, COMPANION, FORMATION, HERDSTRIKE, ROTBORN, UNDEAD_BANE,
   BOUNTY_HUNTER, INSPIRE, VALOR, DUELIST, POISON_BLADES, PICKPOCKET, MENDING, FERAL_VENGEANCE,
   FERAL_GUARDIAN stay; the ids that said nothing about their mechanic were renamed (the legend
   below). BEAST_WHISPERER became BEAST_BANE to sit beside UNDEAD_BANE.
2. **OVERSHIELD keeps its trigger suffix** — OVERSHIELD_ON_DEATH / OVERSHIELD_ON_GEAR_BREAK.
3. **FERAL_GUARDIAN kept** (no carrier, AI placement hook retained).
4. **SPLASH is the contained-radius keyword; AOE means all targets.** AOE_HEAL, which the engine had
   implemented as a SPLASH synonym, was retired; an all-targets keyword would be a new id, added
   with the first card that needs it.
5. **ANTIDOTE, PARRY, LIFESTEAL, MOMENTUM, MAX_HEAL stay as genre vocabulary.**
6. **The Tutelage attack got its own ATTACK-slot id, EMPOWER_ICON**; the Scholars' passive amplifier
   is AMPLIFY.
7. **HIGH_HEAT folded into RESIST @ FIRE**, which needed the two engine changes the report named:
   RESIST reads `elemental_resistances` as its ward list and covers its element's tick damage, and
   BROADCAST grants now travel with their granting ability so a parameterised keyword can be
   broadcast (Headmistress Mara's fire ward reaches her allies with its element and percentage).
8. **The long ids stay precise** (OVERHEAL_PER_UNSPENT_TURN, UNTARGETABLE_UNTIL_LAST, …).

### Where the outcome differs from the plan

- **The HP→attack family is four ids, not two parameterised ones**: ATTACK_PLUS_HP,
  ATTACK_PLUS_HALF_HP, ATTACK_EQUALS_HP, ATTACK_EQUALS_HALF_HP. Cheese Artisan Natalie carries hers
  only through the `keywords` array, which has no ability to hold a `keyword_value`, so the half
  rate has to live in the id.
- **`NAME_COLLISION` is a warning, not a failure**, in `tools/verify_keywords.gd`: a flavour name is
  a readability defect, not an engine invariant. It reports zero today — the twelve RECYCLE
  abilities named "Loot" are "Salvage".
- **Two hand lists stay hand-maintained but gated**: `ActiveEffectCollector.MITIGATION_KEYWORDS`
  (which rows the panel renders itself) and `AIThreatModel.ATTACK_STANCE_STANDING_KEYWORDS` are
  rendering / AI judgement lists, so they are checked against the registry rather than derived
  from it. The deck-metric buckets, the editor's parameter row, `AbilityText`'s units and the sim's
  composition families **are** derived.
- **PARRY now rolls the percentage its cards print.** Lucy Furr's "Underpaw" (25%) had printed a
  chance nothing rolled; the roll touches the RNG only for a parry authored below 100.
- **BURN_ON_HIT takes a percentage** like POISON_BLADES (default 100).
- **Headmistress Mara broadcasts her active-stance stat modifiers** as the Professors do, not only
  her keyword: BROADCAST is one mechanic. Printed on the card; S26 is unreleased.
- **Four `tools/test_element_ticks.gd` expectations** still encoded the half-point-per-stack burn
  formula the constants had left behind; they were pre-existing failures and were brought up to
  the current constants in phase 3.
- A concurrent documentation reorganisation was in flight while phases 3 and 4 landed; the moved
  copies under `docs/games/` and `docs/systems/` received the same keyword updates as the tracked
  originals.

### Phases and sweeps

| Phase | Commit | Seeded sweep (18×18, 400 games, seed 20250) |
|---|---|---|
| 0 hygiene | `3f4c6d97` | 14 cells moved, none above 0.5 pt, all in decks carrying the Grill Fork or Conjurer Michael (the two intended mechanical fixes) |
| 1 aliases + removals | `225bf2e2` | bit-identical to phase 0 |
| 2 renames | `b258fe9f` | bit-identical to phase 1 |
| 3 consolidations | `0984e4c7` | 14 cells moved, all Elemental Storm matchups: its elementals' RESIST abilities now halve burn and storm ticks (the tick rule folded in with HIGH_HEAT). Largest: Elemental Storm vs Scrumptious Sizzle 50.9 → 61.6 (+10.7), vs Garden Grill +4.7, vs Forager's Table +4.0. A real balance shift for the 0.6 line to weigh — the rule is the printed one ("takes 50% less FIRE damage" now includes the burn), but the Mages elementals are its biggest beneficiaries |
| 4 registry metadata | the phase 4 commit | bit-identical to phase 3 |

### Legend — retired id → current id

`LOOT!` → `LOOT`, `INSPIRATION` → `INSPIRE`, `ACROBAT` → `AUTO_BRACE`, `AOE_HEAL` → `SPLASH`, `REUSE` → `RECYCLE`, `REFLECT_MELEE_2` → `PARRY`, `RALLY` → `VALOR`, `BURROW` → `UNTARGETABLE`, `REFLECT_MELEE` → `PARRY`, `FORAGE` → `REGENERATE`, `MAGNUM_OPUS` → `BROADCAST`, `HALF_VITALITY` → `ATTACK_PLUS_HALF_HP`, `VITALITY` → `ATTACK_PLUS_HP`, `BODYWEIGHT` → `ATTACK_EQUALS_HP`, `VITAL_GLUTEN` → `ATTACK_EQUALS_HALF_HP`, `BODY_DOUBLE` → `UNTARGETABLE_UNTIL_LAST`, `MESMERIZE` → `TAUNT_ON_HIT`, `RECRUIT` → `SP_GAIN`, `DESPAWN` → `SP_DRAIN`, `BEAST_WHISPERER` → `BEAST_BANE`, `COMMAND` → `VALOR`, `ENERGY_SIPHON` → `ATTACK_PER_CASTER`, `MAGIC_CIRCLE` → `ATTACK_PER_MAGE`, `SPELLWEAVE` → `DOUBLE_ABILITY`, `TRANSMUTATION_WARD` → `HEAL_ON_DMG`, `AURA_FARM` → `OVERHEAL_PER_TURN`, `TAKE_ROOT` → `OVERHEAL_PER_UNSPENT_TURN`, `SCAVENGER` → `REGENERATE_ADJACENT`, `ELEMENTAL_WARD` → `PIP_MELEE`, `CHEF_MASTERY` → `DOUBLE_HEALING`, `GRACEFUL_TRANSITIONS` → `AUTO_BRACE`, `SOUL_REAPER` → `HEAL_ON_KILL`, `BONEHUNTER` → `OVERSHIELD_ON_DEATH`, `GRAVE_ROB` → `RAISE_DEAD`, `ARMOR_BREAK` → `SHIELD_BREAK`, `RESEARCH` → `AMPLIFY`, `TENURE` → `BROADCAST`, `STUDY` → `AMPLIFY_X2`, `TWILIGHT_WARD` → `HEAL_IMMUNE`, `COLORSHIFT` → `RESIST_LAST_ELEMENT`, `LURE` → `COPY_ELEMENT_ON_HIT`, `DISABLE` → `DISABLE_GEAR`, `SCRAPHUNTER` → `OVERSHIELD_ON_GEAR_BREAK`.

FURY (author `speed_modifier`) and HIGH_HEAT (author RESIST with `keyword_value` 50 and
`elemental_resistances` [FIRE]) were retired **without** an alias, since either mapping would
silently change what a mod card does; ModLoader warns and drops them.

## Scope and method

Three questions were asked of every registered id, and the answers were taken from the code, not
from the registry comments or the docs (both have drifted — finding 5):

1. **What does the engine actually do when this id is live?** Traced to the read site
   (`DamagePipeline`, `TCGMatchManager._resolve_attack`, `TCGUpkeepResolver`, `AuraCalculator`,
   `TCGCardInstance`, `TCGBoardState`, `EffectMomentum`, `AttackerCapabilities`).
2. **Who carries it?** Ability-slot carriers per season, index-only carriers (top-level `keywords`
   array with no slot claiming the id — an always-on grant under the stance contract), gear carriers.
3. **Who else names it?** UI (`AbilityText.PHRASES`, `ActiveEffectCollector`, editor dropdowns,
   tutorial), AI/stats (`AIThreatModel`, `TCGDeckMetrics` buckets), tools (`verify_*`,
   `audit_card_text`, `tcg_sim/composition_audit.py`), docs, and — the expensive one — **card
   descriptions that embed the id as prose** (233 abilities do; ~95 of those name an id this plan
   renames).

The census script that produced the numbers is reproducible: it parses the registry, walks the
`.tres` tree and greps the code, so the tables below can be regenerated after any phase.

## Headline numbers

| | Count |
|---|---|
| Registered ids (incl. uncommitted RECOIL / REPAIR) | **91** |
| Ids the engine reads (functional) | 91 — the June audit's cleanup held |
| Ids carried by **no shipped card** | **12** (ACROBAT, RALLY, UNTARGETABLE, PACK_LEADER, LAUNCHABLE, STEALTH_100, REUSE, REFLECT_MELEE_2, AOE_HEAL, `LOOT!`, BODYWEIGHT, FERAL_GUARDIAN) |
| Aliases still honoured by dual engine reads | 4 (`LOOT!`→LOOT, INSPIRATION→INSPIRE, ACROBAT→GRACEFUL_TRANSITIONS, COMMAND≡VALOR) |
| Name-encoded parameters (the retired `DODGE_50` pattern) still registered | 2 (STEALTH_100, REFLECT_MELEE_2 + the parametric `REFLECT_MELEE_<N>` parser) |
| Ids whose name does not state the mechanic | **42** (+ 2 borderline) |
| Ids with a `CODE_ONLY` status that shipped cards nevertheless author | 3 (RANGED, REFLECT_MELEE, ARMOR_BREAK) |
| Cards with index-only keywords (always-on grants nobody can see on a slot) | 17 |
| Abilities whose description embeds a keyword id | 233 |
| Legacy float parameter fields still authored (`dodge_chance` / `stun_chance` / `resist_percent`) | 20 / 12 / 13 files |
| Proposed end-state registry size | **~73** ids (91 − 11 removed − 9 merged into 4 + 3 new from parameterisation) |

## The governing rule and the naming grammar

Every rename below follows one rule, derived from the examples in the brief (DODGE, STUN, DIRECT,
RESIST_*, RECYCLE, AOE_HEAL kept; BURROW→UNTARGETABLE, SCRAPHUNTER→OVERSHIELD, ARMOR_BREAK→
SHIELD_BREAK, TRANSMUTATION_WARD→HEAL_ON_DMG proposed):

> **The keyword names the engine manipulation. Flavour lives in `ability_name`.**

Nothing is lost by that split: every one of the 487 keyword-bearing abilities already has an
`ability_name` ("Burrow", "Aura Farm", "Herdstrike", "Tenure", "Chef Mastery"…), and that name is what
the card face prints. The keyword id is what the engine, the Active Effects panel, the combat log, the
deck metrics and the editor dropdown show — the places where "what does it do" matters.

The registry already contains the seeds of a grammar (BURN_ON_HIT, STUN_MELEE, RESIST_MELEE,
RESIST_ALL). Extended to cover every family:

| Shape | Meaning | Examples (existing → proposed) |
|---|---|---|
| `<STATE>` | a standing property | UNTARGETABLE, HASTE, DIRECT, TAUNT, RANGED |
| `RESIST` / `RESIST_<SCOPE>` | parameterised mitigation (`keyword_value` = %) | RESIST, RESIST_MELEE, RESIST_SPELL, RESIST_ALL, COLORSHIFT → RESIST_LAST_ELEMENT |
| `<ELEMENT>_IMMUNE` / `<ELEMENT>_RESIST` | **fixed, parameterless** mitigation — the only form an aura can grant (the grant channel carries ids, not parameters) | FIRE_IMMUNE, TWILIGHT_WARD → HEAL_IMMUNE, HIGH_HEAT → FIRE_RESIST |
| `<EFFECT>_ON_HIT` | when the carrier lands a hit | BURN_ON_HIT, POISON_BLADES → POISON_ON_HIT, LURE → COPY_ELEMENT_ON_HIT, MESMERIZE → TAUNT_ON_HIT |
| `<EFFECT>_ON_KILL` | when the carrier kills | BLOODLUST → ATTACK_ON_KILL, SOUL_REAPER → HEAL_ON_KILL |
| `<EFFECT>_ON_DMG` | when the carrier takes damage | TRANSMUTATION_WARD → HEAL_ON_DMG |
| `<EFFECT>_ON_DEATH` / `_ON_ALLY_DEATH` / `_ON_GEAR_BREAK` | board-wide triggers | BONEHUNTER → OVERSHIELD_ON_DEATH, FERAL_VENGEANCE → SPEED_ON_ALLY_DEATH, SCRAPHUNTER → OVERSHIELD_ON_GEAR_BREAK |
| `<EFFECT>_MELEE` | applied to melee attackers that connect with the carrier | STUN_MELEE, PARRY (reflect), ELEMENTAL_WARD → PIP_MELEE |
| `<EFFECT>_PER_TURN` / `_PER_UNSPENT_TURN` | upkeep growth | AURA_FARM → OVERHEAL_PER_TURN, TAKE_ROOT → OVERHEAL_PER_UNSPENT_TURN |
| `<STAT>_PER_<THING>` / `<STAT>_WITH_<THING>` | self-scaling by board state | HERDSTRIKE → SPEED_PER_HP, MAGIC_CIRCLE → ATTACK_PER_MAGE, COMPANION → ATTACK_WITH_PARTNER |
| `AURA_<EFFECT>` | paid to every friendly creature | VALOR/COMMAND → AURA_ATTACK, INSPIRE → AURA_SHIELD, MENDING → AURA_REGENERATE |
| `BONUS_VS_<TARGET>` | offensive multiplier by target class | UNDEAD_BANE → BONUS_VS_UNDEAD, BOUNTY_HUNTER → BONUS_VS_ICONS |
| `<VERB>_GEAR` | gear economy | DISABLE → DISABLE_GEAR, PICKPOCKET → STEAL_GEAR, LOOT (kept) |
| `ATTACK_PLUS_HP` / `ATTACK_EQUALS_HP` | HP→attack conversion, `keyword_value` = % of current HP | replaces VITALITY / HALF_VITALITY / BODYWEIGHT / VITAL_GLUTEN |

Two engine facts constrain the grammar and are worth stating once, because they explain several
"why not just…" questions below:

- **A keyword has exactly one numeric argument** (`CardAbility.keyword_value`) and one element (the
  ability's). Anything needing two parameters is either two keywords or a compound id.
- **Aura grants carry ids only.** `AuraCalculator.get_aura_keyword_entries` hands allies a
  `StringName`; the receiver's `find_active_ability_with_keyword` cannot find the granting ability.
  So a broadcastable keyword must be parameterless — which is why HIGH_HEAT cannot simply become
  `RESIST @ FIRE` today (Headmistress Mara broadcasts it), and why the fixed `<ELEMENT>_RESIST` /
  `<ELEMENT>_IMMUNE` forms earn their place beside the parameterised `RESIST` family.

## Findings

### 1. Nondescriptive keywords (42 + 2 borderline)

The brief's examples all hold up, with one refinement each:

| Brief | Verdict | Refinement |
|---|---|---|
| BURROW → UNTARGETABLE | **Agree.** | BURROW is UNTARGETABLE **plus "cannot attack while live"** (`TCGCardInstance.can_attack` returns false; the AI has a whole planner for diving/surfacing). UNTARGETABLE has 0 carriers, so its contract is free to absorb that rule — and should: a DEFENSE-slot creature can still attack from DEFENSE stance in this engine, so untargetable-but-swinging would be an exploit. One id, one branch in `_has_hard_untargetable()`. `AIBurrowPlanner` keeps working under the new id (it reads the keyword, not the name). |
| DISABLE → DISABLE_GEAR | **Agree.** | Same logic gives PICKPOCKET → STEAL_GEAR (attack-while-braced, 50%, one piece to hand) so the gear trio reads as a set: STEAL_GEAR / DISABLE_GEAR / LOOT. |
| `LOOT` + `LOOT!` → LOOT | **Agree on the alias; disagree that LOOT is RECYCLE.** | `LOOT!` is a zero-carrier alias with a dual read in `_resolve_attack` — remove. But LOOT and RECYCLE are different mechanics: **LOOT** fires on a **kill**, rolling 50% per equipped piece to move the victim's gear into the killer's hand (`_resolve_loot`); **RECYCLE** is an **activated action** — spend a combat turn "attacking" a graveyard to return one GEAR card to hand. They look the same because **twelve RECYCLE abilities are literally named "Loot"** (the S25/S26 pirates: `ability_name = "Loot"`, `keyword = RECYCLE`) and Mama Trash Cat's RECYCLE ability is named "Scavenger" — which is another keyword. Flavour names that collide with other keyword ids are the single biggest source of confusion found; finding 6 proposes a rule against it. |
| SCRAPHUNTER → OVERSHIELD | **Agree on the effect, keep the trigger in the name.** | SCRAPHUNTER = +1 overshield every time **any gear is destroyed**; BONEHUNTER = +1 overshield every time **any creature dies**. Same effect, different trigger, so a bare OVERSHIELD cannot tell them apart: OVERSHIELD_ON_GEAR_BREAK / OVERSHIELD_ON_DEATH. |
| ARMOR_BREAK → SHIELD_BREAK | **Agree — and it is also broken.** | See finding 6: as implemented it doubles the SHRED shield loss of **the creature carrying it** (the Grill Fork's wearer), the inverse of the printed "hits strip 1 SHD". Rename and fix together. |
| TRANSMUTATION_WARD → HEAL_ON_DMG | **Agree.** | 1 point of every damage instance becomes +1 HP, or +1 max HP when already full. Three S25/S26 carriers still print the pre-0.6 "+1 HP per turn" text — finding 6. |
| AOE_HEAL "perfect" | **The name is perfect; the entry is dead.** | 0 carriers, and `_resolve_heal_attack` treats SPLASH on a HEAL ability identically (`has_keyword(SPLASH) or has_keyword(AOE_HEAL)`). One AoE keyword is enough because the ability's element already decides heal vs damage. Keep SPLASH and drop AOE_HEAL — or rename SPLASH to AOE if that spelling is preferred (open decision 4). |

The full rename set, by family. "Now" is what the engine does, traced to code, not what the registry
comment says.

**Mitigation**

| Id | Now | Proposed |
|---|---|---|
| HIGH_HEAT | 50% less FIRE damage **and** half burn ticks (`EffectElements`), parameterless, broadcast by Headmistress Mara | FIRE_RESIST |
| TWILIGHT_WARD | Undead take no damage from healing (granted via broadcast) | HEAL_IMMUNE |
| COLORSHIFT | 50% less from the last element that struck it | RESIST_LAST_ELEMENT |
| DUELIST | 50% less from the melee blow it PARRIES (needs PARRY) | PARRY_RESIST |
| ELEMENTAL_WARD | melee attackers that connect take 1 pip of the ability's element | PIP_MELEE |
| TRANSMUTATION_WARD | 1 point of each damage instance → +1 HP / +1 max HP | HEAL_ON_DMG |
| ARMOR_BREAK | (see finding 6) | SHIELD_BREAK |
| BODY_DOUBLE | untargetable **and** invulnerable while any other friendly creature lives | UNTARGETABLE_UNTIL_LAST |
| ANTIDOTE *(borderline)* | 50% less fire/poison/frost damage **and** immune to their pips; set narrowable per ability | STATUS_RESIST — or keep, if "antidote" reads as genre vocabulary |

**Offense and triggers**

| Id | Now | Proposed |
|---|---|---|
| UNDEAD_BANE | +50% damage vs Undead | BONUS_VS_UNDEAD |
| BEAST_WHISPERER | +50% damage vs the Beast subclass | BONUS_VS_BEASTS |
| BOUNTY_HUNTER | +1 damage vs Icons | BONUS_VS_ICONS |
| POISON_BLADES | hits add 1 POISON pip (`keyword_value` % chance, default 100) | POISON_ON_HIT (parallel to BURN_ON_HIT) |
| BLOODLUST *(tier B)* | +1 permanent attack per kill | ATTACK_ON_KILL |
| SOUL_REAPER | heal half max HP on kill (overflow → overheal) | HEAL_ON_KILL |
| MESMERIZE | the enemy last hit may only attack the carrier | TAUNT_ON_HIT |
| LURE | a successful DEFENSE-stance hit copies the target's element onto both stances | COPY_ELEMENT_ON_HIT |
| SPELLWEAVE | 50% each turn to double the active ability's numbers | DOUBLE_ABILITY |
| CHEF_MASTERY | healing the carrier deals **and** receives is doubled | DOUBLE_HEALING |
| PICKPOCKET | attacking while braced: 50% to steal one gear to hand | STEAL_GEAR |
| DISABLE | every hit destroys one gear, attacker's choice | DISABLE_GEAR |
| GRAVE_ROB | spend a turn to raise the strongest creature from a graveyard as your Undead | RAISE_DEAD |

**Spawn-point economy**

| Id | Now | Proposed |
|---|---|---|
| RECRUIT | +1 SP at the side's refresh per live carrier (DEFENSE slot on both carriers) | SP_GAIN |
| DESPAWN | enemy refreshes 1 fewer SP per live carrier (ATTACK slot) | SP_DRAIN |

**Upkeep and growth**

| Id | Now | Proposed |
|---|---|---|
| AURA_FARM | +1 overheal per upkeep | OVERHEAL_PER_TURN |
| TAKE_ROOT | end of turn while braced: +`keyword_value` overheal per unspent combat turn | OVERHEAL_PER_UNSPENT_TURN |
| SCAVENGER | +1 HP per upkeep to self **and each adjacent ally** | REGENERATE_ADJACENT |
| MENDING | every friendly creature +1 HP per upkeep, per carrier | AURA_REGENERATE |
| ROTBORN | immune to poison damage; poison pips heal instead | POISON_HEALS |
| BONEHUNTER | +1 overshield whenever any creature dies | OVERSHIELD_ON_DEATH |
| SCRAPHUNTER | +1 overshield whenever any gear is destroyed | OVERSHIELD_ON_GEAR_BREAK |

**Stat scaling and tempo**

| Id | Now | Proposed |
|---|---|---|
| HERDSTRIKE | +1 speed per point of current HP | SPEED_PER_HP |
| FERAL_VENGEANCE | +1 speed next turn per ally slain | SPEED_ON_ALLY_DEATH |
| GRACEFUL_TRANSITIONS (+ alias ACROBAT) | auto-switch to DEFENSE at the end of its own turn | AUTO_BRACE |
| VITALITY / HALF_VITALITY / BODYWEIGHT / VITAL_GLUTEN | the 2×2 of {add, replace} × {full, half} current HP → attack | ATTACK_PLUS_HP / ATTACK_EQUALS_HP with `keyword_value` 100 or 50 (finding 3) |

**Auras and the Academy engine**

| Id | Now | Proposed |
|---|---|---|
| VALOR, COMMAND | +1 damage to all allies (COMMAND is "simply a second VALOR" per the code) | AURA_ATTACK |
| INSPIRE (+ alias INSPIRATION) | +1 shield to all allies | AURA_SHIELD |
| FORMATION | self +1 shield per adjacent ally, max 2 | SHIELD_PER_NEIGHBOUR |
| COMPANION | +3 damage while a named partner (`companion_partner_ids`) is on the board | ATTACK_WITH_PARTNER |
| MAGIC_CIRCLE | +2 damage per other friendly Mage Icon, +1 per Mage Minion | ATTACK_PER_MAGE |
| ENERGY_SIPHON | +1 damage per casting Icon on the field (both sides), +0.5 per casting Minion | ATTACK_PER_CASTER |
| TENURE | broadcasts the carrier's active-stance stat modifiers + keyword to all allies; ×2 after 10 turns | BROADCAST — `AuraCalculator` already calls these "broadcasts" |
| RESEARCH | +25% to friendly BROADCAST auras (see finding 3 for its second, unreachable meaning) | AMPLIFY |
| STUDY | while braced, the Scholar's AMPLIFY counts double | AMPLIFY_X2 |
| MAGNUM_OPUS | BROADCAST **plus** +10% amplify per turn on board | split: BROADCAST (passive) + AMPLIFY_PER_TURN (index array) — finding 3 |

**Kept as-is (28):** DIRECT, BURN_ON_HIT, DODGE, TAUNT, MOMENTUM, UNTARGETABLE, LAUNCHER,
LAUNCHABLE, RECOIL, REPAIR, PARRY, STUN, STUN_MELEE, RESIST, RESIST_MELEE, RESIST_SPELL, RESIST_ALL,
SPLASH, CLEANSE, DISPEL, MAX_HEAL, REGENERATE, FIRE_IMMUNE, LIFESTEAL, LOOT, RECYCLE, RANGED, HASTE.
Four of those are borderline under a strict reading of the rule but are genre-standard vocabulary the
brief itself endorses (DODGE/STUN): PARRY, LIFESTEAL (= HEAL_ON_HIT), MOMENTUM (= OVERKILL_CHAIN),
MAX_HEAL (= FULL_HEAL). RECOIL is one turn old and descriptive enough.

### 2. Dead keywords and dead fields

No registered id is unread by the engine — the June cleanup held. "Dead" today means **no shipped
carrier**, and the twelve such ids fall into four kinds:

| Kind | Ids | Recommendation |
|---|---|---|
| Aliases with dual engine reads | `LOOT!` (`_resolve_attack` reads both), ACROBAT (`_post_combat_graceful_transitions` reads both), INSPIRATION (1 carrier — Fairy Princess Crissi — `AuraCalculator` reads both) | Remove; migrate Crissi to INSPIRE; delete the dual reads. Aliases belong in a load-time map, not in combat code (plan, Phase 1). |
| Name-encoded parameters (the pattern DODGE_50 was retired from) | STEALTH_100 (untargetable on its first turn; the sleeping-Icon rule already covers the Icon case), REFLECT_MELEE_2 + the `REFLECT_MELEE_<N>` parser in `_get_reflect_value` and `is_keyword_known` | Remove both and the parser. `EffectMomentum` special-cases REFLECT_MELEE_2 in three places — delete with it. |
| Superseded | REUSE (Recycler Julia's "Re-use" is SCRAPHUNTER now), AOE_HEAL (SPLASH covers heals), PACK_LEADER, RALLY (a front-row-Minion-only VALOR) | Remove. |
| Implemented, retained on purpose | UNTARGETABLE (becomes BURROW's home), LAUNCHABLE (LAUNCHER's operand — `_get_launch_candidates` prefers it), BODYWEIGHT (folds into ATTACK_EQUALS_HP), FERAL_GUARDIAN (adjacency aura with AI placement support) | Keep the first three. FERAL_GUARDIAN is a genuine designer's call (open decision 3): remove, or rename to AURA_SHIELD_ADJACENT and keep the `wants_adjacent_placement` hook. |

Plus one carrier-level relic: **FURY** is carried by exactly one card, index-only
(`s26_ra_storm_raider`), and does what `speed_modifier = 1` on an ability does. Remove the keyword and
author the modifier.

**Dead fields.** The keyword-parameter migration to `keyword_value` is unfinished: 20 files still
author `dodge_chance`, 12 `stun_chance`, 13 `resist_percent`. The accessors fall back correctly, so
nothing is broken — but every new reader has to know about both, and the editor writes only
`keyword_value`. Finish the migration (a script), then delete the three fields and their fallbacks.
Separately, 13 abilities author `elemental_resistances` on RESIST / HIGH_HEAT abilities where only
ANTIDOTE reads it (`audit_card_text` DEAD_FIELD).

### 3. Duplicates to consolidate

Pure duplicates (same engine path, two ids) — fold in Phase 1/2 with no behaviour change:

| Keep | Fold in | Evidence |
|---|---|---|
| LOOT | `LOOT!` | `attacker.has_keyword(&"LOOT") or attacker.has_keyword(&"LOOT!")` |
| INSPIRE → AURA_SHIELD | INSPIRATION | `AuraCalculator` tests both |
| GRACEFUL_TRANSITIONS → AUTO_BRACE | ACROBAT | `has_keyword(ACROBAT) or has_keyword(GRACEFUL_TRANSITIONS)` |
| VALOR → AURA_ATTACK | COMMAND | `valor = 1 if VALOR or COMMAND`; code comment: "now simply a second VALOR" |
| SPLASH | AOE_HEAL | `has_keyword(SPLASH) or has_keyword(AOE_HEAL)` on the heal path |
| PARRY | REFLECT_MELEE | `_get_reflect_value`: both return `get_effective_attack()`; PARRY additionally takes a % (`get_keyword_pct(100)`), so REFLECT_MELEE ≡ PARRY at 100. Trick Mirror is the only carrier. |

Consolidations that change where a number is authored (Phase 3, each verified by a seeded sweep):

| Today | Proposed | What changes |
|---|---|---|
| VITALITY (+HP), HALF_VITALITY (+HP/2), BODYWEIGHT (=HP), VITAL_GLUTEN (=HP/2) | ATTACK_PLUS_HP / ATTACK_EQUALS_HP, `keyword_value` = 100 / 50 | Same arithmetic (`current_hp * kv / 100`, floored). 4 ids → 2; the 2×2 table in the registry comment becomes one parameter. |
| FORAGE (default 2, `overheals` optional) vs REGENERATE (default 1) | REGENERATE, with the four foragers authoring `keyword_value` explicitly | Both already read `get_keyword_count`; `overheals` is an ability flag, not a keyword property. |
| BURROW | UNTARGETABLE | UNTARGETABLE gains BURROW's "cannot attack while live"; the two branches in `_has_hard_untargetable` become one. |
| HIGH_HEAT | FIRE_RESIST now; **optionally** RESIST @ FIRE later | Folding into RESIST needs two engine changes: RESIST must cover its element's tick damage, and aura grants must carry the granting ability. Not recommended for this pass. |
| FURY | `speed_modifier` | One card. |

Overloaded ids (one id, two mechanics) — the opposite problem:

- **RESEARCH** is an aura amplifier (+25%, `AuraCalculator._research_multiplier`) **and** the
  "Tutelage" attack action (`_resolve_research_attack`: "attack" a friendly Icon to buff it
  permanently). All ten shipped carriers print it on the **passive** slot, so the attack half is
  unreachable from the engine (which keys on `get_active_ability().keyword`) — yet
  `AttackerCapabilities.creature_has_research_ability` scans all three slots, so the battle UI still
  routes Scholars as research attackers and defaults their face attack **off**. Decide which half
  RESEARCH is (the docs describe both as current). Recommendation: AMPLIFY is the passive; if Tutelage
  is wanted it is its own attack-slot keyword.
- **MAGNUM_OPUS** = broadcaster + amplify-per-turn. The engine already lets the top-level `keywords`
  array act as extra always-on passives (finding 6 shows S26 using it that way on ~12 cards), so Mara
  can carry BROADCAST on the passive slot and AMPLIFY_PER_TURN in the array. Make that convention
  explicit rather than minting compound ids.

### 4. Missing keywords

Evidence-based gaps — places where authors reached for a keyword that does not exist and mislabelled
another:

| Wanted mechanic | Evidence | Note |
|---|---|---|
| **Draw a card** (on play / per turn) | four S27 cards print "On play, draw 1 card" / "At start of your turn, draw 1 card" under `LOOT` (pc_curator_hannah, mt_executive_mara, mn_the_fixer, lw_roving_reporter) — LOOT steals gear on kill | `DRAW_ON_PLAY` / `DRAW_PER_TURN`. The DRAW phase exists; there is no per-creature hook. |
| **Immune to enemy Specials** | S27 nc_suki_nourish "Cannot be targeted by enemy Special cards" under `RESIST` | `SPECIAL_IMMUNE`; `request_play_special` already has the targetability chokepoint. |
| **Recycle from your own graveyard** | S27 pc_gallery_curator_maren "Return 1 Gear card from your graveyard to your hand" under `GRAVE_ROB` (which raises creatures) | RECYCLE already does this (either graveyard). Relabel. |

Set holes the grammar makes visible — **do not pre-register these**; the June audit removed 40 stubs
that were registered ahead of any card. Add each when a card is authored:

- `<ELEMENT>_IMMUNE` / `<ELEMENT>_RESIST` beyond FIRE and HEAL (FROST, STORM, POISON for the living).
- `<ELEMENT>_ON_HIT` beyond BURN and POISON — note the proc standard already gives every ability a
  pip of **its own** element, so the family only earns its keep for off-element weapons (a PHYSICAL
  blade that poisons), which is exactly what both shipped members are.
- The ON_KILL set has attack (BLOODLUST), heal (SOUL_REAPER) and gear (LOOT); shield is missing
  (`OVERSHIELD_ON_KILL`). The ON_HIT set has pips, stun, heal (LIFESTEAL), gear (STEAL/DISABLE),
  dispel/cleanse; shield is missing.
- `AURA_SPEED` — no aura grants speed except BROADCAST.
- Mech "immune to status effects" is stated in CLAUDE.md and printed nowhere; the engine implements
  only the heal matrix. If wanted it is a **type rule**, not a keyword, and belongs beside
  `is_immune_to_poison()`.

### 5. Registry metadata rot

The registry is the declared single source of truth, but four other places re-encode keyword
semantics by hand and three of them have drifted:

| Where | Drift |
|---|---|
| `status` | RANGED, REFLECT_MELEE, ARMOR_BREAK are `CODE_ONLY` ("not hand-authored") — each is authored on a shipped S25/S26 gear card. |
| `group` | Guild tags no longer match carriers: RESIST_ALL is `TRASHFIGHTERS` (carriers: Mages, Sirens, Black Banner), VITAL_GLUTEN is `GOURMET_GUILD` (Trashfighter Sliders), HASTE is `REDFANG_ARMADA` (26 carriers across four guilds), RECRUIT is `SPEC`. The header says group is free-form documentation; it is documenting the wrong thing. |
| Registry comments | MAGNUM_OPUS: "MOMENTUM in ATTACK" — Mara's attack keyword is HIGH_HEAT. The "ORDER MATTERS, never remove entries" header note: the editor rebuilds its dropdown from `ALL_KEYWORDS` every session and stores the id, not the index (`_populate_keyword_dropdown`), so removal is safe. |
| `tools/audit_card_text.gd` | Its WIDER_THAN_TEXT rule still models MAGIC ⊇ SPELL, removed in the 0.6.1 ward split — 10 of its 13 WIDER_THAN_TEXT findings are false. |
| `docs/AI_LOGIC.md` master list | "carried by no shipped card" names RESIST_SPELL (Greater Ward carries it) and omits FURY/INSPIRATION; count says 89. `docs/CORE_DATA_SPINE.md` still says `has_keyword()` checks all slots (pre stance-gating). |
| `TCGDeckMetrics` buckets, `AbilityText.PHRASES`, `ActiveEffectCollector.MITIGATION_KEYWORDS`, `AIThreatModel.ATTACK_STANCE_STANDING_KEYWORDS`, `tcg_sim/composition_audit.py` | Five hand-maintained family lists that a rename must touch and that nothing checks against the registry. |

The fix is structural, not editorial: give each registry entry `family`, `param` (`pct` / `count` /
none), `grantable`, and a one-line `rule` string, and derive the five lists from it (plan, Phase 4).

### 6. Data defects found on the way (fix regardless of the rename)

1. **ARMOR_BREAK acts on the wrong creature.** `get_effective_shield()` subtracts SHRED stacks twice
   when *the creature computing its own shield* has the keyword. Nothing grants it to targets. The
   only carrier, gg_grill_fork ("hits strip 1 SHD"), therefore makes its **wearer** lose double
   shield to SHRED and strips nothing from anyone. Confirmed defect.
2. **mg_flame_staff carries RESIST_MELEE at `keyword_value = 0`** (its text is "attacks deal FIRE" —
   the element, not a keyword). Zero effect, but `DamagePipeline` appends a "0% reduction" RESIST log
   line on every weapon hit the wearer takes, and deck metrics count it as defensive tech. Clear the
   keyword.
3. **Index-only keywords are an undocumented second passive slot.** 17 cards carry an id in the
   top-level `keywords` array that no slot claims, which the stance contract treats as an always-on
   grant. On ~12 S26 cards it is deliberate and printed (the pirates' LOOT, Redfang LIFESTEAL,
   Ghot's INSPIRE beside his VALOR passive, the bakers' VITAL_GLUTEN); on the rest it is unprinted
   (LOOT on the two ScrapHauler captains, BOUNTY_HUNTER on Dr Misha and Lenore Blackwing, FURY on
   Storm Raider). Document the convention and add an audit check: an index-only keyword must be named
   in the card's text.
4. **Text promises a mechanic the keyword does not deliver:** INSPIRE printed as "+1 DMG" on
   s26_mf_fog_machinist / s26_mf_prop_master (it is +1 SHD — that text is VALOR); UNDEAD_BANE
   printed as "+1 DMG to Icons, +50% vs UNDEAD" on il_vampire_slayer / il_vampire_hunter with no
   BOUNTY_HUNTER anywhere on the card; GRACEFUL_TRANSITIONS printed as "changing stance costs
   nothing" on two S26 cards and the Eighth Sea Compass (no stance cost exists; the keyword
   auto-braces); TRANSMUTATION_WARD printed as "+1 HP per turn" on three carriers (the pre-0.6
   rule); the three S27 mislabels in finding 4. `audit_card_text` catches the stat claims but not the
   aura-semantics ones.
5. **Flavour names that are other keywords' ids:** "Loot" (×12, RECYCLE), "Scavenger" (RECYCLE),
   "Re-Use" (SCRAPHUNTER), "Parry"/"Companion"/"Bounty Hunter" etc. are fine (same id). Proposed
   rule for the audit tool: an `ability_name` may not equal the display form of a **different**
   registered keyword.
6. **35 keyword abilities have no description** (all DODGE / STUN / POISON_BLADES / REGENERATE /
   BLOODLUST / MAX_HEAL). `AbilityText` auto-describes the parameterised ones; BLOODLUST on
   Conjurer Michael's attack slot (a redundant copy of his passive) and Hearty Mead's MAX_HEAL
   render blank.
7. **PARRY's percentage, CLEANSE's count, STUN_MELEE's turns and FORAGE's amount all live in
   `keyword_value`**, but the editor's `PARAMETRIC_KEYWORDS` list only knows DODGE / STUN / RESIST*,
   so the editor hides the parameter row for the others. Derive it from the registry (Phase 4).

## Disposition table — all 91 ids

Carriers = ability-slot carriers + index-only carriers across S25/S26/S27 (gear included). "Now" is
the traced engine behaviour. Phase refers to the plan below.

| # | Id | Now (engine) | Carriers | Verdict | Proposed id | Phase |
|---|---|---|---|---|---|---|
| 1 | FURY | +1 combat turn | 0 + 1 idx | REMOVE (≡ `speed_modifier` 1) | — | 3 |
| 2 | ACROBAT | alias of GRACEFUL_TRANSITIONS | 0 | REMOVE | — | 1 |
| 3 | RALLY | +1 DMG aura, front-row Minions only | 0 | REMOVE | — | 1 |
| 4 | LOOT | on kill: 50% per equipped piece → killer's hand | 7 + 8 idx | KEEP (fix S27 labels, 2 unprinted idx) | LOOT | 0 |
| 5 | BODY_DOUBLE | untargetable + invulnerable while another ally lives | 8 | RENAME | UNTARGETABLE_UNTIL_LAST | 2 |
| 6 | DIRECT | may target any enemy creature (TAUNT still binds) | 6 | KEEP | DIRECT | — |
| 7 | BURN_ON_HIT | every hit applies 1 FIRE pip | 3 | KEEP (add % param later) | BURN_ON_HIT | — |
| 8 | DODGE | % chance the attack misses | 47 | KEEP | DODGE | — |
| 9 | TAUNT | enemies must attack the carrier first | 3 | KEEP | TAUNT | — |
| 10 | MESMERIZE | the enemy last hit may only attack the carrier | 6 | RENAME | TAUNT_ON_HIT | 2 |
| 11 | MOMENTUM | overkill damage chains to the next creature | 4 | KEEP (borderline: OVERKILL_CHAIN) | MOMENTUM | — |
| 12 | UNTARGETABLE | nothing may target the carrier (stance-gated) | 0 | KEEP — absorbs BURROW | UNTARGETABLE | 3 |
| 13 | RECRUIT | +1 SP at refresh per live carrier | 2 | RENAME | SP_GAIN | 2 |
| 14 | COMPANION | +3 DMG while a named partner is on the board | 14 | RENAME | ATTACK_WITH_PARTNER | 2 |
| 15 | PACK_LEADER | +2 DMG per other companion creature | 0 | REMOVE | — | 1 |
| 16 | FORMATION | self +1 SHD per adjacent ally (max 2) | 3 | RENAME | SHIELD_PER_NEIGHBOUR | 2 |
| 17 | BOUNTY_HUNTER | +1 DMG vs Icons | 8 + 2 idx | RENAME | BONUS_VS_ICONS | 2 |
| 18 | LAUNCHER | fire a friendly creature as a projectile (2-turn cost) | 1 | KEEP | LAUNCHER | — |
| 19 | LAUNCHABLE | survives being launched | 0 | KEEP (LAUNCHER's operand) | LAUNCHABLE | — |
| 20 | RECOIL | self-stun 1 turn after attacking *(uncommitted)* | 1 | KEEP | RECOIL | — |
| 21 | REPAIR | +1 HP per upkeep via the repair row (Mech) *(uncommitted)* | 1 | KEEP | REPAIR | — |
| 22 | UNDEAD_BANE | +50% DMG vs Undead | 3 | RENAME (fix 2 texts) | BONUS_VS_UNDEAD | 2 |
| 23 | BEAST_WHISPERER | +50% DMG vs Beasts | 3 | RENAME | BONUS_VS_BEASTS | 2 |
| 24 | COMMAND | +1 DMG to all allies (≡ VALOR) | 1 | MERGE | AURA_ATTACK | 2 |
| 25 | INSPIRE | +1 SHD to all allies | 8 + 1 idx | RENAME (fix 2 texts) | AURA_SHIELD | 2 |
| 26 | VALOR | +1 DMG to all allies | 8 | RENAME | AURA_ATTACK | 2 |
| 27 | PARRY | % chance melee attackers take the carrier's attack back | 14 | KEEP — absorbs REFLECT_MELEE | PARRY | — |
| 28 | ENERGY_SIPHON | +1 DMG per casting Icon on the field, +0.5 per Minion | 1 | RENAME | ATTACK_PER_CASTER | 2 |
| 29 | MAGIC_CIRCLE | +2 DMG per other Mage Icon, +1 per Mage Minion | 3 | RENAME | ATTACK_PER_MAGE | 2 |
| 30 | STUN | % chance the target loses a turn | 23 | KEEP | STUN | — |
| 31 | RESIST | % less damage of the ability's element (PHYSICAL also covers melee/ranged) | 22 | KEEP | RESIST | — |
| 32 | RESIST_MELEE | % less from melee and ranged | 6 | KEEP (fix flame staff) | RESIST_MELEE | 0 |
| 33 | RESIST_SPELL | % less from spells | 1 | KEEP | RESIST_SPELL | — |
| 34 | SPLASH | 50% damage/heal to the target's neighbours | 5 | KEEP — absorbs AOE_HEAL | SPLASH | — |
| 35 | ANTIDOTE | 50% less fire/poison/frost + no pips of those | 6 | BORDERLINE | STATUS_RESIST or keep | 2? |
| 36 | CLEANSE | strips N pips instead of dealing damage | 1 | KEEP | CLEANSE | — |
| 37 | SPELLWEAVE | 50%/turn to double the active ability's numbers | 1 | RENAME | DOUBLE_ABILITY | 2 |
| 38 | DISPEL | resets the target to spawn conditions | 2 | KEEP | DISPEL | — |
| 39 | TRANSMUTATION_WARD | 1 point of each damage instance → +1 HP / max HP | 7 | RENAME (fix 3 texts) | HEAL_ON_DMG | 2 |
| 40 | AURA_FARM | +1 overheal per upkeep | 2 | RENAME | OVERHEAL_PER_TURN | 2 |
| 41 | BLOODLUST | +1 permanent ATK per kill | 6 | RENAME (tier B) | ATTACK_ON_KILL | 2 |
| 42 | HERDSTRIKE | +1 SPD per current HP | 3 | RENAME | SPEED_PER_HP | 2 |
| 43 | SCAVENGER | +1 HP/upkeep to self and adjacent allies | 1 | RENAME | REGENERATE_ADJACENT | 2 |
| 44 | FORAGE | +N HP/upkeep (default 2; overheal optional) | 4 | MERGE | REGENERATE | 3 |
| 45 | ROTBORN | immune to poison damage; poison pips heal | 3 | RENAME | POISON_HEALS | 2 |
| 46 | MAX_HEAL | heal to full each upkeep; +1 max HP if full (+banked turns) | 3 | KEEP (borderline: FULL_HEAL) | MAX_HEAL | — |
| 47 | ELEMENTAL_WARD | melee attackers that connect take 1 pip of the ability's element | 23 | RENAME | PIP_MELEE | 2 |
| 48 | VITALITY | ATTACK stance: +current HP to attack | 2 | MERGE (kv 100) | ATTACK_PLUS_HP | 3 |
| 49 | BURROW | untargetable and cannot attack while live | 2 | MERGE | UNTARGETABLE | 3 |
| 50 | RESIST_ALL | % less from every source | 4 | KEEP | RESIST_ALL | — |
| 51 | VITAL_GLUTEN | ATTACK stance: attack = half current HP | 3 + 2 idx | MERGE (kv 50) | ATTACK_EQUALS_HP | 3 |
| 52 | HIGH_HEAT | 50% less FIRE incl. burn ticks; broadcastable | 7 | RENAME | FIRE_RESIST | 2 |
| 53 | REGENERATE | +N HP/upkeep (default 1) | 14 | KEEP — absorbs FORAGE | REGENERATE | — |
| 54 | CHEF_MASTERY | healing dealt and received doubled | 15 | RENAME | DOUBLE_HEALING | 2 |
| 55 | FIRE_IMMUNE | no FIRE damage or pips | 1 | KEEP | FIRE_IMMUNE | — |
| 56 | GRACEFUL_TRANSITIONS | auto-switch to DEFENSE at end of own turn | 21 | RENAME (fix 3 texts) | AUTO_BRACE | 2 |
| 57 | MENDING | every friendly creature +1 HP/upkeep per carrier | 2 | RENAME | AURA_REGENERATE | 2 |
| 58 | POISON_BLADES | hits add 1 POISON pip (% chance, default 100) | 9 | RENAME | POISON_ON_HIT | 2 |
| 59 | SOUL_REAPER | heal half max HP on kill | 2 | RENAME | HEAL_ON_KILL | 2 |
| 60 | STEALTH_100 | untargetable by enemies on its first turn | 0 | REMOVE | — | 1 |
| 61 | BONEHUNTER | +1 overshield whenever any creature dies | 2 | RENAME | OVERSHIELD_ON_DEATH | 2 |
| 62 | LIFESTEAL | +1 HP whenever it deals HP damage | 12 + 3 idx | KEEP (= HEAL_ON_HIT) | LIFESTEAL | — |
| 63 | PICKPOCKET | attacking while braced: 50% to steal one gear to hand | 10 | RENAME | STEAL_GEAR | 2 |
| 64 | DESPAWN | enemy refreshes 1 fewer SP per live carrier | 1 | RENAME | SP_DRAIN | 2 |
| 65 | GRAVE_ROB | spend a turn to raise the strongest graveyard creature as your Undead | 3 | RENAME (fix S27 label) | RAISE_DEAD | 2 |
| 66 | RECYCLE | spend a turn to return a GEAR from either graveyard to hand | 21 | KEEP | RECYCLE | — |
| 67 | REUSE | RECYCLE that also takes Specials | 0 | REMOVE | — | 1 |
| 68 | RANGED | the wearer's attacks become ranged | 1 | KEEP; status → AUTHORABLE | RANGED | 0 |
| 69 | REFLECT_MELEE | melee attackers take the carrier's attack back (= PARRY 100) | 1 | MERGE | PARRY | 3 |
| 70 | REFLECT_MELEE_2 | fixed 2 reflect; stops MOMENTUM chains | 0 | REMOVE (+ parser) | — | 1 |
| 71 | ARMOR_BREAK | *(defect)* carrier takes double SHRED shield loss | 1 | RENAME + FIX | SHIELD_BREAK | 0/2 |
| 72 | AOE_HEAL | SPLASH for heals | 0 | REMOVE | — | 1 |
| 73 | `LOOT!` | alias of LOOT | 0 | REMOVE | — | 1 |
| 74 | HASTE | no summoning sickness | 26 | KEEP | HASTE | — |
| 75 | RESEARCH | +25% to friendly broadcasts (+ unreachable Tutelage action) | 10 | RENAME (decide the second half) | AMPLIFY | 2 |
| 76 | TENURE | broadcasts active-stance modifiers + keyword; ×2 after 10 turns | 8 | RENAME | BROADCAST | 2 |
| 77 | STUDY | while braced, AMPLIFY counts double | 10 | RENAME | AMPLIFY_X2 | 2 |
| 78 | MAGNUM_OPUS | BROADCAST + amplify +10%/turn | 1 | SPLIT | BROADCAST + AMPLIFY_PER_TURN | 3 |
| 79 | TWILIGHT_WARD | Undead take no damage from healing | 1 | RENAME | HEAL_IMMUNE | 2 |
| 80 | COLORSHIFT | 50% less from the last element that struck it | 2 | RENAME | RESIST_LAST_ELEMENT | 2 |
| 81 | LURE | DEFENSE-stance hit copies the target's element onto both stances | 3 | RENAME | COPY_ELEMENT_ON_HIT | 2 |
| 82 | INSPIRATION | alias of INSPIRE | 1 | REMOVE (migrate Crissi) | — | 1 |
| 83 | DUELIST | 50% less from the melee blow it parries | 2 | RENAME | PARRY_RESIST | 2 |
| 84 | BODYWEIGHT | ATTACK stance: attack = current HP | 0 | MERGE (kv 100) | ATTACK_EQUALS_HP | 3 |
| 85 | HALF_VITALITY | ATTACK stance: +half current HP | 2 | MERGE (kv 50) | ATTACK_PLUS_HP | 3 |
| 86 | FERAL_GUARDIAN | +2 SHD to each adjacent ally | 0 | REMOVE or rename (decision 3) | AURA_SHIELD_ADJACENT | 1 |
| 87 | STUN_MELEE | melee attackers that connect are stunned N turns | 2 | KEEP | STUN_MELEE | — |
| 88 | TAKE_ROOT | end of turn while braced: +N overheal per unspent combat turn | 2 | RENAME | OVERHEAL_PER_UNSPENT_TURN | 2 |
| 89 | FERAL_VENGEANCE | +1 SPD next turn per ally slain | 1 | RENAME | SPEED_ON_ALLY_DEATH | 2 |
| 90 | DISABLE | every hit destroys one gear, attacker's choice | 6 | RENAME | DISABLE_GEAR | 2 |
| 91 | SCRAPHUNTER | +1 overshield whenever any gear is destroyed | 2 | RENAME | OVERSHIELD_ON_GEAR_BREAK | 2 |

## Remediation plan

Ordered so that every phase leaves the game shippable, each phase is verifiable on its own, and the
pure renames are provably behaviour-neutral before any semantic consolidation starts.

### Phase 0 — hygiene (no keyword ids change)

1. Fix ARMOR_BREAK so it acts on the **target** of the carrier's hits (or retire it and let the Grill
   Fork deal SHRED); clear mg_flame_staff's RESIST_MELEE; migrate Fairy Princess Crissi INSPIRATION →
   INSPIRE.
2. Correct the mismatched texts in finding 6.4 and the S27 mislabels in finding 4; decide the two
   unprinted index-only grants (ScrapHauler captains' LOOT, Dr Misha / Lenore's BOUNTY_HUNTER).
3. Set RANGED / REFLECT_MELEE / ARMOR_BREAK to AUTHORABLE (or move the three gear cards off them).
4. Fix `audit_card_text.gd`'s stale MAGIC ⊇ SPELL rule; add the two new checks (index-only keyword
   must be printed; ability_name may not be another keyword's display name).
5. Finish the `keyword_value` migration script for the 45 legacy-float files; delete the three
   fields and their accessors' fallbacks.
6. Regenerate the master list in `docs/AI_LOGIC.md`; fix the MAGNUM_OPUS comment; fix
   `docs/CORE_DATA_SPINE.md`'s `has_keyword` description.

Gate: `verify_scripts_parse.tscn`, `verify_tcg_rules.gd`, `verify_mages_guild.tscn`,
`audit_card_text.gd` clean; a seeded sweep shows movement **only** in cells touched by 0.1 (the Grill
Fork carriers and the two INSPIRE cards) — `build_tune_report_data.py --leak-decks` separates them.

### Phase 1 — alias infrastructure, then removals

1. Add `KEYWORD_ALIASES: Dictionary` beside the registry and `Constants.canonical_keyword(kw)`.
   Apply it at the **read boundary**: `CardDatabase._register_card` (normalise every slot keyword and
   the index array on the loaded definition), `ModLoader` (both the `keywords` array and each
   ability's `keyword`, before `is_keyword_known`), the sandbox/debug editors. After this the engine
   never sees an alias and every dual read in combat code (`LOOT!`, ACROBAT, INSPIRATION, COMMAND,
   AOE_HEAL, the `REFLECT_MELEE_` parser) is deleted, not kept.
2. Remove the eleven dead ids (finding 2) and, per open decision 3, FERAL_GUARDIAN. Delete the
   REFLECT_MELEE_2 special cases in `EffectMomentum` and the `_get_reflect_value` name parser.
3. Add a headless check that every keyword authored in `shared/data/cards` is a canonical registered
   id (not an alias) — this is what stops the index array and the aliases rotting again.

Gate: as Phase 0, and the seeded sweep is **bit-identical** to the Phase 0 baseline (nothing removed
was carried).

### Phase 2 — pure renames, in family batches

The 42 renames change no arithmetic, so the proof is mechanical: same seed, same tier, every cell
bit-identical. Do them in the family batches of finding 1 so a bad batch is one revert. Per batch:

1. Registry entry: new id, old id added to `KEYWORD_ALIASES` (kept forever, like `LEGACY_CARD_IDS`,
   for mods and any stale `.tres`).
2. Token replace of `&"OLD"` / `"OLD"` across `.gd`, `.tres`, `.py` — the ids are always quoted
   tokens, so this is `sed`-safe. The hand-maintained lists in finding 5 are covered by the same
   pass.
3. Prose pass over the ~95 descriptions that embed the old id (both `OLD_ID` and "OLD ID" forms) —
   regex-assisted, diff reviewed by eye, because those lines are player-facing text.
4. Docs: `ICONS_AND_MINIONS.md`, `AI_LOGIC.md`, `GUILD_IDENTITY.md`, `ELEMENTAL_MATRIX.md`,
   `0.6_BALANCE_AUDIT.md` are living and get the new ids. `0.5_BALANCE_AUDIT.md`,
   `S25_EXOTIC_BALANCE_AUDIT.md` and the older audits are **frozen archives** and are not edited; the
   old→new table in this file is the legend for reading them.
5. Replays and the `tcg_sim` corpora keep the old strings in their `keyword` fields; nothing keys on
   them (`mine_cards.py` / `analyze_flow.py` key on card ids), so they stay readable and are not
   migrated.

Suggested batch order (least to most surface): gear trio + overshield pair → mitigation → offense
triggers → upkeep/growth → tempo → auras → Academy engine.

### Phase 3 — consolidations that touch engine semantics

Each one is a small engine change plus a data migration, and each gets its own seeded sweep with the
`--leak-decks` noise floor, because "should be identical" is a hypothesis here, not a proof:

1. BURROW → UNTARGETABLE with the attack block folded into the UNTARGETABLE contract.
2. REFLECT_MELEE → PARRY (Trick Mirror authors `keyword_value = 100`).
3. FORAGE → REGENERATE (four foragers author their amount).
4. VITALITY / HALF_VITALITY / BODYWEIGHT / VITAL_GLUTEN → ATTACK_PLUS_HP / ATTACK_EQUALS_HP with
   `keyword_value` 100 / 50; `get_effective_attack` / `_bodyweight_base` collapse to two arms.
5. FURY → `speed_modifier` on Storm Raider.
6. MAGNUM_OPUS → BROADCAST (passive) + AMPLIFY_PER_TURN (index array); document the index array as
   the extra-passive slot.
7. RESEARCH: keep AMPLIFY; delete or re-home the Tutelage attack path and fix
   `AttackerCapabilities.creature_has_research_ability` to match.
8. *(Optional, later)* HIGH_HEAT into RESIST @ FIRE once RESIST covers tick damage and grants carry
   the granting ability.

### Phase 4 — registry metadata, derived lists, docs regeneration

1. Replace the guild `group` with a mechanical `family` (MITIGATION, TRIGGER, UPKEEP, AURA, SCALING,
   TARGETING, ECONOMY, TEMPO, ACTION, ATTACK_TYPE) and add `param`, `grantable`, `rule`.
2. Derive from the registry: the editor's `PARAMETRIC_KEYWORDS`, `AbilityText.PHRASES` units,
   `ActiveEffectCollector.MITIGATION_KEYWORDS`, `TCGDeckMetrics`' six buckets,
   `AIThreatModel.ATTACK_STANCE_STANDING_KEYWORDS`, `composition_audit.py`'s families, and the
   `docs/AI_LOGIC.md` master list (a `--script` tool that prints it).
3. Add the grammar table above to `docs/ICONS_AND_MINIONS.md` → "Keyword Reference" as the rule for
   naming new keywords, and the "add a keyword only with a card" rule from finding 4.

### Verification gates (every phase)

- `godot --headless tools/verify_scripts_parse.tscn` — the parse gate (`--editor --quit` misses
  undeclared identifiers).
- `godot --headless --script tools/verify_tcg_rules.gd` — stance-gating and aura invariants.
- `godot --headless tools/verify_mages_guild.tscn` — the ward split.
- `godot --headless --script tools/audit_card_text.gd` — text vs mechanics, with the new checks.
- A seeded `tcg_sim` sweep at the same seed and tier as a baseline taken before the phase:
  Phases 1 and 2 must be **bit-identical**; Phases 0 and 3 must move only the cells
  `--leak-decks` attributes to the touched cards. Never run `--editor --quit` while a sweep is
  running (it rewrites `.godot/` and kills the shards silently).

### Blast radius

| Surface | Size | Handling |
|---|---|---|
| `.tres` files carrying a renamed id | ~250 keyword slots + ~200 index entries across ~230 cards | sed, token-exact |
| Descriptions embedding a renamed id | ~95 abilities | regex-assisted prose pass, reviewed |
| `.gd` files naming any renamed id | ~30 (engine 12, UI 12, AI/stats 4, tools 8) | sed, then the parse gate |
| Python tooling | `composition_audit.py` | sed |
| Living docs | 5 files, ~600 mentions | sed + read-through |
| Frozen audits | not edited | legend table in this file |
| Player saves / decks | none — keywords are not persisted per profile (only card ids are, and `LEGACY_CARD_IDS` already handles those) | — |
| Mods (`user://mods`) | `ModLoader` validates ids | `KEYWORD_ALIASES` keeps old ids loading |
| Replays / match corpora | keyword strings inside event JSON | left as-is; cosmetic |

## Open decisions for review

1. **Strictness tier.** The 42 renames assume "the name states the mechanic" applies to every id,
   including ones with genre familiarity (BLOODLUST, COMPANION, FORMATION, HERDSTRIKE, ROTBORN). If
   genre names are acceptable, the tier-B rows can stay; the tier-A rows (BURROW, SCRAPHUNTER,
   TRANSMUTATION_WARD, AURA_FARM, TAKE_ROOT, VITAL_GLUTEN, GRACEFUL_TRANSITIONS, CHEF_MASTERY,
   HIGH_HEAT, SPELLWEAVE, MAGIC_CIRCLE, ENERGY_SIPHON, the WARD trio, the Academy quartet) are the
   ones that say nothing.
2. **The trigger suffix on OVERSHIELD.** OVERSHIELD alone (the brief) versus OVERSHIELD_ON_GEAR_BREAK
   / OVERSHIELD_ON_DEATH (this plan) — the pair is the argument for the suffix.
3. **FERAL_GUARDIAN**: remove (no carrier, "dead" by the brief's definition) or keep as
   AURA_SHIELD_ADJACENT with its AI placement hook (the June audit's reasoning).
4. **SPLASH vs AOE** as the one area-effect id (AOE_HEAL goes either way).
5. **ANTIDOTE**, **PARRY**, **LIFESTEAL**, **MOMENTUM**, **MAX_HEAL**: keep as genre vocabulary, or
   rename to the grammar forms (STATUS_RESIST, REFLECT_MELEE, HEAL_ON_HIT, OVERKILL_CHAIN, FULL_HEAL).
6. **RESEARCH's second half** (Tutelage attack): delete, or give it its own attack-slot id.
7. **HIGH_HEAT's end state**: FIRE_RESIST (parameterless, broadcastable) or the later fold into
   RESIST @ FIRE with the two engine changes it needs.
8. Name bikeshed on the longest ids: OVERHEAL_PER_UNSPENT_TURN, UNTARGETABLE_UNTIL_LAST,
   OVERSHIELD_ON_GEAR_BREAK, COPY_ELEMENT_ON_HIT, ATTACK_WITH_PARTNER — precise, but 20+ characters.

---

# Appendix A — 2026-06-21 functional audit (completed; kept for history)

### Icons & Minions — Keyword Audit (functional)

**Date:** 2026-06-21
**Scope:** Every keyword registered in `KEYWORD_REGISTRY` (`autoloads/constants/tcg_constants.gd`), cross-referenced against the engine code that consumes keywords and against the shipped card data (`shared/data/cards/**.tres`).

#### Method

A keyword is **FUNCTIONAL** when engine logic actually reads it — i.e. it is consumed by one of the keyword-lookup paths:

- `has_keyword()` / `has_active_stance_keyword()` (`tcg_card_instance.gd`)
- `find_ability_with_keyword()` / `_find_keyword_ability()` (parameterized keywords: DODGE/STUN/RESIST…)
- `ability.keyword == &"…"` direct comparisons (CLEANSE, HASTE…)
- the aura scan (`aura_calculator.gd`) and the per-turn healing scan (`tcg_upkeep_resolver.gd`)

A keyword is **NONFUNCTIONAL** when it appears **only** in the registry (and possibly in card `.tres` data) but no engine code branches on it. It does nothing at runtime.

Two facts shaped the audit:

1. **Specials are dispatched by `card_def.id`, not by keyword.** `SpecialResolver.resolve_special()` is one big `match card_def.id:` block and never reads the special card's `keyword`. Therefore every keyword that exists *only* to label a SPECIAL card (the `SPECIAL_EFFECT` group, the `STEAL_*` group, etc.) is cosmetic — the special still works, but the **keyword** is inert.
2. A keyword being absent from card data does **not** make it nonfunctional (the engine still honors it for mods / the card editor), and a keyword being present on cards does **not** make it functional (e.g. `CHARM`).

#### Summary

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

#### NONFUNCTIONAL keywords (recommend removal)

These 40 keywords are registered but **no engine code consumes them**. Grouped by cleanup risk.

##### A. Safe to delete outright — registered but on **zero** cards (24)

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

##### B. Nonfunctional but still referenced by shipped cards — need a card edit before removal (12)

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

##### C. Deprecated aliases no longer honored by the engine (4)

Marked `DEPRECATED` in the registry and kept "for mod validation," but the migration is complete — **no code path reads them anymore**.

`DODGE_50`, `DODGE_25` — migrated to parameterized `DODGE` (`get_dodge_pct()`); `get_dodge_chance()` only reads `&"DODGE"`. No card uses them.
`FORAGER` — superseded by `FORAGE`. No card uses it.
`HEAL` — healing is driven by the HEAL **element** (`element = 6`), not a keyword. ⚠ **Correction to the
original audit:** `HEAL` *was* still authored as a redundant label on 2 cards (`nc_head_chef_davi`,
`mg_alchemist_alicia`). The cleanup stripped the inert keyword from both cards (their heal is unchanged —
it runs off the HEAL element) before removing the registry entry.

---

#### FUNCTIONAL keywords (keep) — for reference

Verified read sites (file:line) so future audits can re-confirm quickly.

##### Combat pipeline / stats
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

##### Dodge / stun / resist (parameterized via `find_ability_with_keyword`)
- `DODGE` — `tcg_card_instance.gd:558`
- `STUN` — `tcg_match_manager.gd:1763`
- `RESIST` — `damage_pipeline.gd` (coverage rule: `resist_covers()` — element match, plus MAGIC⊇SPELL and PHYSICAL⊇MELEE/RANGED)
- `RESIST_ALL` — `damage_pipeline.gd:109`
- `RESIST_MELEE` — `damage_pipeline.gd:125`

##### Targeting / state
- `DIRECT` — `tcg_board_state.gd:290`
- `TAUNT` — `tcg_board_state.gd:311,332`
- `UNTARGETABLE` — `tcg_card_instance.gd:708`
- `BURROW` — targeting (`tcg_card_instance` / `tcg_board_state`)
- `STEALTH_100` — `tcg_card_instance.gd:691`

##### On-hit / on-kill triggers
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

##### Splash / launch / acrobat / cleanse / research
- `LAUNCHER` / `LAUNCHABLE` — `tcg_match_manager.gd:1320,1884…`, `card_battle_controller.gd`
- `ACROBAT` / `GRACEFUL_TRANSITIONS` — `tcg_match_manager.gd:2153,2154`
- `CLEANSE` — `tcg_match_manager.gd:1583`
- `RESEARCH` — `tcg_match_manager.gd` (Tutelage path)
- `GRAVE_ROB` / `RECYCLE` / `REUSE` — `tcg_match_manager.gd:886…`, `card_battle_controller.gd`, `graveyard_menus_controller.gd`
- `HASTE` — `tcg_card_instance.gd:169–171` *(implemented and on 4 cards — note the registry's "not used" comment for the Redfang Armada block is **stale**; `HASTE` is the one functional keyword in that block)*

##### Per-turn healing scan (`tcg_upkeep_resolver.gd`)
- `REGENERATE` — `:` (healing)
- `FORAGE` — healing
- `MAX_HEAL` — healing
- `TRANSMUTATION_WARD` — damage→HP conversion (1 point per source, via `resolve_max_heal`)
- `MENDING` — `:83`
- `AURA_FARM` — `:70`
- `SCAVENGER` — `:58`

##### Auras (`aura_calculator.gd`)
- `VALOR` — `:17,90`
- `INSPIRE` (+ alias `INSPIRATION`) — `:22,92`
- `RALLY` — `:26,94`
- `COMPANION` — `:33,98`
- `PACK_LEADER` — `:44,106`
- `FORMATION` — `:52,116,157`
- `MAGIC_CIRCLE` — `:57,121`
- `ENERGY_SIPHON` — `:65,131`
- `COMMAND` — `:74,139`

##### Attack typing *(code-only)*
- `RANGED` — drives attack-type resolution

---

#### Recommended cleanup order

1. **Delete Group A (24 keywords)** from `KEYWORD_REGISTRY` — zero blast radius.
2. **Strip Group B keywords from their cards** (Painted Sirens cards + `lw_jessamy_wren` + `mt_espionage`), then delete those 12 registry entries — *or* decide to actually implement the Painted Sirens charm/note mechanic.
3. **Drop Group C (4 deprecated aliases)** when ready to break external-mod back-compat.
4. **Fix the stale comment** on the `REDFANG_ARMADA` block — `HASTE` is functional; only the `BLOODLUST_*` / `RAID_*` siblings are dead.

Because the public `KEYWORDS` / `ALL_KEYWORDS` arrays are **derived** from `KEYWORD_REGISTRY`, removing an entry there automatically removes it from the authoring dropdowns and mod validation — no other file needs editing for the deletions themselves (only the card `.tres` edits in step 2).

---

#### Cleanup performed (2026-06-21)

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
