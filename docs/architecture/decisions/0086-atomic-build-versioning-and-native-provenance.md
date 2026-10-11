# ADR 0086: Atomic build versioning and native provenance

Status: accepted

Date: 2026-10-09

## Context

The application build identity is repeated in platform export metadata and the Iconic Elements
manifest. Manual bumps can leave those fields inconsistent. Native build metadata also described
only the most recently compiled platform while listing every library in the output directory, so a
fresh desktop build could make an older Android library appear current to the exporter.

## Decision

`tools/increment_build.py` is the only supported build-bump workflow. With no argument it advances
the final numeric build component while preserving the release suffix; an explicit version selects
that release. It updates `Constants.BUILD_VERSION`, the Iconic Elements manifest, every versioned
export path, desktop platform versions, Android version names/codes, and the changelog release
heading as one validated operation.

Native binaries remain generated artifacts and are never relabeled by the version script. The
native builder records the embedded rules revision and SHA-256 separately for each platform
artifact. The export plugin validates the selected library's own record and bytes. Every target
must therefore be rebuilt after a version bump before that target can be exported.

## Consequences

A version bump fails closed when the known platform fields change shape or Android codes diverge.
Building one native platform cannot validate stale libraries for another. Release tooling must
stage the native metadata together with the descriptor and libraries.

## Related

- [Build and export](../../systems/build-and-export.md)
- [Icons TCG builds](../../systems/build/icons-tcg.md)
- [Iconic Elements](../../../mods/iconic_elements/README.md)
