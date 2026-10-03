## ConceptArtGallery — the Gallery tab of the Player Profile screen (Profile / Stats /
## Achievements / **Gallery** / Settings), reached from the ProfileBar's profile row. A
## self-building Control that renders concept art as a responsive thumbnail grid, split by season:
## a row of season tabs across the top scopes the grid to one season's folder. Clicking a tile opens
## a full-size viewer over the tab area.
##
## Concept art is reference/idea art that never became a card — ART ONLY, with no CardDefinition,
## stats, keywords, or economy behind it. Seasons here are just folders under `assets/concept_art/`
## (see ConceptArtLibrary for the convention), not a CardDefinition.season filter, because concept
## art has no card to carry a season field. This panel is a viewer: it reads folders, mutates nothing.
##
## Hosted by PlayerProfileController as one of its tab pages. It carries no heading, background, or
## Back button — the host screen supplies all three, and the shared bottom-bar Back button leaves.
## Esc arrives through handle_back(), which the host calls before backing out so the first press
## closes the viewer rather than the whole profile screen.
class_name ConceptArtGallery
extends Control

## Thumbnail tile width, and the height:width ratio of the landscape card-art frame concept
## sketches are drawn at (768×512). Images of other shapes still fit — the thumbnail keeps its own
## aspect and letterboxes inside this box. The grid fits as many TILE_WIDTH columns as it can.
const TILE_WIDTH: int = 280

## Pixel width thumbnails are downscaled to before being held resident — the tile's inner width
## (TILE_WIDTH minus its 16 px padding), i.e. exactly what the grid can display. See _make_thumbnail.
const THUMB_WIDTH: int = TILE_WIDTH - 16
const TILE_ASPECT: float = 512.0 / 768.0
const GRID_SEPARATION: int = 20

## Vertical gap between one section (heading + its grid) and the next, and the heading's type size.
const SECTION_SEPARATION: int = 18
const SECTION_FONT_SIZE: int = 26

## Side padding inside the tab area, matching the Achievements tab's list margins.
const LIST_MARGIN_H: int = 40

## Season tab bar height, matching the Achievements tab's filter bar.
const SEASON_BAR_HEIGHT: int = 54

## Tile chrome: a thin gold border that brightens on hover, over the shared popup fill.
const TILE_BORDER: Color = Color(0.8, 0.6, 0.0, 0.55)
## Locked collectables are dimmed rather than hidden, so the gallery always shows how much art
## exists and the player can see what is still out there to win.
const LOCKED_TINT: Color = Color(1, 1, 1, 0.28)
const LOCKED_CAPTION: String = "? ? ?"
const LOCKED_CAPTION_COLOR: Color = Color(0.65, 0.65, 0.70)

const TILE_BORDER_HOVER: Color = MenuStyle.COIN_GOLD

## Idle colour for an unselected season tab (the active one reads gold).
const TAB_IDLE_COLOR: Color = Color(0.78, 0.78, 0.82)

## season folder -> its entries, as returned by ConceptArtLibrary.list_entries_by_season().
var _entries_by_season: Dictionary = {}

## The active season folder, and that season's entries — the list the grid, the caption counter, and
## the viewer's ←/→ paging all work from, so paging stays within the season being viewed.
var _season: String = ""
var _entries: Array[Dictionary] = []

## season folder -> its tab Button, so _refresh_season_buttons can recolour them.
var _season_buttons: Dictionary = {}

## The swappable region below the season bar: either the thumbnail grid's scroll or the empty state.
var _content: VBoxContainer = null
## One grid per section (see _rebuild_content). All of them share a column count so the tiles line
## up down the whole page instead of re-flowing per section.
var _grids: Array[GridContainer] = []

## The tiles' thumbnail rects, parallel to _entries, held so _load_thumbnails can paint them
## without walking the tile's node path.
var _thumbs: Array[TextureRect] = []

