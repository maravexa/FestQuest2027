## AchievementButton — the shared builder for one achievement "row" button, used both by the
## Player Profile's Achievements tab (a full list) and the in-game unlock popup (a single
## narrow notification). Building it in one place keeps the two views visually identical.
##
## A row is a full-width menu-styled button carrying the placeholder icon on the left and a
## two-line text column on the right — the bold, all-caps title across the top third over the
## smaller unlock description across the bottom two thirds. The overlaid content is mouse-
## transparent so the whole row reads (and hovers) as a single button.
##
## Locked vs unlocked styling:
##   Locked   — title in WHITE with a black text border; the button keeps its default grey border.
##   Unlocked — title in GOLD with a black text border; the entire button border is the same gold.
class_name AchievementButton

## Gold used for an unlocked achievement's title text and button border.
const HIGHLIGHT_GOLD: Color = Color("#FFD24A")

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
	btn.focus_mode = Control.FOCUS_NONE
	if unlocked:
		_apply_unlocked_border(btn)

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
	title_lbl.add_theme_font_size_override("font_size", 30)
	# Unlocked titles read in gold; locked titles read in white. Both keep the thick black text
	# border that fakes a bold weight over the engine's regular font.
	title_lbl.add_theme_color_override("font_color", HIGHLIGHT_GOLD if unlocked else Color.WHITE)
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
		title_row.add_child(_build_game_badge(game_label))
		text_col.add_child(title_row)
	else:
		text_col.add_child(title_lbl)

	var desc_lbl: Label = Label.new()
	desc_lbl.text = description
	desc_lbl.add_theme_font_size_override("font_size", 20)
	desc_lbl.add_theme_color_override("font_color", Color(0.8, 0.8, 0.85))
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	desc_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	desc_lbl.size_flags_stretch_ratio = 2.0
	desc_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_col.add_child(desc_lbl)

	return btn

## Builds the small mini-game badge shown to the right of an achievement's title on the
## Achievements tab: the mini-game's name in gold inside a gold-bordered pill. Mouse-transparent
## and shrink-centred so it sits cleanly on the title line without stealing the row's hover.
static func _build_game_badge(game_label: String) -> Control:
	var badge: PanelContainer = PanelContainer.new()
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.16, 0.16, 0.22, 0.9)
	style.border_color = HIGHLIGHT_GOLD
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 3
	style.content_margin_bottom = 3
	badge.add_theme_stylebox_override("panel", style)

	var lbl: Label = Label.new()
	lbl.text = game_label
	lbl.add_theme_font_size_override("font_size", 16)
	lbl.add_theme_color_override("font_color", HIGHLIGHT_GOLD)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_child(lbl)
	return badge

## Recolours every state's border to gold so an unlocked row's whole border reads gold, while
## keeping the shared menu-button fill/hover behaviour underneath.
static func _apply_unlocked_border(btn: Button) -> void:
	for state: String in ["normal", "hover", "pressed", "focus"]:
		var style: StyleBoxFlat = (btn.get_theme_stylebox(state) as StyleBoxFlat).duplicate() as StyleBoxFlat
		style.border_color = HIGHLIGHT_GOLD.lightened(0.25) if state == "hover" else HIGHLIGHT_GOLD
		btn.add_theme_stylebox_override(state, style)
