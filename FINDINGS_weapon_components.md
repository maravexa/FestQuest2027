# FINDINGS_weapon_components.md
## Phase 0 Discovery — Pirate Sword Blade/Guard/Handle Extension

**Date:** 2026-06-28
**Branch:** island-infinite-ocean
**Scope:** Read-only audit of the weapon builder for extending to full Vampirates pirate-sword component set.

---

## Task 1 — Weapon Builder File Map

All files that define, assemble, or render one-handed swords. All reside in the **FF27 overworld** layer except `shared/` files (also used by shared tooling).

| File | Purpose |
|------|---------|
| `shared/types/weapon_component.gd` | **WeaponComponent** Resource schema — geometry + dye + placement per part slot |
| `shared/types/weapon_blueprint.gd` | **WeaponBlueprint** Resource schema — assembled weapon = family + per-class component ids + stub stats |
| `shared/types/weapon_component_registry.gd` | Lazy directory-scan registry: `res://shared/data/weapons/components/*.tres` → id lookup |
| `shared/types/weapon_blueprint_registry.gd` | Lazy directory-scan registry: `res://shared/data/weapons/blueprints/*.tres` + runtime (forged) + mod layers |
| `shared/3d/weapon_assembler.gd` | **WeaponAssembler** — pure-static builder: resolves component ids → GLB or procedural mesh nodes, applies socket/fit_scale/dye |
| `ff27/scripts/blacksmith_database.gd` | **BlacksmithDatabase** — static config: WEAPON_TEMPLATES (slot definitions) + DISASSEMBLY map |
| `ff27/scripts/blacksmith_manager.gd` | **BlacksmithManager** autoload — forge (consume components → grant weapon) / disassemble / persist player-forged blueprints |
| `ff27/scripts/blacksmith_editor.gd` | **BlacksmithEditor** UI — dev "Save to Core" + player "Forge" modes; live SubViewport preview via WeaponAssembler |
| `ff27/scripts/blacksmith_station.gd` | Overworld station that opens BlacksmithEditor in FORGE mode |
| `ff27/scripts/weapon_shop_generator.gd` | **WeaponShopGenerator** — rolls deterministic `single_blade` permutations for the dockside vendor |
| `ff27/scripts/weapons_vendor_station.gd` | Overworld vendor terminal; emits `SignalBus.open_weapons_vendor_requested` |
| `ff27/scripts/weapons_vendor_panel.gd` | **WeaponsVendorPanel** UI — shows generated offers, previews via WeaponAssembler, sells via BlacksmithManager.grant() |
| `ff27/scripts/overworld_melee.gd` | Applies melee damage to targets; the only place where a weapon's damage is expressed (currently flat constants) |
| `ff27/scripts/harvesting/world_harvest.gd` | **WorldHarvest** — attack-driven chop/harvest path for scattered nodes (no scripted HarvestableStructure seam) |
| `ff27/scripts/harvesting/harvestable_structure.gd` | **HarvestableStructure** — `apply_damage()` seam for scripted nodes (bushes, rocks, trees as scenes) |
| `ff27/scripts/harvesting/tree_harvestable.gd` | TreeHarvestable — two-phase fell+log, `_combat_base_hp()` for HP scaling |
| `tools/blender/register_weapon_components.py` | Python tool — generates all `WeaponComponent` and `WeaponBlueprint` `.tres` files from COMPONENTS/BLUEPRINTS tables |
| `tools/blender/split_weapons.py` | Python/Blender tool — splits multi-object weapon GLBs into per-component GLBs |
| `shared/data/weapons/components/*.tres` | 57 hand-authored (script-generated) WeaponComponent instances |
| `shared/data/weapons/blueprints/*.tres` | 6 default WeaponBlueprint instances (one per weapon type) |
| `autoloads/equipment_manager.gd` | **EquipmentMgr** autoload — tracks which item_id is equipped per slot; `equipped_in_slot(slot)` called by overworld melee |

---

## Task 2 — Current Component Schema (verbatim)

**File:** `shared/types/weapon_component.gd` (entire file, lines 1–57)

