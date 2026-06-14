## EIMainController — entry-point menu for Empire Icon, launched through the CyberGIRL.
## Attached to empire_icon/scenes/ei_main.tscn. Mirrors TDMainController's back-navigation
## contract: setup(context), GameLayerMgr.pop_layer() to leave, never queue_free()s itself.
## UI is built in code (no editor available to author the .tscn safely).
class_name EIMainController
extends PanelContainer

const MATCH_PATH: String = "res://empire_icon/scenes/ei_match.tscn"

## The six Season 25 playable guilds.
const S25_GUILDS: Array[int] = [
	Constants.GuildFaction.IMPERIAL_LEGION,
	Constants.GuildFaction.MAGES_GUILD,
	Constants.GuildFaction.TRASHFIGHTERS,
	Constants.GuildFaction.BARDS_COLLEGE,
	Constants.GuildFaction.GOURMET_GUILD,
	Constants.GuildFaction.SHADOW_LEGION,
]

var season_filter: Array = [Constants.Season.S25]
var context: Dictionary = {}

var _menu: Control = null
var _faction_opt: OptionButton = null
var _map_opt: OptionButton = null
var _match_instance: Control = null


func _ready() -> void:
	_build_menu()


func setup(ctx: Dictionary) -> void:
	context = ctx
	if ctx.has("season_filter"):
		season_filter = ctx["season_filter"]


func _build_menu() -> void:
	custom_minimum_size = Vector2(640, 480)
	_menu = VBoxContainer.new()
	_menu.set_anchors_preset(Control.PRESET_CENTER)
	_menu.add_theme_constant_override("separation", 12)
	add_child(_menu)

	var title := Label.new()
	title.text = "EMPIRE ICON"
	title.add_theme_font_size_override("font_size", 48)
	title.add_theme_color_override("font_color", Color("#E0C341"))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_menu.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "Season 25 RTS — command your guild as its deity"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_menu.add_child(subtitle)

	# Faction picker.
	_menu.add_child(_labeled_row("Faction", _make_faction_option()))
	# Map picker.
	_menu.add_child(_labeled_row("Map", _make_map_option()))

	var play := _make_button("Play Skirmish")
	play.pressed.connect(_on_play_pressed)
	_menu.add_child(play)
	var exit := _make_button("Exit")
	exit.pressed.connect(func(): GameLayerMgr.pop_layer())
	_menu.add_child(exit)


func _labeled_row(text: String, control: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var l := Label.new()
	l.text = text
	l.custom_minimum_size = Vector2(90, 0)
	row.add_child(l)
	row.add_child(control)
	return row


func _make_faction_option() -> OptionButton:
	_faction_opt = OptionButton.new()
	_faction_opt.custom_minimum_size = Vector2(260, 0)
	for guild: int in S25_GUILDS:
		_faction_opt.add_item(Constants.GUILD_DISPLAY_NAMES.get(guild, "Guild %d" % guild), guild)
	# Default to the saved faction if it's an S25 guild.
	var saved: int = EmpireIconSaveManager.get_faction()
	var idx: int = S25_GUILDS.find(saved)
	_faction_opt.selected = maxi(idx, 0)
	return _faction_opt


func _make_map_option() -> OptionButton:
	_map_opt = OptionButton.new()
	_map_opt.custom_minimum_size = Vector2(260, 0)
	var i: int = 0
	for m: Dictionary in EILibrary.maps():
		_map_opt.add_item(m.get("display_name", "Map"), i)
		i += 1
	_map_opt.selected = 0
	return _map_opt


func _make_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(260, 40)
	return b


# ---------------------------------------------------------------------------
# Launch
# ---------------------------------------------------------------------------

func _on_play_pressed() -> void:
	var player_faction: int = S25_GUILDS[clampi(_faction_opt.selected, 0, S25_GUILDS.size() - 1)]
	EmpireIconSaveManager.set_faction(player_faction)
	var maps: Array = EILibrary.maps()
	var m: Dictionary = maps[clampi(_map_opt.selected, 0, maps.size() - 1)]

	# Enemy = a different S25 guild.
	var enemy_pool: Array = S25_GUILDS.filter(func(g): return g != player_faction)
	var enemy_faction: int = enemy_pool[randi() % enemy_pool.size()]

	var config := {
		"map_id": m.get("id", &"ei_m1_twin_harbors"),
		"player_faction": player_faction,
		"enemy_faction": enemy_faction,
		"hero_deck": _resolve_hero_deck(player_faction),
		"ai_personality": randi() % 5,
	}
	_start_match(config)


## Resolve the player's saved hero deck to CardDefinitions (filtered to the faction). The faction
## state auto-fills from the guild's rare/exotic icons if this is empty.
func _resolve_hero_deck(faction: int) -> Array:
	var out: Array = []
	for id: StringName in EmpireIconSaveManager.get_hero_deck():
		var card: CardDefinition = CardDatabase.get_card(id)
		if card != null and card.faction == faction:
			out.append(card)
	return out


func _start_match(config: Dictionary) -> void:
	var scene: PackedScene = load(MATCH_PATH)
	if scene == null:
		push_warning("EIMainController: could not load ei_match.tscn")
		return
	_menu.visible = false
	_match_instance = scene.instantiate()
	add_child(_match_instance)
	_match_instance.setup(config)
	_match_instance.match_finished.connect(_on_match_finished)


func _on_match_finished(map_id: StringName, won: bool) -> void:
	EmpireIconSaveManager.record_result(map_id, won)
	if _match_instance != null:
		_match_instance.queue_free()
		_match_instance = null
	_menu.visible = true


## Esc/back hook from the CyberGIRL.
func handle_back() -> bool:
	if _match_instance != null:
		if _match_instance.has_method("handle_back"):
			return _match_instance.handle_back()
		return true
	return false