## The full-size viewer overlay, built lazily on the first tile click and reused after that. It
## fills this page, so it is cropped to the host's clipped tab area rather than covering the whole
## screen — the profile header, tab bar, and Back button stay visible behind it, which keeps the
## player oriented inside the profile screen. Parented to the page (not to _content) so a season
## switch cannot free it mid-view.
var _viewer: Control = null
var _viewer_texture: TextureRect = null
var _viewer_caption: Label = null
var _viewer_index: int = -1

## Bumped whenever the grid is rebuilt (season switch included) so a thumbnail load still in flight
## from a previous build drops its result instead of painting a freed tile.
var _build_generation: int = 0


func _ready() -> void:
	for changed: Signal in [DevTools.button_visible_changed, DevTools.deck_editor_enabled_changed, DevTools.card_editor_enabled_changed]:
		changed.connect(func(_enabled: bool) -> void:
			_close_viewer()
			_rebuild_content.call_deferred())
	_entries_by_season = ConceptArtLibrary.list_entries_by_season()
	_season = _default_season()
	_build_ui()
	# Paging to another tab (Q/E) hides this page — close the viewer so it isn't still open when
	# the player pages back around to the Gallery.
	visibility_changed.connect(_on_visibility_changed)
	# A collectable can be won while this tab is open (the post-game screen sits over it), so
	# rebuild on unlock rather than only on open.
	StatsMgr.collectable_unlocked.connect(_on_collectable_unlocked)


## Opens on the first season that actually HAS art, so the gallery never greets the player with an
## empty tab while another season is full. Falls back to the first registered season when nothing
## has art at all (then every tab is empty and the first is as good as any).
func _default_season() -> String:
	for folder: String in ConceptArtLibrary.shipped_season_folders():
		var entries: Array = _entries_by_season.get(folder, [])
		if not entries.is_empty():
			return folder
	return ConceptArtLibrary.shipped_season_folders()[0] if not ConceptArtLibrary.shipped_season_folders().is_empty() else ""


func _build_ui() -> void:
	var root: VBoxContainer = VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 12)
	add_child(root)

	root.add_child(_build_season_bar())

	_content = VBoxContainer.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(_content)

	# The host sizes each tab page directly (see PlayerProfileController._layout_tab_pages), so the
	# page's own resized signal is what the column count reflows on. Connected once — _apply_columns
	# re-reads whichever grid the current season built.
	resized.connect(_apply_columns)
	_rebuild_content()


## The season tab row: one tab per registered season folder, in ConceptArtLibrary's order. Wrapped
## in a horizontal ScrollContainer so the row scrolls rather than overflowing at narrow widths —
## the same treatment the Achievements tab gives its mini-game filter bar.
func _build_season_bar() -> Control:
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(0, SEASON_BAR_HEIGHT)

	var bar: HBoxContainer = HBoxContainer.new()
	bar.add_theme_constant_override("separation", 10)
	scroll.add_child(bar)

	_season_buttons.clear()
	for folder: String in ConceptArtLibrary.shipped_season_folders():
		var btn: Button = Button.new()
		btn.text = ConceptArtLibrary.season_display_name(folder)
		# Shared menu-button shape (grey fill + grey border), 44px tall with NO minimum width: each
		# tab sizes to its own label, which is what the enclosing horizontal ScrollContainer is for.
		# clip_text must stay OFF here — Button.get_minimum_size() drops the text's width when it is
		# on, so with a 0 min-width and SHRINK_CENTER these collapse to bare stylebox margins and
		# render as blank grey boxes.
		MenuStyle.style_menu_button(btn, 18, 0, 44)
		btn.add_theme_constant_override("outline_size", 3)
		btn.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
		var key: String = folder
		btn.pressed.connect(func() -> void: _set_season(key))
		_season_buttons[folder] = btn
		bar.add_child(btn)
	return scroll


## Switches the visible season and rebuilds the grid. No-op when the season is unchanged.
func _set_season(folder: String) -> void:
	if folder == _season:
		return
	_season = folder
	_rebuild_content()


