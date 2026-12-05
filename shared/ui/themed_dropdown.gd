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
##   - Short-window compensation: the face/list font (and the padding that wraps it) is lifted through
##     UITextStandard.growth_for when the keep_height canvas would shrink it below the physical floor,
##     re-fitting on window resize. It is 1.0 at the 1080 reference and above, so the authored look is
##     unchanged there. This used to be a viewport-height ratio, which under keep_height is constantly
##     1080 and therefore inert — see docs/systems/ui/text.md, which names this file as the trap.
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

## Optional popup magnification; ordinary selectors share face/list sizing at 1.0.
@export var list_scale: float = 1.0:
	set(value):
		list_scale = maxf(0.5, value)
		if is_inside_tree():
			_apply_dropdown_theme()

## The default custom list supports colored text, thumbnails and typing in the selector line.
## The native fallback remains available for legacy integrations.
@export var use_custom_popup: bool = true:
	set(value):
		use_custom_popup = value
		if is_inside_tree():
			_refresh_custom_face_color()

## Per-item text colors keyed by item ID and text; filtering does not mutate item metadata.
var _item_text_colors: Dictionary = {}

## Custom-popup nodes, built lazily and freed with this control (the layer is a child of self).
var _custom_layer: CanvasLayer = null
var _custom_root: Control = null
var _custom_panel: PanelContainer = null
var _custom_rows: VBoxContainer = null
var _custom_popup_open: bool = false
var _search: LineEdit
var _scroll: ScrollContainer
var _matches: Array[int] = []
var _active_match: int = -1
var _last_selection: int = -2
static var _open_dropdown: ThemedDropdown

signal popup_opened
signal popup_closed

## Last physical-floor growth factor computed for the face, reused when the native popup re-syncs its
## metrics on open (see _sync_native_popup_metrics).
var _last_growth_scale: float = 1.0

const BASE_FONT_SIZE: int = 18
## Matches UITextStandard's 12px logical floor — the dropdown is player-facing text like any other.
const MIN_FONT_SIZE: int = 12
const MAX_FONT_SIZE: int = 42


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
	# The WINDOW, not the viewport: growth_for measures the real window height, because under
	# keep_height the viewport's own height never moves. Same signal UIText/UITextStandard use.
	var win: Window = get_window()
	if win != null and not win.size_changed.is_connected(_on_window_resized):
		win.size_changed.connect(_on_window_resized)
	fit_to_longest_item = false
	clip_text = true
	resized.connect(_on_face_resized)
	_apply_dropdown_theme()


func _on_face_resized() -> void:
	if manage_font_size:
		_apply_dropdown_theme()
	if _custom_popup_open:
		_layout_custom_popup()


func _process(_delta: float) -> void:
	# OptionButton.selected can be assigned by existing consumers without emitting a signal.
	if selected != _last_selection:
		_last_selection = selected
		_refresh_custom_face_color()
	if enforce_icon_thumbnails and selected >= 0:
		var current_icon: Texture2D = get_item_icon(selected)
		if current_icon != null and not is_equal_approx(current_icon.get_width(), current_icon.get_height()):
			set_item_icon(selected, _bounded_thumbnail(current_icon))
	if _custom_popup_open and (disabled or not is_visible_in_tree()):
		_hide_custom_popup(false)


func _exit_tree() -> void:
	if _open_dropdown == self:
		_open_dropdown = null
	if UIThemeMgr.theme_changed.is_connected(_on_theme_changed):
		UIThemeMgr.theme_changed.disconnect(_on_theme_changed)
	var win: Window = get_window()
	if win != null and win.size_changed.is_connected(_on_window_resized):
		win.size_changed.disconnect(_on_window_resized)


func _on_theme_changed(context_id: StringName) -> void:
	if context_id == theme_context:
		_apply_dropdown_theme()
		if _custom_popup_open:
			_show_custom_popup(_search.text)


func _on_window_resized() -> void:
	_apply_dropdown_theme()


