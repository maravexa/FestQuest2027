# ADR 0067: Comprehensive element particle catalogue

Status: accepted

Date: 2026-10-09

## Context

The first particle templates covered quanta plus flame, electricity and frost shapes. Authors still
had to start from an unrelated effect for the other Icons TCG and Iconic Elements elements, and the
shared editor could not express several standard Godot particle patterns such as an orbiting ring,
an implosion, growing smoke or rotating debris.

## Decision

The shipped core catalogue provides one signature template for every gameplay element: ten Icons
TCG elements and Chroma plus the twelve Iconic Elements elements. It also provides common explosion,
smoke, dust, hit, healing, shield, teleport, buff, debuff, rain, snow and magic-cast templates. Names
are prefixed `Core Element`, `Iconic Elements` or `Common` so the single alphabetical browser remains
legible.

`ParticlePreset` adds ring emission, linear acceleration, initial and angular rotation, four lifetime
scale profiles, and procedural smoke, shard, droplet, leaf and streak textures. Ring emission uses a
small deterministic point array and every template stays within the existing CPU-compatible preview
pipeline. These settings follow Godot's documented min/max, lifetime-curve, emission, acceleration
and rotation model. Large runtime systems may convert the authored result to `GPUParticles2D`; the
shared catalogue remains CPU-based for deterministic previews and low-count UI effects.

The accepted Iconic Elements mod overrides for flame, frost, sparks and quanta are promoted into the
matching shipped resources. The duplicate profile-local overrides are removed after promotion, so
the Iconic Elements browser initially contains only core resources.

## Consequences

- Every current element has an intentional visual starting point rather than only a color swap.
- Common combat and environmental effects are available to both the core game and mods.
- Procedural textures remain self-contained and export-safe; detailed flipbook smoke or fire can be
  added later by a runtime presenter without changing the preset catalogue contract.
- The Particle Editor's two panes share available width, and CENTER resolves against the clipped
  preview pane rather than an oversized split allocation.

## Related implementation and knowledge

- Code/data: `shared/types/particle_preset.gd`, `shared/ui/particle_editor/particle_editor.gd`,
  `shared/data/particles/*.tres`
- Godot references: [2D particle systems](https://docs.godotengine.org/en/stable/tutorials/2d/particle_systems_2d.html),
  [process material properties](https://docs.godotengine.org/en/stable/tutorials/3d/particles/process_material_properties.html),
  [official 2D particles demo](https://github.com/godotengine/godot-demo-projects/tree/master/2d/particles)
- Extends: ADR 0064 and ADR 0066
