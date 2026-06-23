# Icon Brawl & Icon Arena

Two nested mini-game layers that field Season-25 **Icons** (`CardClass.ICON` cards) as 3D
humanoid units, exactly like Empire Icon. Built scaffold-first: **Phase 1** (this doc's
"Scaffold" section) ships navigable menus + the content pipeline with **no match gameplay**;
**Phase 2** (Icon Arena match) and **Phase 3** (Icon Brawl match) bootstrap each game's match
code and can be built **in parallel** because every shared/cross-cutting edit already landed in
Phase 1.

| Game | Style | Folder | File prefix | Classes | game_id | Theme contexts |
|------|-------|--------|-------------|---------|---------|----------------|
| **Icon Arena** | Halo / Battlefront 3rd-person shooter | `icon_arena/` | `ia_` | `IconArena*` / `IA*` | `&"icon_arena"` | `arena_{menu,play,profile}` |
| **Icon Brawl** | Smash Bros / Brawlhalla platform fighter | `icon_brawl/` | `ib_` | `IconBrawl*` / `IB*` | `&"icon_brawl"` | `brawl_{menu,play,profile}` |

Both are scoped to **S25 only** (`SEASON_FILTER = [Constants.Season.S25]`), mirroring Empire Icon
and IconsTD. Menu title colours: **ICON** word in Icons & Minions purple (`#8E44AD`) + gold
(`#FFD24A`) outline; the suffix **ARENA** is green (`#2ECC71`), **BRAWL** is orange (`#E67E22`).

## The shared "Icon → playable unit" standard

`shared/combat/icon_unit_profile.gd` (`IconUnitProfile`, RefCounted) is the one place the
card→unit translation lives, composing the existing `CardStatProfile` kernel:

- `IconUnitProfile.from_card(card)` → base stats (`hp`, `shield_base` = `card.defense`, `attack`,
  `speed`, `attack_type`, `element`, `proc_chance`); keeps `definition` for `get_special()`.
- `IconUnitProfile.build_unit_visual(card, shape_override)` → `{model, animator}` via
  `UnitModelFactory.build` + `HumanoidAnimator.attach` + the EIUnit `+PI` Y-flip. `animator` is
  null for primitives — **always null-check it**.
- `IconUnitProfile.icon_cards(seasons)` → all `CardClass.ICON` cards in the seasons (the canonical
  roster filter). The fighter, the shooter pawn, and EIUnit all derive units from this; it is
  card-data only (no gear/aura/status — that boundary matches `CardStatProfile`).

## Scaffold (Phase 1 — DONE)

Each game mirrors the Empire Icon / IconsTD template:

- **Addon**: `addons/<game>/{plugin.cfg, plugin.gd, <game>_entry.gd}` — the entry extends
  `IMiniGame` and `start()` calls `GameLayerMgr.push_layer(MAIN_SCENE, ctx)`. Registered in
  `core/plugin_loader.gd` `_FIRST_PARTY_PLUGINS` and `project.godot` `[editor_plugins]`. The
  CyberGIRL MiniGames panel auto-lists them via `PluginLoader.get_all_game_ids()`.
- **Save manager**: `<game>/scripts/{ia,ib}_save_manager.gd` (autoload, **no `class_name`**) —
  flat 8-Icon roster (`get_deck`/`set_deck`/`DECK_SIZE`), `record_result`/`is_cleared`/`get_wins`,
  `serialize`/`deserialize`. Registered as `IconArenaSaveManager` / `IconBrawlSaveManager`.
- **Menu**: `<game>/scenes/<game>_main.tscn` (bare PanelContainer) + `<game>/scripts/ui/<…>_main_controller.gd`
  (`IAMainController` / `IBMainController`), built in code like `EIMainController`. Reuses the
  shared `ProfileBar` (roster mode), `UnifiedMods` (`game_id` set), dev console (via ProfileBar),
  and the `UIThemeMgr` title-word theming. PLAY → setup → a **stub "bootstrap pending" screen**;
  MAP/STAGE EDITOR → stub. These stubs are the only placeholders — replaced in Phase 2/3.
- **Theme contexts**: the six `arena_*`/`brawl_*` contexts are in `UIThemeMgr.CONTEXTS` /
  `CONTEXT_NAMES`; `arena_menu`/`brawl_menu` are in `TITLE_WORDS`. `DevCheats.Game` gained
  `ICON_ARENA`/`ICON_BRAWL` (appended), and `ProfileBar._profile_context()` maps them.

## Phase 2 — Icon Arena match bootstrap (TODO, parallel)

Touch **only** `icon_arena/` + `addons/icon_arena/`. Bootstrap, not full game modes.

