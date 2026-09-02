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
    and hosts the shared combat-feedback overlays), `td_board_layer.gd` (`TDBoardLayer`, a static-board
    render layer) and `td_creep_portrait.gd` (the `ArtFocus.crop_rect`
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
- **Mods** — the shared `UnifiedMods` screen (`TDMainController._show_mods` instantiates
  `UnifiedMods.new()` in roster mode, `game_id = &"icons_td"`), the same one Icons & Minions uses.
  Its single **DEV TOOLS** toggle flips `DevTools` (dev console + log + editor buttons), same as Icons.
- `td_campaign.tscn` / `TDCampaignController` — the **bounty-board** format: tier-coloured
  level posters gated by progress (clear a level to unlock the next).
- `td_level_select.tscn` / `TDLevelSelectController` — Quick Play: every level freely playable.
- **Deck / Shop** — the shared Icons & Minions `ProfileBar` in **roster mode**
  (`TDMainController._make_profile_bar()` → `bar.configure_roster(...)`); its SHOP and DECK buttons
  open the **same shared TCG deck builder/shop**. You build a roster of up to **8 Icons** from your
  unlocked S25 Icons (`CardCollectionMgr.get_available_cards([S25])` filtered to `CardClass.ICON`).
  Falls back to all S25 Icons on a fresh profile. One of each Icon may be on the field per match, so
  the 8-Icon roster caps the board at 8 towers.

## Card → tower translation (`td_tower.gd`)

Every tower derives its behaviour from the card's existing `CardDefinition` / `CardAbility`:

| Tower property | Source | Notes |
|---|---|---|
| Range | `attack_ability.attack_type` | MELEE = short, RANGED = long, **SPELL = longest** |
| Damage | `card.attack` (+ `attack_ability.damage_modifier` in ATTACK stance) | DEFENSE fires for base attack only; floored at 1 |
| Element / proc / stacks | active stance's firing ability (`element` / `elemental_chance` / `stack_count`) | **per-stance now** — ATTACK fires the weapon's element; DEFENSE fires the ward's element when it declares a non-PHYSICAL one (an elemental ward), else keeps the weapon's. `TDTower.element_for_stance()`; the info popup shows the element in EACH stance column |
| Splash | `card.splash_radius`; SPELL gains inherent AoE | secondary targets take 50% |
| Fire cadence | base × type multiplier ÷ effective speed | speed = `card.speed` + active stance ability's `speed_modifier`; melee fastest, spell slowest |
| **DEFENSE-stance shield / speed** | `defense_ability.shield_modifier` / `speed_modifier` | both stances fire; DEFENSE swaps the attack ability's damage bonus for the ward's shield (informational — towers aren't attacked) + speed, plus doubled control |
| Place cost (Essence) | `TDEngine.next_tower_cost()` | **escalating**: `TD_TOWER_COST_BASE` (100) for the first tower, +`TD_TOWER_COST_STEP` (50) per tower already on the field (100 → 150 → 200 → …). The price paid is banked on the tower (`paid_cost`) for the 50% sell refund |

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
crit), the defense ability's shield/speed, and **HALF range** (`Constants.TD_DEFENSE_RANGE_MULT`, 0.5 —
trades reach for control). Right-click a tower to toggle. A DEFENSE-stance tower is drawn with a cyan
border and a corner marker. **Range is stance-dependent now** — `TDTower.get_range_cells()` /
`get_range_px()` scale by `range_mult_for_stance()`, so both the engine's targeting and the selected
tower's **range ring update live the instant you flip the stance** (the ring shrinks to the half-range
in DEFENSE), and the info popup shows a per-stance **RNG** row in each stance column.

### Tower leveling (per-tower XP, 1→4)

