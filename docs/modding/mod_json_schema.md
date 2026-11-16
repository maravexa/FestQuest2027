# Mod JSON Schema Reference

This is the authoritative reference for the JSON files a FestQuest mod ships. Every field below is read
by `ModLoader` (`autoloads/11_mod_loader.gd`), `AchievementMgr`, or by the `from_json` converter of the resource it builds —
nothing here is aspirational. Unknown legacy top-level keys warn; versioned extension objects reject unsupported fields.

For the *conceptual* overview (scan roots, the `mod_` id prefix, per-game content) see
`docs/CORE_DATA_SPINE.md` → "Modding Pipeline". For hands-on outfit/head/tattoo authoring see the sibling
guides in this folder.

**Mods are ORANGE in the UI.** Every route into mod content wears one badge —
`MenuStyle.style_mod_button()` (black fill, `MOD_ORANGE` border and text): the **MODS** button on all
five title screens (Icons & Minions, IconsTD, Empire Icon, Icon Arena, Icon Brawl), the **MODS**
heading on the Mods screen itself, the Card Editor's **Save Mod**, and the card catalogue's **Mods** /
per-pack Source filter chips. It is the exact shape of the dev-tool green badge
(`style_dev_tool_button`) in a second palette, so "developer tool" and "mod content" read as one family.
The badge is theme-proof: `style_mod_button` marks the button with `MenuStyle.SEMANTIC_COLOR_META` and
`apply_button_theme` skips marked buttons, so a UITheme change cannot repaint it away. (The CyberGIRL's
own Mods panel is the one exception — it follows the active CyberDeck colour scheme by design.)

The Source **chips** take the colour in their BORDER and TEXT only and keep the filter row's shared dark
grey fill: they sit among the Type / Rarity / Guild chips, and a coloured fill would break that row's
contrast and grouping. Their lit state lightens the grey (`NEUTRAL_FILL_META`) rather than repainting it.

**Which packs get a Source chip.** Only packs that (a) are enabled, (b) contribute at least one card to
this catalogue, and (c) name `icons_and_minions` in their `games` list — or name no games at all, which
the loader reads as "every game". Cards are the shared currency between layers, so an IconsTD or Empire
Icon pack can legitimately ship an Icon or two; without the `games` test both shipped example packs
advertised themselves in the Icons & Minions catalogue.

**Mod cards are sold in the Shop.** The catalogue lists them beside the shipped cards (no Core-only or
season pin), and a pack enabled while the shop is open brings its cards in live. A modded card carries
`Season.MOD`, which has no bounty board — so it is treated as **unlocked by installation**: its rarity
still sets its price, but no campaign tier can gate it.

## Runtime extension contracts

See [extension-contracts.md](extension-contracts.md) for supported versioned hooks, trusted providers,
`td_specials.json`, `brawl_moves.json`, validation/workload limits and game-target loading semantics.

## Where mods live

`ModLoader` scans two roots at startup, in order:

1. `res://mods/` — read-only packs bundled in the repo (flagged `builtin`; enable preferences remain profile-bound, deletion/editing is unavailable). The repo
   ships a starter pack for the mini-games that have one: `example_td` (IconsTD) and `example_ei`
   (Empire Icon). The Icons & Minions pack (`example_im`) was retired — the two remaining packs
   cover the same pipeline, and the in-game Card Editor's **Save Mod** writes real Icons & Minions
   mod content, which is a better worked example than a stub.
2. `user://mods/` — user-installed packs. Enable/disable preferences are profile-bound; disabling does not move or delete their folders. The legacy `_disabled` scan root remains supported.

A mod is a **folder** containing a `mod.json` manifest plus any of the optional per-content JSON files and
an `art/` folder. Folders beginning with `.`, and the reserved `_disabled` / `_custom_cards` names, are
skipped. Every file except `mod.json` is optional — a pack ships only what it targets.

