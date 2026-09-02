# Text Size & Legibility Audit — 2026-08

Scope: every user-facing text surface, audited layer by layer (Icons TCG in depth, then Icons TD /
Empire Icon / Icon Brawl / Icon Arena, CyberGIRL, and the ff27 overworld). The remediation
standard this audit produced is implemented in `shared/ui/text/` and enforced by
`tools/check_text_standard.py`. This doc records what was found, what the standard is, what has
been refactored, and what remains.

---

## 1. The root mechanism — why text was "too small on some screens"

`project.godot` renders through a **1920×1080 logical canvas** (`stretch/mode = canvas_items`,
`stretch/aspect = keep_height`). Consequences every text decision must respect:

- The viewport's *logical* height is **always ~1080**. Scaling font sizes by
  `viewport.get_visible_rect().size.y / 1080` is a **no-op** (this is why `ThemedDropdown`'s
  "responsive" font machinery never actually fired in-game).
- On windows **taller** than 1080 physical px, the canvas scale magnifies every glyph already.
  Big screens were never the problem.
- On windows **shorter** than 1080 (1366×768 laptops, small windows), every glyph is multiplied
  by `window_h / 1080`. A 10px logical caption is **7.1 physical px** at 768p. **This is the
  "too small on some screens" defect.**
- The Card Detail hover panel read well everywhere not because it was responsive to the window,
  but because `CardDetailCreaturePanel._scale_fonts()` derives every size from the panel's own
  height (name = 3.5% of ~750px ⇒ 26px logical), so nothing in it was ever authored tiny. The
  Active Effects / gear flanks beside it hardcoded 10–11px and a fixed 240px column — tiny at
  1080, illegible below it.

The fix is therefore a **physical-size floor on short windows**, plus **per-role floors** so
nothing readable is ever authored below 12px logical. `UITextStandard.growth_for()` grows text
only as far as it must to keep `MIN_PHYSICAL_PX` (12) on screen, capped at 1.4×:

| Authored | Physical at 768p | Action |
|---|---|---|
| 12px caption | 8.5px | lifted to ~17 logical (11.9 physical) — the actual defect |
| 26px title | 18.5px | **untouched** |
| 72px heading | 51.2px | **untouched** |

The first implementation magnified *everything* uniformly, and that was wrong: it inflated the
campaign board's 72px `BOUNTY BOARD` heading to ~101px, which squeezed the poster row until the
bottom "Wins:" line spilled out of the posters. Large type never had the legibility problem, so
it must not pay for the cure.

---

## 2. Audit headline numbers (pre-remediation)

| Layer | font-size call sites | Distinct sizes | ≤11px must-read sites | Outline coverage | Theme-system adoption |
|---|---|---|---|---|---|
| Icons TCG | 307 (`.gd`) + 3 (`.tscn`) | 22 (9→108) | ~25 flagged | 46 hand-rolled outline sites, widths 2–16 with no size relationship | 2 of ~49 styling files |
| Icons TD | ~30 | 12 | 1 (14px popup subtitle borderline) | HUD partially outlined | menu only |
| Empire Icon | ~60 | 15 | **26 sites at 10–13px in-play** (worst layer) | sparse | menu only |
| Icon Brawl | ~11 | 9 | 0 sizes, but **zero outlines over lit 3D** | none | menu only |
| Icon Arena | ~15 | 11 | 0 sizes, but **zero outlines over lit 3D** | none | menu only |
| CyberGIRL | 100+ | two incompatible scales (11–20 shell vs 20–63 panels) | several (11px in `faint`) | zero outlined titles | legacy CyberDeck bridge only |
| ff27 overworld | 163 + 68 (`MenuStyle`) | 20 | 5 flagged (10px combat popup hint the worst) | 5 of 14 titles; 4 competing HUD outline recipes | 1 file, partially |

Recurring anti-patterns (each appeared 5–20+ times, hand-rolled per file):

1. **Grey ALL-CAPS micro header** — 10–11px `#888888` ("ACTIVE EFFECTS", "ELEMENTAL PIPS",
   "AUTO-SAVE", slot tags). Both below the size floor and below the contrast floor.
2. **Outline-as-fake-bold** — `outline_size` 2/3/4/6/12/16 chosen per file with no relation to
   font size.
3. **10px detail RichTextLabel** — the same 6-line BBCode/no-scroll/fit-content block pasted in
   4+ places.
4. **Sub-#999 de-emphasis greys** — `#444444`, `#666666`, `#80808C`, `#888888`, `#9999A6`,
   CyberGIRL's `faint` (≈`#003D3D` over black) and `disabled` (grey at α0.4) used for text the
   player must read.
5. **HUD text over live 3D with no outline** — all of Icon Arena and Icon Brawl, ff27 vitals and
   interaction prompts.
