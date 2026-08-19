## LoreViewerPanel — slides in from the right to display a LoreShard's content.
## Handles all 6 LoreType variants. Mounted inside DataShardUI.tscn.
## The panel is hidden by default; call show_shard(shard_id) to open it.
class_name LoreViewerPanel
extends Control

## Theme context for this screen's text roles. This screen previously took NO theme at all — it
## kept the engine's default white text inside a cyan device — so it now both attaches roles for
## size and follows CyberDeckThemeMgr for colour, like the rest of the CyberGIRL shell.
const CG_TEXT_CONTEXT: StringName = &"cybergirl"

## Emitted when the back button is pressed.
signal back_pressed()

@onready var _shard_name_label: Label         = $VBoxContainer/MetaBar/ShardNameLabel
@onready var _set_name_label: Label           = $VBoxContainer/MetaBar/SetNameLabel
@onready var _type_badge: Label               = $VBoxContainer/MetaBar/TypeBadge
@onready var _part_label: Label               = $VBoxContainer/MetaBar/PartLabel

@onready var _text_viewer: RichTextLabel      = $VBoxContainer/ContentArea/TextViewer
@onready var _image_viewer: TextureRect       = $VBoxContainer/ContentArea/ImageViewer
@onready var _audio_stub: VBoxContainer       = $VBoxContainer/ContentArea/AudioStub
@onready var _composite_map: GridContainer    = $VBoxContainer/ContentArea/CompositeMapGrid

@onready var _back_button: Button             = $VBoxContainer/BackButton

## Current set being viewed (for thread and composite map modes).
var _current_set: LoreSet = null
var _current_shard: LoreShard = null


func _ready() -> void:
	_back_button.pressed.connect(func() -> void: back_pressed.emit())
	_apply_text_standard()
	CyberDeckThemeMgr.theme_changed.connect(_apply_text_standard)
	hide()


## Sizes every label from the shared role table and paints it from the CyberGIRL palette. The
## scene authored these at 11-16px with no colour at all: the type badge and "Part 1 of 4" line
## sat at 11px, below the legibility floor, in default white against the device's cyan.
func _apply_text_standard() -> void:
	var primary: Color = CyberDeckThemeMgr.get_color(&"primary")
	var dim: Color = CyberDeckThemeMgr.get_color(&"dim")
	for pair: Array in [
		[_shard_name_label, UITextStandard.Role.SUBTITLE, primary],
		[_set_name_label, UITextStandard.Role.BODY, dim],
		[_type_badge, UITextStandard.Role.SECTION, dim],
		[_part_label, UITextStandard.Role.CAPTION, dim],
		[_back_button, UITextStandard.Role.HEADER, primary],
	]:
		var ctrl: Control = pair[0] as Control
		if ctrl == null:
			continue
		UITextStandard.attach(ctrl, pair[1], {"color": pair[2], "context": CG_TEXT_CONTEXT})
	if _text_viewer != null:
		UITextStandard.attach(_text_viewer, UITextStandard.Role.BODY,
			{"color": primary, "context": CG_TEXT_CONTEXT})
	for stub: Node in (_audio_stub.get_children() if _audio_stub != null else []):
		var lbl: Label = stub as Label
		if lbl != null:
			UITextStandard.attach(lbl, UITextStandard.Role.BODY,
				{"color": dim, "context": CG_TEXT_CONTEXT})


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

## Opens the panel and displays the given lore_shard_id.
func show_shard(lore_shard_id: String) -> void:
	var shard: LoreShard = _load_lore_shard(lore_shard_id)
	if shard == null:
		push_warning("LoreViewerPanel: shard '%s' not found" % lore_shard_id)
		return
	var lore_set: LoreSet = _load_lore_set(shard.set_id)
	_current_shard = shard
	_current_set = lore_set
	_populate(shard, lore_set)
	show()
	_animate_in()


func close() -> void:
	hide()
	_current_shard = null
	_current_set = null


# ---------------------------------------------------------------------------
# Population
# ---------------------------------------------------------------------------

func _populate(shard: LoreShard, lore_set: LoreSet) -> void:
	_hide_all_content_areas()

	# Meta bar.
	_shard_name_label.text = shard.display_name
	_set_name_label.text = lore_set.display_name if lore_set != null else ""
	_type_badge.text = _lore_type_label(shard.content_type)
	if lore_set != null:
		var total: int = lore_set.shard_ids.size()
		_part_label.text = "Part %d of %d" % [shard.sort_index, total]
	else:
		_part_label.text = ""

	match shard.content_type:
		Constants.LoreType.RESEARCH_JOURNAL, Constants.LoreType.CORRESPONDENCE:
			_populate_thread_view(lore_set)
		Constants.LoreType.AUDIO_LOG:
			_populate_audio_stub(shard)
		Constants.LoreType.BLUEPRINT:
			_populate_image_view(shard, Color(0.0, 0.8, 1.0, 0.15))   # cyan tint
		Constants.LoreType.CONCEPT_ART:
			_populate_image_view(shard, Color(0.0, 0.0, 0.0, 0.0))    # no tint
		Constants.LoreType.MAP_FRAGMENT:
			_populate_map_fragment(shard, lore_set)


# ---------------------------------------------------------------------------
# Thread view (RESEARCH_JOURNAL + CORRESPONDENCE)
# ---------------------------------------------------------------------------