```gdscript
## WeaponComponent — one interchangeable piece of a weapon (handle / guard / blade / head / grip /
## bow / string), the Blacksmith's permutation unit. A weapon is assembled from one component per
## class by WeaponAssembler.
##
## A component is GEOMETRY + a DYE preset: `mesh_path` points at a split component GLB (produced by
## tools/blender/split_weapons.py, which keeps the source weapon's local coords so the parts
## reassemble in place), and `material_maps` recolours that mesh by material name via ClothingDyer —
## so ONE handle mesh ships a `wood` and an `iron` variety, ONE blade mesh an `iron` and a `gold`
## variety, etc., with no extra geometry. A `procedural` component (the grip) has no mesh and is built
## in code by the assembler instead. Varieties of the same geometry are separate WeaponComponents that
## share `mesh_path` but differ in `material_maps` / `fit_scale`.
##
## Authored as .tres under res://shared/data/weapons/components/ and served by WeaponComponentRegistry
## (mirrors the OutfitItem / OutfitItemRegistry pattern). Versioned like the other data resources.
class_name WeaponComponent
extends Resource

const SCHEMA_VERSION: int = 1

@export var schema_version: int = SCHEMA_VERSION

@export_group("Identity")
@export var id: StringName = &""
@export var display_name: String = ""
## The slot this fills in a weapon: handle / guard / blade / head / grip / bow / string.
@export var component_class: StringName = &""
## Which weapon families this part fits (sword / axe / spear / hammer / bow). Empty = any.
@export var weapon_families: Array[StringName] = []

@export_group("Assets")
## res:// path to the split component GLB. Empty when `procedural` is set (the grip sleeve).
@export var mesh_path: String = ""
## Non-empty selects a code-built mesh instead of a GLB. Currently only &"grip_sleeve".
@export var procedural: StringName = &""
## Per-surface dye / finish (ClothingDyer material_maps), keyed by imported material name. Empty =
## render the component's authored materials untouched (the natural wood / steel look).
@export var material_maps: Dictionary = {}

@export_group("Placement")
## Local offset of this component within the assembled weapon root. IDENTITY = "reassembles in place"
## (the split kept source coords); future cross-family mixing overrides this to seat a foreign part.
@export var socket: Transform3D = Transform3D.IDENTITY
## Uniform scale nudge applied to this component only (e.g. short vs hunting bow). 1.0 = as authored.
@export var fit_scale: float = 1.0


## True when this component can be used on `family` (empty `weapon_families` = universal, e.g. grips).
func fits_family(family: StringName) -> bool:
	return weapon_families.is_empty() or weapon_families.has(family)


## Migration stub (mirrors the other data resources). No shape changes yet; every field defaults safely.
static func migrate(data: Dictionary, _from_version: int) -> Dictionary:
	var out: Dictionary = data.duplicate(true)
	out["schema_version"] = SCHEMA_VERSION
	return out
```

**Current WeaponComponent fields (complete list):**

| Field | Type | Default | Notes |
|-------|------|---------|-------|
| `schema_version` | `int` | `1` | Migration guard |
| `id` | `StringName` | `&""` | Registry key |
| `display_name` | `String` | `""` | UI label |
| `component_class` | `StringName` | `&""` | handle / guard / blade / head / grip / bow / string |
| `weapon_families` | `Array[StringName]` | `[]` | sword / axe / spear / hammer / bow / single_blade |
| `mesh_path` | `String` | `""` | res:// path to split component GLB |
| `procedural` | `StringName` | `&""` | `&"grip_sleeve"` for the procedural grip |
| `material_maps` | `Dictionary` | `{}` | ClothingDyer surface-dye presets |
| `socket` | `Transform3D` | `IDENTITY` | Local placement offset |
| `fit_scale` | `float` | `1.0` | Uniform scale for cross-family fit |

**WeaponBlueprint stub stats** (`shared/types/weapon_blueprint.gd`, lines 47-49):

```gdscript
@export_group("Stats (stub)")
@export var attack_bonus: int = 0
@export var defense_bonus: int = 0
```

The blueprint header (line 9) explicitly acknowledges: "Stats are stubbed this round (the aggregation hook for a later pass)."

---

## Task 3 — Stat Axes Currently Exposed

The current system exposes **two** stat fields, both on `WeaponBlueprint` (the assembled weapon, not individual components):

- `attack_bonus: int = 0` — always 0; never set by any code path
- `defense_bonus: int = 0` — always 0; never set by any code path

**Damage in combat:** `OverworldMelee` uses hardcoded flat constants entirely (lines 22-28):

```gdscript
# Weapons have no damage data yet, so every weapon deals a flat base.
const FIST_BASE_DAMAGE: int = 3
const WEAPON_BASE_DAMAGE: int = 5
const CHARGED_MULT: float = 2.0
const SWORD_FINISHER_DMG_MULT: float = 1.6
```