## Rebuilds the content region for the active season: the thumbnail grid, or the empty state when
## that season has no art yet. Closes the viewer first — its ←/→ paging indexes the season's entry
## list, which is exactly what is being replaced.
func _rebuild_content() -> void:
	_close_viewer()
	for child: Node in _content.get_children():
		_content.remove_child(child)
		child.queue_free()
	_grids.clear()
	_thumbs.clear()
	_build_generation += 1
	_entries.assign(_entries_by_season.get(_season, []) as Array)
	_refresh_season_buttons()

	if _entries.is_empty():
		_content.add_child(_build_empty_state())
		return

	# The grid runs past one screenful, so it scrolls vertically. Horizontal scrolling is disabled so
	# the grid stretches to the tab width (matching the Achievements and Stats tabs).
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_content.add_child(scroll)

	var margin: MarginContainer = MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", LIST_MARGIN_H)
	margin.add_theme_constant_override("margin_right", LIST_MARGIN_H)
	margin.add_theme_constant_override("margin_bottom", 24)
	scroll.add_child(margin)

	# One titled section per sub-folder, in the order the entries arrive (they are path-sorted, so
	# the sections come out alphabetical and stable). Season 25's art is filed by guild, so this
	# reads as "Bards College / Gourmet Guild / …" down the page. Art sitting loose in the season
	# folder has no group and gets a plain grid with no heading, ahead of the titled sections.
	var column: VBoxContainer = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", SECTION_SEPARATION)
	margin.add_child(column)

	_grids.clear()
	var current_group: String = ""
	var grid: GridContainer = null
	for i: int in _entries.size():
		var group: String = String(_entries[i].get("group", ""))
		if grid == null or group != current_group:
			current_group = group
			if group != "":
				column.add_child(_build_section_header(group))
			grid = _make_grid()
			column.add_child(grid)
			_grids.append(grid)
		grid.add_child(_build_tile(i))
	_load_thumbnails(_build_generation)
	_apply_columns.call_deferred()

## One tile grid. Its column count is set by _apply_columns once the page has a width — every
## section shares the same count so the tiles line up down the page rather than per section.
func _make_grid() -> GridContainer:
	var grid: GridContainer = GridContainer.new()
	grid.columns = 1  # replaced by _apply_columns once the page has a width
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", GRID_SEPARATION)
	grid.add_theme_constant_override("v_separation", GRID_SEPARATION)
	return grid

## A section heading: the group's display name in gold over a thin rule, matching the gallery's
## season-tab palette so the two levels of grouping read as one system.
func _build_section_header(group: String) -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 4)

	var label: Label = Label.new()
	label.text = ConceptArtLibrary.group_display_name(group)
	label.add_theme_font_size_override("font_size", SECTION_FONT_SIZE)
	label.add_theme_color_override("font_color", MenuStyle.COIN_GOLD)
	box.add_child(label)

	var rule: Panel = Panel.new()
	rule.custom_minimum_size = Vector2(0, 2)
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = TILE_BORDER
	rule.add_theme_stylebox_override("panel", style)
	box.add_child(rule)
	return box


## Recolours the season tabs so the active one reads gold and the rest light grey, matching the
## Achievements tab's filter bar. A season with no art yet is dimmed further, so an empty tab is
## legible as "nothing here" before it is clicked.
func _refresh_season_buttons() -> void:
	for folder: Variant in _season_buttons:
		var btn: Button = _season_buttons[folder]
		var active: bool = (folder == _season)
		var has_art: bool = not (_entries_by_season.get(folder, []) as Array).is_empty()
		var colour: Color = MenuStyle.COIN_GOLD if active else (
			TAB_IDLE_COLOR if has_art else TAB_IDLE_COLOR.darkened(0.35))
		btn.add_theme_color_override("font_color", colour)
		btn.add_theme_color_override("font_hover_color",
			MenuStyle.COIN_GOLD if active else Color(0.92, 0.92, 0.96))
		btn.add_theme_color_override("font_pressed_color", colour)


