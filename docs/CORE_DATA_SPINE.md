# Core Data Spine — Architecture Reference

> Legacy cross-game catalog. For current TCG behavior use [the TCG index](games/icons-tcg/README.md) and linked resource/manager sources. This catalog is not a prerequisite for TCG work.

## Autoload Order

The **authoritative, complete autoload list is `project.godot`** (`[autoload]` section, ~48 entries in dependency order). The list below is a curated subset of the core data spine — not exhaustive.

Five autoloads load **before** Constants (in order): JobSystem, SignalBus, PluginLoader, SaveOrchestrator, ModRegistry. Then the core spine:

- Constants — enums, colors, gameplay constants
- CardDatabase — all card definitions (core + mod), texture cache
- CardCollectionMgr — player's owned cards
- CurrencyMgr — doubloons, credits
- TournamentMgr — bracket state
- DeckMgr — saved decks
- AudioMgr — sound effects, music
- GameLayerMgr — CyberGIRL menu, push/pop layer stack
- SaveManager — multi-slot save/load to user://saves/
- ModLoader — scans res://mods/ + user://mods/, loads custom cards and art

(There is **no** autoload for UI scaling: Godot's stretch mode handles resolution, and text size is a
role decision owned by `UITextStandard` — see `docs/systems/ui/text.md`.)

## Key Constants

- FRONT_ROW_SIZE: 9
- BACK_ROW_SIZE: 4
- PLAYER_MAX_HP: 100
- TCG_OPENING_HAND_SIZE: 5 (combat-tuning section of tcg_constants.gd, with the damage multipliers / proc chances)
- CARDS_DRAWN_PER_TURN: 3
- MAX_HAND_SIZE: 7
- BUILD_VERSION — the single source of truth, in `autoloads/constants/constants.gd`; shared by the overworld + every minigame and surfaced in the shared About screen. Deliberately not quoted here — see `docs/systems/build/icons-tcg.md` → "Versioning" for the bump checklist.

## Enums (in Constants)

- Season { S25, S26, S27, MOD }
- GuildFaction — 20 values across S25/S26/S27. S25 (6): IMPERIAL_LEGION, MAGES_GUILD, TRASHFIGHTERS, BARDS_COLLEGE, GOURMET_GUILD, SHADOW_LEGION. S26 (7): REDFANG_ARMADA, CRESCENT_ACADEMY, PAINTED_SIRENS, MOTLEY_FLOTILLA, SCRAPHAULERS, GILDED_GALLEY, BLACK_BANNER. S27 (7): CAMPBELLCORP, MARATECH, REGENSYS, NOURISHCO, LYREWIRE, PRISMACARTA, MERCNET.
- CardClass { ICON, MINION, GEAR, SPECIAL }
- Rarity { COMMON, ODD, RARE, EXOTIC }
- Stance { ATTACK, DEFENSE }
- LivingType { LIVING, UNDEAD, MECH }
- ElementType { FIRE, STORM, FROST, POISON, MAGIC, PHYSICAL, HEAL, SANGUINE, HEX, SHRED }
- AttackType { MELEE, RANGED, SPELL }
- CreatureState { PORTAL, SLEEPING, AWAKE }
- BoardRow { FRONT, BACK }
- TurnPhase { DRAW, PLAY, COMBAT, END }

## CardDefinition Resource

The .tres resource for each card. Fields: id, card_name, season, faction, card_class, rarity, subclass, living_type, hp, attack, defense, speed, flavor_text, keywords (Array[StringName]), attack_ability, defense_ability, passive_ability (all CardAbility resources), creature_tag.

## CardAbility Resource

Fields: ability_name, description, keyword (StringName), element, attack_type, damage_modifier, shield_modifier, speed_modifier, elemental_chance, elemental_resistances.

## TCGCardInstance

Runtime instance of a card on the board. Created from CardDefinition. Has: current_hp, max_hp, current_attack, current_defense, current_speed, current_shield, stance, creature_state, element_stacks (Dictionary), equipped gear slots (weapon, shield_gear, armor, amulet), combat_turns_remaining, turns_on_board, _cached_aura_bonuses, _has_friendly_allies.

Key methods:
- has_keyword(keyword: StringName) — the STANCE-AWARE keyword read: an attack-ability keyword is live only in ATTACK stance, a defense-ability one only in DEFENSE, passives / gear / the top-level `keywords` array always (the array only when no ability slot claims the id). Aura-granted keywords are folded in. See docs/games/icons-tcg/turns-and-combat.md → "Stance decides when a keyword is live"
- get_effective_attack() / get_effective_shield() / get_effective_speed() — base + gear + stance + auras + buffs - debuffs
- take_damage(amount) — shields absorb first, returns {shield_absorbed, hp_lost, killed, overkill}
- take_true_damage(amount) — bypasses shields (poison)
- reset_shields() — regenerate to get_effective_shield() at turn start
- switch_stance(new_stance)
- is_undead() / can_heal() / can_be_targeted() / is_alive()

## Season Filtering

