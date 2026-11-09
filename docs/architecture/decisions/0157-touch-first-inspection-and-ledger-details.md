# ADR 0157: Touch-first inspection and ledger details

Status: accepted

Date: 2026-11-08

Supersedes the scrolling hover and below-card layout policies in [ADR 0156](0156-shared-card-inspection.md). Its native ability classification, observation metadata, hidden-information boundary and equipment ownership remain in force.

## Decision

Transient card inspection uses compact key/value rows beside the 5:7 portrait. Wide layouts use multiple columns; equipment occupies the other flank with contain-fit thumbnails. Hover panels and their card rules do not capture scrolling. Deliberate menu card inspection retains its rules reader. Very narrow layouts scale only the portrait while status text retains UI roles. Adapters supply concise values for native counters, traits and ability roles; full rules remain on the card. No status rows are discarded.

A permanent square is a visual grouping of native objects, not a new game object. A tap with an armed action submits the first legal native target. Otherwise it activates the next available native object, once per tap. Native removal/charge rules remain authoritative. The ready counter reflects native availability rather than temporary presentation locks. Ordinary permanent titles are hidden; player weapons/shields retain their existing presentation. Swipes cannot activate the square.

Shared touch scrolling skips inactive text readers, disabled scroll axes and controls owning their own gestures. This allows the How to Play body to pan and lets charts receive both fingers and releases. Tracker help is selected by input mode and shown only in the help popup.

Score clusters expose aligned OHLC/Δ values and links to their retained samples. Historical rollups cannot recreate individual matches that were not retained. Currency rows show delta, description and time, with metadata expanded lazily as key/value fields. Display-only UTC candles carry the last observed balance through quiet periods; synthetic candles have zero transactions and never enter saved history. Their visible range is clipped before drawing so partial first/last periods remain selectable.

The Oracle button keeps the vision count beside the eye. A UTC deadline drives a clockwise daily progress arc and short remaining time, replaced by the blue reward marker when ready. Ticking the indicator does not read or write profile storage.

## Verification

`android_round33` exercises actual touch input against native permanent stacks for both owners and card variants, sequential activations, help dragging, two-finger chart input, cluster drilldown, transaction metadata, period continuity and Oracle timing. `card_inspection` checks the revised side-panel contract. Rendered checks and physical Android acceptance remain separate.