## Repaints the face + popup from the active theme's &"dropdown" style and the icon-cap token. Safe to
## call repeatedly; every visual is set via theme overrides so it composes with the engine widget.
func _apply_dropdown_theme() -> void:
	if not is_inside_tree():
		return
	var t: UITheme = UIThemeMgr.get_theme(theme_context)
	var ds: UITextStyle = UIThemeMgr.get_text_style(theme_context, &"dropdown")
	if ds == null:
		ds = UITextStyle.new()
	var base_fs: int = ds.font_size if ds.font_size > 0 else BASE_FONT_SIZE
	# 1.0 at/above the 1080 reference; only a short window lifts it, and only far enough to clear
	# the physical floor. Padding rides the same factor so a lifted glyph keeps its breathing room.
	var scale: float = UITextStandard.growth_for(float(base_fs), self)
	_last_growth_scale = scale
	var font_size: int = UITouch.font_px(clampi(int(round(float(base_fs) * scale)), MIN_FONT_SIZE, MAX_FONT_SIZE))
	# Tall selectors (deck headers) use their allocated height, without making long names
	# or ultrawide windows force oversized text in ordinary form rows.
	if manage_font_size:
		font_size = maxi(font_size, mini(MAX_FONT_SIZE, int(size.y * 0.48)))
	var radius: int = ds.corner_radius
	var border_w: int = ds.border_width
	var pad_h: int = maxi(6, int(round(8.0 * scale)))
	# The face's metrics must follow the font the face ACTUALLY draws with, which is not always the one
	# computed above: a host that sets manage_font_size = false owns the face size itself (the card
	# editor's ResponsiveFontGroup rewrites it as its column resizes). Deriving padding and the icon cap
	# from the theme's base size while the face renders at a host-owned size is what made the editor's
	# dropdowns disagree in height — the icon-bearing ones (guild / rarity / living / attack type) sized
	# off one number while their text-only neighbours sized off another.
	var face_fs: int = _effective_face_font_size(font_size)
	var pad_v: int = _row_pad_v(face_fs, maxi(3, int(round(4.0 * scale))))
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
		# Popup list font / row height / thumbnails, from the same source the custom rows use. Also
		# re-applied on about_to_popup, because a host-owned face size can change after this runs.
		_sync_native_popup_metrics(scale)
		if enforce_icon_thumbnails:
			# The face icon tracks the FACE font and is capped to it, so an icon-bearing dropdown is
			# never taller than the text-only one beside it. The theme's dropdown_icon_max still sets
			# the ceiling where it is configured, but it cannot push the face past its own line height.
			var icon_ceiling: int = t.dropdown_icon_max if t.dropdown_icon_max > 0 else int(round(float(face_fs) * 1.4))
			var icon_max: int = mini(icon_ceiling, int(floor(get_theme_font("font").get_height(face_fs))))
			# The button face icon keeps the compact cap; the LIST thumbnails are sized in the sync above.
			add_theme_constant_override("icon_max_width", maxi(8, icon_max))
		if not pop.about_to_popup.is_connected(_on_native_popup_about_to_show):
			pop.about_to_popup.connect(_on_native_popup_about_to_show)

	# In custom-popup mode keep the face tinted to the selected item's colour (theming would otherwise
	# reset it to the theme text colour).
	_refresh_custom_face_color()


## The size the FACE actually draws its text at. When this component manages the font that is the size
## it just computed; when a host owns it (manage_font_size = false) it is whatever override the host
## last wrote, which get_theme_font_size resolves for us. `fallback` covers the case where no host has
## written one yet, so an unmanaged dropdown still lays out sensibly on its first paint.
func _effective_face_font_size(fallback: int) -> int:
	if manage_font_size:
		return fallback
	var owned: int = get_theme_font_size(&"font_size")
	return owned if owned > 0 else fallback


## Re-derives the face's padding and icon cap from the font size a HOST has since written. A host that
## owns the face font (manage_font_size = false) must call this after changing it, otherwise the face
## keeps the padding computed for the previous size and dropdowns drift out of alignment with each
## other. Cheap: it is the same theme pass the component already runs on theme change and resize.
func refresh_face_metrics() -> void:
	_apply_dropdown_theme()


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


# ===========================================================================
# Custom popup — per-item coloured TEXT rows (use_custom_popup)
# ===========================================================================

## Sets the text colour of item `idx` for the custom popup + (when it is the selection) the button face.
## No visible effect until use_custom_popup is enabled.
func set_item_text_color(idx: int, color: Color) -> void:
	_item_text_colors[_color_key(idx)] = color
	if idx == selected:
		_refresh_custom_face_color()

func clear_item_text_colors() -> void:
	_item_text_colors.clear()
	_refresh_custom_face_color()

