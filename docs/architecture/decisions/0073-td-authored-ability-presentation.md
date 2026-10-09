# ADR 0073: TD authored ability presentation

Status: accepted

Date: 2026-10-09

## Context

ADR 0068 defines presentation-only tracer, impact and sound IDs on `CardAbility`. IconsTD already
uses card abilities for tower statistics and offers the Particle Editor's `icons_td` context, but
its runtime reduced attacks to the older projectile shape and scale. An edit therefore previewed in
TD without affecting the TD battle.

## Decision

IconsTD carries the active tower ability's tracer, impact and sound IDs on its resolved-hit event.
Specials use their special ability and carry the same metadata through immediate hits, splash and
delayed pulses. Utility Specials without a hit burst their authored impact at the aimed location.
TD's field resolves presets explicitly in the `icons_td` context and retains its shorter tracer
lifetime. Empty, `__none__` and missing-ID behavior remains the ADR 0068 behavior.

The TD adapter copies presentation values only. It does not call the TCG resolver or alter target
selection, fixed-step updates, RNG consumption, damage, cooldowns, economy or result settlement.

## Consequences

- Particle Editor overrides authored for `icons_td` affect production TD attacks.
- Primary, splash, healing and Special outcomes share one presentation payload while TD rules stay
  authoritative.
- Presentation quality may suppress or reduce particles without suppressing combat outcomes,
  floating text or simulation events.

## Related implementation and knowledge

- Code: `icons_td/scripts/render/td_authored_presentation.gd`, `td_field.gd`, `td_engine.gd`,
  `td_special_runtime.gd`, `td_battle_audio_presenter.gd`
- Documentation: `docs/games/icons-td/README.md`, ADR 0059, ADR 0068, ADR 0072
- Extends: ADR 0059 and ADR 0068
