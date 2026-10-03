# ADR 0010: TCG canonical context and review archive

Status: accepted

Date: 2026-10-01

## Context

The TCG documentation contained contradictory current and historical rules, duplicated large references, a tool-specific specification, and locally ignored build documents. The approved audit calls for source-verified canonical guidance and preservation of superseded originals for review before deletion.

## Decision

- Root `AGENTS.md` and local `icons_tcg/AGENTS.md` route TCG work to `docs/games/icons-tcg/` and its named shared/build/tool contracts.
- Root `CLAUDE.md` is only a compatibility pointer to the neutral entry points; it contains no independent specification.
- Root `archive/` holds immutable, path-preserving originals from this TCG migration. Existing `docs/archive/` remains historical evidence and is not bulk-moved by this scoped task.
- Root `proposed_docs/` holds reviewed replacement snapshots, the disposition manifest, and dated audit results. Installed live documents remain authoritative; staging is not a second maintained copy.
- Routine TCG context excludes both archives, staging, historical tuning diaries, and completed prompts. A specific historical artifact may be read when a task needs its evidence.
- Every archived/replaced source is mapped to its disposition and hash. Archival does not authorize deletion; the user retains that review decision.
- Confirmed implementation, verified tests, and intended design remain distinguishable. An observed defect is not made correct by documenting it.

## Consequences

Retained current rules no longer require the large TCG legacy bridge. Git ignore rules must allow source documentation even when a directory is named `build`. Staging/archive directories are excluded from Godot import. Shared and other-game documentation retains its existing ownership; this decision does not authorize a repository-wide cleanup.

This supersedes only the TCG archive-location and substantive `CLAUDE.md` bridge portions of [ADR 0001](0001-engineering-knowledge-architecture.md). Its Markdown, concise navigation, and immutable accepted-decision principles remain in force.
