# Audit — Board Card Positioning, Scale & Stat Refresh (Icons TCG)

**Scope:** the on-board card display pipeline — object orientation, position, scale, and
refresh-on-stat-change (aura, debuffs, shield/armor, damage, element stacks). Driven by the
reported bug: *cards on the board occasionally glitch off their creature square and straddle two
squares, then snap back into place an action or two later.*

**Files audited**

| File | Role |
|------|------|
| `icons_tcg/ui/card_slot.gd` | One board slot: builds the card frame, sizes it per stance, renders stats/art/stance cells/overlays/pips, signature-gated refresh |
| `icons_tcg/ui/game_board_controller.gd` | Lays out the 4 rows, wraps slots in aspect-ratio squares, enforces square heights, routes `refresh_full_board()` / `refresh_slot()` |
| `icons_tcg/scripts/card_battle_controller.gd` | Calls `refresh_full_board()` after every action; deferred stance refresh |

---

## TL;DR

> **Status (update):** the primary fix (F1 + F2) and F3/F4 have been **implemented** on this branch
> — `card_slot.gd` now drives the frame via an `AspectRatioContainer` and `game_board_controller.gd`
> no longer pins creature-slot heights. F5/F6 remain advisory. See §Resolution and the closing note.

The straddle/offset bug is a **card-frame sizing race**, not a logic error in the board model.
The card *frame* (the 5:7 / 7:5 rectangle that holds the art) is **sized imperatively** from a
value (`CardSlot.custom_minimum_size.y`) that is written **asynchronously** by a separate squaring
pass (`GameBoardController._apply_slot_square_heights`, run behind `await get_tree().process_frame`).
When a card is displayed while that value is stale — or before it has been written for the current
board geometry — the frame is sized for the *wrong* square. Because `update_display()` early-returns
on an unchanged display signature, the mis-sized frame is **never re-fit until the card's stats
change again** (or the slot happens to resize). That is exactly the observed pattern: wrong for a
beat, correct "an action or two later."

There is also a **redundant double mechanism** for making slots square (a per-slot
`AspectRatioContainer` *and* the manual height-pinning pass) that can momentarily disagree, which is
what feeds the stale value into the frame sizer.

The stat-refresh path itself (aura/debuff/shield/damage/stacks) is **sound** — the display signature
covers the mutable fields — with one narrow caveat noted below.

**Recommended fix:** make the card frame layout-driven via its own `AspectRatioContainer` (ratio set
from stance), so it always fills its square proportionally and reactively. This deletes the
imperative sizing, the deferred frame calls, the `custom_minimum_size.y` dependency, and the race in
one move. Details in §Resolution.

---

## How the board is built (ground truth)

Per row (`game_board_controller.gd:172-287`): an `HBoxContainer` of 9 cells. Each creature slot is
wrapped by `_wrap_slot_in_arc()` (`:162`) in an `AspectRatioContainer` (`ratio = 1.0`,
`STRETCH_WIDTH_CONTROLS_HEIGHT`, `SIZE_EXPAND_FILL` h / `SIZE_SHRINK_CENTER` v). So the HBox already
forces each slot to a width-driven **square**, centered in the row.

Inside a slot (`card_slot.gd:177-318`):

```
CardSlot (PanelContainer, clip_contents = true)        ← :106
 └ CenterContainer (PRESET_FULL_RECT)                  ← centers the frame
    └ _card_frame (PanelContainer, sized imperatively) ← :157-158
       └ _portrait_layout (VBox: stats / art / stance cells)
+ _pip_overlay (child of slot, anchored bottom, z_index 1)
+ _attack_indicator (child of slot)
```

The frame's size is computed by `_update_card_frame_for_stance()` (`:137-158`):

```gdscript
var slot_size: float = custom_minimum_size.y          # <-- the stale-prone input
if slot_size <= 0.0: slot_size = size.x               # first-frame fallback
...
_card_frame.custom_minimum_size = Vector2(card_w, card_h)
_card_frame.size = Vector2(card_w, card_h)
```

That `custom_minimum_size.y` is **not** set by the slot itself; it is written by
`GameBoardController._apply_slot_square_heights()` (`game_board_controller.gd:878-894`):

