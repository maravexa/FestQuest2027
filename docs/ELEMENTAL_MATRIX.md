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
| **Fire** | `stacks` damage per upkeep, plain — the shield absorbs it like anything else. AND each stack **blocks one HP of HEALING** for the turn (`TCGCardInstance.heal_suppression_remaining`) — flame is the element that eats health, and it says so by stopping the health coming back. a FIRE RESIST halves the tick (floored) | Damage over time + heal denial | -1/turn |
| **Poison** | `stacks` TRUE damage per upkeep (a full point per stack), bypasses shields. UNDEAD immune; ROTBORN heals for the same amount instead | Damage over time | -1/turn |
| **Frost** | −1 effective SPEED per stack (passive, in `get_effective_speed`, exactly like Hex/Shred). A creature frosted to 0 speed is flagged frozen and skips combat | Passive debuff | -1/turn |
| **Storm** | `stacks` damage per upkeep, plain — absorbed by the shield like anything else. AND each stack **blocks one point of shield RECHARGE** at the next upkeep (`TCGCardInstance.projected_shield`) — storm is the element that eats shields, and it says so by stopping the shield coming back | Damage over time + regen denial | -1/turn |
| **Sanguine** | −1 max HP per upkeep while stacked, permanently. **Deliberately NOT scaled** with the stack: this is permanent max-HP loss with no way back, so a 5-stack draining 5/turn would delete a creature rather than bleed it. The count stays a countdown here | Permanent drain over time | -1/turn |
| **Hex** | Each stack reduces effective damage by 1 | Passive debuff | -1/turn |
| **Shred** | Each stack reduces effective shield by 1 | Passive debuff | -1/turn |

Shred pip color: #555555 (grey).

### Pool identity — which pool an element is good against

Fire and Storm are both damage-over-time, and before this they were both simply "chip damage". They
have opposite jobs: **flame eats health, storm eats shields.**

They used to say so with a DAMAGE multiplier — `FLAME_HP_POOL_MULT` / `STORM_SHIELD_POOL_MULT`, a
+50% against the pool each owned, applied by a `take_pool_weighted_damage()` that split the tick
against shield and HP before multiplying. Both constants, that function and the whole affinity
concept are **gone**. (They had already been tuned to 1.0 in the 0.5 reset, so removing them changes
no number — see `docs/0.5_BALANCE_AUDIT.md`, which is history, not current rules.)

Each element now states its pool by **suppressing** it instead. Both ticks deal plain damage through
`take_damage()`, and the identity lives in what the pool cannot do afterwards:

| Element | Tick | Suppression |
|---|---|---|
| **Storm** | `stacks` damage, shield absorbs first | −1 shield RECHARGE per pip at the next upkeep (`projected_shield`) |
| **Fire** | `stacks` damage, shield absorbs first | −1 HP of HEALING per pip for the turn (`heal_suppression_remaining`) |

That is a better statement of the same identity than a multiplier was. A damage affinity only made
the tick bigger; suppression stops the damage being *undone*, which is what "eats shields" and "eats
health" should mean — and it is what makes stacking storm on a braced defender, or fire on a healer,
worth doing at all.

Both suppressions are **once per turn, not per event**, so the board card's SHD/HP bars can forecast
them exactly: each marks the cells that come back with a dash (see `docs/ICONS_AND_MINIONS.md` →
"SIMPLE board cards"). Fire's is spent from a per-turn budget armed beside the shield reset, so
several small heals in one turn are blocked by the same total a single large one would be — and the
forecast, which subtracts the pips once from the summed upkeep heal, is what actually lands.

Fire's suppression applies at `heal_up_to_max()`, the one door every heal in the game goes through
(upkeep keywords, heal attacks, potions, lifesteal, soul reaper), so a burn cannot be healed around
by picking a different source.


**Storm no longer bypasses shields at all.** It used to flip a coin each tick between true damage
(poison-style) and normal damage, which made it a hybrid of fire and poison with no job of its own —
and once the shield affinity landed, half of every storm's ticks were skipping the very pool the
element is supposed to be good against. The coin flip is gone. `STORM_TRUE_DAMAGE_CHANCE_PCT` has
been retired, and the combat log now names the pool the tick actually hit.

