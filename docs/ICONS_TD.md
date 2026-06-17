# IconsTD — Tower Defense Layer

IconsTD is the third mini-game layer. It reuses the **Icons & Minions** card data and
combat pipeline wholesale: you field your unlocked **Icons** as **towers** and defend a
path against waves of S25 creatures. Scoped to **Season 25** for now (S26/S27 ignored).

## Where it lives

- `addons/icons_td/` — the plugin (`plugin.cfg`, `plugin.gd` EditorPlugin, `icons_td_entry.gd`
  the `IMiniGame` implementation). Registered at runtime via
  `core/plugin_loader.gd::_FIRST_PARTY_PLUGINS` (id `&"icons_td"`), so it appears in the
  CyberGIRL MiniGames panel exactly like Icons & Minions.
- `icons_td/scripts/`, `icons_td/scenes/` — all menus, the engine, and the gameplay, grouped by
  concern (mirroring Empire Icon's taxonomy):
  - `sim/` — the pure simulation: `td_engine.gd` (orchestrator), `td_tower.gd`, `td_enemy.gd`,
    `td_wave_director.gd` (wave queue + spawn cadence), `td_enemy_pool.gd` (S25 creature resolution).
  - `render/` — `td_field.gd` (the play surface: drives the sim, draws the board, dispatches input,
    and hosts the shared combat-feedback overlays) and `td_creep_portrait.gd` (the `ArtFocus.crop_rect`
    art-framing draws: `draw_into` clips a creep's portrait to a circle, `draw_square_into` fills a
    tower's square — both the same focal crop as the profile picture).
  - `input/` — `td_preview_controller.gd` (the hover/click info-popup lifecycle).
  - `ui/` — the menu controllers, the battle HUD (`td_battle_controller.gd`) and its widgets
    (`td_tower_palette.gd`, `td_result_overlay.gd`), the info popup (`td_preview_popup.gd`), and the
    Map Editor (`td_map_editor.gd`, `td_map_grid.gd`, `td_map_tools_panel.gd`).
  - `data/` — `td_level_library.gd` (the campaign levels). `util/` — `td_palette.gd` (shared in-world
    colors), `td_format.gd` (stars + enum labels), `td_path_tracer.gd` (cell-set → ordered lane).
  - Tuning lives in `autoloads/constants/tower_defense_constants.gd` (the Constants facade, `Constants.TD_*`).
- `icons_td/scripts/icons_td_save_manager.gd` — the `IconsTDSaveManager` autoload (tower deck
  + level-clear progress). Serialized through the plugin save pipeline
  (`IconsTDEntry.extract_save/load_save` → `SaveOrchestrator`), so SaveManager needs no edits.

You can delete `icons_td/` and `addons/icons_td/` and the rest of the project still works
(the only soft, null-guarded link out is the shared Dev Console scene).

## Menu shell (mirrors Icons & Minions)

- `td_main.tscn` / `TDMainController` — title screen: **Campaign / Quick Play / Mods / Exit**.
  Hosts the shared `ProfileBar` (top bar: doubloon counter, **SHOP** + **DECK** buttons → deck
  builder/roster, `>_` Dev Console button gated by the global `DevTools` toggle). The DECK button
  (exotic-rarity purple) sits on every top bar across all three mini-games now.
- `td_mods.tscn` / `TDModsController` — faithful copy of the Icons Mods screen. The single
  **DEV TOOLS** toggle flips `DevTools` (dev console + log + editor buttons), same as Icons.
- `td_campaign.tscn` / `TDCampaignController` — the **bounty-board** format: tier-coloured
  level posters gated by progress (clear a level to unlock the next).
- `td_level_select.tscn` / `TDLevelSelectController` — Quick Play: every level freely playable.
- `td_deck_builder.tscn` / `TDDeckBuilderController` — the "shop": build a roster of up to
  **8 Icons** from your unlocked S25 Icons (`CardCollectionMgr.get_available_cards([S25])`
  filtered to `CardClass.ICON`). Falls back to all S25 Icons on a fresh profile. One of each Icon
  may be on the field per match, so the 8-Icon roster caps the board at 8 towers.

## Card → tower translation (`td_tower.gd`)

Every tower derives its behaviour from the card's existing `CardDefinition` / `CardAbility`:

| Tower property | Source | Notes |
|---|---|---|
| Range | `attack_ability.attack_type` | MELEE = short, RANGED = long, **SPELL = longest** |
| Damage | `card.attack` (+ `attack_ability.damage_modifier` in ATTACK stance) | DEFENSE fires for base attack only; floored at 1 |
| Element | `attack_ability.element` | drives DoT/procs via the shared pipeline |
| Proc / stacks | `elemental_chance` / `stack_count` | reused by `EffectElements.apply_element_on_hit` |
| Splash | `card.splash_radius`; SPELL gains inherent AoE | secondary targets take 50% |
| Fire cadence | base × type multiplier ÷ effective speed | speed = `card.speed` + active stance ability's `speed_modifier`; melee fastest, spell slowest |
| **DEFENSE-stance shield / speed** | `defense_ability.shield_modifier` / `speed_modifier` | both stances fire; DEFENSE swaps the attack ability's damage bonus for the ward's shield (informational — towers aren't attacked) + speed, plus doubled control |
| Place cost (Essence) | `Constants.TD_TOWER_COST` | **flat 10 for every Icon**, regardless of rarity |

### Damage triangle (per attack type, scaled by stance)

Every connecting tower hit also rolls the **damage triangle** special for its attack type, scaled by
the active stance (**both stances fire now** — see Stance below):

| Attack type | Range | ATTACK stance | DEFENSE stance |
|---|---|---|---|
| MELEE | shortest | 50% **stun** | 100% **stun** |
| RANGED | medium | 25% **crit** (+50% dmg) | 50% **crit** (+50% dmg) |
| SPELL | longest | — (no special) | — (no special) |

A **stun** halts the creep until the next element tick (Mech is immune); a **crit** multiplies the
shot's damage by `Constants.TD_CRIT_DAMAGE_MULT` (1.5) and is rolled once for the whole shot so the
splash inherits it. The chances live in Constants as `TD_MELEE_STUN_CHANCE_ATTACK` / `_DEFENSE` and
`TD_RANGED_CRIT_CHANCE_ATTACK` / `_DEFENSE`. The field floats a `STUN` / `CRIT` callout on the creep
when one lands.

Example: **Arch Mage Mara** — Stormbolt is a SPELL ability with STORM element + stacks → a
long-range storm tower with splash and no stun/crit; toggling her to DEFENSE swaps Stormbolt's damage
bonus for Greater Ward's shield + speed (and would double a melee/ranged tower's control).

### Stance (ATTACK ⇄ DEFENSE)

Towers carry the same `Constants.Stance` as card-game creatures and **fire in both stances** — the
stance reshapes the profile, not whether the tower shoots. **ATTACK** (the default — a freshly placed
tower fires immediately) keeps the attack ability's damage bonus for more raw damage and the weaker
control roll; **DEFENSE** fires for base attack only but with the doubled control (100% stun / 50%
crit) and the defense ability's shield/speed. Right-click a tower to toggle. A DEFENSE-stance tower is
drawn with a cyan border and a corner marker.

### Beams + damage numbers (shared Icons & Minions overlays)

IconsTD no longer renders its own projectiles. Every resolved hit reuses the **Icons & Minions
combat-feedback overlays wholesale**, so a tower zap reads exactly like a card-game attack:

- **`AttackArrowsOverlay`** (`icons_tcg/ui/attack_arrows_overlay.gd`) draws the tracer, with
  **thickness scaling by the hit's damage** (the same tiered `_draw_arrow` mapping the card game
  uses). `add_flash_arrow` gained an optional `duration_scale` (default `1.0`, unchanged for the card
  game); `TDField` passes `TRACER_DURATION_SCALE` (0.4) so rapid tower fire reads as snappy zaps
  instead of piling up 2-second beams.
- **`FloatingCombatText`** (`icons_tcg/ui/floating_combat_text.gd`) floats a number **on the creep**
  spelling out the outcome — element-coloured HP damage (via `CombatTextPalette`), a blue `(N)`
  shield-absorbed, a `RESIST N` line, a grey `DODGE`, a green `+N` heal (ROTBORN), or a `0` for a
  fully-negated hit — so a tracer that lands no damage is **never ambiguous**.

`TDField` owns both as full-rect, mouse-transparent child overlays and drives them from the engine's
`hit_landed(info)` signal. `TDEngine._fire` emits one `hit_landed` per hit (primary tower→creep, and
each splash from the impact point outward) carrying the field-local from/to plus the full breakdown
that `TDEnemy.apply_hit` now returns (`dodged / immune / heal / damage / shield_absorbed / hp_lost /
resisted / killed`). **`apply_hit` rolls DODGE** (the creep is a real `TCGCardInstance`, so it dodges
like any card-game creature) and runs the same resistance → shields → procs pipeline as before.

## Engine (`td_engine.gd`, `td_enemy.gd`, `td_field.gd`)

- `TDEngine` (RefCounted) — grid layout, wave spawning, creep movement, tower targeting
  ("first"/most-advanced in range), the per-stance stun/crit rolls, the Essence economy, win/lose. Enemy
  CardDefinitions are resolved from `CardDatabase.query([S25], [rarity])` at runtime, so
  wave tables never hard-code card ids. **Economy:** a match starts with `start_essence` (10), every
  Icon costs a flat `Constants.TD_TOWER_COST` (10), and `try_place_tower` enforces **one of each Icon
  on the field at a time** (`has_tower_with_card`) — so the opener is exactly one tower, and the board
  caps at the 8 Icons in the roster. Selling (`placed_card_ids` drops it) frees an Icon to redeploy.
- `TDEnemy` (RefCounted) — wraps a `TCGCardInstance` (`create_from_definition`). Tower hits go
  through `resolve_incoming_damage` → `take_damage`; element procs/DoT reuse `EffectElements`
  on a 1s real-time tick. **STORM shock / FROST freeze** halt the creep on the path.
- `TDField` (Control) — draws grid/path/towers/creeps in `_draw`, drives the sim in `_process`, and
  handles placement input. Left-click places the armed Icon (or selects a tower to show its range);
  right-click disarms the armed Icon, or toggles the hovered tower's stance (ATTACK ⇄ DEFENSE).
  **Shift+right-click** sells the tower (the old plain-right-click sell). **Both creeps and towers
  render as their card's portrait**, framed by the card's authored **focus zoom** the same way the
  profile picture is (via `ArtFocus.crop_rect` in `TDCreepPortrait`): a creep is the focal crop clipped
  to a **circle**, a tower is the focal crop filling its **square**. Both wear a border of the same
  thickness (`PORTRAIT_BORDER_WIDTH`, 2px) so they read as one family — a creep's is faction-coloured
  (`GUILD_FILL_COLORS`), a tower's is its element colour (cyan + a corner marker and a slightly thicker
  border in DEFENSE stance). The creep's HP bar wears a rarity-coloured border (`RARITY_COLORS`); a creep with shield (defense)
  also shows a **blue shield bar directly above** the HP bar (shields deplete first), so its remaining
  shield **and** health both read at a glance (`TDEnemy.has_shield()` / `shield_fraction()`). The
  in-world reds/greens (base & spawn markers, HP bar, placement preview) use the vibrant menu palette
  (`COLOR_VIBRANT_GREEN` #2ECC71 / `COLOR_VIBRANT_RED` #E74C3C), not the old muted tones.
- `TDPreviewPopup` (`td_preview_popup.gd`, a `PanelContainer`) — the floating info card TDField
  parks next to a tower or creep. **Hovering** a tower/creep (when no Icon is armed) shows a
  transient popup; **left-clicking** one pins it until you click elsewhere. A **tower** is shown as a
  **side-by-side stance comparison** — a **red-bordered ATTACK** column (left) and a **blue-bordered
  DEFENSE** column (right), each spelling out that stance's **damage / shield / fire-rate** and the
  damage-triangle special (**stun** for melee, **crit** for ranged) — over a shared header (name /
  rarity / type, element · attack type · range · splash) and footer (cost, kills). The **live stance's
  column is highlighted** (a ● heading, full-bright accent) and tracks right-click toggles live
  (`update_tower_dynamic`). **Creeps** read name / rarity / type, **live HP**, attack/defense/speed,
  element, leak damage, and live status (Frozen / Shocked / element stacks). All fields
  come straight off the shared card model (TDTower derivation / TDEnemy's TCGCardInstance), and
  the popup never captures input (mouse_filter IGNORE) so it doesn't block placement.
- `td_battle.tscn` / `TDBattleController` — the match HUD + the end-of-match overlay; reports
  `match_finished(level_id, won, stars)`. The play field sits **left of a right-side column** (an HBox
  splits them, so the column **pushes the map aside instead of overlapping it**, and stays responsive
  to the screen size — `RIGHT_COL_FRAC` of the width, clamped). The column, top to bottom: **wave
  progress → Essence + Health → the game-speed button → the tower palette → a double-height Start
  Wave**. Each tower-palette button is the Icon's **square focal-crop portrait** (the profile-picture
  framing) with a blue Essence-cost number, a **faction-coloured border** (thicker + brighter when
  armed), and the Icon's **name labelled beneath it**. The double-height **Start Wave** stacks "START
  WAVE" over a translucent-grey "SPACEBAR" hint, because **SPACE is a hotkey for it** (handled in
  `TDBattleController._input`, suppressed while the combat-log chat is focused or an overlay is up).
  **TAB** always toggles the combat log and **never cycles UI focus** — `_input` swallows TAB
  unconditionally (so focus traversal never sees it) and toggles `_combat_log.toggle_expanded()`
  unless the chat box is focused.
  Game speed cycles **1x → 2x → 3x**; the **pause menu (Esc) freezes the
  sim to 0x** (`_apply_time_scale` sets `TDField.time_scale = 0` while the pause overlay / quit-confirm
  / end overlay is up, and restores the chosen speed on resume). The only thing kept across the very
  top is the shared `CombatLogController` thin top bar (`shared/ui/combat_log_controller.gd`) in
  **ELAPSED** time mode — `[mm:ss]`-stamped event lines (engine status, waves, result), chat + the
  IconsTD-filtered DevCheats console, and an **Exit (X)** that confirms before forfeiting. The old
  bottom bar and lower status strip (Essence/HP/wave + the duplicated "Wave cleared" line) were folded
  into the column / the combat log.