6. **Alpha-dimmed information** — "ZZZ" sleep marker at α0.5, TD's SPACEBAR hint at α0.45
   (further halved when disabled), locked-state `modulate.a = 0.4` over caption-size text.

Worst single offenders found (all fixed — see §5): TCG guild-select season divider (10px,
`#737373`); gear slot "Empty" (`#444444`); turn-badge caption (9px `#888888`); Empire Icon build
costs (10px); ff27 quick-equip hint (10px, mid-combat); CyberGIRL save-menu section headers
(11px `faint`).

Full per-file tables from the four audit sweeps are preserved in the git history of this doc's
generating session; the enforcement tool (§6) re-derives the live list at any time.

---

## 3. The standard — `shared/ui/text/`

### 3.1 Roles (the only text vocabulary new UI should use)

`UITextStandard.Role`, authored at the 1080p reference, floor-clamped, short-window compensated:

| Role | Base px | Floor px | Outline | Colour | Use for |
|---|---|---|---|---|---|
| `DISPLAY` | 48 | 36 | yes | primary | Hero headings ("SKIRMISH", "VICTORY"). *Not* the 108px branded title words — those stay on `UIThemeMgr.TITLE_WORDS` / `MenuStyle.style_heading_word`. |
| `TITLE` | 26 | 22 | yes | primary | Screen/panel titles. 26 was already the de-facto ff27 convention — now declared. |
| `SUBTITLE` | 20 | 16 | yes | primary | Line under a title; large row names; HUD prompts. |
| `HEADER` | 16 | 14 | no | primary | Panel sub-headers, tab labels, column headers. |
| `SECTION` | 12 | 11 | no | muted | Small ALL-CAPS group label (uppercased automatically). Replaces the 10–11px `#888888` pattern. |
| `BODY` | 15 | 13 | no | primary | Default prose, list rows, effect names. |
| `CAPTION` | 12 | 11 | no | muted | Hints, footnotes, stat sub-labels, empty states. **The smallest role — nothing a player must read goes below it.** |
| `STAT` | 26 | 20 | **always** | primary | HUD counters over gameplay. The outline is non-negotiable: HUD text sits over live scenes. |

### 3.2 Rules

- **Sizes**: `size_for(role, ctrl)` = `base × growth_for(base, ctrl)`, floored per role. Growth is
  1.0 unless the keep_height canvas would push that text under `MIN_PHYSICAL_PX`, and then only
  enough to reach it (cap 1.4×). Never author a literal below 12px for anything a player reads.
  A companion widget that must track its text — a fixed-width column beside a wrapping label —
  sizes itself with `growth_for_role(role, ctrl)` so it gains room exactly when the text does.
- **Outline**: `outline_px(size)` = `max(2, round(size × 0.14))`, colour `Color(0,0,0,0.85)`.
  One recipe replaces the 2–16px zoo.
- **Colours**: `COLOR_PRIMARY #F2F3F7`, `COLOR_SECONDARY #CBD0DD`, `COLOR_MUTED #A9B0C2`.
  Contrast floor for dark-panel text: **luminance ≥ 0.60** (~`#999999`) for greys, alpha ≥ 0.85.
  `ensure_legible()` lifts any supplied colour to the floor. Saturated accent colours (danger
  red, gold) pass on hue. Dark-ink-on-light-plate text (e.g. `TurnCounterBadge` numbers) is
  exempt — it must *not* be routed through `apply()`.
- **Truncation**: prefer `AUTOWRAP_WORD_SMART` over ellipsis for identifying text (card/gear
  names): trimming "Enchanted Earth Corset" to "Enchanted Earth C…" hides exactly the word that
  identifies it. When such a name shares a row with a fixed tag that must not be pushed off the
  edge, an `HFlowContainer` beats a wrapping `Label` in an `HBox` — the tag drops to a second line
  instead of the name claiming the whole row (`aura_slot_display.gd` does this). `clip_text` stays
  off on Buttons (minimum-size collapse; see `concept_art_gallery.gd:151`).
- **Semantic colour in body text**: stat modifiers and element names inside card rules text are not
  styled by hand — `CardTextMarkup.colorize()` paints them from `Constants.STAT_COLORS` /
  `Constants.ELEMENT_COLORS` at paint time, so authored `.tres` text and mod-authored JSON text get
  the same palette with no BBCode in the source. Element tokens carry a luminance-chosen contrasting
  border rather than a lifted hue: `ensure_legible()` is the rule for *reading* greys, but an
  element must keep its identity colour, so the border carries the legibility instead. See
  `docs/ICONS_AND_MINIONS.md` → "Card text colouring".

### 3.3 Three consumption tiers

