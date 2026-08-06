# Elemental Matrix — Architecture Reference

## Stacking Elements (Apply on Hit, Resolve at End of Combat)

| Element | Proc Effect | Permanence | Decay |
|---------|-------------|------------|-------|
| **Fire** | 1 damage per upkeep while any stack remains (stack count = duration in rounds, NOT magnitude). Hits shields first; HIGH_HEAT halves it | Damage over time | -1/turn |
| **Poison** | 1 TRUE damage per upkeep while stacked, bypasses shields (stack count = duration). UNDEAD immune; ROTBORN heals +1/tick | Damage over time | -1/turn |
| **Frost** | −1 effective SPEED per stack (passive, in `get_effective_speed`, exactly like Hex/Shred). A creature frosted to 0 speed is flagged frozen and skips combat | Passive debuff | -1/turn |
| **Storm** | 1 damage per upkeep while stacked (stack count = duration in rounds). Each tick is a 50/50 split: TRUE damage (bypasses shields, like Poison) or NORMAL damage (shields first, like Fire) | Damage over time | -1/turn |
| **Sanguine** | −1 max HP per upkeep while stacked, permanently (stack count = duration in rounds). Now a real stacking element — applied by attacks whose ability sets a Sanguine element + `elemental_chance` (e.g. Headmistress Mara) | Permanent drain over time | -1/turn |
| **Hex** | Each stack reduces effective damage by 1 | Passive debuff | -1/turn |
| **Shred** | Each stack reduces effective shield by 1 | Passive debuff | -1/turn |

Shred pip color: #555555 (grey).

## Non-Stacking Elements

| Element | Effect |
|---------|--------|
| **Physical** | Default melee. 10% on-hit stun when shields depleted. UNDEAD resist 50%. |
| **Magic** | Universal damage, no bonus effects. NOT resisted by undead. |
| **Heal** | Heals living creatures. Deals ceil(value × 1.5) TRUE damage to undead. |

## Stack Application

Base chance: ability.elemental_chance (0-100%). If roll succeeds, apply +1 stack of the ability's element.

BURN_ON_HIT keyword: applies 1 fire stack to the target on every hit, unconditionally (independent of the chance roll).

stack_count field (CardAbility, default 1): how many stacks a successful on-hit proc applies. Arch Mage Mara, Fire Mage Mik, and Ice Mage Ram set this to 2 ("always applies 2 stacks").

## Resistances & Immunities

- UNDEAD + Physical: 50% damage
- UNDEAD + Heal: 150% true damage
- HIGH_HEAT + Fire: 50% damage (fire stacks still apply)
- UNDEAD + Poison: fully immune (0 damage, no stacks, no procs) — poison only affects the living
- ROTBORN + Poison: transmuted to healing. Never takes poison damage; instead heals. A direct
  poison-element hit heals by the attack's effective damage; poison stacks DO accrue and heal
  the holder +1 HP per tick (stacks decay normally). Overrides the undead immunity, so an undead
  ROTBORN heals rather than ignoring poison.
- ANTIDOTE + Fire/Poison/Frost: 50% damage reduction AND no stacks (enforced in `apply_element_stack`, so every source — procs, BURN_ON_HIT, POISON_BLADES, ELEMENTAL_PARRY, SPLASH, specials — is blocked). Storm/Hex/Shred/Sanguine are unaffected.
  - **Per-card scoping.** Fire/Poison/Frost is the *default* set (`Constants.ANTIDOTE_ELEMENTS`). A card may NARROW it by listing the elements on its ANTIDOTE ability's `elemental_resistances` — e.g. the Mages Guild alchemists (`mg_alchemist_alicia`, `mg_alchemist_cadence`) resist **Poison only**. `TCGCardInstance.get_antidote_elements()` / `resists_element_via_antidote()` own the scope and are read by BOTH the damage reduction (`DamagePipeline.defense_modifiers`) and the stack immunity, so the two can never disagree. Never test `has_keyword(&"ANTIDOTE")` against `ANTIDOTE_ELEMENTS` inline.

## Interaction with Keywords

- UNDEAD_BANE: ceil(damage × 1.5) to undead. Stacks multiplicatively with resistance.
- CHEF_MASTERY: doubles heal amount before undead multiplier.
- LIFESTEAL: heals on HP damage. Bypasses undead heal restriction.
- ELEMENTAL_PARRY: applies 1 stack of defense_ability.element to melee attacker + 1 elemental damage.
- PARRY: reflects get_effective_attack() damage to melee attacker (goes through shields via take_damage).

## Shield Mechanics

Shields are a separate HP pool. Damage hits shields first, then HP.
- current_shield: depletes as damage is absorbed
- get_effective_shield(): base + gear + stance + auras - shred stacks
- reset_shields(): called at DRAW phase, sets current_shield = get_effective_shield()
- Poison bypasses shields entirely (true damage via take_true_damage)
- Shield aura bonuses (INSPIRATION, FORMATION) adjust current_shield immediately on board refresh

## Physical Stun Check

When a physical attack depletes the target's remaining shields (shields go to 0 from this hit): 10% chance to stun for 1 turn. Higher for heavy hitters (exact formula TBD).

## Proc Cadence (once per round, not once per game-turn)

A round is two game-turns (one per player). Pips proc and decay once per **round**, at the
start of each creature's controller's turn — NOT every END phase. In `_execute_end_phase` the
tick/poison/decay loops run only for the side whose turn is about to begin (`not is_player_turn`,
before the turn flips), so a creature's stacks proc right before its own turn and never twice in
the same round. The `-1/turn` decay column therefore means "-1 per round" in practice.

## Proc Resolution Order (END Phase — upkeep side only)

1. Fire procs (1 damage while any fire stack remains; HIGH_HEAT halves)
2. Poison procs (1 true damage while stacked; UNDEAD immune & stacks cleared, ROTBORN heals +1)
3. Sanguine procs (1 max HP drained while stacked)
4. Storm procs (1 damage while stacked; 50% true damage / 50% normal damage absorbed by shields)
5. Hex, Shred, and Frost: passive, no proc — they reduce effective attack / shield / speed in the
   `get_effective_*` getters. (Frost additionally flags a creature frozen on the turn its speed hits 0.)
6. All stacks decay by 1
7. Remove dead creatures
8. ACROBAT/GRACEFUL_TRANSITIONS: auto-switch to defense stance
9. Temp buffs decrement, expired buffs removed
