# ADR 0102: Present authoritative openings before interactive play

Status: accepted

Date: 2026-10-12

## Context

Icons TCG and Iconic Elements both resolve a seeded opening side in their rules engine and render the
shared coin overlay. Iconic Elements treated that overlay as a presentation barrier, while core TCG
started turn one, AI and the LAN clock underneath it. The shared overlay also inferred its semantic
face from English winner copy, and neither ruleset retained a distinct immutable opening side for
late-join presentation.

## Decision

Rules engines remain the sole opening authority. The shared coin control receives an explicit result
identity, two declarative faces and display copy; it never rolls randomness or derives identity from
text. The current Iconic Elements middle-third banner, Living/Undead faces, two-second spin and
one-second result hold are the standard TCG-family presentation preset.

Interactive hosts keep their match in pre-start state until the local opening presentation completes.
Network snapshots carry the immutable opening side separately from the current turn. Every seated
client reports presentation readiness, but cannot choose or alter the outcome; the host starts turn
one only after its own presentation and all connected seats acknowledge. Spectators and late joins
never hold authoritative play. Teardown and cancellation release the local presentation exactly once.

Core TCG preserves the established RNG order (opening choice, player shuffle, opponent shuffle) and
the established engine event order (`match_start`, `coin_flip`, `turn_start`). Iconic Elements stores
the initial side when its native start response is adopted and transports that value unchanged.

## Consequences

Display wording can be localized or customized without changing the visible face. Human input, AI and
turn clocks no longer advance behind an opening banner. LAN startup needs a versioned pre-start field
and explicit readiness policy; spectators and already-started late joins use nonblocking history only.
Headless engine callers retain direct `start_match()` behavior because presentation remains a host
responsibility.

## Related implementation and knowledge

- `shared/ui/coin_flip_overlay.gd`
- `icons_tcg/scripts/card_battle_controller.gd`
- `icons_tcg/scripts/tcg_match_manager.gd`
- `mods/iconic_elements/scripts/match.gd`
- `mods/iconic_elements/scripts/battle_view.gd`
- [TCG presentation and input](../../games/icons-tcg/presentation-and-input.md)
- [Shared mini-game UI](../../systems/shared-mini-game-ui.md)
