# Empire Icon — Real-Time Strategy Layer

Empire Icon is the fourth mini-game layer. Like **IconsTD**, it reuses the **Icons & Minions**
card data (and the FF27 3D overworld assets) wholesale, but plays as a **3D isometric RTS**
in the spirit of *Age of Empires* / *Empire Earth*. Scoped to **Season 25** for now
(S26/S27 ignored, exactly like IconsTD).

You are the **deity** watching over a civilization drawn from one of the six S25 guilds.
Gather resources, build camps and a command center, research a gear tech-tree, level your
civilization through the rarity tiers, summon hero Icons, and crush a rival faction.

## Where it lives (mirrors IconsTD)

- `addons/empire_icon/` — the plugin: `plugin.cfg`, `plugin.gd` (`EditorPlugin` that
  self-registers at runtime), `empire_icon_entry.gd` (the `IMiniGame` implementation).
  Registered via `core/plugin_loader.gd::_FIRST_PARTY_PLUGINS` (id `&"empire_icon"`), so it
  appears in the CyberGIRL MiniGames panel exactly like Icons & Minions and IconsTD.
- `empire_icon/scripts/`, `empire_icon/scenes/`, `empire_icon/types/` — menus, the match,
  the simulation, input controllers, and EI-specific resource classes.
- `empire_icon/scripts/empire_icon_save_manager.gd` — the `EmpireIconSaveManager` autoload
  (chosen faction, hero deck, match record). Serialized through the plugin save pipeline
  (`EmpireIconEntry.extract_save/load_save` → `SaveOrchestrator`), so `SaveManager` needs no edits.

You can delete `empire_icon/` and `addons/empire_icon/` and the rest of the project still works.

## Reusable components flagged & extracted

The user asked us to flag anything that should become a reusable component so this scales.
These were extracted into `shared/` so IconsTD, the TCG 3D board, and future layers can reuse them:

| Component | Path | Why it's shared |
|---|---|---|
| **UnitModelFactory** | `shared/util/unit_model_factory.gd` | Builds a primitive 3D model from a `CardDefinition`: body shape per card class, **faction fill color on the faces + rarity color on the edge border**, cached by card_id. Any layer that needs a 3D avatar of a card uses this. |
| **WorldPicker** | `shared/util/world_picker.gd` | Camera + mouse → terrain/world raycast (`pick_ground`, `pick_body`). Generalizes the private `_raycast_terrain()` that was buried inside FF27's `build_mode_controller.gd`. |
| **RTSCameraRig** | `shared/3d/rts_camera_rig.gd` | Self-contained isometric pan/zoom/rotate rig (Camera3D). Extracted from the RTS-mode logic embedded in FF27's `player_controller.gd` so it can be dropped into any 3D scene without the FF27 player. |
| **CardDefinition 3D fields** | `shared/types/card_definition.gd` | Added an optional `@export var model_shape` + `model_scene` so cards can carry a 3D representation. **Additive and non-breaking** — defaults keep every existing card valid. |

> Follow-up reuse candidates (left as-is for this bootstrap, noted here): the FF27
> `HarvestableStructure` scatter could expose a headless "harvest world provider"; the TCG
> `SpecialResolver` preview math could back the 3D ability reticle.

## The 3D model convention

Per the design: "all cards need 3D models attached." `UnitModelFactory.build(card)` returns a
`Node3D` made of geometry primitives:

- **Shape by class**: Villager (common) = short cylinder, Fighter (odd) = box, Hero (rare/exotic)
  = capsule, Building = box. (Overridable via `CardDefinition.model_shape` / `model_scene`.)
- **Faces** painted with `Constants.GUILD_FILL_COLORS[faction]`.
- **Edge border** rendered as a slightly-scaled inverted-hull outline mesh in
  `Constants.RARITY_COLORS[rarity]` (cheap, Compatibility-renderer friendly — no per-edge geometry).
- Primitive tessellation is held to the CLAUDE.md budgets (sphere ≤ 8/4, cylinder ≤ 10, capsule ≤ 10/4).

Models are cached per `card_id`; instances `duplicate()` the cached template.

## Card → RTS role translation

Everything derives from the existing S25 `CardDefinition` / `CardAbility`, exactly like
IconsTD's tower translation:

| Rarity (civ tier) | RTS role | Where it comes from |
|---|---|---|
| **Common** | **Villager** — gathers resources | spawned at the command center |
| **Odd** | **Fighter** — recruited combat unit | recruited at the command center |
| **Rare** | **Hero Icon** | summoned, one per civ level-up |
| **Exotic** | **Hero Icon** | summoned, one per civ level-up |

| Unit property | Source |
|---|---|
| HP / attack / shield / speed | `CardDefinition.hp/attack/defense/speed` via `TCGCardInstance` |
| Attack range | `attack_ability.attack_type` (MELEE short, RANGED long, SPELL longest) |
| Attack element / procs | `attack_ability.element` / `elemental_chance` / `stack_count` (shared `EffectElements`) |
| Move speed | scaled from `card.speed` |
| Population cost | by rarity (villager 1 → hero 4) |

