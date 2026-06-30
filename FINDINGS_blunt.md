# FINDINGS_blunt — Phase 1G Step 0 (read-only)

## 1. Current single_blade blade profiles (slash/pierce/chop)

Profiles are **not authored per-blade today** — `_ph_blade_stats()` in
`register_weapon_components.py` derives them from `cross`/`curve`:
- `diamond` → `20/75/5` (thrust)
- `curve > 0.02` → `50/5/45` (curved cutter)
- else → `62/8/30` (straight cutter)

| Blade | cross/curve | slash | pierce | chop | Σ |
|---|---|---|---|---|---|
| blade_cutlass | flat 0.06 | 50 | 5 | 45 | 100 |
| blade_hanger | flat 0.00 | 62 | 8 | 30 | 100 |
| blade_saber | flat 0.10 | 50 | 5 | 45 | 100 |
| blade_backsword | flat 0.00 | 62 | 8 | 30 | 100 |
| blade_broadsword | diamond | 20 | 75 | 5 | 100 |
| blade_rapier | diamond | 20 | 75 | 5 | 100 |
| blade_smallsword | diamond | 20 | 75 | 5 | 100 |
| blade_falchion | flat 0.05 | 50 | 5 | 45 | 100 |
| blade_estoc | diamond | 20 | 75 | 5 | 100 |

All nine sum to 100. ✔ (spot-checked `blade_cutlass_iron.tres` → 50/5/45.)

## 2. WeaponComponent schema

⚠ **Discrepancy with prompt:** `SCHEMA_VERSION` is already **3**, not 2.
v3 was consumed by the **Composition block** (composition/dmg_mult/crit_bonus/
vs_living_mult/vs_undead_mult), landed in a prior phase. `migrate()` has two
branches: `<2` (adds the 11 stat fields), `<3` (adds the Composition block).

→ **Adaptation:** blunt will be **v4**, not v3. Step 1 bumps to `SCHEMA_VERSION = 4`
and adds a `<4` migrate branch defaulting `blunt_pct = 0` (a v2 OR v3 `.tres` still
loads clean). This matches the prompt's intent ("an existing v2 `.tres` loads with
blunt_pct = 0") while respecting the already-spent v3.

## 3. WeaponBlueprint.get_stats()

Returned keys: `offense, defense, speed, reach, durability, crit, weight, balance,
slash_pct, pierce_pct, chop_pct, chop_power`. Damage profile read from the **blade**
component only; `chop_power = float(blade.offense) * float(blade.chop_pct) / 100.0`.

→ Step 2 adds `blunt_pct` (read from blade) + `blunt_power = blade.offense *
blunt_pct / 100.0`, and extends the `[WEAPON] get_stats` log.

## 4. Renormalization plan (Step 3)

The current formula yields only 3 distinct profiles; the target table is per-blade.
So Step 3 **replaces the formula's profile output with an explicit per-blade 4-wide
table**: extend each `PH_BLADES` row with `(slash, pierce, chop, blunt)` and have
`_ph_blade_stats()` take them as params instead of branching on cross/curve. The
offense/reach/durability/crit/weight derivation stays unchanged.

Target (each sums to 100):

| Blade | slash | pierce | chop | blunt | Σ |
|---|---|---|---|---|---|
| blade_cutlass | 53 | 5 | 38 | 4 | 100 |
| blade_hanger | 63 | 10 | 24 | 3 | 100 |
| blade_saber | 73 | 10 | 14 | 3 | 100 |
| blade_backsword | 43 | 28 | 24 | 5 | 100 |
| blade_broadsword | 52 | 10 | 33 | 5 | 100 |
| blade_rapier | 17 | 80 | 2 | 1 | 100 |
| blade_smallsword | 10 | 87 | 2 | 1 | 100 |
| blade_falchion | 33 | 5 | 57 | 5 | 100 |
| blade_estoc | 3 | 95 | 1 | 1 | 100 |

`_STAT_KEYS` in the python tool gains `"blunt_pct"`, and `write_component` emits
`schema_version = 4` + the new `blunt_pct` line. Re-running regenerates all
`components/*.tres` (every blade now 4-wide; non-blades keep blunt_pct = 0).

## STOP — awaiting go-ahead for Step 1.
