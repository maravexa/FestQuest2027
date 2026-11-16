# TCG elements and status effects

This page describes the shared card/element implementation used by Icons TCG. Other consumers must supply their own scheduling; the TCG turn cadence below does not describe real-time combat. The [physical damage/armor model](damage.md) belongs to the overworld and is not the TCG damage pipeline.

## Ownership and cadence

- [`tcg_constants.gd`](../../../autoloads/constants/tcg_constants.gd) owns stack types, proc defaults, and tick coefficients.
- [`EffectElements`](../../../icons_tcg/scripts/effects/effect_elements.gd) applies on-hit stacks, resolves element effects, and delegates decay.
- [`TCGCardInstance`](../../../icons_tcg/scripts/tcg_card_instance.gd) owns pools, immunities, status, stance-aware keyword reads, and effective-stat calculations.
- [`DamagePipeline`](../../../icons_tcg/scripts/effects/damage_pipeline.gd) owns damage/healing modifiers. Explicit HP grants and healing-element effects are distinct operations.

`TCGMatchManager._execute_end_phase()` ticks and decays the **incoming side's** stacks before its next turn. This is once per owner's turn, not on both players' END phases. Weather pulses run first. Fire, Sanguine, Frost and Storm consumption are processed before the separate Poison pass, then stacks decay by one. The outgoing side's freeze clears at its turn end. DRAW handles subsequent regeneration and healing effects. Preserve this order when changing scheduling.

## Elements

| Element | Current behavior |
| --- | --- |
| Fire | Tick damage is `ceil(stacks × BURN_TICK_DAMAGE)` through shields, plus a per-turn budget suppressing ordinary HP healing. |
| Storm | TCG consumes one pip per owner upkeep and arcs one base STORM shock to a random immediate same-row ally, or self if isolated. It grants no pips. The pre-consumption stack taxes that upkeep shield recharge; negative regeneration drains shield without damaging HP. |
| Poison | Tick damage is `ceil(stacks × POISON_TICK_DAMAGE)` and bypasses shields. Living ROTBORN carriers transmute poison to healing; Undead pip immunity takes precedence. |
| Frost | Reduces effective speed by one per stack. One stack has a 50% freeze chance at the element pass; two or more freeze unconditionally. |
| Sanguine | Locks healing capacity and clamps excess current HP without changing maximum HP. Unlocking cells does not heal them. See [ADR 0005](../../architecture/decisions/0005-sanguine-healing-cap.md). |
| Hex | Reduces effective attack by one per stack. |
| Shred | Reduces effective shield maximum by one per stack. |
| Physical, Magic | Damage elements with no innate stack proc. |
| Heal | Healing-element effects restore Living HP, do not heal Mech, and convert to 150% damage against Undead, rounded up. Explicit immunities/modifiers still apply. |

Fire/Poison and legacy self-tick coefficients remain **1.0**. Their applicable resistance uses integer truncation. TCG Storm arcs use the ordinary direct-damage reduction path, including its positive-hit minimum; no stack-scaled self tick also lands. The optional legacy `EffectElements` path remains for other consumers. Do not recover coefficients from old balance reports.

Undead has innate 50% resistance to direct Poison/Sanguine damage and cannot receive those stacks; it has no innate Physical resistance. Becoming Undead clears those stacks without healing. Lifesteal cannot drain an Undead target. [ADR 0006](../../architecture/decisions/0006-undead-damage-and-healing.md) records the intended cross-system contract; the shared [`HealResolver`](../../../shared/util/heal_resolver.gd) handles the living-type matrix for its consumers.

## Stack application and keyword activation

`CardDefinition.proc_chance_for()` resolves the default standard when `use_proc_standard` is enabled: Common Minions 50%, higher-rarity Minions 100%, Icons 150% for stacking elements. Gear and STUN keep their authored chance semantics. `TCGCardInstance.get_active_proc()` adds applicable weapon and matching-element board bonuses; `EffectElements` then applies the multi-attack speed adjustment.

Every full 100% guarantees one application of the authored `stack_count`; the remainder is the chance of one more application. This is not a promise that every swing gets the full printed chance after speed adjustment. Immunity and ANTIDOTE checks still gate the resulting stacks.

`elemental_stack_immunity` blocks new stacks without clearing old ones or reducing direct damage. Mech and Undead have their own type-specific guards. Read `is_immune_to_element_stacks()` and `apply_element_stack()` when adding a new stack source.

Combat keywords use the active ability slot, passive slot, eligible top-level fallback, equipped gear, and applicable grants/auras. Stance-blind printed-keyword queries are reserved for authoring or specific action eligibility; see [turns and combat](../../games/icons-tcg/turns-and-combat.md). The keyword registry in `tcg_constants.gd` owns IDs and parameter metadata; an entry alone is not proof every consumer implements it.

`RESIST` covers its authored element. `RESIST_MELEE`, `RESIST_RANGED`, and `RESIST_SPELL` cover attack types; `RESIST_ALL` covers all damage types reaching that branch. The pipeline takes the first covering elemental RESIST rather than multiplying multiple elemental RESIST slots together. Other mitigation stages remain distinct. Preview, AI, and commit callers must preserve those distinctions.

## Pools and status

Ordinary damage consumes shield before HP; true damage bypasses shield. OverSHD is consumed before ordinary shield and is not recreated by regeneration. Overheal similarly adds temporary HP capacity without changing the printed maximum. Explicit grant effects, ordinary healing, and Sanguine restrictions have different contracts.

The standard preset regenerates `max(effective SHD stat, 1)` in Attack and twice that amount in Defense at owner DRAW; base HP regeneration is zero. The SHD stat includes gear, stance modifiers, auras, and SHRED. Live matches use `TCGMatchRules`. `regenerate_shields()` subtracts the captured pre-consumption Storm count (or live pips outside that TCG upkeep) from that amount and applies a signed change, floored at zero for drains and capped at effective SHD plus remaining overshield for gains. SHRED continues reducing the effective maximum. `reset_shields()` remains a separate API and is not normal upkeep regeneration.

Stance changes apply the flat difference between the old and new effective shield maxima. Entering DEFENSE grants that modifier even to an empty pool; leaving removes it, floored at zero. Use `switch_stance()` instead of assigning the stance field when applying gameplay changes.

`apply_stun()` adds lost combat actions and immediately reduces remaining actions. The `is_stunned` display flag alone is not the mechanical lock. Frost's `is_frozen` blocks readiness; its lifetime follows the element/turn order above. Buff durations, potion durations, and stack decay have separate scheduling; do not treat every counter as interchangeable “rounds.”

## Verification

Relevant checks include `tools/test_element_ticks.gd`, `verify_undead_rules.tscn`, `verify_sanguine_cap.tscn`, `verify_mending_lifesteal.tscn`, `verify_card_slot_bars.tscn`, and the TCG rule/contract checks. See [verification](../../games/icons-tcg/verification.md) for exact commands, latest evidence, and failures. These links identify coverage; they do not assert every check currently passes.

## TCG environments

The [balance contract](../../games/icons-tcg/balance-playtest.md#environments-weather-and-barrier)
owns the two-owner-upkeep clock, odd-value split, Barrier immunity/attack restrictions,
Blight resource split and visual behavior. Environments are per side; ordinary stat
auras remain independent. TCG explicitly opts into consumption arcs. TD's adapter
and legacy default tick calls retain their own behavior.