```gdscript
var front_height: float = _player_front_slots[0].size.x   # slot[0]'s CURRENT width
for slot: CardSlot in _player_front_slots + _opp_front_slots:
    slot.custom_minimum_size.y = front_height
```

which itself runs only behind a deferred layout settle:

```gdscript
func _enforce_slot_squares():           # :855
    await get_tree().process_frame
    _apply_slot_square_heights()
func _on_board_resized():               # :866  (coalesced, also deferred)
    await get_tree().process_frame
    _apply_slot_square_heights()
```

---

## Findings

### F1 — Card-frame sizing race (root cause of the straddle/offset bug) — HIGH

The frame size depends on `CardSlot.custom_minimum_size.y`, written **asynchronously** by
`_apply_slot_square_heights()` after `await process_frame`. The frame is **also** fit asynchronously
(`update_display()` ends with `call_deferred("_deferred_update_card_frame")`, `:466`). Two
independent deferred operations with no ordering guarantee between them:

1. If the frame is fit **before** the height pass has written the value for the current geometry,
   `custom_minimum_size.y` is either `0` (→ falls back to `size.x`, a transient pre-layout width) or
   the value from a **previous** board size (e.g. before the hand panel was toggled with SPACE, which
   changes the board's available area).
2. The frame is sized for that wrong square. Because the `CenterContainer` centers it and the slot
   has `clip_contents = true`, an oversized frame is **clipped** — visually it reads as a card that
   overflows its square and bleeds toward the neighbouring row/column (the "straddling two squares"
   the user sees); an undersized frame reads as a card floating off-center in its square.
3. **It is then never corrected on its own.** `update_display()` early-returns when the display
   signature is unchanged (`:404-406`), so no further frame fit is queued. The only paths that re-fit
   are `_on_slot_resized()` (slot `resized` signal, `:170`) and the next genuine stat change (which
   rebuilds and re-defers the fit). Hence: wrong now, correct "an action or two later," when the next
   damage/heal/stance/stack change flips the signature and re-runs the deferred fit — **or** when a
   later relayout fires `resized`.

**Why "stable" `custom_minimum_size.y` is actually the trap.** The comment at `:140` keeps reading
`custom_minimum_size.y` precisely *because* it is "stable across layout passes." But the slot's real
square size is governed by its wrapping `AspectRatioContainer` (= current slot **width**). When the
board width changes, the *true* square changes immediately via the arc, while
`custom_minimum_size.y` only catches up on the next deferred `_apply_slot_square_heights()`. During
that gap the frame is sized to the old square inside a slot that is already the new square → mismatch.

### F2 — Two competing square-enforcement mechanisms — MEDIUM (feeds F1)

Slot squareness is enforced **twice**, and the two can disagree mid-layout:

- the per-slot `AspectRatioContainer` from `_wrap_slot_in_arc()` (authoritative, reactive, width-driven), and
- the manual `_apply_slot_square_heights()` pinning `custom_minimum_size.y` (lagging, deferred).

For the creature slots the arc alone is sufficient to make them square. The manual height pass exists
mainly because the **frame sizer reads `custom_minimum_size.y`** (F1) and because the
identity/deck/graveyard squares are **not** arc-wrapped and still need an explicit height (`:892-894`).
Keeping both means the lagging one is the value the frame trusts — the worst of both.

### F3 — Deferred frame fit fights the stance tween — LOW (cosmetic)

When `update_display()` detects a stance change it starts `_animate_stance_switch()` (a 0.15 s tween
of the frame's `custom_minimum_size`/`size`, `:839-855`), but still queues
`call_deferred("_deferred_update_card_frame")` at `:466`. The deferred call runs
`_update_card_frame_for_stance(_current_stance)` next frame and **snaps** the frame straight to the
final size, largely defeating the flip animation. (`_on_slot_resized()` is guarded against the tween
at `:172-174`, but `_deferred_update_card_frame()` is not.) Not a correctness bug, but it makes the
orientation flip jump.

### F4 — `_card_frame.size = …` is a no-op fighting the container — LOW

`_update_card_frame_for_stance()` sets both `custom_minimum_size` **and** `.size` (`:157-158`). The
frame is a child of a `CenterContainer`, which re-derives the child rect from its combined minimum
size on the next sort, so the explicit `.size` write is discarded. Harmless, but it muddies the
"who owns this rect" question and hides that only `custom_minimum_size` matters.

### F5 — Pip overlay may be clipped by the slot — LOW (verify in-engine)

`_build_pip_overlay()` anchors the pip row to straddle the slot's bottom border
(`offset_top = -8`, `offset_bottom = 8`, `z_index = 1`, `card_slot.gd:374-389`) — *by design* per the
comment "pips straddle the border." But the pip overlay is a child of the slot, and the slot sets
`clip_contents = true` (`:106`). `clip_contents` clips the whole child subtree to the slot rect
regardless of `z_index`, so the 8 px that is meant to hang below the border is likely being clipped.
Worth confirming in-engine; if so, the pip row should be parented to a non-clipping ancestor (or the
slot's clip scoped to just the frame).

### F6 — Stat-refresh signature is sound, with one caveat — INFO

`_compute_display_sig()` (`:472-487`) keys on `creature_state, stance, current_hp,
get_effective_attack(), current_shield, get_effective_speed(), is_stunned, lost_turn_count,
is_frozen, is_untargetable(), equipped_weapon, element_stacks`. This correctly captures:

- **Aura** (VALOR/INSPIRATION/RALLY/COMPANION/FORMATION) — surfaced through the *effective* getters
  and through `current_shield`, which `refresh_full_board()` reconciles against the effective shield
  delta every refresh (`game_board_controller.gd:389-406`). ✅
- **Passive debuffs** read live (frost → −SPD, shred → −DMG) — reflected via
  `get_effective_attack()` / `get_effective_speed()`. ✅
- **Damage / shield / armor / element stacks / stun / freeze / burrow / weapon swap.** ✅

*Caveat:* the signature only tracks the stats the slot actually **renders** (HP/DMG/SHD/SPD + pips +
status overlay). A debuff that changes a stat the board doesn't display numerically (e.g. dodge% or
resist% from `hex`) will not, on its own, flip the signature — correct today because those aren't
shown on the slot, but a footgun if board art ever starts depicting them. Keep the signature in lock-
step with whatever the slot draws.

---

## Resolution

### Primary fix (F1 + F2 + F3 + F4): make the frame layout-driven

Replace the imperative frame sizing with an `AspectRatioContainer` that owns the frame's proportions,
so the frame always fills its square correctly and reactively — no stale input, no deferred fit, no
race.

Structure change in `card_slot.gd::_build_ui()`:

```
CenterContainer (full rect)
 └ _frame_arc : AspectRatioContainer        # ratio from stance, STRETCH_FIT
    └ _card_frame : PanelContainer          # SIZE_EXPAND_FILL h+v, no manual size
```

Set the ratio from stance (AspectRatioContainer.ratio = width / height):

```gdscript
const PORTRAIT_RATIO  := 5.0 / 7.0   # ATTACK  (tall)
const LANDSCAPE_RATIO := 7.0 / 5.0   # DEFENSE (wide)

func _apply_stance_ratio(stance: Constants.Stance) -> void:
    _frame_arc.ratio = PORTRAIT_RATIO if stance == Constants.Stance.ATTACK else LANDSCAPE_RATIO
```

With `STRETCH_FIT` the arc makes the frame as large as possible inside the (already square) slot at
that ratio — reproducing today's math exactly, but recomputed automatically by the layout engine on
every resize. This lets us **delete**:

- `_update_card_frame_for_stance()`, `_deferred_update_card_frame()`, `_on_slot_resized()`
  frame-fitting, and both `call_deferred("_deferred_update_card_frame")` sites;
- the `custom_minimum_size.y` read and its `size.x` fallback (F1, F4);
- the frame-sizing dependence on `_apply_slot_square_heights()` (F2 — the manual height pass can then
  be **scoped to just the non-arc-wrapped identity/deck/graveyard squares**, or dropped for slots
  entirely).

**Stance flip (F3):** animate the morph by tweening the arc's `ratio` instead of the frame's size:

```gdscript
func _animate_stance_switch(new_stance: Constants.Stance) -> void:
    if _tween and _tween.is_running(): _tween.kill()
    _current_stance = new_stance
    var target := PORTRAIT_RATIO if new_stance == Constants.Stance.ATTACK else LANDSCAPE_RATIO
    _tween = create_tween()
    _tween.tween_property(_frame_arc, "ratio", target, 0.15)
```

and remove the now-redundant deferred fit so it can't snap over the tween.

### Secondary fixes

- **F5 (pips clipped):** verify in-engine. If the bottom 8 px is clipped, parent `_pip_overlay` to a
  non-clipping node above the slot, or render pips inside the frame instead of straddling the border.
- **F6 (signature drift):** add a short comment at `_compute_display_sig()` stating the rule — *every
  stat the slot renders must appear in the signature* — so future board art changes don't silently
  break refresh.

### Why this matches the symptom

Today the frame can be sized for the wrong square and then "stick" (signature-gated early return)
until the next stat change re-runs the deferred fit — *exactly* "wrong for a beat, right an action
or two later." Once the frame's proportions are owned by an `AspectRatioContainer` filling a
layout-squared slot, the frame is recomputed by the engine on every relayout/resize with no imperative
input to go stale, so the transient mis-position cannot occur.

### Risk / verification note

There is **no Godot binary in this environment** (per `CLAUDE.md`), so these changes cannot be
compiled or run here. The fix is layout-structural and must be validated in-editor: spawn creatures,
toggle the hand panel (SPACE) and resize the window repeatedly while creatures are on board, flip
stances (right-click), and apply damage/auras — confirming frames stay centered in their squares
throughout, the flip animates smoothly, and pips render as intended.

**Implemented on this branch:**

- `icons_tcg/ui/card_slot.gd` — the card frame now lives inside a per-slot `AspectRatioContainer`
  (`_frame_arc`, `STRETCH_FIT`, centered) whose `ratio` is `PORTRAIT_RATIO` (ATTACK) /
  `LANDSCAPE_RATIO` (DEFENSE). Removed the imperative `_update_card_frame_for_stance()`,
  `_deferred_update_card_frame()`, `_on_slot_resized()`, both `call_deferred` frame-fit sites, the
  `resized` hook, and the `_card_frame.size = …` write (F1, F4). The stance flip now tweens
  `_frame_arc.ratio` instead of snapping the frame, so the deferred fit can no longer fight it (F3).
- `icons_tcg/ui/game_board_controller.gd::_apply_slot_square_heights()` — no longer pins
  `custom_minimum_size.y` on the arc-wrapped creature slots (they are squared by their wrapper); it
  now only sizes the un-wrapped identity/deck/graveyard squares (F2).

F5 (pip clipping) and F6 (signature-drift comment) are left as advisory follow-ups, untouched.

---

## Follow-up — F7: content-driven minimum size (the residual shift) — HIGH, RESOLVED

The F1/F2 fix removed the *stale-input* race, but the symptom kept recurring in a narrower form:
cards drifting **right** and overlapping their neighbours mid-combat (typically while the opponent was
attacking), snapping back only at the start of the player's turn. That residue had a second, independent
cause the original audit did not cover: **the card's own content was still sizing the square.**

`CardSlot` is a `PanelContainer` and `_frame_arc` was its direct child, so Godot's container rules ran
in both directions:

- **Upward:** `PanelContainer.get_minimum_size()` = max over sortable children → `_frame_arc` (a
  Container) → `_card_frame` → `_portrait_layout`. The stats row (four labels at font 26) and the stance
  cells (24 px attack-type icon + modifier pills at font 24) gave an occupied slot a minimum width of
  roughly 145–150 px. That minimum travelled up into the wrapper arc and the row `HBoxContainer`. When
  the summed row minimum exceeded the board's width, `BoxContainer::_resort` clamps its stretch space to
  zero, hands every cell its minimum, and the row **overflows to the right**.
- **Downward:** `AspectRatioContainer::_resort` ends with `child_size = child_size.max(child_minsize)`.
  On a square narrower than the content minimum, both arcs handed their child a rect **wider than the
  arc**, centered — so the slot itself hung out past its square over the neighbouring columns.

Both are load-bearing on *live* values: the stat labels' minimum width changes with the digits drawn
(HP `9` → `12`, a shield `●` → `5`), and `_style_cell` rebuilds the pill row with `queue_free()`, which
leaves the outgoing pills in the tree — and in the minimum-size sum — for the rest of the frame. Hence
"sometimes", "while being attacked", and a reset only on the next board `resized` (the hand panel
auto-closing in `_on_combat_action_needed` at the start of the player's turn).

**Fix (implemented):** two plain `Control` hosts, which report no minimum size for their children and do
not resize them — `_content_host` between the slot and `_frame_arc`, and `_frame_host` between
`_frame_arc` and `_card_frame`. The first stops the card's minimum size ever reaching the slot, its
wrapper, or the row; the second leaves the arc's clamp nothing to clamp to, so the frame is exactly the
ratio-fit centered rect. A square can no longer be widened, offset, or overflowed by its contents.

Content that would not fit is now scaled instead of allowed to overflow: `CardSlot` derives
`_content_scale` from `_card_frame`'s live width against `REF_FRAME_WIDTH` (150 px, clamped to
`[MIN_CONTENT_SCALE, 1.0]` — down only, never up) and every authored font/outline/icon/margin size goes
through `_scaled()`. `_card_frame.clip_contents` is the backstop. See
`docs/ICONS_AND_MINIONS.md` → "Card-centering invariant".

Side effect worth noting: with occupied slots no longer carrying a large minimum width, the row's cells
now divide the width evenly, so columns stay uniform whether or not a creature is standing in them.

---

## Follow-up — F8: the frame's OWN min-size clamp (ATTACK stance only) — HIGH, RESOLVED

F7's two hosts fixed DEFENSE stance and left ATTACK stance visibly broken: the card art rendered at the
wrong zoom and the card read as unreadable. Same root cause family, one level lower down.

F7 severed the minimum-size chain **above** `_card_frame` (`_content_host` for the slot/row/board,
`_frame_host` for the arc's `child_size.max(child_minsize)` clamp). But `Control::_size_changed()`
applies the *same* clamp to a control's own anchored rect:

```cpp
Size2 minimum_size = get_combined_minimum_size();
if (minimum_size.width > new_size_cache.width) { ... new_size_cache.width = minimum_size.width; }
```

`_card_frame` is a `PanelContainer`, so its combined minimum size **is** `_portrait_layout`'s — the same
~145 px the audit measured. Anchored `PRESET_FULL_RECT` to `_frame_host`, it therefore clamped itself
back up to that minimum and, with the default `GROW_DIRECTION_END`, grew rightward out of its square.

Why only ATTACK stance: `_frame_arc` fits the frame into a square, so a landscape (DEFENSE, ratio 7/5)
frame gets the **full** square width and stayed wider than its content, while a portrait (ATTACK,
ratio 5/7) frame gets only ~0.71× the square's width and did not. DEFENSE looked fixed; ATTACK was not.

Second-order failure — the content scale could not rescue it, because it was measuring the symptom.
`_content_scale` was derived from `_card_frame.size.x`, i.e. the *clamped* width. A frame widened to its
content's 145 px minimum reported ~0.97 of `REF_FRAME_WIDTH`, so the content stayed full size, so the
minimum stayed 145 px. A stable fixed point at the wrong value — "the art doesn't resize properly".

**Fix (implemented):**

- A third plain `Control`, `_card_body`, between `_card_frame` and the portrait layout + overlays.
  The frame's combined minimum size drops to zero, so it is exactly `_frame_host`'s ratio-fit rect in
  both stances. `_portrait_layout` gains `PRESET_FULL_RECT` anchors (its parent no longer fits it);
  overlays already carried them.
- `_content_scale` is now driven by `_frame_host.resized` and measures `_frame_host.size.x` — the arc's
  ratio-fit rect by construction, and the only node in the chain that cannot be clamped by content.
  `_on_card_frame_resized()` was renamed `_sync_content_scale()` to stop inviting the old mistake.
- The remaining unscaled contributors to the content's minimum width now go through `_scaled()` too:
  the stance row's separation, and `_style_cell`'s cell content margins and inner separation.

Rule of thumb this leaves behind: **an anchored Container is never bounded by its parent.** Anywhere a
rect must not be grown by its contents, the thing holding the contents has to be a plain `Control`.
