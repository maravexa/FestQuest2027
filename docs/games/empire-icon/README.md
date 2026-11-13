# Empire Icon — Real-Time Strategy Layer

Empire Icon is the fourth mini-game layer. Like **IconsTD**, it reuses the **Icons & Minions**
card data (and the FF27 3D overworld assets) wholesale, but plays as a **3D isometric RTS**
in the spirit of *Age of Empires* / *Empire Earth*. Scoped to **Season 25** for now
(S26/S27 ignored, exactly like IconsTD).

You are the **deity** watching over a civilization drawn from one of the six S25 guilds.
Gather resources, build camps and a command center, research a gear tech-tree, level your
civilization through the rarity tiers, summon hero Icons, and crush a rival faction.

Current foundation contracts and checks: [verification](verification.md),
[effects/audio](presentation.md), and [authoritative world decision](../../architecture/decisions/0193-empire-authoritative-world-foundation.md).

## Where it lives (mirrors IconsTD)

- `addons/empire_icon/` — the plugin: `plugin.cfg`, `plugin.gd` (`EditorPlugin` that
  self-registers at runtime), `empire_icon_entry.gd` (the `IMiniGame` implementation).
  Registered via `core/plugin_loader.gd::_FIRST_PARTY_PLUGINS` (id `&"empire_icon"`), so it
  appears in the CyberGIRL MiniGames panel exactly like Icons & Minions and IconsTD.
- `empire_icon/scripts/`, `empire_icon/scenes/`, `empire_icon/types/` — menus, the match,
  the simulation, input controllers, and EI-specific resource classes.
- `empire_icon/scripts/empire_icon_save_manager.gd` — the `EmpireIconSaveManager` autoload
  (chosen faction, hero deck, match record). Stored in its own active-profile document. Plugin save payloads remain legacy migration inputs; terminal receipts commit a run once into its initiating profile.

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
| **LazyLoader** | `shared/util/lazy_loader.gd` | Frame-budgeted batch runner: generalizes `CardBrowserController`'s progressive reveal. Offloads each job to JobSystem's background lane when present (decode off-thread, build on the main thread within JobSystem's finalize budget), else runs a few per frame. The shared "load a grid of assets without freezing the game" primitive. |
| **ImagePickerGrid** | `shared/ui/image_picker_grid.gd` | A reusable "pick a picture already in the project" thumbnail grid built on `LazyLoader` (scan + instant cells + lazy thumbnails + Upload + selection). Used by both EI editors; ready for any other shop/editor asset picker. |
| **RarityXPBar** | `shared/ui/rarity_xp_bar.gd` | The rarity-coloured **level + XP bar** lifted out of the unit popup: a `VBoxContainer` with a tier-coloured level label, a rarity-coloured fill `ProgressBar`, and an XP caption, driven by `set_progress(level, xp, xp_to_next, is_max)`. Static `rarity_color_for_level()` / `rarity_name_for_level()` share the level→rarity ladder. `EIBuildingPanel`'s unit/ship popups consume it, and **IconsTD's tower info popup** uses it for tower leveling. |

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

**Authoring a unit's 3D object.** The primitive is only the *default*. Each card can override it with a
real model via `CardDefinition.model_shape` / `model_scene` — fields that live on the **Icons & Minions**
card (not this layer), so the association is shared. Edit them in the **Card Editor's Card3D panel** (see
`docs/games/icons-tcg/presentation-and-input.md` → "Card3D"): a 3D turntable preview + a Select Object picker that maps any
project GLB onto `model_scene` and saves it to the card's `.tres`. `UnitModelFactory.build()` instantiates
that `model_scene` when present (and `ei_unit.gd` then drives its baked clips through `HumanoidAnimator`),
otherwise falls back to the primitive. The editor previews with `UnitModelFactory.build_fresh()` (the
uncached variant).

**Default unit model + animation wiring.** Every **ICON and MINION** card now ships `model_scene` set to
the shared **`Superhero_Female_FullBody`** rig (GEAR / SPECIAL cards keep no model — they are tech-tree /
god-ability cards, not units), so RTS units render as that animated humanoid instead of the primitive.
`EIUnit._build_visual()` spins the model **180° about Y** so its +Z front leads the `look_at()`-steered
travel direction (a raw model faces backward — the moon-walk; same flip the dock ships use). `EIUnit`
drives the rig through `HumanoidAnimator`: **attacking → `OverhandThrow`** (`request_action(THROW)` each
swing), **harvesting wood/stone/metal → `TreeChopping_Loop`**, **harvesting food → `Fixing_Kneeling`**,
**building/repairing → `Fixing_Kneeling`** (the harvest/build clips are sustained loops via
`set_loop_action`, held while the worker stands in place and dropped while it walks), and **carrying a
load → `Walk_Carry_Loop`** — a WALK-replacement clip driven by `HumanoidAnimator.set_carrying(has_carry())`
each frame (the new `HumanoidClipMap.CARRY` logical state; falls back to the ordinary WALK on a rig
without it), so a worker hauling resources back to a drop-off plays the carry-walk. The clips come from
the auto-merged UAL packs the Universal Base rig matches; primitive units (null animator) are unaffected.
> Note: this makes every unit a skinned humanoid (4 `MeshInstance3D` + a `Skeleton3D` each) — see
> `docs/systems/character/animation.md` §8 on the draw-call budget for mass RTS units; LOD-to-primitive at
> distance is the documented mitigation if a large battle gets tight. Re-run Pause → Measure Scene Costs.

## Card → RTS role translation

Everything derives from the existing S25 `CardDefinition` / `CardAbility`, exactly like
IconsTD's tower translation:

| Rarity (civ tier) | RTS role | Where it comes from |
|---|---|---|
| **Common** | **Villager** — gathers resources | summoned at the command center |
| **Odd** | **Fighter** — combat unit | summoned at a **barracks** (its level-gated 3-unit roster) |
| **Rare** | **Hero Icon** | summoned, one per civ level-up |
| **Exotic** | **Hero Icon** | summoned, one per civ level-up |

| Unit property | Source |
|---|---|
| HP / attack / shield / speed | `CardDefinition.hp/attack/defense/speed` via `TCGCardInstance` |
| Attack range | `attack_ability.attack_type` (MELEE short, RANGED long, SPELL longest) |
| Attack element / procs | `attack_ability.element` / `elemental_chance` / `stack_count` (shared `EffectElements`) |
| Move speed | scaled from `card.speed` |
| Population cost | by rarity (villager 1 → hero 4) |

- The **tech tree** is now the faction's authored **research items** (per building + level — see
  "Research Tree Editor" / "Runtime: research items ARE the in-match tech tree"), which replaced the old
  gear-card-by-rarity research. A research item can still be *seeded from* a `CardClass.GEAR` card (name +
  art), but its buffs are tuned in the Research Tree Editor and applied to friendly units on completion.
- **Special cards** (`CardClass.SPECIAL`) become the deity's **god abilities** (keys 1–8).

## Maps & terrain (`EITerrain`)

Matches play on a **bounded, procedurally generated** map (not the FF27 streamed world).
`EITerrain.configure(map_type, seed, half_size)` bakes an elevation grid from a map-type formula,
then builds one vertex-colored terrain mesh (single draw call) + a water plane. Height/land queries
bilinear-sample the same baked grid the mesh is built from, so units stand and the cursor picks
exactly on the visible surface (`WorldPicker.pick_terrain` ray-marches `EIWorld.get_height_at`).

Five map types ship, each a menu option:

| Type | Shape |
|---|---|
| **Island** | one central landmass, irregular coast, open sea around it |
| **Meadows** | land almost to the edge, gentle rolling hills, thin water rim |
| **Archipelago** | scattered islands in open water |
| **Highlands** | large land mass with tall ridged hills |
| **Fastest8** | **hub-and-spoke arena** — a central hub + 8 spokes (4 cardinal + 4 diagonal), each joined by a **thin land bridge** and capped by a wide command-center **pad**, with a glowing **lava sea** in the gaps |

### Fastest Map 8 (the "fastest map" test arena)

`EITerrain.MapType.FASTEST8` (map id `ei_fastest_map_8`, half_size 220) is a StarCraft-"fastest-map"-style
money map for **fast civ-research / build-order testing**. Its elevation is DETERMINISTIC (not
noise-driven): `_fastest8_land_field(x,z)` unions a hub disk, 8 thin bridges, and 8 pad disks (sized by
the `FASTEST8_*_FRAC` constants) into a signed "landness" field that `_raw_elevation` ramps smoothly
across the coast; everything off the silhouette drops to a deep floor rendered as **lava** — the water
plane is recolored red + **emissive** via the per-map `water_albedo` / `water_emission` /
`water_emission_energy` / `water_roughness` overrides on `EITerrain` (defaults keep the classic blue sea).

Each of the 8 spoke pads is ringed by four **OVERSIZED landmark resources** (a large tree / boulder /
**gold** ore vein / berry bush — one per side), each holding `EILibrary.LARGE_RESOURCE_AMOUNT` (**55,555**)
so a spoke can bankroll a whole progression test. `EIWorld._plan_fastest8_landmarks` seeds them at EVERY
spoke (occupied or not) so the arena is symmetric; they render at their full size via the new
`scale_override` visual key on `EIResourceNode` (independent of the yield-derived size). A light
procedural scatter still dresses the land.

Bases are seated on the 8 spoke pads (`EITerrain.fastest8_base_positions`, spread across non-adjacent
spokes by `EIWorld._compute_base_positions`); the classic procedural maps still place bases on land near opposite corners, **set back from the shore** so the (larger) command
center sits fully on land instead of half on the water: `EIWorld._base_position` walks inland from the
first coast point until the command center's whole footprint clears the coast (`_footprint_on_land`).
Building on water is rejected; units wade on the water surface (`get_height_at` clamps to the
waterline). This is structurally compatible with swapping in `TerrainGenerator` later — the seam is
`EIWorld.get_height_at` plus the `EITerrain.build_*` mesh calls.

`EIResourceNode`s scatter on **land only** (`EIWorld._scatter_resources`, one pass per kind):

| RTS resource | Scatter | Per-node yield |
|---|---|---|
| **Wood** | a forest of **lightweight trees** (trunk + foliage from shared cached meshes, no collision), sized by their yield. **No longer distance-culled** — trees (and every harvestable resource) now stay visible across the whole field for the far-seeing isometric camera (see Performance note) | **30–50** each |
| **Food** | scattered bush props, low-coast biased | 120 each |
| **Stone** | **random-sized clusters** of **1–20** rock props | **60–80** per rock |
| **Metal** | random-sized clusters of 1–20 ore rocks, each a **random ore variant** (Iron / Copper / Tin / Silver / Gold / Cobalt — all deposit Metal, tinted via `RockMeshBuilder`) | **60–80** per rock |