**A FIRE RESIST halves the burn tick (floored).** While burn was a flat 1 this same expression *deleted*
it — `int(1 * 0.5)` is 0 — and that accidental immunity was the single reason Scrumptious Sizzle beat
Elemental Storm (see `docs/S25_EXOTIC_BALANCE_AUDIT.md` §2, systemic finding 3). Now that burn scales,
halving is a real halving: a 5-stack burns a fire-warded creature for 2 rather than 0. The FLOOR is
kept deliberately, so a single pip still does nothing to a creature that lives in the fire while a
real stack gets through. `RESIST_MULT_a FIRE RESIST` is shared with the resistance pipeline, which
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

If the proc roll succeeds, apply +1 stack of the ability's element (× `stack_count`, × any doubling).

BURN_ON_HIT keyword: applies 1 fire stack to the target on every hit, unconditionally (independent of the chance roll).

stack_count field (CardAbility, default 1): how many stacks a successful on-hit proc applies. Arch Mage Mara, Fire Mage Mik, and Ice Mage Ram set this to 2 ("always applies 2 stacks").

## THE ELEMENT PROC STANDARD (0.5) — read this before authoring any card

**The proc chance is NOT authored per card. It is derived from what the card IS.**

| card | procs its element |
|---|---|
| **COMMON Minion** | **50%** |
| **ODD (or better) Minion** | **100%** |
| **ICON** (any rarity) | **100%, plus a 50% roll to DOUBLE the pips** |

So an Icon always lands at least one pip and lands two half the time. The rarity ladder reads as
"more reliable, then more of it" rather than as an arbitrary percentage typed onto each card.

**Applies to:** FIRE, STORM, FROST, POISON, SANGUINE, HEX, SHRED — every guild, every faction, every
season. MAGIC / PHYSICAL / HEAL are not in the list because they apply no stack.

**Two exemptions:**
- **STUN abilities.** A stun is not a status pip; it is rolled from `get_stun_pct()`. Standardizing
  these would silently re-tune every stunner in the game.
- **GEAR.** A weapon's authored chance is its own (Resonance Grenade's guaranteed storm proc).
  `get_active_proc()` takes the MAX of creature and weapon, so gear can only ever help.

### How to author a card under the standard

Set `element`. **Leave `elemental_chance` alone** — the engine ignores it for any governed ability.
Set `stack_count` if the card should apply more than one pip per proc (that is still per-card).

This is deliberately an ENGINE rule, not a value baked into the `.tres` files:

- Every S26 and S27 card still to be authored inherits it for free. **Future season work follows
  the standard automatically** — there is nothing to remember and nothing to copy.
- No card can drift off it, and no balance round can accidentally re-tune one card's reliability
  while leaving its tier-mates behind. Before 0.5 the same tier held 0%, 33%, 50% and 100% cards
  with no rule behind the split, and most defense abilities had never had a number typed in at all.
- Modded cards obey it too.

### Where it lives

| piece | file |
|---|---|
| The table, the element list, the exemptions | `autoloads/constants/tcg_constants.gd` → "ELEMENT PROC STANDARD" |
| Facade re-export | `autoloads/constants/constants.gd` → `element_proc_chance_pct()` etc. |
| Per-card resolution (one implementation, shared by engine and UI) | `CardDefinition.proc_chance_for()` / `proc_double_chance_for()` |
| Combined with gear, read by the engine | `TCGCardInstance.get_active_proc()` |
| The double-pip roll | `TCGMatchManager` attack resolution, step 10, beside DOUBLE_ABILITY's doubling |

The double roll is deliberately NOT made in `get_active_proc()`: that getter is a pure read of
stored state like every other getter on the instance, so it reports `double_chance` and the
resolution site rolls it. DOUBLE_ABILITY's pip doubling is independent and multiplies with it — a
spellweaving Icon that wins both rolls applies four pips.

**`elemental_chance` is now legacy for creatures.** It is still read for gear, for STUN abilities,
and for any element outside the list, so the field stays — but a number typed onto a Minion or Icon
ability with a status element has no effect. `docs/0.5_BALANCE_AUDIT.md` round 34 measures what
adopting the standard cost.