**Slash / pierce / chop:** None of these exist anywhere in the codebase. No `slash_pct`, `pierce_pct`, `chop_pct`, no damage-type enum, no armor multiplier system. The `gear_definition.gd` type (`ff27/types/gear_definition.gd`) also has only `attack_bonus: int` and `defense_bonus: int`.

---

## Task 4 — Component Assembly and Stat Summation

**Assembly:** `WeaponAssembler.assemble()` in `shared/3d/weapon_assembler.gd` (lines 20–46):

```gdscript
static func assemble(bp: WeaponBlueprint) -> Node3D:
	if bp == null:
		return null
	var root := Node3D.new()
	root.name = "WeaponAssembly"
	var shaft: Node3D = null
	var grip_comp: WeaponComponent = null
	for cid: String in bp.ordered_component_ids():
		var comp: WeaponComponent = WeaponComponentRegistry.get_component(StringName(cid))
		if comp == null:
			push_warning("WeaponAssembler: unknown component '%s'." % cid)
			continue
		if comp.procedural == &"grip_sleeve":
			grip_comp = comp  # built last, once the shaft is known.
			continue
		var part: Node3D = _build_mesh_part(comp)
		if part == null:
			continue
		root.add_child(part)
		if SHAFT_CLASSES.has(comp.component_class):
			shaft = part
	if grip_comp != null:
		var grip: Node3D = _build_grip_sleeve(grip_comp, shaft)
		if grip != null:
			root.add_child(grip)
	return root
```

**Stat summation: DOES NOT EXIST.** There is no function that sums stats across components. `BlacksmithManager._make_blueprint()` (lines 99–110) constructs a WeaponBlueprint but sets `attack_bonus = 0` and `defense_bonus = 0` via constructor defaults. No aggregation loop exists anywhere.

**Natural insertion point for summation:** `BlacksmithManager._make_blueprint()` (after `bp.components` is assigned), or better as a lazy computed method `WeaponBlueprint.get_stats() -> Dictionary` that resolves each component via `WeaponComponentRegistry.get_component()` and returns per-axis sums — avoiding stale data after component edits.

---

## Task 5 — Combat Damage Path

**File:** `ff27/scripts/overworld_melee.gd`, function `_do_hit_scan()` (lines 272–303):

```gdscript
func _do_hit_scan() -> void:
	if _body == null or _model == null:
		return
	var space: PhysicsDirectSpaceState3D = _body.get_world_3d().direct_space_state
	if space == null:
		return
	var fwd: Vector3 = Vector3(sin(_model.rotation.y), 0.0, cos(_model.rotation.y))
	var center: Vector3 = _body.global_position + fwd * float(_move["reach"]) + Vector3(0.0, HIT_HEIGHT, 0.0)
	_sphere.radius = _move["radius"]
	var params: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	params.shape = _sphere
	params.transform = Transform3D(Basis(), center)
	params.collision_mask = DAMAGEABLE_MASK
	params.collide_with_bodies = true
	params.collide_with_areas = false
	for hit: Dictionary in space.intersect_shape(params, 8):
		var col: Object = hit.get("collider")
		if col == null or not is_instance_valid(col):
			continue
		var id: int = col.get_instance_id()
		if _hit_this_swing.has(id):
			continue
		if col.has_method("apply_damage"):
			_hit_this_swing[id] = true
			col.apply_damage(_damage, _body)
		elif WorldHarvest.is_harvestable(col):
			_hit_this_swing[id] = true
			WorldHarvest.chop(col as Node3D, _damage, _body)
```

`_damage` is set in `_start_swing()` (lines 182–214) and `_next_sword_combo()` (lines 219–245) using flat constants.

**Slash/pierce/chop armor multiplier insertion point:** Inside `_do_hit_scan()`, replace the flat `_damage` with a stat-derived value from the equipped weapon. The player's equipped weapon is already accessible via `EquipmentMgr.equipped_in_slot(EquipmentData.Slot.WEAPON)` (called by `_is_weapon_equipped()` at line 308) → `WeaponBlueprintRegistry.get_blueprint(id)` → read stat fields. No enemy armor system exists yet (see Task 8 risk #3).

---

## Task 6 — Harvest/Chop Hook

Two separate harvest paths exist:

### Path A — Scattered nodes (WorldHarvest)

**File:** `ff27/scripts/harvesting/world_harvest.gd`, function `chop()` (lines 71–87):

```gdscript
static func chop(node: Node3D, amount: int, _source: Node = null) -> void:
	if amount <= 0 or not is_harvestable(node):
		return
	var max_hp: int = int(node.get_meta(_MAXHP_META, 0))
	if max_hp <= 0:
		max_hp = _phase_max_hp(node)
		node.set_meta(_MAXHP_META, max_hp)
		node.set_meta(_HP_META, max_hp)
	var hp: int = int(node.get_meta(_HP_META, max_hp)) - amount
	node.set_meta(_HP_META, hp)
	_show_bar(node, clampf(float(hp) / float(max_hp), 0.0, 1.0))
	if hp <= 0:
		if _should_topple(node):
			_topple(node)
		else:
			_harvest(node)
```

HP pool uses `_BASE_HP = {&"wood": 8, &"stone": 12}` per growth-unit — a fixed constant, not influenced by the weapon. Yield (`_harvest()`, line 168) uses `SceneAssetRegistry.growth_units_for(_growth_mult(node))` with no weapon factor.

### Path B — Scripted HarvestableStructure nodes

**File:** `ff27/scripts/harvesting/harvestable_structure.gd`, `apply_damage()` (lines 378–389):

```gdscript
func apply_damage(amount: int, _source: Node = null) -> void:
	if _combat_dead or amount <= 0 or is_depleted():
		return
	_combat_hp = maxi(_combat_hp - amount, 0)
	_show_combat_bar()
	if _combat_hp <= 0:
		_combat_dead = true
		...
		_combat_destroy()
```

Again `amount` is the flat `_damage` integer. Yield is always the full piece-based harvest.

**Equipped weapon reachability from the harvest layer: NO.**