- **Gear cards** (`CardClass.GEAR`) populate the **tech tree** at the command center, grouped by
  rarity tier. Researching a node applies its stat/keyword bonuses to all friendly units of that
  faction.
- **Special cards** (`CardClass.SPECIAL`) become the deity's **god abilities** (keys 1–8).

## Maps & terrain (`EITerrain`)

Matches play on a **bounded, procedurally generated** map (not the FF27 streamed world).
`EITerrain.configure(map_type, seed, half_size)` bakes an elevation grid from a map-type formula,
then builds one vertex-colored terrain mesh (single draw call) + a water plane. Height/land queries
bilinear-sample the same baked grid the mesh is built from, so units stand and the cursor picks
exactly on the visible surface (`WorldPicker.pick_terrain` ray-marches `EIWorld.get_height_at`).

Four map types ship, each a menu option:

| Type | Shape |
|---|---|
| **Island** | one central landmass, irregular coast, open sea around it |
| **Meadows** | land almost to the edge, gentle rolling hills, thin water rim |
| **Archipelago** | scattered islands in open water |
| **Highlands** | large land mass with tall ridged hills |

Bases are placed on land near opposite corners (scanning inland to the coast on islands);
building on water is rejected; units wade on the water surface (`get_height_at` clamps to the
waterline). This is structurally compatible with swapping in `TerrainGenerator` later — the seam is
`EIWorld.get_height_at` plus the `EITerrain.build_*` mesh calls.

`EIResourceNode` clusters (tinted primitives) scatter on **land only**, biased by elevation
(food/wood on the low coast, stone/metal on high ground). Swapping in the FF27
`RockHarvestable` / `OreVeinHarvestable` / tree & bush prop scenes is the remaining art seam
(`EIWorld._spawn_resource_node`). Harvestable drops map to the four RTS resources:

| RTS resource | Harvest source (overworld) |
|---|---|
| **Food** | vegetation (berries/nuts/fruit) — any biome's edible scatter |
| **Wood** | vegetation (trees/bushes → logs/sticks) |
| **Stone** | rock clusters (`RockHarvestable`) |
| **Metal** | ore veins (`OreVeinHarvestable`) |

Resources drop off at the faction's **single consolidated Camp** (or the command center — both
accept all four resources, AoE-town-center style). The three old per-resource camps (Food / Logging
/ Mining) were collapsed into **one camp building** themed per guild — Imperial Camp, Mage Camp,
Recycler Camp, Bard Camp, Gourmet Camp, Bandit Camp (`EILibrary.CAMP_NAMES`, resolved through
`EILibrary.display_name_for`). Villagers gather → carry to the nearest camp/command-center → deposit
into the per-match `EIEconomy` ledger.

> The per-match economy is its own ledger (`EIEconomy`), **not** the persistent `ResourceInventory`
> autoload — match resources are transient and must never pollute the FF27 crafting inventory.

## Buildings

| Building | Role |
|---|---|
| **Command Center** (guild HQ model) | spawn villagers, recruit fighters, research the tech tree, purchase civ level-ups; accepts all resources |
| **Camp** (per-faction name) | one consolidated resource drop-off near a cluster (accepts all four resources) |
| **Outpost** (per-faction name) | garrison up to **5 fighters**; fires one ranged homing projectile/sec **per garrisoned fighter** (DPS scales with the count). Garrisoned fighters are invulnerable until the outpost falls, then they spill back out |
| **Farm** | garrison up to **5 villagers**; produces food/sec scaling with the garrisoned villager count |
| **Tent** | raises the population cap |

Per-faction names live in `EILibrary.CAMP_NAMES` / `OUTPOST_NAMES` (Imperial Outpost, Mage Tower,
Recycler Outpost, Firedancer Outpost, Griller Outpost, Pirate Outpost). Garrison data is authored on
`EIBuildingDef` (`garrison_kind`/`garrison_capacity`/`attack_range`/`projectile_damage`/
`fire_interval`/`food_per_villager`); the behavior lives in `EIBuilding` (outpost fire via
`EIProjectile`, farm food deposit), and units carry a `garrisoned` flag (`EIUnit.enter_garrison` /
`leave_garrison`, `is_targetable`/`is_selectable`).