## The "nothing here yet" panel, shown when the active season's folder holds no PNGs. It names the
## season's folder so the fix is obvious.
func _build_empty_state() -> Control:
	var panel: PanelContainer = PanelContainer.new()
	MenuStyle.apply_popup_panel(panel)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var label: Label = Label.new()
	label.text = "No %s concept art yet.\n\nDrop PNGs into %s%s/ and they appear here." % [
		ConceptArtLibrary.season_display_name(_season), ConceptArtLibrary.CONCEPT_ART_DIR, _season]
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 24)
	label.add_theme_color_override("font_color", Color(0.75, 0.75, 0.8))
	panel.add_child(label)
	return panel


## One clickable tile: the thumbnail over its caption, framed by the shared popup chrome. The tile
## is a PanelContainer rather than a Button so it can lay its children out; the click and the hover
## highlight are wired by hand.
## True when the art at `index` has been won. Collectables are unlocked from the campaign slot
## machine and recorded per profile by StatsMgr, keyed by the art's `res://` path.
func _is_unlocked(index: int) -> bool:
	if index < 0 or index >= _entries.size():
		return false
	return DevTools.is_dev_tools_enabled() or StatsMgr.is_collectable_unlocked(str(_entries[index].get("path", "")))


func _build_tile(index: int) -> Control:
	var tile: PanelContainer = PanelContainer.new()
	var box: StyleBoxFlat = MenuStyle.popup_panel_stylebox(TILE_BORDER)
	tile.add_theme_stylebox_override("panel", box)
	tile.mouse_filter = Control.MOUSE_FILTER_STOP
	tile.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	tile.custom_minimum_size = Vector2(TILE_WIDTH, 0)

	var margin: MarginContainer = MarginContainer.new()
	for side: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, 8)
	tile.add_child(margin)

	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	margin.add_child(column)

	var thumb: TextureRect = TextureRect.new()
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	thumb.custom_minimum_size = Vector2(TILE_WIDTH - 16, round((TILE_WIDTH - 16) * TILE_ASPECT))
	thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(thumb)
	_thumbs.append(thumb)

	var unlocked: bool = _is_unlocked(index)
	if not unlocked:
		# Locked: dim the whole tile and drop the hover affordance, so it reads as "not yet yours"
		# rather than as art that failed to load. The thumbnail itself is never assigned (see
		# _load_thumbnails), so the art is not revealed before it is won.
		tile.modulate = LOCKED_TINT
		tile.mouse_default_cursor_shape = Control.CURSOR_ARROW

	var caption: Label = Label.new()
	caption.text = str(_entries[index]["title"]) if unlocked else LOCKED_CAPTION
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# Safe to clip here (unlike the season tabs): the tile's custom_minimum_size fixes the width, so
	# clipping only stops a long title from widening the tile — it can't collapse the label to zero.
	caption.clip_text = true
	caption.add_theme_font_size_override("font_size", 18)
	caption.add_theme_color_override("font_color", MenuStyle.COIN_GOLD if unlocked else LOCKED_CAPTION_COLOR)
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(caption)

	tile.gui_input.connect(_on_tile_gui_input.bind(index))
	if unlocked:
		tile.mouse_entered.connect(func() -> void: box.border_color = TILE_BORDER_HOVER)
		tile.mouse_exited.connect(func() -> void: box.border_color = TILE_BORDER)
		# Opening a piece was mouse-only. Only UNLOCKED tiles become focusable: a locked one swallows
		# its own click (see _on_tile_gui_input), so letting the focus walk stop on it would offer the
		# player a button that does nothing — the same rule the campaign board's locked posters follow.
		PanelButtonFocus.attach(tile, func() -> void: _open_viewer(index))
	return tile


