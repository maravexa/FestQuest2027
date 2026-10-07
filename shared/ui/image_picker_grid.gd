## ImagePickerGrid — a reusable "pick a picture already in the project" thumbnail grid.
##
## Generalises the Empire Icon Faction Editor's profile-image picker (which used to load EVERY thumbnail
## synchronously the moment a grid was built — a visible startup hitch with hundreds of card-art images)
## into a shared widget every editor / shop asset picker can drop in. It:
##   • scans a set of res:// roots for image files (via ImageLibrary — a cheap path-only walk),
##   • builds the clickable cells IMMEDIATELY (so the grid appears instantly), then
##   • streams the thumbnails in LAZILY through a LazyLoader (a few per frame, or fully off the main
##     thread via JobSystem when available) so opening the picker never stalls the game,
##   • offers an optional "Upload…" button that imports a NEW picture off the OS file browser, and
##   • tracks a single selection (highlighted), emitting image_selected(path) on click.
##
## Consumers add their own section header / notes around it and decide what "selected" means (the
## Faction Editor treats it as a candidate its Apply button commits; the Research Tree Editor applies the
## pick straight to the research item's icon override). Mirrors CardBrowserController's progressive
## reveal, but for raw textures rather than full card widgets.
class_name ImagePickerGrid
extends VBoxContainer

## Emitted when the user clicks a thumbnail (selection only — the consumer decides how to commit it).
signal image_selected(path: String)

## Uploaded pictures are resized to this square size before being written into the upload dir.
const IMAGE_SIZE: int = 512

## Pixel size of each thumbnail cell.
var thumb_size: Vector2 = Vector2(72, 72)
## Offload thumbnail decode to JobSystem's background lane when present (see LazyLoader).
var use_threads: bool = true
## Keep header/upload controls fixed while only thumbnails scroll; set before construction.
var pin_filters: bool = false
var _grid_scroll: ScrollContainer

var _scan_roots: Array[String] = []
var _upload_dir: String = ""
var _upload_base: String = "upload"
var _show_upload: bool = true

var _selected_path: String = ""
var _cells: Array[Dictionary] = []  # {button: Button, path: String, entry: AssetEntry}
var _grid: FlowContainer = null
var _loader: LazyLoader = null
var _file_dialog: FileDialog = null

# Cached path-only scan (cheap; no textures). Rescanned after an Upload or an explicit refresh().
var _scan_cache: Array[Dictionary] = []
var _scanned: bool = false


func _ready() -> void:
	add_theme_constant_override("separation", 6)
	_loader = LazyLoader.new()
	_loader.use_threads = use_threads
	add_child(_loader)
	_build()


## Point the picker at the res:// roots to scan, the directory an Upload writes into, and the base
## filename for an uploaded picture. `show_upload` hides the Upload button for read-only pickers.
## Safe to call before or after _ready(); rebuilds the grid.
func configure(scan_roots: Array, upload_dir: String, upload_base: String, show_upload: bool = true) -> void:
	_scan_roots.clear()
	for r: Variant in scan_roots:
		_scan_roots.append(String(r))
	_upload_dir = upload_dir
	_upload_base = upload_base
	_show_upload = show_upload
	_scanned = false
	if is_inside_tree():
		_build()


## Highlight `path` as the current selection WITHOUT emitting (so a consumer can sync the grid to an
## object's already-applied image). "" clears the highlight.
func set_selected_path(path: String) -> void:
	_selected_path = path
	_highlight()


## Force a rescan + rebuild (e.g. after the consumer knows new files landed on disk).
func refresh() -> void:
	_scanned = false
	_build()


# ---------------------------------------------------------------------------
# Construction
# ---------------------------------------------------------------------------

