# 0192: IconsTD shared presentation adoption

Status: Accepted (2026-11-13).

## Context

[ADR 0191](0191-downstream-foundation-admission.md) admits the downstream work
after Mara's code42 acceptance. TD's existing adapter copied three authored IDs
but discarded the shared beam controls, used the positional flash-arrow adapter,
and ignored the separate cast and spawn sound fields. TD's resolved hits and
fixed-step simulation already provide the correct authoritative boundary.

## Decision

`TDAuthoredPresentation` uses the existing shared `TracerConfiguration` to resolve
shape, bounded scale, automatic tracer/impact IDs and all five beam controls.
TD carries detached beam values through primary, splash, healing and immediate or
delayed Special outcomes. `TDField` submits named `FlashRequest` values with TD's
existing 0.4 duration scale, `td` quality settings and `icons_td` preset context.
Utility Specials use a suppressed self-tracer with an immediate impact at their
aimed point, the adapted element and authored scale. Their BURST silhouette
expresses a location effect rather than a projectile journey.

Audio stays on TD's existing resolved-outcome timeline. The shared
`AudioMgr.play_ability_hit` resolves explicit IDs and missing/empty element
fallbacks. Visual arrival neither delays rules nor schedules duplicate audio.
A tower's primary delivery carries one authored cast cue, including healing the
base; splash recipients carry none. A Special's existing committed `special_cast`
notification carries its cast cue once, after synchronous effect resolution;
per-target hits and later pulses do not repeat it. A cast cue can sound for a
dodged or immune shot because it describes the attempt, while its hit remains
silent. Empty, missing and `__none__` cast IDs add no cue.

A successful player deployment has a separate presentation signal carrying the
card. Its attack ability's registered spawn sound replaces `card_play`; empty or
missing IDs retain that fallback, and `__none__` silences it. The existing
zero-argument board-change signal remains compatible. Rejection and sale do not
emit deployment cues. Enemy waves and temporary support retain their existing
semantics; this does not add one sound for every creep entering the map.

For TD, `sound_effect_id = __none__` explicitly silences both the hit and its
shield-break layer. This preserves TD's previous behavior and makes the policy
intentional. It does not suppress an independently authored cast cue, death cue
or leak cue. Other hits retain the existing shield-break predicate: positive
shield absorption and positive HP loss on the same outcome.

Effects Off and budget fallback preserve the shared classic tracer and TD's
floating damage, shield, resistance, dodge, healing and status outcomes. Explicit
`__none__` visual suppression still wins. Quality and authored metadata cannot
change target selection, damage, event order, RNG, cooldowns, economy, eligibility,
profile storage or settlement. The only added event is presentation-only player
deployment; no save schema or migration changes.

Production-context review also exposed an existing deployment-palette defect:
the palette's vertical ScrollContainer reported zero minimum height inside the
HUD's independently scrolling VBox. The battle host disables that inner vertical
scroll mode, allowing the existing grid minimum to propagate and the outer
`HUDScroll` to own overflow and focus following. Card proportions remain unchanged;
no fixed palette height or second competing vertical scroll owner is introduced.

This supersedes ADR 0073's local three-ID adapter and its historical empty-tracer
look with the current shared configuration owner. It preserves that ADR's TD
simulation ownership and context isolation. It does not expand the recovery or
physical-device acceptance boundary.

## Verification

The TD `presentation`, `combat`, `specials` and `battle` fixtures own named-request,
audio, quality and authoritative-fidelity checks. See the
[TD verification contract](../../games/icons-td/verification.md) for evidence and
limits. Simulated/rendered desktop checks remain distinct from physical Android,
audible output and controller/touch hardware acceptance.
