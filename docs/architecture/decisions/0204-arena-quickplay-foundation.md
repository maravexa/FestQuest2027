# ADR 0204: Arena Quick Play foundation

Status: accepted

## Decision

Arena opts into a small shared menu shell with bounded width, scrolling content and
an always-reachable action row. Existing MenuStyle, MenuActionButton, ProfileBar
and UITextStandard retain styling and text ownership. Hosts own navigation, data,
validation and focus; this does not migrate other games or adopt the reference
UI density policy.

Arena admits an owned S25 operative before creating a run receipt. Map-authored
starting pickups use existing card-derived ability weapons. Deathmatch remains
10 kills / five minutes, with existing profile-owned settlement. Nonstandard modes
and maps remain practice. Presentation consumes resolved shot/hit/pickup events;
AudioMgr owns playback and shared 3D palette effects own cosmetics. Presentation
must not delay hitscan, change score or consume combat RNG.

## Verification

The isolated Arena Quick Play fixture enters through the production menu, collects
an Area3D pickup and fires through player input to the normal victory threshold.
Controlled scenario setup and synthetic input are disclosed separately from
ordinary play and physical Android/controller acceptance. Shared consumers retain
their existing contracts under ADR 0109 and ADR 0165.
