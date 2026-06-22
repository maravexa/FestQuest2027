## ThemedDropdown — the game-wide dropdown selector with a unified, themeable identity.
##
## Drop-in replacement for the native OptionButton: it extends OptionButton, so every call site keeps
## using the same API (add_item / add_icon_item / selected / item_selected / get_item_id / show_popup).
## What it adds on top:
##   - One unified look for the BUTTON FACE *and the popup list*, read from the Unified Theme system
##     (UIThemeMgr) instead of Godot's default/OS theme. Restyles live on UIThemeMgr.theme_changed.
##   - Enforced thumbnail icons: any item icon (e.g. a living-type / attack-type glyph, or a portrait)
##     is capped to a thumbnail on both the face and the list, so a full-resolution texture never
##     renders huge inside the dropdown.
##   - Responsive sizing: font size, padding and icon cap scale with the viewport height so the control
##     reads correctly across resolutions, re-fitting on window resize.
##
## Theming: the look comes from the active theme's &"dropdown" UITextStyle (popup/face fill + border +
## hover-border + corner radius + text colour + outline + font size) plus the theme's dropdown_icon_max
## token. Both are editable in the Unified Theme Editor (the "Dropdowns" section). A consumer points the
## control at a context via `theme_context` (e.g. &"tcg_menu"); the empty default falls back to the
## shared code defaults so an unbound dropdown still looks unified.
class_name ThemedDropdown
extends OptionButton

## Which UIThemeMgr context this dropdown follows. Empty = use the shared code defaults (still unified,
## just not bound to a specific game's editable theme).
@export var theme_context: StringName = &"":
	set(value):
		theme_context = value
		if is_inside_tree():
			_apply_dropdown_theme()

## When true (default) the component sets the face + popup font size responsively. Screens with their
## own responsive font system (e.g. the card editor's _reg_option/_apply_responsive_fonts) set this
## false so they keep control of the font size; the component still themes colours, borders and icons.
@export var manage_font_size: bool = true:
	set(value):
		manage_font_size = value
		if is_inside_tree():
			_apply_dropdown_theme()

## When true (default) item icons are capped to a thumbnail width on both the face and the popup list.
@export var enforce_icon_thumbnails: bool = true:
	set(value):
		enforce_icon_thumbnails = value
		if is_inside_tree():
			_apply_dropdown_theme()

## Multiplier applied to the POPUP LIST only (not the button face): its font size, row height, and
## item thumbnail cap. 1.0 leaves the list matching the face (the default everywhere). The card editor
## sets this to 2.0 so its dropdown lines are twice as tall with twice-as-large text and thumbnails for
## easy scanning, while the compact button face keeps its own responsive font.
@export var list_scale: float = 1.0:
	set(value):
		list_scale = maxf(0.5, value)
		if is_inside_tree():
			_apply_dropdown_theme()

## Design resolution height the responsive scale is measured against (matches the project's 1080p base).
const REFERENCE_VIEWPORT_HEIGHT: float = 1080.0
const BASE_FONT_SIZE: int = 18
const MIN_FONT_SIZE: int = 11
const MAX_FONT_SIZE: int = 42
const SCALE_MIN: float = 0.6
const SCALE_MAX: float = 2.2


## Convenience factory: a new ThemedDropdown already bound to a theme context. Lets a call site swap
## `OptionButton.new()` for `ThemedDropdown.make(&"tcg_menu")` in one step (the context is stored now and
## applied when the control enters the tree).
static func make(context: StringName = &"") -> ThemedDropdown:
	var dropdown := ThemedDropdown.new()
	dropdown.theme_context = context
	return dropdown


func _ready() -> void:
	if not UIThemeMgr.theme_changed.is_connected(_on_theme_changed):
		UIThemeMgr.theme_changed.connect(_on_theme_changed)
	var vp: Viewport = get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_viewport_resized):
		vp.size_changed.connect(_on_viewport_resized)
	_apply_dropdown_theme()


func _exit_tree() -> void:
	if UIThemeMgr.theme_changed.is_connected(_on_theme_changed):
		UIThemeMgr.theme_changed.disconnect(_on_theme_changed)
	var vp: Viewport = get_viewport()
	if vp != null and vp.size_changed.is_connected(_on_viewport_resized):
		vp.size_changed.disconnect(_on_viewport_resized)


func _on_theme_changed(context_id: StringName) -> void:
	if context_id == theme_context:
		_apply_dropdown_theme()


func _on_viewport_resized() -> void:
	_apply_dropdown_theme()


## Viewport-relative scale so font / padding / icon cap track the resolution (clamped to a sane band).
func _viewport_scale() -> float:
	var vp: Viewport = get_viewport()
	if vp == null:
		return 1.0
	var h: float = vp.get_visible_rect().size.y
	if h <= 0.0:
		return 1.0
	return clampf(h / REFERENCE_VIEWPORT_HEIGHT, SCALE_MIN, SCALE_MAX)


