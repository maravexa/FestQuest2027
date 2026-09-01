# CLAUDE.md — FestQuest 2027

## Project Identity

FestQuest 2027 is a Godot 4.7 / GDScript game with nested game layers sharing a persistent data spine. The target is a 2027 release running on modest hardware (integrated graphics, 4GB RAM). Use the Compatibility renderer (OpenGL 3.3).

## Architecture Documentation

Detailed reference docs live in `docs/`. Read the relevant doc BEFORE working on that system.

| Doc | Read when working on... |
|-----|------------------------|
| `docs/CORE_DATA_SPINE.md` | Autoloads, Constants, CardDatabase, CardDefinition, TCGCardInstance, season filtering, save/load, modding pipeline |
| `docs/ICONS_AND_MINIONS.md` | Card game: combat engine, damage pipeline, keywords, stance system, card slots, card preview, deck builder, card editor, card browser, Tutorial mode (Icons 101), the combat log + `TCGNotation` square standard (chess-style ranks/files), structured combat events, match history + replays (MatchReplayRecorder / MatchHistoryMgr / ReplayPlaybackScreen) |
| `docs/FESTQUEST_2027.md` | 3D overworld: player controller, terminal interaction, CyberGIRL integration, layer transitions, scene organization, the FQ meta layer + megabuilding apartment map (`fq_apartment`), the CyberGIRL Games tab |
| `docs/CHARACTER_ANIMATION.md` | Humanoid skeletal animation: the shared Quaternius rig, the reusable `HumanoidAnimator` (overworld player + 3D minigame units), `HumanoidClipMap` clip resolution, `HumanoidIK`, `HumanoidAttachments`, dodge-roll/emote actions, supplemental animation downloads (asset file types), the **3D Object Editor** dev tool (`ObjectEditor` + `GlbLibrary`: browse every GLB, inspect cost/rig, preview rig-compatible animations) |
| `docs/CHARACTER_SKILLS.md` | Overworld Character Level menu (P hotkey): `CharacterProgression` (level/XP/skill-points autoload, per-save), the overworld sub-context split (`SkillTreeLibrary`: FF25 Younger Scrolls = 6 guild trees, FF26 Vampirates = 7 deadly sins, FF27 Cyberfest stub), the canonical stub layout (FF27) vs the FF25 guild (`GuildPerks`) + FF26 sin (`VampiratePerks`) bespoke per-tree layouts + real perks, the `SkillEffectDef`/`SkillEffects` effect system (per-channel modifiers pushed/pulled into movement/melee/magic/vitals+armor/regen/crafting/shops/loot/harvest/stealth/poison), `SkillTreeCanvas` (faction-tinted tab, square nodes + dependency lines, unlock-upward), and `CharacterLevelMenu` (Q/E carousel tabs + hover popups) |
| `docs/CHARACTER_SYSTEM.md` | Character standard (`plugin_api/character/`): the frozen `skeleton_v1` (`SkeletonProfileHumanoid`) + `body_v1` (MakeHuman-derived, paint-grade UV) contracts, the additive-only `MorphRegistry`/`SlotRegistry` (+ snapshot guard), the versioned schemas (`CharacterDefinition`/`MorphSet`/`OutfitItem`/`TattooDesign`), `CharacterBoneMap` + `validate_bonemap()`, `CharacterAssembler`, the morph migration of `HumanoidBodyShape` via `BodyShapeCompat` (bones = height/limb only now), and the `RenderProfile` native/retro render path. The Phase 2–4 interfaces (`i_*.gd`: clothing autofit, face portrait, tattoo painter) are now implemented (delegating to `PortraitRenderer`/`TattooBaker`). |
| `docs/AI_LOGIC.md` | AI personalities, deck analysis, flavor detection, synergy-aware decisions, spawn/target/stance/gear scoring |
| `docs/GUILD_IDENTITY.md` | Authoring or balancing any S25 card — the canonical per-guild identity: the universal 10 HP printed cap, the Icon HP band per guild, the derived COMMON/ODD minion tiers, what each guild pays in and gets back, the intended counterplay cycle, the rules that constrain balance levers, and the named band exemptions. **Read before proposing a stat lever** — `docs/0.5_BALANCE_AUDIT.md` measures, this file constrains |
| `docs/0.6_BALANCE_AUDIT.md` | Balance tuning the S25 Exotic decks — the CURRENT framework for the 0.6 line: the verified ruleset table (the 0.6.0 PICKPOCKET / DISABLE_GEAR reworks), method rules (determinism attribution, one-change-per-guild, 3-seed mirror rechecks), and the ranked AI defects that distort sweep data — **notably that the AI is stance-blind, so PICKPOCKET is un-measurable by sweep**. The tooling is `tools/tcg_sim/` (headless AI-vs-AI simulator + stat extractor) — re-run it after any balance change. S25 only by design; there is deliberately no S26 or all-season sweep yet. `docs/0.5_BALANCE_AUDIT.md` (55 rounds) and `docs/S25_EXOTIC_BALANCE_AUDIT.md` (24 rounds) are FROZEN archives; do not mine either for current numbers or lever recommendations |
| `docs/ELEMENTAL_MATRIX.md` | Element types, stacking mechanics, proc resolution, damage modifiers, resistances, HealEffMatrix |
| `docs/MULTIPLAYER_LAN.md` | Icons TCG LAN multiplayer: server browser, UDP discovery, ENet host/join/spectate, lobby, deck handshake, in-match sync seam |
| `docs/CRAFTING_AND_COOKING.md` | Crafting & Cooking stations: HERB category, RecipeDatabase, CookingManager, CraftingManager recipe path, herb-infused meals, PlayerVitals eating, StationMenu, dev-menu Systems tab |
| `docs/SCRIPTS_AND_HACKING.md` | Scripts crafting (cyber-magic): CodeSnippet (firmware/function/operator), SnippetDatabase, ScriptForge compile/decompile, RAM budget, CompiledScript, ScriptForgeMenu, CODE item category, datashard snippet loot. Replaced HackDefinition. |
| `docs/ICONS_TD.md` | IconsTD tower-defense layer: plugin registration, menu shell (campaign bounty board, mods/dev-tools, deck builder), the Icon→tower translation (range from attack_type, per-stance stun/crit damage triangle, two-column tower hover popup), engine/enemy reuse of the shared card/combat pipeline, levels, IconsTDSaveManager |
| `docs/ICON_BRAWL_ARENA.md` | Icon Brawl (Smash-style fighter) + Icon Arena (Halo-style shooter) layers: plugin registration mirroring Empire Icon/IconsTD, the shared `IconUnitProfile` card→playable-unit standard, the scaffold menus (ProfileBar roster mode, UnifiedMods, title-word theming with ICON purple/gold + ARENA green / BRAWL orange), the six `arena_*`/`brawl_*` theme contexts, and the three-phase roadmap (Phase 1 scaffold + Phase 2 Arena match + Phase 3 Brawl match all DONE — the Brawl match has zone-scaled knockback, blast-bound KO with hit-stun, countable shield tick rings, a portrait/shield-square HUD, an AI on/off pause toggle, and red debug hit spheres) |
| `docs/EMPIRE_ICON.md` | Empire Icon RTS layer: plugin registration, the 3D isometric match (EIWorld + RTSCameraRig in a nested SubViewport), card→RTS-role translation by rarity (villager/fighter/hero, gear→tech tree, special→god abilities), the four resources + camps + buildings, civ-tier level-ups, god abilities on 1–8, factions/AI, and the reusable components (UnitModelFactory, WorldPicker, RTSCameraRig, CardDefinition 3D fields) |
| `docs/TEXT_LEGIBILITY_AUDIT.md` | Any user-facing text styling: the `UITextStandard` role table (`shared/ui/text/` — DISPLAY/TITLE/SUBTITLE/HEADER/SECTION/BODY/CAPTION/STAT), the 12px size floor + 0.60-luminance contrast floor, the keep_height short-window compensation (never scale fonts by visible-rect height — it's constantly 1080), the standard outline recipe, per-context `text_<role>` UITextStyle overrides, and the two checkers to run after UI work: `tools/check_text_standard.py` (`--strict` gates) and `tools/verify_text_standard.tscn` (`godot --headless <scene>` — a SCENE, because Godot 4.7 cannot dispatch GDScript static functions under `--script`). New UI text picks a Role; literal font sizes < 12 need a documented reason. Per-layer overrides go through each layer's `TEXT_CONTEXT` (`tcg_play`/`td_play`/`empire_play`/`arena_play`/`brawl_play`). Also the **symbol-glyph fallback** (`assets/fonts/` + `shared/ui/text/ui_symbol_font.gd`): the default typeface has none of the UI's arrows/shapes/checks, desktop hides that by borrowing from a system font and a browser cannot — check a new glyph with `tools/probe_font_coverage.tscn` before using it |
| `docs/UNIFIED_THEME_EDITOR.md` | Unified Theme Editor: the `UITheme` token bundle, the `UIThemeMgr` autoload (per-context active theme, `theme_changed`, Save-to-Core `.tres`, `user://` selection), the context-aware editor scene + entry points (title screen, CyberGIRL Settings, shared `PauseOverlay`), the CyberGIRL→CyberDeckThemeMgr bridge, and the pattern for making a screen consume a theme |
| `docs/AUDIO.md` | Sound effects & music: the `AudioMgr` autoload (StringName sound registry, 12-voice SFX pool, crossfading music players, the global master/music/sfx mix persisted to `user://`), the `Master → Music/SFX` bus layout, the global button-click hook (`SceneTree.node_added`), per-element attack sounds (`ELEMENT_SFX` over `Constants.ElementType`), the per-layer match presenters (`BattleAudioPresenter` for Icons TCG, `TDBattleAudioPresenter` for Icons TD — which engine signals make a noise, and which deliberately don't), the shared `AudioSettingsPanel`/`AudioSettingsPopup` shown from every settings menu, the CC0 placeholder assets in `assets/audio/`, and the `tools/verify_audio.gd` headless check |
| `docs/MINIGAME_SETTINGS.md` | Per-mini-game Controls/Video settings (the popup's Audio tab is global — see `docs/AUDIO.md`): the `MiniGameSettings` autoload (per-game key rebinds + video options, namespaced InputMap actions, per-game `user://` persistence), the `MiniGameSettingsPopup` tabbed dialog (tabs left, settings right) opened from `PauseOverlay`'s Settings button, the per-game isolation invariant, and the audio stub |
| `docs/WATER.md` | Overworld water system: the field/displaced split (`WaterSurface.base_level_at` vs `level_at`), `WaterConfig` (LAKE/OCEAN), the camera-following `OceanRenderer` plane + `ocean.gdshader` (terrain-occluded shoreline, CPU-baked depth tint, depth-scaled Gerstner waves mirrored by `WaterWaves`), `OceanState` (wave clock + deep-water rogue swells), player/boat buoyancy + boat pitch/roll, and the inland per-chunk alpha-feathered shoreline (`shore_fade_depth`) |
| `docs/STANDALONE_TCG_BUILD.md` | Shipping the portable **Icons TCG** standalone out of this one project: the `tcg_only` custom feature tag, the `project.godot` feature-tag overrides that swap the boot scene, `BuildProfile` (the single place every runtime difference is decided), what the standalone drops and where, why autoloads can't be trimmed, the export presets' `exclude_filter`, and the `addons/tcg_only_strip/` export plugin that clears `CardDefinition.model_scene` so the Empire Icon rigs can be excluded. **Read before touching either export preset, `BuildProfile`, or that plugin — the filter and the plugin must move together.** |
| `docs/WEB_BUILD.md` | Shipping **Icons TCG in a browser**: the `Icons TCG — Web` preset, the `lowres_art` feature tag + `addons/lowres_art/` (per-preset art re-encode via `_customize_resource`, which fires for imported textures too), the custom `disable_3d` / `optimize=size_extra` web engine template (`tools/build_web_template.sh`) and why the module opt-outs are what they are, the measured size ledger against **Cloudflare Pages' hard 25 MiB per-file limit**, the versioned `/v/<version>/` deploy layout that makes `immutable` caching safe, the COOP/COEP requirement of the threaded template, what the browser does not get (`BuildProfile.is_web` / `has_lan_multiplayer` / `can_quit`), and the **guard-the-`load()`-not-the-use** rule every 3D seam follows. Includes per-section tables for both `index.wasm` and `index.pck`, the over-the-wire compressed figures (the pack is 75% of the download while being under half the disk), and the measured-and-declined lever list. Build + package + publish with `tools/build_web.sh`; size what a product could drop with `tools/pack_reach.py`, and what a card costs (and how many more fit under the ceiling) with `tools/card_cost.py` |
| `docs/TCG_MICRO_BUILD_AUDIT.md` | Sizing and season-gating the **Icons TCG micro build**: the measured `.pck` ledger (what the 110.9 MiB standalone is actually made of, and why 92% of it is art), how big the mini-game core really is (~2.3 MiB of code + data), the missing build-time **season gate** (`BuildProfile.shipped_seasons()`, the season-blind manifest export plugins, and the nine consumer sites), the concept-art and export-template levers, and the phased plan for S25-only → S25+S26 releases. Read alongside `docs/STANDALONE_TCG_BUILD.md`, which documents the mechanism this audits |
| `docs/CUTSCENES.md` | Shared cutscene system (2D implemented, 3D stubbed): the reusable `DialogueBox` component (`DialogueLine`, BBCode + 2D/3D portraits via `DialoguePortrait3D`), the reusable `SceneTransition` layer (none/fade/wipe/dissolve/pixelate, shader + wall-clock, pause-proof), `CutsceneDefinition`/`CutsceneBeat`, `CutscenePlayer` (background slideshow + dialogue + Next/timer advance), the `CutsceneEditor` dev tool (title-screen button) and `CutsceneLibrary` |

## Architecture — The Nesting

Multiple game layers exist inside a single Godot project. They share autoload singletons but are otherwise independent scene trees.

```
FestQuest (FQ) meta layer — the cyberpunk future RPG, the game's HIGHEST layer (the "real world")
  ├── VR RPG layer — played from FQ like mini-games (CyberGIRL → Games tab)
  │     ├── The Younger Scrolls (FF25/S25): the festival overworld maps
  │     └── Vampirates (FF26/S26): the island maps
  └── Mini-games layer — PARALLEL & PERSISTENT, accessible anywhere via CyberGIRL
        (Icons TCG, Icons TD, Empire Icon, Icon Brawl, Icon Arena — from FQ these are
         games inside a game inside the game: the double mini-game absurdity is intentional)
```

- **FQ meta layer**: the cyberpunk future RPG. Its resident plays the VR RPG layer from home.
  First map: the megabuilding studio apartment (`fq_apartment`), booted from the title screen's
  **FestQuest** button. See `docs/FESTQUEST_2027.md` → "The FQ Meta Layer".
- **VR RPG layer**: the 3D overworld maps (Younger Scrolls festival overworld + Vampirates
  islands). Launched from the CyberGIRL **Games** tab or the title screen's overworld buttons.
- **Mini-games layer**: not nested under any one RPG — it is its own parallel layer, reachable
  from every other layer through the CyberGIRL (and standalone from the title screen).
- **Implementation note**: FQ and the VR RPG maps all run in the same persistent overworld
  shell (`ff27/scenes/overworld.tscn`) as swappable `OverworldMap`s; the layer split is a
  *perspective* (which map you're on + which season context), not a separate engine.

The CyberGIRL IS the `GameLayerMgr` and travels across every layer. It pauses the parent layer's scene tree via `process_mode = PROCESS_MODE_DISABLED` and pushes child layers onto a stack. Popping restores the parent. Layers nest by pausing their parent: e.g. `FQ apartment (paused) → Icons TCG`. Its **Games** tab (left of Mini-games) boots the VR RPG games via the `OverworldBootParams` mailbox + a root-scene change (not `push_layer`, which is reserved for nested mini-game layers).

## Season System

Every card, encounter, and bracket is tagged with a Season enum: `S25`, `S26`, or `S27`.

| Layer | Available Seasons | Currency |
|-------|------------------|----------|
| FF27 | S25 + S26 + S27 | Credits |
| Icons TCG (from CyberGIRL) | Filtered by parent layer context | Doubloons (copper/silver/gold) |

Season filtering happens at the READ boundary. `CardCollectionMgr` stores all cards; consumers call `get_available_cards(seasons)`.

**A layer's seasons are a ceiling, not a grant.** `StatsMgr` owns the per-profile season unlock and every season list passes through `StatsMgr.filter_unlocked_seasons()`. A new game has **S25 only**.

**Three axes decide whether a season is visible**, checked outermost-first inside `StatsMgr.is_season_unlocked()` — the single READ boundary every menu asks:

| Axis | Owner | Question |
|---|---|---|
| **Build** | `BuildProfile.ships_season()` — `season_sXX` export feature tags | Is the content in this binary at all? |
| **Release** | `Constants.S26_RELEASED` | Is the season finished enough to advertise? |
| **Profile** | `StatsMgr` campaign flags | Has this save earned it? |

Because the build axis is outermost, **no cheat can open a season the binary never exported**. See `docs/STANDALONE_TCG_BUILD.md` → "Which seasons a build ships".

| Season | Shipped in | Unlock path today |
|---|---|---|
| S25 | every preset | always available |
| **S26** | full FestQuest only (`Constants.S26_RELEASED` is **`false`**) | While false: **no in-play path** — the `/vampirates26` cheat (or `/opensesame`) is the only way in, and clearing the S25 board to Tournament does *not* open it. Flip to `true` and the normal path returns: clear the S25 bounty board through the Tournament tier (win 25 Exotic matches), which simultaneously opens S26 cards in the shop, the S26 guild filters and the S26 bounty board. |
| S27 | **no shipping preset** — stripped from all five | Editor and `--script` tools only. Custom feature tags do not exist outside an exported build, so S27 authoring and balance-testing are unaffected. |

S26 is gated off for **0.4.3-Alpha** because its card art is 22% complete (55 of 251) — unlocking it would hand the player 196 guild-coloured fallback rectangles as the reward for finishing Season 25. Flipping `S26_RELEASED` is the **only** edit required to ship the season *in the full build*; `StatsMgr.is_s26_campaign_unlocked()` and the campaign board's `SEASONS` table both read it. The Icons TCG micro build additionally needs `season_s26` on its presets, since it does not export S26 content at all.

A season that is hidden — by any of the three axes — is hidden **everywhere**: shop, guild filters, bounty board page, brackets, mini-game rosters. See `docs/ICONS_AND_MINIONS.md` → "Season unlocks".

## Living Type System

Three creature types with a shared healing interaction matrix defined once in `Constants`:

```
              Living   Undead   Mech
Heal      [  +1.0,   -1.0,    0.0  ]   # heals Living, damages Undead, nothing to Mech
Repair    [   0.0,    0.0,   +1.0  ]   # only affects Mech
```

- Living: baseline type. Benefits from Heal. Present in all seasons.
- Undead: high risk/reward. Heal damages them. Present in all seasons.
- Mech: S27 exclusive. Immune to Heal (positive and negative). Requires Repair. Immune to status effects.

This matrix is consumed by every combat engine via `shared/util/heal_resolver.gd`. Never duplicate this logic.

## Autoloads (core singletons)

Registered in `project.godot` in dependency order. The table below is the curated core spine; the **authoritative, complete autoload list is `project.godot`** (`[autoload]` section), which registers additional managers (Profile, Stats, Achievements, Audio, Tournament, Deck, per-layer save managers, etc.).

| # | Name | Path | Purpose |
|---|------|------|---------|
| 1 | Constants | `autoloads/constants/constants.gd` | Enums, HealEffMatrix, rarity colors, datashard tables (facade over `autoloads/constants/*`) |
| 2 | CardDatabase | `autoloads/02_card_database.gd` | Loads all CardDefinition .tres, query API |
| 3 | CardCollectionMgr | `autoloads/03_card_collection_manager.gd` | Owned cards, player decks, signals |
| 4 | CurrencyMgr | `autoloads/04_currency_manager.gd` | Doubloons (stored as copper int) + Credits |
| 5 | DatashardInventory | `autoloads/05_datashard_inventory.gd` | Unopened shard instances |
| 6 | ResourceInventory | `autoloads/06_resource_inventory.gd` | Crafting material stacks |
| 7 | CraftingManager | `autoloads/07_crafting_manager.gd` | Known specs, craft gear from spec + resources |
| 8 | GameLayerMgr | `autoloads/09_game_layer_mgr.gd` | CyberGIRL, push/pop stack, season filter, decryption level |
| 9 | SaveManager | `autoloads/10_save_manager.gd` | Serializes all above into one save file |

Plus the cross-cutting **`JobSystem`** autoload (`shared/util/job_system.gd`, registered first) — the lane-based background worker pool for all off-main-thread CPU work (chunk streaming + minigame AI). Targets a 4-core minimum. See `docs/FESTQUEST_2027.md` → "Parallelism (JobSystem)".

Plus the **`AudioMgr`** autoload (`autoloads/07_audio_mgr.gd`) — the game's only sound/music playback manager and the only writer of audio-bus volume at run time. It owns the StringName sound registry, the SFX voice pool + crossfading music players, the GLOBAL master/music/sfx mix (`user://settings/audio.json`), and the `SceneTree.node_added` hook that makes every Button in the game click. See `docs/AUDIO.md`.

Plus the FF27 **Scripts** autoloads: **`SnippetDatabase`** (`autoloads/snippet_database.gd`, loads all `CodeSnippet` `.tres`) and **`ScriptForge`** (`autoloads/script_forge.gd`, owns code-snippet counts + compiled Scripts, compile/decompile, RAM budget; serialized by `FF27SaveManager`). Compiled Scripts replaced the deprecated `HackDefinition`. See `docs/SCRIPTS_AND_HACKING.md`.

## Combat Engines

### 1. Icons TCG (Card Game — Gwent-style)
- Used by: CyberGIRL Option 1, FF27 card table encounters
- The engine receives a `season_filter` and an `opponent_config` from whatever launches it
- The TCG engine itself never knows which layer launched it
- 5 AI personalities: ALL_IN, DEFENSIVE, CONTROL, ATTRITION, COUNTERSTEAL
- Split-personality Icons use a state machine with BoardCondition flip triggers
- Difficulty tiers 1–4 control execution quality, not strategy choice
- Deck composition tracked as type vector `[Living, Undead, Mech]` with matrix math for AI decisions

### 2. FF27 Tactical RPG (3D grid — BG3-lite)
- 8×8 to 12×12 tile grid, low-poly 3D
- Party of 5: 1 protagonist (always present) + up to 4 recruited allies from roster
- Turn order by Speed stat. Each unit: Move → Action (or Action → Move)
- Terrain types: open, elevated (+range, +defense), blocked, hazard
- Protagonist can change Living type at the character creation booth (expensive, escalating fee)
- Recruited allies have fixed types and unique signature abilities
- Tactical loot produces two streams: immediate resources + deferred datashards

## Tournament Brackets

6 total brackets: 3 acts × (Winners + Losers). Each bracket has unique characters and unique exotics.

- Winners bracket: accessed by default
- First loss at any round → drops player to Losers bracket at Round 1
- Losers bracket: entirely different characters, decks, AI personalities, and exotic rewards
- Second loss in Losers bracket → full tournament restart
- First-clear flag per Icon persists across restarts (exotic drops once, ever)
- Completionists must clear BOTH brackets per act to collect all exotics
- Bracket opponents have hand-authored themed decks, not generated decks

## Datashard System (FF27 only)

Datashards are sealed loot containers. Earned from tactical battles and purchased from the 3D shop.

- Rarity tiers: Common (green, 1–2 items), Odd (blue, 1–3), Rare (orange, 2–4), Exotic (purple, 3–5, max 2 exotic items)
- Contents: Cards, Credits, Crafting Specs, Code Snippets (for Scripts — the cyber-magic pipeline that replaced Hacks; see `docs/SCRIPTS_AND_HACKING.md`)
- Card gate (50% chance) is set at DROP time. Specific card is resolved at OPEN time
- Exotic datashards are bracket-exclusive — never from battles or shop
- Opened from CyberGIRL menu → items route to appropriate managers

### Decryption Level Gate
- CyberGIRL starts at decryption level 1 (Common only)
- Upgrades purchased from Slithering Crescent 3D for credits
- Players can collect shards above their level but can't open them
- 4 levels: Common (free) → Odd → Rare → Exotic (very expensive)

## Shop System — The Slithering Crescent

The FF27 overworld shop:

| Shop | Currency | Sells | Rotation |
|------|----------|-------|----------|
| FF27 3D | Credits | Datashards, crafting resources, specs, basic gear, code snippets (rare rates), decryption upgrades | In-game timer (~30 min FF27 play) |

- Timer pauses when layer is not active
- Rotation is deterministic from seed (save/reload doesn't reroll)
- Rare snippets: ~10% chance per rotation. Exotic snippets: ~2% chance per rotation

## FF27 Gear Economy

Separate from Icons TCG gear slots — these are tactical RPG equipment.

- 4 slots per unit: Weapon, Armor, Accessory, Script Slot (still named `equipped_hack` in code — rename deferred)
- Gear is crafted from Crafting Specs + Crafting Resources at the Crafting Table
- Resources drop immediately from tactical battles (1–3 per battle), from shops, and from world chests
- Crafting Specs found in datashards, shop rotations, and world chests
- Scripts (cyber-magic, compiled from Code Snippets) — snippets found in datashards, shop (low rates), world chests (low rates)
- Some gear is type-restricted (Mech-only, Undead-only, Living-only)
- Basic pre-made gear available in shop

## Resource Types (30 total)

- 6 shared enums: LivingType, Season, Rarity, AIPersonalityMode, ElementType, GuildFaction
- 10 shared resources: CardDefinition, DeckDefinition, AIPersonality, BoardCondition, TournamentBracket, IconChallenge, CasualOpponent, DeckTemplate, BracketProgress, ShopListing
- 14 FF27 resources: Protagonist, RecruitedAlly, TacticalUnit, TacticalAbility, TacticalEncounter, GearDefinition, HackDefinition (deprecated — replaced by the Scripts/`CompiledScript` pipeline; kept for save compat), CraftingResource, CraftingSpec, Datashard, DatashardContents, ShopRotation, CyberGirlState, TerrainType

## Coding Standards

- GDScript only. No C# or GDNative.
- All resource classes extend `Resource` and are defined as `.gd` class scripts.
- Data instances are `.tres` files in `data/` directories.
- Use `class_name` at the top of every resource script for editor integration.
- Use typed variables and return types everywhere: `var hp: int = 100`, `func get_card(id: StringName) -> CardDefinition:`
- Signals for cross-system communication. Autoloads never directly reference layer-specific scripts.
- Use `StringName` for all ID fields (card_id, zone_id, etc.) for fast comparison.
- Group exports with `@export_group` in resource scripts.
- No `print()` in committed code — use `push_warning()` or a debug logger.
- Never use `resource_name`, `resource_path`, or `resource_local_to_scene` as field names on Resource scripts — these are reserved by Godot's native Resource class. Use `material_name`, `display_name`, etc. instead.

## Scene Efficiency Standards (Compatibility renderer, integrated-GPU budget)

The Compatibility renderer does no 3D batching — every visible MeshInstance3D surface is a separate draw call. Check numbers in-game via Pause → **Performance** (`OverworldPerformancePanel`; see `docs/FESTQUEST_2027.md`).

Budgets per rendered frame:
- Draw calls: ≤ 2,000. Triangles: ≤ 1.5M.
- One prop scene: ≤ 8 MeshInstance3Ds and ≤ 1,500 triangles at authored scale.
- Procedurally scattered content: ≤ ~4,000 instances per map.

Rules:
- The vegetation succession scatter is hard-capped at `VegetationSuccession.GLOBAL_CAP` (5,400 plants) with per-layer bucket caps; raise these only with fresh Measure Scene Costs numbers.
- **Never leave primitive meshes at default tessellation.** Set `radial_segments` / `rings` explicitly: SphereMesh ≤ 12/6 (8/4 for small decorations), CylinderMesh ≤ 10, CapsuleMesh ≤ 10/4. The defaults (sphere 64×32 ≈ 4k tris) are ~25× what the flat toon shading shows.
- Everything spawned en masse MUST get distance culling at spawn — route through `WorldBuilder.apply_distance_culling()` (sets `visibility_range_end` on every GeometryInstance3D under the root). Keep cull radii and the fog-density floors in `DayNightCycle` tuned together so the pop hides in the haze.
- Sun shadows stay disabled by default (the budget); they can be opted into for experimentation via the pause menu's Video panel (Shadow Quality / Object Shadows, driven by `VideoSettings`). Fog stays exponential depth fog (never volumetric); glow stays limited to levels 0–1.
- Tag new spawners' output with the matching `ProfilerGroups` group constant so the Performance panel can attribute its cost.
- Before merging any PR that adds scene content or changes scatter densities, run Pause → Performance → "Measure Scene Costs" and record the draw-call / triangle / GPU-ms numbers in the PR description.

## Build & Verification

- **Check for a Godot binary before assuming there isn't one** (`which godot`). On the primary dev machine `/usr/bin/godot` is Godot **4.7.1 stable** and headless works: `godot --headless --editor --quit` imports the project, and `godot --headless --script <tool>.gd` runs a `SceneTree` tool script with all autoloads live. Use it — a real compile beats a hand-trace.
- **`--editor --quit` does NOT report every parse error.** Measured on this project: an undeclared identifier, and a call to a static function that no longer exists, both pass it silently and only fail when something actually loads the script. A CyberGIRL refactor once passed it while nine scenes were broken. **Run `godot --headless tools/verify_scripts_parse.tscn` after any broad refactor** — it force-loads all ~720 scripts and is the gate the editor pass is not. (It carries a small `KNOWN_BROKEN` baseline of scripts already rotted by API drift; fix one, delete its line.)
- Two gotchas when writing a `--script` tool (both documented with workarounds in `tools/tcg_sim/README.md`):
  - Autoload names are **not** global identifiers while the tool script is being compiled (the tool *is* the main loop, so it compiles before the autoload list is applied). Preload the constants scripts directly, fetch autoloads from the tree, and `load()` engine classes at run time.
  - Autoload `_ready()` runs **after** `SceneTree._initialize()`. Do the work from `_process()` on a later frame.
- If no Godot binary is available (CI, a different machine), fall back to reviewing by hand: **carefully review the final state of every edited file before committing and pushing** — re-read the changed regions, check GDScript syntax and tab-only indentation, confirm types/signals/method signatures line up, and trace the logic. Treat that manual review as the substitute for a compile/run step.

## Card Art Convention
- Card images are PNGs at 756×512, stored in `assets/card_art/{season}/{card_id_without_season_prefix}.png` (e.g. `assets/card_art/s25/il_empress_rachel.png`, `assets/card_art/s26/ps_the_muse_hannah.png`). The season prefix (`s25_`, `s26_`, `s27_`) is stripped from the filename — only the folder indicates the season.
- Images are loaded by convention through `CardDatabase.get_card_texture(card_id)` — no need to manually set `art_thumbnail` on CardDefinition resources
- Godot import settings for card art AND concept art: **Compress Mode = Lossy, `lossy_quality` = 0.9**, Fix Alpha Border = Off.
  - **The source files stay PNG.** Godot never ships the source — it re-encodes every image into a `.ctex` at import time, and it is the `.ctex` that lands in the `.pck`. Converting sources to `.webp` would shrink the git repo but change the build by **nothing**, while breaking the `<id>.png` convention that `CardDatabase`, `ConceptArtLibrary`, the export manifest and mod art all resolve against. `compress/mode` is the lever that matters; PNG sources remain the lossless masters, so quality can be re-tuned later with no generational loss.
  - Measured on this project's art: lossless 384 KB/card → q=0.9 **76 KB** (20%), end-to-end PSNR **~41 dB** (card) / **~39.5 dB** (concept) against the source. Above ~40 dB is visually indistinguishable on painted art. Across card + concept art this is **152 MB → 33 MB** of imported textures.
  - UI icons and achievement badges stay **lossless** — crisp edges matter there and the whole set is under 1 MB.
  - Enforce after adding art with `python3 tools/set_art_compression.py` (`--check` reports drift without writing), then reimport. Godot has no per-folder import defaults, so a freshly dropped PNG imports lossless until this is run.
- Cards without matching images gracefully fall back to guild-colored rectangles; the misses are collected and reported as a single batched warning naming the first few, not one line per lookup
- **Card art is NOT pre-warmed at boot.** Textures load on demand into a bounded LRU cache (`BuildProfile.card_texture_cache_cap()`), with a negative cache so an art-less card is only probed once. Warming all 258 art-bearing cards was measured at 1.99 s of main-thread blocking loads and 291 MiB resident — to prepaint art the title menu never shows, on a bounded cache whose tail only evicted its own head — so the boot warm was removed. Screens that show many cards at once should call `CardDatabase.get_card_texture_async()` so their loads land off the main thread.

### Card Art Skins
- A card's art can have optional alternate images grouped into named **skins** (e.g. `beach`, `halloween`). The implicit `default` skin is the base art every card already ships with. (Called "variants/themes" before 0.4.4 — renamed because both words already meant something else here: Godot's `Variant` type and `UIThemeMgr`'s UI themes.)
- A skin's images live in a same-named subfolder of the season art dir, mirroring the base filename: `assets/card_art/s26/halloween/ps_the_muse_hannah.png`, `assets/card_art/s26/beach/ps_the_muse_hannah.png`. A card "has" a skin only when a matching image exists; a missing skin image falls back to the base art.
- **Skins change ART ONLY** — never stats, abilities, or economy. Registered skins + display names live in `CardDatabase.SKIN_DISPLAY_NAMES`; resolve art via `CardDatabase.get_card_texture(card_id, skin)` and discover availability via `get_available_skins(card_id)`.
- `CardSkinMgr` (autoload) owns the player-state layer: which skins are **unlocked** (per-profile, save-slot serialized) and the **active skin per card**. The deck-builder Shop tab's preview shows a ◀ Skin ▶ scroller to flip the selected card between its unlocked skins. See `docs/ICONS_AND_MINIONS.md` → "Card Art Skins".

### Concept Art
- **Concept art** is reference/idea art that is NOT a card: no `CardDefinition`, no stats, no economy. It is kept purely so the art survives.
- It lives in its own directory at the Icons TCG level — **`assets/concept_art/`** — a sibling of `assets/card_art/`, and is **split by season into subfolders mirroring the card-art tree**: `assets/concept_art/s25/`, `assets/concept_art/s26/`. Sub-folders *below* a season folder group the art into **titled sections** in the gallery; the scan recurses and nothing needs registering. Season 25 is filed **by guild** (`s25/imperial_legion/`, `s25/mages_guild/`, …), mirroring `shared/data/cards/s25/`; art that belongs to no guild sits loose in the season folder and renders ahead of the sections with no heading.
- **Concept art is downscaled to 768 px wide on import.** The originals are print-resolution card designs (1500×2100, ~3 MB each); the gallery shows 280 px thumbnails and a viewer that needs ~740 px at 1440p, so shipping the originals would cost ~291 MB for detail nothing can display. Keep originals in `shared/migrate/assets/` — that tree is in every export preset's `exclude_filter` and never ships. Registered seasons live in `ConceptArtLibrary.SEASON_FOLDERS` — S25 and S26 today; adding S27 is appending the folder + a display name and creating the directory.
- Season here is a **folder, not a `CardDefinition.season` field** — concept art has no card to carry one.
- **All images are PNG**, matching the card-art convention (`768×512` for anything that started life as a card sketch). A non-PNG image is skipped with a `push_warning()` rather than shown — convert it.
- **Adding art is drop-in**: put the `.png` in the right season folder and it appears on that season's tab. There is nothing to register, no `.tres`, and no code change. A PNG left loose at the root of `assets/concept_art/` belongs to no season and is reported with a `push_warning()` instead of shown — file it.
- It is browsable in-game from the Icons TCG **Player Profile → Gallery** tab (`ConceptArtGallery`, the fourth tab between Achievements and Jukebox) — a row of season tabs over a thumbnail grid, with a full-size viewer. `ConceptArtLibrary` owns enumeration and mirrors `CardDatabase`'s editor-scan / export-manifest split; the manifest is injected by `addons/card_manifest` at export time. See `docs/ICONS_AND_MINIONS.md` → "Concept Art Gallery".

## Directory Conventions

- `types/` = Resource class definitions (.gd scripts that define the schema)
- `data/` = Hand-authored .tres instances (content that can be edited without touching code)
- `scripts/` = Runtime logic (managers, controllers, engines)
- `scenes/` = Godot .tscn scene files
- `assets/` = Raw art, audio, fonts

Layer-specific code lives in that layer's folder. Only truly shared items live in `shared/`. You should be able to delete `ff27/` entirely and Icons TCG still works.

## Implementation Phases

Build from the spine outward. Each phase is independently testable.

1. **Shared Foundation** — Constants, CardDefinition, CardDatabase, heal_resolver, type_vector_math
2. **Card Collection + Currency** — DeckDefinition, CardCollectionMgr, CurrencyMgr, basic SaveManager
3. **Icons TCG Engine** — Card game, AI system, personality FSM
4. **Tournament System** — Brackets, IconChallenge, bracket UI
5. **CyberGIRL Shell** — GameLayerMgr, menu UI, viewport overlay
6. **FF27 Foundation** — Character creation, 3D world, player controller, shop
7. **Tactical Combat** — Grid engine, abilities, tactical AI, loot resolver
8. **Datashard + Crafting** — DatashardInventory, ResourceInventory, CraftingManager, CyberGIRL opener, decryption gate
9. **Shop + Economy Polish** — Rotation timers, deterministic inventory, decryption upgrades
10. **FF27 Recruitment + Party** — Allegiance quests, roster management, type progression
11. **Integration + Polish** — Full save/load, cross-layer validation, complete playthrough testing

## Key Invariants (never violate these)

1. HealEffMatrix is defined once in Constants, consumed by every combat engine. Never duplicate.
2. Season filtering at READ boundary, not WRITE. CardCollectionMgr stores everything.
3. The CyberGIRL IS GameLayerMgr. No separate layer manager exists.
4. All card acquisition goes through `CardCollectionMgr.add_card()`. No backdoors.
5. Datashards: contains_card flag sealed at drop time, specific card resolved at open time.
6. Each shop has its own independent in-game timer.
7. Exotic datashards are bracket-exclusive. Never from battles or shop.
8. Losers bracket has unique characters and unique exotics. Not a retry of winners.
9. Decryption level gates power, not access. Collect any rarity, open only what you can decrypt.
10. Resources drop immediately at battle end. Datashards drop deferred (opened later from CyberGIRL).
