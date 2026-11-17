# ADR 0209: Arena operative avatar adapter

- Status: Accepted
- Date: 2026-11-17

## Context

Most S25 operatives reference the two stock Universal Base Superhero scenes. The
current overworld uses body_v1, while named character cards already use its
PlayerAvatar pipeline. Replacing every operative with the player's selected avatar
would discard authored identities and leak personal appearance into opponents.

## Decision

UnitModelFactory exposes an optional Arena builder supplied by PlayerAvatar through
the existing injected-builder boundary. Only Arena opts into this entry point.
Explicit model_character_id mappings win; custom scenes retain their own route.
The two legacy stock scene paths migrate to body_v1 using deterministic male/female
body presets, the existing tunic/leggings/boots and the attack element's clothing
palette. These are generic stock replacements, not reconstructions of card artwork.
The card's id, name, artwork, stats, collider and abilities remain authoritative.
No stock replacement reads the selected avatar or its saved cosmetics.

HumanoidAnimator.attach is idempotent for an already assembled model. The visual
builder returns that animator and named skeleton mounts. Arena mounts held/holstered
weapons to RightHand/Back and uses crouch animation when present. Primitive fallbacks
retain their fixed mounts and squash. Detached construction computes mount orientation
from the local ancestor chain, avoiding invalid scene-global transforms.

## Consequences

Brawl, Empire and other UnitModelFactory consumers retain their model selection.
Named custom characters remain independent. Missing builders/assets preserve the
existing scene/primitive fallback; they are not evidence of an authored rig passing.
Shared animation and mount changes require both Arena and shared regression checks.