## Repaints the face + popup from the active theme's &"dropdown" style and the icon-cap token. Safe to
## call repeatedly; every visual is set via theme overrides so it composes with the engine widget.
func _apply_dropdown_theme() -> void:
	if not is_inside_tree():
		return
	var t: UITheme = UIThemeMgr.get_theme(theme_context)
	var ds: UITextStyle = UIThemeMgr.get_text_style(theme_context, &"dropdown")
	if ds == null:
		ds = UITextStyle.new()
	var scale: float = _viewport_scale()
	var font_size: int = ds.font_size if ds.font_size > 0 else BASE_FONT_SIZE
	font_size = clampi(int(round(float(font_size) * scale)), MIN_FONT_SIZE, MAX_FONT_SIZE)
	var radius: int = ds.corner_radius
	var border_w: int = ds.border_width
	var pad_h: int = maxi(6, int(round(8.0 * scale)))
	var pad_v: int = maxi(3, int(round(4.0 * scale)))
	var hover_border: Color = ds.border_hover_color if ds.border_hover_color.a > 0.0 \
		else ds.border_color.lightened(0.25)

	# --- Button face ---
	add_theme_stylebox_override("normal", _box(ds.fill_color, ds.border_color, border_w, radius, pad_h, pad_v))
	var hover_box: StyleBoxFlat = _box(ds.fill_color.lightened(0.08), hover_border, border_w, radius, pad_h, pad_v)
	add_theme_stylebox_override("hover", hover_box)
	add_theme_stylebox_override("focus", hover_box)
	add_theme_stylebox_override("pressed", _box(ds.fill_color.darkened(0.12), ds.border_color, border_w, radius, pad_h, pad_v))
	add_theme_stylebox_override("disabled", _box(ds.fill_color.darkened(0.25), ds.border_color, border_w, radius, pad_h, pad_v))
	add_theme_color_override("font_color", ds.text_color)
	add_theme_color_override("font_hover_color", t.text_hover)
	add_theme_color_override("font_pressed_color", t.text_dim)
	add_theme_color_override("font_focus_color", ds.text_color)
	add_theme_color_override("font_disabled_color", t.text_disabled)
	if ds.outline_width > 0:
		add_theme_constant_override("outline_size", ds.outline_width)
		add_theme_color_override("font_outline_color", ds.outline_color)
	if manage_font_size:
		add_theme_font_size_override("font_size", font_size)

	# --- Popup list ---
	var pop: PopupMenu = get_popup()
	if pop != null:
		var popup_fill: Color = ds.fill_color
		popup_fill.a = maxf(popup_fill.a, 0.97)  # solid enough to read over the content behind it
		pop.add_theme_stylebox_override("panel", _box(popup_fill, ds.border_color, maxi(1, border_w), radius, pad_h, pad_v))
		pop.add_theme_stylebox_override("hover", _box(t.bg_hover, hover_border, 0, maxi(0, radius - 2), pad_h, pad_v))
		pop.add_theme_color_override("font_color", ds.text_color)
		pop.add_theme_color_override("font_hover_color", t.text_hover)
		pop.add_theme_color_override("font_accelerator_color", t.text_dim)
		pop.add_theme_color_override("font_disabled_color", t.text_disabled)
		var scaled_list: bool = not is_equal_approx(list_scale, 1.0)
		# Popup list font. With list_scale > 1 the list reads larger than the compact button face, basing
		# its size on the live face font so it stays proportional even when a host (the card editor) owns
		# the face size. Default behaviour is unchanged: face font, only when this component manages it.
		if manage_font_size or scaled_list:
			var face_fs: int = font_size if manage_font_size else get_theme_font_size(&"font_size")
			if face_fs <= 0:
				face_fs = font_size
			var list_fs: int = clampi(int(round(float(face_fs) * list_scale)), MIN_FONT_SIZE, MAX_FONT_SIZE)
			pop.add_theme_font_size_override("font_size", list_fs)
		# Taller rows for a scaled list (the "twice as tall" ask) via extra vertical item separation.
		if scaled_list:
			pop.add_theme_constant_override("v_separation", maxi(2, int(round(8.0 * scale * list_scale))))
		if enforce_icon_thumbnails:
			var icon_max: int = t.dropdown_icon_max if t.dropdown_icon_max > 0 else int(round(float(font_size) * 1.4))
			icon_max = maxi(8, icon_max)
			# The list thumbnails scale with the list; the button face icon keeps the compact cap.
			pop.add_theme_constant_override("icon_max_width", maxi(8, int(round(float(icon_max) * list_scale))))
			add_theme_constant_override("icon_max_width", icon_max)


## Builds a StyleBoxFlat from explicit fill/border/width/radius + padding (the one box shape this
## component paints for both the face states and the popup chrome).
func _box(fill: Color, border: Color, width: int, radius: int, pad_h: int, pad_v: int) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = fill
	sb.border_color = border
	sb.set_border_width_all(width)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	return sb
