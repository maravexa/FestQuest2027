## SetRow — expandable row in the Lore Archive Sets view.
## Displays a LoreSet's name, completion status, and a slot grid.
## Locked slots are black squares; unlocked slots show a lore type icon.
class_name SetRow
extends VBoxContainer

## Theme context for this screen's text roles. This screen previously took NO theme at all — it
## kept the engine's default white text inside a cyan device — so it now both attaches roles for
## size and follows CyberDeckThemeMgr for colour, like the rest of the CyberGIRL shell.
const CG_TEXT_CONTEXT: StringName = &"cybergirl"

## Emitted when a slot is clicked — carries the lore_shard_id to view.
signal shard_selected(lore_shard_id: String)

## Lore type short labels for slot icons.
const TYPE_ICONS: Dictionary = {
	Constants.LoreType.RESEARCH_JOURNAL: "J",
	Constants.LoreType.CONCEPT_ART:      "A",
	Constants.LoreType.AUDIO_LOG:        "♪",
	Constants.LoreType.BLUEPRINT:        "B",
	Constants.LoreType.CORRESPONDENCE:   "L",
	Constants.LoreType.MAP_FRAGMENT:     "M",
}
const TYPE_COLORS: Dictionary = {
	Constants.LoreType.RESEARCH_JOURNAL: Color("#4db8ff"),
	Constants.LoreType.CONCEPT_ART:      Color("#ff9933"),
	Constants.LoreType.AUDIO_LOG:        Color("#aa44ff"),
	Constants.LoreType.BLUEPRINT:        Color("#00ffcc"),
	Constants.LoreType.CORRESPONDENCE:   Color("#ffee44"),
	Constants.LoreType.MAP_FRAGMENT:     Color("#66ff66"),
}
const SLOT_SIZE := Vector2(36, 36)

var _lore_set: LoreSet = null
var _is_expanded: bool = false

@onready var _name_label: Label          = $HeaderRow/NameLabel
@onready var _status_label: Label        = $HeaderRow/StatusLabel
@onready var _expand_btn: Button         = $HeaderRow/ExpandButton
@onready var _slot_grid: GridContainer   = $SlotGrid


func _ready() -> void:
	_slot_grid.visible = false
	_expand_btn.pressed.connect(_toggle_expand)
	_apply_text_standard()
	CyberDeckThemeMgr.theme_changed.connect(_apply_text_standard)


## Role sizes + palette colours for a row the scene authored at 12-14px with no theme connection.
## The status text keeps its own state colour (set in populate), so only its size is taken here.
func _apply_text_standard() -> void:
	UITextStandard.attach(_name_label, UITextStandard.Role.SUBTITLE,
		{"color": CyberDeckThemeMgr.get_color(&"primary"), "context": CG_TEXT_CONTEXT})
	UITextStandard.attach(_status_label, UITextStandard.Role.BODY,
		{"keep_color": true, "context": CG_TEXT_CONTEXT})
	UITextStandard.attach(_expand_btn, UITextStandard.Role.HEADER,
		{"color": CyberDeckThemeMgr.get_color(&"dim"), "context": CG_TEXT_CONTEXT})


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

## Populates the row from the given LoreSet resource.
func populate(lore_set: LoreSet) -> void:
	_lore_set = lore_set
	_name_label.text = lore_set.display_name
	_refresh_status()
	_build_slot_grid()


## Returns "complete", "in_progress", or "not_started" based on decrypted state.
func get_completion_status() -> String:
	if _lore_set == null:
		return "not_started"
	var decrypted: Array[String] = SaveManager.datashard.decrypted_lore
	var count: int = 0
	for sid: String in _lore_set.shard_ids:
		if sid in decrypted:
			count += 1
	if count == 0:
		return "not_started"
	if count == _lore_set.shard_ids.size():
		return "complete"
	return "in_progress"


# ---------------------------------------------------------------------------
# Internal
# ---------------------------------------------------------------------------

func _toggle_expand() -> void:
	_is_expanded = not _is_expanded
	_slot_grid.visible = _is_expanded
	_expand_btn.text = "▲" if _is_expanded else "▼"


func _refresh_status() -> void:
	var status: String = get_completion_status()
	match status:
		"complete":
			_status_label.text = "COMPLETE"
			_status_label.add_theme_color_override("font_color", Color("#44ff88"))
		"in_progress":
			var decrypted_count: int = _count_decrypted()
			_status_label.text = "%d / %d" % [decrypted_count, _lore_set.shard_ids.size()]
			_status_label.add_theme_color_override("font_color", Color("#ffcc44"))
		"not_started":
			_status_label.text = "LOCKED"
			_status_label.add_theme_color_override("font_color", Color("#ff4444"))


func _count_decrypted() -> int:
	if _lore_set == null:
		return 0
	var decrypted: Array[String] = SaveManager.datashard.decrypted_lore
	var count: int = 0
	for sid: String in _lore_set.shard_ids:
		if sid in decrypted:
			count += 1
	return count


func _build_slot_grid() -> void:
	for child: Node in _slot_grid.get_children():
		child.queue_free()

	if _lore_set == null:
		return

	var decrypted: Array[String] = SaveManager.datashard.decrypted_lore

	for sid: String in _lore_set.shard_ids:
		if sid in decrypted:
			_slot_grid.add_child(_make_unlocked_slot(sid))
		else:
			_slot_grid.add_child(_make_locked_slot())


func _make_unlocked_slot(shard_id: String) -> Control:
	var btn: Button = Button.new()
	btn.custom_minimum_size = SLOT_SIZE

	var icon_text: String = TYPE_ICONS.get(_lore_set.content_type, "?")
	btn.text = icon_text
	var icon_color: Color = TYPE_COLORS.get(_lore_set.content_type, Color.WHITE)
	btn.add_theme_color_override("font_color", icon_color)
	btn.tooltip_text = shard_id
	btn.pressed.connect(func() -> void: shard_selected.emit(shard_id))
	return btn


func _make_locked_slot() -> Control:
	var cell: ColorRect = ColorRect.new()
	cell.color = Color.BLACK
	cell.custom_minimum_size = SLOT_SIZE
	return cell
