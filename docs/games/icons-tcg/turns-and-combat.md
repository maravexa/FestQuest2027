# Turns and combat

Icons & Minions is a turn-based card game in which creatures, equipment, and Specials help reduce the opposing player's HP to zero. This page describes the production engine; values below are the current core preset, not immutable game-wide constants. See [verification](verification.md) for checked scenarios and outstanding gaps.

## Setup and the core preset

[`TCGMatchManager.setup_match()`](../../../icons_tcg/scripts/tcg_match_manager.gd) creates a fresh board and card instances, shuffles decks, chooses the starting side, and takes a separate rules resource. Human seats keep their opening hands; AI seats use `AIMulligan`. Tutorial opponents retain authored draw order and keep their opening hand.

[`default.tres`](../../../icons_tcg/data/match_rules/default.tres) owns these defaults:

| Setting | Core value |
| --- | --- |
| Player HP / shield | 100 / 0 |
| Opening hand / hand limit | 7 / 7 |
| Automatic draw | 1 card on each DRAW after the first game turn |
| Base spawn-point income | +3 per owner turn |
| Enemy targetability while spawning | Off for Icons and Minions |
| Optional draw | 1 card; costs 1, then 2, then 3 SP within that turn |
| Creature HP regeneration | 0% in either stance |
| Creature shield regeneration | max(SHD stat, 1) in ATTACK; twice that in DEFENSE |
| Failed draw penalty | 5 direct player HP, bypassing shield |
| Match turn limit | None |

Quickplay and LAN hosts can edit a copy using [`TCGMatchSettingsDialog`](../../../icons_tcg/ui/match_settings_dialog.gd); Campaign uses the core preset. `TCGMatchRules` also supports refill-to-limit draws and independent regeneration rates. These resources are mutable: setup copying isolates a match from its input, but does not make `manager.rules` read-only. Changes after setup must account for settings copied onto the board. Developer **Save as Core Default** writes the preset used by subsequent matches.

## A turn

Human auto-keep is intentional, not a pending interactive mulligan feature. RAISE_DEAD pickers
include both Minions and Icons from either graveyard, subject to price and class-row space.
See [ADR 0085](../../architecture/decisions/0085-human-opening-hands-and-raise-dead-eligibility.md).

The phase sequence is **DRAW → PLAY → END**. Combat happens inside PLAY. The `TurnPhase.COMBAT` enum value remains for compatibility with stored values, not as a live phase.

1. **DRAW:** advance the active side's creature readiness, resolve upkeep and regeneration, draw subject to the hand limit, and add income to its bank. The first game turn skips automatic drawing. Shield regeneration scales the effective SHD stat in the current stance (including gear, stance modifiers, auras, and SHRED), clamps that regeneration basis to at least 1 before the stance multiplier and Storm reduction, rounds up, and caps recovery at the effective maximum plus remaining overshield. Each pre-consumption Storm pip captured at that upkeep subtracts one from the regeneration amount; a negative amount drains shield, floored at zero, without damaging HP. SHRED continues reducing the effective ceiling. Regeneration cannot rebuild spent overshield. Price reductions are captured from qualifying turn-start abilities and remain fixed during that turn.
2. **PLAY:** spawn, equip, cast, attack, change stance, and buy draws in any legal order. Every action still has its own target, readiness, and resource requirements. The UI uses [`TurnActionAvailability`](../../../icons_tcg/scripts/battle/turn_action_availability.gd) to detect remaining actions; AI follows its own planning sequence. A paid draw requires the active side, hand space, at least one deck card, and the current progressive price. Its purchase count resets at DRAW.
3. **END:** preserve unspent SP without a ceiling or expiry, apply ending transitions, and expire/tick effects. Element stacks tick and decay for the side whose turn is about to begin, once per full round. Some timed buffs use alternating game turns; do not substitute a round count without tracing the resolver.

S25 `SP_DRAIN` and one-shot taxes share a maximum of one base SP per refresh and leave at least one base SP under custom incomes. They do not remove banked SP or bonus income. Legacy/mod-only standing taxes retain their previous behavior. Card effects may add income or future draws. Conscription currently grants +1 immediately and +1 at each of the next two owner refreshes; overlapping casts stack. Live prices come from `TCGMatchManager.spawn_cost_for()` / `TCGBoardState.spawn_cost_for()`, including captured class or faction/subclass discounts, rather than printed cost alone.

