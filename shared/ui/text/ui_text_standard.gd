## UITextStandard — the project-wide text legibility standard (see docs/TEXT_LEGIBILITY_AUDIT.md).
## All methods are static so this can be used without instantiation, exactly like MenuStyle.
##
## One role table replaces the ~20 distinct hardcoded font sizes the 2026 text audit found across
## the layers. Every role carries: a base size authored at the 1080p reference height, a floor the
## size never drops below, whether it is outlined by default, and its standard colour.
##
## RESPONSIVENESS — how it actually works in this project: project.godot stretches through a
## 1080-tall `canvas_items` + `keep_height` logical canvas. Windows TALLER than 1080 physically
## magnify every glyph already, so no growth is needed there. Windows SHORTER than 1080 shrink
## every glyph by window_h/1080 — a 10px logical caption is 7.1 PHYSICAL px on a 1366×768 panel,
## which is the "too small on some screens" defect the Active Effects preview shipped with.
## Do NOT scale by viewport.get_visible_rect() — under keep_height that height is constantly 1080
## and the factor is inert (the trap ThemedDropdown fell into).
##
## The compensation is a PHYSICAL FLOOR, not a magnifier. Text only grows as far as it must to
## keep MIN_PHYSICAL_PX on screen, so:
##   - a 12 px caption at 768p (8.5 physical) is lifted to ~17 logical — the actual defect, fixed;
##   - a 26 px title at 768p (18.5 physical) is already clear of the floor and is left ALONE;
##   - a 72 px heading is never touched at any window size.
## Uniform magnification was the first attempt and it was wrong: it inflated headings 40% and
## burst layouts tuned around them (the campaign bounty board's poster row spilled its bottom
## line). Large type never had the problem, so it must not pay for the cure.
##
## Three ways to consume, from lightest to heaviest retrofit:
##   1. UITextStandard.apply(label, Role.BODY)          — one-shot style, no responsiveness
##   2. UITextStandard.attach(label, Role.BODY)         — styles now AND re-styles on viewport
##                                                        resize + theme change (adds a tiny
##                                                        child Node; dies with the label)
##   3. UIText.make(Role.BODY, "text") / UIText nodes   — the self-managing Label subclass
##
## Per-layer overrides ride the existing Unified Theme Editor plumbing: pass a theme context in
## opts ({"context": &"tcg_play"}) and the widget consults
## UIThemeMgr.get_text_style(context, &"text_<role>") — a UITextStyle committed on that context's
## theme overrides colour/outline (and pins the size, if its font_size is non-zero). No committed
## style = the standard's defaults. Style keys: text_display, text_title, text_subtitle,
## text_header, text_section, text_body, text_caption, text_stat.
class_name UITextStandard


## Semantic text roles. Pick by JOB, not by pixel count:
##   DISPLAY  — hero headings ("SKIRMISH", "VICTORY"); not the 108px branded title words, which
##              stay on the UIThemeMgr TITLE_WORDS / style_heading_word pipeline.
##   TITLE    — screen/panel titles ("SETTINGS", the pause menu title). Outlined.
##   SUBTITLE — the line under a title; large row names. Outlined.
##   HEADER   — panel sub-headers, tab labels, table column headers.
##   SECTION  — the small ALL-CAPS group label ("ACTIVE EFFECTS", "AUTO-SAVE"). Muted colour,
##              uppercased. Replaces the ubiquitous 10–11px #888888 pattern.
##   BODY     — default prose: descriptions, list rows, dialogue-adjacent text.
##   CAPTION  — secondary prose: hints, footnotes, stat sub-labels, empty states. Muted colour.
##              This is the SMALLEST role; nothing a player must read goes below it.
##   STAT     — HUD counters/readouts drawn over gameplay (wave counts, ammo, HP). Outlined
##              always — HUD text sits over live scenes and needs the contrast edge.
enum Role { DISPLAY, TITLE, SUBTITLE, HEADER, SECTION, BODY, CAPTION, STAT }

