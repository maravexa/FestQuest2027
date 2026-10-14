## AssetPickerGrid — the reusable, context-aware asset picker every editor / menu drops in instead of
## hand-rolling its own scan + filter bank.
##
## Extends the lazy ImagePickerGrid (instant cells, thumbnails streamed a few per frame / off the main
## thread) and adds a FILTER BAR driven by AssetCatalog: pick the asset TYPE(s), filter by SOURCE/context
## (Shared / Overworld / a mini-game / Mods), narrow by category, and live-search by name. Selection emits
## the base `image_selected(path)` (back-compat) AND `entry_selected(entry)` with the full AssetEntry
## (source, mod_id, card_id, runtime texture) so a consumer can do more than store a path.
##
## Typical use (Empire Icon Faction Editor profile picker):
##   var picker := AssetPickerGrid.new()
##   picker.configure_catalog([AssetCatalog.AssetType.IMAGE],
##       [AssetCatalog.Source.EMPIRE_ICON, AssetCatalog.Source.SHARED, AssetCatalog.Source.OVERWORLD],
##       true, THUMBS_DIR, base_name)
##   picker.image_selected.connect(_on_pick)   # or picker.entry_selected.connect(...)
class_name AssetPickerGrid
extends ImagePickerGrid

## Richer than the base image_selected(path): carries the full AssetEntry (source / mod_id / card_id / …).
signal entry_selected(entry: AssetEntry)

# The asset types this picker may show (the configured scope). _query.types is the ACTIVE type filter
# within that scope (driven by the Type dropdown).
var _configured_types: Array[int] = [AssetCatalog.AssetType.IMAGE]
# The sources this picker is allowed to show (its scope). "All" in the Source dropdown means this set;
# empty means "every source present across the configured types".
var _allowed_sources: Array[int] = []
# The TYPE filter the grid opens on: a single configured type (e.g. Images) the Type dropdown starts
# selected, or -1 for "All Types". Lets a host default the view to one type within a multi-type scope.
var _default_type: int = -1
var _query := AssetCatalog.AssetQuery.new()
## Unified-theme context for the selector faces/popups. Empty keeps the shared dropdown default.
## Set before entering the tree so every rebuilt selector retains the same presentation contract.
var filter_theme_context: StringName = &""

# Filter-bar widgets (rebuilt by _build_header on each _build()).
var _type_opt: OptionButton = null
var _source_opt: OptionButton = null
var _category_opt: OptionButton = null
var _search_edit: LineEdit = null
var _filter_bar: BoxContainer = null
const NARROW_FILTER_WIDTH: float = 900.0
const SELECTOR_MIN_WIDTH: float = 220.0

# Lazily-built renderer for 3D-model cells (a GLB can't load() to a Texture2D, so it is rendered into an
# off-screen viewport and cached). Built only when the grid actually shows model entries.
# Typed as Node, not ModelThumbnailer: naming that class resolves it — and Node3D with it — at parse
# time, which a disable_3d build cannot do. See _unit_model_factory().
var _model_thumbs: Node = null

## The two 3D helpers this grid reaches, by path rather than by class name.
const MODEL_THUMBNAILER_PATH: String = "res://shared/ui/model_thumbnailer.gd"
const UNIT_MODEL_FACTORY_PATH: String = "res://shared/util/unit_model_factory.gd"


func _ready() -> void:
	super._ready()
	if not resized.is_connected(_apply_filter_layout):
		resized.connect(_apply_filter_layout)
	_apply_filter_layout()