Restless Bones is a paid PLAY action by the active controller, not an attack. Its exact card must still be in that controller's graveyard, carry the authored keyword, fit an open front slot, and be affordable at the live spawn price **plus 1 SP**. Apply live discounts first, then the surcharge. Authored S25 bodies retain a one-SP floor and share a two-SP Recruit savings budget per owner turn, so their respawn costs at least two. Legacy zero-priced bodies retain the one-SP surcharge minimum. Local, relayed, and AI activations share that admission and the same resurrection commit; rejected requests consume no SP, RNG, events, or state revision.

RAISE_DEAD and RECYCLE are graveyard-targeted creature actions that spend one combat action. Their side-explicit manager admission is shared by local, relayed, and AI callers: the attacker must belong to the active side and be available, the submitted stance must be valid, and an explicit chosen card must still be in the submitted graveyard and match the action's authored scope. RAISE_DEAD also checks its live resurrection price and the chosen card's class row; RECYCLE requires hand space and returns GEAR only. REUSE remains a compatibility identifier and does not widen current RECYCLE actions to SPECIAL cards. A rejected request changes no stance, action budget, SP, hand, graveyard, board, RNG, events, or state revision.

LAUNCHER spends one combat action to fire an explicitly selected friendly creature at an explicitly selected legal enemy target, adding the launched creature's current HP as damage. LAUNCHABLE creatures survive; other eligible allies are sacrificed through normal death handling. The launcher then pays its authored two-turn firing recoil, with any ordinary RECOIL already paid by the attack counted toward that total. Local, relayed, and AI launches share side-explicit admission and commit, including live target, sacrifice, stance, action-budget, phase and terminal-state checks.

EMPOWER_ICON is the compatibility Tutelage action: an ATTACK-slot carrier may spend one combat action to grant that ability's authored permanent stat modifiers to a legal friendly Icon. No shipped card currently carries EMPOWER_ICON. The shipped Scholars' AMPLIFY keyword is instead a passive BROADCAST-aura multiplier and never admits this action. The manager retains the side-explicit EMPOWER_ICON boundary for compatible content; local, relayed and AI calls share it. Rejected LAUNCHER and EMPOWER_ICON requests consume no action budget or RNG and emit no events or state revision.

## Board, readiness, and targets

Each side has nine front slots and four back slots. Normal Minion placement uses the front; Icon placement uses the back. Both normally enter DEFENSE, sleep for one owner-turn interval, then wake. Intrinsic/passive HASTE bypasses this delay. Under the core preset, spawning Icons and Minions cannot be targeted by the enemy; their controller may still target them, and spawning is not general damage immunity. Custom match rules expose independent enemy-targetability toggles for the two classes.

[`TCGBoardState.get_valid_targets()`](../../../icons_tcg/scripts/tcg_board_state.gd) owns column line of sight, DIRECT, taunt, and target protections. Back Icons require a clear attacker-to-target ray through the opposing front rank; unrelated Minions do not create a global wall. `has_face_blocker()` is the separate face-screening predicate: a living, enemy-targetable front creature blocks immediately; a back creature must also be awake. An untargetable creature does not screen its player. DIRECT bypasses the front-row creature order, not this face predicate.

[`TCGCardInstance`](../../../icons_tcg/scripts/tcg_card_instance.gd) owns effective speed, stance abilities, gear, status, and attack allowance. Attacks spend the current allowance; changing stance recalculates remaining speed without restoring attacks already spent. `TCGMatchManager.validate_attack()` / `validate_stance()` provide side-explicit structured admission, and the manager owns the corresponding mutations for local UI, remote dispatch, and ordinary AI swings. Frozen creatures cannot act; stun taxes speed rather than necessarily disabling every action. Entering DEFENSE immediately adds the effective stance SHD modifier to current shield, even from zero; leaving DEFENSE removes it, floored at zero. For example, a +2 modifier changes 2/5 SHD to 4/7, or 0/5 to 2/7. Selecting the current stance again has no effect. Overshield is not scaled by stance changes. Passive, active-stance, gear, temporary, and aura-granted keywords have different activation sources: use `has_keyword()` and the appropriate ability lookup, not an inspection of printed keywords alone.