## Logical canvas height every base size is authored against (project.godot keep_height).
const REFERENCE_HEIGHT: float = 1080.0
## Cap on the short-window compensation, so a very small window cannot inflate a layout without
## bound. 1.4 covers the common 1366×768 panel (1080/768 ≈ 1.41).
const SCALE_MAX: float = 1.4
## The physical (real screen) pixel size below which text stops being comfortably readable.
## Compensation lifts text only until it clears this, and never touches text already above it —
## which is why headings and display type are left at their authored size at every window height.
const MIN_PHYSICAL_PX: float = 12.0
## On a dense touch screen (a phone: 400+ dpi, held closer but far denser than any desktop
## panel) 12 real pixels describes a glyph under a millimetre tall, so the floor rises with the
## screen's dpi on touch devices: unchanged at or below HANDHELD_FLOOR_REF_DPI, up to
## HANDHELD_FLOOR_MAX_FACTOR times on the densest phones. A mouse-driven desktop never hits
## this path, and a ~96 dpi desktop touchscreen resolves to factor 1.
const HANDHELD_FLOOR_REF_DPI: float = 230.0
const HANDHELD_FLOOR_MAX_FACTOR: float = 2.0
## Handheld growth cap: wider than the desktop SCALE_MAX because the phone lift is the point —
## the surrounding controls are already grown to finger size by UITouch, so layouts have room.
const HANDHELD_SCALE_MAX: float = 1.6
## Cached once — a screen's density cannot change mid-run.
static var _min_physical_px_cache: float = -1.0

## The standard outline recipe (P2 in the audit: 46 sites hand-rolled this with widths 2–16 and
## no relationship to font size). Outline width tracks the glyph size instead.
const OUTLINE_COLOR: Color = Color(0.0, 0.0, 0.0, 0.85)
const OUTLINE_RATIO: float = 0.14
const OUTLINE_MIN: int = 2

## Standard text colours (dark-panel UI). MUTED is the legibility floor for de-emphasised text —
## it replaces the sub-#999 greys (#888888, #666666, #9999A6, #80808C…) the audit catalogued.
const COLOR_PRIMARY: Color = Color("#F2F3F7")
const COLOR_SECONDARY: Color = Color("#CBD0DD")
const COLOR_MUTED: Color = Color("#A9B0C2")
## Minimum luminance (Color.get_luminance) for text meant to be read on a dark panel — the
## audit's flag line was ~#999999, whose luminance is 0.60. #888888 (0.53) and darker get lifted;
## COLOR_MUTED (0.69) clears it comfortably. NOTE: the standard assumes dark panels; dark-ink-on-
## light-plate text (e.g. TurnCounterBadge numbers) must not be routed through apply().
const MIN_TEXT_LUMINANCE: float = 0.60

## Per-role spec: base px at REFERENCE_HEIGHT, floor px, outlined by default, colour, uppercase.
const ROLE_SPECS: Dictionary = {
	Role.DISPLAY:  {"base": 48, "floor": 36, "outline": true,  "color": COLOR_PRIMARY,   "upper": false},
	Role.TITLE:    {"base": 26, "floor": 22, "outline": true,  "color": COLOR_PRIMARY,   "upper": false},
	Role.SUBTITLE: {"base": 20, "floor": 16, "outline": true,  "color": COLOR_PRIMARY,   "upper": false},
	Role.HEADER:   {"base": 16, "floor": 14, "outline": false, "color": COLOR_PRIMARY,   "upper": false},
	Role.SECTION:  {"base": 12, "floor": 11, "outline": false, "color": COLOR_MUTED,     "upper": true},
	Role.BODY:     {"base": 15, "floor": 13, "outline": false, "color": COLOR_PRIMARY,   "upper": false},
	Role.CAPTION:  {"base": 12, "floor": 11, "outline": false, "color": COLOR_MUTED,     "upper": false},
	Role.STAT:     {"base": 26, "floor": 20, "outline": true,  "color": COLOR_PRIMARY,   "upper": false},
}

## UIThemeMgr text_styles key per role (the per-context override hook).
const ROLE_STYLE_KEYS: Dictionary = {
	Role.DISPLAY: &"text_display", Role.TITLE: &"text_title", Role.SUBTITLE: &"text_subtitle",
	Role.HEADER: &"text_header", Role.SECTION: &"text_section", Role.BODY: &"text_body",
	Role.CAPTION: &"text_caption", Role.STAT: &"text_stat",
}


# ---------------------------------------------------------------------------
# Size / colour math
# ---------------------------------------------------------------------------

