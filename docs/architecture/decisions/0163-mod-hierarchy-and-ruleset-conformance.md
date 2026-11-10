# ADR 0163: Hierarchical mod and ruleset conformance contract

Status: accepted; bounded source, rendered Linux and stripped Linux package checks verified. Physical Android acceptance remains separate.

Date: 2026-11-10

## Decision

Extend manifests with an optional strict `extension` object: version 1, `kind`
(`overworld`, `minigame`, `tuning`) and stable `parent` identity. Overworld packs
belong to `overworld`; minigame extensions name a core game; tuning packs name a
core game or one reviewed minigame extension. Reject self-parenting, unsupported
versions/fields, invalid identifiers and tuning-to-tuning chains. Preserve legacy
`games`, card IDs, owner namespaces, profile preferences and source files.
Legacy packs keep their existing loading/target semantics. New hierarchy metadata
never registers executable providers automatically.

Icons Mini's Mods view lists minigame extensions. Core game views list their
extensions/tuning packs. A modded minigame's own Mods view lists only its tuning
children, excluding itself, siblings and unrelated legacy all-game packs.
Create/edit/delete choices use that scope. An unavailable/disabled parent blocks
its child without deleting files or persisting a new user preference; restoration
reinstates eligible children. Parent validation precedes child registration.

Iconic Elements declares its existing parent `icons_and_minions`. Its content
contract distinguishes the available faithful `original` base from planned
unlockable `s25`/`s26`. This metadata does not install, unlock or claim future card
content, alter the native Original engine or reuse standard TCG mechanics.

Publish data templates for overworld, reviewed minigame and core/modded-minigame
tuning. Use the existing strict version-1 Elements customization overlay for
Elements tuning files. Validate the entire overlay before applying any field;
pack order is stable by identity and conflicting pack-owned fields reject the
later complete overlay. Profile-local edits remain their existing separate owner
and take precedence. Never write installed packs while editing a profile.
Unloading removes only that pack's layer; existing live match graphs remain owned
by the match. Catalogue caches include effective mod revision as well as profile.
Unknown native cards/rules/fields remain unsupported rather than silently adapted.

## Conformance and limits

Verify discovery/ownership, duplicate/malformed rejection, dependency disable and
reload, scoped creation/listing, profile changes, overlay import/export/edit
isolation, active graph isolation and recovery identity. Reuse the real provider,
editor, artwork, audio and particle owners. Record a cross-ruleset matrix tied to
executed checks, including touch/controller and whole-screen rendered contexts.
Keep simulated input/rendered desktop checks distinct from Android acceptance.

This accepts a bounded data/template contract, not a generic private-asset bundle,
a sandbox or automatic support for arbitrary rules engines. Referenced assets
must be available under their existing owner. Durable saves retain strict engine,
build/catalogue/rules identity and corruption preservation. Active bracket
recovery has a separate progression contract. Android device acceptance follows
this batch's mod, conformance and bracket work; no push/release is implied.
