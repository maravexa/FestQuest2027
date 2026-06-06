## ZoneHUD — displays zone name, cell indicator, and territory bar in the FF27 overworld.
## Connects to ZoneManager signals via connect_to_zone_manager().
## All UI nodes are created dynamically in _ready() — the .tscn only needs this script.
class_name ZoneHUD
extends CanvasLayer

# Kept as references to the ColorRect containers so we can fade them.
var _zone_name_bg: ColorRect
var _zone_name_label: Label
var _cell_label: Label
var _territory_label: Label

func _ready() -> void:
	layer = 2
	_build_ui()

## Call from OverworldController after both ZoneManager and ZoneHUD are in the scene tree.
func connect_to_zone_manager(zone_mgr: ZoneManager) -> void:
	zone_mgr.cell_changed.connect(_on_cell_changed)
	zone_mgr.territory_changed.connect(_on_territory_changed)
	# Initialise labels to reflect the spawn cell immediately.
	_refresh_cell_indicator(zone_mgr.current_cell)
	_refresh_territory_bar(ZoneData.cells()[zone_mgr.current_cell].territory)

# --- signal handlers ---

func _on_cell_changed(_old_cell: int, new_cell: int) -> void:
	_refresh_cell_indicator(new_cell)

func _on_territory_changed(_old_territory: ZoneData.Territory, new_territory: ZoneData.Territory) -> void:
	_refresh_territory_bar(new_territory)
	_animate_zone_name(ZoneData.TERRITORY_NAMES[new_territory])

# --- label updaters ---

func _refresh_cell_indicator(cell_id: int) -> void:
	var cell: Dictionary = ZoneData.cells()[cell_id]
	var text: String = "Cell %d" % cell_id
	if cell.guild_hq != null:
		text += " \u2014 %s HQ" % ZoneData.GUILD_NAMES[cell.guild_hq]
		_cell_label.add_theme_color_override("font_color", ZoneData.GUILD_COLORS[cell.guild_hq])
	else:
		_cell_label.remove_theme_color_override("font_color")
	_cell_label.text = text

func _refresh_territory_bar(territory: ZoneData.Territory) -> void:
	_territory_label.text = ZoneData.TERRITORY_NAMES[territory]

## Fades the large zone name in (0.3 s), holds (2 s), then fades out (0.5 s).
## Animates the container so both the background and label fade together.
func _animate_zone_name(zone_name: String) -> void:
	_zone_name_label.text = zone_name
	var tween: Tween = create_tween()
	tween.tween_property(_zone_name_bg, "modulate:a", 1.0, 0.3)
	tween.tween_interval(2.0)
	tween.tween_property(_zone_name_bg, "modulate:a", 0.0, 0.5)

# --- UI construction ---

func _build_ui() -> void:
	_build_zone_name_display()
	_build_territory_bar()
	_build_cell_indicator()

## Large centered display near the top — animated on territory entry.
## Uses a ColorRect for the semi-transparent background because it respects anchor sizing.
func _build_zone_name_display() -> void:
	_zone_name_bg = ColorRect.new()
	_zone_name_bg.name = "ZoneNameBG"
	_zone_name_bg.color = Color(0.0, 0.0, 0.0, 0.5)
	_zone_name_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Center-top: horizontally centred, 560 px wide, 60 px tall, 50 px from top.
	_zone_name_bg.anchor_left = 0.5
	_zone_name_bg.anchor_right = 0.5
	_zone_name_bg.anchor_top = 0.0
	_zone_name_bg.anchor_bottom = 0.0
	_zone_name_bg.offset_left = -280.0
	_zone_name_bg.offset_right = 280.0
	_zone_name_bg.offset_top = 50.0
	_zone_name_bg.offset_bottom = 110.0
	_zone_name_bg.modulate.a = 0.0  # starts hidden
	add_child(_zone_name_bg)

	_zone_name_label = Label.new()
	_zone_name_label.text = ""
	_zone_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_zone_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_zone_name_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_zone_name_label.add_theme_font_size_override("font_size", 30)
	_zone_name_label.add_theme_color_override("font_color", Color(1.0, 0.95, 0.8))
	_zone_name_label.add_theme_constant_override("outline_size", 3)
	_zone_name_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	_zone_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_zone_name_bg.add_child(_zone_name_label)

## Small persistent label top-left showing the current territory name.
func _build_territory_bar() -> void:
	var bg := ColorRect.new()
	bg.name = "TerritoryBarBG"
	bg.color = Color(0.0, 0.0, 0.0, 0.45)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.anchor_left = 0.0
	bg.anchor_right = 0.0
	bg.anchor_top = 0.0
	bg.anchor_bottom = 0.0
	bg.offset_left = 10.0
	bg.offset_right = 270.0
	bg.offset_top = 10.0
	bg.offset_bottom = 40.0
	add_child(bg)

	_territory_label = Label.new()
	_territory_label.text = ""
	_territory_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_territory_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_territory_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_territory_label.add_theme_font_size_override("font_size", 14)
	_territory_label.add_theme_color_override("font_color", Color(0.85, 0.85, 0.85))
	_territory_label.add_theme_constant_override("outline_size", 2)
	_territory_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.8))
	_territory_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Indent the text slightly.
	_territory_label.offset_left = 8.0
	bg.add_child(_territory_label)

## Small persistent label bottom-left showing cell number and HQ guild if present.
func _build_cell_indicator() -> void:
	var bg := ColorRect.new()
	bg.name = "CellBG"
	bg.color = Color(0.0, 0.0, 0.0, 0.45)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.anchor_left = 0.0
	bg.anchor_right = 0.0
	bg.anchor_top = 1.0
	bg.anchor_bottom = 1.0
	bg.offset_left = 10.0
	bg.offset_right = 350.0
	bg.offset_top = -46.0
	bg.offset_bottom = -10.0
	add_child(bg)

	_cell_label = Label.new()
	_cell_label.text = ""
	_cell_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_cell_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_cell_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_cell_label.add_theme_font_size_override("font_size", 15)
	_cell_label.add_theme_color_override("font_color", Color(0.9, 0.9, 0.9))
	_cell_label.add_theme_constant_override("outline_size", 2)
	_cell_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.8))
	_cell_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cell_label.offset_left = 8.0
	bg.add_child(_cell_label)