Because the forests are so dense, resource queries (gather target, cursor hover/pick, vegetation
clearing) go through a **uniform spatial hash** (`EIWorld._node_grid` / `nodes_near()`), never an
O(all-nodes) scan; only rock/ore nodes live in the small `_blocking_nodes` list used by placement.

Resources drop off at the faction's **single consolidated Camp** (or the command center — both
accept all four resources, AoE-town-center style). The three old per-resource camps (Food / Logging
/ Mining) were collapsed into **one camp building** themed per guild — Imperial Camp, Mage Camp,
Recycler Camp, Bard Camp, Gourmet Camp, Bandit Camp (`EILibrary.CAMP_NAMES`, resolved through
`EILibrary.display_name_for`). Villagers gather → carry to the nearest camp/command-center → deposit
into the per-match `EIEconomy` ledger.

**Harvesting** is a deliberate **1 unit/sec** base rate (`EILibrary.GATHER_RATE`) for villagers and
fighters across all four resources (it was ~4×/sec, which filled stockpiles far too fast). A worker
**sticks to the resource it was told to gather**: when a node runs out it hops to the **nearest node
of the same kind** (`EIUnit.gather_res_kind` + `_seek_next_gather_node` → `EIWorld.nearest_resource_node`)
and keeps going — only a fresh command (which clears `gather_res_kind`) pulls it off, or it goes idle
when that resource is exhausted map-wide.

**Carried load is a per-kind stack you can MIX.** A unit's load is `EIUnit.carried` — a Dictionary of
`ResourceKind → amount` (not the old single `carry_res`/`carry_amount` pair, which silently relabelled
the whole stack: harvesting wood while carrying 5 stone turned it into 6 wood). A worker can carry
**multiple kinds at once** up to **`CARRY_CAPACITY` (10) TOTAL** — so harvesting 1 wood on top of 5
stone leaves it carrying **5 stone + 1 wood**, and each kind's amount is preserved. `_tick_gather` only
takes as much as there is room for (no node over-depletion), and on return `_deposit_load` drops every
carried kind the drop-off accepts (a camp / command center takes all four) into the `EIEconomy`. The
hover panel reads the mixed load ("Carrying 5 Stone, 1 Wood"). Fishing ships reuse the same stack with a
single `FOOD` entry.

**Deposit-on-command.** Beyond the automatic full-load return, **right-clicking a friendly camp or
command center with a carrying unit** issues `EIUnit.command_return(building)` (the controller checks
`EIUnit.can_deposit_at` → `EIBuilding.accepts_resource`): the unit walks over and **deposits its load
once it touches the building's border** (`interaction_radius()`), then goes idle. The drop-off lookup is
`EIWorld.find_nearest_dropoff(faction, kinds, pos)` (nearest camp/CC accepting any carried kind); a
remainder a drop-off can't take (a dock only takes food) keeps returning until it lands somewhere valid.

> The per-match economy is its own ledger (`EIEconomy`), **not** the persistent `ResourceInventory`
> autoload — match resources are transient and must never pollute the FF27 crafting inventory.

## Buildings

| Building | Role |
|---|---|
| **Command Center** (guild HQ model) | summons **villagers only**, research the tech tree, purchase civ level-ups; accepts all resources |
| **Barracks** (per-faction name) | summons **fighters**: each holds the guild's **three Odd minions**, gated by barracks level (Lv1 = 1 unit unlocked → Lv3 = all three). Upgradeable. Click it to open its summon/upgrade popup |
| **Camp** (per-faction name) | one consolidated resource drop-off near a cluster (accepts all four resources) |
| **Outpost** (per-faction name) | garrison up to **5 fighters**; fires one ranged homing projectile/sec **per garrisoned fighter** (DPS scales with the count). Garrisoned fighters are invulnerable until the outpost falls, then they spill back out |
| **Farm** | garrison up to **5 villagers** (villagers only); harvests on a slow **60 s cycle** — a **circular timer** fills over the farm, then it deposits food **per garrisoned villager scaled by the farm's LEVEL** (**10/unit at L1, +2/unit per level** → 10/12/14/16, so a level-1 farm tops out at 50 food/cycle and a level-4 farm at 80), **plus** any flat `FARM_FOOD_BONUS` research. The cycle length shortens with `FARM_CYCLE_SPEED` research (Guild Planting ×0.8). |
| **House** | raises the population cap by `pop_provided` (5) — and grants **another +5 per level-up**, so a levelled house is worth 5 × its level. (Data id stays `&"tent"`; only the display name is "House".) |
| **Dock** | shoreline ship yard — buildable **only on a coast** (straddling land + water), seated just **above the waterline** (raised out of the water, not submerged); produces the three water units; accepts **Food** so fishing boats deposit their catch |

Building footprints/sizes (tuned in `EILibrary.building_defs`): the **command center is 50% larger**
(footprint 5.25), **houses/tents are twice as large** (2.4), **farms are 3× larger** (6.6, low/flat
model height kept proportional), and the **dock is 2× larger** (footprint 4.8, auto model
height) — it was previously undersized. Footprint drives the placeholder model size, the (auto) model height,
placement spacing, the garrison radius, and the interaction border, so a building's logical and visual
size stay in step. Spawn offsets for the command center's starting villagers / barracks / heroes are
footprint-relative so nothing spawns inside the enlarged HQ.

Per-faction names live in `EILibrary.CAMP_NAMES` / `OUTPOST_NAMES` / `BARRACKS_NAMES`. Garrison data
is authored on `EIBuildingDef` (`garrison_kind`/`garrison_capacity`/`attack_range`/
`projectile_damage`/`fire_interval`/`harvest_interval`/`food_per_harvest`); the behavior lives in
`EIBuilding` (outpost fire via `EIProjectile`, farm harvest cycle + `EIRadialProgress` ring), and
units carry a `garrisoned` flag (`EIUnit.enter_garrison`/`leave_garrison`, `is_targetable`/
`is_selectable`). Each faction starts with an instant level-1 barracks so the AI can train fighters.

**Building level-ups.** *Every* building's popup carries a **Level Up** button (`EIBuilding.start_upgrade`,
a timed `EILibrary.BUILDING_LEVEL_SECONDS` level-up; cost scales off the building's base cost via
`EILibrary.upgrade_cost`). A level-up reinforces the structure (more max HP, fully repaired) and, for
a barracks, unlocks its next gated unit. **Building level is hard-capped at the civilization level**
(`EIBuilding.effective_max_level` = `min(def.max_level, civ.civ_level())`), so **until the command
center advances the civ, nothing else can level up** — the popup shows "Level up the Command Center to
raise the cap". The command center itself has no generic Level Up button; *its* level-up is the
**civilization advance** (Level Up in its popup, see below).

**Harvest aura (camps + command centers).** A camp / command center projects a translucent circular
**aura** on the ground (a fishing-circle-style disc, `EIBuilding._make_aura_disc`) — friendly units
gathering **anywhere inside it** harvest faster (`EIUnit._tick_gather` multiplies its rate by
`EIWorld.harvest_multiplier_at(faction, pos)`, the strongest covering aura; they don't stack). **Camps
give +10%, command centers +20%** (`EILibrary.CAMP_AURA_BONUS` / `COMMAND_CENTER_AURA_BONUS`). The
field **grows with the building's level** — `EIBuilding.aura_level()` is a camp's own level **1–4** and
a command center's `civ_level + 4` (sized as a **level-5–8 camp**, so a command-center aura starts
bigger and keeps growing with the civ), fed through `EILibrary.aura_radius_for_level`.