```gdscript
UITextStandard.apply(label, UITextStandard.Role.BODY)        # one-shot style
UITextStandard.attach(label, UITextStandard.Role.CAPTION)    # + live re-style on window resize
var l := UIText.make(UITextStandard.Role.TITLE, "Settings")  # self-managing Label subclass
```

`attach()` adds an internal child responder that re-applies on window `size_changed` (and on
`UIThemeMgr.theme_changed` when a context is set) and dies with the label — safe for retrofits
without changing node types. `UIText` / `UIRichText` are for scenes and new code. Opts:
`color`, `outlined`, `scale`, `context`, `base_size` (replace the role's authored base while keeping
its behaviour — the floor scales with it; this is how `MenuStyle.style_heading` keeps its explicit
size argument), `keep_size` (widget has its own scaling, e.g. `card_slot`'s `_scaled()`),
`keep_color` (widget manages per-state colours, e.g. category tints).

> `attach()` assigns role/opts **before** parenting the responder. `add_child()` runs `_ready()`
> synchronously when the host is already in the tree, so parenting first would fire a stray
> default-styling pass — which is exactly how `keep_size` / `keep_color` were silently defeated
> before `tools/verify_text_standard.tscn` caught it.

### 3.4 Per-layer overrides (mini-game styling stays possible)

Every role resolves through the **existing** Unified Theme Editor plumbing before falling back to
the standard: `apply(..., {"context": &"tcg_play"})` consults
`UIThemeMgr.get_text_style(context, &"text_<role>")` (keys `text_display` … `text_stat`). A
`UITextStyle` committed on a context's theme overrides colour/outline, and pins the size if its
`font_size` > 0. No committed style ⇒ the standard. This is the same mechanism the title words
and SHOP/DECK buttons already use, so "Save to Core" and live preview work unchanged.

---

## 4. Remediation performed (this pass)

### Icons TCG — the named complaint, fixed at the source
- **`card_preview_controller.gd` / `aura_slot_display.gd` / `gear_slot_display.gd` /
  `turn_counter_badge.gd`**: the Active Effects and gear flanks are fully on the standard.
  Headers → `SECTION` (was 11px `#888888`); effect/gear names → `BODY` + standard outline;
  relations, categories, detail RTLs, pips → `CAPTION` (was 10px); "Empty" → muted (was
  `#444444`); badge caption → `SECTION` (was 9px `#888888`). Flank column widths now multiply by
  `UITextStandard.scale_factor` so the responsive fonts get matching room.
- Board & battle chrome: hand/board fallback card names 10–11 → 12 (both fixed and `_scaled`
  paths), stun/frozen overlay 11 → 13, "ZZZ" sleep marker α0.5 → 0.95 + outline, "Hand: n/7"
  11px grey → responsive `BODY`, deck/graveyard headers and last-card text → muted, gear-type
  ghosts `#888888` → muted (in both `card_slot` and `hand_card`).
- Card face (`card_detail_creature_panel.gd`): pre-scale fallback sizes floored at 12 (runtime
  `_scale_fonts` still owns live sizes), flavor text 9px/α0.9 grey → 11px legible grey, stat
  sub-labels `#666666` → muted.
- Menus/meta: guild-select season divider (10px `#737373` — the layer's worst) → `SECTION`;
  deck-builder hints 11 → 12 + muted; card-browser guild filters 11 → 12, count label → muted;
  slot-machine and post-game reward card names 10 → 12; post-game subtitle/stat rows 12/`#B3` →
  13/`#C7`; deck-stats KPI sub-labels 11 → 12; multiplayer browser/lobby column headers,
  campaign hint, profile hint, bracket "VS", leader seam text → muted.

### Other mini-games (base-template adoption)
- **Empire Icon**: `EIWidgets.make_label` → `HEADER` role, `make_small_center_label` → `CAPTION`
  role, `make_cost_label` → `CAPTION` + outline — every EI surface built from the kit now tracks
  the standard automatically. Build-cost RTL 10 → 12, name strips 12 → 13, hotkey badges 11 → 12,
  building-panel 11px cluster (6 sites) → 12 + muted hints, research-tree item names 11 → 12,
  hover-popup body 13 → 14.
- **Icon Arena**: `_hud_label()` now applies the standard outline + `ensure_legible` to every
  HUD label (the whole HUD/scoreboard flows through it); scoreboard headers → muted.
- **Icon Brawl**: new `_outline_hud()` helper applies the standard outline to fighter names,
  damage %, stocks, and the status/controls line; stocks tint lifted.
- **Icons TD**: SPACEBAR hint α0.45 → 0.9 (disabled state still dims via modulate);
  `TDPreviewPopup.MUTED_COLOR` and campaign locked-name/lock-line greys lifted.

### CyberGIRL
- Save-menu section headers 11px `faint` → 13px `dim`; mods ON/OFF indicator `disabled` (α0.4)
  → `dim`; inventory count/info greys, save/load separators, DataShard locked names `#888888`,
  shell 11px headers/hints → 12 + muted.

### ff27 overworld
- Quick-equip popup: 10px hint → responsive `CAPTION`, inactive tabs → muted.
- The seven hand-rolled 26–30px gold panel titles (pause, controls, video, performance, station,
  script forge, character level) → `TITLE` role via `attach` (adds the standard outline +
  responsiveness, keeps the gold).
- HUD interaction/build prompts (previously theme-default, no outline, over live 3D) →
  `SUBTITLE` role.
- Blacksmith stat-comparison rows 11 → 12; script-forge 11px hint + `#80808C`/`#999999` greys →
  muted; skill hover cost/requires/description 12 → 13 + lifted grey; character-creator hint
  grey (7 sites) → muted; performance-panel notes → muted.

**Verification**: `godot --headless --editor --quit` compiles clean after every batch;
`tools/check_text_standard.py` reports **0 errors** (57 warnings remain, all on dev-only
editor/sandbox surfaces).

---

## 4b. Follow-up fixes (2026-08, post-Phase-B review)

Five issues found on review of the Phase A/B pass:

1. **Shop BUY/SELL buttons** (`deck_builder_controller._make_shop_action_button`) — the doubloon
   cost read as a 15px footnote under a 24px title. Both are now one matched pair on the TITLE
   role at a shared `SHOP_ACTION_FONT_SIZE`, same size and same outline weight, with the coin
   scaled to the text it follows and the button's minimum height derived from the pair.
2. **Campaign bounty posters** — the "Wins: N%" line was a fixed 26px while the "Spins:" line
   above it is normalized across all posters to whatever shared size fits the narrowest one. The
   wins line now *adopts the resolved spins size* after that normalization pass, so the two match
   at every window width, and its row grows with it so it can no longer spill out of the poster's
   foot.
3. **Card-browser filter buttons** (type / rarity / guild / sort — the shared grid behind the card
   picker, shop and deck builder) are upper-cased: they are labels, not prose.
4. **Compensation reworked to a physical floor** (see §1) — the direct cause of the poster
   spilling, and a latent risk to every layout tuned around large type.
5. **Card hover preview sizing regression** — see below.

### The hover-preview regression, and the Godot rule behind it

**Symptom:** the first hover in a match covered the screen; the second was smaller but still
wrong; the third was correct.

**Cause:** wrapping text cannot report the height it needs until it has been laid out once **at
its real width**. On the frame a column is filled, every line measures as though the column were
zero-wide, so the demanded height is enormous. Measured on a fresh match: the Active Effects
column asked for **1162px where it truly needed 271**; the card column **1124 against 356**. The
`PanelContainer` framing them honoured those minimums. Each later hover was less wrong only
because the columns had gradually retained a laid-out width.

**What did not work** (both kept, but neither is sufficient alone):
- Pinning each label's width before filling it shrinks the transient (3970px → 1162px) but cannot
  remove it — the engine still needs one layout pass.
- Deferring the reveal by a frame does nothing: a hidden control never lays out, so the inflation
  simply moves to the moment it is shown.

**The fix** is structural, and the same trick `card_slot.gd` already documents for its
`_frame_host`: put a plain `Control` between the panel and the columns. `Control::get_minimum_size()`
ignores children — only `Container`s aggregate them — so the host reports zero and the columns can
no longer inflate the panel that frames them. The panel's own computed size is then authoritative,
which is the intended design anyway: the effects column already caps itself at `MAX_AURA_ROWS` and
folds the remainder into a "+N more" line rather than growing.

**General rule:** never let content minimums drive a container whose size you compute yourself.
Insert a plain `Control` to break the propagation.

## 4c. Symbol glyphs — why the web build shipped hex boxes

A separate legibility failure from everything above, and one that only appears on one platform.

**The mechanism.** The engine's default theme font is Open Sans SemiBold. It contains **none** of
the geometric or arrow glyphs this UI is built out of — measured: **57 of the 74 non-ASCII
characters** used in user-facing strings were missing, from the Campaign board's `◄ ►` paging arrows
to the card slot's `●` pips, the deck builder's `▲ ▼` sort carets and every `✓` and `✕`.

That is invisible on desktop, because when a glyph is missing Godot's TextServer quietly borrows it
from a **system** font — DejaVu on Linux, Segoe UI Symbol on Windows. A browser tab has no system
fonts, so the same glyph renders as Godot's `.notdef`: a box with the codepoint printed inside it.
The web build shipped with those boxes on nearly every screen. The same failure is possible on a
stripped-down Windows or Android install, which is why the fix is not web-gated.

**The fix.** Ship the glyphs. `assets/fonts/` holds three Noto subsets (SIL OFL 1.1) carrying only
the 49 glyphs the default face lacks — **14.7 KiB in the pack** — and `shared/ui/text/ui_symbol_font.gd`
installs them as a fallback **chain** on `ThemeDB.fallback_font` from `UIThemeMgr._ready()`, before
any screen is built. A chain of three rather than one merged file: merging faces with different
`unitsPerEm` misaligns their glyphs, while Godot's fallback list is free to extend.

Coverage went **17/74 → 66/72**. The six still missing (`✨ 🌀 🌐 🌱 🎲 💾`) are colour emoji with no
monochrome Noto equivalent, and all six appear solely in overworld and editor dev tools that only
the full desktop build ships — where the system fallback exists anyway.

### The trap inside the fix

Adding those fallbacks the obvious way **broke every menu in the game**, and the symptom pointed
nowhere near the cause: menus appeared zoomed into the centre with the top bar off screen, on every
build, which reads as a window-scale or stretch-mode fault.

`Font.fallbacks` is not a free addition. TextServer resolves ascent and descent across the **whole
chain**, taking the maximum — so a fallback face with taller vertical metrics makes every Label in
the game taller. Noto Sans Symbols' are 47% taller than Open Sans':

| | ascent @24 | descent @24 | line height @24 | Label min height |
|---|---:|---:|---:|---:|
| Open Sans SemiBold alone | 26 | 8 | **34** | **34** |
| with the raw Noto subsets | 36 | 16 | **50** | **50** |

Every container's minimum size grew with it until a root column no longer fitted 1080 px and
overflowed. `tools/build_symbol_fonts.py` therefore re-stamps each subset's `hhea` and `OS/2`
metrics with the base font's exact em fractions (2189 / −600 over 2048 unitsPerEm) before saving.
Glyph outlines are untouched: vertical metrics describe the **line box**, not the drawing.

**Any future fallback must be metric-neutral.** `tools/probe_font_metrics.tscn` compares the chain
against the bare font across 12 sizes and fails if a single pixel moves;
`tools/probe_menu_fit.tscn` asserts the title screen still fits its viewport with the top bar
reachable. Run both after touching `assets/fonts/`.

**The rule this adds.** Before using a new non-ASCII glyph in user-facing text, check it renders:

```bash
godot --headless tools/probe_font_coverage.tscn    # lists what the font chain cannot draw
tools/build_symbol_fonts.py                        # re-subset after adding one
```

Two of the glyphs found by that scan were simply the wrong character rather than a missing one —
`＋` and `－` (U+FF0B / U+FF0D) are **fullwidth** forms meant for CJK text, used as decorative
bullets in the profile creator and the shipyard menu. They were replaced with `+` and `−`, which
Open Sans has. Prefer a character the base font already carries; reach for the fallback only when
the shape genuinely is not there.

## 5. Enforcement

- **`tools/check_text_standard.py`** (`--strict` for CI): flags literal font sizes < 12 and
  too-dark grey / low-alpha `font_color` literals across all gameplay layers. Dev surfaces
  (`sandbox/`, `*_editor.gd`, debug consoles, theme editor) report as warnings. Escape hatch for
  legitimate cases (dark ink on light plates): end the line with `# text-standard: allow`.
- **Review rule**: new UI text picks a `UITextStandard.Role`; a raw
  `add_theme_font_size_override` with a literal int needs a reason (a widget with its own
  scaling system — `card_slot`/`hand_card` `_scaled()`, `CardDetailCreaturePanel._scale_fonts`,
  chart canvases — or a dev tool).
- **Computed sizes** (added when the checker learned to read `maxi(N, …)` expressions): a size the
  code *computes* can sit under the floor even when no literal does, so the checker now reports the
  worst case. Three were found on the first run, and they resolve three different ways — the useful
  precedents:
  - `game_board_controller._on_timer_resized` — the LAN turn-clock square. `maxi(8, …)` was a guard
    for the frame's first un-laid-out pass, never a rendered size (the square tracks the board slot,
    so it resolves to ~20-40px). **Raised to the 12px floor**: nothing visible changes and the
    transient state can no longer paint sub-legible text. *A defensive floor should be the standard's
    floor.*
  - `CardDetailCreaturePanel._inline_font_size` — the inline stat editor. This is an editing
    affordance laid OVER the card, not part of its composition, so the `_scale_fonts` exemption does
    not cover it: it now takes `growth_for()` compensation. *The exemption is for composition, not
    for everything inside a composed widget.*
  - `CardDetailCreaturePanel`'s season chip — `maxi(7, …)` inside a SQUARE badge matched to the
    living badge. "MOD" at 12px is ~24px wide against a 21px square on a small preview, so the floor
    would overflow the badge it labels. **Allow-tagged** with that reason. *Sub-floor is acceptable
    when geometry makes the floor impossible — but say why, on the line.*
- **`tools/verify_text_standard.tscn`** (`godot --headless tools/verify_text_standard.tscn`) —
  76 runtime assertions: the role table's floors and contrast, the outline recipe, `ensure_legible`
  against the audit's actual offenders, that `attach()` stamps what `size_for()` computes, that the
  opts (`keep_size` / `keep_color` / `base_size` / explicit colour) each do what they claim, the
  short-window compensation maths, and that a committed `UITextStyle` overrides the role while the
  zero-defaults defer. It earns its keep: it caught a bug a clean compile could not see —
  `attach()` parented its responder *before* assigning role/opts, so `_ready()` fired a stray
  default-BODY styling pass that silently defeated `keep_size` and `keep_color` (the correct
  `apply()` then skipped the very dimension the stray pass had overwritten).
- **`tools/verify_scripts_parse.tscn`** — force-loads every script; the gate `--editor --quit` is
  not (see Phase C fallout). Run it after any broad refactor.
- **`tools/verify_shared_widgets.tscn`** — runtime checks for the Phase D components
  (PauseOverlay extras, MatchResultOverlay shapes, HoverInfoCard refresh-safety, EditorWidgets).
- Run these checkers after UI work, the way `set_art_compression.py --check` is run after art drops.

---

## 6. Remaining work (proposed phases)

### Phase A — high-value adoption ✅ DONE (2026-08)

- [x] **`MenuStyle.style_heading`** delegates to the standard. It keeps its `font_size` argument
      (callers pass 72 / 64 / 56 / 52 / 48 / 44 / 42 / 40 / 36 / 26 / 22) via the new `base_size`
      opt, and in exchange every heading in the project gains short-window compensation and a
      size-proportional outline instead of the flat 3 px it used to stamp on a 22 px sub-heading
      and a 72 px title alike. ~14 call sites inherited this without edits.
- [x] **`ToastNotifier.make_panel`** (loot toasts, shared with the mini-games) → BODY + CAPTION.
      The caller-supplied accent (rarity/guild tints) now passes through the legibility floor.
- [x] **`FormBuilder.section()` / `field_row()`** → SECTION + HEADER roles. `section()` also stops
      re-declaring the accent gold and uses `MenuStyle.COIN_GOLD`.
- [x] **`TDPreviewPopup`** — the four size consts became roles; the subtitle, facts line, ability
      names, stat rows and keyword note (previously unoutlined 14–16 px over the live field) are
      outlined; the inactive stance heading's `darkened(0.35)` tint (≈`#96322A` / `#2C58A6`) now
      goes through `ensure_legible`.
- [x] **ff27 HUD over live 3D** — `compass_bar` cardinals and guild POI tags (guild colours are
      content-driven, so they are floor-lifted rather than trusted) and the vitals captions +
      effects line are now outlined HEADER/BODY.
- [x] **New `UIStatRow`** (`shared/ui/text/ui_stat_row.gd`) — the shared "name …… value" readout.
      `perf_hud` (outlined; it is an always-on overlay) and `overworld_performance_panel` both
      adopted it, collapsing two implementations at 13 px and 14 px with different label greys.

### Phase B — theme-context wiring ✅ DONE (2026-08)

The eight `*_play` / `*_profile` contexts were **write-only**: the Theme Editor could edit them but
nothing read them. They are now live.

- [x] **Role keys are editable.** The Theme Editor grows a **"Text Roles"** section listing all
      eight tiers per context. Role groups hide the box fields (these are labels, not buttons) and
      relabel the zero-means fields — "Font Size (0 = responsive)", "Outline Width (0 = role
      default)" — because for these keys a zero **defers to the role** rather than meaning "none".
