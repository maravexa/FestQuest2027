# ADR 0001: Repository engineering knowledge architecture

Status: accepted

Date: 2026-09-01

## Context

Project knowledge and agent instructions were concentrated in a Claude-specific root document and a flat, mixed-lifecycle documentation directory. The project needs durable, model-neutral knowledge that scales across domains, tools, people, and coding agents.

## Decision

The repository uses Markdown as the version-controlled knowledge substrate.

- `AGENTS.md` provides concise, generic engineering-agent navigation and operating guidance.
- Documentation may nest as deeply as useful under `docs/` to reflect stable domain boundaries.
- Markdown links express relationships between knowledge artifacts; there is no external database, required frontmatter, metadata registry, ownership field, or committed Obsidian configuration.
- ADRs record durable cross-domain, contract-level, or costly-to-reverse decisions. Accepted ADRs are not rewritten; a later ADR supersedes them.
- `docs/plans/` contains active work only. Delete completed plans after preserving durable outcomes in architecture documentation or an ADR.
- Historical evidence belongs in `docs/archive/` only when a later approved migration classifies and moves it there.
- `CLAUDE.md` remains a temporary compatibility bridge. New durable knowledge and instructions go to the model-neutral structure.

## Consequences

Documentation authors must keep canonical guidance concise, scoped, and linked to executable sources. Existing documents are migrated deliberately rather than through a bulk move. Obsidian or graph tooling may later navigate the Markdown substrate but cannot become the source of truth.

## Related implementation and knowledge

- Code/configuration: `AGENTS.md`, `project.godot`
- Documentation: [../overview.md](../overview.md), [../../README.md](../../README.md)
- Supersedes/superseded by: none
