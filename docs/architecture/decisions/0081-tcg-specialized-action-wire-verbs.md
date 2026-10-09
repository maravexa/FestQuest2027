# ADR 0081: TCG specialized action wire verbs

Status: accepted

Date: 2026-10-09

## Context

The authoritative engine and local battle UI contained LAUNCHER, compatibility Tutelage
`EMPOWER_ICON` handling, and an exact Regrowth graveyard choice. LAN guests could only fall through
to an ordinary attack or, for Regrowth, omit the choice and accept the resolver's legacy fallback.
Index-only or definition-only requests cannot safely identify runtime cards after concurrent state
changes or distinguish duplicate graveyard definitions.

## Decision

Add narrow `launcher` and `empower_icon` action verbs. They carry stable instance IDs for every
actor, sacrifice, and target plus the committed stance. The authenticated peer determines the
acting side. The host resolves the IDs and applies the shared side-explicit admission and commit
paths; malformed, stale, wrong-owner, wrong-turn, and illegal requests reject without mutation.

An exact Regrowth request remains the existing `special` verb and adds `special_inst` and
`regrowth_inst`. The host requires the stable Special instance to remain at the stated hand index,
requires it to be Regrowth, and validates the exact graveyard instance. Omitting both new fields
preserves the older packet's resolver fallback. Supplying either invalid identity rejects rather
than falling back.

Guest staging is display-only. Cancelling or receiving an intervening authoritative snapshot sends
nothing and mutates no local match engine. These fields and verbs are additive; older peers cannot
provide full interaction parity even when the general build compatibility flow permits a match.

`AMPLIFY` remains the authored passive Scholar aura multiplier. The targeted action is named for its
actual `EMPOWER_ICON` ability; this protocol does not turn passive AMPLIFY into an activated action.
No shipped card currently carries EMPOWER_ICON; its tests exercise compatible synthetic content.
Interactive mulligan remains outside this decision.

## Consequences

Both LAN seats can complete the specialized actions with stable runtime identity and host-side
revalidation. Existing verbs, enum values, save identities, snapshot identities, RNG ordering, and
legacy Regrowth omission behavior remain compatible.

## Related

- [TCG networking](../../games/icons-tcg/networking.md)
- [Graveyard action verbs](0079-tcg-graveyard-action-wire-verbs.md)