## Resistances & Immunities

**The three ward functions are separate, and each covers exactly one thing** (0.6.1 — before that a
MAGIC `RESIST` was the union of the first two, so a ward printed "Half MAGIC DMG" also halved a FIRE
spell, and also blunted the MAGIC-element *weapon* swings most Painted Sirens and Crescent Academy
cards make; neither half was printed on any card):

| Keyword | Covers | Carrier example |
|---|---|---|
| `RESIST` @ element E | damage whose **element** is E — and nothing else | Novice Ward (MAGIC), Elemental Attunement (FROST/FIRE/STORM) |
| `RESIST_SPELL` | the **SPELL attack type**, any element | Greater Ward (Arch Mage Mara) |
| `RESIST_ALL` | **everything** | Arcane Barrier (both Mishas), Rainbow Corset, The Deep |

The **one** surviving widening is `PHYSICAL`: a physical resist still also covers every MELEE/RANGED
blow whatever element it carries. That is the same shape of over-reach the MAGIC arm had, kept
deliberately — it is what `RESIST_MELEE`'s ranged coverage is balanced against. `RESIST_MELEE` covers
melee **and** ranged of any element. Coverage lives in one function, `DamagePipeline.resist_covers()`.

A creature may carry more than one `RESIST` (the Novice Mages ward MAGIC on their defense ability and
their own element on their passive); `defense_modifiers` applies the **first that covers** the hit,
never two, so two 50% resists can never compound to 75%. All of the resist family is **stance-gated**
since 0.6.1 — a resist printed on the defense ability is live only while braced.

- UNDEAD + Physical: 50% damage
- UNDEAD + Heal: 150% true damage
- RESIST @ FIRE + Fire: 50% damage, ticks included (fire stacks still apply)
- UNDEAD + Poison: fully immune (0 damage, no stacks, no procs) — poison only affects the living
- ROTBORN + Poison: transmuted to healing. Never takes poison damage; instead heals. A direct
  poison-element hit heals by the attack's effective damage; poison stacks DO accrue and heal
  the holder +1 HP per tick (stacks decay normally). Overrides the undead immunity, so an undead
  ROTBORN heals rather than ignoring poison.
- ANTIDOTE + Fire/Poison/Frost: 50% damage reduction AND no stacks (enforced in `apply_element_stack`, so every source — procs, BURN_ON_HIT, POISON_BLADES, PIP_MELEE, SPLASH, specials — is blocked). Storm/Hex/Shred/Sanguine are unaffected.
  - **Per-card scoping.** Fire/Poison/Frost is the *default* set (`Constants.ANTIDOTE_ELEMENTS`). A card may NARROW it by listing the elements on its ANTIDOTE ability's `elemental_resistances` — e.g. the Mages Guild alchemists (`mg_alchemist_alicia`, `mg_alchemist_cadence`) resist **Poison only**. `TCGCardInstance.get_antidote_elements()` / `resists_element_via_antidote()` own the scope and are read by BOTH the damage reduction (`DamagePipeline.defense_modifiers`) and the stack immunity, so the two can never disagree. Never test `has_keyword(&"ANTIDOTE")` against `ANTIDOTE_ELEMENTS` inline.

## Interaction with Keywords

- UNDEAD_BANE: ceil(damage × 1.5) to undead. Stacks multiplicatively with resistance.
- DOUBLE_HEALING: doubles heal amount before undead multiplier.
- LIFESTEAL: heals on HP damage. Bypasses undead heal restriction.
- PIP_MELEE: applies 1 stack of the ward ability's element to a MELEE attacker. **No damage is
  reflected** — the payload is purely the status effect, and the stack lands **unconditionally
  (100%)** rather than being rolled against `elemental_chance`, which is no longer consulted here.
  Only the seven `STACKING_ELEMENTS` apply. Resolved at `TCGMatchManager._resolve_attack` step 14,
  immediately after PARRY (step 13), and it still fires when the ward's carrier died
  to the hit that triggered it. (Replaced ELEMENTAL_PARRY, which also dealt 1 guaranteed elemental
  damage and rolled its stack — see `docs/S25_EXOTIC_BALANCE_AUDIT.md` §18.1 for why the reflect went.)
