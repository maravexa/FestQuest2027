# FINDINGS_damageable_migration — Phase 1H Step 0 (read-only)

## 1. `apply_damage` implementers reachable in the overworld

| Class | File:line | Kind | Signature |
|---|---|---|---|
| `TargetDummy` | `ff27/scripts/target_dummy.gd:93` | **flesh/combat** (the only enemy today) | `func apply_damage(amount: int, _source: Node = null) -> void` |
| `HarvestableStructure` | `ff27/scripts/harvesting/harvestable_structure.gd:378` | **harvestable** (base for tree/bush/rock/ore) | `func apply_damage(amount: int, _source: Node = null) -> void` |

(`icons_tcg/.../tcg_card_instance.gd` has `apply_damage_resist_buff` — a different method, TCG-only, not reachable here.)

**Only one flesh target exists: `TargetDummy`.** Everything else with `apply_damage` is a harvestable that must stay on the int path.

## 2. Callers of `apply_damage` / `WorldHarvest.chop`

| Caller | File:line | Routes to | Notes |
|---|---|---|---|
| Melee — harvest (scripted) | `overworld_melee.gd:376,379` | `HarvestableStructure.apply_damage(int)` | wood→`harvest_amount`, stone/other→`flat_hit_damage` |
| Melee — enemy bucket | `overworld_melee.gd:383` | `TargetDummy.apply_damage(int)` | `_damage` (offense-scaled `combat_damage`) ← **migrate this only** |
| Melee — scattered harvest | `overworld_melee.gd:393,396` | `WorldHarvest.chop(int)` | untouched |
| Spell projectile | `spell_projectile.gd:88` | `*.apply_damage(int)` on **any** body | ⚠ hits **both** TargetDummy **and** HarvestableStructure |
| Spell projectile | `spell_projectile.gd:90` | `WorldHarvest.chop(int)` | untouched |

**⚠ Critical constraint:** `spell_projectile.gd:88` calls the int `apply_damage` on flesh targets too, and it is **out of scope** (Step 3 = `overworld_melee.gd` only). Therefore the flesh target's int `apply_damage` **must remain int-typed and behaviorally untouched**, or spells break.

**⚠ GDScript has no method overloading** — we cannot have both `apply_damage(int)` and `apply_damage(DamagePacket)` on the same class. The prompt's literal Step 2 signature `apply_damage(packet: DamagePacket, …)` is therefore not directly achievable without removing the int method (which breaks spells). **Resolution:** name the packet entry point `apply_damage_packet(packet, source) -> Dictionary` and keep legacy `apply_damage(int)` as the shared seam. Melee's enemy bucket dispatches: `if flag and weapon and col.has_method("apply_damage_packet"): col.apply_damage_packet(packet, _body)` else legacy int path.

## 3. hit_dir availability (for the §4 shield arc, consumed in 1I)

`_do_hit_scan()` already has both the attacker and the collider. The **attacker→target** vector is:
```gdscript
var to_target: Vector3 = col.global_position - _body.global_position
to_target.y = 0.0
packet.hit_dir = to_target.normalized() if to_target.length() > 0.001 else fwd
```
`_body.global_position` (attacker) and `col.global_position` (target) are both in hand; `fwd` (model facing, `Vector3(sin(_model.rotation.y),0,cos(_model.rotation.y))`, line 330) is the fallback. ✔ Derivable. Not consumed this phase (shield arc is 1I).

## 4. Target HP storage

- `TargetDummy`: `var _hp: int = MAX_HP` (`MAX_HP = 20`); decremented in its int `apply_damage`; drives `WorldHealthBar` + flash + `_die()`. **Per-enemy script, no shared enemy base class exists.**
- No `Damageable` / `DamagePacket` class exists yet (grep confirmed).
- `WorldHealthBar` lives at `shared/3d/world_health_bar.gd` (reusable).

## 5. Tick availability (for 1I bleed/poise — note only)

`TargetDummy._physics_process(delta)` exists (gravity settle, line 78). ✔ A per-frame tick is available for 1I regen/bleed. **Not used this phase.**

---

## RECOMMENDATION — cleanest home for `Damageable`

**Add the §2 Damageable block + `apply_damage_packet()` directly to `TargetDummy`** (the sole flesh target), rather than extracting a base class now. Rationale:
- There is exactly one flesh target; a base-class extraction would force migrating `_hp`/`MAX_HP`/bar/flash/die and risks the "behaviorally identical" mandate for zero present benefit.
- `apply_damage_packet` does **naive resolution** and delegates to the existing int path for the numeric effect, so identical damage is *provable*: `amt = int(round(packet.total()))` → reuse `apply_damage(amt, source)` (same HP, bar, flash, die) → return `{flesh_dmg = amt, shield_broke = false, staggered = false}`.
- The §2 defensive fields (`shield_integrity/shield_max=0`, `shield_arc_deg`, `armor_value/armor_integrity/armor_max=0`, `poise/poise_max`, `bleed_stacks=0`, regen timers) are added but **dormant** (flesh-only default).
- **1I follow-up:** when a real enemy roster lands, promote this block into a shared `Damageable` base class and move the layered resolver in. Logged here as the deferred refactor.

`DamagePacket` goes in `shared/types/damage_packet.gd` per Step 1 (it is combat-wide, not ff27-only).

## Files the cutover (Steps 1–3) will touch
1. `shared/types/damage_packet.gd` (new)
2. `ff27/scripts/target_dummy.gd` (Damageable block + `apply_damage_packet`; int path untouched)
3. `ff27/scripts/overworld_melee.gd` (flag + enemy-bucket packet build)

## STOP — awaiting go-ahead for Step 1.
