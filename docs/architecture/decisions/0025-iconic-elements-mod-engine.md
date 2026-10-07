# ADR 0025: IconicElements alternate rules engine

Status: accepted

Date: 2026-10-04

## Context

IconicElements adapts the shared Icons catalogue to twelve-element, quanta-based gameplay. Standard TCG board, stance, equipment and pip contracts cannot express these rules. Mod hooks transform dictionaries and do not own scene navigation or match lifetimes.

## Decision

Keep the converter, match engine, editor and scene under `mods/iconic_elements/`. Read CardDatabase templates into separate dictionaries; never register converted cards back into the shared catalogue. All prototype actions, including AI actions, pass through this mod's engine. Add a narrowly scoped TCG Mods launcher with a runtime resource check. Do not extend the manifest or data-hook interfaces into executable scene routing.

Conversion defaults are versioned JSON; per-card user overrides use a separate versioned file under `user://iconic_elements/`. Matches copy converted definitions so editor changes take effect on the next match. This prototype has no standard TCG rewards, collection requirements, profile history or networking.

## Consequences

Future catalogue entries convert automatically. Normal TCG resources, saves and match contracts retain their meaning. The prototype is a researched subset/reimplementation, not a complete port of upstream. Conversion approximations and unsupported rules must remain visible and documented. A generalized alternate-engine plugin contract requires a separate decision.

## Related implementation and knowledge

- [Mod](../../../mods/iconic_elements/README.md)
- [Mod schema](../../modding/mod_json_schema.md)