Content ids are re-prefixed at load time to `mod_<mod_id>_<your_id>` so packs never collide with
core content or each other. Reference an id from *within the same mod* by its bare authored form only where
a converter says so (e.g. ship `parts`, weapon `components`); cross-references pass through verbatim.
Achievements use the separate namespace described below.

---

## `achievements.json` — shared profile achievements (optional)

An array of definitions, read by `AchievementMgr` for enabled, build-compatible
packs. Each pack appears as a separate game tab named from its manifest `name`.

```json
[
  {"id": "first_win", "title": "First Victory", "description": "Win a campaign match",
   "event": "campaign_win", "target": 1, "icon": "art/first_win.png"}
]
```

`id`, `title`, `description`, and `event` are required nonempty strings. Local IDs
and event names contain only lowercase ASCII letters, digits and underscores.
`target` defaults to 1 and must be an integer from 1 through 2147483647 (counters
saturate at that maximum). `icon` is optional and
relative to the mod folder; absolute paths and parent traversal are rejected.
Missing art uses the shared placeholder. Invalid entries and duplicate IDs are
skipped with a warning. Global IDs are `mod:<mod_id>:<id>` and the game category is
`mod:<mod_id>`, distinct from core achievements and other packs.

Gameplay calls `AchievementMgr.record_mod_event(mod_id, event, profile_id)` once
at its committed mutation boundary, passing the profile captured when the action
began. Each accepted event increments that mod's counter by one. Unknown/disabled
events or a noncurrent profile return false without writes. Gameplay must deduplicate
replayed actions; the achievement manager does not infer match identities. Counts
and unlocks persist in the existing per-profile `achievements.json`. Disabling or
uninstalling a pack hides its rows and tab while preserving progress for reinstallation.
See [ADR 0039](../architecture/decisions/0039-mod-achievements.md).

## `mod.json` — the manifest (required)

The one required file. Read in `_load_mod`. Top-level object. All fields are technically optional to the
loader (each has a fallback), **but `_validate_manifest` now requires `mod_id`, `name`, and `version` to be
present and non-empty — a manifest missing any of them is skipped.**

| Key | Type | Required | Default | Notes |
|-----|------|----------|---------|-------|
| `mod_id` | String | yes* | folder name | The pack id. Everything in the pack is prefixed `mod_<mod_id>_`. Keep it short, lowercase, unique. |
| `name` | String | yes* | `mod_id` | Human-readable pack name shown in Mods screens. |
| `version` | String | yes* | `"0.0.1"` | Free-form version string. |
| `author` | String | no | `"Unknown"` | Shown in Mods screens. |
| `games` | Array of String | no | `[]` (all) | Which mini-game(s) this pack targets. Empty/absent = applies to all. Known values: `icons_and_minions`, `icons_td`, `empire_icon`, `icon_brawl`, `icon_arena`. Unknown values load anyway but log a warning. |
| `extension` | Object | no | absent | Strict version-1 hierarchy: `version`, `kind`, `parent`; explicit `games` must equal `[parent]`. See [hierarchy](mod-hierarchy.md). |
| `content_contract` | Object | no | absent | Strict version-1 `base`, `available`, `planned_unlockable`; descriptive content identities, no automatic unlock/install. |

\* Required by `_validate_manifest`, which skips the mod (with a `push_warning`) if the field is
missing/empty. Unknown legacy top-level keys and unknown legacy `games` values warn. Hierarchical parents/targets and versioned metadata must pass [the strict contract](mod-hierarchy.md); invalid declarations are skipped.

```json
{
  "mod_id": "example_ei",
  "name": "Example Pack — Empire Icon",
  "author": "FestQuest Team",
  "version": "1.0.0",
  "games": ["empire_icon"]
}
```

---

## `cards.json` — Icons & Minions cards

Top-level **array** of card objects. Converted by `_convert_mod_card` (+ `_convert_ability`,
`_convert_art_focus`). A card with no `id` is skipped. Season is forced to `MOD`.

