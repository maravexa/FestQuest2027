# FINDINGS_ranged.md — Phase 2 (Ranged Combat) Step 0 Discovery

**Date:** 2026-06-30
**Branch:** claude/blade-edge-spine-fix
**Scope:** Read-only audit of every system the Ranged Combat spec touches — equipped-weapon system, `Damageable`/`DamagePacket` resolver, harvest routing, inventory/currency, equipment slots, save system, blacksmith editor, placeholder generator, and the firing-controller seam. Produces the insertion-point map for §1–§9 of the spec.
**Verdict:** ✅ The core promise holds — **a firearm/bow can be a pure `DamagePacket` *source* handed to the existing resolver; no parallel damage model is needed.** But three spec premises are **stale/wrong**, and locked decision #1 (per-instance ammo state) is a **real retrofit** (equipment is by-id with no instance identity, and world drop/pickup does not exist). Details below. **No edits made — STOP for review at the end.**

---

## 0. Headline corrections (read first — the spec is wrong on these)

| Spec premise | Reality | Source |
|---|---|---|
| "Bows already family-listed: handle/limbs/string" | ❌ **No `bow` family exists.** The legacy `axe/spear/hammer/bow` families were **retired**. Only **vestigial** `bow`/`string`/`grip` plumbing survives in the shared layer (`WeaponBlueprint.CLASS_ORDER:54`, `WeaponAssembler.SHAFT_CLASSES:15`, `_build_grip_sleeve`) with **zero** components/families using it. The bow must be **built fresh** (the scaffolding is reusable). `FINDINGS_families.md` is stale on this point. | `blacksmith_database.gd:24-59` |
| "Rename the family from rifle to longarms" | ❌ **No `rifle` family exists** — nothing to rename. The only `rifle`/`pistol` code is the **separate Icon Arena shooter minigame** (`icon_arena/.../ia_weapon.gd`, unrelated `IAWeapon`). Just author `longarm` families directly. | `blacksmith_database.gd:24-59` |
| "Dropping a loaded weapon and picking it back up preserves ammo" | ⚠️ **World drop/pickup does not exist at all.** The only world-pickup is `NutPickup` (a hardcoded harvest grant). The drop/pickup mechanic must be **built from scratch** as part of this phase (it is acceptance criterion §8.2). | grep `drop_item/throw/world_item` → none; only `nut_pickup.gd` |

Two more pre-existing facts that shape the work:

- **Equipment is by-id; there is no per-instance weapon object.** `EquipmentMgr._equipped = {slot:int → item_id:String}` (`equipment_manager.gd:25`). Forged weapons are stored **per-blueprint** (a shared *type* id `bp_forged_N`): forging two identical weapons yields **one id, inventory count 2**, indistinguishable (`blacksmith_manager.gd:99,139`). So per-instance ammo state has **nowhere to live today** and needs an instance-identity seam (§2.1).
- **The weapon-registry export gap is STILL OPEN.** `WeaponComponentRegistry`/`WeaponBlueprintRegistry` are live `DirAccess` scans with **no manifest fallback** (`weapon_component_registry.gd:18-38`); in an exported `.pck` they return empty → no weapons load. Only `cards` + `assets` have manifests (`addons/`). New ranged `.tres` inherit this blocker; it must be fixed before any public build (flagged in `FINDINGS_weapon_components.md` Task 7, never resolved).

---

## 1. System-by-system map (the §0.1 required scope)

