# 0190: Elements navigation work and spawn timing

Status: Accepted (2026-11-12).

This extends [0189](0189-inventory-upgrade-validation-and-menu-entrypoints.md).
Unchanged navigation does not introduce saves. Terminal rewards remain one durable
transaction at reel completion, with existing background/exit safety boundaries;
Continue remains unavailable until that transaction succeeds. Match checkpoints
retain their turn/upkeep policy and explicit exit boundaries.

Inventory validation retains a catalogue-local immutable membership snapshot;
configuring a new catalogue invalidates it. Read-only reward catalogues use bounded,
detached templates keyed by source metadata and complete caller-visible Original
rows. Starter construction is deferred until a caller actually asks for a starter.
APK native hash inputs are verified once per content revision because signed APK
resources are immutable. Source and external desktop native files remain live
integrity checks, and content changes invalidate the APK cache.

Optional campaign pages mount their existing controls when selected. Oracle
inspection retains the pictured opponents; a new vision or completed match still
refreshes the relevant board. S25 completion refreshes its own opponent page.
Existing shared loading gates paint an input-blocking veil and spinner before
expensive work; deferred pages use the same gate and avoid stacking it under an
already guarded parent. Loading does not inject top-level menu buttons.

New refined S25 creatures follow Classic spawn timing: they can be targeted
immediately and can attack in the normal end-of-turn attack sequence. Creature
activation readiness remains Classic's existing `casts` rule; genuine protection
still applies. The S25-only awakening immunity/extra sleep is absent from new
refined games. Legacy engines retain their frozen behavior. S25 rules revisions
are owned by `mods/iconic_elements/data/seasons/s25_rules_revision.json`, separately
from the unchanged Original binary's revision, so this rules change cannot be
misidentified as a replay-compatible old S25 engine.

Desktop source/stripped-export timings and simulated UI checks are evidence for
those contexts only. Physical Android performance and interaction acceptance are
reported separately.
