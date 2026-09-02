# FINDINGS_matrix — Phase 1I Step 0 (read-only)

## 1. Damageable fields + resolution home (1H)

All §2 fields are present on **`TargetDummy`** (`ff27/scripts/target_dummy.gd:34–50`), the sole flesh target:
`shield_integrity/shield_max` (0), `shield_arc_deg` (120), `shield_facing` (`Vector3.FORWARD`),
`armor_value/armor_integrity/armor_max` (0), `poise/poise_max` (0), `bleed_stacks` (0),
`_shield_regen_timer`, `_poise_regen_timer` (0).

Resolution lives in `TargetDummy.apply_damage_packet(packet, source) -> Dictionary` (`:127`) — currently
**naive** (`int(round(packet.total()))` → delegates to int `apply_damage`). The legacy int `apply_damage`
(`:111`) stays for spell_projectile + flag-off.

→ **The matrix resolver + §11 combat constants live on `TargetDummy`** (the defender owns defense — doc
§10 ownership rule). Per the 1H note, when a real enemy roster lands this block promotes to a shared
`Damageable` base; for 1I it stays on TargetDummy (only flesh target). Harvest-routing constant
`BLUNT_REFERENCE` lives in `overworld_melee.gd` beside the existing `CHOP_REFERENCE`.

## 2. Tick availability → mechanism recommendation

`TargetDummy._physics_process(delta)` exists (`:96`, gravity settle). No `_process`.

→ **Recommend per-target `_physics_process`** for bleed ticking, poise/shield regen, and the stagger
window/immunity countdowns. Rationale: the tick already exists, no shared-timer autoload is needed, and
each Damageable owns its own timers (matches the defender-owns-defense rule). A shared timer would add
infra for one target with no benefit. Accumulate a `_bleed_tick_accum` toward `BLEED_TICK_INTERVAL`.

## 3. hit_dir + shield_facing

`packet.hit_dir` arrives set by 1H (`overworld_melee._build_combat_packet`): `(target.global_position −
_body.global_position)` flattened to Y=0, normalized = **attacker → target**.

The target knows its own facing via `shield_facing` (its own field). **Front-arc test:** a hit is
front-arc when the angle between `shield_facing` and **`−hit_dir`** (target → attacker) is ≤
`shield_arc_deg / 2`. Concretely `(-hit_dir).angle_to(shield_facing) <= deg_to_rad(shield_arc_deg*0.5)`,
guarded for a zero `hit_dir` (treat as front to be safe, or skip-shield — I'll treat zero as front).

⚠ `TargetDummy` does not rotate (static capsule), so `shield_facing` stays `Vector3.FORWARD`. The
mechanism is correct; **per-enemy facing (turning to track the player) is part of the deferred enemy
authoring pass**, not this phase. The flank/front gate test works by positioning the attacker relative
to `Vector3.FORWARD`.

## 4. Harvest material tagging → stone/ore routing

- Every harvest node carries `SceneAssetRegistry.HARVEST_KIND_META` (StringName) meta, stamped at spawn
  (`chunk_manager.gd:813`, `world_builder.gd:928`). Readable per-node via `get_meta(HARVEST_KIND_META)`.
- **Scripted harvestables (`HarvestableStructure`)** expose the same meta — 1H already reads
  `hs_kind = get_meta(HARVEST_KIND_META)` in the melee enemy/wood/other discriminator.
- Kinds defined: `HARVEST_WOOD = &"wood"`, `HARVEST_STONE = &"stone"` (`scene_asset_registry.gd:97–98`).
  **⚠ No `HARVEST_ORE` constant exists yet** — `stone` is the only mineable kind today. `_BASE_HP`
  (`world_harvest.gd:40`) is keyed by kind (`wood`:8, `stone`:12), confirming the tag is the routing key.

→ **Stone/ore routing (Step 5):** in `_do_hit_scan`, the "other-material" branch (kind ≠ wood) currently
sends `flat_hit_damage`. Split it: when kind is `HARVEST_STONE` (and a future `ore` kind), compute a
stone harvest amount from `blunt_power` normalized by `BLUNT_REFERENCE` — same clamp shape as the
wood/`chop_power` formula (`WOOD_CHOP_FLOOR`/`CEILING` analogues; reuse or mirror). Everything else keeps
the flat fallback. Applies to **both** paths: scripted `HarvestableStructure.apply_damage(int)` and
scattered `WorldHarvest.chop(int)` — harvest stays on the **int** seam (never packetised).

## 5. Constants — §11 audit

§11 supplies all matrix constants verbatim (FLESH_MULT, STAGGER_WEIGHT, SHIELD_DMG, FLESH_LEAK,
PIERCE_BYPASS_CHANCE, ARMOR_EFFECT, ARMOR_INTEGRITY_DMG, bleed block, poise block, SHIELD_REGEN_DELAY,
CHOP/BLUNT_REFERENCE). **⚠ Gap:** §2 names `SHIELD_REGEN_RATE` and `POISE_REGEN_RATE` but §11 gives only
the *delays*, not the rates. → I'll add starting values (`SHIELD_REGEN_RATE := 15.0`,
`POISE_REGEN_RATE := 12.0` integrity/poise points per second) flagged as 1I additions beyond §11. They
are dormant this phase (shield_max/poise_max default 0), so the values only matter once enemies are
authored. `RNG` for the pierce bypass roll uses a script-level `RandomNumberGenerator` (logged per roll).

## Files the cutover (Steps 1–5) will touch
1. `ff27/scripts/target_dummy.gd` — §11 constants, `WEAPON_MATRIX` gate, full §8 resolver, bleed,
   stagger, regen, all on the existing `_physics_process` tick.
2. `ff27/scripts/overworld_melee.gd` — `BLUNT_REFERENCE` + stone/ore harvest split (both harvest paths).

## STOP — awaiting go-ahead for Step 1.
