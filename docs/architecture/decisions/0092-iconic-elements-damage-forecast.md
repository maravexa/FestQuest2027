# ADR 0092: Iconic Elements damage forecast

Status: accepted

Date: 2026-10-11

## Context

The identity HP forecast previously summed only attack-ready creatures, disappeared as soon as the
end-turn presentation began, and could not distinguish printed attack from damage that would reach
the player after Original shield and redirection rules. Reimplementing those rules in UI code would
diverge on probabilistic shields, gravity pull and card-specific reactions.

## Decision

Each yellow identity lane is the raw sum of the opposing side's attack-ready creature and weapon
attack, regardless of the active turn. A parallel orange lane is the player-HP damage produced by
resolving that opposing side's attacks on a clone of the native game. The clone preserves
authoritative state and RNG. Results are cached per side and revision,
included in privacy-filtered LAN views, and retained by the battle presenter from turn commit until
the blocking automatic-attack sequence completes.

Yellow and orange use parallel lanes only when their values differ. Equal raw and delivered values
render as one full-height orange bar because yellow would communicate no additional mitigation.

Cloak continues to hide an opposing field's forecast. A receiver without a native engine uses the
host-resolved forecast from its view; a compatibility fallback may apply visible fixed shield
reduction but does not override a supplied native result.

## Consequences

- Weapons contribute to the raw incoming total.
- The delivered-damage bar agrees with the next committed native resolution, including shield
  reduction, dodges, gravity pull and other prevention, without consuming match RNG.
- Both players' paired bars remain live across turn changes and stable while the attacks they
  describe are animated.
- Forecast data follows existing field privacy instead of becoming a side channel through Cloak.

## Related

- [ADR 0087](0087-iconic-elements-causal-presentation.md)
- [ADR 0089](0089-iconic-elements-presented-turn-boundary.md)
- [ADR 0091](0091-iconic-elements-shield-tracer-causality.md)