| Key | Type | Default | Notes |
|-----|------|---------|-------|
| `id` | String | — (required) | Bare id; final card id is `mod_<mod_id>_<id>`. |
| `name` | String | `id` | Display name. |
| `rarity` | String | `"COMMON"` | `COMMON` / `ODD` / `RARE` / `EXOTIC`. |
| `card_class` | String | `"MINION"` | `ICON` / `MINION` / `GEAR` / `SPECIAL`. |
| `guild` | String | `"IMPERIAL_LEGION"` | `IMPERIAL_LEGION` / `MAGES_GUILD` / `TRASHFIGHTERS` / `BARDS_COLLEGE` / `GOURMET_GUILD` / `SHADOW_LEGION`. |
| `default_life_state` | String | `"LIVING"` | `LIVING` / `UNDEAD` (mods cannot author `MECH`). |
| `base_health` | int | `1` | HP. |
| `base_damage` | int | `1` | Attack. |
| `base_shield` | int | `1` | Defense. |
| `base_speed` | int | `1` | Speed. |
| `subclass` | String | `""` | Free-form subclass tag. |
| `flavor_text` | String | `""` | Flavor. |
| `keywords` | Array of String | `[]` | Each validated against `Constants.is_keyword_known`; unknown keywords are dropped with a warning. |
| `attack_ability` / `defense_ability` / `passive_ability` / `gear_ability` / `special_ability` | Object | (none) | Ability blocks — see below. Only parsed when the value is an object. `passive_ability` was formerly `class_ability`; the old key is still read when `passive_ability` is absent, so pre-rename mods keep loading. |
| `art_focus` | Object | (none, centered) | `{ "focal_point": [x, y], "zoom": float }` — crop framing (0–1 coords, default `[0.5, 0.5]`, zoom `1.0`). |
| `model_shape` | int | `0` | Placeholder-primitive selector for 3D layers (Empire Icon). |
| `model_scene` | String | `""` | A `res://` GLB/PackedScene path loaded instead of the primitive (only if it exists). |
| `model_character_id` | String | `""` | A saved-character id rendered by UnitModelFactory; takes precedence over `model_scene`. |

Card art: drop a PNG/JPG in the pack's `art/` folder named `<id>.png` (see `art/` below).

### Ability block (`_convert_ability`)

| Key | Type | Default | Notes |
|-----|------|---------|-------|
| `name` | String | `""` | |
| `description` | String | `""` | |
| `keyword` | String | `""` | Stored as StringName; not validated here. |
| `damage_modifier` / `shield_modifier` / `speed_modifier` / `health_modifier` | int | `0` | Stat modifiers. |
| `attack_type` | String | `"MELEE"` | `MELEE` / `RANGED` / `SPELL`. |
| `element` | String | `"PHYSICAL"` | `FIRE` `STORM` `FROST` `POISON` `MAGIC` `PHYSICAL` `HEAL` `SANGUINE` `HEX` `SHRED` (`SPELL` aliases `MAGIC`). |
| `elemental_chance` | int | `0` | Cumulative percentage: each 100 guarantees one pip application; the remainder rolls an extra. |
| `use_proc_standard` | bool | `true` | Use creature class/rarity chance (50/100/150%); false uses authored chance. Gear always uses authored chance. |
| `elemental_stack_immunity` | bool | `false` | Blocks new elemental stacks from all sources; does not negate direct damage or clear existing stacks. |
| `elemental_chance_bonus` | int | `0` | Weapon bonus added to the wielder's elemental chance in attack stance; elemental surge specials grant matching-element chance for the rest of the turn. |
| `stack_count` | int | `1` | Pips per application; editable independently of keyword. |
| `projectile_shape` | String or int | `0`/`AUTO` | `AUTO` `BALL` `BOLT` `CONE` `BEAM` `BURST` `NONE`, or a raw int 0–6. Cosmetic. |
| `vfx_scale` | float | `1.0` | |
| `tracer_particle_id` | String | `""` | Shared `ParticlePreset` ID used along the source-target path. Empty keeps the classic tracer; `__none__` hides it. Cosmetic. |
| `impact_particle_id` | String | `""` | Shared `ParticlePreset` ID burst at the target. Empty chooses the element default; `__none__` suppresses it. Cosmetic. |
| `sound_effect_id` | String | `""` | Registered `AudioMgr` sound ID for the hit. Empty chooses the element sound; `__none__` silences it. Cosmetic. |
| `keyword_value` | int | `-1` | Standardized 0–100 keyword param; `-1` = unset (engine uses legacy floats). |
| `resist_percent` | float | `0.0` | |
| `stun_chance` | float | `0.0` | |
| `dodge_chance` | float | `0.0` | |
| `elemental_resistances` | Array of String | `[]` | Element names (same table as `element`); unknown entries dropped. |