**Camp → Command Center upgrade.** A camp at its **max level (4)** grows an **"Upgrade to Command
Center"** button in its popup (`EIBuildingPanel._build_camp_conversion`). It is a **60 s timed task**
(`EILibrary.CAMP_TO_CC_SECONDS`, cost `CAMP_TO_CC_COST`, shown as a purple progress donut over the camp
via `EIBuilding.converting_to_cc` / `cc_conversion_fraction`); on completion `EIWorld.
convert_camp_to_command_center` **replaces the camp with a fresh level-1 command center** at the same
spot (which then carries the larger command-center aura). The new command center is **not** auto-made
the default HQ (use its popup's "Set as Default HQ").

**Construction is builder-driven** (no autobuild). A placed building starts as a **translucent ghost
at 1 HP**; every unit (villager / fighter / hero, no cap) told to build it adds **1 progress/sec**.
As progress climbs, the model **wipes up from the ground** (an inline construction shader) — the
**orange progress donut** over the building shows the % (no separate text label) — and its HP scales
from 1 → full. Per-building labour cost (`EIBuildingDef.build_cost`):
command center 100, barracks 30, outpost 25, camp 20, farm 18, tent 15. Damaged buildings fade under
a **black overlay** (0 → 80 % opacity as HP drops). Research a gear node now takes **20 s**.

**Repair & build-chaining.** A *finished but damaged* building is **repairable**: right-click it with
units (any role) and they walk over and heal it at **`EILibrary.REPAIR_RATE` (3) HP/sec each** — N
units repair at 3·N HP/sec (`EIBuilding.add_repair`/`needs_repair`, accumulated as whole HP off the
tracked damage). Repair reuses the **BUILD** state (`EIUnit._tick_build`), so the same right-click
that builds a ghost repairs a finished structure. And once a unit **finishes** a build, it
automatically **chains to the nearest friendly construction site still in sight**
(`BUILD_CONTINUE_RADIUS`, `EIWorld.nearest_construction`) instead of going idle, so a builder works
its way across a cluster of placed ghosts; it idles only when none is in range.

**One progress bar per building — with a queue.** A building runs only **one timed task at a time** —
it can't research and spawn at once, nor level up while producing. `EIBuilding.can_produce()` blocks
production during a level-up and `can_upgrade()` blocks a level-up during production; the command
center's **Spawn Villager / Research / Level Up** are made mutually exclusive in `EIFactionState`
(`try_spawn_villager` / `try_research` / `try_start_level_up`). But rather than just greying the
blocked button, a building **busy producing units lets you QUEUE the next task**: clicking Research /
Level Up while it is spawning sets a single deferred-task slot (`EIBuilding.queue_task` →
`queued_task`, `&"level_up"` for any building, `&"research"` for the command center), and the building
fires it automatically once production ends (`_try_start_queued_task`, routed back through the faction
state so resources are spent the same as a manual click). The popup button reflects the slot —
"Queue …" → "Queued ✓ (tap to cancel)" — and tapping it again toggles the queue off
(`_cc_research_or_queue` / `_cc_levelup_or_queue`, the generic building Level Up in
`_build_building_levelup`, `_update_research_button` / `_update_cc_levelup`).

**Faction perimeter border + interaction padding.** Every building carries a translucent
**faction-colored perimeter ring** on the ground at `EIBuilding.interaction_radius()` (footprint +
`PERIMETER_PADDING`). It is **hidden by default**, shown on **hover** (the match controller's
`_set_hover_perimeter`) and shown for **every building while placing** a new one
(`_set_all_perimeters` → `EIWorld.set_all_building_perimeters`, so you can see all keep-out borders).
Units now **stop at that outer border** instead of clipping toward the centre when attacking a
building, dropping resources off, or building/repairing (`EIUnit._tick_attack` / `_tick_return` /
`_tick_build` all stop at `interaction_radius()`).

**Faction color — one model, painted per faction (`EIFactionPainter`).** A building's authored GLB is a
**single asset shared by every faction**; `EIFactionPainter.paint(model, faction)` recolors it at load
instead of shipping a hand-recolored GLB per guild. It overrides any surface whose **imported material
name** maps to a color ROLE — `Main` / `Primary` / `Roof` → the faction's **primary** color
(`EIFactionDef.fill_color`), `Secondary` / `Accent` / `Trim` / `Banner` → its **secondary** color
(`EIFactionDef.secondary_color`) — with an albedo-tinted **duplicate** of the source material. The shared
imported material is **never mutated** (Godot shares a PackedScene's sub-resources across instances, so an
in-place edit would recolor every faction), and tints are **cached per (color + source material)** so a
field of buildings reuses a handful of materials. Every other material (`Stone`, `Wood`, `Metal_Light`, …)
is left exactly as authored. Matching is case-insensitive and strips Blender's `.001` / `.005` dedup
suffixes. The building packs already carry a `Main` material on most structures (command center / barracks /
outpost / house), which is the primary slot — so the old per-faction outpost recolors are now **redundant
and have been removed**: `BC_/SL_Outpost*.glb` were pure recolors of `TF_Outpost` (byte-identical
geometry), and `MG_/GG_Outpost*.glb` were recolors of a denser IL-family sculpt that the path convention
never referenced. All six guilds now render the `IL_`/`TF_Outpost` art recolored at load (Mages/Gourmet ←
`IL_`, Bards/Shadow ← `TF_`). Painting is applied wherever a building's art renders: **in-world**
(`EIBuilding._apply_model_skin`), the **HUD build-button thumbnail** (`EIModelThumbnail.setup_building`),
and the **Faction Editor 3D preview** (live as you drag the color pickers). The placement ghost keeps its
own green/red **validity** tint (it intentionally overrides all surfaces). **Modding:** any building GLB —
built-in or from a mod — is faction-painted for free as long as its recolorable materials follow the
`Main` / `Secondary` naming convention. No script required; the convention IS the contract. The mapping
itself is the data-driven `EIFactionPainter.ROLE_BY_NAME` table, so a new art set can teach the painter
extra material names in one place. (Mirrors `PlayerAvatar._tint_cosmetics`' match-by-material-name recolor
and `RockMeshBuilder`'s per-color material cache.)

**Hovering / clicking a building counts ANYWHERE inside that border circle.** The hover and right-click
picks (`_hover_pick` / `_pick_target` / `_pick_friendly_building`) used to test a fixed pixel radius from
the building's projected centre, so the edges of large buildings (the command center especially) often
didn't register. Now small targets (units / resource nodes) still win by screen proximity, but a building
is picked by `_building_at_ground(ground, friendly_only)` whenever the **cursor's ground point lies within
`interaction_radius()`** — i.e. anywhere inside the visible ring — with a size-proportional on-screen
fallback (`_nearest_building_by_screen`, the interaction ring projected to pixels) covering a tall model's
body above its footprint.

**Unit-vs-unit separation (spacing).** Units are steered `Node3D`s with **no physics bodies**, so they
used to clip into one another. `EIUnit._apply_separation` now runs every frame (all states): each unit
queries `EIWorld.units_near` and takes a gentle positional nudge away from any neighbour closer than
`SEPARATION_RADIUS` (rejected if it would push onto water / out of bounds). The effect is boids-style —
units respect each other's space and a crowd sent to one resource / building **spreads into a ring around
it** instead of stacking on a single point. Ships are excluded (water domain).

Placement reuses a ghost-preview/terrain-anchor flow (`EIPlacement`): a translucent model follows the
cursor, left-click commits if resources allow (and the selected units are sent to build it),
right-click cancels. An invalid (red) ghost shows a cursor-following **reason** ("Insufficient
resources", "Cannot build on water", **"Cannot build in fog"** — you must have vision to place,
"Too close to a building", "Blocked by resources", "Out of bounds"). Rocks/ore block placement;
trees/bushes don't (they're cleared under the footprint).

**Garrison command:** select a unit and right-click a friendly outpost/farm — the unit **walks in**
and garrisons only once it's **inside** the building (no teleport). **Left-click any friendly
building** to open its popup: garrison buildings show **portrait thumbnails (card art) of the
garrisoned units — click one to release it**; a barracks shows its three Odd-minion summon entries; the
command center shows **Spawn Villager + Research + Level Up** (civ advance). Every non-CC popup also
gets the generic **Level Up** control. **Spawn Villager is now ONLY in the command-center popup** — it
was removed from the main HUD. Spawn Villager **produces the villager at THAT command center**, not the
default HQ — `EIFactionState.try_spawn_villager(cc)` enqueues on the specific command center whose popup
was used (the popup passes its own `_building`), so a **second command center spawns its own villagers**
instead of routing them all to the first one. (A no-arg call still defaults to the default HQ for the
bottom bar / AI.)

**Progress bars on buttons.** Any button that kicks off a timed task — Research, the civ Level Up,
building Level Up, and unit/ship production (Spawn Villager / Summon / ship summon) — is an
**`EIProgressButton`** (`scripts/ui/`): a translucent overlay fills left→right across the button over
the task, driven by a progress callable (`research_fraction` / `level_up_fraction` /
`production_fraction`, matched to the producing card/ship via `EIBuilding.producing_id`).

## The Dock & ships (water units)

The **Dock** (`EILibrary.building_def(&"dock")`, `EIBuildingDef.is_dock`/`requires_shoreline`/
`spawns_ships`) is the only **shoreline** building: placement requires a coast cell — some land AND
some water under the footprint (`EITerrain.is_shoreline`) — instead of solid land, and it seats just
**above the waterline** (`EITerrain.WATER_LEVEL + LAND_MARGIN`, the dry-land threshold) so the larger
dock stands clear of the water rather than half-submerged. On placement the world faces it toward the sea
(`EITerrain.water_direction`) and remembers a seaward `water_spawn` point (`EITerrain.nearest_water`)
where produced ships appear.

The dock **gates its three ships by level**, exactly like the barracks gates its Odd minions: a fresh
**level-1 dock builds ONLY the light boat**; the **transport ship unlocks at Lv 2** and the **war ship
at Lv 3** (`EILibrary.ship_unlock_level`, enforced in `EIFactionState.try_spawn_ship` and shown as
locked entries in the dock popup). Level the dock up (capped at the civ level) to unlock the rest.

Ships are **`EIUnit`s with `Role.SHIP`** (configured by `setup_ship` from an **`EIShipDef`**, not a
card), defined in `EILibrary.ship_defs()`. They float at the waterline (`_stick_to_water`), are
selectable/fog-tracked/targetable like any unit, and every player command snaps to the nearest water
(`EIWorld.nearest_water`) so they stay at sea. The authored hulls are modelled facing the opposite way
to Godot's `look_at()` forward, so `_build_ship_visual` **spins the hull 180° about Y** (all three
ships) — the bow now leads when a ship moves instead of sailing stern-first. Conversely, **land units never travel on water** — only
dock ships do: `EIUnit._move_toward` rejects any step onto a non-land cell (`EIWorld.is_land_at`),
sliding along the coast where it can (`_coast_slide`) and otherwise stopping at the shoreline.

| Ship | Garrison | Max shots / 2 s (full) | Extra |
|---|---|---|---|
| **Light Boat** | 3 | 4 | can **fish** the sea |
| **Transport Ship** | 10 | 11 | — |
| **War Ship** | 16 | 17 | — |

- **Fire:** every ship auto-fires at the nearest enemy in range — **one base shot per `fire_window`
  (2 s) plus one extra per garrisoned unit** (`_tick_ship_fire`), so a full garrison reaches
  `1 + capacity` shots / 2 s. Shots are `EIProjectile`s (shared with the outpost).
- **Garrison host:** ships mirror the building garrison API (`can_garrison`/`garrison`/
  `release_unit`/`garrison_radius`) so the existing garrison-walk works — select land units and
  **right-click a friendly ship** to board it (boarded units spill into the water if the ship sinks).
- **Fishing (light boat):** click the boat to open its popup and press **Fish** — it enters a fishing
  mode that fills with **0.5 food/sec up to 15** (nerfed from 1/sec up to 30 — half the haul, and each
  fish takes twice as long), then sails to the nearest dock to deposit and resumes (`command_fish` →
  `State.FISH`/`RETURN` → `EIWorld.find_nearest_dock`). The fishing-radius indicator
  (`FISH_BUBBLE_RADIUS`, **doubled to 12**) has two states (`EIUnit._update_fish_indicator`): a thin
  faction-colored **outline ring** while the boat is **selected but idle** (a preview of the patch),
  filling into the full translucent **disc** while **actively fishing**. The popup's **Fish button** is
  **greyed out until the spot is free** (no other fishing boat's bubble overlaps,
  `EIWorld.fishing_spot_clear`) and **turns green** when good to fish (`_update_fish_button`, refreshed
  live as boats move). The wider bubble spaces fishing boats out twice as far, capping early food from
  an uncontested sea even harder.

Clicking a single ship opens its **ship popup** (`_open_ship_panel`): name/HP, garrison count + shot
rate, the **Fish** toggle (light boat) with a live count, and portrait thumbnails of boarded units
(click to release).

## Rally points

Every producer building (`EIBuilding.produces_units()` — command center, barracks, **dock**) supports
a rally point. Open the building's popup, then **right-click the ground** to set it
(`set_rally_point`); freshly produced units (and ships, snapped to water) immediately move there on
spawn. The rally point is marked by a billboarded **triangle** (`EIRallyFlag`) that is **only visible
while the building is SELECTED** (its popup open) — `EIBuilding._update_rally_flag` /
`set_selected` gate it on `selected`, and `EIBuildingPanel.open_building`/`close` drive the building's
selection — so flags don't clutter the field permanently; the flag pops back in on reselect.

## Picture build buttons

