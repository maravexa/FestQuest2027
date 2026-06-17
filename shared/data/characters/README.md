# Core Characters

Developer-authored playable characters, written here as `CharacterDef` `.tres` files by the
Character Creator's **Save to Core** action. `CharacterRegistry` scans this folder at startup and
merges these into the roster alongside the built-in base rigs and any installed mod characters.

A character here is a **preset over a built-in base rig** (`base_id` = `hero` / `heroine`): it stores
the chosen cosmetics (hair / brows / colours) and worn gear loadout. No GLB is shipped — the base
rig supplies the body, so these work entirely at runtime.

**Add-only:** the in-game editor can add or overwrite files here, but never deletes them. Remove a
core character by deleting its `.tres` from the project in a code/editor pass.