---

## `characters.json` — playable character presets

Top-level **array**. Built by `CharacterRegistry.from_json` (`shared/types/character_registry.gd`). A
preset over a **built-in base rig** — no GLB shipped. Skipped if `id` is empty or `base_id` isn't a known
built-in playable.

| Key | Type | Default | Notes |
|-----|------|---------|-------|
| `id` | String | — (required) | Final id `mod_<mod_id>_<id>`. |
| `display_name` | String | `id` | |
| `description` | String | `""` | |
| `base_id` | String | `"hero"` | Must be a built-in playable base (`CharacterRoster.is_builtin_playable`), else skipped. |
| `cosmetics` | Object | `{}` | Normalized by `CosmeticsCatalog.normalize`. |
| `loadout` | Object | `{}` | `{ slot_index(String) → item_id(String) }` (int-keyed after decode). |
| `loadout_palettes` | Object | `{}` | Same shape as `loadout`, for palette assignments. |

---

## `outfits.json` — skinned clothing

Top-level **array**. Built by `OutfitRegistry.from_json` (`shared/types/outfit_registry.gd`). Skipped if
`id` is empty or `parts` resolves to nothing. See `making_an_outfit.md` for the full authoring pipeline.

| Key | Type | Default | Notes |
|-----|------|---------|-------|
| `id` | String | — (required) | Final id `mod_<mod_id>_<id>`. |
| `display_name` | String | `id` | |
| `description` | String | `""` | |
| `slot` | int | `SLOT_ARMOR` (3) | OutfitDefinition slot int. |
| `parts` | Array of String | `[]` | GLTF/GLB paths. A `res://`/`user://` path is kept; a bare filename resolves relative to the mod folder. Empty = skipped. |
| `hides` | Array of String | `BELOW_NECK` if absent | Body regions to delete: `head` `torso` `arms` `hands` `legs` `feet` (or `below_neck`). |
| `fit_scale` | float | `1.0` | |
| `fit_offset` | Array `[x,y,z]` | `(0,0,0)` | |
| `neck_clip_offset` | float | `0.0` | |
| `conforming` | bool | `false` | When `true`, the mod also registers a Phase-2 `OutfitItem` (morph-following baked cloth) — see below. |

**Conforming path** — when `conforming: true`, the same entry is *additionally* passed to
`OutfitItem.from_json` (`plugin_api/character/outfit_item.gd`), which reads: `id`, `display_name`,
`skin_offset` (float), `slots` (Array of String, default `["body"]`), `driven_channels` (Array of String),
`hides` (as above), `mesh_paths` **or** `parts` (Array of String), `fit_scale` (float), and `material_maps`
(Object — dye override; see `making_an_outfit.md` §7).

---

## `cosmetics.json` — hair / eyebrow dye variants

Top-level **array**. Built by `CosmeticItem.from_json` (`shared/types/cosmetic_item.gd`). Reuses a
**shipped** base hair/brow mesh and only overrides its materials. Skipped if `id` or `file` is empty.