- [x] **Defaults defer.** `UITextStandard.default_role_styles()` emits `font_size = 0` and
      `outline_width = 0` so listing the keys changes nothing until a value is committed; only the
      colours carry live values. Committing a non-zero size deliberately pins that text and takes
      it off the responsive path.
- [x] **Layer entry points pass their context**, so one edit restyles a whole surface:
      `EIWidgets` (`empire_play` — the entire EI HUD, build bar and action popups build through
      it), `IAMatchController._hud_label` (`arena_play` — the whole Arena HUD/scoreboard),
      `IBMatchController._outline_hud` (`brawl_play`), `TDBattleController._stat_label` +
      `TDPreviewPopup` (`td_play`), and the TCG battle preview widgets — `CardPreviewController`,
      `AuraSlotDisplay`, `GearSlotDisplay`, `TurnCounterBadge`, `BottomBarController` (`tcg_play`).
- [x] **`brawl_play` got an entry point.** It previously had *no* reference anywhere in the repo;
      the Brawl pause menu now carries a Theme button mirroring Arena's, so the context it reads is
      also reachable.

**Two architectural findings from this phase, both load-bearing:**

1. **`UIThemeMgr` must not depend on `UITextStandard`.** Seeding the role keys inside
   `default_text_styles()` looked natural, but an autoload cannot rely on `class_name` globals
   being registered when it runs: it threw `Nonexistent function 'default_role_styles'` five times
   at `_ready()` under `--script` (the gotcha in `tools/tcg_sim/README.md`), which would have
   broken theming for every headless tool. The role defaults now live with the roles, and the two
   consumers apply them — `UITextStandard.apply()` when `get_text_style` returns null, and the
   Theme Editor when it seeds a field group. The manager stays a generic theme store.
