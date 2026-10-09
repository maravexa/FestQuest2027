# ADR 0085: Human opening hands and RAISE_DEAD eligibility

Status: accepted

Date: 2026-10-09

## Decision

Human seats retain their opening hands automatically. Interactive human mulligan is not pending
implementation; AI mulligan and tutorial deck ordering retain their existing contracts.

RAISE_DEAD offers both Minions and Icons from either graveyard. This supersedes the preserved
Minion-only picker discrepancy in [ADR 0079](0079-tcg-graveyard-action-wire-verbs.md).
The existing authoritative price, creature eligibility, Undead resurrection, and class placement
remain unchanged: Minions require a front slot and Icons require a back slot on the acting side.
Picker entries and graveyard highlights use the same affordability and placement predicates as
authoritative admission. A full front row must not hide an eligible Icon, and one empty graveyard
must not suppress a valid choice in the other.

## Consequences

Local and guest pickers expose the same rules already supported by the engine. Exact runtime
identities and stale-choice rejection remain mandatory. Existing card IDs, authored ability names,
the `conjure_minion` wire verb, and save formats remain compatible.

Device/export and physical multiplayer acceptance targets are deferred separately; automated
contract checks do not establish that acceptance.
