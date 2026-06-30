# FINDINGS_families — Phase 1J Step 0 (read-only)

## 1. How families are declared today

`BlacksmithDatabase.WEAPON_TEMPLATES` (`ff27/scripts/blacksmith_database.gd:15`) — one entry per
`weapon_type`:
```gdscript
&"single_blade": {
    "classes": {"required": [&"handle", &"blade"], "optional": [&"guard"]},
    "slot": EquipmentData.Slot.WEAPON, "attach": &"RightHand", "model_height": 0.8,
},
```
Five types today: `single_blade` (WEAPON), `axe` (WEAPON), `spear`/`hammer` (TWO_HANDED), `bow` (WEAPON).
The `weapon_families` array on each `WeaponComponent` is the *reverse* link (which families a part fits);
the editor cross-references it against `classes_for(weapon_type)`. **There is no `hands` field today** —
hand-count is implicit in `slot` (WEAPON = 1H, TWO_HANDED = 2H).

## 2. Hand-count / 2H + offhand model

- `EquipmentData.Slot` (`equipment_database.gd:24`): `WEAPON`(right), `OFFHAND`(left = shield),
  `TWO_HANDED`(both), `SPELL_RIGHT`, `SPELL_LEFT`, plus armor slots.
- `SLOT_CONFLICTS` (`:43`): `TWO_HANDED → [WEAPON, OFFHAND, SPELL_RIGHT, SPELL_LEFT]` and the reverse
  (`OFFHAND → [TWO_HANDED, SPELL_LEFT]`, `WEAPON → [TWO_HANDED, …]`). `EquipmentMgr.equip()` (`:33`)
  erases all `conflicting_slots(slot)` before assigning.
- ⇒ **A blueprint with `slot = TWO_HANDED` already CLEARS the offhand on equip** (proven path: spear,
  hammer). What it does *not* do is **block** a later shield equip — equipping a shield (OFFHAND) would
  knock the 2H weapon back off via the reverse conflict (mutual swap, not a lock).
- `EquipmentData.slot_for(item_id)` (`:173`) resolves a blueprint's slot via `bp.slot`, so EquipmentMgr
  routes blueprints exactly like built-ins. `_equipped` is `{slot:int → item_id}`.

## 3. ordered_component_ids() + get_stats()

- `CLASS_ORDER = [handle, bow, guard, blade, head, string, grip]` (`weapon_blueprint.gd:54`).
  `ordered_component_ids()` emits CLASS_ORDER members first, then **appends any class not in CLASS_ORDER
  in dict order** (forward-compat) — so the new classes (`haft/side1/side2/long_haft/pole/end1/end2`)
  already work, but in nondeterministic order until added to CLASS_ORDER.
- `get_stats()` sums all numeric axes across every resolved component, but reads the damage profile +
  `chop_power` **only from `component_class == &"blade"`**. The existing `head` components (axe/spear/
  hammer) carry **no** profile, so today only single_blade has a profile. → Step 3 must read the profile
  from head/side/end components too.

## 4. WeaponAssembler + optional slots

`WeaponAssembler.build()` (`shared/3d/weapon_assembler.gd:27`) iterates `bp.ordered_component_ids()` and
`if comp == null: continue` — an **absent** optional slot is simply not in `bp.components`, so it is never
iterated. ✔ Optional `side2`/`end2` need no special assembler handling; they're just absent keys.
Component discovery is family-agnostic: `WeaponComponentRegistry` scans `components/*.tres` by `id`; the
editor filters by `weapon_families` + `component_class`, so new `.tres` are auto-discovered.

---

## RECOMMENDATIONS

**`hands` + optional slots (Steps 1, 3):**
- Add `"hands": 1|2` to each WEAPON_TEMPLATES entry (explicit; also feeds the 1K reach/speed consumers).
- Map `hands == 2 → slot TWO_HANDED`, `hands == 1 → slot WEAPON` (reuse the proven offhand-clearing
  conflict; consistent with spear/hammer). New blueprints set their slot from this.
- Mark `side2`/`end2` in `classes.optional`; the absent-key skip in the assembler covers them.
- Add the seven new classes to `CLASS_ORDER` (deterministic assembly/disassembly order).
- `get_stats()` detects a "head" as **any component whose profile sums > 0** (class-agnostic;
  single_blade's lone blade is the degenerate case → byte-identical to today).

**`TWO_HANDED_LOCKS_OFFHAND` (Step 2) — the one real ambiguity:**
Because `slot = TWO_HANDED` *already* clears the offhand, the flag's meaningful new behavior is the
**BLOCK**: behind the flag, while a 2H weapon is held, an OFFHAND/shield equip is **refused** (instead of
the old mutual-swap that drops the weapon). Detection is simply `slot == TWO_HANDED` (⟺ hands==2 for
weapons), so EquipmentMgr needs no per-item hands lookup. Proposed:
- equip a `slot == TWO_HANDED` item → (flag on) explicitly erase OFFHAND + SPELL_LEFT and log
  `[WEAPON] equip 2H → offhand locked`.
- equip a `slot == OFFHAND` item while `_equipped.has(TWO_HANDED)` → (flag on) return false (blocked).
- flag off → neither branch runs; pure pre-1J behavior (TWO_HANDED still swaps via SLOT_CONFLICTS).

This satisfies the gate (double_blade locks offhand; single_hafted leaves it free) and makes the flag a
genuine toggle. ⚠ **Confirm** you want the TWO_HANDED-slot reuse (vs. a dedicated WEAPON-slot + hands-only
lock that decouples "held in right hand" from "blocks left hand").

## Files Steps 1–4 will touch
1. `ff27/scripts/blacksmith_database.gd` — 4 templates + `hands`, optional side2/end2.
2. `autoloads/equipment_manager.gd` — `TWO_HANDED_LOCKS_OFFHAND` clear + block + log.
3. `shared/types/weapon_blueprint.gd` — CLASS_ORDER additions + multi-head profile blend in get_stats().
4. `tools/blender/register_weapon_components.py` + regenerated `components/*.tres`.

## STOP — awaiting go-ahead for Step 1.
