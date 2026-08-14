## VirtualIconGrid — a fixed-cell grid of icon buttons that only builds the cells on screen.
##
## The same trade the card browser's virtualiser makes (see CardBrowserController's "The virtualised
## grid" header), scaled down to a plain icon picker: the item LIST and the WIDGETS showing it are
## kept apart, so a grid of 258 entries costs the ~30 tiles that fit the viewport rather than 258
## buttons each pinning ~1.1 MiB of card art.
##
## That pinning is the real cost, not the node count. A tile's icon holds a hard reference to its
## source texture, so a grid that builds every cell keeps every image resident — which is exactly how
## the picker used to defeat CardDatabase's LRU cap (BuildProfile.CARD_TEXTURE_CACHE_CAP), evicting
## the art the rest of the game had warm. Parking a tile clears its icon, so scrolled-away art
## becomes evictable again and the resident set follows the viewport.
##
## Usage:
##
##     var grid := VirtualIconGrid.new()
##     grid.art_provider = func(item: Dictionary, apply: Callable) -> void:
##         CardDatabase.get_card_texture_async(item["card_id"], func(tex: Texture2D) -> void:
##             apply.call(ArtFocus.make_atlas(tex, item["focus"])))
##     grid.item_pressed.connect(_on_picked)
##     scroll_content.add_child(grid)
##     grid.attach_to_scroll(scroll)          # the ScrollContainer that pans over it
##     grid.set_items(items)
##
## Art is resolved through `art_provider` rather than loaded here, so the grid stays ignorant of
## where a picture comes from — the profile picker feeds it card art through CardDatabase's threaded
## loader and achievement photos straight from AchievementMgr, through the one callable.
class_name VirtualIconGrid
extends Control

## A cell was clicked. Carries the host's own item dictionary back, untouched.
signal item_pressed(item: Dictionary)

## Rows of tiles kept bound above and below the visible window, so a scroll of less than one row
## never shows an empty band before the next update lands.
const BUFFER_ROWS: int = 1

## Cell edge in pixels and the gap between cells. Set before set_items().
var cell_size: int = 160
var gap: int = 10
## Cells per row. Fixed (not derived from width) so the grid reads identically at any pane width,
## scrolling horizontally when the pane is too narrow — the GridContainer behaviour it replaces.
var columns: int = 5

## Resolves one item's picture: `art_provider.call(item, apply)`, where `apply` takes the
## ready-to-show Texture2D (or null). May answer immediately or after a background load; a late
## answer for a tile that has since been recycled is discarded (see the bind token).
var art_provider: Callable = Callable()

## The items to show, in display order. Each is the host's own dictionary; the keys read here are
## all optional: "tooltip" (String), "disabled" (bool), "dim" (bool), "lock" (bool).
var _items: Array[Dictionary] = []

## Every tile ever created, and the subset currently parked. Tiles are created on demand up to what
## the viewport needs and then recycled forever — the pool's size follows the VIEWPORT, not the item
## count, which is the whole point of the component.
var _tiles: Array[Button] = []
var _free: Array[Button] = []

## item index → the tile currently showing it.
var _bound: Dictionary = {}

## Monotonic id stamped on a tile at bind time. An async art answer carries the token it was
## requested under and is dropped unless the tile still wears it, so art that arrives after its tile
## was recycled cannot paint the wrong picture into the wrong cell.
var _next_token: int = 0

## The ScrollContainer that pans over this grid. The visible window is derived from where the
## scroll's viewport currently sits in this grid's local space, so the grid can be any child of the
## scrolled content (below other sections, beside them) without being told where it is.
var _scroll: ScrollContainer = null

## The window applied by the last _process, so a frame that changes nothing costs only the compare.
var _last_window: Vector2i = Vector2i(-1, -1)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visibility_changed.connect(_on_visibility_changed)
	set_process(is_visible_in_tree())


## Points the grid at the ScrollContainer that scrolls it. Without one the grid has no way to know
## what is on screen and stays empty, so call this before (or right after) set_items().
func attach_to_scroll(scroll: ScrollContainer) -> void:
	_scroll = scroll


## Recomputes the visible window every frame and rebinds only when it actually moved.
##
## Polled rather than driven by the scrollbar's value_changed, because that signal fires BEFORE the
## ScrollContainer has moved its content: at that moment the grid is still at its old position, so
## the window would be derived from stale geometry. Continuous dragging hides it (the next event
## corrects the last one), but a single jump — throwing the bar down the list, one wheel flick —
## would leave the grid showing the band it used to be over. Waiting for the layout to settle is
## just as fragile in the other direction: an initial window computed before the first layout pass
## is legitimately empty, and a scheme that stops polling once the answer stops changing settles on
## that emptiness and never rebinds, which leaves the picker blank.
##
## So the window is simply re-derived each frame while the grid is on screen. It is a handful of
## float operations and a Vector2i compare; only a genuine change touches a tile.
func _process(_delta: float) -> void:
	var window: Vector2i = _visible_range()
	if window == _last_window:
		return
	_last_window = window
	_apply_window(window)


## Off-screen grids stop polling AND release their art: switching to another sub-tab (or another tab
## entirely) should not keep a screenful of card textures resident behind it.
func _on_visibility_changed() -> void:
	if is_visible_in_tree():
		set_process(true)
		return
	set_process(false)
	_apply_window(Vector2i.ZERO)
	_last_window = Vector2i(-1, -1)


