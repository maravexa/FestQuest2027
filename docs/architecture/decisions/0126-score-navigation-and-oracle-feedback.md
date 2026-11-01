# ADR 0126: Score navigation and Oracle feedback

Status: accepted

Date: 2026-10-30

## Decision

Shared score charts own a bounded horizontal match-domain viewport. Mouse wheel,
trackpad magnification and two-finger pinch zoom around the gesture; dragging
pans, taps select details, and Fit restores the represented range. The score axis
automatically fits the filtered series. Line, Candle and Points are alternate
views of one series, not fabricated independent metrics.

Time filters use only persisted timestamps. All history includes undated legacy
samples and rollups; dated periods exclude them with an explicit note. Match
ordinals, original sample identities, save contents and scoring stay unchanged.
Short landscape uses side-by-side details; narrow portrait wraps controls and
stacks details. Gesture cancellation never selects a point.

Elements campaign clicks use private original clip 15. Oracle fresh claims use
the existing reel loop and settlement cues (2860 and 2867), as an enhancement;
saved fortunes do not replay award audio. Closing cancels owner audio while
retaining the service's already committed, idempotent reward. Pet inspection
reuses the existing detail controller and shows the actual card name. Native
touch owns its action; synthesized mouse duplicates are suppressed.

Keyword-only trait metadata is omitted above the badge row, while conditional
and quantified rules remain. Mutant uses the Entropy orb. Audio continues through
the existing SFX mixer and private asset boundary.

## Validation

The score-history, Oracle, classic presentation and UX29 checks cover gestures,
legacy dates, empty/single/large series, reward replay/cancellation, pet detail
dismissal, campaign admission and description filtering. Rendered viewport
checks supplement these contracts. Simulated touch does not establish physical
Linux touch or Android acceptance.