## How much the keep_height canvas shrinks a glyph on this control's window: 1.0 at or above the
## 1080 reference, smaller on a shorter window. Outside the tree (styling during _init/build,
## before add_child) there is no window yet — return 1.0; attach()/UIText re-apply on entry.
static func canvas_shrink(ctrl: Control) -> float:
	if ctrl == null or not ctrl.is_inside_tree():
		return 1.0
	var win: Window = ctrl.get_window()
	if win == null:
		return 1.0
	var h: float = float(win.size.y)
	if h < 10.0:
		return 1.0
	return minf(h / REFERENCE_HEIGHT, 1.0)


## The growth multiplier applied to text authored at `authored_px` on this control's window: 1.0
## unless the canvas would shrink it below MIN_PHYSICAL_PX, and then only enough to reach that
## floor (capped at SCALE_MAX). Large type returns 1.0 at every window size.
static func growth_for(authored_px: float, ctrl: Control) -> float:
	if authored_px <= 0.0:
		return 1.0
	var shrink: float = canvas_shrink(ctrl)
	var physical: float = authored_px * shrink
	var floor_px: float = min_physical_px()
	if physical >= floor_px or shrink <= 0.0:
		return 1.0
	var cap: float = HANDHELD_SCALE_MAX if floor_px > MIN_PHYSICAL_PX else SCALE_MAX
	return clampf(floor_px / physical, 1.0, cap)


## The density-aware physical-pixel floor: MIN_PHYSICAL_PX on desktop, dpi-scaled on touch
## screens (see HANDHELD_FLOOR_REF_DPI). This is what makes body/caption text readable on a
## 1080p phone, where the keep_height canvas maps 1:1 to very dense pixels.
static func min_physical_px() -> float:
	if _min_physical_px_cache < 0.0:
		_min_physical_px_cache = MIN_PHYSICAL_PX
		if DisplayServer.is_touchscreen_available():
			var dpi: float = float(DisplayServer.screen_get_dpi())
			if dpi > 0.0:
				_min_physical_px_cache = MIN_PHYSICAL_PX \
					* clampf(dpi / HANDHELD_FLOOR_REF_DPI, 1.0, HANDHELD_FLOOR_MAX_FACTOR)
	return _min_physical_px_cache


## The growth multiplier a given role's text sees on this control's window. Companion widgets that
## must track their text (a fixed-width column beside a responsive label) size themselves with this
## so they gain room exactly when — and only when — the text inside them grows.
static func growth_for_role(role: Role, ctrl: Control) -> float:
	return growth_for(float(ROLE_SPECS[role]["base"]), ctrl)


## The resolved px size for a role on this control's viewport. extra_scale is a local multiplier
## (e.g. 1.2 for an emphasised row); the role floor still applies after it.
##
## base_override replaces the role's authored base size while keeping everything else the role
## brings (short-window compensation, the proportional outline, the colour). The floor moves with
## it — scaled by the role's own floor:base ratio — so "may shrink to N% of authored size" stays
## the rule rather than a fixed px that would be wrong for an off-scale size. This is what lets
## MenuStyle.style_heading keep its explicit font_size argument (72 / 64 / 56 / 40 / 26 / 22
## across its callers) and still gain the standard's behaviour.
static func size_for(role: Role, ctrl: Control, extra_scale: float = 1.0, base_override: int = 0) -> int:
	var spec: Dictionary = ROLE_SPECS[role]
	var base: float = float(base_override) if base_override > 0 else float(spec["base"])
	var floor_px: float = float(spec["floor"])
	if base_override > 0:
		floor_px = base * (float(spec["floor"]) / float(spec["base"]))
	# Compensation is measured against the size actually being rendered (base × extra_scale), so an
	# emphasised or de-emphasised variant is judged on what it really shows, not on the role's base.
	var authored: float = base * extra_scale
	var px: int = roundi(authored * growth_for(authored, ctrl))
	return maxi(px, roundi(floor_px))


## Standard outline width for a glyph size.
static func outline_px(font_px: int) -> int:
	return maxi(OUTLINE_MIN, roundi(float(font_px) * OUTLINE_RATIO))


