## ImagePickerGrid — a reusable "pick a picture already in the project" thumbnail grid.
##
## Generalises the Empire Icon Faction Editor's profile-image picker (which used to load EVERY thumbnail
## synchronously the moment a grid was built — a visible startup hitch with hundreds of card-art images)
## into a shared widget every editor / shop asset picker can drop in. It:
##   • scans a set of res:// roots for image files (via ImageLibrary — a cheap path-only walk),
##   • binds only visible cells and an overscan row, then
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
const Artwork = preload("res://shared/ui/artwork_service.gd")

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
var _retry_cells: Dictionary = {}
var _cells: Array[Dictionary] = []  # {button: Button, path: String, entry: AssetEntry}
var _grid: VirtualAssetGrid = null
var _loader: LazyLoader = null
var _artwork: Node
var _file_dialog: FileDialog = null
var _empty_label: Label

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
	if _grid != null and is_instance_valid(_grid):
		_grid.set_process(false)
		_grid._apply_window(Vector2i.ZERO)
		# A queued old grid must not bind cells into the replacement picker while
		# layout/visibility callbacks run before deletion at the end of the frame.
		_grid.cell_bound.disconnect(_bind_cell)
		_grid.cell_released.disconnect(_release_cell)
		_grid.window_changed.disconnect(_highlight)
		_grid.item_pressed.disconnect(_on_cell_pressed)
	if _loader != null:
		_loader.reset()
	# Free only the visual (Control) children — the rebuilt header / upload / grid. Non-Control helper
	# nodes (the LazyLoader, a subclass's ModelThumbnailer, the FileDialog) persist across rebuilds so
	# their caches and in-flight work survive a filter change.
	for c: Node in get_children():
		if c is Control:
			c.queue_free()
	_cells.clear()
	_retry_cells.clear()

	# Subclass seam: AssetPickerGrid builds its filter bar here, above the grid. No-op in the base.
	_build_header()

	if _show_upload:
		var upload := Button.new()
		upload.text = "Upload…"
		upload.pressed.connect(_on_upload_pressed)
		add_child(upload)

	_grid = VirtualAssetGrid.new()
	_grid.cell_size = thumb_size
	_grid.cell_bound.connect(_bind_cell)
	_grid.cell_released.connect(_release_cell)
	_grid.window_changed.connect(_highlight)
	_grid.item_pressed.connect(_on_cell_pressed)
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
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
	_empty_label = Label.new()
	_empty_label.add_theme_color_override("font_color", Color(0.7, 0.72, 0.8))
	add_child(_empty_label)
	_fill_grid()

func get_grid_scroll_container() -> ScrollContainer:
	return _grid_scroll


## Build the (texture-less) cells now, then queue each thumbnail for lazy loading. The grid is usable
## immediately; pictures fade in over the next frames instead of all at once.
func _fill_grid() -> void:
	if _grid == null or not is_instance_valid(_grid):
		return
	if _loader != null:
		_loader.reset()
	_retry_cells.clear()
	var entries := _row_entries()
	if _empty_label != null:
		_empty_label.text = _empty_text()
		_empty_label.visible = entries.is_empty()
	_grid.set_items(entries)
	_highlight()

func _release_cell(button: Button) -> void:
	_retry_cells.erase(button.get_instance_id())
	if button.has_meta("artwork_token"):
		if is_instance_valid(_artwork):
			_artwork.cancel(int(button.get_meta("artwork_token")))
		button.remove_meta("artwork_token")
	for index: int in range(_cells.size() - 1, -1, -1):
		if _cells[index].button == button:
			_cells.remove_at(index)
	if button.has_meta("model_token") and has_method("_cancel_model_thumbnail"):
		call("_cancel_model_thumbnail", button)

func _bind_cell(entry: AssetEntry, button: Button) -> void:
	_cells.append({"button": button, "path": entry.path, "entry": entry})
	if not _queue_thumbnail(entry, button):
		_retry_cells[button.get_instance_id()] = {"button": weakref(button), "entry": entry, "token": int(button.get_meta("asset_token"))}

func _queue_thumbnail(entry: AssetEntry, button: Button) -> bool:
	if _apply_special_thumbnail(entry, button):
		return int(button.get_meta("model_token", 0)) >= 0
	var token := int(button.get_meta("asset_token"))
	var button_ref: WeakRef = weakref(button)
	var grid_ref: WeakRef = weakref(self)
	var valid := func() -> bool:
		var target: Button = button_ref.get_ref() as Button
		return target != null and not target.is_queued_for_deletion() and int(target.get_meta("asset_token", -1)) == token
	var apply := func(result: Variant) -> void:
		var owner_grid: Node = grid_ref.get_ref() as Node
		if valid.call() and owner_grid != null and not owner_grid.is_queued_for_deletion():
			var target: Button = button_ref.get_ref() as Button
			target.icon = owner_grid._thumbnail_texture(entry, result)
	var reference := _artwork_reference(entry)
	if not reference.is_empty():
		var receive := func(texture: Texture2D) -> void: apply.call(texture)
		_artwork = Artwork.shared()
		var subscription := int(_artwork.subscribe(reference, self, receive))
		button.set_meta("artwork_token", subscription)
		return subscription >= 0
	return _loader.enqueue(entry.thumbnail_produce(), apply, valid)

## Path metadata only; exported imported textures use asynchronous shared loading.
## Editors still resize raw source images on detached workers before constructing thumbnails.
func _artwork_reference(entry: AssetEntry) -> Dictionary:
	if entry.runtime_texture != null:
		return {"texture": entry.runtime_texture}
	if entry.card_id != &"":
		var database := get_node_or_null("/root/CardDatabase")
		if database != null and database.has_method("get_card_artwork_reference"):
			return database.get_card_artwork_reference(entry.card_id)
	if not OS.has_feature("editor") and entry.path.begins_with("res://") and entry.path.get_extension().to_lower() in ["png", "jpg", "jpeg", "webp", "svg", "bmp"]:
		return {"path": entry.path}
	return {}

func _exit_tree() -> void:
	if _grid != null and is_instance_valid(_grid):
		_grid._apply_window(Vector2i.ZERO)
	if _loader != null and is_instance_valid(_loader):
		_loader.reset()


func _process(_delta: float) -> void:
	for id: Variant in _retry_cells.keys():
		var pending: Dictionary = _retry_cells[id]
		var button: Button = pending.button.get_ref() as Button
		if button == null or int(button.get_meta("asset_token", -1)) != int(pending.token):
			_retry_cells.erase(id)
		elif _queue_thumbnail(pending.entry, button):
			_retry_cells.erase(id)
		else:
			break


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
		if not is_instance_valid(cell.get("button")):
			continue
		var btn: Button = cell["button"]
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
