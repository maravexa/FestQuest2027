# Mod hierarchy and templates

Manifests describe data ownership and menu placement. Executable rulesets still
require explicit product-reviewed registration through the
[provider contract](extension-contracts.md#reviewed-ui-providers).
[ADR 0163](../architecture/decisions/0163-mod-hierarchy-and-ruleset-conformance.md)
owns this versioned boundary; the loader and `shared/util/mod_hierarchy.gd`
implement it.

## Manifest contract

An optional `extension` has exactly `version`, `kind` and `parent`:

```json
{"version":1,"kind":"tuning","parent":"iconic_elements"}
```

The containing manifest must use `games: [parent]`. Identifiers use lowercase
ASCII letters, digits and underscores, at most 128 characters. Core game and
launcher identities are reserved. Unsupported versions, extra extension fields,
self-parenting and contradictory targets reject the manifest.

| Kind | Parent | Meaning |
| --- | --- | --- |
| `overworld` | `overworld` | Content owned by the overworld layer. |
| `minigame` | A core game ID | A minigame extending that core game's reviewed integration. |
| `tuning` | A core game or declared minigame ID | Data tuning that game; tuning-to-tuning chains are unsupported. |

Core IDs are `icons_and_minions`, `icons_td`, `empire_icon`, `icon_brawl` and
`icon_arena`. `icons_mini` is a launcher, never a parent. A missing, disabled or
unavailable minigame parent blocks its tuning children before content registration.
Disabling/removing the parent unregisters children without changing their saved
preferences or deleting their files. Re-enabling/reloading a valid parent restores
eligible children. Legacy manifests without `extension` retain their loading and
`games` behavior.

Icons Mini's Mods list contains minigame extensions. A core game's list contains
its extensions and tuning. A modded minigame's own list contains only its tuning
children. Scoped Create/Edit/Delete and save destinations follow those identities.
Icons Mini creates an extension of the selected core game; that data-only scaffold
becomes playable only after its engine integration is reviewed. The current TCG
launcher integration accepts an enabled declaration plus an active, explicitly
registered provider of the same ID; other engines need their own reviewed host.
Disabling or unregistering a provider invalidates retained launch tiles.

## Iconic Elements and seasons

Iconic Elements is `kind: minigame`, parent `icons_and_minions`. It appears in
Icons Mini Mods, while its own list excludes itself, siblings and unrelated
legacy all-game packs. It retains its separate native Original engine/catalogue.

Optional `content_contract` has exactly version 1, `base`, `available` and
`planned_unlockable`. The base must be available. Lists have at most 32 unique
safe IDs and cannot overlap. Elements declares `base: original`,
`available: [original]`, `planned_unlockable: [s25, s26]`. This is descriptive
metadata: it installs no future cards, grants no unlock and changes no current
season/reward policy. Full S25/S26 content and unlock behavior remain later work.

## Tuning and editing

Native Elements tuning supports only `elements_overlay.json`, using the existing
strict version-1 [customization overlay](extension-contracts.md). Generic TCG
card JSON and executable hooks in these child packs reject before registration.
Every native card, field and asset reference must validate before a layer applies.
Packs apply in sorted ID order; two packs owning the same card field cause the
later whole overlay to be rejected with a diagnostic. Profile-local edits take
precedence and never write installed packs. Disabling a layer removes its owned
fields, preserving profile edits, other layers and live match graphs. Recovery
uses the effective tuning already frozen in its native setup, including after
pack unload. Cache ownership includes profile and content revision.

The Elements overlay panel imports/exports the strict text and can Save to Pack
only to a writable tuning child. The loader supplies its path; stale profile,
foreign parent, builtin destination and malformed/future existing overlay files
are rejected without overwriting them. Pack inspection shows native overlay data
separately from generic TCG cards. Unknown overlay fields are rejected, whereas
the generic TCG editor preserves its supported extension JSON fields.

This is not a private-asset package format: artwork/audio/particles reference
existing registered assets under their current owner. Arbitrary native rules or
asset installation/export need a separate schema and reviewed implementation.

## Starting templates

See [the template guide](../../plugin_api/templates/mods/README.md) for the four
validated manifest scaffolds. Copy and rename stable IDs before installation;
examples are not automatically enabled/registered executable games. Keep the
[JSON schema](mod_json_schema.md) and game-specific conversion limits.

`mod_hierarchy`, `mod_extension_contracts`, `modpacks`, `ruleset_host`,
`ruleset_host_lifecycle`, `elements_customization_overlay` and
`cross_ruleset_conformance` exercise these boundaries with disposable profiles.
The [conformance matrix](../games/icons-tcg/verification.md#cross-ruleset-foundation-conformance)
distinguishes those checks from rendered/package and physical Android acceptance.
