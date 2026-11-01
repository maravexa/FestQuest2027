# Version 1 adaptive UI components

The approved reference is `icons_tcg/scenes/ui_reference.tscn`. New migrated UI
uses `shared/ui/design/` tokens and components. Existing unconverted screens remain
legacy; never infer migration from their shared ancestry.

Use `Kit.button`, `Kit.field`, `Kit.tab` and `FactionTile`; callbacks and game data
stay in screen adapters. Layout containers own available space. Keep icon space,
content padding and icon-to-text gap separate. A prominent faction title fits
20/22/24/28/32 steps, consistently across visible siblings. Long labels reflow
before the readability floor. Body text uses stable16-unit type and wrapping.

`Metrics` records explicit density, UI scale and text scale. Physical DPI is not
Android dp. `SafeRegion` converts system occlusion to the active viewport; physical
device acceptance remains required. Do not change battle coordinate transforms to
fix menu typography. `Compatibility` retains existing theme colors while adapting
geometry; it must not rewrite user theme files or authored game data.

## New-screen acceptance checklist

- Register a source owner, game/context, semantic roles and responsive states.
- Use approved spacing4/8/12/16/24/32, panel padding16/24, prominent icon gap16.
- Declare scroll ownership, keyboard-visible inputs and safe close/back routes.
- Test long names and100/150/200% text; hidden controls cannot shrink siblings.
- Test narrow portrait, short landscape, desktop and breakpoint edges; capture
  actual drawable/canvas metrics rather than labelling raw pixels dp.
- Capture settled frames, inspect glyphs/gaps, then exercise pointer, keyboard,
  repeated clicks and close/reopen. A containment assertion is not visual approval.
- Preserve save/reward/action contracts; use isolated profiles.
- Record load/layout costs separately from process startup and test runtime.
- Record source-only/unexecuted/device-only gaps. Do not claim full migration from
  a passing global parser or a shared component's presence.

## Migration integration

Use `screen_template.gd` for a new menu, or the existing `EditorWorkspace`,
`CatalogueShell` and result frame for their respective stateful flows. Do not
rebuild controls on resize: keep draft, selection, reward and focus identity.
`EditorFieldRow` stacks below520 units; dropdown face sizing belongs to the row.
`Compatibility.field` disables the dropdown's independent height-driven font fit.
`SemanticFontGroup` is stable role text, not a width multiplier.

Optional editor classes must not be eagerly parsed merely to compare a UI type.
Use the existing narrow navigation properties/method contracts and load the editor
at the actual open boundary. Report first-use load separately from warm layout.

The production project retains its established stretch/UI-scale policy. Screenshot
fixtures that set content_scale_size equal to window size are logical-unit layout
tests, not Android-density evidence. Reference text scale is separate from whole-UI
scale. Physical OS text scaling and screen-reader acceptance remain device gates.

`tools/ui36_screen_registry.json` owns the audited family registration. Run
`python3 tools/check_ui_design_tokens.py`, `tools/verify_ui36_migration.tscn`, and
relevant game contract suites using disposable profiles. The registry/lint gate
checks ownership and review declarations; it does not certify appearance. A new
screen must add its owner, reference captures and action checks to the review.

Pinned TD inspection uses a bounded scroll viewport at readable text size; hover
remains transparent. Shop previews use a fixed card canvas with uniform scaling,
so card text minimums cannot cause a container/font feedback loop. Input coordinates
continue through Godot's ordinary Control transforms; rules/economy are unaffected.

## Content density and prominent actions

Filter columns measure the largest visible label plus style margins, including a
reserved sort-direction glyph; they are not a fixed four-column assumption.
Faction catalogue tiles use a224-unit content floor with8-unit allocation spacing,
72-unit compact orbs and a12-unit orb/text gap below320 units, retaining readable
20–32 title roles. Desktop deck filters receive1.6 layout shares above1600 units
so two readable faction columns are possible without shrinking the titles.
Bounty grids never allocate more columns than actual posters. Catalogue panes switch
to compact navigation below1000 logical units to protect filter content minima.

Main-menu actions have a distinct prominent-label owner: bounded20–144 type,
fitted to62% of button height and actual padded label width. These buttons opt out
of legacy40-unit sibling normalization. Text cannot inflate the horizontal minimum.
Use `tools/verify_ui37.tscn` and settled desktop/phone renders to verify proportions,
label fit, column density and navigation; containment alone is insufficient.

## Filter accordions and landscape constraints

`design/filter_accordion.gd` owns view-local expansion state for TCG/TD shared
catalogues and IconicElements collection filters. Selection remains in each game's
model; headers show active summaries and original reset actions remain inside.
Manual opening chooses one section; manual closing leaves all closed. Once touched,
viewport changes and data refresh never auto-open or auto-close a section. State
persists for the view's lifetime, not as a new profile preference.

Untouched sections start closed. A conservative settled-height budget may expand
sections on tall windows; a one-way post-layout trim removes any overflow without
oscillating. Short physical or logical landscape uses a scrollable side section
list beside the selected controls, preserving vertical working space. Physical
window height participates because the production keep-height canvas can report
1080 logical units even in a360-pixel-high window. This does not change global
canvas scaling or claim dp/sp equivalence.

Prominent TCG/TD game titles fit their actual column width up to160 logical units,
with a14%-of-height bound and tighter short-landscape cap. Buttons retain their
separate prominent-action fit. Run `tools/verify_ui38.tscn` with isolated profiles
and review both production-scaled3824×1880 and short-landscape captures.

For logical short-landscape catalogues, faction tiles keep20-unit two-line titles
with56-unit orbs and an80-unit minimum height. Reset/season actions remain available
after the controls, so they do not hide the first useful row in a short viewport.


### Catalogue headers and choices
Accordion titles are uppercase,32 logical units in wide headers,26 in ordinary headers and20 in the narrow landscape rail. Summaries align right in their own flexible region; horizontal padding is16 (12 in the rail), with16 units between title and summary. Sort and Display share `filter_choice.gd` state chrome and a reference-grid cell width. TCG Deck, Shop and editor allocate readable three-tile space above2100 logical units on tall windows, or on large physical desktops retaining at least1600 logical units after UI scaling, fitting three readable faction columns. Physical resolution alone never forces three columns when UI scaling reduces usable space.