- PARRY: reflects get_effective_attack() damage to melee attacker (goes through shields via take_damage).

## Shield Mechanics

Shields are a separate HP pool. Damage hits shields first, then HP.
- current_shield: depletes as damage is absorbed
- get_effective_shield(): base + gear + stance + auras - shred stacks. The regenerating MAXIMUM.
- reset_shields(): called at DRAW phase, sets current_shield = get_effective_shield() + overshield
- Poison bypasses shields entirely (true damage via take_true_damage)
- Shield aura bonuses (INSPIRATION, FORMATION) adjust current_shield immediately on board refresh
- All damage absorption goes through the single `_absorb_shield()` chokepoint

### Overshield — the one buffer that does NOT regenerate (OVERSHIELD_ON_DEATH)

`TCGCardInstance.overshield` raises the shield CAP above `get_effective_shield()` **without raising
the printed maximum**. It is the only shield in the game that damage removes *permanently*:

| | regular shield | overshield (bone armour) |
|---|---|---|
| counts toward `get_effective_shield()` | yes | **no** |
| refilled at upkeep | yes, to full | **no — carried over at its eroded value** |
| absorbed first | second | **first** |
| restored by | every DRAW phase | **only another corpse** |

Damage eats it FIRST, and that ordering is load-bearing: consumed last, the self-refilling regular
buffer would shield it from ever being whittled — which is precisely the defect this replaced.
Before 0.5 OVERSHIELD_ON_DEATH raised the MAX, so `reset_shields()` handed the entire accumulated stack back
every single turn and an unanswered Bonehunter grew without limit.

Every site that caps `current_shield` at the effective maximum must cap at
`get_effective_shield() + overshield` instead — `switch_stance()` and
`TCGBoardState.refresh_all_auras()` do. A stance flip or a dying INSPIRE carrier claws back only
what it granted, never bone armour. See `docs/0.5_BALANCE_AUDIT.md` round 36 for the measurement.

### Overheal — the same contract for HP (MAX_HEAL, OVERHEAL_PER_TURN)

`TCGCardInstance.overheal` is the HP twin of the overshield, and follows the identical rule:
**`max_hp` stays pinned at what the card was printed with** (plus gear and stat buffs, which are
identity rather than accrual), and the cap-growth keywords push `current_hp` ABOVE it instead.

| | regular HP | overheal |
|---|---|---|
| counts toward `max_hp` | yes | **no — the printed maximum never grows** |
| restored by healing | yes, up to `max_hp` | **no** |
| eroded by damage | yes | **yes, and FIRST** |
| granted by | — | MAX_HEAL, OVERHEAL_PER_TURN |

In ordinary play this changes less than the shield version did, because nothing refills HP each
turn — a raised maximum and an overheal look the same until something removes them. It exists so
that *"reduce HP to the maximum if it is above it"* is a well-defined operation, which is what
DISPEL needs.

**Two rules for any code that touches HP:**
1. **Heal through `heal_up_to_max(amount)`.** It caps at `max_hp` and returns what was actually
   restored, and critically it NEVER reduces `current_hp`. The eight call sites it replaced all
   wrote `current_hp = mini(current_hp + x, max_hp)`, which silently strips overheal off a creature
   sitting above its maximum — a lifesteal proc would have deleted a Deer Herd's accrued growth.
2. **Clamp to `get_hp_cap()`, never to `max_hp`.** SANGUINE's max-HP drain and the gear-strip paths
   do. Damage removes overheal; nothing else may.

All HP loss goes through the single `_lose_hp()` chokepoint, which erodes overheal first — the same
shape as `_absorb_shield()`.

## DISPEL — reset to spawn conditions