func _build() -> void:
	if _loader != null:
		_loader.reset()
	# Free only the visual (Control) children — the rebuilt header / upload / grid. Non-Control helper
	# nodes (the LazyLoader, a subclass's ModelThumbnailer, the FileDialog) persist across rebuilds so
	# their caches and in-flight work survive a filter change.
	for c: Node in get_children():
		if c is Control:
			c.queue_free()
	_cells.clear()

	# Subclass seam: AssetPickerGrid builds its filter bar here, above the grid. No-op in the base.
	_build_header()

	if _show_upload:
		var upload := Button.new()
		upload.text = "Upload…"
		upload.pressed.connect(_on_upload_pressed)
		add_child(upload)

	_grid = FlowContainer.new()
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 6)
	_grid.add_theme_constant_override("v_separation", 6)
	_grid_scroll = null
	if pin_filters:
		_grid_scroll = ScrollContainer.new()
		_grid_scroll.name = "ArtGridScroll"
		_grid_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		_grid_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_grid_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		add_child(_grid_scroll)
		_grid_scroll.add_child(_grid)
	else:
		add_child(_grid)
	_fill_grid()

func get_grid_scroll_container() -> ScrollContainer:
	return _grid_scroll


## Build the (texture-less) cells now, then queue each thumbnail for lazy loading. The grid is usable
## immediately; pictures fade in over the next frames instead of all at once.
func _fill_grid() -> void:
	if _grid == null or not is_instance_valid(_grid):
		return
	for c: Node in _grid.get_children():
		c.queue_free()
	_cells.clear()
	if _loader != null:
		_loader.reset()

	var entries: Array[AssetEntry] = _row_entries()
	if entries.is_empty():
		var empty := Label.new()
		empty.text = _empty_text()
		empty.add_theme_color_override("font_color", Color(0.7, 0.72, 0.8))
		_grid.add_child(empty)
		return

	var grid_ref: WeakRef = weakref(self)
	for entry: AssetEntry in entries:
		var btn := Button.new()
		btn.custom_minimum_size = thumb_size
		btn.expand_icon = true
		btn.add_theme_constant_override("icon_max_width", int(thumb_size.x))
		btn.tooltip_text = entry.name
		btn.pressed.connect(_on_cell_pressed.bind(entry))
		_grid.add_child(btn)
		_cells.append({"button": btn, "path": entry.path, "entry": entry})
		# Some entries (3D models) can't decode to a Texture2D via load(); a subclass renders those a
		# different way (off-screen viewport) and takes over the cell's icon. Skip the lazy path for them.
		if _apply_special_thumbnail(entry, btn):
			continue
		# Lazy thumbnail via the shared AssetEntry contract: `produce` is PURE (decode / pass-through, safe
		# off-thread on a JobSystem worker); the texture hook runs on the MAIN thread.
		# Both references are weak: a queued completion must not retain or call a freed picker.
		var produce: Callable = entry.thumbnail_produce()
		var button_ref: WeakRef = weakref(btn)
		var apply := func(result: Variant) -> void:
			var target: Button = button_ref.get_ref() as Button
			var owner_grid: Node = grid_ref.get_ref() as Node
			if target != null and owner_grid != null and not target.is_queued_for_deletion() and not owner_grid.is_queued_for_deletion():
				var tex: Texture2D = owner_grid._thumbnail_texture(entry, result)
				if tex != null:
					target.icon = tex
		_loader.enqueue(produce, apply)
	_highlight()


## Resolve a produced thumbnail on the main thread while retaining the shared bounded scheduler.
## Override for presentation choices such as the active card skin; decoding stays in AssetEntry.
func _thumbnail_texture(entry: AssetEntry, result: Variant) -> Texture2D:
	return entry.texture_from_result(result)


## Override seam: the rows the grid renders, as AssetEntry. The base wraps its res:// image scan
## (ImageLibrary, via _scanned_images) so every cell flows through the same thumbnail pipeline;
## AssetPickerGrid overrides this to return AssetCatalog.query() results.
func _row_entries() -> Array[AssetEntry]:
	var out: Array[AssetEntry] = []
	for m: Dictionary in _scanned_images():
		var e := AssetEntry.new()
		e.path = String(m["path"])
		e.name = String(m["name"])
		e.asset_type = AssetCatalog.AssetType.IMAGE
		out.append(e)
	return out


