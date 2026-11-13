# 0195: Empire save handoff performance

Status: Accepted (2026-11-13).

[ADR 0193](0193-empire-authoritative-world-foundation.md) retains completed-tick
world recovery and fresh content admission. Profiling its six-faction Verdant
world at `07a70b5c` measured 268 ms for coordinator capture/content admission and
106 ms for the generic async writer's main-thread submission. Most identity work
was repeated Resource reflection (145 ms for cards, 28 ms for factions), followed
by JSON construction. Moving only writer copying off main still left an actual
174 ms autosave callback. A lower submission number alone is insufficient.

Empire therefore owns adapters around the unchanged codec and shared store:

- A descriptor-only identity cache reads every current definition value and source
  identity. Script object/live-source generations invalidate property descriptors;
  unknown or dynamic Resource layouts use the original codec reflection path.
- An exact-source content packet reads each live definition field once, preserves
  sharing in an internal Resource-index graph, and detaches it with object-disabled
  native bytes. A worker expands the original definition/JSON identity and compares
  it to the frozen launch identity before any Store call. No revision-only or
  unchanged-object shortcut replaces mutable-value reads.
- An exact-source world packet calls the original codec through a separate,
  never-mounted view with an empty resource roster. It synchronously borrows the
  live read-only world references, never changing real arrays, flags, tick or RNG.
  Resource metadata uses detached exact-byte invalidation; amount/knowledge are
  read fresh. The worker reconstructs the original full persisted graph and rejects
  missing core/row shapes before publication. Codec field constants remain owners.
- The EI writer inherits the shared writer registry, busy state, profile-deletion
  drain, close/predelete join and synchronous fallback. Only detached bytes and a
  copied bounded context enter its retained job. The ordinary Store still performs
  full plain-data/size/depth admission, CAS, checksums and atomic generations.
  Queue acceptance remains distinct from durable completion.

Packet adapters require exact `07a70b5c` codec/world/definition source hashes,
production script identities and known layouts; unknown subclasses or changed
schemas fall back. Nonempty live source is always checked, including in-memory
edits/reloads. Empty compiled source is admitted only outside editor/source runtime
with a validated packaged manifest containing the exact owner hashes, and runtime
path/layout/dynamic-property guards. Native packets are private ephemeral handoffs,
never an on-disk format or external plugin/wire API.

All 31 rules/source identity owners, RecoveryBuildIdentity, ActiveSessionStore and
the shared writer remain byte-identical to `07a70b5c`. There is no new compatibility
mapping, rules bump or persisted schema. Fresh processes prove an original 07a save
can resume and be packet-written, and an exact copy of the original 07a coordinator
accepts/restores that new record. Same-world packet/canonical comparisons remain
strict over every field, including all float64 bits, yaw, tick and RNG.

The longer cross-restoration continuation check exposed an existing codec-facing
limit, independently reproduced without packets/writers: unit ID 1875's decorative
`look_at` yaw becomes `00000060f2e8c13f` rather than `00000080f2e8c13f` on the next
step, while restored checkpoint state itself is exact. Unit yaw is not read by
simulation authority. Only `units[*].yaw` is excluded from that cross-reconstruction
next-outcome comparison; there is no generic epsilon or mask over other fields.
The original failed whole-graph evidence is retained. This performance change
preserves that existing behavior instead of changing hashed simulation owners.

The 1,800-tick cadence, explicit latest-state pause/focus/profile/terminal barriers,
frozen receipts and unsupported-file preservation remain unchanged. Final measured
callback/worker/barrier costs and remaining material desktop stalls are recorded in
[Empire verification](../../games/empire-icon/verification.md). This bounded change
does not claim a frame-budget or mobile performance pass; further identity/native
serialization design requires separate work and evidence.
