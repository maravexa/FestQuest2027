# Icons TCG 0.4.2-Alpha — Pre-Launch Audit

Comprehensive audit of the `tcg_only` standalone shipping surface, run against baseline commit
`0e2401e7` on 2026-08-11 (Godot 4.7.1).

**97 findings** across seven streams. Each was checked by an independent adversarial verifier:
**94 confirmed**, 1 plausible, 1 unverified, 1 refuted and dropped. 76 carry a verifier
correction narrowing the original claim.

## Start here

| Document | What's in it |
|---|---|
| **[00_EXECUTIVE_SUMMARY.md](00_EXECUTIVE_SUMMARY.md)** | The verdict, the 5 ship blockers, the 5 findings that matter most, what's healthy, and the one scope decision only you can make |
| **[08_REMEDIATION_PLAN.md](08_REMEDIATION_PLAN.md)** | All 97 findings sequenced into landable batches, pre- and post-alpha |
| **[HARDWARE_TIERS.md](HARDWARE_TIERS.md)** | Measured memory budget for 2 GB / 4 GB / 8 GB, and which changes unlock each tier |

## Per-area reports

| Document | Findings |
|---|---:|
| [01_ARCHITECTURE.md](01_ARCHITECTURE.md) — God Objects, dead code, consistency | 14 |
| [02_UI.md](02_UI.md) — responsiveness & maintainability | 10 |
| [03_PERFORMANCE.md](03_PERFORMANCE.md) — storage, CPU, memory | 12 |
| [04_FEATURES.md](04_FEATURES.md) — non-destructive wiring wins | 11 |
| [05_MATCH_ENGINE.md](05_MATCH_ENGINE.md) — correctness | 19 |
| [06_AI.md](06_AI.md) — AI audit + the "Tells" design proposal | 16 |
| [07_DOCUMENTATION.md](07_DOCUMENTATION.md) — docs, README, CLAUDE.md | 14 |

## Methodology

**[09_MEASUREMENTS.md](09_MEASUREMENTS.md)** carries every command that produced every number,
the probe scripts in full, an explicit list of **what was not measured**, and a log of the
corrections made during the audit.

Ground truth came from a real export (`godot --headless --export-pack "Icons TCG — Linux"`,
41.9 MB, 4,839 files) rather than inference from the exclude filter, and from headless probes of
the actual shipped binary.

## Status

This audit **changed no production code**. Every item is a recommendation.
