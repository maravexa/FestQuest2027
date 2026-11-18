## Bounty-board visuals shared by TCG and TD. Callers own gameplay, rewards and locks.
## Portraits use registered or caller-owned card art and preserve the shared frame/caption treatment.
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
static var _portrait_border_shader: Shader

const RARITY_TIERS := {
	"common": Color("#CD7F32"),
	"odd": Color("#AAB2BD"),
	"rare": Color("#E8B923"),
	"exotic": Color("#8E44AD"),
}


## The clickable titled shell used by bounty boards. The game owns the portrait,
## reward/notes footer, disabled reasons and press action.
static func make_poster(label: String, color: Color, unlocked: bool, title_height: float, outline: int) -> Dictionary:
	var poster := Button.new()
	poster.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	poster.size_flags_vertical = Control.SIZE_EXPAND_FILL
	poster.custom_minimum_size = Vector2(0, UITouch.min_target(120))
	poster.clip_text = true
	poster.disabled = not unlocked
	if not unlocked:
		poster.focus_mode = Control.FOCUS_NONE
	style_button(poster, color, unlocked)

	var overlay := MarginContainer.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right", "top", "bottom"]:
		overlay.add_theme_constant_override("margin_" + side, 14 if side in ["left", "right"] else 16)
	overlay.clip_contents = true
	ignore_mouse(overlay)
	poster.add_child(overlay)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 10)
	ignore_mouse(stack)
	overlay.add_child(stack)

	var title_box := PanelContainer.new()
	title_box.add_theme_stylebox_override("panel", title_style(Color.WHITE if unlocked else Color(0.62, 0.62, 0.68)))
	ignore_mouse(title_box)
	stack.add_child(title_box)
	var title := Label.new()
	title.text = label.to_upper()
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.clip_text = true
	title.custom_minimum_size.y = title_height
	title.add_theme_color_override("font_color", color)
	title.add_theme_constant_override("outline_size", outline)
	title.add_theme_color_override("font_outline_color", Color.BLACK)
	ignore_mouse(title)
	title_box.add_child(title)
	return {"button": poster, "overlay": overlay, "stack": stack, "title": title}


static func board_style() -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.06, 0.08)
	style.border_color = BOARD_BORDER_COLOR
	style.set_border_width_all(3)
	style.set_corner_radius_all(10)
	return style

static func fit_content(poster: Button, overlay: MarginContainer, stack: VBoxContainer,
		add_flexible_gaps: bool = true) -> void:
	if add_flexible_gaps:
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
	# Deferred callbacks can outlive a rebuilt board. Resolve weak refs inside the
	# callback; capturing Nodes directly errors before a validity guard can run.
	var poster_ref: WeakRef = weakref(poster)
	var overlay_ref: WeakRef = weakref(overlay)
	var fit: Callable = func() -> void:
		var current_poster: Button = poster_ref.get_ref()
		var current_overlay: MarginContainer = overlay_ref.get_ref()
		if current_poster == null or current_overlay == null:
			return
		var available: Vector2 = (current_poster.size - Vector2(12, 12)).max(Vector2.ONE)
		var needed: Vector2 = current_overlay.get_combined_minimum_size().max(Vector2.ONE)
		var factor: float = minf(1.0, minf(available.x / needed.x, available.y / needed.y))
		current_overlay.scale = Vector2.ONE * factor
		current_overlay.position = Vector2(6, 6)
		current_overlay.size = available / factor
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
	var label_ref: WeakRef = weakref(label)
	var apply: Callable = func() -> void:
		var current_label: Label = label_ref.get_ref()
		if current_label == null:
			return
		var base_font: Font = current_label.get_theme_font("font")
		# Already emboldened (a re-entrant call would otherwise nest variations, compounding weight).
		if base_font == null or base_font is FontVariation:
			return
		var bold: FontVariation = FontVariation.new()
		bold.base_font = base_font
		bold.variation_embolden = amount
		current_label.add_theme_font_override("font", bold)
	apply.call_deferred()

