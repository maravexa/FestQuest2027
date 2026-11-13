# ADR 0197: Local-only verification for the private repository

Status: accepted

Date: 2026-11-13

## Context

Mara uses GitHub Free and does not want hosted CI consuming private-repository minutes.
She requested disabling FestQuest2027 GitHub CI and running tests locally before commits.

## Decision

Disable all three repository workflows by retaining their files with `.yml.disabled`
suffixes, which GitHub Actions does not load. Preserve existing runners, selectors,
fixtures and build tools. Run all applicable tests locally before each commit and
record their outcomes, including checks that could not run. Do not reactivate hosted
workflows without an explicit request from Mara.

## Consequences

Pushes, pull requests and tags on this baseline have no executable workflow files.
Old branches may still contain workflows until rebased or updated; queued or running
jobs are not canceled by this source change. Repository-wide Actions permissions and
branch protection are separate GitHub settings and are not changed here. If a required
status check blocks merging, report it rather than bypassing protection.

## Related implementation and knowledge

- `.github/workflows/*.yml.disabled`, `tools/ci/`
- `AGENTS.md`, `docs/systems/verification.md`
- Supersedes ADR 0077's hosted-execution policy; dependency-aware local coverage remains.
