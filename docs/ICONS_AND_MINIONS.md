# Icons & Minions TCG — Architecture Reference

## Turn Structure

4-phase turns: DRAW → PLAY → COMBAT → END

- DRAW: Draw up to 3 cards (respecting 7 hand max). Reset shields. Advance creature states (SLEEPING→AWAKENING→ACTIVE). Trigger per-turn heals (TRANSMUTATION_WARD, REGENERATE/FORAGE, MAX_HEAL). Increment turns_on_board.
- PLAY: Spawn creatures, equip gear, play specials. Hand auto-opens. Max 1 special per turn.
- COMBAT: Select attackers, pick targets. Multi-attack creatures (speed > 1) attack multiple times. ACROBAT creatures auto-flip to defense after combat.
- END: Element stacks proc (fire damage, poison true damage, storm → 1 damage split 50/50 true/shield, sanguine → max HP drain; frost/hex/shred are passive stat debuffs read live, with frost = −1 speed/stack and a freeze at 0 speed) and decay by 1 — but only for the side whose turn is about to begin, so pips resolve once per ROUND (every other game-turn), at the start of the owner's turn. Temp buffs decrement for both sides every game-turn.

## Spawn Timing

Spawn points reset to 3 each turn (`Constants.SPAWN_POINTS_PER_TURN`). Costs: Icon 3, Odd Minion 2,
Common Minion 1 (`TCGCardInstance.get_spawn_cost`).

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

## Turns vs Rounds (special card durations)