2. **GDScript static functions are unreachable under `--script`** in Godot 4.7 — every call
   reports `Nonexistent function '<name>' in base 'GDScript'`, whether through the `class_name` or
   a `preload()` const, while script *constants* resolve normally (which makes the breakage look
   selective). Since `UITextStandard`'s whole API is static, its verifier is a **scene**
   (`tools/verify_text_standard.tscn`), not a `--script` tool.

### Phase C — CyberGIRL reconciliation ✅ DONE (2026-08)

**The design question was settled by measurement, not opinion.** The audit flagged "two
incompatible size scales" (an 11–20px device shell hosting 20–63px panels) but could not say which
was right, because the CyberGIRL renders through a `SubViewportContainer`. If that container
magnified its viewport, the shell's small type would have been correct and the panels wrong.
Instantiating the overlay headless and reading the real numbers settled it:

```
SVContainer : size=(1920, 1080)  stretch=true  shrink=1
SubViewport : size=(1920, 1080)
MAGNIFICATION = 1.0
```

`stretch = true` **resizes** the SubViewport to the container rather than scaling it up — the
scene file's `1280x720` is a design-time default that never survives to runtime. So CyberGIRL text
renders 1:1 with every other layer, both scales were measured against the same pixels, and the
discrepancy was real. Both now collapse onto the one role table.

