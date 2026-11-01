# 0131 — UI36 screen migration

Status: accepted. Extends 0130 after visual approval of the reference.

Migrate the three card/tower games through shared layout components, preserving
legacy defaults for unrelated consumers. Containers own size. A field owns one
font-sizing policy: migrated dropdowns disable their independent height fitting
and refresh face metrics after the semantic font is assigned. Narrow forms stack
labels above values; a label does not compete with its input for the last few pixels.

Menus may use compact panes and scrolling. Battle coordinates and game state remain
unchanged: scalable board artwork is not a reason to scale surrounding actions.
Combat-log summaries may disappear in compact chrome; log access, speed, sound and
exit remain. Results resize existing controls without rebuilding reward state.

Optional editor and battle classes load at their navigation boundary, rather than
through parse-time type checks in a main menu/profile bar. This shifts loading cost;
it does not claim zero first-use latency. Preserve immediate transition feedback.

No saved data/theme conversion or platform-density inference is performed. Existing
UI scale is retained. Explicit reference text scale and simulated viewports are not
proof of Android dp, OS font scaling or physical-touch accessibility.

New screens begin with `shared/ui/design/screen_template.gd` and the acceptance
checklist in `docs/systems/ui/design-system.md`. Register rendered states and actual
interaction checks; source ancestry and containment assertions alone do not pass.