## Replaces the grid's contents. Unbinds everything (releasing the old art) and re-reserves the
## grid's full virtual height, so the scrollbar spans the whole list even though almost none of it
## is built.
func set_items(items: Array[Dictionary]) -> void:
	_items = items
	for index: Variant in _bound.keys():
		_park(_bound[index])
	_bound.clear()
	_last_window = Vector2i(-1, -1)
	custom_minimum_size = Vector2(_content_width(), _content_height())


## How many items the grid is showing — the host's count, not the tile count.
func item_count() -> int:
	return _items.size()


## Tiles alive right now. Diagnostics only: this is the number that must stay bounded as the item
## count grows, and it is what a regression here would show up in.
func live_tile_count() -> int:
	return _tiles.size()

# ---------------------------------------------------------------------------
# Geometry
# ---------------------------------------------------------------------------

func _stride() -> int:
	return cell_size + gap

func _row_count() -> int:
	if _items.is_empty():
		return 0
	return int(ceil(float(_items.size()) / float(maxi(columns, 1))))

func _content_width() -> float:
	return float(maxi(columns, 1) * _stride() - gap)

func _content_height() -> float:
	var rows: int = _row_count()
	return 0.0 if rows == 0 else float(rows * _stride() - gap)

## The half-open range of item indices that should be built: everything in the scroll's viewport,
## padded by BUFFER_ROWS above and below. Empty when the grid is hidden or unattached.
func _visible_range() -> Vector2i:
	if _scroll == null or not is_visible_in_tree() or _items.is_empty():
		return Vector2i.ZERO
	# Where the scroll's viewport sits in THIS grid's local space. The grid slides up as the player
	# scrolls down, so the offset grows without the grid needing to know its own place in the column.
	var local_top: float = _scroll.global_position.y - global_position.y
	var stride: float = float(_stride())
	var first_row: int = maxi(int(floor(local_top / stride)) - BUFFER_ROWS, 0)
	var last_row: int = mini(
		int(ceil((local_top + _scroll.size.y) / stride)) + BUFFER_ROWS,
		_row_count())
	if last_row <= first_row:
		return Vector2i.ZERO
	var cols: int = maxi(columns, 1)
	return Vector2i(first_row * cols, mini(last_row * cols, _items.size()))

# ---------------------------------------------------------------------------
# The virtualiser — park what left the window, bind what entered it
# ---------------------------------------------------------------------------

func _apply_window(window: Vector2i) -> void:
	# Park first, so the tiles leaving the window are back in the pool before the new ones ask for
	# tiles — a scroll of a full screen height then recycles rather than allocating.
	for index: Variant in _bound.keys():
		var i: int = int(index)
		if i < window.x or i >= window.y:
			_park(_bound[i])
			_bound.erase(i)

	for i: int in range(window.x, window.y):
		if not _bound.has(i):
			_bind(i)


func _bind(index: int) -> void:
	var item: Dictionary = _items[index]
	var tile: Button = _acquire()
	_bound[index] = tile

	var cols: int = maxi(columns, 1)
	tile.position = Vector2(float((index % cols) * _stride()), float((index / cols) * _stride()))
	tile.size = Vector2(float(cell_size), float(cell_size))
	tile.tooltip_text = str(item.get("tooltip", ""))
	tile.disabled = bool(item.get("disabled", false))
	tile.modulate = Color(0.4, 0.4, 0.45) if bool(item.get("dim", false)) else Color.WHITE
	tile.get_child(0).visible = bool(item.get("lock", false))
	tile.set_meta(&"item_index", index)
	tile.visible = true

	_next_token += 1
	var token: int = _next_token
	tile.set_meta(&"bind_token", token)
	tile.icon = null
	if art_provider.is_valid():
		art_provider.call(item, func(texture: Texture2D) -> void:
			# The tile may have been recycled (or freed) while the art loaded.
			if not is_instance_valid(tile) or int(tile.get_meta(&"bind_token", -1)) != token:
				return
			tile.icon = texture)


## Returns a tile to the pool. Clearing the icon is the load-bearing line: it drops this grid's last
## reference to that image, which is what lets CardDatabase's cache evict art the player has
## scrolled past.
func _park(tile: Button) -> void:
	tile.icon = null
	tile.visible = false
	tile.set_meta(&"bind_token", -1)
	_free.append(tile)


func _acquire() -> Button:
	if not _free.is_empty():
		return _free.pop_back()
	return _make_tile()


## One recycled cell. Focus is disabled because a tile is not a card: it shows a different item
## after every scroll, so a focus ring parked on one would silently come to mean something else.
func _make_tile() -> Button:
	var tile: Button = Button.new()
	tile.expand_icon = true
	tile.focus_mode = Control.FOCUS_NONE
	tile.visible = false

	# The locked-item padlock, built once per tile and shown per bind.
	var lock: Label = Label.new()
	lock.text = "🔒"
	lock.set_anchors_preset(Control.PRESET_CENTER)
	lock.add_theme_font_size_override("font_size", 48)
	lock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lock.visible = false
	tile.add_child(lock)

	tile.pressed.connect(_on_tile_pressed.bind(tile))
	add_child(tile)
	_tiles.append(tile)
	return tile


func _on_tile_pressed(tile: Button) -> void:
	var index: int = int(tile.get_meta(&"item_index", -1))
	if index < 0 or index >= _items.size():
		return
	item_pressed.emit(_items[index])
