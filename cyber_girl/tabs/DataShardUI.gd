## DataShardUI — the Datashards tab inside the CyberGIRL inventory panel.
## Mounts via _open_detail("datashard_detail") in CyberGirlMenu.
## Provides:
##   • ENCRYPTED tab — shard inventory with decrypt queue strip
##   • LORE ARCHIVE tab — Sets view and All Unlocked view
##   • LoreViewerPanel — slides in from right over both views
class_name DataShardUI
extends Control

## Callback set by CyberGirlMenu so the Back button returns to the panel list.
var back_callback: Callable = Callable()

const SetRowScene: PackedScene         = preload("res://cyber_girl/components/SetRow.tscn")
const LoreViewerPanelScene: PackedScene = preload("res://cyber_girl/components/LoreViewerPanel.tscn")

## LoreType filter options for the type filter bars.
const TYPE_FILTER_LABELS: Array[String] = ["ALL", "JOURNAL", "ART", "AUDIO", "BLUEPRINT", "LETTER", "MAP"]
const TYPE_FILTER_VALUES: Array         = [-1,
	Constants.LoreType.RESEARCH_JOURNAL,
	Constants.LoreType.CONCEPT_ART,
	Constants.LoreType.AUDIO_LOG,
	Constants.LoreType.BLUEPRINT,
	Constants.LoreType.CORRESPONDENCE,
	Constants.LoreType.MAP_FRAGMENT,
]

## Status filter options for the Sets view.
const STATUS_FILTER_LABELS: Array[String] = ["ALL", "COMPLETE", "IN PROGRESS", "NOT STARTED"]
const STATUS_FILTER_VALUES: Array[String] = ["all", "complete", "in_progress", "not_started"]

# ── Encrypted tab ────────────────────────────────────────────────────────────
@onready var _tab_container: TabContainer      = $TabContainer
@onready var _queue_strip: HBoxContainer       = $TabContainer/ENCRYPTED/DecryptQueueStrip
@onready var _queue_shard_name: Label          = $TabContainer/ENCRYPTED/DecryptQueueStrip/ShardNameLabel
@onready var _queue_progress: ProgressBar      = $TabContainer/ENCRYPTED/DecryptQueueStrip/ProgressBar
@onready var _queue_count_label: Label         = $TabContainer/ENCRYPTED/DecryptQueueStrip/QueueCountLabel
@onready var _shard_inventory_grid: GridContainer = $TabContainer/ENCRYPTED/ScrollContainer/ShardInventoryGrid

# ── Lore Archive tab ─────────────────────────────────────────────────────────
@onready var _sets_view_btn: Button            = $TabContainer/LORE_ARCHIVE/ViewToggle/SetsViewBtn
@onready var _all_unlocked_btn: Button         = $TabContainer/LORE_ARCHIVE/ViewToggle/AllUnlockedBtn
@onready var _sets_view: VBoxContainer         = $TabContainer/LORE_ARCHIVE/SetsView
@onready var _all_unlocked_view: VBoxContainer = $TabContainer/LORE_ARCHIVE/AllUnlockedView
@onready var _set_list: VBoxContainer          = $TabContainer/LORE_ARCHIVE/SetsView/ScrollContainer/SetList
@onready var _lore_grid: GridContainer         = $TabContainer/LORE_ARCHIVE/AllUnlockedView/ScrollContainer/LoreGrid
@onready var _back_btn: Button                 = $BackButton

# ── Viewer panel (instantiated at runtime) ───────────────────────────────────
var _viewer_panel: LoreViewerPanel = null

# ── Filter state ──────────────────────────────────────────────────────────────
var _sets_status_filter: String = "all"
var _sets_type_filter: int = -1      # -1 = all
var _all_type_filter: int  = -1
var _all_sort_mode: String = "newest"


func _ready() -> void:
	_back_btn.pressed.connect(_on_back_pressed)
	_sets_view_btn.pressed.connect(func() -> void: _switch_archive_view(true))
	_all_unlocked_btn.pressed.connect(func() -> void: _switch_archive_view(false))

	_viewer_panel = LoreViewerPanelScene.instantiate() as LoreViewerPanel
	add_child(_viewer_panel)
	_viewer_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_viewer_panel.z_index = 10
	_viewer_panel.back_pressed.connect(func() -> void: _viewer_panel.close())

	# Connect DataShardManager signals.
	SaveManager.datashard.decrypt_progress.connect(_on_decrypt_progress)
	SaveManager.datashard.queue_changed.connect(_on_queue_changed)
	SaveManager.datashard.decrypt_completed.connect(_on_decrypt_completed)
	SaveManager.datashard.set_completed.connect(_on_set_completed)

	_refresh_all()


