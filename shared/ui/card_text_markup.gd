## CardTextMarkup — the one place plain card text becomes coloured BBCode.
##
## Card rules text is authored as PLAIN STRINGS: `CardAbility.description` on a `.tres`, or the
## `"description"` field of a JSON ability loaded by `ModLoader._parse_ability`. Nothing in that
## pipeline knows what colour a stat token should be, and nothing should have to — a mod author
## writing `"+1 SHD to adjacent allies"` gets the same blue `+1 SHD` a shipped card gets, with no
## BBCode in their file and no palette constant to look up. That is the entire point of doing this
## at RENDER time instead of at authoring time.
##
## Two token families are recognised, both case-insensitively and both on word boundaries:
##
##   STAT MODIFIERS  `+1 SHD`, `-2 DMG`, `3 HP`, `-1 SP`      → `Constants.STAT_COLORS`
##   ELEMENTS        `FIRE`, `Poison`, `Heal`, `Sanguine`, …  → `Constants.ELEMENT_COLORS`,
##                                                              plus a contrasting outline
##
## Elements get the outline because the palette is picked for board readability, not for text on a
## dark panel: POISON is pure black and SHRED is near-black, which vanish outright without one, and
## STORM's near-white yellow needs the opposite treatment. The outline colour is chosen per element
## from its own luminance, so the hue is never shifted to chase legibility — the element keeps its
## identity and the border does the work.
##
## Text ALREADY carrying BBCode is respected: anything inside an existing `[color=…]` span is passed
## through untouched, so a caller that has already coloured part of its string (the many
## `StatDisplay.bbcode()` call sites in `ActiveEffectCollector`) can hand the whole thing here
## without double-wrapping. Pre-coloured spans painted in a STAT colour are still eligible for the
## `stat_font_px` enlargement below — that is a size change, not a colour change, so it applies to
## every stat token in the string however it got its colour.
##
## Never bake the result into a resource or a save. It is display markup, regenerated on every
## paint, so a palette change takes effect everywhere at once.
class_name CardTextMarkup

## Stat words the scanner recognises, mapped to their `Constants.STAT_COLORS` key.
const STAT_KEYS: Dictionary = {
	"HP": "hp",
	"DMG": "dmg",
	"SHD": "shd",
	"SPD": "spd",
	"SP": "sp",
}

## Luminance below which an element's text needs a LIGHT border rather than a dark one. Sits at the
## midpoint rather than at UITextStandard.MIN_TEXT_LUMINANCE, because the question here is "which
## border contrasts with this glyph", not "is this glyph bright enough to read" — the border is what
## carries legibility, so the fill is free to stay as dark as the element really is.
const OUTLINE_FLIP_LUMINANCE: float = 0.5

## Border colours. Not pure white/black: a hair off each end keeps the outline from reading as a
## second, harder edge than the glyph it is tracing.
const OUTLINE_LIGHT: Color = Color(0.94, 0.95, 0.98)
const OUTLINE_DARK: Color = Color(0.04, 0.04, 0.06)

## Default border width for an element token, in px. Overridable per call site through
## `opts.element_outline_px` — a heading wants a thicker trace than a 12px caption.
const DEFAULT_ELEMENT_OUTLINE_PX: int = 2

## Compiled once on first use and reused for the life of the process. Deliberately NOT a `const`
## expression: `RegEx.compile` is a run-time call, and a static initializer that reaches for an
## autoload or a run-time object is exactly what breaks `--script` tool compilation (see
## `tools/tcg_sim/README.md`).
static var _token_re: RegEx = null

## One alternation so a single left-to-right pass settles every token and the two families can never
## fight over the same characters:
##   1-3  a stat modifier — optional sign, digits, optional `max`, then the stat word
##   4    an element name
##
## `\b` guards the element list so `Heal` matches but `heals`, `hexed` and `Physicality` do not, and
## guards the stat words so `SPD` matches but `SPDX` does not. There is deliberately no `\b` in
## front of the sign: `+` is not a word character, so a leading boundary there would never match.
const TOKEN_PATTERN: String = "(?i)([+\\-]?\\d+)\\s*(max\\s+)?\\b(HP|DMG|SHD|SPD|SP)\\b" \
	+ "|\\b(FIRE|FROST|POISON|STORM|MAGIC|PHYSICAL|HEAL|SANGUINE|HEX|SHRED)\\b"


