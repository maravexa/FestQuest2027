# ADR 0058: Shared particle presets and live editor

Status: accepted

Date: 2026-10-09

## Context

Icons TCG and alternate card rulesets need to tune effects against their actual
card surfaces. Particle constants embedded in presenter scripts cannot be
previewed independently, browsed, copied between effects or safely authored for
the appropriate core/mod destination.

## Decision

Reusable 2D particle configurations are `ParticlePreset` resources. The shared
Particle Editor loads these resources, applies every change to a live emitter,
and can layer a card supplied by its host beneath that emitter. The preview starts
centered and pans as one canvas so the subject and emitter retain their alignment.
It exposes the twelve Original element colors as full-saturation particle shortcuts
alongside a free color picker and a rainbow palette.

The shared pause menu's Dev Settings page opens the editor. A host supplies an
explicit context, card definitions and optional card-tile factory. Icons TCG
uses its registered core catalogue and Save to Core; Iconic Elements supplies
presentation-only definitions and its tile factory and uses Save to Mod. Core
presets live under `res://shared/data/particles/`. Context-local mod presets live
under `user://mods/particles/<context>/` and shadow a core preset with the same
ID at runtime.

Particle presenters load named presets through `ParticlePresetLibrary` rather
than duplicating tunable constants. Effect-specific orchestration—targets,
clipping, labels, cover wipes and dynamic palette selection—remains with the
presenter.

## Consequences

- Count, lifetime, burst timing, emission bounds, motion, scale, texture glow,
  fades, blend, brightness, opacity and palettes are editable in real time.
- The preset browser edits shipped and context-local definitions through one
  format; a mod override can tune an existing effect without changing core.
- Hosts retain ownership of card catalogues and rendering. Original cards remain
  outside the core `CardDatabase`.
- Save to Core remains gated by `BuildProfile.allow_save_to_core()`.

## Related implementation and knowledge

- Code/configuration: `shared/types/particle_preset.gd`,
  `shared/util/particle_preset_library.gd`,
  `shared/ui/particle_editor/particle_editor.gd`, `shared/ui/pause_overlay.gd`
- Documentation: `docs/games/icons-tcg/decks-editors-and-history.md`,
  `docs/games/icons-tcg/presentation-and-input.md`
- Supersedes/superseded by: none
