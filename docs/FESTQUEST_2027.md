# FestQuest 2027 — 3D Overworld Architecture Reference

## Overview

Minimal 3D scene. Player walks around and opens CyberGIRL (the **I** key) to reach the nested game content (card game, RPG, deck builder, card editor); in-world stations (card table, crafting bench, etc.) are opened by proximity. The 3D world is the hub.

**Layer perspective (2026 reframe).** The overworld shell hosts TWO conceptual layers as maps:
the **VR RPG layer** — the Younger Scrolls (FF25) festival overworld + the Vampirates (FF26)
island maps — and, above everything, the **FestQuest (FQ) meta layer**, the cyberpunk future
RPG whose resident plays those VR games from home (see "The FQ Meta Layer" below). The
mini-games are their own parallel, persistent layer reachable anywhere through the CyberGIRL.

## Scene Structure — Persistent Shell + Swappable Maps

The overworld is split into a **persistent shell** (player, camera, HUD, managers) and a
**swappable map** (ground plane + asset locations). Multiple overworld-style maps reuse the
same shell, so the UI and character controller stay identical and synced across every map;
only the map content under `MapContainer` is replaced at runtime.

```
overworld.tscn  (= run/main_scene — the shell)
├── MapContext        (singleton seam: resolves the active map's nodes + definition)
├── Environment       (shell-default WorldEnvironment + DirectionalLight3D)
├── MapContainer      (swap target)
│   └── Map_Festival  (OverworldMap instance — ground + assets for one map)
│       ├── TerrainGenerator
│       ├── WorldBuilder
│       └── SpawnPoints/DefaultSpawn (Marker3D)
├── Player            (CharacterBody3D + camera + PlayerController) — persistent
├── ZoneManager, DayNightCycle, MapManager — persistent
├── OverworldHUD      (ZoneHUD + CompassBar + LootPopup + key prompts) — persistent
├── MapRouter         (load_map(map_id) — swaps the MapContainer child)
├── OverworldController
└── BuildModeController
```

Key scripts: `overworld_map.gd` (`OverworldMap`, a map scene's root + spawn points),
`map_context.gd` (`MapContext`, the shell→map seam), `map_router.gd` (`MapRouter`, runtime
swap), `overworld_hud.gd` (`OverworldHUD`, the reusable HUD), and `types/map_definition.gd`
(`MapDefinition`, per-map layout data). The full migration record lives in
`docs/OVERWORLD_UI_REFACTOR.md`.

### MapContext — the shell→map seam

Shell systems never reach into the map with hardcoded paths. They query
`MapContext.instance` for the active `player` / `terrain` / `world_builder` / `map_root` /
`active_map` / `active_map_def` (lazily resolved by group, overridable by explicit
registration). On a swap, only this registry is re-pointed; the shell systems are untouched
and refresh themselves off the `MapContext.map_changed` signal.

### MapDefinition — per-map layout

`ZoneData` is a façade: the per-map cell grid / connectivity / spawn cell are read through
`ZoneData.cells()` / `connections()` / `spawn_cell()`, which return the active map's
`MapDefinition` (via `MapContext.active_map_def`), falling back to `ZoneData`'s built-in
default layout (the festival grounds) when a map supplies none. The global vocabulary
(`Territory` / `Guild` enums, name + colour tables) and the world-grid scale stay shared
`ZoneData` constants. Author a new map's layout as a `MapDefinition` `.tres` (or clone
`ZoneData.build_default_definition()`) and assign it to the map's `OverworldMap.definition`.

### MapRouter — runtime swap

`MapRouter.load_map(map_id, spawn_name)` tears down the current map, instances the requested
one under `MapContainer`, reseats the player at the map's spawn, and calls
`MapContext.notify_map_changed()`. Shell systems resync: the compass rebuilds its POIs, the
zone manager resets to the new spawn cell and refreshes the HUD, build mode rebinds and
replays the new map's (per-map) layout, and the day/night cycle re-resolves its environment
(a map may ship its own `WorldEnvironment` / `DirectionalLight3D` for a per-map sky/lighting
override, else the shell default is used). Build layouts and the saved game are keyed by
`map_id`, so a load returns to the correct map before player/world state is restored.
Triggering is API-only — call `load_map()` (raw) or `transition_to()` (veiled, below) from a
portal, gate, or scripted event.

### Loading veil (`transition_to` + `LoadingScreen`)

A large map's world build is heavy — the infinite map's spawn-ring (~25 chunks), a finite map's
`WorldBuilder` pass (landmarks, props, NPCs, and the succession-scattered vegetation). The veil
shows a **spinning portal ring + "LOADING"** while that runs. The hard rule that makes it smooth:
**the spinner is a `Control` animated by `_process` on the main thread, so it can only keep spinning
if the main thread stays free.** Godot can't draw UI off the main thread (single-threaded GL
Compatibility renderer; render submission is main-thread), and `PROCESS_MODE_ALWAYS` only keeps it
ticking while the tree is *paused*, not while the main thread is *blocked*. So the build runs OFF
the main thread and the main thread just drives the veil and polls for completion.

Player-facing swaps go through `MapRouter.transition_to(map_id, spawn_name, freeze_player = true)`,
a coroutine that brackets the swap with the veil:

1. **Fade to opaque black** (`LoadingScreen.fade_in`) — a top-CanvasLayer veil. A final
   guaranteed-opaque frame renders before step 2. (If the veil is already opaque — see
   `show_opaque` below — the fade is skipped.)
2. **`load_map()`** swaps the map subtree. This is now *light*: the infinite map builds only the
   spawn chunk `(0,0)` synchronously (ground underfoot) and submits the rest of the preload ring to
   `JobSystem`'s STREAMING lane; a finite map's `WorldBuilder._build_world` is deferred.
3. **`await_map_ready()`** waits, while the spinner animates, for the new map to be showable:
   finite/procedural maps build deferred **and spread across frames** (yield between phase groups,
   scatter spawn **time-boxed** per frame by `BUILD_SPAWN_BUDGET_MS`) and report through
   `WorldBuilder.is_world_built()`;
   the infinite map streams its spawn ring on the STREAMING lane and reports through
   `ChunkManager.is_preload_ready()` (whole ring finalized + its scatter drained). Reporters are
   resolved fresh from their groups (`world_builder` / `chunk_manager`); a map kind that lacks one
   passes through. Polled, capped at `MAX_BUILD_FRAMES` so a non-reporting build can't strand the veil.
4. **Fade back in** (`LoadingScreen.fade_out`) onto the loaded map.

`freeze_player` disables player input for the duration (so they can't walk or fall through
not-yet-loaded ground behind the black); the Dev Menu's Map Maker travel passes `false` since build
mode manages its own input. A `_transitioning` guard ignores a second transition firing mid-fade
(e.g. straddling two portals). **`LoadingScreen`** (`ff27/scripts/loading_screen.gd`, `class_name`,
`PROCESS_MODE_ALWAYS` on layer 128 above the HUD and pause menu) is built once on the shell by
`OverworldController` and reached via `LoadingScreen.instance`; the overworld controller swallows
Esc / the I-hotkey while `is_active()`.

**Boot from the main menu** raises the veil to fully opaque *instantly* — `LoadingScreen.show_opaque`
called in `OverworldController._ready` before the first frame draws — so the scene's shipped map
never flashes behind a fading-in veil. `_apply_boot_params` then either swaps (`transition_to`),
restores a save (`_load_save_veiled`), or — when the menu asked for the map already shipped (e.g.
"Enter the Overworld" → festival) — holds the veil via `_lower_boot_veil` until that map's build
finishes, then fades out. Every boot branch ends with the veil down, so it can't be left stuck.

The same veil wraps the **Continue / auto-load** flow (`_load_save_veiled`): `FF27SaveManager.load_game`
parses synchronously but defers the map swap + state restore to `_apply_scene_state`, whose
`_ensure_map` does the raw `load_map()` then `await router.await_map_ready()` (so a finite *or*
infinite saved map's world is fully built before world-object state is restored), then emits
`scene_state_applied` — the veil holds until then. Consumers of `transition_to`: the blue Portal,
the menu boot, the Map Maker. `load_map()` stays the raw swap for callers that sequence the readiness
wait themselves (`_ensure_map`).

### Portal (test harness for the swap)

`scenes/portal.tscn` / `portal.gd` (`class_name Portal`) is a circular walk-through gateway: a
vertical glowing torus ring + spinning membrane over an `Area3D` trigger (`collision_mask = 1`,
catching the player). On entry it defers `MapRouter.transition_to(target_map_id, target_spawn)`
(deferred so it doesn't free its own map mid-signal; veiled so the destination's load reads as
LOADING, not a crash — see "Loading veil" above); an `arm_delay` stops a freshly-arrived
player bouncing straight back. A round trip ships in-game: the festival map holds a portal to
`plaza`, and `scenes/maps/map_plaza.tscn` (`plaza_map.gd`, `class_name PlazaMap`) is a second
map that reuses the same terrain/world-builder but supplies a **code-built recoloured
`MapDefinition`** (teal ground) so the swap is unmistakable, with a portal back to `festival`.
Walk through a ring to swap; the HUD, compass, day/night, and player controller stay synced.

A **red variant** (`scenes/portal_red.tscn`, registry id `portal_red`) sets `Portal.intra_map`:
instead of routing to another map it **teleports the player to `target_spawn` on the current
map** (`OverworldMap.get_spawn`, so it accepts authored SpawnPoints children and hand-placed
SpawnMarkers; empty = the default spawn) — no reload, no map swap. In build mode the red
portal's destination chooser lists only this map's spawn points.

### Island Map (generated island test)

The title screen's **Island Map Test** button (left column, sharing the procedural/infinite
**Seed** field) boots a generated island: `MainMenu` sets `OverworldBootParams.initial_map_id =
ProceduralMapRegistry.make_island_id(seed)` (id `island_<seed>`), which `MapRouter` resolves to
`scenes/maps/map_island.tscn` (`IslandMap`). It rides the **finite-map pipeline** end to end —
exactly like the procedural overworld — so it inherits the persistent shell's player, HUD,
day/night cycle and depth fog with no extra wiring.

- **The data.** `IslandMapGenerator` (`scripts/procgen/island_map_generator.gd`, static, pure-from-seed
  like `MapGenerator`) produces the `MapDefinition` (a flat sandy fallback cell grid) and the
  `BuildLayout`. The layout bakes the whole island into per-vertex arrays — `terrain_offsets` (the
  shape), `terrain_paint_colors` (ground), `vegetation_mask` (where palms/shrubs grow), and crucially
  the **`territory_mask`** (the biome per vertex). `ProceduralMapRegistry.is_procedural_id` now
  returns true for the island, so `BuildModeController._restore_layout` applies that layout (including
  the territory mask) before the world builds — and `ZoneData.territory_at`, hence fog, water and the
  vegetation scatter, all follow the painted biomes rather than the 3×3 cell bilinear.
- **The shape.** One big island sits at the world centre (`(WORLD_SIZE/2, -WORLD_SIZE/2)`) in a square
  sea. A radial profile drops the land through a **beach ramp** to the waterline (sea level `y = 0`)
  and on to the ocean floor; a low-frequency noise warps the coastline so it isn't a circle. Four
  quadrant features deform the interior, each localised to its quadrant centroid (so they blend
  smoothly and never disturb the beach ring): a **Volcano** cone with a crater, rolling **Hills**, a
  sunken **Lagoon** basin (floods below sea level → turquoise water ringed by beach), and the **Fort**
  cluster. The seed rotates which compass direction each quadrant faces.
- **The biomes** (new `ZoneData.Territory` values `VOLCANO / LAGOON / BEACH / HILLS / DOCKS / FORT`,
  appended so save keys stay stable, and deliberately **kept out of `BiomeData.BIOMES`** so the
  infinite-map roster never selects them): **Beach** wraps the entire perimeter and rings every other
  biome; the **fort sector's** shoreline splits into a smooth **Beach** half and a **Docks** half (the
  port). Water uses new `BiomeData.FESTIVAL_WATER` lines for `OCEAN` + `LAGOON` at `y = 0`, so the
  finite-map water mesh floods the rim and the lagoon. Each island biome's `ZoneProfiles` table holds
  **only palm trees + plain/thorn shrubs** — nothing else scatters on the island.
- **The scene.** `IslandMap._ready` drops a **blue dungeon portal** on each seeded **islet** in the
  surrounding ocean (targets `isldungeon_<seed>_<i>`, a dungeon flavour that returns to the island via
  `DungeonMap`), and `IslandStructures` builds the **stone fort** (curtain walls, corner towers, keep,
  gatehouse) and **wooden dock port** (a **solid, walkable** pier deck on seabed posts, mooring posts)
  from low-poly primitives seated on the generated surface — there are no fort/dock prop assets, so
  they're assembled in code like the dungeon's canyon walls. **Three rideable boats** are moored along
  the pier (see "Rideable boats" below): board one, sail to an islet, disembark and swim the last
  stretch to its portal.

### Rideable boats (the island's three ships)

A **`Boat`** (`ff27/scripts/boat.gd`, `ff27/scenes/npc/boat.tscn`) is the seafaring counterpart of `Horse` — a
water-borne mount. Its hull is one of the **three Empire Icon ship GLBs** (Light Boat / Transport
Ship / War Ship), fitted by `ModelMeshBuilder.build_fitted` and floating at the water line; the three
are moored along the island's dock (`IslandStructures._moor_boat`, configured per ship: model /
length / deck height / draft / name). Like the horse it registers as the player's nearby mount through
its Area3D (`set_nearby_boat`) and shows an `[E] Board <name>` prompt; mount/dismount lives in the
`PlayerController` so one key press can't do both.

Boarding hands the body to a **water-constrained "boat mode"** in the controller
(`_process_boat`) — a third special movement mode beside swim and fly. It sails **camera-relative
across the water surface** at `BOAT_SPEED` (`BOAT_SPRINT_MULT`× while sprinting, stamina-gated),
seats the rider's body on the water at the boat's deck height, and **carries the hull under the
rider** each physics frame (`Boat.set_ridden_transform` self-locks the hull to the live water line).
`_sail_step` keeps the boat over **navigable water** (≥ `BOAT_MIN_DEPTH` deep, via `WaterSurface`), so
it can't beach — it slides along the shore and the rider disembarks (`E`) into the shallows, where the
swim system takes back over. The rider plays the shared **sitting pose** (`_motor.sitting`, reused
from the horse). **Note:** there is no separate ferry/garrison mechanic — a boat carries only the
rider.

### The FQ Meta Layer — Megabuilding Apartment (`fq_apartment`)

The **FestQuest (FQ) meta layer** is the game's highest layer: the cyberpunk future RPG, the
"real world" above the VR RPG games. Its first map is a studio apartment high inside a sci-fi
megabuilding — `scenes/maps/map_fq_apartment.tscn` / `fq_apartment_map.gd`
(`class_name FQApartmentMap`), registered as `&"fq_apartment"` in `MapRouter.map_scenes` and
booted from the title screen's **FestQuest** button (middle column, beneath Credits →
`OverworldBootParams.initial_map_id = &"fq_apartment"`). It is an ordinary `OverworldMap`
riding the persistent shell, so the player controller, HUD, pause menu, day/night cycle and
CyberGIRL-on-**I** all work with zero extra wiring.

- **The room.** Built entirely from primitives in `_ready` (the dungeon / island-structures
  pattern): floor, ceiling, three solid walls each carrying a **closed decorative door** (slab
  + jambs + lintel + a red emissive "locked" indicator), and a fourth wall that opens onto a
  protruding **bay window** (solid sill, corner posts, three mullions, alpha-transparent glass
  panes). Every shell piece and the glass get StaticBody3D box colliders (layer 1), so the
  player can walk, hop on the bed, and lean into the bay — but never leave the room. Exactly
  **two interior light sources**: a warm ceiling lamp and a cool cyan floor lamp by the window,
  both shadowless OmniLights with small emissive fixtures (tagged `ProfilerGroups.LIGHTS`).