## Configure by SEMANTICS instead of raw roots: which asset type(s) to show (AssetCatalog.AssetType
## values), which sources to scope to (AssetCatalog.Source values; empty = every source present), and
## (optionally) where the Upload button imports new pictures. `types`/`default_sources` are taken as
## untyped Arrays and copied into typed int arrays here, so plain `[AssetCatalog.AssetType.IMAGE]`
## literals at the call site are always accepted. Safe before or after _ready().
func configure_catalog(types: Array, default_sources: Array = [],
		show_upload: bool = true, upload_dir: String = "", upload_base: String = "asset",
		default_type: int = -1) -> void:
	_configured_types = []
	for t: Variant in types:
		_configured_types.append(int(t))
	_allowed_sources = []
	for s: Variant in default_sources:
		_allowed_sources.append(int(s))
	# Default active TYPE filter: a single configured type to open on (e.g. Images), or -1 for "All
	# Types". The card editor's 2D panel passes Images so it opens on images from all sources.
	_default_type = default_type
	_query = AssetCatalog.AssetQuery.new()
	if _default_type >= 0 and _default_type in _configured_types:
		var single: Array[int] = [_default_type]
		_query.types = single
	else:
		_query.types = _configured_types.duplicate()
	_query.sources = _allowed_sources.duplicate()
	_show_upload = show_upload
	_upload_dir = upload_dir
	_upload_base = upload_base
	if is_inside_tree():
		_build()


# ── Overrides of the base seams ──────────────────────────────────────────────────────────────────

## Pull rows from the catalog (filtered by the live _query) instead of the base's raw image scan.
func _row_entries() -> Array[AssetEntry]:
	return AssetCatalog.query(_query)


func _empty_text() -> String:
	return "No assets match the current filters."


## A cell was clicked — re-emit it as the richer entry_selected (image_selected already fired in the base).
func _on_entry_selected(entry: AssetEntry) -> void:
	entry_selected.emit(entry)


## 3D-model cells render their thumbnail through ModelThumbnailer (off-screen viewport → cached
## ImageTexture) instead of the base's load()-to-Texture2D path, which a GLB can't satisfy. CHARACTER
## cells render the same off-screen way but from a BUILT character node (see _apply_character_thumbnail).
func _apply_special_thumbnail(entry: AssetEntry, btn: Button) -> bool:
	if entry.asset_type == AssetCatalog.AssetType.CHARACTER:
		return _apply_character_thumbnail(entry, btn)
	if entry.asset_type != AssetCatalog.AssetType.MODEL or entry.path == "":
		return false
	_ensure_model_thumbs()
	# Capture a WeakRef, not the Button itself: the request resolves a frame or more later (models
	# render one at a time), by which point a grid rebuild may have freed this cell. A raw captured
	# Node dangles and logs "Lambda capture … was freed"; a WeakRef resolves to null cleanly.
	if _model_thumbs == null:
		return true
	var apply := _model_apply(btn)
	var request_token := int(_model_thumbs.request(entry.path, apply))
	btn.set_meta("model_token", request_token)
	return true


## CHARACTER cells (.tres CharacterDef rows) can never decode to a Texture2D, so they ALWAYS take the
## cell (return true → the base skips its image-load path). When the avatar pipeline is present the
## assembled character (base rig + cosmetics + loadout) is rendered off-screen, keyed by character id;
## without a builder (e.g. ff27 stripped) the cell stays icon-less (its name is still the tooltip).
func _apply_character_thumbnail(entry: AssetEntry, btn: Button) -> bool:
	var factory: GDScript = _unit_model_factory()
	if entry.character_id != &"" and factory != null and factory.has_character_builder():
		_ensure_model_thumbs()
		var cid: StringName = entry.character_id
		if _model_thumbs == null:
			return true
		var build := func(): return factory.build_character_by_id(cid)
		var apply := _model_apply(btn)
		btn.set_meta("model_token", int(_model_thumbs.request_built("character:" + String(cid), build, apply)))
	return true


func _model_apply(btn: Button) -> Callable:
	var btn_ref: WeakRef = weakref(btn)
	var token := int(btn.get_meta("asset_token", -1))
	return func(tex: Texture2D) -> void:
		var button: Button = btn_ref.get_ref() as Button
		if button != null and int(button.get_meta("asset_token", -1)) == token:
			button.icon = tex