`DISPEL` (Enchanter Luke's attack ability) returns the target to the state it spawned in. It is the
counterpart to all of the accrual above: everything the board did to a creature comes off at once.

| | dispel |
|---|---|
| equipped gear (4 slots + potion) | **stripped and sent to the owner's GRAVEYARD**. Since 0.6.1 the four permanent slots go through `TCGMatchManager.destroy_gear()` — the one gear-destruction chokepoint — so a dispel pays OVERSHIELD_ON_GEAR_BREAK, emits `gear_disabled` and records the destroyed-gear stat exactly as the DISABLE_GEAR keyword does. The potion still leaves via `expire_consumable()`, the only path that slot accepts. |
| element stacks, stat buffs, dodge/damage-resist buffs | cleared |
| stun, freeze, lost turns, COPY_ELEMENT_ON_HIT-stolen element | cleared |
| BLOODLUST damage / OVERSHIELD_ON_DEATH shield accruals | cleared |
| DMG, SPD, DEF, max HP | **always reset to printed — up or down** |
| HP and SHIELD | **clamped DOWN to the maximum if above it (overheal / bone armour); left alone if below** |

**Dispel never heals.** A creature at 2 of 6 HP is still at 2 of 6 afterwards. That asymmetry is the
point: it is a reset of what was ADDED, not a restoration.

Gear goes to its **owner's** graveyard, not the dispelled creature's side — a piece taken by
PICKPOCKET had its ownership flipped to the thief at steal time, and destroying it must not hand the
victim a card back.

Deliberately untouched, because none of it is a board effect: stance (a dispel does not un-commit an
attacker mid-combat), summoning sickness / `creature_state`, `turns_on_board` (BROADCAST progress),
ownership, and the living-type override. Aura bonuses are not cleared either — they are derived from
the board on every refresh and would reappear immediately; a dispel removes what was *done to* the
creature, not who is standing next to it.

Two cards dispel, and they share one implementation:

| card | scope | cost |
|---|---|---|
| **Enchanter Luke** — "Dispel" attack ability | the creature it hits | **spawn points equal to the TARGET's spawn cost**: 1 Common Minion / 2 Odd Minion / **3 Icon**, paid from the attacker's pool. Nothing dispellable → charges nothing; short of points → announced and skipped, the attack still lands. |
| **Mass Dispel** (Mages Guild SPECIAL) | **one whole SIDE — yours or theirs, the caster picks** | no extra cost — the special's own spawn cost was already paid |

Implementation: `TCGBoardState.dispel_creature()` does the gear-to-graveyard half and calls
`TCGCardInstance.dispel_to_spawn_state()`; both cards go through it so they cannot drift.

> **A dispel erases the CASTER's debuffs too — and that is deliberate.** Element stacks are "effects
> on the target", so a dispel strips the fire / frost / hex the dispelling side put there. A dispel
> is a RESPAWN: the creature starts clean, and that means clean of everything.
>
> Round 38 measured the cost of that at **−0.9 Mages Guild** when Mass Dispel could only hit the
> enemy board — the guild's whole plan is stacking elements on the enemies it then wiped clean.
> Round 39's answer was not to soften the wipe but to make the target a CHOICE: `ALL_EITHER_SIDE`
> lets the caster reset their own poisoned board instead, which recovered +0.4 of it.
>
> **Mass Dispel's target side is chosen by clicking any creature on it** — both boards highlight,
> and the click names a team rather than a victim. `AIPlayScorer._dispel_side_value()` scores both
> sides for the AI, flipping the sign of every term by whose board it is; without it the generic
> threat ranking would always pick the biggest enemy, i.e. always the worse half of the card.

## Physical Stun Check

When a physical attack depletes the target's remaining shields (shields go to 0 from this hit): 10% chance to stun for 1 turn. Higher for heavy hitters (exact formula TBD).

## Stun is a SUB-TURN TAX, not a lock

A stun costs its victim `lost_turn_count` **combat sub-turns**, subtracted from effective speed in
`TCGCardInstance.get_effective_speed()` in exactly the same place, and by exactly the same rule, as
FROST's per-pip subtraction:

```
total = max(total, 1)                       # stance/gear modifiers can never zero a creature
total -= element_stacks[FROST]              # one sub-turn per frost pip
total -= lost_turn_count                    # one sub-turn per turn of stun
return max(total, 0)                        # only these two may reach zero
```

So a 1-turn stun takes one swing of a 2-speed body's two, and all of a 1-speed body's one. It used to
be a boolean in `_is_combat_ready()` that switched attacking off wholesale — which meant a stun was
worth *more* the faster the target was, the exact opposite of what a speed guild needs (see
`docs/GUILD_IDENTITY.md` §3a). `is_stunned` is now a display signal only; `combat_turns_remaining` is
the gate for a stun.

**`is_frozen` is NOT** — it is a hard gate in `_is_combat_ready()`, and the reason is the upkeep
ordering. The flag is raised in step 5 below, and step 6 then decays a frost pip off the very
creatures it was raised on. One pip is exactly what locks a 1-speed body, so leaving the freeze to
the sub-turn count meant `prepare_for_combat()` re-derived a speed of 1 and the creature swung a full
turn with FROZEN painted across it. Freeze is not a partial tax like a stun: it is only ever set when
frost has taken *all* of a creature's speed, so the flag means "cannot act" and the count is not
allowed to contradict it. Guarded by `godot --headless tools/verify_freeze_lock.tscn`.

Consequences worth knowing when authoring:

- **Every stun carries turns.** `apply_stun()` defaults to `turns = 1` — a zero-turn stun would be a
  no-op under this model. The STUN keyword proc, the physical stun chance and STUN_MELEE are all
  1-turn stuns; stun specials author 1–3.
- **A stun landing mid-turn bites immediately.** `apply_stun()` also deducts from
  `combat_turns_remaining`, because the count for the current turn was committed before the stun
  existed. It cannot double-dip: on any other turn `prepare_for_combat()` re-derives the count from
  effective speed, which already includes the tax.
- **The LAUNCHER recoil goes through the same door** (`TCGMatchManager._apply_launch_recoil`), so
  firing spends the rest of the current turn as well as the next two.

## Storm and the shield RECHARGE

Every creature's shield resets to its effective maximum at the start of its controller's turn
(`TCGCardInstance.reset_shields`). That reset is what made storm's grinding pointless against a
braced defender: the tick chewed the buffer down and the next upkeep handed all of it back, so a
storm deck could never get ahead.

`reset_shields()` now assigns `projected_shield()`, which is:

```
max(current_shield, max(effective_shield + overshield - STORM stacks, 0))
```

so **one storm pip blocks one point of recharge**. Three pips on a 4-shield body bring it back to 1,
not 4. Two clamps matter: it is floored at 0 (heavy storm stops the refill, it never drives the
buffer negative), and it never drops below the shield already held — only damage takes shield away,
so a defender storm has not actually hit keeps what it has.

The board's SHIELD bar marks the cells that recharge with a dash each, reading the very same
expression rather than a second guess at it (see `docs/ICONS_AND_MINIONS.md` → "SIMPLE board cards").

**This is a real buff to storm**, and the largest single change to the element since the coin flip
came out of its tick. Re-run `tools/tcg_sim/` before trusting any pre-existing sweep numbers against
Mages Guild or Bards College storm decks — see `docs/0.5_BALANCE_AUDIT.md`.

## Proc Cadence (once per round, not once per game-turn)

A round is two game-turns (one per player). Pips proc and decay once per **round**, at the
start of each creature's controller's turn — NOT every END phase. In `_execute_end_phase` the
tick/poison/decay loops run only for the side whose turn is about to begin (`not is_player_turn`,
before the turn flips), so a creature's stacks proc right before its own turn and never twice in
the same round. The `-1/turn` decay column therefore means "-1 per round" in practice.

## Proc Resolution Order (END Phase — upkeep side only)

1. Fire procs (1 damage while any fire stack remains; a FIRE RESIST halves)
2. Poison procs (1 true damage while stacked; UNDEAD immune & stacks cleared, ROTBORN heals +1)
3. Sanguine procs (1 max HP drained while stacked)
4. Storm procs (1 damage while stacked; 50% true damage / 50% normal damage absorbed by shields)
5. Hex, Shred, and Frost: passive, no proc — they reduce effective attack / shield / speed in the
   `get_effective_*` getters. (Frost additionally flags a creature frozen on the turn its speed hits
   0 — and that flag, not the sub-turn count, is what stops it acting. See the note above.)
6. All stacks decay by 1
7. Remove dead creatures
8. ACROBAT/AUTO_BRACE: auto-switch to defense stance
9. Temp buffs decrement, expired buffs removed
