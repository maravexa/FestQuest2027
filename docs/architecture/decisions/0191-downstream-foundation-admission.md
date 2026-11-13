# 0191: Downstream foundation admission

Status: Accepted (2026-11-13).

Mara accepted the code42 refinement and explicitly authorized closing the IconsTCG
foundation and proceeding with IconsTD and Empire Icon using parallel Sol 6.1
agents. This supersedes the downstream implementation wait in
[0143](0143-authoritative-mini-game-sessions.md) and the prior active plan. It does
not supersede storage, profile, ruleset or compatibility contracts, or declare an
unobserved physical-device acceptance matrix complete.

The accepted downstream source baseline includes the six refinement commits from
`1c81b755` through `e035fd4e`. Main is fast-forwarded from `5420d0b4`; unrelated
branches, player data and retained packages remain intact. A bounded current-head
shared-contract/recovery regression passed before downstream work; see
[closeout evidence](../../audit/2026-11-13-mini-game-foundation-closeout.md).

IconsTD adopts existing named tracer/flash requests and semantic audio while
retaining authoritative damage, RNG, cooldowns and Effects Off readability.
Empire Icon first establishes an owned simulation clock/RNG and authoritative
local world recovery, then adopts decorative effects, audio and touch interaction.
Separate worktrees isolate game-owned changes. Shared owners and integration are
coordinated centrally; each consumer requires its own behavioral evidence.

No menu entry is added for recovery: existing play routes own admission/resume.
Recovery must validate before adoption, preserve unsupported/corrupt files, and
never rewind profile progression or repeat settlement. Finished saves and previous
packages remain preserved. Large-map/device performance, physical lifecycle,
two-device LAN and Windows acceptance retain their separate evidence boundaries.
