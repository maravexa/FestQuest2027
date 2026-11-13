# Mini-game foundation refactor

Status: downstream implementation delivered (2026-11-13); active only for the
remaining performance/platform acceptance work below. Mara accepted the code42
IconsTCG/IconicElements closeout and authorized parallel Sol 6.1 downstream work.
[ADR 0191](../architecture/decisions/0191-downstream-foundation-admission.md)
supersedes the earlier implementation wait; it does not certify unseen hardware.

## Delivered implementation

The six accepted refinements `1c81b755` through `e035fd4e` were fast-forwarded
into main and synchronized through SSH. The
[card-game closeout](../audit/2026-11-13-mini-game-foundation-closeout.md) records
11 passing current-head checks covering profile switching, interrupted rewards,
local tournament recovery and retained saves.

| Consumer | Delivered contract | Evidence owner |
| --- | --- | --- |
| IconsTD | Shared complete tracer configuration/named requests, cast/spawn/hit semantics, explicit silence and readable Effects Off; fixed hidden deployment palette using existing outer scroll. Authority/RNG/progression preserved. | [ADR 0192](../architecture/decisions/0192-td-shared-presentation-adoption.md), [TD verification](../games/icons-td/verification.md) |
| Empire Icon | Owned fixed ticks/stable IDs/RNG, validated authoritative world recovery and once-only settlement; existing Play recovery, shared decoration/audio and touch/rotation; responsive HUD and optional-visual fallback. | [ADR 0193](../architecture/decisions/0193-empire-authoritative-world-foundation.md), [Empire verification](../games/empire-icon/verification.md) |
| Shared integration | Export provenance adds consumers without changing retained card-game identity; existing runner/Testing Editor/CI registers the new contracts. | [ADR 0194](../architecture/decisions/0194-consumer-export-provenance.md) |

The [downstream report](../audit/2026-11-13-downstream-foundation-adoption.md)
records the initial source/rendered/CI/stripped-fixture results. The follow-up
[save and full-product acceptance](../audit/2026-11-13-empire-save-export-acceptance.md)
records compatible packet adapters, both-direction 07a recovery, full compiled
Mini3D acceptance and a repaired/signed local Android debug package. No main-menu
controls were added. Existing player data, unrelated work and prior builds are
preserved; the debug acceptance APK is not a published release upgrade.

## Remaining work

- Empire's 30-second autosave now has a median 93 ms source / 104 ms compiled
  callback, substantially reduced from the prior 375 ms capture/submission reference.
  It remains a material stall; explicit barriers still block roughly 0.5–0.8 seconds.
  Further content/native serialization design and actual device budgets remain work;
  do not replace fresh mutable-content admission with an unsafe cache.
- Full Mini3D Linux export/11-stage acceptance and Android debug/static inspection
  now pass. Physical Android touch/audio/lifecycle/performance, Windows and two-device
  LAN acceptance still need corresponding hardware/runtime evidence. No Android device
  was connected. Reconcile release version/signing before distributing the debug build.
- Fastest8's unchanged foreground-landmark/default-close-camera obstruction is a
  composition follow-up. Large-map thermal/rendering limits remain unmeasured.

These boundaries do not reopen the accepted code42 downstream admission decision.
No generic corruption repair, multi-process writers, stronger power-loss guarantee,
arbitrary packaged mod/rules support or S26 content is claimed. Continue using
[shared verification](../systems/verification.md), pinned Godot 4.7.2, prepared
imports and disposable profiles. Keep source, simulated, rendered, exported and
physical evidence separate. Remove this active plan once the remaining outcomes
are preserved in their durable owners.

The [existing epic](https://tasks.maravexa.com/items/dde31549-c34c-4965-b22e-e5d5b39ec661)
and [historical core gate](https://tasks.maravexa.com/items/2e6272c3-9d1e-4ac8-93b0-6f65aa788659)
remain tracker references; no remote task status was changed here.
