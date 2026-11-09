# ADR 0143: Authoritative mini-game sessions

Status: accepted design — implementation and recovery verification in progress

Date: 2026-11-03

## Context

[ADR 0142](0142-minigame-foundation-hardening.md) protects a live card match from
accidental Android Back exit. Its in-memory pause cannot survive process loss.
TCG spectator snapshots omit hidden authoritative state. Elements owns its rules
inside a native engine and must preserve resolved native actions rather than
repeat an AI search during recovery.

[ADR 0109](0109-cross-mini-game-runtime-contracts.md) and existing progression
stores remain authoritative for profile ownership and terminal receipts. Session
recovery must not restore old collection, currency or campaign profile documents.

## Shared storage decision

`ActiveSessionStore.new(profile_id, profile_dir, game_id)` owns the durable storage
boundary. Its operations are `load_session()`,
`commit(session_id, payload, context, expected_revision)` and `retire()`.
The payload is engine-owned; the shared store does not interpret card rules or
serialize UI nodes. Context identifies the compatibility requirements supplied
by the game adapter. Revision checks reject stale writes within the supported
single-process lifecycle.

Two checksummed generation slots preserve the preceding recovery point. The
store validates schema, initiating profile and game identity and bounds documents
to 8 MiB. Writes flush a temporary sibling and rename it atomically. A newest
valid tombstone prevents a retired session from resurfacing through the older
slot. All present committed slots must validate before the latest valid generation
can be selected. Any corrupted, incompatible or foreign slot fails closed and
blocks writes while preserving both slots. Automatically falling back could
resurrect an older active session when an unreadable newer slot was its terminal
tombstone, potentially repeating settlement. Repair therefore requires an explicit
future workflow; no automatic corruption recovery is claimed (`recovered` remains
false). Orphan temporary files are ignored because they were never committed.

This is not a power-loss/fsync guarantee or a multi-process writer protocol.
Storage errors reach the caller; success must not be inferred from an in-memory
capture alone. Tests use disposable profiles only.

## Rules-engine adapters

The first TCG checkpoint format targets local human PLAY checkpoints, with the
initial recovery UI limited to Quick Play. Capture includes authoritative runtime
state, including hidden zones and owned RNG; 64-bit RNG values use strings to
avoid JSON numeric precision loss. The prior committed checkpoint remains the
recovery point while AI work progresses. That boundary deliberately does not
claim recovery of every intervening AI action or every match mode.
Restored TCG play does not reconstruct the prior replay-history prefix.

TCG checkpoint recovery is not command-journal replay. Existing redacted spectator
history retains its separate purpose. Full event notation and arbitrary-position
replay remain follow-up work requiring independent determinism evidence.

Elements records resolved native actions, including actual AI choices, and
replays them into a temporary engine before adopting recovered state. Compatibility
requires exact native/build and catalogue fingerprints. Its current state hash
excludes RNG, so a matching hash alone cannot prove determinism: fixtures must
also compare the next authoritative action and outcome. Re-running AI search
instead of preserving its selected command is not recovery.

The current Elements fingerprint reads source/native inputs that may be unavailable
in stripped exports. New play can explicitly choose **Play Without Recovery** when
that prerequisite is unavailable; existing saved sessions remain preserved. A
portable packaged fingerprint is not implemented and remains an acceptance blocker.
The corresponding exported-build acceptance also covers TCG: its remap fallback
exists, but recovery in stripped exports is not yet verified.

That unsaved fallback admits the custom-currency entry fee and the existing Oracle
pet document together through a ProfileJSON transaction with rollback on
interruption. CurrencyMgr's custom-currency path accepts only existing readable
participant documents with captured before-images; missing documents are rejected.
This prevents partial admission from consuming a pet or charging a fee separately.
Normal recoverable admission instead retains its persisted session and idempotent
receipts. Neither path establishes transactional TCG terminal settlement.

The observed workstation Elements sample contains 65 commands and 12,321 bytes:
export took approximately 2.4 ms and restoration approximately 384 ms. Restoration
is synchronous full replay with cost growing with the journal. This sample is not
an Android latency budget or evidence of bounded long-match work. Incremental
checkpoints and bounded restoration remain an acceptance blocker.

Adapters retain their initiating run identity and handle admission and terminal
settlement conservatively. Reconstruction must not replay external reward grants
or rewind global profile/economy documents. Existing receipt owners remain
responsible for once-only settlement. Multiplayer authority/reconnect are outside
this local recovery contract.

TCG currently retires the durable session before granting terminal rewards. This
prevents recovery from paying the same terminal session again, but does not make
existing stats, currency and reels transactional: a crash after retirement can
lose some or all of the payout. The guarantee is at-most-once execution, not an
atomic or exactly-once reward commit. Transactional settlement is an explicit
acceptance blocker rather than a completed receipt guarantee.

## Lifecycle and acceptance

Capture at safe authoritative boundaries rather than inside a partially resolved
action or presentation animation. Do not rely solely on an exit callback: crashes
and Android termination can omit it. Restore before resuming progression and
suppress presentation/external effects during reconstruction.

Required evidence includes fresh-process recovery against uninterrupted play,
identical next legal actions and outcomes, and interrupted/corrupted, unsupported,
missing-content and foreign-profile cases. Exercise tombstones, revision conflicts,
failures around admission/settlement, corrupt-tombstone rejection and retained
previous checkpoints. Measure
real checkpoint size and synchronous storage work before making performance claims.

Implementation and test results must be recorded separately from this design.
Headless checks do not certify physical Android Back/background/relaunch, power
loss durability or rendered performance. Broader modes, complete card-event replay,
device acceptance and performance budgets remain open. The
[shared-core acceptance gate](../../plans/mini-game-foundation-refactor.md) stays
open, and IconsTD/EmpireIcon implementation stays blocked until it is satisfied.

This extends ADR 0142's persistence follow-up; it does not supersede existing
profile/slot formats or the ruleset-provider boundary in
[ADR 0078](0078-tcg-ruleset-host-providers.md).