- **The city outside.** Primitive-cube towers with emissive window squares, deterministic from
  `CITY_SEED`: ONE MultiMesh of per-instance-coloured `BoxMesh` towers + TWO MultiMeshes of
  emissive `QuadMesh` windows (amber / cyan, capped at `CITY_WINDOW_CAP` each) — the whole
  vista is **3 draw calls**, which is why it skips per-node distance culling (the fog swallows
  the far rows). The map root sits 60 m up (`(-300, 60, 300)` — deliberately off the festival
  zone grid so `ZoneData.territory_at` returns -1 and the shell's biome weather/zone systems
  stay quiet), with tower bases far below, so the view reads as mid-megabuilding.
- **Midnight + the cycle.** `_ready` jumps the shell's `DayNightCycle` to
  `skip_to_phase(&"midnight")`; the cycle keeps running (dawn eventually breaks). The map id is
  NOT a dungeon id, so interior mode stays off and the live sky/cycle shows through the glass.
- **Fog + rain.** `fog_override()` (the island-map hook) forces a dense cool-tinted uniform
  haze (`{tint: (0.7, 0.85, 1.0), density: 2.6}`). Two static `CPUParticles3D` rain sheets hang
  outside the glass (near curtain + wide far sheet over the city), with explicit
  `visibility_aabb`s covering the full fall column (unlike the shell `WeatherSystem`, these
  don't follow the player) — tagged `ProfilerGroups.PARTICLES`.

### The CyberGIRL Games tab (launching the VR RPG layer)

The CyberGIRL's sliding menu gained a fourth panel, **Games**, LEFT of Mini-games (tab order:
Games | Mini-games | Inventory | Controls; the menu still opens on Inventory). It lists the VR
RPG games as `CyberGirlMenuItem` rows whose text thumbnails are the season numbers:

- **The Younger Scrolls** (icon "25") → the festival overworld (`&"festival"`).
- **Vampirates** (icon "26") → the Crimson Cove isles
  (`ProceduralMapRegistry.make_island_id(VAMPIRATES_ISLAND_SEED, &"crimson")`, fixed seed so
  the tab always boots the same isles).

Launching plays the boot animation, writes the target map into the `OverworldBootParams`
mailbox, closes the CyberGIRL, and swaps the root scene to the overworld shell — the exact
MainMenu pattern, NOT `push_layer` (that stays reserved for nested mini-game layers). This
works identically whether the CyberGIRL was opened from the title screen, the FQ apartment, or
inside a VR game already (relaunching just reboots the shell onto the chosen map).

### Legacy script layout

```
ff27/
├── scenes/
│   ├── overworld.tscn          (the shell)
│   └── maps/map_festival.tscn  (a swappable map)
├── scripts/
│   ├── overworld_controller.gd
│   ├── player_controller.gd
│   ├── map_context.gd / map_router.gd / overworld_map.gd / overworld_hud.gd
│   └── terminal.gd
├── types/map_definition.gd
└── assets/
```

## Player Controller

CharacterBody3D. Third-person camera (CameraGimbal → CameraArm → Camera3D). WASD movement relative to camera yaw. Mouse look with pitch clamping. MOVE_SPEED = 4.69, MOUSE_SENSITIVITY = 0.002 (radians per pixel). Input disable/enable via set_input_enabled().

The same controller is reused by every overworld map under the persistent shell, so these
behaviours are identical on the festival, plaza, and infinite maps.

### Vitals: sprint, jump, crouch & casting

The controller spends the `PlayerVitals` pools (the HUD's green stamina / blue magic bars react
automatically through `PlayerVitals.stamina_changed` / `magic_changed`):

- **Sprint drains stamina.** Holding `sprint` while moving spends `SPRINT_STAMINA_DRAIN`/sec on
  foot. When the stamina pool hits empty you drop back to a walk until it regenerates. Riding a
  horse works the same way — a gallop (`MOUNT_SPRINT_MULT`) spends the rider's stamina at
  `MOUNT_SPRINT_STAMINA_DRAIN`/sec and falls back to a canter (`MOUNT_WALK_MULT`) when empty. The
  spend is accumulated (`_spend_sprint_stamina`) so fractional per-frame costs aren't truncated.
- **Jump costs stamina.** A ground jump spends `JUMP_STAMINA_COST`; the jump only fires when the
  pool can afford it (`PlayerVitals.spend_stamina` spends nothing and returns false otherwise).
- **Crouch** (`crouch` action, default Ctrl): squashes the player model to `CROUCH_MODEL_SCALE`
  (half height, dropped by `CROUCH_MODEL_DROP` so the feet stay grounded) and halves move speed
  (`CROUCH_SPEED_MULT`). Crouch always overrides sprint, is on-foot only, and is forced off when
  mounting so the squash never fights the horse-seat model lift.
Spells are cast directly from the equipped hand slots with the mouse (see "Overworld spells" below) —
there is no separate cast keybind.

These actions are rebindable through `KeybindManager` (Movement / World categories).

### Melee combat (left mouse)

The player attacks with the **left mouse button** — a quick **tap** is a fast attack, **holding past
~0.4 s** auto-fires a charged strong attack. Inputs queue into a small buffer (max 3), so rapid clicks
chain into a fast-attack combo, each swing starting once the previous fully completes. The animation
set switches with what's equipped:
**unarmed** plays the Icon Brawl punch clips (alternating Jab → Cross combo, a committed Hook when
charged); with **any weapon equipped** (treated as a sword for now) it plays a chaining **A → B → C
sword combo** (each hit with its own recovery clip; the C finisher hits harder and recovers slower),
with a committed slash when charged. The press also snaps the model to face the camera so the swing
lands where the player is looking; a swing roots movement until it finishes.

**Block (hold right mouse).** Holding RMB raises a guard: the player moves at **half speed** and holds
the **shield-idle** pose (`Idle_Shield_Loop`, via the new `BLOCK_IDLE` clip state — shown while standing,
yielding to the half-speed walk when moving). Block and attack are mutually exclusive (raising the guard
cancels a charge / queued swing; LMB is ignored while guarding). Damage mitigation is a stub —
`PlayerController.is_blocking()` is the hook for the future incoming-damage pipeline. The combo's
A/B/C/recovery clips and the shield idle come from the Quaternius UAL2 pack (`Sword_Regular_*`,
`Idle_Shield_Loop`), resolved per-rig through `HumanoidClipMap`.

**Magic (Mage Staff equipped).** With the `mage_staff` equipped, left-mouse casts instead of swinging
(`OverworldMagic` — `ff27/scripts/overworld_magic.gd`). Press holds a glowing **purple charge orb** at
the casting hand that grows from a small bead to **half the player's height over 2 s**; release fires a
`SpellProjectile` (`ff27/scripts/spell_projectile.gd`) sized + powered by the charge, from the **left
(free) hand** along the camera aim. A quick tap fires a small fast bolt; a full hold fires the big orb.
A **right-click tap cancels** a charge (no projectile). Projectiles fly straight, damage the first thing
with `apply_damage` they touch (4 → 12 by charge), and despawn on any solid hit or after 4 s; a short
post-cast cooldown keeps tap-fire from spamming. The full animation set (UAL1 `Spell_Simple_*`):
**ENTER** wind-up (`SPELL_ENTER`) on press → **held loop** (`SPELL_CHARGE` → `Spell_Simple_Idle_Loop`)
while charging → **shoot** (`CAST` → `Spell_Simple_Shoot`) on release, or **exit** (`SPELL_EXIT`) on the
right-click cancel. The orb and bolt share one glowing-sphere builder (emissive purple mesh + a
short-range point light). Both modules cancel on roll / swim / boat / fly / block / weapon-swap / menu.

### Independent per-hand combat + dual-wield

Combat is resolved **per hand**: the **LEFT mouse button drives the RIGHT hand, the RIGHT mouse button
drives the LEFT hand**, and each hand independently resolves its own mode (melee / ranged / spell / shield-
block) from what it holds. A `HandCombat` inner class in `player_controller.gd` wraps a full set of
melee/magic/ranged FSM instances per hand (`set_hand(name, slots)` scopes each module to that hand's
attachment point + slot list), so any one-handed combination works — e.g. sword-right + spell-left (left
click swings, right click casts), pistol + shield, or dual pistols. Block now requires a **guard** (a shield
in the off hand, or a two-handed melee weapon's parry); a bare / spell / firearm hand no longer blocks — the
right mouse button drives the off hand instead (this fixes the old bug where an off-hand spell couldn't cast
because right-mouse was hardcoded to block). A two-handed weapon (both hands) keeps the legacy right-click
block (melee) / aim-zoom (ranged). One shared upper body → **last-writer-wins** animation (the primary hand
owns the rooting swing clip; the off-hand still hit-scans + deals damage). The `AimCrosshair` shows the right
hand's reticle as the primary + a small secondary glyph for the left hand's mode (`set_modes`).

**Equipping to a hand.** Slots are reinterpreted: `WEAPON` = right-hand held, `OFFHAND` = left-hand held (a
shield OR — with a perk — a weapon), `TWO_HANDED` = a 2H weapon in both hands. `EquipmentMgr.equip_to_hand
(item_id, slot)` places a weapon in a chosen hand, **perk-gated** by the Might dual-wield chain
(`SkillEffects.has_flag(DUAL_WIELD / DUAL_WIELD_2H_MAIN / DUAL_WIELD_2H_OFF)`); a refusal returns false and
the inventory shows a toast. `player_avatar.apply_loadout` mounts a held weapon on the hand its SLOT names
(`EquipmentData.hand_attach_for_slot`), and `EquipmentMgr.deserialize` treats the stored hand slot as
authoritative (so an off-hand weapon survives save/reload). The CyberGIRL inventory offers **Equip Main /
Off Hand** buttons for weapons, and **double-left-click = main hand, double-right-click = off hand** on rows.

The logic lives in **`OverworldMelee`** (`ff27/scripts/overworld_melee.gd`), a child node of the
player created in `_ready` and ticked from `_physics_process` on the grounded path (cancelled when
rolling / swimming / boating / flying or when a menu takes input). It ports Icon Brawl's
**STARTUP → ACTIVE → RECOVERY** frame-data state machine: during the ACTIVE window it sweeps a sphere
in front of the player (`intersect_shape` against the **damageable** physics layer) and calls
`apply_damage(amount, source)` once per swing on anything that overlaps. Weapons have no damage data
yet (`WeaponBlueprint` stats are stubbed), so every weapon deals a flat **5** (fists **3**), doubled
on a charged hit. Clip names resolve per-rig through `HumanoidClipMap` (`PUNCH_JAB`/`PUNCH_CROSS`/
`MELEE_HOOK` / `ATTACK`/`ATTACK_2`), falling back to the generic `ATTACK` on rigs lacking a clip.

The **`apply_damage(amount, source)`** method is the overworld "damageable" seam — any future enemy
implements it and joins the damageable layer to become hittable. **`TargetDummy`**
(`ff27/scripts/target_dummy.gd`) is the first consumer: a white capsule with 20 HP and a
**`WorldHealthBar`** (`shared/3d/world_health_bar.gd`, a camera-facing billboard) that tips over and
despawns at 0 HP. `OverworldController` seeds a few near the player at spawn for practice.
### Overworld spells (Magelight / Heal / Quickstride)

A small utility-magic kit equipped into the hands like weapons and cast with the mouse. The catalogue
is `SpellData` (`ff27/scripts/spell_database.gd`, pure data — id, name, colour, magic cost, duration,
effect): **Magelight** (a floating amber light orb above the player for 60 s that follows them through
dark dungeons — an `OmniLight3D`, shadows off for the iGPU budget), **Heal** (a pulsing green body
glow + 10 HP/sec for 5 s), and **Quickstride** (200% move speed for 30 s). All three are always known
(no ownership cost to equip).

- **Equip seam.** Spells ride the existing `EquipmentMgr` / `EquipmentData` slot system via two new
  hand slots, `SPELL_RIGHT` / `SPELL_LEFT` (appended to `EquipmentData.Slot` so saved loadouts keep
  their meaning). A hand holds a weapon/shield **or** a spell, never both (`SLOT_CONFLICTS` wires the
  spell slot against that hand's `WEAPON` / `OFFHAND` / `TWO_HANDED`). `EquipmentMgr.equip_spell(slot,
  spell_id)` equips into a hand; the other hand is untouched, so a different spell can be **dual-wielded**
  per hand. Serialized in the FF27 save alongside the rest of the loadout (`EquipmentMgr.serialize`;
  spell slots are validated against `SpellData` on load).
- **Visual.** `PlayerAvatar.apply_loadout` mounts a small glowing orb of the spell's colour on the
  hand (resolved from the SLOT via `EquipmentData.spell_attach_for_slot`, since a spell can be in either
  hand). The live player and the CyberGIRL inventory's 3D loadout preview both show it.
- **Casting** (`PlayerController`): **LEFT mouse = right-hand (primary) spell, RIGHT mouse = left-hand
  (off-hand) spell** (gaming convention; only while the mouse is captured, so menu clicks don't cast); the
  Q key is a keyboard alternative for the primary (right-hand) spell.
  Each cast spends the spell's `magic_cost` (fizzles when short), plays the cast gesture, and starts the
  effect. The three effects run on per-frame timers in `_update_spell_effects`: the Magelight orb is
  parented to the body (which never rotates) so it follows the player; Heal accumulates fractional HP and
  pulses an additive-green `material_overlay` over the body meshes; Quickstride multiplies the motor's
  `speed_mult` in `_configure_motor_for_context`. Re-casting refreshes that effect's timer.
- **UI.** The CyberGIRL inventory's **Spells** filter tab (`InventoryPanel`) lists the spells with a
  per-row hand tag; the detail panel shows cost/duration and **Equip Left / Right Hand** buttons (toggle
  to Unequip). The "Worn:" summary under the preview lists equipped spells with their hand.

### Wearable equipment & the player avatar

The humanoid body is built by the shared **`PlayerAvatar`** (`ff27/scripts/player_avatar.gd`,
static builder) rather than inline in the controller, so the live overworld player and the
CyberGIRL inventory's 3D preview render the exact same model. `PlayerAvatar.build_humanoid()`
builds the body/head/arms plus six named attachment-point nodes (`RightHand`, `LeftHand`, `Head`,
`Chest`, `Neck`, `Back`); `apply_loadout(model_root, equipped)` (re)builds the low-poly equipment
meshes mounted on those points.

- **`EquipmentData`** (`ff27/scripts/equipment_database.gd`) is the pure-data catalogue mapping each
  wearable `item_id` → slot (`WEAPON`/`OFFHAND`/`HELMET`/`ARMOR`/`AMULET`/`QUIVER`) + attachment
  point. Seven pieces ship: **sword** and **hunting bow** (right hand, shared WEAPON slot — one or
  the other), **shield** (left hand), **helmet** (head), **leather armor** (chest), **Mara's
  amulet** (a blue necklace at the neck), and **arrow quiver** (back). Each also exists in
  `ItemDatabase` — weapons (incl. the Mage Staff / held spell-foci) under `Category.WEAPON`, worn
  gear (shields, armour, amulets, quivers, outfits) under `Category.ARMOR` — so it lists/buys/sells
  like any item. Weapons additionally carry a `weapon_class` (Melee / Ranged / Spell, resolved by
  `ItemDatabase.weapon_class_of()`) that the inventory panel exposes as filter sub-tabs.
- **`EquipmentMgr`** (autoload, `autoloads/equipment_manager.gd`) holds the equipped state — one
  item per slot — and emits `loadout_changed`. The live `PlayerController` and the inventory preview
  both listen and re-skin their avatars, so equipping in the menu updates the character in the world.
  Visual-only for now (no stats yet). Serialized into the FF27 save by `FF27SaveManager`
  (`save_data["equipment"]`).
- **GLB gear models.** An `EquipmentData` entry may carry a `model` (a GLB under
  `ff27/assets/gear/`) plus optional `model_height`/`model_size` (auto-fit via `ModelMeshBuilder`)
  and `model_pos`/`model_rot` grip offsets. `PlayerAvatar._build_equipment_visual()` loads + fits the
  GLB when present and **falls back to the procedural primitive builder** when the entry has no model
  or the GLB can't load. Mapped: sword→`Sword.glb`, hunting bow→`Wooden Bow.glb`, shield→`Shield
  Round.glb`, leather armor→`Armor Leather.glb`, Mara's amulet→`Necklace.glb`. **Gap:** there is no
  helmet or quiver GLB in the asset set, so those two keep their procedural meshes. The grip offsets
  are conservative starting values and still want a per-rig tune.

### Character selection (Character Creator)

The body the player walks around as is chosen on the **main menu → "Character Creator"**
(`ff27/scenes/character_creator.tscn`, `character_creator.gd`, `class_name CharacterCreator`). The
screen is **split into two equal panels**:

- **Left — the preview.** A **3D preview** (a SubViewport, same pattern as the inventory loadout
  preview) that **starts facing the character** — no auto-turntable; the player rotates the model
  manually with **Q / E**, **scrolls to zoom smoothly** (a continuous full-body↔face zoom eased in
  `_process`, no locked stops), and **left-drags to make the character look around** (a `HumanoidIK`
  head look-at follows a draggable target; the gaze eases back to a **slightly-downward resting look** on
  release — a relaxed gaze, not angled up at the player). The character name sits above it with ◀ / ▶ to
  switch between the playable
  characters (the two Universal Base characters), and a **small "Animation" dropdown** sits beneath
  it listing **every clip the character's rig can play** (its own + the merged Universal Animation
  Library packs); picking one previews it on the model via `HumanoidAnimator.play_named`, with
  one-shots re-issued on `animation_finished` so they loop for study. **PageUp / PageDown step that
  dropdown** (wrapping) and play the clip, so you can flip through animations without opening it. The
  dropdown disables (and shows "No animations") when the body can't animate (e.g. a character whose
  GLB isn't present yet).
- **Right — two tabs.** **Appearance** holds the hairstyle / eyebrow cyclers and the three colour
  axes (hair / eyes / skin); each colour axis has a **palette cycler AND a `ColorPickerButton`** whose
  popup carries a **hex field**, so the player can pick any colour, not just a preset (stepping a
  preset clears the custom override; the swatch sets it). **Clothing** lists **every equipable gear
  piece** (`EquipmentData.all_ids()`) grouped by body slot — equipping one shows it **worn on the live
  preview** (`PlayerAvatar.apply_loadout`) so you can see how it looks; one piece per slot, with a
  "None" toggle to clear it.

**Select** commits the chosen character, its cosmetics (incl. custom colours) and the worn loadout
(pushed to `EquipmentMgr` — visual-only, no inventory cost); **Back** discards. The inventory loadout
preview shares the same preview pattern: manually rotated with Q / E, with the same scroll-wheel zoom
when hovering it.

- **`CharacterRoster`** (`ff27/scripts/character_roster.gd`, pure data) is the catalogue of ten
  characters. Each entry's `file` key names its GLB (free-form, e.g. `Sci Fi Character.glb`) under
  `CharacterRoster.CHARACTER_DIR` = **`res://ff27/assets/characters/`** (a dedicated folder so
  character models are kept apart from prop/scenery art — see the README there). Optional per-entry
  `scale` / `y_offset` / `yaw_deg` keys (defaults: 1.0 / -0.9 / 0.0) place the GLB on the player
  capsule (a feet-at-origin model is dropped by the foot offset, facing -Z like the humanoid).