- [x] **One scale.** Every text site in `cyber_girl/` is on a role — `grep add_theme_font_size_override
      cyber_girl/` returns **0**. The shell's 11–14px text came up to the CAPTION/BODY/HEADER
      floors; the trade view's blanket-multiplied 27/29/32/34/36/39/41/63 came down to the same six
      sizes the shell uses (34 sites in `inventory_panel.gd` alone).
- [x] **Colour stays cyan.** Roles are attached with `keep_color` (or an explicit palette colour),
      so the role supplies size + outline while `CyberDeckThemeMgr` keeps supplying colour. Taking
      the role's neutral grey would have turned the whole device off-palette — the one thing this
      refactor must not do.
- [x] **The seven theme-orphaned files are connected.** `LoreViewerPanel`, `SetRow`,
      `WikiPanel`, `WikiArticleView`, `DataShardUI` and `save_load_panel` now attach roles *and*
      follow `CyberDeckThemeMgr.theme_changed`, so switching the CyberGIRL theme finally reaches
      them. Previously they kept the engine's default white text inside a cyan device — the Wiki
      tab did not read as CyberGIRL at all.
- [x] **Palette semantics enforced.** `faint` and `disabled` are chrome (separators, borders,
      plates); text de-emphasis is `dim`. Swept across the save menu, save-slot cards, crafting
      hub, mods panel and the inventory filter buttons.
