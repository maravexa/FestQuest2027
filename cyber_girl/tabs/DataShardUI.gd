## DataShardUI — the Datashards detail screen inside the CyberGIRL overlay.
## Mounts via _open_detail("datashard_detail") in CyberGirlMenu.
##
## Three-panel horizontal carousel (matches CyberGirlMenu triptych pattern):
##   Index 0 — LORE ARCHIVE  (left)
##   Index 1 — ENCRYPTED     (center, default)
##   Index 2 — WIKI          (right)
##
## LoreViewerPanel floats above the carousel (z_index 10) and is triggered
## from both LORE ARCHIVE and ENCRYPTED panels.
class_name DataShardUI
extends Control

## Theme context for this screen's text roles. This screen previously took NO theme at all — it
## kept the engine's default white text inside a cyan device — so it now both attaches roles for
## size and follows CyberDeckThemeMgr for colour, like the rest of the CyberGIRL shell.
const CG_TEXT_CONTEXT: StringName = &"cybergirl"

## Callback set by CyberGirlMenu so the Back button returns to the panel list.
var back_callback: Callable = Callable()

const SetRowScene: PackedScene          = preload("res://cyber_girl/components/SetRow.tscn")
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

# ── Carousel constants (mirrors CyberGirlMenu pattern) ────────────────────────
const SLIDE_DURATION    := 0.15
const BUMP_OVERSHOOT    := 20.0
const BUMP_OUT_DURATION := 0.08
const BUMP_BACK_DURATION := 0.12
const PANEL_COUNT       := 3
const PANEL_LORE_ARCHIVE := 0
const PANEL_ENCRYPTED    := 1
const PANEL_WIKI         := 2

# ── Carousel nodes ────────────────────────────────────────────────────────────
@onready var _carousel_clip: Control        = $CarouselClip
@onready var _panel_strip: HBoxContainer    = $CarouselClip/PanelStrip
@onready var _lore_archive_panel: VBoxContainer = $CarouselClip/PanelStrip/LoreArchivePanel
@onready var _encrypted_panel: VBoxContainer    = $CarouselClip/PanelStrip/EncryptedPanel
@onready var _wiki_panel: WikiPanel             = $CarouselClip/PanelStrip/WikiPanel
@onready var _left_hint: Button             = $BottomBar/LeftHint
@onready var _right_hint: Button            = $BottomBar/RightHint
@onready var _back_btn: Button              = $BottomBar/BackButton

# ── Encrypted panel ───────────────────────────────────────────────────────────
@onready var _queue_strip: HBoxContainer       = $CarouselClip/PanelStrip/EncryptedPanel/DecryptQueueStrip
@onready var _queue_shard_name: Label          = $CarouselClip/PanelStrip/EncryptedPanel/DecryptQueueStrip/ShardNameLabel
@onready var _queue_progress: ProgressBar      = $CarouselClip/PanelStrip/EncryptedPanel/DecryptQueueStrip/ProgressBar
@onready var _queue_count_label: Label         = $CarouselClip/PanelStrip/EncryptedPanel/DecryptQueueStrip/QueueCountLabel
@onready var _shard_inventory_grid: GridContainer = $CarouselClip/PanelStrip/EncryptedPanel/ScrollContainer/ShardInventoryGrid

# ── Lore Archive panel ────────────────────────────────────────────────────────
@onready var _sets_view_btn: Button            = $CarouselClip/PanelStrip/LoreArchivePanel/ViewToggle/SetsViewBtn
@onready var _all_unlocked_btn: Button         = $CarouselClip/PanelStrip/LoreArchivePanel/ViewToggle/AllUnlockedBtn
@onready var _sets_view: VBoxContainer         = $CarouselClip/PanelStrip/LoreArchivePanel/SetsView
@onready var _all_unlocked_view: VBoxContainer = $CarouselClip/PanelStrip/LoreArchivePanel/AllUnlockedView
@onready var _set_list: VBoxContainer          = $CarouselClip/PanelStrip/LoreArchivePanel/SetsView/ScrollContainer/SetList
@onready var _lore_grid: GridContainer         = $CarouselClip/PanelStrip/LoreArchivePanel/AllUnlockedView/ScrollContainer/LoreGrid

# ── Viewer panel (instantiated at runtime, floats above carousel) ─────────────
var _viewer_panel: LoreViewerPanel = null

