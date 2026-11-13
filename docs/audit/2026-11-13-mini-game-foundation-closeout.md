# Mini-game foundation closeout — 2026-11-13

Mara accepted the code42 refinement and authorized downstream IconsTD/Empire Icon
implementation in parallel. [ADR 0191](../architecture/decisions/0191-downstream-foundation-admission.md)
records that admission decision; this report does not certify unseen hardware tests.

## Accepted source and synchronization

The regression source is `e035fd4ea1b0d07a8db3242020d9b8944bdabcbb`, published as
code42 (IconsMini2D 0.7.12 Alpha S25r6). Its six refinement commits are
`1c81b755`, `74e8142a`, `3e6c7b70`, `76cc7db0`, `22493ad5`, `e035fd4e`.
Fetched remote main was their exact ancestor `5420d0b4`; local main was identical
to that remote before a fast-forward. No divergent changes were replaced.

## Current-head bounded regression

Pinned Linux Godot 4.7.2, prepared source imports/native artifacts, disposable
runner-owned profiles. Invocation:

```sh
python3 tools/run_tcg_contract_checks.py --godot /home/mara/.local/opt/godot-4.7.2/godot --checks cross_ruleset_conformance profile_lifecycle reward_batch_restart championship_rewards tcg_tournament_recovery tcg_recovery_compatibility active_session_store elements_match_recovery elements_s25_restart tcg_live_journal_restart runtime_work_budget --output /home/mara/Documents/Codex/2026-11-11/task/foundation-closeout/current-head
```

All 11 selectors passed. The runner reported no source drift. Coverage includes
profile switching, interrupted/once-only reward batches, multi-process local
bracket recovery, retained TCG/Elements/S25 saves, shared storage and runtime work
budgets. Exact logs/results and isolated profiles remain at the output path above.
This is a bounded current-head rerun, not a rerun of every historical fixture.

The code42 APK SHA-256 is
`3196d027bf76343a903aaba8f9046861d7a107817174acb00bf712a0bdb8ecfa`.
The preceding publication report retained all 23 earlier APKs. No package was
installed through ADB; physical Android lifecycle/performance/audio, two-device
LAN, Windows and exhaustive card balance remain separate acceptance work.

## Downstream audit

IconsTD already owns its combat engine and shares field/presentation owners; the
remaining narrow gap is beam configuration propagation, named flash requests and
cast/spawn/hit audio semantics. The existing explicit `__none__` hit cue policy
silences its shield-break layer too. Preserve and test that behavior explicitly.

Empire Icon has roster/profile receipts but no authoritative active-world restore.
Global gameplay random calls, instance-ID-dependent behavior and split variable/
physics clocks must be owned before recovery claims. Restore must include queues,
economy, fog, AI, projectile timing and cooldowns, not just visible transforms.
Shared decoration must not take over projectile damage or advance simulation.
