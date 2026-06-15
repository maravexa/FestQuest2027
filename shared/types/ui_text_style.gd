## UITextStyle — a themeable "branded text element": coloured, outlined text optionally sitting in
## a filled, bordered box whose border can lift on hover.
##
## One small schema serves the two places the Unified Theme Editor needs richer-than-a-colour
## control over a specific labelled widget:
##   - the mini-game menu TITLE WORDS (ICONS / & / MINIONS, ICONS / TD, EMPIRE / ICON) — coloured
##     glyphs with a thick text outline over a transparent box (no visible fill/border by default);
##   - the profile bar's SHOP and DECK buttons — outlined text on a grey fill with a coloured border
##     that brightens on hover.
##
## Instances live in UITheme.text_styles (StringName key -> UITextStyle), exactly like the flat
## text_overrides dict, so a single editor can drive them and "Save to Core" serialises them into the
## context's .tres. Consumers read one via UIThemeMgr.get_text_style(context, key); the manager
## synthesises a code default (mirroring the historical hardcoded look) for any key not yet committed,
## so nothing changes until a token is edited.
class_name UITextStyle
extends Resource

@export_group("Text")
## Glyph fill colour.
@export var text_color: Color = Color.WHITE
## Glyph outline ("font-border") colour.
@export var outline_color: Color = Color(0.0, 0.0, 0.0, 0.8)
## Glyph outline thickness (px). 0 = no outline.
@export var outline_width: int = 0
## Font size (px). 0 = keep the consumer's code default.
@export var font_size: int = 0

@export_group("Box")
## Box fill behind the text. Fully transparent (default) = no visible box (the title words).
@export var fill_color: Color = Color(0.0, 0.0, 0.0, 0.0)
## Box border colour at rest.
@export var border_color: Color = Color(0.0, 0.0, 0.0, 0.0)
## Box border colour while hovered (used by widgets that light up, e.g. the SHOP/DECK buttons).
@export var border_hover_color: Color = Color(0.0, 0.0, 0.0, 0.0)
## Box border thickness (px). 0 = borderless.
@export var border_width: int = 0
## Box corner radius (px). 0 = square corners.
@export var corner_radius: int = 0


## Deep value copy for the editor's working theme. Every field is a value type (Color/int), so a
## plain duplicate is a full, independent copy.
func clone() -> UITextStyle:
	return duplicate(true) as UITextStyle
