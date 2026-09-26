# Icons & Minions TCG — Architecture Reference

## Turn Structure

3-phase turns: DRAW → PLAY → END

- DRAW: Draw the match rule's base amount (standard: 1 card, respecting the 7-card hand max), plus any queued effect draws. Restore the stance-aware share of each creature's HP/SHD (standard: no base HP regen; SHD 0% in ATTACK and 50% in DEFENSE, rounded up). Advance creature states (SLEEPING→AWAKENING→ACTIVE). Trigger per-turn heals (REGENERATE, MAX_HEAL). Increment turns_on_board. `TCGMatchRules` owns these match-scoped values; Quickplay and the LAN host can edit them before play.
- PLAY: **everything happens here, in any order.** Spawn creatures, attack, equip gear, cast specials — repeatedly, until you end the turn. Multi-attack creatures (speed > 1) attack multiple times; ACROBAT creatures auto-flip to defense after attacking. Hand auto-opens. **No per-turn caps on gear or specials** — spawn points are the only limit.
  - Creatures are made combat-ready at the top of the phase, and a creature spawned mid-phase is prepared on arrival — which is what lets a **HASTE** body attack the turn it lands.
  - Running out of attackers does **not** end the turn; only ending it does. `TurnPhase.COMBAT` still exists in the enum for save/protocol compatibility but is never entered.
  - **The turn only auto-ends when NOTHING legal is left** — no combat action, and no affordable card in hand with a legal destination (an open class row, compatible gear slot, or valid special target). `TurnActionAvailability` is the shared query used after phase start and every action by Quickplay/Campaign/the LAN host, and after every rebuilt LAN guest snapshot. End Turn confirmations use the same legal-destination rules (the guest omits face swings its relayed END will spend). Anything left over drops back to `PLAY_IDLE`; otherwise the controller enters END immediately, so end-phase triggers cannot be stranded behind an actionless turn.
- END: Element stacks proc (fire damage, poison true damage, storm → 1 damage split 50/50 true/shield, sanguine → max HP drain; frost/hex/shred are passive stat debuffs read live, with frost = −1 speed/stack plus a 50% one-pip / guaranteed 2+-pip freeze) and decay by 1 — but only for the side whose turn is about to begin, so pips resolve once per ROUND (every other game-turn), at the start of the owner's turn. Temp buffs decrement for both sides every game-turn.

## Spawn Timing

Each side gains 3 spawn points at the start of its turn (`Constants.SPAWN_POINTS_PER_TURN`). Unspent
points are banked indefinitely and the next turn's income and bonuses are added to that bank.
**Every card class spends from that one pool** — bodies and support alike:

| | Common | Odd | Rare / Exotic |
|---|---|---|---|
| **Icon** | 3 | 3 | 3 |
| **Minion** | 1 | 2 | 2 |
| **Gear** | 0 | 1 | 1 |
| **Special** | 1 | 1 | 1 |

The two DEF-stance Recruit abilities are narrow turn-start price auras. **Empress Rachel's Recruit
Imperial** reduces Imperial Legion Minion prices by 1 SP; **Bonehunter Squatch's Recruit Skeleton**
does the same only for Skeleton Minions. Icons, Gear, Specials and other Minions keep their printed
price. **Conscription** grants +1 SP into the current pool and +1 at each of the next two owner
refreshes. Multiple casts stack; unspent points remain in the bank.

Turn-start price auras are registry-scoped. At the start of its side's turn the match snapshots every
live carrier's active stance, sums matching reductions, and holds that price for the turn. Recycler
Julia carries `-1 SP cost for GEAR` in DEFENSE: Gear therefore costs
zero during a turn she began braced, costs normally if she began in ATTACK, and multiple Julias
stack. All live affordability checks, AI planning, LAN views, hand prices, and deductions read the
same match-aware price. The registry's `card_class` plus optional `faction` / `subclass` fields keep
Recruit's Minion discounts narrow without card-id branches in the price path.

**SP_DRAIN** (`Constants.DESPAWN_SP_PENALTY`) is SP_GAIN's mirror image, pointed at the *other* side:
while an enemy carrier holds it live, your DRAW phase refreshes **one fewer** spawn point. Counted per
live carrier (two carriers cost two points) and floored at zero. Carried as **Mushroom Spirit
Taylor**'s attack ability *Spore Blight* (Shadow Legion), which is what makes it a stance decision
rather than a passive drain: she only taxes you while she is holding **ATTACK** stance, so an opponent
who ends their turn braced in DEFENSE hands the point back. Applied in
`TCGMatchManager._despawn_penalty_against()` at step 6 of the DRAW phase and announced on the
`despawn_applied` signal, which the combat log prints *before* the "Spawn points: N" line so the
smaller number is already explained by the time it appears.

**Resurrection costs spawn points too.** A RAISE_DEAD creature can now raise *any* creature, not
just Minions: a Minion costs exactly what it costs to spawn, an Icon costs
its **spawn cost minus one** (Common free, Odd 1, Icon 2 — `TCGDeckMetrics.resurrect_cost`). The resolver is handed the remaining budget and only considers
bodies the side can pay for, so raising can never overdraw. Resurrection *specials* are unchanged —
they already pay their own card cost and are not charged twice.

Icons are flat-priced: an Icon is a whole turn's worth regardless of rarity. Support cards are cheap
but no longer free, so stacking premium gear or casting a big Special competes with landing a body
instead of riding along beside one. Rare and Exotic always share a rung — Exotic is a rarity of
*acquisition*, not of tempo.

**Support is flat at one point, with one exception.** Every Gear and every Special costs 1, except
**Common Gear — the potion tier — which is free**, so topping a creature up never competes with
landing a body. Specials used to ride a cheaper ladder than gear on the grounds that they also paid
a one-per-turn cap; that cap no longer exists, so the discount was paying for nothing and a
Common/Odd Special was a free tempo swing on the class whose entire gameplan is the effect.

Note the exception is a **rarity** rule, not a subclass one. The parenthetical "(potions)" is how the
tier reads in practice, not what the code tests: the two Common *weapons* ride the same free rung,
and the five potions printed at Odd/Rare/Exotic pay a point like any other gear of their rarity.
Rarity is the ladder every other class is priced on, so gear uses it rather than introducing a
second, subclass-shaped pricing axis. If potions should be free at *every* rarity, that is a change
to `TCGDeckMetrics.gear_spawn_cost()` (which would then need the CardDefinition, not just a rarity).

The pool was 3 points when support first became payable; that combination cost the tier roughly a
third of its per-turn capacity and blew the guild band open, which is what drove the 4-point pool.
See `docs/S25_EXOTIC_BALANCE_AUDIT.md` §22–23.

The one implementation is `TCGDeckMetrics.spawn_cost()`; `TCGCardInstance.get_spawn_cost()`
delegates to it, so the live engine, the deck builder's tempo metrics and the headless balance audit
can never disagree about what a card costs.

**Summoning sickness is one turn for every creature class** (`Constants.SUMMON_SICKNESS`): a spawned
creature enters `SLEEPING` and wakes to `AWAKE` in the next DRAW phase, so it attacks on the turn
after it lands. **HASTE** skips the sickness entirely — the creature enters `AWAKE` and can attack
the turn it is spawned.

Icons previously served *two* turns of sickness (`PORTAL` → `SLEEPING` → `AWAKE`). Combined with the
3-point cost — a whole turn's spawn budget — an Icon took three turns to threaten anything, which
made Icons unplayable once an opponent had any board momentum. Icons now come online on the same
schedule as Minions; the 3-point cost is the only thing that still makes them slower to deploy.

What Icons keep over Minions: they are **untargetable while asleep** (`is_untargetable()` returns
true for any non-`AWAKE` Icon), so an Icon can't be sniped on the turn it lands.

The `PORTAL` state (face-down card back, untargetable, skipped by upkeep healing and by AI gear
targeting) is no longer reached by a normal spawn. It stays in `CreatureState` and is still
produced by anything configuring 2+ turns of sickness, and by the sandbox/debug tools.

## Stance Damage Budget

Creature damage is deliberately concentrated in ATTACK stance. For every shipped Icon and Minion
with more than 1 base DMG, one point of base DMG is moved into its ATTACK ability's
`damage_modifier`. This preserves its effective ATTACK-stance damage while making its DEFENSE-stance
attack one point weaker. The migration never lowers a positive base below 1. Creatures already at
base 0 or 1 are left
unchanged, as are creatures whose ATTACK identity replaces a DMG modifier with a non-zero
`speed_modifier`; changing either group would not preserve its existing ATTACK output. A creature
with no authored ATTACK ability receives a minimal `Attack` ability carrying the +1 modifier.

## Turns vs Rounds (special card durations)

A round = two game-turns (one per player). Temp stat/dodge buffs tick once per game-turn (both sides, in END phase), so card-facing durations are DOUBLED inside `apply_buff`/`apply_dodge_buff`: a special that reads "for 1 turn" stores 2 game-turns and persists through the caster's turn and the opponent's following turn. Card text and result strings stay in card-facing turns ("1 turn"); the engine doubles the stored count. Stuns (`lost_turn_count`) are NOT doubled — they decrement once per round (only on the owner's turn END) and already mean "skip N of your turns".

Timed whole-side Special buffs are board auras, not snapshots of the bodies present at cast time.
`TCGBoardState.board_auras` owns their doubled countdown and `place_creature()` applies every live,
eligible aura to a new summon, resurrection, or transferred creature with exactly the time remaining.
Leaving the side removes those contributions; expiry reverses them for every current recipient.
Conditional team buffs retain their filters (Magic Surge covers SPELL attackers; Eclipse covers
Shadow Legion/Undead), and Noxmist's enemy-side record gives late arrivals only its future poison
upkeep pulses. The identity popup lists each affected side's active board auras at the bottom.

**Potions are also NOT doubled.** `consumable_turns_remaining` is counted in rounds and ticked on the same once-per-round upkeep pass as element-stack decay — see "Potions (consumable slot)" below.

## Potions (consumable slot)

A potion is a GEAR card whose `subclass` is `"Potion"`. It occupies `equipped_consumable`, the fifth
gear slot, and — unlike the four permanent slots — **expires**.

- **Duration**: `Constants.POTION_DURATION_TURNS` (2) rounds, stamped onto
  `TCGCardInstance.consumable_turns_remaining` by `equip_gear()`.
- **Tick**: step 3b of `_execute_end_phase`, over `upkeep_creatures` (the side whose turn is about to
  begin) — the same once-per-round pass as element decay, NOT the every-game-turn `tick_buffs` pass.
  A potion equipped on the holder's turn N is therefore still active on turn N+1 and is discarded
  just before turn N+2: two of the holder's own turns.
- **Expiry**: `tick_consumable()` → `expire_consumable()` reverses the potion's stat bonuses via
  `_reverse_gear_stat_bonuses` and clears the slot; the match manager graveyards the card and emits
  `consumable_expired`, which the combat log renders as "<creature>'s <potion> wears off".
- **Not reversed on expiry**: poison pips and healing already delivered. Those are effects on the
  holder, not reversible stat bonuses.
- **Displacement**: equipping a potion over a still-live one from an earlier turn expires the first
  (stats reversed) and graveyards it. Guarded by `can_equip_gear()` so a refused equip never
  destroys the potion already in the slot.
- **UI**: the preview's POTION row shows a centered `TurnCounterBadge` with the rounds remaining.

### Static stat block vs. per-turn ability effect

A potion has two halves, and they behave differently:

- The **CardDefinition Stats section** (`attack` / `defense` / `speed` / `hp`) is a **static** buff:
  applied once by `_apply_gear_stat_bonuses()` and reversed by its exact mirror
  `_reverse_gear_stat_bonuses()` on expiry.
- The **gear ability** is the **recurring** half. `PotionEffect.per_turn_effect()` reads it and is the
  single source of truth; `TCGCardInstance.apply_consumable_upkeep()` applies it and every preview
  describes it from the same function.

  | Marker on the gear ability | Per-turn effect |
  |---|---|
  | `element = POISON` + `damage_modifier = N` | N poison pips |
  | `element = HEAL` + `damage_modifier = N` | heal N, through `HealResolver` |
  | `keyword = MAX_HEAL` + `damage_modifier = N` | max-heal N (Chef Mastery doubles) |

**These markers are reinterpreted ONLY for potions** (`TCGCardInstance.is_consumable_gear()`), and
that scoping is load-bearing, not stylistic: permanent gear already uses the same values for other
things — `mg_heal_staff` (Weapon, HEAL) drives the weapon element override in
`get_element_for_stance()`, `tf_jagged_armor` / `rs_mycorrhizal_armor` carry POISON, and
`mg_mishas_amulet` / `nc_branded_apron` use REGENERATE. Permanent gear keeps its original one-shot
ability effects untouched.

**Permanent gear's own per-turn payload — REGENERATE.** Three pieces of permanent gear heal their
wearer every turn (`mg_mishas_amulet` 3, `s26_sh_efficiency_engine` 2, `nc_branded_apron` 1) and that
amount rides the ability **keyword**, never the element — which is what keeps it clear of the
potion-scoped markers above. `TCGUpkeepResolver` owns it end to end:

| Function | Used by |
|---|---|
| `regenerate_amount(ability)` | the amount rule — `damage_modifier` floored at 1 |
| `find_gear_regenerate_ability(gear_def)` | which of a gear's three ability slots counts |
| `gear_regen_per_turn(gear_def)` | every preview's `+N HP/turn` figure |

This matters because a gear preview's `+N HP` is read from `CardDefinition.hp` + the ability's
`health_modifier`, and a regenerating amulet sets **neither** — so before `gear_regen_per_turn()`
existed, Misha's Amulet (all stats zero) rendered a completely blank gear row while healing 3/turn in
combat. `GearSlotDisplay`, `CardDetailCreaturePanel._style_gear_cell` and the equip hover preview
(`BattleHoverPreview`, as a per-turn `+N/turn` token — permanent gear never expires, so there is no
finite total to promise) all read it.

**Proc count**: the per-turn effect fires at equip **and on every tick that does not expire the
potion** — exactly `POTION_DURATION_TURNS` times. The expiring tick deliberately does not proc. This
keeps the count locked to the countdown badge and generalizes if the duration ever changes.

**Ordering**: step 3b runs *after* stack decay (step 3), so a poison pip applied there survives to be
ticked the following round instead of being decayed away in the same pass.

### All potion healing obeys the Living-type matrix

Both healing paths route through `HealResolver.resolve_heal()` with `get_effective_living_type()`, so
a heal potion damages an Undead holder and does nothing to a Mech (Invariant #1). Potions used to be
the last healing path in the TCG that bypassed the matrix entirely.

`MAX_HEAL` is the subtle one, because it has a branch a plain heal does not.
`TCGCardInstance.resolve_max_heal(potency)` is the single implementation. The creature carrier,
Deer Herd's Multiply, banks its authored `keyword_value` at the end of a turn in which it made no
combat action (`TCGUpkeepResolver.bank_multiply_turns`). The next upkeep consumes that amount as HP:
missing HP is restored first, or max HP is grown while full. Any attack forfeits the entire amount even when
the Herd has speed remaining, and there is no unconditional baseline payout. Equipped MAX_HEAL
effects retain their ordinary per-turn heal behavior:

| Holder | Result |
|---|---|
| Living | heals up to `potency`, or raises max HP by it when already at full |
| Undead | the heal burns — that much TRUE damage. The max-HP branch is a reward for a heal that *landed* and has no negative mirror, so it never applies |
| Mech | nothing at all |

The **MAX_HEAL upkeep keyword** heals to full (`potency = missing HP`, floored at its authored
`keyword_value` so a creature already at full has that much to grow its cap with). `DOUBLE_HEALING` does not double that
upkeep payout. Hearty Mead no longer carries MAX_HEAL: it is a normal 1 HP potion whose surplus is
paid as eroding overheal rather than increasing the printed maximum.

This is a no-op for every card shipping today: all MAX_HEAL carriers are LIVING, whose matrix
multiplier is 1.0. It only bites when a MAX_HEAL creature is converted by Necromancy,
or when a future undead card carries it.

**Still raw, and deliberately out of scope**: `OVERHEAL_PER_TURN` in
`TCGUpkeepResolver` mutates HP directly, and `REGENERATE` gates on `can_heal()` (so it skips undead
rather than burning them). `REGENERATE` / `REGENERATE_ADJACENT` / `MENDING` do use `HealResolver`, but pass the raw
`definition.living_type`, so a Necromancy override is ignored there — only the MAX_HEAL and potion
paths use `get_effective_living_type()`.

> ⚠️ **Authoring trap**: `CardDefinition`'s `hp` / `attack` / `defense` / `speed` all default to **1**,
> and Godot omits default-valued fields from `.tres`. An *absent* stat line therefore means **+1**, not
> 0. Stamina Potion and Murkwater Wine ran entirely on this for a long time. Always write all four
> stat fields explicitly on a new potion.

Current S25 potions:

| Card | Static | Per turn (×2) |
|---|---|---|
| Health Potion | — | heal 2 HP (4 total) |
| Magic Potion | — | — (its +3 is a continuous read in `get_effective_attack`, SPELL-gated) |
| Stamina Potion | +1 SPD | — |
| Murkwater Wine | +1 ATK, +1 DEF | — |
| Hearty Mead | +1 DEF | heal 1 HP, surplus overheals (2 total) |
| Health Poison | — | 1 poison pip (2 total) |

Health Poison is the only gear that may target an **enemy** creature; `PotionEffect.is_offensive_poison()`
is the single predicate every targeting path uses. It now persists on the victim for its full duration
like any other potion (it used to apply both pips and self-graveyard in the same frame), so it occupies
the victim's potion slot with a visible countdown.

### Gear slots and replacement

Spawn points are the only per-turn gear budget. Each creature has one weapon, shield, armor, amulet,
and potion slot. An equip target with an empty matching slot is highlighted green; an occupied match
is yellow and opens a confirmation showing the card that will be discarded. Confirming reverses the
old card's static bonuses, sends it to its owner's graveyard, then equips the replacement through the
shared `_do_equip` transaction. Local play, AI execution, and relayed multiplayer all use that same
authoritative path. `TCGCardInstance.get_gear_in_slot_for()` is the shared slot lookup, while
`is_consumable_gear()` owns the stringly-typed potion test.

### LAN serialization

`to_net_view()` sends all five slots in its `gear` list plus `potion_turns` (the countdown, which a
card id alone can't carry); `from_net_view()` re-slots by subclass — including the `"potion"` arm —
and restores `consumable_turns_remaining`, so a viewer sees the equipped potion and the same badge
the host does. Display only: a viewer never runs the end phase, so the counter is never ticked
locally — each snapshot restamps it. Missing keys default, so this needed no `SNAPSHOT_VERSION` bump.

## Board Layout

- Front row: 9 slots per player (minions)
- Back row: 4 creature slots + identity + deck + graveyard = 11 positions per player
- Card aspect ratio: 5:7 portrait (attack), 7:5 landscape (defense)
- Square slot bounding box. Card frame sits inside.

### Board sizing invariant (DO NOT REGRESS)

Every board square — both the arc-wrapped creature slots (front **and** back) and the un-wrapped
identity/deck/graveyard squares — MUST carry a `custom_minimum_size.y` floor, applied in the single
`GameBoardController._apply_slot_square_heights()` pass on first layout and on every `resized`, with a
permanent `CardSlot.MIN_SLOT_PX` floor baked in at construction (`CardSlot._build_ui` and
`GameBoardController._wrap_slot_in_arc`).

Why: creature slots are wrapped in an `AspectRatioContainer` (`STRETCH_WIDTH_CONTROLS_HEIGHT`,
`SIZE_SHRINK_CENTER`) which does **not** report a width-driven *minimum height*. Without an explicit
height pin the wrapper takes only its content's minimum height — ~0 px for an empty slot, tiny for an
occupied one — so the board collapses to flat lines on exported builds (observed repeatedly on **Linux
x86_64**: empty slots become un-droppable, field cards render tiny/squished with cropped art). Only the
height is pinned; width stays driven by `SIZE_EXPAND_FILL`, so the pin can never overflow the row.

Pinning creature-slot height is safe **because the card frame is layout-driven** via `CardSlot._frame_arc`
and no longer reads `custom_minimum_size.y` — this is why the befc199 removal of the creature-slot height
pin (see `docs/CARD_POSITIONING_REFRESH_AUDIT.md`) must **not** be re-applied. A dev-build self-check
(`GameBoardController._check_slot_collapse()`) warns if a slot ever resolves below the floor, so a
re-introduced regression is caught in QA. Display-side: `project.godot` pins `window/stretch/scale=1.0`
and `ResponsiveUI` scales fonts off the **logical** viewport height (not the physical window size), so
Linux fractional DPI can't desync font size from layout.

### Card-centering invariant: the card never sizes its square (DO NOT REGRESS)

A square's geometry is decided by the **board** (row width → wrapper `AspectRatioContainer` → slot).
What the card *shows* must never feed back into it. Godot Containers do exactly that by default: they
propagate children's minimum sizes upward **and** clamp children back up to them
(`Container.fit_child_in_rect`, `AspectRatioContainer`'s `child_size.max(child_minsize)`). So a card
whose stats row or stance cells were naturally wider than its square used to push that minimum out
through the frame, the slot and its wrapper into the board's `HBoxContainer` row — and once the row's
summed minimum exceeded the board width, the HBox laid every cell out at its minimum and the whole row
**spilled to the right**, cards straddling their neighbours. It only snapped back on the next board
`resized` (e.g. the hand panel auto-closing at the start of the player's turn) — the "cards shift right
mid-combat, reset on my turn" bug.

`CardSlot._build_ui()` severs that chain with three **plain `Control`s** (a Control is not a Container:
it reports no minimum size for its children and does not resize them — they ride its rect via anchors):

```
CardSlot (PanelContainer, clip_contents)
 └ _content_host : Control            ← slot / row / board can never see the card's minimum size
    └ _frame_arc : AspectRatioContainer   (ratio = stance, STRETCH_FIT)
       └ _frame_host : Control        ← the arc's min-size clamp has nothing to clamp to, so
          └ _card_frame : PanelContainer   the frame is EXACTLY the ratio-fit centered rect
             └ _card_body : Control   ← the FRAME's own min-size clamp likewise has nothing to
                └ portrait layout + overlays    clamp to (see below)
```

Rules: never re-parent `_frame_arc` directly to the slot, `_card_frame` directly to the arc, or the
portrait layout / overlays directly to `_card_frame`; and never give `_content_host` / `_frame_host` /
`_card_body` a `custom_minimum_size`. Any of those re-arms the bug.

**Why `_card_body` is load-bearing (the ATTACK-stance regression).** Severing the chain above the frame
is not enough, because `Control::_size_changed()` clamps *any* control's anchored rect up to its own
combined minimum size — and a `PanelContainer`'s minimum size is its children's. So `_card_frame` was
still widened past `_frame_host` by the very content it was supposed to bound, growing rightward
(default `GROW_DIRECTION_END`) out of its square. It only showed in **ATTACK** stance, because a
portrait frame gets ~0.71× the square's width where the landscape DEFENSE frame gets the full width and
stayed wider than its content — the "fixed in defense, still broken in attack" report. Hosting the card
visuals under `_card_body` drops the frame's minimum size to zero, so the frame is the ratio-fit rect in
both stances.

Content that would not fit is handled by **scaling**, not by growing the square: `CardSlot` watches
`_frame_host.resized` and derives `_content_scale` from **`_frame_host`'s** width against
`REF_FRAME_WIDTH` (150 px), clamped to `[MIN_CONTENT_SCALE, 1.0]` — content is scaled **down** on small
boards and never up, so at the authored size nothing changes. Measure off `_frame_host`, never off
`_card_frame`: `_frame_host` is the arc's ratio-fit rect by construction, whereas measuring the frame
was self-defeating — a frame clamped wide by its own content reported "plenty of room", so the content
never shrank and the scale settled at the wrong value. Every hard-coded font size, outline, icon side,
separation and pill margin goes through `CardSlot._scaled()`; add new ones the same way.
`_card_frame.clip_contents` is the backstop for anything still oversized. The scale re-applies with
hysteresis (`CONTENT_SCALE_EPSILON`) so dragging the window doesn't rebuild the stance cells every frame.

**Clearing a rebuilt container: `remove_child()` THEN `queue_free()`.** `CardSlot._style_cell`,
`CardSlot._update_pips` and `HandCard._style_cell` all empty a container and immediately repopulate it.
`queue_free()` alone is not enough — a queued node stays *parented* until the end of the frame, so it
keeps its slot in the container's layout while the replacement is already in. That is invisible when a
slot repaints once per frame and very visible when it doesn't. **One attack repaints every slot many
times in a single frame**: all 22 `BattleResultsPresenter` handlers (`on_attack_resolved`,
`on_element_applied`, `on_creature_stunned`, `on_creature_killed`, `on_shield_reset`, …) end in
`_refresh_all()` → `refresh_full_board()`, and engine signals are synchronous. `_last_display_sig`
can't collapse those passes either, because `refresh_full_board()` re-derives aura shields before
repainting, so `hp`/`shield`/`stacks` really have moved between them. Each pass parented another
expand-fill row in the same `HBoxContainer`; the cell width was split N ways and overflowed at the
rows' minimum sizes, pushing the live row — always the last child — outside the cell, where
`_card_frame.clip_contents` erased it. The symptom was the attack-type icon and modifier pills blinking
out mid-combat and returning a frame later. Always unparent first in these rebuild loops.
`CardSlot.update_display` also called `_update_stance_cells` a second time straight after
`_update_bottom_row` (which already calls it), doubling every rebuild; that duplicate is gone.

**The repaint storm behind it: `_refresh_all()` is coalesced to one per frame.** Because all 22
presenter handlers funnel into it, `CardBattleController._refresh_all()` sets a flag and defers the
real work (`_run_queued_refresh_all`) instead of repainting inline, so one attack repaints the board
once rather than ~22 times. Godot flushes the deferred queue before drawing, so the repaint still
lands in the same frame — nothing stale is ever presented. Coalescing is safe against the
repaint-then-highlight ordering hazard: highlights are written to the **slot's** stylebox and only
ever land on **occupied** slots (`highlight_valid_targets` resolves each from a live creature), while
the only thing that resets that stylebox is `clear_display()`, which runs on **empty** slots.
Callers that need a synchronous repaint mid-sequence (the click handlers) still call
`GameBoardController.refresh_full_board()` directly.

The expensive half of a refresh is now named: `GameBoardController.reconcile_aura_shields()`. It
re-derives aura bonuses / board awareness and writes `current_shield`, i.e. it **mutates game state
from what is otherwise a repaint path** — which is also why two repaints in one frame can yield
different `CardSlot` display signatures. It is idempotent, so extra calls are wasteful rather than
wrong, and splitting it out gives a future pure-repaint caller something to skip.

## Card Instance Display (Board)

Top: Stats bar (HP green, DMG red, SHD blue, SPD purple) — white outline, size 16. Stat-colored circles (●) replace default values (0 for HP/DMG/SHD, 1 for SPD).
Middle: Square card art (TextureRect, KEEP_ASPECT_COVERED, stretch_ratio=6).
Bottom: Stance modifier cells (element-colored backgrounds, stat-colored small squares with white text/black outline for modifier values) OR gear type label (WEAPON/SHIELD/ARMOR/AMULET/POTION) OR "SPECIAL" for special cards.

Rarity-colored type row on hand cards: bronze=Common, silver(#999999)=Odd, gold(#CCAC00)=Rare, purple(#7C26CC)=Exotic. All darkened 20% toward black. Spawn cost number anchored bottom-right.

## Card Preview Panel

Floating hover panel (`CardPreviewController`), appearing 300ms after hover. `mouse_filter = IGNORE`
on every node — the preview never blocks board interaction.

**Three columns.** The card sits between two flanking panels — Active Effects 240px, gear 200px —
with the same guild styling (background: guild color darkened 50% at 85% opacity; border: 3px guild accent) and an
8px gutter (`SPLIT_SEPARATION`). Either flank is hidden when it has nothing to show, and the panel's
total width recomputes from which are visible. The card column itself is sized to
`min(viewport.y * 0.825, 750)` tall at a fixed 5:7 MTG portrait ratio.

- **Left — ACTIVE EFFECTS** (`AuraSlotDisplay` rows fed by `ActiveEffectCollector.collect()`).
  **The panel — not the card text — is the authority on what is true of this creature right now.**
  Everything modifying it that is *not* gear and *not* an element stack, in two halves:

  | Half | Categories | What it covers |
  |---|---|---|
  | **Always-on** | `TYPE` `ABILITY` `DEFENSE` `STAT` | What the creature IS and what it is PRINTED with |
  | **Situational** | `STATUS` `PIPS` `AURA` `BUFF` `BONUS` | What the board and the last few turns have done to it |

  Within the situational half the harmful, time-critical rows are emitted first. The column
  truncates at `MAX_AURA_ROWS`, so emission order decides what survives on a crowded creature, and a
  poison tick the player has to plan around must never be the row that falls off in favour of a +1
  DMG aura.

  - **TYPE** — the intrinsic Living-type rules, which are applied by the engine to *every* creature
    of that type and printed on *no* card: UNDEAD is immune to
    POISON damage and pips, and is DAMAGED by healing; MECH ignores healing entirely (only REPAIR
    restores it) and is immune to status. Read off `get_effective_living_type()`, so a creature
    raised Undead by Necromancy reports the undead rules rather than its printed ones. ROTBORN
    and HEAL_IMMUNE amend the line they change. Living is the baseline and prints nothing.
  - **ABILITY** — the ability the creature's CURRENT stance has live, plus its passive, each tagged
    with why it is live (`(DEFENSE stance)` / `(passive)`). The *other* combat slot is deliberately
    absent: it is inert until the creature flips, and showing both would put two contradictory rows
    on a panel whose job is to state this moment.
  - **DEFENSE** — every damage reduction in force, stated with the coverage the ENGINE applies
    rather than the coverage the card text implies. Elemental `RESIST` rows are exact (for example,
    *"50% less MAGIC damage"*); dedicated type-resist rows explicitly say melee, ranged, or spell.
  - **STAT** — live values that appear on no face of the card: the accumulated dodge chance from
    `get_dodge_chance()` (printed DODGE + gear + buffs, flagged when it hits the 80% cap), attacks
    left once the creature has committed, and untargetability *with the reason* (summoning /
    UNTARGETABLE / UNTARGETABLE_UNTIL_LAST).
  - **PIPS** — what each element stack on the creature is actually DOING, in words. The gear side's
    ELEMENTAL PIPS row shows the coloured dots and the count; it cannot say that two fire pips are
    two damage a turn while two sanguine pips are still only one max HP a turn, or that a ROTBORN
    creature is being *healed* by the poison on it. Every number is recomputed with the same
    expression the END-phase tick uses (`EffectElements.resolve_element_ticks` /
    `resolve_poison_tick` and the `get_effective_*` getters), including the modifiers that change it
    — a FIRE RESIST halves burn (floored, so a small stack really does nothing), ROTBORN turns the
    poison tick into healing, SHIELD_BREAK doubles what SHRED takes. Stacks decay by exactly one per
    round, so the stack count IS the rounds remaining and is what the duration bullet shows.

    | Element | Reads as | Effect |
    |---|---|---|
    | FIRE | Burned | `-N DMG/turn` |
    | STORM | Shocked | `-N DMG/turn`, spent against shields first |
    | POISON | Poisoned | `-N HP/turn`, ignores shields |
    | FROST | Chilled | `-N SPD`; 50% freeze at 1 pip, guaranteed freeze at 2+ pips |
    | SANGUINE | Bled | `-1 max HP/turn` — deliberately unscaled; the stack is the countdown |
    | HEX | Hexed | `-N DMG` |
    | SHRED | Shredded | `-N SHD` |

  - **AURA / BUFF / BONUS / STATUS** — aura bonuses and aura-granted keywords (from
    `AuraCalculator`), temporary BUFFs from SPECIAL cards (named by the card that applied them — see
    `apply_buff`'s `source_name`), dodge and damage-resist buffs, permanent kill-trigger BONUSes
    (BLOODLUST / OVERSHIELD_ON_DEATH), and STATUS (stunned / frozen).

  Each row is a **bulleted list item**:

  ```
  [3]  (Self)  Bloodlust                   BONUS
       +2 DMG
  ```

  The duration is the row's list **marker** — a square `TurnCounterBadge.build_bullet()` pinned to
  the row's left, carrying the number alone (an effect with no time limit shows `∞` rather than
  hiding, since "this one is permanent" is information). Buff counters are stored doubled internally
  and converted back to card-facing turns for display. The **relation leads** as a compact
  fixed-width tag, so the **full effect / card name** beside it lines up into a readable column
  instead of starting at a different x on every row; the classification is a small tinted tag at the
  right. Names **wrap** rather than ellipsize (a trimmed card title hides the word that identifies
  it), and the detail line is not indented under the header — it starts at the row's left edge and
  uses the panel's full width. Capped at 14 rows (`MAX_AURA_ROWS`) with a "+N more" line — the
  column cannot scroll. Needs a live `board_state` to derive auras; every other category works
  without one, so the panel is useful in the deck builder and card browser too.

  Two de-duplication rules keep the list honest rather than repetitive: an ability carrying a
  mitigation keyword (`MITIGATION_KEYWORDS`) has its printed text suppressed in its ABILITY row
  because the DEFENSE row supersedes it, and a description that only restates a stat token the row
  already shows ("Bone Shield: +2 SHD") is dropped. A HEAL-element ability's `damage_modifier` is
  labelled `+N HEAL` in green, never `+N DMG` — it is what the swing heals for.

### Effect source attribution

Every Active Effects row names what granted it: the full effect or card name as the headline, then
the relation as a dimmed qualifier right after it — a wolf that grew on kills reads
**Bloodlust** `(Self)`, a shielded ally reads **Shield Wall** `(Special)`. The name leads because it
is the part a player recognises; the relation only means anything once you know what it is
qualifying. (The generic classification — "Kill bonus" — used to take the headline, which had it
backwards, and the relation used to lead, which read as a label with no subject.)

The two share an `HFlowContainer` rather than sitting in the row's `HBoxContainer` directly. That is
what keeps them adjacent without a long title crowding out the right-aligned category tag: each is
laid out at its own width, and the relation simply drops to a second line when a title like
"Enchanted Earth Corset" has used the row up. A wrapping `Label` cannot do this job in an `HBox` —
it either claims the whole row (pushing the relation to the far right, nowhere near the name it
qualifies) or collapses to its longest word.

### Card text colouring — `CardTextMarkup`

`shared/ui/card_text_markup.gd` is the one place plain card text becomes coloured BBCode, and it
runs at **paint time**, not authoring time.

The problem it solves: a card's rules text is a plain string — `CardAbility.description` on a
`.tres`, or the `"description"` field of a JSON ability in a mod. Nothing in that pipeline knows
what colour a stat token should be. So the detail panel used to paint a blue `+1 SHD` for a stance
ability (derived from `shield_modifier` through `StatDisplay.bbcode`) while the very same `+1 SHD`
printed in a *passive's* description rendered plain white — the Recruit shows both, one above the
other. Asking authors to embed BBCode would fix the shipped cards and leave every mod behind.

Two token families are recognised, case-insensitively and on word boundaries:

| Family | Matches | Treatment |
|---|---|---|
| Stat modifier | `+1 SHD`, `-2 DMG`, `3 HP`, `+1 max HP` | `Constants.STAT_COLORS` |
| Element | `FIRE`, `Poison`, `Heal`, `Sanguine`, … | `Constants.ELEMENT_COLORS` + a contrasting border |

Elements get the border because the element palette is picked for board readability, not for text on
a dark panel: `POISON` is pure black and `SHRED` near-black — both vanish without one — while
`STORM`'s near-white yellow needs the opposite. The border colour is chosen per element from its own
luminance, so the **hue is never shifted to chase legibility**: the element keeps its identity and
the border does the work.

Word boundaries are what keep it from over-firing: `Heal` matches, `heals` does not; `HEX` matches,
`hexed` does not.

Text that already carries BBCode is respected — anything inside an existing `[color=…]` span passes
through untouched, so a caller that has already coloured part of its string (the many
`StatDisplay.bbcode()` sites in `ActiveEffectCollector`) can hand the whole thing over without
double-wrapping. The one thing that still applies to a pre-coloured span is the `stat_font_px`
enlargement, and only when that colour *is* a stat colour: size is not colour, so "every modifier
renders at double size" has to mean every modifier however it got painted.

Call sites: the three `CardDetailCreaturePanel` cells (ATK/DEF, gear, passive) colour their whole
assembled string in one pass, and `AuraSlotDisplay` colours each Active Effects detail line with
`stat_font_px` set to `STAT_EMPHASIS` (2) × its resolved caption size. Never bake the result into a
resource or a save — it is display markup, regenerated on every paint, so a palette change takes
effect everywhere at once.

### One effect per line, and no "pips" in player-facing text

Two wording rules the Active Effects column follows:

- **An ability row breaks its effects onto separate lines.** The stat tokens stay together on the
  opening line beside the `(stance)` tag — they are a badge row, and they render at double size —
  and every fact after that gets its own line. An Armored Wolf's "Jagged Armor" used to middot-join
  into `(defense) +1 SHD · Poison · 50% to apply 1 poison · Melee attackers poisoned x1`: four
  unrelated facts to parse apart, with the printed rules text buried at the end of the run.
- **"pip" never appears in player-facing text.** A pip is the coloured dot the board draws
  (`ElementPip`, the preview's ELEMENTAL PIPS row) — it is the widget, not the effect, and it reads
  identically for a burn and a shred. `Constants.ELEMENT_PIP_NAMES` maps each stacking element to
  its own noun (`burn` / `shock` / `freeze` / `poison` / `bleed` / `hex` / `shred`), and
  `Constants.element_pip_label(element, count)` / `element_pip_noun(element)` supply the counted and
  bare forms. So a proc line reads "50% to apply 1 burn", and adding an element to the table is the
  only thing needed to make every such sentence follow it.

`EffectSource` (`icons_tcg/scripts/effects/effect_source.gd`) owns the vocabulary: the kind constants
(`SELF` / `ALLY` / `ENEMY` / `SPECIAL` / `GEAR` / `ELEMENT`), the `format_kind()` `"(Kind)"` formatter, the
`keyword_label()` prettifier (`&"PACK_LEADER"` → "Pack Leader"), `relation()` (where an applier sits
relative to the receiver) and `describe_keyword_source()` (which of a creature's own abilities, gear
cards, or friendly auras actually carries a keyword). It is a one-way dependency: `EffectSource`
knows `TCGCardInstance`, never the reverse, so the instance stores only plain display strings.

A keyword the creature owns is named by the KEYWORD, not by the ability's authored name — the cards
carrying BLOODLUST call that ability "Arcane Bolt" / "Soul Trap", which would say nothing about the
kill bonus on screen. Gear-granted keywords name the gear card, and effects applied *by* another
card (specials, stun procs) name that card.

Every recorded modifier now carries a matching `*_source` / `*_source_kind` pair:

| Effect | Where the pair lives | Recorded by |
|--------|---------------------|-------------|
| Stat buffs | each `buffs` entry's `source` / `source_kind` | `apply_buff(..., source_name, source_kind)` |
| Dodge / damage-resist | `dodge_buff_source*`, `damage_resist_buff_source*` | `apply_dodge_buff` / `apply_damage_resist_buff` |
| Kill bonuses | `bonus_attack_source*`, `bonus_shield_source*` | `add_kill_bonus()` from the BLOODLUST / OVERSHIELD_ON_DEATH triggers |
| Stun | `stun_source*` | `apply_stun()` (specials, STUN / STUN_MELEE, LAUNCHER recoil), cleared by `clear_stun()` |
| Freeze | `frozen_source*` | `apply_freeze()` (FROST stacks → `(Frost : Element)`, freeze procs), cleared by `clear_freeze()` |
| Auras | `AuraCalculator.get_aura_entries()` | derived live from the board — ally broadcasts name the ally, self-referential auras (FORMATION, VALOR, PACK LEADER…) name the keyword |

`AuraCalculator.get_aura_entries()` is the structured form of the aura list
(`{label, detail, context, source, source_kind}`); `get_aura_descriptions()` is now a thin wrapper
that re-joins those fields into the legacy `"VALOR: +1 DMG from Rachel"` strings the card face's
inline aura line uses, so the two can never drift. `get_aura_keyword_entries()` does the same for
aura-*granted* keywords, pairing each with the Professor broadcasting it. In the Active Effects
column an ally aura drops its `from <Ally>` clause (the attribution line already names them) while a
self-referential aura keeps it, because there the clause carries the count the bonus came from.

Sources are display-only and are never read by combat logic — an unrecorded source (`""`) simply
renders no attribution line, so direct `is_stunned = true` style assignments (IconsTD, the sandbox
creature editor) keep working.
- **Right — gear column**: ELEMENTAL PIPS row + the five gear slots (`GearSlotDisplay`). Each filled
  slot uses its expanded lower space for the gear card's full-width landscape art beneath the name
  and stat modifiers. Visible when any slot is filled *or* the creature carries element stacks. The
  POTION slot additionally shows a centered `TurnCounterBadge` counting down the rounds until the
  potion expires (see "Potions" below).

Card layout: Stats → sub-labels → Full Art → Card Name row (name centered; a name-line badge docked at the far right, on the same light-grey background as the ATK/DEF attack-type icons — heart glyph for Living, skull glyph for Undead; GEAR shows a subclass glyph instead (Weapon → sword, Amulet → necklace, Shield/Armor → shield, Potion → bottle) and a SPECIAL with the `Scroll` subclass shows a scroll glyph; hidden for Mech and any unmapped subclass; resolved by `Constants.get_card_detail_badge_icon`) → ATK cell (left) + DEF cell (right) with element-colored darkened backgrounds, or a faction-colored background with no element label when the ability authors `ElementType.NONE` → PASSIVE cell (full width, muted guild bg, vibrant guild border) → Flavor text (italic, dimmed, in quotes) → footer row: guild name (left, guild accent) · Type label (centered, rarity-colored) · subclass (right, off-white). Three equal-width columns keep the type centered; each `clip_text`s so a long flank never shoves it off-axis.

## Attack Arrows

Animated traveling arrows. Three phases: Travel (0.25s, projectile head with glow), Hold (1.5s, full arrow), Fade (0.25s, tail dissolves). Thickness by damage (2px-6.5px). Color by element. Parry arrows offset 20px perpendicular with 0.3s delay.

**Silhouette by damage type (colour by element).** A tracer's look is (element colour) × (damage type):
the element always supplies the colour and the damage always supplies the thickness, while the
attacker's `CardAbility.attack_type` picks the shape, so a hit reads as melee/ranged/spell at a glance
without a legend.

| Damage type | Tracer |
|---|---|
| **MELEE** | A **solid bar** — the classic line with its arrow tip removed. Flat caps, no head glow. |
| **RANGED** | A dotted line whose dots are **little arrows** (`>>>>>`) marching toward the target — each dart is the same bordered-triangle pair the old arrowhead used. |
| **SPELL** | A **sine wave that slithers** toward the target like a snake: fixed 46 px wavelength (a longer tracer gets more crests, not stretched ones), phase running with the clock so the crests travel source→target, amplitude tapered to zero at both ends so it still starts on the caster and lands on the target. |

The type rides on the arrow as `attack_type` (a `Constants.AttackType`, or `-1` for "unspecified"),
passed to `add_flash_arrow(..., attack_type)` and carried in the `set_preview_arrows()` /
`set_persistent_arrows()` dictionaries so hover previews and the end-of-combat tracers draw the same
silhouette the committed hit will. `-1` keeps the classic single arrow and is what every **heal,
cleanse, buff and gear-equip** tracer passes — those are deliveries, not damage — along with every
non-TCG caller (IconsTD is unchanged). End-of-combat arrows carry a live `source`, so the overlay
re-reads the damage type every frame alongside the damage and element: a stance flip changes the
silhouette too. `BattleResultsPresenter._tracer_attack_type` / `BattleHoverPreview._special_preview_attack_type`
read a SPECIAL's type off `special_ability` for the same reason the element is read there (a SPECIAL
has no `attack_ability`, so `get_active_attack_type()` would report MELEE and draw every spell as a bar).
Marching darts and the slithering wave share one overlay-level clock, so live tracers animate in sync;
static hover previews (which don't redraw per frame) simply hold a still frame. Cosmetic only.

**A damaging special's `attack_type` is gameplay data** as well as the tracer silhouette and the
attack-type icon on the card. `SpecialResolver` passes both the authored type and element into the
shared damage pipeline, so `RESIST_MELEE`, `RESIST_RANGED`, and `RESIST_SPELL` apply to matching
Special hits. Each affected creature also makes its ordinary DODGE roll before damage, stacks, or
secondary procs land. True-damage Specials still bypass shields and resistance, but not DODGE. As
authored today: every **Mages Guild** special is
SPELL; **Bards College** is SPELL except Ring Toss / Tangled Silks; **Shadow Legion** is SPELL except
Assassinate / Grave Robbing / Steal; **Trashfighters** has six spells (Horn of Fury, Feral Rage,
Nature's Mending, Overgrowth, Regrowth, Noxmist); **Gourmet Guild** has Kitchen Fire (SPELL) and
Spice Bomb (RANGED). Everything else keeps the MELEE default.

**Unified projectile look (palette × shape).** Each flash tracer carries the attacker's authored `CardAbility.projectile_shape` (`ProjectileShape.Kind`: Auto/Ball/Bolt/Cone/Beam/Burst/None) plus its `vfx_scale`, passed to `AttackArrowsOverlay.add_flash_arrow(..., shape, vfx_scale)`. Auto/Bolt is the plain line, which the damage type above then restyles (bar / darts / wave); an explicitly authored Ball/Cone/Beam/Burst/None wins outright and keeps its own silhouette. The overlay draws that silhouette **and** a deterministic `ElementPalette`-driven 2D particle spray (a short comet trail behind the moving head, then an outward impact burst at the target), so every element reads by its own particle flavour rather than a bare coloured line. Particles are flash-tracer only — persistent/preview arrows stay clean. This is the same `shared/vfx/` palette the 3D layers use; the 2D overlay is its `Control._draw` echo. Cosmetic only — never affects damage timing or resolution. IconsTD reuses the identical path (`td_tower.get_projectile_shape()`/`get_vfx_scale()` → `td_engine._emit_hit` → `td_field` → the shared overlay).

Persistent arrows for end-of-combat preview (no animation, no fade).

**Return preview.** A melee attack hovered over an active PARRY or PIP_MELEE defender also draws a
parallel reverse tracer from defender to attacker. PARRY previews the defender's effective physical
counter damage (and prints the proc percentage beside chance-based counters); PIP_MELEE draws a
zero-damage tracer in the returned pip's element and reports the ability's authored `stack_count`.
`preview_attack()` reports these consequences
without rolling, so inspecting a target never advances combat RNG. Ranged and spell attacks show no
melee-only return.

**Tracers carry no inline number.** Arrows never draw the small pill number beside the line — every
damage/heal amount is shown as a large `FloatingCombatText` number *on the target itself*: the
committed-hit floating number, the hover-preview number on each affected creature, and the
end-of-combat direct-attack total on the opponent's identity square (below).

**Signed hover-preview numbers.** During targeting (creature attack, special, or gear equip) every
previewed number is signed so the player reads the action's effect from the sign alone: damage shows
`-N` (in the attack element's colour — including a green `-N` when a HEAL attack damages an undead),
healing shows `+N` green, and a buff shows one or more stat-coloured `+N` tokens (see below). The
end-of-combat direct-attack total is likewise shown as a white `-N`. Committed-hit numbers (the
real, animated floating texts) are unsigned and unchanged.

**Special tracer colour.** A special card's `TCGCardInstance` reports `PHYSICAL` from
`get_active_element()` (it has no `attack_ability`), so the committed special-damage tracer/number can
NOT derive its element from the caster. Instead `SpecialResolver._apply_resisted_damage` stamps the
attack `element` into each hit's result dict; `_on_attack_resolved` / `_on_splash_resolved` read
`result.get("element", attacker.get_active_element())` so specials colour by their real element (e.g.
Blizzard = Frost) while creature attacks fall back to the attacker's element. This keeps the committed
tracer colour in sync with the hover-preview tracer. The hover preview uses the card's authored
`special_ability.element`; `SPECIAL_PREVIEW` supplies effect magnitudes and affected-target shape.

## End-of-Combat Direct-Attack Preview

When the combat phase ends with no enemy creatures left to defend, all remaining attackers can strike
the opponent directly (`COMBAT_ARROW_PREVIEW`). Persistent tracers run from each toggled-ON attacker to
the opponent's identity square, and a single large white `FloatingCombatText` preview number on that
square shows the **summed** damage about to land as a `-N` (Σ `get_effective_attack()` per remaining
combat turn across all ON attackers). It recomputes whenever the player toggles an attacker on/off or right-clicks
to flip a stance — both routes funnel through `_draw_attack_arrows` → `_update_face_damage_preview` — so
the player always sees exactly how much they're committing. It clears on preview teardown
(`_clear_attack_arrows`), and hover-exit is guarded against wiping it (it shares the preview-text
channel with the per-creature hover numbers, which are inactive in this state).

Pressing **END** in this preview resolves only the attackers still toggled ON and then enters END in
the same click, regardless of leftover spawn points. A toggled-OFF creature is never silently added
back; its remaining combat turns reach END intact for `OVERHEAL_PER_UNSPENT_TURN` / Take Root-style
growth. An entirely empty selection ends the turn without manufacturing a face attack.

## Combat Selection Highlights & Manual Face Targeting

During the COMBAT phase the player's selectable creatures are painted by `_paint_attacker_highlights`:
**yellow** (`attackable`) for a plain attacker, **light-blue** (`has_ability`) for one with a
non-damage combat action — a HEAL ability, RAISE_DEAD conjure/resurrect, or RECYCLE/REUSE
(`_creature_has_nondamage_ability`).

While an attacker is selected, every opposing creature remains represented in the red targeting
language. Legal targets use the normal red square; protected targets use a faint `invalid_target`
red square and are excluded from keyboard/controller target navigation. This covers BURROW and
spawn protection as well as back-row Icons screened by a living front line. Face screening is
row-aware through `TCGBoardState.has_face_blocker()`: a creature must be targetable by the opposing
side to block the player square. Targetable front-row creatures block while spawning or awake, and
targetable back-row creatures block once awake. UNTARGETABLE, stealth, and spawn protection cannot
shield the creature and its player at the same time.

**Ability creatures no longer suppress the face-attack preview.** When no enemy creatures remain,
`_check_arrow_preview_transition` enters the direct-attack arrow preview (`COMBAT_ARROW_PREVIEW`)
immediately so the plain attackers' face-damage tracers show right away — a held-up healer/conjurer no
longer blocks them. Inside the preview the ability creatures keep their **light-blue `has_ability`**
highlight for the whole turn (`_refresh_attack_selection_highlights` paints any
`_creature_has_nondamage_ability` creature blue regardless of its attack toggle). Healers default
toggled **OFF** (their heal is the point, and no direct-attack path will send a heal at the face);
RAISE_DEAD / RECYCLE creatures keep a normal damage attack and default ON. Left-clicking an
ability creature that has a real action available (`_attacker_has_ally_or_graveyard_action`) **selects**
it so the player can direct the heal/conjure/recycle (or send it at the face), rather than just toggling
its attack; clicking a plain attacker toggles its face attack as before. After the ability resolves the
preview rebuilds via `_check_arrow_preview_transition`. The only thing that still holds the state in
`COMBAT_IDLE` is a burrowed creature that must surface first (`can_surface_to_attack`).

A HEAL caster is itself a legal friendly target. Because tapping the selected caster was already the
deselect gesture, that tap now opens the shared `StyledConfirmDialog` with explicit **Heal Self** and
**Keep Targeting** buttons; confirming spends the attack through the same request path as any other
heal. The LAN guest uses the same popup and relays the caster as both attacker and target. AI healing
includes the caster in its most-injured-friendly comparison, so a wounded lone healer can mend itself.

### "Healer" is the LIVE element, not the printed card

Whether a creature counts as a healer is asked of `TCGCardInstance`, never of `CardDefinition`:

| Question | Helper | Meaning |
|---|---|---|
| Is this a healer? (highlight colour, click routing) | `can_heal_in_any_stance()` | HEAL in **either** stance — the player can still flip stance to reach it |
| Is it healing *right now*? | `attacks_with_heal()` | HEAL in the **current** stance |
| May it be committed to the face? | `_can_attack_face()` (battle controller) | alive **and** not currently healing |

All three resolve through `TCGCardInstance.get_element_for_stance()`, the single source of truth for
"what element does this creature hit with", which `get_active_element()` is now just a live-stance call
of. It applies the equipped-weapon element override, so **equipping a fire staff on a healer makes it a
plain face attacker (default ON) and equipping a heal staff on a fighter makes it a healer (default OFF,
blue, directable)** — immediately, with nothing cached. A stance flip inside the preview re-checks
`_can_attack_face` in the same frame and drops a newly-healing creature out of the face plan.

`_can_attack_face` is the ONE gate for face damage: it filters `_draw_attack_arrows` (no tracer, no
share of the summed `-N`), the toggle click (a heal swing refuses to toggle ON and says why in the log),
`_resolve_sequential_attacks`, and the End-Phase single-click resolve. Previously the preview and the
End-Phase path disagreed — a toggled-ON healer could land HEAL-element damage on the player square that
the AI's own path (`TCGMatchManager._auto_attack_undefended_player`) would never allow. Route any new
face-damage path through it too.

### Tracers stay up for the whole preview

The face tracers must remain visible from the moment the preview opens until the attack actually
resolves. Clicking a healer / conjurer / recycler to direct its ability does **not** tear them down: it
sets `_arrow_preview_suspended` and leaves the overlay alone, so the other creatures' commitments stay
on screen (previously `_clear_attack_arrows()` here made a click on a healer look like it had cancelled
the whole attack). Backing out of that detour — Escape, clicking the creature again, clicking empty
space — restores the preview through `_restore_arrow_preview()` with the player's ON/OFF toggles intact
(`_enter_arrow_preview(attackers, preserve_toggles = true)`); switching straight to another attacker
carries the suspension across the cancel instead of ending it. `_clear_attack_arrows()` is the single
teardown primitive and clears the flag, so once tracers are gone there is nothing to restore; the
`_check_arrow_preview_transition` branches that leave the preview for good (combat over, defenders back
on the board, a burrowed creature holding things up) call it explicitly.

When a selected attacker has **no enemy creatures to defend**, the opponent's identity square lights
red (`highlight_identity(false, "valid_target")`) and is **manually targetable**: clicking it runs a
direct face attack (`_execute_player_attack(null)` → `request_attack` with a null target →
`_resolve_direct_player_damage`). `request_attack` resolves a null target as direct face damage
(guarded so it can't bypass live defenders); previously it fell through to `_resolve_attack` and
dereferenced the null target.

## Hover Damage Preview (creature attacks)

With an attacker selected, hovering a target previews the *whole* hit before committing
(`_update_hover_damage_preview` → `_apply_hover_preview`). Three coordinated overlays, all local-only
(never relayed to LAN viewers):

- **Translucent tracers** — primary line plus SPLASH-adjacency and MOMENTUM-hop lines. No tracer draws
  an inline pill number any more (the floating number below replaces it, for preview and committed hits
  alike — see Attack Arrows).
- **Square highlights** — every affected creature (primary + splash + momentum) is painted, overriding
  the resting attack-selection highlights. The overridden slots are tracked in
  `_hover_highlight_overrides` and restored via `_base_attack_highlight_map` when the hover moves or
  clears (a side-effect-free mirror of `_highlight_attacker_and_targets`, so it never re-spams the
  combat log).
- **Floating numbers** — `FloatingCombatText.set_preview_text()` draws a large, static (non-floating,
  non-fading) outlined number on each affected creature in the same style as the live damage/heal/dodge
  numbers (damage `-N`, heal `+N`). This makes SPLASH spread legible at a glance. Each entry is either
  a single coloured token (`text` + `color`) or a `segments` array of `{text, color}` drawn side by
  side — the latter renders a multi-stat buff as several differently coloured `+N` tokens at once.

**Healing vs. damage colour rule.** A hit is treated as *healing* whenever its net result restores HP —
HEAL element on the living, **and ROTBORN transmuting incoming poison into healing** (`preview_attack`
reports the transmute as `is_heal`), plus any future damage→heal interaction. Healing paints the square
**green** (`heal_living`), the tracer green (HEAL element), and a green `+N`. Anything that applies damage
paints the square **red** (`valid_target`) and colours the tracer/number (`-N`) by the attack element — even
when resistances or shields trim the landed amount to 0.

## Special Targeting

EVERY special goes through a targeting phase (`PLAY_CHOOSING_TARGET`) in **all** game modes —
single-player, host, and client are identical. Clicking a special from the hand never resolves it
instantly; the player must pick a target square (or identity square) first. While aiming, hovering
draws translucent damage tracers — the same `AttackArrowsOverlay.set_preview_arrows()` style the
creature-attack flow uses — originating from the **caster's identity square** (matching where the
committed special-damage arrows fall back to) and pointing at **every** affected creature:

- **Single / splash** (`SINGLE_ENEMY/ALLY/ANY`, `SPLASH_*`): one tracer to the hovered creature,
  plus splash-adjacency tracers. Resolves with that creature as the target.
- **AoE** (`ALL_ENEMIES`, `ALL_ALLIES`): tracers to every creature on the side at once (hover any
  highlighted square). The player still clicks to confirm, but the resolved target is
  `null` — the resolver iterates the whole side.
- **Face** (`SELF_PLAYER`, `ENEMY_PLAYER`): confirmed by clicking the matching identity square
  (the square is highlighted). Used by the resurrection specials, which have no board target.

**Grave Robbing** is a face-confirmed special with a second modal step. Its card grid contains only
GEAR and has **Local Grave / Opponent Grave** tabs; each click stages one concrete piece and the
same cast keeps accepting picks until the post-cast hand reaches `Constants.MAX_HAND_SIZE` or both
piles have no GEAR left. Cancel closes the modal without spending the card. Resolution revalidates
every instance and transfers all picks atomically. LAN guests use the same modal; graveyard cards
carry stable snapshot ids so the authoritative host can validate the submitted list.

**Necromancy** uses the same two-graveyard modal for Common Minions. Picks are staged until the
caster's open front-rank slots are filled or the eligible cards run out, then the chosen instances
are raised in selection order as Undead. AI and legacy callers without a pick payload retain the
strongest-first automatic fill.

Tracer color: ally / self specials read green (HEAL); enemy specials use the card's attack element.
`SpecialResolver` exposes the UI helpers (`highlights_enemy_creatures` / `highlights_ally_creatures`
/ `targets_self_face` / `targets_enemy_face` / `is_aoe` / `get_targeting_preview`); the AI's own
`is_targeted` / `targets_enemy_side` predicates are unchanged. The client relays the chosen target
inst (or `-1` for AoE / face) to the host, which validates and resolves it like any other action.

### Whole-side specials accept a click ANYWHERE on the side

A special whose effect covers a whole side — `ALL_ENEMIES`, `ALL_ALLIES`, and `ALL_EITHER_SIDE`,
which is 31 of the 48 S25 specials (`ALL_ENEMIES` is `CardDefinition.special_target_type`'s
DEFAULT, so most specials never state it) — fires from a click on **any** part of an accepted side:
an occupied square, an empty square, an untargetable body, the identity square, or the bare board
between squares. `SpecialResolver.accepts_side_click(target_type, side_is_player)` is the single
predicate; `is_whole_side()` is deliberately wider than `is_aoe()` (`ALL_EITHER_SIDE` still needs
the target argument to name a side, so it is not AoE, but it *is* whole-side for click purposes).

The rule it replaces was "click a creature or the aim is cancelled". Aiming covers the side, not a
square, so precision bought nothing and cost casts: players sweeping Arrow Volley across the enemy
board would clip a gap between squares and have the cast cancelled from under them. **Anything
narrower than a whole side is unchanged** and still needs a real target.

Three consequences worth knowing:

- The **empty squares of an accepted side are highlighted** in the same tone as its creatures
  (`_highlight_special_targets_by_type` → `_highlight_empty_slots`), so the board states the rule
  instead of leaving it to be discovered by getting it wrong.
- `GameBoardController.board_background_clicked` now carries **which half** was clicked (the centre
  divider is the boundary, `_side_at()`), because bare board is the case that used to cancel. A
  click on a side the special does not accept still cancels, like any other miss.
- Firing into an **empty side is refused** — the aim stays up rather than spending the card and its
  spawn point on an effect with nothing to hit (`_fire_whole_side_special` returns false).

The LAN guest seat mirrors all of this through `BattleViewerController.submit_whole_side_special()`
so host and client stay identical, per the rule at the top of this section. Regression gate:
`godot --headless tools/verify_aoe_targeting.tscn`.

**Per-creature hover treatment (host / single-player).** On top of the tracers, the special hover gets
the same red/green square + floating-number treatment as the creature-attack hover, driven by
`SpecialResolver.get_special_preview()` (the special-card analogue of `preview_attack`). For every
affected creature with a previewable damage/heal number it: colours that creature's tracer green (net
healing, incl. ROTBORN transmuting a poison special) or by the damage element; paints its square green
(`heal_living`) / red (`valid_target`), tracked in `_hover_highlight_overrides` and restored via
`_base_special_highlight_map` on hover move/clear; and draws a green `+N` / element-coloured `-N` number
on it. **Buff specials** (Fortify, War Drums, Iron Chef, …) keep the green tracer + green square and add
one stat-coloured `+N` token per buffed stat (HP green, DMG red, SHD blue, SPD purple, anything else —
dodge/resist — white); multi-stat buffs draw several tokens side by side. The buff amounts live in
`SpecialResolver.SPECIAL_PREVIEW`'s `buffs` field, surfaced
by `get_special_preview()` as `{is_buff, buffs}` entries and coloured by `_buff_preview_segments()`.
Faces and non-numbered effects (stuns, dispels, dynamic sacrifices) get no number. The multiplayer
**client keeps the simpler single-colour tracers** (no live match manager to resolve the square-restore
against), so this path is gated to `not is_viewer`.

**Gear equip hover (host / single-player).** Aiming a gear card and hovering a legal equip target draws
a green tracer from the player square plus the gear's stat buffs as stat-coloured `+N` tokens
(`_update_gear_hover_preview` → `_gear_buff_list` off the gear's Stats section + any gear-ability
`health_modifier`). A MAX_HEAL consumable adds a green `+N` heal; an offensive poison potion thrown at an
enemy shows a poison `-N`. It reuses the same `FloatingCombatText` segments and clears through
`_clear_hover_damage_preview`; the resting `gear_empty` / `gear_replace` highlight is left untouched
(no override map).

### Buff-special durations (balance pass)

Team-buff specials are authored as `apply_buff` / `apply_dodge_buff` / `apply_damage_resist_buff` calls
in `resolve_special()`, where the `turns` argument is in **card-facing turns** (the engine doubles it —
see `TCGCardInstance.apply_buff`). Three were retuned:

| Special | Was | Now |
|---|---|---|
| Shield Wall (IL) | +2 SHD, 1 turn | +2 SHD, **2 turns** |
| Arcane Barrier (MG) | 50% all-damage resist, 1 turn | 50% resist, **2 turns** |
| Fog of War (SL) | **70%** dodge, 1 turn | **50%** dodge, **2 turns** |

Fog of War trades the 70% one-turn spike used by `s26_mf_special_drift_away` and
`s26_bb_special_smoke_and_mirrors` for 50% across two turns. Each change needs three edits kept in step — the resolver arm, the
card's `.tres` description text, and (for a changed magnitude) the `SPECIAL_PREVIEW` mirror below.

### Special Number Migration (status + plan)

Special damage/heal amounts are **hardcoded as literals inside `resolve_special()`'s per-card `match`
dispatch** (e.g. Bombard's `7` lives only in its `match` arm + description string). The structured
`CardAbility` fields are essentially unpopulated for specials — verified across all 55 cards: **0 expose
a heal value and only 2 (mod cards) carry a non-zero `damage_modifier`**. `TCGCardInstance` /
`TCGBoardState` are `RefCounted` (no `.duplicate()`), so a non-destructive dry-run of the real resolver
isn't cheaply available.

**Phase A — shipped (preview-only).** `SpecialResolver.SPECIAL_PREVIEW` is an in-code numeric mirror of
the dispatch literals, read only by `get_special_preview()`. Failure mode is **cosmetic** (a wrong
preview number), never a gameplay change — chosen because combat can't be compile/run-tested in this
environment. ⚠ It must be kept in sync with the dispatch until Phase C folds them together.

**Phase A drift guard (shipped).** `SpecialResolver.validate_preview_coverage()` checks (in debug
builds, once per session, from `resolve_special`) that every `SPECIAL_PREVIEW` key still names a real
SPECIAL-class card, `push_warning`-ing any that drifted (renamed / removed / mistyped). It deliberately
canNOT catch the reverse case — a damaging special with NO mirror entry — because that needs the
resolver's per-card arm list, which is code, not data. That asymmetry is exactly why folding the
literals into a single data-driven source (Phase C/D) **stays gated on a Godot run**: making
`resolve_special` read fields requires populating each `.tres` to match its literal exactly, and a
silent mismatch would change real damage, untestable here.

**Breaking points blocking a one-shot data migration (why Phase A is a mirror, not the unification):**
1. **Verification burden** — making `resolve_special` read fields requires populating each `.tres` to
   match its literal *exactly*; any mismatch silently changes real damage, untestable here.
2. **Multi-value / dynamic effects don't fit one field** — `ball_lightning` (banded: full core + half ring),
   `blood_ritual` (sacrifice target HP → true damage to an auto-picked enemy), `feast_of_champions`
   (heal-to-full), multi-stat buffs (`war_drums`, `iron_chef`).
3. **Missing field shapes** — true-damage flag (`assassinate`, `blood_ritual` bypass shields), stun
   *duration* in turns (`lullaby` 3, `tangled_silks` 2, `ring_toss` 1 — `stun_chance` is a probability
   float, not turns), and a secondary splash value; element stacks are only partly in `stack_count`.
4. **AI-scoring coupling** — `get_splash_preview()` already reads `special_ability.damage_modifier` for
   AI splash scoring (currently 0 for `ball_lightning`); populating it changes AI behaviour and must be
   reconciled in the same pass. `ring_toss` is the one special that already carries a real
   `damage_modifier` (2) plus `splash_radius`/`splash_decay`, precisely so the AI's splash scorer sees
   its true flat-2 spread rather than the placeholder 1.

**Planned phases:**
- **B.** Add structured special fields to `CardAbility` (special_damage, special_heal, true_damage,
  stun_turns, splash secondary) and populate every special `.tres` to match its current literal;
  surface them in the Card Editor so designers edit data, not code.
- **C.** Refactor each `resolve_special` damage/heal arm to read the field (mechanical literal→field
  swap, control flow unchanged), delete `SPECIAL_PREVIEW`, and have `get_special_preview` read the same
  fields. Validate in a Godot run.
- **D.** Keep genuinely dynamic specials (`blood_ritual`, `feast_of_champions`, chain secondary) computing
  at runtime via flags rather than literals; reconcile `get_splash_preview` / AI scoring with the now-
  populated fields.

## Combat Damage Pipeline (16 steps)

1. Declare attack
2. DODGE check (DODGE_50 or dodge_buff)
3. Calculate effective_damage = get_effective_attack()
4. UNDEAD_BANE: ×1.5 if target undead
4b. BEAST_BANE: ×1.5 if target subclass is Beast
5. BOUNTY_HUNTER: +1 if target is Icon
6. *(retired step — HIGH_HEAT was folded into RESIST @ FIRE in the 2026-09 keyword audit; RESIST now also covers its element's tick damage)*
7. POISON: ROTBORN transmutes the hit into healing (heals by the effective damage); other UNDEAD are immune (0 damage). Poison only affects the living.
8b. HEAL vs living = healing (DOUBLE_HEALING doubles)
8c. HEAL vs undead = ×1.5 true damage (DOUBLE_HEALING doubles base first)
8d. RESIST: ×(1−resist_percent) only when the hit's ELEMENT matches an authored resist element (for example, `RESIST @ PHYSICAL` covers PHYSICAL damage). Attack type never widens elemental coverage: a FIRE melee/ranged blow bypasses PHYSICAL resistance, and a FIRE spell bypasses MAGIC resistance. `RESIST_MELEE`, `RESIST_RANGED`, and `RESIST_SPELL` are the separate attack-type keywords; `RESIST_ALL` is the only resist that ignores both element and type. Coverage lives in `DamagePipeline.resist_covers()`.
8d-bis-pre. **Only ONE element RESIST applies per hit** (0.6.1): `DamagePipeline` walks every RESIST ability the creature and its gear carry and uses the FIRST that `resist_covers()` says matches, then stops. A creature may carry more than one (the Novice Mages ward MAGIC and are attuned to their own element); reading only the first would let one shadow the other, and applying both would compound two 50% resists into 75%. A card with a single RESIST behaves exactly as before.
8d-ter. RESIST_ALL (e.g. Enchanted Earth Corset — "Grants 50% damage resist"): ×(1−resist_percent) on ANY element, regardless of attack type. Unlike the element-gated RESIST, this reduces every incoming hit — melee, ranged, spell, and specials/splash (mirrored in `resolve_incoming_damage`). Works from creature abilities and equipped gear.
8d-bis. RESIST_MELEE (Tall Stage / DJ Booth — `+50% MELEE RESIST`): ×(1−resist_percent) on **melee** attacks of ANY element only. Distinct from a physical-element RESIST — it never touches ranged/spell hits. Damaging Specials and their splash hits pass their authored attack type, so a MELEE Special is covered.
8d-ter. RESIST_RANGED (Take Cover / Grill Lid — `+50% RANGED RESIST`): the ranged mirror, covering **ranged** attacks of any element only.
8d-quater. RESIST_UNDEAD (Sun Guard / Sun Ward — `+50% UNDEAD RESIST`): covers attacks from an Undead creature source, using its effective runtime living type.
8d-quinquies. RESIST_SPELL — no shipped S25 card carries it since 0.6.1 (the Novice Mages moved to a MAGIC-element RESIST). The keyword and its pipeline step remain, and mods may use it: ×(1−resist_percent) on **spell** attacks of ANY element only. The exact mirror of RESIST_MELEE, and NOT the same thing as a MAGIC-element RESIST: it never touches a melee or ranged blow whatever element that blow carries. Damaging Specials use their authored type; genuinely untyped callers such as IconsTD pass `-1` and are not spell attacks. Guarded by `godot --headless tools/verify_mages_guild.tscn`.
8d-quater. DUELIST (the Duelist subclass — Blademaster Rio / Mercenary Charlie): ×0.5 on a **melee** hit when the target has **both** DUELIST and PARRY. The reduction is the parry itself, so it never applies to ranged/spell hits or specials, nor to a duelist that has lost its PARRY. The reflect half of the exchange still resolves normally at step 13.
9. take_damage() — shields absorb first, then HP
10. Element stack application. The chance and pip count come from `TCGCardInstance.get_active_proc()`, which takes the HIGHER of the active-stance ability's `elemental_chance` / `stack_count` and those of the ability that SUPPLIED the attack element — i.e. the equipped weapon, when its non-PHYSICAL element is overriding in ATTACK stance. Both rules have to hold at once: a Mages Guild staff supplies FIRE and leaves the roll to the mage holding it (no shipped staff authors a chance at all), while a weapon that does author one must be able to proc in the hands of a fighter who has none — Resonance Grenade's "100%" storm proc had never fired before this, because the engine rolled the *wielder's* chance against the *weapon's* element. Taking the max also means equipping gear can never make a creature's own proc worse than it was bare-handed.
10b. DISPEL (Enchanter Luke's "Dispel" and Spellweaver Jess's "Unweave" attack abilities): **resets the target to its SPAWN CONDITIONS.** All four gear slots plus the potion are stripped and sent to the OWNER's graveyard — since 0.6.1 the four permanent slots go through `TCGMatchManager.destroy_gear()`, the same chokepoint the DISABLE_GEAR keyword uses, so a dispel pays OVERSHIELD_ON_GEAR_BREAK, emits `gear_disabled`, records the destroyed-gear stat and writes the log line (it previously bypassed all four); element stacks, stat buffs, the dodge and damage-resist buffs, stun, freeze, lost turns and a COPY_ELEMENT_ON_HIT-stolen element are cleared; the BLOODLUST/OVERSHIELD_ON_DEATH accruals are wiped; DMG, SPD, DEF and max HP are reset to printed; and HP and SHIELD are clamped DOWN to their maximum if they sit above it (overheal / bone armour) and otherwise left alone. **It never heals** — a target at 2 of 6 HP stays at 2 of 6. Stance, summoning sickness, `turns_on_board` and aura bonuses are deliberately untouched (auras are re-derived every refresh anyway). Keyed on `get_active_ability().keyword` (like CLEANSE / AMPLIFY), so it fires only while the creature is attacking with that ability, never from DEFENSE stance. Sits past the DODGE early-return, so a dodged swing dispels nothing — but a fully shielded hit still dispels, since landing the attack is what counts, not getting damage through. Full contract: `docs/systems/combat/elements.md` → "DISPEL — reset to spawn conditions".
11. LIFESTEAL: heal attacker 1 HP if HP damage dealt (bypasses undead restriction)
12. HEAL_ON_DMG: **converts 1 point of every incoming damage source into 1 HP**. Applied inside `TCGCardInstance.take_damage()` / `take_true_damage()` rather than as a step here, because "every damage source" has to include the ones that never reach this pipeline — poison and element ticks, specials, splash, and every hop of a MOMENTUM chain. The converted point goes through `resolve_max_heal()`, so at full HP it raises **max** HP instead of being wasted (the growth mechanic) and it obeys the Living-type matrix — a creature healing cannot help (Mech) or actively harms (Undead) converts nothing. `preview_attack` subtracts it explicitly so the hover number matches the swing.
13. PARRY/PARRY: reflect creature's effective attack back (melee only, through shields)
14. PIP_MELEE: the ward ability's authored `stack_count` (default 1) of its element to the attacker (melee only). **No damage is reflected** and the stacks are unconditional — `elemental_chance` is not consulted. Fires even if the carrier died to the hit. Sous Chef and Barkeep author 1 FROST pip on their DEF abilities.
13c. BURN_ON_HIT / POISON_BLADES / SANGUINE_BLADES: applies 1 fire / poison / sanguine stack to the target on a hit. The chance is the carrying ability's `keyword_value`, defaulting to **100** when unset. Rolled as a keyword rather than as an elemental proc so the weapon's hit remains PHYSICAL. The three knives share **+1 DMG, ranged, physical, 100% pip**: Flaming Knives add fire, Poison Knives add poison, and Rusted Knives add sanguine (bleed). Flame Baton is the melee fire counterpart. Rusty Axes and Broken Sword are the melee poison and sanguine counterparts, also at 100%.
14b. PICKPOCKET: an **attacker** in DEFENSE stance has a 50% chance to lift one random equipped gear off the creature it hit, into its controller's hand. The carrier is the attacker, not the defender — see "PICKPOCKET" below.
14b-bis. DISABLE_GEAR: an attacker destroys **one** piece of the target's gear, 100%, chosen by the attacker — see "DISABLE_GEAR" below.
14c. TAUNT_ON_HIT: the **attacker's** reaction, not the defender's. A carrier that lands a hit transfixes that one creature onto itself — see "TAUNT vs TAUNT_ON_HIT" below.
15. Kill check → LOOT → graveyard → MOMENTUM chain (DISABLE_GEAR already fired at 14b-bis, so a looter takes what the scrapper left)
16. Decrement combat_turns_remaining

## The hand cap (MAX_HAND_SIZE)

A hand is never larger than `Constants.MAX_HAND_SIZE` (7), and two chokepoints in `TCGBoardState`
enforce it rather than every caller's arithmetic:

- **`draw_cards()`** clamps its `count` to the free space. Today's callers each compute a safe number
  of their own, so nothing changes for them — but the invariant no longer *depends* on that. The
  clamp is applied to `count` rather than by breaking out of the draw loop, because the deckout
  penalty fires when fewer cards came back than were asked for, and cutting the loop short would
  charge a side for a deck that had plenty left. Undrawn cards stay on top of the deck.
- **`add_to_hand()`** is the chokepoint for every card entering a hand OUTSIDE the draw step: LOOT,
  PICKPOCKET and the Steal special. Each of those used to `hand.append()` unconditionally, and since
  LOOT rolls **four** separate steals off a single kill and Steal up to three, a nearly-full hand
  quietly grew past seven. Overflow is **discarded to the graveyard**, because by the time these
  callers run, the gear has already been stripped off its wearer and has nowhere to go back to —
  Recall already had exactly this rule for gear it could not fit; this generalises it. The combat log
  reports it ("no room in hand — X is discarded").

Once a hand was over cap it **stayed** there: the turn's refill asks for `MAX_HAND_SIZE - hand.size()`,
read a negative, and drew nothing to bring it back down. That is what made the overflow visible as a
persistent 8+ card hand rather than a single-turn blip.

Recall is the one exception to "discard the overflow": the creature coming home is the point of the
special and, unlike stripped gear, it has somewhere else to be. A destination hand with no room
**refuses** the recall outright — checked before anything is stripped or removed from the board, so a
refused recall leaves the board as it found it, and a full hand can never destroy a creature.

## TAUNT vs TAUNT_ON_HIT

Two different designs shipped on the **same** `TAUNT` keyword, and the global implementation won —
which is why a Flowdancer that had hit nothing still walled off the entire board.

| Keyword | Carriers | Rule |
|---|---|---|
| `TAUNT` | "Hold the Line" — Pearlshield Warden, Reefwall Guardian, Ironhull Sentinel | **Board-wide screen.** While a living TAUNT creature is a legal target, every enemy attack must go through it. Filtered inside `TCGBoardState.get_valid_targets()` per side. |
| `TAUNT_ON_HIT` | "Mesmerize" — the Bards' Flowdancers + Harlequin Jo, and the Sirens (Muse Hannah, Colorshifter Eddie) | **Per-victim fixation.** Landing a hit locks that ONE creature into attacking the carrier back. Nothing is screened until a hit lands, and hitting a second creature releases the first. |

TAUNT_ON_HIT state lives on the **victim** (`TCGCardInstance.mesmerized_by`), set by pipeline step 14c
(`TCGMatchManager._apply_mesmerize`) and read in `get_valid_targets()`, which is the single place every
attacker — player, AI and hover preview alike — asks what it may hit, so all three agree for free.

The check runs **ahead of both the front-row rule and DIRECT**: the lock is on one specific attacker
rather than on the board, so it overrides row ordering and DIRECT's freedom to reach past the front
line. It is re-validated on every read rather than trusted — a mesmerizer that died, was recalled to
hand or went untargetable breaks the spell, and the stale reference is dropped there and then
(`_handle_creature_death` also clears both directions so the preview's Active Effects column never
lists a caster already in the graveyard). The victim sees a `Mesmerized` STATUS row naming who holds it.

**One victim at a time** is the shape of the keyword: `_apply_mesmerize` releases whoever the carrier
held before. Without that release a carrier that swung twice would hold two enemies and creep back
toward the board-wide TAUNT this was split out of.

## Attack Types

`AttackType { MELEE, RANGED, SPELL }` (`CardAbility.attack_type`) tags how an ability strikes and
drives the attack/defense-cell glyph (`Constants.ATTACK_TYPE_ICON` → sword / bow / pentagram, loaded
via `Constants.get_attack_type_icon`). A creature's live attack type is `get_active_attack_type()`
(the active stance ability's type). Beyond the glyph, attack type feeds the type-specific pipeline
hooks (PARRY / PIP_MELEE / RESIST_MELEE / RESIST_RANGED / RESIST_SPELL) and gates
**spell-damage potions**. Elemental `RESIST` remains element-only regardless of attack type:

- **Magic Potion (Mages Guild)** — a consumable whose gear ability is SPELL-typed with a positive
  `damage_modifier` (+3). Unlike an ordinary potion stat boost (baked into `current_attack` at equip
  via `_apply_gear_stat_bonuses`), this bonus is **conditional**: `get_effective_attack()` adds it
  whenever `get_active_attack_type() == SPELL`, in **either** stance — `get_active_attack_type()`
  resolves the active stance's ability, so a SPELL-typed defense ability qualifies just as a SPELL
  attack ability does. A melee/ranged holder gets nothing. The gear card carries `attack = 0` (no flat
  bake) so the bonus lives entirely in the conditional path; the equip hover preview mirrors the same
  SPELL gate via `get_active_attack_type()`.

## Keyword Reference

See docs/games/icons-tcg/ai.md for the full keyword list with synergy groups.

### Naming grammar (2026-09 audit)

**The keyword id names the ENGINE MANIPULATION; flavour lives in `ability_name`.** Every carrier
already has a flavour name ("Burrow", "Aura Farm", "Tenure"), and that is what the card face prints;
the id is what the engine, the Active Effects panel, the combat log, the deck metrics and the editor
show, where "what does it do" is the whole question. An `ability_name` may be anything except
another registered keyword's id (`tools/verify_keywords.gd` warns). Genre vocabulary a TCG player
recognises (DODGE, STUN, TAUNT, PARRY, LIFESTEAL, BLOODLUST, COMPANION…) is acceptable; a pun or
in-joke that says nothing about the mechanic is not.

| Shape | Meaning | Examples |
|---|---|---|
| `<STATE>` | a standing property | UNTARGETABLE, HASTE, DIRECT, TAUNT, RANGED |
| `RESIST` / `RESIST_<SCOPE>` | parameterised mitigation, `keyword_value` is the percent; RESIST wards its `elemental_resistances` (else the ability's element) and covers that element's ticks | RESIST, RESIST_MELEE, RESIST_RANGED, RESIST_SPELL, RESIST_UNDEAD, RESIST_ALL, RESIST_LAST_ELEMENT |
| `<ELEMENT>_IMMUNE` | fixed, parameterless immunity — grantable by id alone | FIRE_IMMUNE, HEAL_IMMUNE |
| `<EFFECT>_ON_HIT` / `_ON_KILL` / `_ON_DMG` | when the carrier lands a hit / kills / takes damage | BURN_ON_HIT, TAUNT_ON_HIT, COPY_ELEMENT_ON_HIT, HEAL_ON_KILL, HEAL_ON_DMG |
| `_ON_DEATH` / `_ON_ALLY_DEATH` / `_ON_GEAR_BREAK` | board-wide triggers | OVERSHIELD_ON_DEATH, OVERSHIELD_ON_GEAR_BREAK |
| `<EFFECT>_MELEE` | applied to melee attackers that connect with the carrier | PARRY, STUN_MELEE, PIP_MELEE |
| `_PER_TURN` / `_PER_UNSPENT_TURN` | upkeep growth | OVERHEAL_PER_TURN, OVERHEAL_PER_UNSPENT_TURN |
| `<STAT>_PER_<THING>` / `_WITH_<THING>` / `ATTACK_PLUS_HP` … | self-scaling by board state | ATTACK_PER_MAGE, ATTACK_PER_CASTER, ATTACK_PLUS_HP, ATTACK_EQUALS_HALF_HP |
| `AURA`-style broadcasts | paid to every friendly creature | VALOR, INSPIRE, MENDING, BROADCAST, AMPLIFY, AMPLIFY_X2, AMPLIFY_PER_TURN |
| `BONUS_VS_…` / `…_BANE` | offensive multiplier by target class | UNDEAD_BANE, BEAST_BANE, BOUNTY_HUNTER |
| `<VERB>_GEAR` | gear economy | DISABLE_GEAR, PICKPOCKET, LOOT |
| `SP_GAIN` / `SP_DRAIN` / `SP_COST_REDUCTION_<CLASS>` / `RECRUIT_<SCOPE>` | spawn-point income and scoped prices | SP_COST_REDUCTION_GEAR, RECRUIT_IMPERIAL, RECRUIT_SKELETON |

Two engine facts constrain the grammar. **A keyword has exactly one numeric argument**
(`CardAbility.keyword_value`; the registry's `param` says whether it is a percentage or a count) and
one element. **A run-time grant carries an id, and a broadcast carries the granting ability**: any
parameterless keyword can be granted by id (`grant_keyword`), while a parameterised one reaches
allies only through BROADCAST, which hands the receiver the Professor's ability
(`TCGCardInstance._cached_aura_abilities`).

The registry (`Constants.KEYWORD_REGISTRY`) carries `family`, `param`, `grantable` and a one-line
`rule` per id; the deck-metric buckets, the editor's parameter row, `AbilityText`'s units, the sim's
composition families and the `docs/AI_LOGIC.md` master list (`tools/print_keyword_registry.gd`) are
derived from it. **Add a keyword only with the card that carries it** — the 2026-06 audit deleted 40
stubs registered ahead of any card, the 2026-09 audit twelve more. Rename one by adding the old id
to `Constants.KEYWORD_ALIASES`; the alias is mapped at load and never removed.

**The top-level `keywords` array is the second passive slot.** An id there that no ability slot
claims is an always-on grant (see the table below), and S26 uses it deliberately (Headmistress
Mara's AMPLIFY_PER_TURN beside her BROADCAST passive, the pirates' LOOT beside RECYCLE). Such a grant
must be named somewhere on the card — `tools/verify_keywords.gd` fails otherwise.

### Stance decides when a keyword is live (DO NOT REGRESS)

**Which slot a keyword is printed on is what decides when it is live.** This is the whole contract:

| Slot | Live when |
|---|---|
| `attack_ability.keyword` | the creature holds **ATTACK** stance |
| `defense_ability.keyword` | the creature holds **DEFENSE** stance |
| `passive_ability.keyword` | always |
| top-level `keywords` array | always — **but only when no ability slot also carries it** |
| equipped **gear** | always, except `UNTARGETABLE` on Shadow Cloak, which is live only in DEFENSE |

Gear is normally the one deliberate carve-out. A piece of gear has exactly one ability slot (`gear_ability`),
which is its whole printing rather than an ATTACK-stance half, and what sits there is overwhelmingly
a *worn property*: `FIRE_IMMUNE` on the Emberheart Amulet, `ROTBORN` on the Rotborn Amulet, `RESIST_ALL` on
the Rainbow Corset, `PIP_MELEE` on the Scrap Shield. Reading that slot as the wearer's attack
stance would switch every one of them off the moment its holder braced — the opposite of what armour
is for — so `TCGCardInstance._gear_grants()` scans gear stance-blind. Shadow Cloak is the explicit
exception: its `UNTARGETABLE` keyword follows Scraphopper's Burrow and activates only while the wearer
holds DEFENSE stance, then drops immediately when the wearer surfaces into ATTACK.

That last row is the subtle one. The top-level array is authored as an **INDEX**, not a second
grant: **110 of the 363 shipped cards list their ability's keyword there as well** (Empress Rachel
prints `VALOR` on her attack ability *and* again in the array; Royal General Daniel prints `PARRY`
on his passive ability and again in the array). Treating that copy as an always-on grant is what made
every stance gate inert — Mages splashed in DEFENSE stance, PARRY countered in ATTACK stance, and the
damage auras never switched off. So **a slot assignment WINS over the bare index**, and the index only
grants on its own when no slot claims the keyword. Keep authoring the index — nothing needs a `.tres`
edit — it simply no longer overrides the slot.

Both stance slots are tested **before** either decides, so a card printing the same keyword on both
abilities stays live in either stance rather than being gated to whichever slot was checked first.

**Anything that reasons about a keyword's stance-gating must mirror this precedence, not
re-implement it.** The failure mode is quiet and expensive. `AIBurrowPlanner.can_release_burrow` —
which answers "would standing up actually shed this creature's UNTARGETABLE?" — checked the top-level array
*first* and gave up if UNTARGETABLE appeared there. By the table above that is exactly backwards: a slot
claim means the array is never consulted. So a card printing UNTARGETABLE on its defense slot **and** in
its array is stance-gated to the engine and unshakeable to the planner, which then refuses to surface
it for the entire match. One redundant array entry on `tf_scraphopper` cost Trashfighters Fury 30
points of win rate in the r061 sweep before anyone looked at the planner. Same trap, different shape:
`surfaced_speed` read the authored `speed_modifier` field and could not see HERDSTRIKE (or FURY, since retired), which
are stance-gated *keywords*. See docs/games/icons-tcg/ai.md → "Two projection traps this code has now hit twice".

Three reads, on `TCGCardInstance`, and picking the wrong one is how this regressed:

| Method | Stance | Auras | Use for |
|---|---|---|---|
| `has_keyword()` | aware | included | **combat and per-turn logic** — the default |
| `has_printed_stance_keyword()` | aware | excluded | **aura broadcasters** — `AuraCalculator` reads every ally through this, so a *granted* keyword can never feed another aura (no recursion) while a broadcast still switches off when its carrier changes stance |
| `has_intrinsic_keyword()` | blind | excluded | "is this printed on the card at all" — deck metrics, UI listings, and the activated-action checks below |

`has_active_stance_keyword()` survives as an alias of `has_keyword()`; it was the only stance-aware
read back when `has_keyword()` was blind. Prefer `has_keyword()` in new code.

**Fetching the ability (0.6.2): there is exactly ONE lookup path, and it is stance-aware.** Asking
*whether* a keyword is live and asking *which ability carries it* used to be answered by two different
notions of "has": `has_keyword()` gated on stance while `find_ability_with_keyword()` did not. Those
blind finders — and `TCGMatchManager._find_keyword_ability`, a forwarder to them — are **deleted**.
Every runtime read now goes through `find_active_ability_with_keyword()` / its `find_all_` variant,
which apply exactly the table above: passive always, gear always, and only the combat slot that owns
the current stance. The last bypasses closed were `ANTIDOTE`, `POISON_BLADES`, `PIP_MELEE`,
`STUN_MELEE` and the `AUTO_BRACE` auto-brace. Use the definition-level
`TCGDeckMetrics.find_ability()` when you mean "how is this card *authored*" — deck metrics, tooling
and authoring assertions — and never to answer "is this live right now".

**Authoring consequence.** A keyword reads true only in the stance whose slot prints it, so anything
that must be read while the creature is ATTACKING cannot live on the defense slot. Put transition
rules and standing immunities on the **passive** slot. `s26_mf_big_daddy_ghot` is the live casualty:
its `AUTO_BRACE` sits on `defense_ability`, and the auto-brace hook runs against attacking
creatures, so it can no longer fire. Its passive slot is occupied by `VALOR`, so the fix is a design
trade, not a mechanical one.

**Activated actions are the deliberate exception and stay stance-BLIND**: `RAISE_DEAD`, `RECYCLE`,
`REUSE`, `LAUNCHER`, `LAUNCHABLE`. The player selects the creature, *then* picks the stance to act in,
and `TCGMatchManager.request_conjure_minion` / `request_recycle_gear` call `switch_stance()` as part
of resolving. Gating the eligibility check on the stance the creature happened to already be in would
mean the board highlights an action and then refuses the click. Every one of those call sites reads
`has_intrinsic_keyword()` on purpose — Conjurer Michael prints `RAISE_DEAD` on his *defense* ability
and can still be sent at a graveyard from either stance.

What this changed for live cards, most visible first: Mage `SPLASH` (attack ability → ATTACK only),
Empress Rachel's `VALOR` (ATTACK only) and `RECRUIT_IMPERIAL` (defense ability → DEFENSE only),
Bonehunter Squatch's defense-only `RECRUIT_SKELETON`, the two Bards minstrels' `VALOR` (ATTACK only), and every `PARRY` / `DODGE` /
`RESIST` / `PIP_MELEE` / `AMPLIFY_X2` printed on a defense ability (DEFENSE only). Passive-slot
keywords are untouched: Royal General Daniel's and Royal Captain Tony's `INSPIRE` is on their passive
ability and is **deliberately** on in both stances, as are the five S26 passive `VALOR` carriers,
`UNTARGETABLE_UNTIL_LAST`, `ROTBORN` and the Pirates' `RECYCLE`.

**The parameterised reads were the last gap, and 0.6.1 closed it.** `has_keyword()` honoured the
contract from the start, but the keywords whose *parameter* has to be fetched — a dodge percent, a
stun percent, a resist fraction — reached it through `find_ability_with_keyword` /
`find_all_abilities_with_keyword`, which scan all three slots regardless of stance. So for six reads
(`get_dodge_chance`, `get_stun_chance` and the RESIST / RESIST_ALL / RESIST_MELEE / RESIST_SPELL arms
of `DamagePipeline.defense_modifiers`) the table above was aspirational: a creature printing DODGE on
its defense ability really did dodge while attacking, across 63 shipped cards. Those six now go
through `find_active_ability_with_keyword` / `find_all_active_abilities_with_keyword`, and
`ActiveEffectCollector` reads the same finders so the Active Effects panel cannot promise a resist the
engine has switched off. Measurement and adoption rationale: `docs/games/icons-tcg/balance/0.6.md` §6b.

Two reads deliberately stay stance-BLIND and are **not** covered by the table above: ANTIDOTE
(`resists_element_via_antidote`) and `TCGMatchManager._find_keyword_ability`. Changing either is a
separate decision needing its own measurement.

The canonical keyword list is the `KEYWORD_REGISTRY` in `autoloads/constants/tcg_constants.gd`
(one ordered table of `{id, status, group}`); the public `KEYWORDS` (authorable) and `ALL_KEYWORDS`
(superset) arrays are **derived** from it so they can't drift. Validate with
`Constants.is_keyword_known()` (also accepts the parametric `REFLECT_MELEE_<N>` family), not raw
`in ALL_KEYWORDS` tests.

### RECOIL and REPAIR (0.6.2, Imperial Legion)

Two keywords added for the Imperial Trebuchet, which had been printing both rules on its card face
with nothing behind either of them.

**`RECOIL` — the carrier stuns ITSELF for one turn after it attacks.** A firing cost, not a status
inflicted on it. Three properties are load-bearing:

- It belongs on the **ATTACK slot**, which is what makes it a cost rather than a curse: a Trebuchet
  holding DEFENSE is repairing, not firing, and owes nothing.
- It is charged for *having swung*, not for what the swing achieved. `TCGMatchManager._apply_recoil`
  is therefore called near the **top** of `_resolve_attack`, below the AMPLIFY interception (tutelage
  is a grant to an ally, not a shot) and above everything else — because the dodge, FIRE_IMMUNE,
  poison-immune, CLEANSE and heal-attack branches all return early, and a recoil charged at the bottom
  of the function would have been skipped by every one of them. A siege engine that misses still has
  to be winched back. `_resolve_direct_player_damage` charges it too: the undefended-face path never
  enters the damage pipeline at all.
- Like the LAUNCHER recoil it emits `creature_stunned` but is **not** tallied by `_record_stun` — the
  stats table's "Stuns" rows count stuns an *opposing* effect inflicted.

The Trebuchet carries LAUNCHER as well, and LAUNCHER's own firing cost is two turns *total*. So
`_apply_launch_recoil` charges `2 − (1 if the launcher also has RECOIL)`; otherwise the one card in the
game holding both would pay three turns, which is neither keyword's printed rule.

**`REPAIR` — +1 HP per upkeep, restored through the `repair` row of the shared `HealEffMatrix`.** This
is the first TCG consumer of `HealResolver`'s `is_repair` path, which had existed unused since the
resolver was written. It restores a **MECH** and does nothing at all to a Living or Undead body — the
exact inverse of ordinary healing, and the only way to put HP back into a Trebuchet, which is immune
to Heal in both directions.

It replaced `OVERHEAL_PER_TURN` on that card, and the difference is the point: OVERHEAL_PER_TURN grants **overheal**,
body *above* the printed maximum that damage erodes and healing cannot put back. On a damaged
Trebuchet that grew a ceiling it had already fallen away from instead of restoring what it had lost.
REPAIR restores and never exceeds `max_hp`; growth is a different keyword. Both live in
`TCGUpkeepResolver.run_healing_keywords`, stance-gated like every other upkeep keyword.

### Keyword Parameters (standardized argument)

A keyword's single numeric argument lives in `CardAbility.keyword_value`: a **whole-number percentage
0-100** for chance/resist keywords, or a whole count for turns, HP, tokens, and aura stat points. The
registry's `param` declares the unit and its optional `default` declares what `-1` (unset) means. Runtime,
generated rules, and the Card Editor all read that metadata, so selecting or loading a keyword shows the
same default the engine will apply. The editor exposes the value row for every registry-parametric keyword
and resets it to the newly selected keyword's own default instead of retaining the previous keyword's
number. Legacy mod floats (`dodge_chance` / `stun_chance` / `resist_percent`, 0.0-1.0) are accepted only at
the JSON load boundary and folded into `keyword_value`.

### Runtime keyword grants (`temp_keywords`)

A keyword normally comes from one of three fixed places: the card definition, an equipped gear piece,
or a BROADCAST-family aura. `TCGCardInstance.temp_keywords` is the fourth — a **run-time grant channel**
for effects that hand a creature a keyword it does not print.

```gdscript
creature.grant_keyword(&"TAUNT", 2)   # two of this creature's turns
creature.grant_keyword(&"DIRECT")     # no duration = permanent until revoked
creature.revoke_keyword(&"TAUNT")
creature.has_granted_keyword(&"TAUNT")  # granted specifically, ignoring printed/aura
```

- `has_keyword()` folds grants in automatically, so every downstream gate (targeting, the damage
  pipeline, the melee-only hooks) honours a grant with no per-site change.
- Duration is in **ticks, and a turn is two ticks** — `grant_keyword(kw, 2)` stores 4 — matching the
  `turns * 2` convention `apply_dodge_buff()` and `apply_damage_resist_buff()` already use. They
  expire in `tick_buffs()` alongside the stat buffs.
- Grants are **deliberately not in the per-stance printed-keyword cache**. That cache means exactly
  "printed on the card and its gear", is keyed by stance and is invalidated only by gear mutations;
  grants are OR-ed in at query time instead, so granting or expiring one needs no invalidation and
  cannot corrupt the cache.
- `clear_all_buffs()` drops grants, so dispel/reset effects strip them like any other
  temporary effect. What a card **prints** is never touched — which is why DISABLE_GEAR and DISPEL cannot
  be built on this channel alone.
- Nothing ships a grant yet. `apply_dodge_buff` / `apply_damage_resist_buff` are the intended first
  customers but are **not** migrated: each carries a magnitude (a chance, a percentage) that this
  channel does not model, so absorbing them is its own change. Before this existed, every temporary
  keyword effect had to grow a parallel system — which is why HEAL_IMMUNE shipped as a broadcast
  aura rather than a targeted grant.

## Element pips (board readout)

Each element that a creature is carrying gets **its own row** of pips along the bottom edge of its
board square, stacked upward from the border, in `Constants.STACKING_ELEMENTS` order so an element
always sits in the same position relative to the others.

They used to share one centred row. "3 fire, 2 poison, 1 hex" arrived as six touching circles that
the player had to count *and* sort by colour in their head. Split by element, every row is a single
colour and its length **is** that element's stack count, so the two questions a player actually asks
— which elements am I under, and how many of each — are both answered by looking rather than
counting. An element with no stacks gets no row at all.

`CardSlot._pip_column` is a bottom-aligned `VBoxContainer`; the overlay reserves height for every
stacking element, which costs nothing because it is transparent and mouse-ignoring, and a creature
carrying a single element renders exactly where the old single row did. Pip magnitude now matters as
well as pip colour — see `docs/systems/combat/elements.md`, where every stacking element scales its effect
with its stack count.

## Aura System

Recalculated every board refresh, never stored as buffs. AuraCalculator.get_aura_bonuses() scans all allies. Cached on each creature as _cached_aura_bonuses.

**Every broadcaster check reads `has_printed_stance_keyword()`** — stance-aware and aura-blind. Which
slot the keyword sits on therefore decides when the aura pays out (see "Stance decides when a keyword
is live" above): a broadcast printed on an ATTACK ability switches off the moment its carrier braces.
Reading broadcasters stance-blind is what left VALOR permanently applied.

- VALOR: all allies +1 damage. On the two Bards minstrels it is an **attack** ability (ATTACK stance
  only); on the five S26 carriers and the Warlord's Standard gear it is a passive (always on).
- VALOR: all allies +1 damage — a second VALOR, and Empress Rachel's **attack** ability, so it pays
  out only while she is swinging. It used to be a self-buff scaling with the friendly MINION count,
  which paid the Empress twice for going wide (once in bodies, once in the aura).
- INSPIRATION/INSPIRE: all allies +1 shield. On Royal General Daniel and Royal Captain Tony this is a
  **passive** ability and is deliberately live in both stances; on Executive Rachel it is an attack
  ability and follows her stance.
- RALLY: front-row minions +1 damage
- COMPANION: specific pairs add the carrying ability's authored damage value (default +3)
- FORMATION: adds the authored shield value per adjacent creature (default +1; max two neighbours)
- **BROADCAST** (Crescent Academy Professors' passive ability): a stance-aware, field-wide broadcast. A
  tenured Professor projects its **active-stance ability's** stat modifiers (`damage`/`shield`/`speed`)
  AND that ability's keyword onto **every** friendly creature — attack modifiers while the Prof is in
  ATTACK stance, shield while in DEFENSE. The **stat** half doubles once the Prof has held the board
  BROADCAST ability's authored turn threshold (default 10) (`turns_on_board`). The **keyword** half is the one
  case where the aura system grants a *keyword* to allies, not just stats:
  `AuraCalculator.get_aura_keywords()` returns them, cached as `_cached_aura_keywords`. `has_keyword()`
  reports printed **or** granted keywords (so combat honours the grant), while
  `has_printed_stance_keyword()` reports only the card's own — **AuraCalculator scans allies with that
  printed form**, so a granted keyword can never feed another aura (no recursion). Granted keywords
  still reach broadcast per-turn effects (REGENERATE/MENDING), since those read `has_keyword()`.
  Each Professor's *unique* element + attribute/keyword identity lives on their stance abilities (the
  payload BROADCAST broadcasts).

## AMPLIFY / AMPLIFY_X2 (Crescent Academy) — Scholars amplify Professor auras

The S26 **Crescent Academy** engine pairs **Professors** (Icons, the BROADCAST broadcasters — see Aura
System) with **Scholars** (Minions, the amplifiers). Each Scholar's three slots:
- **Passive ability `Research` (`AMPLIFY`)** — a passive that boosts friendly Professors' BROADCAST aura
  stats by the AMPLIFY ability's authored percentage (default **+25%**) each. Computed in
  `AuraCalculator._research_multiplier` and applied multiplicatively in the BROADCAST branch.
- **Defense ability `Study` (`AMPLIFY_X2`)** — while the Scholar holds **DEFENSE** stance (studying), it
  multiplies that Scholar's own AMPLIFY share by its authored count (default **×2**).
  `_research_multiplier` checks `stance == DEFENSE and has AMPLIFY_X2`.
- **Attack ability** — a weak (dmg 1) elemental strike mapped to an existing Icons TCG move matching
  the Scholar's element (e.g. Fire → *Fired Ceramic Shot*, Hex → *Compound Interest*). Chip damage when
  a Scholar has nothing better to do; the real value is the passive AMPLIFY aura.

Both `AMPLIFY` and `AMPLIFY_X2` use intrinsic keyword checks inside AuraCalculator, so they never interact
with BROADCAST keyword-granting.

**Professor identities (Phase 2, DONE).** Each of the 8 Professors has a unique **element** (their
attack ability) plus a **base attribute** carried on their **defense ability** — the payload BROADCAST
broadcasts while they hold their default DEFENSE stance (a Prof flipped to ATTACK broadcasts its attack
damage instead). Attributes are `+1` at source because `_research_multiplier` × the 10-turn ×2 scale
them up fast:

| Prof | Element | Broadcast attribute |
|---|---|---|
| Jerren | FIRE | +1 DMG |
| Julie | MAGIC | +1 DMG |
| Kat | SHRED | +1 Shield |
| Katie | POISON | POISON_BLADES (keyword) |
| Ketsia | HEAL | REGENERATE (keyword — field mends 1/turn) |
| Khloe | STORM | +1 Speed |
| Mik | FROST | +1 Shield |
| Zia | HEX | +1 DMG |

Stat attributes (DMG/Shield/Speed) ride the BROADCAST stat channel; keyword attributes (POISON_BLADES,
REGENERATE) ride the keyword-grant channel. HEAL's "health" attribute is delivered as REGENERATE
because the aura has no max-HP channel.

**Headmistress Mara** is the capstone. Her three slots:
- **Passive ability `Magnum Opus` (`BROADCAST`)** — like AMPLIFY it feeds `_research_multiplier`, but
  by AMPLIFY_PER_TURN's authored percentage per turn (default **+10%**) she has held the board. It also
  marks her as a keyword **broadcaster** (same `get_aura_keywords` path as BROADCAST): her active-stance
  ability keyword is granted to all friendly creatures.
- **Attack ability `Sunwalker's Blend` (`RESIST` @ FIRE, 50)** — so in ATTACK stance she grants a **50% FIRE
  resistance aura**. A broadcast RESIST travels with its granting ability (`TCGCardInstance._cached_aura_abilities`), so the grant
  works through `_cached_aura_keywords`.
- **Defense ability `Twilight Elixir` (`HEAL_IMMUNE`)** — so in DEFENSE stance she grants
  HEAL_IMMUNE, which makes friendly **Undead immune to healing damage** (they take 0 from a
  heal-element hit instead of 150%, and still can't be healed). Read at the heal-vs-undead branch of
  `TCGMatchManager._resolve_attack` (live) and its preview mirror. Granted broadly; inert on non-Undead.

Mara flips stance to choose which aura she projects (offense MOMENTUM vs defensive Undead ward), since
only the active-stance ability keyword broadcasts.

### Legacy Tutelage path (retained in code, unused by shipped cards)

An earlier design put `AMPLIFY` on a Scholar's **`attack_ability`**: the Scholar "attacked" a friendly
Icon to permanently empower it (attack-to-buff). Shipped Scholars no longer carry AMPLIFY on a stance
ability, so this path is dormant — but the code remains and any future card putting AMPLIFY on an
attack/defense ability re-activates it (the interception keys on `get_active_ability().keyword`):

- **Keyword:** `AMPLIFY`, carried on a Scholar's `attack_ability`. The grant is read from that
  ability's modifier fields — `damage_modifier` → +ATK, `shield_modifier` → +SHD (defense),
  `speed_modifier` → +SPD, `health_modifier` → +HP (raises max HP). One Scholar may grant several
  stats at once (the Magic Scholar grants +1 to all four).
- **Resolution:** `TCGMatchManager._resolve_attack` intercepts a AMPLIFY attacker aimed at a
  same-controller target before the damage pipeline (alongside the HEAL / CLEANSE friendly-target
  branches) and calls `_resolve_research_attack`, which applies each grant via
  `TCGCardInstance.apply_permanent_buff(stat, amount)`. Permanent buffs are NOT tracked in `buffs[]`
  and never tick down — they accumulate for the whole match, reusing `_apply_stat_modifier` (the same
  stat plumbing as the BLOODLUST / OVERSHIELD_ON_DEATH `bonus_*` kill-trigger accumulators). No internal
  `combat_turns_remaining` decrement: the caller decrements once, like a normal attack.
- **`get_effective_attack` exception:** a AMPLIFY attack ability's `damage_modifier` is the tutelage
  GRANT, not bonus self-damage, so it is NOT added to the Scholar's own attack — a Scholar that
  attacks an enemy (no Icon to empower) hits for its base attack only.
- **Targeting / UI:** AMPLIFY Scholars surface exactly like HEAL healers — light-blue "has_ability"
  highlight (`_creature_has_research_ability`), friendly Icons painted green, click an Icon to direct
  the research, hover shows the stat-coloured "+N" grant tokens (`_preview_research_buff`). The combat
  AI (`_run_ai_combat` → `_best_research_target`) empowers the biggest friendly Icon whenever one
  exists, falling back to a normal attack. The empower action is gated to friendly **Icons** (the
  scaling engine); sleeping / UNTARGETABLE Icons are skipped.
- **Specials:** `Tenure` (single ally) applies the same permanent buff as an instant burst; the other
  seven Crescent Academy specials are standard AoE damage / heal / team-buff effects (see
  `SpecialResolver` — `final_exam`, `blood_tithe`, `transfusion`, `matriculation`, `clockwork_bulwark`,
  `accelerated_curriculum`, `headmistress_decree`).

## S25 Subclasses (Soldier / Slayer / Bonehunter / Duelist / Beast Tamer / Skeleton)

S25's rank-and-file used to be filed under guild-shaped subclasses ("Legion", "Merc", "Skeleton") that
said which guild a card belonged to — something `faction` already carries — rather than what it *does*.
Six subclasses now group the S25 cards by their shared bonus instead, following the
one-subclass-one-passive-ability rule: every member carries the same passive ability.

| Subclass | Passive ability | Members | Moved from |
|---|---|---|---|
| **Soldier** | "Formation" (`FORMATION`) — +1 DEF per adjacent friendly | Recruit, Royal Guard | Legion |
| **Slayer** | "Undead Bane" (`UNDEAD_BANE`) — ×1.5 damage to Undead | Vampire Hunter, Vampire Slayer | Merc |
| **Bonehunter** | "Bonehunter" (`OVERSHIELD_ON_DEATH`) — +1 SHD per kill, permanent | Bonehunter Squatch | (already Bonehunter) |
| **Duelist** | "Duelist" (`DUELIST`) — take 50% less damage when parrying | Blademaster Rio, Mercenary Charlie | Legion, Merc |
| **Beast Tamer** | "Beast Whisperer" (`RESIST_BEAST`) — take 50% less damage from Beast attacks | Beast Tamer Jason, Beast Tamer Sky | Legion, Merc |
| **Skeleton** | "Restless Bones" (`RESTLESS_BONES`) — pay its live SP cost to respawn it from your graveyard | Skeleton Warrior, Giant Skeleton | (already Skeleton) |

These cards changed ability as part of the move, since a subclass carries one passive ability:

- **Skeleton Warrior** — "Formation" (`FORMATION`) → "Restless Bones" (`RESTLESS_BONES`).
- **Giant Skeleton** — "Bonehunter" (`OVERSHIELD_ON_DEATH`) → "Restless Bones"
  (`RESTLESS_BONES`); its DEF ability is now "Cannabilize" (`CANNIBALIZE`). Cannabilize sacrifices
  another friendly Skeleton instead of attacking and adds that Skeleton's current HP to the Giant
  as overhealth.
- **Blademaster Rio / Mercenary Charlie** — "Bounty Hunter" (`BOUNTY_HUNTER`, +1 DMG to Icons) →
  "Duelist" (`DUELIST`). Both keep `PARRY`, which DUELIST requires.

**Beast Tamer crosses guilds on purpose.** Beast Tamer Jason is Imperial and Beast Tamer Sky is Shadow. A subclass
names a fighting style, not an allegiance (S25 already shared "Merc" across both guilds). Jason and Sky
share Beast Whisperer: Beast-subclass attackers can choose either Tamer normally, but their attacks
deal 50% less damage. The mitigation is resolved in `DamagePipeline.offense_modifiers()`, so AI,
previews, and committed attacks agree; gear, healing, and Specials are unaffected. Leftover
**Legion** (Royal Captain Tony, Royal General Daniel) and **Merc**
(Huntress, Sellsword) still carry mixed passive abilities and are the next audit's problem.

`DUELIST`, `RESTLESS_BONES`, and `CANNIBALIZE` are registered in `KEYWORD_REGISTRY` (order matters — the editor
dropdowns are index-parallel over the derived arrays) and implemented in
`DamagePipeline.defense_modifiers` as step 8d-quater, so the hover preview shows the same reduced number
the commit path deals.

Restless Bones is a PLAY-phase graveyard purchase, not HASTE and not a combat-turn resurrection.
Clicking the local graveyard lists affordable Restless Skeletons; the paid body returns fresh and
Sleeping. Its price goes through the board's live `spawn_cost_for`, so Bonehunter Squatch's captured
Recruit Skeleton discount applies. Cannabilize routes its sacrifice through the ordinary death
chokepoint, which means the Squatch also gains its Bonehunter overshield from the corpse. The AI
buys affordable Restless bodies before planning its hand and prefers Sleeping/renewable Skeletons
as Cannabilize fuel, preserving the same SP and death-trigger rules as a player.

### Beastmaster Jason → Beast Tamer Jason

The rename is a full id change, not a display-name tweak: `il_beastmaster_jason` →
**`il_beast_tamer_jason`**, card name "Beastmaster Jason" → **"Beast Tamer Jason"**, with the `.tres`,
the `creature_tag`, and the card art (`assets/card_art/s25/il_beast_tamer_jason.png` + its `.import`)
all renamed to match — card art resolves by id through `CardDatabase.get_card_texture`, so the art file
has to move with the id. Every reference followed: Appa Goldfang's `companion_partner_ids` and its
"+2 DMG with …" ability text, and six deck `.tres` files (`common`/`odd`/`rare`/`s25_starter_decks`
imperial_legion + `exotic`/`tournament` imperial_managerie). No `.gd` referenced the id.

The card manifest needs no maintenance: `addons/card_manifest` rescans the card directory at export
time, and the editor path scans it live, so renamed and newly added cards are picked up in both.

### Luna Bloodhound (S25 Shadow Legion)

`sl_luna_bloodhound` — the Shadow Legion's answer to Appa Goldfang, and the companion half of the Beast
Tamer mirror: Appa runs with Jason, Luna runs with Sky. RARE ICON, Beast subclass, 6/2/2 (the Shadow
RARE Icon band, matching Sky) against Appa's sturdier 8/2/2.

| | Appa Goldfang (IL) | Luna Bloodhound (SL) |
|---|---|---|
| Attack | "Gold Bite" +2, SHRED 100% | "Blood Bite" +2, SANGUINE 50%, `LIFESTEAL` |
| Defense | "Leather Armor" +3 SHD, `RESIST` 50% physical (Jason's "Heavy Armor", worn by the hound) | "Night Mist" +1 SHD, `DODGE` 30% |
| Class | "Loyal Hound" (`COMPANION` → Jason) | "Companion" (`COMPANION` → Sky) |

Where Appa tanks, Luna evades and drains: `LIFESTEAL` heals her 1 HP per damaging hit and the sanguine
proc bleeds 1 max HP per upkeep tick. `companion_partner_ids` lists `sl_beast_tamer_sky`, so the +2 DMG
lands whenever Sky holds the board — the same one-directional pairing Appa uses (the partner gets no
bonus back). Dodge is authored as `keyword_value = 30`, the canonical 0-100 field, not the deprecated
`dodge_chance` float.

She ships with **no card art** (`assets/card_art/s25/sl_luna_bloodhound.png` does not exist yet), so she
renders as a guild-coloured rectangle with a console warning until art is added, and she is in **no
shipped deck** — the S25 decks are all exactly 40 cards, so seating her means cutting something. She is
buyable in the shop like any other Rare.

### Trashfighter tuning pass

**The Sliders (Slippin Cyd / Sliding Christian) ARE their HP now.** "Power Slide" traded its flat
`damage_modifier = 5` for an HP-conversion keyword, and both cards dropped to **5 HP** (from 6). Every
upkeep their "Aura Farm" DEFENSE ability (`OVERHEAL_PER_TURN`, +2 HP while they begin the turn
braced) grows the body, and therefore the swing. Their new always-on "Momentum" passive carries
overkill through the adjacent enemy line — the class abilities are the damage engine, not just a
survivability perk. Chip damage cuts the swing straight back down, and the bigger hits feed bigger
overkill into the `MOMENTUM` chain they already carry.

**The Sliders carry `ATTACK_PLUS_HALF_HP` as of the Trashfighter half-rate pass.** They originally shipped
with `ATTACK_EQUALS_HP` (current HP *replacing* the printed attack), which put a fresh 5 HP Slider at a
**5** swing and a grown 9 HP one at **9**. They now ADD half their current HP on top of the printed
3, so a fresh Slider slides for **5** and a 9 HP one for **7** — the same opening number, a gentler
curve, and every point of OVERHEAL_PER_TURN growth is worth half a point of damage instead of a full one.

`ATTACK_EQUALS_HP` moved rather than retired: the **Deer Herd** now carries it on its "Trample" attack
ability. The herd is printed at 1 attack / 2 HP with `MAX_HEAL` (+1 HP per turn) on its DEFENSE
ability, so it swings for its **current HP** in ATTACK stance and for the printed **1** in DEFENSE —
and because `MAX_HEAL` is claimed by the defense slot, the growth only happens while it braces. Graze
to grow, then trample. Its engine path in `_bodyweight_base()` is unchanged.

**Why ADD rather than REPLACE.** The intermediate version of this pass gave the Sliders
`ATTACK_EQUALS_HALF_HP` (the Bakers' half-rate *replacement*), and that inverted the card: at printed 3, a
fresh 5 HP Slider swung for **2** in ATTACK against **3** in DEFENSE, so the defensive swing out-damaged
Power Slide until OVERHEAL_PER_TURN had grown the body to 8 HP. An additive keyword restores the intended
"DEFENSE stance does less damage" theme at every HP total, which is the whole reason the stance
choice exists on this card.

The HP→damage family is a 2×2 over {full, half} × {replace, add}:

| | REPLACES printed attack | ADDS to printed attack |
|---|---|---|
| **full HP** | `ATTACK_EQUALS_HP` — the Deer Herd | `ATTACK_PLUS_HP` — Earth Witch Kat |
| **half HP** (rounded down) | `ATTACK_EQUALS_HALF_HP` — the Gourmet Bakers | `ATTACK_PLUS_HALF_HP` — the Sliders |

All four live in `TCGCardInstance.get_effective_attack`, are **ATTACK-stance only**, and are
mutually exclusive by construction: the two replacements enter through `_bodyweight_base()`, which
swaps `definition.attack` for its HP term while preserving every runtime delta already folded into
`current_attack` (equipped gear, temporary buffs, AMPLIFY grants) — so a Slider still gets full
value out of a sword. The two adders are applied afterwards and are **skipped entirely** whenever a
replacement is present, so HP is never counted twice; `ATTACK_PLUS_HP` wins over `ATTACK_PLUS_HALF_HP` on a card
printing both, mirroring `ATTACK_EQUALS_HP` winning over `ATTACK_EQUALS_HALF_HP`.

DEFENSE stance is deliberately untouched, which keeps the Sliders swinging for their printed attack
while Aura Farm grows their HP. Only ATTACK stance reads the body as a weapon.

### Element proc standard — authoring note

A creature's chance to apply its element's stack is **not authored**. It comes from its class and
rarity (Common Minion 50%, Odd+ Minion 100%, Icon 100% with a 50% roll to double the pips), resolved
in engine for every guild, faction and season. When authoring a card, set `element` and leave
`elemental_chance` alone; set `stack_count` if it should apply more than one pip. STUN abilities and
gear are exempt and keep their authored numbers. The full rule, the rationale and the file map are in
`docs/systems/combat/elements.md` → "THE ELEMENT PROC STANDARD".

### Beacon (`STUN_MELEE`) — the retaliation stun

Ranger Matt's DEFENSE ability. A melee attacker that connects with the carrier is stunned,
**unconditionally**, for `keyword_value` turns (default 1). It is the STUN twin of `PIP_MELEE`
and shares its shape exactly: melee only, no roll, payload is the status and not damage, and it
fires even if the defender died to the blow. Resolved in `TCGMatchManager._resolve_attack` step
14a-bis, immediately after the ward and gated on `attacker.is_alive()` for the same reason — an
earlier PARRY may already have killed it.

It replaced Matt's old `STUN` at 50%, which was a *self*-proc: `STUN` fires when its carrier lands a
hit, so on a DEFENSE ability it only did anything on the turns Matt was bracing *and* attacking.
Beacon does what the card text always implied.

The keyword only became worth printing once stun stopped being an on/off lock. As a sub-turn tax it
costs a 1-speed attacker its entire combat and a 3-speed attacker one swing of three — so it taxes
the slow, single-heavy-body control decks hard and barely troubles another speed deck. That
asymmetry is the point; see `docs/GUILD_IDENTITY.md` §3a and `docs/systems/combat/elements.md` → "Stun is a
SUB-TURN TAX".

### Take Root (`OVERHEAL_PER_UNSPENT_TURN`) — unspent turns become body

The Trashfighter Witches' DEFENSE ability ("Stoneflesh" / "Oakskin"). At the **end** of the carrier's
own turn, while it is in DEFENSE stance, every combat sub-turn it did **not** spend becomes
`keyword_value` (default 1) points of **overheal** — the same eroding, un-healable body `OVERHEAL_PER_TURN`
grows and `OVERSHIELD_ON_DEATH` pays its bone armour in (see `TCGCardInstance.overheal`).

So a 3-speed witch that braces without swinging banks 3; one that swung once banks 2. It is the
guild's speed identity turned inward: turns are the currency in both directions, and bracing converts
unspent speed into staying power.

**Anything that taxes those turns shrinks the payout by exactly what it took**, with no special-casing
— `combat_turns_remaining` was derived from an effective speed that frost pips, a stun and a rival
Beacon had already reduced. A 3-speed witch under 2 frost pips banks 1. That coupling is why the
resolution sits at END-phase step 4b, *before* step 5 decrements `lost_turn_count`.

Both witches also dropped from 3 printed SHD to 2 in the same pass; the +2 `shield_modifier` on the
ability is unchanged, so a bracing witch still reads 4 SHD.

### Feral Guardian — an adjacency aura (implemented, currently uncarried)

`FERAL_GUARDIAN` gives every friendly creature **standing next to its carrier** `keyword_value` SHD
(default **+2**).

**No shipped card carries it today.** It was Mama Trash Cat's DEFENSE ability — replacing her older
"Nightmist" 30% DODGE, and pairing the aura with `shield_modifier = 1` so she kept +1 SHD herself
while guarding — until the **Trashfighter speed-identity pass** (commit `7cd67123`) rebuilt her
around turns rather than static tanking: she now runs "Frenzy" on attack, a `FERAL_VENGEANCE`
passive that banks +1 DMG for her next turn per ally slain, and "Scavenger" (`RECYCLE`) on defense.

The keyword, its aura maths and its `wants_adjacent_placement()` AI clustering hook are all still in
the engine and reachable by mods — nothing was ripped out — so this section describes a live
mechanic waiting for a carrier, not dead code. Check card data before naming a carrier for it.

The two halves are independent: the `shield_modifier` is the ordinary defense-ability bonus every
card can print (read by `get_effective_shield()` in DEFENSE stance), while the +2 aura is the
keyword. One Mama guarding alone therefore reads 3 SHD — printed 2, ability 1, nothing from her own
aura; two Mamas standing side by side guard *each other* and read 5 apiece.

The self bonus is `1` rather than `2` because round 33 priced it: each point of it is worth ≈ +1.3
guild win rate, and at `2` the guild sat 1.4 points ABOVE where this whole Trashfighter arc started.

**Adjacency means neighbouring slots of the SAME ROW** — the identical relation `_count_adjacent()`
counts for FORMATION, expressed pairwise by `_are_adjacent()`. A front-row body and a back-row body
are never adjacent however their slots line up, so a guardian shields at most **two** creatures.
There is **no subclass or card-class test**: she shields whoever is beside her, Beast or not.

**It is the one aura that is NOT in the batched broadcast.** Every other entry in
`compute_broadcasts()` is side-wide — one total, minus the receiver's own share. Adjacency is a
genuinely pairwise relation with no single total to subtract from, so Feral Guardian is resolved per
receiver in `get_aura_bonuses_batched()` beside the other board-walking auras (COMPANION,
ATTACK_PER_MAGE, ATTACK_PER_CASTER). Self-exclusion is structural rather than bookkeeping: a creature is
never adjacent to itself. It remains stance-aware (dead while she attacks) and corpse-guarded.

**An adjacency keyword MUST be added to `wants_adjacent_placement()`.** That predicate is what tells
the AI to cluster a card on spawn instead of applying the default spaced, anti-splash rule. Feral
Guardian was omitted at first, and the omission was measurable rather than cosmetic: with Mama spawned
spaced, her aura rarely had a neighbour to pay, and a +2-vs-+3 sweep came back indistinguishable
(Trashfighters +0.1, no z above 0.3). Adding her moved the guild **+2.3** on its own and made the
+2/+3 difference legible at +0.8. See `docs/0.5_BALANCE_AUDIT.md` round 32.

**On sizing.** The default +2 is deliberately larger than INSPIRE's default +1 because the reach is so much smaller —
two neighbours rather than the whole side. Round 32 measured +3 at +0.8 guild win rate over +2, which
pushes Pack Revenge out of the band; +2 is the shipped default. Both values are authored through
`keyword_value` and can be tuned in the Card Editor.

`Trashcat Litter` moved from the one-member `Trashcat` subclass to **Beast** in the r30 pass. Its
"Scatter" DEFENSE ability now grants 50% `RESIST_ALL`; "Multiply" is the passive and adds +1 HP at
every upkeep regardless of stance. It no longer carries HASTE or the Deer Herd's MAX_HEAL banking.

`MOMENTUM` is the Sliders' passive ability, so every attack can pass lethal overkill into adjacent
targets in either stance. "Cannonball" has been removed; Aura Farm occupies the DEFENSE slot.

**Wild Beast Crispy and Armored Wolf both attack with "Blood Bite"** — the ability authored for Luna
Bloodhound, copied verbatim: +2 SANGUINE, `LIFESTEAL`, 50% sanguine proc. It replaces Crispy's
"Bloodrage" and the Wolf's "Frenzy", both of which were `speed_modifier = 1` attacks, so **both cards
lose their second combat turn** in exchange for the damage, the drain and the bleed. Their `BLOODLUST`
passive ability (+1 DMG per kill, permanent) is untouched and now stacks on a bite that heals them for
every hit that lands.

### Two S25 card-data gaps (fixed)

Both were authoring gaps in the `.tres` files, not UI bugs:

- **The three Novice Mages had no `passive_ability` at all** — their "Mage Robes" (50% magic `RESIST`)
  lived on the *defense* ability, so `CardDetailCreaturePanel._style_passive_ability_cell` hid the PASSIVE
  row entirely (it hides a null ability rather than drawing an empty box, which is the right call).
  They were the **only** creature cards in the whole S25+S26 catalogue missing one. "Mage Robes" moved
  to the passive ability — where an always-on robe belongs, and matching the Elementals' "Elemental
  Attunement" precedent — leaving the defense ability as "Novice Ward" (+2 SHD). **Superseded in
  0.6.1:** the ward is now a MAGIC-element RESIST 50 on the defense ability, and the passive became a
  real "Elemental Attunement" — RESIST 50 to the mage's own element, exactly the Elementals' passive.
  The two elements are disjoint so they can never compound, and `DamagePipeline` applies only the
  first RESIST that COVERS the hit. Combat is unchanged:
  `DamagePipeline` finds RESIST through `find_ability_with_keyword`, which searches attack, defense and
  passive abilities alike. The resist is now authored as `keyword_value = 50` rather than the deprecated
  `resist_percent` float.
- **The Assassin's "Poison Blades" passive ability had an empty `description`**, so its PASSIVE row rendered
  with no text. Filled in from its sibling Shadow Assassin: "Attacks add 1 poison token". A sweep of
  every card confirms no other passive ability carries a keyword with a blank description.

## S25 Campaign deck archetypes

The Season 25 bounty board no longer fields one deck per guild per tier. Each guild has
**three playstyle archetypes**, and every archetype ships **one deck per Campaign tier**
(`common/`, `odd/`, `rare/`, `exotic/`, plus the `tournament/` mirror of `exotic/`) — so
each tier folder under `shared/data/decks/` holds 18 decks (6 guilds × 3 archetypes)
instead of 6. `CampaignMainController._pick_opponent_deck` already rolls a random deck from
the tier's folder, so the extra files are picked up with no code change.

### Why three per guild

The bounty poster's art rotates through `DeckDefinition.get_profile_card_ids()`, filtered
by the *campaign tier* rather than the deck name: Common/Odd posters cycle that rarity's
**minions**, Rare/Exotic/Tournament posters cycle that rarity's **Icons**. Because each
deck's playlist is drawn from its own contents, giving a guild three archetype decks turns
one fixed line-up into three thematically distinct ones — Grillers on the Scrumptious
Sizzle poster, Chefs on Hearty Chefs, Foragers on Forager's Table. Every deck is built so its
playlist stays archetype-appropriate at every tier.

### The 18 archetypes

| Guild | Archetype | Playstyle | Signature Exotic Icons |
|-------|-----------|-----------|------------------------|
| Bards College | **Bardic Flames** | Fire-dancer aggro — burn stacks off batons, knives and pyrotechnics | Firedancer Angie, Firedancer Michelena, DJ Trebor |
| Bards College | **Showstoppers** | Crowd control — TAUNT, stun-lock, Lullaby | Skydancer Rachel, DJ Ghot, Firedancer Michelena |
| Bards College | **Magical Music** | Minstrel/DJ support — VALOR + INSPIRE auras behind RESIST_MELEE | DJ Ghot, DJ Trebor, Skydancer Rachel |
| Gourmet Guild | **Scrumptious Sizzle** | Griller fire aggro — fire-resist bodies, spice bombs, kitchen fires | Grilldaddy Seth, Chef Morel, Forager Jerren |
| Gourmet Guild | **Hearty Chefs** | Chef bulwark — cast-iron shields, PARRY counters, stat buffs | Cheese Artisan Natalie, Chef Morel, Grilldaddy Seth |
| Gourmet Guild | **Forager's Table** | REGENERATE sustain — DOUBLE_HEALING doubling every heal | Forager Jerren, Baker Julie, Cheese Artisan Natalie |
| Imperial Legion | **Legion Bulwark** | FORMATION shield wall behind trebuchet siege fire | Royal General Daniel, Imperial Trebuchet, Empress Rachel |
| Imperial Legion | **Fury of the Empress** | COMPANION beasts around a UNTARGETABLE_UNTIL_LAST Empress whose VALOR aura feeds the board and whose RECRUIT_IMPERIAL discounts Imperial Legion Minions | Empress Rachel, Gem & Zozo, Lucy Furr |
| Imperial Legion | **Blades for Hire** | DUELIST parry + BOUNTY_HUNTER / UNDEAD_BANE mercenaries hunting Icons | Royal General Daniel, Lucy Furr, Imperial Trebuchet |
| Mages Guild | **Furious Conflagration** | Fire/frost/storm splash burst — Elementals, staves, mass weather | Arch Mage Mara, Stormy Darkcloud, Spellweaver Jess |
| Mages Guild | **Nightspark Chaos** | HEX, poison and DISPEL control behind ANTIDOTE and dodge | Spellweaver Jess, Luna Starpaw, Alchemist Cadence |
| Mages Guild | **Cold Spell** | Wards, heals and conjuring — ATTACK_PER_MAGE damage off a resilient core | Arch Mage Mara, Alchemist Cadence, Luna Starpaw |
| Shadow Legion | **Black Sails** | Pirates and thieves — PICKPOCKET, RECYCLE, outright gear theft | Pirate Frankie, Pirate Hudson, Gray Fox Cadi |
| Shadow Legion | **Shadow Assassins** | Assassins — DIRECT backstabs, poison, and DEF-stance untargetability | Assassin Elite Jenna, Mushroom Spirit Taylor, Gray Fox Cadi |
| Shadow Legion | **Squatch's Bonehunters** | Undead attrition — skeletons, OVERSHIELD_ON_DEATH stacking, Necromancy | Mushroom Spirit Taylor, Pirate Hudson, Assassin Elite Jenna |
| Trashfighters | **Trashfighters Fury** | RECYCLE engine — scrap gear churned back out of both graveyards | Recycler Angie, Recycler Julia, Chef Ironhide |
| Trashfighters | **Pack Revenge** | Beast vengeance — Rotborn Possums feed Mama Trash Cat's next-turn damage | Chef Ironhide, Recycler Angie, Earth Witch Kat |
| Trashfighters | **Wild Growth** | HP as ammunition — ATTACK_PLUS_HALF_HP sliders, witch ATTACK_PLUS_HP, ATTACK_EQUALS_HP + MAX_HEAL herds | Earth Witch Kat, Oak Witch Hannah, Recycler Julia |

Archetypes inside a guild deliberately **overlap on filler Icons**. Some guilds have only
five Exotic and five Rare Icons, so nine archetype slots cannot be disjoint; what is
disjoint is the *signature* — the first entry of each list, which is what the deck is built
around and what the poster shows most often.

### Slot template (per deck, 40 cards, single guild)

| Tier | Icons | Minions | Gear | Specials |
|------|-------|---------|------|----------|
| Common | 2–4 RARE | 20 | 8–10 | 8 |
| Odd | 2–4, mostly RARE | 20 | 8–10 | 8 |
| Rare | 4 (usually 3 RARE + 1 EXOTIC) | 20 | 8 | 8 |
| Exotic | 5, hand-balanced | 20 | hand-balanced | hand-balanced |
| Tournament | exact Exotic roster twin | — | — | — |

The hand-balanced Exotic deck is the archetype source. Its Minions are a pure pillar: 10 copies of
the pillar's COMMON body and 10 of its paired ODD body. The lower ladder introduces that chassis in
steps: Common normally runs the signature COMMON plus a secondary COMMON at 10/10; its four weakest
packages introduce five signature ODD copies early. Odd runs signature COMMON 10, secondary COMMON
5, signature ODD 5; Rare and Exotic run the pure signature pillar at 10/10. Thus every tier has a
stable 20-card chassis while the signature pair becomes more prominent.

Support follows explicit power budgets plus measured exceptions. Common is predominantly
Common/Odd, with one upgraded signature Special in its four weakest packages. Odd normally
introduces one Rare Special; those packages use two and up to two Exotic template Icons. Rare fields
four Icons, three Rare Specials and the guild amulet (Rare where authored, otherwise Exotic), with
all other support still Common/Odd. The lower pools preferentially retain the Exotic deck's
lower-rarity cards, then use their existing teaching substitutions. Run
`python3 tools/tcg_sim/sync_s25_campaign_decks.py` to audit the ladder and Exotic/Tournament twins,
or add `--write` to resync them after an Exotic balance change.

**All 196 S25 cards now appear in at least one Campaign deck.** Twelve were previously
orphaned — Harlequin Jo, Skydancer Janelle, Mercenary Charlie, Enchanter Luke, Beast Tamer
Sky, Luna Bloodhound, Beast Herder Arty, and the Seth/Empress/Rotborn amulets, Ring of
Shadows and Enchanted Earth Corset. When adding a new S25 card, slot it into whichever
archetype lists it belongs to so full coverage is preserved.

### First-run starter decks moved

`common/` used to be a byte-identical twin of `s25_starter_decks/`, and `ProfileBar` resolved
a new profile's granted deck by convention as `common/<guild>.tres`. With `common/` now holding
`<guild>_<archetype>.tres` files, `ProfileBar.STARTER_DECK_DIR` reads `s25_starter_decks/`
instead — the same folder `GuildSelectController` already used, and the same deck contents a
new profile was granted before.

## Tutorial mode — Icons 101

Five scripted teaching matches on the Campaign bounty board, each one lesson about one slice of
the game. The content lives in ONE place — **`TutorialLevels`**
(`icons_tcg/scripts/tutorial/tutorial_levels.gd`): per lesson, its poster identity (label, blurb,
guild, fixed poster face), its trainer deck path, its AI constraints, and its full popup hint
script (trigger + title + body + demo). Editing or adding a lesson is editing that registry (plus
its deck `.tres`); nothing else needs to know.

### The board page

`CampaignMainController.SEASONS[0]` is the Tutorial page (`"tutorial": true`), sitting to the
LEFT of "Season 25 - The Younger Scrolls". It is deliberately **not the landing page**:
`_default_page_index()` opens the board on the first non-tutorial page, so the tutorial is one
**Q** press away (the Q hint on the landing page is the affordance) and never in a returning
player's way. `_fill_tutorial_tiers` fields one poster per lesson in the standard five-poster
layout — guild-coloured (the guild the lesson teaches), title band + fixed deck-preview face +
blurb, with a "LESSON N" / green "✓ COMPLETE" line where the bounty posters print rewards. Every
lesson is always playable: no locks, no season gating beyond S25, no bounty track. Pressing a
poster emits the ordinary `tier_selected` with the lesson id (`"tutorial_1"` … `"tutorial_5"`),
multiplier 0.0 and the lesson's fixed deck; `TCGMainController._launch_tutorial` handles those
ids ahead of the campaign flow.

### The lessons

| # | Poster | Guild | Teaches |
|---|--------|-------|---------|
| 1 | Basics | Imperial Legion | SP + spawning, attacking, striking the player square, **stances**, **gear** (armor/shield/amulet) and **potions** (trainer capped at 2 minion spawns/turn) |
| 2 | Elements | Mages Guild | element stacks, waves of FIRE (Firestorm) → FROST (Blizzard) → STORM (Thunderstorm), **resistance vs immunity**, **healing / overheal / overshield** |
| 3 | Speed & Bleed | Trashfighters | poison, Scraphopper burrows, the Deer Herd's HP-as-damage growth, SPD multi-attacks, counterdamage, **weapons** (attack type + element, ranged past parry), MOMENTUM, **spacing** |
| 4 | Stun & Aura | Bards College | **the four shapes a SPECIAL comes in** (buff / single / splash / AoE), HEX, the stun scrolls (Ring Toss / Tangled Silks / Lullaby), the Icon Minstrels' VALOR/INSPIRE/MENDING auras |
| 5 | Steal & Loot | Shadow Legion | sanguine bleed, undead rules, the gear-theft family, SHRED, DIRECT assassins, Assassinate, Blight Spores SP denial, Necromancy, **dodge** |

**A lesson's trainer deck is what makes its hints reachable.** A hint whose trigger nothing in its
own deck can raise is a hint the player never sees, and nothing at run time would ever say so — so
the deck carries the cards the lesson needs (Basics holds Imperial gear and a potion; Elements holds
Arcane Barrier for resistance and Heal Mage Misha for healing; Speed & Bleed holds Trashfighter
weapons; Stun & Aura holds Fire Dance so all four special shapes appear). `verify_tutorial.tscn`
checks that coupling statically per hint — see the regression gate below.

### Scripted matches (the engine flags)

A tutorial match is a real match with three additive `TCGMatchManager` knobs, all inert by
default so every non-tutorial path — single-player, LAN, and the headless simulator — is
byte-for-byte unchanged (verified: a seeded sim selftest is bit-identical around these edits):

- **`scripted_opponent_deck`** — the trainer's deck is played in its **authored order** (loaded
  reversed, because `draw_cards()` pops from the back) and keeps its opening hand (no AI
  mulligan, which would shuffle returns back in). A tutorial deck therefore reads top-to-bottom
  as its waves — fire block, then frost block, then storm block. Tutorial decks deliberately
  ignore the standard deck limits (size/copies/Icons); `DeckDefinition.validate()` only gates the
  player-facing builder, never an AI deck.
- **`ai_max_spawns_per_turn`** — plan entries past the cap are skipped in `_run_ai_play_phase`
  (opponent seat only). Basics sets 2; every other lesson is uncapped (-1).
- **`action_gate` + `action_gate_released`** — an optional Callable awaited between AI actions
  (`_await_action_gate()`, checked at the top of the play-action loop and the combat while-loop).
  While a hint popup is up the gate holds, freezing the AI **between** actions — the current
  action always resolves fully — without pausing the scene tree (SceneTreeTimers ignore pause,
  so tree-pausing cannot stop an AI turn). Invalid Callable = no gate.

The trainer's identity square is pinned to **`TutorialLevels.AI_HP` (20)** by
`CardBattleController.setup_match` (the player keeps 100), and `battle.tutorial_level` must be
assigned **before** `setup_match` — it decides the scripted-deck flags, which must exist before
the decks are shuffled. `TCGMainController._start_battle` passes it via the match config's
`"tutorial_level"` key.

### Hints (TutorialDirector → TutorialPopup → TutorialDemoBoard)

`TutorialDirector` (a per-battle Node, built only for tutorial matches) listens to the live match
signals and fires each hint the FIRST time its trigger occurs — so an explainer always lands at
the moment the mechanic actually appears, whatever exact line the AI plays. Trigger vocabulary
(`when.type`): `match_start`, `player_ready_attack`, `enemy_board_empty`, `enemy_spawn`,
`element_applied`, `special_played` (omit `cards` for the first special of any kind),
`stance_change` (optional `side` / `stance` filters), `parry` (AI defender punishing the player's
attacker only), `stun` (creature_stunned, or the listed stun specials — Lullaby stuns inside the
resolver with no engine emission), `momentum`, `multi_attack` (an AI creature's second strike in
one turn), `gear_equipped` (optional `gear` slot filter: `weapon` / `shield` / `armor` / `amulet` /
`potion`), `splash`, `dodge`, `resisted`, `heal`.

The last four are read off results rather than off dedicated signals — the damage pipeline reports
`dodged` / `resisted` / `immune` / `healed` in the dictionary `attack_resolved` carries, and a
healing SPECIAL reports `total_healed` on `special_played`, so those are the only honest places to
watch. `resisted` deliberately covers IMMUNE as well: they are the same question asked twice, and
firing separately would mean whichever landed first silenced the other.

**Several hints may share one trigger.** `_fire_matching` queues every unfired match in script
order, so a follow-up hint is hung off the same event as the hint it answers — Spacing rides the
same MOMENTUM chain that fires the Momentum hint, and the player reads what just hit them, then the
counter to it. Hints queue and show one at a time; the AI gate holds until the whole chain is read.

`TutorialPopup` is the full-screen modal (same grammar as the battle's other popups: full-rect
catcher, centred MenuStyle panel, Escape/backdrop/CONTINUE dismiss, z 150 — above the hand and
hover preview, below the post-game screen). Body copy is coloured at render time by
`CardTextMarkup` (element words, stat tokens) and `{MELEE}`/`{RANGED}`/`{SPELL}` expand to the
card badges' attack-type glyphs on a light chip. Fonts run through `UITouch.font_px` at
phone-readable bases.

`TutorialDemoBoard` is the popup's looping demonstration: **ranks of five real `CardSlot`s** loaded
with real `TCGCardInstance`s and driven through the hint's step list — attacks draw real `AttackArrowsOverlay` tracers (shape
AUTO, so melee/ranged/spell keep their silhouettes) with `FloatingCombatText` numbers, and
stacks/stance/stun/HP mutations repaint through `CardSlot.update_display`, so the demo IS the
board's own rendering, looping like an animated gif. The instances belong to no match; when the
steps run out the scenario rebuilds and loops. One ordering rule: the board must be **in the
tree before it is populated** (a CardSlot builds its internals in `_ready`), which is why the
popup parents it before calling `setup()`.

It comes in **two shapes**, chosen by whether the scenario sets `enemy_face`:

- **Two ranks** — enemy row over ally row (`"e0".."e4"` / `"a0".."a4"`). The default.
- **Three ranks** — enemy BACK row over enemy FRONT row over ally row, which is the real board read
  outward from the player: your line, their line, and behind it the backline you are trying to
  reach. The enemy identity square sits in the **centre cell of the back rank**, exactly where the
  real board puts it, and is a real `IdentitySquare` carrying the trainer's guild colours and
  profile picture (`face_guild` / `face_profile` / `face_hp` / `face_max_hp` / `face_name`). Back-rank
  slots are `"b0","b1","b3","b4"`; the square itself is addressed `"eface"`. This is what the "strike
  the player" lesson is asking the player to look at, so it has to look like the thing — the old
  shape hung a red "TRAINER" tile off the right-hand end of the enemy row, which is nowhere on the
  real board.

The `highlight` step paints a slot the way the live board does while the player is choosing:
`kind: "selected"` is the pale-yellow ring a clicked attacker wears, `"valid_target"` the red ring on
what it may hit, `"attackable"` the slot's own indicator. `kind: "none"` clears one slot and a
`highlight` step with **no `at`** clears every slot at once — which is what lets a round-robin script
hand the selection from one attacker to the next. The Basics attack demo uses exactly that: three
separate attackers taking one swing each through a full click-cycle (pick up, aim, strike, put
down), because one creature swinging three times with nothing between the blows read as "attacking
is automatic".

### The Help reader (HelpMenu)

The hint script is also readable on demand, without waiting for a lesson to trigger it:
**`HelpMenu`** (`icons_tcg/ui/help_menu.gd`) flattens `TutorialLevels` into one page per hint, in
authored order, and renders each through the same pieces the live popup uses —
`TutorialPopup.render_body` (now a public static, so element words, stat tokens and the
`{MELEE}`/`{RANGED}`/`{SPELL}` glyphs are painted identically) over the hint's own looping
`TutorialDemoBoard`. **It is a second READER over the registry, never a second copy of it**: add a
hint to a lesson and it appears here with no other edit.

Layout is a collapsible `CollapsiblePanel` table of contents on the left (every page as a row,
grouped under its lesson), the page on the right, and a footer with ◀ PREV / ▶ NEXT, the position
counter and BACK. LEFT and RIGHT arrow keys page the whole script — **clamped, not wrapped**, since
this is an ordered course and silently looping the last page to the first would lose the reader
their place. Every control takes `FOCUS_NONE` so Godot's focus walker cannot eat the arrows.

**Escape is taken in `_input`, not `_unhandled_input`** — the same seam `MiniGameSettingsPopup`
sits on, and for the same reason: the match screen underneath reads Escape in its own `_input`
(`CardBattleController._handle_escape`), where an open pause menu is the first thing it closes, so a
reader opened from that pause menu would otherwise dismiss the menu behind it instead of itself.
`PauseOverlay` additionally ignores Escape while it is holding a reader open, which is what survives
if that ordering ever shifts.

Two entry points, needing different parenting:

| From | How |
|---|---|
| Player Profile → **Settings**, between ABOUT and PROFILE MANAGER | plain `add_child`, exactly like `AboutScreen` |
| The in-match pause menu, between **Settings** and **Quit** | `HelpMenu.open_for(host)` — onto the host's viewport at `HelpMenu.OVERLAY_Z_INDEX` (1000), above the pause menu's 500 |

The pause menu offers Help only for a mini-game that HAS a reader: `PauseOverlay.HELP_MENU_PATHS`
maps game id → script path (`tcg` only, so far), and a context with no entry hides the button rather
than opening an empty screen. The path is referenced as a **string, not a class name**, for the same
reason as `OBJECT_EDITOR_PATH` — that overlay is shared by five mini-game play screens and must not
hard-depend on any one layer's code.

**Regression gate**: `godot --headless tools/verify_help_menu.tscn`.

### Completion, rewards, achievement

A tutorial match sits outside the CAMPAIGN economy. It records **no campaign win and no campaign
loss** either way — which is precisely what keeps **First Blood** (and every faction-win
achievement) a campaign achievement rather than something a trainer hands out; it advances no
bounty tier; a defeat is charged no loss penalty (forfeiting one is also the one forfeit that does
NOT break the win streak); and the post-game **reels never spin** (`is_campaign_mode` stays false,
and `_show_post_game` withholds the trainer's cards on top of that — either alone is one refactor
away from paying a card for reading a tooltip). It still feeds the lifetime match stats.

It does **pay**: a flat `TutorialLevels.COMPLETION_DOUBLOONS` (5) on a win, returned from
`_award_match_doubloons` so the results screen shows it like any other purse, and advertised on the
poster where a bounty prints its payout range. Flat rather than rolled-and-multiplied on purpose —
a lesson is not a bounty, its trainer deck is a teaching script, and a payout that scaled with the
beating you gave a tutorial would be the best doubloon rate in the game. Winning calls
`StatsMgr.record_tutorial_completed(level_id)` (per-profile, serialized into `stats.json` and
save slots, cleared by `reset_for_new_profile`); the posters read `is_tutorial_completed` and
flip to ✓ live off `stats_changed`. Completing all five unlocks the **Icons 101** achievement —
`AchievementMgr` compares `get_completed_tutorial_count()` against its local
`TUTORIAL_LEVEL_COUNT` const (an autoload must not reference the `TutorialLevels` class_name —
see that constant's comment — so the count is mirrored as a literal; keep the two in step).

**Regression gate**: `godot --headless tools/verify_tutorial.tscn` — checks the registry (every
deck/demo/trigger card id resolves, every trigger/step/gear-slot name known, **every demo step
address exists in that scenario's shape**, and **every hint's trigger is raisable by its own
lesson's trainer deck**), builds a popup for every hint and force-executes every demo step, drives
the campaign board (tutorial page first, landing page second, five posters, correct `tier_selected`
emission), runs Basics through the real battle scene (unshuffled hand order, 20 HP pin, gate
hold/release, the 2-spawn cap across one full trainer turn), and drives the real reward path to
prove a lesson pays its flat purse, charges nothing on a loss and moves no campaign counter. The
economy section is the only one that writes: it snapshots and restores the live profile, so running
the gate never quietly credits a dev's own save. Run it after touching TutorialLevels, the tutorial
scripts, the trainer decks, or the campaign board.

## S26 Pillars, DISABLE_GEAR and OVERSHIELD_ON_GEAR_BREAK (the S26 card wave)

Authored 2026-08-30. The wave gave every S26 guild the same three-pillar shape S25 has, filled in
the classes the season had never printed, and added the one genuinely new mechanic of the set.

**What the season looked like before it.** The seven guilds shipped 125 cards between them — Icons,
some minions, two guilds' worth of gear, and **zero Specials** — while the 42 S26 deck files
referenced a 251-card universe. 126 of those ids had no card file, so every S26 deck except the
Redfang starter silently dropped cards at load (Black Banner's Common deck resolved 2 of 40).
`SpecialResolver`, meanwhile, already implemented all 53 planned S26 special effects: the effects
existed, the cards did not.

### The pillar tables

`Constants.MINION_PILLARS` now covers all thirteen authored guilds. **A pillar may hold more than
one COMMON/ODD pair** — the wave authors exactly one pair per pillar, but Redfang, Crescent and the
Sirens already shipped wider benches and squeezing those into two ids each would have meant deleting
playable bodies to fit a table. `MinionPillarBars` and `DeckPillarStrip` both iterate the arrays at
any length and sort by rarity themselves, so the wider pillars cost nothing.

| Guild | Pillars | Mechanic per pillar |
|---|---|---|
| Redfang Armada | Bleeder · Blitzer · Parasite | SANGUINE stacks · HASTE + speed · LIFESTEAL + BLOODLUST |
| Crescent Academy | Offense · Defense · Control | FIRE/STORM/FROST · PHYSICAL/MAGIC/SHD · POISON/HEX/SHRED/SANGUINE |
| ScrapHaulers | Salvager · Rustcutter · Scrapper | RECYCLE + OVERSHIELD_ON_GEAR_BREAK · POISON + SHRED · SHRED + DISABLE_GEAR |
| Motley Flotilla | Flamesurf · Entertainer · Musician | FIRE + AUTO_BRACE · DODGE · HEX + INSPIRE |
| Gilded Galleon | Chef · Rum Runner · Baker | DOUBLE_HEALING + fire RESIST · ANTIDOTE + FIRE + HASTE · ATTACK_EQUALS_HALF_HP |
| Painted Sirens | Tidecaller · Colorshifter · Bloodfin | HASTE + RESIST · RESIST_LAST_ELEMENT + COPY_ELEMENT_ON_HIT · SANGUINE + LIFESTEAL (undead) |
| Black Banner | Merc · Sea Witch · Pirate | BOUNTY_HUNTER · HEX + HEAL_ON_DMG · LOOT/PICKPOCKET/RECYCLE |

Icons sort into the same pillars, but **pillar membership for an Icon is a design mapping, not a
schema field** — `MINION_PILLARS` is the twenty-slot minion chassis and nothing else. What ties an
Icon to a pillar is its subclass's class ability, which is why the Scrap Captains had to change
subclass to join the Scrapper pillar (see below).

### PICKPOCKET — steal gear by attacking while braced

**Changed in 0.6.0.** `PICKPOCKET` fires when its carrier **ATTACKS while in DEFENSE stance**: a 50%
chance (`Constants.PICKPOCKET_STEAL_CHANCE`) to lift one random equipped gear off the creature it
hit, into the thief's controller's hand. Resolved in `TCGMatchManager._resolve_pickpocket`.

It used to be the mirror image — a reaction that robbed whoever struck a braced thief. That shape
never paid, because a reaction is worth only what the OPPONENT elects to walk into: a board of
bandits the enemy declined to attack did nothing, and the keyword paid its carrier most reliably
when it was already losing the exchange. Attacking from DEFENSE keeps the cost (the swing lands at
the defensive ability's lower numbers) while handing the thief the decision.

The `attacker.stance == DEFENSE` test is written explicitly rather than left to the stance-aware
keyword lookup, because two carriers are not stance-gated by their slot: Luna Starpaw carries it on
her **passive**, and the Lockpick Set grants it as **gear** — both live in either stance.

### DISABLE_GEAR — destroy gear instead of stealing it

**Changed in 0.6.0.** `DISABLE_GEAR` is `LOOT`'s demolition twin in destination — where LOOT moves a
victim's gear into the killer's HAND, DISABLE_GEAR moves it into the victim's GRAVEYARD — but no longer
in trigger. It fires **on every connecting hit**, destroys up to its authored `keyword_value` pieces
(default one), at **100%**, and the **attacker's explicit choice is destroyed first**.

That is deliberately not LOOT's shape. LOOT is a per-piece roll on a KILL, which makes it a bonus on
an exchange you already won; DISABLE_GEAR is the whole reason to swing, so it had to be something the
attacker can plan a turn around. `DISABLE_DESTROY_CHANCE` is retired.

- **Creature keyword** — `TCGMatchManager._resolve_disable`, at step 14b-bis of `_resolve_attack`.
  Running on the hit rather than the kill is also what keeps "DISABLE_GEAR before LOOT" true: the piece is
  still equipped when a lethal hit reaches step 15, so the scrapper wrecks its authored count and a looter
  on the same body pockets whatever survived.
- **Whose choice** — `TCGCardInstance.disable_gear_choice` is honoured when a human sets it before
  committing the swing. Everything that does not choose (the AI, the simulator, a relayed
  multiplayer attack, a mod) falls through to `_pick_disable_gear`, which takes the highest-value
  piece: stat grants ×2, +4 for carrying any keyword, spawn cost as the tie-break. It is a fixed
  engine policy on purpose — no personality or difficulty tier in the loop — so every path wrecks
  the piece the card text promises.
- **Special** — `SpecialResolver._disable_gear` ("Scrap the Rig") did NOT change: it keeps its own
  100/50/10 ladder. A Special pays spawn points for reach across a whole rig; the keyword pays a
  creature's turn for one piece. Three things the steal path does that it deliberately does not:
  flip gear ownership, consult the hand cap, and report a discard.

Every destruction routes through `TCGMatchManager.destroy_gear()`, the single chokepoint, which
strips the piece, graveyards it, emits `gear_disabled`, and pays OVERSHIELD_ON_GEAR_BREAK. The special is the one
exception to the chokepoint: the resolver is static and cannot reach the signals, so it records
`disabled_gear_names` (plus `disabled_gear_owners`, so the destroyed-gear stat can be attributed)
and `_resolve_special_play` pays out and emits from there.

`destroy_gear()` also records the **destroyed-gear stat** (`TCGMatchStats.gear_destroyed_*`), which
counts all three ways a piece is wrecked — a DISABLE_GEAR, a DISPEL, and gear worn by a slain creature —
attributed to the side that LOST it. Steals are excluded: the card survives in someone's hand. It
feeds the Player Profile's "Gear wrecked" row and the **Trash Collector** achievement (1000 pieces).

### OVERSHIELD_ON_GEAR_BREAK — OVERSHIELD_ON_DEATH, counting wrecks instead of corpses

`OVERSHIELD_ON_GEAR_BREAK` grants +1 **overshield** to every living carrier on the board each time a piece of
gear is destroyed, whoever owned it and whoever broke it. It is `OVERSHIELD_ON_DEATH` with the trigger
swapped, and it uses the same `add_overshield` grant for the same reason (a raised maximum would be
refilled every upkeep and grow without bound; an overshield erodes and is never regenerated).

It is scoped to **destruction**, not to every gear that leaves play. Gear graveyarded because its
holder died would fire this on any board wipe — that is OVERSHIELD_ON_DEATH's job, and it would pay a
Salvager twice for one death.

Together the two keywords close the guild loop that is the whole point of the ScrapHaulers:
**Scrappers DISABLE_GEAR the rig → the wreckage lands in a graveyard → Salvagers grow armour off it
(OVERSHIELD_ON_GEAR_BREAK) and RECYCLE it back out.**

### Subclass moves the wave required

The "one subclass = one class ability" rule means a pillar move IS a class-ability move:

- **Scrap Capt. Julia / Maddi / Moose**: Salvager → **Scrapper**, class ability REUSE/RECYCLE →
  **DISABLE_GEAR**. The Scrapper pillar had no Icons at all before this.
- **Scrap Capt. Katie → Rust Capt. Katie** (`s26_sh_rust_capt_katie`): Salvager → **Rustcutter**,
  class ability → POISON_BLADES. Her poison decomposition run already pre-figured the pillar.
- **Engineer Seth**: his class ability's text promised RECYCLE while its keyword was REGENERATE, so
  the Salvager line's graveyard reach never actually worked on him. RECYCLE is now the class
  ability; REGENERATE moved to the defense ability it was always describing.
- **Prof. Mik**: FROST → **PHYSICAL**, HP 5 → 6, and she anchors the Defense pillar (her BROADCAST
  broadcast was already +1 SHD). Knock-on: **FROST loses its professor.** The Frost Scholar keeps
  the element alive at minion tier; a frost chair is open for the next character batch.
- **Every Stinger → Bloodfin** (`s26_ps_bloodfin_*`, plus `s26_ps_venomtide_bloodfin` and
  `s26_ps_gloomreef_whisperer`): the Sharks pillar. Now **UNDEAD**, class ability LIFESTEAL —
  the only way a Bloodfin heals — with the shared "Bell Fold" defence bleeding melee attackers in
  SANGUINE. Each Bloodfin keeps its own attack element, so the six-element spread survives the move.
  The old id typo `s26_ps_venomtide_singer` was corrected on the way past.

### Gear: one of each type, up to eight, with one named exception

Every guild prints at least one Weapon, Shield, Armor, Amulet and Potion, capped at 8, with the
surplus spent on the guild's identity type — Sirens tattoos, Black Banner contracts and cursed
trinkets, Redfang weapons. **Crescent Academy is the exception and prints potions only**: seven of
them, no weapon, shield, armour or amulet. That is the guild's gimmick, not an oversight.

Two gear conventions worth knowing before authoring more:

- **The CARD's stat fields are the grant.** `_apply_gear_stat_bonuses` adds `attack`/`defense`/
  `hp`/`speed` off the CardDefinition; the gear ability's `damage_modifier`/`shield_modifier` are
  display mirrors and are NOT added. (`health_modifier` is the one exception — it stacks on top.)
- **A POISON-element gear ability with `damage_modifier > 0` poisons its own wearer**, and a
  `MAX_HEAL` one heals on equip. Leave `damage_modifier` at 0 on any POISON gear that is not meant
  to do that.

### Specials: 2 shared + 2 per pillar

All 56 S26 Special cards exist, laid onto §4b's locked 4 ODD / 3 RARE / 1 EXOTIC standard: the two
shared slots are one ODD utility and the guild's EXOTIC capstone, and each pillar takes one ODD
(repeatable at 3 copies) and one RARE (singleton). Their `SPECIAL_PREVIEW` mirrors are restored —
44 of the 56, since a card is mirrored only when its whole effect is ONE previewable number. The
structural specials (steal, DISABLE_GEAR, resurrect), the stuns, and the vampire drains are deliberately
unmirrored; a drain does two things at once and half a card is worse than none.

## S26 Vampirates Named Roster

S26 ships **two layers** of creature card. The original set is *archetypal* — the chair, not the person
("Professor of Voltaics", "Corsair Initiate", "Salvager"). On top of it sits the **named roster**: the
43 Crimson Cove characters from the Vampirates character bible, each an individual with a name, a guild
and (where the lore exists) a mechanic drawn from their own story. Both layers coexist; the archetypes
remain the commons that fill a deck out.

**Guild naming.** The wrath guild is the **Redfang Armada** everywhere — `GuildFaction.REDFANG_ARMADA`,
`shared/data/cards/s26/redfang_armada/`, the `s26_ra_` id prefix, `assets/card_art/s26/ra_*.png`, and
the `redfang_armada*.tres` deck files. It was renamed wholesale from the old "Crimson Armada" to match
the bible; no `CRIMSON_ARMADA` / `cra_` reference survives. Note the deck-file name is load-bearing:
`GuildSelectController._get_starter_deck` derives it from the enum key
(`s26_starter_decks/<guild key lowercased>_starter.tres`), so the enum member and that filename must
always agree. The card ids "Crimson Fang", "Crimson Flintlock" and "Crimson Tithe" keep their names —
crimson is the guild's colour, not its name.

The one remaining bible/game divergence is **Gilded Galleon** ↔ `GILDED_GALLEY` (`gilded_galley` /
`s26_gg_`), left as-is.

**Conventions for the batch:**

- **Ids** are `s26_<guild>_<snake_case of the display name>` — `s26_ra_blood_capt_cyd`,
  `s26_ca_prof_khloe`, `s26_bb_slayer_jenna`. The bible's rank prefixes (**Prof.**, **Blood Capt.**,
  **Scrap Capt.**, **Chef Capt.**) are part of the card name and the id, so the four different kinds of
  "Captain" never collide.
- **`subclass`** follows each guild's own existing habit, not one global rule: Redfang Armada and
  Scraphaulers use the ROLE ("Captain", "Blacksmith", "Salvager"), Crescent Academy uses the CHAIR
  ("Professor of Electricity"), and Painted Sirens / Gilded Galley / Motley Flotilla / Black Banner use
  the character's own name.
- **Species → `living_type`:** Vampire → `UNDEAD`, Human and Siren → `LIVING`. The mixed-composition
  guilds (Scraphaulers, Motley Flotilla, Black Banner) therefore carry both, which is new for them —
  heal and poison immunity now split within a guild deck.
- **Rarity** is assigned from the bible's own structure: guild head or boss-tier outsider → EXOTIC
  (`Scrap Capt. Julia`, `Jenna, The Blade`), a character with a written bio (`status: canon`) → RARE,
  a stub with a titled specialist role → ODD, rank-and-file stub → COMMON.
- **Stats** are slotted into each guild's measured per-rarity band rather than invented, so nothing
  lands off its guild's power curve. Effective attack is `attack + attack_ability.damage_modifier`
  (ATTACK stance only) — read both columns together when comparing cards.
- **Art** follows the standard convention: `assets/card_art/s26/<id without the s26_ prefix>.png`, e.g.
  `assets/card_art/s26/bb_slayer_jenna.png`. None of the 43 ship art yet, so they render the
  guild-coloured fallback and warn once each at load.

**The archetype Icons they replaced were deleted.** The original S26 Icon roster was AI-generated
placeholder art with no images ever authored, so all of it was removed: **53 Icon cards**, leaving only
the three that had art (Headmistress Mara, Blood Empress Rachel, The Muse Hannah) plus two kept by
name — **Big Daddy GHØT** and **Chef Admiral Tony**. S26 went from 269 to 216 cards and from 86 Icons
to 33. Every S26 Icon that remains is either art-backed or a named-roster character.

Deleting them would have punched holes in 43 bounty/starter decks, which are all exactly **40 cards**,
so each removed Icon was **substituted, not dropped** — replaced in place by a surviving Icon of the
same guild at the nearest rarity, preferring one not already in that deck. Deck sizes and guild
identity are unchanged; the new roster now actually plays in the AI decks.

Two consequences of that substitution worth knowing:

- **S26 has no COMMON Icons any more.** The named roster's commons are all rank-and-file *Minions* by
  design, so the Common-tier bounty decks now field ODD (or, for Painted Sirens and Scraphaulers, RARE)
  Icons instead of COMMON ones — a small power bump at the easiest tier. Authoring a COMMON Icon per
  guild is the fix if that matters.
- **Small survivor pools force some duplicate Icons.** Black Banner and Painted Sirens are down to
  three Icons each, so their 5-Icon Exotic/Tournament decks repeat one. `DeckDefinition` is just an
  ordered id list, so this is legal — but those two guilds are the first place to spend new Icon art.
  Relatedly, Black Banner and Motley Flotilla now have no RARE Icon at all, so their Rare bounty
  posters take `get_profile_card_id`'s Icon fallback instead of an exact rarity match. Graceful, not a
  crash — the poster just shows an ODD Icon.

**Dual affiliation is modelled with COMPANION.** The bible cross-links two characters who hold a chair
in one guild and a berth in another; each gets its own card in its own guild, and the pair is wired
together with the data-driven `COMPANION` keyword (passive ability + `companion_partner_ids`) so playing
both gives each +2 DMG:

- `s26_ca_prof_katie` ↔ `s26_sh_scrap_capt_katie` (Poison chair ↔ salvage science vessel)
- `s26_ca_prof_jerren` ↔ `s26_mf_flamesurfer_jerren` (Fire chair ↔ Flotilla flamesurfer)

The bible's other relationships use the same mechanism: `Chef Capt. Evan` ↔ `Sea Witch Jenny` and
`Scrap Capt. Julia` ↔ `Scrap Capt. Maddi` (partners, reciprocal), `Scrap Capt. Moose` ↔ `Prof. Khloe`
(he recruited her, reciprocal). `Prof. Katie` → `Blood Capt. Cyd` is deliberately **one-way**: COMPANION
is directional (only the creature carrying the keyword is buffed), and the friendship is her story hook,
not his.

**No new card for Rachel — the existing one was renamed instead.** The bible lists *Blood Empress
Rachel* as the Redfang guild head, but she was already in the game twice: as the S26 Armada Exotic Icon
and as the S25 `il_empress_rachel`. Rather than mint a third Rachel, the S26 card was renamed in place
to match the bible: `s26_cra_warlord_rachel` → **`s26_ra_blood_empress_rachel`**, "Warlady Rachel" →
"Blood Empress Rachel", `subclass` "Warlord" → "Blood Empress", her passive ability "Warlord's Banner" →
"Blood Empress's Banner", her three art files (base + `beach` + `halloween` variants) renamed to match
the id, and the Armada's Exotic + Tournament bounty decks repointed (their `deck_name` "Warlord's
Wrath" → "Blood Empress's Wrath"). Stats, keywords and abilities are untouched. **The S25
`il_empress_rachel` is a separate character card and was deliberately left alone.**

Two knock-on notes: the id change means an existing save's copy of the old card no longer resolves
(there is no card-id alias table), and `s26_ra_warlords_standard` ("Warlord's Standard") keeps its
name — it is the Armada's battle standard, a distinct GEAR card, not Rachel's title.

### Painted Sirens subclasses (Tidecaller / Painter / Colorshifter / Venomsinger / Stinger)

The Cove's Icons are grouped by **what they do to the water**, and — per the "one subclass = one class
ability" rule from the subclass audit — every Icon in a subclass carries the *same* passive ability. Only
the ATTACK ability (its element and its name) distinguishes one character from another:

| Subclass | Passive ability | Keywords | Chassis (RARE) |
|---|---|---|---|
| Tidecaller | "Haste" (HASTE) + shared "Salt Scale" DEF (RESIST 50% MAGIC) | HASTE, RESIST | 2/2/1/2 |
| Painter | flavor-only (each Painter's own role in the studio) + "+1 Shield to self" DEF | — | 3/3/1/3 or 6/2/2/2 |
| Stinger | "Sting" (PIP_MELEE, POISON) + "Bell Fold" DEF (+1 Shield) | PIP_MELEE | 5/2/2/2 |

**Stinger** is the newest subclass — the Cove's bell-sirens, a contact strain that punishes whoever
closes on them. Their passive ability puts `PIP_MELEE` (element POISON) on every Stinger, so a
melee attacker takes a poison pip on the way in — one stack, unconditionally, with **no reflected
damage** (`TCGMatchManager` step 14). It
sits on the **class** ability rather than the defense ability deliberately: `has_keyword()` and
`find_ability_with_keyword()` are both stance-independent, so the sting is live in ATTACK stance too.
Their own attacks are MELEE (`attack_type` 0) — unlike the RANGED Tidecallers and Painters — which is
what puts them in contact range in the first place.

The Stingers each claim a different one of the seven `Constants.STACKING_ELEMENTS`: Mara FIRE · Julia
STORM · Jen FROST · Cam POISON · Cyd SANGUINE · Maddi SHRED. Each attacks at `elemental_chance` 100, so
each applies its own pip while the shared sting always answers in poison.

**HEX is the open berth.** The subclass used to cover all seven elements exactly once — `Stinger Eddie`
held HEX — but that card was **deleted outright** (not renamed, not substituted), so the set is six of
seven today. Nothing outside the card file referenced `s26_ps_stinger_eddie`, so no deck needed
repointing; as with every id change in this doc, an existing save's copy of the id no longer resolves.
Authoring a HEX Stinger is what closes the set again.

**Cross-guild name reuse is the norm here, not a collision.** A Cove Icon named for a character who
already holds a berth elsewhere (Stinger Julia ↔ `s26_sh_scrap_capt_julia`, Tidecaller Ruby ↔
`s26_mf_flamesurfer_ruby`, Painter Tony ↔ `s26_gg_chef_admiral_tony`, Tidecaller Jemma ↔
`s26_bb_captain_jemma`) is a separate card in a separate guild, exactly like `s26_bb_pirate_ram`. Wire
a pair together with `COMPANION` only when the bible calls for a dual affiliation; none of these do
yet.

**Ram moved Tidecaller → Painter.** `s26_ps_tidecaller_ram` was renamed to **`s26_ps_painter_ram`**
("Tidecaller Ram" → "Painter Ram") and re-kitted into the Painter chassis, because a subclass move is
necessarily a passive-ability move: he traded HASTE/RESIST and his STORM call for the Painter's MAGIC
brush and shield coat. Nothing outside the card file referenced the old id, so no deck needed
repointing — but as with Rachel, an existing save's copy of the old id no longer resolves.

### Black Banner subclasses (Pirate / Surgeon)

Black Banner's rank-and-file Icons were all one subclass, **Pirate**, sharing the passive ability "Loot"
(`RECYCLE` — spend a turn to pull a GEAR card from either graveyard back to hand). The crew that boards
ships picks the wrecks over afterwards. (The guild's other subclasses — Cutpurse, Merc, Witch, Beast —
are unaffected by everything below.)

| Subclass | Passive ability | Members |
|---|---|---|
| Pirate | "Loot" (RECYCLE) | Chris, Kim, Mikey, Ram, Sophia, Contraband Runner, Deep Diver, Shadow Broker, Trader Teegan |
| Surgeon | "Ship's Surgeon" (REGENERATE) | Dr Misha |

**Dr Misha is the Banner's healer** (`s26_bb_dr_misha`, RARE Icon, 6/2/2/1, Living). She is modelled on
the S25 `mg_heal_mage_misha`: the same "Grand Healing" SPELL attack at `element` HEAL and the same
"Barrier" defense (+2 Shield, `RESIST` 50% vs magic). Two deliberate differences from the Mages Guild
card: the RESIST amount is authored as `keyword_value = 50` (the canonical 0-100 field) rather than the
deprecated `resist_percent` float, and her passive ability is a new one-member subclass, **Surgeon** —
"Ship's Surgeon" (`REGENERATE`) — instead of ATTACK_PER_MAGE, so the one-subclass-one-passive-ability rule
holds without touching any existing Banner subclass. Being a HEAL-element attacker she never auto-swings
at the face, heals Living allies for 2, and burns Undead for 150% (the `HealEffMatrix` path, not a
per-card rule).

**The Rum Runners moved Black Banner → Gilded Galley.** The three smugglers left the Banner wholesale:
`s26_bb_rum_runner_neal` / `_matt` / `_ram` → **`s26_gg_rum_runner_neal` / `_matt` / `_ram`**, with
`faction` `BLACK_BANNER` → `GILDED_GALLEY` and the files relocated to
`shared/data/cards/s26/gilded_galley/`. **Rum Runner** stays one subclass with one passive ability —
"Running the Blockade" (`HASTE`, attack the turn they spawn) — it just hangs off the Galley now: the
crew that hauls contraband under fire is the same crew that runs drinks out of the galley. Card names,
stats, keywords, ATTACK/DEFENSE abilities and models are untouched; only Matt's and Ram's flavor changed
("New to the Banner" → "New to the Galley"), since it named the guild they left. Nothing outside the
three card files referenced the old ids, so no deck needed repointing; as with Rachel and Ram, an
existing save's copy of an old id no longer resolves.

`s26_gg_rum_runner_ram` is still a stat/ability clone of Rum Runner Matt — identical chassis, abilities,
keywords and model, differing only in `id`, `card_name` and `creature_tag` — and `s26_bb_pirate_ram`
("Pirate Ram", Loot/RECYCLE) stays in the Banner exactly as it is. The two Rams are now a genuine
cross-guild name reuse rather than one guild carrying two subclasses of the same character, which is the
same pattern the Cove uses; counting `s26_ps_painter_ram` that is three Ram cards across S26.

Note `s26_gg_rum_runner` ("Rum Runner", no forename) is a *different card* from the three above and was
already in the Galley: a Line Cook **MINION** who runs drinks out of the galley, where Neal/Matt/Ram are
Rum Runner **Icons**. Same guild and same words now, but different card class and different subclass —
the ids do not collide.

### Bar Capt. Crissi commands the Rum Runners

`s26_gg_bartender_crissi` → **`s26_gg_bar_capt_crissi`**, "Bartender Crissi" → **"Bar Capt. Crissi"**,
with her flavor rewritten to name the post: she is the Rum Runners' captain, which is what gives the
subclass a head now that it berths in the Galley. Stats, keywords and all three abilities are untouched.

She keeps `subclass` "Barkeep" rather than moving to "Rum Runner", deliberately. A captaincy in this
guild is a rank in the card *name*, not a subclass — exactly like `s26_gg_chef_capt_christian` /
`_evan` / `_liz`, who are all still Chefs. Moving her would be a passive-ability move under the
one-subclass-one-passive-ability rule, and it would cost her "Round on the House" (`REGENERATE`) for the
Rum Runners' "Running the Blockade" (`HASTE`) — a real nerf to a card the rename was only meant to
retitle. Nothing outside her card file referenced the old id.

### Danny D. Orito (Motley Flotilla)

`s26_mf_danny_dorito` → **`s26_mf_danny_d_orito`**, "Danny Dorito" → **"Danny D. Orito"**, plus a full
re-kit of both stance abilities (his passive ability "Never Bombs" and his 7/2/3/1 Bard chassis are
unchanged):

- **ATTACK is now "Cheese Snack"** — a heal. `element` HEAL with `damage_modifier` 2, so it restores 2
  HP to a Living ally, no-ops on Mech, and burns Undead for 150% through the shared `HealEffMatrix`; as
  a HEAL-element creature he also stops auto-swinging at the enemy face. This replaces "Merciless
  Heckle" (STORM + `TAUNT`), so `TAUNT` left the flat `keywords` array with it.
- **DEFENSE is now "Couch Locked"** — `UNTARGETABLE`, replacing "Thick Skin" (+2 Shield). Authored exactly
  like `tf_scraphopper`'s Burrow: the keyword sits on `defense_ability`, so it is stance-gated —
  untargetable while defending, and he surfaces by switching to ATTACK stance. No shield modifier,
  since an untargetable creature has nothing to shield against.

That leaves his `keywords` array empty, which is correct: UNTARGETABLE is stance-gated and he has no
unconditional keyword left. Nothing outside his card file referenced the old id.

> **Keeping it out of the flat array is a style choice, not a mechanical one — but it is the right
> style choice.** `_stance_slots_grant` gives the ATTACK/DEFENSE slots *precedence*: once a slot
> claims a keyword the stance decides, and the flat `keywords` array is not consulted at all. So
> listing UNTARGETABLE in both places is inert as far as combat goes. It is still worth avoiding, because
> the array is what a *reader* — human or code — checks when asking "does this card do this at all",
> and code that checks it first gets the wrong answer. `AIBurrowPlanner.can_release_burrow` did
> exactly that: it bailed on seeing UNTARGETABLE in the flat array, decided the creature could never
> surface, and left every copy underground for the whole match. That single redundant entry on
> `tf_scraphopper` is the entire 30-point Trashfighters Fury collapse in the r061 sweep. Print a
> stance-gated keyword on its slot and nowhere else.

## Sandbox Mode

Sandbox is a **runtime toggle on the normal match**, not a separate scene — `CardBattleController` carries the debug tooling (`sandbox_mode`), off by default. It is enabled by typing `/sandbox` into the combat-log console (see Dev Console below) and can be turned on in any mode **except a multiplayer client** (a guest/spectator viewer); the multiplayer **host** runs a real match, so it's allowed there. Engaging sandbox is gated on Dev Tools being enabled, and it neutralizes the match's rewards/stats for the rest of the match (`_suppress_rewards_for_sandbox` clears `reward_provider` and the campaign/tournament flags) so the dev tool can't farm doubloons or pollute lifetime stats — mirroring the old dedicated Sandbox mode.

While `sandbox_mode` is on, the same UI as quickplay gains Ctrl+Click tools:

- **Empty creature slot** → card browser spawn menu, **filtered to Icons + Minions only** (board slots can't hold Gear or Specials).
- **Occupied creature slot** → creature editor (stats, abilities, keywords, attack types).
- **Your own deck** → add-card-to-hand browser, scoped to all cards.
- **Either graveyard** → the *enriched graveyard viewer*: pick a card, then **Necromancy** (raise as Undead) or **Regrowth** (raise as Living) respawns it onto that graveyard's side of the board (player graveyard → player side, opponent graveyard → opponent side; Icons to the back row, Minions to the front; Gear/Specials can't be raised). Reuses the `ConjureSelectMenu` (`icons_tcg/ui/conjure_select_menu.gd`) in its sandbox mode.
- **Your own identity square** → player-square editor (display name, profile-picture card art, current & max HP). Max HP is stored per-side on `TCGBoardState` (`player_max_hp` / `opponent_max_hp`) so the edit persists across board refreshes.
- **Opponent identity** → AI toggle.

The debug overlays (and their card browsers) are built lazily the first time sandbox is enabled, so an ordinary match never pays their cost. There is no longer a Sandbox button under Mods.

**Popup chrome + layout.** Every framed popup (the sandbox debug menus and the styled confirmation dialogs) shares one look via `MenuStyle.apply_popup_panel()` / `MenuStyle.popup_panel_stylebox()` — a gold border over a translucent near-black fill (the conjure viewer passes an undead-purple border override instead of the gold default). The three card-browser popups (spawn, add-to-hand, player-square editor) are large (≈82%×86% of the viewport) and lay their card browser out as a **left filter column (20%) + card grid (80%)**: `SideFilterLayout.install()` (`icons_tcg/ui/side_filter_layout.gd`) inserts a content HBox, lifts the browser's own filter bar into a narrow scrollable left column, and switches it to a vertical stack (`set_filter_bar_vertical(true)`) — the same side-filter pattern the deck builder uses, so the filter bar no longer eats vertical space across the top.

### Styled confirmation dialogs

`StyledConfirmDialog` (`shared/ui/styled_confirm_dialog.gd`) is a reusable, in-scene confirmation popup that wears the same gold-border / translucent-black chrome instead of the native `ConfirmationDialog` window: a dimmed full-screen catcher behind a centred framed panel with a title, message, and Cancel (neutral) / OK (red exit) buttons. It emits `confirmed` / `canceled`, hides itself on either, focuses the safe Cancel button on `popup()`, and handles its own Escape in `_unhandled_input` (accept_event'd so a host screen's Esc handler doesn't double-fire). It replaces the **exit-match** (`CardBattleController._show_quit_confirmation` / `_show_viewer_quit_confirmation`), **exit-game** (`CyberGirlMenu._show_exit_confirmation`), and **delete-profile** (`PlayerProfileController._confirm_delete_profile`) dialogs. Because it is an in-scene overlay (not a modal Window), `card_battle_controller._is_popup_open()` now also reports it open so SPACE/TAB/ENTER stay blocked behind it; `_handle_escape()` still returns false so the dialog's own `_unhandled_input` cancels it.

### Dev Console (combat-log chat + slash commands)

The expanded combat log pins a chat / command `LineEdit` to its bottom — **always present** now (no
longer gated on Dev Tools). A message with **no leading slash** is posted to the log as a chat line
(`"You: …"`, the `chat` event type); a message that **starts with `/`** is a dev command. Cheats only
*run* while the **Dev Tools** console toggle is on (`DevTools.is_button_visible()`) — otherwise the log
prints a "needs Dev Tools" hint — but chatting always works. This is the slash convention that lets the
one box double as chat and console.

Command routing (`CombatLogController._run_slash_command`): `/clear` wipes the log; any cheat the shared
`DevCheats` registry owns (filtered by the log's `game_context`) runs there and its output lines are
printed back; anything else is emitted via `command_submitted` for the host. `CardBattleController._on_dev_command`
handles the one host-specific Icons & Minions command, `/sandbox` (toggles sandbox mode), and advertises
it in `/help` via the log's `extra_command_help`. Because the field is a focused `LineEdit`, the battle's
hotkeys (`_input`) skip while it holds focus.

**Shared cheats (`DevCheats`, `shared/util/dev_cheats.gd`).** The cheat registry is shared by this
combat-log console *and* the title-screen Dev Console (the `>_` overlay), and filtered by mini-game:
`/help` and `/ilovemoney` work in all three mini-games; `/cardcollector`, `/unlock`, `/achieve`, and
`/opensesame` are Icons & Minions only (and `/help` lists only the commands available under the asking
game). The standalone `DevConsoleController` requires the same leading slash and routes through the same
`DevCheats.run(line, game_context)`.

`/opensesame` is also the **only** route to Season 27 (`StatsMgr.unlock_s27`) — see "Season unlocks".
It additionally flips the S26 cheat flag, short-circuiting the Tournament-tier requirement that
normally opens Season 26.

## Combat Log (shared top bar + syslog format)

`CombatLogController` (`shared/ui/combat_log_controller.gd`) is the **shared in-match top bar + combat
log used by all three mini-games** — Icons & Minions card battles, IconsTD waves, and Empire Icon
skirmishes. It collapses to a thin top bar (log toggle, one-line preview, category filter, and the
always-present **Exit (X)** that asks the host to quit) and expands into a floating overlay log that does
not resize the game beneath it.

Lines follow a syslog-style layout instead of "new turn" banners: every line is prefixed
`[<time>] [<action>]` — a timestamp plus a fine-grained action tag. The timestamp depends on the log's
`time_mode`: **TURN_PHASE** (Icons & Minions) shows `[<turn>:<phase>]` — the game-turn number zero-padded
to two digits and a single-letter phase code (DRAW→**D**, PLAY→**P**, COMBAT→**C**, END→**E**), e.g.
`[02:P] [spawn] You spawned … in front row slot 1`; **ELAPSED** (IconsTD / Empire Icon) shows `[mm:ss]`
of accumulated match time. The host sets `time_mode` (and `game_context`) before `add_child`.

- **Prefix context.** `CombatLogController` captures the prefix at the moment each event is appended (so
  scrolling back never rewrites an old line). In TURN_PHASE mode it holds the live `(_cur_turn,
  _cur_phase)`, pushed via `set_turn_context(turn, phase_letter)` from `CardBattleController._on_turn_started`
  (opens at "D") and `_on_phase_changed` (refines via `_phase_letter`); the LAN spectator/guest path pushes
  it from `apply_snapshot`. In ELAPSED mode the node accumulates match time itself in `_process`.
  `add_event(text, type, action)` builds `[<time>] [<action>]`; pass `""` for the action to omit that tag.
- **Coloured tokens (BBCode).** Two reusable static formatters on `CombatLogController` produce the
  inline colour: `fmt_creature(name, faction)` wraps a card/creature name in its faction's
  `GUILD_FILL_COLORS` colour (lifted via a luminance check so dark factions stay legible), and
  `fmt_element(element)` renders an element type as a chip — the element's `ELEMENT_COLORS` colour as a
  **background** with a contrasting black/white foreground label. `CardBattleController` calls these
  through thin `_cname(card)` / `_cdef(def)` / `_celem(element)` helpers at each log site.
- **Preview bar vs. rich log.** The expanded panel is a `RichTextLabel`, so BBCode renders; each line is
  the dim-grey prefix followed by the message in its category colour, with the embedded faction/element
  tokens overriding that colour for their own span. The collapsed top-bar preview is a plain `Label`, so
  `add_event` strips BBCode from the text (`_strip_bbcode`, a lazily-compiled `RegEx`) and shows
  `prefix + plain text`.
- **Filters.** The dropdown offers All / Combat / Elements / **Upkeep** / Specials / Errors / Keywords
  over the event-type field (`EVENT_COLORS` holds the palette). "Combat" is the complement — everything
  that is not elements/upkeep/specials/keywords — so plain lines (draws, chat, state) ride with it.
- **Recording hooks (replay).** `event_sink` (a Callable) receives every appended line with its
  captured prefix — the match-replay recorder sets it to capture the log verbatim — and
  `add_event_prerendered(prefix, text, type)` appends a line WITHOUT restamping the prefix, which is
  how replay playback reprints the original lines byte-identically.

### Square & card notation — THE naming standard

Every log line, structured `CombatEvent` and replay names board positions through **`TCGNotation`**
(`icons_tcg/scripts/match/tcg_notation.gd`) — chess-style coordinates fixed in ENGINE space:

| | |
|---|---|
| **Rank** (digit) | the row line, counted from Player 1's table edge: `1` = P1 back, `2` = P1 front, `3` = P2 front, `4` = P2 back. P1 is the engine's `true` side (You in single-player; seat A / the host in LAN). Ranks never flip with the camera — a mirrored LAN guest still reads its own creatures on ranks 3–4, the way both chess players share one set of square names |
| **File** (letter) | the slot index within the row, `a` = slot 0 counted from P1's left: a standard front row spans `a–i`, a back row `a–d`. Open-ended, so an XL board simply continues the alphabet |
| **Faces** | the identity squares are `P1` / `P2`; decks and graveyards are prose ("P1's graveyard") — cards there have no square |
| **Cards** | a card ON a square is `<display name> <square>` — "Trash Cat e2". The square is what disambiguates duplicate copies; names never carry counters |
| **Glyphs** | `→` play/move, `×` attack, `✕` kill, `·` detail separator. All four are covered by the shipped symbol fonts (`assets/fonts/`; verified with `tools/probe_font_coverage.tscn`), so the web build renders them without system fonts |

Example lines: `[03:P] [spawn] You play Trash Cat → e2` ·
`[07:P] [attack] Trash Cat e2 × Rotfang e3 · 3 Fire damage (1 blocked by shield, 2 to HP) ✕ KILLED!` ·
`[09:D] [upkeep] REGENERATE: Forager c2 +2 HP`. The battle controller's `_cref(card)` builds the
`name + square` reference (falling back to `TCGMatchManager.get_death_position()` for a card that
just died, captured in `_handle_creature_death` before the corpse leaves the board);
`_phase_letter` delegates to `TCGNotation.phase_letter` so the `[turn:phase]` codes cannot drift.

### Coverage — what the log is guaranteed to report (0.5.6 audit)

The 0.5.6 audit closed every "the board changed and the log couldn't explain it" gap. Newly
surfaced engine signals (all additive; the old signal set is untouched): `cards_drawn` (the
DRAW-phase refill — "You draw 2 cards (deck: 18)"), `upkeep_resolved` (every MAX_HEAL / REGENERATE
/ REGENERATE / REGENERATE_ADJACENT / OVERHEAL_PER_TURN / REPAIR / MENDING payout, with undead burn and overheal amounts —
`TCGUpkeepResolver` now returns an events array the manager re-emits), `take_root_banked`,
`creature_status_cleared` (stun/freeze wear-off, so "why can it act again?" has an answer),
`turn_time_expired` (the LAN clock). Special-card stuns — ten `SpecialResolver` `apply_stun` sites
that never fired `creature_stunned` — are caught by bracketing the resolve with a
`lost_turn_count` scan in `_resolve_special_play` (no per-site instrumentation, cannot double-fire
attack-path stuns); the LAUNCHER and RECOIL firing costs emit `creature_stunned` too (surfaced but
deliberately NOT tallied into the stats table, which counts stuns inflicted by an opposing effect). The four
kill/death triggers that had signals nothing rendered (`bloodlust_triggered`,
`bonehunter_triggered`, `soul_reaper_triggered`, `gear_looted`) now log under Keywords, and
`_on_special_played` prints a compact outcome tail ("Special: Chain Lightning · 3 targets ·
7 dmg") instead of the bare card name. Deliberately still silent: mulligans (hidden information),
`shield_reset` (per-creature-per-turn noise; the board shows it), and TAUNT_ON_HIT release.

## Structured Combat Events (match history, replay, mod debugging)

Alongside the human-readable combat log there is a **machine-readable** event stream. `CombatEvent`
(`icons_tcg/scripts/match/combat_event.gd`) is a typed record — `{seq, t_ms, kind, turn, phase,
actor, actor_id, actor_sq, actor_side, target, target_id, target_sq, target_side, keyword, amount,
element, data}` — and `CombatEventRecorder` (`.../combat_event_recorder.gd`) subscribes to the match
manager's signals and builds one event per combat occurrence. `seq` is the 0-based stream position,
`t_ms` milliseconds since setup, `*_side` 1 = P1 / 0 = P2 / -1 = n/a, and `*_sq` the TCGNotation
square captured AT RECORD TIME (a kill's square resolves through the manager's
`get_death_position()` capture, since the corpse is already off the board when `creature_killed`
fires). `TCGMatchManager` owns a recorder (built in `setup_match`); read the stream with
`get_combat_events()` (Variant-safe dicts) or connect to `event_recorder.combat_event` for a live feed.

The recorder covers the FULL signal set — including `creature_stance_changed`,
`consumable_healed/expired`, `despawn_applied`, `coin_flip_resolved` and every 0.5.6 coverage signal
(`cards_drawn`, `upkeep_resolved`, `take_root_banked`, `creature_status_cleared`,
`turn_time_expired`) — so a creature's numbers never change without an observable event. It is
**additive and UI-free**: it only observes signals already emitted, never mutating the match. It now
has real consumers: the match-history summary and the replay record both ship the stream
(see "Match History & Replays" below), and it remains the structured surface for mod debugging.

## Match History & Replays

Every real match is recorded and can be rewatched from **Player Profile → Stats → Match History**
(the very bottom of the Stats tab). Three pieces, all riding seams that already existed:

- **`MatchReplayRecorder`** (`icons_tcg/scripts/match/match_replay_recorder.gd`) — built by
  `CardBattleController.setup_match` beside the engine. It is the LAN spectate seam pointed at a
  file: on every state-changing engine signal it builds a SPECTATOR-perspective snapshot
  (`TCGBoardState.build_side_view`, host orientation, both hands hidden — the same dictionaries
  `apply_snapshot` consumes), buffers the board-relative damage tracers (`net_tracer_fired`) and
  card flashes, and captures every rendered combat-log line verbatim through
  `CombatLogController.event_sink`. Signals coalesce per frame exactly as the LAN host's do, but a
  PRIMARY action signal (spawn / attack / special / equip / draw / tick / turn) force-flushes the
  pending snapshot first — so a whole AI turn resolved inside one frame (Animation Speed: Instant)
  still records one snapshot per action. Replay ids come from a private map, never
  `TCGCardInstance.net_id`, so the recorder can run beside the LAN host's id registry without the
  two counters colliding. **Excluded at the source:** tutorial lessons (never recorded),
  sandbox-touched matches (`_sandbox_engaged`, the same exclusion rewards use), and LAN
  guests/spectators (no local engine). Forfeits ARE recorded — chess logs keep resignations.
  `finalize()` returns `{header, log, events, snapshots}`; the header
  (`CardBattleController._build_history_header`) carries result / mode (quickplay · campaign+tier ·
  tournament leg · lan) / names / guilds / decks / board theme / turns / final HP / duration /
  the full `get_match_stats()` snapshot / seed-era build string.
- **`MatchHistoryMgr`** (autoload, `autoloads/match_history_manager.gd`) — per-profile storage:
  `user://profiles/<id>/match_history.json` (the index: header + stats per entry, newest first)
  plus gzipped blobs in `user://profiles/<id>/match_history/<id>.replay`
  (`FileAccess.open_compressed` + `store_var`), capped at `MAX_ENTRIES` (40) with blobs pruned
  alongside entries. Registered in `ProfileMgr._resync_managers()` and both
  `reset_for_new_profile` batches like every per-profile manager. **Deliberately NOT save-slot
  serialized** (history is a chronicle — loading an older save must not un-play matches) and
  **excluded from `.iconsprofile` exports** (`ProfileArchive.export_archive` filters
  `match_history*`). A missing/corrupt blob degrades the entry to summary-only
  (`has_replay = false`). The superseded, never-fed store in `IconsSaveManager` keeps its frozen
  schema but stays unfed — its STATUS comment explains.
- **UI** — `MatchHistoryPanel` (`icons_tcg/ui/match_history_panel.gd`), appended by
  `ProfileStatsPanel` as the tab's last section: one row per match (W/L chip, opponent in guild
  colour, mode, turns, `HP a–b` score, date), expanding to a summary table (damage / spawns /
  specials / final HP, duration, decks) and **▶ WATCH REPLAY**. The button routes
  `replay_requested` up through `ProfileStatsPanel` to `PlayerProfileController._open_replay`,
  which hosts **`ReplayPlaybackScreen`** (`icons_tcg/ui/replay_playback_screen.gd`) as a
  full-screen overlay in the About-screen shape. The playback screen is the LAN referee's trick
  with a file instead of a wire: a spectator-mode `CardBattleController`
  (`replay_mode = true`) fed the recorded snapshots through `apply_snapshot`, with the original
  log lines reprinted in lockstep (`viewer_log_line` → `add_event_prerendered`, prefixes intact
  and the filter dropdown fully live). Playback paces at a fixed per-action cadence
  (`BASE_STEP_SECONDS` 1.1 s) scaled by the **speed control** (↻ restart · ▶/II play–pause ·
  ×0.5/×1/×2/×4) — recorded thinking pauses are deliberately not reproduced — and the speed also
  shortens replayed tracer lifetimes via `CardBattleController.viewer_tracer_scale` (1.0 for live
  LAN, so spectating is untouched). Leaving (✕ → Leave, or Escape) frees the overlay back to the
  Stats tab.

  **The controls live in the HAND PANEL** (`ReplayControlBar`, `icons_tcg/ui/replay_control_bar.gd`),
  mounted through the new `CardBattleController.mount_hand_panel()` seam. A watcher holds no cards,
  so the slot is free — and taking it means the controls inherit the panel's slide: press **▼ HIDE**
  to watch the board uncovered, **▲ REPLAY** to bring them back. They were previously a fixed bar
  floating over the board, permanently covering the match they were controlling. The bar carries the
  same two-layout pattern `HandAreaController` uses (`set_collapsed()`, driven by the panel's own
  slide): expanded is card-shaped controls flanked by HIDE and the progress readout — the
  `AdminControlBar` aesthetic, which plays the same trick for the tournament leader — and collapsed
  is a slim bar that **keeps play/pause and the progress line**, because hiding the controls to watch
  the board must not cost the ability to pause what you are watching.

  `mount_hand_panel()` is deliberately generic rather than replay-specific: it hides the card strip,
  makes the mounted control the panel's `_hand_occupant` (which is what every slide now calls
  `set_collapsed()` on), and wires `expand_requested` / `collapse_requested` / `peek_requested` to
  the same handlers the hand's own controls use. The spectator guard in `set_hand_expanded()` yields
  when an occupant is mounted — a spectator has no *hand* to open, but it does have this.

  **The screen is `top_level`, and must stay that way.** Its host, `PlayerProfileController`, is a
  `PanelContainer` — and a Container lays every child into its own content rect. That squeezed this
  full-screen match view into the profile panel's inset area (measured: 1269 px wide, with the
  battle's bottom-anchored hand panel stranded at y=82 instead of y=756), so the board and its
  controls rendered nowhere near where they belonged and the pause overlay opened inside that same
  squeezed box. `top_level = true` exempts a child from container sorting and resolves its anchors
  against the viewport instead, which is what makes this the full-screen overlay it is written to
  be wherever it is parented. `tools/probe_replay_screen.tscn` asserts the resulting rects.

  **Escape means "stop watching"** in a replay: it goes straight to the leave confirmation rather
  than the PAUSED menu a live LAN viewer gets. Resume / Settings / Help over a match that already
  ended is a menu with nothing to offer.

Guarded end-to-end by **`godot --headless tools/probe_match_replay.tscn`**: upkeep-event surfacing
and the notation standard directly, then a full seeded AI-vs-AI match through the REAL
`CardBattleController` — event-kind coverage (draws/upkeep/kills with squares), monotonic `seq`,
snapshot-stream integrity, a display-board rebuild of every snapshot, verbatim log capture, the
gzip round-trip, the per-turn board timeline the post-game charts read, and the replay controls'
hand-panel mounting (that they sit inside the panel, that a spectator can open and shut it, that
closing shrinks it to bar height and frees the board, and that state reaches both layouts). Run it
after touching the engine's signal surface, the recorder, or the snapshot schema.

## Match Audio

A third presenter rides the same signal set as the combat log and `BattleResultsPresenter`:
`BattleAudioPresenter` (`icons_tcg/scripts/battle/battle_audio_presenter.gd`), built in
`CardBattleController._ready` and connected in `_connect_signals`. It turns engine signals into
sound and nothing else — no state, no gameplay decisions; deleting it silences the match and changes
nothing.

Attack sounds are keyed by **element**, resolved with `attacker.get_active_element()` — the same call
`TCGMatchManager._resolve_attack` uses — so the sound always matches the element actually rolled,
gear and stance included. All ten combat `Constants.ElementType` values have their own sound;
`NONE` is the silent, colourless authoring sentinel for utility Gear and Specials.

Deliberate silences: a **dodge** and an **immune** hit make no sound (the results presenter already
pops a "DODGE" label, and an attack that connected with nothing must not sound like one that did).
Battle music starts on `match_started` and is handed back to the menu loop by
`CardBattleController._exit_tree()`, which also covers the exits that never produce a match result.

Full signal-to-sound table, the shield-break derivation, and the reason `shield_reset` is *not* a
shield break: **`docs/systems/audio.md`**.

## Card Art Skins

Each card's art can have optional alternate images grouped into named **skins**. The implicit
`default` skin (`CardDatabase.DEFAULT_SKIN`) is the base/core art every card already ships with;
registered skins (`CardDatabase.SKIN_DISPLAY_NAMES`, currently `beach` / `halloween`) are additive
alternate art sets. **Skins change ART ONLY** — never stats, abilities, keywords, or economy.

Renamed from "variants (themes)" in 0.4.4. Both old words were already taken in this codebase —
Godot's own `Variant` type, and `UIThemeMgr`'s UI themes, which has its own `set_active_theme` — so
"skin" is now the single name for the concept in code, in the UI, and in these docs. Saves and
profile files written before the rename still load; see the compatibility note below.

- **On-disk convention.** A skin's images live in a same-named subfolder of the season art dir,
  mirroring the base filename (season prefix stripped): `assets/card_art/s26/halloween/<name>.png`,
  `assets/card_art/s26/beach/<name>.png`. A card "has" a skin only when a matching image exists; a
  missing skin image falls back to the base art so a card never renders blank.
- **Shipped skin art is one card.** The beach (solid blue `#1E6EE6`) and halloween (solid orange
  `#EB6E14`) sets were 45 flat-colour placeholders each — every S26 card — which made the scroller
  appear on cards whose "skin" was a blank rectangle. They were deleted except
  **`ca_headmistress_mara.png`** in each folder, so exactly one card demonstrates the feature and
  every other card correctly reports having no skins. Adding real skin art stays drop-in: put the
  PNG in the season's skin subfolder and that card gains the skin, no code change.
- **CardDatabase API.** `get_card_texture(card_id, skin := DEFAULT_SKIN)` — the DEFAULT path is
  byte-for-byte the original (same `card_id` cache key + ModLoader path); a skin request is cached
  under a `"skin|card_id"` key. `get_available_skins(card_id)` returns DEFAULT plus every registered
  skin with art on disk (existence-checked, never cache-derived); `card_has_skin_art`,
  `get_skin_display_name`, and `get_registered_skins` round out the queries.
- **CardSkinMgr (autoload).** The player-state layer: which skins are **unlocked** and the **active
  skin per card**. Persists per-profile (`card_skins.json`, immediate write like CurrencyMgr) and is
  serialized into save slots by `SaveManager` (`card_skins` key). `default` is always unlocked;
  `is_skin_unlocked` / `unlock_skin` gate the rest. Until dedicated unlock sources
  (shop/datashards/achievements) are wired, every registered skin is **seeded unlocked**
  (`_ensure_registered_unlocked`) so the feature is demonstrable. `get_selectable_skins_for_card`
  (DEFAULT + unlocked-with-art), `get_active_skin` (self-healing — falls back to DEFAULT if the
  stored skin lost its unlock or art), and `set_active_skin` are the per-card surface; emits
  `active_skin_changed`.
- **Pre-rename compatibility.** A save slot carrying the old `card_variants` key is read into
  `CardSkinMgr` by `SaveManager`, and a profile directory holding only `card_variants.json` is read
  once by `CardSkinMgr._load_from_disk`. Inside the payload the old `unlocked_themes` /
  `active_theme` keys are also accepted. Nothing writes either old name again, so the first save
  after upgrading migrates the profile.
- **Where it shows — `CardDatabase.get_active_card_texture(card_id)`.** This is the single resolution
  point for "draw the chosen skin": it reads the card's active skin from `/root/CardSkinMgr`
  (decoupled lookup — falls back to DEFAULT base art when the autoload is absent, so tools/tests and
  pre-skin output are byte-identical) and returns the skin texture. The **live match board**
  uses it everywhere a card is drawn — creature slots (`card_slot`), hand cards (`hand_card`), and the
  spawn flash art (`game_board_controller`) — as do the `CardDetailCreaturePanel` previews (shop, card
  editor, detail views), so a card's art is consistent across the whole match. Identity squares keep
  using the deck's profile-picture art (a separate avatar concept). The board reads the active skin
  at slot-population time; since the shop isn't reachable mid-match there's no need to react to
  `active_skin_changed` live. **Multiplayer:** the active skin is local-only client cosmetic keyed
  by card id (never relayed), so each client renders its own player's chosen art.
- **Shop scroller.** The deck-builder Shop tab's preview adds a ◀ Skin ▶ row (`_skin_row`,
  `_on_skin_cycle` / `_refresh_skin_scroller`) shown only when the selected card has more than one
  selectable skin. Cycling sets the card's active skin via `CardSkinMgr` (persisted) and refreshes
  the preview; the label reads `Skin: <display name>`.

### Collectables (slot-machine gallery unlocks)

**Concept art appears on the slot machine's reels for exactly one outcome: a gallery win.** The
reels idle, blur, lose and pay jackpots on CARD art from the defeated deck; when a spin pays a
collectable, all three reels land the piece it just unlocked, under the white border that means
"gallery art" everywhere else in the game, captioned with its title.

| Settle | Face | Border | Caption |
|---|---|---|---|
| primed, spinning | random card from the defeated deck | neutral | none |
| losing settle | three different cards | rarity | card name |
| **collectable win** | **the piece being unlocked**, on all three reels | **white** | its title |
| jackpot win | three different cards | red flash | card name |
| card win | the won card's art | rarity | card name |

The rule is that **concept art on a reel means you won that piece, and nothing else** — so it cannot
be mistaken for decoration, and a gallery win reads as a reveal rather than as a white flash over
three unrelated creatures.

**Picking and awarding a collectable are deliberately separate.** `_pick_collectable()` chooses a
still-locked piece with no side effect, so the reels can reveal it; `StatsMgr.unlock_collectable()`
runs only after the reveal, which is also what stops a spin that is never watched to the end from
banking an unlock. When every collectable is already owned the pick comes back empty, the spin still
pays "all found!", and the reels settle on cards because there is no piece to land.

Verified by `tools/probe_slot_faces.tscn`, which drives every reveal path, reports the face kind,
border and caption on each reel, and asserts that picking a collectable does not unlock it.

Gallery art doubles as the campaign slot machine's **collectable** reward. Every item is always
listed, but a locked one renders dimmed (`LOCKED_TINT`), captioned `? ? ?`, with no hover
affordance, no click, and **its texture is never loaded** — the art itself is not revealed before
it is won.

- **Identity** is the art's full `res://` path — `ConceptArtLibrary`'s only stable handle (titles
  repeat across guild sections and indices shift whenever art is added).
- **Storage** is `StatsMgr._unlocked_collectables`, a per-profile set beside the other unlock
  records: `is_collectable_unlocked(path)`, `unlocked_collectables()`, `locked_collectables()`
  (the pool a win draws from), `unlock_collectable(path)`. It serializes into `stats.json` and
  save slots under `"unlocked_collectables"`, and emits `collectable_unlocked(art_path)`.
- **The gallery listens** to that signal and rebuilds, so an item won while the tab is open
  un-greys without reopening it.
- A collectable win always lands something **still locked** (uniform over the locked pool), so a
  full gallery is reached in a predictable number of wins rather than an worsening duplicate grind.

## SPAWNING — the turn a creature lands

`CreatureState.SLEEPING` is the state a creature is in for the turn it was played. It renders as a
**SPAWNING** plate (the same one `BURROWED` uses), and for both classes it means the same thing:
the creature cannot act this turn. What differs is who can reach it. Spawning does not reduce
incoming damage.

| spawning… | enemy — attacks, hostile specials, offensive potions | controller — gear, potions, heals, buffs |
|---|---|---|
| **ICON** | **no** | **yes** |
| **MINION** | yes | yes |

An **Icon** is the deck's centrepiece and costs a turn of tempo to land, so direct enemy targeting
still cannot reach it. It can take normal damage from board-wide and indirect effects. A **minion**
remains targetable—a fresh front-rank body is still a meat shield—and takes normal damage while
waiting for its first opportunity to act.

Either way, **gear goes on the moment the creature lands.** That used to work for minions and not
for Icons, because the old rule hid a sleeping Icon from everything including its own side — so the
one class that most wanted a weapon on arrival was the one class that could not be given one.

**The predicate to use is `TCGCardInstance.is_targetable_by(by_is_player)`, and it takes the ACTOR's
side.** Pass `true` from a player-initiated path, `false` from an AI one; it compares that against
the target's `owner_is_player` and returns false only when the two differ AND
`is_spawn_protected()` — which is `is_spawning() and card_class == ICON`. `is_spawning()` alone is
the state predicate the SPAWNING plate is drawn from, and is true for both classes.
`is_untargetable()` still exists and still means "hidden from the opponent" — it is defined in terms
of `is_targetable_by()` and is for display code, not for gating a targeting decision.

`UNTARGETABLE`, `UNTARGETABLE` and an Icon still face-down in its portal are a different thing:
`_has_hard_untargetable()` hides a creature from **everyone**, its own side included. Spawning does
not stack with those — a burrowed creature is unreachable either way.

Verified by `tools/probe_spawning.tscn`, which asserts the table above for both card classes,
including that a spawning MINION stays hittable, checks normal damage and the Spawning Active
Effect, and checks that `can_equip_gear` is satisfied on a spawning body of either class.

## Concept Art Gallery

Concept art is reference/idea art that never became a card — **no `CardDefinition`, no stats, no
keywords, and no economy**. It is kept only so the art survives, and it is browsable in-game so it
is not just a folder nobody opens.

- **On-disk convention.** Concept art lives in **`assets/concept_art/`**, a sibling of
  `assets/card_art/` rather than a folder inside it — deliberately outside the card-art tree so
  `CardDatabase`'s convention-based lookup (`get_card_texture` → `assets/card_art/<season>/<id>.png`)
  can never resolve a concept image as a card's art. Within it, art is **split by season into
  subfolders mirroring the card-art naming**: `assets/concept_art/s25/`, `assets/concept_art/s26/`.
  Sub-folders *below* a season folder group the art into **titled sections**; the scan recurses.
- **Sections.** A image's group is the sub-folder it sits in directly under its season folder
  (`ConceptArtLibrary.group_for`), and the gallery renders one titled section per group — heading in
  gold over a rule, then that group's tile grid. Season 25's 99 images are filed **by guild**
  (`s25/imperial_legion/`, `s25/mages_guild/`, …), mirroring `shared/data/cards/s25/`, so the tab
  reads "Bards College / Gourmet Guild / Imperial Legion / …" down one scroll. Nothing registers a
  group: it is whatever folders exist, and `group_display_name` leans on Godot's `capitalize()` to
  turn `imperial_legion` into "Imperial Legion", so no table can drift from the folders. Art loose in
  the season folder has no group and gets an unheaded grid ahead of the sections (Season 26's single
  image renders exactly as it did).
  - Every section shares one column count (`_apply_columns` walks `_grids`), so tiles line up down
    the whole page instead of re-flowing per section. `_entries` stays one flat list in display
    order, so the full-screen viewer's next/prev still walks the whole season across section bounds.
- **Imported at 768 px wide, lossy.** The Season 25 originals are print-resolution card designs
  (1500×2100, ~3 MB each — 291 MB for the set). The gallery shows 280 px thumbnails and a viewer
  needing ~740 px at 1440p, so the originals carry detail nothing can display; downscaling to 768
  costs ~82 MB of PNG instead. Those PNGs then import at `compress/mode=1, lossy_quality=0.9`
  (see CLAUDE.md → Card Art Convention), which is what the build actually carries: **12 MB** for all
  99 images, at ~39.5 dB PSNR against the source. Originals stay in `shared/migrate/assets/`, which
  every export preset's `exclude_filter` drops so it never ships.
- **Season is a folder, not a field.** Concept art has no card, so there is no `CardDefinition.season`
  to filter on and nothing for `Constants.Season` to key off — the directory *is* the season. Registered
  seasons are `ConceptArtLibrary.SEASON_FOLDERS` (`s25`, `s26`) with labels in `SEASON_DISPLAY_NAMES`.
  **S27 is deliberately absent** until there is S27 concept art; an empty tab is noise. Adding it is
  additive: append the folder + display name and create the directory.
- **PNG only.** Every image is a PNG, matching the card-art convention (`768×512` for anything that
  started life as a card sketch, though the gallery letterboxes any shape). A non-PNG image is skipped
  with a `push_warning()` naming the file, so a stray `.jpeg` is noticed and converted rather than
  silently missing.
- **Adding art is drop-in.** Put the `.png` in the right season folder — it appears on that season's
  tab on the next run. Nothing to register: no `.tres`, no id, no code change. A PNG left loose at the
  **root** of `assets/concept_art/` belongs to no season and so cannot be shown; `_warn_unfiled_images`
  reports it by name (editor only) rather than letting it vanish.
- **`ConceptArtLibrary`** (`icons_tcg/scripts/concept_art_library.gd`) owns enumeration.
  `list_entries_by_season()` returns `{ "s25": [{path, title}, …], "s26": […] }` — every registered
  season gets a key, **empty array included**, so a season with no art yet is a normal state that
  still renders its tab, not an error. Titles are the file stem title-cased (`ca_prof_kat1.png` →
  "Ca Prof Kat 1"). It mirrors **`CardDatabase`'s editor/export split** for the same reason cards need
  one: in the editor each season folder is scanned live (so a freshly-dropped image shows up
  immediately), but a packed build's directory lists `*.png.import` remaps rather than the source
  `.png`, so an export reads the manifest at `assets/concept_art/concept_art_manifest.json` instead.
  The manifest is a **flat** list of every concept-art PNG, so the season split is a path-prefix
  filter (`_manifest_paths_for`) on the export side. It is injected by **`addons/card_manifest`** at
  export time alongside the card manifest — unlike the card manifest a missing one is not fatal, it
  just leaves the gallery empty. The export scan recurses from the root, so new season folders need
  no plugin change.
- **`ConceptArtGallery`** (`icons_tcg/ui/concept_art_gallery.gd`) is the **Gallery tab of the Player
  Profile screen** — the fourth tab, between Achievements and Jukebox (see "Player Profile screen").
  It is a self-building `Control` in the `ProfileAchievementsPanel` mould: no heading, background, or
  Back button of its own, since the host screen supplies all three. A **season tab row** across the
  top (same treatment as the Achievements tab's mini-game filter bar) scopes a swappable `_content`
  region below it: either the thumbnail grid or, for a season with no art, an empty-state panel naming
  that season's folder. The grid fits as many 280px columns as the tab width allows and reflows on the
  page's `resized`. Thumbnails stream in one at a time through `ThreadedLoads` so a folder of dozens of
  full-size PNGs never stalls a frame; a `_build_generation` counter — bumped on every rebuild, season
  switches included — drops loads that land after the grid they belonged to is gone.
- **Do not set `clip_text` on a horizontal tab/filter bar button.** `Button.get_minimum_size()` zeroes
  the text's width contribution when `clip_text` is on, so a button styled with
  `MenuStyle.style_menu_button(btn, …, 0, h)` (0 min-width, and `SIZE_SHRINK_CENTER` from the styler)
  collapses to bare stylebox margins in an `HBoxContainer` and renders as a **blank grey box**. This
  bit both the Gallery's season bar and the Achievements tab's mini-game filter bar. Both bars sit in
  a horizontal `ScrollContainer` precisely so the row can overflow, so the fix is to leave `clip_text`
  off and let each tab size to its label. The Profile sub-tab bar (Picture / Banners / Colors) sets
  `clip_text` and survives only because its 150px min-width exceeds its labels — not a pattern to copy.
  Clipping a Label *inside* a fixed-width parent (the gallery's tile captions) is fine and unrelated.
- **Season selection.** The gallery opens on the first season that actually **has** art
  (`_default_season`), so it never greets the player with an empty tab while another season is full;
  with nothing anywhere it falls back to the first registered season. The active tab reads gold, idle
  tabs light grey, and a season with **no art is dimmed further** so "nothing here" is legible before
  it is clicked. Switching seasons closes the viewer — its ←/→ paging indexes the season's entry list,
  which is exactly what the switch replaces.
- **Viewer.** Clicking a tile opens a full-size viewer (built lazily, reused after that): dimmed
  backdrop, the image at full size, and PREV / CLOSE / NEXT. It fills the page, so it is cropped to
  the host's clipped tab area rather than the whole window — the profile header, tab bar, and Back
  button stay visible behind it, which keeps the player oriented inside the profile screen. Paging
  stays **within the active season** and wraps at both ends, and also answers ←/→; the caption reads
  "Season 26 — Ca Prof Kat 1 (1 / 1)". The viewer's buttons are `FOCUS_NONE` so arrow keys reach
  `_unhandled_input` as paging instead of being swallowed by focus traversal. Closing drops the
  texture so a long browsing session doesn't hold every image resident. Paging away with Q/E closes
  the viewer via `_on_visibility_changed`, so it is never left open behind another tab.
- **Esc** is deliberately not consumed locally. `PlayerProfileController` offers it to the active
  page first (`_active_page_handles_back` → `handle_back()`), so the first press closes the viewer
  and only a press at the bare grid backs out of the profile screen — one back-navigation path, not
  two competing `ui_cancel` handlers.
- **Read-only.** The gallery never mutates anything — no collection, currency, profile, or stats
  writes. It is a viewer over a folder.

## Quickplay Deck Select

`GuildSelectController` (`icons_tcg/scripts/guild_select_controller.gd`, scene
`icons_tcg/scenes/guild_select.tscn`) is the pre-match screen for **Quickplay and Sandbox**: two
side-by-side, independently scrolling panels (YOUR DECK and OPPONENT DECK). Each panel's subtitle
bar is a pair of **SEASON 25 / SEASON 26** tabs; switching tabs slides between the season grids.
Quickplay deliberately exposes both shipped seasons as a playtest surface, independently of the
Campaign season gate.

**The deck buttons are a slimmed campaign bounty poster.** Each is a guild-coloured button carrying
a framed **picture of the deck** over the **deck's name**, and nothing else — the poster's title
band, reward lines and status bar are dropped, because this screen shows twenty-odd decks across two
panels and every row of chrome would cost the picture the height that makes a deck recognisable.
Specifics:

- **The picture** is the art of the deck's profile card (`DeckDefinition.get_profile_card_id`) —
  the same face the campaign board previews for a deck, so a deck is recognised identically in both
  places. `STRETCH_KEEP_ASPECT_COVERED` centre-crops the 756×512 art to whatever band the button
  leaves it, so it reads as a portrait on a tall button and a banner on a wide one with no region
  math. A card with no art (S26 is 22% covered) falls back to a flat guild-coloured square, and a
  guild with no starter deck at all (every S27 guild today) falls back to the guild's display name
  over that square.
- **Authored decks** are square tiles in a three-column grid. S25 shows all 18 Exotic decks in six
  complete faction rows: Imperial Legion, Mages Guild, Trashfighters, Bards College, Gourmet Guild,
  then Shadow Legion. S26 shows every shipped Exotic deck in faction order and keeps the same grid
  contract as the catalogue grows.
- **The name** is the deck's own, with resource-name scaffolding stripped for display only
  (`DECK_NAME_PREFIXES` / `DECK_NAME_SUFFIX`). Every name strip on the screen normalizes to one
  shared font size.
- **Random** keeps its rainbow-gradient `StyleBoxTexture` and puts **two giant question marks**
  where the picture goes (there is no one deck to show a face for). Their font is re-fitted on
  resize against *both* axes — `MenuStyle.autoscale_label` fits width only, which on this short,
  wide band picks a size taller than the band and clips.
- **Profile decks** are auto-loaded below Random after the 18-card S25 catalogue as the same
  picture-backed tiles; there is no custom-deck dropdown. They appear once rather than being
  duplicated under S26, and shipped decks unlocked into the profile are de-duplicated.
- **Selection** lifts a deck to a brighter fill inside a white frame,
  Random uses its wrapper `PanelContainer`'s border. Both ride the button's `modulate`, so dimming
  a deselected button dims its whole poster — the picture and name need no per-selection recolour.
- **Bottom bar:** orange MATCH RULES is left, the live YOU/AI deck names sit in the center in their
  faction colors, and START MATCH anchors the right.

## Deck Builder

Card browser (reusable component) with filter bar (Source/Type/Rarity/Guild/Sort). Object pool — card instances created once, visibility toggled on filter. Batch loading 15/frame.

**The SOURCE row is derived from the live mod set, not built once** (`_rebuild_source_buttons`).
After `Core` / `Mods` it gets one button per content pack, and a pack qualifies only if it is both
**enabled** and **actually ships cards** (`enabled` + `card_count > 0` on its `ModLoader` entry).
Both tests matter:

- A pack toggled off on a Mods screen keeps its `_loaded_mods` entry so the Mods screen can re-enable
  it, but has all of its content unregistered. A button built from the raw list therefore advertised
  a source that filtered the grid down to **nothing** — the example packs cluttering the picker after
  being disabled.
- `card_count` drops the packs that ship content for *other* layers only; an IconsTD or Empire Icon
  pack has no business appearing in the Icons TCG picker.

The row is rebuilt (not just re-filtered) from `_on_mods_reloaded`, which fires on both `mods_loaded`
and `mod_enabled_changed`, so toggling a pack updates the buttons live alongside the catalogue. If
the active filter pointed at a pack that just went away it falls back to `"all"`, rather than
stranding the grid on a source with no lit button to explain it.

**GROUP toggle.** A lone toggle in the filter bar that is
not a filter — it changes how many tiles each card gets, not which cards pass. On (default) the grid
shows one tile per unique card. Off, a card the player owns N copies of takes N adjacent tiles, so
heavily-stacked cards read at a glance. The extra tiles are built lazily through the same
`_make_card_tile()` the pool uses (so a copy hovers, clicks and previews identically) and cached in
`_duplicate_tiles` — instantiating the catalogue is the expensive part of this screen, so toggling
twice reuses what it made. Two invariants to keep:

- `_visible_entries` stays **one entry per unique card** even when ungrouped, so arrow-key
  navigation and the selection cursor step card by card rather than through four copies of one.
- The cache holds nodes owned by the grid: it is cleared alongside `_card_pool` in **both** reset
  paths (`_on_mods_reloaded`, `set_card_source`), and re-sized with the pool via
  `_apply_card_size_to_tiles()`. Miss either and you read freed nodes or render stale sizes.

The count label reports TILES (what is on screen); the `grid_refreshed` signal keeps reporting
unique cards, which is what its consumer (the inventory header) means by "how many cards match".

**The three lone toggles share one row.** GROUP, UNLOCKED and SYNC are none of them a filter
*group* — no title line, no "All" — so they sit side by side in a single `HBoxContainer` rather than
taking a titled section each; three stacked rows of chrome for three booleans is a poor trade in a
column this narrow. They wear the **filter-button** shape (`_add_filter_button`, same as Icon /
Minion / Common / HP) rather than the section-title style, because that is what they behave like:
something you press that lights up, where a title's press means "clear this group". Their lit/dim
states come from `_set_filter_button_active`, extracted from `_highlight_active_filter` so a lone
toggle outside a grid wears exactly the same two looks.

Each toggle is pinned to a **fixed quarter** of the row by `_resize_lone_toggles()`, landing in the
same columns as the four-across Type / Rarity / Sort grids above (three toggles fill three quarters
and the fourth column stays empty). The width is imposed rather than shared out because how many
toggles are visible depends on the host — UNLOCKED needs a lock predicate, SYNC needs a second panel
— and a container would hand two visible toggles half the line each and three a third, so the chip
size would drift with configuration and line up with nothing above it. A 4-column `GridContainer`
fails the same way from the other side: a hidden child takes no cell, so the survivors slide left
into the wrong columns.

**SYNC — filtering the deck panel for analysis.** Shown only on the Deck Builder and Deck Editor
tabs (`set_filter_sync_available`), the two pages whose right-hand panel is a second card grid. On,
the catalogue's filters and sort are mirrored onto that deck panel, so the deck being built can be
sliced the same way you slice the catalogue ("show me just this deck's Odd minions"); off, the deck
panel shows the whole deck.

The browser never reaches into the other panel itself — it owns the toggle and announces state
(`filter_sync_toggled`, plus `filters_changed` from `_refresh_card_grid()`, the one call every
filter setter already ends in), and `DeckBuilderController` does the mirroring, since only the host
knows which grid is the deck panel on the tab it is showing (`_sync_target_browser`,
`_push_filter_sync`). The mirrored state (`get_filter_state` / `apply_filter_state`) carries source,
type, rarity, guild, season and sort — but **not** GROUP or UNLOCKED, which are display modes of the
grid they are pressed on rather than questions about which cards belong in it. Changing tabs clears
the mirror from both deck panels, so a filtered panel is never stranded on a page whose toggle is
not shown. Connect `filters_changed` only on the browser you mirror FROM: `apply_filter_state()`
refreshes the grid it is applied to, so cross-connecting two browsers would ping-pong.

**Navigation: the top bar owns it, the bottom bar is dev-only.** The deck builder's own `ProfileBar`
sets BOTH `shop_button_action` and `deck_button_action`, so SHOP and DECK stay live on every tab and
switch to the Shop / Deck Builder tab **in place** — never stacking a second copy of this screen (and
re-loading the catalogue) over the top. A valid action also un-suppresses DECK on a bar whose
`shop_navigation_enabled` is false, since the action is no longer a dead end there.

That made the bottom `EditorNavBar`'s own SHOP and DECK BUILDER buttons redundant — two bars offering
the same pair of destinations — so they were removed. `View.SHOP` / `View.DECK_BUILDER` remain in the
enum as the vocabulary hosts use for those destinations; they simply have no buttons. What is left on
that bar is **DECK EDITOR / CARD EDITOR, painted orange** (`DEV_BUTTON_COLOR`) so a developer tool
never reads as ordinary navigation, plus the untouched red BACK. With DevTools off, the bar is BACK
alone.

The Card Editor is a separate scene, so it would have been stranded by that removal — its ProfileBar
therefore routes SHOP / DECK through `nav_requested`, the same path the bottom buttons used, which
the host ProfileBar turns back into `open_editor`.

The deck builder + shop (`DeckBuilderController`) lays out three columns, with the filter bar on the far left. Deck Builder tab: filter bar (20%) | inventory (40%) | current deck (40%). Shop tab: filter bar (20%) | catalogue (50%) | Buy/Sell panel (30%). The filter bar is reparented out of the inventory browser into the left-hand column and switched to a vertical stack (`set_filter_bar_vertical`); its rows are `FlowContainer`s that wrap their buttons to the column width (horizontal scrolling is disabled, vertical only) so nothing is clipped or spills off the right edge. The inventory, deck, and shop catalogue grids all size cards to fit 4 across their panel via `CardBrowserController.set_target_columns(4)`, recomputed on resize. `set_target_columns` is honoured even when called before the grid enters the tree (the deck grid sets it at construction) — the resize hook is wired in `_build_ui`.

**The tile size settles itself; it does not rely on `resized` alone.** The whole deck-builder / shop screen is built synchronously inside `_ready()`, before any layout pass, so the first `_recompute_card_size()` always finds a zero-width scroll container and bails, leaving `_card_size` at its authored 240×340 default. Correction used to rest entirely on the scroll container's `resized` firing later — a single-shot promise with two hysteresis latches behind it (`is_equal_approx` on the new size, and `HandCard`'s own `CONTENT_SCALE_EPSILON`). **On Android that promise was not kept**: the surface size settles on its own schedule after startup, so the shop opened with 240 px tiles scaled for a 240 px slot and only corrected once a card click forced a scroll + rebind — the "shop starts at the wrong scale until you click a card" bug. `_card_size_settled` now marks whether a measurement against a *real* width has landed, and `_process` retries until it has (the same loop that drains `_window_dirty`, switching itself off once both are quiet). `tools/probe_shop_scale.tscn` gates it, including a case that severs the `resized` signal outright to reproduce the Android failure mode.

Neither tab uses the floating hover preview (`set_owns_hover_preview(false)`). The Shop tab's Buy/Sell panel embeds a static `CardDetailCreaturePanel` for the selected card, an "Owned: N" readout, and tall Buy/Sell buttons whose cost subtitle pairs the doubloon number with a gold-on-black coin (`MenuStyle.make_coin`).

### Deck pillars, the live stat strip, and the Deck Stats tab

The balance-audit metrics (docs/S25_EXOTIC_BALANCE_AUDIT.md §7) are computed live in-game by
**`TCGDeckMetrics`** (`icons_tcg/scripts/stats/tcg_deck_metrics.gd`) — the ONE implementation of
those formulas. The headless audit tool (`tools/tcg_sim/deck_stats.gd`) delegates to it, so the
audit report and the UI can never disagree; the keyword-tech bucket lists live there too. Its
`PILLARS` table distills the audit's cross-deck families into nine deck-identity axes — **ATK /
SHD / SPD / HP / TEMPO / BURST / GUARD / AURA / SUSTAIN** — each with a fixed mark colour, a dotted
path into the analysis row, and a tooltip. Pillar colours are never the only identity channel
(every surface also prints the label — the canonical stat hues are not fully CVD-separable).

- **`DeckPillarStrip`** (`icons_tcg/ui/deck_pillar_strip.gd`) — pinned to the **bottom of the deck
  panel**, right under the cards it describes: one labelled cell + slim meter per pillar, scaled
  against the shipped Exotic cohort's per-pillar ceiling (`TCGDeckMetrics.reference_ceilings`,
  cached). Laid out in the two rows of `TCGDeckMetrics.PILLAR_ROWS` — stat pools + AURA on top
  (what the deck IS), tempo/tech beneath (how it PLAYS) — because nine cells in one row would
  crush every label in the narrow deck column. Each editing tab builds its **own** strip (the two
  tabs hold independent working decks), refreshed from `_refresh_deck_grid` /
  `_refresh_editor_deck_grid` so every add/remove/load/clear moves the meters in real time. Not
  built in roster mode: a mini-game roster is not a 40-card deck.
- **The ELEMENTS cell** is the strip's tenth cell, filling the fifth column of row two (under AURA) that
  used to be an invisible padding spacer. It is *not* a pillar — deliberately: it has no scalar
  value and no cohort ceiling, so adding it to `PILLARS` would break `pillar_values()`,
  `reference_ceilings()` and every windrose spoke that indexes that table. `ELEMENTS_KEY` is a
  layout-only key the strip appends to a **copy** of the last `PILLAR_ROWS` row (the const is
  shared, and the deck builder builds two strips). Instead of a meter it draws a 100%-wide stacked
  histogram of `TCGDeckMetrics.element_mix()` — the deck's creatures grouped by **attack element**,
  as shares of the creature package, sorted widest-first — in `Constants.ELEMENT_COLORS`. Its
  header value is how many distinct elements the deck attacks with. The bar is drawn to the **same
  slim height and frameless style as a pillar meter** (`ELEMENT_BAR_HEIGHT`, 5 px) and carries **no
  text of its own** — only the fill differs, segmented in the element palette instead of a single
  pillar hue — so the row reads as one row of bars. A hairline separator on every internal boundary
  still keeps adjacent segments apart when neither reads against the other (POISON is literally
  black, SHRED near it), and since colour is the only mark on the bar, the **tooltip** is the
  non-colour channel: it names every element in full with its percentage and body count.
  `TCGDeckMetrics.ELEMENT_CODES` still rides on each `element_mix()` entry for any future compact
  readout, but the strip no longer stamps it. Element shares weighted by **damage** rather
  than bodies live at `offense_profile.damage_share_by_element` and drive the Deck Stats donut.
- **Deck Stats tab** (`Tab.DECK_STATS`, content `DeckStatsPanel` in
  `icons_tcg/ui/deck_stats_panel.gd`) — opened by the **Deck Stats** button on either editing
  tab's controls row; ◀ Back returns to the tab it came from, whose working deck is the panel's
  live "Current Deck" default. A second picker overlays ANY other deck (saved decks + every
  shipped `.tres` group) across all sections: the nine-pillar identity windrose + value table,
  the same pillars as **bars** (as a % of the cohort ceiling — the only honest way to put HP
  totals in the hundreds and a TEMPO of ~1.7 on one axis), **horizontal-bar** KPIs, class/rarity/
  living share bars, attack-damage-by-element **donuts** (one per deck — a ring cannot carry two
  series, so comparing gives small multiples), the spawn-cost curve, keyword-tech counts, and the
  survival-by-element windrose. It replaces the three-column layout while active and defers
  shipped-deck enumeration to first open.
- **Series colours are the decks' own guild colours** (`TCGDeckMetrics.deck_series_colors`), so a
  comparison reads as "Mages Guild vs Imperial Legion" rather than an arbitrary pair. Guild fills
  are brightened for the dark panel by raising HSV **value** and flooring saturation — *not* by
  `ColorUtil.readable_on_dark`, whose lerp-toward-white desaturates and used to collapse Mages
  blue and Bards purple into near-identical pastels. When two decks still land within
  `MIN_SERIES_SEPARATION` (OKLab ΔE, `ColorUtil.perceptual_distance`) the second falls down a
  chain: its faction's **ALT** (hue-rotated + deepened, tuned so all 20 factions clear the floor
  against their own colour — this is what keeps a guild-vs-itself comparison on-brand), then the
  furthest of a fixed contrast set. 88% of cross-faction pairings keep both real guild colours.
- **`SegmentBar`** (`icons_tcg/ui/charts/segment_bar.gd`) — the chart family's horizontal
  100%-share bar: 2px surface gaps between segments, hover readout ("Label · value (share%)"),
  inline % labels only where they fit, and a faint contrast outline on near-black fills (the
  POISON element) so they never read as holes.
- **`HBarChart`** (`icons_tcg/ui/charts/h_bar_chart.gd`) — the family's horizontal bar chart: a
  label gutter, a faint full-scale track in each bar's own hue, and the value at the bar's tip.
  The right form when a few *named* things are compared on one measure (two decks' median hit);
  pass `max_value` a reference ceiling so a lone bar reads as a fraction of something instead of
  always running full width.

### Deck load/save flow (edit-in-place)

The Deck Builder tab is built around the common case: **tweak the deck you actually play, then press Save.** Three behaviours make that a two-click job rather than a dropdown trip plus a retype.

- **Opens on the active deck.** `_setup_deck_section` seeds the working list from `DeckMgr.get_active_deck()` instead of an empty grid, so the builder is already editing your active deck the moment it opens. A profile with no active deck (fresh save) still falls through to the empty grid and the "Load saved deck…" prompt.
- **Loading carries the name.** `_apply_loaded_deck` is the single load path — used by both the opening seed and the saved-decks dropdown — and it sets the cards, writes the deck's name into the name field, and points the dropdown at that entry. The name field is no longer left blank on load.
- **Save overwrites what you loaded.** `DeckMgr.save_deck` replaces by name, so with the name carried across, a bare Save press commits the edit in place; the dropdown is re-pointed at the just-written deck (`_select_deck_in_dropdown`) so a further edit + Save keeps overwriting the same one. Typing a *different* name in the field is the deliberate "save as a copy" path — that is the field's only remaining job.

Dropdown selection is preserved **by name, not index** (`_on_active_deck_changed` → `_select_deck_in_dropdown`): `_refresh_saved_decks_dropdown` re-lists every deck, so a remembered index would slide onto a different deck if the roster changed meanwhile — and that selection is what Set as Active reads. `OptionButton.select()` does not emit `item_selected`, so re-pointing the dropdown never re-enters the load handler.

The **Deck Editor** tab (dev tool, `.tres` files) already worked this way — `_load_editor_deck_from_path` has always filled `_editor_deck_name_edit` — and is unchanged.

### Shop unlocks — a season gate, then three independent routes

Two separate questions, deliberately not the same predicate:

| Question | Predicate | Effect |
|---|---|---|
| Is the card **listed**? | `_is_card_visible_in_shop` | season gate only |
| Can it be **bought**? | `_is_card_unlocked` | greys the tile and disables Buy when false |

**0. The season.** A card whose season the profile has not unlocked is not in the shop at all —
checked *before* everything below, so even an owned copy of a locked season's card can't be traded.
This is the ONE absolute gate: an unreached season is meant to be invisible, filter bar included.
See "Season unlocks" below.

Past that gate, a card is purchasable when **any** of these holds:

1. **Ownership** — the player holds at least one copy (`CardCollectionMgr.has_card`), whatever its
   rarity. This covers every acquisition route outside the bounty track: the post-victory slot machine,
   tournament rewards, datashards, a starter deck.
2. **The bounty track** — `StatsMgr.is_tier_unlocked` for the card's rarity tier unlocks *every* card of
   that rarity (Common from the start, then Odd / Rare / Exotic as the campaign progresses).
3. **A bought unlock** — `StatsMgr.is_card_unlock_purchased`, paid at
   `Constants.EXOTIC_ICON_UNLOCK_COST` (2000 doubloons) for one specific card.

Exotic Icons sit outside route 2 by design — the bounty track never unlocks them wholesale.

**Route 3 exists because route 1 was the only way in.** Before it, an Exotic Icon had to be *won*
off the slot machine to become purchasable, so a player with the doubloons and no luck had no path
at all. Paying the unlock buys the RIGHT to buy that card at its normal (~777) price — it grants no
copy, which is why the price sits far above the card itself: winning one is still the cheap route.
`_can_purchase_unlock` additionally requires the **Exotic bounty tier** to be cleared: the unlock is
a shortcut past bad luck, not past the campaign.

**In the UI.** Locked cards are now LISTED rather than hidden — greyed with a `LOCKED` banner
(`HandCard.set_locked`), still clickable, still previewing normally, because a card you cannot see
is a card whose unlock you cannot discover. The Buy button doubles as the unlock: on a locked Exotic
Icon past the Exotic tier it reads **UNLOCK** with the 2000 cost and calls `_purchase_card_unlock`;
once paid it reverts to **BUY** at the card's own price, so the two-step is visible in one place.
Doubloons are spent in the shop and only *recorded* by StatsMgr, keeping the transaction in the one
place that owns pricing; `mark_card_unlock_purchased` refuses a repeat, and the shop refunds if it
does, so a double-press cannot charge twice.

**The UNLOCKED filter** (`CardBrowserController`, beside GROUP) is what keeps that from cluttering
the shop: **on by default**, hiding every card the locked-predicate reports as locked — so the shop
still opens on exactly what the player can buy, as it did when locked cards were hidden outright.
Turning it off reveals them. It filters on the predicate's *answer*, not on what kind of lock it is,
so it covers any locked card regardless of rarity and will cover future per-card gates for free. The
toggle hides itself on grids with no lock concept (deck builder inventory, deck grid, conjure pool)
via `set_locked_predicate` — a control that can never change anything is worse than no control.

### Bounty tiers are per-season

Every season's Campaign board runs its **own copy** of the rarity-tier track — Common open from the
start, then Odd / Rare / Exotic / Tournament each gated by wins in the tier before it
(`StatsMgr.TIER_PREREQS`). Season 26 used to be all-or-nothing: clearing S25 flipped all five of its
posters at once, so the S26 board arrived already cleared. Now opening S26 hands the player a fresh
board that starts at Common and is worked up exactly like S25's.

The two gates compose, and are not the same question:

| Gate | Asks | Answered by |
|---|---|---|
| Season | does this board/card **exist** for me? | `is_season_unlocked` (S26 ← clear S25 through Tournament) |
| Tier | is this rarity **open** on that board? | `is_tier_unlocked(tier, season)` |

**Storage.** `_campaign_wins` / `_campaign_losses` are keyed by `_tier_key(tier_id, season)`, which
returns the **bare** tier id for Season 25 and a namespaced one (`"s1:odd"`, using the Season enum's
ordinal) for later seasons. Season 25 therefore keeps byte-identical keys, so **every existing save
loads with its progress intact** — and every call site that omits the season still means S25, which
is what the achievements, the banner unlocks and the `/unlock` cheat all want.

Consequences worth knowing:

- Wins are recorded against the season they were won in, so `tier_selected` carries the season from
  the bounty poster all the way to `record_campaign_win` — an S26 Common win must not advance S25's
  Odd tier.
- **Shop cards gate on the card's own season**: an S26 Rare needs S26's Rare tier, not S25's
  (`_is_card_unlocked` passes `card_def.season`). Clearing S25 opens the S26 *board*, plus its
  Commons — not its whole catalogue.
- The unlock announcer walks (season × tier) pairs, skipping seasons the player has not reached, so
  each season announces its own rarities as they land.
- Lifetime stats readouts use `get_campaign_wins_all_seasons()`; the bare per-season getter would
  silently report S25 alone.
- `/opensesame` clears every tier on **every** season's board (it unlocks the seasons first, so the
  announcer sees them as reachable).

### Season unlocks (S25 → S26 → S27)

`StatsMgr` owns the season gate for the whole game. A fresh profile has **Season 25 only**; every other
season is invisible — not greyed out, not "coming soon", absent — until its condition is met:

| Season | Unlock condition | API |
|---|---|---|
| S25 | always | `is_season_unlocked(S25)` → true |
| S26 | clear the S25 bounty board through the **Tournament** tier (win 25 Exotic matches), **or** `/opensesame` | `is_s26_campaign_unlocked()` |
| S27 | `/opensesame` only — it is unreleased content with no in-play path | `is_s27_unlocked()` |
| MOD | always — content packs carry their own load gating | — |

Three entry points, all on `StatsMgr`:
- `is_season_unlocked(season)` — the single question every menu asks.
- `get_unlocked_seasons()` — the season filter a launch context should carry (`CyberGirlMenu` builds
  `GameContext.season_filter` from it).
- `filter_unlocked_seasons(seasons)` — narrows a *requested* filter to what the profile has. A launch
  context's seasons are a **ceiling, never a grant**: `GameLayerMgr.get_active_season_filter()`,
  `TCGMainController._build_season_filter()` and `GuildSelectController._visible_seasons()` all pass
  through it, so no caller can surface a locked season. Never returns empty (falls back to `[S25]`).

Both flags (`s26_campaign_unlocked`, `s27_unlocked`) persist in `stats.json` and serialize into save
slots. `reset_for_new_profile()` clears them, so a new game really does start at S25 alone.

What the gate reaches:
- **Shop** — `_is_card_unlocked` (above); locked-season cards never enter the grid.
- **Guild filters** — `CardBrowserController` hides the whole "S26:" / "S27:" section (title toggle plus
  its guild buttons) for a locked season, and drops those cards from the grid in `_passes_filter`. The
  rows are still *built*, just hidden, so the highlight helpers keep working and an unlock only needs
  `_refresh_season_filter_visibility()`. `set_show_locked_seasons(true)` opts out — used by the
  DevTools-gated Deck Editor tab and Card Editor picker, and by the in-match sandbox debug menus. A
  browser driven by `set_card_source` (deck grids, graveyard, Conjure) bypasses the gate entirely: it
  shows the cards actually in play, and a card on the board is never hidden by a menu unlock.
- **Bounty board** (`CampaignMainController`) — `SEASONS` entries carry a `season` enum; only S25 follows
  the per-tier `TIER_PREREQS` win track, every later season is all-or-nothing on its season unlock. S26's
  five posters therefore read `LOCKED / Win 25 Exotic matches (n/25)` until the S25 board is cleared —
  that line is the Tournament tier's own prerequisite, via `get_unlock_requirement_text("tournament")`.
  `_compute_visible_seasons()` decides which seasons get a *page* at all: a season that is neither
  playable (`available`) nor unlocked is dropped, so the unreleased S27 page — and its Q/E paging
  arrow — do not exist until `/opensesame` reveals them. `_active_page` indexes the visible pages, not
  `SEASONS`.
- **Quickplay deck select** — the S25/S26 tabs always expose the shipped playtest catalogue;
  Campaign progression gates do not narrow this screen.
- **Tournament brackets** — `BracketSelector.is_bracket_unlocked` reads `GameLayerMgr.get_active_seasons()`,
  now narrowed, so S26/S27 acts stay unlisted.
- **Shop-unlock popup** — S26 opening announces through the existing `shop_cards_unlocked` signal under
  `StatsMgr.S26_SHOP_KEY`, counting the S26 cards across every rarity tier already cleared.

Route 1 previously applied to Exotic Icons ONLY, so a Rare card won off the slot machine stayed
invisible in the shop — unsellable, and unbuyable as a second copy — until the Rare bounty tier came in.
Because ownership is itself an unlock, buying or selling can change what belongs in the grid, so both
handlers call `CardBrowserController.refresh_visibility()` (a cheap re-filter of the loaded pool, not a
reload) after the collection changes.

Selection cursor: each grid (`CardBrowserController`) tracks a highlighted "cursor" card — the active grid paints it with `HandCard.set_selected` (gold glowing border) and re-anchors it across filter/sort/lazy-load via `_reconcile_selection`, so the highlight (and the Shop preview that follows `card_selected`) is never blank. The grid auto-selects its first card on activation (`set_selection_active` / `select_first_card`, deferred until the pool streams in). The cursor is driven by the mouse (a click routes through `_select_visible_index`) or the arrow keys: `DeckBuilderController._input` handles them ahead of focus traversal — left/right walk a row, up/down step by `get_selection_columns()` — and is skipped while a `LineEdit`/`TextEdit`/`OptionButton` holds focus. The Shop tab's catalogue is always the active grid; the Deck Builder tab starts with the inventory active and **TAB** swaps the cursor to the deck grid and back (clicking a card in either grid also makes it active, mirroring TAB).

The ProfileBar's Shop button is a no-op inside the deck builder itself (`shop_navigation_enabled = false`) — reopening would spawn a second builder and reload the whole catalogue.

Lazy-load reveal order and the guild filter buttons both follow `Constants.GUILD_LOAD_ORDER` — a single hand-authored list grouped by season (S25 → S26 → S27, ordered within each season). Cards whose faction isn't listed (mods) stream in last. Each pooled card gets its final `custom_minimum_size` set *after* `add_child` (HandCard's `_build_ui` resets it on `_ready`), so cards render at full size as they appear rather than squished until load completes.

## DeckXL mode (XL decks + the S25 XL board)

DeckXL "simply doubles all deck limits": an XL deck is **80 cards** with every copy cap doubled
(minions 20/20, gear/Specials 10/6, and RARE/EXOTIC cards and Icons 2 each). Thus any two legal
Standard decks can be combined without a copy-count violation. Rules live in `Constants.DECK_RULES` (`DeckMode.XL`, and
`DeckMode.RAINBOW` at 80 cards, whose `copy_multiplier` / `copy_multiplier_by_size` entries
`DeckDefinition.validate()` consumes). The five emergent build styles — PILLARMAX / MONO-DUO /
MONO-TRIO / DUO / RAINBOW — and their shipped opponent pools are documented in
`shared/data/decks/README.md` → "The S25 XL bounty pools"; the balance sweeps that weigh them
(including the rainbow "brokenness" ranking) are `docs/XL_SWEEP_0.5.0.md`.

- **Deck Builder**: the top bar's leftmost **Format: Standard / XL** toggle flips the working
  limits and swaps the saved-deck dropdown between `DeckMgr`'s two stores (`save_deck` vs
  `save_xl_deck`, independent active decks). Loading any deck bigger than 40 cards auto-switches
  the builder to XL. XL decks persist in the same `decks.json` under `xl_decks` /
  `active_xl_deck`.
  - **Fusing decks.** In XL mode the saved-deck dropdown grows a second section listing every
    saved STANDARD deck; picking one **appends** its 40 cards to the working deck instead of
    replacing it, so an XL deck is built by dropping two 40s in (the same deck twice is a
    PILLARMAX, two guilds' decks a DUO). The dropdown snaps back to its placeholder after an add
    so the same entry can be picked again.
  - **Overfill, then gate.** XL deck limits (size, copy caps, Icon/Minion counts) are ADVISORY
    while building — the working deck may overfill past 80 and past the copy caps so two decks can
    be fused and then trimmed. Legality is enforced at the **Save button**, which disables itself
    and lists every unmet condition in its tooltip (`_deck_save_blockers`, judged by
    `DeckDefinition.validate(DeckMode.XL)` plus an ownership check). Ownership is NOT relaxed:
    fusing two copies of one deck needs two copies of its cards, and the singleton
    RARE/EXOTIC Icons a duplicated deck doubles are named by the gate so they can be swapped out.
  - **Multi-guild pillar readout.** The `DeckPillarStrip`'s MINION PILLAR section is rebuilt per
    deck rather than fixed at three cells: pillars are gathered across every guild the deck fields
    minions from (densest guild first, canonical pillar order inside a guild), each cell is plated
    in **its own guild's colour**, and lines wrap at `MAX_PILLARS_PER_LINE` (5) — an 18-pillar
    rainbow deck lays out as four lines. Unused pillars are kept as blanks only while the deck runs
    fewer than `MIN_PILLAR_SLOTS` (3) pillars; past that the blanks are dropped and the real
    pillars take the slots. `MinionPillarBars` (in-match deck popup, starter picker) follows the
    same rules. Regression gate: `godot --headless tools/verify_deckxl.tscn`.
- **Campaign**: the bounty board's **Season 25 XL** page (between S25 and S26) replays the S25
  ladder against XL opponent pools with the unlock track **doubled** (10/20/30/50 wins — see the
  `xl_*` entries in `StatsMgr.TIER_PREREQS`). Its StatsMgr tier ids are `xl_`-prefixed
  (`_storage_tier_id`), so its counters never feed the standard S25 track. XL bounties are played
  with the **active XL deck**; until one is saved every XL poster locks with a pointer at the
  Deck Editor toggle.
- **Sim**: `tools/tcg_sim/sim_matches.gd` grew `--deck-mode=standard|xl|rainbow` (legality mode)
  and comma-separated `--decks=` folder unions for the XL sweeps.

## Deck Editor (developer tool)

Reached from the deck builder's shared EditorNavBar **DECK EDITOR** button — surfaced only once the Mods submenu's single **DEV TOOLS** toggle is on — the Deck Editor is a **third tab (`Tab.DECK_EDITOR`) of `DeckBuilderController`** (`deck_builder_controller.gd`), sitting beside SHOP and DECK BUILDER; there is no separate `DeckEditorController` class or `deck_editor.tscn` scene. The EditorNavBar's DECK EDITOR view routes to `_set_active_tab(Tab.DECK_EDITOR)`, which swaps in the editor's own deck grid in place (no reload — all three tabs share this scene's catalogue). It's a developer-mode editor for the game's *pre-authored* deck `.tres` files and shares the deck builder's three-column chrome (left column 20% | card catalogue 40% | current deck 40%), the left column's tabbed **FILTERS | CONTROLS** pages (its relocated vertical filter bar, plus the CONTROLS page every deck action now lives in — see below), the right-click detail preview, and the TAB / arrow-key selection cursor. The player-facing Deck Builder tab is unchanged and still opens from the ProfileBar's Shop button.

Differences from the Deck Builder tab:
- **No buy/sell.** The Deck Editor tab is the full-screen editor; unlike the Shop tab it carries no Buy-Sell panel — just the catalogue and the editor's deck grid.
- **Full catalogue, ungated.** The card grid shows every card (`set_owned_only(false)`, `set_season_filter(-1)`) regardless of ownership or campaign unlocks, so any card can be dropped into any deck. No composition caps (size / copies / Icon / Minion) — a developer may build whatever a deck needs; the header shows live `(N cards · XI YM)` counts.
- **Deck picker.** A dropdown grouped by source directory (`DECK_DIRS`) lists every shipped deck by `deck_name`. `_editor_picker_entries` is kept index-parallel to the popup items (placeholder + separators carry an empty path) so selecting a real entry loads its `.tres`. S25 `common/`, `odd/`, `rare/`, and `tournament/` entries are marked **[GENERATED]** and are read-only here: `sync_s25_campaign_decks.py` derives them from the same-basename deck under `exotic/`, so accepting direct edits would make them appear to save and then lose Icons/support cards at the next sync. The status line points to that Exotic source; S25 Exotic, S26, starter, and XL decks remain directly editable.
- **Writes back to disk.** Save mutates the loaded `DeckDefinition` in place (so the cached copy the rest of the game reads stays in sync — no project reload) and `ResourceSaver.save`s it back to its source `.tres`. Reload re-reads past the resource cache (`CACHE_MODE_REPLACE`) to drop unsaved edits. The deck-name field is editable and persisted; the filename is unchanged.
- **Preserves unknown card IDs.** Card IDs not present in `CardDatabase` (e.g. the stale `icon_decks/` test decks) can't render in the grid but stay in the working list and survive a save; the header flags them as `+N unknown` so they aren't silently dropped.

## Card Editor

**Entry points.** The Card Editor is reached from the shared EditorNavBar's **CARD EDITOR** button (in the
deck builder / deck editor, once the Mods submenu's DEV TOOLS toggle is on), from the IconsTD / Empire Icon
`EditorTabHost`'s Card Editor tab, and directly from the **title screen** (`main_menu.gd` → "Card Editor"),
which opens it as a full-screen overlay and wires its nav bar's BACK / Shop / Deck Builder / Deck Editor
buttons (so none are dead) — mirroring the in-game `ProfileBar` host.

**Three columns** (`card_editor_controller.gd`). The **far-LEFT** panel is the **CONTROLS column**
(`_setup_controls_panel`, fixed ~190 px): every button the screen has, one per line — the DECK EDITOR /
CARD EDITOR nav chips, Load card, Summary, and the six card actions (Save to Core, Save Mod, Reload,
+ New, Clear All, Delete) — with the transient save-status line beneath. All of them are built at one
height and fitted to **one shared font size** (`normalize_button_fonts` across the whole column,
including the nav chips via `EditorNavBar.get_buttons()`), so only COLOUR distinguishes them: green dev
chips, green Load card, gold Summary, green Save to Core, orange Save Mod (`MenuStyle.style_mod_button`
— it writes mod content), red Clear All / Delete. They used to be split between a top bar shared with
the nav chips and a wrapping bottom action bar.

The **MIDDLE** panel is the full card-detail preview (`CardDetailCreaturePanel`): it fills the body's
full height and is only as wide as a 5:7 portrait card needs at that height (`_resize_preview_host` sets
its `custom_minimum_size.x = height·5/7` on resize, so the editor panel claims the rest of the row). The
**RIGHT** "dynamic" panel is now the swappable **live edit container** alone, with the panel's full
height.

**Fullscreening a preview box.** The 2D crop editor and the 3D turntable each carry a fullscreen button
that reparents the whole box into a `FullscreenReparentOverlay` (on a `CanvasLayer` above everything) and
back, so their wiring survives. That overlay must set its anchors with
`set_anchors_and_offsets_preset` — `set_anchors_preset` defaults to `keep_offsets = true` in Godot 4, and
called from `_ready()` (already in-tree, still 0×0) it pins offsets that cancel the anchors, leaving a
0×0 "fullscreen" panel in the top-left corner over the profile bar. Guarded by
`tools/probe_editor_fullscreen.tscn`.

**The dynamic panel is click-driven.** The preview runs in interactive mode
(`CardDetailCreaturePanel.set_interactive(true)`, off for every other use of the panel) and emits
`region_clicked(<region>)` when a card region is left-clicked. `_on_preview_region_clicked` swaps which
mode panel shows **and** highlights the clicked region on the card (a golden border drawn by the panel's
`set_highlighted_region` over the region's rect — a single top_level overlay repositioned on resize / card
refresh):

| Click on the preview… | …shows mode | Contents |
|---|---|---|
| Card **art** image | ASSETS | the 2D crop-framing editor + 3D object box + the shared asset grid |
| **Stats** bar (top) | STATS | base stats (HP / DMG / SHD / SPD spinners) |
| **Name** row beneath the art, or the type/guild **footer** bar | IDENTITY | card name + identity (guild/type/rarity/living/season/subclass/tag) + the derived-keywords readout |
| **ATK** cell | ABILITY_ATK | the attack stance editor |
| **DEF** cell | ABILITY_DEF | the defense stance editor |
| **Passive** cell | PASSIVE | passive ability + flavor text |

All mode panels are built once (`_build_edit_modes`) into a plain `_edit_host` Control and toggled by
visibility (`_show_edit_mode`) — every section builder still runs so the whole load / apply / save pipeline
(and every form-widget reference) is unchanged; only *where* the sections live moved. STATS/IDENTITY/ATK/
DEF/PASSIVE are vertical scrolls; ASSETS and the inline **SUMMARY** (below) fill the bounded container.
Responsive form fonts scale off `_edit_host` width.

**Form dropdowns mirror the card's badges.** The IDENTITY **Living** dropdown and each ability section's
**Type** (attack-type) dropdown carry the same glyphs the card detail view shows — Living/Undead/Mech
(heart/skull/cog, `Constants.get_living_type_icon`) and Melee/Ranged/Spell (sword/bow/pentagram,
`Constants.get_attack_type_icon`). Because those glyphs are dark ink built for a *light* badge, the editor
composites each onto the card's light-grey badge backing (`_make_badge_thumbnail`) before handing it to
`add_icon_item`, so it reads as a thumbnail on the dark dropdown; `ThemedDropdown` caps the icon size.
The Guild/Rarity dropdown faces stay tinted to their signature colour; the **element** dropdown faces and
the resistance **checkbox** labels are element-coloured AND wrapped in a white outline
(`_apply_element_text_style`) so the dark element colours (POISON is pure black) stay legible.

**Projectile VFX controls.** Each ability section (ATK / DEF / PASSIVE) also carries a **Projectile** dropdown
(Auto/Ball/Bolt/Cone/Beam/Burst/None → `CardAbility.projectile_shape`, ids matching `ProjectileShape.Kind`)
and a **VFX Size** spin (`vfx_scale`, 0.25–4.0). These are built by the shared `_add_projectile_controls`
helper and round-tripped through `_apply/_load_projectile_controls`, `_merge_ability_from_ui`, and
`CustomCardCodec.ability_to_json/from_json` (written as an int so it reloads straight into the dropdown;
`ModLoader` also accepts shape names). They drive the unified palette×shape tracer look in Icons TCG / IconsTD
(see **Attack Arrows**) — cosmetic only, never touching stats, abilities, or economy.

**Base stats also edit inline on the card.** The four stat numbers on the card's top bar are inline-editable
(`set_editable(true)`, stats-only): clicking one opens a compact, **stat-coloured** textbox (≈3 characters
wide, centred on the number) flanked by **−/+** step buttons (also stat-coloured) that step the value by ±1.
Typing or stepping commits live through `edit_committed(path, value)`; a stat click also surfaces the STATS
panel + highlight (the whole top bar reads as one region). Everything else on the card face is
mouse-transparent so clicks fall through to its region container — name/abilities/identity are edited only
in the dynamic panel.

**Top bar:** the green **Load card** button (opens the card-grid picker) beside the gold **Summary**
button. The dynamic panel's contents are otherwise switched by clicking card regions, not from here.
**Bottom bar:** the action buttons in a wrapping `FlowContainer` — Save to Core, Save Mod, Reload, Clear
All, + New, Delete — with the transient save-status line beneath. `_apply_all_fields()` calls
`_apply_identity_fields()` first so programmatically set identity widgets (loading a card) propagate into
the live preview definition, not just user edits.

**Summary panel (inline `SUMMARY` mode).** The **Summary** button swaps the dynamic panel to the
`SUMMARY` edit mode — the stat overview / 1-vs-1 comparison (`CardSummaryPanel`) shown *inline in the
dynamic panel*, not as a popup overlay. `CardSummaryPanel.embedded = true` drops the popup chrome (dim
backdrop, centring, Close button, Escape-to-close) and lets it fill `_edit_host` like the other mode
panels; it carries the same charts and the **Compare…** action (which opens the Load-card picker in
`compare` mode and feeds back a second `CardSummaryProfile` for the side-by-side view). The summary maps
to no card region, so opening it clears the golden region highlight; clicking any card region leaves it
for that region's editor. (`CardSummaryPanel` keeps its standalone popup mode for any non-embedded host.)

Beyond the stance windrose / potentials bar / stat-budget donut / damage-ramp line, the single-card
view carries the card's slice of the **balance-audit metrics** (`CardSummaryProfile` delegates to
`TCGDeckMetrics`, so a card's numbers sum to its deck's numbers in the Deck Stats tab): a second KPI
row (Spawn Cost, Resist Retention vs two stacked 50% resists, Element Pressure = expected stacks per
hit), a **Combat roles** chip row naming the keyword-tech buckets the card feeds (Burst / Guard /
Aura / Sustain / HP Scaler, hover for the exact keywords, chips in the matching deck-pillar hues),
and an **Incoming Damage Survival by Element** windrose (vs-melee and vs-ranged series over the ten
elements — smaller shape = tougher; HEAL vs an Undead body spikes past 100%). The comparison view
overlays the same survival windrose for both cards and adds spawn cost to each card's readout line.
Because the Summary button rebuilds its profile on every press (after `_apply_all_fields()`), the
charts always reflect the current unsaved edits — edit, press Summary, see the shape move.

- **Load card popup** is a **filtered card grid** — the same `CardBrowserController` the shop and deck
  builder use, complete with the Source/Type/Rarity/Guild/Sort filter buttons — hosted in a large centred
  popup over a dimmed backdrop (`_ensure_card_picker`, built lazily on first open; ESC / Close / click-away
  dismiss it; `SideFilterLayout` lifts the filter bar into a narrow left column, matching the sandbox card
  pickers). **The overlay is added to the tree _before_ `SideFilterLayout.install()` runs** — the lift only
  works once the browser's `_ready()`/`_build_ui()` has built the filter bar, which fires only in-tree; if it
  ran detached, `get_filter_bar_container()` returns null, the lift no-ops, and the (vertical) filter bar
  builds full-width across the top of the grid instead. It shows the full catalogue — core cards plus every loaded mod, including the player's custom
  cards. A **single click** loads the card and closes (`_on_picker_card_selected`). Routing
  (`_load_card_from_browser`): a custom card (id prefixed `mod__custom_cards_`) loads from its `cards.json`
  entry via `_load_card_for_editing` so Delete / Reload / Save Mod keep targeting it; everything else runs
  `_load_core_card_for_editing`, which populates every field from the `CardDefinition` resource
  (`_load_ability_from_resource` for the stance/passive abilities, `CardDatabase.get_card_texture` for the
  art) and remembers the card's `resource_path` so a later Save to Core writes back to it. The grid is
  rebuilt (`CardBrowserController.rebuild_pool` via `_refresh_card_picker`) after each Save / Delete so new
  or removed cards appear on the next open. The HP/SPD spin minimums are 0 (not 1) so GEAR/SPECIAL core
  cards — which carry `hp=0`/`speed=0` — round-trip without being clamped, and the living-type dropdown
  includes **Mech** for S27 cards.
- **Save Mod** (`_on_save_pressed`) writes a per-profile custom mod card to
  `ProfileMgr.get_custom_cards_dir()` (`cards.json` + `mod.json` + art) and hot-reloads it through
  `ModLoader`.
- **Save to Core** (`_on_save_to_core_pressed`) writes the card back to the shipped `.tres` files via
  `ResourceSaver`. Editing an existing core card overwrites only the editor-managed fields on its loaded
  resource — `_merge_ability_from_ui` merges ability edits onto the existing `CardAbility` resources (or
  nulls a blank section) so fields the editor doesn't expose (gear/special abilities,
  companion ids, doubloon cost, targeting, splash) are preserved. A brand-new core card derives its id
  from the name and its folder from `Season`/`GuildFaction` enum keys (which lowercase exactly to
  `shared/data/cards/<season>/<guild>/`). After saving it upserts the card into `CardDatabase._cards` (and
  points `_texture_cache` at any selected art) so the edit is live in-session without a reload. A
  transient status line in the bottom bar reports both saves.
  Selecting `PIP_MELEE` in any ability form relabels its existing Element dropdown to **Pip Element**
  and reveals a **Pip count** spinner. The count writes `CardAbility.stack_count` and is included in
  custom-card JSON, so preview, core-save, mod-save, and reload all retain the authored ward payload.

### Card3D — the per-card 3D-object editor

The **3D-object box** sits beside the 2D crop box inside the **ASSETS** edit-mode panel (reached by
clicking the card-art region) and edits the card's optional 3D representation. The 3D model lives on the **Icons & Minions** card itself (`CardDefinition.model_shape` +
`CardDefinition.model_scene` + `CardDefinition.model_character_id`, the "3D Model" export group) — **not**
on any mini-game layer — so any layer that renders a card as a world object reuses it through
`shared/util/unit_model_factory.gd`. Empire Icon's units are the first consumer (`ei_unit.gd` →
`UnitModelFactory.build(definition)`); a future 3D TCG board would share it unchanged.

The panel is a turntable `SubViewport` (orbit-drag / wheel-zoom / double-click-reframe, mirroring the EI
Faction Editor viewer) rendering `UnitModelFactory.build_fresh(_preview_definition)` — the *uncached*
sibling of `build()`, so faction / rarity / shape edits aren't masked by its `(id, shape)` cache — framed
to the model's `GlbLibrary.merged_aabb`. Beneath it the shared **AssetPickerGrid**, scoped to
`AssetCatalog.AssetType.CHARACTER`, lists **only the developer's Save-to-Core characters** (the
`CharacterDef` `.tres` under `res://shared/data/characters/`) — **not** raw GLBs (witch.glb, suit.glb,
hairstyles, …). Each cell is a live thumbnail: the grid renders the *built* character (base rig +
cosmetics + loadout) off-screen via `ModelThumbnailer.request_built`, keyed by character id, through
`UnitModelFactory.build_character_by_id` (the public seam over the same injected avatar builder). Picking a
cell sets `model_character_id` (the CharacterDef id, resolved from the `.tres` so it survives an id ≠ file
stem) and clears any `model_scene`; an unmapped card renders the procedural primitive. `model_scene` /
`model_shape` remain valid `CardDefinition` fields — a card authored with a GLB still renders and
round-trips through both saves — but the editor's picker no longer assigns GLBs, and a character takes
precedence over a `model_scene` in `UnitModelFactory`. The grid re-scans after a Save-to-Core (the creator
calls `AssetCatalog.invalidate(CHARACTER)`), so a newly saved character appears without a restart.

A character maps the **base rig + cosmetics + worn loadout**, not a GLB, so it can't be a `PackedScene`.
`UnitModelFactory` builds it through a **dependency-injection seam** — `register_character_builder(cb)`
holds a `Callable` the ff27 layer supplies (`PlayerAvatar.build_card_model`, registered in the
`PlayerCharacter` autoload's `_ready`). This keeps `UnitModelFactory` / `GlbLibrary` ff27-free (the "delete
`ff27/` and the shared layers still work" invariant); when no builder is registered a character-backed card
falls back to its `model_scene` / primitive. The character model is built fresh per spawn (never cached —
heroes, not mass units) with its feet at y=0.

The mapping persists through **both** saves: Save to Core writes `model_scene` / `model_shape` /
`model_character_id` onto the `.tres` (ResourceSaver stores the GLB as an ExtResource and the character id
as a plain StringName, so Empire Icon picks them up on reload); Save Mod writes the GLB's res:// path **or**
the character id + `model_shape` into `cards.json`, which `ModLoader._convert_mod_card` re-loads.

**Live with every card load.** The 2D crop box and the 3D-object box sit side by side in the ASSETS
panel, so both must reflect the card being edited. The turntable therefore stays LIVE (rendering its
current model) whenever ASSETS is the visible edit mode — not only when the 3D box is the active
selection — and `_refresh_all_previews` rebuilds the model whenever ASSETS is showing, so loading a card
(or a faction / rarity / shape edit) updates the 3D box immediately even while the 2D box is selected.
It only auto-**spins** (`_process`) while the 3D box itself is the active selection, via
`ModelTurntableViewer.set_active(active, spin)` (a one-arg call keeps the original render-and-spin
behaviour); the viewport parks (`UPDATE_DISABLED`) when ASSETS is left. The shared asset grid that picks
the art (2D) / object (3D) sits in a vertical `ScrollContainer`, so the mouse wheel scrolls its thumbnails
instead of clipping at the top.

## In-match info popups (the three back-row squares)

All three non-creature squares in the back row open a read-only popup on a plain click. They share
one modal flow — a full-rect click catcher under a centred framed panel, dismissed by the Close
button, a click outside, or Escape — and none of them can change the match.

| Square | Popup | Owner |
|---|---|---|
| Graveyard | Every card in that graveyard, as a card grid | `GraveyardMenusController` (`icons_tcg/scripts/battle/graveyard_menus_controller.gd`) |
| Deck | Cards Left `N / total`, Max Hand Size, Draw Per Turn | `BattleInfoPopups` (`icons_tcg/scripts/battle/battle_info_popups.gd`) |
| Identity | Name, deck name, and the deck's `DeckPillarStrip` | `BattleInfoPopups` |

Notes that are easy to get wrong:

- **The deck square's "total" is the size the draw pile started at**, not `DeckBuilderController.DECK_SIZE`.
  `CardBattleController.setup_match` records `board_state.get_deck(side).size()` immediately after
  `TCGMatchManager.setup_match` and before `start_match` deals the opening hands, so a deck that lost
  a card to a bad id still reports an honest denominator. The other two rows are the engine constants
  `Constants.MAX_HAND_SIZE` (7) and `Constants.CARDS_DRAWN_PER_TURN` (3), read rather than restated.
- **The identity popup reuses `DeckPillarStrip`** — the same component the deck builder pins under its
  deck list — so a deck's nine pillars read identically in the builder and at the table.
- **A remote human's pillars are withheld.** They are computed from the card list, and the host must
  not be able to read a LAN opponent's deck off the board mid-match. The name rows still show (the
  identity square already displays both). The AI's deck is public — the bounty board shows it — and
  the local player's is their own, so the block is exactly `remote_opponent` for seat two and
  `remote_player_one` for seat one (a both-seats refereed match, where this machine is a neutral host).
- **The identity square keeps its combat meanings.** It is a face-attack target, a face-targeting
  Special's confirm click, and the arrow-preview commit. The popup opens only on the fall-through
  branch **and only when nothing was selected**: a click that cancels a selection just cancels, so
  "click away to deselect" never costs an extra dismissal.
- Both popups sit at `z_index` 20, above the hand panel's 10. Sibling order is not enough — the hand
  panel sets an explicit `z_index`, which outranks it.
- Viewer mode (LAN guest / spectator) is unchanged: `_on_deck_or_graveyard_clicked` and
  `on_graveyard_clicked` both return early for `is_viewer`, and the identity click routes to
  `BattleViewerController` as before.

## Hand panel visibility

The hand is an overlay covering the bottom `HAND_PANEL_HEIGHT_RATIO` (30%) of the screen — which
includes the player's own back (Icon) row — so it is slid out of the way whenever it would hide
something the player needs to watch. Three rules drive it, all in `CardBattleController`:

| When | What |
|---|---|
| The player's PLAY phase opens (`_on_play_phase_started`) | slide fully out |
| **The opponent's turn opens** (`_on_turn_started`, `is_player == false`) | slide fully away, so the whole field is visible while the AI acts |
| An Icon is selected (`_set_hand_peek`) | drop to `HAND_ICON_PEEK_RATIO` (half), uncovering the Icon row while the cards stay reachable |

All three go through `_slide_hand_to()`, a real translation of `offset_top`/`offset_bottom` over
`HAND_SLIDE_SECONDS` rather than a fade, so the eye can follow where the cards went. The ↑/↓ arrows
override any of them at any time. The LAN viewer path applies the same open-on-your-play-phase /
close-otherwise rule from `apply_snapshot`.

**The half-drop is no longer Icon-only.** *Any* card that is picked up and now needs a square —
Icon, Minion, Gear or Special — drops the hand to `HAND_ICON_PEEK_RATIO`, because the panel covers
the back row outright and the bottom of the player's own front row, and you cannot aim at a board
you cannot see. It is applied once, at the tail of `_select_hand_card`, gated on
`has_pending_target_selection()` rather than repeated per card class.

**Cancelling raises it back.** `_cancel_current_selection` ends the peek *and* re-expands a collapsed
hand, so "Escape, look again, pick something else" costs one key instead of Escape plus a hand
toggle. Scoped to the player's own PLAY phase — a cancel firing while the AI moves has no hand to
raise and must not shove one on screen.

## Keyboard & controller

The whole match is playable without a mouse. One helper owns it — `BattleKeyboardNav`
(`icons_tcg/scripts/battle/battle_keyboard_nav.gd`) — and the rule it is built on is that **it never
implements a game action**. Every confirm it makes dispatches the same `CardBattleController` handler
a mouse click would (`_on_hand_card_clicked`, `_on_board_slot_clicked`, `_on_identity_clicked`,
`_on_deck_or_graveyard_clicked`, `GraveyardMenusController.on_graveyard_clicked`). A rule change
lands in one place and both input methods inherit it; they cannot drift.

| Key | Pad | Meaning |
|---|---|---|
| ↑ / ↓ (nothing selected) | d-pad / stick | Raise and lower the hand panel |
| ← / → (nothing selected) | d-pad / stick | Walk the hand (wraps — it is a short strip) |
| `tcg_select` (SPACE) | A | Pick up the card under the selector; press again on a square to commit |
| arrows (card held) | d-pad / stick | Move between **legal squares only** |
| `tcg_freeform` (F) | L3 | Unpin the arrows — roam every square, valid or not |
| `tcg_select` in freeform | A | Open that square's details |
| ESC, or a click off a playable square | B | Cancel; the hand comes back up full |

**Three modes, and the only difference is which squares the arrows may visit.** HAND walks the hand.
BOARD is *pinned to the highlighted target set*, so the cursor cannot be steered at an illegal
target and confirm is always safe to press. FREEFORM takes the pin off. Freeform is a *look-around*
mode, not a play mode, and is deliberately available during the opponent's turn — a controller player
needs some way to read the board while the AI moves.

**The selector is an overlay, not a highlight.** `BattleCursorOverlay`
(`icons_tcg/ui/battle_cursor_overlay.gd`) draws pulsing gold corner brackets over the *focused
control's* global rect and follows it every frame. Two reasons it is not a fifth `set_highlight`
colour: the board's highlights are StyleBox overrides that `clear_all_highlights()` repaints
wholesale, so a cursor painted that way would be erased by any repaint; and the cursor has to compose
**with** those highlights — sitting on a valid spawn slot must read as "this yellow slot, the one I
am on", not replace the yellow. Following the rect also means it rides the hand's half-second slide
for free.

**Which squares are "legal" is tracked, not inferred.** `GameBoardController` records every control
it paints as a target (`_mark_highlighted`) and exposes `get_highlighted_controls()`. Reading the
state back off the slots was not an option: `clear_all_highlights()` repaints through a different
path than `CardSlot.set_highlight()`, so a slot's own `_highlight_type` goes stale.
`get_focus_cells()` is the matching enumeration of every navigable square, in reading order, with
the back row's asymmetry (both graveyards face centre, both decks face the edge) stated structurally
rather than sorted by x — the cells are enumerated before the first layout pass, when every rect is
still zero.

**Moving the cursor is the keyboard's hover.** It drives the same previews and damage tracers a mouse
would (`hover_for_nav` → `BattleHoverPreview`), so a controller player sees what a mouse player sees.

### Reaching the rest of the screen

Most of the game's distinctive buttons are a `PanelContainer` + `gui_input` rather than a `Button`,
because a themed Button cannot carry the branded fill/border/hover treatment without fighting the
theme. The hidden cost is that a bare Control defaults to `FOCUS_NONE` and a handler reading only
`InputEventMouseButton` has no keyboard path at all — **every one of those buttons was unreachable
without a mouse.** `PanelButtonFocus` (`shared/ui/panel_button_focus.gd`) fixes all three halves at
once: it makes the host focusable, activates it on `ui_accept`, and draws a focus ring (a focusable
control whose focus you cannot *see* is not navigable). It is an overlay child rather than a stylebox
swap, because the host's panel box is rebuilt by its owner on every hover and would erase a ring
painted into it.

Attached today to: the top bar's speaker and speed buttons, the ProfileBar's SHOP / DECK / `>_` /
profile row / banner, and `HandCard` — that last one covers the battle hand, the deck-builder grid,
the card browser, the conjure/graveyard viewer and the sandbox picker in a single place. It does not
collide with the battle's gold cursor: `CardBattleController._input` consumes the arrows and Tab, so
Godot's focus walk never sees them during a match.

## Animation speed

Settings → Video → **Animation Speed** (Instant / **Fast** / Slow) is the pause the battle inserts
between one visible move and the next. It is the single pacing knob for both sides: it sets
`TCGMatchManager.ai_action_delay` (every `await` in the engine that exists purely so a move can be
watched) and the player's own sequential face-attack volley in `_resolve_sequential_attacks`. Seconds
live in `CardBattleController.ANIM_SPEED_SECONDS`; the option labels live in `MiniGameSettings.VIDEO["tcg"]`.
The match follows `video_changed` while running, so changing it from the pause menu re-paces the next
move. LAN matches and `tools/tcg_sim/` always run at zero. See `docs/systems/settings.md`.

It is also **one press away on the top bar**: a `SpeedButton` sits beside the mixer speaker and
cycles `>` Slow → `>>` Fast → `>>>` Instant, because pacing is a thing you change mid-match and a
modal is too far to reach for it. It writes the same setting through `set_video` and holds no state
of its own, so it and the Settings row cannot disagree.

The multi-part presentation delays follow the same knob: `BattleResultsPresenter._step_delay()`
(momentum hops, splash spatter, the parry return tracer) is `animation_delay() * 0.6` — exactly the
old hardcoded 0.3 s at the Fast default, 0.6 s on Slow, one frame on Instant. Replay playback
(see "Match History & Replays") has its own ×0.5–×4 speed control and does not read this setting —
a recording made at Instant replays at full per-action granularity regardless.

## Hotkeys

SPACE: select / confirm (see "Keyboard & controller"). F: freeform navigation. TAB: toggle combat
log. ENTER: end phase. Arrows (and a pad's d-pad / left stick) drive the gold selector. All of them
are guarded against firing when popups are open or text inputs are focused.

The four named actions are the rebindable `tcg_*` rows in `MiniGameSettings`; `_input` matches the
**actions**, not raw keycodes, which is what makes the Settings popup's Controls tab live. Direction
rides the built-in `ui_*` actions instead, so a controller's d-pad and stick come along for free —
see `docs/systems/settings.md` → "The Icons & Minions row set".

ESCAPE is handled by `_handle_escape()` in priority order (so it works even while an overlay menu is open): (1) a quit confirmation dialog is up → let it handle its own Escape; (2) a sandbox debug menu is open → close it; (3) the graveyard / conjure viewer is open → close it (**every game mode**, not just sandbox); (4) the Deck / Player info popup is open → close it; (5) an in-progress selection exists (a card, attacker, …) → cancel it; (6) otherwise, in the normal game with nothing to dismiss → mirror the X / exit button (the quit confirmation dialog).

## Tournament Bracket (Double Elimination)

The Campaign **Tournament** tier runs an 8-entrant **double-elimination** bracket instead of a
single match. It is built from three reusable, host-agnostic pieces so a future Multiplayer
tournament mode can adopt them unchanged:

- **`tournament_run.gd` (`TournamentRun`, RefCounted)** — the pure bracket model. A fixed 8-seed,
  single-grand-final double-elim graph (`MATCH_ORDER` W1–W7, L1–L6, GF) where each match's two
  input slots are *sources* (`seed` / `winner of` / `loser of` an earlier match). The human player
  is seeded at index 0; the other 7 entrants are AI. The host plays only the player's matches as
  real battles (`next_player_match()` → `report_player_result()`); every other match is
  `auto_resolve_ai()`'d by a per-run seeded RNG, so the bracket fills in around the player and a
  redisplay never re-rolls a settled match. A Winners-bracket loss only drops the player to the
  Losers side; a second loss (any L match, or the GF) sets `player_eliminated()`. Winning the GF is
  `player_won_tournament()`.
- **`tournament_bracket_view.gd` (`TournamentBracketView`, Control) + `tournament_bracket_canvas.gd`**
  — the drawn bracket. Match nodes are profile-picture entrant slots (art via
  `CardDatabase.get_card_texture` on each entrant's `profile_card_id` — the player's from
  `DeckDefinition.get_profile_card_id`, a rival's from its rolled card). The canvas draws orthogonal
  connector lines coloured by bracket (Winners gold, Losers slate, GF white). The player's next match
  is highlighted. Pure component: emits `next_match_requested` / `back_requested`, driven only
  through `setup(run)`.
  - **Two Q/E pages, not one screen.** The Winners tree is the **left** tab and the Losers tree the
    **right**, switched with the project-standard `cybergirl_tab_left` / `cybergirl_tab_right` (Q/E)
    actions or by clicking a tab name — the same cross-slide paging the Player Profile and Campaign
    screens use (`_change_tab`, `TAB_SLIDE_OFFSET` / `TAB_SLIDE_DURATION`). This is a legibility fix,
    not just organisation: because the canvas is scaled to fit, drawing both regions at once forced
    the scale down until the portraits rendered at **~48px** on a 1080p screen. One region per page
    roughly halves the natural height and **doubles the fit scale** — measured at 8 entrants on a
    1080p screen, the portraits go from ~48px to **~99px (Winners) / ~128px (Losers)**.
    - The **Grand Final appears on BOTH pages** — it terminates each tree — and takes the column
      immediately after its page's last. Its connector is drawn only from the feeder that lives on
      the page you are looking at; the off-page feeder is skipped simply because it is absent from
      that page's position table (`_maybe_line`'s `pos.has(ref_id)` guard).
    - The active page is **auto-selected from `run.player_current_bracket()` on every `setup()`**, so
      the board always opens on the half the player is actually in — including the moment they drop
      to Losers. Q/E paging stays live for read-only viewers.
    - Per-page state (`_tabs`) carries its own canvas, natural size, position table **and label
      registries**, because the two pages fit at *different* scales and so derive different font
      sizes. `_unhandled_input` deliberately does **not** touch Escape — the host controller owns it.
  - **Fills the screen.** Each page is laid out at a natural size, then uniformly scaled to FIT (and
    centred in) the view area (`_fit_tab`, re-run for every page on every resize, capped at
    `MAX_FIT_SCALE`) instead of sitting in a scroll box.
    - **The natural WIDTH is solved from the view's aspect**, not fixed (`_column_pitch_for_tab`).
      The rows fix the natural height; if the natural width is proportionally narrower than the view,
      the fit goes height-limited and the surplus width becomes dead margin on both sides. The
      **Winners page** was the bad case — about half the columns of the Losers page over the same
      rows — so the width that matches the view's aspect is solved for and the difference is spent
      on the **gutters between columns**, clamped to `MIN_COL_GAP` … `MAX_COL_GAP`. Measured at 8
      entrants / 1080p, the Winners page's horizontal fill goes **67% → 90%**; a page that is already
      wide (Losers, or a 16-entrant Winners tree hitting the cap) is left as it was.
    - Because the pitch depends on the view, positioning is split out of the rebuild:
      `_rebuild_tab` builds the panels, **`_layout_tab`** places them + rebuilds the connectors, and
      `_fit_tab` calls it before scaling. `_layout_tab` runs positions twice — once at the minimum
      pitch purely to *measure* the natural height (which the pitch cannot affect), then again at
      the pitch solved from it.
  - **Everything in `_compute_positions_for_tab` is in NATURAL units, which inverts the usual
    intuition.** Because the canvas is scaled to fit, growing a node also grows the canvas and so
    shrinks the fit scale: making the portraits bigger ON SCREEN needs `PROFILE_PX` to grow *faster*
    than `NODE_H` does, and the font constants are *larger* than the sizes they render at.
  - **A match node is HORIZONTAL.** The round label runs across the top, then the two entrants sit
    **side by side** separated by a `vs` divider — each entrant a large portrait (`PROFILE_PX` tall,
    `SLOT_W` wide) with its **deck name centred underneath** (autowrapped, max 2 lines). This
    replaced the old vertically-stacked pair whose name sat to the *right* of a 120px thumbnail.
    A settled winner's ✓ is badged over the **top-right of the portrait** — side-by-side slots leave
    no room for the old marker column, and on the picture is where it reads fastest.
    - **Padding is the anti-clutter dial.** `NODE_PAD` (the panel's own frame, also its stylebox
      content margin), `VS_W` (the divider band between the two portraits), `HEADER_GAP` (label to
      entrant row) and `WIN_STEP`'s surplus over `NODE_H` (the gap between rows) are what keep the
      squares from reading as a solid wall. Note the inversion above: **horizontal** padding is
      effectively free now that the pitch fills the width, whereas every vertical pixel added shrinks
      the fit scale, so reach for `VS_W` / `NODE_PAD` before `WIN_STEP`.
  - **Symmetric layout.** Each page holds one region, laid out as a tree:
    - **y** — every column's nodes are spread evenly across the page's full height and centred on its
      axis, ordered by their `row` hint, so a round with half as many matches lands exactly on the
      midpoints of the round before it. This replaced positioning each node on the average of its
      feeders, which looked right for the Winners tree (adjacent feeders) but scrambled the Losers
      tree — L3 draws from L2 and L4 from L1, so following the feeders **swapped** the two and
      printed row 1 above row 0.
    - **x** — the region's own column index, straight through. The page split is what let this get
      simple: one region per page means its columns are already contiguous from 0 and need no
      spreading to reach the Grand Final.
  - **Connectors are the classic bracket elbow, edge to edge.** Three axis-aligned segments and no
    more (`_maybe_line`): straight out of the middle of the feeder's **facing edge**, one vertical
    leg in the gutter between the columns (`CHANNEL_FRAC`), then straight into the middle of the
    destination's facing edge — the shortest orthogonal route between the two nodes. On the mirrored
    Losers page "facing edge" flips to left-out / right-in, so it reads as the plain reflection it is.
    - **Both feeders aim at the same point and share the same gutter fraction**, so their vertical
      legs land on one x and their final horizontals coincide: the pair draws the `]` junction bar a
      printed bracket uses. Which of the two side-by-side slots a winner lands in is deliberately
      *not* carried by the lines.
    - This replaced a five-segment route that ran over the **top** of the destination and aimed at
      the individual slot (`_slot_center_x`, `LINE_APPROACH`), using two separate gutter channels to
      keep a node's pair apart — which read as flowchart routing rather than a bracket.
    - A feeder that is level with its destination (the Grand Final always is, since it centres on the
      one final drawn on its page) emits a plain 2-point horizontal instead, so no zero-length
      vertical reaches the antialiased `draw_polyline`.
  - **Controls.** The single forward action, **Next Match**, is bright green (`NEXT_GREEN`) and
    centred on its own footer row beneath the bracket; **Exit to Campaign** is red
    (`MenuStyle.style_exit_button`) and pinned to the top-right of the title row. Opposite corners,
    so the action that advances the run and the action that abandons it can never be mis-clicked for
    each other. Both are hidden for read-only viewers (multiplayer contestants/spectators).
    - **Exit is confirmed.** Mid-run it raises a `StyledConfirmDialog` ("Leave Tournament") rather
      than leaving immediately — the bracket is several matches of progress sitting behind a
      corner button. Once the run is finished the button is plain **Done** and closes straight out;
      there is nothing left to lose and a prompt would only be in the way.
  - **Label sizes are pinned to ON-SCREEN pixels**, not to natural units: `_apply_label_scale`
    restates each node label as `target / scale` on every fit, per page. Without it the text shrank with the
    tree — a 16-entrant LAN bracket rendered its names at 7px. Portraits deliberately do *not* get
    this treatment, so they still shrink with a bigger bracket and a small bracket reads as
    mostly-faces. Rival names are stripped of the shipped decks' `"TOURNAMENT - "` tag
    (`TCGMainController._strip_tournament_prefix`), which names nothing that distinguishes entrants
    in a bracket where all of them are tournament decks.
  - **Settled-result colours.** A match's winner reads **green** (✓), its loser **red**
    (`COLOR_LOSER`, dimmed art).
  - **Progressive reveal.** AI-vs-AI results are revealed by round, not all at once. Each match gets
    a topological depth (`_compute_depths`); a match deeper than the player's next pending match stays
    **TBD**, one at the same depth shows the **pairing only**, and earlier rounds show the full
    **winner/loser**. The player's own matches always show (result once played). Once the player is
    finished the threshold opens fully and the final standings read complete.
- **`tcg_main_controller.gd`** — the host. `_begin_tournament` seeds the run; the Tournament-tier
  bounty the Campaign screen already rolled is seated at the **player's Round-1 opponent seed**
  (`_player_first_opponent_seed`) so the opening bracket match mirrors the bounty poster, and the rest
  come from `roll_tournament_opponent()`. On **Next Match** it launches the next player match as an
  ordinary Campaign-style battle. Results fold into the bracket inside the reward provider
  (`_award_tournament_match`), which keeps the **all-or-nothing** payout: doubloons + the post-game
  slot machine are withheld until the player wins the whole bracket; a non-final win or a
  Winners-bracket loss banks nothing, and elimination charges no penalty.

**Post-game flow.** Every post-game screen (Tournament, Campaign, Quickplay alike) shows a single
**Continue** button — the old Play Again / Change Guild / Next Match controls were removed.
`CardBattleController`'s reward provider folds the just-played match into the bracket *before* the
screen is shown, so the result is already recorded; **Continue** (back_requested) routes a Tournament
match back to `TournamentBracketView` (now reflecting that result and the round it revealed), a
Campaign match to the bounty board, and a Quickplay match to the menu. From the bracket the player
launches the next round with **Next Match**; its **Done** button (shown once finished) leaves the
tournament for the Campaign board.

**Slot rewards are scoped to the bounty's SEASON.** `SlotMachineController.configure()` takes the
campaign season alongside the tier, threaded down from `TCGMainController._campaign_season` through
`CardBattleController.campaign_season` and `PostGameController.show_results()`. It gates both halves
of the payout:

- the reel pool (the defeated deck's cards), via `_season_scoped()` — which falls back to the
  unfiltered pool if the filter would empty it, so a hand-authored or modded deck holding nothing of
  its own season still pays out rather than reading "No Spoils";
- the Tournament tier's **guaranteed Exotic Icon**, via `_in_season()`.

That second one was the leak: `_random_exotic_icon()` walked the entire `CardDatabase`, so winning the
Season 25 Tournament could award a Season 26 — or S27, or MOD — Exotic Icon, handing the player a card
from a season they may not have unlocked through a door that was never meant to open it. A season of
`-1` means unscoped and keeps the old catalogue-wide behaviour for non-campaign callers (multiplayer,
which shows no slot machine anyway).

**The victory screen is a full-screen five-band layout, shared with every other mini-game.**
`PostGameController` is content only — the layout is `VictoryScreenFrame`
(`shared/ui/victory_screen_frame.gd`), which Icons TD, Empire Icon and Icon Brawl also draw through
`MatchResultOverlay`. It covers the whole viewport and is divided into a title band, a body, and an
action bar. Icons TCG runs the frame in **tabbed** mode (`build_frame(..., tabbed = true)`):

```
┌──────────── VICTORY / DEFEAT · <Faction> vs <Faction> · tournament progress ───────────┐
│ [ POST GAME REVIEW ] [ SPOILS OF WAR ] [ REWARDS ]        ← Q / E cycle, Spoils default│
│                     the active tab's body, full width                                  │
└─────────────── SPIN ALL  →  CONTINUE  (one green bar, both jobs) ──────────────────────┘
```

**Why tabs here and columns elsewhere.** The other layers put three short stat lists side by side,
which reads better than hiding two of them. This screen's review outgrew a third of the screen the
moment it carried charts, so it takes the full width one tab at a time. `column_bodies` is filled
identically in both layouts, so the subclass never branches on which one it is in; only
`column_width()` (one "column" when tabbed) and the body-height budget differ. Tab cycling reuses
the project's canonical carousel actions `cybergirl_tab_left` / `cybergirl_tab_right` (Q / E plus
the pad shoulders), the same keys the CyberGIRL and the Character Level menu answer.

**One button, both jobs.** The action bar reads **SPIN ALL** while the slot machine still owes
spins and **CONTINUE** once they are spent (**BACK TO MENU** for a LAN player-client). Pressing
SPIN ALL switches to the Spoils tab first — spinning reels the player cannot see is worse than no
animation — parks the button on SPINNING… for the duration, and the machine's `finished` signal
releases it. The machine's own Spin button is suppressed (`show_spin_button = false`): with two
controls, the one that ENDS the screen sat next to unspent spins and got pressed by accident,
silently forfeiting the rewards. There is now no way to leave without having spun.

In the non-tabbed layout the columns are **exact thirds**, and that is structural rather than
incidental: each column panel sits inside a plain `Control` cell, which reports no minimum size for
its child, so the `HBoxContainer` splits the row by stretch ratio alone. Parenting the panels
straight into the HBox would hand the centre column extra width, because the slot machine's reel row
is the widest content on the screen and an HBox pays every child's minimum size before distributing
what is left.

The two art grids are then sized from the width a third actually is, recomputed on every window
resize by `_refresh_layout_scale()`:

- the slot reels, via `SlotMachineController.set_reel_scale()` — one uniform scale over the reel
  tiles and the machine's own text, fitted to **both** axes (`minf(width_fit, height_fit)`; height
  binds on any ordinary window) and capped at `REEL_SCALE_FULL`. Two things were leaving the machine
  adrift in empty felt: that cap was tuned for a third of the screen and the tabbed body hands it
  the whole width (so it rose from 1.7 to 3.2), and `natural_height()` counted a spin button this
  screen suppresses — overstating the machine's height by a whole touch-floored button and
  under-scaling the reels to match. It now takes `with_spin_button`, which must mirror the host's
  `show_spin_button`. The caption was then moved out of two scaled side gutters into a fixed row
  above the reels, freeing the full tab width for the squares; the probe requires a reel to fill at
  least 65% of the tab body's height. `natural_height()` includes that fixed caption row, so the
  two-axis fit remains exact;
- the reward tiles, sized by solving for the column count rather than deriving it from a target
  width — see "The rewards grid never scrolls" below.

#### The spins caption

`(SPINS: N)` rides in a **fixed-height row ABOVE the reels** (`STATUS_ROW_H`). Moving it out of the
old pair of scaled side gutters lets the three squares consume the machine's full width and much
more of the tab's height. Every reading is the same short parenthesised token: `(SPINS: 3)`,
`(SPINS: 0)`, `(SPINS: —)` before the machine is configured, `(NO SPOILS)` when the defeated deck
had nothing to pay.

Both of those — the position and the fixed vocabulary — exist for one reason. The caption used to be
a **sentence under the reels** whose length changed as its state changed ("Spins remaining: 3" →
"Out of spins." → "The defeated deck left no spoils to spin for."). A label whose wrapped height can
change re-reports the machine's minimum height; the host re-fits the machine to that new height; and
so the machine visibly resized *while the player was watching it spin*. The replacement row has a
fixed scaled height and never wraps, so nothing it ever says can move anything — which is what makes
`natural_height()` a constant for the life of a match. `natural_width()` is its counterpart and now
contains only the three reels and their gaps, which is what lets their squares grow.

#### The rewards grid never scrolls

**Every prize the screen has paid is on screen at once.** That makes the tile size a *two-axis*
solve, not a width fit: `_recompute_reward_tile_size()` tries every column count from 1 to
`_REWARD_COLUMNS_MAX` and takes the one whose tile is largest while `ceil(n / columns)` rows still
fit the grid's height. Deriving the column count from width alone (what it used to do) was wrong in
both directions at once — a single prize claimed a whole-column tile *taller than the body*, and
twelve prizes at nine columns needed two rows where a tenth column would have fitted them in one.
The `ScrollContainer` that used to absorb both is gone; the `HFlowContainer` sits directly in the
tab body.

`_rewards_grid_box()` measures what the grid actually has: the body, less the siblings stacked above
it (the doubloon line, and the empty caption while it shows). It reads each sibling's **minimum**
height and never its laid-out `size` — it runs mid-relayout, where `size` still holds the previous
pass's numbers, and the one control whose height genuinely swings is the grid itself. Feeding that
back in is what made the first prize of a match measure a 76 px box and draw a 54 px thumbnail. For
the same reason `_refresh_rewards_hand()` retires the empty caption *before* it measures, not after.

#### Opening a prize

A prize tile is a button (mouse, touch and — via `PanelButtonFocus` — keyboard/pad) that stands up a
full-screen dimmed overlay: the real `CardDetailCreaturePanel` for a won card, a full-size viewer for
won gallery art. The overlay is parented to the **screen**, not the tab body, and set `top_level` —
a `Container` would lay a `FULL_RECT` child into its own content rect and squeeze the preview into
the column.

The card panel goes inside a **plain `Control` holder** sized to MTG portrait aspect against the
viewport, with the panel anchored `FULL_RECT` inside it. That holder is load-bearing.
`CardDetailCreaturePanel` is authored to be *given* a rect — every other caller anchors it into one —
and reports a combined minimum size of its own measured at **512 × 2143**, from its wrapping ability
cells. Handed straight to the centring container, that minimum propagated out through the overlay,
which grew to 1920 × 2143 and put most of the card below the bottom of the window: clicking a prize
looked like it did nothing. A plain `Control` does not propagate its children's minimums, so the
holder's own `custom_minimum_size` is the whole story the centring sees.

`_column_width()` reads `get_viewport_rect().size.x`. The **width** of that rect is the right source
— under the project's `keep_height` stretch it genuinely tracks the window's aspect. Its *height* is
the one that is pinned at 1080 and must never be scaled by (see `docs/systems/ui/text.md`);
nothing on this screen scales by height.

**The screen still never moves under the player's cursor** — the original reason the old centred
panel reserved its rewards footprint up front (`_reserve_rewards_space()`, now deleted along with
`_rewards_host` and the two panel-size constants). The bands are anchored to the viewport, so they
cannot grow; the won-card grid re-solves its tile size instead, so a long Tournament streak wraps
into smaller tiles rather than resizing anything or scrolling.

A match that pays **no spins** — a defeat, or any non-Campaign match — keeps all three tabs and
says why they are empty (`_slot_placeholder`, `_rewards_empty_label`) rather than collapsing the
layout, so the screen has one shape everywhere. The doubloon settlement always renders in the
Rewards tab: `Doubloons won: +N` after a Campaign win, a gold `+N Doubloons` for a Quickplay win,
or a red `-N Doubloons` for a Campaign loss penalty.

### The matchup line

The subtitle is `<Faction> vs <Faction>`, each name in **its own guild's ink** — rendered as BBCode
through the frame's `subtitle_rich` (a `RichTextLabel` sibling of the plain subtitle; exactly one of
the two is ever visible). Guild accents come from `GUILD_ALT_COLORS` but are lifted when the printed
accent is too dark to read on the backdrop — Redfang Armada's is pure black — using the same
luminance rule the combat log applies to creature names (`CombatLogController.fmt_creature`), so a
faction reads identically everywhere. The turn count used to be tacked onto this line; it is a match
statistic, so it now opens the review table instead.

### POST GAME REVIEW

**Numbers left (70%), pictures right (30%)** — two independently scrolling columns. Reading a table
and reading a chart are different jobs, and interleaving them meant a full-width chart shoved the
next table a screen down. Its content rule is "**everything this match folds into the profile's
lifetime stats** (`StatsMgr.record_match_stats`) is shown for the match itself, in the same
buckets" — so the two screens can never tell different stories:

| Column | Section | Source |
|---|---|---|
| left | Headline table (turns, damage, spawns, specials, cards left, final HP) | the stats dict + board state |
| left | Elemental effects inflicted vs suffered | `elements_inflicted` / `elements_taken` |
| left | Creatures slain by class and by rarity; raised from the grave | the slain / resurrected buckets |
| left | Combat detail — healing, damage resisted, dodges, stuns, steals; gear equipped | the remaining counters |
| right | **Damage by element** — one donut per side, stacked, each with a legend | `player_/opponent_damage_by_element` |
| right | **Kills by rarity** and **effects inflicted** — small horizontal bar charts | the slain / element buckets |
| right | **Board over time** — player health, board attack, board health, creature count | `player_/opponent_board_timeline` |

The charts are the existing shared chart family (`icons_tcg/ui/charts/`) — `DonutChart`,
`HBarChart`, `LineChart`, `ChartLegend` — not new drawing code. Three rules govern them:

- **One measure per chart.** Board attack and board HP live on different scales, so they get
  separate charts rather than a shared axis that would flatten the smaller series.
- **Identity is never colour alone.** Element hues are the game's fixed identity colours
  (`Constants.ELEMENT_COLORS` — the same ones the pips and floating damage numbers wear), so every
  donut carries a legend naming each slice and its total, and `DonutChart`'s hover prints a slice's
  value in the hole. Every two-series line chart carries a legend for the same reason.
- **Horizontal bars in the narrow column.** For a few named things on one measure, `HBarChart`'s
  rows stack down the 30% width instead of crowding, and the labels stay upright.

**Sizing: derived from width, BOUNDED BY THE WINDOW.** Two constraints pull against each other. A
custom-drawn `Control` reports no minimum size of its own, so a chart with no height set collapses
to nothing — and they are *built while their tab is hidden*, where the width is zero, which is why
`_resize_review_charts()` runs from `_on_tab_changed()` as well as on every window resize (deferred,
so it lands after the container sort the visibility flip queues; the same trap that made the
multiplayer hand render as slivers — see `docs/games/icons-tcg/networking.md`). But height derived from width
*alone* made every chart taller than the viewport on a wide window, so the review became a scroll
through one chart at a time. So each entry in `_review_charts` carries an aspect, a floor and a
width_ratio, and the result is clamped to `_CHART_MAX_HEIGHT_RATIO` (44%) of the body's own height —
no chart can outgrow the screen it is read in, and at least two are always partly visible. Entries
flagged `square` (the donuts) get **both** axes set and shrink-centre horizontally: a ring is drawn
against the smaller axis, so a width-filling box would draw the same ring with dead space either
side of it and swallow hover input across that empty band.

### The board timeline

`TCGMatchStats.record_board_sample()` takes one sample per side at the top of every turn (before the
draw resolves, so it reads as "what stood at the start of turn N") plus a closing sample in
`_end_match`, each `{turn, atk, hp, shield, count, face_hp}` over that side's living creatures using
**effective** stats — gear and auras are part of what a side actually fielded. It is kept as two
side-prefixed arrays (`player_board_timeline` / `opponent_board_timeline`) rather than one array of
two-sided rows specifically so the LAN client's `player_`/`opponent_` key swap
(`multiplayer_battle_view_controller._flip_stats_for_player`) reorients them for free — a prefix
flip cannot reach inside an array of dictionaries.

Every size on the screen comes from a `UITextStandard` role, with `base_size` overrides where the
full-screen scale calls for something larger than the role's authored px (the 96 px result word, the
30 px column headers, the 34 px CONTINUE label). The **CONTINUE** bar is all-caps, green, spans the
screen's full width, and is three times the old 36 px button height. `PostGameController` routes all
of it through the `tcg_play` theme context via the frame's `text_context()` hook.

**What belongs to the frame and what belongs here.** `VictoryScreenFrame` owns the bands, the
column cells, `set_result()` / `set_subtitle()` / `set_note()`, the `make_stat_header()` /
`make_stat_row()` / `make_body_line()` content helpers, `column_width()`, and `add_action()`.
Subclasses supply content and override `_on_frame_resized()` when they size art to the column —
which, on this screen, means the slot reels and the reward tiles. Adding a stat row here is a
`make_stat_row()` call, never a layout change.

## Player Stats & Profile

Per-profile lifetime statistics live in the **`StatsMgr`** autoload (`autoloads/stats_manager.gd`), part of the ProfileMgr autoload cluster. It persists immediately to `user://profiles/<id>/stats.json` on every change (independent of save slots) and is also serialized into save slots by `SaveManager` (`serialize()` / `deserialize()`). Because the cluster has a cyclic dependency, consumers reach it via `get_node("/root/StatsMgr")` (the `_stats()` helper), never the global identifier. All breakdown dictionaries are keyed by enum **int** (Rarity / CardClass / ElementType / GuildFaction); JSON loads them back through `_read_int_keyed_ints`.

### Tracked stats

| Stat | Storage | Breakdowns |
|------|---------|-----------|
| Campaign wins / losses | `_campaign_wins`, `_campaign_losses` | by rarity tier; also `_wins_by_faction` / `_losses_by_faction` (opponent GuildFaction) |
| Damage dealt / taken | `_damage_dealt_by_element`, `_damage_taken_by_element` | total + per ElementType |
| Creatures slain | `_enemy_slain_by_*` (player's kills), `_ally_slain_by_*` (player's losses) | total + per Rarity + per CardClass (ICON/MINION) |
| Creatures resurrected | `_resurrected_by_class` | total + per CardClass (Icons/Minions) |
| Elemental effects | `_elements_inflicted` (on enemies), `_elements_taken` (on the player) | total + per ElementType |
| Total healing | `_total_healing` | HP healed onto the player's own creatures |
| Win streak | `_current_win_streak`, `_longest_win_streak` | longest is the lifetime high-water mark |
| Tournaments won | `_tournaments_won` | one per bracket half cleared |

### How stats are collected

Per-match detail accumulates in the typed **`TCGMatchStats`** object (`icons_tcg/scripts/match/tcg_match_stats.gd`, held as `TCGMatchManager.stats`); external consumers read the legacy-keyed Dictionary snapshot via `TCGMatchManager.get_match_stats()`, which is folded into the lifetime counters at match end via `StatsMgr.record_match_stats(...)`. Match outcome feeds `record_match_result(won)` (streak). Match-manager chokepoints:

- **Damage by element** — recorded next to the `player/opponent_damage_dealt` totals in `_resolve_attack` and `_resolve_splash_damage` via `stats.record_damage_dealt(attacker_is_player, element, dealt)`, keyed by the attack element. Attribution is by `attacker.controller_is_player`.
- **Creatures slain** — `_handle_creature_death` → `_record_creature_slain`, attributed by `controller_is_player` (enemy = opponent-owned death = your kill; ally = your creature's death). Guarded by the `slain_counted` flag on `TCGCardInstance` so the many death paths (combat, splash, momentum, reflect, sacrifice, cleanup) never double-count; resurrection resets the flag.
- **Elemental effects** — every element stack flows through the single `_emit_element_stack(target, element, count)` helper (which also emits `element_stack_applied` for the UI); attributed by `target.controller_is_player`.
- **Healing** — every HP-restore site routes through `_record_healing(card, amount)` (REGENERATE, REGENERATE_ADJACENT, MAX_HEAL, MENDING, LIFESTEAL, splash heal, HEAL-element attacks); only positive amounts on the player's creatures count.
- **Resurrections** — `_count_resurrections(results, player_resurrector)` counts creatures a resolver reports as `"resurrect"` (RAISE_DEAD conjure + resurrection specials), by class, for the player only.

Flush points: **Quickplay / Campaign** flush through `tcg_main_controller._award_match_doubloons` (the battle's `reward_provider`, invoked once at match end with the match manager) plus a forfeit-loss path in `_on_battle_finished`; **Tournament** rounds flush in `tournament_manager.on_match_ended`, and a tournament win is recorded in `_on_bracket_half_completed`. A match in which the in-match Sandbox dev tool is engaged never flushes — `_suppress_rewards_for_sandbox` clears the battle's `reward_provider`, so the match-end payout/stat path is skipped.

**Campaign loss penalty.** Losing a Campaign match (any tier) charges a doubloon penalty so players can't escape a loss for free — `_compute_loss_penalty()` rolls `randi_range` across `LOSS_PENALTY_FRACTION` (40%) of the `WIN_REWARD_MIN..WIN_REWARD_MAX` (15–50) win range, then scales by the active `_reward_multiplier` (the same per-tier multiplier a win uses) and finally by that tier's `LOSS_PENALTY_TIER_SCALE` softener — **Common and Rare are halved** (0.5), Odd / Exotic / Tournament are unscaled — because Common and Rare are where players grind and experiment. The dictionary is keyed by the `CampaignMainController.TIERS` ids and read against `_campaign_tier_id`; a missing entry means 1.0. A played-out **defeat** deducts it inside `_award_match_doubloons` (when `_compute_base_reward` returns 0) and returns the negative amount, which `PostGameController.show_results` renders as a red `-N Doubloons` line on the defeat screen. A **forfeit** (quitting mid-match) charges the identical penalty in `_on_battle_finished`; since a forfeit shows no post-game screen, the quit-confirmation dialog in `card_battle_controller._show_quit_confirmation` warns Campaign players of the cost up front. Every deduction is clamped via `mini(penalty, CurrencyMgr.get_doubloons_raw())` so doubloons never go negative. Quickplay/Sandbox losses are never penalized.

### Identity square (player / opponent portrait)

`IdentitySquare` (`icons_tcg/ui/identity_square.gd`) is the portrait block with an HP bar floating
over the top of it and a name strip over the bottom. Both bands are OVERLAYS on the art rather than
rows carved out around it, so their height is pure trade-off against how much portrait is visible —
they sit at `HP_BAND_RATIO` / `NAME_BAND_RATIO` = 0.125 each (half their original 25%), with
`HP_BAR_TRACK_ALPHA` / `HP_BAR_FILL_ALPHA` / `NAME_STRIP_ALPHA` raised to compensate: a thinner band
has less colour to read, so it needs to be more opaque to stay legible over bright art.

**The portrait is cropped to the HOLDER'S aspect, not to a square.** `_rebuild_profile_atlas()` passes
`_pic_holder`'s own width/height to `ArtFocus.make_atlas()` and `_layout_profile_pic()` fills the
holder with the result. It used to sample at a fixed 1.0 on the assumption that the square really is
square — it is not, it is whatever rect the board layout hands it, so a square crop centred in a
taller-than-wide holder left the panel's dark backing showing as black bars above and below the art.
Because the crop is aspect-dependent, `_layout_profile_pic()` re-cuts the region when the holder's
shape changes (a window resize reshapes the board slots); a stale square region stretched into a new
rect is exactly the distortion this avoids.

**The name is sized from its strip, never from its text.** Fitting a name to its box made the font a
function of how long the name was — "Mara" rendered huge and "Bartholomew" tiny, so the same bar
changed size whenever the opponent changed. `_apply_fixed_name_font()` derives it from the strip's
height alone (`NAME_FONT_HEIGHT_RATIO`), which is fixed with respect to the text while still scaling
with the square. The HP readout still fits its bar — it is a 2–4 character number, so fitting reads
as scaling rather than jumping about.

### Card stat display rules

Three views print a card's numbers, and they deliberately print different ones:

| View | HP | DMG | SHD | SPD |
|---|---|---|---|---|
| `CardDetailCreaturePanel` (preview / shop panel / editor) | current / max | **attack stance / defense stance** | **attack stance / defense stance** | effective, or ● |
| Catalogue tiles (`HandCard` with `show_base_stats`) | printed | printed | printed | printed, or ● |
| In-hand / on-board (`HandCard`, `CardSlot`) | live current | live effective | live current shield | live effective, or ● |

**The detail panel is the only view that shows both stances at once.** A Recruit reads DMG 3 / 2 and
SHD 1 / 2 — what it hits and blocks for in each stance, which is the comparison a player makes before
flipping it. DMG and SHD used to disagree (DMG printed one number for the current stance, SHD printed
current/effective), so the two slots read as different kinds of value while sitting side by side.

**SPD is a stance pair for the same reason**, and was the last slot that was not: an ability can
carry a `speed_modifier` (Mama Trash Cat's "Frenzy" is +1 in ATTACK, so she reads **2 / 1**) and a
single number gave no way to see it without flipping the card. Most creatures read 1 / 1, which is
the honest answer. Gear and Specials still get the empty-stat dot — the field defaults to a 1 they
can never use.

The pairs come from `TCGCardInstance.get_attack_in_stance()` / `get_shield_in_stance()` /
`get_speed_in_stance()` / `get_max_hp_in_stance()`, which swap `stance` across the read rather than
re-deriving the stance-gated terms — a second copy of that logic would drift from the real one the
moment a keyword is added. Live current shield is not lost: the board slot prints it under the
creature.

#### SIMPLE board cards: the HP / SHIELD segment bars

The board card's SIMPLE display mode (`tcg` video setting `card_display` = 1) replaces the middle two
of its four numbers with `StatSegmentBar`s — SHIELD on top, HP beneath, in the order damage is spent
through them. Three quantities decide what a bar draws:

| Input | Meaning |
|---|---|
| `total` | the stat's ceiling |
| `regen` | how many EMPTY cells come back at the creature's next upkeep |
| `scale_total` | how many segments the bar's FULL WIDTH represents |

- **One segment is one width, in both bars.** `CardSlot` hands the pair a common `scale_total` (the
  larger of the two segment counts), so a creature with 1 shield over 5 HP draws a shield bar a fifth
  as long. Each bar used to spread its own segments across the whole width independently, which drew
  one fat shield box exactly as wide as five thin HP boxes and made the two impossible to compare.
- **Cells that regenerate carry a dash** — a small horizontal minus sign in the stat's own colour,
  green on HP and blue on SHIELD, drawn inside the empty cell. It answers "how much of this do I get
  back next turn" at a glance:
  - **SHIELD** — the recharge, from `TCGCardInstance.projected_shield()`. That is the *exact*
    expression `reset_shields()` assigns, so the dashes are the reset, not a second guess at it, and
    **STORM pips block one cell each** (see `docs/systems/combat/elements.md` → "Storm and the shield
    RECHARGE").
  - **HP** — the upkeep heal, from `TCGUpkeepResolver.project_upkeep_heal()`, built from the same
    helpers that pay MAX_HEAL / REGENERATE / REGENERATE_ADJACENT / MENDING out, and with **FIRE pips
    blocking one HP each** (storm's mirror — see `docs/systems/combat/elements.md` → "Pool identity").
    Board-derived (a MENDING singer moves it), so it is cached onto the instance by
    `TCGBoardState.refresh_all_auras` alongside the aura bonuses — a `CardSlot` sees one instance and
    cannot ask about the singer three squares away.
  - The mark is **an annotation on an EMPTY cell**, so it is clamped to the hole it would fill and
    can never exceed it. It was a coloured *border* around the whole cell, which at board scale read
    as a second kind of filled cell — the exact confusion the mark exists to avoid.
- Segment count is `max(current, total)`, so an overheal or a OVERSHIELD_ON_DEATH overshield grows the bar
  rather than overflowing a full one.
- The hover-damage flash is unchanged: the last `preview` FILLED segments pulse toward white, because
  damage comes off the top of the bar.

`CardSlot._compute_display_sig()` carries both projections, because neither is a stored stat that any
other key covers — without them a bar would keep showing last turn's forecast. Guarded by
`godot --headless tools/verify_card_slot_bars.tscn`.

**Element pips sit ON the card art**, centred in it, as a child of the portrait panel. They used to
hang off the bottom edge of the SLOT, straddling the border — outside the card, over the gap between
squares, where on a packed board they read as belonging to the row rather than to any one creature.
Parented to the art they also travel with the frame, which is re-fitted on every stance flip.

**Catalogue tiles print what the card is printed with.** A fresh `TCGCardInstance` carries a stance,
so its effective values already fold in a stance ability's modifier — a Recruit listed SHD 2 in the
shop while its card face says 1. `HandCard.show_base_stats` (set by `CardBrowserController`) reads
straight off the `CardDefinition` instead. A tile has room for one number, so it prints the printed
one; stance-modified values belong on the detail panel, which has room for both.

**SPD on Gear and Specials is blank, not 1.** Ask `StatDisplay.speed_is_meaningful()` — never test the
number, because it never reaches 0. `get_effective_speed()` floors its result at 1 so a creature
always takes at least one combat turn (this is what stops a −2 SPD tattoo freezing its holder), and
that floor leaks into display, making every Gear and Special report a speed it can never use.
`CardDefinition.speed` also defaults to 1 rather than 0, hiding the same thing a layer down. Nothing
is lost by blanking it: a Gear card's `speed` is a bonus it GRANTS, already shown as "+1 SPD" in the
gear cell and in `GearSlotDisplay` when equipped. The top-row slot is the card's OWN speed, which for
these classes is genuinely nothing.

### Player Profile screen

`PlayerProfileController` (`icons_tcg/scripts/player_profile_controller.gd`) is the Q/E wrap-around carousel opened from the ProfileBar, with six tabs: **Profile / Stats / Achievements / Gallery / Jukebox / Settings**. Tab index order is load-bearing — `_build_page` maps positions to pages — so inserting a tab means renumbering. The achievement-completion readout is no longer the host's business: it lives right-anchored on the Achievements tab's own filter row (`ProfileAchievementsPanel`), scoped to whichever mini-game filter is active. The **Jukebox** tab (`JukeboxPanel`) is the audio counterpart of the Gallery: a browser of every clip in `AudioMgr`'s registry, auditionable, over a pluggable live visualiser — see `docs/systems/audio.md` → "The Jukebox". Esc is offered to the active page first (`_active_page_handles_back`) before it backs out of the screen, which is how the Gallery tab's viewer closes on the first press. The **Stats** tab is a vertical `ScrollContainer`:

- **First: Match History** (`MatchHistoryPanel`) — recorded matches with per-match summaries and the WATCH REPLAY entry point into fullscreen spectator playback. It leads the tab because it is the only section about matches actually played rather than lifetime totals, and the only one with something to *do*; it used to sit at the very bottom behind five sections of aggregates. **Paginated at `PAGE_SIZE` (10)** so leading the tab cannot push the aggregates a screen down — a pager (‹ PREV · "Page 1 / 4 · 37 matches" · NEXT ›) appears only when there is more than one page, the page index is re-clamped on every rebuild (so a shrinking history from a profile switch can never strand a blank page), and paging collapses any expanded row rather than re-opening a different match's detail under the same index. See "Match History & Replays".
- Then the lifetime aggregates. Top split: a "Stats" summary panel (headline totals + the campaign win/loss table) beside the win/loss **donut charts** (rarity + faction, for wins and losses).
- Detail panels below: **Damage by Element**, **Creatures** (Slain by rarity/class as Enemy vs Ally + Resurrected by class), and **Elemental Effects** (Inflicted vs Taken). Element rows are tinted with `Constants.ELEMENT_COLORS` and rarity rows with `Constants.RARITY_COLORS`, lifted via `_readable_on_dark` so near-black colours (e.g. Poison) stay legible.

The **Settings** tab carries, top to bottom: the Audio / Video stubs, **About**, and **Profile Manager**. About opens `AboutScreen` (`icons_tcg/ui/about_screen.gd`) as a full-screen overlay on top of the profile (Back / Escape emit `back_requested`, which frees it): a **Build Details** panel over a **Credits** panel and a **Licenses & Attribution** panel. Build Details' **Game** row is per-layer — the same overlay is opened from every mini-game's Player Profile, so it names whichever layer you are in: `ProfileBar.game_context` (a `DevCheats.Game`, the layer identity every shared screen already carries) travels bar → `PlayerProfileController` → `AboutScreen`, which resolves it through `DevCheats.GAME_NAMES`. A host that is *not* a mini-game layer sets `AboutScreen.game_title` outright instead; the title screen passes the project name (`application/config/name`, so the Icons TCG standalone names itself). The **Build** row is deliberately NOT per-layer — `Constants.BUILD_VERSION` is one number for the whole binary, because the layers ship as one binary. Credits are a classic centred roll grouped by department, driven entirely by the `AboutScreen.CREDITS` data table (every role currently filled by the solo author); appending a name to a role's `people` — or adding a new role/department — is all it takes to expand the roll. The same `AboutScreen` is re-used by the **title screen's Credits button** (`main_menu.gd` → mini-games column), anchored full-rect there since that menu's root is a plain `Control` (the profile host is a `PanelContainer`, which stretches it automatically).

#### Profile → Picture sub-tab (picker + crop framing)

The Picture sub-page is the current picture and its framing controls (left) beside the pickers
(right): the player's unlocked cards, then the achievement photos they have earned. Every cell —
and the preview, and the avatar everywhere else in the game — shows the same **square crop**,
resolved through `ArtFocus.make_atlas()`.

**Both pickers are virtualised.** `VirtualIconGrid` (`icons_tcg/ui/virtual_icon_grid.gd`) is the
small sibling of `CardBrowserController`'s recycler, applying the same split: the item LIST is a
plain array, and the WIDGETS are a pool of ~30 recycled tiles sized to the viewport, not to the
catalogue. Each tile fetches its art through `CardDatabase.get_card_texture_async()` when it scrolls
in and **clears its icon when it scrolls out** — the icon is a hard reference to the source texture,
so parking is what lets the LRU (`BuildProfile.CARD_TEXTURE_CACHE_CAP`) evict art the player has
scrolled past. A grid that goes off screen (another sub-tab, another tab) releases everything.

> This is the mistake worth not repeating: the picker used to build a cell per owned card and load
> its art synchronously to do it. On a fully unlocked profile that was **258 blocking loads, ~1.05 s
> of the screen's ~1.5 s open**, paid again on *every* open — the walk was ~3× the texture cache, so
> it evicted its own head as it went, and took the rest of the game's warm art with it. Building the
> list now asks `CardDatabase.has_card_art()` / `AchievementMgr.has_icon()`, which probe for the
> file instead of loading it. The screen opens in ~340 ms cold, ~265 ms warm, and the cache is left
> holding single digits instead of a full 96 of evictions.

The window is re-derived **every frame** while the grid is on screen rather than from the
scrollbar's `value_changed`. That signal fires *before* the ScrollContainer moves its content, so
the window would come from stale geometry — invisible while dragging, but a single jump (throwing
the bar, one wheel flick) would strand the grid on the band it used to be over. Waiting for the
layout to "settle" fails the other way: the pre-first-layout window is legitimately empty, and
anything that stops polling once the answer stops changing settles on that and leaves the picker
blank. The poll is a few floats and a `Vector2i` compare; only a real change touches a tile.

**Crop framing.** Under the preview sits a `FocusFramingOverlay` over the **full source image**,
plus the Card Editor's 1.0–3.0 zoom slider and a reset — the same widget set, so "focal zoom" reads
identically in both places. The picture opens on its **standard framing** (a card's authored
`art_focus`; the centred square for an achievement photo), which is what every other screen draws;
these controls override it for this profile. The whole source is loaded precisely *because* the rest
of the UI shows a crop of it — re-framing is choosing a window onto the image, so the image has to
be on screen to choose from. It is one texture, fetched asynchronously, for the one selected picture.

`ProfileMgr` owns the override:

| | |
|---|---|
| `get_picture_focus(pic_id)` | the **effective** framing — override if the player has one, else standard. The single read point for the ProfileBar avatar, the match identity squares, and the Empire Icon HUD, so a re-crop follows the picture everywhere |
| `get_standard_picture_focus(pic_id)` | the authored framing, ignoring the override (what Reset returns to) |
| `set_picture_focus_override(focus)` | live; a framing equal to the standard one **clears** the override rather than storing a redundant copy |
| `has_picture_focus_override()` | drives the Reset button's enabled state |

It is scoped to the **current** picture, not stored per picture id: a focal point that centred one
card's face lands somewhere arbitrary on the next, so `set_profile_picture()` drops it. It rides in
the profile's own `profile.json` marker as an optional `picture_focus` object — written only once the
player has actually re-framed something, so an untouched profile's marker is byte-identical to a
pre-feature one. Because framing edits arrive per mouse-move, the marker write is **debounced**
(`MARKER_SAVE_DEBOUNCE`, coalesced; any other setter's immediate save absorbs it, and `_exit_tree`
flushes a pending one), while `profile_picture_changed` fires immediately so the preview and top bar
track the drag live. That signal covers "the picture changed" *and* "its framing changed" — every
listener re-resolves the same source-plus-focus pair either way — which is why
`PlayerProfileController` re-seeds its controls only when the picture **id** differs, so a framing
change cannot yank the slider out from under the drag that caused it.

#### Profiles and the Profile Manager

**Many profiles coexist on a device; exactly one is active.** `ProfileMgr`
(`autoloads/profile_manager.gd`) owns the roster, which one is being played, and the storage
directory every per-profile manager reads and writes through (`get_profile_path`).

```
user://profiles/_active.json      → { "active": "<profile_id>" }   the pointer, and nothing else
user://profiles/<id>/profile.json → username, picture, banner, forced banners, board colours,
                                    picture_focus, last_played
user://profiles/<id>/…            → collection.json, currency.json, decks.json, stats.json,
                                    achievements.json, card_skins.json, _custom_cards/
```

**Id vs username.** `<id>` is a filesystem-safe slug (`_sanitize`) derived from the username **once,
at creation**, and never changes. The username is display text stored *inside* the profile. The
split is what makes two players called "Mara" safe: `_unique_profile_id` hands the second one
`mara_2`, so it cannot move into the first one's directory and inherit — then overwrite — its save.
Every multi-profile API therefore takes an **id**, never a name.

| Call | Does |
|---|---|
| `list_profiles()` | every profile as `{id, username, picture, banner, last_played, is_active}`, active first then most-recently-played. A directory scan plus one small read each — it never disturbs live state, so the manager can describe a profile it is not playing |
| `describe_profile(id)` | one entry of the above, or `{}` for a non-profile. The **active** profile is described from memory, so a cosmetic change still mid-debounce already shows |
| `switch_profile(id)` | live swap: flush the outgoing profile's pending writes, move the pointer, `_resync_managers()`. Emits `profile_switched` |
| `create_profile(name, deck)` | a NEW profile beside the existing ones, active immediately |
| `delete_profile(id)` | erases it. Deleting a non-active profile is files only; deleting the **active** one hands play to the most recent survivor (`profile_switched`), or returns the game to first-run when it was the last (`profile_deleted`) |
| `find_profile_by_username(name)` | the id using that name, or `""` — how import detects a clash |
| `reload_all_profile_data()` | re-read the active profile from disk (the Refresh recovery) |

**`_resync_managers()` is the single body behind both Refresh and Switch**, so the two can never
drift and leave one manager still serving the profile the player just left. It re-pulls
`CurrencyMgr`, `CardCollectionMgr`, `DeckMgr`, `StatsMgr`, `AchievementMgr`, `CardSkinMgr` and
`ModLoader.reload_profile_custom_cards()`, then re-broadcasts picture / banner / board colours.
**Adding a per-profile manager means adding it here** — and giving it a `reload_from_disk()`.

**Legacy migration is automatic and one-shot.** A pre-multi-profile install stored the username in
`_active.json` alongside the cosmetics inline, with no `profile.json`. `_load_active` detects the
missing marker, writes one from those inline fields, and rewrites the pointer to the id — resolving
both shapes through the same `_sanitize` call, which is idempotent on an id. Nothing is lost and the
path is never taken twice.

**The Profile Manager screen** (`icons_tcg/ui/profile_manager_screen.gd`) is where all of this is
exposed: Player Profile → **Settings → PROFILE MANAGER**, a full-screen overlay in the `AboutScreen`
shape (own `ProfileBar`, Back / Escape → `back_requested`). A selectable list of every profile —
avatar, username, last-played date and **its id**, since the id is what distinguishes two profiles
sharing a name — beside the actions: **Switch / New / Export / Import / Refresh Active / Delete**.
Everything but Refresh acts on the selected row; Refresh is inherently about the active profile.
Anything that changes which profile is active emits `active_profile_changed`, which the host
`PlayerProfileController` wires to `_rebuild_data_tabs()`.

Before this, Refresh / Export / Import / Delete were four loose buttons on the Settings tab that
just said "the profile", because only one could exist. With several, each action needs a subject.

**`ProfileCreatorOverlay`** (`icons_tcg/ui/profile_creator_overlay.gd`) is the shared username +
faction prompt behind *both* routes into a new profile: the ProfileBar's first run (`allow_cancel =
false` — there is nothing to back out to) and the manager's **New Profile** (`allow_cancel = true`).
It emits `created(username, starter_deck_path)` and leaves the `create_profile()` call to its host,
since the two callers want different things to happen next.

#### Export / Import Profile (portable saves)

`ProfileArchive` (`shared/util/profile_archive.gd`) moves a profile between devices as a single
`.iconsprofile` file — a ZIP, so the Card Editor's custom-card **art survives as bytes** rather than
being base64-bloated (rename one to `.zip` to inspect it).

What a profile actually is, and why a directory copy is not enough:

| Part | Lives in | In the archive as |
|---|---|---|
| collection / currency / decks / stats / achievements / card variants | `user://profiles/<id>/*.json` | `profile/…` |
| Card Editor custom cards + their art | `user://profiles/<id>/_custom_cards/` | `profile/_custom_cards/…` |
| username, picture, banner, forced banners, board colours | `user://profiles/<id>/profile.json` | `profile/profile.json` **and** `marker.json` |

That last row used to be the trap: before multi-profile those fields lived in the *shared*
`_active.json`, outside the profile directory, so a directory copy silently lost the player's
picture, banner and board colours — hence the separate `marker.json` entry. They now live inside the
directory, so `marker.json` is redundant for archives this build writes. It is still written, and is
still what import trusts, because SCHEMA 1 archives from the single-profile era carry **only** that
copy. `ProfileMgr.get_marker_snapshot()` remains the one definition of the payload, shared by
`_save_active()`, the export (via `get_marker_snapshot_for(id)`, which also reads profiles that are
not active), and `adopt_restored_profile()` on the way back in.

Deliberately **excluded**: keybinds, video settings, themes, and installed mods. Those are
per-DEVICE, not per-profile — carrying them across would stomp the target machine's setup.

**Import is destructive, so the swap is paranoid.** The split of responsibility is that
`ProfileArchive` owns the file format and never touches live state, while `ProfileMgr` owns the
state and performs the swap:

1. Validate the manifest (app id, schema, username) *before* prompting — a wrong file is reported
   as such rather than asked about.
2. Unpack everything to `user://_profile_import_staging/`, refusing the archive if any entry fails,
   if it is empty, or if it holds fewer files than its manifest claims. Entries with `..` or an
   absolute path are dropped: the player is importing a file someone else handed them.
3. Ask the player **where it should land**. When no local profile uses that username there is
   nothing to lose, so it is a plain Import / Cancel. When one does, the prompt is three-way —
   *Replace* (restore over that profile, irreversible), *Add as New* (import a second profile beside
   it, destroying nothing), *Cancel* — because both are legitimate and only the player knows which
   they meant. The third button is `StyledConfirmDialog.setup_alt()`.
4. `ProfileMgr.adopt_restored_profile(username, marker, staged_dir, replace_profile_id)` **moves any
   existing directory aside** (rather than deleting it), moves the staged copy in, and only then
   removes the old one — putting the original back if the move in fails. A failed import can never
   leave the player with no save. `replace_profile_id` is `""` for *Add as New*, which allocates a
   fresh id via `_unique_profile_id` and so overwrites nothing.
5. Re-point the pointer + marker, `reload_all_profile_data()`, and re-register custom cards through
   `ModLoader.reload_profile_custom_cards()`.

An imported profile always becomes active. **Export is not limited to the active profile**: it takes
a `profile_id`, so a profile can be backed up without switching to it first.

> `ZIPPacker` writes a directory entry for every parent path it creates, so an archive containing
> `profile/_custom_cards/art/x.png` also lists `profile/_custom_cards/art/`. The extractor skips
> entries ending in `/` — opening one as a file fails and would abort the whole import.
