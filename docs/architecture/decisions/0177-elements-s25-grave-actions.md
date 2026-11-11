# ADR 0177: Authoritative S25 grave activations

Status: Accepted. Date: 2026-11-11.

## Context

Restless Bones and Recycle require explicit grave actions, not automatic death
payouts or ordinary attacks against live bodies. They share existing authoritative
graves, incarnation, placement, payment and combat-budget contracts.

## Decision

Append native actions `restless` (opcode 10, source UID) and `recycle` (opcode 11,
actor and target UIDs). Preserve Original 0–6 and existing S25 7–9. Only active
S25 matches admit either action. Validate phase/turn, exact live/grave membership,
ownership, class, keyword, space/funds and action availability before mutation.
Neither command accepts a script, effect program or a substitute target.

Restless Bones is a paid PLAY activation of an owned MINION corpse carrying its
intrinsic passive, never an automatic death/upkeep replacement. Pay its normal
native spawn price plus one as faction quanta, then use the shared fresh-body
raise transaction: same UID, printed life/stats, new incarnation, correct class
row and one owner turn of sleep. It consumes no other creature's combat action.
No current card grants the later Recruit Skeleton discount; that source keyword
remains unadmitted until its captured pricing rule is implemented and tested.

Recycle is an available creature's combat action, including when printed as a
passive. Pull exactly the chosen GEAR UID from either grave into the actor's hand,
homing ownership and resetting transient state. Reject a full hand rather than
discarding or consuming the choice. Live/worn/deck/hand/orphan/stale/non-Gear
objects cannot qualify. Spend exactly one existing combat action, share the
manual/automatic ledger, and charge no spawn quanta. No automatic random fallback
is added to the explicit-choice protocol.

`s25_grave_actions` is a pure legal-action query: active side, revision/hash,
Restless quotes with cost/element, and exact actor/gear Recycle pairs. It changes
no state, observations, revision or RNG. Wrong-mode calls reject without mutation.
These remain gated native APIs; production player pickers and portable transport
are separate work.

## Verification

Tests cover all three Skeleton returns, both grave owners, exact UID/reset/sleep,
non-automatic behavior, no partial payment/spend, full rows/hands, invalid/live/
worn/stale/incorrect-class targets, inactive actors, COW/observation/RNG parity,
pure quotes and explicit wire goldens. Normal-play command traces reach discards,
funding, sleep and grave activations without sandbox state injection, then replay
to the same native state. Actual source grave resolvers compare body/reset/cost
and chosen Gear ownership. See [evidence](../../audit/2026-11-11-elements-s25-grave-actions.md).
Original installed artifacts, data and recovery bindings stay unchanged. Source
TCG handlers/resources are untouched; partial S25 remains unavailable to players.