func _color_key(idx: int) -> String:
	return "%s:%s" % [get_item_id(idx), get_item_text(idx)]

## Key by stable item identity, not the visible/filtered row index.
func get_item_text_color(idx: int) -> Color:
	var ds: UITextStyle = UIThemeMgr.get_text_style(theme_context, &"dropdown")
	var fallback: Color = ds.text_color if ds != null else Color.WHITE
	return _item_text_colors.get(_color_key(idx), fallback) if idx >= 0 and idx < item_count else fallback

func _refresh_custom_face_color() -> void:
	var col: Color = get_item_text_color(selected)
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		add_theme_color_override(state, col)

## Opt into normal arrow traversal on the closed face. The list still uses up/down.
var arrows_open_popup := true
var prefer_selected_match := false

func _gui_input(event: InputEvent) -> void:
	if disabled or not use_custom_popup:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		_toggle_custom_popup()
	elif event is InputEventJoypadButton and event.is_action_pressed(&"ui_accept"):
		accept_event()
		_show_custom_popup()
	elif event is InputEventKey and event.pressed:
		if event.keycode in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER] or arrows_open_popup and event.keycode in [KEY_DOWN, KEY_UP]:
			accept_event()
			_show_custom_popup()
		elif event.unicode >= 32 and not event.ctrl_pressed and not event.alt_pressed and not event.meta_pressed:
			accept_event()
			_show_custom_popup(String.chr(event.unicode))

func _input(event: InputEvent) -> void:
	if _custom_popup_open and not preload("res://shared/ui/overlay_host.gd").is_active(_custom_root): return
	if _custom_popup_open and event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
		if _custom_panel.get_global_rect().has_point(event.position) or _search.get_global_rect().has_point(event.position):
			_scroll.scroll_vertical += (-1 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1)*maxi(48,_custom_list_font_size()*3)
			get_viewport().set_input_as_handled();return
	if _custom_popup_open and (event is InputEventJoypadButton or event is InputEventJoypadMotion or event is InputEventAction):
		if event.is_action_pressed(&"ui_cancel"):
			_hide_custom_popup()
		elif event.is_action_pressed(&"ui_up") or event.is_action_pressed(&"ui_down"):
			_step_match(-1 if event.is_action_pressed(&"ui_up") else 1)
		elif event.is_action_pressed(&"ui_accept") and _active_match >= 0 and _active_match < _matches.size():
			_choose_item(_matches[_active_match])
		else:
			return
		get_viewport().set_input_as_handled()
		return
	if not _custom_popup_open or not event is InputEventKey or not event.pressed:
		return
	match event.keycode:
		KEY_ESCAPE:
			_hide_custom_popup()
		KEY_DOWN, KEY_UP:
			_step_match(1 if event.keycode == KEY_DOWN else -1)
		KEY_ENTER, KEY_KP_ENTER:
			if _active_match >= 0 and _active_match < _matches.size():
				_choose_item(_matches[_active_match])
		KEY_TAB:
			_hide_custom_popup()
			return # Allow normal focus traversal after restoring focus to the face.
		_:
			return
	get_viewport().set_input_as_handled()

func _step_match(direction: int) -> void:
	if not _matches.is_empty():
		_active_match = posmod(_active_match + direction, _matches.size())
		_mark_active_match()


func _toggle_custom_popup() -> void:
	if _custom_popup_open:
		_hide_custom_popup()
	else:
		_show_custom_popup()

func _show_custom_popup(query: String = "") -> void:
	if disabled or not is_visible_in_tree():
		return
	if is_instance_valid(_open_dropdown) and _open_dropdown != self:
		_open_dropdown._hide_custom_popup(false)
	_open_dropdown = self
	var was_open: bool = _custom_popup_open
	_ensure_custom_nodes()
	_search.text = query
	_search.placeholder_text = get_item_text(selected) if selected >= 0 else "Type to filter…"
	_search.add_theme_font_size_override("font_size", get_theme_font_size("font_size"))
	_search.add_theme_font_override("font", get_theme_font("font"))
	_search.add_theme_stylebox_override("normal", get_theme_stylebox("normal"))
	_search.add_theme_stylebox_override("focus", get_theme_stylebox("focus"))
	_search.add_theme_color_override("font_color", get_item_text_color(selected))
	_search.add_theme_color_override("font_placeholder_color", get_item_text_color(selected))
	_search.add_theme_constant_override("outline_size", get_theme_constant("outline_size"))
	_search.add_theme_color_override("font_outline_color", get_theme_color("font_outline_color"))
	_populate_custom_panel()
	_layout_custom_popup()
	_custom_root.show()
	_mark_active_match()
	_custom_popup_open = true
	_search.grab_focus()
	_search.caret_column = query.length()
	if not was_open:
		popup_opened.emit()