A round = two game-turns (one per player). Temp stat/dodge buffs tick once per game-turn (both sides, in END phase), so card-facing durations are DOUBLED inside `apply_buff`/`apply_dodge_buff`: a special that reads "for 1 turn" stores 2 game-turns and persists through the caster's turn and the opponent's following turn. Card text and result strings stay in card-facing turns ("1 turn"); the engine doubles the stored count. Stuns (`lost_turn_count`) are NOT doubled — they decrement once per round (only on the owner's turn END) and already mean "skip N of your turns".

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
`TCGCardInstance.resolve_max_heal(potency)` is the single implementation:

| Holder | Result |
|---|---|
| Living | heals up to `potency`, or raises max HP by it when already at full |
| Undead | the heal burns — that much TRUE damage. The max-HP branch is a reward for a heal that *landed* and has no negative mirror, so it never applies |
| Mech | nothing at all |

Two callers share it, each supplying its own potency: the **MAX_HEAL upkeep keyword** heals to full
(`potency = missing HP`, floored at 1 so a creature already at full still has something to grow its
cap with), while **gear and potions** heal a fixed amount. `CHEF_MASTERY` doubling is applied by the
caller, not inside — the gear/potion variants double, the upkeep keyword never has.

This is a no-op for every card shipping today: all MAX_HEAL carriers are LIVING, whose matrix
multiplier is 1.0. It only bites when a MAX_HEAL creature is converted by Necromancy / Grave Robbing,
or when a future undead card carries it.

**Still raw, and deliberately out of scope**: `TRANSMUTATION_WARD` and `AURA_FARM` in
`TCGUpkeepResolver` mutate HP directly, and `REGENERATE` gates on `can_heal()` (so it skips undead
rather than burning them). `FORAGE` / `SCAVENGER` / `MENDING` do use `HealResolver`, but pass the raw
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
| Hearty Mead | +1 DEF | max-heal 1 HP (2 total) |
| Health Poison | — | 1 poison pip (2 total) |

Health Poison is the only gear that may target an **enemy** creature; `PotionEffect.is_offensive_poison()`
is the single predicate every targeting path uses. It now persists on the victim for its full duration
like any other potion (it used to apply both pips and self-graveyard in the same frame), so it occupies
the victim's potion slot with a visible countdown.

### Per-turn allowances are SEPARATE (DO NOT REGRESS)

A creature gets **one permanent gear AND one consumable per turn**, exactly as
`gear_equipped_this_turn` and `consumable_used_this_turn` have always claimed. `equip_gear()` spends
only the allowance matching the card's category, and `can_equip_gear(gear_card)` is the single gate
that decides — every caller that pre-checks (`_do_equip`'s displacement branch, the player's
`_highlight_equip_targets`, the gear hover preview, both AI gear scorers) must ask it rather than
read a flag directly, or the UI will offer equips the engine refuses. `TCGCardInstance.is_consumable_gear()`
is the one place the stringly-typed `subclass == "potion"` test lives.

Potions previously spent `gear_equipped_this_turn`, so drinking a potion blocked equipping armour
that turn (and vice versa). The `use_consumable()` / `request_use_consumable()` pair that would have
implemented the split was dead code and has been removed — `equip_gear()` is now the only writer of
`consumable_used_this_turn`.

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

## Card Instance Display (Board)

Top: Stats bar (HP green, DMG red, SHD blue, SPD purple) — white outline, size 16. Stat-colored circles (●) replace default values (0 for HP/DMG/SHD, 1 for SPD).
Middle: Square card art (TextureRect, KEEP_ASPECT_COVERED, stretch_ratio=6).
Bottom: Stance modifier cells (element-colored backgrounds, stat-colored small squares with white text/black outline for modifier values) OR gear type label (WEAPON/SHIELD/ARMOR/AMULET/POTION) OR "SPECIAL" for special cards.

Rarity-colored type row on hand cards: bronze=Common, silver(#999999)=Odd, gold(#CCAC00)=Rare, purple(#7C26CC)=Exotic. All darkened 20% toward black. Spawn cost number anchored bottom-right.

## Card Preview Panel

Floating hover panel (`CardPreviewController`), appearing 300ms after hover. `mouse_filter = IGNORE`
on every node — the preview never blocks board interaction.

**Three columns.** The card sits between two symmetric flanking panels, each 200px wide with the same
guild styling (background: guild color darkened 50% at 85% opacity; border: 3px guild accent) and an
8px gutter (`SPLIT_SEPARATION`). Either flank is hidden when it has nothing to show, and the panel's
total width recomputes from which are visible. The card column itself is sized to
`min(viewport.y * 0.825, 750)` tall at a fixed 5:7 MTG portrait ratio.

- **Left — ACTIVE EFFECTS** (`AuraSlotDisplay` rows fed by `ActiveEffectCollector.collect()`).
  Everything modifying the creature that is *not* gear and *not* an element stack: AURA bonuses and
  aura-granted keywords (from `AuraCalculator`), temporary BUFFs from SPECIAL cards (named by the
  card that applied them — see `apply_buff`'s `source_name`), dodge and damage-resist buffs,
  permanent kill-trigger BONUSes (BLOODLUST / BONEHUNTER), and STATUS (stunned / frozen). Each row
  that has a turn limit shows a centered `TurnCounterBadge` with the rounds remaining; buff counters
  are stored doubled internally and converted back to card-facing turns for display. Capped at 8
  rows (`MAX_AURA_ROWS`) with a "+N more" line — the column cannot scroll. Needs a live
  `board_state` to derive auras, so it stays hidden in the deck builder and card browser.

### Effect source attribution

Every Active Effects row ends with a dimmed `(Source : Kind)` line naming what granted it — a wolf
that grew on kills reads `(Bloodlust : Self)`, a shielded ally reads `(Shield Wall : Special)`.

`EffectSource` (`icons_tcg/scripts/effects/effect_source.gd`) owns the vocabulary: the kind constants
(`SELF` / `ALLY` / `ENEMY` / `SPECIAL` / `GEAR` / `ELEMENT`), the `"(Name : Kind)"` formatter, the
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
| Kill bonuses | `bonus_attack_source*`, `bonus_shield_source*` | `add_kill_bonus()` from the BLOODLUST / BONEHUNTER triggers |
| Stun | `stun_source*` | `apply_stun()` (specials, STUN + physical procs, LAUNCHER recoil), cleared by `clear_stun()` |
| Freeze | `frozen_source*` | `apply_freeze()` (FROST stacks → `(Frost : Element)`, freeze procs), cleared by `clear_freeze()` |
| Auras | `AuraCalculator.get_aura_entries()` | derived live from the board — ally broadcasts name the ally, self-referential auras (FORMATION, COMMAND, PACK LEADER…) name the keyword |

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
- **Right — gear column**: ELEMENTAL PIPS row + the five gear slots (`GearSlotDisplay`). Visible when
  any slot is filled *or* the creature carries element stacks. The POTION slot additionally shows a
  centered `TurnCounterBadge` counting down the rounds until the potion expires (see "Potions" below).

Card layout: Stats → sub-labels → Full Art → Card Name row (name centered; a name-line badge docked at the far right, on the same light-grey background as the ATK/DEF attack-type icons — heart glyph for Living, skull glyph for Undead; GEAR shows a subclass glyph instead (Weapon → sword, Amulet → necklace, Shield/Armor → shield, Potion → bottle) and a SPECIAL with the `Scroll` subclass shows a scroll glyph; hidden for Mech and any unmapped subclass; resolved by `Constants.get_card_detail_badge_icon`) → ATK cell (left) + DEF cell (right) with element-colored darkened backgrounds → CLASS cell (full width, muted guild bg, vibrant guild border) → Flavor text (italic, dimmed, in quotes) → footer row: guild name (left, guild accent) · Type label (centered, rarity-colored) · subclass (right, off-white). Three equal-width columns keep the type centered; each `clip_text`s so a long flank never shoves it off-axis.

## Attack Arrows

Animated traveling arrows. Three phases: Travel (0.25s, projectile head with glow), Hold (1.5s, full arrow), Fade (0.25s, tail dissolves). Thickness by damage (2px-6.5px). Color by element. Parry arrows offset 20px perpendicular with 0.3s delay.

**Unified projectile look (palette × shape).** Each flash tracer carries the attacker's authored `CardAbility.projectile_shape` (`ProjectileShape.Kind`: Auto/Ball/Bolt/Cone/Beam/Burst/None — Auto renders as the classic Bolt arrow) plus its `vfx_scale`, passed to `AttackArrowsOverlay.add_flash_arrow(..., shape, vfx_scale)`. The overlay draws the shape silhouette **and** a deterministic `ElementPalette`-driven 2D particle spray (a short comet trail behind the moving head, then an outward impact burst at the target), so every element reads by its own particle flavour rather than a bare coloured line. Particles are flash-tracer only — persistent/preview arrows stay clean. This is the same `shared/vfx/` palette the 3D layers use; the 2D overlay is its `Control._draw` echo. Cosmetic only — never affects damage timing or resolution. IconsTD reuses the identical path (`td_tower.get_projectile_shape()`/`get_vfx_scale()` → `td_engine._emit_hit` → `td_field` → the shared overlay).

Persistent arrows for end-of-combat preview (no animation, no fade).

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
tracer colour in sync with the hover-preview tracer (which already reads `SPECIAL_PREVIEW.element`).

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

## Combat Selection Highlights & Manual Face Targeting

During the COMBAT phase the player's selectable creatures are painted by `_paint_attacker_highlights`:
**yellow** (`attackable`) for a plain attacker, **light-blue** (`has_ability`) for one with a
non-damage combat action — a HEAL ability, GRAVE_ROB conjure/resurrect, or RECYCLE/REUSE
(`_creature_has_nondamage_ability`).

**Ability creatures no longer suppress the face-attack preview.** When no enemy creatures remain,
`_check_arrow_preview_transition` enters the direct-attack arrow preview (`COMBAT_ARROW_PREVIEW`)
immediately so the plain attackers' face-damage tracers show right away — a held-up healer/conjurer no
longer blocks them. Inside the preview the ability creatures keep their **light-blue `has_ability`**
highlight for the whole turn (`_refresh_attack_selection_highlights` paints any
`_creature_has_nondamage_ability` creature blue regardless of its attack toggle). Healers default
toggled **OFF** (their heal is the point, and no direct-attack path will send a heal at the face);
GRAVE_ROB / RECYCLE creatures keep a normal damage attack and default ON. Left-clicking an
ability creature that has a real action available (`_attacker_has_ally_or_graveyard_action`) **selects**
it so the player can direct the heal/conjure/recycle (or send it at the face), rather than just toggling
its attack; clicking a plain attacker toggles its face attack as before. After the ability resolves the
preview rebuilds via `_check_arrow_preview_transition`. The only thing that still holds the state in
`COMBAT_IDLE` is a burrowed creature that must surface first (`can_surface_to_attack`).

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
  highlighted square). The player still clicks a square to confirm, but the resolved target is
  `null` — the resolver iterates the whole side.
- **Face** (`SELF_PLAYER`, `ENEMY_PLAYER`): confirmed by clicking the matching identity square
  (the square is highlighted). Used by the resurrection specials, which have no board target.

Tracer color: ally / self specials read green (HEAL); enemy specials use the card's attack element.
`SpecialResolver` exposes the UI helpers (`highlights_enemy_creatures` / `highlights_ally_creatures`
/ `targets_self_face` / `targets_enemy_face` / `is_aoe` / `get_targeting_preview`); the AI's own
`is_targeted` / `targets_enemy_side` predicates are unchanged. The client relays the chosen target
inst (or `-1` for AoE / face) to the host, which validates and resolves it like any other action.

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
`SpecialResolver.SPECIAL_PREVIEW`'s `buffs` field (Conscription's `minions_only` skips Icons), surfaced
by `get_special_preview()` as `{is_buff, buffs}` entries and coloured by `_buff_preview_segments()`.
Faces and non-numbered effects (stuns, dispels, dynamic sacrifices) get no number. The multiplayer
**client keeps the simpler single-colour tracers** (no live match manager to resolve the square-restore
against), so this path is gated to `not is_viewer`.

**Gear equip hover (host / single-player).** Aiming a gear card and hovering a legal equip target draws
a green tracer from the player square plus the gear's stat buffs as stat-coloured `+N` tokens
(`_update_gear_hover_preview` → `_gear_buff_list` off the gear's Stats section + any gear-ability
`health_modifier`). A MAX_HEAL consumable adds a green `+N` heal; an offensive poison potion thrown at an
enemy shows a poison `-N`. It reuses the same `FloatingCombatText` segments and clears through
`_clear_hover_damage_preview`; the resting `gear_valid` highlight is left untouched (no override map).

### Buff-special durations (balance pass)

Team-buff specials are authored as `apply_buff` / `apply_dodge_buff` / `apply_damage_resist_buff` calls
in `resolve_special()`, where the `turns` argument is in **card-facing turns** (the engine doubles it —
see `TCGCardInstance.apply_buff`). Three were retuned:

| Special | Was | Now |
|---|---|---|
| Shield Wall (IL) | +2 SHD, 1 turn | +2 SHD, **2 turns** |
| Arcane Barrier (MG) | 50% all-damage resist, 1 turn | 50% resist, **2 turns** |
| Fog of War (SL) | **70%** dodge, 1 turn | **25%** dodge, **2 turns** |

Fog of War is now the outlier among the dodge specials — `s26_mf_special_drift_away` and
`s26_bb_special_smoke_and_mirrors` still grant 70% for 1 turn. That is deliberate: the fog lingers
instead of blanking a single swing. Each change needs three edits kept in step — the resolver arm, the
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
2. **Multi-value / dynamic effects don't fit one field** — `chain_lightning` (4 primary + 2 adjacent),
   `blood_ritual` (sacrifice target HP → true damage to an auto-picked enemy), `feast_of_champions`
   (heal-to-full), multi-stat buffs (`war_drums`, `iron_chef`).
3. **Missing field shapes** — true-damage flag (`assassinate`, `blood_ritual` bypass shields), stun
   *duration* in turns (`lullaby` 3, `ring_toss` 2 — `stun_chance` is a probability float, not turns),
   and a secondary splash value; element stacks are only partly in `stack_count`.
4. **AI-scoring coupling** — `get_splash_preview()` already reads `special_ability.damage_modifier` for
   AI splash scoring (currently 0 for `chain_lightning`); populating it changes AI behaviour and must be
   reconciled in the same pass.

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
4b. BEAST_WHISPERER: ×1.5 if target subclass is Beast
5. BOUNTY_HUNTER: +1 if target is Icon
6. HIGH_HEAT: ×0.5 if target has HIGH_HEAT and element is FIRE
7. POISON: ROTBORN transmutes the hit into healing (heals by the effective damage); other UNDEAD are immune (0 damage). Poison only affects the living.
8. UNDEAD physical resistance: ×0.5 if target undead and element PHYSICAL
8b. HEAL vs living = healing (CHEF_MASTERY doubles)
8c. HEAL vs undead = ×1.5 true damage (CHEF_MASTERY doubles base first)
8d. RESIST (elemental): ×(1−resist_percent) when the attack element matches the resist ability's element (e.g. "Resist Storm"; a default-element "50% Physical Resistance" reduces any PHYSICAL hit, melee or ranged).
8d-ter. RESIST_ALL (e.g. Enchanted Earth Corset — "Grants 50% damage resist"): ×(1−resist_percent) on ANY element, regardless of attack type. Unlike the element-gated RESIST, this reduces every incoming hit — melee, ranged, spell, and specials/splash (mirrored in `resolve_incoming_damage`). Works from creature abilities and equipped gear.
8d-bis. RESIST_MELEE (Tall Stage / DJ Booth — "Melee DMG halved"): ×(1−resist_percent) on **melee** attacks of ANY element only. Distinct from a physical-element RESIST — it never touches ranged/spell hits or specials/splash. (`resolve_incoming_damage` takes an `is_melee` flag so the hover preview matches; specials pass the default `false`.)
8d-quater. DUELIST (the Duelist subclass — Blademaster Rio / Mercenary Charlie): ×0.5 on a **melee** hit when the target has **both** DUELIST and PARRY. The reduction is the parry itself, so it never applies to ranged/spell hits or specials, nor to a duelist that has lost its PARRY. The reflect half of the exchange still resolves normally at step 13.
9. take_damage() — shields absorb first, then HP
10. Element stack application
11. LIFESTEAL: heal attacker 1 HP if HP damage dealt (bypasses undead restriction)
12. (TRANSMUTATION_WARD is no longer a combat-pipeline step — it is now a per-turn DRAW-phase heal: +1 HP per turn, raising max HP when already at full health. See the DRAW phase / `TCGUpkeepResolver.run_healing_keywords`.)
13. PARRY/REFLECT_MELEE: reflect creature's effective attack back (melee only, through shields)
14. ELEMENTAL_PARRY: 1 elemental damage + 1 stack (melee only)
14b. PICKPOCKET: defender in DEFENSE stance has 50% chance to steal one random equipped gear from the attacker into its controller's hand
15. Kill check → LOOT → graveyard → MOMENTUM chain
16. Decrement combat_turns_remaining

## Attack Types

`AttackType { MELEE, RANGED, SPELL }` (`CardAbility.attack_type`) tags how an ability strikes and
drives the attack/defense-cell glyph (`Constants.ATTACK_TYPE_ICON` → sword / bow / pentagram, loaded
via `Constants.get_attack_type_icon`). A creature's live attack type is `get_active_attack_type()`
(the active stance ability's type). Beyond the glyph and the melee-only pipeline hooks (PARRY /
ELEMENTAL_PARRY / RESIST_MELEE), the type also gates **spell-damage potions**:

- **Magic Potion (Mages Guild)** — a consumable whose gear ability is SPELL-typed with a positive
  `damage_modifier` (+3). Unlike an ordinary potion stat boost (baked into `current_attack` at equip
  via `_apply_gear_stat_bonuses`), this bonus is **conditional**: `get_effective_attack()` adds it
  whenever `get_active_attack_type() == SPELL`, in **either** stance — `get_active_attack_type()`
  resolves the active stance's ability, so a SPELL-typed defense ability qualifies just as a SPELL
  attack ability does. A melee/ranged holder gets nothing. The gear card carries `attack = 0` (no flat
  bake) so the bonus lives entirely in the conditional path; the equip hover preview mirrors the same
  SPELL gate via `get_active_attack_type()`.

## Keyword Reference

See docs/AI_LOGIC.md for the full keyword list with synergy groups.

The canonical keyword list is the `KEYWORD_REGISTRY` in `autoloads/constants/tcg_constants.gd`
(one ordered table of `{id, status, group}`); the public `KEYWORDS` (authorable) and `ALL_KEYWORDS`
(superset) arrays are **derived** from it so they can't drift. Validate with
`Constants.is_keyword_known()` (also accepts the parametric `REFLECT_MELEE_<N>` family), not raw
`in ALL_KEYWORDS` tests.

### Keyword Parameters (standardized argument)

A keyword's single numeric argument lives in `CardAbility.keyword_value` — a **whole-number percentage
0-100** for the chance/resist keywords (DODGE, STUN, RESIST, RESIST_ALL, RESIST_MELEE). It is the
canonical authoring field; `-1` means "unset", in which case the engine falls back to the legacy float
fields (`dodge_chance` / `stun_chance` / `resist_percent`, 0.0-1.0) that older cards still use. Always
read the value through the `CardAbility` accessors — `get_dodge_pct()` / `get_stun_pct()` /
`get_resist_pct()` (0-100) and `get_resist_fraction()` (0.0-1.0 for damage-multiplier math) — so the
unit conversion lives in exactly one place. Mods can author either `keyword_value` or the legacy floats
(`ModLoader._convert_ability` reads both).

## Aura System

Recalculated every board refresh, never stored as buffs. AuraCalculator.get_aura_bonuses() scans all allies. Cached on each creature as _cached_aura_bonuses.

- VALOR: all allies +1 damage
- INSPIRATION/INSPIRE: all allies +1 shield
- RALLY: front-row minions +1 damage
- COMPANION: specific pairs +2 damage
- FORMATION: +1 shield per adjacent creature (max +2)
- **TENURE** (Crescent Academy Professors' class ability): a stance-aware, field-wide broadcast. A
  tenured Professor projects its **active-stance ability's** stat modifiers (`damage`/`shield`/`speed`)
  AND that ability's keyword onto **every** friendly creature — attack modifiers while the Prof is in
  ATTACK stance, shield while in DEFENSE. The **stat** half doubles once the Prof has held the board
  `AuraCalculator.TENURE_DOUBLE_TURNS` (10) turns (`turns_on_board`). The **keyword** half is the one
  case where the aura system grants a *keyword* to allies, not just stats:
  `AuraCalculator.get_aura_keywords()` returns them, cached as `_cached_aura_keywords`. `has_keyword()`
  reports intrinsic **or** granted keywords (so combat honours the grant) while `has_intrinsic_keyword()`
  reports only the card's own — **AuraCalculator scans allies with the intrinsic form**, so a granted
  keyword can never feed another aura (no recursion). Granted keywords also "always fire" through
  `has_active_stance_keyword()`, so broadcast per-turn effects (REGENERATE/MENDING) reach the field.
  Each Professor's *unique* element + attribute/keyword identity lives on their stance abilities (the
  payload TENURE broadcasts).

## RESEARCH / STUDY (Crescent Academy) — Scholars amplify Professor auras

The S26 **Crescent Academy** engine pairs **Professors** (Icons, the TENURE broadcasters — see Aura
System) with **Scholars** (Minions, the amplifiers). Each Scholar's three slots:
- **Class ability `Research` (`RESEARCH`)** — a passive that boosts friendly Professors' TENURE aura
  stats by **+25%** each. Computed in `AuraCalculator._research_multiplier` and applied multiplicatively
  in the TENURE branch of `get_aura_bonuses` (stacks with the Professor's own 10-turn ×2).
- **Defense ability `Study` (`STUDY`)** — while the Scholar holds **DEFENSE** stance (studying), it
  **doubles** that Scholar's own RESEARCH share to **+50%**. So two studying Scholars = +100% (a ×2
  aura on every Professor). `_research_multiplier` checks `stance == DEFENSE and has STUDY`.
- **Attack ability** — a weak (dmg 1) elemental strike mapped to an existing Icons TCG move matching
  the Scholar's element (e.g. Fire → *Fired Ceramic Shot*, Hex → *Compound Interest*). Chip damage when
  a Scholar has nothing better to do; the real value is the passive RESEARCH aura.

Both `RESEARCH` and `STUDY` use intrinsic keyword checks inside AuraCalculator, so they never interact
with TENURE keyword-granting.

**Professor identities (Phase 2, DONE).** Each of the 8 Professors has a unique **element** (their
attack ability) plus a **base attribute** carried on their **defense ability** — the payload TENURE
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

Stat attributes (DMG/Shield/Speed) ride the TENURE stat channel; keyword attributes (POISON_BLADES,
REGENERATE) ride the keyword-grant channel. HEAL's "health" attribute is delivered as REGENERATE
because the aura has no max-HP channel.

**Headmistress Mara** is the capstone. Her three slots:
- **Class ability `Magnum Opus` (`MAGNUM_OPUS`)** — like RESEARCH it feeds `_research_multiplier`, but
  by **+10% per turn** she has held the board (`turns_on_board`, stacking — turn 10 ≈ +100%). It also
  marks her as a keyword **broadcaster** (same `get_aura_keywords` path as TENURE): her active-stance
  ability keyword is granted to all friendly creatures.
- **Attack ability `Sunwalker's Blend` (`HIGH_HEAT`)** — so in ATTACK stance she grants a **50% FIRE
  resistance aura** (HIGH_HEAT halves FIRE damage). HIGH_HEAT is `has_keyword`-driven, so the grant
  works through `_cached_aura_keywords`.
- **Defense ability `Twilight Elixir` (`TWILIGHT_WARD`)** — so in DEFENSE stance she grants
  TWILIGHT_WARD, which makes friendly **Undead immune to healing damage** (they take 0 from a
  heal-element hit instead of 150%, and still can't be healed). Read at the heal-vs-undead branch of
  `TCGMatchManager._resolve_attack` (live) and its preview mirror. Granted broadly; inert on non-Undead.

Mara flips stance to choose which aura she projects (offense MOMENTUM vs defensive Undead ward), since
only the active-stance ability keyword broadcasts.

### Legacy Tutelage path (retained in code, unused by shipped cards)

An earlier design put `RESEARCH` on a Scholar's **`attack_ability`**: the Scholar "attacked" a friendly
Icon to permanently empower it (attack-to-buff). Shipped Scholars no longer carry RESEARCH on a stance
ability, so this path is dormant — but the code remains and any future card putting RESEARCH on an
attack/defense ability re-activates it (the interception keys on `get_active_ability().keyword`):

- **Keyword:** `RESEARCH`, carried on a Scholar's `attack_ability`. The grant is read from that
  ability's modifier fields — `damage_modifier` → +ATK, `shield_modifier` → +SHD (defense),
  `speed_modifier` → +SPD, `health_modifier` → +HP (raises max HP). One Scholar may grant several
  stats at once (the Magic Scholar grants +1 to all four).
- **Resolution:** `TCGMatchManager._resolve_attack` intercepts a RESEARCH attacker aimed at a
  same-controller target before the damage pipeline (alongside the HEAL / CLEANSE friendly-target
  branches) and calls `_resolve_research_attack`, which applies each grant via
  `TCGCardInstance.apply_permanent_buff(stat, amount)`. Permanent buffs are NOT tracked in `buffs[]`
  and never tick down — they accumulate for the whole match, reusing `_apply_stat_modifier` (the same
  stat plumbing as the BLOODLUST / BONEHUNTER `bonus_*` kill-trigger accumulators). No internal
  `combat_turns_remaining` decrement: the caller decrements once, like a normal attack.
- **`get_effective_attack` exception:** a RESEARCH attack ability's `damage_modifier` is the tutelage
  GRANT, not bonus self-damage, so it is NOT added to the Scholar's own attack — a Scholar that
  attacks an enemy (no Icon to empower) hits for its base attack only.
- **Targeting / UI:** RESEARCH Scholars surface exactly like HEAL healers — light-blue "has_ability"
  highlight (`_creature_has_research_ability`), friendly Icons painted green, click an Icon to direct
  the research, hover shows the stat-coloured "+N" grant tokens (`_preview_research_buff`). The combat
  AI (`_run_ai_combat` → `_best_research_target`) empowers the biggest friendly Icon whenever one
  exists, falling back to a normal attack. The empower action is gated to friendly **Icons** (the
  scaling engine); sleeping / UNTARGETABLE Icons are skipped.
- **Specials:** `Tenure` (single ally) applies the same permanent buff as an instant burst; the other
  seven Crescent Academy specials are standard AoE damage / heal / team-buff effects (see
  `SpecialResolver` — `final_exam`, `blood_tithe`, `transfusion`, `matriculation`, `clockwork_bulwark`,
  `accelerated_curriculum`, `headmistress_decree`).

## S25 Subclasses (Soldier / Slayer / Bonehunter / Duelist / Beast Tamer)

S25's rank-and-file used to be filed under guild-shaped subclasses ("Legion", "Merc", "Skeleton") that
said which guild a card belonged to — something `faction` already carries — rather than what it *does*.
Five subclasses now group the S25 cards by their shared bonus instead, following the
one-subclass-one-class-ability rule: every member carries the same class ability.

| Subclass | Class ability | Members | Moved from |
|---|---|---|---|
| **Soldier** | "Formation" (`FORMATION`) — +1 DEF per adjacent friendly | Recruit, Royal Guard, Skeleton Warrior | Legion, Legion, Skeleton |
| **Slayer** | "Undead Bane" (`UNDEAD_BANE`) — ×1.5 damage to Undead | Vampire Hunter, Vampire Slayer | Merc |
| **Bonehunter** | "Bonehunter" (`BONEHUNTER`) — +1 SHD per kill, permanent | Bonehunter Squatch, Giant Skeleton | (Squatch already), Skeleton |
| **Duelist** | "Duelist" (`DUELIST`) — take 50% less damage when parrying | Blademaster Rio, Mercenary Charlie | Legion, Merc |
| **Beast Tamer** | "Beast Whisperer" (`BEAST_WHISPERER`) — ×1.5 damage to Beast-subclass targets | Beast Tamer Jason, Beast Tamer Sky | Legion, Merc |

Three cards changed ability as part of the move, since a subclass carries one class ability:

- **Skeleton Warrior** — "Boney" (`DODGE` 10%) → "Formation" (`FORMATION`).
- **Giant Skeleton** — "Boney" (`DODGE` 10%) → "Bonehunter" (`BONEHUNTER`), matching Squatch exactly.
- **Blademaster Rio / Mercenary Charlie** — "Bounty Hunter" (`BOUNTY_HUNTER`, +1 DMG to Icons) →
  "Duelist" (`DUELIST`). Both keep `PARRY`, which DUELIST requires.

**Soldier and Beast Tamer cross guilds on purpose.** Skeleton Warrior is Shadow Legion and the other two
Soldiers are Imperial Legion; Beast Tamer Jason is Imperial and Beast Tamer Sky is Shadow. A subclass
names a fighting style, not an allegiance (S25 already shared "Merc" across both guilds). Jason and Sky
were already the same card in two coats of paint — identical 6/2/2 chassis, identical "Beast Whip" /
"Trained Stance" / "Beast Whisperer" abilities — so the subclass merely names what they already shared;
neither card's abilities changed. The "Skeleton" subclass is now empty — the skeletons keep their
identity in their card names. Leftover **Legion** (Royal Captain Tony, Royal General Daniel) and **Merc**
(Huntress, Sellsword) still carry mixed class abilities and are the next audit's problem.

`DUELIST` is the only new keyword here: appended to `KEYWORD_REGISTRY` (order matters — the editor
dropdowns are index-parallel over the derived arrays) and implemented in
`DamagePipeline.defense_modifiers` as step 8d-quater, so the hover preview shows the same reduced number
the commit path deals.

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
| Defense | "Thick Hide" +2 SHD | "Night Mist" +1 SHD, `DODGE` 30% |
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
`damage_modifier = 5` for the new `BODYWEIGHT` keyword, and both cards dropped to **5 HP** (from 6).
The result: a fresh Slider slides for exactly **5**, and every upkeep its "Aura Farm" class ability
(`AURA_FARM`, +1 max HP per turn, healing the new point too) adds **+1 to the swing** — the class
ability is now the damage engine, not just a survivability perk. Chip damage cuts the swing straight
back down, and the bigger hits feed bigger overkill into the `MOMENTUM` chain they already carry.

`BODYWEIGHT` is a **replacement**, not a bonus — that is what separates it from `VITALITY`:

| | `VITALITY` (Earth Witch Kat) | `BODYWEIGHT` (the Sliders) |
|---|---|---|
| ATTACK stance | printed attack **+** current HP | current HP **in place of** the printed attack |
| DEFENSE stance | unaffected | unaffected |

Both live in `TCGCardInstance.get_effective_attack`; BODYWEIGHT enters through `_bodyweight_base()`,
which swaps `definition.attack` for `current_hp` while preserving every runtime delta already folded
into `current_attack` (equipped gear, temporary buffs, RESEARCH grants) — so a Slider still gets full
value out of a sword, only its own printed 3 is displaced. A card carrying both keywords counts HP
once: `get_effective_attack` skips the VITALITY term when BODYWEIGHT is present.

DEFENSE stance is deliberately untouched, which is what keeps the Sliders' **"Cannonball" swinging for
3** — the printed attack — alongside its +2 shield. Only ATTACK stance reads the body as the weapon.

`MOMENTUM` moved off the attack ability's single `keyword` slot to make room, and is unaffected: it is
still on the card's top-level `keywords` array and on the "Cannonball" defense ability, and combat asks
`attacker.has_keyword(&"MOMENTUM")`, which searches both.

**Wild Beast Crispy and Armored Wolf both attack with "Blood Bite"** — the ability authored for Luna
Bloodhound, copied verbatim: +2 SANGUINE, `LIFESTEAL`, 50% sanguine proc. It replaces Crispy's
"Bloodrage" and the Wolf's "Frenzy", both of which were `speed_modifier = 1` attacks, so **both cards
lose their second combat turn** in exchange for the damage, the drain and the bleed. Their `BLOODLUST`
class ability (+1 DMG per kill, permanent) is untouched and now stacks on a bite that heals them for
every hit that lands.

### Two S25 card-data gaps (fixed)

Both were authoring gaps in the `.tres` files, not UI bugs:

- **The three Novice Mages had no `class_ability` at all** — their "Mage Robes" (50% magic `RESIST`)
  lived on the *defense* ability, so `CardDetailCreaturePanel._style_class_ability_cell` hid the CLASS
  row entirely (it hides a null ability rather than drawing an empty box, which is the right call).
  They were the **only** creature cards in the whole S25+S26 catalogue missing one. "Mage Robes" moved
  to the class ability — where an always-on robe belongs, and matching the Elementals' "Elemental
  Attunement" precedent — leaving the defense ability as "Novice Ward" (+2 SHD). Combat is unchanged:
  `DamagePipeline` finds RESIST through `find_ability_with_keyword`, which searches attack, defense and
  class abilities alike. The resist is now authored as `keyword_value = 50` rather than the deprecated
  `resist_percent` float.
- **The Assassin's "Poison Blades" class ability had an empty `description`**, so its CLASS row rendered
  with no text. Filled in from its sibling Shadow Assassin: "Attacks add 1 poison token". A sweep of
  every card confirms no other class ability carries a keyword with a blank description.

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
  heal, poison immunity and undead physical resistance now split within a guild deck.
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
name — **Big Daddy Ghøt** and **Chef Admiral Tony**. S26 went from 269 to 216 cards and from 86 Icons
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
together with the data-driven `COMPANION` keyword (class ability + `companion_partner_ids`) so playing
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
"Blood Empress Rachel", `subclass` "Warlord" → "Blood Empress", her class ability "Warlord's Banner" →
"Blood Empress's Banner", her three art files (base + `beach` + `halloween` variants) renamed to match
the id, and the Armada's Exotic + Tournament bounty decks repointed (their `deck_name` "Warlord's
Wrath" → "Blood Empress's Wrath"). Stats, keywords and abilities are untouched. **The S25
`il_empress_rachel` is a separate character card and was deliberately left alone.**

Two knock-on notes: the id change means an existing save's copy of the old card no longer resolves
(there is no card-id alias table), and `s26_ra_warlords_standard` ("Warlord's Standard") keeps its
name — it is the Armada's battle standard, a distinct GEAR card, not Rachel's title.

### Painted Sirens subclasses (Tidecaller / Painter / Colorshifter / Venomsinger / Stinger)

The Cove's Icons are grouped by **what they do to the water**, and — per the "one subclass = one class
ability" rule from the subclass audit — every Icon in a subclass carries the *same* class ability. Only
the ATTACK ability (its element and its name) distinguishes one character from another:

| Subclass | Class ability | Keywords | Chassis (RARE) |
|---|---|---|---|
| Tidecaller | "Haste" (HASTE) + shared "Salt Scale" DEF (RESIST 50% MAGIC) | HASTE, RESIST | 2/2/1/2 |
| Painter | flavor-only (each Painter's own role in the studio) + "+1 Shield to self" DEF | — | 3/3/1/3 or 6/2/2/2 |
| Stinger | "Sting" (ELEMENTAL_PARRY, POISON) + "Bell Fold" DEF (+1 Shield) | ELEMENTAL_PARRY | 5/2/2/2 |

**Stinger** is the newest subclass — the Cove's bell-sirens, a contact strain that punishes whoever
closes on them. Their class ability puts `ELEMENTAL_PARRY` (element POISON) on every Stinger, so a
melee attacker takes 1 POISON damage plus a poison pip on the way in (`TCGMatchManager` step 14). It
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
necessarily a class-ability move: he traded HASTE/RESIST and his STORM call for the Painter's MAGIC
brush and shield coat. Nothing outside the card file referenced the old id, so no deck needed
repointing — but as with Rachel, an existing save's copy of the old id no longer resolves.

### Black Banner subclasses (Pirate / Surgeon)

Black Banner's rank-and-file Icons were all one subclass, **Pirate**, sharing the class ability "Loot"
(`RECYCLE` — spend a turn to pull a GEAR card from either graveyard back to hand). The crew that boards
ships picks the wrecks over afterwards. (The guild's other subclasses — Cutpurse, Merc, Witch, Beast —
are unaffected by everything below.)

| Subclass | Class ability | Members |
|---|---|---|
| Pirate | "Loot" (RECYCLE) | Chris, Kim, Mikey, Ram, Sophia, Contraband Runner, Deep Diver, Shadow Broker, Trader Teegan |
| Surgeon | "Ship's Surgeon" (REGENERATE) | Dr Misha |

**Dr Misha is the Banner's healer** (`s26_bb_dr_misha`, RARE Icon, 6/2/2/1, Living). She is modelled on
the S25 `mg_heal_mage_misha`: the same "Grand Healing" SPELL attack at `element` HEAL and the same
"Barrier" defense (+2 Shield, `RESIST` 50% vs magic). Two deliberate differences from the Mages Guild
card: the RESIST amount is authored as `keyword_value = 50` (the canonical 0-100 field) rather than the
deprecated `resist_percent` float, and her class ability is a new one-member subclass, **Surgeon** —
"Ship's Surgeon" (`REGENERATE`) — instead of MAGIC_CIRCLE, so the one-subclass-one-class-ability rule
holds without touching any existing Banner subclass. Being a HEAL-element attacker she never auto-swings
at the face, heals Living allies for 2, and burns Undead for 150% (the `HealEffMatrix` path, not a
per-card rule).

**The Rum Runners moved Black Banner → Gilded Galley.** The three smugglers left the Banner wholesale:
`s26_bb_rum_runner_neal` / `_matt` / `_ram` → **`s26_gg_rum_runner_neal` / `_matt` / `_ram`**, with
`faction` `BLACK_BANNER` → `GILDED_GALLEY` and the files relocated to
`shared/data/cards/s26/gilded_galley/`. **Rum Runner** stays one subclass with one class ability —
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
`_evan` / `_liz`, who are all still Chefs. Moving her would be a class-ability move under the
one-subclass-one-class-ability rule, and it would cost her "Round on the House" (`REGENERATE`) for the
Rum Runners' "Running the Blockade" (`HASTE`) — a real nerf to a card the rename was only meant to
retitle. Nothing outside her card file referenced the old id.

### Danny D. Orito (Motley Flotilla)

`s26_mf_danny_dorito` → **`s26_mf_danny_d_orito`**, "Danny Dorito" → **"Danny D. Orito"**, plus a full
re-kit of both stance abilities (his class ability "Never Bombs" and his 7/2/3/1 Bard chassis are
unchanged):

- **ATTACK is now "Cheese Snack"** — a heal. `element` HEAL with `damage_modifier` 2, so it restores 2
  HP to a Living ally, no-ops on Mech, and burns Undead for 150% through the shared `HealEffMatrix`; as
  a HEAL-element creature he also stops auto-swinging at the enemy face. This replaces "Merciless
  Heckle" (STORM + `TAUNT`), so `TAUNT` left the flat `keywords` array with it.
- **DEFENSE is now "Couch Locked"** — `BURROW`, replacing "Thick Skin" (+2 Shield). Authored exactly
  like `tf_scraphopper`'s Burrow: the keyword sits on `defense_ability` **only** and is deliberately
  *not* in the flat `keywords` array, because `has_active_stance_keyword()` reads the flat array as
  unconditional. Listed there, BURROW would block him from ever attacking; on the defense ability it is
  stance-gated — untargetable while defending, and he surfaces by switching to ATTACK stance. No shield
  modifier, since an untargetable creature has nothing to shield against.

That leaves his `keywords` array empty, which is correct: BURROW is stance-gated and he has no
unconditional keyword left. Nothing outside his card file referenced the old id.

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

## Structured Combat Events (mod debugging / headless)

Alongside the human-readable combat log there is a **machine-readable** event stream. `CombatEvent`
(`icons_tcg/scripts/match/combat_event.gd`) is a typed record — `{kind, turn, phase, actor, actor_id,
target, target_id, keyword, amount, element, data}` — and `CombatEventRecorder`
(`.../combat_event_recorder.gd`) subscribes to the match manager's signals and builds one event per
combat occurrence. `TCGMatchManager` owns a recorder (built in `setup_match`); read the stream with
`get_combat_events()` (Variant-safe dicts) or connect to `event_recorder.combat_event` for a live feed.

This is **additive and UI-free**: the recorder only observes signals already emitted, never mutating the
match, and the existing `CombatLogController` display path is unchanged. It exists so a mod author can
debug effects against structured data (actor/target/keyword/amount/element) instead of re-parsing
display strings. As part of this, three previously-silent stat mutations now emit signals —
`bloodlust_triggered`, `bonehunter_triggered`, and `gear_looted` (LOOT gear theft) — so a creature's
numbers never change without an observable event.

## Card Art Variants (themes)

Each card's art can have optional alternate **variant** images grouped by a **theme**. The implicit
`default` theme (`CardDatabase.DEFAULT_ART_THEME`) is the base/core art every card already ships with;
registered themes (`CardDatabase.ART_THEME_DISPLAY_NAMES`, currently `beach` / `halloween`) are
additive alternate art sets. **Variants change ART ONLY** — never stats, abilities, keywords, or
economy.

- **On-disk convention.** Themed images live in a same-named subfolder of the season art dir,
  mirroring the base filename (season prefix stripped): `assets/card_art/s26/halloween/<name>.png`,
  `assets/card_art/s26/beach/<name>.png`. A card "has" a theme only when a matching image exists; a
  missing themed image falls back to the base art so a card never renders blank. The placeholder
  beach (solid blue) / halloween (solid orange) sets ship for the S26 cards only.
- **CardDatabase API.** `get_card_texture(card_id, theme := DEFAULT_ART_THEME)` — the DEFAULT path is
  byte-for-byte the original (same `card_id` cache key + ModLoader path); a themed request is cached
  under a `"theme|card_id"` key. `get_available_art_themes(card_id)` returns DEFAULT plus every
  registered theme with art on disk (existence-checked, never cache-derived); `card_has_theme_art`,
  `get_art_theme_display_name`, and `get_registered_art_themes` round out the queries.
- **CardVariantMgr (autoload).** The player-state layer: which themes are **unlocked** and the
  **active theme per card**. Persists per-profile (`card_variants.json`, immediate write like
  CurrencyMgr) and is serialized into save slots by `SaveManager` (`card_variants` key). `default` is
  always unlocked; `is_theme_unlocked` / `unlock_theme` gate the rest. Until dedicated unlock sources
  (shop/datashards/achievements) are wired, every registered theme is **seeded unlocked**
  (`_ensure_registered_unlocked`) so the feature is demonstrable. `get_selectable_themes_for_card`
  (DEFAULT + unlocked-with-art), `get_active_theme` (self-healing — falls back to DEFAULT if the
  stored theme lost its unlock or art), and `set_active_theme` are the per-card surface; emits
  `active_theme_changed`.
- **Where it shows — `CardDatabase.get_active_card_texture(card_id)`.** This is the single resolution
  point for "draw the chosen variant": it reads the card's active theme from `/root/CardVariantMgr`
  (decoupled lookup — falls back to DEFAULT base art when the autoload is absent, so tools/tests and
  pre-variant output are byte-identical) and returns the themed texture. The **live match board**
  uses it everywhere a card is drawn — creature slots (`card_slot`), hand cards (`hand_card`), and the
  spawn flash art (`game_board_controller`) — as do the `CardDetailCreaturePanel` previews (shop, card
  editor, detail views), so a card's art is consistent across the whole match. Identity squares keep
  using the deck's profile-picture art (a separate avatar concept). The board reads the active theme
  at slot-population time; since the shop isn't reachable mid-match there's no need to react to
  `active_theme_changed` live. **Multiplayer:** the active theme is local-only client cosmetic keyed
  by card id (never relayed), so each client renders its own player's chosen art.
- **Shop scroller.** The deck-builder Shop tab's preview adds a ◀ Theme ▶ row (`_theme_row`,
  `_on_theme_cycle` / `_refresh_theme_scroller`) shown only when the selected card has more than one
  selectable theme. Cycling sets the card's active theme via `CardVariantMgr` (persisted) and
  refreshes the preview; the label reads the active theme's display name.

## Deck Builder

Card browser (reusable component) with filter bar (Source/Type/Rarity/Guild/Sort). Object pool — card instances created once, visibility toggled on filter. Batch loading 15/frame.

The deck builder + shop (`DeckBuilderController`) lays out three columns, with the filter bar on the far left. Deck Builder tab: filter bar (20%) | inventory (40%) | current deck (40%). Shop tab: filter bar (20%) | catalogue (50%) | Buy/Sell panel (30%). The filter bar is reparented out of the inventory browser into the left-hand column and switched to a vertical stack (`set_filter_bar_vertical`); its rows are `FlowContainer`s that wrap their buttons to the column width (horizontal scrolling is disabled, vertical only) so nothing is clipped or spills off the right edge. The inventory, deck, and shop catalogue grids all size cards to fit 4 across their panel via `CardBrowserController.set_target_columns(4)`, recomputed on resize. `set_target_columns` is honoured even when called before the grid enters the tree (the deck grid sets it at construction) — the resize hook is wired in `_build_ui`.

Neither tab uses the floating hover preview (`set_owns_hover_preview(false)`). The Shop tab's Buy/Sell panel embeds a static `CardDetailCreaturePanel` for the selected card, an "Owned: N" readout, and tall Buy/Sell buttons whose cost subtitle pairs the doubloon number with a gold-on-black coin (`MenuStyle.make_coin`).

### Shop unlocks — two independent routes

`DeckBuilderController._is_card_unlocked` gates both the Shop grid (as the browser's visibility
predicate, so locked cards never appear) and the Buy button. A card is unlocked when **either** holds:

1. **Ownership** — the player holds at least one copy (`CardCollectionMgr.has_card`), whatever its
   rarity. This covers every acquisition route outside the bounty track: the post-victory slot machine,
   tournament rewards, datashards, a starter deck.
2. **The bounty track** — `StatsMgr.is_tier_unlocked` for the card's rarity tier unlocks *every* card of
   that rarity (Common from the start, then Odd / Rare / Exotic as the campaign progresses).

Exotic Icons sit outside route 2 by design — the bounty track never unlocks them wholesale, so owning
one is the only way it reaches the shop.

Route 1 previously applied to Exotic Icons ONLY, so a Rare card won off the slot machine stayed
invisible in the shop — unsellable, and unbuyable as a second copy — until the Rare bounty tier came in.
Because ownership is itself an unlock, buying or selling can change what belongs in the grid, so both
handlers call `CardBrowserController.refresh_visibility()` (a cheap re-filter of the loaded pool, not a
reload) after the collection changes.

Selection cursor: each grid (`CardBrowserController`) tracks a highlighted "cursor" card — the active grid paints it with `HandCard.set_selected` (gold glowing border) and re-anchors it across filter/sort/lazy-load via `_reconcile_selection`, so the highlight (and the Shop preview that follows `card_selected`) is never blank. The grid auto-selects its first card on activation (`set_selection_active` / `select_first_card`, deferred until the pool streams in). The cursor is driven by the mouse (a click routes through `_select_visible_index`) or the arrow keys: `DeckBuilderController._input` handles them ahead of focus traversal — left/right walk a row, up/down step by `get_selection_columns()` — and is skipped while a `LineEdit`/`TextEdit`/`OptionButton` holds focus. The Shop tab's catalogue is always the active grid; the Deck Builder tab starts with the inventory active and **TAB** swaps the cursor to the deck grid and back (clicking a card in either grid also makes it active, mirroring TAB).

The ProfileBar's Shop button is a no-op inside the deck builder itself (`shop_navigation_enabled = false`) — reopening would spawn a second builder and reload the whole catalogue.

Lazy-load reveal order and the guild filter buttons both follow `Constants.GUILD_LOAD_ORDER` — a single hand-authored list grouped by season (S25 → S26 → S27, ordered within each season). Cards whose faction isn't listed (mods) stream in last. Each pooled card gets its final `custom_minimum_size` set *after* `add_child` (HandCard's `_build_ui` resets it on `_ready`), so cards render at full size as they appear rather than squished until load completes.

## Deck Editor (developer tool)

Reached from the deck builder's shared EditorNavBar **DECK EDITOR** button — surfaced only once the Mods submenu's single **DEV TOOLS** toggle is on — the Deck Editor is a **third tab (`Tab.DECK_EDITOR`) of `DeckBuilderController`** (`deck_builder_controller.gd`), sitting beside SHOP and DECK BUILDER; there is no separate `DeckEditorController` class or `deck_editor.tscn` scene. The EditorNavBar's DECK EDITOR view routes to `_set_active_tab(Tab.DECK_EDITOR)`, which swaps in the editor's own deck grid in place (no reload — all three tabs share this scene's catalogue). It's a developer-mode editor for the game's *pre-authored* deck `.tres` files and shares the deck builder's three-column chrome (filters 20% | card catalogue 40% | current deck 40%), the relocated vertical filter bar, the right-click detail preview, and the TAB / arrow-key selection cursor. The player-facing Deck Builder tab is unchanged and still opens from the ProfileBar's Shop button.

Differences from the Deck Builder tab:
- **No buy/sell.** The Deck Editor tab is the full-screen editor; unlike the Shop tab it carries no Buy-Sell panel — just the catalogue and the editor's deck grid.
- **Full catalogue, ungated.** The card grid shows every card (`set_owned_only(false)`, `set_season_filter(-1)`) regardless of ownership or campaign unlocks, so any card can be dropped into any deck. No composition caps (size / copies / Icon / Minion) — a developer may build whatever a deck needs; the header shows live `(N cards · XI YM)` counts.
- **Deck picker.** A dropdown grouped by source directory (`DECK_DIRS`: `starter_decks/`, `default_decks/`, `icon_decks/`, each behind an `OptionButton` separator) lists every shipped deck by `deck_name`. `_picker_entries` is kept index-parallel to the popup items (placeholder + separators carry an empty path) so selecting a real entry loads its `.tres`.
- **Writes back to disk.** Save mutates the loaded `DeckDefinition` in place (so the cached copy the rest of the game reads stays in sync — no project reload) and `ResourceSaver.save`s it back to its source `.tres`. Reload re-reads past the resource cache (`CACHE_MODE_REPLACE`) to drop unsaved edits. The deck-name field is editable and persisted; the filename is unchanged.
- **Preserves unknown card IDs.** Card IDs not present in `CardDatabase` (e.g. the stale `icon_decks/` test decks) can't render in the grid but stay in the working list and survive a save; the header flags them as `+N unknown` so they aren't silently dropped.

## Card Editor

**Entry points.** The Card Editor is reached from the shared EditorNavBar's **CARD EDITOR** button (in the
deck builder / deck editor, once the Mods submenu's DEV TOOLS toggle is on), from the IconsTD / Empire Icon
`EditorTabHost`'s Card Editor tab, and directly from the **title screen** (`main_menu.gd` → "Card Editor"),
which opens it as a full-screen overlay and wires its nav bar's BACK / Shop / Deck Builder / Deck Editor
buttons (so none are dead) — mirroring the in-game `ProfileBar` host.

**Two panels** (`card_editor_controller.gd`). The **LEFT** panel is the full card-detail preview
(`CardDetailCreaturePanel`): it fills the body's full height and is only as wide as a 5:7 portrait card
needs at that height (`_resize_preview_host` sets its `custom_minimum_size.x = height·5/7` on resize, so
the editor panel claims the rest of the row). The **RIGHT** "dynamic" panel stacks a top bar (just the
Load-card button), the swappable **live edit container**, and a bottom action bar.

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
| **Class** cell | CLASS | class ability + flavor text |

All mode panels are built once (`_build_edit_modes`) into a plain `_edit_host` Control and toggled by
visibility (`_show_edit_mode`) — every section builder still runs so the whole load / apply / save pipeline
(and every form-widget reference) is unchanged; only *where* the sections live moved. STATS/IDENTITY/ATK/
DEF/CLASS are vertical scrolls; ASSETS and the inline **SUMMARY** (below) fill the bounded container.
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

**Projectile VFX controls.** Each ability section (ATK / DEF / CLASS) also carries a **Projectile** dropdown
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
  (`_load_ability_from_resource` for the stance/class abilities, `CardDatabase.get_card_texture` for the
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
  nulls a blank section) so fields the editor doesn't expose (`stack_count`, gear/special abilities,
  companion ids, doubloon cost, targeting, splash) are preserved. A brand-new core card derives its id
  from the name and its folder from `Season`/`GuildFaction` enum keys (which lowercase exactly to
  `shared/data/cards/<season>/<guild>/`). After saving it upserts the card into `CardDatabase._cards` (and
  points `_texture_cache` at any selected art) so the edit is live in-session without a reload. A
  transient status line in the bottom bar reports both saves.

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

## Hotkeys

SPACEBAR: toggle hand panel. TAB: toggle combat log. ENTER: end phase. SPACE/TAB/ENTER are guarded against firing when popups are open or text inputs are focused.

ESCAPE is handled by `_handle_escape()` in priority order (so it works even while an overlay menu is open): (1) a quit confirmation dialog is up → let it handle its own Escape; (2) a sandbox debug menu is open → close it; (3) the graveyard / conjure viewer is open → close it (**every game mode**, not just sandbox); (4) an in-progress selection exists (a card, attacker, …) → cancel it; (5) otherwise, in the normal game with nothing to dismiss → mirror the X / exit button (the quit confirmation dialog).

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
  `DeckDefinition.get_profile_card_id`, a rival's from its rolled card); non-leaf nodes centre on
  their feeders for the classic narrowing shape. The canvas draws orthogonal connector lines coloured
  by bracket (Winners gold, Losers slate, GF white). The player's next match is highlighted. Pure
  component: emits `next_match_requested` / `back_requested`, driven only through `setup(run)`.
  - **Fills the screen.** The bracket is laid out at a fixed natural size, then uniformly scaled to
    FIT (and centred in) the view area (`_fit_canvas_to_view`, re-run on every resize, capped at
    `MAX_FIT_SCALE`) instead of sitting in a scroll box — so the cards and labels scale up with the
    window.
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

**The victory screen never resizes itself (DO NOT REGRESS).** A Campaign win reveals the *Spoils of
War* slot machine plus a **Rewards** grid below it. That grid's footprint is claimed **up front**, by
`PostGameController._reserve_rewards_space()`, before the first spin — so the screen opens at the size
it will still be after the last card lands. It used to be an empty `HBoxContainer` that jumped from 0
to 140 px the instant the first card was won, growing and re-centring the whole panel under the
player's cursor mid-animation.

Two mechanisms hold it still, and both matter:

- The tiles live in an `HFlowContainer` (not an HBox), so a long win streak **wraps** onto a second
  line instead of widening the panel. Columns are derived from `_SLOT_PANEL_MIN_SIZE.x` minus the
  panel's content margins — the panel's *minimum* width, not its live width, so the reservation is
  fixed before layout runs. A panel that ends up wider just wraps into fewer rows and leaves slack.
- That flow container sits inside `_rewards_host`, a **plain `Control`** with the reserved
  `custom_minimum_size.y`. Same trick as `CardSlot`'s hosts: a Control reports no minimum size for its
  children, so a tile added mid-animation cannot push the panel taller.

The reserved row count comes from `SlotMachineController.TIER_SPINS[tier]` — one card per spin, so the
tier's spin count is the ceiling on cards won. At the largest tier (Tournament, 10 spins) that is two
rows of six. If the tile size, tile gap, or a tier's spin count changes, the reservation follows
automatically; only a much larger `TIER_SPINS` entry would need a fresh look at the panel height.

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
- **Healing** — every HP-restore site routes through `_record_healing(card, amount)` (REGENERATE, FORAGE/SCAVENGER, MAX_HEAL, MENDING, LIFESTEAL, splash heal, HEAL-element attacks); only positive amounts on the player's creatures count.
- **Resurrections** — `_count_resurrections(results, player_resurrector)` counts creatures a resolver reports as `"resurrect"` (GRAVE_ROB conjure + resurrection specials), by class, for the player only.

Flush points: **Quickplay / Campaign** flush through `tcg_main_controller._award_match_doubloons` (the battle's `reward_provider`, invoked once at match end with the match manager) plus a forfeit-loss path in `_on_battle_finished`; **Tournament** rounds flush in `tournament_manager.on_match_ended`, and a tournament win is recorded in `_on_bracket_half_completed`. A match in which the in-match Sandbox dev tool is engaged never flushes — `_suppress_rewards_for_sandbox` clears the battle's `reward_provider`, so the match-end payout/stat path is skipped.

**Campaign loss penalty.** Losing a Campaign match (any tier) charges a doubloon penalty so players can't escape a loss for free — `_compute_loss_penalty()` rolls `randi_range` across `LOSS_PENALTY_FRACTION` (40%) of the `WIN_REWARD_MIN..WIN_REWARD_MAX` (15–50) win range, then scales by the active `_reward_multiplier` (the same per-tier multiplier a win uses) and finally by that tier's `LOSS_PENALTY_TIER_SCALE` softener — **Common and Rare are halved** (0.5), Odd / Exotic / Tournament are unscaled — because Common and Rare are where players grind and experiment. The dictionary is keyed by the `CampaignMainController.TIERS` ids and read against `_campaign_tier_id`; a missing entry means 1.0. A played-out **defeat** deducts it inside `_award_match_doubloons` (when `_compute_base_reward` returns 0) and returns the negative amount, which `PostGameController.show_results` renders as a red `-N Doubloons` line on the defeat screen. A **forfeit** (quitting mid-match) charges the identical penalty in `_on_battle_finished`; since a forfeit shows no post-game screen, the quit-confirmation dialog in `card_battle_controller._show_quit_confirmation` warns Campaign players of the cost up front. Every deduction is clamped via `mini(penalty, CurrencyMgr.get_doubloons_raw())` so doubloons never go negative. Quickplay/Sandbox losses are never penalized.

### Player Profile screen

`PlayerProfileController` (`icons_tcg/scripts/player_profile_controller.gd`) is the Q/E wrap-around triptych (Profile / Stats / Settings) opened from the ProfileBar. The **Stats** tab is a vertical `ScrollContainer`:

- Top split: a "Stats" summary panel (headline totals + the campaign win/loss table) beside the win/loss **donut charts** (rarity + faction, for wins and losses).
- Detail panels below: **Damage by Element**, **Creatures** (Slain by rarity/class as Enemy vs Ally + Resurrected by class), and **Elemental Effects** (Inflicted vs Taken). Element rows are tinted with `Constants.ELEMENT_COLORS` and rarity rows with `Constants.RARITY_COLORS`, lifted via `_readable_on_dark` so near-black colours (e.g. Poison) stay legible.

The **Settings** tab carries the Audio / Video stubs, a Delete Profile action, and an **About** button. About opens `AboutScreen` (`icons_tcg/ui/about_screen.gd`) as a full-screen overlay on top of the profile (Back / Escape emit `back_requested`, which frees it): a **Build Details** panel (game title + build number, read from `Constants.BUILD_VERSION` — the single source of truth, currently `0.4.0-Alpha`) over a **Credits** panel. Credits are a classic centred roll grouped by department, driven entirely by the `AboutScreen.CREDITS` data table (every role currently filled by the solo author); appending a name to a role's `people` — or adding a new role/department — is all it takes to expand the roll. The same `AboutScreen` is re-used by the **title screen's Credits button** (`main_menu.gd` → mini-games column), anchored full-rect there since that menu's root is a plain `Control` (the profile host is a `PanelContainer`, which stretches it automatically).