| Key | Type | Default | Notes |
|-----|------|---------|-------|
| `id` | String | — (required) | Final id `mod_<mod_id>_<id>`. |
| `display_name` | String | `id` | |
| `category` | String | `"hair"` | Cosmetic category (e.g. `hair`, brow). |
| `file` | String | — (required) | The shipped base mesh to reuse. Empty = skipped. |
| `fit_scale` | float | `1.0` | |
| `material_maps` | Object | `{}` | Dye/material overrides (deep-copied). |

---

## `palettes.json` — garment colourways

Top-level **array**. Built by `ClothingPalette.from_json` (`plugin_api/character/clothing_palette.gd`).
Pure colour data applied to any base garment at equip time. Skipped if `id` is empty.

| Key | Type | Default | Notes |
|-----|------|---------|-------|
| `id` | String | — (required) | Final id `mod_<mod_id>_<id>`. |
| `display_name` | String | `id` | |
| `category` | String | `""` | |
| `main` / `alt` / `accent` | String (hex) | `"#ffffff"` | HTML hex colours (invalid → white). |
| `finish` | Object | `{}` | Metallic/roughness/glow finish block (deep-copied). |

---

## `td_levels.json` — IconsTD maps

Top-level **array**. Converted by `_convert_td_level` → `TDMapDef`. Skipped if `id` is empty. Level id
becomes `mod_<mod_id>_<id>`, appended after the campaign levels.

| Key | Type | Default | Notes |
|-----|------|---------|-------|
| `id` | String | — (required) | |
| `display_name` | String | `id` | |
| `tier` | String or int | `"COMMON"` | Rarity name or int. |
| `cols` | int | `14` | Grid width. |
| `rows` | int | `9` | Grid height. |
| `path` | Array of `[col,row]` | `[]` | Creep path cells. |
| `base_hp` | int | `20` | |
| `start_essence` | int | `Constants.TD_START_ESSENCE` | |
| `waves` | Array of Object | `[]` | Per-wave dicts — see below. |

Wave object: `rarity` (String/int, `COMMON`), `count` (int, `1`), `hp_mult` (float, `1.0`),
`interval` (float, `1.0`), optional `boss` (bool), optional `reward` (int).

---

## `ei_buildings.json` — Empire Icon buildings

Top-level **array**. `_convert_ei_building` → `EIBuildingDef`. Skipped if `id` empty. Id →
`mod_<mod_id>_<id>`.

| Key | Type | Default |
|-----|------|---------|
| `id` | String | required |
| `display_name` | String | `id` |
| `cost` | Object | `{}` — see cost dicts below |
| `build_cost` | float | `20.0` |
| `footprint` | float | `2.0` |
| `hp` | int | `400` |
| `model_shape` | int | `2` |
| `model_height` | float | `0.0` |
| `pop_provided` | int | `0` |
| `max_level` | int | `1` |

## `ei_ships.json` — Empire Icon ships

Top-level **array**. `_convert_ei_ship` → `EIShipDef`. Skipped if `id` empty.

| Key | Type | Default |
|-----|------|---------|
| `id` | String | required |
| `display_name` | String | `id` |
| `cost` | Object | `{}` |
| `build_time` | float | `12.0` |
| `pop_cost` | int | `2` |
| `hp` | int | `200` |
| `garrison_capacity` | int | `3` |
| `attack_range` | float | `11.0` |
| `projectile_damage` | int | `8` |
| `fire_window` | float | `2.0` |
| `move_speed` | float | `5.0` |
| `model_shape` | int | `2` |
| `model_height` | float | `0.7` |
| `model_radius` | float | `0.9` |
| `length_scale` | float | `1.7` |

**Cost dicts** (`cost` on buildings/ships): `{ resource → amount }` where the resource key is a name
(`FOOD` `WOOD` `STONE` `METAL`) or its int id as a string (`"1"`); amounts are ints.

## `ei_factions.json` — Empire Icon faction override

Top-level **array**. `_convert_ei_faction` → `EIFactionDef`. **Overrides one of the six S25 guilds'
identity — it does not add a new guild.** Not id-prefixed (keyed by the guild it overrides).

