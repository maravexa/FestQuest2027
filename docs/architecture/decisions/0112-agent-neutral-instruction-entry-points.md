# ADR 0112: Agent-neutral instruction entry points

Status: accepted

Date: 2026-10-24

## Context

The repository already has root and TCG AGENTS.md instructions. Its root CLAUDE.md
contains only a compatibility pointer. The approved repository-standardization task
requires no CLAUDE.md in owned project source while preserving useful guidance,
existing work, branches and isolated integration workspaces.

## Decision

Use root AGENTS.md and scoped icons_tcg/AGENTS.md as the instruction entry points.
Remove the compatibility file without a symlink or replacement stub. Remove its
filename from the documentation checker's canonical entry-point list. Preserve
all substantive root and nested rules, and leave game integration work untouched.

This supersedes only the temporary CLAUDE.md compatibility-file requirements in
[ADR 0001](0001-engineering-knowledge-architecture.md) and
[ADR 0010](0010-tcg-canonical-context-and-review-archive.md). Their concise
navigation, canonical documentation and immutable accepted-decision rules remain.
Older prose/source comments mentioning the former guide are historical references,
not an additional instruction source or proof of current environment capabilities.

## Verification

Check owned-source absence of CLAUDE.md, current instruction links, the focused
TCG documentation checker, and the exact changed-file set. Documentation-only
checks do not establish runtime/gameplay/export correctness or authorize builds,
infrastructure changes, commits or pushes.