## Lifts a colour meant for reading on a dark panel up to the legibility floor, preserving hue.
## Use when a caller supplies its own de-emphasis grey.
static func ensure_legible(color: Color) -> Color:
	var c: Color = color
	if c.a < 0.85:
		c.a = maxf(c.a, 0.85)
	if c.get_luminance() >= MIN_TEXT_LUMINANCE:
		return c
	# Binary-search-free lift: lerp toward white until the floor is met (8 steps is plenty).
	for _i: int in range(8):
		c = c.lerp(Color(1.0, 1.0, 1.0, c.a), 0.2)
		if c.get_luminance() >= MIN_TEXT_LUMINANCE:
			break
	return c


# ---------------------------------------------------------------------------
# Apply / attach
# ---------------------------------------------------------------------------

## One-shot: style ctrl (Label, RichTextLabel, or Button) for the role at the CURRENT viewport
## size. opts keys, all optional:
##   context: StringName — UIThemeMgr context whose &"text_<role>" UITextStyle overrides the look
##   color: Color        — explicit text colour (wins over role + theme colour; still floor-lifted)
##   outlined: bool      — force the outline on or off, overriding the role default
##   scale: float        — local size multiplier (role floor still applies)
##   base_size: int      — replace the role's authored base px (floor moves with it, see size_for);
##                         for widgets with an established explicit size that should still gain the
##                         role's outline + compensation
##   keep_size: bool     — style colour/outline only; leave the control's font size alone
##                         (for controls with their own scaling, e.g. card_slot's _scaled sizes)
##   keep_color: bool    — style size/outline only; leave the control's colour alone (for
##                         widgets that manage per-state colours: category tints, rarity colours)
static func apply(ctrl: Control, role: Role, opts: Dictionary = {}) -> void:
	if ctrl == null:
		return
	var spec: Dictionary = ROLE_SPECS[role]
	var style: UITextStyle = _context_style(role, opts)

	var px: int = size_for(role, ctrl, float(opts.get("scale", 1.0)), int(opts.get("base_size", 0)))
	if style != null and style.font_size > 0:
		px = style.font_size

	var color: Color = spec["color"]
	if style != null:
		color = style.text_color
	if opts.has("color"):
		color = opts["color"]
	color = ensure_legible(color)

	var outlined: bool = bool(opts.get("outlined", spec["outline"]))
	var outline_color: Color = OUTLINE_COLOR
	var outline_w: int = outline_px(px) if outlined else 0
	if style != null and style.outline_width > 0:
		outline_w = style.outline_width
		outline_color = style.outline_color

	var keep_color: bool = opts.get("keep_color", false)
	var rtl: RichTextLabel = ctrl as RichTextLabel
	if rtl != null:
		if not opts.get("keep_size", false):
			rtl.add_theme_font_size_override("normal_font_size", px)
			rtl.add_theme_font_size_override("bold_font_size", px)
		if not keep_color:
			rtl.add_theme_color_override("default_color", color)
		rtl.add_theme_constant_override("outline_size", outline_w)
		rtl.add_theme_color_override("font_outline_color", outline_color)
	else:
		if not opts.get("keep_size", false):
			ctrl.add_theme_font_size_override("font_size", px)
		if not keep_color:
			ctrl.add_theme_color_override("font_color", color)
		ctrl.add_theme_constant_override("outline_size", outline_w)
		ctrl.add_theme_color_override("font_outline_color", outline_color)

	if spec["upper"]:
		var lbl: Label = ctrl as Label
		if lbl != null:
			lbl.text = lbl.text.to_upper()


## apply() now, and keep the control styled through viewport resizes and (when opts.context is
## set) theme changes. Idempotent: re-attaching just updates the stored role/opts. The responder
## is a child of the control, so it is freed with it — no dangling viewport connections.
static func attach(ctrl: Control, role: Role, opts: Dictionary = {}) -> void:
	if ctrl == null:
		return
	var responder: Responder = ctrl.get_node_or_null(^"UITextResponder") as Responder
	var is_new: bool = responder == null
	if is_new:
		responder = Responder.new()
		responder.name = "UITextResponder"
	# Assign BEFORE parenting. add_child() runs the responder's _ready() synchronously when ctrl is
	# already in the tree, and that _ready() re-applies — so parenting first would style the control
	# once with the responder's defaults (BODY, no opts) before the real role/opts ever landed. That
	# stray pass silently defeated `keep_size` / `keep_color`: the correct apply() below then
	# deliberately skips the very dimension the stray pass had just overwritten.
	responder.role = role
	responder.opts = opts
	if is_new:
		ctrl.add_child(responder, false, Node.INTERNAL_MODE_BACK)
	apply(ctrl, role, opts)