Every placed tower **levels 1→4 on the rarity ladder** (Common→Exotic), mirroring Empire Icon's unit
levels: it **earns XP in the field** — **1 XP per 10 damage** inflicted (`TD_TOWER_XP_PER_DAMAGE`, via a
fractional accumulator) and **10 XP for each killing blow / "last hit"** (`TD_TOWER_XP_PER_KILL`, primary
*and* splash kills) — never by paying Essence. Thresholds: **100 / 250 / 500** (`TD_TOWER_XP_TO_NEXT`).
Each level above 1 multiplies the tower's per-hit damage by **+15%** (`TD_TOWER_LEVEL_DAMAGE_BONUS`,
folded into `TDTower.damage_for_stance` so it scales whichever stance is active; +45% at level 4).
`TDEngine` credits the firing tower in `_fire` (`_award_tower_damage_xp` / `add_kill_xp`) and emits
`tower_leveled(pos, level)`; `TDField` floats a tier-coloured **"LV N"** note and draws **level pips**
along the tower's bottom edge, and the tower's info popup carries the **shared `RarityXPBar`** (the
rarity-coloured level + XP bar, `shared/ui/rarity_xp_bar.gd`, also used by Empire Icon's unit popup).

### Beams + damage numbers (shared Icons & Minions overlays)

IconsTD no longer renders its own projectiles. Every resolved hit reuses the **Icons & Minions
combat-feedback overlays wholesale**, so a tower zap reads exactly like a card-game attack:

- **`AttackArrowsOverlay`** (`shared/ui/attack_arrows_overlay.gd`) draws the tracer, with
  **thickness scaling by the hit's damage** (the same tiered `_draw_arrow` mapping the card game
  uses). `add_flash_arrow` gained an optional `duration_scale` (default `1.0`, unchanged for the card
  game); `TDField` passes `TRACER_DURATION_SCALE` (0.4) so rapid tower fire reads as snappy zaps
  instead of piling up 2-second beams.
- **The tracer's LOOK is the card game's, in full**: `(element colour) × (damage type)`. `TDEngine`
  carries the firing tower's `get_attack_type()` on `hit_landed` as `attack_type`, and `TDField`
  passes it to `add_flash_arrow`, so a tower draws the **MELEE bar / RANGED dart run / SPELL wave**
  silhouette its damage type calls for — the same `get_attack_type()` the stun/crit damage triangle
  keys off, so the tracer can never disagree with what the shot rolled. An explicitly authored
  projectile shape (BALL/CONE/BEAM/BURST/NONE, via `AbilityFx`) still wins over the silhouette, and
  `-1` falls back to the overlay's classic single arrow. (**Until 0.4.4 IconsTD passed no damage type
  at all**, so every tower drew that legacy arrow whatever it fired.)
- **`FloatingCombatText`** (`shared/ui/floating_combat_text.gd`) floats a number **on the creep**
  spelling out the outcome — element-coloured HP damage (via `CombatTextPalette`), a blue `(N)`
  shield-absorbed, a `RESIST N` line, a grey `DODGE`, a green `+N` heal (ROTBORN), or a `0` for a
  fully-negated hit — so a tracer that lands no damage is **never ambiguous**.

`TDField` owns both as full-rect, mouse-transparent child overlays and drives them from the engine's
`hit_landed(info)` signal. `TDEngine._fire` emits one `hit_landed` per hit (primary tower→creep, and
each splash from the impact point outward) carrying the field-local from/to, the firing tower's
cosmetic look (`shape` / `vfx_scale` / `attack_type`), plus the full breakdown that
`TDEnemy.apply_hit` now returns (`dodged / immune / heal / damage / shield_absorbed / hp_lost /
resisted / killed`). **`apply_hit` rolls DODGE** (the creep is a real `TCGCardInstance`, so it dodges
like any card-game creature) and runs the same resistance → shields → procs pipeline as before.

### Match audio (`TDBattleAudioPresenter`)

`icons_td/scripts/ui/td_battle_audio_presenter.gd` is the **audio twin of the card game's
`BattleAudioPresenter`** and is built the same way: a `RefCounted` of pure signal handlers, owning no
state and making no gameplay decisions, connected in `TDBattleController._connect_engine()` beside
the HUD wiring. Deleting it silences the match and changes nothing else. It reuses the card game's
sound VOCABULARY rather than inventing one, so the two layers are audibly the same game:

| IconsTD signal | Sound | Card-game beat it mirrors |
|---|---|---|
| match start (`setup`) | battle music takes over the menu loop | `match_started` |
| `wave_changed` | soft bell | `turn_started` — a wave IS IconsTD's turn boundary |
| `TDField.tower_placed` | card hitting the table | `creature_spawned` |
| `TDField.tower_sold` / `tower_stance_toggled` / `placement_rejected` | back click / toggle tick / error | the global button hook's own vocabulary |
| `hit_landed` | the hit's **element**, plus a glass tink if a shield broke | `attack_resolved` |
| `creep_killed` | death sound | `creature_killed` |
| `base_leaked` | the leaking creep's **element** | `direct_damage_dealt` |
| `tower_leveled` | confirm chime | *(no counterpart — a reward, not an impact)* |
| `level_won` / `level_lost` | victory / defeat stinger | `match_ended` |

