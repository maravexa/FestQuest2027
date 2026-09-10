# ADR 0002: TCG sweeps use isolated processes and verified artifacts

Status: accepted

Date: 2026-09-09

## Context

Icons TCG balance sweeps are deterministic only when code, content, rules, engine, arguments, and random streams agree. Sweeps already split ordered deck pairs across Godot processes, but result files historically carried too little provenance for safe resume or execution on several machines. The match engine also retains a process-global gameplay random stream, which makes concurrent matches inside one process unsafe.

## Decision

- A Godot process remains the match-parallelism boundary. One process runs one canonical sweep task at a time.
- Every coordinated sweep is defined by an immutable, versioned manifest with normalized arguments and fingerprints for source, content, rules, and the Godot executable.
- Every task and artifact identifies that manifest, its canonical task id, worker, shard coordinates, and attempt. Results are accepted only after schema, fingerprint, exact pair membership, ownership, completeness, and checksum validation.
- Completed artifacts are promoted atomically. Resume and retry reuse only validated artifacts from the same manifest.
- Local and SSH workers use the same task and progress protocol. SSH is transport, not a second execution model.
- Pair-level tasks are the default batching unit. Within-pair game ranges require a later decision if measured XL stragglers justify the added random-stream and merge complexity.

## Consequences

- Local and remote shards can be combined safely, retried on another compatible worker, and inspected by an agent while running.
- Heterogeneous or stale nodes fail before simulation rather than silently contaminating a result.
- Experiments must run from immutable snapshots or worktrees; applying temporary variants independently to live remote checkouts is not supported.
- Task count and process concurrency are separate controls, allowing several small tasks per worker slot without oversubscribing a host.
- Artifact verification and fingerprints add modest orchestration complexity and startup cost.
- In-process match threading remains out of scope while gameplay uses a process-global random stream.

## Related implementation and knowledge

- Code/configuration: `tools/tcg_sim/sim_matches.gd`, `tools/tcg_sim/tcg_sweep.py`, `tools/tcg_sim/merge_results.py`
- Documentation: `tools/tcg_sim/README.md`, `docs/plans/tcg-sweep-toolchain-refactor.md`
- Supersedes/superseded by: none