- `scenes/ia_match.tscn` + `scripts/ui/ia_match_controller.gd` (`IAMatchController`): SubViewport
  world (copy `ei_match_controller` viewport pattern), HUD with **health bar + shield bar from card
  values**, crosshair, ammo, ESC pause (`arena_play`); `setup(config)`/`match_finished`/`handle_back()`.
- `scripts/render/ia_tps_camera_rig.gd` (`IATPSCameraRig`): over-the-shoulder follow + mouse-look +
  spring-arm + `set_zoom_fov` (RTSCameraRig is overhead-only, not reusable).
- `scripts/sim/ia_pawn.gd` (`IAPawn extends CharacterBody3D`): `setup(card)` via `IconUnitProfile`;
  two weapon slots (active + **holstered model on a back attachment**) + dual-wield flag; placeholder hitscan.
- `scripts/input/ia_player_input.gd`: WASD + mouse-look + jump; **LEFT-CLICK = zoom (disabled while
  dual-wielding)**; fire; R = reload; swap.
- `types/ia_weapon.gd` (`IAWeapon extends Resource`): `clip_size`, `reserve`, `fire_rate`, `damage`,
  `range`, `zoom_fov` (0 = none), `dual_wieldable`; `reload()` **discards the remaining clip** then
  refills `min(clip_size, reserve)`; `can_zoom()`. + `data/ia_weapon_library.gd` (pistol/rifle/sniper).
- **GameMode stubs**: `scripts/sim/ia_game_mode.gd` (`IAGameMode`) + `modes/ia_mode_{deathmatch,ctf,control}.gd`
  + `scripts/sim/ia_mode_registry.gd`. Deathmatch counts toward 25 kills but does not end yet.
- `scripts/sim/ia_world.gd` (`IAWorld`, **land-only** map), `types/ia_map_def.gd` +
  `data/ia_map_library.gd` (code-default map), `scripts/ui/ia_map_editor.gd` (`IAMapEditor`, mirror
  `icons_td/scripts/ui/td_map_editor.gd`, Save-to-Core → `icon_arena/data/maps/<id>.tres`). Wire the
  MAP EDITOR button (currently a stub in `IAMainController._open_map_editor`) to it via `EditorTabHost`.

## Phase 3 — Icon Brawl match bootstrap (TODO, parallel)

Touch **only** `icon_brawl/` + `addons/icon_brawl/`. 2.5D = a 3D scene on the XY plane, side camera.

- `scenes/ib_match.tscn` + `scripts/ui/ib_match_controller.gd` (`IBMatchController`): SubViewport +
  side camera; HUD with per-fighter **damage-% readout**; ESC pause (`brawl_play`).
- `scripts/render/ib_side_camera.gd` (`IBSideCamera`), `scripts/sim/ib_fighter.gd`
  (`IBFighter extends CharacterBody3D`, `setup(card)` via `IconUnitProfile`): **double jump**;
  **weak** (fast jab → `ATTACK`), **strong** (~1.0s charge → `ATTACK_2`/`KICK`, scaled by charge),
  **special** (card `special_ability` element → `CAST` via `DamagePipeline`/`EffectElements`); each
  in **3 directions up/down/side** (side = neutral default). + `scripts/input/ib_player_input.gd`.
- `scripts/sim/ib_damage_model.gd` (`IBDamageModel`): per-fighter `damage_percent`; knockback scales
  with %; **red-zone threshold = `card.hp * 10`** → instant-KO above a basic hit; KO past blast bounds.
- `scripts/render/ib_shield_ring.gd` (`IBShieldRing`): **blue circular ring** (mirror
  `EIUnit._make_select_ring`), thickness from current shield (`card.defense`), shrinks on damage,
  regenerates while idle.
- `scripts/sim/ib_stage.gd` (`IBStage`, floating platforms + blast bounds + **top respawn platform**),
  `types/ib_stage_def.gd` + `data/ib_stage_library.gd` (code-default stage), `scripts/ui/ib_stage_editor.gd`
  (`IBStageEditor`, mirror `td_map_editor.gd`, Save-to-Core → `icon_brawl/data/stages/<id>.tres`). Wire
  the STAGE EDITOR button (currently a stub in `IBMainController._open_stage_editor`) via `EditorTabHost`.

## Verification

No Godot binary in this environment — verify by static review (diff each `addons/<game>/*` against
`empire_icon`; confirm `game_id` matches across plugin/entry/loader and `MAIN_SCENE` resolves; every
`*SaveManager` has a matching `[autoload]` line with **no `class_name`**; title-word order matches
`TITLE_WORDS`; new `DevCheats.Game` values appended; null-check every `HumanoidAnimator`; controllers
leave via `GameLayerMgr.pop_layer`, never `queue_free` self) plus a human click-through (open each
game from CyberGIRL → verify title colours, ProfileBar/MODS/dev-console, PLAY → stub → BACK, EXIT,
persistence across relaunch).
