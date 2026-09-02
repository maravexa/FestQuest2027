# Document Migration Map

## Scope and use

This is the Phase 2 classification of every Markdown document that existed before Phase 2. It is a migration map, not authorization to move, delete, or rewrite documents. Documents created by Phases 1–2 are intentionally excluded.

Classifications:

- **Canonicalize:** preserve the knowledge; later split, condense, or relocate it into the neutral hierarchy.
- **Keep in place:** retain as a product, legal, asset, or data document; it is not an engineering-knowledge migration target.
- **Guide:** retain as a repeatable contributor/mod-author/tool guide; later place under a suitable guide or local boundary only if beneficial.
- **Historical:** archive candidate after link and retention review; not current guidance.
- **Plan:** retain only while active; delete on completion after preserving durable outcomes.
- **Delete candidate:** remove only in an approved cleanup phase after confirming no retained knowledge is lost.
- **Bridge:** temporary compatibility material to decompose before eventual retirement.

## Root and external-agent material

| Document | Classification | Phase 2 disposition |
| --- | --- | --- |
| `CLAUDE.md` | Bridge | Preserve unchanged; extract durable knowledge over later phases. |
| `README.md` | Keep in place | Player/product entry point; remove its Claude-specific developer routing later. |
| `CHANGELOG.md` | Keep in place | Release history. |
| `KNOWN_ISSUES.md` | Keep in place | Current product issue tracking. |
| `THIRD_PARTY_NOTICES.md` | Keep in place | Legal/provenance record. |
| `architectural_mapping/architectural_mapping.md` | Delete candidate | Claude hand-off artifact with no project architecture content. |
| `filesystem_agent/filesystem_agent.md` | Delete candidate | External agent-tool reference. |
| `filesystem_agent/filesystem_agent_usage_examples.md` | Delete candidate | External agent-tool examples. |

## Asset, data, and public-contract documents

| Document(s) | Classification | Phase 2 disposition |
| --- | --- | --- |
| `assets/audio/LICENSES.md` | Keep in place | Asset provenance; retain beside the audio it documents. |
| `assets/fonts/README.md` | Keep in place | Asset usage/license context. |
| `ff27/assets/characters/README.md` | Guide | Local asset authoring context. |
| `ff27/assets/characters/animations/README.md` | Guide | Local animation asset context. |
| `plugin_api/character/README.md` | Guide | Public character-contract guide. |
| `shared/data/characters/README.md` | Guide | Local data authoring context. |
| `shared/data/decks/README.md` | Guide | Local data authoring context. |
| `shared/data/lore/raw/Research_Journal_Shorewalkers_Elixir1.md` | Keep in place | Raw game content. |
| `shared/data/lore/raw/Research_Journal_Shorewalkers_Elixir2.md` | Keep in place | Raw game content. |
| `shared/data/lore/raw/Research_Journal_Shorewalkers_Elixir3.md` | Keep in place | Raw game content. |
| `shared/data/lore/raw/Research_Journal_Shorewalkers_Elixir4.md` | Keep in place | Raw game content. |
| `shared/data/lore/raw/shorewalkers_elixir.collection.md` | Keep in place | Raw-content collection metadata expressed as Markdown. |
| `shared/data/wiki/game_overview.md` | Keep in place | In-game/wiki content. |
| `shared/data/wiki/shorewalkers_elixir.md` | Keep in place | In-game/wiki content. |
| `tools/tcg_sim/README.md` | Guide | Keep adjacent to the simulator. |
| `tools/tcg_sim/xl/README.md` | Guide | Keep adjacent to the XL simulator tooling. |

## Current architecture and system references