The HUD build bar uses **big square buttons showing the ACTUAL 3D ASSET of each building** — an
`EIModelThumbnail` (`scripts/ui/`) renders the building's authored GLB (the same
`EILibrary.building_model_path` art the in-world building uses) as an **isometric view into a small
off-screen `SubViewport`** (own world, orthographic iso camera, ambient + key light) and exposes its
`ViewportTexture` as the button's `icon`. The viewports are parked under a hidden `_thumb_root` holder
(not under the buttons) so they render reliably — this mirrors the proven palette-thumbnail pattern in
`ff27/scripts/build_mode_controller.gd`. (The earlier approach embedded a `SubViewportContainer` inside
each `Button`, which rendered blank.) If the GLB can't load (e.g. `empire_icon/assets` stripped) the
button falls back to `EIBuildingIcon`'s procedural pictograph, so the bar always renders. The dock's
ship menu still uses the `EIBuildingIcon` ship pictographs.

Each build button shows the building image (the 2D profile picture if the Faction Editor set one, else the
isometric 3D render, else the pictograph) **anchored to its LEFT**, runs the building **name along the full
width of its bottom edge** (over a translucent dark strip), carries its **⇧-hotkey badge at the TOP-RIGHT**,
and **floats its per-resource cost just BENEATH that badge** — one resource per line, **each component
tinted green when affordable / red when not** (dark-outlined so it reads over the image). **Hovering** a
build button opens a **details popup** (HP, build labour, footprint, max level, population, garrison +
attack/harvest, dock shoreline note, cost) whose portrait reuses that **same** button image (2D art →
isometric 3D render → pictograph, shared via `_building_button_texture`).

## Civilization levels (rarity tiers)

`Common → Odd → Rare → Exotic`. To advance a level you must first **research every currently-available
research item** (those whose building is owned at the required level — `EIFactionState.can_level_up`),
then **purchase the level-up** (costs resources, takes **30 s**). A faction with no authored research can
advance freely. Each level-up:

1. unlocks the next tier's units/recruits,
2. **summons one hero** from your 4-hero deck,
3. **unlocks two more god abilities** — but *only* for a faction with no authored god-unlock research;
   when the faction's research tree gates them, god abilities are instead **researched at the command
   center** (see "God abilities").

Four tiers × 2 = **8 god abilities** → bound to keys **1–8**. The civilization Level Up itself is on
the **default command center** (see below), surfaced both in its popup and as the always-on bottom-bar
Level Up button.

## Unit levels & XP (per-unit progression)

Beyond buildings, **every individual unit levels up 1→4** on the same rarity ladder (Common → Odd → Rare
→ Exotic). A unit levels by **earning XP doing tasks in the field — never by paying a resource cost**
(the deliberate design contrast with the building/civ level-ups, which are bought). Lives on `EIUnit`
(`level` / `xp` / `kills` / `resources_harvested` / `structures_built`); applies to land units **and**
dock ships (both are `EIUnit`s). All tuning is in `EILibrary`.

| XP to advance | from level |
|---|---|
| 50 | 1 → 2 |
| 125 | 2 → 3 |
| 250 | 3 → 4 |
| (500) | cap — 4 is max, so this ceiling is defined but unused |

