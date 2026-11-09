## Approved faction tile geometry shared by catalogue filters.
extends "res://shared/ui/design/faction_tile.gd"
const FactionTheme = preload("res://icons_tcg/scripts/faction_theme.gd")
var _faction := 0
var _orb: TextureRect
static func create(guild: int) -> Button:
	var button := new()
	button._faction = guild
	button.catalogue_density = true
	button.configure(guild, split_name(str(Constants.GUILD_DISPLAY_NAMES.get(guild,"Unknown"))), FactionTheme.texture(guild), Constants.GUILD_FILL_COLORS.get(guild,Color.GRAY))
	button._orb = button.orb
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.set_meta("fill_color",Constants.GUILD_FILL_COLORS.get(guild,Color.GRAY))
	button.set_meta("alt_color",Constants.GUILD_ALT_COLORS.get(guild,Color.WHITE))
	return button
func _enter_tree() -> void:
	FactionTheme.events.changed.connect(_refresh_orb)
	ProfileMgr.profile_switched.connect(_refresh_orb)
	ProfileMgr.profile_created.connect(_refresh_orb)
	ProfileMgr.profile_deleted.connect(_refresh_orb)
	_refresh_orb()
func _exit_tree() -> void:
	for event in [FactionTheme.events.changed,ProfileMgr.profile_switched,ProfileMgr.profile_created,ProfileMgr.profile_deleted]:
		if event.is_connected(_refresh_orb): event.disconnect(_refresh_orb)
func _refresh_orb(_profile_id := "", _username := "") -> void:
	if is_instance_valid(_orb): _orb.texture = FactionTheme.texture(_faction)
static func split_name(value: String) -> String:
	if value.to_lower().replace(" ", "") == "trashfighters": return "Trash\nFighters"
	if value.to_lower().replace(" ", "") == "scraphaulers": return "Scrap\nHaulers"
	var camel := RegEx.new(); camel.compile("([a-z])([A-Z])")
	var words := camel.sub(value, "$1 $2", true).split(" ", false)
	if words.size() < 2: return value
	var cut := maxi(1, int(words.size() / 2))
	return " ".join(words.slice(0, cut)) + "\n" + " ".join(words.slice(cut))


func _ready() -> void:
	var grid := get_parent() as GridContainer
	if grid != null and not grid.has_meta("faction_responsive"):
		grid.set_meta("faction_responsive",true)
		var adapt := func() -> void:
			grid.columns = clampi(int((grid.size.x+8)/200),mini(int(grid.get_meta("minimum_columns", 1)), maxi(1,grid.get_child_count())),maxi(1,grid.get_child_count()))
			_fit_siblings.call_deferred(grid)
		grid.resized.connect(adapt); get_viewport().size_changed.connect(adapt); adapt.call_deferred()
func _fit_siblings(grid: GridContainer) -> void:
	var common := 32
	for tile in grid.get_children():
		if tile.has_method("preferred_font") and tile.visible: common = mini(common,tile.preferred_font())
	for tile in grid.get_children():
		if tile.has_method("arrange"): tile.common_font = common; tile.arrange()

func _short_catalogue() -> bool:
	return super._short_catalogue() and size.x >= 180