# ---------------------------------------------------------------------------
# Factories
# ---------------------------------------------------------------------------

## A new responsive Label styled for the role. The returned node is a plain Label plus an
## attached responder, so existing code that expects Label keeps working.
static func make_label(role: Role, text: String = "", opts: Dictionary = {}) -> Label:
	var lbl: Label = Label.new()
	lbl.text = text
	attach(lbl, role, opts)
	return lbl


## A new responsive RichTextLabel styled for the role, pre-configured the way every detail RTL in
## the project is built (BBCode, no scroll, fit content).
static func make_rich(role: Role, opts: Dictionary = {}) -> RichTextLabel:
	var rtl: RichTextLabel = RichTextLabel.new()
	rtl.bbcode_enabled = true
	rtl.scroll_active = false
	rtl.fit_content = true
	attach(rtl, role, opts)
	return rtl


## The code-default UITextStyle for every role, keyed by ROLE_STYLE_KEYS — what
## UIThemeMgr.default_text_styles() folds into every context so the Unified Theme Editor lists the
## eight text roles as editable tokens.
##
## Fidelity rule (docs/UNIFIED_THEME_EDITOR.md): a default must reproduce the current look exactly.
## So `font_size` and `outline_width` are left at **0**, which for these keys means "defer to the
## role" — NOT "no text" / "no outline". A committed non-zero value pins that dimension and takes
## the text off the responsive path, which is the intended opt-out for a theme that wants a fixed
## size. Only `text_color` and `outline_color` carry live values, since those are safe to state
## outright. Box fields stay unset: these are label roles, not boxed buttons.
## The role style keys in tier order (DISPLAY → STAT), for editors that list them.
static func ordered_style_keys() -> Array:
	var out: Array = []
	for role: Role in ROLE_SPECS:
		out.append(ROLE_STYLE_KEYS[role])
	return out


static func default_role_styles() -> Dictionary:
	var out: Dictionary = {}
	for role: Role in ROLE_SPECS:
		var spec: Dictionary = ROLE_SPECS[role]
		var s := UITextStyle.new()
		s.text_color = spec["color"]
		s.outline_color = OUTLINE_COLOR
		s.outline_width = 0  # 0 = the role's own outline decision
		s.font_size = 0      # 0 = the role's responsive size
		out[ROLE_STYLE_KEYS[role]] = s
	return out


static func _context_style(role: Role, opts: Dictionary) -> UITextStyle:
	var context: StringName = opts.get("context", &"")
	if context == &"":
		return null
	return UIThemeMgr.get_text_style(context, ROLE_STYLE_KEYS[role])


# ---------------------------------------------------------------------------
# Responder — the small child node that keeps an attached control responsive
# ---------------------------------------------------------------------------

class Responder extends Node:
	var role: UITextStandard.Role = UITextStandard.Role.BODY
	var opts: Dictionary = {}
	var _window: Window = null

	func _ready() -> void:
		_hook_window()
		var ctx: StringName = opts.get("context", &"")
		if ctx != &"" and not UIThemeMgr.theme_changed.is_connected(_on_theme_changed):
			UIThemeMgr.theme_changed.connect(_on_theme_changed)
		_reapply()

	func _enter_tree() -> void:
		if is_node_ready():
			_hook_window()
			_reapply()

	func _exit_tree() -> void:
		if _window != null and _window.size_changed.is_connected(_reapply):
			_window.size_changed.disconnect(_reapply)
		_window = null

	## The OS window's PHYSICAL size drives the compensation (see growth_for), so listen on the
	## window, not the logical viewport — under keep_height the latter barely changes.
	func _hook_window() -> void:
		_window = get_window()
		if _window != null and not _window.size_changed.is_connected(_reapply):
			_window.size_changed.connect(_reapply)

	func _on_theme_changed(context_id: StringName) -> void:
		if context_id == opts.get("context", &""):
			_reapply()

	func _reapply() -> void:
		var ctrl: Control = get_parent() as Control
		if ctrl != null:
			UITextStandard.apply(ctrl, role, opts)