| Document | Classification | Intended neutral destination |
| --- | --- | --- |
| `docs/CORE_DATA_SPINE.md` | Bridge | Staged extraction underway under `docs/systems/data-spine/`. |
| `docs/ICONS_AND_MINIONS.md` | Bridge | Staged extraction underway under `docs/games/icons-tcg/`. |
| `docs/FESTQUEST_2027.md` | Bridge | Staged extraction underway under `docs/games/festquest-overworld/`. |
| `docs/games/icons-tcg/ai.md` | Canonicalized | Moved during Phase 7 from `docs/AI_LOGIC.md`; its scope is Icons TCG AI. |
| `docs/systems/audio.md` | Canonicalized | Moved during Phase 6 from `docs/AUDIO.md`. |
| `docs/BODY_V1_EXPORT.md` | Guide | `docs/guides/asset-pipeline/` or retain near character assets. |
| `docs/systems/character/animation.md` | Canonicalized | Moved during Phase 6 from `docs/CHARACTER_ANIMATION.md`. |
| `docs/games/festquest-overworld/skills.md` | Canonicalized | Moved during Phase 4 from `docs/CHARACTER_SKILLS.md`. |
| `docs/systems/character/README.md` | Canonicalized | Moved during Phase 6 from `docs/CHARACTER_SYSTEM.md`. |
| `docs/systems/combat/damage.md` | Canonicalized | Moved during Phase 5 from `docs/COMBAT_DAMAGE_MATRIX.md`. |
| `docs/games/festquest-overworld/crafting.md` | Canonicalized | Moved during Phase 3 from `docs/CRAFTING_AND_COOKING.md`. |
| `docs/systems/cutscenes.md` | Canonicalized | Moved during Phase 3 from `docs/CUTSCENES.md`. |
| `docs/systems/combat/elements.md` | Canonicalized | Moved during Phase 5 from `docs/ELEMENTAL_MATRIX.md`. |
| `docs/games/empire-icon/README.md` | Canonicalized | Moved during Phase 7 from `docs/EMPIRE_ICON.md`. |
| `docs/GUILD_IDENTITY.md` | Canonicalize | `docs/games/icons-tcg/design/guild-identity.md`. |
| `docs/games/icons-td/README.md` | Canonicalized | Moved during Phase 7 from `docs/ICONS_TD.md`. |
| `docs/games/icon-arena/README.md`, `docs/games/icon-brawl/README.md` | Canonicalized | Split during Phase 8; detailed combined source is `docs/archive/games/ICON_BRAWL_ARENA.md`. |
| `docs/LORE_BIBLE_2027.md` | Canonicalize | `docs/design/` if it is maintained as project design knowledge. |
| `docs/systems/settings.md` | Canonicalized | Moved during Phase 4 from `docs/MINIGAME_SETTINGS.md`. |
| `docs/games/icons-tcg/networking.md` | Canonicalized | Moved during Phase 7 from `docs/MULTIPLAYER_LAN.md`. |
| `docs/games/festquest-overworld/script-forge.md` | Canonicalized | Moved during Phase 4 from `docs/SCRIPTS_AND_HACKING.md`. |
| `docs/systems/build/icons-tcg.md` | Canonicalized | Moved during Phase 6 from `docs/STANDALONE_TCG_BUILD.md`. |
| `docs/systems/ui/text.md` | Canonicalized | Maintained standard extracted during Phase 8; source audit is `docs/archive/ui/TEXT_LEGIBILITY_AUDIT.md`. |
| `docs/systems/ui/themes.md` | Canonicalized | Moved during Phase 6 from `docs/UNIFIED_THEME_EDITOR.md`. |
| `docs/games/festquest-overworld/water.md` | Canonicalized | Moved during Phase 3 from `docs/WATER.md`. |
| `docs/systems/build/web.md` | Canonicalized | Moved during Phase 6 from `docs/WEB_BUILD.md`. |
| `docs/modding/mod_json_schema.md` | Guide | Retain under `docs/modding/` as the public schema reference. |
| `docs/modding/making_a_head.md` | Guide | Retain under `docs/modding/`. |
| `docs/modding/making_a_tattoo.md` | Guide | Retain under `docs/modding/`. |
| `docs/modding/making_an_outfit.md` | Guide | Retain under `docs/modding/`. |

## Current and historical balance material

| Document | Classification | Phase 2 disposition |
| --- | --- | --- |
| `docs/games/icons-tcg/balance/0.6.md` | Canonicalized | Current dated tuning ledger; moved from `docs/0.6_BALANCE_AUDIT.md`. |
| `docs/0.5_BALANCE_AUDIT.md` | Historical | Archive candidate; explicitly superseded for current tuning. |
| `docs/S25_EXOTIC_BALANCE_AUDIT.md` | Historical | Archive candidate; preserve measurements and rationale. |
| `docs/XL_RAINBOW_SYNERGY_AUDIT.md` | Historical | Archive candidate. |
| `docs/XL_SWEEP_0.5.0.md` | Historical | Archive candidate. |
| `docs/XL_SWEEP_0.5.9.md` | Historical | Archive candidate. |

## Audits, investigations, and completed work records