## Streams the thumbnails in one at a time on the ResourceLoader's background thread, so a folder of
## dozens of full-size PNGs never stalls a visible frame. `generation` guards against a rebuild — a
## season switch included — landing mid-load. Coroutine — fire-and-forget.
##
## Each image is DOWNSCALED to tile size and the full-resolution original released immediately (see
## _make_thumbnail). Concept art is 768x1075 and decodes to 3.3 MiB of RGBA8 apiece, so holding the
## originals to paint 280 px tiles cost 297 MiB resident for one season — more than the rest of the
## game put together. The viewer loads its own full-size copy on demand (_load_viewer_texture) and
## drops it on close, so nothing is lost by keeping the grid at display resolution.
func _load_thumbnails(generation: int) -> void:
	for i: int in _entries.size():
		var texture: Texture2D = await ThreadedLoads.load_async(
			get_tree(), str(_entries[i]["path"]), "Texture2D") as Texture2D
		# The world may have changed across the await: the page can be gone, or the grid rebuilt.
		if not is_inside_tree() or generation != _build_generation:
			return
		if i >= _thumbs.size() or not is_instance_valid(_thumbs[i]):
			return
		if not _is_unlocked(i):
			continue  # locked — leave the tile blank so the art itself stays unrevealed
		_thumbs[i].texture = _make_thumbnail(texture)


## Returns a tile-sized copy of [source], or [source] itself when it is already small enough.
## The returned texture owns its own Image, so the caller's reference to the full-size original is
## the last one and the original is freed as soon as it goes out of scope.
func _make_thumbnail(source: Texture2D) -> Texture2D:
	if source == null:
		return null
	if source.get_width() <= THUMB_WIDTH:
		return source
	var img: Image = source.get_image()
	if img == null:
		return source
	var scaled: Image = img.duplicate() as Image
	var height: int = maxi(1, roundi(THUMB_WIDTH * float(source.get_height()) / float(source.get_width())))
	scaled.resize(THUMB_WIDTH, height, Image.INTERPOLATE_LANCZOS)
	return ImageTexture.create_from_image(scaled)


func _on_tile_gui_input(event: InputEvent, index: int) -> void:
	var mb: InputEventMouseButton = event as InputEventMouseButton
	if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		if not _is_unlocked(index):
			accept_event()  # locked — swallow the click so the viewer never opens on unwon art
			return
		_open_viewer(index)
		accept_event()


## Fits as many TILE_WIDTH columns as the page's inner width allows (at least one), so the grid
## reflows with the window instead of clipping or leaving a dead margin.
func _apply_columns() -> void:
	if _grids.is_empty() or size.x <= 0.0:
		return
	var available: float = size.x - (LIST_MARGIN_H * 2)
	var cols: int = maxi(1, int(floor((available + GRID_SEPARATION) / float(TILE_WIDTH + GRID_SEPARATION))))
	for grid: GridContainer in _grids:
		if is_instance_valid(grid) and grid.columns != cols:
			grid.columns = cols


func _on_visibility_changed() -> void:
	if not visible:
		_close_viewer()


# ---------------------------------------------------------------------------
# Full-size viewer
# ---------------------------------------------------------------------------

## Esc hook, called by PlayerProfileController before it backs out of the profile screen. Closes the
## viewer if it is open (reporting the key consumed); returns false at the bare grid so the host's
## Esc closes the screen as usual.
func handle_back() -> bool:
	if _viewer != null and _viewer.visible:
		_close_viewer()
		return true
	return false