| Key | Type | Default | Notes |
|-----|------|---------|-------|
| `faction` | String or int | `IMPERIAL_LEGION` | Which guild to override (guild enum name or int). |
| `display_name` | String | `""` | |
| `fill_color` | hex or `[r,g,b(,a)]` | grey | See colour values below. |
| `secondary_color` | hex or `[r,g,b(,a)]` | light grey | |
| `edge_color` | hex or `[r,g,b(,a)]` | near-black | |
| `art_code` | String | `"IL"` | |
| `building_names` | Object | (none) | Per-building name overrides. |

---

## `arena_maps.json` — Icon Arena maps

Top-level **array**. Converted by `_convert_arena_map` → `IAMapDef` → `IAMapLibrary`. Skipped if `id`
empty. Id → `mod_<mod_id>_<id>`, appended after the built-in maps. Only loaded for a pack targeting
`icon_arena` (but the file is read regardless of the `games` list).

| Key | Type | Default | Notes |
|-----|------|---------|-------|
| `id` | String | required | |
| `display_name` | String | `id` | |
| `ground_size` | Array `[x,z]` | `[60,60]` | Flat ground extent in world units. |
| `ground_color` | hex or `[r,g,b(,a)]` | dark green | |
| `obstacles` | Array of Object | `[]` | Box cover: each `{ "pos": [x,y,z], "size": [x,y,z] }` (size = full box extent; pos defaults `(0,0,0)`, size `(1,1,1)`). |
| `spawns` | Array of `[x,y,z]` | `[]` | Spawn points on the ground. First is the player's; the rest are dummies. |
| `command_posts` | Array of `[x,y,z]` | `[]` | Control-mode marker positions (data only). |
| `flags` | Array of `[x,y,z]` | `[]` | CTF-mode marker positions (data only). |
| `default_mode` | String | `"deathmatch"` | Mode id the map defaults to (matches IAModeRegistry). |

## `brawl_stages.json` — Icon Brawl stages

Top-level **array**. Converted by `_convert_brawl_stage` → `IBStageDef` → `IBStageLibrary`. Skipped if
`id` empty. Id → `mod_<mod_id>_<id>`, appended after the built-in stages.

| Key | Type | Default | Notes |
|-----|------|---------|-------|
| `id` | String | required | |
| `display_name` | String | `id` | |
| `platforms` | Array of `[cx,cy,hw,hh]` | `[]` | One 4-float array per platform: `(center_x, center_y, half_width, half_height)` on the XY plane. Entries with fewer than 4 numbers are skipped. |
| `pass_through` | Array of bool | `[]` | Parallel to `platforms`: `true` = soft (jump-through) platform, `false` = solid. Missing/short = solid. |
| `blast_min` | Array `[x,y]` | `[-26,-16]` | Bottom-left of the KO blast boundary. |
| `blast_max` | Array `[x,y]` | `[26,20]` | Top-right of the KO blast boundary. |
| `respawn_center` | Array `[x,y]` | `[0,12]` | Center of the top respawn platform. |

---

## `ammo.json` — overworld ammo

Top-level **array**. `_convert_ammo` → `AmmoDefinition` → `AmmoRegistry`. Skipped if `id` empty. Id →
`mod_<mod_id>_<id>`.

| Key | Type | Default | Notes |
|-----|------|---------|-------|
| `id` | String | required | |
| `display_name` | String | `id` | |
| `ammo_family` | String | `""` | |
| `item_id` | String | own id | Inventory stack consumed; bare id is prefixed like `id`. |
| `fouls_rifling` | bool | `false` | |
| `base_magnitude` | int | `0` | |
| `slash_pct` / `pierce_pct` / `chop_pct` / `blunt_pct` | int | `0` | Damage split. |
| `silver` | bool | `false` | |
| `vs_undead_mult` / `vs_living_mult` | float | `1.0` | |
| `burn_per_tick` | float | `0.0` | |
| `explode_radius` | float | `0.0` | |
| `explode_edge_falloff` | float | `0.3` | |
| `credit_cost` | int | `0` | |
| `recovery_chance` | float | `0.0` | |

