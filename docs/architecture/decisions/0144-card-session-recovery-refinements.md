# ADR 0144: Card-session recovery refinements

Status: accepted — bounded implementation verified; full acceptance remains open

Date: 2026-11-03

## Context and scope

[ADR 0143](0143-authoritative-mini-game-sessions.md) established guarded local
session storage and bounded card-game recovery. Its first implementation left
Quick Play terminal settlement nontransactional, stripped-build compatibility
unverified, and checkpoint storage costs unnecessarily repeated. This decision
refines those seams without rewriting the earlier decision or claiming full
mini-game acceptance. The core gate and downstream implementation blockers remain
open.

## Store work and compatibility

Keep schema 1 and its two-generation, checksummed, fail-closed storage contract.
A commit validates existing generations once, verifies exact staged replacement
bytes once, then returns a detached verified record after successful atomic rename
instead of rereading both committed slots. Parsed JSON is canonically serialized directly
for checksum verification, eliminating an unnecessary serialize/parse/serialize
cycle while preserving the exact numeric JSON rules.

A semantic no-op commit may avoid rewriting only after revision and identity
validation succeeds. Fresh reads always reread committed bytes. A raw-byte SHA
cache may reuse previously validated parsed state only for identical bytes; there
is no mtime-based cache. Returned data is detached so caller mutation cannot alter
cached validation state. Corrupt slots, incompatible identities and revision
conflicts retain their original rejection/preservation semantics.

The measured pre-optimization 168,551-byte TCG sample took about 389 ms mean and
458 ms maximum per commit on the workstation. The same 168,551-byte payload with
12 unique commits after optimization measured 83.301 ms mean, 85.421 ms p50 and
87.535 ms maximum, versus 389.093/406.461/458.053 ms respectively before the change.
That is approximately a 79% reduction in mean storage cost, but an 83 ms
synchronous desktop operation still leaves the performance gate open. This reduces
bounded per-action overhead; it does not implement incremental Elements journal
checkpoints, asynchronous restoration or a long-match/device performance budget.

## Quick Play terminal settlement

Persist a terminal codec snapshot and frozen outcome, stats and reward in the
active session before paying out. A session-seeded deterministic reward is frozen
once. Use the existing `CurrencyMgr.apply_profile_transaction` journal to commit
`stats.json`, `currency.json` and a `tcg_settlements.json` receipt together.

On retry or restart, recover the existing ProfileJSON journal first. A matching
settlement receipt returns the recorded reward without applying it again. Retire
the active session only after successful settlement. This ordering replaces
ADR 0143's retirement-before-reward limitation for the supported Quick Play route;
it does not migrate or rewind other profile data.

Quick Play already has no postgame reels. Campaign, tutorial, LAN and tournament
settlement remain outside this contract. Existing unrelated stats writers must
not silently overwrite a pending transaction. Fresh-process interruption fixtures
are required around terminal capture, transaction recovery and retirement before
claiming atomic recovery behavior.

Pending Quick Play terminal intents block new core launches and offer Finish
without discard. Legacy stats mutators first recover a pending journal or refuse
before changing state. These protections prevent an unrelated launch or legacy
writer from bypassing an unfinished terminal transaction.

## Timed and terminal TCG state

TCG checkpoint codec schema 2 distinguishes `human_play` and `terminal` checkpoint
kinds. A timed local human PLAY checkpoint preserves the configured turn limit,
exact remaining time and enabled bit. Restoration builds detached state without
advancing simulation. Its timeout must produce the same ensuing opponent-turn
state and RNG as uninterrupted play.

An explicit `snapshot_terminal` captures VICTORY/DEFEAT state, stats and cause for
the settlement coordinator. Ordinary resume snapshots reject terminal states;
terminal recovery is a settlement path, not a playable match restart.

Opponent coroutine snapshots, LAN, tutorials and AI-versus-AI remain unsupported.
The latest human checkpoint remains the recovery point through AI work. These
changes refine ADR 0143's initial human-PLAY snapshot format without establishing
complete command replay or eliminating rollback to the last safe checkpoint.

An opt-in untimed command-journal adapter separately supports paid draw, spawn,
equip, stance, attack, end-turn and concession commands. Replay constructs a
temporary manager; rejected commands or corrupt prefixes cannot mutate the live
match or publish a partially recovered manager. Fresh-process fixtures cover
stance changes, randomized attack, a complete AI turn and concession against
uninterrupted state. The adapter is not wired into production autosave, and it
does not support special targeting, arbitrary mid-coroutine recovery or timed
command replay. Snapshot recovery remains the production boundary.

