# ADR 0082: TCG LAN required capabilities

Status: accepted

Date: 2026-10-09

## Context

The standard LAN protocol retained its version while adding host-authoritative action families.
Build-version consent could therefore connect peers that shared RPC signatures but could not offer
the same legal human actions. A user override cannot manufacture missing gameplay code.

## Decision

Standard Icons & Minions peers advertise a bounded string capability list in discovery,
registration, roster, and match/tournament launch configuration. The required identifiers are:

- `icons_tcg.graveyard_actions.v1`
- `icons_tcg.raise_icons.v1`
- `icons_tcg.specialized_actions.v1`
- `icons_tcg.regrowth_exact.v1`

Missing, malformed, or incomplete declarations fail closed before build-version consent and are
rechecked at lobby receipt and launch. There is no user override for a required capability.
Unknown well-formed identifiers are additive and tolerated; they do not satisfy a missing known
requirement. Browser preflight uses the same validator as registration and launch.

Alternate native rulesets do not inherit standard TCG requirements. They continue to require an
exact mod id/version and may define their own compatibility contract.

## Consequences

Old standard peers that omit these capabilities can no longer join a current standard LAN match,
even when their general build mismatch would previously have been accepted. Platform labels and
build-version consent remain separate concerns. The general protocol number and RPC signatures do
not change.

This decision supersedes the permissive cross-build compatibility conclusions for the affected
actions in [ADR 0079](0079-tcg-graveyard-action-wire-verbs.md) and
[ADR 0081](0081-tcg-specialized-action-wire-verbs.md).

## Related

- [TCG networking](../../games/icons-tcg/networking.md)
