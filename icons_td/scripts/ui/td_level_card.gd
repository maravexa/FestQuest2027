## A Quick Play map action with live map geometry and possible Icon-wave opponents.
extends Button

const Opponents = preload("res://icons_td/scripts/data/td_opponent_catalog.gd")
const Thumbnail = preload("res://icons_td/scripts/ui/td_map_thumbnail.gd")
var map: TDMapDef
var _content: MarginContainer
var _row: BoxContainer

func _ready() -> void:
	clip_contents = true
	custom_minimum_size.y = 210
	MenuStyle.style_menu_button(self, 24, 0, 210)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	MenuStyle.apply_button_theme(self, UIThemeMgr.get_theme(&"td_menu"))
	_content = MarginContainer.new()
	_content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for edge: String in ["left", "right", "top", "bottom"]: _content.add_theme_constant_override("margin_" + edge, 16)
	add_child(_content)
	var row := BoxContainer.new()
	_row = row
	row.add_theme_constant_override("separation", 16)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.add_child(row)
	var thumbnail := Thumbnail.new()
	thumbnail.name = "MapThumbnail"
	thumbnail.map = map
	thumbnail.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(thumbnail)
	var details := VBoxContainer.new()
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.add_theme_constant_override("separation", 8)
	details.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(details)
	_label(details, ("Season 26 · " if map.season == Constants.Season.S26 else "") + map.display_name, 28)
	_label(details, "Endless · survive as long as you can" if map.endless else "%s · %d waves" % [RarityBadge.get_rarity_display_name(map.tier), map.waves.size()], 18)
	var pool := TDEnemyPool.new()
	pool.build(map.creep_faction, map.opponent_id, map.season)
	var icons: Array[CardDefinition] = pool.icon_candidates()
	var has_icons: bool = map.endless or map.waves.any(func(wave: Dictionary) -> bool:
		return (wave.get("groups", [wave]) as Array).any(func(group: Dictionary) -> bool: return bool(group.get("boss", false)) and int(group.get("count", 1)) > 0))
	if has_icons and not icons.is_empty():
		_label(details, "Opponent: %s · %s" % [icons[0].card_name, Opponents.describe(map.opponent_id).name] if map.opponent_id != &"" else "Possible Icon enemies", 16)
		var portraits := HFlowContainer.new()
		portraits.name = "EnemyIcons"
		portraits.mouse_filter = Control.MOUSE_FILTER_IGNORE
		details.add_child(portraits)
		for card: CardDefinition in icons:
			var art := TextureRect.new()
			art.set_meta("card_id", card.id)
			art.custom_minimum_size = Vector2(52, 52)
			art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			art.texture = CardDatabase.get_card_texture(card.id)
			art.tooltip_text = card.card_name
			art.mouse_filter = Control.MOUSE_FILTER_PASS
			portraits.add_child(art)
		tooltip_text = "%s\nIcon waves draw from: %s" % [map.display_name, ", ".join(icons.map(func(card: CardDefinition) -> String: return card.card_name))]
	resized.connect(_fit)
	_content.minimum_size_changed.connect(_fit, CONNECT_DEFERRED)
	_fit.call_deferred()

func _label(parent: Control, value: String, font_size: int) -> void:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.attach(label, UITextStandard.Role.BODY, {"context": &"td_menu", "base_size": font_size})
	parent.add_child(label)

func _fit() -> void:
	if _content == null: return
	_row.vertical = size.x < 560
	custom_minimum_size.y = maxf(210.0, _content.get_combined_minimum_size().y)
