## Bounty-board visuals shared by TCG and TD. Callers own gameplay, rewards and locks.
## Portraits use the registered card art and preserve the TCG guild frame/caption treatment.
extends RefCounted

const BOARD_BORDER_COLOR: Color = Color(0.35, 0.35, 0.4)
const SELECTION_COLOR: Color = Color.WHITE
const SUBTITLE_FONT_SIZE: int = 32
const TOURNAMENT_COLOR: Color = Color("#C0392B")
const SUBTITLE_COLOR: Color = Color(0.82, 0.78, 0.55)
const RARITY_COLORS: Array[Color] = [Color("#CD7F32"), Color("#AAB2BD"), Color("#E8B923"), Color("#8E44AD")]
const PREVIEW_BORDER_WIDTH: int = 6
const PREVIEW_CAPTION_HEIGHT: int = 38
const CAPTION_FONT_MAX: int = 30
const CAPTION_FONT_MIN: int = 14
const CAPTION_OUTLINE_SIZE: int = 4
const CAPTION_EMBOLDEN: float = 0.7
const CAPTION_TEXT_COLOR: Color = Color.BLACK

static func board_style() -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.06, 0.08)
	style.border_color = BOARD_BORDER_COLOR
	style.set_border_width_all(3)
	style.set_corner_radius_all(10)
	return style

static func fit_content(poster: Button, overlay: MarginContainer, stack: VBoxContainer) -> void:
	var sections: Array[Node] = stack.get_children()
	for section: Node in sections:
		var gap := Control.new()
		gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
		ignore_mouse(gap)
		stack.add_child(gap)
		stack.move_child(gap, section.get_index())
	var last_gap := Control.new()
	last_gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ignore_mouse(last_gap)
	stack.add_child(last_gap)
	overlay.set_anchors_preset(Control.PRESET_TOP_LEFT)
	var fit: Callable = func() -> void:
		if not is_instance_valid(poster) or not is_instance_valid(overlay):
			return
		var available: Vector2 = (poster.size - Vector2(12, 12)).max(Vector2.ONE)
		var needed: Vector2 = overlay.get_combined_minimum_size().max(Vector2.ONE)
		var factor: float = minf(1.0, minf(available.x / needed.x, available.y / needed.y))
		overlay.scale = Vector2.ONE * factor
		overlay.position = Vector2(6, 6)
		overlay.size = available / factor
	poster.resized.connect(fit)
	overlay.minimum_size_changed.connect(fit, CONNECT_DEFERRED)
	fit.call_deferred()

static func style_button(button: Button, color: Color, unlocked: bool) -> void:
	if unlocked:
		var normal: StyleBoxFlat = poster_style(color.darkened(0.7), color)
		button.add_theme_stylebox_override("normal", normal)

		var hover: StyleBoxFlat = poster_style(color.darkened(0.55), color.lightened(0.1))
		button.add_theme_stylebox_override("hover", hover)

		var pressed: StyleBoxFlat = poster_style(color.darkened(0.8), color)
		button.add_theme_stylebox_override("pressed", pressed)

		# Expand only the drawn focus border so keyboard selection does not shift neighbours.
		var focus: StyleBoxFlat = poster_style(color.darkened(0.35), SELECTION_COLOR)
		focus.set_border_width_all(6)
		focus.set_expand_margin_all(5)
		button.add_theme_stylebox_override("focus", focus)
	else:
		# Dimmed fill, but the themed (unlocked) colour is kept on the border.
		var disabled: StyleBoxFlat = poster_style(Color(0.13, 0.13, 0.16), color)
		button.add_theme_stylebox_override("disabled", disabled)

static func title_style(color: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0)
	style.border_color = color
	style.border_width_bottom = 3
	style.content_margin_bottom = 6
	return style

static func poster_style(fill: Color, border: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(3)
	style.set_corner_radius_all(8)
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	style.content_margin_left = 8
	style.content_margin_right = 8
	return style

static func status_band(line1: String, line2: String, line1_color: Color) -> Control:
	var layer: Control = Control.new()
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	ignore_mouse(layer)

	# Centre 20% of the poster, full width: anchors 0.4–0.6 vertically, 0–1 horizontally.
	var bar: PanelContainer = PanelContainer.new()
	bar.anchor_left = 0.0
	bar.anchor_right = 1.0
	bar.anchor_top = 0.4
	bar.anchor_bottom = 0.6
	bar.offset_left = 0.0
	bar.offset_right = 0.0
	bar.offset_top = 0.0
	bar.offset_bottom = 0.0
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0.6)
	bar.add_theme_stylebox_override("panel", style)
	ignore_mouse(bar)
	layer.add_child(bar)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 2)
	ignore_mouse(vb)
	bar.add_child(vb)

	# Line 1: the state ("LOCKED" / "COMING SOON").
	var l1: Label = Label.new()
	l1.text = line1
	l1.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l1.clip_text = true
	l1.add_theme_color_override("font_color", line1_color)
	l1.add_theme_font_size_override("font_size", 24)
	ignore_mouse(l1)
	vb.add_child(l1)

	# Line 2: the unlock description (blank for a coming-soon poster).
	var l2: Label = Label.new()
	l2.text = line2
	l2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l2.clip_text = true
	l2.add_theme_color_override("font_color", SUBTITLE_COLOR)
	l2.add_theme_font_size_override("font_size", UITouch.font_px(16))
	ignore_mouse(l2)
	vb.add_child(l2)

	return layer

