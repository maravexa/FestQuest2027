# ADR 0068: Authored ability tracer, impact and sound presentation

Status: accepted

Date: 2026-10-09

## Context

Ability authoring previously chose only a procedural projectile silhouette and scale. Runtime damage
tracers could not use the shared particle catalogue, impacts were a fixed drawing, and sound was
derived entirely from the element. Iconic Elements likewise used one bolt and generic magic or
physical sounds for every card despite having element-specific particle presets.

## Decision

An ability may independently author a tracer particle preset, an impact particle preset and a sound
effect ID. Empty tracer and sound values preserve the classic tracer and automatic sound. An empty
impact chooses the current element's shipped impact preset. `__none__` explicitly suppresses the
corresponding visual or sound. Missing referenced presets or sounds fall back safely instead of
changing match rules or hiding the classic tracer.

The shared attack overlay owns bounded `ParticlePathEffect2D` helpers. It fits point/beam presets to
the source-target path, moves other presets along the path, bursts impact presets at arrival, and
cleans every helper up with the existing tracer lifetime. These fields are presentation-only and do
not enter damage, targeting, AI or economy calculations.

Icons TCG stores the IDs on `CardAbility` and in custom-card JSON. Iconic Elements stores the same
three fields in its validated profile overrides, sends them in the host-authoritative catalogue, and
adds a public source card ID only to already-visible presentation events. Cloaked events retain the
existing redaction boundary.

## Consequences

- Card editors can combine a lightning beam or bolt tracer with spark impacts, fire/frost impacts,
  or any custom pairing from the shared catalogue, and preview registered sounds while selecting.
- Existing content remains visually compatible: an unset tracer is the classic tracer, while an
  unset impact gains the element default.
- LAN peers must use the same presentation schema; Iconic Elements advances its presentation
  ruleset suffix.
- Custom IDs remain bounded and validated, and profile-local filesystem paths never cross the wire.

## Related implementation and knowledge

- Code/configuration: `shared/types/card_ability.gd`, `shared/ui/attack_arrows_overlay.gd`,
  `shared/vfx/particle_path_effect_2d.gd`, `icons_tcg/scripts/card_editor_controller.gd`,
  `mods/iconic_elements/scripts/card_settings_editor.gd`
- Documentation: `docs/games/icons-tcg/decks-editors-and-history.md`,
  `mods/iconic_elements/README.md`
- Extends: ADR 0031, ADR 0058 and ADR 0067