static func portrait(card_id: StringName, text_color: Color, unlocked: bool, poster: Control,
		preserve_full_art: bool = false, caption_override: String = "",
		texture_override: Texture2D = null, portrait_border_colors: Array[Color] = [],
		rainbow_border: bool = false, artwork_reference:Dictionary={}) -> Control:
	# A caller-owned texture can represent an isolated catalogue whose IDs are
	# deliberately absent from CardDatabase, so do not query the global registry.
	var card: CardDefinition = null
	if texture_override == null and artwork_reference.is_empty() and card_id != &"":
		card = CardDatabase.get_card(card_id)
	var faction: Constants.GuildFaction = card.faction if card != null else Constants.GuildFaction.IMPERIAL_LEGION
	var border_color: Color = Constants.GUILD_FILL_COLORS.get(faction, Color.WHITE)
	var resolved_border_colors: Array[Color] = portrait_border_colors.duplicate()
	if resolved_border_colors.is_empty():
		resolved_border_colors.append(border_color)

	var block: VBoxContainer = VBoxContainer.new()
	block.name = "BountyPortrait"
	block.set_meta("card_id", card_id)
	block.set_meta("border_colors", resolved_border_colors)
	block.set_meta("rainbow_border", rainbow_border)
	block.add_theme_constant_override("separation", 6)
	ignore_mouse(block)

	# The art frame is free-positioned inside a plain holder so it can span the poster row while
	# retaining either Campaign's square treatment or the source illustration's full ratio.
	var holder: Control = Control.new()
	holder.size_flags_horizontal = Control.SIZE_FILL
	ignore_mouse(holder)
	block.add_child(holder)

	var border: PanelContainer = PanelContainer.new()
	border.name = "ArtFrame"
	border.clip_contents = true
	var bs: StyleBoxFlat = StyleBoxFlat.new()
	bs.bg_color = Color(0, 0, 0, 0)
	bs.border_color = resolved_border_colors[0]
	bs.set_border_width_all(0 if rainbow_border or resolved_border_colors.size() > 1 else PREVIEW_BORDER_WIDTH)
	bs.set_corner_radius_all(6)
	border.add_theme_stylebox_override("panel", bs)
	if not unlocked:
		border.modulate = Color(1, 1, 1, 0.4)
	ignore_mouse(border)
	holder.add_child(border)
	if rainbow_border or resolved_border_colors.size() > 1:
		border.add_child(_gradient_border(resolved_border_colors, rainbow_border))

	var reference:Dictionary=artwork_reference
	if texture_override!=null:reference={"texture":texture_override}
	elif reference.is_empty() and card_id!=&"":reference=CardDatabase.get_card_artwork_reference(card_id)
	var fallback:=ColorRect.new();fallback.color=Constants.GUILD_COLORS.get(faction,Color(0.08,0.08,0.12));ignore_mouse(fallback);border.add_child(fallback)
	var art=preload("res://shared/ui/async_artwork_view.gd").new()
	art.name="CardArt";art.reference=reference
	art.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED if preserve_full_art else TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.expand_mode=TextureRect.EXPAND_IGNORE_SIZE;art.clip_contents=true;ignore_mouse(art);border.add_child(art)
	var art_ref:WeakRef=weakref(art)

	# Re-run on every resize so the campaign keeps its square crop while callers requesting full
	# art receive a frame with the texture's own aspect ratio and no letterboxing.
	var holder_ref: WeakRef = weakref(holder)
	var border_ref: WeakRef = weakref(border)
	var poster_ref: WeakRef = weakref(poster)
	var fit_frame: Callable = func() -> void:
		# Deferred layout may outlive a rebuilt poster.
		var current_holder: Control = holder_ref.get_ref()
		var current_border: PanelContainer = border_ref.get_ref()
		var current_poster: Control = poster_ref.get_ref()
		if current_holder == null or current_border == null or current_poster == null:
			return
		var max_height: float = maxf(24.0, current_poster.size.y * float(current_poster.get_meta("portrait_height_ratio", 0.42)))
		var frame_size := Vector2(minf(current_holder.size.x, max_height), minf(current_holder.size.x, max_height))
		var current_art:TextureRect=art_ref.get_ref()
		var tex:Texture2D=current_art.texture if current_art!=null else null
		if preserve_full_art and tex != null and tex.get_width() > 0 and tex.get_height() > 0:
			frame_size = Vector2(current_holder.size.x, current_holder.size.x * float(tex.get_height()) / float(tex.get_width()))
			if frame_size.y > max_height:
				frame_size *= max_height / frame_size.y
		if not is_equal_approx(current_holder.custom_minimum_size.y, frame_size.y):
			current_holder.custom_minimum_size.y = frame_size.y
		current_border.size = frame_size
		current_border.position = Vector2((current_holder.size.x - frame_size.x) * 0.5,
			maxf(0.0, (current_holder.size.y - frame_size.y) * 0.5))
	art.artwork_ready.connect(fit_frame)
	holder.resized.connect(fit_frame)
	block.tree_entered.connect(func() -> void:
		var current_poster: Control = poster_ref.get_ref()
		if current_poster != null and not current_poster.resized.is_connected(fit_frame):
			current_poster.resized.connect(fit_frame))
	fit_frame.call_deferred()

	# Caption: the name of the card whose art is shown. Sized up, emboldened, and inverted — black
	# text in a heavy light border, so it reads against the art it sits under.
	var caption: Label = Label.new()
	caption.text = caption_override if not caption_override.is_empty() else card.card_name if card != null else ""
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

