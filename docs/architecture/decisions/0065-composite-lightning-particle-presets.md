# ADR 0065: Composite lightning particle presets

Status: accepted

Date: 2026-10-09

## Context

Tangential acceleration bends independent particles but still reads as a spray of dots. Iconic
Elements spark attacks require a coherent yellow lightning stroke that arcs, dances and forks while
retaining a small amount of spark fallout.

## Decision

`ParticlePreset` may select an animated lightning companion visual and stores its length, core width,
segment count, jitter, arc, branch count and refresh rate. The Particle Editor previews and tunes the
companion together with the underlying `CPUParticles2D`. The Iconic Elements arcing-bolt template uses
one layered yellow procedural stroke and only a bounded low count of secondary spark particles. All shipped spark
templates use a yellow base palette.

Presenters that use a composite preset instantiate its companion through
`ParticlePreset.make_companion()` and restart it with the particle burst. Existing particle-only
presets return no companion and retain their current behavior.

## Consequences

- Lightning reads as a continuous attack rather than a cloud of points.
- The procedural stroke remains texture-free, export-safe and live-tunable.
- Presenter orchestration owns placement and lifetime, as it does for other effect-specific layers.

## Related implementation and knowledge

- Code/data: `shared/types/particle_preset.gd`,
  `shared/ui/particle_editor/particle_lightning_2d.gd`,
  `shared/data/particles/iconic_elements_spark_*.tres`
- Supersedes: ADR 0064's directional spark implementation; its general shape and motion decision
  remains accepted.
