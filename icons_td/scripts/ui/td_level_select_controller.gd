## TDLevelSelectController — the Quick Play screen: every IconsTD level is freely playable
## here (no campaign gating), listed as a scrollable column of buttons. Emits
## level_selected(level_id) and back_requested; the host shows/hides it and listens.
class_name TDLevelSelectController
extends PanelContainer

const Opponents = preload("res://icons_td/scripts/data/td_opponent_catalog.gd")
const LevelCard = preload("res://icons_td/scripts/ui/td_level_card.gd")

const Roster = preload("res://icons_td/scripts/data/td_roster_policy.gd")

signal level_selected(level_id: StringName)
signal back_requested

var _list: VBoxContainer = null
var _profile_bar: ProfileBar = null
var _opponents: Dictionary = {}

func _ready() -> void:
	_build_ui()
	UIThemeMgr.theme_changed.connect(_on_theme_changed)
	IconsTDSaveManager.progress_changed.connect(_populate, CONNECT_DEFERRED)
	_apply_theme()
	_profile_bar = ProfileBar.new()
	_profile_bar.configure_roster(
		Callable(IconsTDSaveManager, "get_deck"),
		Callable(IconsTDSaveManager, "set_deck"),
		IconsTDSaveManager.DECK_SIZE,
		"TOWER ROSTER",
		Roster.SEASONS, {Constants.CardClass.ICON: Roster.ICON_LIMIT, Constants.CardClass.SPECIAL: Roster.SPECIAL_LIMIT}, Roster.is_eligible, IconsTDSaveManager)
	_profile_bar.game_context = DevCheats.Game.ICONS_TD
	# The bar's red ✕ is this screen's back control (the bottom BACK it replaced is gone) —
	# see ExitButton.
	_profile_bar.exit_action = func() -> void: back_requested.emit()
	add_child(_profile_bar)

func _build_ui() -> void:
	var frame: MarginContainer = MarginContainer.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.add_theme_constant_override("margin_left", 24)
	frame.add_theme_constant_override("margin_right", 24)
	frame.add_theme_constant_override("margin_top", int(ProfileBar.BAR_BOTTOM + 16))
	frame.add_theme_constant_override("margin_bottom", 24)
	add_child(frame)

	var row: HBoxContainer = HBoxContainer.new()
	frame.add_child(row)

	var column: VBoxContainer = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.size_flags_stretch_ratio = 3.0
	column.add_theme_constant_override("separation", 18)
	row.add_child(column)

	var title: Label = Label.new()
	title.text = "QUICK PLAY"
	UITextStandard.attach(title, UITextStandard.Role.TITLE, {"context": &"td_menu", "base_size": 48})
	column.add_child(title)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	column.add_child(scroll)

	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 16)
	scroll.add_child(_list)


	_populate()

func refresh() -> void:
	_opponents.clear()
	_populate()

func get_level(level_id: StringName) -> TDMapDef:
	var map: TDMapDef = TDLevelLibrary.get_level(level_id)
	if map == null: return null
	if level_id not in TDCampaignCatalog.all_ids(): return map
	if not IconsTDSaveManager.is_season_unlocked(map.season): return null
	if not _opponents.has(level_id):
		var ids: Array[StringName] = Opponents.ids(map.season)
		if ids.is_empty(): return null
		_opponents[level_id] = ids.pick_random()
	return Opponents.apply_to_map(map, _opponents[level_id])

func _populate() -> void:
	if _list == null:
		return
	# Multiple live milestones can refresh in one frame; detach before reusing stable row names.
	for child: Node in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	for lvl: TDMapDef in TDLevelLibrary.get_levels():
		var level_id: StringName = lvl.id
		if level_id in TDCampaignCatalog.all_ids() and not IconsTDSaveManager.is_season_unlocked(lvl.season): continue
		var btn: Button = LevelCard.new()
		btn.name = "Level_" + str(level_id)
		btn.map = get_level(level_id)
		btn.pressed.connect(func() -> void: level_selected.emit(level_id))
		_list.add_child(btn)


func _on_theme_changed(context_id: StringName) -> void:
	if context_id == &"td_menu":
		_apply_theme()


func _apply_theme() -> void:
	var theme: UITheme = UIThemeMgr.get_theme(&"td_menu")
	MenuStyle.apply_themed_background(self, theme)
	if _list != null:
		for child: Node in _list.get_children():
			if child is Button:
				MenuStyle.apply_button_theme(child, theme)