# ── Filter state ──────────────────────────────────────────────────────────────
var _sets_status_filter: String = "all"
var _sets_type_filter: int      = -1      # -1 = all
var _all_type_filter: int       = -1
var _all_sort_mode: String      = "newest"

# ── Carousel state ────────────────────────────────────────────────────────────
var _current_panel: int   = PANEL_ENCRYPTED
var _is_sliding: bool     = false
var _panel_width: float   = 0.0


func _ready() -> void:
	_back_btn.pressed.connect(_on_back_pressed)
	_apply_text_standard()
	CyberDeckThemeMgr.theme_changed.connect(_apply_text_standard)
	_sets_view_btn.pressed.connect(func() -> void: _switch_archive_view(true))
	_all_unlocked_btn.pressed.connect(func() -> void: _switch_archive_view(false))
	_left_hint.pressed.connect(func() -> void: _slide_to_panel(_current_panel - 1))
	_right_hint.pressed.connect(func() -> void: _slide_to_panel(_current_panel + 1))

	# LoreViewerPanel floats above all carousel panels.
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

	# Carousel layout: init after first layout pass.
	_carousel_clip.resized.connect(_on_carousel_resized)
	call_deferred("_init_carousel_layout")

	_refresh_all()


func _exit_tree() -> void:
	if SaveManager.datashard.decrypt_progress.is_connected(_on_decrypt_progress):
		SaveManager.datashard.decrypt_progress.disconnect(_on_decrypt_progress)
	if SaveManager.datashard.queue_changed.is_connected(_on_queue_changed):
		SaveManager.datashard.queue_changed.disconnect(_on_queue_changed)
	if SaveManager.datashard.decrypt_completed.is_connected(_on_decrypt_completed):
		SaveManager.datashard.decrypt_completed.disconnect(_on_decrypt_completed)
	if SaveManager.datashard.set_completed.is_connected(_on_set_completed):
		SaveManager.datashard.set_completed.disconnect(_on_set_completed)


# ---------------------------------------------------------------------------
# Carousel layout
# ---------------------------------------------------------------------------

func _init_carousel_layout() -> void:
	_on_carousel_resized()


func _on_carousel_resized() -> void:
	_panel_width = _carousel_clip.size.x
	if _panel_width <= 0.0:
		return
	_set_panel_widths()
	_panel_strip.position.x = -_current_panel * _panel_width


func _set_panel_widths() -> void:
	for panel: Control in [_lore_archive_panel, _encrypted_panel, _wiki_panel]:
		panel.custom_minimum_size.x = _panel_width


# ---------------------------------------------------------------------------
# Carousel slide
# ---------------------------------------------------------------------------

func _slide_to_panel(target: int) -> void:
	if target < 0 or target >= PANEL_COUNT:
		_play_bump(target < 0)
		return
	if target == _current_panel or _is_sliding:
		return
	_is_sliding = true
	_current_panel = target

	# Suspend _process on panels not in view; enable on the incoming panel.
	_update_panel_process_modes()

	var tween := create_tween()
	tween.tween_property(
		_panel_strip, "position:x",
		-_current_panel * _panel_width,
		SLIDE_DURATION
	).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_callback(func() -> void: _is_sliding = false)

	_update_navigation_hints()


func _play_bump(is_left: bool) -> void:
	if _is_sliding:
		return
	_is_sliding = true
	var base_x := -_current_panel * _panel_width
	var bump_dir := BUMP_OVERSHOOT if is_left else -BUMP_OVERSHOOT
	var tween := create_tween()
	tween.tween_property(
		_panel_strip, "position:x",
		base_x + bump_dir,
		BUMP_OUT_DURATION
	).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(
		_panel_strip, "position:x",
		base_x,
		BUMP_BACK_DURATION
	).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_callback(func() -> void: _is_sliding = false)


func _update_navigation_hints() -> void:
	_left_hint.visible  = _current_panel > 0
	_right_hint.visible = _current_panel < PANEL_COUNT - 1


func _update_panel_process_modes() -> void:
	_lore_archive_panel.process_mode = (
		PROCESS_MODE_INHERIT if _current_panel == PANEL_LORE_ARCHIVE else PROCESS_MODE_DISABLED
	)
	_encrypted_panel.process_mode = (
		PROCESS_MODE_INHERIT if _current_panel == PANEL_ENCRYPTED else PROCESS_MODE_DISABLED
	)
	_wiki_panel.process_mode = (
		PROCESS_MODE_INHERIT if _current_panel == PANEL_WIKI else PROCESS_MODE_DISABLED
	)


