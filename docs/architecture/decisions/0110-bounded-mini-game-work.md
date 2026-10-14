# ADR 0110: Bounded mini-game work

Status: accepted

Date: 2026-10-14

## Decision

Simulation and optional presentation have separate budgets. TD keeps its exact fixed-step time
carry and event/RNG order; a mobile update stops after its step or wall-clock budget and resumes
the remaining simulation time in the next update. Trusted checks/simulators can disable wall-clock
limits and choose a deterministic step cap. No elapsed simulation time is discarded.

TCG Instant removes cosmetic delays. Rendered AI loops may yield between committed actions after
a cooperative frame budget; this does not move scoring onto workers or split an atomic action.
Delayed continuations retain match/turn/side generation checks. Headless simulation defaults retain
synchronous scheduling for reproducible checked workloads.

Bounded runtime metrics record decision, simulation, native request, JSON bridge and commit costs
without touching game RNG or authoritative state. Metrics are diagnostics, not a guarantee that
an atomic computation fits a chosen frame target. A detached complete planning model is required
before any future background TCG scoring. The Elements native engine remains single-owner.

Generic catalogue and streaming finalize work shares a cooperative frame budget under
[ADR 0109](0109-cross-mini-game-runtime-contracts.md). Device FPS/GPU/thermal acceptance remains
separate from headless CPU measurements.