### 1.1 Equipped-weapon system — REUSE `WeaponComponent` + `WeaponBlueprint`
- A weapon = a `WeaponBlueprint` (`weapon_type` keying `BlacksmithDatabase.WEAPON_TEMPLATES`, a `components:{class→id}` dict, `slot`/`attach`/`model_height`). `get_stats()` (`weapon_blueprint.gd:84`) sums offense/defense/speed/reach/durability/crit/weight/balance across **all** components and blends the 4-wide profile (`slash/pierce/chop/blunt_pct`) across **any profile-bearing "head"** (offense-weighted, renormalised to 100). `chop_power`/`blunt_power` summed across heads.
- **Key reuse insight:** `get_stats()` already separates *stat sum* from *profile-from-heads*. So a **launcher** can carry power/range/reload with **no profile** (profile sum 0), and the **loaded ammo** supplies the profile — exactly the §1.4 "launcher × ammo" split, for free.
- `EquipmentData.entry_for/slot_for/is_equipment` (`equipment_database.gd:139-157`) already route any `WeaponBlueprintRegistry.is_blueprint()` id through the same GearFit/assemble path as a one-piece GLB. **Firearms/bows equip with zero new equip plumbing** (until instance-identity, §2.1).
- **Insertion:** new families in `WEAPON_TEMPLATES` + new component classes; no schema change to support them.

### 1.2 DamagePacket + Damageable resolver — THE reuse target (confirmed trivial)
- `DamagePacket` (`damage_packet.gd:14`) is **RefCounted, never serialized** → riders can be appended freely. Fields: `slash/pierce/chop/blunt/stagger_power/source/hit_dir`, `total()`.
- `TargetDummy.apply_damage_packet(packet, source)` (`target_dummy.gd:176`) runs the full §8 layered resolver `_resolve_matrix` (`:190`): shield → armor → flesh → bleed → stagger, all §11 constants present (`:24-57`). The bleed accumulator (`_bleed_per_tick/_bleed_ticks_left/_bleed_tick_accum`, `:85-88`, ticked in `_tick_matrix:326`) is the **exact template to mirror for a separate `burn` accumulator** (§4).
- Legacy int `apply_damage(amount, source)` (`:162`) stays for spell_projectile + flag-off (GDScript has no overloading — this constraint is documented in `FINDINGS_damageable_migration.md`).
- **Two gaps for riders:** (a) no `living_type` tag on the Damageable block → silver rider needs one (`LivingType {LIVING,UNDEAD,MECH}` exists at `core_enums.gd:10`); (b) `get_stats()` does **not** surface the existing `vs_undead_mult/vs_living_mult` (`weapon_component.gd:71`) — they're authored-but-dormant. The silver rider re-introduces "vs undead" via the **ammo**, not the component.
- **Insertion:** add `riders` to the packet; add a post-flesh rider step to `_resolve_matrix` (silver multiplier + burn-stack) gated by a flag; the **explode** rider is consumed at the projectile, not here (§4).

### 1.3 Harvest routing — int-sink; weapon owns power (do not disturb)
- `OverworldMelee._do_hit_scan` computes `chop_power`/`blunt_power` from the equipped blueprint and passes a **plain int** to `HarvestableStructure.apply_damage(int)` / `WorldHarvest.chop(int)` (`overworld_melee.gd:425-441,492,523`). Harvest scripts never read equipment.
- **Insertion:** ranged harvest (e.g. shooting a tree) is out of scope for the must-behaviors; if a projectile hits a harvestable it falls back to the int path (like `SpellProjectile` does today at `spell_projectile.gd:90`). Keep the rule: weapon/ammo computes power, target is a dumb sink.

### 1.4 Inventory / currency / crafting — ammo store is solved by reuse
- **Item store = `InventoryManager`** (`inventory_manager.gd:15`, `{id→count}`) backed by **`ItemDatabase`** definitions (`item_database.gd:79`; `Category` enum `:5` has WEAPON/MATERIAL/CONSUMABLE/… but **no AMMO**). Stack caps, signals, save/load for free. (`ResourceInventory` is too thin — no defs/caps/signals; `DatashardInventory` is an instance array.)
- **Currency = `CurrencyMgr`**: `spend_doubloons(copper)→bool` (can-afford folded in, `:66`), `spend_credits(amount)→bool` (`:101`). ⚠️ Spec says **doubloons**; CLAUDE.md says the FF27 overworld economy is **Credits** — see Open Decision #2.
- **Crafting = `CraftingManager.craft_recipe(recipe_id)`** (`crafting_manager.gd:54`) over `RecipeDatabase.CRAFTING_RECIPES` (`recipe_database.gd:16`, plain dicts `{inputs,output,output_qty}`). Adding craftable ammo (rusty balls from scrap) = one `ITEMS` row + one recipe; **no manager code change**.
- **Insertion:** ammo *counts* → `InventoryManager` + new `Category.AMMO`. Ammo *profile/riders/economy* → a new resource (§3.4).