# ---------------------------------------------------------------------------
# Full refresh
# ---------------------------------------------------------------------------

func _refresh_all() -> void:
	_refresh_encrypted_tab()
	_refresh_lore_archive()
	_refresh_queue_strip()
	_update_navigation_hints()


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
		_set_list.add_child(row)
		row.populate(lore_set)
		var status: String = row.get_completion_status()
		if _sets_status_filter != "all" and status != _sets_status_filter:
			row.queue_free()
			continue
		row.shard_selected.connect(_on_shard_selected)


func _refresh_all_unlocked_view() -> void:
	for child: Node in _lore_grid.get_children():
		child.queue_free()

	var shard_ids: Array[String]
	if Constants.LORE_FULL_UNLOCK_DEBUG:
		shard_ids = []
		for path: String in _scan_lore_shards_dir():
			var stem: String = path.get_file().get_basename()
			shard_ids.append(stem)
	else:
		shard_ids = SaveManager.datashard.decrypted_lore

	var filtered: Array[String] = []

	for shard_id: String in shard_ids:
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
		# "newest" — keep insertion order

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
	UITextStandard.attach(name_label, UITextStandard.Role.TITLE, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	vbox.add_child(name_label)

	var badge_label: Label = Label.new()
	UITextStandard.attach(badge_label, UITextStandard.Role.SUBTITLE, {"keep_color": true, "context": CG_TEXT_CONTEXT})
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
		UITextStandard.attach(queue_btn, UITextStandard.Role.SUBTITLE, {"keep_color": true, "context": CG_TEXT_CONTEXT})
		queue_btn.pressed.connect(func() -> void:
			mgr.queue_shard(shard_id)
		)
		vbox.add_child(queue_btn)
	else:
		# Locked state — desaturated, garbled name.
		var raw_name: String = shard.display_name if shard != null else shard_id
		name_label.text = DataShardManager.garble(raw_name)
		name_label.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
		var min_level: int = mgr._rarity_to_min_level(shard.rarity if shard != null else Constants.Rarity.COMMON)
		badge_label.text = "LOCKED LVL %d" % min_level
		badge_label.add_theme_color_override("font_color", Color("#ff4444"))

	card.custom_minimum_size = Vector2(320, 160)
	return card


# ---------------------------------------------------------------------------
# Lore card factory (All Unlocked grid)
# ---------------------------------------------------------------------------

func _make_lore_card(shard: LoreShard) -> Control:
	var btn: Button = Button.new()
	btn.text = shard.display_name
	btn.custom_minimum_size = Vector2(320, 120)
	UITextStandard.attach(btn, UITextStandard.Role.SUBTITLE, {"keep_color": true, "context": CG_TEXT_CONTEXT})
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


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	# When the lore viewer is open it owns the screen — don't slide the carousel.
	if _viewer_panel != null and _viewer_panel.visible:
		return
	if event.is_action_pressed("cybergirl_tab_left"):
		_slide_to_panel(_current_panel - 1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("cybergirl_tab_right"):
		_slide_to_panel(_current_panel + 1)
		get_viewport().set_input_as_handled()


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


## Both scans go through ResourceLibrary rather than a bare .tres filter: exported builds list these
## as `<name>.tres.remap`, so the filter matched nothing and every lore shard/set went missing.
func _scan_lore_shards_dir() -> PackedStringArray:
	return PackedStringArray(ResourceLibrary.list_resource_paths("res://shared/data/lore/shards/"))


func _scan_sets_dir() -> PackedStringArray:
	return PackedStringArray(ResourceLibrary.list_resource_paths("res://shared/data/lore/sets/"))


## Role sizes + palette colours for the carousel chrome the scene authored at 24-26 px in default
## white. Per-shard rows take their roles where they are built.
func _apply_text_standard() -> void:
	var primary: Color = CyberDeckThemeMgr.get_color(&"primary")
	var dim: Color = CyberDeckThemeMgr.get_color(&"dim")
	for btn: Button in [_sets_view_btn, _all_unlocked_btn, _left_hint, _right_hint, _back_btn]:
		if btn != null:
			UITextStandard.attach(btn, UITextStandard.Role.HEADER,
				{"color": primary, "context": CG_TEXT_CONTEXT})
	for lbl: Label in [_queue_shard_name, _queue_count_label]:
		if lbl != null:
			UITextStandard.attach(lbl, UITextStandard.Role.BODY,
				{"color": dim, "context": CG_TEXT_CONTEXT})