## `ships.json` — overworld ship blueprints

Top-level **array**. `_convert_ship_blueprint` → `ShipBlueprint` → `ShipRegistry`. Skipped if `id` empty.

| Key | Type | Default | Notes |
|-----|------|---------|-------|
| `id` | String | required | |
| `display_name` | String | `id` | |
| `hull_id` | String | `""` | |
| `parts` | Object | `{}` | `socket_id(String) → part_id(String)`; referenced ids pass through as authored. |
| `tint_hull` | bool | `false` | |
| `hull_color` | hex or `[r,g,b(,a)]` | brown | |
| `sail_color` | hex or `[r,g,b(,a)]` | off-white | |

## `weapon_blueprints.json` — overworld weapon blueprints

Top-level **array**. `_convert_weapon_blueprint` → `WeaponBlueprint` → `WeaponBlueprintRegistry`. Skipped
if `id` empty.

| Key | Type | Default | Notes |
|-----|------|---------|-------|
| `id` | String | required | |
| `display_name` | String | `id` | |
| `weapon_type` | String | `""` | |
| `slot` | int | `0` | |
| `attach` | String | `"RightHand"` | Attach bone. |
| `components` | Object | `{}` | `class(String) → component_id(String)`; passes through as authored. |
| `model_height` | float | `0.8` | |
| `model_pos` | Array `[x,y,z]` | `(0,0,0)` | |
| `model_scale` | float | `1.0` | |
| `attack_bonus` / `defense_bonus` | int | `0` | |

## `weapon_components.json` — overworld weapon components

Top-level **array**. `_convert_weapon_component` → `WeaponComponent` → `WeaponComponentRegistry`. Skipped
if `id` empty.

| Key | Type | Default |
|-----|------|---------|
| `id` | String | required |
| `display_name` | String | `id` |
| `component_class` | String | `""` |
| `weapon_families` | Array of String | `[]` |
| `mesh_path` | String | `""` |
| `procedural` | String | `""` |
| `material_maps` | Object | `{}` |
| `offense` / `defense` / `speed` / `reach` / `durability` / `crit` / `weight` / `balance` | int | `0` |
| `slash_pct` / `pierce_pct` / `chop_pct` / `blunt_pct` | int | `0` |
| `composition` | String | `""` |
| `dmg_mult` | float | `1.0` |
| `crit_bonus` | int | `0` |
| `vs_living_mult` / `vs_undead_mult` | float | `1.0` |
| `range_bonus` / `reload_mod` / `accuracy` / `spread` | int | `0` |
| `fit_scale` | float | `1.0` |

---

## `art/` folder — card textures

Any `.png` / `.jpg` in the pack's `art/` folder is loaded at runtime (`Image.load`, no import step) and
keyed to `mod_<mod_id>_<filename-without-extension>`. So a card with `id: "festival_sprite"` gets its art
from `art/festival_sprite.png`. Cards without matching art fall back to a guild-coloured rectangle.

## `hook.gd` — code hook (advanced)

Optional. A GDScript file implementing the `IModHook` interface (`get_mod_id`, `get_hook_names`,
`on_hook`). Compiled from source at load and registered with `ModRegistry`. A hook that fails to compile
or doesn't implement all three methods is skipped with a warning.

---

## Common value formats

- **Colours** (`_color_from_json`): a hex string (`"#RRGGBB"` / `"#RRGGBBAA"`), an `[r,g,b]` or `[r,g,b,a]`
  array of 0–1 floats, or the field's default when absent/malformed.
- **Vector3** (`_vector3_from_json`): an `[x, y, z]` array of floats, else the default.
- **Rarity** (`_rarity_from_json`): a name (`COMMON`/`ODD`/`RARE`/`EXOTIC`) or a raw int.

