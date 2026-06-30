# FINDINGS_reach_speed — Phase 1K Step 0 (read-only)

All edits this phase land in `ff27/scripts/overworld_melee.gd` only.

## 1. Current swing timing (windup / active / recovery)

Frame data is per-swing-kind dicts (`overworld_melee.gd:98–104`):
```gdscript
const FAST_MOVE    = {"startup": 0.05, "active": 0.09, "recovery": 0.17, "reach": 1.4, "radius": 1.1}
const CHARGED_MOVE = {"startup": 0.16, "active": 0.12, "recovery": 0.40, "reach": 1.6, "radius": 1.35}
```
The active swing's frame data lives in **`var _move: Dictionary`** (`:112`):
- charged → `_move = CHARGED_MOVE` (`:242`, const ref).
- unarmed fast → `_move = FAST_MOVE` (`:261`, const ref).
- sword fast → `_next_sword_combo()` builds a **fresh** dict (`:292–298`) reusing FAST's startup/active/
  reach/radius and overriding `recovery` per combo step (`SWORD_HIT_RECOVERY 0.18` for A/B,
  `SWORD_FINISHER_RECOVERY 0.40` for the C finisher).

`_enter(state)` (`:307`) reads `_move["startup"/"active"/"recovery"]` into `_state_time`; on RECOVERY it
also calls `_animator.request_action(_rec_anim, _move["recovery"])`. `_total_time()` (`:326`) =
`startup + active + recovery`, passed to `_animator.request_action(anim, _total_time())` in `_start_swing`
(`:268`).

⚠ `_move` is often a **const reference** (FAST_MOVE/CHARGED_MOVE) — must NOT be mutated in place. → Apply
the speed multiplier at the point of USE (`_enter` / `_total_time`), not by editing `_move`.

## 2. How `_do_hit_scan()` places the hit volume

(`:345–350`)
```gdscript
var fwd: Vector3 = Vector3(sin(_model.rotation.y), 0.0, cos(_model.rotation.y))
var center: Vector3 = _body.global_position + fwd * float(_move["reach"]) + Vector3(0.0, HIT_HEIGHT, 0.0)
_sphere.radius = _move["radius"]
params.transform = Transform3D(Basis(), center)
```
→ Reach injects as `eff_reach = float(_move["reach"]) + reach_bonus`; radius unchanged.

## 3. Attacker→target distance at hit time

Yes. In the per-hit loop (`:382`) the collider is `col`; the horizontal distance is
`var d := (col as Node3D).global_position - _body.global_position; d.y = 0.0; d.length()`. Available for
the clinch dead-zone check (combat targets only).

## 4. Equipped-weapon stats reachable from the controller

Yes — already done three times (`_base_attack_damage` `:202`, `_build_combat_packet` `:430`, the harvest
block `:364`): `EquipmentMgr.equipped_in_slot(WEAPON|TWO_HANDED)` → `WeaponBlueprintRegistry.get_blueprint`
→ `get_stats()`. `get_stats()` returns `speed` and `reach`. → Add a small `_equipped_stats()` helper.

## RECOMMENDATION

`_do_hit_scan()` runs **every physics frame during ACTIVE**, so resolving `get_stats()` there (per frame)
would spam the `[WEAPON] get_stats` log and re-query needlessly. **Compute speed/reach ONCE per swing in
`_start_swing()`** and cache into fields:
- `_time_mult` (from `speed`, the spec's `_speed_time_mult()` clamp) — used by `_enter`/`_total_time`.
- `_reach_bonus = reach * REACH_SCALE` (metres) — used by `_do_hit_scan` placement.
- `_reach_stat` (raw reach) — used for the clinch `min_range`.
Log the `[WEAPON] speed=… time_mult=… reach=…` line once per swing. Flag off (or fists) → all default to
1.0 / 0 → timing + reach + clinch byte-identical to today. Clinch penalty applies to the **ENEMY bucket
only** (packet portions, or the int fallback amount) — never the harvest buckets.

## STOP — awaiting go-ahead for Steps 1–3.
