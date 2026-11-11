# ADR 0167: Testing Editor playlists

Status: accepted

Date: 2026-11-10

## Decision

The developer editor lists the actual TCG/shared, TD and retained-UI contract-runner selectors,
with UI-oriented groups and an unfiltered full catalogue. Generate that catalogue
from the runners, retain their source hashes, and reject stale data. Grouping is a
navigation aid; it must not silently omit an available selector from the full list.

Play a selected check or filtered group sequentially in separate Godot processes
through the existing fail-closed runners. Extend their CLI with an opt-in visible
mode; retain headless defaults, isolated XDG profiles, stage ordering/restart
profiles, source-drift checks, completion markers, strict error checks and logs.
A child test may quit its own process without quitting the host editor. Show real
progress, pass/fail/cancel status, execution conditions and retained evidence.
Cancellation stops only the playlist's owned process group and preserves evidence.
Closing the editor cancels its owned playlist; it never deletes profiles or runs.

Use the existing developer-editor registry, not a player-facing menu. Execution
requires a Linux source checkout and the full pinned Godot editor executable plus
Python and prepared imports/native prerequisites. Exported/mobile products do not
advertise an unusable process runner. Test fixtures control their own windows,
content and timing; some logic checks have no visual UI. Visible software rendering
with Dummy audio and synthetic input does not establish physical Android acceptance.

Do not load arbitrary scenes or run fixture nodes inside the live game process:
existing fixtures intentionally write profiles and request application shutdown.
This source-only tool exposes the same tests used by agents rather than presenting
safe-looking stand-in screens. Future portable/device playback requires explicit
fixture lifecycle adapters, independent of this desktop test runner.

The shared UI/reward phase precedes this editor. Full S25 conversion/unlock/carousel
work follows it as a separate phase; this decision does not install season content.
