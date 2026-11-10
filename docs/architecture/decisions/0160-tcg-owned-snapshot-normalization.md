# ADR 0160: TCG owned snapshot normalization and exact compatibility

Status: superseded before integration by [ADR 0161](0161-tcg-fused-canonical-verification.md); exact compatibility policy retained

Date: 2026-11-09

## Context

The committed `4def3d48` three-run UI baseline spends a median 402.536 ms in
turn-33 journal callbacks, 169.639 ms in cumulative autosave main-thread work
and 329.593 ms awaiting the autosave queue. These are distinct scopes. Repeated
fresh history capture remains required by ADRs 0148–0150. A newly captured private
verifier snapshot is deep-copied again solely to normalize observational timestamps
and integral floats before JSON/digest generation.

## Decision

Normalize that newly owned verifier after-image in place after exact live/replay
comparison succeeds. Only the private result of the journal's fresh codec capture
qualifies. Never normalize caller snapshots, live event objects, prior accepted
state or exported data in place. Codec encoding already detaches every container;
the normalized result remains private and becomes the accepted rollback state only
after the complete command, digest and size checks succeed. A rejected command
still discards the speculative verifier without publishing any state or tape.

Skip the known fixed string prefix while normalizing private codec event rows;
count its sixteen scalar values against the same shared structural budget. Walk
all nested data and non-event fields, preserve exact finite-float normalization
and reject excessive depth/budget. Generic public snapshot copying continues to
validate every prefix type. Its fast path may count a valid prefix in bulk and
use a shallow row copy, retaining exact failure/budget behavior at the limit.

This is neither immutable live history nor an event-count/revision cache. Every
live and detached verifier history is still freshly encoded and compared. No
gameplay objects are handed to workers. Wire versions, event order, RNG order,
snapshot fallback and lifecycle capture requirements do not change.

After exact fresh continuity proof, rollover may retain the private accepted
after-image's canonical graph instead of copying the caller's graph. Shallow-copy
the root and every event row and take only the freshly validated timestamp strings
from the caller; retain all other private immutable containers. This preserves
persisted observational timestamps as well as authoritative data. Future captures
allocate new graphs and replace the accepted reference; they never mutate an old
accepted graph that a baseline retains. Export still detaches every returned graph.

Track actual container depth during owned normalization. A private after-image's
native-copy safety proof can be reused for this rollover because replacing only
row containers and scalar timestamps cannot increase its container depth. Install
the accepted state/proof only after all command checks pass. Begin and resume also
establish that invariant; failed speculative work cannot update it. JSON caching
still belongs only to the installed segment baseline, and its fresh construction
cost is measured at rollover. No private after-image JSON cache is introduced.

## Save compatibility

Recovery identity currently hashes persistence implementation source as well as
rules. Format parity alone would therefore reject the baseline's existing saves.
For this verified equivalent implementation, a TCG-only installed Resource binds
the exact complete new source identity to the baseline compatible rules identity.
The mapping applies only when the installed aggregate fingerprint matches exactly;
any further rules/source change receives its own identity and cannot inherit this
exception automatically. Map shape, digest grammar, checksum and duplicate keys
are checked; malformed policy fails closed. The policy is trusted installed
product data, never a resource/path supplied by a saved game.

Keep actual source provenance unchanged in RecoveryBuildIdentity and its export
manifest. The compatibility policy is a preloaded `.tres` dependency, so normal
resource export includes it. It is deliberately not part of its own aggregate
anchor (which would require a self-referential hash); its checksum detects damage,
not hostile replacement of an installed product. The exact implementation anchor
still covers the policy resolver and every existing rules source. This exception
does not change engine/build/content/card/version checks, accept a broad version
range, migrate inputs, or authorize other rules identity aliases.

Use the compatible identity for new captures too, retaining existing journal
digests and allowing unchanged baseline readers to verify equivalent new tapes.
Test baseline-written durable journals with the new reader and new-written tapes
with the baseline reader, exact next outcomes, malformed/unknown policy, changed
rules/content and all ordinary rejection/preservation behavior.

## Acceptance

Require independent generic canonicalization/digest parity, deep/budget boundaries,
close floats and signed integers, caller/live/export isolation, edits to older
events and nested data, rollback after failed verification, 32/33 rebasing and
fresh-process recovery. Retain comparable repeated UI samples and cumulative
autosave accounting. Report initialization, main-thread windows, worker elapsed,
queue waits and explicit barriers separately. No physical Android, arbitrary-mode,
export/device or completed performance/core gate follows from desktop results.
