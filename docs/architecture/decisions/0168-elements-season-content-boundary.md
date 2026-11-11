# ADR 0168: Elements season content and admission boundary

Status: accepted for the boundary below; card mappings and native implementation pending

Date: 2026-11-10

Policy update: [ADR0169](0169-elements-native-season-authoring.md) supersedes the
broad pending-adaptation question below; its executable development slice does
not supersede this complete-season admission/recovery boundary.

## Decision

Original remains the faithful base catalogue and rules path. S25 is owned by a
child mod of Iconic Elements, not silently added to Original or enabled through
the dormant single-ability converter. S26 remains later work.

Before S25 can be offered, its enabled child declaration and the installed native
engine must agree on a versioned catalogue ID, source-card count, source digest
and native-content digest. Source digest covers the complete source definitions;
content digest covers the reviewed native definitions/mapping/balance. Equal
source cards alone do not prove equal native gameplay. Unsupported, partial,
duplicate or mismatched declarations do not create a playable season.

S25 unlocks when Original's existing seven-quest completion unlocks False Gods
(`quest >= 7`). Defeating a False God is not a substitute gate, and browsing does
not write/grant progression. Resolve this per current profile, without a global
unlock cache. No parent provider means no child admission.

Current admission checks mod enablement and profile unlock. Recovery of an
already admitted run instead validates its frozen catalogue/content identity
against installed native support; disabling a child must not discard its live
match. Unknown or changed content fails closed without deleting recovery data.

The six S25 challenge labels are Legend, Demi God, Younger God, Neo God, Elder God
and Void Mother. Only the campaign's level-button region changes/rotates with the
season; surrounding identity/header/score/action controls remain fixed. These
labels and a future content declaration do not constitute a complete catalogue.

All 197 source S25 cards must have explicit native identity and ability treatment.
The source TCG definitions/text stay unchanged. Native adaptation describes the
native result accurately. Do not use elemental/utility-damage fallbacks to hide
unmapped effects or omit defense/passive slots without a recorded design choice.
The source inventory is read-only, reproducible evidence, not playable content.

## Implementation boundary

The first source inventory and pure admission/recovery model establish this
contract without installing a placeholder mod, exposing an unfinished season or changing
player profiles. The campaign now gives the existing Original buttons an owned
page region; no S25 content or navigation is exposed.
The existing native API accepts only numeric edits to 478 Original rows; new
card names/identities and native skill combinations require a separate reviewed
catalogue-authoring extension. That extension must preserve Original's source,
ordering/RNG, receipts, saves and recovery behavior and have native/LAN/restart
coverage before activation. The adaptation policy is a product question pending
Mara's choice; boundary/model work does not presume its answer.

See [ADR 0163](0163-mod-hierarchy-and-ruleset-conformance.md),
[the mod hierarchy](../../modding/mod-hierarchy.md) and
[the active plan](../../plans/mini-game-foundation-refactor.md).
