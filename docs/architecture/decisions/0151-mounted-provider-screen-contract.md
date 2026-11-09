# ADR 0151: Mounted provider screen contract

Status: implemented and verified within the mounted-host scope — core acceptance open

Date: 2026-11-03

## Context

Provider fixtures already exercise registration, enabled routing, context/identity,
editor creation and removal. They do not establish the mounted shell lifecycle.
A plain Control without the host's expected close signal is insufficient for that
contract even if a direct create-editor test succeeds.

## Decision

`create_route` and `create_editor` must return a fresh, parentless Control that is
not queued for deletion and exposes a zero-argument `closed` signal. Define one
shared validator in `TCGRulesetProvider`; the main controller and ProfileBar use
it before hiding the existing UI or mounting a returned screen.

Invalid results fail cleanly without disturbing the existing screen. Free only
an owned fresh parentless invalid node. Never free or reparent a returned external
parented node. Validation failure must not become authority to destroy unrelated
UI. Preserve an actionable diagnostic through existing error paths.

For both route and editor mounting, connect `closed` before `add_child` using
`CONNECT_DEFERRED`, because a provider may emit it during `_ready`. Bind the
returned validated Control instance ID (an integer, not a potentially freed typed
reference) into the close adapter, and close only if
that Control is still the current mounted screen. An old queued close must not
close a replacement. Deferred delivery avoids removing a child while `add_child`
is busy; verify ready-time emission leaves no hidden host, stale reference or
orphan screen. Preserve existing navigation ownership.

Guild selection currently hides/disables processing before calling the factory.
Move those actions into the validated successful mount branch: rejected factories
must leave guild selection visible and usable.

## Conformance evidence required

Use an independent provider fixture with a real menu route and editor screen,
including the `closed` lifecycle. Exercise actual host mount/close, a template-
derived lazy provider's activation, priority and tie precedence, and unregister
fallback. Reject a malformed plain Control; test ready-time close, stale queued close after replacement, and parented
external-node preservation. Retain existing provider registration and overlay
checks rather than treating these additions as replacement coverage.

This bounded change does not define automatic capability-button policy, enable
an arbitrary executable mod, or certify a provider's assets, rules engine,
persistence or presentation behavior. Core acceptance remains open and TD/Empire
remain blocked. Tracking remains local only under the existing publication block.

## Verified contract scope

Focused mounted lifecycle tests pass, including ready-time close, stale queued
close after replacement and freeing the old screen before deferred delivery.
The actual stripped Linux product also passes this contract, with the compiled
provider fixture and published template confirmed present in the package. This
closes the tested mounted-host contract gap, not asset/rules-engine conformance.
Linux overall passes 27 stages and Android six unsigned build/static stages;
Android device runtime remains untested. Reports are under task-workspace
`verification/session9/linux-export/` and `android-static/`. All 39 broad-suite
selectors plus four isolated paired UI selectors pass. The core gate remains open.
