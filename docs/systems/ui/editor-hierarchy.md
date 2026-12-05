# Editor choice rows and visual hierarchy

The Character Creator and Icons Card Editor opt into the shared roles in
`shared/ui/design/editor_hierarchy.gd`. Do not use them to repaint the whole
game. The editor still owns its accent and uses the existing responsive font
and safe-area components.

- Use an accent and a group boundary for categories, muted readable ink for
  field labels and help, and bright ink for the value actually in use. Selected
  category, committed value and keyboard focus are three different states.
  Show a shape or underline as well as color so color is not the only cue.
- Keep a cycler's label and current value together. Keep previous and next
  adjacent in one control strip, not on opposite sides of the inspector.
  Palette-backed choices offer a center grid button and show their current
  swatch beside the value. Keep exact/custom color editing available when the
  field already supports it.
- The palette should have a named group, direct selection, a shape/mark for
  the actual selected color and an independently visible focus ring. Back
  closes the palette before the creator and returns to the opener. Retain
  the live model when the safe rectangle fits both surfaces.
- In Icons, make real form boundaries visible; keep domain-specific colors
  for distinctions such as attack and defense. A gold title alone is not a
  substitute for grouping related fields. Preserve the card preview and the
  existing editor workflows.

The comparison is based on the [REDstreams Update 2.2 appearance-row frame](https://i.playground.ru/p/MSFCjurCjZAGsYheFsG5BQ.png)
and an [in-game hair-color grid screenshot](https://images.cgames.de/images/gsgp/287/cyberpunk-2077-charakter-editor_6122824.jpg).
The first screenshot is marked pre-release. The references illustrate the
relationship of rows, arrows, grids and model; no external game artwork belongs
in this project.

For review, keep desktop and 1280×800 captures of the normal editor and an open
choice, at normal and enlarged UI settings as applicable. Verify that each
active control remains easy to locate after scrolling, resize, select and
cancel. Test keyboard and synthetic pad input independently of screenshots.
A window at handheld dimensions is not a test on physical hardware.