| Document(s) | Classification | Phase 2 disposition |
| --- | --- | --- |
| `docs/audit/README.md` | Historical | Archive candidate with the audit set. |
| `docs/audit/00_EXECUTIVE_SUMMARY.md` | Historical | Archive candidate. |
| `docs/audit/01_ARCHITECTURE.md` | Historical | Archive candidate. |
| `docs/audit/02_UI.md` | Historical | Archive candidate. |
| `docs/audit/03_PERFORMANCE.md` | Historical | Archive candidate. |
| `docs/audit/04_FEATURES.md` | Historical | Archive candidate. |
| `docs/audit/05_MATCH_ENGINE.md` | Historical | Archive candidate. |
| `docs/audit/06_AI.md` | Historical | Archive candidate. |
| `docs/audit/07_DOCUMENTATION.md` | Historical | Archive candidate; several findings describe an earlier repository state. |
| `docs/audit/08_REMEDIATION_PLAN.md` | Historical | Archive candidate. |
| `docs/audit/09_MEASUREMENTS.md` | Historical | Archive candidate. |
| `docs/audit/HARDWARE_TIERS.md` | Historical | Archive candidate; promote any still-active hardware target to a current performance reference first. |
| `docs/audit/0.5.7-aoe-reseed-shadow-legion.md` | Historical | Archive candidate. |
| `docs/audit/0.5.7-herdstrike-shield-recruit.md` | Historical | Archive candidate. |
| `docs/audit/0.5.7-recruit-undead-rework.md` | Historical | Archive candidate. |
| `docs/CARD_POSITIONING_REFRESH_AUDIT.md` | Historical | Archive candidate. |
| `docs/ANDROID_TOUCH_AUDIT.md` | Historical | Archive candidate; promote any still-current touch requirements to a maintained UI/input reference first. |
| `docs/KEYWORD_AUDIT.md` | Historical | Archive candidate; recommendations are largely implemented. |
| `docs/MINIGAMES_AUDIT_2026.md` | Historical | Archive candidate. |
| `docs/OVERWORLD_REFACTOR_AUDIT_2026.md` | Historical | Archive candidate. |
| `docs/OVERWORLD_UI_REFACTOR.md` | Historical | Archive candidate. |
| `docs/TCG_MICRO_BUILD_AUDIT.md` | Historical | Archive candidate; retain measured evidence for build docs. |
| `docs/findings/FINDINGS_blunt.md` | Historical | Archive candidate with findings set. |
| `docs/findings/FINDINGS_combat_routing.md` | Historical | Archive candidate. |
| `docs/findings/FINDINGS_damageable_migration.md` | Historical | Archive candidate. |
| `docs/findings/FINDINGS_families.md` | Historical | Archive candidate. |
| `docs/findings/FINDINGS_matrix.md` | Historical | Archive candidate. |
| `docs/findings/FINDINGS_placeholder_glb.md` | Historical | Archive candidate. |
| `docs/findings/FINDINGS_placeholder_glb_p2.md` | Historical | Archive candidate. |
| `docs/findings/FINDINGS_ranged.md` | Historical | Archive candidate. |
| `docs/findings/FINDINGS_reach_speed.md` | Historical | Archive candidate. |
| `docs/findings/FINDINGS_weapon_components.md` | Historical | Archive candidate. |

## Plans, phase notes, and deletion candidates

| Document | Classification | Phase 2 disposition |
| --- | --- | --- |
| `docs/plans/PALM_TREE_REFACTOR.md` | Plan | Confirm whether active; delete when complete after preserving durable outcomes. |
| `docs/VEGETATION_PHASE2_NOTES.md` | Historical | Archive candidate. |
| `docs/VEGETATION_PHASE4A_NOTES.md` | Historical | Archive candidate. |
| `docs/VEGETATION_PHASE4B_NOTES.md` | Historical | Archive candidate. |
| `docs/VEGETATION_PHASE4C_NOTES.md` | Historical | Archive candidate. |
| `docs/VEGETATION_PHASE4D_NOTES.md` | Historical | Archive candidate. |
| `docs/VEGETATION_SCHEMA_MAPPING.md` | Historical | Archive candidate; repair or preserve its missing-reference context before moving. |
| `docs/VEGETATION_SPECIES_COVERAGE.md` | Historical | Archive candidate. |
| `docs/MULTIPLAYER_FOLLOWUP_PROMPT.md` | Delete candidate | Completed Claude-session prompt, not project knowledge. |
| `docs/computer_api_documentation.md` | Delete candidate | External computer-use API reference. |
| `docs/discovery_report.md` | Delete candidate | Empty file. |

## Review required before archival cleanup

- Confirm whether `LORE_BIBLE_2027.md` is maintained design canon and should enter `docs/design/`.
- Confirm whether `PALM_TREE_REFACTOR.md` is active; it must not be archived if current.
- Identify any audit finding whose constraint needs promotion before archive.
- Approve the deletion candidates as a group or individually.