### 1.5 Equipment slots — instance-identity seam needed
- `Slot` enum (`equipment_database.gd:24`): `WEAPON, OFFHAND, HELMET, ARMOR, AMULET, QUIVER, HANDS, LEGS, FEET, SUIT, TWO_HANDED, SPELL_RIGHT, SPELL_LEFT`. **A `QUIVER` slot already exists** (could later gate "active arrow type"; not required for the item store). `SLOT_CONFLICTS:43` already makes `TWO_HANDED` clear hands — longarms (2H) and pistols (1H, frees off-hand) map directly.
- **Insertion (the locked-decision-#1 retrofit):** mint a unique `instance_id` for ranged weapons in `BlacksmithManager.forge()/grant()` (`:45/:68`); make ranged weapons **non-stackable** (item id = `instance_id`, resolving back to a blueprint for name/model); add an instance→blueprint indirection to `EquipmentData.slot_for/entry_for/attach_for` and `EquipmentMgr.deserialize`'s validation (`equipment_manager.gd:169`). See §2.1.

### 1.6 Save system — one new key, loaded before equipment
- Overworld save is owned by **`FF27SaveManager`** (`ff27_save_manager.gd:78`), not the cross-layer `SaveManager`. It writes `inventory` (`{id:count}`), `equipment` (`{slot:item_id}`, `equipment_manager.gd:144`), `blacksmith` (forged blueprints, `:158`). **Load order matters:** blacksmith is deserialized **before** equipment (`:198-205`) so forged ids resolve.
- **Insertion:** add `save_data["ranged_state"] = RangedStateStore.serialize()` in `save_game`, deserialized **before** equipment in `load_game` (mirror the blacksmith ordering). Keyed by the stable `instance_id`, so save→load round-trips automatically.

### 1.7 Blacksmith editor — spyglass gating is FREE
- Family picker = **top tabs** auto-built from `BlacksmithDatabase.weapon_types()` (`blacksmith_editor.gd:162`); slot widgets from `classes_for(weapon_type)` (`:338`).
- Per-slot candidate filtering is **already family-aware**: `WeaponComponentRegistry.by_class(class_for_slot(cls), weapon_type)` filters by component_class **and** family via `WeaponComponent.fits_family()` (`:353`). → **To make the spyglass longarm-only and refused on pistols, just set the spyglass component's `weapon_families` to the longarm families (omit `pistol`). No editor code.** (Exactly how shared heads already list `[single_hafted, double_hafted]`.)
- Live preview = `WeaponAssembler.assemble(_working_blueprint())` in a SubViewport (`:839`). DEV mode "Save to Core" writes a blueprint `.tres`; FORGE mode consumes owned components. Nudge tool edits socket/scale.
- **Insertion:** add families to `WEAPON_TEMPLATES` + ship components with new class+families → tabs/filtering/preview/stats/nudge **auto-populate**. Add new classes to `CLASS_ORDER` (+ `SLOT_CLASS_ALIAS` if a class fills multiple positions, e.g. a double-barrel). Stats panel `match comp.component_class` has a default branch (`:632`) → new classes render generically; add cases for nicer labels.

### 1.8 Placeholder GLB generator + assembler — sights-atop-barrel is FREE
- `gen_placeholder_components.py` (433 lines): roster tables → builder dispatch → `_emit` → GLB export. Author in Blender **+Z up**; `export_yup=True` + `export_apply=True` (`:42-47`) bake placement → `.tres` carry **identity socket, fit_scale 1.0**. `HEADS`/`ENDS` use a **kind-dispatch** table `(id, kind, params)` (`:125,134`) — **the pattern to copy for the 6 gun silhouettes** (one `build_barrel(style,…)` branching pistol/musket/blunderbuss-flare/handcannon-stub/spy-long/flamespitter-nozzle+tank). Material name = dye key: metal→`"Steel"`, wood/grip→`"Material"`, string→`"White"`.
- `weapon_assembler.gd` (189 lines): the 1L slot-aware enhancement **has landed** (`_slot_station:91` — side2 = 180° about Y; end2 = 180° about X + drop to butt). Per-component `socket` + identity stations seat ordinary parts. **"Sights atop barrel" is a fixed static offset → bakes into geometry with identity socket; NO assembler change.** ⚠️ **One hard rule:** give barrels/sights/limbs/etc. their **own `component_class` (never `blade`)** to avoid the blade-only 180° flip (`:119-120`).
- Blender **5.1.2 present** (`/snap/bin/blender`); generator runs headless. P1/1L GLBs are committed; only the untracked `.glb.import` sidecars (in `git status`) are the normal "bake on next editor open" artifacts. `split_weapons.py` is **retired** — use `split_ships.py:43-46` export flags as the reference.
- **Insertion:** new builders + roster tables + `main()` loops, mirroring HEADS/ENDS. Vertical melee authoring convention (barrel = long member base Z=0→+Z; pistol grip top Z=0→−Z; sights baked +Z atop; arrow head at +Y tip, shaft −Z, fletching rear). The `.import` for new GLBs bake on the next editor open (no Godot here).

### 1.9 Firing controller — `OverworldMagic` is the template
- `player_controller.gd` creates `_melee = OverworldMelee.new()` and `_magic = OverworldMagic.new()` (`:296,303`), ticks both (`:800,802`), and **branches left-mouse**: `if _staff_equipped(): _magic.on_press/on_release else _melee.…` (`:465-480`). `_staff_equipped()` checks the equipped id == `OverworldMagic.STAFF_ITEM` (`:1151`).
- `OverworldMagic` is a near-perfect ranged template: `on_press` charges, `on_release` fires; spends a resource at fire and **fizzles** if it can't afford (`:93-104`); `_aim_direction` ray-casts from the camera crosshair (`:183`); `_cast_origin` finds the hand (`:206`); `_fire` spawns a `SpellProjectile` parented to the world (`:166`).
- `SpellProjectile` (Area3D, flies straight, `_on_body_entered:84` → `apply_damage`/`WorldHarvest.chop`, hit sparks, OmniLight, lifetime) is the projectile template — but it carries a **flat int** and calls the **legacy** `apply_damage`. A ranged projectile carries a **`DamagePacket` (+riders)** and calls **`apply_damage_packet`** (the seam `OverworldMelee._apply_hit_to:502` already uses), falling back to int for harvestables. `_on_body_entered` is the natural **splash** hook.
- Input actions are registered by **`KeybindManager`** (autoload; `add_action:74`); only 8 base actions in `project.godot`. **A new `reload` action** is added there (firing reuses left-mouse via the new branch).
- **Insertion:** a new `OverworldRanged` controller (mirror `OverworldMagic`), created/ticked in `player_controller`, selected by a new `_ranged_equipped()` branch (checks the equipped blueprint's `weapon_type` against the ranged family set). Empty-gun melee fallback routes to `_melee` (the firearm assembly's stock/barrel are the striker geometry — the existing geometry-hitbox path handles it).

---

## 2. The four locked decisions — repo reality + chosen approach

### 2.1 Decision #1 — Ammo lives on the weapon instance (the real retrofit)
There is **no per-instance weapon identity** today. Chosen seam (Agent-1 recommended, matches §4):

- **Instance id:** mint `instance_id: StringName` (≠ blueprint id) for each ranged weapon at `BlacksmithManager.forge()/grant()` and any loot grant. `bp.id` stays the *type* (model/name/stats); `instance_id` is the *identity*.
- **Non-stackable ranged items:** ranged weapons are `max_stack=1` items whose inventory id **is** the `instance_id`, resolving back to a blueprint via a new indirection in `EquipmentData`.
- **Side table = single source of truth:** a new autoload **`RangedStateStore`** holds `instance_id → RangedState`. `RangedState = { loaded: Array of {ammo_id, count}, reload_state, reload_remaining: float }`. `accepted_ammo` is **derived from the family** (static), not stored. (The `loaded` *list* — not a single type+count — is required by the blunderbuss's heterogeneous 10-item load and the double-barrel's 2.)
- **Equip/inventory carry only the id** (they round-trip arbitrary strings already). Save adds `ranged_state` before equipment (§1.6) → round-trip (b) save→load works immediately.
- **Drop→pickup (round-trip a):** the new world-item node is **stamped with the `instance_id`** (not the type id); the `RangedStateStore` entry is **left untouched**. Pickup re-adds the id. Because the mutable state lives in the side table keyed by the stable id, both round-trips fall out of one mechanism. (Drop/pickup must be built — §1.0 / Open Decision #5.)

### 2.2 Decision #2 — The matrix carries over (confirmed, trivial)
Ranged is a **packet source**. `OverworldRanged`/the projectile build a `DamagePacket` exactly as `OverworldMelee._build_combat_packet` does (`:621`) — but read the profile % from the **loaded ammo**, not a blade. The existing `_resolve_matrix` resolves it unchanged. Cannonball is mostly blunt + splash; ball mostly pierce; blunderbuss scatter mixed — all just packet portions. **No parallel damage model.**

### 2.3 Decision #3 — One rider system (build once)
Riders are declared by **ammo and/or launcher** and attached to the packet. Two consumption sites, one rider list (§4):
- **Resolver-side** (per-target, in `_resolve_matrix` post-flesh): **silver** (× `vs_undead`/`vs_living` by the target's new `living_type` tag) and **fire/burn** (push a stack onto the **separate burn accumulator** mirroring bleed).
- **Projectile-side** (area, in `_on_body_entered`): **explode/splash** — re-resolve the scaled packet against every target in radius. Shared by exploding arrows + cannonball.
- Open-ended: poison/cryo slot in as new rider entries with no new plumbing.

### 2.4 Decision #4 — Launcher fires the special ammo (decoupling)
`shot_damage = ammo.base_magnitude × launcher.power_mult`, split by `ammo.profile%` into the packet; riders = ammo.riders ∪ launcher.riders. `power_mult`/`reload`/`accuracy`/`range` are per-family baselines (constants file, §9 seeds) modified by the launcher's components (handle/barrel/sights). The ammo supplies magnitude + profile + riders. Launcher and ammo are independently authored items.

---

## 3. Schema & registration deltas (what to add, where)

| Delta | File | Note |
|---|---|---|
| `riders: Array` on the packet | `shared/types/damage_packet.gd` | RefCounted → free; default empty |
| Ranged stat group (range/reload_mod/accuracy/spread) → **schema v5** | `shared/types/weapon_component.gd` | Decision #1 below; `migrate()` defaults 0. Alt: overload existing reach/speed/weight (no schema bump) |
| New families: `pistol`, `longarm_musket`/`longarm_blunderbuss`/`longarm_handcannon`/`longarm_spy`/`flamespitter`, `bow` | `ff27/scripts/blacksmith_database.gd:24` | `WEAPON_TEMPLATES` + `SLOT_CLASS_ALIAS` for double-barrel |
| New classes: `barrel, sights, limbs, string, shaft, fletching` | `shared/types/weapon_blueprint.gd:54` | add to `CLASS_ORDER` (deterministic order) |
| `AmmoDefinition` resource + `AmmoRegistry` (static class, like `WeaponComponentRegistry`) | new `shared/types/ammo_definition.gd` + registry | profile (slash/pierce/chop/blunt_pct) + riders + economy (base_magnitude, doubloon/credit cost, recovery_fraction, ammo_family) — §3.4 |
| `Category.AMMO` | `ff27/scripts/item_database.gd:5` | + `ITEMS` rows per ammo id |
| `living_type` tag + `burn` accumulator on the Damageable block | `ff27/scripts/target_dummy.gd:69` | default LIVING; burn mirrors bleed `:85-88,336-348` |
| `RangedStateStore` autoload + `instance_id` indirection | new autoload + `equipment_database.gd`, `blacksmith_manager.gd`, `inventory_manager.gd` | §2.1; register near `EquipmentMgr`/`BlacksmithManager`, **before** `FF27SaveManager` |
| `ranged_state` save key | `ff27/scripts/ff27_save_manager.gd:78,198` | loaded before equipment |
| `reload` input action | `autoloads/keybind_manager.gd` | + firing reuses left-mouse |
| Constants file (§9 seeds) — **one home** | new `ff27/scripts/ranged_constants.gd` (or a block in the controller) | all tunables named |
| **Weapon export manifest** (pre-existing gap) | `addons/weapon_manifest/…` + read path in both registries | mirror `addons/card_manifest`; required before public build |

### 3.4 `AmmoDefinition` vs folding into `ItemDatabase` (the two agents diverged)
Recommended: a **new `AmmoDefinition` Resource + `AmmoRegistry`** (mirrors the `WeaponComponent`/`OutfitItem` `.tres`+registry pattern: `class_name`, `SCHEMA_VERSION`, `migrate()`, `data/weapons/ammo/*.tres`). It is modding-friendly and keeps riders structured. **Borrow the exact `slash/pierce/chop/blunt_pct` field names** so the packet-build code is shared with melee. The item *count* still lives in `InventoryManager` under `Category.AMMO`. (Lighter alternative: a `HERB_EFFECTS`-style dict in `ItemDatabase`, per Agent 2 — simpler but unstructured; not recommended.)

**Arrows = hybrid.** Their physical build (head/shaft/fletching) fits the multi-part Blacksmith model (a `weapon_type:"arrow"` blueprint, craftable, visual). Their consumable aspect does not. Recommended: author arrows as a `WeaponBlueprint` (Blacksmith) that **produces an `AmmoDefinition`**; the runtime consumable is the AmmoDefinition. For a first cut, ship arrows as plain AmmoDefinitions and defer the head/shaft/fletching authoring UI (Open Decision #4).

---

## 4. Rider system design (one mechanism)

```
Rider := { kind: StringName, ...params }   # attached to DamagePacket.riders
```
- **silver** `{kind:"silver", vs_undead, vs_living}` → resolver multiplies flesh by the factor selected by `target.living_type` (UNDEAD→vs_undead, else vs_living). Reduced vs normal flesh (§9: ×1.6 undead / ×0.7 living).
- **burn** `{kind:"burn", per_tick, ...}` → resolver pushes onto a **separate** accumulator cloned from the bleed block (interval 1.0s, duration 4, cap 6, refresh on reapply, §9). Coexists with bleed.
- **explode** `{kind:"explode", radius, edge_falloff}` → consumed by the **projectile** `_on_body_entered`: query a sphere, re-resolve the packet (scaled by distance falloff to 0.3× at the edge, §9) against each target. Cannonball radius ≈3 m; exploding arrow smaller.
- Riders **compose** (a silvered exploding arrow carries both). The resolver's output dict gains rider fields (`burn_applied`, `silver_mult`).

---

## 5. Weapon roster (§6) → families, ammo, must-behavior insertion

| Weapon (theme) | Family / slot | Loaded cap | Must-behavior → where |
|---|---|---|---|
| Bow | `bow` / WEAPON or TWO_HANDED | arrows (full zoo) | **No misfire; recover arrows** → projectile `_on_body_entered` rolls recovery → `InventoryManager.add_item`. Full rider zoo. |
| Flintlock Pistol "Corsair's Bark" | `pistol` / WEAPON (frees off-hand) | 1 | baseline 1-shot |
| Double-Barrel "Twin Fangs" | `pistol` (double-barrel variant) / WEAPON | 2 | **2 shots quick, then +80% reload, −accuracy** → RangedState.loaded holds 2; reload constant ×1.8 |
| Musket "Deadeye's Word" | `longarm_musket` / TWO_HANDED | 1 | baseline longarm, balls |
| Blunderbuss "Scattergut" | `longarm_blunderbuss` / TWO_HANDED | 10 | **partial-fire (loaded/max dmg), chamber-anything + junk, 10→scatter, wide cone/short range** → RangedState.loaded = heterogeneous list; fire splits across pellets |
| Hand Cannon "Widowmaker" | `longarm_handcannon` / TWO_HANDED | 1 | **highest single-shot, splash, cannonball-only** → `accepted_ammo={cannonball}`; explode rider |
| Spy Musket "The Long Eye" | `longarm_spy` / TWO_HANDED | 1 | **extreme range, spyglass precision, steel/silver only (no rusty)** → `accepted_ammo` excludes rusty; range constant high; spyglass = longarm-only sights component (§1.7) |
| Flamespitter "Davy's Breath" | `flamespitter` / TWO_HANDED | rum bottles | **rum-fueled short-range sustained burn cone, NO projectile** → its own controller path: per-tick cone area-query applying the burn rider, skips the ball/projectile spine entirely |

Ball types (`AmmoDefinition`): rusty (14, cheap/craftable, **rifling-foul → no spy musket**), steel (24), silver (20, +undead −living rider), cannonball (40, hand-cannon, +splash), rum bottle (flamespitter fuel). Profiles per §9.

**Misfire** (firearms only, 0.08): per-shot roll; on fail no shot fires and the chambered round is consumed (powder flashed) → must reload. Bows exempt. (Tunable; least-frustrating variant is Open Decision #6.)

---

## 6. Object generation (§7) → generator extension

Mirror the `HEADS`/`ENDS` kind-dispatch (`gen_placeholder_components.py:125,134`):
- `BARRELS` `(id, style, params)` + `build_barrel(style,…)` for all 6 silhouettes (flare = `cyl` r1>r0; stub = short-fat; tank = nozzle + reservoir `cyl`/`uv_sphere`). Material `"Steel"`.
- `SIGHTS` + `build_sights(kind)` (ironsight box; spyglass `cyl` tube **baked atop** = Blender +Y → Godot +Z). Own `component_class` (not blade).
- `LIMBS`/`STRING` for bows (reuse `build_handle` for the riser; string material `"White"`).
- `arrow_head`/`arrow_shaft`/`arrow_fletching` builders (head +Y tip, shaft −Z, fletching rear vanes).
- Keep `export_apply=True` + the `split_ships.py` flags. **No assembler change** for the core permutation (§1.8). New `.glb.import` bake on next editor open.

---

## 7. Proposed flag-gated sub-phase plan (my cut — plumbing → behavior → content)

Each ends behaviorally safe (flag off ⇒ pre-phase behavior); each STOP-gated by `git diff`. You choose the final cut.

- **P2-A — Rider plumbing (behaviorally null).** `riders` on `DamagePacket`; `living_type` tag + `burn` accumulator on the Damageable block (dormant); post-flesh rider step in `_resolve_matrix` behind `RIDERS_ENABLED`. *No source emits riders yet* → combat byte-identical. **Gate:** diff is additive + one gated branch.
- **P2-B — Launcher×ammo schema + content scaffolding (behaviorally null).** New families in `WEAPON_TEMPLATES`; new classes in `CLASS_ORDER`; `AmmoDefinition`+`AmmoRegistry`; `Category.AMMO`; constants file; (optionally) the export-manifest fix. *A forged "pistol" is still just a melee club.* **Gate:** existing weapons unaffected; new families appear as blacksmith tabs.
- **P2-C — Instance identity + `RangedStateStore` + save (plumbing).** Instance-id mint; non-stackable ranged items; `EquipmentData` indirection; `RangedStateStore` autoload; `ranged_state` save key loaded before equipment. Behind `RANGED_INSTANCE_STATE`. *No firing yet; ranged weapons just carry (empty) state through save.* **Gate:** save→load round-trips an (empty) RangedState.
- **P2-D — Fire + reload + ranged projectile (the behavior).** `OverworldRanged` controller (mirror `OverworldMagic`); `player_controller` branch + `reload` action; `RangedProjectile` (packet + `apply_damage_packet` + arrow recovery); ammo consume + doubloon/credit sink + misfire. Behind `RANGED_ENABLED`. *Flag off ⇒ firearm = melee club, world unchanged.* **Gate:** a loaded gun fires a packet through the existing resolver; flag-off byte-identical.
- **P2-E — Special-weapon behaviors.** Double-barrel volley+reload; blunderbuss partial/overload/junk/scatter; hand-cannon splash (explode rider); spy-musket rifling restriction + extreme range; flamespitter rum cone (separate no-projectile path). Each demonstrable (§8.4).
- **P2-F — Drop/pickup mechanic.** World-item node (à la `NutPickup`) stamped with `instance_id`; drop input + pickup; leaves the side-table entry untouched → loaded ammo survives the round-trip (§8.2).
- **P2-G — Object generation + roster/ammo/recipe content.** Run the extended generator; author the firearm/bow/arrow components + default blueprints (`register_weapon_components.py`), ammo `.tres`, crafting recipes; wire blacksmith families. Measure-Scene-Costs note per CLAUDE.md if scene content lands.

(P2-A/B/C are independent and can land in any order; D depends on A+B+C; E on D; F on C; G threads throughout.)

---

## 8. Acceptance criteria (§8) → satisfaction map

| # | Criterion | Satisfied by |
|---|---|---|
| 1 | Packet through existing resolver | §2.2 (P2-D) — no parallel model |
| 2 | Loaded weapon round-trips drop/pickup + save | §2.1 (P2-C save; P2-F drop/pickup) |
| 3 | 1/2/10/cannonball loads + partial-fire | RangedState.loaded list (P2-C/E) |
| 4 | Each must-behavior demonstrable | §5 (P2-E) |
| 5 | One rider system, composable | §4 (P2-A) |
| 6 | Misfire firearms-only; bows recover | §5 (P2-D) |
| 7 | Components author + assemble; spyglass longarm-only | §1.7/§1.8 (P2-B/G) — free via `weapon_families` |
| 8 | All flag-gated; off ⇒ inert clubs | §7 flags |
| 9 | Nautical/vampirate naming | §5 (P2-G) |
| 10 | Tunables in one place | §9 constants file (P2-B) |

---

## 9. Open decisions for review (your call before edits)

1. **Ranged stats on `WeaponComponent`:** add a v5 ranged group (range/reload_mod/accuracy/spread) — *recommended, clean* — vs. overloading existing reach/speed/weight (no schema bump, but confusing semantics)?
2. **Currency for the firearm sink: doubloons (spec) vs credits (CLAUDE.md overworld economy).** Both APIs identical in shape. Which is canonical for ammo/powder?
3. **`AmmoDefinition` resource+registry (recommended)** vs a `HERB_EFFECTS`-style dict in `ItemDatabase`?
4. **Arrows:** ship as plain `AmmoDefinition` first and defer head/shaft/fletching Blacksmith authoring, or build the hybrid (blueprint→ammo) now?
5. **Drop/pickup scope:** confirm building the world-item drop/pickup mechanic from scratch (it doesn't exist) is in P2 — it's acceptance criterion §8.2.
6. **Misfire feel:** consume the round (flash-in-the-pan, must reload — recommended) vs waste only the action (re-pull, round retained)?
7. **Export-manifest fix:** fold the (pre-existing) weapon-manifest fix into P2-B, or track separately? New ranged `.tres` won't load in exported builds until it's done.
8. **Crossbow (§10):** stub as a `bow`-family variant (trivial) or defer entirely?

---

## STOP — no edits made beyond writing this findings file. Awaiting your review before implementation (same discovery-before-edits discipline as every prior phase).
