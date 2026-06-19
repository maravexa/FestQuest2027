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

var _scan_roots: Array[String] = []
var _upload_dir: String = ""
var _upload_base: String = "upload"
var _show_upload: bool = true

var _selected_path: String = ""
var _cells: Array[Dictionary] = []  # {button: Button, path: String}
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
	for c: Node in get_children():
		if c == _loader:
			continue
		c.queue_free()
	_cells.clear()

	if _show_upload:
		var upload := Button.new()
		upload.text = "Upload…"
		upload.pressed.connect(_on_upload_pressed)
		add_child(upload)

	_grid = FlowContainer.new()
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 6)
	_grid.add_theme_constant_override("v_separation", 6)
	add_child(_grid)
	_fill_grid()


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

	var images: Array[Dictionary] = _scanned_images()
	if images.is_empty():
		var empty := Label.new()
		empty.text = "No pictures found — use Upload… to add one." if _show_upload else "No pictures found."
		empty.add_theme_color_override("font_color", Color(0.7, 0.72, 0.8))
		_grid.add_child(empty)
		return

	for m: Dictionary in images:
		var path: String = String(m["path"])
		var btn := Button.new()
		btn.custom_minimum_size = thumb_size
		btn.expand_icon = true
		btn.add_theme_constant_override("icon_max_width", int(thumb_size.x))
		btn.tooltip_text = String(m["name"])
		btn.pressed.connect(_on_cell_pressed.bind(path))
		_grid.add_child(btn)
		_cells.append({"button": btn, "path": path})
		# Lazy thumbnail: decode the Image off-thread (pure), then build + assign the texture on the
		# main thread. Both closures capture only locals (path / btn) so they stay safe if this picker
		# is freed mid-load — the apply no-ops on the freed button.
		var produce := func() -> Variant:
			var img := Image.new()
			return img if img.load(path) == OK else null
		var apply := func(result: Variant) -> void:
			if is_instance_valid(btn) and result is Image:
				btn.icon = ImageTexture.create_from_image(result)
		_loader.enqueue(produce, apply)
	_highlight()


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

func _on_cell_pressed(path: String) -> void:
	_selected_path = path
	_highlight()
	image_selected.emit(path)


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
	_scanned = false  # force a rescan so the freshly imported picture appears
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