Deliberate silences match the card game's: a **DODGE** and an **IMMUNE** hit make no sound, because
`TDField` already floats the "DODGE" / "0" label and a shot that connected with nothing must not
sound like one that did. `AudioMgr`'s 50 ms repeat guard collapses a four-creep splash into one
impact. Two IconsTD-specific derivations:

- **`creep_killed` is its own engine signal**, not `hit_landed`'s `killed` flag — a creep that burns
  down on an element damage-over-time tick dies with no hit to hang the sound on.
- **A sale is `tower_sold`, not a second `tower_placed`.** Both refresh the HUD identically, but they
  are opposite actions and the deployment sound must not also play for the sale that undid it.

Battle music is started by the presenter and handed back to the menu loop by
`TDBattleController._exit_tree()` (the presenter is a `RefCounted` with no tree notifications, and
`_exit_tree` covers forfeits and the CyberGIRL popping the layer as well as a decided result).
`TDMainController._ready()` starts the menu loop, matching `TCGMainController`. See `docs/systems/audio.md`.

## Engine (`td_engine.gd`, `td_enemy.gd`, `td_field.gd`)

- `TDEngine` (RefCounted) — grid layout, wave spawning, creep movement, tower targeting
  ("first"/most-advanced in range), the per-stance stun/crit rolls, the Essence economy, win/lose. Enemy
  CardDefinitions are resolved from `CardDatabase.query([S25], [rarity])` at runtime, so
  wave tables never hard-code card ids. **Economy:** a match starts with `start_essence` (100), and the
  next Icon costs `next_tower_cost()` = `TD_TOWER_COST_BASE` (100) + `TD_TOWER_COST_STEP` (50) × towers
  already placed (**100 → 150 → 200 → …**, escalating). `try_place_tower` banks the paid price on the
  tower and enforces **one of each Icon on the field at a time** (`has_tower_with_card`) — so the opener
  is exactly one tower, and the board caps at the 8 Icons in the roster. Selling (`placed_card_ids` drops
  it) refunds 50% of `paid_cost`, frees an Icon to redeploy, AND lowers the field count so the next
  placement is cheaper again. Kills pay a **per-kill bounty that scales every 10 waves**
  (`TDEngine._kill_essence`): a **minion** pays `TD_MINION_KILL_ESSENCE_BASE` (1) and an **icon** (boss
  creep) `TD_ICON_KILL_ESSENCE_BASE` (10), each stepping up per 10-wave block (+1 / +10) — so by wave 30
  a minion pays 4 and an icon 40 (`TD_KILL_ESSENCE_BLOCK_WAVES` = 10, wave 10 is the first step). Wave
  clears pay the wave's reward on top.
