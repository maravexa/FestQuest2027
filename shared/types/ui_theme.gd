## UITheme — a complete, themeable style token bundle for ONE UI context.
##
## The Unified Theme Editor edits one of these per context (main title, CyberGIRL,
## each mini-game's menu / play / profile bar). Consumers never hardcode colors or
## metrics — they read tokens from UIThemeMgr.get_theme(context), which returns one
## of these. Saved as a `.tres` under res://shared/data/themes/<context_id>/ so edits
## made at runtime ("Save to Core") can be committed to the project, exactly like the
## Card and Deck editors.
##
## This is intentionally a flat superset of tokens: not every context uses every field
## (a profile bar ignores heading_size, a menu ignores nothing). Unused tokens simply
## sit at their defaults. Keeping one schema lets a single editor scene drive them all.
class_name UITheme
extends Resource

@export_group("Identity")
## Unique within a context. "default" is the committed baseline; presets/mods add more.
@export var theme_id: StringName = &"default"
## Human-readable name shown in the editor's preset list.
@export var display_name: String = "Default"
## Which context this theme targets (e.g. &"cybergirl", &"tcg_menu"). Matches the
## directory name under res://shared/data/themes/ and a UIThemeMgr.CONTEXTS entry.
@export var context_id: StringName = &""

@export_group("Background Colors")
## The solid backdrop behind everything.
@export var bg_solid: Color = Color(0.0, 0.0, 0.0, 1.0)
## Framed panel / popup fill.
@export var bg_panel: Color = Color(0.05, 0.05, 0.07, 0.9)
## Cell / button resting fill.
@export var bg_cell: Color = Color(0.15, 0.15, 0.2, 0.9)
## Cell / button hovered fill.
@export var bg_hover: Color = Color(0.2, 0.2, 0.28, 0.95)
## Cell / button pressed fill.
@export var bg_pressed: Color = Color(0.1, 0.1, 0.15, 1.0)

@export_group("Text Colors")
## Primary text / accent — the dominant readable color.
@export var text_primary: Color = Color(1.0, 1.0, 1.0, 1.0)
## Dimmed text — subtitles, secondary labels.
@export var text_dim: Color = Color(0.7, 0.7, 0.8, 1.0)
## Faint text — hints, inactive labels.
@export var text_faint: Color = Color(0.5, 0.5, 0.6, 1.0)
## Text color on hover.
@export var text_hover: Color = Color(1.0, 0.95, 0.8, 1.0)
## Disabled / locked text.
@export var text_disabled: Color = Color(0.55, 0.55, 0.6, 1.0)
## Destructive accent — quit, delete, power off.
@export var danger: Color = Color(0.627, 0.173, 0.125, 1.0)
## Dimmed destructive accent.
@export var danger_dim: Color = Color(0.494, 0.118, 0.086, 1.0)
## Highlight accent — gold coins, selected frames, popup chrome.
@export var accent: Color = Color(1.0, 0.823, 0.29, 1.0)

@export_group("Border Colors")
## Active item outlines.
@export var border_normal: Color = Color(0.4, 0.4, 0.5, 0.8)
## Empty / inactive item outlines.
@export var border_faint: Color = Color(0.4, 0.4, 0.5, 0.3)
## Accent border (framed popups).
@export var border_accent: Color = Color(0.8, 0.6, 0.0, 0.85)

@export_group("Text / Fonts")
## Titles, slot labels, section headers. Null = scene/engine default.
@export var heading_font: Font = null
## Subtitles, descriptions, body text. Null = scene/engine default.
@export var body_font: Font = null
## Timestamps, version labels, technical readouts. Null = scene/engine default.
@export var mono_font: Font = null
## Font weight as a FontVariation embolden amount (0.0 = normal, ~0.6 = bold).
@export_range(0.0, 1.5, 0.05) var font_weight: float = 0.0
## Default heading font size (px).
@export var heading_size: int = 36
## Default body font size (px).
@export var body_size: int = 18
## Text outline thickness (px). 0 = no outline.
@export var outline_size: int = 0
## Text outline color.
@export var outline_color: Color = Color(0.0, 0.0, 0.0, 0.8)

@export_group("Borders")
## Box border thickness (px). 0 = borders off.
@export var border_width: int = 1
## Box corner radius (px). 0 = square corners.
@export var corner_radius: int = 6

@export_group("Spacing")
## Horizontal content padding inside boxes (px).
@export var content_margin_h: int = 20
## Vertical content padding inside boxes (px).
@export var content_margin_v: int = 8
## Gap between items in a container (px).
@export var separation: int = 8

@export_group("Dropdown")
## Max width (px) for a dropdown item's icon thumbnail (the shared ThemedDropdown component). 0 = auto
## (derived from the dropdown font size). Keeps a full-resolution item icon from rendering huge.
@export var dropdown_icon_max: int = 0

@export_group("Text Overrides")
## Optional per-widget text replacements: StringName theme_key -> String.
## A themeable Button/Label tagged with `set_meta("theme_key", &"...")` looks up its
## key here in _apply_theme(); if present, its visible text is overridden. Lets the
## editor rename button labels directly. Empty = every widget keeps its code/scene text.
@export var text_overrides: Dictionary = {}

@export_group("Text Styles")
## Optional per-widget rich style bundles: StringName key -> UITextStyle. Drives the labelled
## widgets that need more than the flat tokens above — the mini-game menu title words and the
## profile bar's SHOP/DECK buttons. A consumer reads one via UIThemeMgr.get_text_style(context, key);
## a missing key falls back to the context's code default (so the look is unchanged until edited).
@export var text_styles: Dictionary = {}


## Deep-copies this theme so the editor can mutate a working copy without touching the
## on-disk/active resource until the user saves. Strings/Colors/ints are value types; the reference
## fields needing care are the two dictionaries — text_overrides (plain values) and text_styles
## (UITextStyle resources, each cloned so edits don't leak back into the committed theme).
func clone() -> UITheme:
	var copy: UITheme = duplicate(true) as UITheme
	copy.text_overrides = text_overrides.duplicate(true)
	copy.text_styles = {}
	for key: Variant in text_styles:
		var style: Variant = text_styles[key]
		copy.text_styles[key] = (style as UITextStyle).clone() if style is UITextStyle else style
	return copy
