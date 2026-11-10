# ADR 0164: Active local tournament recovery and atomic progression

Status: accepted; bounded source, rendered Linux and stripped Linux package checks verified. Physical Android acceptance remains separate.

Date: 2026-11-10

This supersedes the active local bracket exclusion in ADR 0143 and its refinements
within the supported boundaries below. ADR 0153 remains the owner of legacy
finished-result reward plans; LAN and arbitrary coroutine recovery stay excluded.

## Decision

Persist the local run independently of a suspended scene: stable random run ID,
monotonic revision, frozen entrant decks, exact bracket/RNG, campaign/bounty
context, phase, match ID and deterministic initial match seed/AI mode. The bracket
codec remains the owner of authoritative bracket reconstruction. A new profile-
bound checksummed run document uses ProfileJSON's validated atomic replacement;
malformed/unknown documents are preserved and block new admission.

Keep supported live match checkpoints in the existing two-generation TCG Store.
Tournament launch context binds run/match/session identity and run revision.
Before the first safe human checkpoint, restart recreates only the same seeded
match, not a new opponent, run or reward entitlement. Once a live checkpoint
exists, use its ordinary authoritative codec/journal, exact clocks/RNG and
snapshot fallback. Deck edits do not replace entrants of an existing run.

At terminal capture, clone the durable before-bracket, report the accepted result
once and freeze the after-bracket plus reward plan in the durable terminal match
record before presentation. This is private speculative advancement until durable
capture succeeds. Commit the after-run document, statistics, championship count,
currency, inventory and receipts together through the existing recoverable profile
transaction. Use stable match receipt identity and a transition marker in the run;
retries cannot advance twice or reroll AI/reels. Intermediate results have no
championship payout. Preserve ADR 0153's finished-result guarantees, ten reels,
Exotic guarantee and Losers-bracket policy.

Keep the terminal checkpoint until all spins/progression settle, then retire it.
A crash between participant settlement and retirement reuses the receipt and
checks the transition marker; a later valid run revision must not be overwritten
by an old terminal retry. Explicit forfeit abandons the run with its established
loss policy and no championship payout. Sandbox/ineligible work cannot advance
a qualified bracket or claim rewards. Back from the between-round bracket saves
and leaves the run resumable; explicit abandonment is separate from navigation.

The menu must surface and resume both between-round runs and supported active
matches, block conflicting new admission, preserve damaged files, and keep write
failure/retry actionable. Profile changes invalidate old callbacks. A terminal
result and its before/after run IDs, revision, match and decks must agree before
any profile mutation. Unknown versions or mismatched content fail closed.

## Compatibility and verification

Ordinary match mechanics, checkpoint v3/journal v2/Store v1 and existing profile
keys retain their contracts. The new run document and tournament context are
versioned separately. Tournament terminals use version 2, while existing ordinary
and finished-result terminals retain version 1. Older settlement code must reject
new tournament terminals even outside the menu; old mode validation also rejects
their launch context.
Any source-identity binding for unchanged ordinary recovery must be exact and
verified in both directions; unknown implementations cannot inherit it.

Require 8/16/32 codec parity; initial/between-round and active-match restart;
terminal/intermediate/elimination/championship/forfeit; exact run/match identity,
RNG, next AI results and entrant decks; interrupted/duplicate transactions,
failed writes/retirement, corruption, profile switches and concurrent stale
callbacks. Exercise the real menu/controller, not just an unused codec. Preserve
existing Quick Play, Campaign, tutorial and championship reward checks. Physical
Android follows completion of this batch and is reported separately.