- [x] **Locked/unlocked states carry their contrast on the PLATE, not the text.** The standing rule
      for any "this is not yet earned / not yet available" row, set by `AchievementButton` and to be
      followed by anything similar: dim the text only as far as the 0.60 luminance floor, then spend
      the rest of the contrast where no floor applies — a plate darker than the page behind it, a
      border that nearly vanishes, and a heavily `modulate`-dimmed icon. Locked achievement rows
      read as though a translucent black scrim sits over them while their unlock instructions stay
      readable. This is the direct lesson of defect class 6 above (`modulate.a = 0.4` over
      caption-size text) and of the campaign / DataShard locked-name greys §5 had to lift: a locked
      row is exactly the row whose text the player still has to read.

Left deliberately: the stale `theme_override_font_sizes` still sitting in the CyberGIRL `.tscn`
files. They are dead at runtime (the code attaches a role over them) and editing scene properties
carries more risk than the tidiness is worth; the same design-time-duplicate wart is noted for
`tcg_main.tscn` in §5.

### Phase C fallout — the verification gate was lying

The CyberGIRL sweep briefly shipped a script that used `CG_TEXT_CONTEXT` without declaring it (a
patch script's own guard saw the identifier in the code it had just written and skipped adding the
declaration). **`godot --headless --editor --quit` reported that project as clean.** Nine scenes
were broken.