func _exit_tree() -> void:
	# Disconnect signals to avoid stale references.
	if SaveManager.datashard.decrypt_progress.is_connected(_on_decrypt_progress):
		SaveManager.datashard.decrypt_progress.disconnect(_on_decrypt_progress)
	if SaveManager.datashard.queue_changed.is_connected(_on_queue_changed):
		SaveManager.datashard.queue_changed.disconnect(_on_queue_changed)
	if SaveManager.datashard.decrypt_completed.is_connected(_on_decrypt_completed):
		SaveManager.datashard.decrypt_completed.disconnect(_on_decrypt_completed)
	if SaveManager.datashard.set_completed.is_connected(_on_set_completed):
		SaveManager.datashard.set_completed.disconnect(_on_set_completed)


# ---------------------------------------------------------------------------
# Full refresh
# ---------------------------------------------------------------------------

func _refresh_all() -> void:
	_refresh_encrypted_tab()
	_refresh_lore_archive()
	_refresh_queue_strip()


func _refresh_encrypted_tab() -> void:
	for child: Node in _shard_inventory_grid.get_children():
		child.queue_free()

	var mgr: DataShardManager = SaveManager.datashard
	for shard_id: String in mgr.encrypted_inventory:
		var shard_card: Control = _make_shard_card(shard_id)
		_shard_inventory_grid.add_child(shard_card)


func _refresh_lore_archive() -> void:
	_refresh_sets_view()
	_refresh_all_unlocked_view()


func _refresh_sets_view() -> void:
	for child: Node in _set_list.get_children():
		child.queue_free()

	var set_files: PackedStringArray = _scan_sets_dir()
	for file_path: String in set_files:
		if not ResourceLoader.exists(file_path):
			continue
		var lore_set: LoreSet = load(file_path) as LoreSet
		if lore_set == null:
			continue

		# Apply type filter.
		if _sets_type_filter != -1 and lore_set.content_type != _sets_type_filter:
			continue

		# Apply status filter.
		var row: SetRow = SetRowScene.instantiate() as SetRow
		row.populate(lore_set)
		var status: String = row.get_completion_status()
		if _sets_status_filter != "all" and status != _sets_status_filter:
			row.queue_free()
			continue
		row.shard_selected.connect(_on_shard_selected)
		_set_list.add_child(row)


func _refresh_all_unlocked_view() -> void:
	for child: Node in _lore_grid.get_children():
		child.queue_free()

	var decrypted: Array[String] = SaveManager.datashard.decrypted_lore
	var filtered: Array[String] = []

	for shard_id: String in decrypted:
		var shard: LoreShard = _load_lore_shard(shard_id)
		if shard == null:
			continue
		if _all_type_filter != -1 and shard.content_type != _all_type_filter:
			continue
		filtered.append(shard_id)

	# Sort.
	match _all_sort_mode:
		"type":
			filtered.sort_custom(func(a: String, b: String) -> bool:
				var sa: LoreShard = _load_lore_shard(a)
				var sb: LoreShard = _load_lore_shard(b)
				if sa == null or sb == null:
					return false
				return sa.content_type < sb.content_type
			)
		"set":
			filtered.sort_custom(func(a: String, b: String) -> bool:
				var sa: LoreShard = _load_lore_shard(a)
				var sb: LoreShard = _load_lore_shard(b)
				if sa == null or sb == null:
					return false
				return sa.set_id < sb.set_id
			)
		# "newest" — keep insertion order (most recently added last, display as-is)

	for shard_id: String in filtered:
		var shard: LoreShard = _load_lore_shard(shard_id)
		if shard == null:
			continue
		var lore_card: Control = _make_lore_card(shard)
		_lore_grid.add_child(lore_card)


func _refresh_queue_strip() -> void:
	var mgr: DataShardManager = SaveManager.datashard
	var has_active: bool = mgr.active_decrypt_shard != ""
	_queue_strip.visible = has_active

	if has_active:
		_queue_shard_name.text = mgr.active_decrypt_shard
		_queue_count_label.text = "%d in queue" % mgr.decrypt_queue.size()
		var pct: float = clampf(mgr.active_decrypt_elapsed / DataShardManager.DECRYPT_DURATION_SEC, 0.0, 1.0)
		_queue_progress.value = pct * 100.0


# ---------------------------------------------------------------------------
# Shard card factory — three visual states
# ---------------------------------------------------------------------------

