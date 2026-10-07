## Shared equipped-deck portrait for the LAN browser and lobby.
extends RefCounted

static func populate(button: Button, deck: DeckDefinition) -> void:
	for child: Node in button.get_children():
		button.remove_child(child)
		child.queue_free()
	if deck == null:
		button.add_theme_stylebox_override("normal", profile_style(Color(0.08, 0.08, 0.1), Color(0.35, 0.35, 0.4), 2))
		build_caption(button, "No saved deck")
		return
	var guild: int = MultiplayerSession.deck_guild_of(deck)
	var fill: Color = Constants.GUILD_COLORS.get(guild, Color(0.1, 0.1, 0.1))
	var alt: Color = Constants.GUILD_ALT_COLORS.get(guild, Color.WHITE)
	button.add_theme_stylebox_override("normal", profile_style(fill, alt, 3))
	button.add_theme_stylebox_override("hover", profile_style(fill.lightened(0.1), Color.WHITE, 5))
	button.add_theme_stylebox_override("focus", profile_style(fill.lightened(0.08), Color.WHITE, 6))
	var art := TextureRect.new()
	art.set_anchors_preset(Control.PRESET_FULL_RECT)
	art.offset_left = 4
	art.offset_top = 4
	art.offset_right = -4
	art.offset_bottom = -4
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var card_id: StringName = deck.get_profile_card_id(CardDatabase) if bool(deck.get_meta("use_local_portrait", false)) else DeckMgr.resolve_profile_card_id(deck, deck.card_ids.size() > 40)
	art.texture = CardDatabase.get_card_texture(card_id) if card_id != &"" else null
	button.add_child(art)
	build_caption(button, String(deck.deck_name))


## The deck identity lives inside the square instead of costing another row beneath it. A black
## translucent plate keeps white text readable over every faction/card palette and also guarantees
## the caption can never be the part that extends past the action rail's bottom.
static func build_caption(button: Button, deck_name: String) -> void:
	var _deck_caption_bar := Panel.new()
	_deck_caption_bar.clip_contents = true
	_deck_caption_bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_deck_caption_bar.anchor_top = 0.8
	_deck_caption_bar.offset_top = 0.0
	_deck_caption_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bar_style: StyleBoxFlat = StyleBoxFlat.new()
	bar_style.bg_color = Color(0.0, 0.0, 0.0, 0.72)
	bar_style.content_margin_left = 8.0
	bar_style.content_margin_right = 8.0
	bar_style.content_margin_top = 5.0
	bar_style.content_margin_bottom = 5.0
	_deck_caption_bar.add_theme_stylebox_override("panel", bar_style)
	button.add_child(_deck_caption_bar)

	var _deck_profile_label := Label.new()
	_deck_profile_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_deck_profile_label.offset_left = 8
	_deck_profile_label.offset_right = -8
	_deck_profile_label.text = deck_name
	_deck_profile_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_deck_profile_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_deck_profile_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_deck_profile_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_deck_profile_label.add_theme_color_override("font_color", Color.WHITE)
	var fit := func() -> void:
		if is_instance_valid(_deck_profile_label):
			_deck_profile_label.add_theme_font_size_override("font_size", clampi(int(button.size.y * 0.2) - 6, 10, 22))
	_deck_profile_label.resized.connect(fit)
	fit.call_deferred()
	_deck_caption_bar.add_child(_deck_profile_label)


static func profile_style(fill: Color, border: Color, width: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(width)
	style.set_corner_radius_all(6)
	return style
