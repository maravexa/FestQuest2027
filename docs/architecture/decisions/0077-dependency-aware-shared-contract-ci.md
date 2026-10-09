# ADR 0077: Dependency-aware shared contract CI

Status: accepted

Date: 2026-10-09

## Context

Shared UI, settings, presentation, persistence, and card surfaces have consumers in the core TCG,
Icons TD, and Iconic Elements. Directory-only game checks miss those downstream contracts, while
running every release check on every change duplicates expensive native and export work. A clean
full-project import also encounters intentionally unavailable 3D source assets that TCG products
exclude.

## Decision

Pull-request CI selects bounded TCG, TD, and Elements contract groups from the complete changed-path
set, including deletions. Changes under `shared/`, `autoloads/`, or `core/` conservatively select all
three groups. TCG changes also conservatively select downstream TD and Elements consumers until
their shared host, profile, navigation, editing, and presentation dependencies have a reliable
machine-readable owner map. TD-local and Elements-local changes select their own domain.

Each selected job installs the engine pinned by `.godot-version`, prepares and cleanly imports a
disposable source snapshot using the release contract's excluded 3D roots, and invokes the existing
fail-closed disposable-profile runners with per-process timeouts. Evidence is retained even after a
failure. Elements builds the Linux native extension before import; native and vendor changes run both
the existing native integrity workflow and the Godot bridge contracts. PR jobs do not build exports or
non-Linux native libraries.

## Consequences

Shared changes get explicit downstream coverage without turning PR validation into a release build.
Path selection and snapshot preparation are offline-testable repository tools. Adding a new shared
consumer or dependency root requires updating the selector tests. Passing these jobs establishes only
the named headless contracts; hosted execution, rendered acceptance, device checks, and exports remain
separate claims.

## Related implementation and knowledge

- Code/configuration: `.github/workflows/shared-contracts.yml`,
  `.github/workflows/iconic-elements-integrity.yml`, `tools/ci/`
- Documentation: `docs/systems/verification.md`, `docs/games/icons-tcg/verification.md`,
  `docs/games/icons-td/verification.md`
- Supersedes/superseded by: none
