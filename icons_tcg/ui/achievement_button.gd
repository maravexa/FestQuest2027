## AchievementButton — the shared builder for one achievement "row" button, used both by the
## Player Profile's Achievements tab (a full list) and the in-game unlock popup (a single
## narrow notification). Building it in one place keeps the two views visually identical.
##
## A row is a full-width menu-styled button carrying the placeholder icon on the left and a
## two-line text column on the right — the bold, all-caps title across the top third over the
## smaller unlock description across the bottom two thirds. The overlaid content is mouse-
## transparent so the whole row reads (and hovers) as a single button.
##
## Locked vs unlocked styling. The two states are meant to separate at a glance down a long list,
## so the difference is carried by the WHOLE row rather than by the title colour alone:
##   Locked   — the row reads as though a translucent black scrim sits over it: a near-black plate,
##              a dim border, a muted grey title and description, a heavily dimmed icon, and a grey
##              (not gold) mini-game badge.
##   Unlocked — a lighter plate than the locked one, a gold border, a gold title, and a brighter
##              description. It should look lit next to its locked neighbours.
##
## The locked text is DIMMED TO THE FLOOR, not past it. A locked row's description is the one thing
## the player actually has to read — it says how to unlock it — and dimming locked-state text below
## docs/systems/ui/text.md's 0.60 luminance floor is a defect that audit already found and
## fixed once (its "alpha-dimmed information" class, and the campaign / DataShard locked-name greys
## it lifted). So the text goes to the floor (LOCKED_TITLE 0.63, LOCKED_DESC 0.62) and the rest of
## the contrast is spent where no floor applies: the plate is darker than the page behind it, the
## border nearly vanishes, and the icon takes the deepest dimming of all.
class_name AchievementButton

## Gold used for an unlocked achievement's title text and button border.
const HIGHLIGHT_GOLD: Color = Color("#FFD24A")

# --- Locked row palette: the black-scrim look ---------------------------------
## Plate colours. Well below MenuStyle's Color(0.15, 0.15, 0.2) menu-button fill, which is what
## makes a locked row recede against an unlocked one.
const LOCKED_FILL: Color = Color(0.03, 0.03, 0.045, 0.95)
const LOCKED_FILL_HOVER: Color = Color(0.075, 0.075, 0.10, 0.97)
const LOCKED_FILL_PRESSED: Color = Color(0.02, 0.02, 0.03, 1.0)
const LOCKED_BORDER: Color = Color(0.15, 0.15, 0.20, 0.8)
## Text. Taken DOWN to the audit's 0.60 luminance floor and no further — 0.63 and 0.62. See the
## class doc: dimming locked-state text past the floor is a defect the 2026 audit already found and
## fixed once (§"Alpha-dimmed information", and the campaign/DataShard locked-name greys it lifted),
## so the remaining contrast is spent on the plate, border and icon instead.
const LOCKED_TITLE: Color = Color("#9BA2B4")
const LOCKED_DESC: Color = Color("#979EB0")
## The icon carries no floor (there is nothing to read on it), so it takes the deepest dimming and
## does most of the work of selling the scrim.
const LOCKED_ICON_TINT: Color = Color(0.34, 0.34, 0.42, 1.0)

# --- Unlocked row palette -----------------------------------------------------
## A LIGHTER plate than the locked one, so the split is structural rather than just a title colour.
const UNLOCKED_FILL: Color = Color(0.21, 0.21, 0.29, 0.96)
const UNLOCKED_FILL_HOVER: Color = Color(0.27, 0.27, 0.36, 0.98)
const UNLOCKED_FILL_PRESSED: Color = Color(0.14, 0.14, 0.20, 1.0)
const UNLOCKED_DESC: Color = Color(0.86, 0.86, 0.9)

## Placeholder icon shown on the left of every achievement row until per-achievement art exists.
const ICON_PATH: String = "res://assets/icons/icon_sword_weapon.png"

## Default height of one achievement row: tall enough for the big title (top third) over the
## wrapped "how to unlock" description (bottom two thirds).
const ROW_HEIGHT: int = 110