Placement reuses a ghost-preview/terrain-anchor flow (`EIPlacement`, modeled on FF27's
`BuildModeController`): a translucent model follows the cursor on the terrain, left-click commits if
resources allow, right-click cancels. An invalid (red) ghost shows a cursor-following **reason**
("Insufficient resources", "Cannot build on water", "Too close to a building", "Blocked by
resources", "Out of bounds") sourced from `EIWorld.placement_reason` via `EIPlacement.reason`.

**Garrison command:** select a fighter (or villager) and right-click a friendly outpost (or farm) to
garrison it.

## Civilization levels (rarity tiers)

`Common → Odd → Rare → Exotic`. To advance a level you must first **research every gear node of the
current tier** in the tech tree, then **purchase the level-up** (costs resources, takes **30 s**).
Each level-up:

1. unlocks the next tier's units/recruits,
2. **summons one hero** from your 4-hero deck,
3. **unlocks two more god abilities**.

Four tiers × 2 = **8 god abilities** → bound to keys **1–8**.

## God abilities (the deity)

`EIGodAbilities` owns the 8 ability slots (sourced from the faction's SPECIAL cards), each with a
**120 s cooldown**. Pressing **1–8** arms that ability and shows a **3D targeting reticle** on the
terrain (`EIAbilityTargeter`); left-click casts at the aimed point, right-click cancels. Effects
(area damage/heal/buff) reuse the shared element pipeline.

## Factions & AI

Six playable factions = the six S25 guilds (Imperial Legion, Mages Guild, Trashfighters, Bards
College, Gourmet Guild, Shadow Legion). The player picks one in skirmish setup; `EIAIController`
drives a rival faction (economy → army → attack loop, flavored by `AIPersonalityMode`).

## Controls

- **Left-drag** marquee box-select; **left-click** single-select.
- **Right-click** issues context command (move / gather / attack / **garrison** a friendly
  outpost/farm). Right-clicking a resource node flashes a **highlight ring** on it and floats the
  resource name.
- **1–8** arm god abilities. **Build menu** (HUD) arms building placement.
- Camera: WASD / edge-pan, scroll zoom, Q/E rotate (RTSCameraRig).

## HUD & on-map feedback

- **Cost captions** sit under every economy/build button (spawn villager, recruit fighter, research,
  level up, and every building), formatted by `EILibrary.format_cost` and tinted **red when
  unaffordable**. Research/level-up captions track the current tier's next node/advance cost.
- **Hover panel** (`EIMatchController._hover_pick` → cursor-following `PanelContainer`): hovering a
  villager/fighter/hero shows its name, HP, current activity ("Harvesting Wood", "Returning Wood",
  "Idle", "Attacking", "Garrisoned") and any carried resources; hovering a resource node shows its
  name + amount remaining; hovering a building shows HP and (for outposts/farms) the garrison count.
  Only entities the player can currently see (not fogged) are hoverable.
- **Placement error text** follows the ghost when a build is invalid (see Buildings, above).

## Fog of war

`EIFogOfWar` (one Node3D under the match world). The old atmospheric depth fog is **off**; visibility
is now a true RTS fog of war: you see only around your own units and buildings.

- A tiny RGBA **vision texture** (R = currently visible, recomputed each ~0.2 s from friendly sight
  radii; G = ever-explored, sticky) is stamped on the CPU and uploaded via `ImageTexture.update`.
- A **terrain-conforming overlay mesh** with an inline spatial shader samples that texture by world
  XZ: unexplored ground is near-opaque dark, explored-but-unseen ground is a dimmer haze (map
  memory), and ground inside a friendly sight radius is fully clear.
- `EIWorld._apply_fog_visibility` hides what you can't see: enemy **units** only while currently in
  sight; enemy **buildings** and **resource nodes** until first explored (then remembered). Sight
  radii: `VISION_UNIT`/`VISION_HERO`/`VISION_BUILDING`/`VISION_HQ` on `EIWorld`.

## Engine layout

- `ei_match.tscn` / `EIMatchController` — the match root (Control → nested `SubViewport`
  `own_world_3d` holding the 3D world + `RTSCameraRig`, plus the HUD). Owns the sim tick,
  input routing, win/lose, and reports `match_finished(map_id, won)`.
- `ei_terrain.gd` (`EITerrain`, RefCounted) — bounded procedural map generator: bakes the elevation
  grid per map type, builds the terrain mesh + water, and answers height/land/nearest-land queries.
- `ei_world.gd` (`EIWorld`, Node3D) — builds the field (via `EITerrain`) + lighting + resource scatter
  + buildings + units, and serves the sim helper API (height, spawn, camps, target acquisition, area
  effects, win/lose).
- `EIEconomy`, `EIFactionState`, `EICivProgression`, `EIUnit`, `EIBuilding`, `EIGodAbilities`,
  `EIAIController` — the RefCounted/Node sim classes.
- `EIProjectile` (`scripts/sim/`) — the homing bolt a garrisoned outpost fires.
- `EIFogOfWar` (`scripts/world/`) — vision texture + conforming fog overlay + visibility queries.
- `ei_library.gd` — code-defined building defs, civ config, resource mapping, and skirmish maps
  (migrate to `.tres` later, exactly like `td_level_library.gd`).

## Not yet done / follow-ups

- Maps/buildings/abilities as `.tres` resources; EI tuning into a Constants facade
  (`tower_defense_constants.gd` sibling).
- Pathfinding is simple steering (no baked NavMesh — the editor isn't available to bake one);
  upgrade to `NavigationServer3D` later.
- Authored per-faction starting rosters, richer AI (the AI does not yet build/use camps, outposts,
  or farms), formations, multiplayer.
- Performance pass with Pause → Measure Scene Costs once the scene ships real scatter.
</content>