XP is tracked **toward the next level** (the remainder carries on a level-up). Payouts (`EILibrary.XP_*`,
banked through a fractional accumulator so sub-whole awards aren't lost):

| Task | XP |
|---|---|
| Harvest resources | **1 per 5** gathered (so a typical 10-resource haul = 2 XP) — gathering **and** ship fishing |
| Help **construct** a building | **5** (to every unit that contributed labour, on completion) |
| Kill an enemy unit | **10** (to the unit that lands the killing blow) |
| Inflict damage (any source) | **1 per 10** damage dealt — melee, ranged bolts, ship/outpost fire |
| Help **destroy** an enemy building | **10** (to every enemy unit that damaged it, when it falls) |

- **Attribution seam:** `EIUnit/EIBuilding.take_hit(dmg, attacker)` credits the attacker; ranged combat
  threads the original shooter through `EIProjectile._source` (and `EIWorld.spawn_projectile(..., source)`)
  so XP goes to the unit, not the bolt. Building damagers/builders are tracked in
  `EIBuilding._damage_contributors` / `_build_contributors` and paid out on destroy / finish. God-ability
  area damage passes a `null` attacker (the deity isn't a unit), so it credits no XP.
- **Leveling effect:** each level above 1 multiplies **max HP and attack by +`UNIT_LEVEL_STAT_BONUS`
  (15%)** (so a level-4 unit is +45%). It is folded into `EIUnit.apply_research_buffs` as a final
  multiply so **leveling and research stack cleanly** (`level_stat_mult()`), and the effect list is cached
  so a level-up recomputes stats without the faction state re-supplying it. A level-up also tops HP up
  ~25% and floats a rarity-colored "Level N!" note.
- **Counters:** the unit popup surfaces **Kills** + **Harvested** so the player can see how each unit is
  contributing; unit research availability is also gated on a unit reaching the required level (see the
  Research Tree Editor — unit subjects). (The Harvested counter banks the per-frame fractional harvest
  through `EIUnit._harvest_frac` — exactly like XP — since a single frame's gather is a sub-1 sliver.)
- **Hero respawn:** when a **Hero** unit dies it **respawns fresh at level 1** (all accumulated levels/XP
  lost) after `EILibrary.HERO_RESPAWN_SECONDS` (**60 s**). `EIWorld.report_unit_died` queues the dead
  hero's card on `_hero_respawns`; `EIWorld._tick_hero_respawns` (on the owned fixed tick, so it freezes when the
  match is over) counts it down and calls `EIFactionState.respawn_hero`, which re-summons the same card
  at the HQ (re-charging `pop_used` only — the pop-cap headroom from the first summon persists). Only
  heroes respawn; villagers, fighters, and ships do not.

## Renaming units & buildings (per-match alias)

Every unit and building can be given a **temporary alias** for the current skirmish via a **Rename**
button in its popup (`EIBuildingPanel._open_rename` → a small modal). The alias lives only on the live
`EIUnit` / `EIBuilding` instance (`alias` field, surfaced by `display_name()`), so it **resets every new
match** automatically — a lightweight label to keep track of your units mid-battle. It changes the
display name only (popup title + hover preview); nothing mechanical.

## Rarity-colored popup borders

Every action/preview popup's **border is tinted by its subject's rarity tier** instead of the old flat
gold (`EILibrary.level_rarity_color(level)` → copper / silver / gold / purple): a **building** by its
level (the command center by its civ level, `EIBuilding.rarity_level()`), a **unit / ship** by its unit
level, and the **hover preview** likewise (neutral for resource nodes). Gold now correctly means only the
**Rare** tier. Re-applied on each content rebuild via `EIBuildingPanel._apply_border`, so the border
tracks a level-up live.

## God abilities (the deity)

`EIGodAbilities` owns the 8 ability slots (sourced from the faction's SPECIAL cards), each with a
**120 s cooldown**.

**Unlocking — two modes** (chosen per faction by `init_from_specials`' `gated` flag, set from
`EIFactionState._has_god_unlock_research()`): when the faction's research tree authors
**`UNLOCK_GOD_ABILITY`** nodes (the Research Tree Editor's auto-populate puts **two SPECIAL nodes per
civ level on the command center**, each carrying that buff by default), abilities **start LOCKED** and
are revealed by **researching that special at the command center** — on `research_changed`,
`EIFactionState._apply_god_unlocks()` calls `EIGodAbilities.unlock_by_card_id(item.source_card_id)`
(idempotent). A faction with **no** such research keeps the **legacy** reveal: the COMMON tier's two
start unlocked and two more unlock per civ level-up (`unlock_for_tier`), so the shipped guilds are
unchanged. Per-slot unlock state lives in `EIGodAbilities._unlocked`.

Pressing **1–8** arms that ability and shows a **3D targeting reticle** on the
terrain (`EIAbilityTargeter`); left-click casts at the aimed point, right-click cancels. Effects
(area damage/heal/buff) reuse the shared element pipeline. The HUD ability bar is a **2×4 grid** of
buttons filling the bottom bar's **right third**: each shows the special's **FULL widescreen CARD ART**
(the whole landscape `CardDatabase.get_card_texture(def.card_id)` image — **not** a square crop)
**anchored to the RIGHT** of the button, with the **special name spanning the bottom edge** and an
**enlarged hotkey number (1–8)** in the **top-left corner** (added on top of the cooldown grey-out so it
stays crisp); lock state dims the button (`_refresh_ability_bar`). While
an ability is on **cooldown** the button is greyed out by an **`EIAbilityCooldown`** overlay
(`scripts/ui/`) that also draws a **circular ring countdown** (a canvas_item donut shader, aspect-
corrected to stay a true circle, blue arc shrinking clockwise) with the **remaining whole seconds**
centred in the ring. The buttons **stretch to fill** the section (see "HUD & on-map feedback").

## Factions & AI

Six playable factions = the six S25 guilds (Imperial Legion, Mages Guild, Trashfighters, Bards
College, Gourmet Guild, Shadow Legion). The player picks one in skirmish setup; `EIAIController`
drives each rival faction (economy → army → attack loop, flavored by `AIPersonalityMode`).

**Multiple opponents.** The skirmish setup carries an **Opponents** selector; `EIWorld.build_match`
takes an **array** of enemy guilds (and aligned personalities) and seats **one AI-driven faction per
base** — so Fastest8 can host a faction on each spoke. `_faction_states` is keyed by guild int and each
enemy gets its own `EIAIController` (all ticked by the owned world clock); victory is generalized to "player wins
when NO non-player command center remains, loses when it has none". Because each faction is a distinct
**guild**, the count is capped at the guild total — up to **5 rivals (6 factions)** even though the
Fastest8 arena draws all 8 spokes. `EIWorld.get_enemy_units()` / `all_enemy_factions()` expose the full
opponent set to the match controller's hover/target picks (the single `enemy_faction` var remains the
"primary" enemy for legacy references).

## Controls

- **Left-drag** marquee box-select; **left-click** single-select.
- **Right-click** issues context command (move / gather / attack / **garrison** a friendly
  outpost/farm / **deposit** a carried load at a friendly camp or command center). Right-clicking a
  resource node flashes a **highlight ring** on it and floats the resource name.
- **1–8** arm god abilities. **SHIFT + Q/W/E/R/A/S/D/F** arm the seven building placements + the IDLE
  finder (the bottom-bar grid; SHIFT keeps them off the camera's WASD/Q/E). The HUD buttons do the same.
- Camera: WASD / edge-pan, scroll zoom, Q/E rotate (RTSCameraRig) — suspended while **SHIFT** is held so
  the building hotkeys don't also pan/rotate (`suspend_keys_on_shift`).
- **Tab** opens / closes the **combat-log dropdown** and **never cycles UI focus** in skirmish. It is
  handled in `EIMatchController._input` (which runs before the viewport's focus navigation) and consumed,
  so it can't tab through the HUD buttons; while typing in the chat box it is simply swallowed.
- **Esc** (or the **Exit (X)** on the shared combat-log top bar) opens the in-match **pause menu** (Resume / Exit Skirmish) —
  that menu IS the quit confirm prompt, so neither route quits the match outright. Esc first cancels
  an armed tool / closes an open popup. It works whether the match is launched **standalone** from the
  title screen (`EIMainController._unhandled_input` routes it, since there is no CyberGIRL host) or
  **hosted** by the CyberGIRL (`CyberGirlController` routes it); both feed the same
  `EIMatchController.handle_back()`.

## HUD & on-map feedback

- **Top bar + combat log.** The shared `CombatLogController` (`shared/ui/combat_log_controller.gd`) runs
  across the very top in **ELAPSED** time mode — `[mm:ss]`-stamped event lines (status flashes, match
  result), chat + the Empire-Icon-filtered DevCheats console, and the **Exit (X)** that routes through
  `handle_back()` to the pause/quit prompt. (The resource readout moved down into the bottom bar.)
- **Bottom command bar.** A single **thick bar** spans the bottom, split into **three EQUAL-WIDTH
  sections** (each a third of the screen) that **fill the bar's full height** — an outer `HBoxContainer`
  of three padded `MarginContainer` thirds, each with stretch ratio 1, into which the buttons stretch:
  - **Building buttons (far LEFT)** — a **2×4 grid** of buttons that **stretch to fill**
    the section: the building image (2D profile art → isometric 3D render → pictograph) is **anchored to the
    button's LEFT**, the **faction-resolved name** spans a translucent strip across the **full width of the
    bottom edge**, the **⇧-hotkey badge sits at the TOP-RIGHT**, and the per-resource **cost FLOATS just
    BENEATH that badge** (one resource per line, each component green/red by affordability, dark-outlined so
    it reads over the image). **Row 1:** Command Center, House, Camp, Farm. **Row 2:** Barracks, Dock, Outpost,
    **IDLE** (the idle-villager finder folded into the grid's 8th slot). Each carries a **SHIFT-hotkey
    badge** in its top-right corner: **⇧Q** Command Center, **⇧W** House, **⇧E** Camp, **⇧R** Farm /
    **⇧A** Barracks, **⇧S** Dock, **⇧D** Outpost, **⇧F** IDLE. The hotkeys require **SHIFT** so they never
    collide with the camera's WASD/Q/E (the `RTSCameraRig.suspend_keys_on_shift` opt-in makes the camera
    ignore those keys while SHIFT is held) or the 1–8 ability keys. **Hovering** a button opens a details
    popup (see "Picture build buttons"). The whole grid is wrapped in a **rarity-tier-bordered panel**
    (the same civ-tier border as the resource table / profile, recolored by `_update_rarity_borders`),
    and that panel's civ-colored **fill also shows through the gaps BETWEEN the buttons** — so every
    button reads as individually framed by a thick civ-tier border, not just the grid's outer edge
    (`_make_button_grid_panel_style`; the opaque buttons cover their cells, only the gaps show the fill).
  - **Center cluster** — the **player's profile picture** at the **EXACT center** of the bar (so it lands
    on the screen center): the resource table and the research/level-up panel live in **equal-width
    expanders** flanking the **fixed-width** picture, so it never drifts off-center, and **both flanking
    panels FILL their column** so they reach out to the build / ability clusters with **no awkward gap** on
    either side. **All FIVE bottom-bar panels** — the building grid, resource table, profile picture,
    research/level-up panel, and the god-ability grid — carry the **SAME thick border in the civilization
    tier's rarity color** (common = copper, odd = silver, rare = gold, exotic = purple — recolored as the
    command center levels up, `_update_rarity_borders`). The picture **fills the bar's full height**, shows the focus-framed
    avatar (`ArtFocus.make_atlas`, guild-colored fallback) **cover-cropped to fill**, and has a
    **translucent black name strip** along its bottom with the **player name** (inspired by the Icons &
    Minions `IdentitySquare`). To its **left**, the **resource readout** is a **TABLE** (name |
    right-aligned value, so the numbers line up in a column; Food/Wood/Stone/Metal each in its resource
    color, **Pop** on the last row under Metal) whose **5 rows EXPAND to fill the bar's full height** at an
    **enlarged font**; to its **right**, the **Research / Level Up** buttons each **ENCOMPASS their own
    cost caption** (title centered above, the per-resource cost pinned along the button's bottom edge). The
    buttons are **copies of the command-center popup's** (same `EIProgressButton` progress overlays,
    queue/affordability logic) and act on the faction's **default command center**, so you can research /
    advance the civ without opening a popup.
  - **God-ability buttons (far RIGHT)** — a **2×4 grid** of card-art buttons (the **FULL widescreen card
    art anchored to the RIGHT**, the **special name spans the bottom edge**), each with an **enlarged hotkey
    number at the top-left** and a greyed-out **circular cooldown countdown** while cooling down, the whole
    grid wrapped in the same **rarity-tier-bordered panel** as the other bottom-bar sections — with the
    same civ-colored fill showing **between the buttons** so each is individually framed (see "God
    abilities").
- **Cost captions** are **per-resource colored** (each "N Resource" component green when affordable, red
  when not): inside every build button, and under every economy button (summon, level up, research,
  every building popup action). Research / level-up captions track the current tier's next node / advance
  cost. (`EILibrary.format_cost` is still used for plain tooltips.)
- **Default command center.** The bottom-bar Research / Level Up (and the blue research / purple
  civ-level-up rings) act on the faction's **default HQ** (`EIFactionState.hq`). At match start the lone
  command center is the default; a command center's popup carries a **"Set as Default HQ"** button to
  switch which one the bar drives; and if the default is destroyed the world auto-promotes the
  next-highest-level surviving command center (`EIWorld.report_building_died` → `best_command_center`).
- **Idle Villager finder** (grid's 8th slot, **⇧F**): a square button reading **"IDLE: N"** (N = live
  idle count); pressing it jumps the camera + selection to the nearest idle villager. (Spawn Villager
  still lives only in the command-center popup.)
- **Hover / selection preview panel** (`EIMatchController._hover_pick` → cursor-following
  `PanelContainer`): hovering a villager/fighter/hero shows its name, HP, current activity ("Harvesting
  Wood", "Returning Wood", "Idle", "Attacking", "Garrisoned") and any carried resources; hovering a
  resource node shows its name + amount remaining; hovering a building shows HP and (for outposts/farms)
  the garrison count **and lights that building's faction-colored perimeter border** (see Buildings).
  Only entities the player can currently see (not fogged) are hoverable. Every preview carries the
  **asset's portrait in its TOP-LEFT** — card art for units, a pictograph for buildings/ships, a color
  swatch for resources.
  - **Single-selecting opens an action popup.** Left-clicking (single-selecting) a **land unit** opens
    its **unit popup** (`EIBuildingPanel.open_unit`): portrait + name, **HP, level + XP bar, Kills /
    Harvested counters, current activity**, and a **Rename** button — rarity-bordered by the unit's level
    (it replaced the old non-interactive pinned preview, which couldn't host the Rename / stats controls).
    Single-clicking a **ship** opens its ship action popup (now also carrying level / XP / counters /
    Rename), and clicking a **building** opens its action popup (with Rename). Clicking a **resource node**
    still pins the bare hover preview (`_set_pinned` → `_pinned_entity`). Each popup's border is tinted by
    its subject's rarity tier (see "Rarity-colored popup borders").
- **Placement error text** follows the ghost when a build is invalid (see Buildings, above).

## Fog of war

`EIFogOfWar` (one Node3D under the match world). The old atmospheric depth fog is **off**; visibility
is now a true RTS fog of war: you see only around your own units and buildings.

- A tiny RGBA **vision texture** (R = currently visible, recomputed each ~0.2 s from friendly sight
  radii; G = ever-explored, sticky) is stamped on the CPU and uploaded via `ImageTexture.update`.
- A **terrain-conforming overlay mesh** with an inline spatial shader samples that texture by world
  XZ: **unexplored ground is OPAQUE BLACK** (you see nothing until you explore), **explored-but-unseen
  ground is a translucent GREY haze** (the last-seen snapshot shows through, greyed — map memory), and
  ground inside a friendly sight radius is fully clear. Two shader colors drive it: `unexplored_color`
  (black, `unexplored_alpha = 1.0`) and `explored_color` (grey, `explored_alpha`).
- `EIWorld._apply_fog_visibility` hides what you can't see: enemy **units** only while currently in
  sight; enemy **buildings** and **resource nodes** until first explored (then remembered as a static
  snapshot). Sight radii: `VISION_UNIT`/`VISION_HERO`/`VISION_BUILDING`/`VISION_HQ` on `EIWorld`.
- **Trees (the batched forest) are fog-gated through the forest, not the node.** A tree's geometry lives
  in the `EIForest` MultiMesh and pokes UP through the ground-plane fog overlay, so toggling
  `EIResourceNode.visible` never hid it (trees showed straight through the fog). Trees now start
  **HIDDEN** (`EIForest.add_tree` only *remembers* each tree's transform) and are **revealed once
  explored**: `EIResourceNode.set_fog_visible(true)` calls `EIForest.reveal(handle)`, which writes the
  stored transform into the MultiMesh. Reveal is **sticky** (a revealed tree stays as the snapshot).
  Non-batched props (rocks / food / the fallback per-node tree) still toggle their own node visibility.

## Engine layout

- `ei_match.tscn` / `EIMatchController` — the match root (Control → nested `SubViewport`
  `own_world_3d` holding the 3D world + `RTSCameraRig`, plus the HUD). Owns
  input routing, recovery admission and win/lose presentation, and reports `match_finished(map_id, won)`.
- `ei_terrain.gd` (`EITerrain`, RefCounted) — bounded procedural map generator: bakes the elevation
  grid per map type, builds the terrain mesh + water, and answers height/land/nearest-land queries.
- `ei_world.gd` (`EIWorld`, Node3D) — builds the field (via `EITerrain`) + lighting + resource scatter
  + buildings + units, and serves the sim helper API (height, spawn, camps, target acquisition, area
  effects, win/lose). Owns the fixed simulation clock, RNG and authoritative world checkpoint.
- `EIEconomy`, `EIFactionState`, `EICivProgression`, `EIUnit`, `EIBuilding`, `EIGodAbilities`,
  `EIAIController` — the RefCounted/Node sim classes.
- `EIFireControl` (`scripts/sim/ei_fire_control.gd`, RefCounted) — the shared "banked shot" accumulator
  for auto-shooters: `tick(delta, rate, window, fire_one)` advances a per-shooter shot bank (capped at
  one volley so an idle shooter can't burst), fires whole banked shots, and clears the bank on a miss.
  Used by both `ei_unit.gd` (ship auto-fire) and `ei_building.gd` (garrisoned outpost) so the logic
  isn't duplicated.
- `EIProjectile` (`scripts/sim/`) — the homing bolt a garrisoned outpost, a ship, **or a RANGED/SPELL
  unit** fires (now homes onto units **and** buildings, via `_is_target_live`). Melee units still hit
  instantly; ranged units lob a visible bolt that deals its damage on arrival (`EIUnit._deal_attack`,
  gated by `is_ranged_attacker`). Anything that **takes damage** flashes a **red hit spark**
  (`EIWorld.spawn_hit_spark`, fired from both `take_hit` paths) so the player can see combat connecting.
- `EIShipDef` (`types/`) — authored water-unit stats (garrison, fire window, fishing); built in `EILibrary.ship_defs()`.
- `EIRallyFlag` (`scripts/world/`) — billboarded triangle marking a building's rally point.
- `EIModelThumbnail` (`scripts/ui/`) — a fixed-size off-screen `SubViewport` (own world, iso ortho
  camera, ambient + key light) that renders a building/ship GLB; its `ViewportTexture` becomes a build
  button's `icon`, so the buttons show the real 3D asset. Parked under the HUD's `_thumb_root` holder so
  it renders reliably. `setup_*` returns false when the model can't load, so the caller falls back to
  `EIBuildingIcon`.
- `EIBuildingIcon` (`scripts/ui/`) — procedural building/ship pictographs; now the **fallback** for the
  build buttons (when the GLB can't load) and the art for the dock's ship-summon menu.
- `EIFactionPainter` (`scripts/`) — recolors a building's authored GLB to its faction's primary/secondary
  colors at load by overriding any `Main`/`Secondary`-named material with a cached tinted duplicate, so one
  saved model serves every faction (see Buildings → "Faction color"). A no-op for art without
  convention-named materials, so it is safe to call on any model.
- `EIProgressButton` (`scripts/ui/`) — a `Button` that paints a translucent progress overlay across
  itself from a progress callable; used for every timed action button (research, level-ups, production).
- `EIAbilityCooldown` (`scripts/ui/`) — a full-rect, mouse-ignore overlay for a god-ability button: while
  the slot is on cooldown it greys the button out and draws a **circular ring countdown** (a canvas_item
  donut shader, aspect-corrected to stay a true circle) with the remaining whole seconds centred. Polls a
  `remaining_source` callable (seconds left) against `total`; hides itself when the ability is ready.
- `EIRadialProgress` (`scripts/world/`) — billboarded circular **donut** progress bar, the **unified**
  in-world timer. **One donut per building** (`EIBuilding._refresh_world_progress`) shows whichever timed
  task is active, colored by task type (`EIRadialProgress.COLOR_*`):
  - **green** — farm harvest cycle **and** a light boat's **fishing** fill (`EIUnit._update_fish_indicator`)
  - **grey** — unit / ship **production** (shows the **count still queued in the donut's hole**, 3 → 2 → 1)
  - **blue** — a command center **researching** a gear node (only over the default HQ)
  - **orange** — a building **under construction** OR being **repaired**
  - **purple** — a building **levelling up** (the command center's is the **civilization** advance)
  Priority is build/repair → level → research → produce → harvest, so only one ring shows at a time.
- `EIFogOfWar` (`scripts/world/`) — vision texture + conforming fog overlay + visibility queries.
- `ei_library.gd` — code-defined building defs, civ config, resource mapping, and skirmish maps
  (migrate to `.tres` later, exactly like `td_level_library.gd`).

## Faction Editor (dev tool)

`EIFactionEditor` (`empire_icon/scripts/ui/ei_faction_editor.gd`) is an Empire-Icon-scoped dev tool for
live-editing factions and saving the result to core. The EI main menu's **FACTION EDITOR** button
(`EIMainController._open_faction_editor`) no longer floats it as a `CanvasLayer` popup — it loads a
**full-screen sub-screen** (`shared/ui/editor_tab_host.gd`, `EditorTabHost`) the same way Skirmish / Mods
replace the menu, restored on Esc via `EIMainController.handle_back()`.

The host is **tabbed**: a **Faction Editor** tab (this `EIFactionEditor`) and a **Card Editor** tab (the
shared Icons & Minions `card_editor.tscn`), so a faction's unit / gear / god-ability cards are edited
right beside it — "Edit in Card Editor →" now just **switches to the sibling tab** (`EditorTabHost.
switch_to_card`) instead of closing and reopening through the menu's ProfileBar. The editor runs in
**embedded mode** (`embedded = true`): it drops its own backdrop / inset frame / Close button (the host
owns the chrome) and fills the tab. Its **Save to Core** button is green (`MenuStyle.style_save_to_core_button`).

Two dropdowns drive it: a **Faction** picker (the six S25 guilds) and an **Object** picker grouped
into Buildings, Ships, Identity & Colors, Units, Research/Gear, and God Abilities. **Left pane** = the
edit form (name, the four resource costs, stats, and — for buildings/ships — the **profile-image picker
grid** beneath the stats). **Right pane**, top → bottom: the **3D preview** (orbit/zoom/turntable
`SubViewport`, the same `ModelMeshBuilder.build_fitted` art the match uses), the **3D-model assets**
section (the model **dropdown**), the **2D picture** preview, then the **profile-image controls** (**Apply
/ Clear** — the picker grid itself is on the left). `_build_asset_sections` populates these per selected
object; identity & cards leave them empty.

- **Buildings / Ships** — edit display name (per-faction for buildings), the four resource costs, HP,
  footprint/build-labour/level/garrison/attack/harvest stats, the **3D model** (a **dropdown** of every GLB
  from `GlbLibrary.scan_models()`, plus a "(default model)" revert that clears the override), and a **2D
  profile image**. The profile-image **picker grid** lives in the **left form pane, under the stats**: a
  **thumbnail grid of pictures already in the codebase** (`ImageLibrary.scan_images` over
  `empire_icon/assets/`, the shared `assets/` incl. `card_art/`, and `ff27/assets/`) plus an **Upload…**
  button that imports a NEW picture off the OS file browser into `empire_icon/assets/thumbs/`. The grid is
  the shared **`ImagePickerGrid`** (`shared/ui/image_picker_grid.gd`): its cells appear instantly and the
  thumbnails **stream in lazily** (a few per frame, or off the main thread via JobSystem) on a
  **`LazyLoader`** (`shared/util/lazy_loader.gd`) — so opening a building/ship no longer hitches while
  hundreds of card-art images decode at once. Clicking a thumbnail **selects** it; the right-pane **Apply
  profile image** commits it and **Clear profile image** removes it completely. The applied image shows on
  the HUD build button in place of the 3D thumbnail. (The Research Tree Editor reuses the same picker for
  per-research-item icons.)
- **Identity & Colors** — faction display name, **Empire-Icon-local** primary (`Main`) / secondary
  (`Secondary`) / edge colors (does NOT touch the game-wide `Constants.GUILD_FILL_COLORS`), and the IL/TF
  building-art set. The primary/secondary pickers repaint the building art's matching material slots live
  in the 3D preview (`EIFactionPainter`), so you see the recolor as you drag.
- **Cards** (Units / Gear / God Abilities) — a read-only summary plus **Edit in Card Editor →**, which
  jumps to the host's **Card Editor tab** pre-focused on that card (`EditorTabHost.switch_to_card`); the
  Card Editor owns card save-to-core. (The legacy standalone path — `EIMainController.open_card_editor`
  → `ProfileBar.open_editor(CARD_EDITOR, card_id)` — remains for a non-tabbed `open_for` launch.)

### Data layer (`.tres` overrides with code fallback)

To make the previously code-defined data Save-to-Core-able, `EILibrary` became a thin loader over the
code defaults:

- `building_defs()` / `ship_defs()` load an authored override from `empire_icon/data/buildings/<id>.tres`
  / `…/ships/<id>.tres` when present, else use the renamed code builders (`_default_building_defs` /
  `_default_ship_defs`), and **cache** the result (so edits are live and `building_def(id)` returns the
  same instance). `EILibrary.reload()` drops the caches after a save.
- A new resource **`EIFactionDef`** (`empire_icon/types/ei_faction_def.gd`) holds per-faction identity:
  display name, EI-local `fill_color` (**primary**) / `secondary_color` / `edge_color`, `art_code`, and
  per-building name / model / thumbnail override dicts. `faction_def(faction)` loads
  `empire_icon/data/factions/<key>.tres` else a code default seeded from the existing constants
  (`fill_color` from `GUILD_FILL_COLORS`, `secondary_color` from `GUILD_ALT_COLORS`, `edge_color` from
  `GUILD_COLORS`). `display_name_for` / `building_model_path` / `building_thumb_path` consult these
  overrides first; `faction_fill_color` / `faction_secondary_color` / `faction_edge_color` are the EI-local
  color accessors every EI visual now calls (instead of `Constants` directly) — the first two feed
  `EIFactionPainter`'s primary/secondary building recolor.
- `EIBuildingDef` / `EIShipDef` gained optional `model_path` + `thumbnail_path` override fields.
- "Save to Core" `ResourceSaver.save()`s the edited resource(s) (the building/ship def and/or the
  faction def) under `empire_icon/data/`, then `reload()`s. Missing data dirs fall back to the code
  defaults, so "delete `empire_icon/` and the rest still works" holds.

> **Known follow-ups** (flagged honestly): **buildings** now recolor per faction from a single GLB via
> `EIFactionPainter` (the `Main`/`Secondary` material slots), so an EI-local faction color shows on
> building art / perimeters / ghosts / HUD immediately. **Units** are still the gap: unit *body* models are
> built by the shared, card-id-cached `UnitModelFactory.build()` reading `Constants` directly, so an
> EI-local recolor does not yet reach already-cached unit primitives — and humanoid unit GLBs keep their
> authored materials. Routing humanoid unit models through `EIFactionPainter.paint()` after build (and
> keying the `UnitModelFactory` cache by faction) is the natural next step, reusing the same helper.
> **Secondary slot:** today's shipped building packs reliably carry only the `Main` (primary) material, so
> the secondary color is a graceful no-op until art (or a mod) adds a `Secondary`/`Accent` material — the
> system supports it now. Building base stats (cost/HP/…) are one shared def, so editing them applies
> across all factions; only name/model/thumb/colors are per-faction.

## Research Tree Editor (dev tool)

`EIResearchTreeEditor` (`empire_icon/scripts/ui/ei_research_tree_editor.gd`) is a **sibling tab** to the
Faction Editor, opened from the same EI menu **FACTION EDITOR** button. The shared `EditorTabHost` was
generalized to host extra tabs (`extra_editors = [{editor, label}]`, default empty so IconsTD's two-tab
host is unchanged), and `EIMainController._open_faction_editor` adds a **"RESEARCH TREES"** tab beside
**Faction Editor** and **Card Editor**.

It authors each faction's **research tree**: **every building AND every unit, at every level, holds a
research array**. The layout is three columns: a small **left controls** pane (Faction + **Subject**
pickers, a rarity-row legend, and Auto-populate), a centre **2D tech-tree canvas** (`EIResearchTreeCanvas`,
`empire_icon/scripts/ui/ei_research_tree_canvas.gd`), and the right **item edit form**. The Level dropdown
+ flat item list were replaced by the canvas — you now see the whole selected subject's research at once.
The research tree is the **canonical Empire Icon tech tree** (replacing the old gear-card-by-rarity
grouping); a building's levels come from `EILibrary.research_levels_for(def)` (the command center spans the
four civ tiers, every other building its own `1..max_level`).

**Subject = building OR unit.** The left-pane picker (the old "Building" dropdown) is now a **Subject**
dropdown grouped into **Buildings** and **Units** (the faction's MINION/ICON cards). Selecting a unit
renders that unit's research tree exactly like a building's — **four rarity rows = unit levels 1→4** —
and the row "+" adds research to that unit level. Each `EIResearchItem` carries a `subject_kind`
(`BUILDING` / `UNIT`, defaulting to `BUILDING` so legacy `.tres` data is unchanged); for a unit subject
its `building_id` holds the **unit card id** and `building_level` the **unit level**. The library/canvas
go through `research_items_for_subject` / `research_levels_for_subject` / `EIResearchTreeCanvas.set_subject`.
**In-match**, a unit research item is **available once the faction owns a living unit of that card at (or
above) its level** (`EIFactionState._owns_unit_at_level` — and since units level by XP, a level-2+ unit
research only unlocks once a unit has leveled that far); it researches through the same one-at-a-time
timer + cost as building research, and the in-match research popup grows a **tab per unit** that carries
authored research (after the building tabs). Buffs apply through the existing `target_scope` (all /
specific-card / by-tier), unchanged.

**The canvas** draws four top-to-bottom rows by rarity tier — **Common, Odd, Rare, Exotic** = building
levels **1→4** — each tinted a *muted* (darkened, semi-transparent) version of its `Constants.RARITY_COLORS`
shade so it reads as a backdrop, not a vibrant chip. The four rows **grow to fill the canvas's available
height** (`_row_height = max(ROW_HEIGHT, size.y / 4)`, reflowed on resize), so there's no blank gap under
the Exotic row. A building's level-N research items render as **square buttons** in row N at their authored
**column** (`EIResearchItem.column`, a grid coordinate alongside the row; `-1` = unassigned, auto-flowed
left→right into the first free columns so legacy/new items keep the old append behavior). Square art is a
**square, focus-framed crop** (`ArtFocus.make_atlas`, the same profile-pic framing the HUD player avatar
uses — honoring a seeded card's `art_focus`), not the full widescreen image. Rows beyond the building's
level span are dimmed and accept no new items. Each row has a **"+"** that adds an item at that level.

**Authoring on the canvas** (editor only — the in-match popup is read-only): **LEFT-CLICK** a square to
select it for the right-hand form; **DRAG** a square sideways to set its **column** (live — dragging the
root of a single-prerequisite chain pulls its dependents along so the line stays vertical); **RIGHT-CLICK**
a square to begin a dependency link (it rings), then **RIGHT-CLICK** a square on another row to wire/unwire
the edge — the dependent **stacks into the prerequisite's column** (both pinned) so links read as clean
vertical lines that don't cross. Right-clicking the source again, or empty canvas space, cancels the
pending link. **Dependencies** (`EIResearchItem.prerequisites` — ids of same-building, strictly lower-level
items) are drawn as **connecting lines** (with an arrow head at the dependent end) behind the squares via
`Control._draw()` / `draw_line`. Edges are authored two interchangeable ways, kept in sync: the right-click
linking above, or a **Prerequisites** checklist in the item form. Dependencies are **enforced in-match**
(see "Runtime: research items ARE the in-match tech tree" — an item with unmet prerequisites is locked).
The selected item's form carries a red **"Remove Research Item"** button (the only delete path); removing
an item also scrubs its id from every other item's `prerequisites` so no dangling edges remain. The same
`EIResearchTreeCanvas` renders both this editor and the in-match read-only research popup.

Each **research item** (`EIResearchItem`, `empire_icon/types/ei_research_item.gd`) is either authored
from scratch (**CUSTOM**) or **seeded from an existing GEAR / SPECIAL card** (a card dropdown that, on
pick, **populates the item's name + card art** via `CardDatabase.get_card_texture`). It carries a name,
description, an optional resource **cost** (blank → the level's `gear_research_cost` default), a research
**time** (0 → `RESEARCH_SECONDS` default), and a list of tunable **buffs**.

Each **buff** (`EIResearchEffect`, `empire_icon/types/ei_research_effect.gd`) is fully drop-down driven:
- **Effect** — `EffectType` (attack / melee / ranged / spell damage, max HP, defense, move speed, attack
  range/speed, **carry weight**, gather rate, **element damage**, element resistance, **grant keyword**,
  vision range, population cap, build speed, **unlock god ability**, and the building-tree effects: **fishing
  capacity** + **garrison capacity** (per-unit, ship-scoped), and the faction-wide **deposit bonus**, **farm
  food / cycle**, and **aura move speed** + **aura carry capacity**). The `UNLOCK_GOD_ABILITY` effect is
  presence-only (no operation/amount/scope) and faction-wide: researching the item reveals the god
  ability sourced from the item's SPECIAL card (`item.source_card_id`) — see "God abilities".
- **Operation** — `ADD (+)` or `MULTIPLY (×)`, with an **Amount** (so "carry weight +5" and "storm
  damage ×2 = doubled" are both expressible). Hidden for presence-only effects (`type_has_magnitude`).
- **Element** — `Constants.ElementType` (shown only for element effects, e.g. Storm).
- **Keyword** — a `Constants.KEYWORDS` id (shown only for GRANT_KEYWORD).
- **Applies to** — `TargetScope`: **All units**, **Specific units** (a checkbox grid of the faction's
  unit cards **AND the three Empire-Icon-specific dock ships** → `target_card_ids`; the ships aren't TCG
  cards, so this is the only place to buff them — e.g. "gather rate +N" on the fishing boat, which
  `EIUnit` honours by its ship-def id and which also scales a boat's fishing rate), or **By unit tier**
  (villager / fighter / hero; ships have no tier). POP_CAP / UNLOCK_GOD_ABILITY are faction-wide and
  ignore scope.

Each research item also carries a **profile-image picker** (the shared lazy `ImagePickerGrid`): a picked
or uploaded picture **overrides the source card art** (and is the only picture a CUSTOM item has).
Resource-cost fields are tinted their **resource color** (matching the HUD readout). An **Auto-populate**
button seeds the whole faction's tree from its cards in one click: the **Command Center** gets POTION
gear + SPECIAL cards (two specials per civ level, each with the `UNLOCK_GOD_ABILITY` buff), the
**Barracks** gets WEAPON / ARMOR / SHIELD gear, each placed on the level matching its rarity
(Common→1 … Exotic→4, clamped to the building's span). Every other building's research is preserved.

**Persistence.** Research items live on `EIFactionDef.research_items` (a typed `Array[EIResearchItem]`,
each holding `Array[EIResearchEffect]` sub-resources). The editor mutates the cached `EIFactionDef` in
place (live), and **Save to Core** `ResourceSaver.save()`s the faction's `.tres`
(`EILibrary.faction_def_path`) + `EILibrary.reload()`s — the same pipeline the Faction Editor uses. New
accessors: `EILibrary.faction_research_items(faction)` / `research_items_for(faction, building_id, level)`
/ `research_levels_for(def)`. "Delete `empire_icon/` and the rest works" still holds — the template below
is code-generated.

### The default research template + creating factions

No guild ships hand-authored research, so the layer carries a **generic, faction-agnostic default tree**
(`EIResearchTemplate`, `empire_icon/scripts/ei_research_template.gd`): modest per-tier **CUSTOM** buff
nodes on the **Command Center** (Field Rations → pop cap, Foraging Tools → gather, Hardened Hides → HP,
Pack Mules → carry, Honed Edges → attack, Forced March → move, Veteran Drill → armor, Master Engineers →
build speed) and the **Barracks** (Sharpened Blades / Marksmanship / Siege Training), **plus three
building tech trees** with linear **L1→L2→L3→L4 prerequisite chains** (each node requires the one above,
all in column 0 so they read as a single vertical line):

| Tree | L1 | L2 | L3 | L4 |
|---|---|---|---|---|
| **Docks** (ship-scoped) | Improved Sails — ships move ×1.1 | Cargo Nets — fishing hold +5 | Strong Frame — ship HP ×1.15 | Storage Deck — fishing +5 & garrison +5 |
| **Camp** | Dirt Roads — aura +5% move | Cobblestone Roads — aura +10% move | Efficient Processing — deposits +1/stack | Carts — aura ×2 carry |
| **Farm** | Scarecrows — +10 food/cycle | Fertilizer — +30 food/cycle | Root Cellar — +60 food/cycle | Guild Planting — cycle ×0.8 time |

The two **tiered upgrades** (the Roads aura-move pair, the Scarecrows/Fertilizer/Root-Cellar food trio)
**REPLACE** the lower tier rather than summing — the faction takes the **MAX** completed magnitude
(`EIFactionState._recompute_research_aggregates`). The template carries **no `UNLOCK_GOD_ABILITY` nodes**,
so a faction on it keeps the **legacy** per-civ-tier god-ability reveal rather than flipping to
research-gated.

The template is exposed two ways:

- **Runtime fallback.** `EILibrary._load_faction_defs()` **bakes an independent deep copy** of the
  template into every faction whose own `research_items` is empty (now **all six guilds** — their former
  auto-populated `data/factions/<guild>.tres` overrides were **deleted** so they inherit the canonical
  default). Those overrides were redundant: each guild's identity (name / colors / building names) was
  already byte-identical to its code default, so removing them leaves **every faction consistently using
  its canonical identity** (e.g. Imperial Legion / Imperial Camp / Imperial Outpost) plus the inherited
  template. So the in-match research popup, the AI's research loop, and the level-up gate are never empty,
  and the new trees appear in real skirmishes.
  Because each faction gets its **own** copy, editing one faction's tree never mutates another's or the
  template's. (An authored guild override re-added later would once again take precedence.)
- **Its own "faction" in the editors.** The template is a sentinel faction id (`EILibrary.TEMPLATE_FACTION`,
  saved as `data/factions/template.tres`) listed **first** in both editors' Faction dropdown as **"Default
  Template"** — select it to view/edit the canonical default and **Save to Core** to persist it.
  `EILibrary.editor_faction_ids()` is the shared list (template · the six guilds · any custom factions).

A **"+ New Faction"** button beside the Research Tree Editor's Faction picker
(`EIResearchTreeEditor._on_new_faction_pressed` → `EILibrary.create_custom_faction()`) allocates a fresh
faction id (`FIRST_CUSTOM_FACTION` and up), **seeds it with a deep copy of the current template tree**,
registers it live in the cache, and focuses the tool on it; **Save to Core** writes
`data/factions/faction_<id>.tres` (re-discovered on load by `_scan_custom_faction_ids()`). New factions
are **editor/authoring artifacts** — the skirmish faction picker (`ei_main_controller.gd`) is unchanged
and still offers only the six playable guilds (a custom faction has no card pool yet).

### Runtime: research items ARE the in-match tech tree

The authored research items are the faction's **live tech tree** (the old gear-card-by-rarity research
was retired). The canonical in-match surface is the **research popup** (`EIResearchPopup`,
`empire_icon/scripts/ui/ei_research_popup.gd`): the bottom-bar **Research** button and the command-center
popup's copy are now **plain "Research" buttons that open it** (the bar button keeps its progress ring,
filled from `EICivCommands.research_fraction`; both route through the controller's `_open_research`). The
popup is a single global overlay with a **row of subject tabs** — one per building (**Command Center
always first**, then the Barracks, then any other building carrying authored research), **then one per
unit that carries authored research** — that renders the selected subject's tree with
`EIResearchTreeCanvas` in **read-only mode** (no "+"/link authoring). The
tabs are plain `Button`s (`_rebuild_tabs` / `_select_subject`), **not** an `OptionButton`: an
`OptionButton` opens its list as a subwindow `PopupMenu`, whose selection did not route back inside this
nested match HUD (the old dropdown "did nothing" when picked), so the switcher is a tabbed panel that
handles its own clicks. Each tab's text is the building's faction-resolved name (`display_name_for`); the
tabs **must not** set `clip_text` — a clipped `Button` drops its label from its minimum width, so in the
`HBoxContainer` each tab collapses to its margins and the building name vanishes (the row's own horizontal
`ScrollContainer` already handles a long tab row). The popup **(re)opens on the Command Center tab** every time. Squares are styled by
**NodeState** — **Locked** (greyed, prerequisites/building unmet), **Available** (click to research),
**Unaffordable** (can't pay yet), **Active** (researching, …), **Done** (✓) — and **hovering** a node
shows a detail card (icon, cost via `EIWidgets.cost_markup`, time, each buff's `EIResearchEffect.describe()`,
the prerequisite list with ✓/✗, and a status line). **Clicking** an available node researches THAT item
(`EIFactionState.try_research_item`), instead of the old "next available" inline button. The in-world
**blue research donut** still reads item state, and `EICivCommands.update_research_button` /
`research_subject_item` remain for the donut/legacy callers.

> **Layout invariant (regression-prone):** the tree's `ScrollContainer` is a **direct child of the
> popup's VBox** with `SIZE_EXPAND_FILL` (the empty-state hint is a sibling, swapped by visibility — not
> an anchored overlay), and the tree scroll keeps a 120-pixel content floor. The responsive frame uses viewport-relative margins and no fixed width floor. Hosting
> the scroll inside a plain-`Control` wrapper positioned only by anchors collapsed it to zero height in
> the nested match HUD, which shrink-wrapped the framed panel to just its title + tab row ("small panel,
> no content"). Keep the scroll a direct VBox child with a min-size floor.

A research item is **available** when the faction owns its **subject** at (or above) its level
(`EIFactionState._owns_subject_at_level` → `_owns_building_at_level` for a building, the command center's
"level" being the civ level; `_owns_unit_at_level` for a unit — a living unit of that card at the required
level) **AND all of its `prerequisites` are researched** (`EIFactionState.prerequisites_met`) — the authored dependency tree is
now **enforced**: `available_research_items` excludes locked items and `try_research_item` refuses them. A
dangling prerequisite simply leaves an item unreachable (it never enters `available`), so it cannot
deadlock the level-up gate. The civ **level-up is gated** on having researched everything currently
available (`EIFactionState.can_level_up` — non-blocking only for a faction with a genuinely empty tree;
since every faction now inherits the default template, the gate is live in a normal match). The AI
(`EIAIController._manage_research`) drives the same `try_research_next` path and so respects the gating
automatically.

**Buff application.** `EICivProgression` owns the research timer + completed set; on completion it emits
`research_changed`, wired in `EIWorld._setup_faction` to `EIFactionState.reapply_research_all()`. Each
unit recomputes its effective stats from captured base values via `EIUnit.apply_research_buffs(effects)`
(idempotent — `ADD` effects sum, `MULTIPLY` effects multiply per stat channel, max-HP buffs preserve the
HP fraction), filtered by the effect's scope (all / specific card ids / unit tier). Newly spawned units
(and ships) get the faction's active buffs in `EIWorld.spawn_unit` / `spawn_ship`. Live stat channels:
**attack** (ATTACK / MELEE / RANGED / SPELL / ELEMENT damage — the element variant only when the unit's
attack element matches), **MAX_HP**, **DEFENSE** (armor subtracted in `EIUnit.take_hit`, never below 1),
**MOVE_SPEED**, **ATTACK_RANGE**, **CARRY_CAPACITY** + **GATHER_RATE** (used in `_tick_gather` — and the
same GATHER channel scales a fishing boat's `fish_rate`, so a "gather rate" buff speeds fishing),
**BUILD_SPEED** (scales `_tick_build` labour/repair), **POP_CAP** (faction-wide, applied to the
economy as a delta), and the **ship-scoped** **FISH_CAPACITY** (`fish_capacity`, the fishing hold) +
**GARRISON_CAPACITY** (`garrison_capacity_bonus`, extra board slots — read by `EIUnit.garrison_capacity()`
and `can_garrison`). **Ships** (no card `definition`) are buffable too: `apply_research_buffs` runs on
them like any unit, and `_research_effect_targets_me` answers SPECIFIC_UNITS by the ship's `ship_def.id`
(ALL_UNITS includes them; BY_RARITY never does).

The **faction-wide building-tree buffs** are NOT per-unit stat channels — they're cached on
`EIFactionState` (recomputed once per research completion in `_recompute_research_aggregates`) and read by
their consumers: **DEPOSIT_BONUS** (`EIWorld.deposit` adds it to every deposited stack), **FARM_FOOD_BONUS**
+ **FARM_CYCLE_SPEED** (`EIBuilding._tick_farm_production` / `_effective_harvest_interval`), and the
**positional** **AURA_MOVE_SPEED** + **AURA_CARRY_MULT** (`EIWorld.aura_move_multiplier_at` /
`aura_carry_multiplier_at`, applied in `EIUnit._move_toward` / `_tick_gather` only while the unit stands in
a friendly camp/CC aura — the same coverage test as `harvest_multiplier_at`). `ELEMENT_RESIST` /
`VISION_RANGE` / `ATTACK_SPEED` /
`GRANT_KEYWORD` are authored + scoped but stored-only at runtime (a unit has no element-resist / vision / attack-speed / keyword combat
hook yet) — the documented next step.

## Not yet done / follow-ups

- Maps/buildings/abilities as `.tres` resources; EI tuning into a Constants facade
  (`tower_defense_constants.gd` sibling).
- Pathfinding is simple steering (no baked NavMesh — the editor isn't available to bake one);
  upgrade to `NavigationServer3D` later.
- Authored per-faction starting rosters, richer AI (the AI uses its starting barracks but does not
  yet build camps, outposts, or farms), formations, multiplayer.
- Performance pass with Pause → Measure Scene Costs. Harvestable resource nodes (trees, rocks,
  bushes, ore) are **no longer distance-culled** — by request, they stay visible as far as the
  isometric camera sees (`EIResourceNode.CULL_DISTANCE`/`TREE_CULL_DISTANCE` are now `0.0`, Godot's
  "no end-range check" sentinel). Fog of war still hides unexplored nodes, so only explored ground
  draws, but a fully-explored map renders every node at once. A `MultiMeshInstance3D` for the forest
  (one draw call for the whole thing) is the proper long-term fix if the draw-call budget gets tight.
</content>


## End of match

`EIMatchController._show_end_overlay()` builds the shared `MatchResultOverlay` (`shared/ui/`) —
`VictoryScreenFrame`'s full-screen five-band screen, the same one Icons TCG, Icons TD and Icon Brawl
end on. `_result_opts()` fills this layer's three columns: **POST GAME REVIEW** (units standing,
buildings held, population — yours against the enemy's), **SPOILS OF WAR** (which side's command
center was razed, the actual victory condition `EIWorld._check_victory()` tests) and **REWARDS**
(what was left in the four resource stores). A skirmish cannot be replayed from the screen — the map
is rebuilt from the menu. A successful save offers **RETURN TO MENU**; a failed save offers **RETRY SAVE** and an explicitly confirmed **LEAVE UNSAVED**.


## Input, layout and performance contracts

The menu and pause Help entry explain keyboard, controller and touch controls. Empire opts out of
`RTSCameraRig` raw self-driving input; namespaced `ei_*` actions drive camera, a visible cursor,
selection and commands. Device confirmation routes through the existing mouse handlers, preserving
command precedence and placement validation. Touch owns independent fingers through the shared
controls and occupies the field above the current command-bar reserve. Focus loss clears drag/input
and pauses the local simulation; pause, research, expanded log and text editing suppress world input.
A focused HUD button owns controller confirmation until cursor movement or unit cycling returns focus
to the field.

Below 1600 layout pixels, Build / Civilization / Abilities use full-width tabs. Wider windows show
the three sections together. The reserve height follows the tallest section's actual minimum plus the
compact tab header, rather than a fixed 168-pixel assumption. Build lists all registered definitions,
keeps built-in Shift hotkeys, and scrolls additional mod buildings. Menu content scrolls in short
windows, and titles have no subtitle.

The path-loaded renderer adapter consumes Empire video settings. Atmospheric fog is a presentation
setting; tactical fog and sight knowledge remain authoritative. Decorative hit/blast meshes share
per-game particle quality and active-effect caps; resource/command text remains readable with effects
Off. Static model thumbnails request one deferred render and retain their viewport texture, shared
between each button and its detail card. Unchanged sight masks skip texture uploads; static resource
visibility scans run only when explored knowledge or resource count changes. Enemy unit sight and
first-observed building memory still update every fog tick. Circular sight stamps use exact row spans
and skip redundant overlapping writes, with full-mask parity checked against the original predicate.

`tools/verify_empire_runtime.tscn` checks registered-building reachability, containment at 1024×600,
600×900 and 1920×1080, current reserve heights, command-handler routing, namespaced camera input,
focus-loss suspension and stable/changed fog uploads with sticky exploration. Run using disposable
XDG data/config/cache directories. Headless evidence does not certify physical touch/controller,
Android rendering, thumbnail appearance or thermal behavior; these require device acceptance.

[Shared progression and slot version contracts](../../systems/mini-game-progression.md) own profile, roster, receipt and archive behavior.
