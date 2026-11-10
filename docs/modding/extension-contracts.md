# Supported mod extension contracts

Data packs register content through ModLoader. Executable hooks and reviewed ruleset providers are
trusted code, not a sandbox. Rules, RNG, action validation and terminal outcomes remain with their
games. Installing a card, making it playable and qualifying a run for progression are separate
boundaries; an installed object may still be unsupported by a game.

See [mod hierarchy and templates](mod-hierarchy.md) for versioned parent identities, scoped menus, dependency lifecycle, native tuning and available/planned seasons. Legacy packs retain their existing targeting.

## Hooks, API version 1

`IModHook.get_hook_names()` may declare `card_loaded` and `mini_game_result`. Unsupported names are
rejected with a diagnostic. Registration order determines dispatch order. Unloading removes hooks.
A hook ID must match its pack's manifest ID. Each invocation receives a deep duplicate, with no
live scene or match references.

`card_loaded` is dispatched by ModLoader after converting each authored card and before registering
the complete cards file. Its payload is exactly:

```json
{"api_version":1,"mod_id":"my_pack","card_id":"mod_my_pack_sentinel",
 "stats":{"hp":12,"attack":5,"defense":3,"speed":2}}
```

Only the owning pack's hook may transform it. Identity/version fields stay unchanged. All four
stats are integers, HP is 1–9999 and the others are 0–9999. Invalid output retains the last accepted
payload and emits `hook_rejected`. The shipped `example_td/hook.gd` preserves authored stats. A pack can opt in to the transform
below; reloading starts from authored data and does not accumulate it. No core-card, targeting,
RNG or event-order transform is exposed by this hook.

```gdscript
func on_hook(name: StringName, payload: Dictionary) -> Dictionary:
    if name == &"card_loaded" and payload.card_id == "mod_my_pack_sentinel":
        payload.stats.attack = mini(int(payload.stats.attack) + 1, 9999)
    return payload
```

`mini_game_result` is an observer dispatched by TD and the shared 3D progression store after
terminal settlement succeeds. Qualified progression has committed durably; TD practice outcomes
are acknowledged once per live session without awarding profile progress. Core TCG does not dispatch this hook. The owner calls
`ModRegistry.observe()` with version 1 plus nonempty String `game_id`, `profile_id`, `run_id`,
`outcome`, boolean `qualified`, and Dictionary `metrics`. Payloads contain only plain data, finite
numbers, strings up to 512 characters, dictionaries up to 64 fields, arrays up to 512 items and
nesting up to eight levels. Return values are ignored; observers cannot change qualification,
rewards, authority or the committed outcome. Repeated receipt settlement does not dispatch again.

## Reviewed UI providers

`TCGRulesetHost.register_trusted_provider(provider, contexts, priority)` and
`register_trusted_path(id, path, contexts, priority)` are explicit product-reviewed executable
registration seams. ModLoader never calls them for ordinary data packs. Provider IDs are stable,
API version must be 1, capabilities are boolean values, and contexts are explicit integer IDs.
Priority determines selection, then registration order. Core is the fallback and cannot be replaced
by registering its ID. Unregistering restores prior routing. Path registrations load only when
resolved; the bundled Elements path is registered only when present and mods are build-supported.

Providers retain existing catalogue/editor/route, selector, theme, settings, currency and onboarding
adapters. They implement their own rule engine and profile isolation. Registering another provider
does not require another shell switch or a TCG match instance. A launcher entry also requires an enabled `minigame` manifest with the same ID and supported parent. The TCG integration resolves that exact provider before and after scene loading; unknown/unregistered IDs cannot fall back to core under a mod label. The focused fixture registers a
second provider, resolves it by context and identity and mounts its editor adapter.

## Data-only gameplay adapters

`td_specials.json` contains at most 128 rows:

```json
[{"card_id":"pulse","profile":{"kind":"damage","damage":3,
 "radius_cells":1.5,"cooldown_seconds":20}}]
```

`card_id` resolves a same-pack MOD-season Special. Supported kinds are damage, control, heal,
economy, buff and defense. Numeric element/attack-type values use existing public enums. Profiles
accept only documented runtime fields: `kind`, `damage`, `radius_cells`, `cooldown_seconds`,
`element`, `attack_type`, `heal`, `stun`, `stun_chance`, `seconds`, `collection_bonus`,
`collection_seconds`, `buffs`, `stacks`, `stack_chance`, `true_damage`. Buffs are `{stat,amount}`
entries; stats are attack, speed, hp, defense, resist or dodge. Defense supports base stats only.
`TDSpecialCatalog.profile_errors()` is the authoritative numeric/semantic bounds validator.
The roster exposes registered Specials in MOD season; installation unlocks their shop eligibility,
while ownership and ordinary in-match purchase/cooldown/target rules remain enforced. MOD roster
use marks the run modded and cannot qualify shipped campaign progression. Unsupported Specials
publish `TDSpecialCatalog.support_error()` and appear as diagnostics in Mods.

`brawl_moves.json` contains at most 128 rows. Each has a safe `id`, `card_id` of an available Icon,
and any `IBAttackDef` fields: `kind`, `startup`, `active`, `recovery`, `damage_mult`,
`knockback_scale`, `priority`, `reach`, `radius`, `chargeable`, `charge_bonus`. Local authored card
IDs resolve in the same pack; existing full core/mod IDs may be referenced. `IBMoveLibrary` validates
and detaches resources, and fighters use its normal per-card lookup. Unloading removes these moves.

Empire registered buildings use the normal build HUD and placement path. Arena's explicit reviewed
`IAModeRegistry.register_mode(id,label,factory,mod_id)` seam accepts factories returning IAGameMode;
ordinary JSON map packs choose registered mode identities and cannot execute an arbitrary factory.

## Validation and game targets

`mod.json.games` scopes game-specific file loading before conversion/registration. Shared cards,
characters and common overworld content remain cross-game data. Empty/absent games means all games;
unknown legacy target names warn, and a non-array `games` is rejected. Versioned hierarchy declarations instead require exactly their declared parent and an available minigame dependency. This boundary is separate from
catalogue discovery and progression eligibility.

JSON files are capped at 2 MiB and 1024 top-level rows. Game-definition files and effect/move
adapters are capped at 128 rows. Cards, TD maps, Arena maps, Brawl stages and Empire buildings/ships
stage complete files before registration; one invalid row rejects that file, retaining other valid
content domains. Diagnostics name the failing content and are visible beside its pack in Mods.
A rejected newly loaded file registers none of its valid siblings. Normal reload removes previous
pack registrations before importing replacement files.

TD imports use the map editor's TDMapValidation owner: connected in-bounds lanes, finite values,
1–80 finite waves, at most 16 groups and 800 total creeps per wave, at most 16000 authored spawns per
map and 65536 across one imported map file. Arena/Brawl editors, imports and libraries use
`ModContentValidation` for finite geometry, safe identity, extent/count and reference bounds.
Arena supports at most 256 obstacles and 32 positions per channel and requires two spawns;
Brawl supports 1–128 platforms with finite positive extents and valid blast/respawn bounds. Omitted
Brawl pass-through flags normalize to all solid. Empire building/ship editors, imports and library
registrations share the same numeric validator.

`tools/verify_mod_extension_contracts.tscn` uses disposable user storage to exercise production
conversion/dispatch, a second provider, real registered TD damage, JSON adapters and unloading,
invalid file staging, geometry failures and manifest game boundaries. Existing TD roster/Special
and Elements provider checks remain compatibility checks. These tests certify contracts, not
Android/controller hardware performance.
