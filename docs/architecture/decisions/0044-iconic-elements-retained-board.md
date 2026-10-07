# ADR 0044: Retained Iconic Elements board presentation

Status: accepted

Date: 2026-10-05

## Decision

Iconic Elements reconciles public match snapshots into a retained board. Fixed
sections, identities, resource counters, hands and support scroll containers keep
their controls. Field and hand buttons follow public unit IDs; hidden hand buttons
follow positions without exposing private identities. Identical permanent groups
retain a button keyed by side and card definition, and their current member IDs
drive selection. Only disappeared controls are removed.

Card buttons build their visual children once and refresh changed presentation
data. This preserves keyboard focus, hover state and horizontal scroll across
ordinary updates. Hidden data clears previously displayed artwork, captions,
costs and statuses. Each refresh resolves the viewer-filtered player data once
per side; presentation does not obtain a second unfiltered rules state.

Card-play flashes reuse the shared board's replacement, timing and fade lifecycle
through a content-building hook. Only opposing public plays flash, in the top-left
opponent hand/deck area, outside the local hand. The shared attack overlay accepts
an optional explicit color for alternate element palettes without changing core
element IDs. Targeted creature ability tracers use its straight melee silhouette
and the uniform width associated with damage three. Native public events supply
the ability element and visibility; prior public unit positions retain endpoints
when an action removes its target. Presentation events never change combat rules.

Transient flashes, quanta effects and tracers use the shared Instant/Fast/Slow
timing setting. Instant consumes events without allocating their animations.

## Verification

`iconic_elements_ui` checks retained control IDs and keyboard focus across repeated
dense-board refreshes, changed status data, hidden-data clearing, hand index shifts,
scroll retention, opponent-only flash placement and shared tracer presentation.
It prints refresh timing as a local measurement rather than a fixed performance
guarantee. Rendered captures cover 1280×720 and 1600×900. The interactions and
privacy checks retain their separate production-input and native-state coverage.
