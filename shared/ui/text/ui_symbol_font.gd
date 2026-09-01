## UISymbolFont — makes the UI's arrows, shapes and check marks render everywhere.
##
## THE BUG THIS FIXES. The engine's default theme font is Open Sans SemiBold, and it contains none
## of the geometric or arrow glyphs this project's UI is built out of: 46 of them, from the Campaign
## board's ◄ ► paging arrows to the card slot's ● pips, the deck builder's ▲ ▼ sort carets and every
## ✓ and ✕. That is normally invisible, because when a glyph is missing Godot's TextServer borrows it
## from a SYSTEM font — DejaVu on Linux, Segoe UI Symbol on Windows.
##
## A browser tab has no system fonts. So in the web build every one of those glyphs rendered as a
## hex box (Godot's .notdef: a rectangle with the codepoint printed inside it). The same failure is
## possible on a stripped-down Windows or Android install, which is why the fix is not web-gated.
##
## THE FIX. Ship the glyphs. assets/fonts/ holds three Noto subsets — 43 glyphs, 19.8 KiB total,
## built by tools/build_symbol_fonts.py — and this installs them as a fallback CHAIN on
## ThemeDB.fallback_font, which is what every Control resolves to when nothing overrides its font.
##
## A chain of three rather than one merged font on purpose: merging faces with different unitsPerEm
## misaligns their glyphs against each other, while Godot's fallback list is free to extend.
##
## Called once from UIThemeMgr._ready(), before any screen is built.
class_name UISymbolFont

## The fallback faces, in the order TextServer should try them. Ordering only matters where two of
## them would cover the same codepoint, which by construction they never do.
const SYMBOL_FONT_PATHS: PackedStringArray = [
	"res://assets/fonts/fq_symbols_math.ttf",   # arrows, geometric shapes, ★ ♥ ✓ — the bulk
	"res://assets/fonts/fq_symbols_misc.ttf",   # ⏭ ⏱ ☐ ☑ ⚠ ✎ ✔ ✕ ✗ ➡
	"res://assets/fonts/fq_symbols_extra.ttf",  # ⚔ ⛰ ⛶
]

## Guards against a second install appending the same faces twice (a fallback list is a plain Array
## with no set semantics, and UIThemeMgr can in principle be re-readied in a test harness).
static var _installed: bool = false


## Appends the symbol faces to the default UI font's fallback list. Idempotent, and a no-op if the
## engine has no default font to extend (it always does outside a --headless tool run).
static func install() -> void:
	if _installed:
		return
	_installed = true
	var base: Font = ThemeDB.fallback_font
	if base == null:
		push_warning("UISymbolFont: no ThemeDB.fallback_font to extend; symbol glyphs may show as hex boxes")
		return
	var chain: Array[Font] = []
	chain.assign(base.fallbacks)
	var added: int = 0
	for path: String in SYMBOL_FONT_PATHS:
		var face: Font = load(path) as Font
		if face == null:
			# Excluded from this product's pack, or not yet imported. Not fatal: the affected glyphs
			# degrade to a hex box exactly as they did before, and nothing else changes.
			push_warning("UISymbolFont: could not load %s" % path)
			continue
		if chain.has(face):
			continue
		chain.append(face)
		added += 1
	if added > 0:
		base.fallbacks = chain


## Whether [codepoint] can be drawn with the default font or one of its fallbacks. Used by
## tools/probe_font_coverage.tscn; kept here so the check and the fix live together.
static func can_render(codepoint: int) -> bool:
	var base: Font = ThemeDB.fallback_font
	if base == null:
		return false
	if base.has_char(codepoint):
		return true
	for face: Font in base.fallbacks:
		if face != null and face.has_char(codepoint):
			return true
	return false
