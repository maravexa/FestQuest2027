# ADR 0205: Empire explicit-save cache ownership

Status: accepted

Date: 2026-11-16

## Context

Empire used separate Store instances for automatic worker saves and explicit
main-thread checkpoints. After automatic saves, the explicit Store lacked the
worker's validated generation cache and repeated JSON parsing, plain-data
validation and checksum encoding for unchanged disk bytes. Two alternating source
runs measured 432–487 ms in this read/validation phase alone.

## Decision

Extend [ADR 0195](0195-empire-save-handoff-performance.md) with a single owning
Empire writer for explicit checkpoint commits as well as detached automatic jobs.
The coordinator drains and consumes any pending worker before requesting a
synchronous commit through that writer. The writer refuses explicit commits while
busy, including a joined worker whose durable result has not been consumed.
The shared Store and generic async writer remain unchanged.

This is serial ownership of a validated cache, not concurrent cache sharing.
No cached graph is returned to a caller. Every commit still reads and hashes both
on-disk generations, so changed bytes trigger full validation; missing/corrupt
files, stale revisions, retirement, identity/size/depth limits, normalization,
mutable content admission and atomic replacement retain their existing checks.
Initial saves have no warm-cache advantage. Terminal preparation and retirement
keep their existing paths.

## Consequences

Two alternating baseline/candidate pairs on pinned Godot 4.7.2 reduced the observed
latest-state barrier from 801/916 ms to 411/410 ms; read/validation became 17/16 ms.
The barrier remains synchronous and material. These are source measurements under
uncontrolled host load, not Android/frame-budget or compiled-product acceptance.
The persisted JSON schema, gameplay identity and recovery format do not change.

The owned-writer fixture checks worker-to-explicit transitions, no-op byte/revision
preservation, same-length corruption after cache warming, independent generation
advancement and stale CAS, external retirement, and running/joined-but-unconsumed
worker refusal. Source session/restart and failed-settlement recovery remain
required. The separate threaded-menu diagnostic is not changed.

## Related implementation and knowledge

- [Empire writer](../../../empire_icon/scripts/persistence/ei_owned_session_writer.gd)
- [Coordinator](../../../empire_icon/scripts/persistence/ei_session_coordinator.gd)
- [Verification](../../games/empire-icon/verification.md)
