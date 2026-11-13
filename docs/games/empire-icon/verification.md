# Empire foundation verification

Current contract: [ADR 0193](../../architecture/decisions/0193-empire-authoritative-world-foundation.md).
Use pinned Godot 4.7.2 and [shared verification](../../systems/verification.md).
Every new fixture refuses to run without the runner's disposable
`TCG_CONTRACT_USER_ROOT`; never point it at a player profile.

| Selector | Checked behavior |
| --- | --- |
| `empire_runtime` | Existing HUD, command routing, input suspension and fog work checks. |
| `empire_recovery` | Actual world JSON reconstruction and continuation; queues, research, economy integer keys, fractional carry, garrisons, construction attribution, ships, hero respawn, AI, projectiles/cooldowns, explored forest and finished-building visuals; malformed types/IDs/references/content/fog/float transport. |
| `empire_restart` | Three fresh processes (`seed`, `continue`, `compare`) compare the next projectile impact and continued authoritative world with uninterrupted play. |
| `empire_session` | Real profile/store lifecycle, detached/coalesced saves, profile changes, frozen practice, failed terminal writes/settlement/retirement, existing Play admission and simulated held Select/rotation. |
| `empire_session_restart` | Four fresh processes (`seed`, `terminal`, `settle`, `verify`) retain a pending result across receipt commit and failed retirement, then settle once and isolate a later profile. |
| `empire_presentation` | Real shared effects/AudioMgr consumers, authored/missing/suppressed audio, shape None, fog/restore suppression, actual projectile arrival, freed shooters and pooled reuse. |
| `empire_world_budget` | Two normal six-faction maps validate, persist, reload through a new store, reconstruct and match the next tick; reports separate desktop costs. |
| `empire_rendered --visible` | Production match/controller, whole-screen simulated touch and layout evidence; capture with `TCG_CONFORMANCE_CAPTURE_DIR`. |

The simulation advances fixed 1/60-second steps: faction research/abilities, AI,
hero respawn/fog, buildings, units, then the projectiles that existed at step start.
A terminal event stops remaining phases. Each callback runs at most eight steps
and retains the entire remainder. Balanced terrain samples own height/land rules;
Terrain Density only rebuilds the displayed mesh. Resource depletion and building
clearance remove authoritative roster/grid/blocker ownership immediately, before
deferred visual freeing. Missing optional tree/prop scenes use existing procedural
fallbacks without attempting to load absent files, including clean CI snapshots.

Recovery restores a completed checkpoint, not every intervening command. The
normal automatic cadence is 1,800 simulation ticks (30 seconds). Initial admission,
pause/focus suspension and terminal settlement use synchronous barriers after
pending writes drain. An accepted queue submission is not a durable save. Only a
confirmed completed write advances the stored revision. The first terminal save
freezes the initiating receipt/outcome before once-only progression; retirement
comes afterward. Unsupported, corrupt, changed-content and foreign-profile files
remain untouched. The existing Play route handles resume/discard; no recovery
button was added to the main menu.

Installed map data, gameplay definitions, authoritative source hashes and engine
version bind compatibility. Float fields use finite IEEE754 hexadecimal leaves;
64-bit RNG state uses decimal strings. The source-stripped provenance augmentation
preserves existing TCG/Elements identities. Runtime acceptance of a new stripped
Empire product remains separate from its build-time manifest check.

Observed source diagnostics on 2026-11-13 (pinned Linux desktop, six factions):

| Map | Resource nodes | Payload | Cold capture | Warm capture | Identity check | Async submit, main thread | JSON encode | Synchronous commit | Async completion observed |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Verdant Isle | 1,858 | 1,032,488 bytes | 164 ms | 50 ms | 211 ms | 104 ms | 54 ms | 284 ms | 220 ms |
| Open Meadows | 2,196 | 1,175,977 bytes | 161 ms | 54 ms | 236 ms | 108 ms | 63 ms | 336 ms | 463 ms |

Resource metadata is cached behind admission and deep-copied into each snapshot.
Every capture compares detached prior identity, position, type, name and visual
configuration, invalidating the cache on a change; live amount/knowledge are always
captured afresh. Full mutable-content identity
validation remains enabled. These measured main-thread costs can cause a visible
hitch even with the 30-second cadence. Reducing capture/validation/submission cost
remains performance work. Worker completion, synchronous barriers, rendered frame
latency and device latency are distinct measurements.

The rendered Fastest8 contexts show an oversized landmark tree crossing the
foreground at the initial HQ focus. The authored landmark scale and camera
composition were not changed in this batch; those captures do not establish
visual acceptance of that composition.

These checks establish bounded local checkpoint/restart behavior. They do not
certify physical Android touch/Back/background/relaunch, thermal or large-map
rendering budgets, Windows, two-device LAN, power-loss/fsync durability or a
command-journal replay protocol. Simulated screenshots/input are recorded
separately from physical-device acceptance.