Applied at READ boundary. CardDatabase stores all cards. Filters applied when building deck pools, match card lists, browser displays. MOD season includes modded cards. Tournament brackets exclude MOD.

## Modding Pipeline

Mod = folder in user://mods/ with mod.json + cards.json + art/ (+ optional characters.json). ModLoader scans on startup, converts JSON to CardDefinition, registers with CardDatabase. Card IDs prefixed with "mod_{mod_id}_" to prevent collisions. Art loaded via Image.load() from user:// (not res://). Custom cards from Card Editor saved to the per-profile _custom_cards/ mod.

### Mod scan roots + manifest

ModLoader scans **two roots**: `res://mods/` (read-only bundled/example packs shipped in the repo — flagged `builtin` in `get_loaded_mods()`, can't be disabled) then `user://mods/` (user-installed). `mod.json` carries an optional `"games"` list (e.g. `["icons_td"]`) naming which mini-game(s) the pack targets — empty/absent = all. Each mini-game's Mods screen lists the packs targeting it under the DEV TOOLS toggle via `ModLoader.get_mods_for_game(game_id)`, and the card browser's Source filter gains one button per loaded pack so cards can be browsed grouped by their pack. The repo ships one starter pack per mini-game under `res://mods/example_{im,td,ei}/` with one example of every mod type that game supports (primitive stubs).

### Game-specific mod types

Beyond the shared types (cards / characters / outfits / art / hook), a pack may ship per-game content JSON, converted by ModLoader and registered with the layer's library (tagged by mod_id, dropped on unregister):

- **IconsTD** — `td_levels.json` → `TDMapDef` → `TDLevelLibrary.register_mod_level()` (appended after the campaign levels).
- **Empire Icon** — `ei_buildings.json` → `EIBuildingDef`, `ei_ships.json` → `EIShipDef`, `ei_factions.json` → `EIFactionDef` (overrides one of the six guilds' identity), all via `EILibrary.register_mod_*()`. (Empire Icon god abilities are derived from SPECIAL cards, so they ride the cards.json path.)
- Icons & Minions has no game-specific content type beyond the shared ones.

### Character Modding (CharacterDef / CharacterRegistry)

Characters are data-driven and moddable, mirroring cards but as **presets over a built-in base rig** (no GLB is shipped, so it's all runtime — no import step).

- **CharacterDef** (`shared/types/character_def.gd`): `{ id, display_name, description, base_id, cosmetics, loadout, season }`. `base_id` is a *playable* built-in rig (hero / heroine); cosmetics + loadout reuse the existing `PlayerAvatar` pipeline.
- **CharacterRegistry** (`shared/types/character_registry.gd`): static class, the single source of truth merging three sources — **builtin** (CharacterRoster's hardcoded seed), **core** (CharacterDef `.tres` under `res://shared/data/characters/`), and **mod** (characters.json entries, ids prefixed `mod_{mod_id}_`). `CharacterRoster` is now a thin facade over it.
- **ModLoader** reads each mod's `characters.json` → `CharacterRegistry.from_json` → `register_mod_character`; `unregister_mod` drops them.
- **Character Creator** creates/edits a working character and persists it three ways: *Save Mod* (per-profile custom-content mod, shareable), *Save to Core* (`.tres`, **add-only**), *Export Mod* (zip to user://exports/). Core characters are add-only by design: the registry has no delete_core, and the editor's Delete is mod-only.
- Per-character cosmetics live in PlayerCharacter keyed by character id (a custom character falls back to its CharacterDef's authored look).

## Save Format

Multi-slot JSON saves under `SAVE_DIR = "user://saves/"`, one file per slot: `slot_%d.save` (slot 0 = autosave), each with a companion `slot_%d_thumb.png`. `SAVE_VERSION = 3` (older saves migrated on load). Each save is a top-level dict of `version` + `metadata` plus sections that SaveManager delegates to each sub-manager's `serialize()` / `deserialize()`: card_collection, card_skins, deck_mgr, currency, stats, tournament, game_layer_mgr, datashard, and a `plugins` bundle collected via SaveOrchestrator (per-mini-game state). Note: the GameLayerMgr layer stack is not saved — only decryption level persists.

## Resolution / Scaling

Base viewport: 1920×1080. Stretch mode: canvas_items + keep_height. All font sizes authored for 1080p. Godot handles scaling to other resolutions automatically. No manual responsive scaling.

## Architecture Rules

1. HealEffMatrix defined once in Constants
2. Season filtering at READ boundary, not WRITE
3. CyberGIRL IS GameLayerMgr — push/pop layer stack
4. All card acquisition through CardCollectionMgr.add_card()
5. Never use resource_name, resource_path as field names
6. Compatibility renderer (OpenGL 3.3)
7. All UI authored for 1080p base
8. has_keyword() is stance-aware (docs/games/icons-tcg/turns-and-combat.md → "Stance decides when a keyword is live"); has_intrinsic_keyword() is the stance-blind "printed anywhere" read
9. No child ever sets custom_minimum_size in response to a resized signal
10. Effective stat methods read cached aura bonuses, recalculated during board refresh
