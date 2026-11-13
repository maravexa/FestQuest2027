# Mini-game foundation refactor

Status: active downstream implementation (2026-11-13). Mara accepted the code42
IconsTCG/IconicElements refinement and authorized closing that foundation phase,
then proceeding with IconsTD and Empire Icon using parallel Sol 6.1 agents.
[ADR 0191](../architecture/decisions/0191-downstream-foundation-admission.md)
supersedes the earlier downstream wait. This admission does not claim completion
of the separate physical-device acceptance matrix.

## Accepted foundation

The six refinement commits `1c81b755` through `e035fd4e` are synchronized by
fast-forward from main `5420d0b4`. They preserve Original rules/saves and refine
S25 starters, shared menus/progression, abilities/costs, inventory migration,
rewards and navigation/spawn timing. Code42 is the accepted Android checkpoint.
The [current-head closeout](../audit/2026-11-13-mini-game-foundation-closeout.md)
records 11 passing shared-contract/recovery selectors, including profile switching,
interrupted rewards, local tournament recovery and retained saves.

Durable contract owners remain [shared runtime ADR 0109](../architecture/decisions/0109-cross-mini-game-runtime-contracts.md),
[authoritative sessions ADR 0143](../architecture/decisions/0143-authoritative-mini-game-sessions.md),
[async storage ADR 0145](../architecture/decisions/0145-asynchronous-session-persistence.md),
[active bracket recovery ADR 0164](../architecture/decisions/0164-active-tournament-recovery.md)
and the later game-specific ADRs. Earlier measurements and completed phase details
remain in their linked audit/ADR owners and Git history, rather than defining the
current implementation gate.

## Authorized downstream work

| Consumer | Work | Required evidence |
| --- | --- | --- |
| IconsTD | Propagate complete shared tracer configuration; replace positional flash adapters with named requests; preserve cast/spawn/hit and explicit-silence semantics. | Primary, splash, heal and Specials; all authoritative damage/RNG/cooldowns/economy unchanged; Effects Off readability and live transitions; actual field/audio consumer checks. |
| Empire Icon | Own fixed simulation ticks, stable IDs and gameplay RNG; durable validated authoritative world recovery; then shared decorative effects/semantic audio and touch selection/rotation. | Uninterrupted vs fresh-process continuation including next outcome; queues/economy/fog/AI/projectiles/cooldowns; failure/profile/terminal settlement boundaries; effects/audio isolation and simulated whole-screen touch checks. |

Implementation runs in isolated worktrees from the accepted foundation. Shared
API, runners and integration remain coordinated centrally. Preserve unrelated
work, existing player files and retained builds. Recovery uses existing play
routes; no unsolicited main-menu buttons. Restore must not rewind profile
progression, silently discard unsupported saves or repeat settlement. Do not
replace authoritative projectile timing while adopting decoration.

## Acceptance boundaries and tracking

Use [shared verification](../systems/verification.md), the
[TCG verification owner](../games/icons-tcg/verification.md) and
[TD verification owner](../games/icons-td/verification.md): pinned Godot 4.7.2,
prepared imports, disposable profiles, source-drift detection and the narrowest
meaningful checks. Register new reusable cases in the shared test tooling.

Physical Android touch/audio/lifecycle and performance, large-map Empire load,
two-device LAN and Windows native/toolchain acceptance remain separately measured.
Linux source, simulated input, package/static and hardware results must be labeled
independently. No desktop timing establishes a mobile latency budget. Stronger
power-loss guarantees, multi-process writers, corruption repair, arbitrary mod
assets/rules and S26 content remain outside this bounded foundation adoption.

The [existing epic](https://tasks.maravexa.com/items/dde31549-c34c-4965-b22e-e5d5b39ec661)
and [historical core gate](https://tasks.maravexa.com/items/2e6272c3-9d1e-4ac8-93b0-6f65aa788659)
are tracker references only; this reconciliation does not change remote statuses.
Remove this active plan after preserving the completed downstream contracts and
evidence in their durable owners.