Probed deliberately afterwards: an undeclared identifier and a call to a static function that no
longer exists **both pass the editor import pass silently**, and only fail when something actually
loads the script. This invalidates the claim CLAUDE.md used to make about that command, which is
now corrected.

`tools/verify_scripts_parse.tscn` force-loads all ~720 project scripts and reports what fails. On
its first run it immediately surfaced **four scripts already rotted by API drift** and never
noticed: `bracket_selector.gd` (calls `BracketProgress.get_progress()` / `.create_for()`, neither
of which exists), `tcg_test_match.gd` (`TCGCardInstance.from_definition()`, renamed to
`create_from_definition()`), `character_phase0_demo.gd` (passes a `SubViewport` where `assemble()`
wants a `Node3D`), and `veg_promotion_test.gd`. They are unrelated to this audit and are carried
as a documented `KNOWN_BROKEN` baseline so the gate is usable now while the debt stays visible.
**`bracket_selector.gd` is a real screen, not a dev tool — worth a look.**

### Phase D — structural dedup ✅ DONE (2026-08)

- [x] **`PauseOverlay` adopted** by Empire Icon, Icon Arena and Icon Brawl (Icons TD already used
      it). All three had rebuilt the same dimmer, 340×220 centred panel and button column; Brawl's
      even used a bespoke stylebox instead of `MenuStyle`'s popup frame, so its pause menu did not
      match the other games. What actually differed was **one control each**, so the shared overlay
      grew `add_extra()` — Arena's third-/first-person toggle and Brawl's AI-opponent switch now
      sit in the standard menu. Adopting it also gives all three the Settings and 3D Objects
      entries they never had.
- [x] **New `MatchResultOverlay`** (`shared/ui/`), replacing three hand-rolled end screens whose
      headline was 32 px (EI), 40 px (Brawl) or 96 px (TD), in two different greens and two
      different reds, with only TD dimming the match behind it. `td_result_overlay.gd` — which had
      carried a note proposing exactly this — is deleted. It takes `stars_text` as a **String**
      rather than a star count, so `shared/` does not reach into a mini-game for `TDFormat`.
      **Since 0.5.2 it is content-only**: the layout moved to `VictoryScreenFrame`
      (`shared/ui/victory_screen_frame.gd`), the full-screen five-band end-of-match screen that
      Icons TCG's `PostGameController` also subclasses. Every size on that screen is a role with a
      `base_size` override (96 px result word, 30 px column headers, 34 px action bar), and its
      `text_context()` hook routes a layer's text through its own `*_play` theme context.
- [x] **New `HoverInfoCard`** (`shared/ui/`), adopted by the Empire Icon match hover and the EI
      HUD's build-details card. `set_header()` is assignment-only and `set_body_text()` reuses one
      label, because a hover card refreshes every tick — a rebuild-per-call API would have churned
      nodes continuously. **`TDPreviewPopup` deliberately keeps its own body:** its tower view is a
      two-column ATTACK/DEFENSE comparison with live per-frame fields, a genuinely different widget.
      Forcing it through a generic card would have traded real duplication for a worse abstraction.
- [x] **New `EditorWidgets`** (`shared/ui/`) — the five authoring tools' private copies of
      `_mini_label`, `_set_status`, `_labeled` and the section header now delegate to one kit. Each
      tool keeps its own accent (the kit takes it as an argument), so the three mutually
      incompatible section-header styles collapsed without flattening five layers into one palette.
- [x] **`ResponsiveFontGroup` boundary documented.** It stays: it answers "shrink these controls
      until they FIT this box", which is a different question from the standard's "how big should
      this role of text be". Text that must fit a box wants both — register the role's size as the
      base.

**The lint baseline is now 0 errors and 0 warnings.** The audit had predicted the editor kit would
clear most of the 57 warnings; measuring showed that was wrong — 44 of them were in the two Icons
TCG **sandbox debug editors**, which the kit does not touch. Those were cleared directly (an 11px
cluster and amber headers at alpha 0.8), and the last 13 were editor hint lines lifted to the
muted floor. A zero baseline is what makes the check useful: the next warning is a real one.

### Explicit non-goals
- The 108px branded title words, `FloatingCombatText` (contrast-aware by design), chart canvas
  glyphs (geometry-derived with 9px floors — acceptable, axis text is decorative), and the
  `Label3D` world-prompt standard (20px / outline 8 — already consistent; a separate system by
  design per `docs/OVERWORLD_UI_REFACTOR.md`).
- `tournament_bracket_view`'s 6px zoomed-out names: canvas-zoom-dependent by design; names are
  readable at interaction zoom.
- Black steal-text (`STEAL_TEXT_COLOR`): `FloatingCombatText` swaps to a white outline for dark
  colours — legible by mechanism, thematically black on purpose.
