# ADR 0165: Shared action buttons and bounded UI migration

Status: accepted

Date: 2026-11-10

## Decision

Use a reusable native Button subclass for ordinary menu/editor actions. Keep
MenuStyle, UIThemeMgr and UITextStandard as the style/text owners. Hosts choose
an explicit theme context; optional overrides retain sensible dimensions and
centered text by default. Close/exit/back/cancel actions retain red semantics;
mod authoring/navigation retains orange. Ordinary controls inherit their host
context. Equivalent actions keep their meaning across theme refreshes.

Optional passive end widgets belong to the button. Reserve equal space on both
sides so unequal badges never shift the text off its true center. Preserve focus,
hover, disabled/pressed and touch/controller release/drag-cancel behavior through
native BaseButton. Reject externally owned widget transfers rather than freeing
or reparenting another screen's control. Keep a minimum readable action area;
constrain end content instead of allowing it to obscure the label.

AudioMgr's existing idempotent global BaseButton hook remains the single click
owner. Support explicit sound/handler overrides and runtime opt-out without double
handlers after reparenting. Elements routes its private click through that seam;
public buttons retain the shared click/back/toggle defaults. Do not layer a second
private click over the global sound. Independent interactive controls belong beside
an action rather than inside its passive badge slots.

Migrate a bounded set: shared editor workspace actions, scoped Mods actions,
Elements campaign action/Oracle buttons and radio transport/Close. Preserve other
consumers and native glyph-specific ProfileBar controls. This is not a universal
rewrite of every panel-button or authored scene.

Battle Radio keeps centered playback controls and the right-hand visualizer and
palette selector rows. Use compact single-line cells with real content-driven
height, clear sibling bounds, and responsive role text. Playback/mixer ownership
and music continuation on dismissal remain unchanged.

Campaign reward presentation must distinguish win currency, entry-fee refund
and reel-pair bonuses using the existing policy and frozen settlement. Do not
change reward tables, RNG draws, receipt identities, settlement writes or replay.
A quoted 100-HP full-health mastery amount is not the whole result credit.

## Verification boundary

Check actual production screens at 1280×720, 1920×1080, 1024×600 and 1024×768
using the real stretch policy, plus enlarged/handheld text simulation. Verify
button semantics/theme refresh, unequal widgets and long labels, sound exactly
once, native input/cancellation, radio geometry and reward decomposition with
failed/duplicate/restarted settlement. Render whole screens; source/synthetic and
Linux results do not certify physical Android. Mara's code35 Android smoke report
is encouraging but does not establish exhaustive device acceptance.

The Testing Editor follows this batch as a separate phase, then the larger S25
conversion/unlock/carousel work. Neither is claimed by this decision.