func _make_shard_card(shard_id: String) -> Control:
	var mgr: DataShardManager = SaveManager.datashard
	var shard: EncryptedShard = _load_encrypted_shard(shard_id)

	var card: PanelContainer = PanelContainer.new()
	var vbox: VBoxContainer = VBoxContainer.new()
	card.add_child(vbox)

	var is_active: bool = shard_id == mgr.active_decrypt_shard
	var is_queued: bool = shard_id in mgr.decrypt_queue

	var name_label: Label = Label.new()
	name_label.theme_override_font_sizes["font_size"] = 13
	vbox.add_child(name_label)

	var badge_label: Label = Label.new()
	badge_label.theme_override_font_sizes["font_size"] = 11
	vbox.add_child(badge_label)

	if is_active or is_queued:
		# Queued / Active state — amber, no queue button.
		name_label.text = shard.display_name if shard != null else shard_id
		badge_label.text = "QUEUED"
		badge_label.add_theme_color_override("font_color", Color("#ffcc44"))
	elif shard != null and mgr.can_decrypt(shard):
		# Decryptable state — full color, queue button.
		name_label.text = shard.display_name
		badge_label.text = "DECRYPTABLE"
		badge_label.add_theme_color_override("font_color", Color("#44ff88"))
		var queue_btn: Button = Button.new()
		queue_btn.text = "+ QUEUE"
		queue_btn.theme_override_font_sizes["font_size"] = 12
		queue_btn.pressed.connect(func() -> void:
			mgr.queue_shard(shard_id)
		)
		vbox.add_child(queue_btn)
	else:
		# Locked state — desaturated, garbled name.
		var raw_name: String = shard.display_name if shard != null else shard_id
		name_label.text = DataShardManager.garble(raw_name)
		name_label.add_theme_color_override("font_color", Color("#888888"))
		var min_level: int = mgr._rarity_to_min_level(shard.rarity if shard != null else Constants.Rarity.COMMON)
		badge_label.text = "LOCKED LVL %d" % min_level
		badge_label.add_theme_color_override("font_color", Color("#ff4444"))

	card.custom_minimum_size = Vector2(160, 80)
	return card


# ---------------------------------------------------------------------------
# Lore card factory (All Unlocked grid)
# ---------------------------------------------------------------------------

func _make_lore_card(shard: LoreShard) -> Control:
	var btn: Button = Button.new()
	btn.text = shard.display_name
	btn.custom_minimum_size = Vector2(160, 60)
	btn.theme_override_font_sizes["font_size"] = 12
	btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	btn.pressed.connect(func() -> void: _on_shard_selected(shard.shard_id))
	return btn


# ---------------------------------------------------------------------------
# Archive view toggle
# ---------------------------------------------------------------------------

func _switch_archive_view(sets_active: bool) -> void:
	_sets_view.visible = sets_active
	_all_unlocked_view.visible = not sets_active


# ---------------------------------------------------------------------------
# Signal handlers
# ---------------------------------------------------------------------------

func _on_decrypt_progress(shard_id: String, pct: float) -> void:
	_queue_strip.visible = true
	_queue_shard_name.text = shard_id
	_queue_progress.value = pct * 100.0
	_queue_count_label.text = "%d in queue" % SaveManager.datashard.decrypt_queue.size()


func _on_queue_changed() -> void:
	_refresh_queue_strip()
	_refresh_encrypted_tab()


func _on_decrypt_completed(_lore_shard_id: String) -> void:
	_refresh_lore_archive()


func _on_set_completed(_set_id: String) -> void:
	_refresh_sets_view()


func _on_shard_selected(lore_shard_id: String) -> void:
	_viewer_panel.show_shard(lore_shard_id)


func _on_back_pressed() -> void:
	if back_callback.is_valid():
		back_callback.call()


# ---------------------------------------------------------------------------
# Resource helpers
# ---------------------------------------------------------------------------

func _load_lore_shard(shard_id: String) -> LoreShard:
	var path: String = "res://shared/data/lore/shards/%s.tres" % shard_id
	if ResourceLoader.exists(path):
		return load(path) as LoreShard
	return null


func _load_encrypted_shard(shard_id: String) -> EncryptedShard:
	var path: String = "res://shared/data/shards/encrypted/%s.tres" % shard_id
	if ResourceLoader.exists(path):
		return load(path) as EncryptedShard
	return null


func _scan_sets_dir() -> PackedStringArray:
	var paths: PackedStringArray = []
	var dir: DirAccess = DirAccess.open("res://shared/data/lore/sets/")
	if dir == null:
		return paths
	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	while file_name != "":
		if file_name.ends_with(".tres"):
			paths.append("res://shared/data/lore/sets/" + file_name)
		file_name = dir.get_next()
	dir.list_dir_end()
	return paths