## Override seam: the label shown when the grid is empty.
func _empty_text() -> String:
	return "No pictures found — use Upload… to add one." if _show_upload else "No pictures found."


## Override seam: build a header (e.g. a filter bar) above the grid. No-op in the base.
func _build_header() -> void:
	pass


## Override seam: render a cell's thumbnail a non-decode way (e.g. a 3D model into an off-screen
## viewport) and assign btn.icon. Return true to take over the cell (the base then skips its lazy
## texture-load path for it). No-op in the base.
func _apply_special_thumbnail(_entry: AssetEntry, _btn: Button) -> bool:
	return false


## Override seam: notified with the full AssetEntry when a cell is clicked (the base emits only the path
## via image_selected). AssetPickerGrid uses this to also emit entry_selected(entry).
func _on_entry_selected(_entry: AssetEntry) -> void:
	pass


## The path-only codebase scan, cached so a rebuild doesn't re-walk the disk; rescanned after Upload /
## refresh(). No textures are touched here (that is the lazy part).
func _scanned_images() -> Array[Dictionary]:
	if not _scanned:
		_scan_cache = ImageLibrary.scan_images(_scan_roots)
		_scanned = true
	return _scan_cache


# ---------------------------------------------------------------------------
# Selection
# ---------------------------------------------------------------------------

func _on_cell_pressed(entry: AssetEntry) -> void:
	_selected_path = entry.path
	_highlight()
	image_selected.emit(entry.path)
	_on_entry_selected(entry)


## Brighten the selected cell, dim the rest (no dimming when nothing is selected — mirrors the editor's
## original feel).
func _highlight() -> void:
	for cell: Dictionary in _cells:
		var btn: Button = cell["button"]
		if not is_instance_valid(btn):
			continue
		if _selected_path == "" or String(cell["path"]) == _selected_path:
			btn.modulate = Color(1.0, 1.0, 1.0, 1.0)
		else:
			btn.modulate = Color(0.5, 0.5, 0.55, 1.0)


# ---------------------------------------------------------------------------
# Upload (import a NEW picture off the OS file browser)
# ---------------------------------------------------------------------------

func _on_upload_pressed() -> void:
	if _file_dialog == null:
		_file_dialog = FileDialog.new()
		_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
		_file_dialog.filters = PackedStringArray(["*.png ; PNG", "*.jpg, *.jpeg ; JPEG", "*.webp ; WebP"])
		_file_dialog.size = Vector2i(640, 480)
		add_child(_file_dialog)
	for c: Dictionary in _file_dialog.file_selected.get_connections():
		_file_dialog.file_selected.disconnect(c["callable"])
	_file_dialog.file_selected.connect(_on_upload_chosen)
	_file_dialog.popup_centered()


func _on_upload_chosen(src_path: String) -> void:
	var dest: String = _import_image(src_path, _upload_base)
	if dest == "":
		return
	_scanned = false  # force a rescan so the freshly imported picture appears (base image scan)
	# A new picture landed on disk → drop the catalog's IMAGE index so any AssetPickerGrid (which pulls
	# from AssetCatalog, not the base scan) — including this one — re-includes it on the next _fill_grid.
	AssetCatalog.invalidate(AssetCatalog.AssetType.IMAGE)
	_fill_grid()
	_selected_path = dest
	_highlight()
	image_selected.emit(dest)


## Copy an external image into `_upload_dir`/<base>.png (resized square). Returns the res:// dest, or "".
func _import_image(src_path: String, base_name: String) -> String:
	if _upload_dir == "":
		return ""
	var img := Image.new()
	if img.load(src_path) != OK:
		return ""
	img.resize(IMAGE_SIZE, IMAGE_SIZE, Image.INTERPOLATE_LANCZOS)
	DirAccess.make_dir_recursive_absolute(_upload_dir)
	var dest: String = _upload_dir.path_join(base_name + ".png")
	if img.save_png(dest) != OK:
		return ""
	return dest