When the face-attack preview is open, END commits only the attackers still selected, then ends the turn. Turning an attacker off preserves that choice even if it has attacks remaining.

## Resolution ownership

[`TCGMatchManager._resolve_attack()`](../../../icons_tcg/scripts/tcg_match_manager.gd) owns attack ordering and signals. [`DamagePipeline`](../../../icons_tcg/scripts/effects/damage_pipeline.gd) supplies shared offensive/defensive calculations; [`SpecialResolver`](../../../icons_tcg/scripts/effects/special_resolver.gd) owns Special effects; [`HealResolver`](../../../shared/util/heal_resolver.gd) supplies living-type healing behavior. These are the TCG damage sources. Overworld armor/poise damage documentation is a different domain.

Shield normally absorbs damage before HP, but explicit bypass effects must retain their own path. HEAL restores Living HP, harms Undead, and is ineffective on Mech; direct HP/overheal grants are a separate operation. Elemental-stack immunity prevents new stacks without clearing existing stacks or implying direct-damage immunity. PHYSICAL, MAGIC, and HEAL are not stack-proc elements. Detailed element calculations belong to [the elemental contract](../../systems/combat/elements.md) and [`EffectElements`](../../../icons_tcg/scripts/effects/effect_elements.gd), while canonical keyword IDs/aliases live in [`TCGConstants`](../../../autoloads/constants/tcg_constants.gd).

`preview_attack()` shows deterministic damage/healing and possible returns without committing the attack. It is not a guarantee that a random dodge, parry, or stack proc will occur. AI expected-damage output is narrower; see [AI](ai.md). Preserve pool state and RNG state when changing either preview.

Ward prediction includes HP gained before remaining damage lands: with `HEAL_ON_DMG = 1`, a Living target at 2/3 HP and no shield survives an incoming 3-damage hit at 1 HP. Both UI and AI use the shared outcome calculation; [`verify_tcg_preview_ward_contract.tscn`](../../../tools/verify_tcg_preview_ward_contract.tscn) covers this regression and type/cap/shield variations. Parry and ward retaliation retain separate damage values and chances. These deterministic cases do not establish agreement for every multi-effect sequence or random outcome.

## Authored creature actions

A committed attack spends one action, including HEAL and Cleanse utility actions. Resolver internals do not spend a second action; counterattacks do not consume the defender's normal attack allowance.

Luminous Medic's Light Mend heals both adjacent friendly Painted Sirens in the same row by 1 HP in ATTACK; Radiant Mend heals them by 2 HP in DEFENSE. Choose one eligible neighbour to commit the whole action. It excludes the Medic, other factions, gaps and the other row; each recipient keeps the ordinary Living-type, Fire-suppression and healing-cap rules. An elemental weapon overriding its ATTACK element restores ordinary enemy-attack targeting for that stance. UI eligibility and area preview, AI healing choices, and authoritative requests use the shared [authored-action helper](../../../icons_tcg/scripts/effects/authored_creature_actions.gd).

Executive Rachel reveals the opposing deck's top card on successful play, regardless of stance. Only her controller receives that knowledge; see [networking](networking.md). Imperial Decree's current trigger follows its ATTACK-slot ownership: each committed ATTACK action grants +1 defense to other allies already in play, before dodge, through the current turn's END. This includes alive Living, Undead and Mech allies and excludes Rachel herself, matching INSPIRE's existing self-exclusion. The grant remains after she changes stance or leaves play; later arrivals do not receive it. It is a temporary grant, not a continuous INSPIRE aura. The trigger is the adopted interpretation of the authored text's otherwise unstated activation timing; her card text and stat modifiers are preserved.

[`verify_card_canon.tscn`](../../../tools/verify_card_canon.tscn) commits these authored actions and checks scope, preview agreement, attack budgets, trigger and expiry boundaries. These focused checks do not claim every card description has been exhaustively verified.

## Match endings and exhausted decks

Matches have no turn limit and never end in a draw. Play continues until one player's HP reaches zero; that player loses. The first lethal player-HP change decides the result in effect-resolution order. Later effects cannot replace that result, and match-end signals emit once. An already-committed face-attack volley still resolves every selected swing, retaining negative final HP so its full overkill is visible. `_check_hp_death()` reports victory or defeat from seat one's perspective after that volley.

