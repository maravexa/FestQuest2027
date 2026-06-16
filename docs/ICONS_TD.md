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
  - `render/` — `td_field.gd` (the play surface: drives the sim, draws the board, dispatches input)
    and `td_creep_portrait.gd` (card-art-clipped-to-a-circle draw via `ArtFocus.crop_rect`).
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
  **10 Icons** from your unlocked S25 Icons (`CardCollectionMgr.get_available_cards([S25])`
  filtered to `CardClass.ICON`). Falls back to all S25 Icons on a fresh profile.

## Card → tower translation (`td_tower.gd`)

Every tower derives its behaviour from the card's existing `CardDefinition` / `CardAbility`:

| Tower property | Source | Notes |
|---|---|---|
| Range | `attack_ability.attack_type` | MELEE = short, RANGED = long, **SPELL = longest** |
| Damage | `card.attack + attack_ability.damage_modifier` | floored at 1 |
| Element | `attack_ability.element` | drives DoT/procs via the shared pipeline |
| Proc / stacks | `elemental_chance` / `stack_count` | reused by `EffectElements.apply_element_on_hit` |
| Splash | `card.splash_radius`; SPELL gains inherent AoE | secondary targets take 50% |
| Fire cadence | base × type multiplier ÷ `card.speed` | melee fastest, spell slowest |
| **Ward → slow bubble** | `defense_ability.resist_percent` / `shield_modifier` | towers aren't attacked, so the ward becomes a slowing aura — **active only in DEFENSE stance** |
| Place cost (Essence) | `card.rarity` | Common 2 → Exotic 5 |

Example: **Arch Mage Mara** — Stormbolt is a SPELL ability with STORM element + stacks → a
long-range storm tower with splash; her Greater Ward (RESIST 50%) → a 50% slow bubble.

### Stance (ATTACK ⇄ DEFENSE)

Towers carry the same `Constants.Stance` as card-game creatures: only the active stance's
ability is live. **ATTACK** (the default — a freshly placed tower fires immediately) shoots
creeps using the attack ability; **DEFENSE** holds fire and instead projects the ward's slow
bubble. Right-click a tower to toggle. A DEFENSE-stance tower is drawn with a cyan border and
a corner marker, and shows its slow bubble. (A tower whose card has no ward does nothing in
DEFENSE — toggle it back.)

### Beams

A tower's attack beam is drawn with **thickness equal to the damage of that hit** (floored at
1px), so heavier-hitting towers fire visibly fatter beams. The width is carried on the
projectile dict from `TDEngine._fire` and rendered in `TDField._draw_projectiles`.

## Engine (`td_engine.gd`, `td_enemy.gd`, `td_field.gd`)

- `TDEngine` (RefCounted) — grid layout, wave spawning, creep movement, tower targeting
  ("first"/most-advanced in range), ward bubbles, the Essence economy, win/lose. Enemy
  CardDefinitions are resolved from `CardDatabase.query([S25], [rarity])` at runtime, so
  wave tables never hard-code card ids.
- `TDEnemy` (RefCounted) — wraps a `TCGCardInstance` (`create_from_definition`). Tower hits go
  through `resolve_incoming_damage` → `take_damage`; element procs/DoT reuse `EffectElements`
  on a 1s real-time tick. **STORM shock / FROST freeze** halt the creep on the path.
- `TDField` (Control) — draws grid/path/towers/creeps/projectiles in `_draw`, drives the sim in
  `_process`, and handles placement input. Left-click places the armed Icon (or selects a tower
  to show its range); right-click disarms the armed Icon, or toggles the hovered tower's stance
  (ATTACK ⇄ DEFENSE). **Shift+right-click** sells the tower (the old plain-right-click sell).
  **Creeps render as their minion's portrait**: the card art clipped to a circle, framed by the
  card's authored **focus zoom** the same way the profile picture is (the focus-crop math mirrors
  `ArtFocus.make_atlas`, drawn via `draw_colored_polygon` with source-texture UVs). The circle wears
  a **thick faction-coloured border** (`GUILD_FILL_COLORS`); its HP bar wears a **thick rarity-coloured
  border** (`RARITY_COLORS`). The in-world reds/greens (base & spawn markers, HP bar, placement
  preview) use the vibrant menu palette (`COLOR_VIBRANT_GREEN` #2ECC71 / `COLOR_VIBRANT_RED` #E74C3C),
  not the old muted tones.
- `TDPreviewPopup` (`td_preview_popup.gd`, a `PanelContainer`) — the floating info card TDField
  parks next to a tower or creep. **Hovering** a tower/creep (when no Icon is armed) shows a
  transient popup; **left-clicking** one pins it until you click elsewhere. Towers read name /
  rarity / type, damage, element, attack type, range (cells), fire rate, splash, ward-slow,
  cost, stance, kills, keywords; creeps read name / rarity / type, **live HP**, attack/defense/
  speed, element, leak damage, and live status (Frozen / Shocked / element stacks). All fields
  come straight off the shared card model (TDTower derivation / TDEnemy's TCGCardInstance), and
  the popup never captures input (mouse_filter IGNORE) so it doesn't block placement.
- `td_battle.tscn` / `TDBattleController` — the match HUD + the end-of-match overlay; reports
  `match_finished(level_id, won, stars)`. The play field sits **left of a right-side column** (an HBox
  splits them, so the column **pushes the map aside instead of overlapping it**, and stays responsive
  to the screen size — `RIGHT_COL_FRAC` of the width, clamped). The column, top to bottom: **wave
  progress → Essence + Health → the tower palette** (card-art buttons, each just the Icon's art with a
  blue Essence-cost number; the armed one gets a thick cyan frame) **→ the game-speed button → a
  double-height Start Wave**. Game speed cycles **1x → 2x → 3x**; the **pause menu (Esc) freezes the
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
