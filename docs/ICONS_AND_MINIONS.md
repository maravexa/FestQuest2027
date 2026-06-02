# Icons & Minions TCG — Architecture Reference

## Turn Structure

4-phase turns: DRAW → PLAY → COMBAT → END

- DRAW: Draw up to 3 cards (respecting 7 hand max). Reset shields. Advance creature states (SLEEPING→AWAKENING→ACTIVE). Trigger REGENERATE/FORAGE. Increment turns_on_board.
- PLAY: Spawn creatures, equip gear, play specials. Hand auto-opens. Max 1 special per turn.
- COMBAT: Select attackers, pick targets. Multi-attack creatures (speed > 1) attack multiple times. ACROBAT creatures auto-flip to defense after combat.
- END: Element stacks proc (fire damage, poison true damage, frost → lost turns, storm → stun check, sanguine → max HP drain) and decay by 1 — but only for the side whose turn is about to begin, so pips resolve once per ROUND (every other game-turn), at the start of the owner's turn. Temp buffs decrement for both sides every game-turn.

## Turns vs Rounds (special card durations)

A round = two game-turns (one per player). Temp stat/dodge buffs tick once per game-turn (both sides, in END phase), so card-facing durations are DOUBLED inside `apply_buff`/`apply_dodge_buff`: a special that reads "for 1 turn" stores 2 game-turns and persists through the caster's turn and the opponent's following turn. Card text and result strings stay in card-facing turns ("1 turn"); the engine doubles the stored count. Stuns (`lost_turn_count`) are NOT doubled — they decrement once per round (only on the owner's turn END) and already mean "skip N of your turns".

## Board Layout

- Front row: 9 slots per player (minions)
- Back row: 4 creature slots + identity + deck + graveyard = 11 positions per player
- Card aspect ratio: 5:7 portrait (attack), 7:5 landscape (defense)
- Square slot bounding box. Card frame sits inside.

## Card Instance Display (Board)

Top: Stats bar (HP green, DMG red, SHD blue, SPD purple) — white outline, size 16. Stat-colored circles (●) replace default values (0 for HP/DMG/SHD, 1 for SPD).
Middle: Square card art (TextureRect, KEEP_ASPECT_COVERED, stretch_ratio=6).
Bottom: Stance modifier cells (element-colored backgrounds, stat-colored small squares with white text/black outline for modifier values) OR gear type label (WEAPON/SHIELD/ARMOR/AMULET/POTION) OR "SPECIAL" for special cards.

Rarity-colored type row on hand cards: bronze=Common, silver(#999999)=Odd, gold(#CCAC00)=Rare, purple(#7C26CC)=Exotic. All darkened 20% toward black. Spawn cost number anchored bottom-right.

## Card Preview Panel

Floating hover panel. Background: guild color darkened 80% at 88% opacity. Border: 3px vibrant guild color. Max: 40% viewport width, 55% height. mouse_filter = IGNORE.

Layout: Stats → sub-labels → Full Art → Card Name (same size/weight as ATK/DEF/CLASS) → ATK cell (left) + DEF cell (right) with element-colored darkened backgrounds → CLASS cell (full width, muted guild bg, vibrant guild border) → Flavor text (italic, dimmed, in quotes) → Type label (centered, rarity-colored).

## Attack Arrows

Animated traveling arrows. Three phases: Travel (0.25s, projectile head with glow), Hold (1.5s, full arrow + damage number), Fade (0.25s, tail dissolves). Thickness by damage (2px-6.5px). Color by element. Parry arrows offset 20px perpendicular with 0.3s delay.

Persistent arrows for end-of-combat preview (no animation, no fade).

## Combat Damage Pipeline (17 steps)

1. Declare attack
2. DODGE check (DODGE_50 or dodge_buff)
3. Calculate effective_damage = get_effective_attack()
4. UNDEAD_BANE: ×1.5 if target undead
5. BOUNTY_HUNTER: +1 if target is Icon
6. HIGH_HEAT: ×0.5 if target has HIGH_HEAT and element is FIRE
7. ROTBORN: immune if target has ROTBORN and element is POISON
8. UNDEAD physical resistance: ×0.5 if target undead and element PHYSICAL
8b. HEAL vs living = healing (CHEF_MASTERY doubles)
8c. HEAL vs undead = ×1.5 true damage (CHEF_MASTERY doubles base first)
9. take_damage() — shields absorb first, then HP
10. Element stack application
11. LIFESTEAL: heal attacker 1 HP if HP damage dealt (bypasses undead restriction)
12. TRANSMUTATION_WARD: +1 max/current HP if target survived HP damage (once/combat)
13. PARRY/REFLECT_MELEE: reflect creature's effective attack back (melee only, through shields)
14. ELEMENTAL_PARRY: 1 elemental damage + 1 stack (melee only)
14b. PICKPOCKET: defender in DEFENSE stance has 50% chance to steal one random equipped gear from the attacker into its controller's hand
15. Kill check → LOOT → graveyard → MOMENTUM chain
16. Decrement combat_turns_remaining

## Keyword Reference

See docs/AI_LOGIC.md for the full keyword list with synergy groups.

## Aura System

Recalculated every board refresh, never stored as buffs. AuraCalculator.get_aura_bonuses() scans all allies. Cached on each creature as _cached_aura_bonuses.

- VALOR: all allies +1 damage
- INSPIRATION/INSPIRE: all allies +1 shield
- RALLY: front-row minions +1 damage
- COMPANION: specific pairs +2 damage
- FORMATION: +1 shield per adjacent creature (max +2)

## Sandbox Mode

Extends CardBattleController. Identical UI to quickplay. Ctrl+Click: empty slot → card browser spawn menu, occupied slot → creature editor (stats, abilities, keywords, attack types), opponent identity → AI toggle.

## Deck Builder

Card browser (reusable component) with filter bar (Source/Type/Rarity/Guild/Sort). Object pool — card instances created once, visibility toggled on filter. Batch loading 15/frame.

The deck builder + shop (`DeckBuilderController`) lays out three columns, with the filter bar on the far left. Deck Builder tab: filter bar (20%) | inventory (40%) | current deck (40%). Shop tab: filter bar (20%) | catalogue (50%) | Buy/Sell panel (30%). The filter bar is reparented out of the inventory browser into the left-hand column and switched to a vertical stack (`set_filter_bar_vertical`); its rows are `FlowContainer`s that wrap their buttons to the column width (horizontal scrolling is disabled, vertical only) so nothing is clipped or spills off the right edge. The inventory, deck, and shop catalogue grids all size cards to fit 4 across their panel via `CardBrowserController.set_target_columns(4)`, recomputed on resize. `set_target_columns` is honoured even when called before the grid enters the tree (the deck grid sets it at construction) — the resize hook is wired in `_build_ui`.

Neither tab uses the floating hover preview (`set_owns_hover_preview(false)`). The Shop tab's Buy/Sell panel embeds a static `CardDetailCreaturePanel` for the selected card, an "Owned: N" readout, and tall Buy/Sell buttons whose cost subtitle pairs the doubloon number with a gold-on-black coin (`MenuStyle.make_coin`).

Selection cursor: each grid (`CardBrowserController`) tracks a highlighted "cursor" card — the active grid paints it with `HandCard.set_selected` (gold glowing border) and re-anchors it across filter/sort/lazy-load via `_reconcile_selection`, so the highlight (and the Shop preview that follows `card_selected`) is never blank. The grid auto-selects its first card on activation (`set_selection_active` / `select_first_card`, deferred until the pool streams in). The cursor is driven by the mouse (a click routes through `_select_visible_index`) or the arrow keys: `DeckBuilderController._input` handles them ahead of focus traversal — left/right walk a row, up/down step by `get_selection_columns()` — and is skipped while a `LineEdit`/`TextEdit`/`OptionButton` holds focus. The Shop tab's catalogue is always the active grid; the Deck Builder tab starts with the inventory active and **TAB** swaps the cursor to the deck grid and back (clicking a card in either grid also makes it active, mirroring TAB).

The ProfileBar's Shop button is a no-op inside the deck builder itself (`shop_navigation_enabled = false`) — reopening would spawn a second builder and reload the whole catalogue.

Lazy-load reveal order and the guild filter buttons both follow `Constants.GUILD_LOAD_ORDER` — a single hand-authored list grouped by season (S25 → S26 → S27, ordered within each season). Cards whose faction isn't listed (mods) stream in last. Each pooled card gets its final `custom_minimum_size` set *after* `add_child` (HandCard's `_build_ui` resets it on `_ready`), so cards render at full size as they appear rather than squished until load completes.

## Card Editor

Three columns: Live Preview (20%), Stats Form (40%), Art Selector (40%). Bottom bar: My Cards. Saves to user://mods/_custom_cards/ as a standard mod. Round-trip: save → load → edit → delete → new.

## Hotkeys

SPACEBAR: toggle hand panel. TAB: toggle combat log. ENTER: end phase. ESCAPE: cancel selection. All guarded against firing when popups are open or text inputs are focused.
