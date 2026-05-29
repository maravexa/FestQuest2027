# Elemental Matrix — Architecture Reference

## Stacking Elements (Apply on Hit, Resolve at End of Combat)

| Element | Proc Effect | Permanence | Decay |
|---------|-------------|------------|-------|
| **Fire** | 1 damage/stack (hits shields first) | Immediate damage | -1/turn |
| **Poison** | 1 TRUE damage/stack (bypasses shields) | Immediate damage | -1/turn |
| **Frost** | Sets lost_turn_count += 1/stack, consumed in upkeep | Consumed | -1/turn |
| **Storm** | 50%/75%/100% shock by 1/2/3+ stacks, sets stun_turns | Consumed | -1/turn |
| **Sanguine** | Each stack permanently reduces max_health by 1 | Permanent | -1/turn |
| **Hex** | Each stack reduces effective damage by 1 | Passive debuff | -1/turn |
| **Skewer** | Each stack reduces effective shield by 1 | Passive debuff | -1/turn |

Skewer pip color: #555555 (grey).

## Non-Stacking Elements

| Element | Effect |
|---------|--------|
| **Physical** | Default melee. 10% on-hit stun when shields depleted. UNDEAD resist 50%. |
| **Magic** | Universal damage, no bonus effects. NOT resisted by undead. |
| **Heal** | Heals living creatures. Deals ceil(value × 1.5) TRUE damage to undead. |

## Stack Application

Base chance: ability.elemental_chance (0-100%). If roll succeeds, apply +1 stack of the ability's element.

grants_stack field: applies +1 stack deterministically in ADDITION to the chance roll. Replaces legacy BURN_ON_HIT.

stack_count field (CardAbility, default 1): how many stacks a successful on-hit proc applies. Arch Mage Mara, Fire Mage Mik, and Ice Mage Ram set this to 2 ("always applies 2 stacks").

## Resistances & Immunities

- UNDEAD + Physical: 50% damage
- UNDEAD + Heal: 150% true damage
- HIGH_HEAT + Fire: 50% damage (fire stacks still apply)
- ROTBORN + Poison: immune (0 damage, no stacks, no procs)
- ANTIDOTE + Fire/Poison/Frost: 50% damage reduction AND no stacks (enforced in `apply_element_stack`, so every source — procs, BURN_ON_HIT, POISON_BLADES, ELEMENTAL_PARRY, SPLASH, specials — is blocked). Storm/Hex/Skewer/Sanguine are unaffected.

## Interaction with Keywords

- UNDEAD_BANE: ceil(damage × 1.5) to undead. Stacks multiplicatively with resistance.
- CHEF_MASTERY: doubles heal amount before undead multiplier.
- LIFESTEAL: heals on HP damage. Bypasses undead heal restriction.
- ELEMENTAL_PARRY: applies 1 stack of defense_ability.element to melee attacker + 1 elemental damage.
- PARRY: reflects get_effective_attack() damage to melee attacker (goes through shields via take_damage).

## Shield Mechanics

Shields are a separate HP pool. Damage hits shields first, then HP.
- current_shield: depletes as damage is absorbed
- get_effective_shield(): base + gear + stance + auras - skewer stacks
- reset_shields(): called at DRAW phase, sets current_shield = get_effective_shield()
- Poison bypasses shields entirely (true damage via take_true_damage)
- Shield aura bonuses (INSPIRATION, FORMATION) adjust current_shield immediately on board refresh

## Physical Stun Check

When a physical attack depletes the target's remaining shields (shields go to 0 from this hit): 10% chance to stun for 1 turn. Higher for heavy hitters (exact formula TBD).

## Proc Resolution Order (END Phase)

1. Fire procs (damage to each creature per fire stack)
2. Poison procs (true damage per poison stack)
3. Sanguine procs (max HP drain per stack)
4. Frost procs (set lost_turn_count, consumed in creature's next upkeep)
5. Storm procs (shock roll, set stun_turns, consumed)
6. Hex and Skewer: passive, no proc — just reduce effective stats
7. All stacks decay by 1
8. Remove dead creatures
9. ACROBAT/GRACEFUL_TRANSITIONS: auto-switch to defense stance
10. Temp buffs decrement, expired buffs removed
