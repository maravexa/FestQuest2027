# ADR 0066: Performant electricity composites

Status: accepted

Date: 2026-10-09

## Context

The first composite lightning preset produced a coherent silhouette, but its mixed-blend custom
drawing looked opaque rather than luminous. Its independent point-source particles still formed a
fan instead of sparking along the bolt. The scatter and ball variants remained ordinary particle
clouds and did not read as electricity.

Godot's current documentation recommends GPU particles for large systems but notes that CPU
particles can suit low-end or GPU-bound cases. `CPUParticles2D` supports emission from an authored
point array. Custom 2D drawing caches commands until `queue_redraw()`, and `draw_polyline()` is more
efficient than issuing separate line calls. Antialiasing adds geometry, so animated electrical
geometry should remain deliberately small.

## Decision

Electricity presets use additive, layered custom polylines for their luminous body and one low-count
`CPUParticles2D` child for circular sparks. The child emits from alternating points on the current
electrical paths rather than from a directional point source. It uses a dedicated circular glow
texture and bounds count, scale and drift so older particle-oriented mod overrides cannot recreate a
fan spray. Geometry is regenerated only at the preset's authored dance rate.

Bolt, scatter and spell-ball modes have distinct path generators. A bolt produces one arcing trunk
and optional forks; scatter produces several short filaments within the emission rectangle; a spell
ball produces radial filaments and a layered electrical boundary. All use the same yellow family and
the same live editor controls.

The Particle Editor places preview on the left and tuning controls on the right. Its preset selector
and Edit action occupy the right side of the title bar; the selector has title-sized yellow text and
a yellow border.

## Consequences

- All three spark shapes read as electrical structures rather than generic particle sprays.
- Spark counts remain low and path redraw work is capped by the authored refresh rate.
- Additive passes produce a local glow without requiring project-wide HDR or environment bloom.
- The existing CPU preset pipeline and low-end compatibility remain intact.

## Related implementation and knowledge

- Code/data: `shared/ui/particle_editor/particle_lightning_2d.gd`,
  `shared/ui/particle_editor/particle_editor.gd`, `shared/data/particles/iconic_elements_spark_*.tres`
- Godot references: [2D particle systems](https://docs.godotengine.org/en/stable/tutorials/2d/particle_systems_2d.html),
  [CPUParticles2D emission points](https://docs.godotengine.org/en/stable/classes/class_cpuparticles2d.html),
  [custom drawing in 2D](https://docs.godotengine.org/en/stable/tutorials/2d/custom_drawing_in_2d.html)
- Extends: ADR 0065