func _hide_custom_popup(restore_focus: bool = true) -> void:
	if not _custom_popup_open:
		return
	_custom_root.hide()
	_custom_popup_open = false
	if _open_dropdown == self:
		_open_dropdown = null
	if restore_focus and is_visible_in_tree() and not disabled:
		grab_focus()
	popup_closed.emit()

func _choose_item(idx: int) -> void:
	if idx < 0 or idx >= item_count or is_item_disabled(idx) or get_popup().is_item_separator(idx):
		return
	select(idx)
	_refresh_custom_face_color()
	_hide_custom_popup()
	item_selected.emit(idx)

func _mark_active_match() -> void:
	if _active_match < 0:
		return
	for child: Node in _custom_rows.get_children():
		if child is Button:
			child.set_pressed_no_signal(child.get_meta(&"source_index", -1) == _matches[_active_match])
			if child.button_pressed:
				_scroll.ensure_control_visible(child)

## Lazily builds the popup's CanvasLayer (high layer → always above top_level overlays) + a full-screen
## click-catcher (click outside closes) + the framed panel the rows live in.
func _ensure_custom_nodes() -> void:
	if _custom_layer != null and is_instance_valid(_custom_layer):
		return
	_custom_layer = CanvasLayer.new()
	_custom_layer.layer = 100 # Legacy wrapper; actual popup surface uses the owned stack.
	add_child(_custom_layer)

	_custom_root = Control.new()
	_custom_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_custom_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_custom_root.visible = false
	_custom_root.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and (e as InputEventMouseButton).pressed and e.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT]:
			_hide_custom_popup())
	_custom_layer.add_child(_custom_root)
	preload("res://shared/ui/overlay_host.gd").own(_custom_root, true, self)

	_custom_panel = PanelContainer.new()
	_custom_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_custom_root.add_child(_custom_panel)

	# The scroll + row list are built once; _populate_custom_panel only swaps the rows.
	var scroll: ScrollContainer = ScrollContainer.new()
	_scroll = scroll
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_custom_panel.add_child(scroll)

	_custom_rows = VBoxContainer.new()
	_custom_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_custom_rows.add_theme_constant_override("separation", 0)
	scroll.add_child(_custom_rows)
	_search = LineEdit.new()
	_search.context_menu_enabled = false
	_search.name = "Filter"
	_search.select_all_on_focus = true
	_custom_root.add_child(_search)
	_search.text_changed.connect(func(_query: String) -> void:
		_populate_custom_panel()
		_layout_custom_popup())

## Rebuilds the popup rows + chrome from the live items / colours each time it opens.
func _populate_custom_panel() -> void:
	for c: Node in _custom_rows.get_children():
		c.free()  # immediate so the list never shows old + new rows for a frame
	var t: UITheme = UIThemeMgr.get_theme(theme_context)
	var ds: UITextStyle = UIThemeMgr.get_text_style(theme_context, &"dropdown")
	if ds == null:
		ds = UITextStyle.new()
	var fill: Color = ds.fill_color
	fill.a = maxf(fill.a, 0.98)  # solid so the rows read over the content behind
	_custom_panel.add_theme_stylebox_override("panel",
		_box(fill, ds.border_color, maxi(1, ds.border_width), ds.corner_radius, 4, 4))

	var list_fs: int = _custom_list_font_size()
	var icon_cap: int = _custom_icon_cap()
	_matches.clear()
	var query: String = _search.text.strip_edges()
	for i: int in range(get_item_count()):
		if not query.is_empty() and (not get_item_text(i).containsn(query) or get_popup().is_item_separator(i)):
			continue
		_custom_rows.add_child(_build_custom_row(i, ds, t, list_fs, icon_cap))
		if not is_item_disabled(i) and not get_popup().is_item_separator(i):
			_matches.append(i)
	_active_match = 0 if not _matches.is_empty() else -1
	if prefer_selected_match and query.is_empty():
		var selected_match := _matches.find(selected)
		if selected_match >= 0:
			_active_match = selected_match
	if _custom_rows.get_child_count() == 0:
		var empty := Label.new()
		empty.text = "No matches"
		empty.add_theme_font_size_override("font_size", list_fs)
		empty.add_theme_color_override("font_color", t.text_dim)
		_custom_rows.add_child(empty)
	_scroll.scroll_vertical = 0
	_mark_active_match()

