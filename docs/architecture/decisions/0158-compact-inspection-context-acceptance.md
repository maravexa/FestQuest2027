# ADR 0158: Compact inspection and context acceptance

Status: accepted

Date: 2026-11-09

Clarifies the sizing policy in [ADR 0157](0157-touch-first-inspection-and-ledger-details.md). Its fixed side arrangement, input ownership, native rules, metadata and persistence decisions remain in force.

## Decision

Shared inspection retains the established TCG widths: status 240 and equipment 200 logical pixels at the reference scale, following the shared text-role growth. Narrow canvases reserve room for the portrait and may reduce these preferred widths. Spare viewport width does not expand the flanks. Each flank's height follows visible content and style margins, independently of portrait height. Dense statuses may use two columns inside the same width. All rows remain represented; hover does not require scrolling. On a genuinely narrow canvas, both flanks stack in one compact column beside the portrait, freeing card width without placing statuses below it. The portrait uses a stable internal card canvas and retains 5:7 geometry.

Both primary score/currency tracker Close controls and their help dismiss actions use the shared red exit style. Currency has no special neutral-close exception.

The [game-wide UI acceptance criteria](../../systems/ui/themes.md#ui-change-acceptance) apply by default. Whole-screen Oracle and match contexts, real project canvas scaling in landscape, a separate genuinely narrow-canvas stress mode, handheld text simulation, sparse/dense effects, equipment artwork and control accessibility complement geometry checks. Tests must constrain preferred widths and content-driven heights, rather than accepting any rectangle that fits in the viewport. Synthetic input and desktop rendering are explicitly separate from physical Android acceptance.

## Verification

`inspection_context` mounts the production Oracle and both game battle surfaces and inspects through their actual preview owners. It checks preferred flank widths, content fit, empty-area avoidance, aspect/containment, dismiss paths, surrounding controls and tracker styling under the real canvas policy. Whole-screen rendered evidence and physical-device review remain distinct.