## Portable recovery build identity

`shared/persistence/recovery_build_identity.gd` generates and validates a schema-1 checksummed manifest
of source and native provenance. Development/editor runs hash live source and
ignore packaged fallback. Export preparation regenerates the manifest from the
actual files before stripping, verifies selected native libraries against the
existing build-info revision and hash, and installs
`res://shared/persistence/recovery-build.json`.

Exported runtimes use the manifest only where raw source/native bytes are
unavailable. If those bytes are readable, a mismatch is rejected. There is no
static version-only compatibility fallback. Manifest checksums detect damage;
they do not authenticate hostile package replacement. The installed package is
the trust boundary.

The Python stager generates the same canonical manifest. Its explicit
`--native-targets` option may select a Linux-only diagnostic stage; the default
still requires all three native targets. Diagnostic staging must not be reported
as complete cross-platform export acceptance. Both TCG and Elements stripped-build
recovery require executable tests; Android device validation remains separate.

## Elements customization overlay

The data-only overlay envelope uses format `iconic_elements.customizations`,
version 1, ruleset `iconic_elements_original`, a pinned `catalog_revision`, and
`cards` entries containing stable `id` and validated `changes`. Only existing
customization fields are supported. Reject unknown top-level/entry fields,
duplicate or unknown card IDs, incompatible versions/revisions and inputs over
1 MiB or 478 cards. Import never loads resources or scripts.

Export reads committed edits. Import atomically replaces overrides for the listed
cards while merging the latest unlisted edits, bound to the initiating profile.
Corrupt or future target documents remain preserved. The editor's MOD OVERLAY
action reuses the shared popup/control workflow for JSON copy/paste and explicit
import confirmation; dirty drafts must be saved first.

Artwork, audio and particle assets are not bundled; references keep the existing
renderer fallback behavior. The overlay does not register executable providers
through ModLoader. A developer provider scaffold is distinct from a playable
ruleset or a dynamically discovered extension. This is a bounded customization
format, not a claim that every requested game feature has become a portable mod.

The [overlay authoring contract](../../modding/elements-customization-overlays.md)
owns the data format and editor workflow. `plugin_api/templates/` provides an
example customization JSON and a disabled reviewed-provider scaffold. The scaffold
requires explicit reviewed registration; copying it does not create a playable
ruleset or enable executable discovery.

## Integration and verification

Broader command replay remains separate from the checkpoint and customization
contracts. Record its implementation boundaries and evidence independently; no
complete replay or exported-build acceptance is inferred from the designs above.

Retain source-stable test evidence for each affected seam, record parser results
separately from behavior checks, and preserve the earlier milestone's actual
scope. Physical Android interruption/performance, corrupt-input repair, complete
command replay and downstream game adoption remain separately gated work.

## Verified refinement milestone

The frozen 22-selector suite passed 21 checks. Its sole failure was an obsolete
Elements-session fixture expecting a semantic no-op save to advance the revision.
The test was corrected to assert that unchanged saves retain the binding, while
an accepted turn followed by a save invalidates the old binding. That selector
then passed separately with unchanged sources. Thus all 22 intended checks pass
across the two runs; the original aggregate failure remains visible in evidence.

The parser checkpoint loaded 1,219 scripts successfully before the final test-only
change; the targeted run parsed and exercised the changed fixture. Seven Python
generator tests and the 27-file documentation check also passed.

Real stripped Linux release-template fixtures from source and prepared copies
passed import, export, preparation and fresh-process recovery. Coverage is the
shared identity helper plus actual Elements backend/native engine, not full
exported TCG recovery or Android package/device execution. Linux-only preparation
copied 6,005 files and stripped 238 model references in copies. These bounded
results do not close the cross-platform export task.

Durable task-workspace evidence is under `verification/refinements/`: `suite/`
and `elements-final/` contain runner results; `parse.log`, benchmark before/after
logs, both `packaged-*/report.json` files and `preparation-manifest.json` retain
the remaining evidence. `coverage.json` attributes the accepted 22 checks to the
suite or corrected targeted run. The five broad follow-up tasks remain active. Long-match
incremental recovery, full TCG/Android export acceptance, complete production
command replay, broader mode settlement, corrupt-input repair and physical device
budgets remain outside the verified milestone. The core gate stays open.