- `TDEnemy` (RefCounted) — wraps a `TCGCardInstance` (`create_from_definition`) **fixed in DEFENSE
  stance**: its HP/shield are the defense-stance effective stats (the ward's `shield_modifier`, any
  DEFENSE `health_modifier`), and the wave's `hp_mult` scales **both HP and shield** so creeps get
  tankier each block. Tower hits go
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
  DEFENSE** column (right), each spelling out that stance's **damage / element / range / shield /
  fire-rate** and the damage-triangle special (**stun** for melee, **crit** for ranged) — over a shared
  header (name / rarity / type, attack type · base range · splash) and footer (cost, kills). The
  per-stance **element row** is the element that stance fires with, so both stances' elements read at a
  glance. The **live stance's column is highlighted** (a ● heading, full-bright accent) and tracks
  right-click toggles live (`update_tower_dynamic`). **Creeps** read name / rarity / type, **live HP**,
  attack, **live Shield** (current / spawn-max, when shielded) or base defense, speed, element, leak
  damage, and live status (Frozen / Shocked / element stacks). All fields
  come straight off the shared card model (TDTower derivation / TDEnemy's TCGCardInstance), and
  the popup never captures input (mouse_filter IGNORE) so it doesn't block placement.
- **End of match** — `TDBattleController._show_overlay()` builds the shared `MatchResultOverlay`
  (`shared/ui/`), which is `VictoryScreenFrame`'s full-screen five-band screen: the same layout
  Icons TCG, Empire Icon and Icon Brawl end on. `_result_opts()` is where this layer's numbers go
  into the three columns — **POST GAME REVIEW** (waves survived, enemies killed, base HP left,
  towers standing, essence unspent), **SPOILS OF WAR** (the star row at display size, this layer's
  trophy) and **REWARDS** (level cleared + stars banked). Icons TD is the one layer that keeps a
  **RETRY** button beside CONTINUE.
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
save. The built-in defaults are still authored as plain Dictionaries (serpentine paths) for easy
hand-verification. Five levels ship, one per campaign tier (Common → Exotic).

**Faction-locked creeps.** Each map carries a `creep_faction` (a `Constants.GuildFaction`; `-1` = any),
so a level fields **one guild's roster end to end**: L1 Imperial Legion → L2 Mages Guild → L3
Trashfighters → L4 Bards College → L5 Gourmet Guild. `TDEnemyPool.build(faction)` filters the S25 pool
to that guild (falling back to unfiltered if a guild has no S25 creatures), and the engine passes
`def.creep_faction` at `setup`.

**The standard 40-wave shape.** Every campaign map shares one generated wave table
(`TDLevelLibrary._standard_waves`): **40 waves**, as **9 minion waves then 1 icon wave, ×4**. Minion
**counts climb +5% every wave** (`COUNT_GROWTH_PER_WAVE`, compounding: `round(MINION_BASE × 1.05^(w-1))`),
the **spawn interval tightens 5% every wave** (`INTERVAL_SPEEDUP_PER_WAVE`, `× 0.95^(w-1)`, floored at a
small safety `WAVE_INTERVAL_MIN`), creep **durability — HP *and* defense shield — grows +50% every 5-wave
block** (`DURABILITY_GROWTH_PER_BLOCK`/`DURABILITY_BLOCK_WAVES`, compounding ×1.5 per 5 waves, applied via
the wave's `hp_mult`), the minion **rarity steps up a tier each 10-wave block** (Common→Odd→Rare→Exotic),
and each **icon wave** (10/20/30/40) appends **one icon per completed block** after its minions (wave 10 =
1 icon, 20 = 2, 30 = 3, 40 = 4). Net effect: creeps get **more numerous, faster, and much tankier** as the
match runs, balancing the escalating tower cost. A **wave is a sequence of spawn
groups** — `{hp_mult, interval, reward, groups:[{rarity, count, boss}, …]}` — so a single wave mixes
minions and icons; `TDWaveDirector` flattens the active wave into a per-creep spawn queue
(`_build_spawn_queue`) and `tick()` returns each creep's spec when due. A **legacy flat wave**
(top-level `rarity`/`count`/`boss`, no `groups`) is read as a single group, so old authored maps still
load.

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
- A **third column, the wave editor** (`TDWaveEditorPanel`, `icons_td/scripts/ui/td_wave_editor_panel.gd`)
  edits the map's **creep faction** (Any + the six guilds) and its **full wave table**: a **Wave count**
  spinbox adds/removes trailing waves, and each wave is a card with **HP mult** / **spawn gap** spins plus
  a row per **spawn group** — a **rarity dropdown** (Common…Exotic), an **Icon** (boss) checkbox, a
  **count** spinbox, and a remove (✕) button, with **+ Add creep group**. It writes straight onto the
  bound `TDMapDef` (the arrays Save-to-Core persists) and normalizes any legacy flat wave to the group
  form on bind. So a modder can author **exactly how many waves** and **which creeps + how many of each**
  spawn per wave.
- **Save to Core** `ResourceSaver.save()`s the `TDMapDef` to `icons_td/data/maps/<id>.tres` then
  `TDLevelLibrary.reload()`s so the change is live.

> **Towers are Icons** — there's no tower-card editing in the Map Editor (the waves are edited there now,
> but not the tower stats); edit tower cards in the shared Card Editor / deck builder reachable from the
> TD menu, exactly as before.

## Not yet done / follow-ups

- The grid/coordinate math still lives on `TDEngine` (it's woven into the engine's owned layout state
  and `TDField`'s spatial reads); a `TDGrid` extraction is a candidate once that coupling is worth
  unpicking. A typed `TDWaveDef` could replace the wave `Dictionary` entries inside `TDMapDef`.
- Doubloon rewards on clear, achievements, richer enemy variety/abilities (auras, healers),
  tower upgrades, and a proper art pass.