## One row: a flat Button carrying the item's icon (swatch) + its text in the item's colour, sized to
## the scaled list metrics (twice as tall / large when list_scale is 2). Picking it selects + emits.
func _build_custom_row(idx: int, ds: UITextStyle, t: UITheme, list_fs: int, icon_cap: int) -> Button:
	var row: Button = Button.new()
	row.text = get_item_text(idx)
	row.tooltip_text = get_item_tooltip(idx) if not get_item_tooltip(idx).is_empty() else row.text
	row.disabled = is_item_disabled(idx) or get_popup().is_item_separator(idx)
	row.toggle_mode = true
	row.set_meta(&"source_index", idx)
	row.alignment = HORIZONTAL_ALIGNMENT_LEFT
	row.focus_mode = Control.FOCUS_NONE
	row.clip_text = true
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var icon: Texture2D = get_item_icon(idx)
	if icon != null:
		row.icon = _bounded_thumbnail(icon)
		row.add_theme_constant_override("icon_max_width", icon_cap)
	row.add_theme_font_size_override("font_size", list_fs)
	row.add_theme_font_override("font", get_theme_font("font"))
	row.add_theme_constant_override("outline_size", ds.outline_width)
	row.add_theme_color_override("font_outline_color", ds.outline_color)
	row.add_theme_color_override("font_disabled_color", t.text_disabled)
	var col: Color = get_item_text_color(idx)
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		row.add_theme_color_override(state, col)

	var pad_h: int = 10
	var pad_v: int = _row_pad_v(list_fs, maxi(4, int(round(float(list_fs) * 0.35))))  # taller rows track the list font
	var normal_bg: Color = ds.fill_color.lightened(0.06) if idx == selected else Color(0, 0, 0, 0)
	var hover_box: StyleBoxFlat = _box(t.bg_hover, Color(0, 0, 0, 0), 0, maxi(0, ds.corner_radius - 2), pad_h, pad_v)
	row.add_theme_stylebox_override("normal", _box(normal_bg, Color(0, 0, 0, 0), 0, maxi(0, ds.corner_radius - 2), pad_h, pad_v))
	row.add_theme_stylebox_override("hover", hover_box)
	row.add_theme_stylebox_override("pressed", hover_box)
	row.add_theme_stylebox_override("focus", hover_box)
	row.pressed.connect(_choose_item.bind(idx))
	return row

## Vertical padding for a text row of the given font size: the authored value, floored on touch
## devices so the row's tappable height reaches roughly UITouch.MIN_TARGET_PX. Identity on
## desktop. Used by the button face, the popup rows, and the popup height estimate — the three
## must agree or the list mis-measures.
static func _row_pad_v(font_px: int, authored: int) -> int:
	if UITouch.is_touch_device():
		return maxi(authored, (UITouch.MIN_TARGET_PX - font_px) / 2 - 2)
	return authored

## Sizes + positions the panel under (or, if it would overflow, above) the button face, matching the
## face width, capped to 60% of the viewport with the row list scrolling when longer.
func _layout_custom_popup() -> void:
	var face: Rect2 = get_global_transform_with_canvas() * Rect2(Vector2.ZERO, size)
	var vp: Vector2 = get_viewport_rect().size
	var width: float = minf(maxf(face.size.x, 96.0), vp.x)
	_search.position = face.position
	_search.size = face.size
	var list_fs: int = _custom_list_font_size()
	var row_h: float = float(list_fs) + 2.0 * float(_row_pad_v(list_fs, int(maxf(4.0, float(list_fs) * 0.35))))
	var content_h: float = (row_h + 8.0) * float(_custom_rows.get_child_count()) + 12.0
	var available: float = maxf(face.position.y, vp.y - face.end.y)
	var panel_h: float = minf(content_h, minf(vp.y * 0.6, available))
	_custom_panel.custom_minimum_size = Vector2(width, panel_h)
	_custom_panel.size = Vector2(width, panel_h)
	var pos: Vector2 = Vector2(face.position.x, face.position.y + face.size.y)
	if pos.y + panel_h > vp.y:
		pos.y = maxf(0.0, face.position.y - panel_h)  # flip above when it would run off the bottom
	pos.x = clampf(pos.x, 0.0, maxf(0.0, vp.x - width))
	_custom_panel.position = pos