func _populate_thread_view(lore_set: LoreSet) -> void:
	_text_viewer.visible = true
	_text_viewer.clear()
	if lore_set == null:
		return

	var decrypted: Array[String] = SaveManager.datashard.decrypted_lore

	for i: int in range(lore_set.shard_ids.size()):
		var sid: String = lore_set.shard_ids[i]
		var entry_shard: LoreShard = _load_lore_shard(sid)
		var part_num: int = i + 1
		var total: int = lore_set.shard_ids.size()

		_text_viewer.append_text("[b]— Part %d of %d —[/b]\n" % [part_num, total])

		if sid in decrypted and entry_shard != null:
			_text_viewer.append_text("[i]%s[/i]\n\n" % entry_shard.display_name)
			_text_viewer.append_text("%s\n\n" % entry_shard.text_content)
		else:
			var display_name: String = entry_shard.display_name if entry_shard != null else sid
			var garbled: String = DataShardManager.garble(display_name)
			# Repeat garbled text to simulate body bulk.
			_text_viewer.append_text("[color=#ff4444][b]%s[/b][/color]\n" % garbled)
			_text_viewer.append_text("[color=#882222]%s %s %s[/color]\n\n" % [garbled, garbled, garbled])


# ---------------------------------------------------------------------------
# Audio log stub (AUDIO_LOG)
# ---------------------------------------------------------------------------

func _populate_audio_stub(shard: LoreShard) -> void:
	_audio_stub.visible = true
	var transcript_label: Label = _audio_stub.get_node_or_null("TranscriptLabel")
	if transcript_label != null:
		transcript_label.text = shard.text_content if not shard.text_content.is_empty() \
				else "[AUDIO TRANSCRIPT UNAVAILABLE]"
	var stub_label: Label = _audio_stub.get_node_or_null("StubLabel")
	if stub_label != null:
		stub_label.text = "[AUDIO PLAYBACK NOT YET IMPLEMENTED]\n▓▒░ ~~~~~~~~~~~ ░▒▓"


# ---------------------------------------------------------------------------
# Image view (BLUEPRINT + CONCEPT_ART)
# ---------------------------------------------------------------------------

func _populate_image_view(shard: LoreShard, tint: Color) -> void:
	_image_viewer.visible = true
	_image_viewer.modulate = Color.WHITE + tint if tint != Color.TRANSPARENT else Color.WHITE
	if not shard.image_path.is_empty() and ResourceLoader.exists(shard.image_path):
		_image_viewer.texture = load(shard.image_path)
	else:
		_image_viewer.texture = null


# ---------------------------------------------------------------------------
# Map fragment (MAP_FRAGMENT)
# ---------------------------------------------------------------------------

func _populate_map_fragment(shard: LoreShard, lore_set: LoreSet) -> void:
	# Show both the individual fragment image and the composite grid.
	_image_viewer.visible = true
	if not shard.image_path.is_empty() and ResourceLoader.exists(shard.image_path):
		_image_viewer.texture = load(shard.image_path)
	else:
		_image_viewer.texture = null

	if lore_set == null:
		return

	_composite_map.visible = true
	_composite_map.columns = max(1, lore_set.grid_cols)

	# Clear previous cells.
	for child: Node in _composite_map.get_children():
		child.queue_free()

	var decrypted: Array[String] = SaveManager.datashard.decrypted_lore
	var cell_count: int = lore_set.grid_cols * lore_set.grid_rows

	for idx: int in range(cell_count):
		if idx >= lore_set.shard_ids.size():
			# Pad with black cells if set is incomplete.
			_composite_map.add_child(_make_black_cell())
			continue
		var cell_sid: String = lore_set.shard_ids[idx]
		if cell_sid in decrypted:
			var cell_shard: LoreShard = _load_lore_shard(cell_sid)
			if cell_shard != null and not cell_shard.image_path.is_empty() \
					and ResourceLoader.exists(cell_shard.image_path):
				var tex_rect: TextureRect = TextureRect.new()
				tex_rect.texture = load(cell_shard.image_path)
				tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
				tex_rect.custom_minimum_size = Vector2(128, 128)
				_composite_map.add_child(tex_rect)
				continue
		_composite_map.add_child(_make_black_cell())


func _make_black_cell() -> ColorRect:
	var cell: ColorRect = ColorRect.new()
	cell.color = Color.BLACK
	cell.custom_minimum_size = Vector2(128, 128)
	return cell


# ---------------------------------------------------------------------------
# Utilities
# ---------------------------------------------------------------------------

func _hide_all_content_areas() -> void:
	_text_viewer.visible   = false
	_image_viewer.visible  = false
	_audio_stub.visible    = false
	_composite_map.visible = false


func _lore_type_label(lore_type: Constants.LoreType) -> String:
	match lore_type:
		Constants.LoreType.RESEARCH_JOURNAL: return "JOURNAL"
		Constants.LoreType.CONCEPT_ART:      return "ART"
		Constants.LoreType.AUDIO_LOG:        return "AUDIO"
		Constants.LoreType.BLUEPRINT:        return "BLUEPRINT"
		Constants.LoreType.CORRESPONDENCE:   return "LETTER"
		Constants.LoreType.MAP_FRAGMENT:     return "MAP"
	return "?"


func _animate_in() -> void:
	position.x = size.x
	var tween: Tween = create_tween()
	tween.tween_property(self, "position:x", 0.0, 0.2).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _load_lore_shard(shard_id: String) -> LoreShard:
	var path: String = "res://shared/data/lore/shards/%s.tres" % shard_id
	if ResourceLoader.exists(path):
		return load(path) as LoreShard
	return null


func _load_lore_set(set_id: String) -> LoreSet:
	var path: String = "res://shared/data/lore/sets/%s.tres" % set_id
	if ResourceLoader.exists(path):
		return load(path) as LoreSet
	return null
