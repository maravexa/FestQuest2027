# ADR 0064: Particle shape and motion templates

Status: accepted

Date: 2026-10-09

## Context

The shared particle preset initially described only glowing particles emitted across a rectangle.
That was enough for Iconic Elements quanta generation, but effect authoring also needs compact spell
balls and directional attacks. Naming rectangular glow presets as balls or bolts would not provide
authors with a truthful preview or reusable runtime configuration.

## Decision

`ParticlePreset` stores an emission shape (rectangle, circle or point), a generated texture shape
(glow, flame, spark or frost), and radial, tangential, damping and orbital motion ranges. The shared
Particle Editor exposes those values directly. Existing resources default to the original rectangle
and glow behavior.

The shipped catalogue includes Iconic Elements starting templates for flame, spark and frost effects
in scatter, spell-ball and directional forms. The spark directional template uses tangential motion
for an arcing lightning bolt; the flame directional template remains a straight beam. These are
authoring baselines rather than final presentation contracts, and may be tuned or shadowed through
the existing context-local mod preset workflow.

## Consequences

- Authors can tune the requested effect silhouette without presenter-specific particle constants.
- Procedural textures keep the templates self-contained and export-safe.
- A single `CPUParticles2D` preset can suggest an arc but does not create a connected, branching
  lightning stroke; effects needing that silhouette still require presenter-level orchestration.

## Related implementation and knowledge

- Code/data: `shared/types/particle_preset.gd`, `shared/ui/particle_editor/particle_editor.gd`,
  `shared/data/particles/iconic_elements_*.tres`
- Extends: ADR 0058