## Colour every stat and element token in `text`, returning BBCode.
##
## opts (all optional):
##   stat_font_px: int        — when > 0, every stat token (ours AND any pre-coloured one already in
##                              the string) is wrapped in `[font_size=N]`. The Active Effects column
##                              passes double its caption size so modifiers read as badges.
##   element_outline_px: int  — border width for element tokens; 0 disables the border entirely.
##   elements: bool           — set false to leave element names alone (default true).
##   stats: bool              — set false to leave stat tokens alone (default true).
static func colorize(text: String, opts: Dictionary = {}) -> String:
	if text == "":
		return ""
	var stat_px: int = int(opts.get("stat_font_px", 0))
	var outline_px: int = int(opts.get("element_outline_px", DEFAULT_ELEMENT_OUTLINE_PX))
	var do_elements: bool = bool(opts.get("elements", true))
	var do_stats: bool = bool(opts.get("stats", true))

	var out: String = ""
	var i: int = 0
	var length: int = text.length()
	# How many existing [color=…] spans we are nested inside. Plain runs are only rewritten at
	# depth 0 — inside someone else's span their choice of colour wins.
	var depth: int = 0
	# Set when we have opened a [font_size] wrapper around a pre-coloured STAT span, holding the
	# depth its matching [/color] will return us to.
	var pending_size_close_depth: int = -1

	while i < length:
		var tag_start: int = text.find("[", i)
		if tag_start == -1:
			out += _colorize_run(text.substr(i), depth, do_stats, do_elements, stat_px, outline_px)
			break
		out += _colorize_run(text.substr(i, tag_start - i), depth, do_stats, do_elements, stat_px, outline_px)
		var tag_end: int = text.find("]", tag_start)
		if tag_end == -1:
			# Unterminated bracket — not markup. Emit the remainder verbatim rather than guessing.
			out += text.substr(tag_start)
			break
		var tag: String = text.substr(tag_start, tag_end - tag_start + 1)
		var inner: String = tag.substr(1, tag.length() - 2)
		if inner.begins_with("/color"):
			depth = maxi(depth - 1, 0)
			out += tag
			if pending_size_close_depth == depth:
				out += "[/font_size]"
				pending_size_close_depth = -1
		elif inner.begins_with("color"):
			# Enlarge a span someone else already painted in a stat colour, so "twice as large"
			# means every modifier in the string and not only the ones we coloured ourselves.
			if stat_px > 0 and pending_size_close_depth == -1 and _is_stat_color_tag(inner):
				out += "[font_size=%d]" % stat_px
				pending_size_close_depth = depth
			depth += 1
			out += tag
		else:
			out += tag
		i = tag_end + 1

	if pending_size_close_depth != -1:
		out += "[/font_size]"
	return out


## The BBCode for one stat token, for callers that already know the stat and want the same treatment
## a scanned token gets. `stat_key` is an STAT_KEYS value ("hp"/"dmg"/"shd"/"spd").
static func stat_token(stat_key: String, text: String, stat_font_px: int = 0) -> String:
	var painted: String = "[color=#%s]%s[/color]" % [
		Color(Constants.STAT_COLORS.get(stat_key, Color.WHITE)).to_html(false), text]
	if stat_font_px > 0:
		return "[font_size=%d]%s[/font_size]" % [stat_font_px, painted]
	return painted


## The BBCode for one element name, in the element's own colour over a contrasting border.
static func element_token(element: int, text: String, outline_px: int = DEFAULT_ELEMENT_OUTLINE_PX) -> String:
	var color: Color = Constants.ELEMENT_COLORS.get(element, Color.WHITE)
	var painted: String = "[color=#%s]%s[/color]" % [color.to_html(false), text]
	if outline_px <= 0:
		return painted
	var border: Color = OUTLINE_LIGHT if color.get_luminance() < OUTLINE_FLIP_LUMINANCE else OUTLINE_DARK
	return "[outline_size=%d][outline_color=#%s]%s[/outline_color][/outline_size]" % [
		outline_px, border.to_html(false), painted]


# ---------------------------------------------------------------------------
# Internals
# ---------------------------------------------------------------------------

## Rewrites one run of plain (tag-free) text. Returns it untouched when we are inside an existing
## colour span, so a caller's own choices are never overpainted.
static func _colorize_run(run: String, depth: int, do_stats: bool, do_elements: bool,
		stat_px: int, outline_px: int) -> String:
	if run == "" or depth > 0 or (not do_stats and not do_elements):
		return run
	var re: RegEx = _regex()
	if re == null:
		return run
	var out: String = ""
	var cursor: int = 0
	for m: RegExMatch in re.search_all(run):
		var start: int = m.get_start(0)
		var end: int = m.get_end(0)
		out += run.substr(cursor, start - cursor)
		var matched: String = run.substr(start, end - start)
		var stat_word: String = m.get_string(3)
		if stat_word != "":
			out += stat_token(STAT_KEYS[stat_word.to_upper()], matched, stat_px) if do_stats else matched
		else:
			var elem_word: String = m.get_string(4)
			var elem: int = _element_id(elem_word)
			out += element_token(elem, matched, outline_px) if (do_elements and elem >= 0) else matched
		cursor = end
	out += run.substr(cursor)
	return out


## True when an opening `color=…` tag's value is one of the four stat colours — i.e. the span it
## opens is a stat token somebody else already painted. Compared on the 6-digit RGB so an alpha
## suffix or a case difference cannot defeat the match.
static func _is_stat_color_tag(inner: String) -> bool:
	var eq: int = inner.find("=")
	if eq == -1:
		return false
	var value: String = inner.substr(eq + 1).strip_edges().lstrip("#").to_lower()
	if value.length() < 6:
		return false
	value = value.substr(0, 6)
	for key: Variant in Constants.STAT_COLORS:
		if Color(Constants.STAT_COLORS[key]).to_html(false).to_lower() == value:
			return true
	return false


## `ElementType` id for an element NAME, or -1 when the word is not an element. Resolved against the
## live enum rather than a duplicated table, so a new element is recognised the moment it is added.
static func _element_id(word: String) -> int:
	if word == "":
		return -1
	var needle: String = word.to_upper()
	var keys: Array = Constants.ElementType.keys()
	var idx: int = keys.find(needle)
	return int(Constants.ElementType[needle]) if idx != -1 else -1


static func _regex() -> RegEx:
	if _token_re == null:
		var re: RegEx = RegEx.new()
		if re.compile(TOKEN_PATTERN) != OK:
			push_warning("CardTextMarkup: token pattern failed to compile — card text will render uncoloured")
			return null
		_token_re = re
	return _token_re
