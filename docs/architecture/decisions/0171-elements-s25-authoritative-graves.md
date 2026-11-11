# ADR 0171: Authoritative S25 graves and exact resurrection choices

Status: accepted for gated development; player S25 remains unavailable

Date: 2026-11-10

## Context

[ADR0170](0170-elements-s25-stateful-spells.md) provides 42 development spell
programs. Regrowth and Necromancy need actual ordered grave membership, exact
identity and ownership, fresh printed state, class placement and readiness. Native
props retained after removal are not proof that a card belongs to a graveyard.

## Decision

The native S25 state owns an ordered UID ledger populated at actual completed
creature deaths, field destruction, hand discards and consumed spells. Predeath
vetoes, live/deck cards, repeated removals and arbitrary orphan props cannot create
eligible corpses. The ledger is copy-on-write and hashed with the other S25 state. An incarnation
token distinguishes successive lives of the same UID. Captured effect targets
and recurring pulses bind that token, so a death/revival cannot redirect an old
effect into the newly raised body.
Default Original does not populate it or add fields to its responses.

The internal source ledger becomes version 3, adding exact source rarity to the
version-2 traits. This supersedes ADR0170's internal ledger format only; the sealed
season declaration and development catalogue remain separate contracts. Godot
checks all 197 source traits against the actual CardDatabase. Source metadata
controls class/rarity eligibility; the mixed test pool explicitly adapts ordinary
Original non-token rarity 1/2 creatures as common minion fixtures.

- Regrowth targets one exact creature UID in its caster's own grave. A stale,
  enemy, non-creature or blocked-row target is rejected before payment or state
  mutation. Revive the same UID, reset printed/runtime state and force Living as
  its authored description requests.
- Source Regrowth currently clears the life override and restores the definition's
  life type. For a printed Undead body this conflicts with its authored Living
  description. The native Living outcome is explicit; no TCG production replay
  rule is changed as a side effect. Full printed-Undead cross-engine conformance
  awaits the remaining creature conversion.
- Necromancy admits Common Minions from either grave, transfers their ownership
  and raises them as Undead. Without a selection it follows the source automatic
  strongest-first policy, including opposing-grave/oldest tie order. Native body
  value includes printed attack/HP and source defense.
- The native action may supply `grave_choices`, an ordered array of exact UIDs.
  Validate the whole list, class/rarity, membership, duplicates and available space
  before mutation. An explicit subset raises only that subset; an empty list is
  distinct from omitted automatic selection. Rejected requests preserve revision,
  state and RNG. The completed action retains its choices in `last_move`.
- The native board adaptation reserves its center seven cells for raised Minions
  and outer sixteen for raised Icons. It does not claim the TCG's nine/four cell
  geometry. Full class-aware normal spawning is still part of creature conversion.
- A raised body remains sleeping through the opponent's turn, cannot activate,
  and cannot be targeted by enemy single/area effects. Allies may support it. It
  wakes at its next owner turn, rather than at its first outgoing END. Freeze is
  a separate readiness gate. Target eligibility is captured before resolving an
  area spell; deaths/replacements never redirect its remaining effects.
- Recall clears resurrection readiness and transient state while preserving the
  exact returned UID. Gear return/drop behavior still depends on the unfinished
  attachment implementation.

Native snapshots expose development graves, sleeping state and legal corpse UIDs.
AI scanning uses the same legal target policy and explicitly enumerates grave
candidates. The developer-only `s25_destroy` sandbox operation creates a real
native destruction boundary; ordinary sandbox unlinking is not a grave action.

## Delivery and remaining boundary

This slice authors 44 of 197 cards, all Specials. Four dependent Specials, all
45 Gear and all 104 creatures remain. It is not complete interaction coverage.
Player pickers, command/recovery transport of choice arrays, LAN, progression and
sealed season admission remain unfinished. The direct native API is a development
boundary; exposing the last-move field alone does not establish portable recovery.

Readiness remains false and development artifacts remain excluded from releases.
Installed Original libraries, profiles, recovery bindings and earlier releases
stay intact; no hash alias or automatic cross-binary migration is added.

See [the active plan](../../plans/mini-game-foundation-refactor.md) and
[the grave slice evidence](../../audit/2026-11-10-elements-s25-graves.md).