---

## Minimal example mod tree

```
my_mod/
├── mod.json                 # required manifest
├── cards.json               # Icons & Minions cards
├── art/
│   └── festival_sprite.png  # matches card id "festival_sprite"
├── td_levels.json           # IconsTD map (only if games includes icons_td)
└── hook.gd                  # optional code hook
```

`mod.json`:

```json
{
  "mod_id": "my_mod",
  "name": "My First Pack",
  "author": "you",
  "version": "1.0.0",
  "games": ["icons_and_minions"]
}
```

`cards.json`:

```json
[
  {
    "id": "festival_sprite",
    "name": "Festival Sprite",
    "rarity": "COMMON",
    "card_class": "MINION",
    "guild": "BARDS_COLLEGE",
    "default_life_state": "LIVING",
    "base_health": 4,
    "base_damage": 2,
    "base_shield": 1,
    "base_speed": 3,
    "flavor_text": "A test minion.",
    "attack_ability": {
      "name": "Spark Jab",
      "attack_type": "MELEE",
      "element": "PHYSICAL",
      "damage_modifier": 0
    }
  }
]
```

Drop the folder in `user://mods/`, launch, and check the console: `ModLoader` logs
`Loaded 'My First Pack' by you (…)`. See the shipped `res://mods/example_{im,td,ei}/` packs for one
working example of every content type.

## Namespaced mod currencies

Scripted mods can register isolated profile currencies through `CurrencyMgr`:

```gdscript
CurrencyMgr.register_currency("my_mod:tokens", {
    "name": "Tokens", "icon_path": "res://mods/my_mod/token.png", "symbol_overlay": "t"
})
var balance := CurrencyMgr.get_currency("my_mod:tokens")
var result := CurrencyMgr.apply_currency_transaction(
    "my_mod:tokens", receipt_id, delta, participant_documents, profile_id)
```

IDs require a nonempty `mod:currency` namespace. Definitions are runtime metadata;
register before mutation. `icon_path` and `symbol_overlay` are optional strings.
`shared/ui/currency_symbol.gd` accepts the definition via `configure()` and draws
the standard Doubloon coin when no texture is supplied. `currency_changed(id,
amount)` reports refreshed balances; `get_lifetime_currency(id)` returns positive
income accumulated without subtracting spending. `get_currency_definition(id)`
returns a copy of presentation metadata.

Balances, lifetime income and per-currency idempotency receipts persist under
`custom_currencies` in the active profile's `currency.json`. They do not change
Doubloons or Credits. Custom balances and lifetime income are nonnegative whole
units bounded by 9,007,199,254,740,991 for exact JSON persistence. Existing profiles start new currencies at zero; grants or
migration must use an explicit mod transaction. Disabling a mod retains its purse.
Save-slot deserialization preserves these profile-wide balances and receipts.
Transactions use the [recoverable profile economy contract](../architecture/decisions/0042-profile-economy-transactions.md),
including stale-profile rejection, malformed-document protection and optional
`refund_on_interrupt = true` for currency-only entry fees. Retry failures using the
same identity. Transaction identities are scoped to their currency.

Iconic Elements registers `iconic_elements:electrum` with name `Electrum` and
`symbol_overlay: "e"`. The shared TCG profile bar resolves its active rules context
through `TCGModContext.currency_id()`; an empty ID retains the host Doubloon display.
Verification: `tools/verify_mod_currencies.tscn` requires isolated XDG directories
because it creates fixture profiles.

### Authored TCG spawn price

Card JSON accepts optional `spawn_point_cost`, an integer 0–5. Positive values set the printed TCG SP cost independently of acquisition rarity and doubloon price; zero or omission uses current class/rarity defaults (Common/Odd Gear 1 SP; Rare/Exotic Gear 2 SP). Positive custom overrides remain independent of that ladder. The Card Editor and ModLoader preserve it. Attack delivery and elemental resistance remain independently authored ability fields.
