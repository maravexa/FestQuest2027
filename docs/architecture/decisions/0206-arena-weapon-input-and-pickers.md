# ADR 0206: Arena weapon input and picker reuse

Status: accepted

## Decision

Extend [ADR 0204](0204-arena-quickplay-foundation.md) with Mara’s approved controls and presentation contract. Arena’s four Quick Play choices extend the existing ImagePickerGrid and use its VirtualAssetGrid, artwork lifecycle and logical navigation. Arena supplies eligible data, responsive cell labels and admission; it does not build a parallel grid implementation.

MiniGameSettings accepts an optional fixed mouse binding on an action descriptor alongside its independent keyboard/controller bindings. Only Arena opts in: left mouse fires, right mouse holds zoom and the wheel adjusts the current applicable zoom. Controller and touch feed the same namespaced actions. Settings labels expose fixed mouse defaults; keyboard/controller rebinding does not remove them.

Melee is a single 2.5 m sword strike. Bow and spell use identical 55 m hitscan reach with distinct medium/sniper FOV ladders; zoom never changes reach. Shared elemental presentation remains cosmetic. Three procedural silhouettes are used for held weapons, first-person presentation and pickups. Small rotating pickups retain a generous collection area and their source element. Persistent glow is readable in Compatibility without requiring postprocess bloom.

## Acceptance

Verify real mouse and shared action input, release/pause/death cleanup, actual range boundaries and pickup-to-victory. Render the four supported landscape sizes with normal/enlarged text, sparse/dense rosters, long names, shared-class identity, responsive columns, focus/selection and repeated opens. Desktop/synthetic checks do not establish physical-device acceptance, authored-avatar assets or game balance.
