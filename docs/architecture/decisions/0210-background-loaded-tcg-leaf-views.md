# ADR 0210: Background-loaded TCG leaf views

Status: accepted

Date: 2026-11-17

## Context

On pinned Godot 4.7.2, background compilation of a GDScript with a nested
non-script `preload` can leave anonymous zero-reference RefCounted objects at
shutdown. An independent four-file project reproduces one leak with only a
preloaded one-node scene; synchronous loading does not. TD and TCG controller-only
loads reproduced two and five respectively, without instantiating game nodes.
Draining every public threaded request did not repair those native objects.
The trigger is established; native allocation identity is not established by a
stack trace, and no engine patch is included.

## Decision

Use explicit `create_view()` factories for the three single-node TCG leaves:
CardBrowserController, HandCard and ElementPip. Match their existing scene root
names, scripts and authored defaults; retain the scene paths for compatibility.
Production core and Elements consumers use these factories instead of nested
scene preloads. Do not change ordinary `.new()` defaults for other consumers.

The TCG first-party entry retains the small installed recovery-policy Resource
and spawn-orbit preset from main-thread plugin registration. Their bytes, policy
validation and effects remain unchanged; recovery's original trusted Resource
preload stays intact. No game/menu scene becomes a synchronous menu load. The
shared ThreadedLoads request, cancellation and drain contract stays unchanged.

## Consequences

The leaf fixture compares every authored root property against the scene instance.
The threaded fixture runs controller-only loads and repeated real Mini launcher
TCG/TD transitions in separate fresh processes. Its runner treats post-marker
ObjectDB/leaked-resource diagnostics as failures, even when the process exits zero.
A baseline negative control must reject the original leak.

This is a project-level avoidance of the pinned engine trigger, not a general
ResourceLoader fix. A future engine upgrade must rerun the independent reproducer
before removing it. Source/compiled desktop proof does not establish Android,
physical touch/controller or complete engine memory correctness.

## Related implementation and knowledge

- [TCG entry](../../../addons/icons_and_minions/icons_and_minions_entry.gd)
- [Browser](../../../icons_tcg/ui/card_browser_controller.gd)
- [Verification](../../games/icons-tcg/verification.md)
- [Investigation and acceptance](../../audit/2026-11-17-threaded-teardown.md)