## Builds one achievement row button. `unlocked` selects the locked vs unlocked styling above.
## `row_height` lets callers (e.g. the popup) size the row; it defaults to the list row height.
## `icon_texture` overrides the placeholder sword on the left — the unlock popup passes a card's
## art so a "profile picture unlocked" row showcases the actual picture; null keeps the sword.
## `game_label`, when non-empty, adds a small gold-bordered mini-game badge to the right of the
## title (the Achievements tab passes it so each row shows which mini-game it belongs to); the
## unlock popup leaves it empty so its single-game notifications carry no badge.
static func build(title: String, description: String, unlocked: bool, row_height: int = ROW_HEIGHT, icon_texture: Texture2D = null, game_label: String = "") -> Button:
	var btn: Button = Button.new()
	MenuStyle.style_menu_button(btn, 22, 0, row_height)
	# style_menu_button shrink-centres the button; the rows fill the column width instead.
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(0, row_height)
	_apply_row_palette(btn, unlocked)

	# Inset the content inside the button's border, then lay out icon + text left-to-right.
	var pad: MarginContainer = MarginContainer.new()
	pad.set_anchors_preset(Control.PRESET_FULL_RECT)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_theme_constant_override("margin_left", 16)
	pad.add_theme_constant_override("margin_right", 16)
	pad.add_theme_constant_override("margin_top", 10)
	pad.add_theme_constant_override("margin_bottom", 10)
	btn.add_child(pad)

	var row: HBoxContainer = HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 18)
	pad.add_child(row)

	# Square icon on the left — the caller's texture (e.g. a card's art) when given, else the
	# placeholder sword. Kept as a fixed-width column.
	var icon: TextureRect = TextureRect.new()
	icon.texture = icon_texture if icon_texture != null else load(ICON_PATH)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(row_height - 20, 0)
	icon.size_flags_vertical = Control.SIZE_EXPAND_FILL
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not unlocked:
		icon.modulate = LOCKED_ICON_TINT
	row.add_child(icon)

	# Title (top third) over description (bottom two thirds), split by stretch ratio.
	var text_col: VBoxContainer = VBoxContainer.new()
	text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	text_col.add_theme_constant_override("separation", 2)
	text_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(text_col)

	var title_lbl: Label = Label.new()
	title_lbl.text = title.to_upper()
	UITextStandard.attach(title_lbl, UITextStandard.Role.SUBTITLE, {"base_size":30,"color":HIGHLIGHT_GOLD if unlocked else LOCKED_TITLE,"outlined":true})
	title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Unlocked titles read in gold; locked titles in muted grey. Both keep the thick black text
	# border that fakes a bold weight over the engine's regular font.
	title_lbl.add_theme_color_override("font_color", HIGHLIGHT_GOLD if unlocked else LOCKED_TITLE)
	title_lbl.add_theme_constant_override("outline_size", 4)
	title_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	title_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	title_lbl.size_flags_stretch_ratio = 1.0
	title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# With a mini-game badge, the title shares its line with the badge: wrap both in an HBox that
	# takes the title's place (and its top-third stretch). Without one, the title sits alone as before.
	if game_label != "":
		var title_row: HBoxContainer = HBoxContainer.new()
		title_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		title_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
		title_row.size_flags_stretch_ratio = 1.0
		title_row.add_theme_constant_override("separation", 10)
		title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title_row.add_child(title_lbl)
		title_row.add_child(_build_game_badge(game_label, unlocked))
		text_col.add_child(title_row)
	else:
		text_col.add_child(title_lbl)

	var desc_lbl: Label = Label.new()
	desc_lbl.text = description
	UITextStandard.attach(desc_lbl, UITextStandard.Role.BODY, {"base_size":20,"color":UNLOCKED_DESC if unlocked else LOCKED_DESC})
	desc_lbl.add_theme_color_override("font_color", UNLOCKED_DESC if unlocked else LOCKED_DESC)
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	desc_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	desc_lbl.size_flags_stretch_ratio = 2.0
	desc_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_col.add_child(desc_lbl)
	# Anchored content does not contribute to a Button's minimum by itself.
	# Preserve the authored floor and reserve the height required by wrapped role text.
	var fit_height := func() -> void:
		btn.custom_minimum_size.y = maxf(row_height, pad.get_combined_minimum_size().y)
	pad.minimum_size_changed.connect(fit_height)
	fit_height.call_deferred()

	return btn

## Builds the small mini-game badge shown to the right of an achievement's title on the
## Achievements tab: the mini-game's name inside a bordered pill — gold on an unlocked row, grey on
## a locked one, so a locked row has no gold on it at all. Mouse-transparent and shrink-centred so
## it sits cleanly on the title line without stealing the row's hover.
static func _build_game_badge(game_label: String, unlocked: bool) -> Control:
	var accent: Color = HIGHLIGHT_GOLD if unlocked else LOCKED_DESC
	var badge: PanelContainer = PanelContainer.new()
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.16, 0.16, 0.22, 0.9) if unlocked else Color(0.08, 0.08, 0.11, 0.9)
	style.border_color = accent
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 3
	style.content_margin_bottom = 3
	badge.add_theme_stylebox_override("panel", style)

	var lbl: Label = Label.new()
	lbl.text = game_label
	UITextStandard.attach(lbl, UITextStandard.Role.CAPTION, {"base_size":16,"color":accent})
	lbl.add_theme_color_override("font_color", accent)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_child(lbl)
	return badge

## Repaints every state's plate and border for the row's lock state, keeping the shared menu-button
## SHAPE (corner radius, margins, hover behaviour) underneath. Both states are written explicitly
## rather than one of them inheriting MenuStyle's default: the point is the gap between them, and a
## change to the shared menu-button fill should not quietly close it.
static func _apply_row_palette(btn: Button, unlocked: bool) -> void:
	var fills: Dictionary = {
		"normal": UNLOCKED_FILL if unlocked else LOCKED_FILL,
		"hover": UNLOCKED_FILL_HOVER if unlocked else LOCKED_FILL_HOVER,
		"focus": UNLOCKED_FILL_HOVER if unlocked else LOCKED_FILL_HOVER,
		"pressed": UNLOCKED_FILL_PRESSED if unlocked else LOCKED_FILL_PRESSED,
	}
	var border: Color = HIGHLIGHT_GOLD if unlocked else LOCKED_BORDER
	for state: String in ["normal", "hover", "pressed", "focus"]:
		var style: StyleBoxFlat = (btn.get_theme_stylebox(state) as StyleBoxFlat).duplicate() as StyleBoxFlat
		style.bg_color = fills[state]
		style.border_color = border.lightened(0.25) if state == "hover" else border
		btn.add_theme_stylebox_override(state, style)