- **`PlayerCharacter`** (autoload, `autoloads/player_character.gd`) holds the current selection and
  persists it to `user://settings/character.json` (a global device preference, mirroring
  `VideoSettings` / `KeybindManager` — the choice is made before any save is loaded and applies to
  every overworld scene). It emits `selection_changed`.
- **`PlayerAvatar.build_player(model_root)`** is the single build entry point both the live
  `PlayerController` (its `PlayerModel`) and the CyberGIRL inventory preview use, so they render the
  same character. It instances the selected character's GLB when the file is present, and falls back
  to the procedural humanoid otherwise — so the feature works before any GLB is dropped in and
  degrades gracefully if one is missing. `build_entry(model_root, entry)` builds a specific roster
  entry (the Character Creator's highlighted-but-not-saved preview). The live player also rebuilds
  its body on `PlayerCharacter.selection_changed`.
- A GLB character gets bone-followed attachment points (the same six names) built on its skeleton by
  `HumanoidAttachments.build_mount_points(skeleton, model_root)`, so `apply_loadout` skins worn gear
  on the real animated characters too. Each mount resolves its bone by name across the Quaternius,
  UE-Mannequin (Universal Base: `hand_l/r`, `neck_01`, `spine_0n`) and Mixamo rigs, and is **aligned
  to model space** by cancelling its bone's rest orientation — so the helmet faces front, the quiver
  sits on the back and the amulet hangs at the neck on any rig (the per-item grip/scale offsets are
  still conservative starting values pending an editor tune).

### Swimming & water

The player wades and swims through surface water. `WaterSurface` (`ff27/scripts/water_surface.gd`)
is the single source of truth for "is there water here, and at what height?" — a pure query on
world (x, z) and the active map's terrain that returns the same surface Y the water meshes are
drawn at, so swimming lines up with what's rendered:
- **Infinite map**: the painted biome's `BiomeData.water_level` × `BiomeMap.active_base_scale()`.
- **Finite festival map**: `BiomeData.festival_water_level` (the festival terrain lives in a
  different `HEIGHT_SCALE`'d vertical space, so it carries its own calibrated water line — only
  the Bog floods today). `WorldBuilder._build_water()` lays the festival water mesh (under the
  `TerrainGenerator`, so it's non-deletable terrain dressing) using the shared `WaterSurface`
  material — the finite-map counterpart of `ChunkManager`'s per-chunk water build.

Each physics frame `PlayerController._evaluate_water()` samples the surface and the ground under
the player and classifies the contact by the water-column depth (surface − ground):
- **Wading** (feet submerged, but shallow enough to stand with head above water): normal grounded
  walk at `WADE_SPEED_MULT` (½ speed).
- **Swimming** (column ≥ `SWIM_STAND_DEPTH` ≈ standing height, body at/below the surface):
  `_process_swim()` takes over (like build fly mode) — buoyant full-3D, camera-relative movement
  in any direction at `SWIM_SPEED`; an idle/level swimmer floats up and rests at the surface
  (head above water, breathing), Jump boosts upward to surface or climb out, and looking down
  dives under.
- **Drowning**: while the head is actually below the surface, a per-second drain spends
  `PlayerVitals` stamina, then — once stamina is empty — chips at health. Regen is paused while
  underwater (`PlayerVitals.set_regen_suppressed`) so the drain isn't cancelled by the steady
  refill. Surfacing resumes regen. The HUD's stamina/health bars react automatically.

Skipped while mounted (the horse fords the water), in build/fly mode, and when a menu owns input.

### Camera Modes (V hotkey)

Three camera modes form a playlist cycled with **V** (`toggle_camera_mode` input action): **Orbit → RTS → Birds-eye → Orbit**.

- **Orbit** (default): the third-person hybrid camera described above — free mouse-look with pitch clamping, scroll-zoom, and auto-center after sustained steady movement. The orbit pivot sits at **eye level** (`CAMERA_HEIGHT` above the body centre, ≈ the standing character's eyes — not above the head) and the camera is pushed **to the player's right** (`CAMERA_SHOULDER_OFFSET` on its local X) for an over-the-shoulder framing, so rotating round to the front at full zoom gives a face close-up. The shoulder offset rides the camera's local X (only the local Z / distance is zoom-animated), so it stays "to the right" as the rig orbits.
- **RTS / isometric**: a fixed overhead angle (`RTS_PITCH = -45°`) pulled wide (`RTS_DISTANCE = 24m` on entry), like a standard real-time-strategy view. Mouse-look (yaw + pitch) is suspended so the camera stays level and pans with the player; scroll-zoom still works, multiplicatively (`RTS_ZOOM_FACTOR`) against its own wide clamps (`RTS_DISTANCE_MIN = 1m` … `RTS_DISTANCE_MAX = 600m`) so the view reaches both a tight close-up and a most-of-the-map survey. Auto-center is disabled.
- **Birds-eye (full map)**: a map-locked, straight-down (`BIRDS_EYE_PITCH = -90°`) **orthographic** camera for large-scale terraforming. Unlike the two follow-cam modes it does **not** follow the player — `_apply_birds_eye_camera` (run each physics frame) parks it `BIRDS_EYE_ALTITUDE` (1000m) above the centre of the world and sets the orthographic span so the entire terrain is framed at once (`BIRDS_EYE_SIZE_FULL = TerrainGenerator.WORLD_SIZE × 1.15`). The straight-down ortho projection makes the build cursor's downward ray map 1:1 onto world X/Z, so build-mode sculpting reaches anywhere on the map without flying around. Scroll-zoom tightens/widens the span multiplicatively (`BIRDS_EYE_ZOOM_FACTOR`, clamped `BIRDS_EYE_SIZE_MIN = 10`..`BIRDS_EYE_SIZE_FULL`) — close enough to inspect single props; mouse-look is suspended. The player can still walk/fly underneath the locked view.

The **camera_rotate_left** / **camera_rotate_right** actions orbit the camera left / right around the player at a steady rate while held (`_apply_keyboard_camera_rotation`, `CAMERA_KEY_ROTATE_SPEED` rad/sec) — a keyboard alternative to mouse-look that works in the orbit and RTS views (it is the only way to turn the otherwise mouse-look-suppressed RTS camera; the map-locked birds-eye view ignores it). They **ship unbound**: the old hard-wired **Q/E** collided with Interact (E) and the CyberGIRL tab keys (Q/E), so the player opts in by binding them in the pause menu's Controls panel (see below). A left-rotate matches a left-drag (increasing gimbal yaw), a right-rotate a right-drag; a keyboard turn defers auto-center just as mouse-look does. Build mode is excluded (it runs its own MIDDLE-drag look and reserves keys for fly controls).

Cycling snaps to the next mode. ORBIT⇄RTS share the follow-cam rig and their pitch/zoom transitions are smoothed by the lerps in `_physics_process`; entering BIRDS_EYE switches the camera to orthographic, and leaving it (back to ORBIT) restores perspective and reseats the camera on the rig at the exact orbit angle and zoom the player last had (saved when ORBIT was left). The active mode (and `_birds_eye_size`) persists through save/load via `get_camera_state()` / `set_camera_state()` (`"mode"` / `"birds_eye_size"` keys), which also restores the matching projection.

## Pause Menu & Controls (Esc)

**Escape** opens the overworld pause menu (`OverworldPauseMenu`, hosted on the `OverworldController`'s `PauseLayer` CanvasLayer at `PROCESS_MODE_ALWAYS` so it runs while the tree is paused). It is the shared gold-framed MenuStyle popup over a dimmed catcher, offering **Resume**, **Controls**, **Video**, **Performance**, and **Quit to Desktop**. Resume (button or Esc) unpauses and restores the captured cursor; Quit raises the `StyledConfirmDialog` confirmation (`OverworldController._on_pause_quit_requested`) before `get_tree().quit()`, auto-saving first. While that confirmation is up the pause menu's `input_blocked` flag stops it from also acting on Esc, so the key dismisses only the dialog. (CyberGIRL and build mode swallow Esc themselves, so the controller's `_input` only opens the pause menu when neither owns input and the game isn't already paused.)

### Remappable key bindings

The overworld's player-facing input actions are seeded and made rebindable by the **`KeybindManager`** autoload (`autoloads/keybind_manager.gd`), registered right after `Constants` so every action exists before the overworld scene's `_ready`. `KeybindManager.ACTIONS` is the authored list (id, label, category, default keycode); on startup it seeds the defaults into the `InputMap`, then overlays per-user overrides loaded from `user://settings/keybinds.json` (`{ "<action>": <keycode> }`, `0` = Unbound). Bindings are stored **globally** (a device preference), not per profile, so they survive profile switches and a fresh first-run.

The managed actions are **Movement** (`move_forward` W, `move_backward` S, `move_left` A, `move_right` D, `sprint` Shift, `jump` Space, `crouch` Ctrl), **Camera** (`toggle_camera_mode` V, `camera_rotate_left` / `camera_rotate_right` — both **Unbound** by default), **World** (`interact` E, `open_inventory` I), and **Build Mode** (`build_fly_toggle` Space, `fly_up` R, `fly_down` F). The `PlayerController` reads every one of these through `Input.is_action_pressed(...)` (the old hard-coded `KEY_W`/`KEY_SHIFT`/`KEY_Q`/`KEY_E`/… checks were removed so a rebind actually takes effect); arrow-key movement remains wired as a fixed secondary via Godot's built-in `ui_*` actions.

The **Controls** sub-screen (`OverworldControlsPanel`) lists every action grouped by category with a button showing its current key. Clicking a button enters "listening" mode and the next key press commits the rebind (Esc cancels). One key per action: if the chosen key already belongs to another managed action, `KeybindManager.rebind` **unbinds that other action first** (no double-assignment; the displaced row updates to "Unbound" via the `binding_changed` signal and a status note appears). "Reset to Defaults" restores the whole list. All edits go through `KeybindManager`, which re-applies the `InputMap` and re-saves on every change.

### Video panel

The **Video** sub-screen (`OverworldVideoPanel`) is a view/editor over the **`VideoSettings`**
autoload (`autoloads/video_settings.gd`), which persists graphics options to
`user://settings/video.json` (mirroring `KeybindManager`; stored globally, not per profile). Each
row click cycles the setting; "Reset to Defaults" and "Back" footer. Settings + their effects:

- **Resolution** / **Fullscreen** — applied straight to the `DisplayServer` (windowed resolution
  presets; fullscreen ignores the preset). No-op on a headless driver.
- **Render Distance** (1–5 chunks) — the infinite map's chunk load-ring radius; the scatter cull
  range scales off it (`VideoSettings.cull_range`) so the cull boundary stays inside the loaded ring
  and the pop hides in the fog. Read live by `ChunkManager`.
- **Chunk Preload** (0–4 rings) — how many chunk rings build synchronously in `ChunkManager._ready`
  (an optimization-testing knob). These rings are built on the main thread *before* the background
  generation worker starts, which also warms the procgen caches the worker then reads lock-free.
- **Clouds** / **Weather** — toggle `SkyClouds` / `WeatherSystem` live (they connect to
  `VideoSettings.changed`).
- **Volumetric Clouds** (On / Off) — **opt-in, high-perf**. Off keeps the low-poly `SkyClouds`
  puffs; On stands those down and lets `overworld_sky.gdshader` draw layered fbm cloud cover
  (chunky low cumulus + wispy high stratus) for tropical ocean skies. Gated behind a uniform +
  the radiance pass so it costs nothing when off (doesn't count against the GPU budget). Driven by
  `DayNightCycle` (`cloud_amount`).
- **Volumetric Fog** (On / Off) — **opt-in, high-perf**. A stylized *horizon haze*, not Godot's
  volumetric fog (unsupported on the Compatibility renderer): `DayNightCycle` thickens the depth
  fog (`FOG_HAZE_DENSITY_MULT`) so the distant ocean fades out, and the sky shader draws a matching
  low-sky haze band (`haze_strength`/`haze_color`), so the sea and sky blur together at the ocean
  horizon. Off by default; costs nothing when off.
- **Shadow Quality** (Off / Low / High) — the sun `DirectionalLight3D`'s shadow (split count +
  max distance + blur). **Off by default** — the performance budget keeps sun shadows disabled
  until the player opts in here. Driven by `DayNightCycle`.
- **Object Shadows** (On / Off) — the "simple shadows on objects" experiment: whether the
  scattered/streamed content meshes cast shadows. `DayNightCycle` walks the content groups to apply
  a toggle; new streamed content reads the setting at spawn (`ChunkManager` / `WorldBuilder`).

Consumers connect to `VideoSettings.changed(key)` and pull the typed getters; nothing else writes
these settings. The window/resolution settings have no per-scene consumer, so `VideoSettings`
applies them itself.

### Day/night sky (`DayNightCycle` + `overworld_sky.gdshader`)

`DayNightCycle` interpolates four `PHASES` keyframes (night / dawn / day / dusk) across the cycle,
rotating the single sun `DirectionalLight3D` and repainting the `WorldEnvironment`. The shell's sky
is a **custom Sky shader** (`ff27/shaders/overworld_sky.gdshader`) rather than a
`ProceduralSkyMaterial`, so the sun and moon are actually visible in the sky:

- **Sun & moon discs.** The shader draws a glowing sun disc exactly where the light points
  (`sun_direction` = the light's +Z basis, the direction the light comes *from*) and a full-moon
  disc on the opposite side (`-sun_direction`), so both are clearly visible where the light source
  sits. `DayNightCycle._update_sky` feeds the directions + the phase's `sun_color` each frame.
- **Stars.** A sparse hash-cell star field fades in at night (`star_intensity`, driven by the sun's
  elevation) and out by day.
- **Brightness curve.** Each phase carries an `exposure` value that drives `tonemap_exposure` — 1.0
  at noon, ~0.8 at dawn/dusk, ~0.55 at night — so the world is brightest at midday and darkest (but
  not dungeon-black) at night. Night also uses darker sky/ambient/fog keyframes so it reads as
  "harder to see." (Interior/dungeon mode resets exposure to 1.0; torches light the space.)
- **The two opt-in layers** (Volumetric Clouds / Volumetric Fog) are Video toggles, described above,
  driven through the same `_update_sky` uniforms. A per-map `ProceduralSkyMaterial` (if a map ever
  ships its own environment) still gets its two gradient colours via the same method's fallback.

The shader keeps the base look cheap: stars, clouds, and the haze band are each gated behind a
uniform *and* skipped in the radiance (cubemap) pass, and the `Sky` uses incremental radiance, so
only the two opt-in toggles add cost.

### Performance panel

The **Performance** sub-screen (`OverworldPerformancePanel` + `SceneCostProfiler`,
`ff27/scripts/`) is the in-game profiler — the tool scene-content PRs are measured with
(see CLAUDE.md "Scene Efficiency Standards"). The game keeps **rendering** while the tree
is paused, so every number is live for the scene behind the menu. Three sections:

- **Live stats** (refreshed at 4 Hz): FPS, frame time, the viewport's **measured GPU and
  CPU render time** (`RenderingServer.viewport_set_measure_render_time` — switched on
  while the panel is open, off again on close), process/physics time, draw calls,
  primitives, objects drawn, video/texture/buffer memory, and scene-tree node count. On
  GL drivers without GPU timer queries the GPU time reads 0 and shows "n/a".
- **Measure Scene Costs** — Godot has no per-object GPU breakdown at runtime, so
  `SceneCostProfiler` attributes cost **by experiment**: it hides one content category at
  a time (the `ProfilerGroups` node groups — vegetation / props / buildings / NPCs /
  terrain, tagged at spawn by `WorldBuilder`, `NPCSpawner`, `TerrainGenerator` — plus
  fog, glow, and sky toggled on the `Environment`), samples the average GPU time over 24
  frames (after 8 warm-up frames), restores the category from an exact snapshot, and
  lists each category's GPU-ms delta against the untouched baseline, ranked with percent
  bars (plus an "Unattributed" remainder). Sampling is paced by
  `RenderingServer.frame_post_draw`, which fires per rendered frame even while the tree
  is paused — and the paused tree is what makes the experiment clean (`DayNightCycle`
  can't fight the fog/glow toggles, physics can't observe hidden colliders). The
  **ranking** is the contract; absolute ms wander with iGPU clocks. Back/Esc are locked
  during a run; results are also dumped to stdout via `DebugLog.perf` (`[PERF]`) for
  pasting into PRs. If the GPU timer reads 0, the run falls back to wall-clock frame time
  (labelled "frame ms" — only meaningful when GPU-bound, since vsync flattens it).
- **Debug draw** (Normal / Overdraw / Wireframe): `Viewport.debug_draw` switches for
  visual diagnosis. These are only partially supported on the Compatibility renderer — an
  unsupported mode is a harmless no-op — and wireframe generation is enabled on panel
  open, so meshes created earlier may need a scene reload to show. Closing the panel
  always resets the mode.

## Dev Menu (B hotkey)

`BuildModeController` is the **Dev Menu** — an in-world editor toggled with **B**. (Renamed from "Build Menu" in the UI only: every internal identifier, meta key and save path keeps its `build_*` name, since those are save keys.) The mouse is freed; **Tab** opens/closes the asset palette, left-click acts on the world. (Tab replaced the old right-click palette toggle so the sculpt tool's right-click can lower terrain — see below.) A translucent ghost previews placement. Placements are persisted by "Save to Core": in the editor it authors the committable `res://ff27/data/build_layout.tres` (`BuildLayout` resource); at runtime it writes `user://build_mode_layout.json`. The user layout overrides the authored baseline on startup.

### Placement scale ( [ / ] )

While a placeable asset (prop or NPC) is selected, **[** shrinks and **]** grows the object about to be placed, so the same prop can be dropped in bigger or smaller variations. The scale is a uniform multiplier on the asset's catalogue base size (`SceneAssetRegistry` `scale`), held in `_place_scale` and clamped to 0.25×–4× with multiplicative steps. The ghost rescales live and the multiplier is stamped on each placement (`SCALE_META`), so it round-trips through "Save to Core" — `BuildPlacement.scale_mult` in the `.tres`, a `"scale"` field in the user JSON.

### Camera look & fly mode (build-mode movement)

Build mode no longer locks the view to a fixed angle. Because the cursor is freed for placement, the normal raw-motion free-look is suppressed and instead the camera is orbited by **dragging with the MIDDLE mouse button** (left/right stay free for the build tools). **Space** toggles a gravity-free **fly mode** (`PlayerController._fly_mode`): the body stops obeying gravity and floor-snap, and movement becomes full 3D — WASD follows the camera's full forward (so looking up/down flies up/down), **R** rises, **F** descends, Shift sprints (R/F are used rather than the usual E/Q so flight never collides with E = "interact"). Leaving build mode always drops fly mode and restores ground physics. (Both are handled in `PlayerController._handle_build_input`.)

### Ground-pinning on slopes & after terrain edits

Placed objects are seated by `_anchor_to_ground`, which samples the terrain height across the object's whole footprint (a `FOOTPRINT_SAMPLES`² grid, via `TerrainGenerator.get_height_at`) and rests the object's bottom on the **highest** sampled height. This models a body settling under **gravity** that is also **buoyed** out of the ground: the highest point under the footprint is the first surface a falling object contacts (so a floating object is pulled down onto the ground) and is the point that must clear the surface for nothing to stay buried (so a submerged object is lifted back to the surface). Seating at the *lowest* point instead — the previous behaviour — let raised terrain bulge up through the object so it read as submerged, and left it floating over dug-out hollows; the highest-point rule fixes both. `get_height_at` bilinearly samples the *deformed* vertex grid (base elevation + live sculpt offsets), i.e. the exact surface that is drawn. After any sculpt/flatten edit the controller calls `_reanchor_all_placements(center, radius)` so every object over the edited patch re-settles onto the reshaped ground instead of clipping into it or floating. This covers **both** hand-placed build-mode objects (children of `_spawn_root`, stamped `ASSET_ID_META`) **and** the procedurally built default scenery (children of `WorldBuilder`, stamped `WORLD_OBJECT_ID_META` — trees, rocks, buildings, NPCs, terminals, …), so the default world reacts to terrain edits exactly like hand-placed props. Re-anchoring is culled to objects whose footprint overlaps the brush (an axis-aligned `center ± (radius + footprint half-extent)` test, exact for the flatten square and generous for the sculpt circle), so untouched parts of the map never shift and the cost stays bounded regardless of object count. Assets can declare a `pin_offset` in the registry — how far they sink BELOW their computed seat (stamped as `PIN_OFFSET_META`, applied in both anchor chokepoints so sculpt re-anchoring keeps the sink). The portals carry 1.0 so their ring's lower arc buries and the membrane reaches the ground — nothing can walk underneath them any more; layouts saved before the offset existed re-anchor their pinned placements once on restore.

### Palette tabs (Objects / Terrain / Harvest / NPCs / Creatures / Travel / Zone / Performance)

The Tab-toggled palette is a `TabContainer`. Every asset cell still binds a single global index into `BuildModeController.ASSETS`, so selection, placement and serialisation are unchanged — the only thing the `category` field decides is which tab a cell lives under (a missing category defaults to **Objects**). Palette controls are focus-less so the **Tab** key is never swallowed by UI focus navigation and always toggles the palette.

- **Objects** — the props, sectioned by the registry's presentational `subtype` field: **Decorations** (barrel, bench, lantern post, …; the default), **Vegetation** (all the plants), and **Stone** (the rock).
- **Terrain** — the Terrain Sculpt, Plane Normalizer, Smooth and Delete tools (`"category": &"terrain"`), plus dedicated **Ground Paint**, **Vegetation**, **Paths**, and **Zones** sections (see below); a cell files under Vegetation when `_is_vegetation`, Paths when `_is_path`, Zones when `_is_zone`, Ground Paint when `_is_paint`, otherwise under Sculpt Tools.
- **Harvest** — the axe and pickaxe (`"category": &"harvest_tab"`; moved out of Terrain).
- **NPCs** — one spawnable villager per guild (entries tagged `"category": &"npc"`), all sharing `npc.tscn` and differing only by guild colour and bark lines.
- **Creatures** — the six animated GLB animals (entries tagged `"category": &"creature"`): **Deer / Fox / Stag / Wolf** (`creature.tscn` → `Creature`) and **Horse (White) / Horse (Brown)** (`horse.tscn` → `Horse`). Like NPCs they keep their script on placement, so a placed creature wanders + animates (Idle / Walk / Gallop) where it lands; its GLB is dressed on through the `"model"` seam so the palette thumbnail, ghost and placement all show + animate the same art.
- **Travel** — the portals and spawn markers (`"category": &"functional"`).
- **Zone** — the zone editor (`ZoneTabPanel`): per-territory fog tint + density scale, the editable 9-layer vegetation tables (species / weight / density / cluster sliders), a **structures table** (the biome's landmark buildings + weights — what the infinite map spawns at road waypoints in this biome), the zone border painter trigger, and a deterministic "Regenerate vegetation" button. Edits live in `ZoneProfiles` and persist through Save to Core.
- **Performance** — debug-draw toggles (Normal / Overdraw / Wireframe; deliberately NOT reset when dev mode closes, so the modes can be inspected during play), a live FPS readout, and the switch for the always-on **PerfHud** overlay (top-right: FPS, frame/GPU/CPU times, draw calls, primitives, objects, video memory, node count at 4 Hz). The pause menu's Performance panel remains the full profiler (Measure Scene Costs).

### NPC spawning

NPCs are placed exactly like props — translucent blue ghost at the cursor, left-click to commit, Delete tool removes them with the same red highlight — with one difference: instead of stripping the script to decor, a placed NPC **keeps its `NPCInteractable` script**. `_configure_npc()` assigns `npc_id` / `npc_name` / `guild` / `barks` *before* the node enters the tree, so `NPCInteractable._ready()` tints it to its guild and wires up its cycling barks; the result is a real, talk-to-able villager. Palette thumbnails are guild-tinted manually (`_tint_npc_thumbnail`) since the colouring script is stripped for the preview viewport. NPCs are serialised through the same `build_asset_id` layout pipeline as props and re-configured from their catalogue entry on restore.

### Terrain Sculpt tool

The palette's **Terrain** tab includes a **Terrain Sculpt** tool (shown as a plain sphere icon). It carries no scene — instead of spawning a prop it deforms the terrain mesh under the cursor (Valheim-style):

- **Hold Left** raises the ground; **Hold Right** carves it down. Sculpting runs continuously from `_process` while the button is held.
- **Scroll wheel** scales the brush radius (`_brush_radius`, world units); a translucent dome ghost previews the footprint.
- `TerrainGenerator.sculpt(center, radius, delta)` applies a smoothstep falloff to per-vertex `_height_offsets`, then `_rebuild_surface()` re-commits the `SurfaceTool` mesh **and** its trimesh collision from the same data, so collision never drifts.
- Deformation persists through the same build-layout pipeline: `BuildLayout.terrain_offsets` / `terrain_resolution` in the `.tres`, or a `"terrain"` block (`resolution` + flat `offsets`) in the user JSON. Restored via `TerrainGenerator.apply_height_offsets()`, which rejects data that doesn't match the current grid resolution.

### Plane Normalizer tool

The **Terrain** tab also includes a **Plane Normalizer** (shown as a flat green square slab icon) — a leveling brush that flattens the terrain across a flat *square* footprint rather than a round dome:

- **Hold Left** eases every terrain vertex inside the square toward the surface height under the cursor, converging the patch to a flat pad (held over ~0.5s). Driven continuously from `_process`.
- **Scroll wheel** scales the square's half-width (shares `_brush_radius` with the sculpt brush); a thin flat slab ghost previews the square footprint.
- `TerrainGenerator.flatten(center, half_extent, target_y, strength)` lerps each in-square vertex's `_height_offsets` toward the offset that lands it on `target_y` (hard square, no falloff), then rebuilds mesh + collision. It shares the same `SCULPT_OFFSET_LIMIT` clamp and persists through the same `terrain_offsets` pipeline as the sculpt tool.

### Ground Paint tool

The **Terrain** tab's **Ground Paint** section holds one swatch per ground colour. Like the brush tools they carry no scene — instead of spawning a prop they recolour the terrain's per-vertex colours under the cursor (the toon terrain material draws `use_vertex_color`):

- Five starter swatches ship in `SceneAssetRegistry` (`"tool": TOOL_PAINT`, each with a `paint_color`): **Sand** (tan), **Grass** (green), **Dirt** (brown), **Stone** (grey), **Snow** (white). Adding a colour is one new `ASSETS` entry.
- **Hold Left** paints; the brush eases every vertex in range toward the swatch colour, converging the patch to it as the button is held. Driven continuously from `_process`.
- **Scroll wheel** scales the brush radius (shares `_brush_radius` with the sculpt/flatten brushes); the dome ghost previews the footprint and is tinted with the active swatch colour so the ground colour about to be applied is obvious. Palette thumbnails are flat tiles in the swatch colour.
- `TerrainGenerator.paint(center, radius, color, strength)` applies a smoothstep falloff (full at centre, easing to the rim) times a 0–1 per-call blend weight, lerping each in-range vertex colour toward `color`, then rebuilds the surface. It touches colour only — heights (and therefore placement anchoring) are untouched.
- Painting persists through the same build-layout pipeline, stored independently of the sculpt height offsets: `BuildLayout.terrain_paint_colors` / `terrain_paint_resolution` in the `.tres`, or a `"terrain_paint"` block (`resolution` + a flat r,g,b triple per vertex) in the user JSON. Restored via `TerrainGenerator.apply_vertex_colors()`, which rejects data that doesn't match the current grid resolution.

### Vegetation painter & procedural vegetation

Trees, bushes, berry bushes, flowers, herbs, grass and rocks are **not hand-placed** — they
are generated by `WorldBuilder._build_vegetation()` wherever a per-vertex **vegetation mask**
on the terrain says they may grow, with each spawn's species chosen from the owning
territory's **zone profile** (`ZoneProfiles`, editable in the Dev Menu's Zone tab). This makes
biomes composable: the painted mask defines *where* vegetation grows; the profile's 8-layer
table defines *what* (and how densely / how clustered). The legacy
`ZoneData.VEGETATION_TABLES` constants remain only as the source the profile defaults were
derived from.

- **The 9 layers.** Every territory's profile carries one species table per scatter layer
  (`ZoneProfiles.LAYER_*`): **1 Tall Trees** (drop nut pickups when fully grown), **2 Fruit
  Trees** (short orchard trees harvested like bushes — `[E]` picks apples / frostplums /
  bogfigs / cactus fruit; the axe still chops them for wood), **3 Bushes**,
  **4 Herbs** (`[E]`-picked wintermint / sagebrush / marshroot), **5 Flowers**, **6 Vines**
  (grown ON layer-1–3 plants — see the vine system below), **7 Grass** (tufts picked for
  grain), **8 Fungus** (the mushrooms), and **9 Minerals** (the base rock every biome
  carries plus the biome's ore and gem rocks — see "Biomes, minerals & food" below). Each layer entry is
  `{asset_id, weight, density, cluster}`: weight = share of the layer, density = how much of
  the species grows, cluster (0–1) = how tightly its seeds land (the Zone tab's "Space out ↔
  Cluster" slider). Multiple species can share a layer and **compete** for its local
  capacity — each 16×16-unit bucket holds a capped count per layer
  (`VegetationSuccession.LAYER_BUCKET_CAPS`), so once plain bushes saturate an area, berry
  bushes can't move in there (and vice versa).

- **Palette variants.** Each canopy tree (oak / pine / willow) and each non-berry bush (plain /
  thorn) ships **four** registry entries: the base plus three colour-shifted clones suffixed
  `_verdant` (lusher green), `_shade` (deeper & cooler) and `_amber` (warmer & golden). The
  clones are geometry-identical — only the trunk/foliage `albedo_color` is nudged — so they reuse
  the base meshes and add no new triangle cost. Biome tables mix them so a stand reads as natural
  variation: forest and highlands draw the full set, while sparse biomes (desert, tundra) keep one
  accent variant. Because they share each layer's bucket cap, the variety only diversifies *which*
  species fill the same slots — total plant counts are unchanged.

- **Flowers.** Each territory has one uniquely-coloured signature flower in its vegetation table
  (Frostbloom / Imperial Poppy / Marsh Orchid / Highland Marigold / Crackweed Bloom). Like berry
  bushes they are also registered in `SceneAssetRegistry` so they're hand-placeable, and a
  scattered flower is **harvestable**: its `HarvestableFlower` script grants the matching flower
  material to the inventory on an `[E]` pick, then regrows the blossom after a cooldown (exactly
  as `HarvestableBush` does for berries). Flowers carry no harvest kind, so the axe/pickaxe ignore
  them — they're picked, not chopped.

- **The mask.** `TerrainGenerator` holds a per-vertex vegetation mask (0–1) parallel to its
  vertex-colour paint layer. It is **seeded from the zones**: each vertex starts at 1.0 where
  its territory has a non-empty vegetation table and 0.0 otherwise, so the world is vegetated out
  of the box. Every territory now carries at least its signature flower, so all zones seed at 1.0
  — the natural biomes (Frost Mountains, Highlands, Bog) scatter their
  full mix of trees/bushes/flowers, while the built-up zones (City, Badlands) grow **only**
  their one flower plus the minerals layer (their tables hold no trees or bushes). The painter
  edits this baseline.
- **The painter.** The **Terrain** tab's **Vegetation** section holds two brushes —
  *Vegetation* (paints coverage → 1) and *Clear Vegetation* (→ 0). Like the other terrain
  brushes they carry no scene; **Hold Left** eases the mask under the cursor toward the brush
  value with a smoothstep falloff, and the scroll wheel sizes the brush. While a Vegetation
  brush is selected a translucent green **overlay** (`TerrainGenerator`'s `VegetationOverlay`,
  alpha = mask) shows the painted layer. The scattered vegetation is **regenerated once per
  brush stroke** (on mouse-release / tool-switch / build-mode exit), not every frame.
- **Pioneer succession (the generator).** `VegetationSuccession` builds the scatter the way a
  real field greens over: a sparse jittered grid of **pioneer** candidates per layer
  (`PIONEER_SPACING` = 60 world units, gated by the mask, path corridors and each species'
  profile density), then **~100 days fast-forwarded** in 20 macro-steps. Each simulated plant
  grows toward full size (coin-flip per event, batched per step) and keeps seeding level-1
  offspring of its own species within its **cluster radius** (cluster 1.0 → within ~4 units of
  the parent; 0.0 → flung out to ~40 — big trees space out, berry bushes thicket up); the
  offspring grow up and seed in turn. The result: dense pockets of fully grown vegetation
  around the pioneers, thinning into younger, sparser tendrils at the edges. Offspring are
  rejected by the mask, paths, the territory profile (painted zone borders stop a species'
  spread) and the per-layer bucket competition; a hard `GLOBAL_CAP` (5,400 plants) bounds the
  whole scatter inside the instance budget. The sim is pure data and **deterministic** for a
  given seed + masks + profiles, so regenerations and the next launch reproduce the same
  world. Every spawned plant carries its growth-unit size (`SceneAssetRegistry`: 1 unit = 50%
  scale … 10 = 500%; the size IS the harvest yield), its harvest kind, its species + layer
  (`VEG_ASSET_META` / `VEG_LAYER_META`), and **distance culling**
  (`WorldBuilder.apply_distance_culling`, `VEG_VISIBILITY_RANGE` = 200 world units) — the cull
  pop hides inside the depth fog, whose day-phase density floor is tuned against the cull
  radius (see `DayNightCycle.PHASES`). The scatter still spawns **last** so its build-order
  ids occupy the tail of the range — a regeneration only reshuffles that tail, leaving every
  other object's id (and thus persisted deletions) stable. (Changing the succession constants
  or seed reshuffles that tail too — the same accepted behavior as repainting the mask.)
- **Runtime growth & seed spread.** `VegetationGrowth` continues the simulation live, twice
  per day/night cycle (integrating `DayNightCycle.time_changed`, so the time controls drive
  it): each plant **rolls** `GROWTH_CHANCE` to gain one unit (an unlucky plant waits for the
  next check), rolls `SPREAD_CHANCE_PER_UNIT × units` to seed one offspring inside its cluster
  radius (`WorldBuilder.try_spawn_offspring` re-applies all the succession gates, including
  live-plant bucket competition and the `GLOBAL_CAP`), and fully grown **tall trees roll nut
  drops** (`WorldBuilder.spawn_nut_pickup` — a one-shot `[E]` pickup that despawns untouched
  after ~2 cycles). Runtime sprouts/nuts are ambience: world-object id −1, never persisted.
- **The vine system.** Vines grow ON the vegetation, not from the ground, as creeping
  multi-segment **strands**. `VineSystem` (a WorldBuilder sibling, like `VegetationGrowth`)
  starts a strand on any layer-0–2 plant (tall tree / fruit tree / bush) at growth level 3+ and
  walks a nearest-neighbour **chain** through nearby hosts within reach (reach shortened by the
  vines-layer cluster value), so a dense stand grows a long strand and a lone pair a short one.
  The per-host start chance is the profile's vines-layer **density** scaled by the nearest
  partner's **proximity** and the host's growth **height** — *the closer and taller the hosts,
  the more vine* — so vines are abundant in tall thickets and rare in the open. `VineBuilder`
  turns the host chain into a creeping path of short drooping **segments** (a lone hop is split
  so a strand is **never a single segment**, always ≥ 2), and only a fraction
  (`GRAPE_SEGMENT_FRACTION`) of the connected segments **bear grapes** — the rest creep bare.
  `VineLink` renders the whole strand as two MultiMeshes (stalk + grapes, one draw call each):
  the strand levels 1→10 on the growth clock (lusher grape clusters per level), its `[E]` harvest
  grants `grapes × level`, the grape **variety chosen by the biome** at the strand's midpoint
  (`BiomeData.grape_item`: Imperial / Frost / Highland / Bog / Wild Grapes), and it regrows like a
  berry bush. Strands re-stretch onto their hosts when they rescale (keeping their seeded shape and
  the same grape-bearing segments) and **wither** when any host is harvested or deleted. The
  initial pass after world build is deterministic (seeded); strands live under the VineSystem node
  (never under WorldBuilder — build-order ids) and are never persisted.
- **Persistence.** The mask round-trips through the same build-layout pipeline as the sculpt
  offsets and ground paint: `BuildLayout.vegetation_mask` / `vegetation_resolution` in the
  `.tres`, or a `"vegetation"` block (`resolution` + a flat per-vertex value array) in the user
  JSON; restored via `TerrainGenerator.apply_vegetation_mask()`. The world reads the restored
  mask on its initial build (or is regenerated if it had already built).

### Printable paths (Path painter & procedural path NPCs)

"Printable paths" reuse the vegetation pipeline wholesale, swapping the scattered *object* for a
scattered *NPC*: paint a path and villagers appear on it. The painter brushes a second per-vertex
**path mask** on the terrain (parallel to the vegetation mask), and `WorldBuilder._build_path_npcs()`
scatters NPCs wherever that mask is set — but, crucially, it draws each spawn from **one global
table** rather than a per-zone one, so any villager can appear on **any** painted path regardless of
the zone beneath it.

- **The path table.** `NPCData.path_table()` returns a single flat list of NPC definitions — **one
  of each guild** — sourced from `SceneAssetRegistry`'s NPC catalogue entries (so "one of each of
  the NPCs" is defined in exactly one place). Unlike `NPCData.spawn_tables()` (which groups
  villagers *by* zone) the path table is zone-agnostic: WorldBuilder picks from it **uniformly** at
  each painted scatter point.
- **The mask.** `TerrainGenerator` holds a per-vertex path mask (0–1) parallel to the vegetation
  mask, but with **no zone-inherited default** — it starts all-zero, because paths are wholly
  painter-driven (nothing spawns until you paint). `paint_path` / `sample_path` / `apply_path_mask`
  mirror their vegetation counterparts.
- **The painter.** The **Terrain** tab's **Paths** section holds two brushes — *Path* (paints
  coverage → 1) and *Clear Path* (→ 0). **Hold Left** eases the mask under the cursor toward the
  brush value with a smoothstep falloff; the scroll wheel sizes the brush. While a Path brush is
  selected a translucent **tan** overlay (`TerrainGenerator`'s `PathOverlay`, alpha = mask) shows
  the painted layer. The scattered NPCs are **regenerated once per brush stroke** (on
  mouse-release / tool-switch / build-mode exit), not every frame.
- **The scatter.** `_build_path_npcs()` tries candidates on a jittered grid; each survives only
  where the mask permits (the mask value acts as a spawn probability, scaled down by
  `PATH_NPC_DENSITY` so a painted path is *sparsely peopled* rather than crowded), then draws an
  identity from the global path table and configures a real, talk-to-able villager exactly like
  `NPCSpawner`. Unlike vegetation it **keeps** candidates on path corridors — the painted path is
  where these NPCs belong. It is deterministic for a given mask (dedicated `_path_rng`).
- **Stable ids.** Path NPCs are scattered **last** (after vegetation), and both painters route
  their regeneration through `WorldBuilder._regenerate_scatter()`, which always rebuilds *both*
  scatter layers in the same fixed order (vegetation → path NPCs) at the tail of the build-order id
  range — so every non-scatter object's id (and thus persisted deletions) stays stable no matter
  which mask changed.
- **Persistence.** The path mask round-trips through the build-layout pipeline alongside the
  vegetation mask: `BuildLayout.path_mask` / `path_resolution` in the `.tres`, or a `"path"` block
  (`resolution` + a flat per-vertex value array) in the user JSON; restored via
  `TerrainGenerator.apply_path_mask()`.

### Zone painter & zone profiles

Each territory's *flavour* — fog tint, fog density scale, and the 8-layer vegetation table —
lives in an editable **zone profile** (`ZoneProfiles`; defaults reproduce the old constants,
so an untouched profile behaves exactly like the pre-editor world). The Dev Menu's **Zone
tab** (`ZoneTabPanel`) edits the live store; `DayNightCycle` reads fog through it and the
succession scatter reads the layer tables.

- **The zone painter** fine-tunes the biome *borders*: a categorical per-vertex **territory
  mask** on `TerrainGenerator` (`paint_territory` hard-sets ids with no falloff — ids don't
  blend; `sample_territory` reads the nearest vertex; −1 = inherit the 3×3 cell grid). The
  *Zone Painter* / *Clear Zone Paint* brushes sit in the Terrain tab's **Zones** section; the
  Zone tab's "Paint zone borders" button arms the painter with the selected territory. While
  the painter is selected a territory-coloured overlay shows the painted borders.
- **Flavour only.** `ZoneData.territory_at(pos)` consults the painted mask first, the cell
  grid where unpainted — and only territory-*flavoured* systems read it: fog (`ZoneManager`
  emits `territory_changed` from the sampled territory), the zone HUD, and the vegetation
  scatter. Cell **identity** (gates, connections, progression, visits) deliberately stays
  grid-based, so repainting borders can never break progression.
- **Persistence.** Both the territory mask (`BuildLayout.territory_mask` /
  `territory_resolution`, or a `"territory"` JSON block) and edited zone profiles
  (`BuildLayout.zone_profiles`, or a `"zone_profiles"` JSON block) round-trip through the
  build-layout pipeline; empty = unchanged, so old layouts load identically. A zone-paint
  stroke lands one undo entry (kind `&"territory"`), regenerates the vegetation and
  refreshes the local fog.

### Delete tool

The **Terrain** tab also includes a **Delete** tool (shown as a red X icon) for removing objects from the overworld. Like the brush tools it carries no scene — it acts on existing objects instead of spawning one. It removes **two kinds** of object: hand-placed build-mode props *and* the procedural scenery `WorldBuilder` scatters (trees, rocks, buildings, gates, …):

- It has no ghost. Each frame `_update_object_hover()` (shared with the harvest tools) raycasts under the cursor (terrain mask, so it hits the solid props/scenery) and walks up from the collider via `_deletable_root()` to the removable root — either a direct child of `BuildModeObjects` (`_spawn_root`) stamped `build_asset_id`, or a direct child of `WorldBuilder` stamped `world_object_id`. Bare terrain and the boundary walls (whose ancestor is the unstamped `TerrainGenerator`) are ignored, so neither highlights or deletes.
- The hovered object is tinted with a **translucent red** highlight: every `MeshInstance3D` under it has its `material_override` stashed and swapped for `_delete_material` (unshaded, alpha `Color(1, 0.2, 0.2, 0.5)`); the originals are restored when the cursor moves off, the tool is deselected, or build mode exits.
- **Left-click** removes the highlighted object (`queue_free`). Removing build-mode placements just drops them from `_spawn_root`. Removing `WorldBuilder` scenery additionally records the object's `world_object_id` in `_deleted_world_ids`. (The removal step is shared with the harvest tools via `_remove_target()`.)
- **Persistence of scenery deletions.** `WorldBuilder` generates the world deterministically (fixed seed, fixed order) and, once finished, stamps every spawned object with its build-order index (`world_object_id`) and emits `world_built`. "Save to Core" writes the deleted-id set into the layout (`BuildLayout.deleted_world_ids` in the `.tres`, or a `"deleted_world_objects"` array in the user JSON). On the next launch the layout reloads the set and `BuildModeController._on_world_built()` re-removes the matching objects after `WorldBuilder` rebuilds — so deleted scenery stays gone. (Because the ids are positional build-order indices, they are only stable while the `WorldBuilder` content/order is unchanged.)

### Harvest tools (axe / pickaxe)

The **Harvest** tab holds the two **harvest** tools — **Harvest Wood** (an axe icon) and **Harvest Stone** (a pickaxe icon). They behave like the Delete tool — no scene, no ghost, hover-highlight-then-click on the object under the cursor — but instead of merely removing the object they *gather a resource* from it, and they only act on a matching kind of object.

- **Harvestable kinds.** Every harvestable object carries a `harvest_kind` meta (`SceneAssetRegistry.HARVEST_KIND_META`) recording whether it yields **wood** or **stone**. `WorldBuilder` stamps it on the scenery it scatters (trees + bushes → wood, rocks → stone) and `BuildModeController._stamp_harvest_kind()` stamps it on hand-placed props from the catalogue entry's `harvest` field, so both classify uniformly. Trees, bushes (plain, thorn and berry) chop as **wood**; rocks mine as **stone**. Other props carry no `harvest_kind` and can't be harvested.
- **Matching only.** Each harvest tool entry carries its own `harvest` kind plus a `yield_item`. `_harvest_target_under_cursor(kind)` resolves the deletable object under the cursor (reusing `_deletable_root()`) but returns it only when its `harvest_kind` matches the tool's — so the axe ignores rocks and the pickaxe ignores trees/bushes. A non-matching object isn't highlighted, which doubles as a "wrong tool" affordance.
- **Highlight + preview.** Matching objects are tinted with a **translucent green** highlight (`_harvest_material`, alpha `Color(0.3, 1, 0.4, 0.5)`) rather than the delete tool's red, so harvesting reads distinctly from deletion. `_active_highlight_material()` picks the colour by tool. While hovering, the build status line **previews the exact yield** ("Left-click harvests +N Wood").
- **Left-click** removes the object (via the shared `_remove_target()`, so scenery removals persist exactly like Delete's) **and** grants the object's **growth-unit count** of `yield_item` to the inventory (`InventoryManager.add_item`) — 50% scale = 1 unit … 500% = 10, exactly the previewed amount. A green **"+N Item" toast** (`_flash_harvest`) flashes on the build HUD on each successful harvest.
- **Per-object yield override.** A prop whose catalogue entry carries its own `yield_item` (the ore / gem mineral rocks) is stamped with `SceneAssetRegistry.YIELD_ITEM_META` at spawn; the harvest tool (and its hover preview) grant THAT item instead of the tool's default — so the pickaxe mines `iron_ore` from an iron rock and plain `stone` from a base rock.
- Because harvesting routes removal through the same `_deleted_world_ids` bookkeeping as Delete, harvesting a piece of `WorldBuilder` scenery persists through "Save to Core" the same way a deletion does.

## Procedural NPC Spawning

The overworld's resident NPCs (villagers, quest givers) are **placed procedurally**, the same way
vegetation and terrain objects are scattered — not at hand-authored offsets. The reusable
`NPCSpawner` component (`ff27/scripts/npc_spawner.gd`, `class_name NPCSpawner`) owns the algorithm,
and `WorldBuilder._build_npcs()` simply delegates to it. This makes population composable: a
per-zone **spawn table** defines *which* villagers belong to a zone, and the spawner decides
*where* inside the zone each one stands.

- **The spawn table.** `NPCData.spawn_tables()` groups every entry in `NPCData.NPCS` by its `cell`
  field, yielding `cell_id → Array` of NPC definitions — each villager is "added to the spawn table
  for the zone it is in". A map may override the whole grouping via
  `MapDefinition.npc_spawn_tables` (same shape), exactly as `MapDefinition.vegetation_tables`
  overrides the vegetation tables, so different overworld maps can populate their zones with
  different villagers. The legacy `position_offset` field is now ignored.
- **One copy of each instance.** Unlike vegetation — which scatters many copies from a probability
  mask — the spawner places every NPC *exactly once*. It tracks spawned `npc_id`s and skips
  duplicates, so the spawn table is a set of unique villagers.
- **Anywhere in the zone.** For each NPC the spawner picks a random spot inside its zone's cell (a
  square `ZONE_HALF_EXTENT` half-width, matching `WorldBuilder`'s prop-scatter bound), retrying up
  to `PLACEMENT_ATTEMPTS` times to dodge path corridors before falling back to the zone centre. The
  villager is then turned to face the zone centre so a randomly-placed NPC still reads as "placed".
- **Reusable & decoupled.** The component never hard-codes map data — it reads per-map zone
  geometry through the `ZoneData` façade — and never reaches into the builder: `populate(host,
  anchor_to_ground, is_blocked)` takes the host's ground-anchoring and path-corridor primitives as
  **Callables**, so the same component populates any overworld map and any builder that exposes
  those two operations. Spawned NPCs are parented under the `host` (`WorldBuilder`), so they are
  stamped with `world_object_id`, deletable, and saved exactly like every other world object; the
  spawner node itself never enters the tree and is freed once placement finishes.
- **Deterministic.** A dedicated RNG (`NPC_SEED`) and a sorted zone-iteration order make the layout
  reproducible across launches, keeping `WorldBuilder`'s build-order ids — and therefore persisted
  scenery deletions — stable.

## Horses & Wandering

**`WanderMover`** (`ff27/scripts/wander_mover.gd`) is a reusable component that ambles its host
node across nearby traversable flat ground. It moves the host **kinematically** — each step nudges
it toward a random nearby target and snaps Y to the terrain height (keeping the seat offset its
spawner gave it), so it works for StaticBody3D NPCs and the Node3D horse alike, on both the finite
map (`TerrainGenerator`) and the streamed infinite map (`ChunkTerrain`) via `MapContext.terrain`.
Targets stay within a `home_radius` of the spawn point, and the path to each candidate is
slope-checked (`max_slope`, ~48° to match the player's floor limit) so a wanderer never tries to
climb a wall it couldn't walk up. Wandering is skipped while the host is beyond `active_range` of
the player, so off-screen ambience is free. Attached opt-in by spawners (`WanderMover.attach`) —
generic villagers and horses wander; hand-placed and special/quest NPCs stay put.

**`Horse`** (`ff27/scripts/horse.gd`, `horse.tscn`) is a simple rideable mount. Its visual is now a
**GLB model** (Quaternius "Ultimate Animated Animals" — `HorseWhite.glb` / `HorseBrown.glb`),
dressed onto the node by `ModelMeshBuilder` through the shared `"model"` registry seam (the same one
props use), with a code-built capsule body kept only as a graceful fallback when no GLB was dressed.
The two colours spawn **50/50** in the overworld (`WorldBuilder._build_horses` and
`ChunkManager._spawn_horse` each roll `creature_horse_white` vs `creature_horse_brown`). Riderless,
it wanders via a `WanderMover`. Walk up and press **interact (E)** to mount — the `PlayerController`
takes over and rides on its back at **2× the player's normal move speed (6× sprinting — a fast
gallop)**, seating the horse on the ground under the rider each physics frame and lifting the rider
model onto the back. Pressing E again dismounts. Mount/dismount lives in `PlayerController` (not the
horse) so one key press can't do both; the horse just registers itself as the player's nearby mount
via its Area3D (`set_nearby_horse`). On mount the horse **reparents onto the persistent shell**, so
riding it out of the streaming chunk it spawned in doesn't free it mid-gallop.

The GLB rig is **animated** by the shared `HumanoidAnimator` (see `docs/systems/character/animation.md` →
"Quadruped creatures"): the horse drives it each physics frame from its own measured planar speed, so
it plays **Idle** standing, **Walk** strolling, and **Gallop** while ridden at speed. The rig is
dressed with `model_yaw = 180` so its head leads the node's +Z (the way `WanderMover` steers it);
`set_ridden_transform` therefore faces the rider's heading directly (no extra half-turn), the **same**
world orientation the old −Z primitive produced — so riding is unchanged. NOTE: this pairs with
`model_yaw = 180`; if the animal rig turns out to face +Z in-editor, flip both (`model_yaw → 0` and
restore `set_ridden_transform`'s `+ PI`).

### Wildlife creatures (`Creature`)

**`Creature`** (`ff27/scripts/creature.gd`, `creature.tscn`) is the ambient, animated, non-rideable
counterpart for the four other GLB animals — **Deer / Fox / Stag / Wolf**. It shares the horse's
recipe: the GLB is dressed via the `"model"` seam, the shared `HumanoidAnimator` plays Idle / Walk /
Gallop driven by measured speed, and a `WanderMover` (with opt-in **run bursts** — `run_speed` /
`run_chance`, off for villagers) makes it stroll and occasionally break into a gallop. Tagged
`ProfilerGroups.NPCS`, distance-culled + object-shadowed by its spawner.

Wildlife spawns only where a biome carries a **creature spawn table** (`ZoneData.CREATURE_SPAWN_TABLES`
— **Highlands** and **Meadow** today; deer/fox/stag/wolf in each). `WorldBuilder._build_creatures`
scatters a few per qualifying festival cell (only the Highlands cells qualify there — Meadow exists
only on the painted/infinite map), and `ChunkManager._build_creatures` scatters biome-gated wildlife
into infinite-map chunks (bounded by `MAX_WILDLIFE_PER_CHUNK`). Horses are *not* in that table — they
spawn everywhere, separately.

All six creatures are placeable from the **Dev Menu → "Creatures" tab** (catalogue category
`CATEGORY_CREATURE`); like NPCs they keep their script on placement so the dressed GLB wanders and
animates where it lands. Per-species `model_height` (fit size), the run-burst tuning, the rider seat
(`Horse.BACK_HEIGHT`) and the `model_yaw` facing are first-pass values that want an in-editor tune.

## Mushrooms (one-per-zone harvestables)

Each territory has one uniquely-coloured signature mushroom (Frostcap / Imperial Toadstool / Bog
Glowshroom / Scrapcap / Concrete Morel) that is **placed one-per-zone**, using the same model as NPC
spawning rather than the en-masse vegetation scatter the flowers use.

- **The spawn table.** `ZoneData.MUSHROOM_SPAWN_TABLES` maps each `Territory` to its mushroom asset
  id (a one-entry list, mirroring `VEGETATION_TABLES`' shape). `ZoneData.mushroom_spawn_tables()`
  returns it, honouring a per-map override (`MapDefinition.mushroom_spawn_tables`) exactly as the
  vegetation and NPC tables do. Asset ids must exist in `SceneAssetRegistry.ASSETS`.
- **The placement.** `WorldBuilder._build_mushrooms()` drops **one mushroom into each cell**,
  choosing the species from the cell's territory table and a random in-zone spot (path-corridor-
  dodging, falling back to the cell centre) — the same approach as `NPCSpawner`. A dedicated RNG
  (`MUSHROOM_SEED`) and sorted cell iteration keep the layout deterministic. Mushrooms are placed
  with the fixed-count objects (before the regenerated vegetation/path-NPC tail), so their build-
  order ids stay stable and persisted deletions survive a vegetation re-scatter.
- **Harvesting.** A placed mushroom keeps its `HarvestableMushroom` script (`harvestable_mushroom.gd`):
  press **[E]** to gather the cluster — the mushroom item is added to the inventory, the caps vanish
  (leaving the soil patch), and they regrow after a cooldown. This mirrors `HarvestableBush` (berries)
  and `HarvestableFlower` (blooms). Mushrooms carry **no** `harvest_kind`, so the axe/pickaxe ignore
  them; they're gathered, not chopped. They're also registered in `SceneAssetRegistry`, so they're
  hand-placeable in build mode (where, like every placed prop, the gameplay script is stripped — the
  gatherable behaviour lives on the `WorldBuilder`-placed copies).

## Biomes, Minerals & Food

"Zone", "territory" and "biome" are the same thing — `ZoneData.Territory` ids. The original
five zones wear biome display names (Parking Lot → **Badlands**, The Capitol → **City**,
Murkwater Marsh → **Bog**, Trashfighter Highlands → **Highlands**, Pinefrost Mountain →
**Frost Mountains**; enum identifiers and int values are unchanged — they are save keys),
and six new biomes join the enum (append-only): **Ancient Forest**, **Desert**, **Tundra**,
**Meadow**, **Ocean** (all water — a deep flooded seabed) and **Island** (sand + coconut
palms, ringed by shallow water; shares Ocean's water level so islands sit seamlessly in the
sea). The finite map's 3×3 cell grid still places only the original five; the new biomes
appear via the zone painter and everywhere on the infinite biome map. Ocean/Island are
enabled in the default roster, so plain `infinite_<seed>` worlds now include seas and islands
(this reshuffles the cellular roster, so existing seeds regenerate differently — an accepted
consequence of adding to the roster). **Island palms** carry the `HarvestableBush` script
(like the fruit trees), so `[E]` picks **coconuts** (a FOOD item, edible via `PlayerVitals.eat`)
and the axe still chops them for wood.

- **BiomeData** (`ff27/scripts/procgen/biome_data.gd`) holds each biome's generation
  parameters: `blend_hardness` (0 = melts gently into neighbours, 1 = abrupt border), and the two
  terrain-shape axes — **`base_height`** (the biome's baseline elevation, i.e. its "height") and
  **`slope`** (how hilly it is — the amplitude of its hill noise; this is the renamed old
  `height_amplitude`) — plus `hill_frequency` (broad rolling vs. tight crags), `ground_color`,
  `roster_weight`, `grape_item`, `urban` (City scatters sparse street props), and
  `tree_mature_chance` (the Ancient Forest sows >half its tall trees fully grown — level 10).
  Base heights are **tiered** so biomes sit at visibly different elevations — Frost Mountains
  highest, then Highlands, Ancient Forest, Tundra/City, Meadow/Desert/Badlands, and the Bog
  lowest — so standing on a mountain the drop to a neighbouring biome reads as a real elevation
  change; `BiomeMap`'s wide border blending ramps that gap smoothly rather than as a cliff. WHAT
  spawns stays in `ZoneProfiles`' layer tables; BiomeData never duplicates them.
- **Growth is 1–10 units** (`SceneAssetRegistry.GROWTH_UNITS_MAX` = 10, 50% scale per unit →
  fully grown is 500%); the unit count IS the harvest yield, for rocks exactly as for plants.
- **Minerals layer.** Every biome's profile carries `LAYER_MINERALS`: the **base rock**
  (in every biome), one or two **ore rocks** and the biome's **gem rocks**. Ores: iron
  (Badlands, Ancient Forest), copper (Highlands, City, Ancient Forest), tin (Bog, Meadow),
  silver (Frost Mountains, Tundra), **gold (Desert)**. Gems: quartz, amethyst, onyx, emerald,
  ruby, sapphire, opal, diamond, spread per biome. The **Ancient Forest doubles ore AND gem**
  densities, the **Tundra doubles gems**, the **Meadow doubles berries and flowers**.
  Minerals scatter through the same succession machinery (they cluster like veins, grow/scale
  like everything else) and — like all scatter — **never spawn on paths**.
- **Rock meshes.** Rocks are faceted low-poly icosahedra (`RockMeshBuilder`, ~20 tris, flat
  normals, 3 cached variants) rather than the old BoxMesh. Ore/gem rocks share one
  `rock_mineral.tscn` whose blobs are tinted per mineral (`mineral_color`; `gem_cut` switches
  nugget → crystal). `RockMeshBuilder.dress()` is called by every spawn seam (scatter, build
  placement/restore/ghost/thumbnail, chunk scatter); the `.tscn` placeholders keep an
  undressed instance visible as a graceful fallback.
- **Desert rules:** only cactus (`fruit_tree_cactus`, picked for `cactus_fruit`) in the
  fruit-tree layer and thorn bushes in the bush layer. **Tundra:** nothing taller than a
  bush. **Meadow:** few, sparse trees; mostly bushes/vines/flowers/grass.
- **FOOD category.** `ItemDatabase.Category.FOOD` holds all harvested edibles — berries,
  tree fruit, grapes, nuts, grain, mushrooms, herbs (own inventory filter chip). Wood, stone,
  ores, gems and crystals stay MATERIAL. `vine_fruit` remains defined as a legacy id for old
  save inventories; vines now grant the per-biome grape items.

## Infinite Biome Map (Endless Overworld)

A separate map mode — **Infinite Map Test** on the main menu, `infinite_<seed>` ids — beside
the finite proc map test. Proper biome generation: a flat plane, biomes painted on in
freeform organic shapes, THEN height derived from the painted biome's own variables.

- **BiomeMap** (`procgen/biome_map.gd`): domain-warped cellular noise paints one biome per
  warped cell blob (weighted by `roster_weight`); `biome_weights_at` is a CONTINUOUS bilinear
  blend of that discrete biome field over a world-fixed lattice (cell size `BLEND_SAMPLE_SPACING`),
  with each biome's `blend_hardness` sharpening its falloff (City snaps, Meadow feathers). The
  bilinear weights are C1 (smootherstep'd), so the base-height blend ramps smoothly across borders
  instead of stair-stepping into spikes — the old fixed-coefficient kernel voted in binary, making
  the weights piecewise-constant and the streamed terrain read low-poly/jagged next to the finite
  map. `height_at` = Σ weight × (base_height + fbm(hill_frequency) × slope). All functions are
  **pure on (seed, world position)** — never feed per-chunk state into terrain shape — so chunk
  seams match by construction.
- **RoadNetwork** (`procgen/road_network.gd`): one hash-jittered waypoint per 512-unit
  region, linked E/S by hash chance → a deterministic road web; `path_mask_at` mirrors the
  finite path mask (ground darkens, NOTHING scatters on roads — minerals included). ~35% of
  regions carry a dungeon portal (`idungeon_<seed>_<index>` ids — same generated dungeon
  content, but the return portal routes back to the infinite map).
- **Path auto-leveling**: where a road runs (`path_mask_at > 0`) the terrain is **auto-leveled and
  smoothed** so it sits on gentler, less jagged ground — not flat: `BiomeMap.PATH_LEVEL_STRENGTH`
  (0.72) keeps ~28% of the surrounding unevenness, and `PATH_SMOOTH`/`PATH_SMOOTH_RADIUS` ease the
  height toward a 4-neighbour average (removing small bumps while preserving the macro hillside
  slope). It is baked into `BiomeMap.surface_height_at` — the one ground-surface function the mesh,
  the `HeightMapShape3D` collision, and every placement (`ChunkTerrain.get_height_at`, portals,
  structures, spawn) read — so they all agree, and because it is a pure function of (x, z) the chunk
  seams stay seamless. `BiomeMap.height_at` stays the raw primitive the smoothing samples (no
  recursion). The finite procedural map does the same in `MapGenerator` (`_level_offset`, baked into
  `terrain_offsets`; `surface_height` mirrors it so seeded spawn/portal points seat on the leveled
  road instead of floating).
- **ChunkManager / ChunkScatter / ChunkTerrain**: 192-unit chunks stream in a
  ring around the player whose radius is the player's **Render Distance** (`VideoSettings`,
  default 2 ⇒ ≤ 25 live), freed one ring beyond. Each chunk's quad subdivision is **derived from a
  target vertex spacing** (`CHUNK_TARGET_SPACING`, `[4,3,2]` u/vertex by Terrain Density tier —
  roughly **double** the finite map's `[8,6,4]` because the streamed heights come from fractal biome
  *noise* rather than the finite map's smooth bilinear zone blend, so they need more vertices per
  hill to stop reading as low-poly / single-vertex spikes), then capped so the whole live ring stays
  under `TERRAIN_TRI_BUDGET` (a wide Render Distance eases the spacing back out instead of blowing the
  triangle budget). Changing either setting re-tessellates every loaded chunk to one uniform
  resolution (so seams never crack). **Generation runs on background threads** via the
  `JobSystem` autoload's **STREAMING lane** (≈2 workers on the 4-core target — see "Parallelism"
  below). A chunk's heavy work — height sampling, the ground mesh arrays, the heightmap-collision
  data, the water mesh arrays and its deterministic scatter rows — is pure data, so it is computed on
  a worker (`JobSystem.submit_streaming(_compute_chunk_data, …)`); the main thread only **finalizes**
  a completed chunk in `_on_chunk_ready`: it creates the nodes, assigns the prebuilt mesh + a cheap
  **`HeightMapShape3D`** collision (the regular vertex grid, scaled to cell size — far cheaper than
  baking a trimesh), and builds the scene-instancing passes (water/portals/structures/ambient
  creatures). Delivery is paced by `JobSystem.pump`'s per-frame budget so a backlog from fast travel
  is worked off over a few frames, and the ~200-instance scatter is still spawned across frames
  (**time-boxed** per frame by `SCATTER_BUDGET_MS`, so a heavy GLB-prop row can't blow a frame). This
  removes the old per-chunk synchronous spike (the previous path sampled,
  committed the mesh AND baked a trimesh collision on the main thread, one chunk/frame — the load
  lag). Missing chunks are requested with a **predictive prefetch**: submitted with a `sort_key` of
  distance to a point ahead of the player along their heading (`PREFETCH_LOOKAHEAD`), bounded by
  `MAX_INFLIGHT`, so ground in the direction of travel is generated AND finalized first (matters at
  horse-gallop speed). On `_ready` only the **spawn chunk `(0,0)`** is built synchronously (ground +
  collision underfoot the instant the map enters the tree); the rest of the **preload ring** is
  submitted to the STREAMING lane and streams in over the coming frames while the loading veil's
  spinner animates — `ChunkManager.is_preload_ready()` (whole ring finalized + its scatter drained)
  is what `MapRouter.await_map_ready()` polls to know when to lift the veil. This replaced the old
  synchronous ~25-chunk-in-one-`_ready`-call spawn-ring preload that froze the main thread (and so
  the veil) on every entry. The procgen caches are warmed on the main thread (`BiomeMap.prewarm`,
  then that synchronous spawn-chunk build) before any worker runs, and lazy caches read by multiple
  workers (`BiomeMap._ensure`, `ChunkScatter._patch_noise`) are mutex-guarded; `_exit_tree` calls
  `JobSystem.cancel_streaming()` on a map swap so no worker is left mid-call on the freed map. The
  scatter **cull range
  scales with Render Distance** so the cull boundary stays inside the loaded ring. Heights are sampled
  with a one-vertex margin so border normals match the neighbour chunk exactly.
- **Ambient creatures**: each chunk also scatters a couple of wandering villagers and the
  occasional rideable **horse** on flat traversable dry ground off the roads, so the endless map
  is peopled across **all biomes**. They roam via `WanderMover` and freeze when far from the
  player. (See "Horses & wandering" below.)
- **Per-chunk interaction persistence**: each scattered instance is stamped with its chunk coords
  + stable row index (its position in `ChunkScatter.generate`'s output). Build-mode delete/harvest
  records the removal in the **`ChunkStateStore`** autoload (keyed map → chunk → row set, an
  undo-aware *delta* store that costs nothing for untouched chunks), and chunk rebuilds skip
  removed rows — so harvested/destroyed scatter stays gone across revisits and reloads.
  `ChunkStateStore` is serialised into the FF27 save.
  `ChunkScatter` deterministically emulates the succession sim per chunk (mature-biased
  units, per-species patch noise for clustering, the same `ZoneProfiles` spawn tables,
  ≤ 140 rows/chunk) plus pre-grown creeping vine strands (the same `VineBuilder` chains,
  proximity/height-scaled, that the finite map grows) and sparse City street props. `ChunkTerrain`
  extends `TerrainGenerator` but builds nothing — it answers the shell's terrain queries
  (`sample_territory` → biome, `get_height_at`, `sample_path`) from the pure functions, so
  fog, zone HUD and territory tracking work unmodified through `MapContext`.
- **Spawn**: always the world centre (origin), whatever biome or border is painted there. The
  **Chunk Preload** default is 2 (the render-distance ring), and the preload rings build their
  **scatter** synchronously too (not just terrain) — so the immediate spawn area is fully
  populated before the first frame and the player doesn't watch the nearby chunks (or their props)
  stream/pop in while first exploring. Chunks streamed in later still amortise their scatter.
- **Biome structures** (`ChunkManager._build_structures`): each road waypoint that rolls one
  (`RoadNetwork.structure_in_region`, ~50% per region, kept clear of the spawn) drops a **landmark
  building** — the festival map's guild-HQ scenes (`guild_office`, `imperial_palace`, `mages_spire`,
  `gourmet_hall`, `bards_amphitheater`, `trashfighter_outpost`), reused as wilderness landmarks.
  The building is drawn (weighted) from the **structures table of the biome at the waypoint**
  (`ZoneProfiles.structures`, editable in the Zone tab — see below), so structures suit their biome.
  Because structures sit ON road waypoints and the road web links waypoint→waypoint, **the roads
  are the paths between the structures** (and the chunk ground paints brown along every road).
  Built inline like portals, regenerated deterministically on revisit (not persisted), scaled up
  and culled at a longer range so they read as landmarks across the open terrain.
- **Per-biome surface water** (`ChunkManager._compute_water_arrays` / `_apply_water`): each chunk lays a translucent
  water mesh over ground quads whose biome has a `water_level` (BiomeData) and whose terrain
  dips below it (terrain pokes through at the shore). Bog = high, near-opaque swamp water;
  desert = sparse deepest-pocket oases; highlands/meadows = valley ponds & lakes; **Ocean =
  all water** (a deep seabed flooded everywhere); **Island = sand ringed by shallow water**
  (shares Ocean's `water_level` so coastlines are seamless); other biomes dry. The shared
  translucent water material lives in `WaterSurface.material()` (used by both maps), and the
  surface height is also exposed as a gameplay query — see "Swimming & water" under Player Controller.
  - **Blended surface, not a per-biome snap.** The water level is `BiomeMap.water_level_at` — a
    pure, height-preset-scaled blend of the *watered* biomes' levels across the same wide kernel the
    terrain uses (`biome_weights_at`), fading to `NO_WATER` below a small watered-weight floor. All
    three consumers (the chunk water mesh, `WorldBuilder._build_water`, and `WaterSurface.level_at`'s
    swim query) read this one function, so the swimmable surface matches the drawn water and the
    level no longer jumps abruptly at a biome border.
  - **Guard + waterfalls.** A submersion-depth + steep-slope guard keeps water off cliff faces;
    where a steep flooded quad marks a real vertical drop the worker emits a deterministic waterfall
    feature and `_apply_water` builds a cheap translucent ribbon (shadow-off, distance-culled,
    shared water material) — the cue that water drops at a biome-height break.

### Terrain generation framework (moddable / tuneable / scaleable)

Biome generation parameters are driven by **Resource profiles** so the map shape is tuneable and
moddable from data: `BiomeProfile` (`ff27/types/biome_profile.gd`, per-biome
height/slope/water/smoothing/aquatic knobs) and `TerrainGenProfile`
(`ff27/types/terrain_gen_profile.gd`, the global noise / path-leveling / water-blend / waterfall
knobs + quality tiers), bundled in a `BiomeProfileSet` a mod ships. `BiomeData.BIOMES` stays the
**code-built default** (so a missing/bad mod file can never break terrain); a mod overlays it via
`BiomeMap.apply_profile_set()` (main thread, before pre-warm — the same immutable-snapshot contract
the rest of procgen relies on). `BiomeData`'s static accessors are unchanged, so every caller and
the worker-thread purity hold.

- **Smoother highlands/mountains.** Per-biome `slope` amplitudes were trimmed and a `slope_rolloff`
  (gradient-aware noise attenuation, applied in `BiomeMap._height_for_weights` so mesh and placement
  agree, no recursion) rounds steep crags into navigable slopes; optional ridged shaping per biome.
  The finite `MapGenerator` got the same de-spike (3 octaves) for its proc maps.
- **Flat main paths.** `BiomeMap.level_height` (and `MapGenerator._level_offset`) flatten the
  primary road core to a near-level bench (coverage-driven strength curve, 8-neighbour smoothing on
  the infinite map) so the player stops snagging on path bumps.
- **Aquatic vegetation.** A new `LAYER_AQUATIC` (ZoneProfiles) scatters reeds/cattails that root on
  the shallow water bed and poke above the surface (depth-gated, extended onto the shore, never fully
  submerged); all other scatter is now kept out of the water (rocks excepted). `AquaticMeshBuilder`
  builds their low-poly blade meshes (mirroring `RockMeshBuilder`).
- **Underwater tint.** `PlayerController` exposes `underwater_depth()` / `underwater_changed`;
  `OverworldHUD` polls it and fades a full-screen `ColorRect` (own CanvasLayer below the HUD/menus)
  tinted by the biome's water colour.
- **Scaleable / artsy fallback.** A render quality tier (`BiomeMap.set_quality`, never in the map id)
  cheapens generation under compute limits — fewer fbm octaves, a slope clamp instead of the
  multi-sample low-pass, thinner/off waterfalls — so the same seed is the same world shape at any
  quality. (Wiring the tier to a `VideoSettings` toggle and encoding a mod set into the map id are
  documented follow-ups; the infra and the modding hook already exist.)
- **Sky & weather** (shell, persists across maps): `SkyClouds` drifts a fog-tinted cloud
  layer over the player; `WeatherSystem` rains in the Bog and snows on the Frost Mountain
  (CPUParticles, switched on `ZoneManager.territory_changed`), clear elsewhere — a first
  pass ahead of a real weather sim. The emitter tracks the player in **all three axes** (its Y
  too, not just X/Z) and hangs `EMIT_HEIGHT` above the rider, so the weather column climbs hills
  with the player instead of being left below them at sea level.
- **v1 limitations** (by design): chunks regenerate on revisit — **except** harvested/destroyed
  scatter, which now persists per chunk via `ChunkStateStore` (build placements and ambient
  creatures are still transient); no live `VegetationGrowth`/`VineSystem`
  ticking (the scatter spawns age-varied, vines pre-grown); returning from a region dungeon
  lands at the world-centre spawn; infinite-map terrain edits are unsupported (the
  `ChunkTerrain` edit surface safely no-ops).

### Map Maker (Dev Menu → Maps → Map Maker)

Designs a brand-new infinite biome world and either travels there or drops a portal to it.

- **MapGenConfig** (`procgen/map_gen_config.gd`): the authorable params — seed, a terrain
  **height preset** (Superflat → Flat → Normal → Hilly → Extreme, scaling every biome's base
  height + slope), a **biome size preset** (Small → Normal → Large → XL → XXL,
  scaling `BiomeMap.REGION_FREQUENCY` — whose base cell size was doubled to ~3800u, so biomes are
  **2× larger by default**), and a **biome on/off mask** (which biomes the roster
  may paint). It encodes into the map id: a default config keeps the plain `infinite_<seed>`
  (byte-identical to old maps); a custom one appends a dot-separated token →
  `infinite_<seed>_<height>.<size>.<mask-hex>`. Everything re-derives from the id, so a save
  reconstructs the exact world after a restart (same philosophy as the rest of the procedural
  pipeline). `BiomeMap.set_active_config` (called by `InfiniteMap` from its id on load) shapes
  generation; the config gates the roster, the cell frequency and the height scaling.
- **UI**: reuses the Maps panel chrome — cycle the seed/height/size, toggle each biome, then
  **Travel there now** or **Spawn a portal in front of me** (the portal is stamped like any
  hand-placed portal, so Save-to-Core persists it and Delete/Ctrl+Z remove it).
- **Limitation**: a custom config's region dungeons reconstruct the parent's "back" portal as
  the plain `infinite_<seed>` (the config token isn't threaded through the `idungeon_*` id),
  so returning from a region dungeon lands in the default-config version of that seed.

## Procedural Dungeons (modular GLB kit)

Dungeon portals (`dungeon_*` / `idungeon_*` / `isldungeon_*` ids) load the generic
`map_dungeon.tscn` (`DungeonMap extends OverworldMap`). The geometry is built from the
**Modular Dungeons GLB kit** (`ff27/assets/dungeon/`, registered as `dng_*` assets in
`SceneAssetRegistry`) by **`ModularDungeonBuilder`** (`ff27/scripts/procgen/`), fully
deterministic from `(seed, index)`.

- **Multi-level layout.** `plan()` lays out non-overlapping rooms + L-shaped corridors, then
  assigns each room an elevation `level ∈ 0..MAX_LEVEL` (a bounded random walk; **the spawn
  room is forced to level 0** so spawn/portal Y stays simple). The per-cell `floor` map holds
  each cell's level; where two connected rooms differ in level, the corridor cells nearest the
  higher room become a **rise-1/run-2 ramp** (`ramps` map: cell → `{dir, base, phase}`).
- **Geometry → one merged mesh.** `build_node()` emits floor tiles (at `level*STEP`), **stacked
  perimeter walls** 1–3 cubes high (`dng_wall`, one piece per `STEP`), a **floor-tile ceiling**
  capping each cell, **tilted ramp tiles** + channelling side walls, and free-standing **cube
  obstacles** — all appended to ONE `BuildingDefinition` and baked by `BuildingMeshMerger` into
  a single MeshInstance3D + compound box collider (cached per `dungeon_<seed>_<index>` id).
- **Vertical module `STEP`** = the wall piece's fitted height (so stacked walls tile flush and
  meet the ceiling), resolved at build time from `_fit()` (falls back to `TILE` pre-import).
  Everything seats **on top of** the floor surface (`level*STEP + floor_thickness`) — this
  fixed the old sunken-chest bug.
- **Dressing** (`_build_dressing`, individual nodes): real saved `NormalChest` loot per room
  (centre, on the floor), wall-mounted props (`dng_banner`/`dng_cobweb`/`dng_skull`/
  `dng_sword_mount`), clutter, and **torch lights**.
- **Lights.** Each room and each tunnel light-spot gets a `dng_torch` carrying a warm
  `OmniLight3D` with probability `LIGHT_CHANCE` (0.67 → ~⅓ stay dark, per design). Lights are
  shadowless and distance-faded, hard-capped at `MAX_LIGHTS` (a `push_warning` reports drops).
- **Interior environment.** A dungeon is NOT lit by the overworld. `DayNightCycle._update_interior`
  (keyed off `ProceduralMapRegistry.is_dungeon_id`) suspends the animated cycle, kills the sun,
  swaps the sky for a dark flat background + dim cool ambient (~0.12) + short dark fog, and hides
  the cloud/weather layers. Leaving a dungeon restores the outdoor sky/ambient automatically.

**Tunables to eyeball in-engine** (`ModularDungeonBuilder` consts): `TILE`, `STEP` (from the
wall height), wall facing `model_yaw`, the ramp tilt SIGN (`_ramp_piece`) and slope
(`RAMP_RUN_CELLS`), torch `LIGHT_*`, and `MAX_LIGHTS`.

## Terminal Interaction

In-world "terminals" are specific interaction stations (`card_table`, `crafting_bench`, `blacksmith`, `cooking`, `chest`, `access_point`), each StaticBody3D with an Area3D proximity trigger and its own action. (The generic `ff27/scripts/terminal.gd` is an orphan — there is no `terminal.tscn` and nothing references it.) CyberGIRL itself is NOT opened from a terminal — it opens via the **I key** (`open_inventory` action) handled in `overworld_controller.gd`, or from the main menu.

## CyberGIRL Integration

Opening: `OverworldController._open_cyber_girl()` disables player input, shows the mouse, and calls `GameLayerMgr.open_cyber_girl()`, which disables the base (FF27) layer via `_base_layer.process_mode = PROCESS_MODE_DISABLED` and instances the CyberGIRL overlay directly under the tree root (`get_tree().root.add_child(...)`). There is no separate `UILayer`/`CyberGIRLContainer` node — the disabled base layer is frozen while the overlay runs above it. `GameLayerMgr` emits `cyber_girl_opened`.

Closing: `GameLayerMgr.close_cyber_girl()` unwinds the layer stack, frees the overlay, and restores the base layer's `process_mode` to `PROCESS_MODE_INHERIT`, then emits `cyber_girl_closed`. The controller's `_on_cyber_girl_closed()` re-enables player input, re-captures the mouse, and auto-saves.

## Layer Transition Flow

3D World → I key → CyberGIRL menu → Icons & Minions → Quickplay → Guild Select → Match → Post-game → Back chain → CyberGIRL menu → Back → 3D World resumes.

## Parallelism (JobSystem)

FestQuest 2027 targets a **4-core minimum**, spent deliberately through the `JobSystem` autoload
(`shared/util/job_system.gd`) — the single place off-main-thread CPU work runs. It generalises the
pattern `ChunkManager` used to own privately (`Thread` + `Mutex` + `Semaphore`) into reserved lanes:

| Logical "core"      | What runs there                                                |
|---------------------|----------------------------------------------------------------|
| Main thread         | Overworld scene tree, physics, current-chunk finalization      |
| **STREAMING** (×~2) | Chunk generation / prefetch during exploration                 |
| **MINIGAME** (×1)   | The active minigame's heavy CPU (Icons TCG AI scoring)         |

Godot's main thread (scene tree, `_process`, physics, render submission) can't be split across
cores, and only one minigame runs at a time **with the overworld paused** (`GameLayerMgr` disables
the parent's process), so the two lanes are naturally time-exclusive with the main thread's two
modes (exploring vs. in a minigame). "Reserve a core" therefore means a dedicated worker lane for
pure-CPU work, not CPU affinity.

- **Sizing**: `workers = max(OS.get_processor_count() - 1, 1)` (leave the main thread a core),
  split into 1 MINIGAME worker + the rest STREAMING (≥1). Under 4 cores it `push_warning`s and runs
  a degraded (oversubscribed) layout rather than failing.
- **API**: `submit_streaming(compute, on_done, sort_key)` / `submit_minigame(compute, on_done)` queue
  a **pure** compute Callable (no scene-tree access) on a lane; `pump()` (called every frame) delivers
  completed results to `on_done` on the main thread within a per-lane budget, nearest-first by
  `sort_key`, skipping callbacks whose target was freed (so a map swap mid-flight is safe).
- **Consumers**: `ChunkManager` streams chunks on the STREAMING lane (see "Infinite Biome Map").
  `TCGMatchManager._decide_ai_play` runs the AI's play-phase planning on the MINIGAME lane while a
  minigame layer is open (set via `GameLayerMgr.push/pop_layer → JobSystem.set_minigame_active`),
  keeping the match UI responsive; it falls back to a synchronous call otherwise (e.g. unit tests).
- **Thread-safety**: compute Callables only read immutable, pre-warmed procgen state; the lazy caches
  they touch (`BiomeMap._ensure`, `ChunkScatter._patch_noise`) are mutex-guarded for concurrent
  workers, and `FastNoiseLite` sampling is read-only.

## Renderer

Compatibility (OpenGL 3.3). No advanced 3D features required for the current shell.

### Overworld performance budget

The Compatibility renderer does **no 3D batching** — every visible MeshInstance3D surface
is its own draw call — so the overworld's cost is dominated by *instance count ×
per-instance mesh count × tessellation*. The budgets and rules live in CLAUDE.md ("Scene
Efficiency Standards"); the enforcement points here are:

- **Primitive tessellation is always explicit.** Every SphereMesh / CylinderMesh /
  CapsuleMesh in the prop and NPC scenes sets `radial_segments` (and `rings`) — Godot's
  defaults (sphere 64×32 ≈ 4k tris) are ~25× what the flat-shaded toon look needs. Caps:
  spheres ≤ 12/6 (8/4 for small decorations like berries/petals), cylinders ≤ 10 (6 for
  thorn cones), capsules ≤ 10/4.
- **Scattered content is distance-culled at spawn.** `WorldBuilder.apply_distance_culling`
  sets `visibility_range_end` on every `GeometryInstance3D` under a scattered root
  (`VEG_VISIBILITY_RANGE` = 200 world units for vegetation/mushrooms,
  `NPC_VISIBILITY_RANGE` = 300 for path NPCs). Fade modes are disabled (the toon
  ShaderMaterial doesn't dither), so the pop is hidden by the depth fog —
  `DayNightCycle`'s day fog-density floor (0.0025) and the zone profiles' fog density
  scales (keep ≥ 0.5; `ZoneProfiles`, edited in the Zone tab) are tuned against the cull
  radius; retune them together.
- **Scatter density knobs.** The succession sim's `GLOBAL_CAP` (5,400 simulated plants —
  raised 50% by the vegetation-density initiative; record fresh Measure Scene Costs numbers
  with any further change) and per-layer `LAYER_BUCKET_CAPS` (`VegetationSuccession`), plus
  each species' `density` in its zone profile. Sun **shadows stay disabled by default**
  (the performance budget), but can be opted into for experimentation via the pause
  menu's Video panel (Shadow Quality + Object Shadows) — `DayNightCycle._apply_shadow_settings`
  reads `VideoSettings`. Fog stays exponential depth fog (never
  volumetric), and the static `Environment` properties (tonemap, adjustments, glow
  constants) are applied once per environment resolve (`_apply_static_environment`), not
  per frame.
- **Measure, don't guess:** Pause → Performance → "Measure Scene Costs" (see the
  Performance panel section) before and after any change that adds scene content.

Future performance work (documented, not yet built): MultiMesh impostors for vegetation
beyond the cull range (the far field currently just culls away); fewer decoration meshes
per bush (8 berries / 6 thorns could halve vegetation draw calls); merging each prop's
static meshes into a single ArrayMesh with a vertex-color toon path (the biggest
draw-call win, but it conflicts with per-part material overrides); and replacing the
per-plant `Area3D` interaction spheres with a single player-side proximity query if CPU
physics ever shows up in the panel (thousands of static bodies sit in the broadphase).

## GLB Art Assets — the Model dressing pipeline

The hand-authored low-poly GLBs under `ff27/assets/{terrain,gear,props}/` replace the old
AI-generated **primitive placeholder** meshes (Cylinder/Sphere/Box toon prims baked into the prop
`.tscn`s) without rewriting any scene or spawner. The mechanism mirrors the existing
`RockMeshBuilder` / `AquaticMeshBuilder`:

- **`ModelMeshBuilder`** (`ff27/scripts/model_mesh_builder.gd`) — `dress(inst, entry)` is a no-op
  unless the catalogue `entry` carries a **`model`** field (a `res://…glb` path). When it does, it
  hides the scene's placeholder `MeshInstance3D`s and parents the GLB under a child named `Model`,
  uniform-scaled by **`model_height`** (fit the Y extent) or **`model_size`** (fit the largest extent,
  for flat items like path tiles/coins) via the GLB's native AABB — so models can be sized without a
  Godot session. Optional `model_scale` / `model_y` / `model_yaw` fine-tune. **Fallback-safe:** a
  missing/unloadable GLB leaves the placeholder visible.
- **One field, both consumers.** Because the build menu *and* the procedural scatter both resolve
  `SceneAssetRegistry.get_entry(id).scene` then call the dressing builders, adding `model` to a
  registry entry flows the GLB to **both** the dev build menu and the procedural generation. The
  `ModelMeshBuilder.dress()` call sits at all five spawn seams: `WorldBuilder._spawn_vegetation` /
  `_spawn_mushroom`, `ChunkManager._spawn_row`, and `BuildModeController`'s placement + thumbnail
  paths. (The build-menu paths also gained the previously-missing `AquaticMeshBuilder.dress()` for
  parity.)
- **`model_keep_overlay`** keeps the procedural meshes inside a harvest container (`Berries` /
  `Blossom` / `Mushrooms`) visible *over* the GLB body — used where the gameplay bit has no GLB
  (fruit, berries, palm coconuts).
- GLBs keep their **own authored (textured) materials** — the toon shader is not re-applied.
- New decoration entries (the bulk of the GLB set) wrap a lightweight scene: `tree_oak` / `bush_plain`
  / `rock` (collider + harvest kind, so they chop/mine) or the bare `ff27/scenes/props/model_prop.tscn`
  (small collider, no harvest) for loot/gear set-dressing. All are placeable from the dev menu's
  Objects tab; they are **not** added to the biome scatter tables (set-dressing only — add an id to a
  `ZoneProfiles` layer table to scatter it).

### Asset mapping (what was replaced)

| System | Existing id(s) | GLB(s) |
|---|---|---|
| Oak / Pine / Willow trees (+variants) | `tree_oak*`, `tree_pine*`, `tree_willow*` | `Tree*` / `Pine*` / `Twisted Tree*` (one variant each) |
| Palm | `palm_tree` | `Palm Trees.glb` (+ coconut overlay) |
| Fruit trees | `fruit_tree_apple/plum/peach/pear/cherry/orange/mango/frostplum/bogfig` | deciduous GLB body (`Tree*`/`Birch`/`Maple`) + procedural fruit overlay |
| Plain / thorn / berry bushes | `bush_plain*`, `bush_thorn*`, `bush_*berry` | `Bush.glb` / `Bushes.glb` (berries keep procedural overlay) |
| Flowers (10) | `flower_*` | `Flower Single/Petal/Group/Flowers.glb` |
| Herbs (9) | `herb_*` | `Plant`/`Fern`/`Clover.glb` |
| Grass tufts | `grass_tuft_*` | `Grass.glb` / `Tall Grass.glb` |
| Mushrooms (5) | `mushroom_*` | `Mushroom.glb` / `Mushroom Laetiporus.glb` |
| Base rock | `rock` | `Rock Medium.glb` |
| Worn gear | `sword`,`hunting_bow`,`shield`,`leather_armor`,`maras_amulet` | `Sword`/`Wooden Bow`/`Shield Round`/`Armor Leather`/`Necklace.glb` |
| New dev-menu decorations | `deco_*`, `prop_*` (≈99 entries) | every remaining terrain/props/gear GLB (dead trees, birch/maple, pebbles, rock paths, skulls, coins, crowns, all weapons/armor/shields/keys, …) |

### Gaps — still AI-generated / placeholder (no matching GLB)

- **Berry bushes:** no per-colour berry GLB — bodies are swapped, the coloured berries stay procedural.
- **Fruit on fruit trees:** no individual fruit GLBs — procedural fruit overlay retained.
- **Cactus** (`fruit_tree_cactus`): no cactus GLB — fully procedural.
- **Mineral / ore / gem rocks** (`rock_ore_*`, `rock_gem_*`): keep the faceted `RockMeshBuilder` mesh +
  tinted blobs (no ore/gem GLBs).
- **Onion / leeks herbs:** no allium GLB — mapped to generic plant models.
- **Reed / cattail:** keep the `AquaticMeshBuilder` blades (no aquatic GLBs).
- **Worn helmet & arrow quiver:** no GLB — procedural.
- **Decoration props with no GLB:** `barrel`, `bench`, `market_stall`, `lantern_post`, `sign_post`,
  `spawn_marker`, and the functional terminals (`normal_chest` — animated lid, `crafting_bench`,
  `cooking_station`, `card_table`, `access_point`) keep their primitive meshes. (`Chest.glb` ships as a
  separate static `prop_chest` decoration; the animated chest terminal is unchanged.)
- **System-B runtime harvestables** (`harvesting/*_harvestable`) build geometry from
  `HarvestMeshLibrary` at runtime — not a scene mesh swap; out of scope here.
- **Creatures** (`Deer/Fox/Horse/Stag/Wolf.glb`): belong to the wander/NPC system, not static
  placement — left for a follow-up.

> **Budget caveat (per CLAUDE.md):** GLBs are denser than the toon primitives. The scatter caps
> (`VegetationSuccession.GLOBAL_CAP`, `ChunkScatter.CHUNK_CAP`) and distance culling are unchanged and
> the GLBs import with LODs, but a **Pause → Performance → "Measure Scene Costs"** pass should be run
> in-editor (no Godot in CI) before relying on these in shipping maps.

## Current State

Procedural festival overworld (terrain, guild HQs, NPCs, gates, chests, props) with a
day/night cycle and zone HUD. Vegetation (trees, bushes, rocks) is procedurally scattered
from a paintable per-zone vegetation mask rather than hand-placed. The overworld is now a **persistent shell over a swappable
map**: the player, camera, HUD, and managers are reused across maps while `MapRouter` hot-
swaps the ground plane + asset layout under `MapContainer`, with the current map persisted in
the save. To add an area, author a new `OverworldMap` scene (+ optional `MapDefinition`) and
register it in `MapRouter.map_scenes`. Future: portals/gates that call `load_map()`, and
generalising the zone grid beyond the fixed 3×3 layout.