## ←/→ page through the active season's images while the viewer is open. Esc is deliberately NOT
## handled here — it arrives through handle_back() so the host screen owns the one back-navigation
## path. Q/E stay with the host's tab paging, which closes the viewer via _on_visibility_changed.
func _unhandled_input(event: InputEvent) -> void:
	if _viewer == null or not _viewer.visible:
		return
	if event.is_action_pressed("ui_left"):
		_step_viewer(-1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_right"):
		_step_viewer(1)
		get_viewport().set_input_as_handled()


func _open_viewer(index: int) -> void:
	if index < 0 or index >= _entries.size():
		return
	if not _is_unlocked(index):
		return  # also guards the ←/→ paging, which steps over the whole list
	if _viewer == null:
		_build_viewer()
	_viewer.visible = true
	_show_viewer_index(index)


func _close_viewer() -> void:
	if _viewer == null:
		return
	_viewer.visible = false
	# Drop the full-size texture so a long browsing session doesn't hold every image resident.
	if _viewer_texture != null:
		_viewer_texture.texture = null
	_viewer_index = -1


## Wraps around both ends of the active season, so paging never dead-ends on its first or last image.
func _step_viewer(delta: int) -> void:
	if _entries.is_empty():
		return
	_show_viewer_index(posmod(_viewer_index + delta, _entries.size()))


func _show_viewer_index(index: int) -> void:
	_viewer_index = index
	var entry: Dictionary = _entries[index]
	_viewer_caption.text = "%s  —  %s      (%d / %d)" % [
		ConceptArtLibrary.season_display_name(_season), str(entry["title"]),
		index + 1, _entries.size()]
	_load_viewer_texture(index, str(entry["path"]))


## Loads the full-size image off the main thread. The index is re-checked after the await so a fast
## ←/→ press can't paint a stale image over the one the player has already paged to.
func _load_viewer_texture(index: int, path: String) -> void:
	var texture: Texture2D = await ThreadedLoads.load_async(get_tree(), path, "Texture2D") as Texture2D
	if not is_inside_tree() or _viewer_index != index or _viewer_texture == null:
		return
	_viewer_texture.texture = texture


func _build_viewer() -> void:
	_viewer = Control.new()
	_viewer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_viewer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_viewer)

	# Backdrop: dims the grid behind and closes the viewer when clicked outside the controls.
	var backdrop: ColorRect = ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.0, 0.0, 0.0, 0.92)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.gui_input.connect(_on_viewer_backdrop_input)
	_viewer.add_child(backdrop)

	var frame: MarginContainer = MarginContainer.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		frame.add_theme_constant_override(side, 24)
	_viewer.add_child(frame)

	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(column)

	_viewer_caption = Label.new()
	_viewer_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_viewer_caption.add_theme_font_size_override("font_size", 28)
	_viewer_caption.add_theme_color_override("font_color", MenuStyle.COIN_GOLD)
	_viewer_caption.add_theme_constant_override("outline_size", 6)
	_viewer_caption.add_theme_color_override("font_outline_color", Color.BLACK)
	_viewer_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(_viewer_caption)

	_viewer_texture = TextureRect.new()
	_viewer_texture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_viewer_texture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_viewer_texture.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_viewer_texture.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# Clicks on the image itself fall through to the backdrop, so clicking anywhere closes.
	_viewer_texture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(_viewer_texture)

	var controls: HBoxContainer = HBoxContainer.new()
	controls.alignment = BoxContainer.ALIGNMENT_CENTER
	controls.add_theme_constant_override("separation", 24)
	column.add_child(controls)

	var prev_btn: Button = _make_viewer_button("◀  PREV")
	prev_btn.pressed.connect(func() -> void: _step_viewer(-1))
	controls.add_child(prev_btn)

	var close_btn: Button = _make_viewer_button("CLOSE")
	MenuStyle.style_back_button(close_btn)
	close_btn.pressed.connect(_close_viewer)
	controls.add_child(close_btn)

	var next_btn: Button = _make_viewer_button("NEXT  ▶")
	next_btn.pressed.connect(func() -> void: _step_viewer(1))
	controls.add_child(next_btn)


## Clicking the dimmed area behind the image closes the viewer — the image itself is
## mouse-transparent, so anywhere outside the PREV / CLOSE / NEXT buttons counts.
func _on_viewer_backdrop_input(event: InputEvent) -> void:
	var mb: InputEventMouseButton = event as InputEventMouseButton
	if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		_close_viewer()


## The viewer's buttons take no keyboard focus, so ←/→ always reach _unhandled_input as paging
## rather than being swallowed by focus traversal between PREV / CLOSE / NEXT.
func _make_viewer_button(text: String) -> Button:
	var btn: Button = Button.new()
	btn.text = text
	MenuStyle.style_menu_button(btn, 20, 180, 48)
	btn.custom_minimum_size = Vector2(180, 48)
	return btn


## A collectable was won — repaint so the newly unlocked tile un-greys immediately.
func _on_collectable_unlocked(_art_path: String) -> void:
	if is_inside_tree():
		_rebuild_content()