## Levels (`td_level_library.gd`)

**`TDMapDef` is the single runtime representation** (`icons_td/types/td_map_def.gd`): `get_levels()` /
`get_level()` hand the engine, menus, and editor a typed `TDMapDef`, so a modder authors one typed
`.tres` and there is no parallel level Dictionary to keep in sync. `get_levels()` loads an authored
`TDMapDef` override from `icons_td/data/maps/<id>.tres` when present, else converts a code-default
builder Dictionary once via `_level_to_def`, and caches the result; `reload()` refreshes it after a
save. The built-in defaults are still authored as plain Dictionaries (serpentine paths, wave tables by
rarity tier) for easy hand-verification. Five levels ship, one per campaign tier (Common → Exotic).

Two optional per-cell styling channels were added to the level Dictionary (and `TDMapDef`):
`cell_colors` and `cell_textures`, each keyed `"x,y"`, plus map-wide `path_color` / `tower_color`
defaults. `TDEngine` exposes them (`cell_colors()`/`cell_textures()`/`map_path_color()`/
`map_tower_color()`/`get_path_cells()`) and `TDField._draw_grid`/`_draw_path` honor them (per-cell
override → map default → built-in color), drawing a cached texture over the fill when one is set.

## Map Editor (dev tool)

`TDMapEditor` (`icons_td/scripts/ui/td_map_editor.gd`) is an IconsTD-scoped dev tool for editing maps
and saving them to core. The TD main menu's **MAP EDITOR** button (`TDMainController._add_map_editor_button`
→ `_open_map_editor`) no longer floats it as a CanvasLayer popup — it loads a **full-screen sub-screen**
(`shared/ui/editor_tab_host.gd`, `EditorTabHost`) the same way Campaign / Quick Play replace the menu,
restored on Esc via `TDMainController.handle_back()`.

