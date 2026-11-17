# ADR 0208: Scene-owned day/night lighting

- Status: Accepted
- Date: 2026-11-17

## Context

Arena runs inside an independent SubViewport while the overworld may remain mounted.
The overworld cycle mixes lighting with global map, clock, zone and video policy.
Reusing that controller in Arena would let global groups and settings cross worlds.

## Decision

`shared/3d/day_night_lighting.gd` receives explicit directional-light and environment
references, normalized time, a phase profile and quality options. It owns no global
clock, groups or settings. Each world owns separate sky, material and environment
resources. The shared sky shader lives beside it; the former path includes the same shared implementation for
external-map compatibility. Rendering equations and phase values remain unchanged.

The overworld DayNightCycle retains its public clock, signals, map routing, interior
policy and eased zone fog. Arena advances its own 600-second clock under its pausable
world, starting at 0.3. MiniGameRendererSettings remains Arena's quality authority;
the cycle reads the same per-game fog/glow choices and cannot re-enable them.

## Consequences

Lighting may be exercised against two worlds without mounting a global controller.
Overworld time/save/interior behavior remains with its existing owner. Changes to the
phase defaults or sun trajectory need their own behavior evidence.
