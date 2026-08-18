# Elemental Matrix — Architecture Reference

## Stacking Elements (Apply on Hit, Resolve at End of Combat)

**Every stacking element now scales with its stack count.** A tick deals
`ceil(stacks x TICK_DAMAGE)`, and then exactly one stack decays.

**Fire and Storm are priced at HALF a point per stack; Poison is a full point.** Scaling at a full
point for all three was measured and was too strong — see `docs/S25_EXOTIC_BALANCE_AUDIT.md` §29. Fire
and Storm are the two elements that *also* carry a pool affinity, so their damage was compounding
twice; halving the base is what stops a 5-stack burn dealing 8 to a 6-HP creature. Poison keeps the
full point because it is the only ticking element with counterplay already printed on cards (UNDEAD
immune, ROTBORN heals from it, ANTIDOTE blocks the stack) and it carries no affinity to compound
with.

The tick is **ceil()ed, never floored** — a floor would make a single pip deal zero, and a lone
elemental proc would be completely wasted.

The damage elements used to be the odd ones out: Fire, Storm and Poison each dealt a FLAT 1 per tick
no matter how deep the stack, with the count acting purely as a countdown of remaining turns — while
Hex, Shred and Frost have always been read per-stack in the `get_effective_*` getters. So stacking a
debuff was worth doing and stacking a burn was worth nothing; worse, a flat 1 was absorbed and erased
by any shield at all, which is why five burn pips could visibly do nothing. One rule now covers all
of them.

| Element | Proc Effect | Permanence | Decay |
|---------|-------------|------------|-------|
| **Fire** | `ceil(stacks x 0.5)` damage per upkeep. Shields absorb at face value; whatever reaches HP is multiplied by `FLAME_HP_POOL_MULT` (**+50%**) — flame is the element that eats health. HIGH_HEAT halves the tick again (floored) | Damage over time | -1/turn |
| **Poison** | `stacks` TRUE damage per upkeep (a full point per stack), bypasses shields. UNDEAD immune; ROTBORN heals for the same amount instead | Damage over time | -1/turn |
| **Frost** | −1 effective SPEED per stack (passive, in `get_effective_speed`, exactly like Hex/Shred). A creature frosted to 0 speed is flagged frozen and skips combat | Passive debuff | -1/turn |
| **Storm** | `ceil(stacks x 0.5)` damage per upkeep, **always through the shield**, which absorbs at `STORM_SHIELD_POOL_MULT` (**+50%**) — storm is the element that eats shields | Damage over time | -1/turn |
| **Sanguine** | −1 max HP per upkeep while stacked, permanently. **Deliberately NOT scaled** with the stack: this is permanent max-HP loss with no way back, so a 5-stack draining 5/turn would delete a creature rather than bleed it. The count stays a countdown here | Permanent drain over time | -1/turn |
| **Hex** | Each stack reduces effective damage by 1 | Passive debuff | -1/turn |
| **Shred** | Each stack reduces effective shield by 1 | Passive debuff | -1/turn |

Shred pip color: #555555 (grey).

### Pool affinity — which pool an element is good against

Fire and Storm are both damage-over-time, and before this they were both simply "chip damage". The
affinity multipliers give them opposite jobs: **flame eats health, storm eats shields.**

The rule is applied in `TCGCardInstance.take_pool_weighted_damage()`: the tick is split against
shield and HP **at face value first**, then each portion is multiplied by that pool's affinity and
rounded UP (matching `DamagePipeline._reduce`). Splitting before multiplying is what keeps it
explainable — the shield still stops the same *number of points* it always did, and the affinity only
changes how much of that pool each stopped point removes:

| Tick | Target | Result |
|---|---|---|
| 5 burn | 0 shield, 30 HP | raw `ceil(5 x 0.5)` = 3 → **5 HP** (`ceil(3 x 1.5)`) |
| 1 burn | 0 shield, 30 HP | raw `ceil(1 x 0.5)` = 1 → **2 HP** — a lone pip is never worthless |
| 6 burn | 1 shield, 30 HP | raw 3 → 1 stopped by the shield, 2 through at `ceil(2 x 1.5)` = **3 HP** |
| 4 storm | 20 shield | raw 2 → **3 shield** stripped (`ceil(2 x 1.5)`) |
| 6 storm | 1 shield, 30 HP | raw 3 → 1 shield, then **2 HP** — storm has no HP affinity, only a shield one |
| 3 poison | 10 shield, 30 HP | **3 HP**, shield untouched — full point per stack, bypasses shields |

**Storm no longer bypasses shields at all.** It used to flip a coin each tick between true damage
(poison-style) and normal damage, which made it a hybrid of fire and poison with no job of its own —
and once the shield affinity landed, half of every storm's ticks were skipping the very pool the
element is supposed to be good against. The coin flip is gone. `STORM_TRUE_DAMAGE_CHANCE_PCT` has
been retired, and the combat log now names the pool the tick actually hit.

**HIGH_HEAT halves the burn tick (floored).** While burn was a flat 1 this same expression *deleted*
it — `int(1 * 0.5)` is 0 — and that accidental immunity was the single reason Scrumptious Sizzle beat
Elemental Storm (see `docs/S25_EXOTIC_BALANCE_AUDIT.md` §2, systemic finding 3). Now that burn scales,
halving is a real halving: a 5-stack burns a HIGH_HEAT creature for 2 rather than 0. The FLOOR is
kept deliberately, so a single pip still does nothing to a creature that lives in the fire while a
real stack gets through. `RESIST_MULT_HIGH_HEAT` is shared with the resistance pipeline, which
applies it to direct fire HITS; this is the burn TICK.

The arithmetic is pinned by `tools/test_element_ticks.gd` (`godot --headless --script ...`), because
a sweep can tell you a guild moved three points but not whether five burn pips dealt five damage.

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