The host is **tabbed**: a **Map Editor** tab (this `TDMapEditor`) and a **Card Editor** tab (the shared
Icons & Minions `card_editor.tscn`), so towers (which are Icons) are edited right beside the map. The Map
Editor runs in **embedded mode** (`embedded = true`): it drops its own dimmed backdrop / inset frame /
Close button (the host owns the chrome) and fills the tab. Its **Save to Core** button is green
(`MenuStyle.style_save_to_core_button`).

- A **Map dropdown** picks the level; an interactive `TDMapGrid` (`icons_td/scripts/ui/td_map_grid.gd`)
  is the canvas. Paint tools: **Path / Tower square** (left-click = path lane, right-click = tower
  square), **Cell color**, **Cell texture** (picked via a res:// file dialog), and **Clear cell style**.
  Map defaults (path/tower color), name, grid size (cols/rows, which prune out-of-bounds edits), base HP
  and start essence are editable too.
- The painted path cells are a *set*; on save `_order_path` traces them into the ordered entry→exit lane
  the engine needs (greedy walk from the top-left endpoint), warning when the cells don't form a single
  connected lane. An unchanged path keeps its original order (no creep-direction flips).
- **Save to Core** `ResourceSaver.save()`s the `TDMapDef` to `icons_td/data/maps/<id>.tres` then
  `TDLevelLibrary.reload()`s so the change is live.

> **Towers are Icons** — there's no unit editing in the Map Editor; edit tower cards in the shared Card
> Editor / deck builder reachable from the TD menu, exactly as before.

## Not yet done / follow-ups

- The grid/coordinate math still lives on `TDEngine` (it's woven into the engine's owned layout state
  and `TDField`'s spatial reads); a `TDGrid` extraction is a candidate once that coupling is worth
  unpicking. A typed `TDWaveDef` could replace the wave `Dictionary` entries inside `TDMapDef`.
- `TDResultOverlay` is a candidate to promote to a shared end-of-match overlay across the mini-games.
- Doubloon rewards on clear, achievements, richer enemy variety/abilities (auras, healers),
  tower upgrades, and a proper art pass.
