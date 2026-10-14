# ADR 0106: Build bumps rebuild installed Elements engines

Status: accepted

Date: 2026-10-12

## Context

The application and manifest advanced to 0.7.1-Alpha while installed desktop
Elements libraries still embedded 0.7.0-Alpha. ADR 0086 deliberately separated
source version updates from native compilation; its manual rebuild step permitted
this mismatch in local builds.

## Decision

Supersede ADR 0086's manual rebuild workflow. After validating the source version
update, `tools/increment_build.py` rebuilds every native target recorded in
Elements build metadata, preserving each target's debug/release profile. With no
installed artifacts, it builds the host target. `--sync-native` repairs the current
version without incrementing source or Android version fields. Dry runs write and
build nothing.

Binaries remain generated artifacts and are never relabeled. Compilation failures
return failure and identify the target; source versions remain advanced so retrying
`--sync-native` can finish the rebuild. Per-artifact SHA-256 and embedded revision
checks remain mandatory at export. A missing cross toolchain is a failure, never
permission to advertise a stale library as current.

## Consequences

Version bumps now require the toolchains for installed native targets. Successful
completion means those targets have been rebuilt, while runtime/export acceptance
still needs the applicable platform checks.