static func ignore_mouse(control: Control) -> void:
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE

static func embolden_label(label: Label, amount: float) -> void:
	var apply: Callable = func() -> void:
		if not is_instance_valid(label):
			return
		var base_font: Font = label.get_theme_font("font")
		# Already emboldened (a re-entrant call would otherwise nest variations, compounding weight).
		if base_font == null or base_font is FontVariation:
			return
		var bold: FontVariation = FontVariation.new()
		bold.base_font = base_font
		bold.variation_embolden = amount
		label.add_theme_font_override("font", bold)
	apply.call_deferred()

static func portrait(card_id: StringName, text_color: Color, unlocked: bool, poster: Control) -> Control:
	var card: CardDefinition = CardDatabase.get_card(card_id) if card_id != &"" else null
	var faction: Constants.GuildFaction = card.faction if card != null else Constants.GuildFaction.IMPERIAL_LEGION
	var border_color: Color = Constants.GUILD_FILL_COLORS.get(faction, Color.WHITE)

	var block: VBoxContainer = VBoxContainer.new()
	block.name = "BountyPortrait"
	block.set_meta("card_id", card_id)
	block.add_theme_constant_override("separation", 6)
	ignore_mouse(block)

	# The square is free-positioned inside a plain holder so it can be sized to the full poster
	# width, spanning the whole row.
	var holder: Control = Control.new()
	holder.size_flags_horizontal = Control.SIZE_FILL
	ignore_mouse(holder)
	block.add_child(holder)

	var border: PanelContainer = PanelContainer.new()
	border.name = "ArtFrame"
	border.clip_contents = true
	var bs: StyleBoxFlat = StyleBoxFlat.new()
	bs.bg_color = Color(0, 0, 0, 0)
	bs.border_color = border_color
	bs.set_border_width_all(PREVIEW_BORDER_WIDTH)
	bs.set_corner_radius_all(6)
	border.add_theme_stylebox_override("panel", bs)
	if not unlocked:
		border.modulate = Color(1, 1, 1, 0.4)
	ignore_mouse(border)
	holder.add_child(border)

	var tex: Texture2D = CardDatabase.get_card_texture(card_id) if card_id != &"" else null
	if tex != null:
		var art: TextureRect = TextureRect.new()
		art.name = "CardArt"
		art.texture = tex
		# KEEP_ASPECT_COVERED fills the square and crops the 756×512 art to its centered
		# square region — no manual region math needed.
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.clip_contents = true
		ignore_mouse(art)
		border.add_child(art)
	else:
		# Art-less cards fall back to a flat guild-colored square, matching the board's
		# graceful fallback convention.
		var fallback: ColorRect = ColorRect.new()
		fallback.color = Constants.GUILD_COLORS.get(faction, Color(0.08, 0.08, 0.12))
		ignore_mouse(fallback)
		border.add_child(fallback)

	# Size the square to the full holder width, re-running on every resize so it stays
	# proportional. The holder reserves that height so the caption and rewards sit below the art
	# rather than over it.
	var fit_square: Callable = func() -> void:
		# Deferred layout may outlive a rebuilt poster.
		if not is_instance_valid(holder) or not is_instance_valid(border) or not is_instance_valid(poster):
			return
		var side: float = minf(holder.size.x, maxf(24.0, poster.size.y * 0.42))
		if not is_equal_approx(holder.custom_minimum_size.y, side):
			holder.custom_minimum_size.y = side
		border.size = Vector2(side, side)
		border.position = Vector2((holder.size.x - side) * 0.5, 0.0)
	holder.resized.connect(fit_square)
	block.tree_entered.connect(func() -> void:
		poster.resized.connect(fit_square))
	fit_square.call_deferred()

	# Caption: the name of the card whose art is shown. Sized up, emboldened, and inverted — black
	# text in a heavy light border, so it reads against the art it sits under.
	var caption: Label = Label.new()
	caption.text = card.card_name if card != null else ""
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	caption.custom_minimum_size = Vector2(0, PREVIEW_CAPTION_HEIGHT)
	caption.add_theme_color_override("font_color", CAPTION_TEXT_COLOR)
	caption.add_theme_constant_override("outline_size", CAPTION_OUTLINE_SIZE)
	caption.add_theme_color_override("font_outline_color", text_color)
	ignore_mouse(caption)
	block.add_child(caption)
	embolden_label(caption, CAPTION_EMBOLDEN)
	# Autoscaled AFTER the embolden is queued, so its own deferred fit measures the bold font and
	# a long name still shrinks to the poster width instead of clipping.
	MenuStyle.autoscale_label(caption, CAPTION_FONT_MAX, CAPTION_FONT_MIN)
	return block
