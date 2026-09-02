# Scripts & Hacking — the Script Forge

The cyberpunk magic system. Players collect **code snippets** (datashard loot) and compile them
into **Scripts** at the **Script Forge**. Compiled scripts are the item the Script Slot equips —
they **replaced** the old pre-made `HackDefinition` hacks (that class is now deprecated; no
authored hacks remain). This round implements the crafting/inventory/UI spine only; the runtime
*execution* of a script's effects is a later pass (the metadata it needs is already stored).

## Code snippets — `CodeSnippet` (`ff27/types/code_snippet.gd`)

One resource type, three classes (`CodeSnippet.SnippetClass`). Authored as `.tres` under
`data/snippets/{firmware,functions,operators}/`, loaded by `SnippetDatabase`. Owned **counts**
live in `ScriptForge`, not `InventoryManager`. `ItemDatabase.Category.CODE` exists so snippets
label/group consistently wherever items are listed.

| Class | Members | RAM | Rarity gate |
|-------|---------|-----|-------------|
| **FIRMWARE** | `bio_8z` (Living), `meks_86` (Mech), `vira_1` (Undead) | 0 | A firmware's rarity is the max target rarity its scripts may hack (common firmware → common targets). |
| **FUNCTION** | `burn_self`, `shock_self`, `stun_self`, `poison_self`, `heal_self`, `ping_all`, `target_ally`, `ping_ally` | per-snippet | Same effect at every rarity; `effect_value()` scales with rarity (rarity = the function "level"). |
| **OPERATOR** | `AND`, `OR`, `NOT` | 0 | `operator_slots()` grants `rarity+1` slots; an operator may only cover functions of rarity ≤ its own. |

Key fields: `snippet_id`, `snippet_name`, `snippet_class`, `rarity`, `function_key` (also what a
NOT negates), `ram_cost`, `element`, `base_value`/`value_per_level` (→ `effect_value()`),
`target_mode`, `firmware_type` (firmware), `operator_kind` (operators).

## Scripts — `CompiledScript` (`ff27/types/compiled_script.gd`)

Built at runtime (never a `.tres`), so it serializes via `to_dict()` / `from_dict()`.

- `firmware: Array[StringName]` — 1–3, one per device type. Stacking all three runs on anything.
- `slots: Array` — ordered `{function_id, join, negate}`. The first is the free `BASE` function;
  each later slot is joined `AND`/`OR` and may set `negate` (NOT).
- `operators: Array[StringName]` — the operator snippets consumed (so decompile returns them).
- `total_ram`, `display_rarity`.
- `consumed_snippets()` — firmware + operators + every slot's function; what decompile hands back.

## The forge — `ScriptForge` (autoload `autoloads/script_forge.gd`)

Owns snippet counts + compiled scripts, and all compile/decompile logic. Datashard loot enters via
`add_snippet()` (see `datashard_opener._roll_snippets` — a shard yields snippets of its rarity or
lower). UI calls `validate()` for live feedback; `compile()` re-validates before consuming.

### Compile rules
1. **≥1 firmware**, unique device type.
2. **≥1 function** (the BASE). Each extra function consumes one slot from the matching operator
   pool: `AND`-joined → AND pool, `OR`-joined → OR pool; a NOT-tagged function consumes one NOT
   slot. Pool size = Σ `operator_slots()` of placed operators of that kind.
3. **Rarity cap**: a function's rarity ≤ the (max) rarity of the operator pool covering it.
4. **RAM total** = `base + Σ billing groups`. An `AND`/`BASE` starts a new group billed its full
   RAM; an `OR` extends the current group, billed at the group's **max**. `NOT` does not change
   billing. (Reproduces the design examples: `burn_single`=3, `shock_splash`=3, `self_cleanse`=13.)
5. **RAM budget**: `Constants.RAM_BUDGET_BY_RARITY[max firmware rarity]`
   = `{Common:4, Odd:6, Rare:9, Exotic:13}`. Compile is blocked if `total_ram` exceeds it.

**Decompile** returns every consumed snippet to the owned pool and removes the script.

## UI — `ScriptForgeMenu` (`ff27/scripts/script_forge_menu.gd`)

A `MenuStyle` popup on a `PROCESS_MODE_ALWAYS` CanvasLayer over the paused overworld (same chrome
as `StationMenu`). **Build** view: a firmware row + device/budget readout, the function-slot table
(join `AND`/`OR` dropdown, `NOT` checkbox, RAM per slot), an operators row with capacity readout,
a live **RAM / budget** label, a name field, and the big green **Compile** button. The
**available code snippets** panel (right) lists owned snippets grouped Firmware/Functions/Operators
with `(available/owned)` counts; clicking one places it. **Library** view lists compiled scripts,
each with a **Decompile** button.

Opened via `SignalBus.open_script_forge_requested` → `overworld_controller._open_script_forge`.
Dev Menu → **Systems** tab adds "Open Script Forge" and "Grant Sample Code Snippets" (seeds a
testable spread via `ScriptForge.grant_sample_snippets()`). It is also a **title-screen** dev-tool
entry: `main_menu.gd` → Editors column → **Script Forge** instantiates `ScriptForgeMenu` directly as
a self-freeing overlay (freed on its `closed` signal).

It is also reachable as the **Scripting** tab of the CyberGIRL Crafting hub
(`CyberGirlCraftingHub`; see `docs/games/festquest-overworld/crafting.md`), which reuses this same menu via
`ScriptForgeMenu.set_embedded(true)` (hides the catcher + Close button, lets the panel fill the
device screen, and leaves Back/ESC to the hub). The forge keeps its in-progress build across tab
switches.

## Datashard loot routing

`DatashardContents` gained `code_snippet_ids` (the new cyber-loot; `hack_ids` kept but deprecated).
`datashard_opener.open_shard` rolls snippets gated by shard rarity and routes them to `ScriptForge`.

## Save / load

`FF27SaveManager` serializes `ScriptForge` (`save_data["script_forge"]`) alongside crafting/cooking,
restores it on load, and clears it in `new_game()`. `ScriptForge.serialize()` stores snippet counts
+ each `CompiledScript.to_dict()` + the id serial.

## Autoloads added

| Name | Path | Purpose |
|------|------|---------|
| `SnippetDatabase` | `autoloads/snippet_database.gd` | Loads all `CodeSnippet` `.tres`; query API. |
| `ScriptForge` | `autoloads/script_forge.gd` | Owned snippets + compiled scripts; compile/decompile/budget; save. |

## Open follow-ups (out of scope this round)
- **Execution**: resolve a script's functions in tactical combat (firmware device-gating, AND
  sequencing, OR-on-failure, NOT cleanse, `_self`/`ally`/`all` targeting, `effect_value()` magnitudes).
- Equip surfacing: the Script Slot accepts a `CompiledScript` today (the `equipped_hack` field is a
  loose `Resource`); a dedicated equip UI/label rename is deferred.
- An in-world Script Forge terminal (mirroring `CraftingBench`) instead of the dev-menu entry only.
- Export builds: `SnippetDatabase` directory-scans (handles `.tres.remap`); add a path manifest if a
  packed build ever ships before this is revisited.