static func _gradient_border(colors: Array[Color], rainbow: bool) -> ColorRect:
	if _portrait_border_shader == null:
		_portrait_border_shader = Shader.new()
		_portrait_border_shader.code = """
shader_type canvas_item;
uniform vec2 control_size = vec2(1.0);
uniform float border_width = 6.0;
uniform float corner_radius = 6.0;
uniform int color_count = 2;
uniform bool rainbow = false;
uniform vec4 color_0 : source_color = vec4(1.0);
uniform vec4 color_1 : source_color = vec4(1.0);
uniform vec4 color_2 : source_color = vec4(1.0);

float rounded_box(vec2 point, vec2 half_size, float radius) {
	vec2 delta = abs(point) - half_size + vec2(radius);
	return min(max(delta.x, delta.y), 0.0) + length(max(delta, vec2(0.0))) - radius;
}

vec3 rainbow_color(float hue) {
	vec3 phases = abs(fract(hue + vec3(0.0, 0.6666667, 0.3333333)) * 6.0 - 3.0);
	return clamp(phases - 1.0, 0.0, 1.0);
}

void fragment() {
	vec2 point = UV * control_size - control_size * 0.5;
	float outer_distance = rounded_box(point, control_size * 0.5, corner_radius);
	vec2 inner_size = max(control_size * 0.5 - vec2(border_width), vec2(0.0));
	float inner_distance = rounded_box(point, inner_size, max(corner_radius - border_width, 0.0));
	float feather = max(fwidth(outer_distance), 0.75);
	float mask = (1.0 - smoothstep(-feather, feather, outer_distance))
		* smoothstep(-feather, feather, inner_distance);
	float diagonal = clamp((UV.x + UV.y) * 0.5, 0.0, 1.0);
	vec4 tint;
	if (rainbow) {
		tint = vec4(rainbow_color(diagonal * 0.83), 1.0);
	} else if (color_count >= 3) {
		tint = diagonal < 0.5
			? mix(color_0, color_1, diagonal * 2.0)
			: mix(color_1, color_2, (diagonal - 0.5) * 2.0);
	} else {
		tint = mix(color_0, color_1, diagonal);
	}
	COLOR = vec4(tint.rgb, tint.a * mask);
}
"""
	var overlay := ColorRect.new()
	overlay.name = "GradientBorder"
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.color = Color.WHITE
	overlay.z_index = 1
	ignore_mouse(overlay)
	var material := ShaderMaterial.new()
	material.shader = _portrait_border_shader
	material.set_shader_parameter("border_width", float(PREVIEW_BORDER_WIDTH))
	material.set_shader_parameter("corner_radius", 6.0)
	material.set_shader_parameter("color_count", mini(colors.size(), 3))
	material.set_shader_parameter("rainbow", rainbow)
	material.set_shader_parameter("color_0", colors[0])
	material.set_shader_parameter("color_1", colors[mini(1, colors.size() - 1)])
	material.set_shader_parameter("color_2", colors[mini(2, colors.size() - 1)])
	overlay.material = material
	var overlay_ref: WeakRef = weakref(overlay)
	var material_ref: WeakRef = weakref(material)
	var resize_material := func() -> void:
		var live_overlay: ColorRect = overlay_ref.get_ref() as ColorRect
		var live_material: ShaderMaterial = material_ref.get_ref() as ShaderMaterial
		if live_overlay != null and live_material != null:
			live_material.set_shader_parameter("control_size", live_overlay.size.max(Vector2.ONE))
	overlay.resized.connect(resize_material)
	resize_material.call_deferred()
	return overlay