func _cancel_model_thumbnail(btn: Button) -> void:
	if _model_thumbs != null and is_instance_valid(_model_thumbs):
		_model_thumbs.cancel(int(btn.get_meta("model_token", 0)))
	btn.remove_meta("model_token")

## (Re)create the model thumbnailer when missing — _build() frees the grid's Control children on every
## rebuild, but the thumbnailer is a non-Control helper that persists; recreate it if it was torn down.
## The render cache is static, so cached thumbnails survive a rebuild either way.
func _ensure_model_thumbs() -> void:
	# Mirrors _unit_model_factory(): the thumbnailer renders a Node3D scene, so in a disable_3d build
	# the load can only fail loudly, and there is nothing for it to render. See BuildProfile.has_3d().
	if not BuildProfile.has_3d():
		return
	if _model_thumbs == null or not is_instance_valid(_model_thumbs):
		var thumbnailer: GDScript = load(MODEL_THUMBNAILER_PATH) as GDScript
		if thumbnailer == null:
			return
		_model_thumbs = thumbnailer.new()
		add_child(_model_thumbs)


## UnitModelFactory, or null in a build with no 3D. Loaded by PATH rather than named: it returns
## Node3D, and this grid is reached from the Icons TCG Card Editor, whose standalone runs on a
## disable_3d engine template (see BuildProfile.has_3d). Only the CHARACTER cells need it — the card
## art the grid mostly shows is 2D and unaffected.
func _unit_model_factory() -> GDScript:
	if not BuildProfile.has_3d():
		return null
	return load(UNIT_MODEL_FACTORY_PATH) as GDScript


## Build the filter bar above the grid.
func _build_header() -> void:
	# A configure_catalog() rebuild may remove whole domains. Clear references first so responsive
	# layout never reaches a queued-for-deletion selector from the previous header.
	_type_opt = null
	_source_opt = null
	_category_opt = null
	_search_edit = null
	# Base BoxContainer can switch axis without rebuilding controls. The dropdown item IDs and query
	# stay untouched; only allocation changes at narrow picker widths.
	var bar := BoxContainer.new()
	_filter_bar = bar
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_theme_constant_override("separation", 6)

	# Type filter — only meaningful when more than one type is in scope.
	if _configured_types.size() > 1:
		_type_opt = ThemedDropdown.make(filter_theme_context)
		_prepare_selector(_type_opt)
		_type_opt.add_item("All Types", -1)
		for t: int in _configured_types:
			_type_opt.add_item(_type_label(t), t)
		# Reflect the active type filter so a configured default_type (e.g. Images) opens selected.
		if _query.types.size() == 1:
			for i: int in range(_type_opt.get_item_count()):
				if _type_opt.get_item_id(i) == _query.types[0]:
					_type_opt.selected = i
					break
		_type_opt.item_selected.connect(_on_type_selected)
		bar.add_child(_type_opt)

	# Source (context) filter — the headline feature: scope the grid to a layer or to mods.
	var sources: Array[int] = _allowed_sources if not _allowed_sources.is_empty() else _present_sources()
	if sources.size() > 1:
		_source_opt = ThemedDropdown.make(filter_theme_context)
		_prepare_selector(_source_opt)
		_source_opt.add_item("All Sources", -1)
		for s: int in sources:
			_source_opt.add_item(AssetCatalog.source_label(s), s)
		_source_opt.item_selected.connect(_on_source_selected)
		bar.add_child(_source_opt)

	# Category filter.
	_category_opt = ThemedDropdown.make(filter_theme_context)
	_prepare_selector(_category_opt)
	_rebuild_category_options()
	_category_opt.item_selected.connect(_on_category_selected)
	bar.add_child(_category_opt)

	# Live search.
	_search_edit = LineEdit.new()
	_search_edit.placeholder_text = "Search…"
	_search_edit.clear_button_enabled = true
	_search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search_edit.custom_minimum_size.y = UITouch.button_height(36)
	_search_edit.text_changed.connect(_on_search_changed)
	bar.add_child(_search_edit)

	add_child(bar)
	_apply_filter_layout()


