# ADR 0212: Arena sky, combat and shared HUD identity

- Status: Accepted
- Date: 2026-11-17

## Context

Mara approved visible blue daylight/clouds and celestial bodies, simpler coliseum
portals, synchronized cutlass combat, measured controller refinements and consistent
square profile/name presentation in Arena and Brawl. Menu/reward work is independent.

## Decision

Arena owns its cheap sky shader, pausable animation clock and aligned dawn/noon/dusk
orbit. The shared lighting profile retains the legacy orbit by default for overworld
callers. The octagon, retaining collision, gates, spawns and navigation remain owned
by the [coliseum contract](../../games/icon-arena/coliseum.md).

Arena attacks own startup/active/recovery time and use the existing cutlass assembly
and logical sword clips. The world remains authoritative for damage/scoring. Card
stats, ammo, range, fire cadence and movement parameters remain the balance source.
Pending contact cancels on swap, roll, death and match end; pause freezes time.

A passive shared portrait/name presenter owns square cropping and wrapping text;
its descriptor distinguishes account identity from operative/fighter identity. Arena
and the local Brawl player use ProfileMgr; opponents retain fighter identity. TCG's
interactive battle square remains its own adapter and reference, not a HUD dependency.

Optional Black Sun is an authored false-infrared art experiment. Reviewed material
classes receive local reversible variants, preserving texture/normal/roughness and
lighting. Semantic HUD/pickup/impact colours remain intact. Unknown custom materials
keep their original appearance. No spectral reflectance is inferred from RGB, no
second scene render or per-object light is introduced, and normal skies stay default.

## Consequences

Performance comparisons and simulated controls are desktop source evidence. Physical
Android/controller, thermal endurance and exported runtimes require separate acceptance.