Emptying a deck is not an immediate loss. An unsuccessful draw attempt costs **5 player HP directly**, leaving shield unchanged. The penalty occurs once per failed draw call, including a multi-card request the deck can satisfy only partly. Drawing the last available card successfully causes no penalty by itself. Automatic DRAW checks an exhausted deck on every turn after the opening game turn, even with a full hand or a refill rule that would otherwise request zero cards. Requested draws consume cards from the deck even when the hand is full; overflow goes to the owner's graveyard. This keeps full hands from indefinitely preventing exhaustion. Opening deals suppress fatigue.

The fatigue amount is fixed, and legacy serialized turn-limit or deck-out-damage settings cannot change these rules. A turn-clock timeout ends the active PLAY turn; it does not itself decide the match. Forfeit and referee paths reduce the losing player's HP to zero and use the same terminal result handling.

## Rank-aware damage footprints

Original IconsTCG uses physical board columns for Splash, Sweep, Fan and Momentum. The front rank has nine creature cells; the back rank has Icon cells at columns 2, 3, 5 and 6. Identity and support cells never receive these secondary hits. See [ADR 0128](../../architecture/decisions/0128-rank-area-damage-and-deck-config.md) for exact clipping, direction and authoring defaults. These changes do not alter IconicElements rules.

Splash radii 1/2/3 cover nominal widths 3/5/7 on the primary rank and 1/3/5 on the other rank. Body Double prevents direct selection but permits collateral damage. Sweep includes the selected cell and its authored number of additional cells in the selected left/right direction; empty cells consume distance and decay. Fan 3 covers three centered same-rank cells with equal raw damage and source-to-recipient tracers. Defenses still apply per recipient.

Momentum carries a landed hit's post-primary-resistance damage one rank straight
back in the same column, even through an ordinary survivor. There is no diagonal
center fallback, third rank or player damage. A surviving Momentum Cancel carrier
with two adjacent friendlies stops it; a lethal hit proceeds. Formation is sampled
before the hit, so independent Splash damage does not retroactively change its
cancel. See [ADR 0203](../../architecture/decisions/0203-tcg-line-of-sight-and-orders.md).

Stampede deals three Physical/MELEE damage to enemy creatures, then each ready
friendly Beast makes one bonus forward strike. Rachel's ATTACK Command is confirmed
by selecting Rachel again: all ready friendlies, including Rachel, strike forward
once. Rachel spends one action; allied normal attack budgets remain. Readiness,
Barrier, fixed columns, taunt and ordinary reactions still apply. No target in a
column means no strike, never a face fallback. Orders are nonrecursive and process
front then back, left to right, recomputing targets after deaths. Current-stance
HEAL can heal a Living opponent. Previews show current lanes; they do not predict
later deaths or random rolls.


Authored S25 prices and named campaign encounters follow the [balance playtest contract](balance-playtest.md).

## Side environments

The [environment contract](balance-playtest.md#environments-weather-and-barrier)
defines the mutually exclusive weather/Barrier slot on each side. Weather pulses
before ordinary elemental upkeep, and the environment clock finishes only after
DRAW damage, regeneration and income, immediately before PLAY. Half totals round
up first/down second. Barrier covers current/later creatures and the identity,
blocks damage and explicit targeting, and prevents outgoing attacks/damage casts;
ordinary untargeted support remains available. Shield Wall is an independent buff.
Blight grants one caster SP and books one nonstacking next-opponent-refresh tax;
Barrier blocks the protected side's poison/tax without blocking the caster gain.

## Novice Mage Defense damage

Canonical S25 Novice Flame, Frost and Storm Mages deal at most **1 damage in DEFENSE**,
after offensive bonuses and before target defenses. Gear, auras, permanent buffs,
extra attack damage and converted HEAL-versus-Undead damage cannot exceed that limit.
Suppression, immunity and shields still apply normally; zero damage is not raised to one.
Their base HP is 3 and their unbuffed ATTACK damage is 5. Runtime stats, AI/UI previews,
public views and card summaries use the same TCG-only damage rule. TD and 3D consumers
read the shared authored HP and use their own damage formulas. A new custom card ID
retains its user-authored damage rules.
The `s25_balance` check exercises all three Mages, both seats and the shared consumers.