## Re-applies the native PopupMenu's list metrics from the LIVE face font. Split out of
## _apply_dropdown_theme so it can also run on about_to_popup: when a host owns the face size
## (manage_font_size = false) the face can change long after the theme was applied, and a list size
## baked at theme time would then disagree with the custom rows, which have always read live.
## `growth` is the physical-floor growth factor _apply_dropdown_theme computed for the face.
func _sync_native_popup_metrics(growth: float) -> void:
	var pop: PopupMenu = get_popup()
	if pop == null:
		return
	var scaled_list: bool = not is_equal_approx(list_scale, 1.0)
	var list_fs: int = _list_font_size()
	# Unchanged default: only claim the list font when this component manages sizing, or when a
	# list_scale has been asked for. Otherwise the popup keeps inheriting, as it always did.
	if manage_font_size or scaled_list:
		pop.add_theme_font_size_override("font_size", list_fs)
	# Taller rows for a scaled list (the "twice as tall" ask) via extra vertical item separation.
	if scaled_list:
		pop.add_theme_constant_override("v_separation", maxi(2, int(round(8.0 * growth * list_scale))))
	if enforce_icon_thumbnails:
		# Thumbnails track the LIST text, so a scaled list gets scaled swatches.
		var t: UITheme = UIThemeMgr.get_theme(theme_context)
		var icon_max: int = int(round(float(t.dropdown_icon_max) * list_scale)) \
			if t != null and t.dropdown_icon_max > 0 else int(round(float(list_fs) * 1.4))
		pop.add_theme_constant_override("icon_max_width", maxi(8, icon_max))


## The native popup is about to show: re-read the face in case a host resized it since the last theme
## pass, so the native list and the custom rows never disagree.
func _on_native_popup_about_to_show() -> void:
	if use_custom_popup:
		get_popup().hide.call_deferred()
		_show_custom_popup.call_deferred()
	else:
		_sync_native_popup_metrics(_last_growth_scale)


## Popup list font size: the LIVE face font scaled by list_scale (so it can read larger than the face).
##
## THE single source for both popup modes — the native PopupMenu and the custom rows must agree, or
## the same screen shows two different list sizes. They used to compute this separately, with two
## differences that only surfaced when a host owns the face size (manage_font_size = false): the
## custom rows recomputed on every open and so tracked a face the host had since resized, while the
## native list kept the value baked into its theme override the last time _apply_dropdown_theme ran.
## In the card editor that host is ResponsiveFontGroup, which shrinks the face as its column narrows —
## so in the Shop's narrow column the two drifted apart and the custom-popup dropdowns (Guild, Rarity)
## read visibly smaller than the native ones. Reading the face live here, and re-applying on open (see
## _sync_native_popup_metrics), keeps both honest whenever the face moves.
func _list_font_size() -> int:
	var face_fs: int = get_theme_font_size(&"font_size")
	if face_fs <= 0:
		face_fs = BASE_FONT_SIZE
	return UITouch.font_px(clampi(int(round(float(face_fs) * list_scale)), MIN_FONT_SIZE, MAX_FONT_SIZE))


## Back-compat alias for the custom-row path; both modes now resolve through _list_font_size().
func _custom_list_font_size() -> int:
	return _list_font_size()

## Thumbnail cap for the row icon (swatch), scaled with the list font.
func _custom_icon_cap() -> int:
	return maxi(10, int(round(float(_custom_list_font_size()) * 1.2)))


## Pad non-square art rather than letting a portrait's native aspect inflate the row height.
func _bounded_thumbnail(texture: Texture2D) -> Texture2D:
	if not enforce_icon_thumbnails or texture == null:
		return texture
	var dimensions: Vector2 = texture.get_size()
	var side: float = maxf(dimensions.x, dimensions.y)
	if is_equal_approx(dimensions.x, dimensions.y):
		return texture
	var padded := AtlasTexture.new()
	padded.atlas = texture
	padded.region = Rect2(Vector2.ZERO, dimensions)
	var extra: Vector2 = Vector2.ONE * side - dimensions
	padded.margin = Rect2(extra * 0.5, extra)
	return padded
