# ADR 0031: Iconic Elements card customization

Status: accepted

Date: 2026-10-04

Supersede ADR 0028's read-only library restriction. Keep the pinned Original import immutable,
and layer validated per-profile mod card overrides over it. The library's gear action opens a
mod editor for stats, quanta costs/elements and eligible S25/S26 Icons artwork. Save and reset
affect future mod matches and never write shared CardDefinition resources or dormant converted
Icons mappings. The native game receives a detached card override map before creating instances;
draws, summons, transformations, AI clones and native text use that match's edited values.

The host's validated catalogue is authoritative in multiplayer; guests receive the same edited
values and artwork. The wire ruleset advances to 0.5.0. Original identity, card kinds, abilities
and flags remain fixed. Local edits must not silently overwrite imported data or another profile.

Menus use the shared deck picker grid, themed dropdowns and styled Control-based popup shell.
Art selection reuses the shared asset grid without an OS upload/file chooser. All menu titles
follow [ADR 0030](0030-menu-titles-without-subtitles.md).

Quanta use a shared two-tone diagonal palette. Hand titles indicate native playability in gold;
unused field activations use a gold border. Equivalent permanents share a presentation stack
with a count while native UIDs, individual target choices and source resource events are retained.