The harvest code (`WorldHarvest`, `HarvestableStructure`) receives only `amount: int` and `_source: Node` (the player's `CharacterBody3D`). No call to `EquipmentMgr` exists inside any harvest script. To read `chop_power`, the caller (`OverworldMelee._do_hit_scan()`) must resolve and pass it — either pre-multiplied into `_damage` for wood targets, or as an additional parameter. The harvest scripts must not reach into equipment internals (serialization-ownership rule).

**`chop_power` insertion point:** In `OverworldMelee._do_hit_scan()`, before calling `WorldHarvest.chop(col, _damage, _body)`, compute `chop_power = blade.offense * blade.chop_pct / 100` from the equipped blueprint's blade component and substitute it for `_damage` on wood targets.

---

## Task 7 — .tres Loading and Export Safety

**Component loading mechanism:** `WeaponComponentRegistry._ensure_scanned()` (lines 18–38) uses a live `DirAccess.open()` + `dir.get_next()` directory scan, checking `file_name.ends_with(".tres")`. Same for `WeaponBlueprintRegistry`.

**CardDatabase precedent (authoritative):** `autoloads/02_card_database.gd` documents this exact problem:

```
# Editor: live directory scan (no .tres.remap on disk → instant auto-discovery
# of new cards). Export: the directory scan returns *.tres.remap entries and
# matches nothing, so load from the injected path manifest instead.
```

CardDatabase solves this with a `card_manifest.json` injected by an export plugin (`addons/card_manifest/manifest_export_plugin.gd`). WeaponComponentRegistry and WeaponBlueprintRegistry have **no equivalent manifest and no export plugin.**

**Export preset:** All presets use `export_filter="all_resources"` — `.tres` files are included in the `.pck`. However, `DirAccess.open()` on a packed directory returns `.tres.remap` stubs, not `.tres` files. The `ends_with(".tres")` check misses them all.

**Verdict: NEEDS MANIFEST.** Both registries will fail to discover any components in an exported build. New pirate-sword `.tres` files share this pre-existing risk. Resolution: add a `weapon_manifest.json` + export plugin mirroring the card manifest pattern, or add the weapon component dir to the same manifest mechanism.

---

## Task 8 — Risks and Unknowns

1. **No stat system on WeaponComponent.** All 11 proposed stat fields (`offense`, `defense`, `speed`, `reach`, `durability`, `crit`, `weight`, `balance`, `slash_pct`, `pierce_pct`, `chop_pct`) must be added. The `migrate()` stub is already in place; bump `SCHEMA_VERSION` to 2 and default all new int fields to 0.

2. **No stat summation.** `WeaponBlueprint.attack_bonus` and `defense_bonus` are always 0. A summation step must be added. Prefer a lazy computed method on `WeaponBlueprint` over eager summation at forge time, to avoid stale data.

3. **No enemy armor model.** Slash/pierce/chop multipliers require a target-side armor-type concept. The `apply_damage(amount, source)` interface takes a flat int. Typed damage would require updating `HarvestableStructure.apply_damage()` and any other damageable targets.

4. **Speed penalty (cross-stat contribution).** Heavy blades/guards applying a Speed penalty breaks the clean per-slot stat ownership. The summation loop would need to treat `weight` as a cross-slot modifier on handle's speed output.

5. **`chop_power` not reachable from harvest layer.** `WorldHarvest.chop()` receives only `int`. The caller (`OverworldMelee`) must pre-compute `chop_power` for wood targets. Harvest scripts stay clean.

6. **`register_weapon_components.py` is the canonical `.tres` source.** New pirate-sword components must be added to its `COMPONENTS` table. Re-running the tool overwrites existing files — any nudge-tool socket adjustments on existing components must be committed first.

7. **Export safety (pre-existing).** See Task 7. This affects all current weapon components too. Must be resolved before public build.

8. **`WeaponBlueprint` stat serialization gap.** `BlacksmithManager._bp_to_dict()` / `_bp_from_dict()` do not serialize `attack_bonus` / `defense_bonus`. Once populated from real data, either extend serialization or use the lazy-computed-property approach (which needs no serialization).

9. **`single_blade` vs `sword` family.** Two one-handed sword types exist. Pirate swords should target the `single_blade` family (the dockside vendor already uses it). All new component `weapon_families` must include `&"single_blade"`, not `&"sword"`.

---

## Reconciliation

Proposed schema field vs. current `WeaponComponent` reality:

- **`id: StringName`** — EXISTS, same name and type. No change needed.
- **`display_name: String`** — EXISTS, same name and type. No change needed.
- **`slot: Slot` (enum in proposal)** — DIFFERS. Actual field is `component_class: StringName`. The enum is redundant — `component_class` already encodes BLADE/GUARD/HANDLE as StringNames. **Recommended: keep `component_class: StringName`; do not add a Slot enum to WeaponComponent.**
- **`art_glb: String` (proposal)** — DIFFERS in name. Actual field is `mesh_path: String`. Identical semantic. **Recommended: keep `mesh_path`.**
- **`offense: int`** — MISSING from WeaponComponent. Add.
- **`defense: int`** — MISSING from WeaponComponent. Add.
- **`speed: int`** — MISSING from WeaponComponent. Add.
- **`reach: int`** — MISSING from WeaponComponent. Add.
- **`durability: int`** — MISSING from WeaponComponent. Add.
- **`crit: int`** — MISSING from WeaponComponent. Add.
- **`weight: int`** — MISSING from WeaponComponent. Add.
- **`balance: int`** — MISSING from WeaponComponent. Add.
- **`slash_pct: int`** — MISSING from WeaponComponent. Add.
- **`pierce_pct: int`** — MISSING from WeaponComponent. Add.
- **`chop_pct: int`** — MISSING from WeaponComponent. Add.
- **`weapon_families: Array[StringName]`** — EXISTS but absent from proposal. Keep; needed for family filtering.
- **`procedural: StringName`** — EXISTS but absent from proposal. Keep; needed for grip sleeve.
- **`material_maps: Dictionary`** — EXISTS but absent from proposal. Keep; ClothingDyer dye presets.
- **`socket: Transform3D`** — EXISTS but absent from proposal. Keep; placement.
- **`fit_scale: float`** — EXISTS but absent from proposal. Keep; cross-family scale.

**Recommended path:** Extend the existing `WeaponComponent` resource by adding 11 stat fields as a new `@export_group("Stats")`, bump `SCHEMA_VERSION` to 2, and update `migrate()` to default new int fields to 0. Do NOT introduce a new resource class. Update `register_weapon_components.py` to author stat values alongside the existing component definitions. Add a `get_stats() -> Dictionary` computed method to `WeaponBlueprint` to aggregate lazily.

**Diagnostic tag prefixes for future logging (not added this phase):** `[WEAPON]` for stat resolution and summation; `[HARVEST]` for the chop-power substitution in `OverworldMelee._do_hit_scan()`.