func _prepare_selector(selector: ThemedDropdown) -> void:
	selector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	selector.custom_minimum_size = Vector2(SELECTOR_MIN_WIDTH, UITouch.button_height(36))


func _apply_filter_layout() -> void:
	if _filter_bar == null or not is_instance_valid(_filter_bar):
		return
	# A horizontal header's combined minimum can temporarily make this Control wider than its real
	# allocation. Include the viewport/parent allocation so that minimum cannot prevent the very axis
	# switch that removes it.
	var available_width: float = size.x
	if get_viewport() != null:
		available_width = minf(available_width, get_viewport().get_visible_rect().size.x)
	if get_parent() is Control:
		available_width = minf(available_width, (get_parent() as Control).size.x)
	var narrow: bool = available_width > 0.0 and available_width < NARROW_FILTER_WIDTH
	_filter_bar.vertical = narrow
	# In the horizontal form search absorbs spare width while selectors keep their content-driven
	# faces. In the narrow form every field owns a full contained row.
	for selector: OptionButton in [_type_opt, _source_opt, _category_opt]:
		if selector != null and is_instance_valid(selector):
			selector.size_flags_horizontal = Control.SIZE_EXPAND_FILL if narrow else Control.SIZE_FILL
	if _search_edit != null and is_instance_valid(_search_edit):
		_search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL


# ── Filter-bar callbacks ─────────────────────────────────────────────────────────────────────────

func _on_type_selected(idx: int) -> void:
	var t: int = _type_opt.get_item_id(idx)
	if t < 0:
		_query.types = _configured_types.duplicate()
	else:
		var sel: Array[int] = [t]
		_query.types = sel
	_rebuild_category_options()
	_query.categories = []
	_fill_grid()


func _on_source_selected(idx: int) -> void:
	var s: int = _source_opt.get_item_id(idx)
	if s < 0:
		_query.sources = _allowed_sources.duplicate()
	else:
		var sel: Array[int] = [s]
		_query.sources = sel
	_rebuild_category_options()
	_query.categories = []
	_fill_grid()


func _on_category_selected(idx: int) -> void:
	# Item 0 is "All Categories" → no category filter; otherwise filter to the clicked category.
	var cats: Array[String] = []
	if idx != 0:
		cats.append(_category_opt.get_item_text(idx))
	_query.categories = cats
	_fill_grid()


func _on_search_changed(text: String) -> void:
	_query.search = text
	_fill_grid()


# ── Helpers ──────────────────────────────────────────────────────────────────────────────────────

## Repopulate the Category dropdown from the categories present under the active type+source filter.
func _rebuild_category_options() -> void:
	if _category_opt == null:
		return
	_category_opt.clear()
	_category_opt.add_item("All Categories")
	var active_sources: Array[int] = _query.sources if not _query.sources.is_empty() else _allowed_sources
	var seen: Dictionary = {}
	for t: int in _query.types:
		for c: String in AssetCatalog.categories_present(t, active_sources):
			if not seen.has(c):
				seen[c] = true
				_category_opt.add_item(c)


## Union of sources present across the configured types (used when no scope was given).
func _present_sources() -> Array[int]:
	var seen: Dictionary = {}
	var out: Array[int] = []
	for t: int in _configured_types:
		for s: int in AssetCatalog.sources_present(t):
			if not seen.has(s):
				seen[s] = true
				out.append(s)
	return out


func _type_label(t: int) -> String:
	match t:
		AssetCatalog.AssetType.IMAGE: return "Images"
		AssetCatalog.AssetType.MODEL: return "3D Models"
		AssetCatalog.AssetType.CARD: return "Cards"
		AssetCatalog.AssetType.CUTSCENE: return "Cutscenes"
		AssetCatalog.AssetType.THEME: return "Themes"
		AssetCatalog.AssetType.CHARACTER: return "Characters"
		AssetCatalog.AssetType.DECK: return "Decks"
		_: return "Other"
